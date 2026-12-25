mod danmaku;
mod player_engine;
mod audio_engine;
mod file_resource;
mod resource_cache;
mod stream_proxy;

use std::{
    collections::BTreeMap,
    ffi::{c_char, CStr, CString},
    fmt::Write as FmtWrite,
    panic::{catch_unwind, AssertUnwindSafe},
    ptr,
    sync::LazyLock,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use futures_util::TryStreamExt;
use md5::Digest;
use rand::Rng;
use reqwest::{
    header::{HeaderMap, HeaderName, HeaderValue},
    Method,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::runtime::Runtime;

const MAX_HTTP_RESPONSE_BYTES: usize = 16 * 1024 * 1024;
const MAX_PLAY_URL_RESPONSE_BYTES: usize = 8 * 1024 * 1024;

static RUNTIME: LazyLock<Result<Runtime, String>> = LazyLock::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .max_blocking_threads(8)
        .enable_all()
        .build()
        .map_err(|error| format!("failed to create Tokio runtime: {error}"))
});

static CLIENT: LazyLock<Result<reqwest::Client, String>> = LazyLock::new(|| {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(30))
        // Reclaim unused sockets promptly while keeping a small warm pool for
        // the next API and play URL requests.
        .pool_idle_timeout(Duration::from_secs(30))
        .pool_max_idle_per_host(2)
        .redirect(reqwest::redirect::Policy::limited(10))
        .build()
        .map_err(|error| format!("failed to initialize Rust HTTP client: {error}"))
});

#[derive(Serialize)]
struct ErrorResponse<'a> {
    error: &'a str,
}

fn error_json(error: &str) -> String {
    serde_json::to_string(&ErrorResponse { error })
        .unwrap_or_else(|_| r#"{"error":"error serialization failed"}"#.to_owned())
}

pub(crate) fn starts_with_ignore_ascii_case(value: &str, prefix: &str) -> bool {
    value
        .as_bytes()
        .get(..prefix.len())
        .is_some_and(|head| head.eq_ignore_ascii_case(prefix.as_bytes()))
}

pub(crate) fn ends_with_ignore_ascii_case(value: &str, suffix: &str) -> bool {
    let suffix_len = suffix.len();
    value
        .len()
        .checked_sub(suffix_len)
        .and_then(|start| value.as_bytes().get(start..))
        .is_some_and(|tail| tail.eq_ignore_ascii_case(suffix.as_bytes()))
}

pub(crate) fn contains_ignore_ascii_case(value: &str, needle: &str) -> bool {
    let needle = needle.as_bytes();
    if needle.is_empty() {
        return true;
    }
    value
        .as_bytes()
        .windows(needle.len())
        .any(|window| window.eq_ignore_ascii_case(needle))
}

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
    #[serde(default = "default_retry_count")]
    retry_count: u32,
    #[serde(default = "default_retry_delay_ms")]
    retry_delay_ms: u64,
}

fn default_timeout_ms() -> u64 {
    30_000
}

fn default_retry_count() -> u32 {
    2
}

fn default_retry_delay_ms() -> u64 {
    250
}

pub(crate) fn is_transient_status(status: u16) -> bool {
    matches!(status, 408 | 425 | 429 | 500 | 502 | 503 | 504)
}

pub(crate) fn retry_delay(base_ms: u64, attempt: u32) -> Duration {
    Duration::from_millis(base_ms.saturating_mul(1_u64 << attempt.min(4)).min(4_000))
}

async fn read_response_limited(
    response: reqwest::Response,
    max_bytes: usize,
) -> Result<Vec<u8>, String> {
    if response
        .content_length()
        .is_some_and(|length| length > max_bytes as u64)
    {
        return Err(format!("HTTP response exceeds the {max_bytes}-byte limit"));
    }

    let initial_capacity = response
        .content_length()
        .unwrap_or_default()
        .min(max_bytes.min(64 * 1024) as u64) as usize;
    let mut body = Vec::with_capacity(initial_capacity);
    let mut stream = response.bytes_stream();
    while let Some(chunk) = stream
        .try_next()
        .await
        .map_err(|error| format!("failed to read HTTP response body: {error}"))?
    {
        if body.len().saturating_add(chunk.len()) > max_bytes {
            return Err(format!("HTTP response exceeds the {max_bytes}-byte limit"));
        }
        body.extend_from_slice(&chunk);
    }
    Ok(body)
}

