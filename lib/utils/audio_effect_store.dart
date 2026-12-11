import 'dart:convert';

import 'package:PiliPlus/models/common/audio_effect.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;

/// Single source of truth for EQ settings used by every player.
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
    if (index < 0 || index >= AudioEffectConfig.frequencies.length) return;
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
    final samePreset = next.preset == _config.preset;
    final sameGains = listEquals(next.customGains, _config.customGains);
    if (samePreset && sameGains) return;

    _config = next;
    GStorage.setting.put(
      SettingBoxKey.audioEffect,
      jsonEncode(next.toJson()),
    );
    notifyListeners();
  }
}

/// Runtime diagnostics for the active player's applied EQ chain.
abstract final class AudioEffectDebug {
  static String _chain = '';
  static double _volume = 1;

  static void update({required String chain, required double volume}) {
    _chain = chain;
    _volume = volume;
  }

  static String get summary => [
    'preset: ${AudioEffectStore.instance.config.preset.name}',
    'eq: ${_chain.isEmpty ? '(off)' : _chain}',
    'volume: ${(_volume * 100).toStringAsFixed(0)}%',
  ].join('\n');
}
