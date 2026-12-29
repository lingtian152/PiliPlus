use std::{collections::BTreeMap, time::Duration};

use serde_json::Value;

#[derive(Debug, Clone)]
pub struct Request {
    pub method: String,
    pub url: String,
    pub headers: BTreeMap<String, String>,
    pub query: Option<Value>,
    pub body: Option<Value>,
    pub options: RequestOptions,
}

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
