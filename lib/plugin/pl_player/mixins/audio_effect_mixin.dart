import 'dart:io' show Platform;

import 'package:PiliPlus/http/rust_http_engine.dart';
import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/audio_effect_store.dart';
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
  bool _spatialWidth = false;
  String? _afChain;
  bool _effectListenerAttached = false;
  Future<void> _audioFilterQueue = Future<void>.value();
  static const double _maxEffectVolume = 10.0;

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

  /// Applies EQ, stereo width processing and the >100% volume limiter.
  Future<void> setVolumeCapped(Player? player, double volume) async {
    if (player == null) return;
    volume = volume.isFinite ? volume.clamp(0.0, _maxEffectVolume) : 1.0;

    if (!identical(_effectPlayer, player)) {
      _effectPlayer = player;
      _afChain = null;
    }
    _effectVolume = volume;
    if (!_effectListenerAttached) {
      AudioEffectStore.instance.addListener(_onAudioEffectChanged);
      _effectListenerAttached = true;
    }
    await _applyAudioFilters();
  }

  /// Enables subtle stereo widening for a confirmed stereo video stream.
  void setStereoSpatialEnabled(bool enabled) {
    if (_spatialWidth == enabled) return;
    _spatialWidth = enabled;
    _applyAudioFilters().catchError((Object _) {});
  }

  void _onAudioEffectChanged() {
    _applyAudioFilters().catchError((Object _) {});
  }

  Future<void> _applyAudioFilters() {
    final update = _audioFilterQueue.then((_) => _applyAudioFiltersNow());
    _audioFilterQueue = update.catchError((Object _) {});
    return update;
  }

  Future<void> _applyAudioFiltersNow() async {
    final player = _effectPlayer;
    if (player == null) return;

    final config = AudioEffectStore.instance.config;
    final boost = _boostAf(_effectVolume);
    final equalizer = config.filter;
    final fallbackChain = [
      if (equalizer.isNotEmpty) equalizer,
      if (_spatialWidth) 'extrastereo=m=1.35:c=0',
      ?boost,
      if (boost == null && (equalizer.isNotEmpty || _spatialWidth))
        'alimiter=level_in=1:limit=1:level=0',
    ].join(',');
    final rustResult = RustHttpEngine.processAudioEffects(
      gains: config.gains,
      volume: _effectVolume,
      smartEnabled: config.smartEnabled,
      smartStrength: config.smartStrength,
      spatialWidth: _spatialWidth,
    );
    final chain = rustResult?['filter'] as String? ?? fallbackChain;
    final playerVolume =
        (rustResult?['player_volume'] as num?)?.toDouble() ??
        (boost == null ? _effectVolume * 100 : 100);
    AudioEffectDebug.update(chain: chain, volume: _effectVolume);
    if (kDebugMode) {
      debugPrint(
        '[AudioEffect] af=$chain volume=${_effectVolume.toStringAsFixed(2)} '
        'smartEQ=${config.smartEnabled} '
        'normalization=${Pref.audioNormalization}',
      );
    }

    if (_afChain != chain) {
      await _setAudioFilterChain(player, chain);
    }
    try {
      await player.setVolume(playerVolume);
    } on Object {
      // Keep the last confirmed chain so a later update can retry on failure.
    }
  }

  Future<void> _setAudioFilterChain(Player player, String chain) async {
    final previousChain = _afChain;
    final mpvChain = chain.isEmpty ? '' : 'lavfi=[$chain]';
    try {
      await player.setProperty('af', mpvChain);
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
    _spatialWidth = false;
  }

  static String? _boostAf(double volume) {
    if (volume <= 1.0) return null;
    return 'alimiter=level_in=${volume.toStringAsFixed(3)}:limit=1:level=0';
  }
}
