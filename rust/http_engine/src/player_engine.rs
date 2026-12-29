//! 播放器相关的“决策层”。这里不直接创建或销毁 mpv/Flutter 播放器实例，
//! 而是把 Dart 传来的播放事件和配置转换成明确的策略结果，再交还 Dart 执行。
//! 这样可以把状态判断集中在 Rust，同时让 Flutter 继续负责 UI、计时器和原生播放器调用。

use std::{
    collections::BTreeMap,
    sync::Mutex,
};

use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use once_cell::sync::Lazy;
use serde::{Deserialize, Serialize};

/// Owns the native player reference count. Flutter mirrors the returned count
/// for UI and platform lifecycle checks, while Rust decides when the shared
/// player instance has reached its final release.
/// Rust 侧共享播放器状态。
/// `player_count` 是播放器持有者数量；归零表示最后一个页面/组件已释放引用。
/// `status` 保存最近一次播放状态；`heart_duration` 保存心跳/进度策略使用的时长。
struct PlayerManager {
    player_count: u32,
    status: String,
    heart_duration: i64,
}

impl Default for PlayerManager {
    fn default() -> Self {
        Self {
            player_count: 0,
            status: default_status(),
            heart_duration: 0,
        }
    }
}

static PLAYER_MANAGER: Lazy<Mutex<PlayerManager>> =
    Lazy::new(|| Mutex::new(PlayerManager::default()));

#[derive(Debug, Deserialize)]
/// Dart 传入的媒体源配置（JSON 反序列化后的结构）。
/// `video` 是视频流地址；`audio` 是可选的独立音频流地址。
/// `only_play_audio` 决定最终只交给 mpv 音频地址；`use_proxy` 请求走本地代理。
/// `is_live` 用来避免对直播流套用点播代理；`headers` 是请求上游时需要的 HTTP 请求头。
pub struct PlaybackMediaSpec {
    video: String,
    #[serde(default)]
    audio: Option<String>,
    #[serde(default)]
    only_play_audio: bool,
    #[serde(default)]
    use_proxy: bool,
    #[serde(default)]
    is_live: bool,
    #[serde(default)]
    headers: BTreeMap<String, String>,
}

#[derive(Debug, Serialize, PartialEq)]
/// Rust 生成的最终播放地址，以及地址是否属于 HLS（m3u8）流。
/// Dart 收到后再把 `uri` 交给播放器，并按 `is_hls` 选择对应播放处理。
pub struct PlaybackMediaResult {
    pub uri: String,
    pub is_hls: bool,
}

/// 判断地址是否为 HLS。除了检查路径后缀，也检查 query 参数，
/// 因为部分 CDN 会把 `.m3u8` 放在 URL 参数里。
fn is_hls(url: &str) -> bool {
    let clean_url = url.split('#').next().unwrap_or(url);
    let lower = clean_url.to_ascii_lowercase().replace("%2e", ".");
    let path = lower.split('?').next().unwrap_or(&lower);
    if path.ends_with(".m3u8") {
        return true;
    }

    reqwest::Url::parse(clean_url)
        .ok()
        .and_then(|parsed| {
            parsed.query().map(|query| {
                parsed
                    .query_pairs()
                    .any(|(key, value)| format!("{key}={value}").to_ascii_lowercase().contains(".m3u8"))
                    || query.to_ascii_lowercase().contains("%2em3u8")
            })
        })
        .unwrap_or_else(|| lower.contains(".m3u8"))
}

/// Normalize HTTP URLs for mpv, which is stricter than browsers about raw
/// spaces, Unicode path characters and malformed escape sequences. Local file
/// paths stay untouched.
fn normalize_media_url(value: &str) -> Result<String, String> {
    let value = value.trim();
    if value.is_empty() {
        return Err("media URL is empty".to_owned());
    }

    let lower = value.to_ascii_lowercase();
    if !lower.starts_with("http://") && !lower.starts_with("https://") {
        // Local files and supported non-HTTP live protocols are passed through.
        return Ok(value.to_owned());
    }

    let url = reqwest::Url::parse(value)
        .map_err(|error| format!("invalid media URL: {error}"))?;
    if !matches!(url.scheme(), "http" | "https") || url.host_str().is_none() {
        return Err("media URL must use HTTP(S) and include a host".to_owned());
    }
    if !url.username().is_empty() || url.password().is_some() {
        return Err("media URL must not contain embedded credentials".to_owned());
    }
    Ok(url.to_string())
}

#[derive(Clone, Debug)]
struct ProxyEndpoint {
    port: u16,
    token: String,
}

