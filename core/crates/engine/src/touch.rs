//! Touches on the device screen: ripple shapes and the auto-zoom camera, both pure functions of
//! time so preview and export agree.
//!
//! Positions are normalized display coordinates of the video (x right, y down, 0..1). Times are
//! seconds of the *input video*; the engine adds the trim offset before evaluating.

use crate::motion::spring;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TouchPoint {
    pub t: f32,
    pub x: f32,
    pub y: f32,
}

/// One finger down..up. A tap has one or two points; a drag has many.
#[derive(Clone, Debug, PartialEq)]
pub struct TouchTrack {
    /// Sorted by time, at least one point.
    pub points: Vec<TouchPoint>,
}

impl TouchTrack {
    pub fn begin(&self) -> f64 {
        self.points.first().map_or(0.0, |p| p.t as f64)
    }

    pub fn end(&self) -> f64 {
        self.points.last().map_or(0.0, |p| p.t as f64)
    }

    /// Finger position at `t`, clamped to the track's span and interpolated between points.
    pub fn position(&self, t: f64) -> [f32; 2] {
        let pts = &self.points;
        if t <= pts[0].t as f64 {
            return [pts[0].x, pts[0].y];
        }
        for w in pts.windows(2) {
            let (a, b) = (w[0], w[1]);
            if t <= b.t as f64 {
                let s = if b.t > a.t { ((t - a.t as f64) / (b.t - a.t) as f64) as f32 } else { 1.0 };
                return [a.x + (b.x - a.x) * s, a.y + (b.y - a.y) * s];
            }
        }
        let l = pts[pts.len() - 1];
        [l.x, l.y]
    }
}

pub const MAX_VISIBLE: usize = 8;
const RING_LIFE: f64 = 0.6;
const FILL_FADE: f64 = 0.25;

/// Shader data for one visible touch: `[x, y, fill_radius, fill_alpha]` and
/// `[ring_radius, ring_alpha, ring_width, hide_original]`. Radii are in screen heights.
pub fn ripple_uniforms(tracks: &[TouchTrack], t: f64, r0: f32, hide_original: bool) -> Vec<[[f32; 4]; 2]> {
    let mut out = Vec::new();
    if r0 <= 0.0 && !hide_original {
        return out;
    }
    // Most recent first, so a burst of taps keeps the newest ones.
    let mut visible: Vec<&TouchTrack> = tracks
        .iter()
        .filter(|tr| !tr.points.is_empty())
        .filter(|tr| t >= tr.begin() - 0.05 && t <= (tr.end() + FILL_FADE).max(tr.begin() + RING_LIFE))
        .collect();
    visible.sort_by(|a, b| b.begin().total_cmp(&a.begin()));
    for tr in visible.into_iter().take(MAX_VISIBLE) {
        let [x, y] = tr.position(t);
        let age = t - tr.begin();
        let released = (t - tr.end()).max(0.0);
        let (mut fill_r, mut fill_a, mut ring_r, mut ring_a) = (0.0, 0.0, 0.0, 0.0);
        if r0 > 0.0 && age >= 0.0 {
            // Press: the dot springs in (with a little overshoot), swells slightly on release, fades.
            let s_in = spring(age, 2.0 * PI * 3.2, 0.55) as f32;
            fill_r = r0 * (0.55 + 0.45 * s_in) * (1.0 + 0.15 * (released / FILL_FADE).min(1.0) as f32);
            fill_a = 0.5 * (age / 0.04).min(1.0) as f32 * (1.0 - smoothstep(0.0, FILL_FADE, released)) as f32;
            // Ring: expands from the press point and fades.
            if age < RING_LIFE {
                let k = age / RING_LIFE;
                let ease = 1.0 - (1.0 - k).powi(3);
                ring_r = r0 * (1.0 + 1.8 * ease as f32);
                ring_a = 0.85 * ((1.0 - k) * (1.0 - k)) as f32;
            }
        }
        let hide = hide_original && t >= tr.begin() - 0.03 && t <= tr.end() + 0.1;
        out.push([[x, y, fill_r, fill_a], [ring_r, ring_a, r0 * 0.14, if hide { 1.0 } else { 0.0 }]]);
    }
    out
}

fn smoothstep(e0: f64, e1: f64, x: f64) -> f64 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Auto-zoom state at `t`: how far zoomed in (0..1) and the screen point to zoom towards.
/// Taps closer together than the hold time form one push-in; within it the focus glides from tap
/// to tap.
pub fn zoom_at(tracks: &[TouchTrack], t: f64, hold: f64) -> (f32, [f32; 2]) {
    let mut sorted: Vec<&TouchTrack> = tracks.iter().filter(|tr| !tr.points.is_empty()).collect();
    sorted.sort_by(|a, b| a.begin().total_cmp(&b.begin()));
    let mut best = (0.0f64, [0.5f32, 0.5f32]);
    let mut i = 0;
    while i < sorted.len() {
        // Gather one cluster.
        let mut j = i + 1;
        let mut cluster_end = sorted[i].end();
        while j < sorted.len() && sorted[j].begin() - (cluster_end + hold) < 0.6 {
            cluster_end = cluster_end.max(sorted[j].end());
            j += 1;
        }
        let cluster = &sorted[i..j];
        let start = cluster[0].begin() - 0.45;
        let end = cluster_end + hold;
        let k = spring(t - start, 2.0 * PI * 0.9, 0.9) * (1.0 - spring(t - end, 2.0 * PI * 0.7, 0.95));
        if k > best.0 {
            let mut f = cluster[0].position(cluster[0].begin());
            for tr in &cluster[1..] {
                let s = spring(t - (tr.begin() - 0.3), 2.0 * PI * 1.0, 0.85) as f32;
                let p = tr.position(tr.begin());
                f = [f[0] + (p[0] - f[0]) * s, f[1] + (p[1] - f[1]) * s];
            }
            best = (k, f);
        }
        i = j;
    }
    (best.0.clamp(0.0, 1.0) as f32, best.1)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tap(t: f32, x: f32, y: f32) -> TouchTrack {
        TouchTrack { points: vec![TouchPoint { t, x, y }, TouchPoint { t: t + 0.08, x, y }] }
    }

    #[test]
    fn ripple_appears_then_disappears() {
        let tracks = [tap(1.0, 0.3, 0.6)];
        assert!(ripple_uniforms(&tracks, 0.5, 0.03, false).is_empty());
        let mid = ripple_uniforms(&tracks, 1.15, 0.03, false);
        assert_eq!(mid.len(), 1);
        assert!(mid[0][0][3] > 0.1 && mid[0][1][1] > 0.1);
        assert!(ripple_uniforms(&tracks, 2.0, 0.03, false).is_empty());
    }

    #[test]
    fn drag_position_interpolates() {
        let tr = TouchTrack {
            points: vec![TouchPoint { t: 0.0, x: 0.0, y: 0.0 }, TouchPoint { t: 1.0, x: 1.0, y: 0.5 }],
        };
        assert_eq!(tr.position(0.5), [0.5, 0.25]);
        assert_eq!(tr.position(5.0), [1.0, 0.5]);
    }

    #[test]
    fn zoom_pushes_in_around_taps_and_settles_back() {
        let tracks = [tap(2.0, 0.2, 0.3)];
        assert!(zoom_at(&tracks, 0.5, 1.0).0 < 0.01);
        let (k, f) = zoom_at(&tracks, 2.5, 1.0);
        assert!(k > 0.8, "{k}");
        assert_eq!(f, [0.2, 0.3]);
        assert!(zoom_at(&tracks, 8.0, 1.0).0 < 0.01);
    }
}
