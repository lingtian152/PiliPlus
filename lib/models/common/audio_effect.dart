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
    this.smartEnabled = false,
    this.smartStrength = _defaultStrength,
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

    final strength = raw['smartStrength'];
    return AudioEffectConfig(
      preset: AudioEffectPreset.fromName(raw['preset']),
      customGains: _parseGains(raw['custom']),
      smartEnabled: raw['smart'] == true,
      smartStrength: _normalizeStrength(strength is num ? strength : null),
    );
  }

  static const frequencies = <int>[
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000,
  ];

  static const _flatGains = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  static const _smartGains = <double>[
    0, 0, 1.2, 0.7, 0.2, -0.3, -0.6, -0.2, 1, 0.5,
  ];

  static const _maxGain = 12.0;
  static const _minStrength = 0.1;
  static const _maxStrength = 1.0;
  static const _defaultStrength = 0.55;

  /// Bands quieter than this are omitted from the filter chain.
  static const _manualThreshold = 0.5;
  static const _smartThreshold = 0.05;

  final AudioEffectPreset preset;
  final List<double> customGains;
  final bool smartEnabled;
  final double smartStrength;

  List<double> get gains => preset.gains ?? customGains;

  /// Builds the EQ chain with the same gain composition as the Rust engine.
  /// Returns an empty string when no band needs processing.
  String get filter {
    final manual = gains;
    final scale = smartEnabled ? _normalizeStrength(smartStrength) : 0.0;
    final threshold = smartEnabled ? _smartThreshold : _manualThreshold;

    return [
      for (var i = 0; i < frequencies.length; i++)
        if (_bandGain(manual, i, scale) case final gain?
            when gain.abs() >= threshold)
          'equalizer=f=${frequencies[i]}:t=q:w=1:g=${gain.toStringAsFixed(1)}',
    ].join(',');
  }

  AudioEffectConfig copyWith({
    AudioEffectPreset? preset,
    List<double>? customGains,
    bool? smartEnabled,
    double? smartStrength,
  }) {
    return AudioEffectConfig(
      preset: preset ?? this.preset,
      customGains: customGains ?? this.customGains,
      smartEnabled: smartEnabled ?? this.smartEnabled,
      smartStrength: smartStrength ?? this.smartStrength,
    );
  }

  Map<String, Object> toJson() => {
    'preset': preset.name,
    'custom': customGains,
    'smart': smartEnabled,
    'smartStrength': smartStrength,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AudioEffectConfig ||
        other.preset != preset ||
        other.smartEnabled != smartEnabled ||
        other.smartStrength != smartStrength ||
        other.customGains.length != customGains.length) {
      return false;
    }
    for (var i = 0; i < customGains.length; i++) {
      if (other.customGains[i] != customGains[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    preset,
    smartEnabled,
    smartStrength,
    Object.hashAll(customGains),
  );

  /// Returns null when the manual gain is invalid, so the band is skipped.
  static double? _bandGain(List<double> manual, int i, double scale) {
    final base = i < manual.length ? manual[i] : 0.0;
    if (!base.isFinite) return null;
    return _clampGain(base + _smartGains[i] * scale);
  }

  static double _clampGain(double gain) => gain.clamp(-_maxGain, _maxGain);

  static double _normalizeStrength(num? value) {
    if (value == null || !value.isFinite) return _defaultStrength;
    return value.toDouble().clamp(_minStrength, _maxStrength);
  }

  static List<double> _parseGains(Object? raw) {
    final values = raw is List ? raw : const [];
    return List<double>.unmodifiable([
      for (var i = 0; i < frequencies.length; i++)
        switch (i < values.length ? values[i] : null) {
          final num v when v.isFinite => _clampGain(v.toDouble()),
          _ => 0.0,
        },
    ]);
  }
}