/// 把真实媒体地址包装成 Rust 本地代理地址，并把请求头编码进 query。
/// 本地代理随后会代替 mpv 请求 CDN，以便统一处理请求头和流式转发。
fn proxy_url(
    url: &str,
    headers: &BTreeMap<String, String>,
    endpoint: &ProxyEndpoint,
) -> Result<String, String> {
    let headers_json = serde_json::to_vec(headers)
        .map_err(|error| format!("failed to serialize media headers: {error}"))?;
    let encoded_headers = BASE64.encode(headers_json);
    let mut proxy = reqwest::Url::parse(&format!(
        "http://127.0.0.1:{}/stream/{}",
        endpoint.port, endpoint.token
    ))
    .map_err(|error| format!("invalid loopback proxy endpoint: {error}"))?;
    proxy
        .query_pairs_mut()
        .append_pair("url", url)
        .append_pair("headers", &encoded_headers);
    Ok(proxy.to_string())
}

/// 组合最终播放 URI：必要时接入本地代理；如果视频和音频分离，
/// 则生成 mpv EDL 地址，让 mpv 同时读取两条流。纯音频模式只返回音频流。
fn combine(
    spec: PlaybackMediaSpec,
    endpoint: Option<&ProxyEndpoint>,
) -> Result<PlaybackMediaResult, String> {
    let video_source = normalize_media_url(&spec.video)?;
    let audio_source = spec.audio.map(|audio| normalize_media_url(&audio)).transpose()?;
    let should_proxy = spec.use_proxy && !spec.is_live && !is_hls(&video_source);
    let (video, audio) = if should_proxy {
        let endpoint = endpoint.ok_or_else(|| "Rust streaming proxy is unavailable".to_owned())?;
        let has_audio = audio_source.as_deref().is_some_and(|audio| !audio.is_empty());
        let video = if !spec.only_play_audio || !has_audio {
            proxy_url(&video_source, &spec.headers, endpoint)?
        } else {
            video_source
        };
        let audio = match audio_source.filter(|audio| !audio.is_empty()) {
            Some(audio) => Some(proxy_url(&audio, &spec.headers, endpoint)?),
            None => None,
        };
        (video, audio)
    } else {
        (video_source, audio_source)
    };

    let uri = match audio.as_deref() {
        Some(audio) if !audio.is_empty() && spec.only_play_audio => audio.to_owned(),
        Some(audio) if !audio.is_empty() => {
            // mpv EDL length prefixes count UTF-8 bytes, not UTF-16 code units.
            let video_len = video.len();
            let audio_len = audio.len();
            format!(
                "edl://!no_chapters;%{video_len}%{};!new_stream;!no_chapters;%{audio_len}%{audio}",
                video
            )
        }
        _ => video,
    };
    let hls = is_hls(&uri);
    Ok(PlaybackMediaResult { uri, is_hls: hls })
}

pub fn process_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackMediaSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback media JSON: {error}"))?;
    let result = combine(spec, None)?;
    serde_json::to_value(result)
        .map_err(|error| format!("playback media serialization failed: {error}"))
}

/// Build a media URI and apply the optional loopback proxy route in Rust.
/// Dart 调用的媒体规划入口。需要代理时先确保 Rust 本地代理已启动，
/// 再调用 `combine` 生成最终 URI。这里只规划地址，不启动/销毁 mpv。
pub fn plan_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackMediaSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback media JSON: {error}"))?;
    let should_proxy = spec.use_proxy && !spec.is_live && !is_hls(&spec.video);
    let endpoint = if should_proxy {
        let runtime = super::runtime()?;
        let endpoint = runtime
            .block_on(super::stream_proxy::start())
            .map_err(|error| format!("failed to start Rust streaming proxy: {error}"))?;
        Some(ProxyEndpoint {
            port: endpoint.port,
            token: endpoint.token,
        })
    } else {
        None
    };
    let result = combine(spec, endpoint.as_ref())?;
    serde_json::to_value(result)
        .map_err(|error| format!("playback media serialization failed: {error}"))
}

#[derive(Debug, Deserialize)]
/// mpv 缓存参数的输入。容量单位是 MB，时长单位是秒。
/// 点播和直播分别有自己的缓存设置；`audio_only` 会限制最大缓存，减少纯音频占用。
struct BufferOptionsSpec {
    #[serde(default)]
    is_live: bool,
    #[serde(default)]
    audio_only: bool,
    buffer_size_mb: f64,
    buffer_secs: f64,
    #[serde(default = "default_playback_speed")]
    playback_speed: f64,
    #[serde(default)]
    live_buffer_size_mb: f64,
    #[serde(default)]
    live_buffer_secs: f64,
}

