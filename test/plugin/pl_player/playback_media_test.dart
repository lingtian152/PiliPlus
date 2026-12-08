import 'package:PiliPlus/plugin/pl_player/utils/playback_media.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PlaybackMedia.isHls', () {
    test('detects HLS playlist paths', () {
      expect(
        PlaybackMedia.isHls('https://example.com/live/index.m3u8'),
        isTrue,
      );
      expect(
        PlaybackMedia.isHls('https://example.com/live/index.m3u8?token=1'),
        isTrue,
      );
    });

    test('rejects progressive media', () {
      expect(PlaybackMedia.isHls('https://example.com/video.m4s'), isFalse);
      expect(PlaybackMedia.isHls('https://example.com/video.mp4'), isFalse);
    });
  });

  group('PlaybackMedia.combine', () {
    test('returns the video when there is no audio', () {
      expect(
        PlaybackMedia.combine(
          video: 'video',
          audio: '',
          onlyPlayAudio: false,
          isFileSource: false,
        ),
        'video',
      );
    });

    test('returns the audio when playing audio only', () {
      expect(
        PlaybackMedia.combine(
          video: 'video',
          audio: 'audio',
          onlyPlayAudio: true,
          isFileSource: false,
        ),
        'audio',
      );
    });

    test('builds an EDL with both URL streams', () {
      expect(
        PlaybackMedia.combine(
          video: 'video',
          audio: 'audio',
          onlyPlayAudio: false,
          isFileSource: false,
        ),
        'edl://!no_chapters;%5%video;!new_stream;!no_chapters;%5%audio',
      );
    });

    test('uses UTF-8 byte lengths for local files', () {
      expect(
        PlaybackMedia.combine(
          video: '视频',
          audio: '音频',
          onlyPlayAudio: false,
          isFileSource: true,
        ),
        'edl://!no_chapters;%6%视频;!new_stream;!no_chapters;%6%音频',
      );
    });
  });
}
