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

    test('uses standard equalizer filters when smart EQ is enabled', () {
      const config = AudioEffectConfig(smartEnabled: true);
      expect(config.filter, contains('equalizer=f=125:t=q:w=1:g='));
      expect(config.filter, contains('equalizer=f=8000:t=q:w=1:g='));
      expect(config.filter, isNot(contains('adynamicequalizer')));
      expect(config.filter, isNot(contains('extrastereo')));
      expect(config.filter, isNot(contains('lavfi=[')));
    });
  });

  group('AudioEffectConfig serialization', () {
    test('round-trips preset, gains and smart settings', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
        smartEnabled: true,
        smartStrength: 0.8,
      );
      final restored = AudioEffectConfig.fromJson(config.toJson());
      expect(restored.preset, AudioEffectPreset.custom);
      expect(restored.customGains, config.customGains);
      expect(restored.smartEnabled, isTrue);
      expect(restored.smartStrength, 0.8);
    });

    test('loads old persisted config with smart EQ disabled', () {
      final restored = AudioEffectConfig.fromJson({
        'preset': 'vocal',
        'custom': [1, 2, 3],
      });
      expect(restored.preset, AudioEffectPreset.vocal);
      expect(restored.smartEnabled, isFalse);
      expect(restored.smartStrength, 0.55);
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
