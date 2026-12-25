use std::{
    collections::BTreeMap,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::{LazyLock, Mutex},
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
use reqwest::Url;
use serde::{Deserialize, Serialize};
use tokio::{net::TcpListener, task::JoinHandle};
use uuid::Uuid;

static PROXY: LazyLock<Mutex<Option<ProxyHandle>>> = LazyLock::new(|| Mutex::new(None));
static CLIENT: LazyLock<Result<reqwest::Client, String>> = LazyLock::new(|| {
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

#[derive(Clone)]
struct ProxyState {
    token: String,
}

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

pub fn stop() -> Result<(), String> {
    let mut slot = PROXY.lock().map_err(|_| "proxy lock poisoned")?;
    if let Some(proxy) = slot.take() {
        proxy.task.abort();
    }
    Ok(())
}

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
        let is_last = attempt == UPSTREAM_RETRIES;
        let request = if is_last {
            client
                .request(method.clone(), url.clone())
                .headers(std::mem::take(&mut headers))
        } else {
            client
                .request(method.clone(), url.clone())
                .headers(headers.clone())
        };
        match request.send().await {
            Ok(response) if crate::is_transient_status(response.status().as_u16()) && !is_last => {
                drop(response);
                tokio::time::sleep(crate::retry_delay(250, attempt)).await;
            }
            Ok(response) => {
                upstream = Some(response);
                break;
            }
            Err(_) if !is_last => {
                tokio::time::sleep(crate::retry_delay(250, attempt)).await;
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
            header::CACHE_CONTROL,
            header::EXPIRES,
            header::CONTENT_ENCODING,
        ] {
            if let Some(value) = upstream.headers().get(&name) {
                target.insert(name, value.clone());
            }
        }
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

fn is_blocked_host(host: &str) -> bool {
    let host = host
        .trim_end_matches('.')
        .trim_start_matches('[')
        .trim_end_matches(']');
    host.eq_ignore_ascii_case("localhost")
        || crate::ends_with_ignore_ascii_case(host, ".localhost")
        || crate::ends_with_ignore_ascii_case(host, ".local")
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