fn default_playback_speed() -> f64 {
    1.0
}

/// Calculate the mpv demuxer cache options for on-demand and live media.
/// 根据用户设置计算 mpv 的 demuxer/cache 参数，返回 JSON 键值表给 Dart 设置。
/// 这里仅计算配置，不会直接修改播放器。
pub fn process_buffer_options_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: BufferOptionsSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid player buffer options JSON: {error}"))?;
    let max_size_mb = if spec.audio_only { 16.0 } else { 256.0 };
    let buffer_size_mb = bounded_size_mb(spec.buffer_size_mb, 4.0, max_size_mb);
    let playback_speed = if spec.playback_speed.is_finite() && spec.playback_speed > 0.0 {
        spec.playback_speed.clamp(0.25, 4.0)
    } else {
        1.0
    };
    let mut options = BTreeMap::from([
        ("cache".to_owned(), "yes".to_owned()),
        ("demuxer-max-back-bytes".to_owned(), "0".to_owned()),
    ]);

    if spec.is_live {
        let max_live_size_mb = if spec.audio_only { 16.0 } else { 512.0 };
        let requested_live_size = if spec.live_buffer_size_mb.is_finite()
            && spec.live_buffer_size_mb > 0.0
        {
            spec.live_buffer_size_mb
        } else {
            buffer_size_mb * 2.0
        };
        let size_mb = bounded_size_mb(
            requested_live_size,
            (buffer_size_mb * 2.0).min(max_live_size_mb),
            max_live_size_mb,
        );
        options.insert(
            "demuxer-max-bytes".to_owned(),
            mb_to_bytes(size_mb),
        );
        if spec.live_buffer_secs.is_finite() && spec.live_buffer_secs > 0.0 {
            options.insert(
                "cache-secs".to_owned(),
                format!("{:.3}", spec.live_buffer_secs.min(600.0)),
            );
            options.insert(
                "demuxer-hysteresis-secs".to_owned(),
                format!("{:.3}", (spec.live_buffer_secs.min(600.0)) / 1.5),
            );
        }
    } else {
        let buffer_seconds = if spec.buffer_secs.is_finite() && spec.buffer_secs >= 0.0 {
            spec.buffer_secs.min(600.0)
        } else {
            16.0
        };
        let seconds = (buffer_seconds * playback_speed).min(600.0);
        let size_bytes = mb_to_bytes(buffer_size_mb);
        options.insert("cache-secs".to_owned(), format!("{seconds:.3}"));
        options.insert(
            "demuxer-hysteresis-secs".to_owned(),
            format!("{:.3}", seconds / 1.5),
        );
        options.insert("demuxer-max-bytes".to_owned(), size_bytes.clone());
        let back_bytes = if spec.audio_only {
            ((buffer_size_mb * 1_048_576.0 / 4.0).round() as u64).to_string()
        } else {
            size_bytes.clone()
        };
        options.insert("demuxer-max-back-bytes".to_owned(), back_bytes);
    }

    serde_json::to_value(options)
        .map_err(|error| format!("player buffer options serialization failed: {error}"))
}

fn bounded_size_mb(value: f64, default: f64, maximum: f64) -> f64 {
    if value.is_finite() && value > 0.0 {
        value.clamp(1.0, maximum)
    } else {
        default.clamp(1.0, maximum)
    }
}

