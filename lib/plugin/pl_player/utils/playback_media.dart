import 'dart:convert' show utf8;

import 'package:PiliPlus/http/rust_http_engine.dart';

/// Builds the URI handed to media_kit for a video/audio pair.
///
/// URI construction is delegated to the Rust player core when available.
/// The Dart implementation remains as a compatibility fallback.
abstract final class PlaybackMedia {
  /// Whether [url] points at an HLS playlist.
  ///
  /// HLS playlists reference child segment URLs relative to the playlist, so
  /// they must be opened by mpv directly instead of through the loopback
  /// streaming proxy.
  static bool isHls(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return false;
    if (uri.path.toLowerCase().replaceAll('%2e', '.').endsWith('.m3u8')) {
      return true;
    }
    try {
      return uri.queryParameters.values.any(
        (value) => value.toLowerCase().contains('.m3u8'),
      );
    } on FormatException {
      return uri.query.toLowerCase().contains('.m3u8');
    }
  }

  static String _normalizeMediaUrl(String value) {
    final trimmed = value.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return uri.toString();
    }
    return trimmed;
  }

  /// Combines separate video and DASH audio sources for mpv.
  ///
  /// Returns the video URL unchanged when there is no audio, or the audio URL
  /// when only audio playback was requested. Otherwise builds an EDL playlist
  /// with one stream per source.
  static String combine({
    required String video,
    String? audio,
    required bool onlyPlayAudio,
  }) {
    video = _normalizeMediaUrl(video);
    audio = audio == null ? null : _normalizeMediaUrl(audio);
    final rustResult = RustHttpEngine.processPlayerMedia(
      video: video,
      audio: audio,
      onlyPlayAudio: onlyPlayAudio,
    );
    final rustUri = rustResult?['uri'];
    if (rustUri is String) return rustUri;

    // Keep playback working on platforms where the Rust cdylib is absent.
    if (audio == null || audio.isEmpty) return video;
    if (onlyPlayAudio) return audio;

    // mpv EDL length prefixes count UTF-8 bytes for every source.
    final videoLength = utf8.encode(video).length;
    final audioLength = utf8.encode(audio).length;
    return 'edl://'
        '!no_chapters;'
        '%$videoLength%$video;'
        '!new_stream;!no_chapters;'
        '%$audioLength%$audio';
  }
}
