mod danmaku;
mod player_engine;
mod audio_engine;
mod file_resource;
mod resource_cache;
mod stream_proxy;

use std::{
    collections::BTreeMap,
    ffi::{c_char, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use md5::Digest;
use once_cell::sync::Lazy;
use rand::Rng;
use reqwest::{
    header::{HeaderMap, HeaderName, HeaderValue},
    Method,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::runtime::Runtime;

static RUNTIME: Lazy<Result<Runtime, String>> = Lazy::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .map_err(|error| format!("failed to create Tokio runtime: {error}"))
});

static CLIENT: Lazy<Result<reqwest::Client, String>> = Lazy::new(|| {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(30))
        .pool_idle_timeout(Duration::from_secs(90))
        .pool_max_idle_per_host(8)
        .redirect(reqwest::redirect::Policy::limited(10))
        .build()
        .map_err(|error| format!("failed to initialize Rust HTTP client: {error}"))
});

fn runtime() -> Result<&'static Runtime, String> {
    RUNTIME.as_ref().map_err(Clone::clone)
}

fn client() -> Result<&'static reqwest::Client, String> {
    CLIENT.as_ref().map_err(Clone::clone)
}

/// Eagerly initialize the native runtime and HTTP client.
///
/// Returns 0 on success and -1 if initialization panics. This allows the
/// Flutter layer to probe the optional native engine during application
/// startup instead of discovering initialization failures on first request.
#[no_mangle]
pub extern "C" fn pili_http_engine_init() -> i32 {
    match catch_unwind(AssertUnwindSafe(|| {
        runtime()?;
        client()?;
        Ok::<(), String>(())
    })) {
        Ok(Ok(())) => 0,
        Ok(Err(_)) | Err(_) => -1,
    }
}

#[derive(Debug, Deserialize)]
struct RequestSpec {
    method: String,
    url: String,
    #[serde(default)]
    headers: BTreeMap<String, String>,
    #[serde(default)]
    query: Option<Value>,
    #[serde(default)]
    body: Option<Value>,
    #[serde(default = "default_timeout_ms")]
    timeout_ms: u64,
}

fn default_timeout_ms() -> u64 {
    30_000
}

#[derive(Debug, Serialize)]
struct ResponseData {
    status: u16,
    url: String,
    headers: BTreeMap<String, String>,
    body_base64: String,
}

#[derive(Debug, Deserialize)]
struct VideoUrlSpec {
    url: String,
    params: BTreeMap<String, Value>,
    mixin_key: String,
    #[serde(default)]
    headers: BTreeMap<String, String>,
    #[serde(default = "default_timeout_ms")]
    timeout_ms: u64,
    #[serde(default)]
    retry_count: u32,
    #[serde(default)]
    retry_delay_ms: u64,
}