fn mb_to_bytes(size_mb: f64) -> String {
    ((size_mb * 1_048_576.0).round() as u64).to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn media_spec(video: &str, audio: Option<&str>) -> PlaybackMediaSpec {
        PlaybackMediaSpec {
            video: video.into(),
            audio: audio.map(str::to_owned),
            only_play_audio: false,
            use_proxy: false,
            is_live: false,
            headers: BTreeMap::new(),
        }
    }

    #[test]
    fn returns_video_when_audio_is_missing() {
        let result = combine(media_spec("https://cdn.example/video.m3u8", None), None).unwrap();
        assert_eq!(result.uri, "https://cdn.example/video.m3u8");
        assert!(result.is_hls);
    }

    #[test]
    fn audio_only_uses_audio_url() {
        let mut spec = media_spec("video", Some("https://cdn.example/audio.m4a"));
        spec.only_play_audio = true;
        let result = combine(spec, None).unwrap();
        assert_eq!(result.uri, "https://cdn.example/audio.m4a");
        assert!(!result.is_hls);
    }

    #[test]
    fn builds_edl_with_utf8_byte_lengths() {
        let result = combine(media_spec("文件.mp4", Some("音频.m4a")), None).unwrap();
        assert_eq!(
            result.uri,
            "edl://!no_chapters;%10%文件.mp4;!new_stream;!no_chapters;%10%音频.m4a"
        );
    }

    #[test]
    fn builds_edl_with_utf8_byte_lengths_for_urls() {
        let video = "https://例子.test/video,part;1.m4s";
        let audio = "https://例子.test/audio,part;1.m4s";
        let result = combine(media_spec(video, Some(audio)), None).unwrap();
        assert_eq!(
            result.uri,
            format!(
                "edl://!no_chapters;%{}%{};!new_stream;!no_chapters;%{}%{}",
                video.len(),
                video,
                audio.len(),
                audio
            )
        );
    }

    #[test]
    fn rejects_malformed_http_media_urls() {
        let result = combine(media_spec("https://[invalid", None), None);
        assert!(result.is_err());
    }

    #[test]
    fn detects_hls_in_query_string() {
        assert!(is_hls("https://cdn.example/play?format=.m3u8"));
        assert!(!is_hls("https://cdn.example/video.mp4"));
    }

    #[test]
    fn proxy_plan_routes_both_dash_streams_through_one_endpoint() {
        let mut spec = media_spec(
            "https://cdn.example/video.m4s",
            Some("https://cdn.example/audio.m4s"),
        );
        spec.use_proxy = true;
        spec.headers.insert("referer".into(), "https://www.example/".into());
        let endpoint = ProxyEndpoint {
            port: 4321,
            token: "test-token".into(),
        };

        let result = combine(spec, Some(&endpoint)).unwrap();
        assert_eq!(
            result
                .uri
                .matches("127.0.0.1:4321/stream/test-token")
                .count(),
            2
        );
        assert!(result.uri.contains("url=https%3A%2F%2Fcdn.example%2Fvideo.m4s"));
        assert!(result.uri.contains("url=https%3A%2F%2Fcdn.example%2Faudio.m4s"));
    }

    #[test]
    fn proxy_plan_keeps_live_and_hls_media_direct() {
        let mut hls = media_spec("https://cdn.example/live.m3u8", None);
        hls.use_proxy = true;
        assert_eq!(
            combine(hls, None).unwrap().uri,
            "https://cdn.example/live.m3u8"
        );

        let mut live = media_spec("https://cdn.example/live.m4s", None);
        live.use_proxy = true;
        live.is_live = true;
        assert_eq!(
            combine(live, None).unwrap().uri,
            "https://cdn.example/live.m4s"
        );
    }

    #[test]
    fn audio_only_proxy_plan_does_not_proxy_unused_video() {
        let mut spec = media_spec(
            "https://cdn.example/video.m4s",
            Some("https://cdn.example/audio.m4s"),
        );
        spec.only_play_audio = true;
        spec.use_proxy = true;
        let endpoint = ProxyEndpoint {
            port: 4321,
            token: "test-token".into(),
        };

        let result = combine(spec, Some(&endpoint)).unwrap();
        assert!(result.uri.contains("url=https%3A%2F%2Fcdn.example%2Faudio.m4s"));
        assert!(!result.uri.contains("url=https%3A%2F%2Fcdn.example%2Fvideo.m4s"));
    }
}

#[derive(Debug, Deserialize)]
/// 播放状态转换输入：当前状态 + Dart 收到的事件。
/// 事件支持 play、pause、complete、toggle。
pub struct PlaybackStateEvent {
    #[serde(default = "default_status")]
    status: String,
    event: String,
}

fn default_status() -> String {
    "paused".to_owned()
}

/// Apply a player lifecycle event to the deterministic playback state machine.
/// 把播放事件转换成新状态。Dart 负责接收结果并更新播放器/UI。
pub fn process_state_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackStateEvent = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback state JSON: {error}"))?;
    process_state_event(&spec)
}

fn process_state_event(spec: &PlaybackStateEvent) -> Result<serde_json::Value, String> {
    let status = match spec.event.as_str() {
        "play" => "playing",
        "pause" => "paused",
        "complete" => "completed",
        "toggle" => if spec.status == "playing" { "paused" } else { "playing" },
        other => return Err(format!("unsupported playback event: {other}")),
    };
    Ok(serde_json::json!({"status": status}))
}


#[cfg(test)]
mod state_tests {
    use super::*;

