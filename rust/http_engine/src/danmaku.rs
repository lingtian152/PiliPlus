use serde::Deserialize;

#[derive(Debug, Deserialize)]
struct Track {
    x: f64,
    width: f64,
}

#[derive(Debug, Deserialize)]
pub struct LayoutSpec {
    tracks: Vec<Option<Track>>,
    view_width: f64,
    new_width: f64,
    #[serde(default)]
    fixed_velocity: bool,
}

/// Chooses the first scroll track where a new danmaku cannot overlap the
/// previous one. Mirrors the original Dart layout rules:
/// - the previous item must have fully entered the screen;
/// - when duration-based scrolling is used, a wider new item must not catch
///   up with a narrower predecessor before it leaves the screen.
pub fn select_scroll_track(spec: &LayoutSpec) -> i32 {
    for (index, track) in spec.tracks.iter().enumerate() {
        let Some(track) = track else {
            return index as i32;
        };
        let right = track.x + track.width;
        if spec.view_width < right {
            continue;
        }
        if !spec.fixed_velocity
            && track.width < spec.new_width
            && right * spec.new_width > spec.view_width * (spec.view_width - track.x)
        {
            continue;
        }
        return index as i32;
    }
    -1
}

pub fn select_scroll_track_json(input: &str) -> Result<i32, String> {
    let spec: LayoutSpec = serde_json::from_str(input)
        .map_err(|error| format!("invalid danmaku layout JSON: {error}"))?;
    if !spec.view_width.is_finite()
        || spec.view_width <= 0.0
        || !spec.new_width.is_finite()
        || spec.new_width <= 0.0
    {
        return Err("invalid danmaku layout dimensions".to_owned());
    }
    Ok(select_scroll_track(&spec))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spec(tracks: Vec<Option<Track>>) -> LayoutSpec {
        LayoutSpec {
            tracks,
            view_width: 1000.0,
            new_width: 100.0,
            fixed_velocity: false,
        }
    }

    #[test]
    fn picks_the_first_empty_track() {
        let spec = spec(vec![
            Some(Track {
                x: 950.0,
                width: 100.0,
            }),
            None,
        ]);
        assert_eq!(select_scroll_track(&spec), 1);
    }

    #[test]
    fn skips_a_track_that_is_still_entering() {
        let spec = spec(vec![
            Some(Track {
                x: 900.0,
                width: 200.0,
            }),
            None,
        ]);
        assert_eq!(select_scroll_track(&spec), 1);
    }

    #[test]
    fn fixed_velocity_ignores_catch_up() {
        let mut spec = spec(vec![Some(Track {
            x: 950.0,
            width: 50.0,
        })]);
        assert_eq!(select_scroll_track(&spec), -1);
        spec.fixed_velocity = true;
        assert_eq!(select_scroll_track(&spec), 0);
    }
}
