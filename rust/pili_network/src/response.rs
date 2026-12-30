//! Rust 网络层统一响应结构。body 保留原始字节，调用方按 Content-Type 决定如何解码。

use std::collections::BTreeMap;

/// HTTP 响应快照。status 是状态码，url 是最终响应地址，body 是解码前的原始字节。
#[derive(Debug, Clone)]
pub struct Response {
    pub status: u16,
    pub url: String,
    pub headers: BTreeMap<String, String>,
    pub body: Vec<u8>,
}