    #[test]
    fn play_event_enters_playing_state() {
        let value = process_state_json(r#"{"status":"paused","event":"play"}"#).unwrap();
        assert_eq!(value["status"], "playing");
    }

    #[test]
    fn pause_event_enters_paused_state() {
        let value = process_state_json(r#"{"status":"playing","event":"pause"}"#).unwrap();
        assert_eq!(value["status"], "paused");
    }

    #[test]
    fn completion_event_is_preserved() {
        let value = process_state_json(r#"{"status":"playing","event":"complete"}"#).unwrap();
        assert_eq!(value["status"], "completed");
    }

    #[test]
    fn unsupported_event_is_rejected() {
        assert!(process_state_json(r#"{"status":"paused","event":"unknown"}"#).is_err());
    }
}


#[derive(Debug, Deserialize)]
/// 播放错误分类所需上下文。Rust 只判断“应该采取哪种策略”，
/// 例如是否尝试代理、是否刷新直播；实际重试和定时操作仍由 Dart 执行。
pub struct PlaybackErrorSpec {
    event: String,
    #[serde(default)]
    is_live: bool,
    #[serde(default)]
    is_network: bool,
    #[serde(default)]
    is_hls: bool,
    #[serde(default)]
    proxy_fallback: bool,
    #[serde(default)]
    proxy_fallback_pending: bool,
    #[serde(default)]
    rust_available: bool,
}

fn starts_with_any(value: &str, prefixes: &[&str]) -> bool {
    prefixes.iter().any(|prefix| value.starts_with(prefix))
}

/// Centralizes playback error classification; Dart retains timer and backend actions.
/// 对 mpv 错误文本做分类，输出重试/刷新建议，不在这里发起网络请求。
pub fn process_error_policy_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackErrorSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback error JSON: {error}"))?;
    let remote_open_failure = starts_with_any(
        &spec.event,
        &["Failed to open https://", "Can not open external file https://"],
    );
    let stream_read_failure = spec.event.starts_with("tcp: ffurl_read returned ");
    let proxy_open_failure = starts_with_any(
        &spec.event,
        &[
            "Failed to open http://127.0.0.1:",
            "Can not open external file http://127.0.0.1:",
        ],
    );
    let event_lower = spec.event.to_ascii_lowercase();
    // CDN 签名 URL 过期时常见为 403/404/410。此类错误优先重新请求 playurl，
    // 不要只对同一条过期地址无限重试或盲目切换代理。
    let expired_cdn_url = ["403", "404", "410"].iter().any(|status| {
        event_lower.contains(status)
            && (event_lower.contains("http")
                || event_lower.contains("forbidden")
                || event_lower.contains("not found"))
    });
    let refresh_live = spec.is_live && (remote_open_failure || stream_read_failure);
    let retry_with_proxy = !spec.is_live
        && spec.is_network
        && !spec.is_hls
        && !spec.proxy_fallback
        && !spec.proxy_fallback_pending
        && spec.rust_available
        && (remote_open_failure || stream_read_failure);
    let refresh = remote_open_failure || stream_read_failure || proxy_open_failure || expired_cdn_url;
    Ok(serde_json::json!({
        "retry_with_proxy": retry_with_proxy,
        "proxy_open_failure": proxy_open_failure,
        "refresh_live": refresh_live,
        "refresh_cdn": expired_cdn_url,
        "refresh": refresh,
    }))
}

#[cfg(test)]
mod error_policy_tests {
    use super::*;

    fn policy(event: &str, is_live: bool, is_network: bool, is_hls: bool) -> serde_json::Value {
        let input = serde_json::json!({
            "event": event,
            "is_live": is_live,
            "is_network": is_network,
            "is_hls": is_hls,
            "rust_available": true
        });
        process_error_policy_json(&input.to_string()).unwrap()
    }

    #[test]
    fn retries_remote_network_failures_through_proxy() {
        let result = policy("Failed to open https://cdn.example/video", false, true, false);
        assert_eq!(result["retry_with_proxy"], true);
    }

    #[test]
    fn does_not_proxy_hls_or_file_sources() {
        assert_eq!(policy("Failed to open https://cdn.example/video", false, true, true)["retry_with_proxy"], false);
        assert_eq!(policy("Failed to open https://cdn.example/video", false, false, false)["retry_with_proxy"], false);
    }

    #[test]
    fn live_failures_schedule_refresh_instead_of_proxy() {
        let result = policy("tcp: ffurl_read returned -1", true, true, false);
        assert_eq!(result["refresh_live"], true);
        assert_eq!(result["retry_with_proxy"], false);
    }

    #[test]
    fn recognizes_proxy_open_failure() {
        let result = policy("Failed to open http://127.0.0.1:1234/media", false, true, false);
        assert_eq!(result["proxy_open_failure"], true);
        assert_eq!(result["refresh"], true);
    }

    #[test]
    fn refreshes_expired_cdn_urls_instead_of_reusing_them() {
        let result = policy("HTTP error 403: Forbidden", false, true, false);
        assert_eq!(result["refresh_cdn"], true);
        assert_eq!(result["refresh"], true);
        assert_eq!(result["retry_with_proxy"], false);
    }

    #[test]
    fn does_not_retry_when_proxy_fallback_is_already_active() {
        let input = serde_json::json!({
            "event": "Failed to open https://cdn.example/video",
            "is_live": false,
            "is_network": true,
            "is_hls": false,
            "proxy_fallback": true,
            "rust_available": true
        });
        let result = process_error_policy_json(&input.to_string()).unwrap();
        assert_eq!(result["retry_with_proxy"], false);
    }
}


#[derive(Debug, Deserialize)]
/// 进度事件输入。`position_milliseconds` 是播放器当前进度，
/// `previous_seconds` 用于判断是否跨过整秒边界，避免每一帧都触发昂贵操作。
struct PlaybackProgressSpec {
    previous_seconds: i64,
    position_milliseconds: i64,
    #[serde(default)]
    is_playing: bool,
}

/// Decide which progress side effects should run for a backend position event.
pub fn process_progress_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackProgressSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback progress JSON: {error}"))?;
    let position_milliseconds = spec.position_milliseconds.max(0);
    let position_seconds = position_milliseconds / 1000;
    let changed = position_seconds != spec.previous_seconds;
    Ok(serde_json::json!({
        "position_seconds": position_seconds,
        "changed": changed,
        "update_state_at_zero": changed && position_seconds == 0 && spec.is_playing,
        "heartbeat_seconds": if changed { Some(position_seconds) } else { None },
    }))
}

#[cfg(test)]
mod progress_policy_tests {
    use super::*;

    fn progress(previous: i64, milliseconds: i64, playing: bool) -> serde_json::Value {
        let input = serde_json::json!({
            "previous_seconds": previous,
            "position_milliseconds": milliseconds,
            "is_playing": playing
        });
        process_progress_json(&input.to_string()).unwrap()
    }

    #[test]
    fn emits_progress_only_when_whole_second_changes() {
        assert_eq!(progress(3, 3_999, true)["changed"], false);
        assert_eq!(progress(3, 4_000, true)["heartbeat_seconds"], 4);
    }

    #[test]
    fn resets_progress_to_zero_while_playing() {
        let result = progress(12, 0, true);
        assert_eq!(result["update_state_at_zero"], true);
        assert_eq!(result["heartbeat_seconds"], 0);
    }

    #[test]
    fn does_not_emit_zero_reset_side_effect_when_paused() {
        assert_eq!(progress(12, 0, false)["update_state_at_zero"], false);
    }

    #[test]
    fn clamps_negative_backend_positions_to_zero() {
        assert_eq!(progress(12, -500, true)["position_seconds"], 0);
    }
}


#[derive(Debug, Deserialize)]
/// 心跳策略输入：播放状态、当前进度、时长和上次心跳位置。
/// 具体字段及策略输出由下方处理函数解释。
struct HeartbeatPolicySpec {
    progress: i64,
    previous_progress: i64,
    #[serde(default)]
    event: String,
    #[serde(default)]
    is_live: bool,
    #[serde(default)]
    enabled: bool,
    #[serde(default)]
    is_paused: bool,
    #[serde(default)]
    is_manual: bool,
    #[serde(default)]
    is_completed: bool,
    #[serde(default)]
    near_end: bool,
}

/// Coordinate heartbeat eligibility, throttling and completion reporting.
pub fn process_heartbeat_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: HeartbeatPolicySpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid heartbeat policy JSON: {error}"))?;
    Ok(process_heartbeat_spec(&spec))
}

fn process_heartbeat_spec(spec: &HeartbeatPolicySpec) -> serde_json::Value {
    let completed = spec.event == "completed";
    let eligible = !spec.is_live
        && spec.enabled
        && (spec.is_manual || !spec.is_paused)
        && (spec.progress != 0 || completed);
    let should_send = if !eligible {
        false
    } else if completed {
        true
    } else {
        let threshold = if spec.event == "status" { 2 } else { 5 };
        spec.progress - spec.previous_progress >= threshold
    };
    let report_progress = if completed && spec.is_completed && spec.near_end {
        -1
    } else {
        spec.progress
    };
    serde_json::json!({
        "should_send": should_send,
        "next_progress": if should_send && !completed { spec.progress } else { spec.previous_progress },
        "report_progress": report_progress,
    })
}

#[derive(Debug, Deserialize)]
/// 当前项目播放完成后的队列策略输入，例如是否循环播放。
struct QueueCompletionSpec {
    repeat_mode: u8,
}

/// Resolve end-of-item behavior. Queue item selection remains with the page
/// that owns the playlist; Rust decides only the deterministic repeat policy.
pub fn process_queue_completion_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: QueueCompletionSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid queue completion JSON: {error}"))?;
    let action = match spec.repeat_mode {
        0 => "pause",
        1 => "stop",
        2 => "replay",
        3 => "wrap",
        4 => "related",
        _ => return Err("unknown playback repeat mode".to_owned()),
    };
    Ok(serde_json::json!({ "action": action }))
}

#[cfg(test)]
mod coordination_policy_tests {
    use super::*;