fn execute_video_url(spec: VideoUrlSpec) -> Result<Value, String> {
    if spec.mixin_key.is_empty() {
        return Err("invalid WBI mixin key".to_owned());
    }
    // Dart's WbiSign cache already stores the final mixed key. Rust performs
    // the parameter canonicalization and digest step from that key.
    let mixin_key = spec.mixin_key;

    let mut params = spec
        .params
        .into_iter()
        .filter(|(_, value)| !value.is_null())
        .map(|(key, value)| (key, query_value(&value)))
        .collect::<BTreeMap<_, _>>();
    params.insert("dm_img_str".to_owned(), random_dm_string(16, 64));
    params.insert("dm_cover_img_str".to_owned(), random_dm_string(32, 128));
    params.insert("dm_img_list".to_owned(), "[]".to_owned());
    params.insert(
        "dm_img_inter".to_owned(),
        r#"{"ds":[],"wh":[0,0,0],"of":[0,0,0]}"#.to_owned(),
    );
    params.insert(
        "wts".to_owned(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_err(|error| format!("system clock error: {error}"))?
            .as_secs()
            .to_string(),
    );

    let query = params
        .iter()
        .map(|(key, value)| {
            let value = value
                .chars()
                .filter(|character| !matches!(*character, '!' | '\'' | '(' | ')' | '*'))
                .collect::<String>();
            format!("{}={}", encode_component(key), encode_component(&value))
        })
        .collect::<Vec<_>>()
        .join("&");
    let digest = md5::Md5::digest(format!("{query}{mixin_key}").as_bytes());
    params.insert("w_rid".to_owned(), format!("{digest:x}"));

    let mut headers = HeaderMap::new();
    for (name, value) in spec.headers {
        let name = HeaderName::from_bytes(name.as_bytes())
            .map_err(|error| format!("invalid header name: {error}"))?;
        let value = HeaderValue::from_str(&value)
            .map_err(|error| format!("invalid header value: {error}"))?;
        headers.insert(name, value);
    }

    let url = reqwest::Url::parse(&spec.url).map_err(|error| format!("invalid URL: {error}"))?;
    let http_client = client()?;
    let (status, response_url, set_cookies, body) = runtime()?.block_on(async move {
        let mut retries = 0;
        let response = loop {
            match http_client
                .get(url.clone())
                .headers(headers.clone())
                .query(&params)
                .timeout(Duration::from_millis(spec.timeout_ms.max(1)))
                .send()
                .await
            {
                Ok(response) => break response,
                Err(error)
                    if retries < spec.retry_count && (error.is_connect() || error.is_timeout()) =>
                {
                    retries += 1;
                    tokio::time::sleep(Duration::from_millis(
                        spec.retry_delay_ms.saturating_mul(u64::from(retries)),
                    ))
                    .await;
                }
                Err(error) => return Err(format!("play URL request failed: {error}")),
            }
        };
        let status = response.status().as_u16();
        let response_url = response.url().to_string();
        let set_cookies = response
            .headers()
            .get_all(reqwest::header::SET_COOKIE)
            .iter()
            .filter_map(|value| value.to_str().ok().map(str::to_owned))
            .collect::<Vec<_>>();
        let body = response
            .bytes()
            .await
            .map_err(|error| format!("failed to read play URL response: {error}"))?;
        Ok::<_, String>((status, response_url, set_cookies, body))
    })?;
    let body: Value = serde_json::from_slice(&body)
        .map_err(|error| format!("invalid play URL JSON response: {error}"))?;

    Ok(json!({
        "status": status,
        "url": response_url,
        "set_cookie": set_cookies,
        "body": body,
    }))
}

fn query_value(value: &Value) -> String {
    match value {
        Value::String(value) => value.clone(),
        Value::Bool(value) => value.to_string(),
        Value::Number(value) => value.to_string(),
        _ => value.to_string(),
    }
}

fn encode_component(value: &str) -> String {
    let mut encoded = String::with_capacity(value.len());
    for byte in value.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~') {
            encoded.push(char::from(byte));
        } else {
            encoded.push_str(&format!("%{byte:02X}"));
        }
    }
    encoded
}

fn random_dm_string(min_length: usize, max_length: usize) -> String {
    let mut rng = rand::thread_rng();
    let length = rng.gen_range(min_length..=max_length);
    let bytes = (0..length)
        .map(|_| rng.gen_range(0x26_u8..=0x7e_u8))
        .collect::<Vec<_>>();
    let mut encoded = BASE64.encode(bytes);
    encoded.truncate(encoded.len().saturating_sub(2));
    encoded
}

fn execute(spec: RequestSpec) -> Result<Value, String> {
    let method = Method::from_bytes(spec.method.trim().to_ascii_uppercase().as_bytes())
        .map_err(|e| format!("invalid HTTP method: {e}"))?;
    let mut headers = HeaderMap::new();

    for (name, value) in spec.headers {
        let name = HeaderName::from_bytes(name.as_bytes())
            .map_err(|e| format!("invalid header name: {e}"))?;
        let value =
            HeaderValue::from_str(&value).map_err(|e| format!("invalid header value: {e}"))?;
        headers.insert(name, value);
    }

    let mut request = client()?
        .request(method, &spec.url)
        .headers(headers)
        .timeout(Duration::from_millis(spec.timeout_ms.max(1)));

    if let Some(query) = spec.query {
        request = request.query(&query);
    }
    if let Some(body) = spec.body {
        request = request.json(&body);
    }

    let (status, url, headers, bytes) = runtime()?.block_on(async move {
        let response = request
            .send()
            .await
            .map_err(|e| format!("request failed: {e}"))?;

        let status = response.status().as_u16();
        let url = response.url().to_string();
        let headers = response
            .headers()
            .iter()
            .filter_map(|(name, value)| {
                value
                    .to_str()
                    .ok()
                    .map(|value| (name.to_string(), value.to_owned()))
            })
            .collect();
        let bytes = response
            .bytes()
            .await
            .map_err(|e| format!("failed to read response body: {e}"))?;

        Ok::<_, String>((status, url, headers, bytes))
    })?;

    Ok(serde_json::to_value(ResponseData {
        status,
        url,
        headers,
        body_base64: BASE64.encode(bytes),
    })
    .expect("response serialization cannot fail"))
}

