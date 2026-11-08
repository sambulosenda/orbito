//! Motion presets. Every preset is a pure function of time `t` (seconds), so preview and export
//! evaluate the exact same pose for the same `t` regardless of frame rate or seek order.

use std::f64::consts::PI;

/// Closed-form response of a damped spring released from rest at 0 toward a target of 1.
///
/// `omega` is the undamped angular frequency (rad/s), `zeta` the damping ratio
/// (<1 underdamped/bouncy, 1 critically damped, >1 overdamped). Returns 0 for `t <= 0`.
pub fn spring(t: f64, omega: f64, zeta: f64) -> f64 {
    if t <= 0.0 {
        return 0.0;
    }
    if (zeta - 1.0).abs() < 1e-6 {
        return 1.0 - (-omega * t).exp() * (1.0 + omega * t);
    }
    if zeta < 1.0 {
        let wd = omega * (1.0 - zeta * zeta).sqrt();
        let decay = (-zeta * omega * t).exp();
        return 1.0 - decay * ((wd * t).cos() + (zeta * omega / wd) * (wd * t).sin());
    }
    // Overdamped: sum of two decaying exponentials.
    let s = (zeta * zeta - 1.0).sqrt();
    let r1 = -omega * (zeta - s);
    let r2 = -omega * (zeta + s);
    // x(0) = 0 and x'(0) = 0 give c1 + c2 = 1 and c1*r1 + c2*r2 = 0.
    let c1 = r2 / (r2 - r1);
    let c2 = r1 / (r1 - r2);
    1.0 - (c1 * (r1 * t).exp() + c2 * (r2 * t).exp())
}

/// Pose of the phone in world space. Angles in radians, translation in world units
/// (the phone body is 2 units tall).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub pitch: f32,
    pub yaw: f32,
    pub roll: f32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Preset {
    /// Phone springs up into frame while untilting, then floats with a slow parallax sway.
    TiltSlide,
    /// No motion: a straight-on phone. Useful as a reference.
    Static,
    /// Settles in with a small rise, then bobs and sways gently.
    Float,
    /// Springs in from a steep angle, then sweeps slowly left and right for depth.
    ParallaxTilt,
    /// Holds the full phone, pushes in on the top of the screen, then pulls back out.
    ZoomToArea,
    /// Starts showing the back and spins round to the front with a bouncy spring.
    SpinReveal,
    /// Slides in from the right, leaning into the motion, and settles.
    SlideIn,
}

impl Preset {
    pub const ALL: [Preset; 7] = [
        Preset::TiltSlide,
        Preset::Float,
        Preset::ParallaxTilt,
        Preset::ZoomToArea,
        Preset::SpinReveal,
        Preset::SlideIn,
        Preset::Static,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Preset::TiltSlide => "tilt-slide",
            Preset::Static => "static",
            Preset::Float => "float",
            Preset::ParallaxTilt => "parallax-tilt",
            Preset::ZoomToArea => "zoom-to-area",
            Preset::SpinReveal => "spin-reveal",
            Preset::SlideIn => "slide-in",
        }
    }
}

fn deg(d: f64) -> f64 {
    d * PI / 180.0
}

fn lerp(a: f64, b: f64, s: f64) -> f64 {
    a + (b - a) * s
}

impl Preset {
    pub fn pose(self, t: f64) -> Pose {
        self.pose_tuned(t, 1.0, 0.5)
    }