    #[test]
    fn heartbeat_uses_five_second_playing_threshold() {
        let input = serde_json::json!({
            "progress": 10, "previous_progress": 5, "event": "playing",
            "enabled": true
        });
        assert_eq!(process_heartbeat_json(&input.to_string()).unwrap()["should_send"], true);
    }

    #[test]
    fn heartbeat_uses_two_second_status_threshold_and_respects_pause() {
        let mut input = serde_json::json!({
            "progress": 6, "previous_progress": 4, "event": "status",
            "enabled": true
        });
        assert_eq!(process_heartbeat_json(&input.to_string()).unwrap()["should_send"], true);
        input["is_paused"] = serde_json::Value::Bool(true);
        assert_eq!(process_heartbeat_json(&input.to_string()).unwrap()["should_send"], false);
    }

    #[test]
    fn heartbeat_skips_live_disabled_and_zero_progress() {
        for patch in [
            serde_json::json!({"is_live": true}),
            serde_json::json!({"enabled": false}),
            serde_json::json!({"progress": 0}),
        ] {
            let mut input = serde_json::json!({
                "progress": 0, "previous_progress": 0, "enabled": true
            });
            for (key, value) in patch.as_object().unwrap() {
                input[key] = value.clone();
            }
            assert_eq!(process_heartbeat_json(&input.to_string()).unwrap()["should_send"], false);
        }
    }

