//! 点播媒体本地 HTTP 代理。
//! mpv 访问本地回环地址时，本模块再向 CDN 请求真实媒体，并转发响应流。
//! 代理只处理 HTTP 请求转发；播放器何时启停代理由上层播放流程决定。

use std::{
    collections::BTreeMap,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::Mutex,
    time::Duration,
};

use axum::{
    body::Body,
    extract::{Path, Query, State},
    http::{header, HeaderMap, Method, Request, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Router,
};
use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use futures_util::TryStreamExt;
use once_cell::sync::Lazy;
use reqwest::Url;
use serde::{Deserialize, Serialize};
use tokio::{net::TcpListener, task::JoinHandle};
use uuid::Uuid;

/// 全进程唯一的代理服务句柄。重复 start 会复用同一个端口和 token。
static PROXY: Lazy<Mutex<Option<ProxyHandle>>> = Lazy::new(|| Mutex::new(None));
/// 全进程共享的上游 HTTP 客户端，复用连接池，避免每个媒体请求都新建客户端。
static CLIENT: Lazy<Result<reqwest::Client, String>> = Lazy::new(|| {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(15))
        // Playback streams stay active; only unused upstream sockets expire.
        .pool_idle_timeout(Duration::from_secs(30))
        .pool_max_idle_per_host(4)
        .redirect(reqwest::redirect::Policy::custom(|attempt| {
            let host = attempt.url().host_str().unwrap_or_default();
            if attempt.previous().len() >= 8 || is_blocked_host(host) {
                attempt.stop()
            } else {
                attempt.follow()
            }
        }))
        .no_gzip()
        .no_brotli()
        .no_deflate()
        .build()
        .map_err(|error| format!("failed to create streaming HTTP client: {error}"))
});

const UPSTREAM_RETRIES: u32 = 2;

fn is_transient_status(status: u16) -> bool {
    matches!(status, 408 | 425 | 429 | 500 | 502 | 503 | 504)
}

#[derive(Clone)]
struct ProxyState {
    token: String,
}

/// 正在运行的代理服务信息；`task` 用于 stop 时终止 axum 服务任务。
struct ProxyHandle {
    port: u16,
    token: String,
    task: JoinHandle<()>,
}

#[derive(Serialize)]
pub struct ProxyEndpoint {
    pub port: u16,
    pub token: String,
}

#[derive(Deserialize)]
struct StreamQuery {
    url: String,
    headers: Option<String>,
}

/// 启动本地代理。若代理已经运行，直接返回现有地址，不重复绑定端口。
/// 返回的 token 是访问校验值，避免其他本地进程随意使用代理。
pub async fn start() -> Result<ProxyEndpoint, String> {
    {
        let slot = PROXY.lock().map_err(|_| "proxy lock poisoned")?;
        if let Some(proxy) = slot.as_ref() {
            return Ok(ProxyEndpoint {
                port: proxy.port,
                token: proxy.token.clone(),
            });
        }
    }

    let listener = TcpListener::bind(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0))
        .await
        .map_err(|error| format!("failed to bind video proxy: {error}"))?;
    let port = listener
        .local_addr()
        .map_err(|error| format!("failed to read proxy address: {error}"))?
        .port();

    let mut slot = PROXY.lock().map_err(|_| "proxy lock poisoned")?;
    if let Some(proxy) = slot.as_ref() {
        return Ok(ProxyEndpoint {
            port: proxy.port,
            token: proxy.token.clone(),
        });
    }
    let token = Uuid::new_v4().to_string();
    let state = ProxyState {
        token: token.clone(),
    };
    let app = Router::new()
        .route("/stream/:token", get(stream_handler).head(stream_handler))
        .with_state(state);
    let task = tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });

    *slot = Some(ProxyHandle {
        port,
        token: token.clone(),
        task,
    });

    Ok(ProxyEndpoint { port, token })
}

/// 停止代理并清除全局句柄。只应在确认不再有媒体流依赖代理时调用。
pub fn stop() -> Result<(), String> {
    let mut slot = PROXY.lock().map_err(|_| "proxy lock poisoned")?;
    if let Some(proxy) = slot.take() {
        proxy.task.abort();
    }
    Ok(())
}

