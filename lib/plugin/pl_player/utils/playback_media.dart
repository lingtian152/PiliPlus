import 'dart:convert' show utf8;

/// Builds the URI handed to media_kit for a video/audio pair.
///
/// Kept free of player state so the EDL and HLS rules can be unit tested.
abstract final class PlaybackMedia {
  /// Whether [url] points at an HLS playlist.
  ///
  /// HLS playlists reference child segment URLs relative to the playlist, so
  /// they must be opened by mpv directly instead of through the loopback
  /// streaming proxy.
  static bool isHls(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.path.toLowerCase().endsWith('.m3u8')) return true;
    return uri.query.toLowerCase().contains('.m3u8');
  }

  /// Combines separate video and DASH audio sources for mpv.
  ///
  /// Returns the video URL unchanged when there is no audio, or the audio URL
  /// when only audio playback was requested. Otherwise builds an `edl://`
  /// playlist with one stream per source.
  static String combine({
    required String video,
    String? audio,
    required bool onlyPlayAudio,
    required bool isFileSource,
  }) {
    if (audio == null || audio.isEmpty) return video;
    if (onlyPlayAudio) return audio;

    final videoLength = isFileSource ? utf8.encode(video).length : video.length;
    final audioLength = isFileSource ? utf8.encode(audio).length : audio.length;
    return 'edl://'
        '!no_chapters;'
        '%$videoLength%$video;'
        '!new_stream;!no_chapters;'
        '%$audioLength%$audio';
  }
}
