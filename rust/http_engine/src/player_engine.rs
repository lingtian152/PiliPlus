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
            let video_len = if spec.is_file_source {
                spec.video.len()
            } else {
                spec.video.encode_utf16().count()
            };
            let audio_len = if spec.is_file_source {
                audio.len()
            } else {
                audio.encode_utf16().count()
            };
            format!(
                "edl://!no_chapters;{video_len}%{};!new_stream;!no_chapters;{audio_len}%{audio}",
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
            "edl://!no_chapters;10%文件.mp4;!new_stream;!no_chapters;10%音频.m4a"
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
