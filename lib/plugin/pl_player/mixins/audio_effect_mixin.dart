import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/audio_effect_store.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:media_kit/media_kit.dart' show Player;

enum AudioNormalization {
  disable('禁用'),
  // ref https://github.com/KRTirtho/spotube/commit/da10ab2e291d4ba4d3082b9a6ae535639fb8f1b7
  dynaudnorm('预设 dynaudnorm', 'dynaudnorm=g=5:f=250:r=0.9:p=0.5'),
  loudnorm('预设 loudnorm', 'loudnorm=I=-16:LRA=11:TP=-1.5'),
  custom('自定义参数'),
  ;

  final String title;
  final String param;
  const AudioNormalization(this.title, [this.param = '']);

  static String getTitleFromConfig(String config) => switch (config) {
    '0' => disable.title,
    '1' => dynaudnorm.title,
    '2' => loudnorm.title,
    _ => config,
  };

  static String getParamFromConfig(String config) => switch (config) {
    '0' => disable.param,
    '1' => dynaudnorm.param,
    '2' => loudnorm.param,
    _ => config,
  };

  static final loudnormRegExp = RegExp('loudnorm=([^,]+)');

  static String parse(Volume? volume, String param) {
    if (volume != null && volume.isNotEmpty) {
      return param.replaceFirstMapped(
        loudnormRegExp,
        (i) =>
            'loudnorm=${volume.format(
              Map.fromEntries(
                i.group(1)!.split(':').map((item) {
                  final parts = item.split('=');
                  return MapEntry(parts[0].toLowerCase(), num.parse(parts[1]));
                }),
              ),
            )}',
      );
    } else {
      return param.replaceFirst(
        loudnormRegExp,
        AudioNormalization.getParamFromConfig(Pref.fallbackNormalization),
      );
    }
  }
}

mixin AudioEffectMixin {
  late final _audioNormalization = Pref.audioNormalization;
  late final enableAudioNormalization =
      Platform.isAndroid && _audioNormalization != '0';
  late final _param = AudioNormalization.getParamFromConfig(
    _audioNormalization,
  );

  static const _kNormalizationKey = 'lavfi-complex';

  Player? _effectPlayer;
  double _effectVolume = 1.0;
  String? _afChain;
  bool _effectListenerAttached = false;
  int _playerGeneration = 0;
  Future<void> _applyQueue = Future<void>.value();

  /// Keep the existing Android loudness-normalization path separate from EQ.
  Map<String, String>? audioFilterExtras(
    Volume? volume, {
    Map<String, String>? map,
  }) {
    if (!enableAudioNormalization) return map;
    final audioNormalization = AudioNormalization.parse(volume, _param);
    if (audioNormalization.isEmpty) return map;
    final filter = '"[aid1] $audioNormalization [ao]"';
    if (map != null) {
      map[_kNormalizationKey] = filter;
      return map;
    }
    return {_kNormalizationKey: filter};
  }

  /// Bind the active playback instance and apply the shared EQ configuration.
  ///
  /// EQ and peak protection are installed as one mpv `af` chain. Updates are
  /// serialized so a slower previous update cannot overwrite a newer slider
  /// value.
  Future<void> setVolumeCapped(Player? player, double volume) async {
    if (player == null || !volume.isFinite) return;

    final safeVolume = volume.clamp(0.0, 10.0).toDouble();
    if (!identical(_effectPlayer, player)) {
      _effectPlayer = player;
      _afChain = null;
      _playerGeneration++;
    }
    _effectVolume = safeVolume;

    if (!_effectListenerAttached) {
      AudioEffectStore.instance.addListener(_onAudioEffectChanged);
      _effectListenerAttached = true;
    }
    await _applyAudioFilters();
  }

  void _onAudioEffectChanged() {
    _applyAudioFilters().catchError((Object _) {});
  }

  Future<void> _applyAudioFilters() {
    final player = _effectPlayer;
    if (player == null) return Future<void>.value();

    final generation = _playerGeneration;
    final config = AudioEffectStore.instance.config;
    final volume = _effectVolume;
    final eq = config.filter;
    final needsLimiter = volume > 1.0 || config.needsPeakProtection;
    final filters = <String>[
      if (eq.isNotEmpty) eq,
      if (needsLimiter) _buildLimiter(volume),
    ];
    final chain = filters.join(',');

    AudioEffectDebug.update(chain: chain, volume: volume);
    if (kDebugMode) {
      debugPrint(
        '[AudioEffect] af=$chain volume=${volume.toStringAsFixed(2)} '
        'normalization=${Pref.audioNormalization}',
      );
    }

    final operation = _applyQueue.then((_) async {
      if (!identical(_effectPlayer, player) ||
          generation != _playerGeneration) {
        return;
      }
      try {
        if (_afChain != chain) {
          await player.setProperty('af', chain);
          if (!identical(_effectPlayer, player) ||
              generation != _playerGeneration) {
            return;
          }
          _afChain = chain;
        }
        await player.setVolume(volume > 1.0 ? 100 : volume * 100);
      } on Object {
        // The player may have been disposed while an update was in flight.
        _afChain = null;
      }
    });

    _applyQueue = operation.catchError((Object _) {});
    return operation;
  }

  /// Compensate for mpv's volume curve before limiting peaks above 100%.
  static String _buildLimiter(double volume) {
    final inputGain = volume > 1.0
        ? math.pow(volume, 3).toDouble()
        : 1.0;
    return 'alimiter=level_in=${inputGain.toStringAsFixed(3)}'
        ':limit=0.95:level=0';
  }

  /// Stop listening to global EQ changes when the owning controller is disposed.
  void unbindAudioEffect() {
    if (_effectListenerAttached) {
      AudioEffectStore.instance.removeListener(_onAudioEffectChanged);
      _effectListenerAttached = false;
    }
    _playerGeneration++;
    _effectPlayer = null;
    _afChain = null;
  }
}