/// Select the first free scroll-danmaku track for a new item.
///
/// Input JSON:
/// `{"tracks":[{"x":120.0,"width":80.0},null],"view_width":1080.0,`
/// `"new_width":140.0,"fixed_velocity":false}`
///
/// Returns the track index, or -1 when no track is available or the input is
/// invalid.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string
/// readable for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn pili_danmaku_select_track(input: *const c_char) -> i32 {
    catch_unwind(AssertUnwindSafe(|| {
        if input.is_null() {
            return -1;
        }
        // SAFETY: the C caller must provide a valid NUL-terminated UTF-8 string.
        let input = unsafe { CStr::from_ptr(input) };
        let Ok(input) = input.to_str() else {
            return -1;
        };
        danmaku::select_scroll_track_json(input).unwrap_or(-1)
    }))
    .unwrap_or(-1)
}

/// Execute one HTTP request.
///
/// Input JSON:
/// {"method":"GET","url":"https://example.com","headers":{},"query":null,
///  "body":null,"timeout_ms":30000}
///
/// Returns a JSON string. The response body is base64 encoded so binary data
/// is preserved without assuming a text encoding. The caller owns the returned
/// pointer and must release it with `pili_http_string_free`.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string
/// readable for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn pili_http_request(input: *const c_char) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        if input.is_null() {
            return json!({"error": "request input is null"}).to_string();
        }

        // SAFETY: the C caller must provide a valid NUL-terminated UTF-8 string.
        let input = unsafe { CStr::from_ptr(input) };
        let input = match input.to_str() {
            Ok(input) => input,
            Err(error) => {
                return json!({"error": format!("input is not UTF-8: {error}")}).to_string()
            }
        };

        let spec = match serde_json::from_str::<RequestSpec>(input) {
            Ok(spec) => spec,
            Err(error) => {
                return json!({"error": format!("invalid request JSON: {error}")}).to_string()
            }
        };

        match execute(spec) {
            Ok(response) => response.to_string(),
            Err(error) => json!({"error": error}).to_string(),
        }
    }))
    .unwrap_or_else(|_| json!({"error": "Rust HTTP engine panicked"}).to_string());

    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid response string\"}").unwrap())
        .into_raw()
}

/// Measure files below a directory, optionally excluding one direct child.
/// Input: {"path":"...","exclude":"..."}; returns {"bytes":N}.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string
/// readable for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn pili_cache_measure(input: *const c_char) -> *mut c_char {
    ffi_json(input, "cache input is null", |input| {
        let spec: resource_cache::MeasureSpec = serde_json::from_str(input)
            .map_err(|error| format!("invalid cache measure JSON: {error}"))?;
        let bytes = resource_cache::measure(&spec.path, spec.exclude.as_deref())?;
        Ok(json!({"bytes": bytes}))
    })
}

/// Clear direct children of a directory, preserving the named child.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string
/// readable for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn pili_cache_clear(input: *const c_char) -> *mut c_char {
    ffi_json(input, "cache input is null", |input| {
        let spec: resource_cache::MeasureSpec = serde_json::from_str(input)
            .map_err(|error| format!("invalid cache clear JSON: {error}"))?;
        resource_cache::clear_children(&spec.path, spec.exclude.as_deref())?;
        Ok(json!({"ok": true}))
    })
}

/// Build the mpv audio filter chain and capped player volume from EQ state.
///
/// Input JSON: {"gains":[0,0,0,0,0,0,0,0,0,0],"volume":1.0}
/// Returns {"filter":"...","player_volume":100.0,"limiter_gain":null}.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_audio_effect_process(input: *const c_char) -> *mut c_char {
    ffi_json(input, "audio effect input is null", audio_engine::process_json)
}

/// Build the playback URI and HLS routing hint using the Rust player core.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_media_process(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player media input is null", player_engine::process_json)
}

/// Apply a playback lifecycle event through the Rust player state machine.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_state_process(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player state input is null", player_engine::process_state_json)
}

/// Apply playback progress policy to a backend position event.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_progress_process(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player progress input is null", player_engine::process_progress_json)
}

/// Coordinate playback heartbeat eligibility and reporting progress.
#[no_mangle]
pub unsafe extern "C" fn pili_player_heartbeat_policy(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player heartbeat input is null", player_engine::process_heartbeat_json)
}

/// Decide player instance acquire/release lifecycle transitions.
#[no_mangle]
pub unsafe extern "C" fn pili_player_lifecycle_process(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player lifecycle input is null", player_engine::process_player_lifecycle_json)
}

