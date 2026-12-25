use serde::{Deserialize, Serialize};

const FREQUENCIES: [u32; 10] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const MAX_VOLUME: f64 = 10.0;

#[derive(Debug, Deserialize)]
pub struct AudioEffectSpec {
    gains: Vec<f64>,
    volume: f64,
}

#[derive(Debug, Deserialize)]
struct AudioEffectRequest {
    #[serde(flatten)]
    effect: AudioEffectSpec,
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

fn process(spec: AudioEffectSpec) -> Result<AudioEffectResult, String> {
    if spec.gains.len() != FREQUENCIES.len() {
        return Err(format!("expected 10 EQ gains, got {}", spec.gains.len()));
    }
    if !spec.volume.is_finite() || !(0.0..=MAX_VOLUME).contains(&spec.volume) {
        return Err(format!("volume must be between 0 and {MAX_VOLUME}"));
    }

    let mut filter = String::with_capacity(256);
    for (frequency, raw_gain) in FREQUENCIES.iter().zip(spec.gains.iter()) {
        if !raw_gain.is_finite() {
            return Err("EQ gains must be finite numbers".to_owned());
        }
        let gain = raw_gain.clamp(-12.0, 12.0);
        if gain.abs() < 0.5 {
            continue;
        }
        if !filter.is_empty() {
            filter.push(',');
        }
        use std::fmt::Write as _;
        let _ = write!(filter, "equalizer=f={frequency}:t=q:w=1:g={gain:.1}");
    }
    let limiter_gain = if spec.volume > 1.0 {
        // Volume is stored as a linear ratio (1.0 = 100%), so it is already
        // the correct linear input gain for alimiter.
        Some(spec.volume)
    } else if !filter.is_empty() {
        Some(1.0)
    } else {
        None
    };

    if let Some(gain) = limiter_gain {
        if !filter.is_empty() {
            filter.push(',');
        }
        use std::fmt::Write as _;
        let _ = write!(filter, "alimiter=level_in={gain:.3}:limit=1:level=0");
    }

    Ok(AudioEffectResult {
        filter,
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
        }
    }

    #[test]
    fn builds_ten_band_equalizer_and_limiter() {
        let result = process(AudioEffectSpec {
            gains: vec![6.0, 0.0, -3.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
            volume: 1.0,
        })
        .unwrap();
        assert_eq!(
            result.filter,
            "equalizer=f=31:t=q:w=1:g=6.0,equalizer=f=125:t=q:w=1:g=-3.0,alimiter=level_in=1.000:limit=1:level=0"
        );
        assert_eq!(result.player_volume, 100.0);
    }

    #[test]
    fn boosted_volume_uses_limiter_and_caps_player_volume() {
        let result = process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: 2.0,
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
        })
        .is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![f64::NAN; 10],
            volume: 1.0,
        })
        .is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: f64::MAX,
        })
        .is_err());
        assert!(process(AudioEffectSpec {
            gains: vec![0.0; 10],
            volume: -0.1,
        })
        .is_err());
    }
}