    #[test]
    fn completion_reports_minus_one_only_near_the_end() {
        let input = serde_json::json!({
            "progress": 98, "previous_progress": 95, "event": "completed",
            "enabled": true, "is_completed": true, "near_end": true
        });
        assert_eq!(process_heartbeat_json(&input.to_string()).unwrap()["report_progress"], -1);
    }

    #[test]
    fn repeat_mode_resolves_end_action() {
        for (mode, action) in [(0, "pause"), (1, "stop"), (2, "replay"), (3, "wrap"), (4, "related")] {
            let input = serde_json::json!({"repeat_mode": mode});
            assert_eq!(process_queue_completion_json(&input.to_string()).unwrap()["action"], action);
        }
    }
}


#[derive(Debug, Deserialize)]
/// 播放器生命周期事件输入。Dart 把引用计数和事件传进来，
/// Rust 返回更新后的计数及是否应释放共享播放器的建议。
struct PlayerLifecycleSpec {
    event: String,
    #[serde(default)]
    player_count: u32,
    #[serde(default)]
    force_close: bool,
}

/// Decide player instance reference-count lifecycle transitions.
pub fn process_player_lifecycle_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlayerLifecycleSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid player lifecycle JSON: {error}"))?;
    process_player_lifecycle_spec(&spec)
}

/// Apply a player lifecycle event to the Rust-owned manager state.
/// 管理共享播放器引用计数的入口。页面/控制器创建或释放播放器引用时调用；
/// 只有最后一个引用释放后，结果才会提示 Dart 可以销毁底层播放器。
pub fn process_managed_player_lifecycle_json(
    input: &str,
) -> Result<serde_json::Value, String> {
    let mut manager = PLAYER_MANAGER
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    let mut spec: PlayerLifecycleSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid player lifecycle JSON: {error}"))?;
    spec.player_count = manager.player_count;
    let result = process_player_lifecycle_spec(&spec)?;
    let next_count = result["player_count"]
        .as_u64()
        .ok_or_else(|| "invalid player manager count".to_owned())?;
    manager.player_count = u32::try_from(next_count)
        .map_err(|_| "player manager count is out of range".to_owned())?;
    if spec.event == "release" {
        manager.heart_duration = 0;
    }
    if result["should_dispose"] == true {
        manager.status = default_status();
    }
    Ok(result)
}