/// Resolve repeat behavior after an item completes.
#[no_mangle]
pub unsafe extern "C" fn pili_player_queue_completion(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player queue input is null", player_engine::process_queue_completion_json)
}

/// Classify playback errors in the Rust player policy engine.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_error_policy(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player error input is null", player_engine::process_error_policy_json)
}

fn ffi_json<F>(input: *const c_char, null_error: &str, operation: F) -> *mut c_char
where
    F: FnOnce(&str) -> Result<Value, String>,
{
    let result = catch_unwind(AssertUnwindSafe(|| {
        if input.is_null() {
            return json!({"error": null_error}).to_string();
        }
        // SAFETY: caller provides a valid NUL-terminated UTF-8 string.
        let input = match unsafe { CStr::from_ptr(input) }.to_str() {
            Ok(input) => input,
            Err(error) => {
                return json!({"error": format!("input is not UTF-8: {error}")}).to_string()
            }
        };
        match operation(input) {
            Ok(value) => value.to_string(),
            Err(error) => json!({"error": error}).to_string(),
        }
    }))
    .unwrap_or_else(|_| json!({"error":"Rust cache operation panicked"}).to_string());
    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid cache response\"}").unwrap())
        .into_raw()
}

/// Sign and fetch a Bilibili play URL request.
///
/// The caller provides the endpoint, unsigned query parameters, WBI mixin key
/// and request headers as JSON. The response contains the API JSON body and
/// any Set-Cookie headers. The caller owns the returned pointer and must free
/// it with `pili_http_string_free`.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string
/// readable for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn pili_http_video_url(input: *const c_char) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        if input.is_null() {
            return json!({"error": "video URL input is null"}).to_string();
        }

        // SAFETY: the C caller must provide a valid NUL-terminated UTF-8 string.
        let input = unsafe { CStr::from_ptr(input) };
        let input = match input.to_str() {
            Ok(input) => input,
            Err(error) => {
                return json!({"error": format!("input is not UTF-8: {error}")}).to_string()
            }
        };

        let spec = match serde_json::from_str::<VideoUrlSpec>(input) {
            Ok(spec) => spec,
            Err(error) => {
                return json!({"error": format!("invalid video URL JSON: {error}")}).to_string()
            }
        };

        match execute_video_url(spec) {
            Ok(response) => response.to_string(),
            Err(error) => json!({"error": error}).to_string(),
        }
    }))
    .unwrap_or_else(|_| json!({"error": "Rust video URL request panicked"}).to_string());

    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid video URL response\"}").unwrap())
        .into_raw()
}

/// Start the loopback streaming proxy used by mpv for remote media.
#[no_mangle]
pub extern "C" fn pili_http_proxy_start() -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        match runtime().and_then(|runtime| {
            runtime
                .block_on(stream_proxy::start())
                .map_err(|error| error.to_string())
        }) {
            Ok(endpoint) => serde_json::to_string(&endpoint).unwrap_or_else(|_| {
                json!({"error": "proxy response serialization failed"}).to_string()
            }),
            Err(error) => json!({"error": error}).to_string(),
        }
    }))
    .unwrap_or_else(|_| json!({"error": "Rust video proxy panicked"}).to_string());

    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid proxy response\"}").unwrap())
        .into_raw()
}

/// Stop the loopback streaming proxy.
#[no_mangle]
pub extern "C" fn pili_http_proxy_stop() {
    let _ = catch_unwind(AssertUnwindSafe(stream_proxy::stop));
}

/// Release a string returned by `pili_http_request`, `pili_http_video_url` or
/// `pili_http_proxy_start`.
///
/// # Safety
/// `value` must be null or a pointer previously returned by
/// one of the string-returning functions in this library, and it must not have
/// been freed already.
#[no_mangle]
pub unsafe extern "C" fn pili_http_string_free(value: *mut c_char) {
    if !value.is_null() {
        // SAFETY: guaranteed by this function's caller contract.
        drop(unsafe { CString::from_raw(value) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn request_spec_has_defaults() {
        let spec: RequestSpec =
            serde_json::from_str(r#"{"method":"GET","url":"https://example.com"}"#).unwrap();
        assert_eq!(spec.timeout_ms, 30_000);
        assert!(spec.headers.is_empty());
        assert!(spec.query.is_none());
        assert!(spec.body.is_none());
    }

    #[test]
    fn response_body_is_base64() {
        assert_eq!(BASE64.encode(b"hello"), "aGVsbG8=");
    }
}
