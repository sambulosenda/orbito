//! Device transitions at cuts: the device leaves before the cut and the next shot's device
//! arrives after it. The picture changes at the cut itself, while the device is off screen or
//! edge-on, so no second video is needed.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TransitionKind {
    /// Out to the left, in from the right.
    Slide,
    /// Turns edge-on around its vertical axis and back.
    Flip,
    /// Tips back edge-on around its horizontal axis and forward again.
    Tumble,
    /// Falls out of the bottom, drops in from the top and settles.
    Drop,
    /// Flies through the camera, and the next one arrives from far behind.
    Push,
    /// Smoothly dissolves the device out through the background and back in.
    Fade,
    /// Smoothly dips the whole scene to black across the cut and rises back up.
    DipToBlack,
}

/// A transition centred on the cut at `at` (output seconds), lasting `duration` in all.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DeviceTransition {
    pub at: f64,
    pub kind: TransitionKind,
    pub duration: f64,
}

/// What a transition adds to the device's pose. Offsets are in frame sizes (x: widths,
/// y: heights, z: resting camera distances, + toward the camera); angles in radians.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TransitionPose {
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw: f32,
    pub pitch: f32,
    /// How much of the shadow is left (a device far behind or flying at the camera casts none
    /// that makes sense on the backdrop).
    pub shadow: f32,
    /// Device opacity (1 normal .. 0 invisible during Fade).
    pub opacity: f32,
    /// Scene dip-to-black factor (0 normal .. 1 solid black during DipToBlack).
    pub dip: f32,
}

impl Default for TransitionPose {
    fn default() -> Self {
        TransitionPose { x: 0.0, y: 0.0, z: 0.0, yaw: 0.0, pitch: 0.0, shadow: 1.0, opacity: 1.0, dip: 0.0 }
    }
}

fn ease_in(p: f64) -> f64 {
    p * p * p
}

fn ease_out(q: f64) -> f64 {
    1.0 - (1.0 - q).powi(3)
}

/// Ease out with one small overshoot (lands, passes a little, settles).
fn back_out(q: f64) -> f64 {
    let c = 1.4;
    let x = q - 1.0;
    1.0 + (c + 1.0) * x * x * x + c * x * x
}

/// The transition offset at output time `t` (zero away from any transition).
pub fn pose_at(list: &[DeviceTransition], t: f64) -> TransitionPose {
    for tr in list {
        let half = (tr.duration * 0.5).max(0.05);
        if t < tr.at - half || t >= tr.at + half {
            continue;
        }
        // Leaving: 0 -> 1 out; arriving: 1 -> 0 out (how far from rest).
        let (away, leaving) = if t < tr.at {
            (ease_in(((t - (tr.at - half)) / half).clamp(0.0, 1.0)), true)
        } else {
            let q = ((t - tr.at) / half).clamp(0.0, 1.0);
            (1.0 - if tr.kind == TransitionKind::Drop { back_out(q) } else { ease_out(q) }, false)
        };
        let a = away as f32;
        let side = if leaving { -1.0 } else { 1.0 };
        let right_angle = std::f32::consts::FRAC_PI_2;
        return match tr.kind {
            TransitionKind::Slide => TransitionPose { x: side * a * 1.15, ..Default::default() },
            TransitionKind::Flip => TransitionPose { yaw: -side * a * right_angle, ..Default::default() },
            TransitionKind::Tumble => TransitionPose { pitch: -side * a * right_angle, ..Default::default() },
            TransitionKind::Drop => TransitionPose { y: side * a * 1.2, ..Default::default() },
            TransitionKind::Push => TransitionPose {
                z: if leaving { a * 0.9 } else { -a * 3.0 },
                shadow: (1.0 - a * 1.5).max(0.0),
                ..Default::default()
            },
            TransitionKind::Fade => {
                let op = (1.0 - a).clamp(0.0, 1.0);
                TransitionPose { shadow: op, opacity: op, ..Default::default() }
            }
            TransitionKind::DipToBlack => TransitionPose {
                dip: a.clamp(0.0, 1.0),
                ..Default::default()
            },
        };
    }
    TransitionPose::default()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn one(kind: TransitionKind) -> Vec<DeviceTransition> {
        vec![DeviceTransition { at: 2.0, kind, duration: 1.0 }]
    }

    #[test]
    fn at_rest_away_from_the_cut() {
        for t in [0.0, 1.49, 2.5, 4.0] {
            assert_eq!(pose_at(&one(TransitionKind::Slide), t), TransitionPose::default(), "t={t}");
        }
    }

    #[test]
    fn device_is_out_of_frame_or_edge_on_at_the_cut() {
        let eps = 1e-6;
        assert!(pose_at(&one(TransitionKind::Slide), 2.0 - eps).x < -1.1);
        assert!(pose_at(&one(TransitionKind::Slide), 2.0).x > 1.1);
        let f = pose_at(&one(TransitionKind::Flip), 2.0 - eps).yaw.abs();
        assert!((f - std::f32::consts::FRAC_PI_2).abs() < 1e-3);
        assert!(pose_at(&one(TransitionKind::Drop), 2.0).y > 1.1);
        assert!(pose_at(&one(TransitionKind::Push), 2.0 - eps).z > 0.85);
    }

    #[test]
    fn arrives_settled() {
        for k in [
            TransitionKind::Slide,
            TransitionKind::Flip,
            TransitionKind::Tumble,
            TransitionKind::Drop,
            TransitionKind::Push,
            TransitionKind::Fade,
            TransitionKind::DipToBlack,
        ] {
            let p = pose_at(&one(k), 2.4999);
            assert!(
                p.x.abs() < 0.01
                    && p.y.abs() < 0.01
                    && p.z.abs() < 0.01
                    && p.yaw.abs() < 0.01
                    && p.pitch.abs() < 0.01
                    && (p.opacity - 1.0).abs() < 0.01
                    && p.dip.abs() < 0.01,
                "{k:?} {p:?}"
            );
        }
    }

    #[test]
    fn fade_and_dip_reach_extremes_at_cut() {
        let eps = 1e-6;
        let f_pre = pose_at(&one(TransitionKind::Fade), 2.0 - eps);
        let f_at = pose_at(&one(TransitionKind::Fade), 2.0);
        assert!(f_pre.opacity < 1e-3 && f_at.opacity < 1e-3);
        assert!(f_pre.shadow < 1e-3 && f_at.shadow < 1e-3);
        assert_eq!(f_at.dip, 0.0);

        let d_pre = pose_at(&one(TransitionKind::DipToBlack), 2.0 - eps);
        let d_at = pose_at(&one(TransitionKind::DipToBlack), 2.0);
        assert!(d_pre.dip > 0.999 && d_at.dip > 0.999);
        assert_eq!(d_at.opacity, 1.0);
    }
}
