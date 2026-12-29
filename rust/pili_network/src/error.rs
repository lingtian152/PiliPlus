use thiserror::Error;

pub type Result<T> = std::result::Result<T, PiliError>;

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
