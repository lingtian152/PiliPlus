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

#[derive(Debug, Deserialize)]
struct AudioEffectRequest {
    #[serde(flatten)]
    effect: AudioEffectSpec,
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
    let request: AudioEffectRequest = serde_json::from_str(input)
        .map_err(|error| format!("invalid audio effect JSON: {error}"))?;
    let result = process(request.effect)?;
    serde_json::to_value(result)
        .map_err(|error| format!("audio effect serialization failed: {error}"))
}

/// A gentle ten-band clarity curve. It is blended with the user's EQ before
/// filter generation so each frequency gets one predictable filter stage.
fn smart_eq_gains(strength: f64) -> [f64; 10] {
    let strength = strength.clamp(0.1, 1.0);
    [0.0, 0.0, 1.2, 0.7, 0.2, -0.3, -0.6, -0.2, 1.0, 0.5].map(|gain| gain * strength)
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

    let smart_gains = if spec.smart_enabled {
        smart_eq_gains(spec.smart_strength)
    } else {
        [0.0; 10]
    };
    let mut filters = Vec::with_capacity(12);
    for ((frequency, raw_gain), smart_gain) in
        FREQUENCIES.iter().zip(spec.gains.iter()).zip(smart_gains)
    {
        if !raw_gain.is_finite() {
            return Err("EQ gains must be finite numbers".to_owned());
        }
        let gain = (raw_gain + smart_gain).clamp(-12.0, 12.0);
        let threshold = if spec.smart_enabled { 0.05 } else { 0.5 };
        if gain.abs() < threshold {
            continue;
        }
        filters.push(format!("equalizer=f={frequency}:t=q:w=1:g={gain:.1}"));
    }
    let limiter_gain = if spec.volume > 1.0 {
        // Volume is stored as a linear ratio (1.0 = 100%), so it is already
        // the correct linear input gain for alimiter.
        Some(spec.volume)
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
    fn smart_eq_uses_compatible_equalizer_filters() {
        let mut spec = flat_spec(1.0);
        spec.smart_enabled = true;
        let result = process(spec).unwrap();
        assert!(result.filter.starts_with("equalizer=f=125:t=q:w=1:g="));
        assert!(result.filter.contains("equalizer=f=8000:t=q:w=1:g="));
        assert!(!result.filter.contains("adynamicequalizer"));
        assert!(result
            .filter
            .ends_with("alimiter=level_in=1.000:limit=1:level=0"));
    }

    #[test]
    fn smart_strength_changes_profile_gain() {
        let low = smart_eq_gains(0.1);
        let high = smart_eq_gains(1.0);
        assert_ne!(low, high);
        assert_eq!(high[2], 1.2);
        assert!((low[2] - 0.12).abs() < f64::EPSILON);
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
    fn avoids_filters_missing_from_android_libmpv() {
        let result = process(AudioEffectSpec {
            gains: vec![4.0, 3.0, 2.0, 0.0, -1.0, -1.0, 0.0, 2.0, 3.0, 4.0],
            volume: 1.2,
            smart_enabled: true,
            smart_strength: 0.55,
        })
        .unwrap();
        assert!(!result.filter.contains("extrastereo"));
        assert!(!result.filter.contains("volume="));
        assert!(!result.filter.contains("adynamicequalizer"));
        assert!(result
            .filter
            .ends_with("alimiter=level_in=1.200:limit=1:level=0"));
    }

    #[test]
    fn rejects_invalid_gain_count_and_nan() {
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 9],
            volume: 1.0,
            smart_enabled: false,
            smart_strength: 0.55,
        })
        .is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![f64::NAN; 10],
            volume: 1.0,
            smart_enabled: false,
            smart_strength: 0.55,
        })
        .is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: f64::MAX,
            smart_enabled: false,
            smart_strength: 0.55,
        })
        .is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: -0.1,
            smart_enabled: false,
            smart_strength: 0.55,
        })
        .is_err());
    }
}
