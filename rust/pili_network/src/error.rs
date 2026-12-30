//! 网络层统一错误类型，供 FFI 和上层业务将错误转换为可读信息。

use thiserror::Error;

/// 网络模块统一 Result，避免每个函数重复声明错误类型。
pub type Result<T> = std::result::Result<T, PiliError>;

/// 初始化、请求参数、传输和响应大小相关错误。
#[derive(Debug, Error)]
pub enum PiliError {
    #[error("failed to initialize Tokio runtime: {0}")]
    Runtime(String),
    #[error("failed to initialize HTTP client: {0}")]
    ClientInit(String),
    #[error("invalid HTTP method: {0}")]
    InvalidMethod(String),
    #[error("invalid request URL: {0}")]
    InvalidUrl(String),
    #[error("invalid request header: {0}")]
    InvalidHeader(String),
    #[error("request failed: {0}")]
    Http(#[from] reqwest::Error),
    #[error("response exceeded the {limit}-byte limit")]
    ResponseTooLarge { limit: usize },
}
