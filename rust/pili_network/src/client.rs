//! 通用 HTTP 客户端实现：校验请求参数、设置请求头、执行请求并限制响应体大小。
//! 这里只处理网络传输；账号 Cookie 注入、Flutter 拦截器和 UI 错误提示由调用方负责。

use std::{collections::BTreeMap, time::Duration};

use reqwest::{header::{HeaderMap, HeaderName, HeaderValue}, Method};

use crate::{PiliError, Request, Response, Result};

/// HTTP 客户端配置。默认连接超时 10 秒、请求超时 30 秒，最多保留每个主机 2 条空闲连接。
#[derive(Debug, Clone)]
pub struct ClientBuilder {
    connect_timeout: Duration,
    request_timeout: Duration,
    idle_timeout: Duration,
    max_idle_per_host: usize,
    max_redirects: usize,
}

impl Default for ClientBuilder {
    fn default() -> Self {
        Self {
            connect_timeout: Duration::from_secs(10),
            request_timeout: Duration::from_secs(30),
            idle_timeout: Duration::from_secs(30),
            max_idle_per_host: 2,
            max_redirects: 10,
        }
    }
}

impl ClientBuilder {
    /// 按配置创建 reqwest 客户端及其连接池；客户端创建后应被多个请求复用。
    pub fn build(self) -> Result<NetworkClient> {
        let inner = reqwest::Client::builder()
            .connect_timeout(self.connect_timeout)
            .timeout(self.request_timeout)
            .pool_idle_timeout(self.idle_timeout)
            .pool_max_idle_per_host(self.max_idle_per_host)
            .redirect(reqwest::redirect::Policy::limited(self.max_redirects))
            .build()?;
        Ok(NetworkClient { inner })
    }
}

/// 可克隆的 HTTP 客户端句柄。克隆只共享底层连接池，不会新建一套连接池。
#[derive(Debug, Clone)]
pub struct NetworkClient {
    inner: reqwest::Client,
}

impl NetworkClient {
    /// 执行一次请求。只对幂等/安全方法做有限重试，避免重复提交 POST 等写操作。
    /// 响应体有字节上限，防止接口返回异常大数据导致内存暴涨。
    pub async fn execute(&self, request: Request) -> Result<Response> {
        let method = Method::from_bytes(request.method.trim().to_ascii_uppercase().as_bytes())
            .map_err(|error| PiliError::InvalidMethod(error.to_string()))?;
        let url = reqwest::Url::parse(&request.url)
            .map_err(|error| PiliError::InvalidUrl(error.to_string()))?;
        let mut headers = HeaderMap::new();
        for (name, value) in request.headers {
            let name = HeaderName::from_bytes(name.as_bytes())
                .map_err(|error| PiliError::InvalidHeader(error.to_string()))?;
            let value = HeaderValue::from_str(&value)
                .map_err(|error| PiliError::InvalidHeader(error.to_string()))?;
            headers.insert(name, value);
        }

        let retryable = matches!(
            &method,
            &Method::GET | &Method::HEAD | &Method::OPTIONS | &Method::PUT | &Method::DELETE
        );
        let retries = if retryable { request.options.retry_count.min(5) } else { 0 };
        for attempt in 0..=retries {
            let mut builder = self.inner
                .request(method.clone(), url.clone())
                .headers(headers.clone())
                .timeout(request.options.timeout.max(Duration::from_millis(1)));
            if let Some(query) = request.query.as_ref() {
                builder = builder.query(query);
            }
            if let Some(body) = request.body.as_ref() {
                builder = builder.json(body);
            }

            match self.execute_once(builder, request.options.max_response_bytes).await {
                Ok(response)
                    if retryable && is_transient(response.status) && attempt < retries =>
                {
                    tokio::time::sleep(retry_delay(request.options.retry_delay, attempt)).await;
                }
                Ok(response) => return Ok(response),
                Err(error) => {
                    let should_retry = retryable
                        && attempt < retries
                        && matches!(
                            &error,
                            PiliError::Http(source)
                                if source.is_connect() || source.is_timeout()
                        );
                    if should_retry {
                        tokio::time::sleep(retry_delay(request.options.retry_delay, attempt)).await;
                    } else {
                        return Err(error);
                    }
                }
            }
        }
        unreachable!("request retry loop always returns or retries")
    }

    /// 真正发送一次 HTTP 请求并把流式响应收集到有上限的内存缓冲区。
    /// 大型媒体文件不应走这个接口，应使用专门的流式代理/下载实现。
    async fn execute_once(&self, request: reqwest::RequestBuilder, limit: usize) -> Result<Response> {
        let response = request.send().await?;
        let status = response.status().as_u16();
        let url = response.url().to_string();
        let headers: BTreeMap<String, String> = response
            .headers()
            .iter()
            .filter_map(|(name, value)| value.to_str().ok().map(|value| (name.to_string(), value.to_owned())))
            .collect();
        if response.content_length().is_some_and(|length| length > limit as u64) {
            return Err(PiliError::ResponseTooLarge { limit });
        }
        let mut body = Vec::new();
        let mut stream = response.bytes_stream();
        use futures_util::TryStreamExt;
        while let Some(chunk) = stream.try_next().await? {
            if body.len().saturating_add(chunk.len()) > limit {
                return Err(PiliError::ResponseTooLarge { limit });
            }
            body.extend_from_slice(&chunk);
        }
        Ok(Response {
            status,
            url,
            headers,
            body,
        })
    }
}

fn is_transient(status: u16) -> bool {
    matches!(status, 408 | 425 | 429 | 500 | 502 | 503 | 504)
}

fn retry_delay(base: Duration, attempt: u32) -> Duration {
    base.saturating_mul(1_u32 << attempt.min(4))
        .min(Duration::from_secs(4))
}
