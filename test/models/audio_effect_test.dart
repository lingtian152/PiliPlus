import 'package:PiliPlus/audio_effect/config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioEffectConfig.filter', () {
    test('is empty for the flat preset', () {
      expect(const AudioEffectConfig().filter, isEmpty);
    });

    test('adds a preamp and one filter per non-flat band', () {
      const config = AudioEffectConfig(preset: AudioEffectPreset.concert);
      final filters = config.filter.split(',');
      expect(filters, hasLength(13));
      expect(filters.first, 'volume=-4.0dB');
      expect(filters[1], 'equalizer=f=31:t=o:w=1:g=4.0');
      expect(filters[8], 'equalizer=f=16000:t=o:w=1:g=4.0');
      expect(filters.last, startsWith('acompressor='));
    });

    test('needs no preamp when bands are only cut', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [-6, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      );
      expect(config.preampDb, 0);
      expect(config.filter, startsWith('equalizer=f=31:t=o:w=1:g=-6.0,'));
      expect(config.filter, isNot(contains('volume=')));
    });

    test('uses custom gains and clamps them', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [20, -20, 0, 0, 0, 0, 0, 0, 0, 0],
      );
      expect(config.filter, contains('equalizer=f=31:t=o:w=1:g=12.0'));
      expect(config.filter, contains('equalizer=f=62:t=o:w=1:g=-12.0'));
    });
  });

  group('AudioEffectConfig serialization', () {
    test('round-trips preset and gains', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
      );
      final restored = AudioEffectConfig.fromJson(config.toJson());
      expect(restored.preset, AudioEffectPreset.custom);
      expect(restored.customGains, config.customGains);
    });

    test('ignores removed smart EQ fields in old persisted config', () {
      final restored = AudioEffectConfig.fromJson({
        'preset': 'vocal',
        'custom': [1, 2, 3],
        'smart': true,
        'smartStrength': 0.8,
      });
      expect(restored.preset, AudioEffectPreset.vocal);
      expect(restored.filter, contains('equalizer=f=1000:t=o:w=1:g=4.0'));
    });

    test('falls back to flat for invalid data', () {
      expect(
        AudioEffectConfig.fromJson('not-json').preset,
        AudioEffectPreset.off,
      );
      expect(AudioEffectConfig.fromJson(null).preset, AudioEffectPreset.off);
    });
  });
}
