import 'dart:convert';

import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Single source of truth for all audio DSP settings.
class AudioEffectStore extends ChangeNotifier {
  AudioEffectStore._() {
    _config = AudioEffectConfig.fromJson(Pref.audioEffect);
  }

  static final instance = AudioEffectStore._();
  late AudioEffectConfig _config;
  AudioEffectConfig get config => _config;

  void setPreset(AudioEffectPreset preset) {
    if (preset == _config.preset) return;
    _update(
      preset == AudioEffectPreset.custom
          ? _config.copyWith(
              preset: preset,
              customGains: List<double>.of(_config.gains),
            )
          : _config.copyWith(preset: preset),
    );
  }

  void setCustomGain(int index, double gain) {
    final gains = List<double>.of(
      _config.preset == AudioEffectPreset.custom
          ? _config.customGains
          : _config.gains,
    );
    gains[index] = gain.clamp(-12.0, 12.0).toDouble();
    _update(_config.copyWith(
      preset: AudioEffectPreset.custom,
      customGains: gains,
    ));
  }

  void setBassGain(double value) => _update(
    _config.copyWith(bassGain: value.clamp(-12.0, 12.0).toDouble()),
  );

  void setDynamicEnabled(bool value) =>
      _update(_config.copyWith(dynamicEnabled: value));

  void setDynamicMaxGain(double value) => _update(
    _config.copyWith(dynamicMaxGain: value.clamp(0.0, 18.0).toDouble()),
  );

  void setCompressorEnabled(bool value) =>
      _update(_config.copyWith(compressorEnabled: value));

  void setCompressorThreshold(double value) => _update(
    _config.copyWith(
      compressorThreshold: value.clamp(-40.0, 0.0).toDouble(),
    ),
  );

  void setCompressorRatio(double value) => _update(
    _config.copyWith(compressorRatio: value.clamp(1.0, 20.0).toDouble()),
  );

  void reset() => _update(const AudioEffectConfig());

  void _update(AudioEffectConfig next) {
    _config = next;
    GStorage.setting.put(
      SettingBoxKey.audioEffect,
      jsonEncode(next.toJson()),
    );
    notifyListeners();
  }
}

/// Runtime diagnostics for the active player DSP chain.
abstract final class AudioEffectDebug {
  static String _chain = '';
  static double _volume = 1;
  static String _normalization = '';

  static void update({required String chain, required double volume}) {
    _chain = chain;
    _volume = volume;
    _normalization = Pref.audioNormalization;
  }

  static String get summary => [
    'preset: ${AudioEffectStore.instance.config.preset.name}',
    'af: ${_chain.isEmpty ? '(empty)' : _chain}',
    'volume: ${(_volume * 100).toStringAsFixed(0)}%',
    'normalization: ${_normalization == '0' ? 'off' : _normalization}',
  ].join('\\n');
}
