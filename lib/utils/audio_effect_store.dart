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

  void setSmartEnabled(bool enabled) {
    if (_config.smartEnabled == enabled) return;
    _update(_config.copyWith(smartEnabled: enabled));
  }

  void setSmartStrength(double strength) {
    final value = strength.clamp(0.1, 1.0).toDouble();
    if (_config.smartStrength == value) return;
    _update(_config.copyWith(smartStrength: value));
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
  static String _chain = '';
  static double _volume = 1;
  static String _normalization = '';

  static void update({
    required String chain,
    required double volume,
  }) {
    _chain = chain;
    _volume = volume;
    _normalization = Pref.audioNormalization;
  }

  static String get summary => [
    'preset: ${AudioEffectStore.instance.config.preset.name}',
    'smart EQ: ${AudioEffectStore.instance.config.smartEnabled ? 'on' : 'off'}',
    'af: ${_chain.isEmpty ? '(empty)' : _chain}',
    'volume: ${(_volume * 100).toStringAsFixed(0)}%',
    'normalization: ${_normalization == '0' ? 'off' : _normalization}',
  ].join('\\n');
}
