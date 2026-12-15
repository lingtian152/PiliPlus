import 'dart:async';
import 'dart:convert';

import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Global EQ state shared by the video player, audio player and settings UI.
class AudioEffectStore extends ChangeNotifier {
  AudioEffectStore._();

  static final instance = AudioEffectStore._();

  static const _saveDelay = Duration(milliseconds: 300);

  AudioEffectConfig _config = AudioEffectConfig.fromJson(Pref.audioEffect);
  Timer? _saveTimer;

  AudioEffectConfig get config => _config;

  void setPreset(AudioEffectPreset preset) {
    if (preset == _config.preset) return;
    _update(
      _config.copyWith(
        preset: preset,
        // Switching to custom starts from the curve currently in use.
        customGains: preset == AudioEffectPreset.custom
            ? List<double>.of(_config.gains)
            : null,
      ),
    );
  }

  void setCustomGain(int index, double gain) {
    if (!gain.isFinite) return;
    final gains = List<double>.of(_config.gains);
    gains[index] = gain.clamp(-12.0, 12.0);
    _update(
      _config.copyWith(preset: AudioEffectPreset.custom, customGains: gains),
    );
  }

  void setSmartEnabled(bool enabled) =>
      _update(_config.copyWith(smartEnabled: enabled));

  void setSmartStrength(double strength) {
    if (!strength.isFinite) return;
    _update(_config.copyWith(smartStrength: strength.clamp(0.1, 1.0)));
  }

  void reset() => _update(const AudioEffectConfig());

  /// Relies on [AudioEffectConfig.==] to skip no-op updates.
  void _update(AudioEffectConfig next) {
    if (next == _config) return;
    _config = next;
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, _save);
    notifyListeners();
  }

  void _save() {
    unawaited(
      GStorage.setting.put(
        SettingBoxKey.audioEffect,
        jsonEncode(_config.toJson()),
      ),
    );
  }
}

/// Last values applied to mpv, shown by the in-player audio debug panel.
abstract final class AudioEffectDebug {
  static String _chain = '';
  static double _volume = 1;
  static String _normalization = '';

  static void update({required String chain, required double volume}) {
    _chain = chain;
    _volume = volume;
    _normalization = Pref.audioNormalization;
  }

  static String get summary {
    final config = AudioEffectStore.instance.config;
    return [
      'preset: ${config.preset.name}',
      'smart EQ: ${config.smartEnabled ? 'on' : 'off'}',
      'af: ${_chain.isEmpty ? '(empty)' : _chain}',
      'volume: ${(_volume * 100).toStringAsFixed(0)}%',
      'normalization: ${_normalization == '0' ? 'off' : _normalization}',
    ].join('\n');
  }
}