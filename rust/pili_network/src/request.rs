//! Rust HTTP 请求的数据结构。它只描述请求，不负责执行网络 I/O。

use std::{collections::BTreeMap, time::Duration};

use serde_json::Value;

/// 一次 HTTP 请求的完整描述。headers/query/body 会在 NetworkClient::execute 中转换为 reqwest 请求。
#[derive(Debug, Clone)]
pub struct Request {
    pub method: String,
    pub url: String,
    pub headers: BTreeMap<String, String>,
    pub query: Option<Value>,
    pub body: Option<Value>,
    pub options: RequestOptions,
}

/// 请求超时、重试次数和响应体内存上限。重试只对可安全重放的方法生效。
#[derive(Debug, Clone)]
pub struct RequestOptions {
    pub timeout: Duration,
    pub retry_count: u32,
    pub retry_delay: Duration,
    pub max_response_bytes: usize,
}

impl Default for RequestOptions {
    fn default() -> Self {
        Self {
            timeout: Duration::from_secs(30),
            retry_count: 2,
            retry_delay: Duration::from_millis(250),
            max_response_bytes: 16 * 1024 * 1024,
        }
    }
}