    /// `speed` scales the clock (2 = twice as fast). `bounce` 0..1 scales every spring's
    /// damping: 0.5 is the preset as designed, 0 removes overshoot, 1 is very bouncy.
    pub fn pose_tuned(self, t: f64, speed: f64, bounce: f64) -> Pose {
        let t = t * speed.clamp(0.25, 4.0);
        let damp = 2f64.powf((0.5 - bounce.clamp(0.0, 1.0)) * 2.0);
        let spring = |t: f64, omega: f64, zeta: f64| spring(t, omega, (zeta * damp).clamp(0.15, 2.0));
        match self {
            Preset::Static => Pose { x: 0.0, y: 0.0, z: 0.0, pitch: 0.0, yaw: 0.0, roll: 0.0 },
            Preset::TiltSlide => {
                // Entrance: underdamped spring, slight overshoot, settles in about 1.5 s.
                let start = 0.15;
                let s = spring(t - start, 2.0 * PI * 0.85, 0.62);
                // Rotations settle a little later and softer than position, which reads as weight.
                let sr = spring(t - start - 0.06, 2.0 * PI * 0.7, 0.75);

                // Idle parallax fades in once the entrance has mostly settled.
                let idle = smoothstep(start + 0.8, start + 2.2, t);
                let sway_yaw = deg(7.0) * (2.0 * PI * t / 6.5).sin() * idle;
                let sway_pitch = deg(3.0) * (2.0 * PI * t / 8.3 + 1.1).sin() * idle;
                let float_y = 0.025 * (2.0 * PI * t / 4.7).sin() * idle;

                Pose {
                    x: 0.0,
                    y: (lerp(-2.9, 0.0, s) + float_y) as f32,
                    z: 0.0,
                    pitch: (lerp(deg(48.0), deg(6.0), sr) + sway_pitch) as f32,
                    yaw: (lerp(deg(-32.0), deg(-14.0), sr) + sway_yaw) as f32,
                    roll: lerp(deg(-6.0), deg(0.0), sr) as f32,
                }
            }
            Preset::Float => {
                let s = spring(t - 0.1, 2.0 * PI * 0.6, 1.0);
                let tau = 2.0 * PI;
                Pose {
                    x: 0.0,
                    y: (lerp(-0.25, 0.0, s) + 0.045 * (tau * t / 4.2).sin()) as f32,
                    z: lerp(-0.6, 0.0, s) as f32,
                    pitch: (deg(4.0) + deg(2.5) * (tau * t / 5.3 + 0.7).sin()) as f32,
                    yaw: (deg(-10.0) + deg(5.0) * (tau * t / 7.1).sin()) as f32,
                    roll: (deg(1.2) * (tau * t / 6.1 + 2.0).sin()) as f32,
                }
            }
            Preset::ParallaxTilt => {
                let s = spring(t - 0.1, 2.0 * PI * 0.8, 0.7);
                let sweep = smoothstep(0.6, 1.8, t);
                let tau = 2.0 * PI;
                Pose {
                    x: 0.0,
                    y: 0.0,
                    z: lerp(-1.0, 0.0, s) as f32,
                    pitch: (lerp(deg(25.0), deg(5.0), s) + deg(6.0) * (tau * t / 9.0).cos() * sweep) as f32,
                    yaw: (lerp(deg(-55.0), deg(-18.0), s) + deg(36.0) * (0.5 - 0.5 * (tau * t / 9.0).cos()) * sweep)
                        as f32,
                    roll: 0.0,
                }
            }
            Preset::ZoomToArea => {
                // Push in at 1.5 s, hold, pull back at 5.5 s. Focus: the top part of the screen.
                let zin = spring(t - 1.5, 2.0 * PI * 0.55, 0.85);
                let zout = spring(t - 5.5, 2.0 * PI * 0.55, 0.85);
                let k = zin * (1.0 - zout);
                let focus_y = 0.5; // phone-local y of the area to zoom to (top of screen = ~0.95)
                Pose {
                    x: 0.0,
                    y: (-focus_y * k) as f32,
                    z: (2.4 * k) as f32,
                    pitch: lerp(deg(4.0), 0.0, k) as f32,
                    yaw: lerp(deg(-10.0), 0.0, k) as f32,
                    roll: 0.0,
                }
            }
            Preset::SpinReveal => {
                let s = spring(t - 0.2, 2.0 * PI * 0.7, 0.55);
                let rise = spring(t - 0.1, 2.0 * PI * 0.8, 0.9);
                Pose {
                    x: 0.0,
                    y: lerp(-0.4, 0.0, rise) as f32,
                    z: lerp(-1.2, 0.0, rise) as f32,
                    pitch: lerp(deg(10.0), deg(4.0), s) as f32,
                    yaw: lerp(deg(-190.0), deg(-12.0), s) as f32,
                    roll: 0.0,
                }
            }
            Preset::SlideIn => {
                let s = spring(t - 0.15, 2.0 * PI * 0.75, 0.6);
                // Lean follows velocity: rotation lags position, so it tips into the move and rights itself.
                let lean = spring(t - 0.3, 2.0 * PI * 0.6, 0.65);
                Pose {
                    x: lerp(4.2, 0.0, s) as f32,
                    y: 0.0,
                    z: 0.0,
                    pitch: deg(4.0) as f32,
                    yaw: lerp(deg(40.0), deg(-12.0), lean) as f32,
                    roll: lerp(deg(-8.0), 0.0, lean) as f32,
                }
            }
        }
    }
}

fn smoothstep(e0: f64, e1: f64, x: f64) -> f64 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn spring_starts_at_zero_and_settles_at_one() {
        for zeta in [0.3, 0.62, 1.0, 1.8] {
            assert_eq!(spring(0.0, 10.0, zeta), 0.0);
            assert!((spring(10.0, 10.0, zeta) - 1.0).abs() < 1e-4, "zeta {zeta}");
        }
    }

    #[test]
    fn underdamped_overshoots_critical_does_not() {
        let max = |zeta: f64| (0..2000).map(|i| spring(i as f64 * 0.001, 10.0, zeta)).fold(0.0, f64::max);
        assert!(max(0.4) > 1.05);
        assert!(max(1.0) <= 1.0 + 1e-9);
    }

    #[test]
    fn pose_is_deterministic() {
        for p in Preset::ALL {
            assert_eq!(p.pose(3.21), p.pose(3.21));
        }
    }

    #[test]
    fn every_preset_ends_with_the_phone_in_frame() {
        for p in Preset::ALL {
            let pose = p.pose(12.0);
            assert!(pose.x.abs() < 0.2 && pose.y.abs() < 0.2 && pose.z.abs() < 0.2, "{p:?} {pose:?}");
        }
    }
}
