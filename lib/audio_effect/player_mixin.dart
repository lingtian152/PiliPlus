import 'dart:io' show Platform;

import 'package:PiliPlus/audio_effect/config.dart';
import 'package:PiliPlus/audio_effect/store.dart';
import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:media_kit/media_kit.dart' show Player;

enum AudioNormalization {
  disable('禁用'),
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
  double? _appliedPlayerVolume;
  bool _effectListenerAttached = false;
  Future<void>? _audioFilterUpdate;
  int _audioFilterRevision = 0;

  Map<String, String>? audioFilterExtras(
    Volume? volume, {
    Map<String, String>? map,
  }) {
    if (!enableAudioNormalization) return map;
    var audioNormalization = AudioNormalization.parse(volume, _param);
    if (audioNormalization.isEmpty) return map;
    audioNormalization = '"[aid1] $audioNormalization [ao]"';
    if (map != null) {
      map[_kNormalizationKey] = audioNormalization;
      return map;
    }
    return {_kNormalizationKey: audioNormalization};
  }

  /// Applies EQ and the >100% volume limiter.
  Future<void> setVolumeCapped(Player? player, double volume) async {
    if (player == null) return;
    volume = volume.isFinite
        ? volume.clamp(0.0, AudioEffectPlan.maxVolume).toDouble()
        : 1.0;

    if (!identical(_effectPlayer, player)) {
      _effectPlayer = player;
      _afChain = null;
      _appliedPlayerVolume = null;
    }
    _effectVolume = volume;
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
    _audioFilterRevision++;
    return _audioFilterUpdate ??= _drainAudioFilterUpdates();
  }

  Future<void> _drainAudioFilterUpdates() async {
    var appliedRevision = -1;
    try {
      while (appliedRevision != _audioFilterRevision) {
        final revision = _audioFilterRevision;
        await _applyAudioFiltersNow();
        appliedRevision = revision;
      }
    } finally {
      _audioFilterUpdate = null;
    }
  }

  Future<void> _applyAudioFiltersNow() async {
    final player = _effectPlayer;
    if (player == null) return;

    final config = AudioEffectStore.instance.config;
    final plan = AudioEffectPlan.fromConfig(config, _effectVolume);
    final chain = plan.filter;
    final playerVolume = plan.playerVolume;
    AudioEffectDebug.update(chain: chain, volume: _effectVolume);
    if (kDebugMode) {
      debugPrint(
        '[AudioEffect] af=$chain volume=${_effectVolume.toStringAsFixed(2)} '
        'normalization=${Pref.audioNormalization}',
      );
    }

    if (_afChain != chain) {
      _setAudioFilterChain(player, chain);
    }
    if (_appliedPlayerVolume != playerVolume) {
      try {
        await player.setVolume(playerVolume);
        _appliedPlayerVolume = playerVolume;
      } on Object {
        // Keep the last confirmed volume so a later update can retry.
      }
    }
  }

  void _setAudioFilterChain(Player player, String chain) {
    final previousChain = _afChain;
    final mpvChain = chain.isEmpty ? '' : 'lavfi=[$chain]';
    try {
      player.setProperty('af', mpvChain);
      _afChain = chain;
    } on Object catch (error) {
      _afChain = previousChain;
      if (kDebugMode) {
        debugPrint('[AudioEffect] failed to set af chain: $error');
      }
    }
  }

  void unbindAudioEffect() {
    if (_effectListenerAttached) {
      AudioEffectStore.instance.removeListener(_onAudioEffectChanged);
      _effectListenerAttached = false;
    }
    _effectPlayer = null;
    _afChain = null;
    _appliedPlayerVolume = null;
  }
}