#[derive(Debug, Serialize)]
struct ResponseData {
    status: u16,
    url: String,
    headers: BTreeMap<String, String>,
    body_base64: String,
}

#[derive(Debug)]
struct HttpResponse {
    status: u16,
    url: String,
    headers: BTreeMap<String, String>,
    body: Vec<u8>,
}

#[derive(Debug, Serialize)]
struct HttpResponseMetadata<'a> {
    status: u16,
    url: &'a str,
    headers: &'a BTreeMap<String, String>,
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

    let mut query = String::with_capacity(params.len() * 24);
    for (index, (key, value)) in params.iter().enumerate() {
        if index > 0 {
            query.push('&');
        }
        write_encoded_component(&mut query, key);
        query.push('=');
        write_encoded_filtered_component(&mut query, value);
    }
    let mut hasher = md5::Md5::new();
    hasher.update(query.as_bytes());
    hasher.update(mixin_key.as_bytes());
    let digest = hasher.finalize();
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
        let mut last_error = String::from("play URL request failed");
        let retry_count = spec.retry_count.min(5);
        for attempt in 0..=retry_count {
            let is_last = attempt == retry_count;
            let request_headers = if is_last {
                std::mem::take(&mut headers)
            } else {
                headers.clone()
            };
            let response = http_client
                .get(url.clone())
                .headers(request_headers)
                .query(&params)
                .timeout(Duration::from_millis(spec.timeout_ms.max(1)))
                .send()
                .await;
            let response = match response {
                Ok(response) => response,
                Err(error) => {
                    last_error = format!("play URL request failed: {error}");
                    if !is_last && (error.is_connect() || error.is_timeout()) {
                        tokio::time::sleep(retry_delay(spec.retry_delay_ms, attempt)).await;
                        continue;
                    }
                    return Err(last_error);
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
            let body = match read_response_limited(response, MAX_PLAY_URL_RESPONSE_BYTES).await {
                Ok(body) => body,
                Err(error) => {
                    let oversized = error.contains("exceeds the");
                    last_error = error;
                    if !is_last && !oversized {
                        tokio::time::sleep(retry_delay(spec.retry_delay_ms, attempt)).await;
                        continue;
                    }
                    return Err(last_error);
                }
            };
            if is_transient_status(status) && !is_last {
                tokio::time::sleep(retry_delay(spec.retry_delay_ms, attempt)).await;
                continue;
            }
            return Ok::<_, String>((status, response_url, set_cookies, body));
        }
        Err(last_error)
    })?;
    let body = body.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(&body);
    let body: Value = serde_json::from_slice(body)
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

fn write_encoded_byte(out: &mut String, byte: u8) {
    if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.' | b'~') {
        out.push(char::from(byte));
    } else {
        write!(out, "%{byte:02X}").expect("writing to a String cannot fail");
    }
}

fn write_encoded_component(out: &mut String, value: &str) {
    for byte in value.bytes() {
        write_encoded_byte(out, byte);
    }
}

fn write_encoded_filtered_component(out: &mut String, value: &str) {
    for byte in value.bytes() {
        if matches!(byte, b'!' | b'\'' | b'(' | b')' | b'*') {
            continue;
        }
        write_encoded_byte(out, byte);
    }
}

fn random_dm_string(min_length: usize, max_length: usize) -> String {
    let mut rng = rand::thread_rng();
    let length = rng.gen_range(min_length..=max_length);
    let mut stack_buf = [0_u8; 128];
    let encoded = if length <= stack_buf.len() {
        for byte in &mut stack_buf[..length] {
            *byte = rng.gen_range(0x26_u8..=0x7e_u8);
        }
        BASE64.encode(&stack_buf[..length])
    } else {
        let bytes = (0..length)
            .map(|_| rng.gen_range(0x26_u8..=0x7e_u8))
            .collect::<Vec<_>>();
        BASE64.encode(bytes)
    };
    let mut encoded = encoded;
    encoded.truncate(encoded.len().saturating_sub(2));
    encoded
}

