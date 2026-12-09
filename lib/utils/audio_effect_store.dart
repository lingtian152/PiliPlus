import 'dart:convert';

import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Global EQ state shared by the video player, audio player and settings UI.
class AudioEffectStore extends ChangeNotifier {
  AudioEffectStore._() {
    _config = AudioEffectConfig.fromJson(Pref.audioEffect);
  }

  static final instance = AudioEffectStore._();

  late AudioEffectConfig _config;

  AudioEffectConfig get config => _config;

  void setPreset(AudioEffectPreset preset) {
    if (preset == _config.preset) return;
    if (preset == AudioEffectPreset.custom) {
      // Start editing from the curve that is currently audible.
      _update(
        _config.copyWith(
          preset: preset,
          customGains: List<double>.of(_config.gains),
        ),
      );
      return;
    }
    _update(_config.copyWith(preset: preset));
  }

  void setCustomGain(int index, double gain) {
    final gains = List<double>.of(
      _config.preset == AudioEffectPreset.custom
          ? _config.customGains
          : _config.gains,
    );
    gains[index] = gain.clamp(-12.0, 12.0).toDouble();
    _update(
      _config.copyWith(
        preset: AudioEffectPreset.custom,
        customGains: gains,
      ),
    );
  }

  void reset() => _update(const AudioEffectConfig());

  void _update(AudioEffectConfig next) {
    _config = next;
    GStorage.setting.put(SettingBoxKey.audioEffect, jsonEncode(next.toJson()));
    notifyListeners();
  }
}

/// Last values applied to mpv, shown by the in-player audio debug panel.
abstract final class AudioEffectDebug {
  static String chain = '';
  static double volume = 1;
  static String normalization = '';

  static void update({
    required String chain,
    required double volume,
  }) {
    AudioEffectDebug.chain = chain;
    AudioEffectDebug.volume = volume;
    normalization = Pref.audioNormalization;
  }

  static String get summary => [
    'preset: ${AudioEffectStore.instance.config.preset.name}',
    'af: ${chain.isEmpty ? '(empty)' : chain}',
    'volume: ${(volume * 100).toStringAsFixed(0)}%',
    'normalization: ${normalization == '0' ? 'off' : normalization}',
  ].join('\n');
}
