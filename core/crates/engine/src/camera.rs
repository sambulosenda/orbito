//! Camera moves placed on the timeline, layered over the motion preset. Each is a pure function
//! of time: it eases in, does its move, and eases back to the resting view.

use crate::motion::spring;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MoveKind {
    /// Frames a rectangle of the screen, holds, and returns.
    ZoomToArea,
    /// Swings round the device from one side to the other.
    Orbit,
    /// Moves in closer, holds, and returns.
    PushIn,
    /// Backs away, holds, and returns.
    PullBack,
    /// Looks down from above the device's top and travels to below its bottom.
    Sweep,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CameraMove {
    pub kind: MoveKind,
    /// Output seconds.
    pub start: f64,
    pub end: f64,
    /// 0..1, how strong.
    pub amount: f32,
    /// ZoomToArea: the rectangle on the screen, 0..1 (x right, y down).
    pub rect: [f32; 4],
}

/// The combined effect of the moves active at one moment.
#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub struct CameraOffset {
    /// Zoom towards a screen rectangle: (weight 0..1, [x, y, w, h]).
    pub area: Option<(f32, [f32; 4])>,
    /// Multiplies the camera distance.
    pub dist_scale: f32,
    /// Orbit angles in radians.
    pub yaw: f32,
    pub pitch: f32,
}

const EASE: f64 = 0.6;

/// 0 before and after a move, 1 in its middle, springing in and easing out.
fn envelope(t: f64, start: f64, end: f64) -> f64 {
    let into = spring(t - start, 2.0 * PI * 0.9, 0.9);
    let out = spring(t - (end - EASE), 2.0 * PI * 1.1, 1.0);
    (into * (1.0 - out)).clamp(0.0, 1.0)
}

fn smooth(p: f64) -> f64 {
    let p = p.clamp(0.0, 1.0);
    p * p * (3.0 - 2.0 * p)
}

pub fn offset_at(moves: &[CameraMove], t: f64) -> CameraOffset {
    let mut o = CameraOffset { dist_scale: 1.0, ..Default::default() };
    for m in moves {
        if t < m.start - 0.01 || t > m.end + 1.5 || m.end <= m.start {
            continue;
        }
        let k = envelope(t, m.start, m.end);
        if k <= 1e-4 {
            continue;
        }
        let a = m.amount.clamp(0.0, 1.0) as f64;
        let p = smooth((t - m.start) / (m.end - m.start));
        match m.kind {
            MoveKind::ZoomToArea => {
                if o.area.is_none_or(|(w, _)| (k as f32) > w) {
                    o.area = Some((k as f32, m.rect));
                }
            }
            MoveKind::Orbit => {
                let swing = (0.12 + 0.5 * a) * (p * 2.0 - 1.0);
                o.yaw += (swing * k) as f32;
            }
            MoveKind::PushIn => o.dist_scale *= (1.0 - (0.15 + 0.35 * a) * k) as f32,
            MoveKind::PullBack => o.dist_scale *= (1.0 + (0.1 + 0.35 * a) * k) as f32,
            MoveKind::Sweep => {
                let tilt = (0.15 + 0.35 * a) * (1.0 - 2.0 * p);
                o.pitch += (tilt * k) as f32;
                o.dist_scale *= (1.0 - 0.2 * a * k) as f32;
            }
        }
    }
    o
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mv(kind: MoveKind) -> CameraMove {
        CameraMove { kind, start: 2.0, end: 6.0, amount: 0.5, rect: [0.1, 0.1, 0.4, 0.3] }
    }

    #[test]
    fn moves_rest_outside_their_span() {
        for k in [MoveKind::ZoomToArea, MoveKind::Orbit, MoveKind::PushIn, MoveKind::PullBack, MoveKind::Sweep] {
            let m = [mv(k)];
            for t in [0.0, 1.9, 9.0] {
                let o = offset_at(&m, t);
                assert!(o.area.is_none_or(|(w, _)| w < 0.01), "{k:?} at {t}");
                assert!((o.dist_scale - 1.0).abs() < 0.01 && o.yaw.abs() < 0.01 && o.pitch.abs() < 0.01, "{k:?} at {t}: {o:?}");
            }
        }
    }

    #[test]
    fn push_in_moves_closer_mid_move_and_orbit_swings_both_ways() {
        assert!(offset_at(&[mv(MoveKind::PushIn)], 4.0).dist_scale < 0.8);
        let early = offset_at(&[mv(MoveKind::Orbit)], 2.8).yaw;
        let late = offset_at(&[mv(MoveKind::Orbit)], 5.2).yaw;
        assert!(early < 0.0 && late > 0.0, "{early} {late}");
        let (w, r) = offset_at(&[mv(MoveKind::ZoomToArea)], 4.0).area.unwrap();
        assert!(w > 0.9 && r == [0.1, 0.1, 0.4, 0.3]);
    }
}