fn parse_method(raw: &str) -> Result<Method, String> {
    let trimmed = raw.trim();
    if trimmed.eq_ignore_ascii_case("GET") {
        Ok(Method::GET)
    } else if trimmed.eq_ignore_ascii_case("POST") {
        Ok(Method::POST)
    } else if trimmed.eq_ignore_ascii_case("PUT") {
        Ok(Method::PUT)
    } else if trimmed.eq_ignore_ascii_case("DELETE") {
        Ok(Method::DELETE)
    } else if trimmed.eq_ignore_ascii_case("HEAD") {
        Ok(Method::HEAD)
    } else if trimmed.eq_ignore_ascii_case("PATCH") {
        Ok(Method::PATCH)
    } else if trimmed.eq_ignore_ascii_case("OPTIONS") {
        Ok(Method::OPTIONS)
    } else {
        Method::from_bytes(trimmed.to_ascii_uppercase().as_bytes())
            .map_err(|e| format!("invalid HTTP method: {e}"))
    }
}

fn execute(spec: RequestSpec) -> Result<HttpResponse, String> {
    let method = parse_method(&spec.method)?;
    let mut headers = HeaderMap::new();

    for (name, value) in spec.headers {
        let name = HeaderName::from_bytes(name.as_bytes())
            .map_err(|e| format!("invalid header name: {e}"))?;
        let value =
            HeaderValue::from_str(&value).map_err(|e| format!("invalid header value: {e}"))?;
        headers.insert(name, value);
    }

    let http_client = client()?;
    let retryable_method = method == Method::GET
        || method == Method::HEAD
        || method == Method::OPTIONS
        || method == Method::PUT
        || method == Method::DELETE;
    let (status, url, headers, bytes) = runtime()?.block_on(async move {
        let mut last_error = String::from("request failed");
        let retry_count = spec.retry_count.min(5);
        for attempt in 0..=retry_count {
            let is_last = attempt == retry_count;
            let request_headers = if is_last {
                std::mem::take(&mut headers)
            } else {
                headers.clone()
            };
            let mut request = http_client
                .request(method.clone(), &spec.url)
                .headers(request_headers)
                .timeout(Duration::from_millis(spec.timeout_ms.max(1)));
            if let Some(query) = spec.query.as_ref() {
                request = request.query(query);
            }
            if let Some(body) = spec.body.as_ref() {
                request = request.json(body);
            }

            let response = match request.send().await {
                Ok(response) => response,
                Err(error) => {
                    last_error = format!("request failed: {error}");
                    if retryable_method
                        && !is_last
                        && (error.is_connect() || error.is_timeout())
                    {
                        tokio::time::sleep(retry_delay(spec.retry_delay_ms, attempt)).await;
                        continue;
                    }
                    return Err(last_error);
                }
            };

            let status = response.status().as_u16();
            if retryable_method && is_transient_status(status) && !is_last {
                drop(response);
                tokio::time::sleep(retry_delay(spec.retry_delay_ms, attempt)).await;
                continue;
            }
            let url = response.url().to_string();
            let response_headers = response
                .headers()
                .iter()
                .filter_map(|(name, value)| {
                    value
                        .to_str()
                        .ok()
                        .map(|value| (name.to_string(), value.to_owned()))
                })
                .collect();
            let bytes = match read_response_limited(response, MAX_HTTP_RESPONSE_BYTES).await {
                Ok(bytes) => bytes,
                Err(error) => {
                    let oversized = error.contains("exceeds the");
                    last_error = error;
                    if retryable_method && !is_last && !oversized {
                        tokio::time::sleep(retry_delay(spec.retry_delay_ms, attempt)).await;
                        continue;
                    }
                    return Err(last_error);
                }
            };
            return Ok::<_, String>((status, url, response_headers, bytes));
        }
        Err(last_error)
    })?;

    Ok(HttpResponse { status, url, headers, body: bytes })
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
            Ok(response) => serde_json::to_string(&ResponseData {
                status: response.status,
                url: response.url,
                headers: response.headers,
                body_base64: BASE64.encode(response.body),
            })
            .expect("response serialization cannot fail"),
            Err(error) => json!({"error": error}).to_string(),
        }
    }))
    .unwrap_or_else(|_| json!({"error": "Rust HTTP engine panicked"}).to_string());

    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid response string\"}").unwrap())
        .into_raw()
}

