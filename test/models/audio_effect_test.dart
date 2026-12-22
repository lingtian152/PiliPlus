import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioEffectConfig.filter', () {
    test('is empty for the flat preset', () {
      expect(const AudioEffectConfig().filter, isEmpty);
    });

    test('builds one equalizer filter per non-flat band', () {
      const config = AudioEffectConfig(preset: AudioEffectPreset.concert);
      final filters = config.filter.split(',');
      expect(filters, hasLength(8));
      expect(filters.first, 'equalizer=f=31:t=q:w=1:g=4.0');
      expect(filters.last, 'equalizer=f=16000:t=q:w=1:g=4.0');
    });

    test('uses custom gains and clamps them', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [20, -20, 0, 0, 0, 0, 0, 0, 0, 0],
      );
      expect(config.filter, contains('equalizer=f=31:t=q:w=1:g=12.0'));
      expect(config.filter, contains('equalizer=f=62:t=q:w=1:g=-12.0'));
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
      expect(restored.filter, contains('equalizer=f=1000:t=q:w=1:g=4.0'));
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