/// Apply a playback status transition to the Rust-owned player manager.
pub fn process_managed_state_json(input: &str) -> Result<serde_json::Value, String> {
    let mut manager = PLAYER_MANAGER
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    let mut spec: PlaybackStateEvent = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback state JSON: {error}"))?;
    spec.status.clone_from(&manager.status);
    let result = process_state_event(&spec)?;
    manager.status = result["status"]
        .as_str()
        .ok_or_else(|| "invalid managed player status".to_owned())?
        .to_owned();
    Ok(result)
}

/// Apply heartbeat policy using Rust's stored progress checkpoint.
pub fn process_managed_heartbeat_json(input: &str) -> Result<serde_json::Value, String> {
    let mut manager = PLAYER_MANAGER
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    let mut spec: HeartbeatPolicySpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid heartbeat policy JSON: {error}"))?;
    spec.previous_progress = manager.heart_duration;
    let result = process_heartbeat_spec(&spec);
    manager.heart_duration = result["next_progress"]
        .as_i64()
        .ok_or_else(|| "invalid managed heartbeat progress".to_owned())?;
    Ok(result)
}

/// Synchronize Rust's heartbeat checkpoint after a seek or source change.
pub fn reset_managed_heartbeat_json(input: &str) -> Result<serde_json::Value, String> {
    #[derive(Deserialize)]
    struct ResetSpec {
        progress: i64,
    }

    let spec: ResetSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid heartbeat reset JSON: {error}"))?;
    let mut manager = PLAYER_MANAGER
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    manager.heart_duration = spec.progress.max(0);
    Ok(serde_json::json!({ "progress": manager.heart_duration }))
}

fn process_player_lifecycle_spec(
    spec: &PlayerLifecycleSpec,
) -> Result<serde_json::Value, String> {
    let (next_count, should_dispose) = match spec.event.as_str() {
        "acquire" => (spec.player_count.saturating_add(1), false),
        "release" if spec.force_close || spec.player_count <= 1 => (0, true),
        "release" => (spec.player_count - 1, false),
        _ => return Err("unknown player lifecycle event".to_owned()),
    };
    Ok(serde_json::json!({
        "player_count": next_count,
        "should_dispose": should_dispose,
    }))
}

#[cfg(test)]
mod lifecycle_policy_tests {
    use super::*;

    fn lifecycle(event: &str, count: u32, force: bool) -> serde_json::Value {
        let input = serde_json::json!({
            "event": event,
            "player_count": count,
            "force_close": force
        });
        process_player_lifecycle_json(&input.to_string()).unwrap()
    }

    #[test]
    fn acquire_increments_instance_references() {
        assert_eq!(lifecycle("acquire", 2, false)["player_count"], 3);
    }

    #[test]
    fn release_keeps_shared_player_alive() {
        let result = lifecycle("release", 2, false);
        assert_eq!(result["player_count"], 1);
        assert_eq!(result["should_dispose"], false);
    }

    #[test]
    fn release_disposes_last_reference_or_forced_close() {
        assert_eq!(lifecycle("release", 1, false)["should_dispose"], true);
        assert_eq!(lifecycle("release", 3, true)["should_dispose"], true);
    }
}

#[cfg(test)]
mod buffer_options_tests {
    use super::process_buffer_options_json;

    #[test]
    fn vod_buffer_options_scale_seconds_with_playback_speed() {
        let result = process_buffer_options_json(
            r#"{"buffer_size_mb":20,"buffer_secs":16,"playback_speed":1.5}"#,
        )
        .unwrap();
        assert_eq!(result["cache-secs"], "24.000");
        assert_eq!(result["demuxer-hysteresis-secs"], "16.000");
        assert_eq!(result["demuxer-max-bytes"], "20971520");
        assert_eq!(result["demuxer-max-back-bytes"], "20971520");
    }

    #[test]
    fn live_buffer_options_keep_unbounded_duration_when_unset() {
        let result = process_buffer_options_json(
            r#"{"is_live":true,"buffer_size_mb":20,"buffer_secs":16,"live_buffer_size_mb":0,"live_buffer_secs":0}"#,
        )
        .unwrap();
        assert_eq!(result["demuxer-max-bytes"], "41943040");
        assert_eq!(result["demuxer-max-back-bytes"], "0");
        assert_eq!(result.get("cache-secs"), None);
        assert_eq!(result.get("demuxer-hysteresis-secs"), None);
    }
}