/// Execute an HTTP request and return a four-byte little-endian metadata size,
/// JSON metadata, then the unencoded response body. `output_len` receives the
/// total allocation size; release the result with `pili_http_bytes_free`.
///
/// # Safety
/// `input` must be readable as a NUL-terminated string and `output_len` must
/// point to writable `usize` storage.
#[no_mangle]
pub unsafe extern "C" fn pili_http_request_binary(
    input: *const c_char,
    output_len: *mut usize,
) -> *mut u8 {
    if output_len.is_null() {
        return ptr::null_mut();
    }
    // SAFETY: output_len is required by the caller contract.
    unsafe { *output_len = 0 };

    let result = catch_unwind(AssertUnwindSafe(|| {
        let result = if input.is_null() {
            Err("request input is null".to_owned())
        } else {
            // SAFETY: the C caller supplies a valid NUL-terminated input.
            let input = unsafe { CStr::from_ptr(input) };
            input
                .to_str()
                .map_err(|error| format!("input is not UTF-8: {error}"))
                .and_then(|input| {
                    serde_json::from_str::<RequestSpec>(input)
                        .map_err(|error| format!("invalid request JSON: {error}"))
                })
                .and_then(execute)
        };

        let (metadata, body) = match result {
            Ok(response) => (
                serde_json::to_vec(&HttpResponseMetadata {
                    status: response.status,
                    url: &response.url,
                    headers: &response.headers,
                })
                .expect("response metadata serialization cannot fail"),
                response.body,
            ),
            Err(error) => (json!({"error": error}).to_string().into_bytes(), Vec::new()),
        };
        let metadata_len = u32::try_from(metadata.len()).ok()?;
        let total_len = 4usize.checked_add(metadata.len())?.checked_add(body.len())?;
        let mut output = Vec::with_capacity(total_len);
        output.extend_from_slice(&metadata_len.to_le_bytes());
        output.extend_from_slice(&metadata);
        output.extend_from_slice(&body);
        let output = output.into_boxed_slice();
        // SAFETY: output_len was checked non-null at entry.
        unsafe { *output_len = output.len() };
        Some(Box::into_raw(output).cast::<u8>())
    }))
    .ok()
    .flatten();

    result.unwrap_or(ptr::null_mut())
}

/// Release a byte buffer returned by `pili_http_request_binary`.
///
/// # Safety
/// `buffer` and `len` must be the pointer and length returned by that function.
#[no_mangle]
pub unsafe extern "C" fn pili_http_bytes_free(buffer: *mut u8, len: usize) {
    if !buffer.is_null() {
        // SAFETY: the caller passes the original pointer and allocation length.
        let slice = ptr::slice_from_raw_parts_mut(buffer, len);
        drop(unsafe { Box::from_raw(slice) });
    }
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

/// Build the playback URI and optionally route network media through the Rust proxy.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_media_plan(input: *const c_char) -> *mut c_char {
    ffi_json(input, "player media input is null", player_engine::plan_json)
}

/// Calculate playback cache options for on-demand and live streams.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_buffer_options(input: *const c_char) -> *mut c_char {
    ffi_json(
        input,
        "player buffer options input is null",
        player_engine::process_buffer_options_json,
    )
}

/// Apply a playback lifecycle event through the Rust player state machine.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_state_process(input: *const c_char) -> *mut c_char {
    ffi_json(
        input,
        "player state input is null",
        player_engine::process_managed_state_json,
    )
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
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_heartbeat_policy(input: *const c_char) -> *mut c_char {
    ffi_json(
        input,
        "player heartbeat input is null",
        player_engine::process_managed_heartbeat_json,
    )
}

/// Synchronize Rust's heartbeat checkpoint after a seek or source change.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_heartbeat_reset(input: *const c_char) -> *mut c_char {
    ffi_json(
        input,
        "player heartbeat reset input is null",
        player_engine::reset_managed_heartbeat_json,
    )
}

/// Decide player instance acquire/release lifecycle transitions.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
#[no_mangle]
pub unsafe extern "C" fn pili_player_lifecycle_process(input: *const c_char) -> *mut c_char {
    ffi_json(
        input,
        "player lifecycle input is null",
        player_engine::process_managed_player_lifecycle_json,
    )
}

/// Resolve repeat behavior after an item completes.
///
/// # Safety
/// `input` must be null or point to a valid NUL-terminated UTF-8 string.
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
            return error_json(null_error);
        }
        // SAFETY: caller provides a valid NUL-terminated UTF-8 string.
        let input = match unsafe { CStr::from_ptr(input) }.to_str() {
            Ok(input) => input,
            Err(error) => return error_json(&format!("input is not UTF-8: {error}")),
        };
        match operation(input) {
            Ok(value) => value.to_string(),
            Err(error) => error_json(&error),
        }
    }))
    .unwrap_or_else(|_| error_json("Rust operation panicked"));
    CString::new(result)
        .unwrap_or_else(|_| CString::new("{\"error\":\"invalid response string\"}").unwrap())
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
