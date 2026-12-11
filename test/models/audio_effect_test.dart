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

  group('AudioEffectConfig DSP settings', () {
    test('clamps bass and compressor values when deserializing', () {
      final config = AudioEffectConfig.fromJson({
        'bassGain': 30,
        'compressorEnabled': true,
        'compressorThreshold': -90,
        'compressorRatio': 40,
      });
      expect(config.bassGain, 12);
      expect(config.dynamicEnabled, isTrue);
      expect(config.dynamicMaxGain, 18);
      expect(config.compressorEnabled, isTrue);
      expect(config.compressorThreshold, -40);
      expect(config.compressorRatio, 20);
    });

    test('round-trips all DSP settings', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
        bassGain: 4.5,
        dynamicEnabled: true,
        dynamicMaxGain: 8,
        compressorEnabled: true,
        compressorThreshold: -22,
        compressorRatio: 4,
      );
      final restored = AudioEffectConfig.fromJson(config.toJson());
      expect(restored.preset, AudioEffectPreset.custom);
      expect(restored.customGains, config.customGains);
      expect(restored.bassGain, 4.5);
      expect(restored.dynamicEnabled, isTrue);
      expect(restored.dynamicMaxGain, 8);
      expect(restored.compressorEnabled, isTrue);
      expect(restored.compressorThreshold, -22);
      expect(restored.compressorRatio, 4);
    });

    test('keeps old configurations readable', () {
      final restored = AudioEffectConfig.fromJson({
        'preset': 'vocal',
        'custom': [0, 1, 2],
      });
      expect(restored.preset, AudioEffectPreset.vocal);
      expect(restored.bassGain, 0);
      expect(restored.dynamicEnabled, isTrue);
      expect(restored.compressorEnabled, isFalse);
    });
  });

  group('AudioEffectConfig serialization', () {
    test('round-trips preset and custom gains', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
      );
      final restored = AudioEffectConfig.fromJson(config.toJson());
      expect(restored.preset, AudioEffectPreset.custom);
      expect(restored.customGains, config.customGains);
    });

    test('falls back to adaptive defaults for invalid data', () {
      expect(AudioEffectConfig.fromJson('not-json').dynamicEnabled, isTrue);
      expect(AudioEffectConfig.fromJson(null).dynamicEnabled, isTrue);
    });
  });
}
