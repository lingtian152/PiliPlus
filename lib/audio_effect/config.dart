import 'dart:convert';

/// Built-in EQ curves. The gain list is ordered by [AudioEffectConfig.frequencies].
enum AudioEffectPreset {
  off('关闭', AudioEffectConfig._flatGains),
  concert('演唱会', <double>[4, 3, 2, 0, -1, -1, 0, 2, 3, 4]),
  cinema('影院', <double>[5, 4, 2, 0, -2, -1, 1, 3, 5, 6]),
  vocal('人声', <double>[-2, -1, 0, 1, 3, 4, 3, 1, 0, -1]),
  bass('低音增强', <double>[6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
  treble('高音增强', <double>[0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
  custom('自定义', null);

  const AudioEffectPreset(this.label, this.gains);

  final String label;

  /// Null for [custom], whose gains are stored in the config.
  final List<double>? gains;

  static AudioEffectPreset fromName(Object? name) =>
      values.firstWhere((item) => item.name == name, orElse: () => off);
}

/// Persisted 10-band equalizer configuration.
class AudioEffectConfig {
  const AudioEffectConfig({
    this.preset = AudioEffectPreset.off,
    this.customGains = _flatGains,
  });

  factory AudioEffectConfig.fromJson(Object? raw) {
    if (raw is String) {
      try {
        return AudioEffectConfig.fromJson(jsonDecode(raw));
      } on FormatException {
        return const AudioEffectConfig();
      }
    }
    if (raw is! Map) return const AudioEffectConfig();

    return AudioEffectConfig(
      preset: AudioEffectPreset.fromName(raw['preset']),
      customGains: _parseGains(raw['custom']),
    );
  }

  static const frequencies = <int>[
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static const _flatGains = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  static const _maxGain = 12.0;

  /// Bands quieter than this are omitted from the filter chain.
  static const _threshold = 0.5;

  final AudioEffectPreset preset;
  final List<double> customGains;

  List<double> get gains => preset.gains ?? customGains;

  /// Builds the mpv equalizer chain. Returns an empty string when no band
  /// needs processing, so flat presets stay completely transparent.
  String get filter {
    final currentGains = gains;
    return [
      for (var i = 0; i < frequencies.length; i++)
        if (_bandGain(currentGains, i) case final gain?
            when gain.abs() >= _threshold)
          'equalizer=f=${frequencies[i]}:t=q:w=1:g=${gain.toStringAsFixed(1)}',
    ].join(',');
  }

  AudioEffectConfig copyWith({
    AudioEffectPreset? preset,
    List<double>? customGains,
  }) {
    return AudioEffectConfig(
      preset: preset ?? this.preset,
      customGains: customGains ?? this.customGains,
    );
  }

  Map<String, Object> toJson() => {
    'preset': preset.name,
    'custom': customGains,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AudioEffectConfig ||
        other.preset != preset ||
        other.customGains.length != customGains.length) {
      return false;
    }
    for (var i = 0; i < customGains.length; i++) {
      if (other.customGains[i] != customGains[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(preset, Object.hashAll(customGains));

  /// Returns null when the manual gain is invalid, so the band is skipped.
  static double? _bandGain(List<double> gains, int i) {
    final base = i < gains.length ? gains[i] : 0.0;
    if (!base.isFinite) return null;
    return base.clamp(-_maxGain, _maxGain);
  }

  static List<double> _parseGains(Object? raw) {
    final values = raw is List ? raw : const [];
    return List<double>.unmodifiable([
      for (var i = 0; i < frequencies.length; i++)
        switch (i < values.length ? values[i] : null) {
          final num v when v.isFinite => v.toDouble().clamp(
            -_maxGain,
            _maxGain,
          ),
          _ => 0.0,
        },
    ]);
  }
}

/// Compiled playback settings for the native mpv/libavfilter audio chain.
///
/// EQ is described in Dart, while libavfilter applies the chain to decoded
/// audio. Keeping the plan as a value makes the filter string and player gain
/// derive from the same bounded volume value.
class AudioEffectPlan {
  const AudioEffectPlan({required this.filter, required this.playerVolume});

  static const maxVolume = 10.0;

  factory AudioEffectPlan.fromConfig(
    AudioEffectConfig config,
    double volume,
  ) {
    final safeVolume = volume.isFinite
        ? volume.clamp(0.0, maxVolume).toDouble()
        : 1.0;
    final equalizer = config.filter;
    final limiter = safeVolume > 1.0
        ? 'alimiter=level_in=${safeVolume.toStringAsFixed(3)}:limit=1:level=0'
        : null;
    return AudioEffectPlan(
      filter: [
        if (equalizer.isNotEmpty) equalizer,
        ?limiter,
        if (limiter == null && equalizer.isNotEmpty)
          'alimiter=level_in=1:limit=1:level=0',
      ].join(','),
      playerVolume: safeVolume > 1.0 ? 100.0 : (safeVolume * 100).toDouble(),
    );
  }

  final String filter;
  final double playerVolume;
}
