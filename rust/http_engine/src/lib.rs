mod stream_proxy;

use std::{
    collections::BTreeMap,
    ffi::{c_char, CStr, CString},
    panic::{catch_unwind, AssertUnwindSafe},
    time::Duration,
};

use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use once_cell::sync::Lazy;
use reqwest::{
    header::{HeaderMap, HeaderName, HeaderValue},
    Method,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tokio::runtime::Runtime;

static RUNTIME: Lazy<Runtime> = Lazy::new(|| {
    tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()
        .expect("failed to create Tokio runtime")
});

static CLIENT: Lazy<reqwest::Client> = Lazy::new(|| {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(30))
        .pool_idle_timeout(Duration::from_secs(90))
        .pool_max_idle_per_host(8)
        .redirect(reqwest::redirect::Policy::limited(10))
        .build()
        .expect("failed to create reqwest client")
});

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

    let mut request = CLIENT
        .request(method, &spec.url)
        .headers(headers)
        .timeout(Duration::from_millis(spec.timeout_ms.max(1)));

    if let Some(query) = spec.query {
        request = request.query(&query);
    }
    if let Some(body) = spec.body {
        request = request.json(&body);
    }

    let response = RUNTIME
        .block_on(request.send())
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
    let bytes = RUNTIME
        .block_on(response.bytes())
        .map_err(|e| format!("failed to read response body: {e}"))?;

    Ok(serde_json::to_value(ResponseData {
        status,
        url,
        headers,
        body_base64: BASE64.encode(bytes),
    })
    .expect("response serialization cannot fail"))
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

/// Start the loopback streaming proxy used by mpv for remote media.
#[no_mangle]
pub extern "C" fn pili_http_proxy_start() -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        match RUNTIME.block_on(stream_proxy::start()) {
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
    let _ = catch_unwind(AssertUnwindSafe(|| stream_proxy::stop()));
}

/// Release a string returned by `pili_http_request` or `pili_http_proxy_start`.
///
/// # Safety
/// `value` must be null or a pointer previously returned by
/// `pili_http_request`, and it must not have been freed already.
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
