use serde::{Deserialize, Serialize};

const FREQUENCIES: [u32; 10] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const MAX_VOLUME: f64 = 10.0;

#[derive(Debug, Deserialize)]
pub struct AudioEffectSpec {
    gains: Vec<f64>,
    volume: f64,
    #[serde(default)]
    smart_enabled: bool,
    #[serde(default = "default_smart_strength")]
    smart_strength: f64,
}

fn default_smart_strength() -> f64 {
    0.55
}

#[derive(Debug, Serialize, PartialEq)]
pub struct AudioEffectResult {
    pub filter: String,
    pub player_volume: f64,
    pub limiter_gain: Option<f64>,
}

pub fn process_json(input: &str) -> Result<serde_json::Value, String> {
    let spec: AudioEffectSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid audio effect JSON: {error}"))?;
    let result = process(spec)?;
    serde_json::to_value(result)
        .map_err(|error| format!("audio effect serialization failed: {error}"))
}

fn smart_eq_filter(strength: f64) -> String {
    let strength = strength.clamp(0.1, 1.0);
    let attack = (140.0 - strength * 80.0).round() as u32;
    let release = (500.0 - strength * 220.0).round() as u32;
    let ratio = 1.1 + strength * 0.9;
    let range = 1.0 + strength * 2.0;
    let bands = FREQUENCIES
        .iter()
        .map(|frequency| {
            format!(
                "adynamicequalizer=threshold=0:dfrequency={frequency}:dqfactor=1:tfrequency={frequency}:tqfactor=1:attack={attack}:release={release}:ratio={ratio:.2}:makeup=0:range={range:.1}:mode=boostbelow:auto=adaptive"
            )
        })
        .collect::<Vec<_>>()
        .join(",");
    format!("lavfi=[{bands}]")
}

fn process(spec: AudioEffectSpec) -> Result<AudioEffectResult, String> {
    if spec.gains.len() != FREQUENCIES.len() {
        return Err(format!("expected 10 EQ gains, got {}", spec.gains.len()));
    }
    if !spec.volume.is_finite() || !(0.0..=MAX_VOLUME).contains(&spec.volume) {
        return Err(format!("volume must be between 0 and {MAX_VOLUME}"));
    }
    if !spec.smart_strength.is_finite() || !(0.1..=1.0).contains(&spec.smart_strength) {
        return Err("smart EQ strength must be between 0.1 and 1.0".to_owned());
    }

    let mut filters = Vec::with_capacity(12);
    for (frequency, raw_gain) in FREQUENCIES.iter().zip(spec.gains.iter()) {
        if !raw_gain.is_finite() {
            return Err("EQ gains must be finite numbers".to_owned());
        }
        let gain = raw_gain.clamp(-12.0, 12.0);
        if gain.abs() < 0.5 {
            continue;
        }
        filters.push(format!("equalizer=f={frequency}:t=q:w=1:g={gain:.1}"));
    }

    if spec.smart_enabled {
        filters.push(smart_eq_filter(spec.smart_strength));
    }

    let limiter_gain = if spec.volume > 1.0 {
        let db = (60.0 * spec.volume.log10()).round() / 2.0;
        Some(10.0_f64.powf(db / 20.0))
    } else if !filters.is_empty() {
        Some(1.0)
    } else {
        None
    };

    if let Some(gain) = limiter_gain {
        filters.push(format!("alimiter=level_in={gain:.3}:limit=1:level=0"));
    }

    Ok(AudioEffectResult {
        filter: filters.join(","),
        player_volume: if spec.volume > 1.0 {
            100.0
        } else {
            spec.volume * 100.0
        },
        limiter_gain,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn flat_spec(volume: f64) -> AudioEffectSpec {
        AudioEffectSpec {
            gains: vec![0.0; 10],
            volume,
            smart_enabled: false,
            smart_strength: 0.55,
        }
    }

    #[test]
    fn builds_ten_band_equalizer_and_limiter() {
        let result = process(AudioEffectSpec {
            gains: vec![6.0, 0.0, -3.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            volume: 1.0,
            smart_enabled: false,
            smart_strength: 0.55,
        })
        .unwrap();
        assert_eq!(
            result.filter,
            "equalizer=f=31:t=q:w=1:g=6.0,equalizer=f=125:t=q:w=1:g=-3.0,alimiter=level_in=1.000:limit=1:level=0"
        );
        assert_eq!(result.player_volume, 100.0);
    }

    #[test]
    fn smart_eq_builds_adaptive_filters_for_all_bands() {
        let mut spec = flat_spec(1.0);
        spec.smart_enabled = true;
        let result = process(spec).unwrap();
        assert!(result.filter.starts_with("lavfi=[adynamicequalizer="));
        assert!(result.filter.contains("auto=adaptive"));
        assert!(result.filter.contains("dfrequency=16000"));
        assert!(result.filter.ends_with("alimiter=level_in=1.000:limit=1:level=0"));
    }

    #[test]
    fn smart_strength_changes_dynamic_range() {
        let low = smart_eq_filter(0.1);
        let high = smart_eq_filter(1.0);
        assert_ne!(low, high);
        assert!(high.contains("range=3.0"));
        assert!(low.contains("range=1.2"));
    }

    #[test]
    fn boosted_volume_uses_limiter_and_caps_player_volume() {
        let result = process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: 2.0,
            smart_enabled: false,
            smart_strength: 0.55,
        })
        .unwrap();
        assert_eq!(result.player_volume, 100.0);
        assert!(result.limiter_gain.unwrap() > 1.0);
        assert!(result.filter.starts_with("alimiter="));
    }

    #[test]
    fn flat_eq_at_normal_volume_has_no_filter() {
        let result = process(flat_spec(0.8)).unwrap();
        assert!(result.filter.is_empty());
        assert_eq!(result.player_volume, 80.0);
        assert_eq!(result.limiter_gain, None);
    }

    #[test]
    fn rejects_invalid_gain_count_and_nan() {
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 9],
            volume: 1.0,
            smart_enabled: false,
            smart_strength: 0.55,
        }).is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![f64::NAN; 10],
            volume: 1.0,
            smart_enabled: false,
            smart_strength: 0.55,
        }).is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: f64::MAX,
            smart_enabled: false,
            smart_strength: 0.55,
        }).is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: -0.1,
            smart_enabled: false,
            smart_strength: 0.55,
        }).is_err());
    }
}
