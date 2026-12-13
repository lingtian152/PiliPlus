use serde::{Deserialize, Serialize};

#[derive(Debug, Deserialize)]
pub struct PlaybackMediaSpec {
    video: String,
    #[serde(default)]
    audio: Option<String>,
    #[serde(default)]
    only_play_audio: bool,
    #[serde(default)]
    is_file_source: bool,
}

#[derive(Debug, Serialize, PartialEq)]
pub struct PlaybackMediaResult {
    pub uri: String,
    pub is_hls: bool,
}

fn is_hls(url: &str) -> bool {
    let lower = url.to_ascii_lowercase();
    let path_or_query = lower.split('#').next().unwrap_or(&lower);
    let path = path_or_query.split('?').next().unwrap_or(path_or_query);
    path.ends_with(".m3u8")
        || path_or_query
            .split_once('?')
            .is_some_and(|(_, query)| query.contains(".m3u8"))
}

fn combine(spec: PlaybackMediaSpec) -> PlaybackMediaResult {
    let uri = match spec.audio.as_deref() {
        Some(audio) if !audio.is_empty() && spec.only_play_audio => audio.to_owned(),
        Some(audio) if !audio.is_empty() => {
            // mpv EDL length prefixes count UTF-8 bytes, not UTF-16 code units.
            let video_len = spec.video.len();
            let audio_len = audio.len();
            format!(
                "edl://!no_chapters;%{video_len}%{};!new_stream;!no_chapters;%{audio_len}%{audio}",
                spec.video
            )
        }
        _ => spec.video,
    };
    let hls = is_hls(&uri);
    PlaybackMediaResult { uri, is_hls: hls }
}

pub fn process_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackMediaSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback media JSON: {error}"))?;
    let result = combine(spec);
    serde_json::to_value(result)
        .map_err(|error| format!("playback media serialization failed: {error}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn returns_video_when_audio_is_missing() {
        let result = combine(PlaybackMediaSpec {
            video: "https://cdn.example/video.m3u8".into(),
            audio: None,
            only_play_audio: false,
            is_file_source: false,
        });
        assert_eq!(result.uri, "https://cdn.example/video.m3u8");
        assert!(result.is_hls);
    }

    #[test]
    fn audio_only_uses_audio_url() {
        let result = combine(PlaybackMediaSpec {
            video: "video".into(),
            audio: Some("https://cdn.example/audio.m4a".into()),
            only_play_audio: true,
            is_file_source: false,
        });
        assert_eq!(result.uri, "https://cdn.example/audio.m4a");
        assert!(!result.is_hls);
    }

    #[test]
    fn builds_edl_with_utf8_byte_lengths_for_file_sources() {
        let result = combine(PlaybackMediaSpec {
            video: "文件.mp4".into(),
            audio: Some("音频.m4a".into()),
            only_play_audio: false,
            is_file_source: true,
        });
        assert_eq!(
            result.uri,
            "edl://!no_chapters;%10%文件.mp4;!new_stream;!no_chapters;%10%音频.m4a"
        );
    }

    #[test]
    fn builds_edl_with_utf8_byte_lengths_for_network_sources() {
        let video = "https://例子.test/video,part;1.m4s";
        let audio = "https://例子.test/audio,part;1.m4s";
        let result = combine(PlaybackMediaSpec {
            video: video.into(),
            audio: Some(audio.into()),
            only_play_audio: false,
            is_file_source: false,
        });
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
    fn detects_hls_in_query_string() {
        assert!(is_hls("https://cdn.example/play?format=.m3u8"));
        assert!(!is_hls("https://cdn.example/video.mp4"));
    }
}

#[derive(Debug, Deserialize)]
pub struct PlaybackStateEvent {
    #[serde(default = "default_status")]
    status: String,
    event: String,
}

fn default_status() -> String {
    "paused".to_owned()
}

/// Apply a player lifecycle event to the deterministic playback state machine.
pub fn process_state_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlaybackStateEvent = serde_json::from_str(input)
        .map_err(|error| format!("invalid playback state JSON: {error}"))?;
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
    let refresh_live = spec.is_live && (remote_open_failure || stream_read_failure);
    let retry_with_proxy = !spec.is_live
        && spec.is_network
        && !spec.is_hls
        && !spec.proxy_fallback
        && !spec.proxy_fallback_pending
        && spec.rust_available
        && (remote_open_failure || stream_read_failure);
    let refresh = remote_open_failure || stream_read_failure || proxy_open_failure;
    Ok(serde_json::json!({
        "retry_with_proxy": retry_with_proxy,
        "proxy_open_failure": proxy_open_failure,
        "refresh_live": refresh_live,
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
    Ok(serde_json::json!({
        "should_send": should_send,
        "next_progress": if should_send && !completed { spec.progress } else { spec.previous_progress },
        "report_progress": report_progress,
    }))
}

#[derive(Debug, Deserialize)]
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
struct PlayerLifecycleSpec {
    event: String,
    player_count: u32,
    #[serde(default)]
    force_close: bool,
}

/// Decide player instance reference-count lifecycle transitions.
pub fn process_player_lifecycle_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: PlayerLifecycleSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid player lifecycle JSON: {error}"))?;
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
