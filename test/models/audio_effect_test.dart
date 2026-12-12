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
    test('round-trips preset and custom gains', () {
      const config = AudioEffectConfig(
        preset: AudioEffectPreset.custom,
        customGains: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
        bassGain: 4.5,
        compressorEnabled: true,
        compressorThreshold: -22,
        compressorRatio: 5,
      );
      final restored = AudioEffectConfig.fromJson(config.toJson());
      expect(restored.preset, AudioEffectPreset.custom);
      expect(restored.customGains, config.customGains);
      expect(restored.bassGain, 4.5);
      expect(restored.compressorEnabled, isTrue);
      expect(restored.compressorThreshold, -22);
      expect(restored.compressorRatio, 5);
    });

    test(
      'loads older EQ settings with default bass and compressor values',
      () {
        final restored = AudioEffectConfig.fromJson({
          'preset': 'vocal',
          'custom': List<double>.filled(10, 2),
        });
        expect(restored.preset, AudioEffectPreset.vocal);
        expect(restored.bassGain, 0);
        expect(restored.compressorEnabled, isFalse);
        expect(restored.compressorThreshold, -18);
        expect(restored.compressorRatio, 3);
      },
    );

    test(
      'normalizes short, invalid, and out-of-range custom gain lists',
      () {
        final restored = AudioEffectConfig.fromJson({
          'preset': 'custom',
          'custom': [18, -18, 'invalid'],
        });
        expect(restored.preset, AudioEffectPreset.custom);
        expect(restored.customGains, [
          12,
          -12,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
          0,
        ]);
      },
    );

    test('uses the off preset for unknown preset names', () {
      final restored = AudioEffectConfig.fromJson({
        'preset': 'future-preset',
        'custom': List<double>.filled(10, 4),
      });
      expect(restored.preset, AudioEffectPreset.off);
      expect(restored.gains, AudioEffectPreset.off.gains);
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
