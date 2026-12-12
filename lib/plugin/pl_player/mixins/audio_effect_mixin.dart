import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:PiliPlus/models/video/play/url.dart' show Volume;
import 'package:PiliPlus/utils/audio_effect_store.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:media_kit/media_kit.dart' show NativePlayer;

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

  NativePlayer? _effectPlayer;
  double _effectVolume = 1.0;
  String? _afChain;
  bool _effectListenerAttached = false;
  Future<void> _effectApplyQueue = Future<void>.value();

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

  /// Applies the native Rust EQ and the existing >100% volume limiter.
  ///
  /// Android routes EQ gains through media-kit to mpv's `pili_eq` PCM filter;
  /// the existing volume-normalization path remains separate.
  Future<void> setVolumeCapped(NativePlayer? player, double volume) async {
    assert(volume >= 0);
    if (player == null) return;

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

  void _onAudioEffectChanged() {
    _applyAudioFilters().catchError((Object _) {});
  }

  /// Route the ten EQ bands to Rust's native PCM filter on Android.
  /// Bass shaping and dynamic compression remain independent mpv filters;
  /// loudness normalization via lavfi-complex remains a separate path.
  Future<void> _applyAudioFilters() {
    final next = _effectApplyQueue.then((_) => _applyAudioFiltersNow());
    _effectApplyQueue = next.catchError((Object _) {});
    return next;
  }

  /// Reinstall filters after mpv has opened media and created its audio graph.
  Future<void> refreshAudioEffects() async {
    if (_effectPlayer == null) return;
    _afChain = null;
    await _applyAudioFilters();
  }

  Future<void> _applyAudioFiltersNow() async {
    final player = _effectPlayer;
    if (player == null) return;

    final config = AudioEffectStore.instance.config;
    final nativeEq = Platform.isAndroid;
    if (!nativeEq) {
      AudioEffectDebug.updateNativeStatus('not used on this platform');
    }
    final filters = <String>[
      if (!nativeEq && config.filter.isNotEmpty) config.filter,
      if (config.bassGain.abs() >= 0.5)
        'bass=g=${config.bassGain.toStringAsFixed(1)}:f=100:w=0.5',
    ];
    final lavfi = <String>[];
    if (config.compressorEnabled) {
      final threshold = math.pow(10, config.compressorThreshold / 20);
      lavfi.add(
        'acompressor=threshold=${threshold.toStringAsFixed(5)}'
        ':ratio=${config.compressorRatio.toStringAsFixed(1)}'
        ':attack=20:release=250:makeup=1',
      );
    }
    final boost = _boostAf(_effectVolume);
    if (boost != null) {
      lavfi.add(
        'alimiter=level_in=${_boostLinearGain(_effectVolume).toStringAsFixed(3)}'
        ':limit=0.95:level=0',
      );
    } else if (config.compressorEnabled ||
        config.gains.any((gain) => gain.abs() >= 0.5) ||
        config.bassGain.abs() >= 0.5) {
      lavfi.add('alimiter=limit=0.95:level=0');
    }
    if (lavfi.isNotEmpty) {
      filters.add('lavfi=[${lavfi.join(',')}]');
    }

    final chain = nativeEq
        ? ['pili_eq', ...filters].join(',')
        : filters.join(',');
    AudioEffectDebug.update(chain: chain, volume: _effectVolume);
    if (kDebugMode) {
      debugPrint(
        '[AudioEffect] af=$chain volume=${_effectVolume.toStringAsFixed(2)} '
        'normalization=${Pref.audioNormalization}',
      );
    }

    try {
      if (_afChain != chain) {
        await player.setAudioFilter(chain);
        _afChain = chain;
      }
      if (nativeEq) {
        await player.setAudioEqualizer(config.gains);
        AudioEffectDebug.updateNativeStatus('command accepted (10 bands)');
      }
    } on Object catch (error) {
      // Surface missing custom libmpv artifacts during development instead of
      // silently presenting an EQ control that cannot reach the native filter.
      if (nativeEq) {
        AudioEffectDebug.updateNativeStatus('unavailable: $error');
      }
      if (kDebugMode) {
        debugPrint('[AudioEffect] native EQ unavailable: $error');
      }
    }

    try {
      await player.setVolume(boost == null ? _effectVolume * 100 : 100);
    } on Object {
      // The player may already have been disposed.
    }
  }

  static double _boostLinearGain(double volume) {
    if (volume <= 1) return 1;
    final db = 30 * math.log(volume) / math.ln10;
    return math.pow(10, db / 20).toDouble();
  }

  /// Stops listening to global EQ changes. Call from controller disposal.
  void unbindAudioEffect() {
    if (_effectListenerAttached) {
      AudioEffectStore.instance.removeListener(_onAudioEffectChanged);
      _effectListenerAttached = false;
    }
    _effectPlayer = null;
    _afChain = null;
  }

  /// [volume] > 1.0 时返回防削波的增益滤镜串，否则返回 null。
  ///
  /// level=0 关闭 alimiter 的自动电平（不做归一化），limit=1 即 0dBFS。
  static String? _boostAf(double volume) {
    if (volume <= 1.0) return null;
    // mpv 的音量是三次方曲线：gain = v^3
    final db = (60 * math.log(volume) / math.ln10).round() / 2;
    final gain = math.pow(10, db / 20).toDouble();
    return 'alimiter=level_in=${gain.toStringAsFixed(3)}:limit=1:level=0';
  }
}