/// 处理 mpv 发来的单条流请求：校验 token 和目标 URL，过滤危险请求头，
/// 保留 Range 等断点/分段请求头，再把 CDN 响应状态、头部和 body 流转发给 mpv。
async fn stream_handler(
    Path(token): Path<String>,
    Query(query): Query<StreamQuery>,
    State(state): State<ProxyState>,
    request: Request<Body>,
) -> Response {
    if token != state.token {
        return StatusCode::NOT_FOUND.into_response();
    }

    let url = match Url::parse(&query.url) {
        Ok(url) if matches!(url.scheme(), "http" | "https") && url.host_str().is_some() => url,
        _ => return (StatusCode::BAD_REQUEST, "invalid upstream URL").into_response(),
    };
    if url.host_str().is_none_or(is_blocked_host) {
        return (
            StatusCode::FORBIDDEN,
            "local upstream addresses are blocked",
        )
            .into_response();
    }

    let mut headers = HeaderMap::new();
    if let Some(encoded) = query.headers {
        let decoded = match BASE64.decode(encoded) {
            Ok(value) => value,
            Err(_) => return (StatusCode::BAD_REQUEST, "invalid headers encoding").into_response(),
        };
        let custom: BTreeMap<String, String> = match serde_json::from_slice(&decoded) {
            Ok(value) => value,
            Err(_) => return (StatusCode::BAD_REQUEST, "invalid headers JSON").into_response(),
        };
        for (name, value) in custom {
            let Ok(name) = name.parse::<header::HeaderName>() else {
                continue;
            };
            if name == header::HOST
                || name == header::CONTENT_LENGTH
                || name == header::CONNECTION
                || name == header::TRANSFER_ENCODING
                || name == header::ACCEPT_ENCODING
            {
                continue;
            }
            if let Ok(value) = value.parse::<header::HeaderValue>() {
                headers.insert(name, value);
            }
        }
    }

    // CDN/中间代理应重新验证资源，避免复用过期的媒体响应；Range 仍保留，
    // 因为 mpv 的分段/拖动播放依赖它。注意：这不等于强制刷新 CDN 边缘节点缓存。
    headers.insert(header::CACHE_CONTROL, "no-cache, no-store, max-age=0".parse().unwrap());
    headers.insert(header::PRAGMA, "no-cache".parse().unwrap());

    for name in [
        header::RANGE,
        header::IF_RANGE,
        header::IF_NONE_MATCH,
        header::IF_MODIFIED_SINCE,
    ] {
        if let Some(value) = request.headers().get(&name) {
            headers.insert(name, value.clone());
        }
    }

    let method = if request.method() == Method::HEAD {
        Method::HEAD
    } else {
        Method::GET
    };

    let is_head = method == Method::HEAD;
    let client = match CLIENT.as_ref() {
        Ok(client) => client,
        Err(_) => return StatusCode::BAD_GATEWAY.into_response(),
    };
    let mut upstream = None;
    for attempt in 0..=UPSTREAM_RETRIES {
        match client
            .request(method.clone(), url.clone())
            .headers(headers.clone())
            .send()
            .await
        {
            Ok(response)
                if is_transient_status(response.status().as_u16())
                    && attempt < UPSTREAM_RETRIES =>
            {
                drop(response);
                tokio::time::sleep(Duration::from_millis(250_u64 << attempt)).await;
            }
            Ok(response) => {
                upstream = Some(response);
                break;
            }
            Err(_) if attempt < UPSTREAM_RETRIES => {
                tokio::time::sleep(Duration::from_millis(250_u64 << attempt)).await;
            }
            Err(_) => break,
        }
    }
    let Some(upstream) = upstream else {
        return StatusCode::BAD_GATEWAY.into_response();
    };

    let status =
        StatusCode::from_u16(upstream.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
    let mut builder = Response::builder().status(status);
    if let Some(target) = builder.headers_mut() {
        for name in [
            header::CONTENT_TYPE,
            header::CONTENT_LENGTH,
            header::CONTENT_RANGE,
            header::ACCEPT_RANGES,
            header::ETAG,
            header::LAST_MODIFIED,
            header::EXPIRES,
            header::CONTENT_ENCODING,
        ] {
            if let Some(value) = upstream.headers().get(&name) {
                target.insert(name, value.clone());
            }
        }
    }

    // 不让播放器/本地 HTTP 缓存持久保存代理响应；播放缓冲仍由 mpv 自己管理。
    if let Some(target) = builder.headers_mut() {
        target.insert(header::CACHE_CONTROL, "no-store, no-cache, must-revalidate".parse().unwrap());
        target.insert(header::PRAGMA, "no-cache".parse().unwrap());
        target.insert(header::EXPIRES, "0".parse().unwrap());
    }

    let body = if is_head || status == StatusCode::NOT_MODIFIED {
        Body::empty()
    } else {
        Body::from_stream(upstream.bytes_stream().map_err(std::io::Error::other))
    };
    builder
        .body(body)
        .unwrap_or_else(|_| StatusCode::BAD_GATEWAY.into_response())
}

/// 判断 IP 是否属于本机、内网或链路本地地址，防止代理被用来访问内网服务。
fn is_private_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            ip.is_private()
                || ip.is_loopback()
                || ip.is_link_local()
                || ip.is_broadcast()
                || ip.is_unspecified()
                || ip.octets()[0] == 0
        }
        IpAddr::V6(ip) => {
            ip.is_loopback()
                || ip.is_unspecified()
                || ip.is_unique_local()
                || ip.is_unicast_link_local()
                || ip
                    .to_ipv4_mapped()
                    .is_some_and(|v4| is_private_ip(IpAddr::V4(v4)))
        }
    }
}

/// 拒绝 localhost、.local 和私有 IP 主机名；与上面的 IP 检查一起用于防 SSRF。
fn is_blocked_host(host: &str) -> bool {
    let host = host
        .trim_end_matches('.')
        .trim_start_matches('[')
        .trim_end_matches(']');
    host.eq_ignore_ascii_case("localhost")
        || host.to_ascii_lowercase().ends_with(".localhost")
        || host.to_ascii_lowercase().ends_with(".local")
        || host.parse::<IpAddr>().is_ok_and(is_private_ip)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_private_and_loopback_ip_literals() {
        for address in [
            "127.0.0.1",
            "10.0.0.1",
            "172.16.0.1",
            "192.168.1.1",
            "169.254.1.1",
            "::1",
            "fc00::1",
        ] {
            assert!(is_private_ip(address.parse().unwrap()), "{address}");
        }
    }

    #[test]
    fn allows_public_ip_literals() {
        for address in ["1.1.1.1", "8.8.8.8", "2606:4700:4700::1111"] {
            assert!(!is_private_ip(address.parse().unwrap()), "{address}");
        }
    }
}
