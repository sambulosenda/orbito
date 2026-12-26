//! Motion presets. Every preset is a pure function of time `t` (seconds), so preview and export
//! evaluate the exact same pose for the same `t` regardless of frame rate or seek order.

use glam::{Mat3, Vec2, Vec3};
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
    /// Arrives from depth, then the view glides slowly round the device and back.
    OrbitGlide,
    /// Seen from above, turning slowly.
    OrbitHigh,
    /// Seen from below, turning slowly: a heroic angle.
    OrbitLow,
    /// Starts lying on its back and stands up to face you.
    RiseUp,
    /// Tumbles forward from face-down onto its screen.
    FlipForward,
    /// Tips back over its top edge from behind and lands facing you.
    FlipBack,
    /// Shows its screen, turns all the way round once, and settles.
    TurnAround,
    /// Starts edge-on and turns to face you.
    TurnFromSide,
    /// Drops in from above and lands with a bounce.
    DropIn,
    /// Rises slowly from below the frame.
    LiftUp,
    /// Pushes in on the top of the screen, holds, and pulls back.
    PushTop,
    /// Pushes in on the middle of the screen, holds, and pulls back.
    PushCenter,
    /// Pushes in on the bottom of the screen, holds, and pulls back.
    PushBottom,
    /// Drifts in from far left and settles with a slow sway.
    DriftAcross,
    /// Floats up out of the distance and hovers.
    HoverIn,
    /// Seen from above as it comes up, then levels out.
    SweepUp,
    /// Twists upright as it comes forward.
    TwistIn,
    /// Pops forward with a lively tilt that settles.
    TiltPop,
    /// Presents the screen, turns to show its side and back, and returns.
    Showcase,
    /// Lies nearly flat and glides across, rising as it goes.
    FlatGlide,
    /// Leans in toward you, then eases back.
    LeanIn,
    /// Drops in hanging from a point above its top edge and swings like a pendulum to rest.
    Dangle,
    /// Lowered slowly from above as if on a rope, swaying a little.
    HoistDown,
    /// Slides out from behind the left edge of the frame, turning to face you.
    EdgeReveal,
    /// Lies on its side, face up, and springs upright.
    RollUp,
    /// Lies flat in the distance, then slowly stands up and comes forward over about six seconds.
    RiseFromAfar,
    /// Starts face down, close to the camera, and tips up to stand facing you.
    TipUp,
    /// Shows its back up close and high, then turns to the front as it sinks into place.
    TurnAndSink,
    /// Swoops in edge-on from far away, comes up close swinging one way then the other, and settles back.
    GrandEntrance,
    /// Starts small and lying flat, then lifts upright and grows to full size.
    RiseAndGrow,
    /// Turns in from the side, then spins all the way round once more and lands facing you.
    DoubleFlip,
    /// Zooms in, looks to one side then the other, and pulls back out.
    ZoomLookAround,
    /// Rises in and settles dead straight, facing you square on, floating a little.
    FrontOn,
}

impl Preset {
    pub const ALL: [Preset; 40] = [
        Preset::FrontOn,
        Preset::RollUp,
        Preset::RiseFromAfar,
        Preset::TipUp,
        Preset::TurnAndSink,
        Preset::GrandEntrance,
        Preset::RiseAndGrow,
        Preset::DoubleFlip,
        Preset::ZoomLookAround,
        Preset::Dangle,
        Preset::HoistDown,
        Preset::EdgeReveal,
        Preset::TiltSlide,
        Preset::Float,
        Preset::ParallaxTilt,
        Preset::ZoomToArea,
        Preset::SpinReveal,
        Preset::SlideIn,
        Preset::Static,
        Preset::OrbitGlide,
        Preset::OrbitHigh,
        Preset::OrbitLow,
        Preset::RiseUp,
        Preset::FlipForward,
        Preset::FlipBack,
        Preset::TurnAround,
        Preset::TurnFromSide,
        Preset::DropIn,
        Preset::LiftUp,
        Preset::PushTop,
        Preset::PushCenter,
        Preset::PushBottom,
        Preset::DriftAcross,
        Preset::HoverIn,
        Preset::SweepUp,
        Preset::TwistIn,
        Preset::TiltPop,
        Preset::Showcase,
        Preset::FlatGlide,
        Preset::LeanIn,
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
            Preset::OrbitGlide => "orbit-glide",
            Preset::OrbitHigh => "orbit-high",
            Preset::OrbitLow => "orbit-low",
            Preset::RiseUp => "rise-up",
            Preset::FlipForward => "flip-forward",
            Preset::FlipBack => "flip-back",
            Preset::TurnAround => "turn-around",
            Preset::TurnFromSide => "turn-from-side",
            Preset::DropIn => "drop-in",
            Preset::LiftUp => "lift-up",
            Preset::PushTop => "push-top",
            Preset::PushCenter => "push-center",
            Preset::PushBottom => "push-bottom",
            Preset::DriftAcross => "drift-across",
            Preset::HoverIn => "hover-in",
            Preset::SweepUp => "sweep-up",
            Preset::TwistIn => "twist-in",
            Preset::TiltPop => "tilt-pop",
            Preset::Showcase => "showcase",
            Preset::FlatGlide => "flat-glide",
            Preset::LeanIn => "lean-in",
            Preset::Dangle => "dangle",
            Preset::HoistDown => "hoist-down",
            Preset::EdgeReveal => "edge-reveal",
            Preset::RollUp => "roll-up",
            Preset::RiseFromAfar => "rise-from-afar",
            Preset::TipUp => "tip-up",
            Preset::TurnAndSink => "turn-and-sink",
            Preset::GrandEntrance => "grand-entrance",
            Preset::RiseAndGrow => "rise-and-grow",
            Preset::DoubleFlip => "double-flip",
            Preset::ZoomLookAround => "zoom-look-around",
            Preset::FrontOn => "front-on",
        }
    }
}

fn deg(d: f64) -> f64 {
    d * PI / 180.0
}

fn lerp(a: f64, b: f64, s: f64) -> f64 {
    a + (b - a) * s
}

/// A phone's place on a desk stand: how it's turned there besides the motion (before and after
/// the motion's own turn), and which way its stand faces.
#[derive(Clone, Copy, Debug)]
pub struct Dock {
    pub before: Mat3,
    pub after: Mat3,
    pub stand_yaw: f32,
}

impl Default for Dock {
    fn default() -> Self {
        Self { before: Mat3::IDENTITY, after: Mat3::IDENTITY, stand_yaw: 0.0 }
    }
}

fn turn(pose: &Pose) -> Mat3 {
    Mat3::from_rotation_y(pose.yaw) * Mat3::from_rotation_x(pose.pitch) * Mat3::from_rotation_z(pose.roll)
}

/// How far below its place a phone may dip as it lands on its stand.
const STAND_GIVE: f32 = 0.05;

/// The top of the desk (and of the stand's base on it), down from the middle of the phone in its place.
const DESK: f32 = -1.236;

/// How much nearer the camera than its middle a phone's nearest corner is, turned like this.
fn reach(turn: &Mat3) -> f32 {
    turn.x_axis.z.abs() * 0.48 + turn.y_axis.z.abs() + turn.z_axis.z.abs() * 0.058
}

/// How far the phone's lowest corner is from its middle, in this pose.
fn lowest(pose: &Pose) -> f32 {
    let turn = turn(pose);
    -(turn.x_axis.y.abs() * 0.48 + turn.y_axis.y.abs() + turn.z_axis.y.abs() * 0.058)
}

/// How much nearer the camera a phone in this pose must be for its stand to be behind it: the
/// most any part of the stand is in front of the phone's near face. The stand is
/// `stage::add_magsafe_stand_at`'s: charging puck, stem and round base.
pub(crate) fn behind(pose: &Pose, dock: &Dock) -> f32 {
    // Half a phone across, up and through.
    const HALF: Vec3 = Vec3::new(0.48, 1.0, 0.058);
    // Clear of it by this much, so none of it glints through at an angle.
    const CLEAR: f32 = 0.015;
    let turn = dock.before * turn(pose) * dock.after;
    let stand = Mat3::from_rotation_y(dock.stand_yaw);
    let at = Vec3::new(pose.x, pose.y, pose.z);
    let ring = |r: f32, i: usize| Vec2::from_angle(i as f32 * std::f32::consts::FRAC_PI_4) * r;
    let puck = (0..8).map(|i| ring(0.235, i).extend(-0.059));
    let stem = (0..=12).map(|i| Vec3::new(0.0, 0.0, -0.13).lerp(Vec3::new(0.0, -1.24, -0.24), i as f32 / 12.0));
    let base = (0..8).map(|i| ring(0.42, i)).map(|p| Vec3::new(p.x, -1.236, p.y - 0.18));
    let to_phone = turn.transpose();
    let ray = to_phone * Vec3::Z;
    puck.chain(stem).chain(base)
        .filter_map(|p| {
            // Where the line from this point toward the camera leaves the phone, if it meets it.
            let from = to_phone * (stand * p - at);
            let (mut enter, mut leave) = (f32::NEG_INFINITY, f32::INFINITY);
            for axis in 0..3 {
                if ray[axis].abs() < 1e-5 {
                    if from[axis].abs() > HALF[axis] {
                        return None;
                    }
                    continue;
                }
                let (a, b) = ((-HALF[axis] - from[axis]) / ray[axis], (HALF[axis] - from[axis]) / ray[axis]);
                enter = enter.max(a.min(b));
                leave = leave.min(a.max(b));
            }
            (enter <= leave).then_some(CLEAR - leave)
        })
        .fold(0.0, f32::max)
}

impl Preset {
    pub fn pose(self, t: f64) -> Pose {
        self.pose_tuned(t, 1.0, 0.5)
    }

    /// `speed` scales the clock (2 = twice as fast). `bounce` 0..1 scales every spring's
    /// damping: 0.5 is the preset as designed, 0 removes overshoot, 1 is very bouncy.
    pub fn pose_tuned(self, t: f64, speed: f64, bounce: f64) -> Pose {
        self.pose_on(false, t, speed, bounce)
    }

    /// The pose of a phone that lives on a desk stand. The presets are made for a phone in empty
    /// space: here it comes down onto its stand, where in the open it would rise from under the
    /// desk, and it keeps far enough in front of the stand, which doesn't move, for none of it to
    /// come through the phone as it turns. At rest it's the same pose. `docks`: the phones that
    /// move by it together. `room`: how much of the motion's own way toward the camera there's room
    /// for (0..1); what keeps the phone in front of its stand comes on top, in full, but takes no
    /// part of the phone further forward than `nearest`.
    pub fn pose_on_stand(self, t: f64, speed: f64, bounce: f64, room: f32, nearest: f32, docks: &[Dock]) -> Pose {
        let from = self.pose_tuned(0.0, speed, bounce).y;
        let raw = |t: f64| {
            let mut pose = self.pose_tuned(t.max(0.0), speed, bounce);
            if pose.z > 0.0 {
                pose.z *= room;
            }
            if from < -0.05 {
                pose.y = -pose.y;
            }
            // (Those that start in place go down only to bring a part of the screen nearer.)
            if from.abs() > 0.05 {
                if pose.y < -STAND_GIVE {
                    // A spring that lands on a stand can't swing far past it,
                    pose.y = -STAND_GIVE + (pose.y + STAND_GIVE) * 0.2;
                }
                // and no corner of the phone goes into the desk.
                pose.y = pose.y.max(DESK - lowest(&pose));
            }
            pose
        };
        // How far forward it has to be around now: the most in the moments either side, evened
        // out, so it's on its way before the stand is met and there's no jump as it is. The
        // moments are on a fixed grid, and what's between two is blended: a phone that meets the
        // stand from one moment to the next would otherwise come forward in steps.
        const STEP: f64 = 0.02;
        const REACH: usize = 12;
        const AROUND: usize = 2 * REACH + 1;
        let now = t * speed.clamp(0.25, 4.0) / STEP;
        let near: [f32; 2 * AROUND + 2] = std::array::from_fn(|i| {
            let pose = raw((now.floor() + i as f64 - AROUND as f64) * STEP / speed.clamp(0.25, 4.0));
            docks.iter().map(|dock| behind(&pose, dock)).fold(0.0, f32::max)
        });
        let evened = |first: usize| {
            (0..AROUND)
                .map(|i| {
                    let most = near[first + i..first + i + AROUND + 1].iter().fold(0.0f32, |a, &b| a.max(b));
                    let weight = 1.0 - (std::f32::consts::TAU * (i as f32 + 1.0) / (AROUND as f32 + 1.0)).cos();
                    most * weight / (AROUND as f32 + 1.0)
                })
                .sum::<f32>()
        };
        let push = evened(0) + (evened(1) - evened(0)) * now.fract() as f32;
        let mut pose = raw(t);
        let front = docks.iter().map(|dock| pose.z + reach(&(dock.before * turn(&pose) * dock.after))).fold(f32::MIN, f32::max);
        pose.z += push.min((nearest - front).max(0.0));
        pose
    }

    /// The pose on a device that is (`laptop`) or isn't a laptop. A laptop's base lies toward the
    /// camera, so the tilt that shows a phone from above lifts the base over the screen and shows
    /// its underside: its orbits have tilts of their own.
    pub fn pose_on(self, laptop: bool, t: f64, speed: f64, bounce: f64) -> Pose {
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
                    // (A laptop settles all but square on: its lid stands upright over the base,
                    // and tipped 6 degrees toward the camera it read as half shut.)
                    pitch: (lerp(deg(48.0), deg(if laptop { 1.5 } else { 6.0 }), sr) + sway_pitch * if laptop { 0.5 } else { 1.0 }) as f32,
                    yaw: (lerp(deg(-32.0), deg(-14.0), sr) + sway_yaw) as f32,
                    roll: lerp(deg(-6.0), deg(0.0), sr) as f32,
                }
            }
            Preset::Float => {
                let s = spring(t - 0.1, 2.0 * PI * 0.6, 1.0);
                let idle = smoothstep(0.1, 0.8, t);
                let tau = 2.0 * PI;
                Pose {
                    x: 0.0,
                    y: (lerp(-0.25, 0.0, s) + 0.045 * (tau * t / 4.2).sin() * idle) as f32,
                    z: lerp(-0.6, 0.0, s) as f32,
                    pitch: (deg(if laptop { 1.5 } else { 4.0 }) + deg(if laptop { 1.2 } else { 2.5 }) * (tau * t / 5.3 + 0.7).sin() * idle) as f32,
                    yaw: (deg(-10.0) + deg(5.0) * (tau * t / 7.1).sin() * idle) as f32,
                    roll: (deg(1.2) * (tau * t / 6.1 + 2.0).sin() * idle) as f32,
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
            Preset::OrbitGlide => orbit(t, deg(6.0), 0.0, &spring),
            // A laptop from above: the lid leaning toward the camera over the whole keyboard.
            Preset::OrbitHigh if laptop => orbit(t, deg(24.0), 0.22, &spring),
            // And from low down: level with the deck, the base a thin edge under the screen. (Any
            // lower and the base rises over the screen's foot.)
            Preset::OrbitLow if laptop => orbit(t, deg(-2.0), 0.0, &spring),
            Preset::OrbitHigh => orbit(t, deg(-32.0), -0.1, &spring),
            Preset::OrbitLow => orbit(t, deg(22.0), 0.12, &spring),
            Preset::RiseUp => {
                let s = spring(t - 0.15, 2.0 * PI * 0.65, 0.7);
                let idle = smoothstep(1.5, 3.0, t);
                Pose {
                    x: 0.0,
                    y: (lerp(-0.9, 0.0, s) + 0.02 * (2.0 * PI * t / 5.0).sin() * idle) as f32,
                    z: lerp(-0.4, 0.0, s) as f32,
                    pitch: lerp(deg(-82.0), deg(4.0), s) as f32,
                    yaw: (deg(-10.0) + deg(4.0) * (2.0 * PI * t / 7.0).sin() * idle) as f32,
                    roll: 0.0,
                }
            }
            Preset::FlipForward => {
                let s = spring(t - 0.15, 2.0 * PI * 0.6, 0.6);
                Pose {
                    x: 0.0,
                    y: lerp(0.5, 0.0, s) as f32,
                    z: lerp(-1.0, 0.0, s) as f32,
                    pitch: lerp(deg(-185.0), deg(5.0), s) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: 0.0,
                }
            }
            Preset::FlipBack => {
                let s = spring(t - 0.15, 2.0 * PI * 0.6, 0.6);
                Pose {
                    x: 0.0,
                    y: lerp(-0.5, 0.0, s) as f32,
                    z: lerp(-1.0, 0.0, s) as f32,
                    pitch: lerp(deg(185.0), deg(4.0), s) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: 0.0,
                }
            }
            Preset::TurnAround => {
                let enter = spring(t - 0.1, 2.0 * PI * 0.7, 0.85);
                let turn = spring(t - 2.2, 2.0 * PI * 0.45, 0.7);
                Pose {
                    x: 0.0,
                    y: lerp(-0.3, 0.0, enter) as f32,
                    z: lerp(-0.8, 0.0, enter) as f32,
                    pitch: deg(4.0) as f32,
                    yaw: (deg(-12.0) + deg(360.0) * turn) as f32,
                    roll: 0.0,
                }
            }
            Preset::TurnFromSide => {
                let s = spring(t - 0.15, 2.0 * PI * 0.6, 0.65);
                Pose {
                    x: lerp(0.6, 0.0, s) as f32,
                    y: 0.0,
                    z: 0.0,
                    pitch: deg(3.0) as f32,
                    yaw: lerp(deg(92.0), deg(-12.0), s) as f32,
                    roll: 0.0,
                }
            }
            Preset::DropIn => {
                let s = spring(t - 0.1, 2.0 * PI * 0.9, 0.42);
                let tip = spring(t - 0.18, 2.0 * PI * 0.8, 0.5);
                Pose {
                    x: 0.0,
                    y: lerp(3.3, 0.0, s) as f32,
                    z: 0.0,
                    pitch: lerp(deg(-14.0), deg(4.0), tip) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: lerp(deg(6.0), 0.0, tip) as f32,
                }
            }
            Preset::LiftUp => {
                let s = spring(t - 0.1, 2.0 * PI * 0.4, 1.0);
                Pose {
                    x: 0.0,
                    y: lerp(-3.2, 0.0, s) as f32,
                    z: 0.0,
                    pitch: lerp(deg(18.0), deg(4.0), s) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: 0.0,
                }
            }
            Preset::PushTop => push(t, 0.55, &spring),
            Preset::PushCenter => push(t, 0.0, &spring),
            Preset::PushBottom => push(t, -0.55, &spring),
            Preset::DriftAcross => {
                let s = spring(t - 0.1, 2.0 * PI * 0.35, 1.0);
                let idle = smoothstep(2.0, 4.0, t);
                let bob = smoothstep(0.1, 1.0, t);
                Pose {
                    x: (lerp(-4.5, 0.0, s) + 0.08 * (2.0 * PI * t / 9.0).sin() * idle) as f32,
                    y: (0.03 * (2.0 * PI * t / 5.5).sin() * bob) as f32,
                    z: lerp(-1.2, 0.0, s) as f32,
                    pitch: deg(5.0) as f32,
                    yaw: (lerp(deg(-38.0), deg(-14.0), s) + deg(4.0) * (2.0 * PI * t / 8.0).sin() * idle) as f32,
                    roll: lerp(deg(4.0), 0.0, s) as f32,
                }
            }
            Preset::HoverIn => {
                let s = spring(t - 0.1, 2.0 * PI * 0.4, 0.95);
                let tau = 2.0 * PI;
                Pose {
                    x: 0.0,
                    y: (lerp(-0.6, 0.0, s) + 0.05 * (tau * t / 3.8).sin() * s) as f32,
                    z: lerp(-5.0, 0.0, s) as f32,
                    pitch: (deg(6.0) + deg(2.0) * (tau * t / 4.6).sin() * s) as f32,
                    yaw: (lerp(deg(-30.0), deg(-12.0), s) + deg(3.0) * (tau * t / 6.4).sin() * s) as f32,
                    roll: (deg(1.5) * (tau * t / 5.2).sin() * s) as f32,
                }
            }
            Preset::SweepUp => {
                let s = spring(t - 0.1, 2.0 * PI * 0.5, 0.8);
                Pose {
                    x: 0.0,
                    y: lerp(-1.6, 0.0, s) as f32,
                    z: lerp(-0.5, 0.0, s) as f32,
                    pitch: lerp(deg(-62.0), deg(5.0), s) as f32,
                    yaw: lerp(deg(8.0), deg(-12.0), s) as f32,
                    roll: 0.0,
                }
            }
            Preset::TwistIn => {
                let s = spring(t - 0.12, 2.0 * PI * 0.6, 0.62);
                Pose {
                    x: 0.0,
                    y: 0.0,
                    z: lerp(-2.4, 0.0, s) as f32,
                    pitch: deg(4.0) as f32,
                    yaw: lerp(deg(-40.0), deg(-12.0), s) as f32,
                    roll: lerp(deg(-95.0), 0.0, s) as f32,
                }
            }
            Preset::FrontOn => {
                // No turn or tilt at any point: it only rises and comes forward, then floats up
                // and down a touch so the held shot still breathes.
                let s = spring(t - 0.1, 2.0 * PI * 0.7, 0.85);
                let idle = smoothstep(1.2, 2.5, t);
                Pose {
                    x: 0.0,
                    y: (lerp(-0.5, 0.0, s) + 0.02 * (2.0 * PI * t / 5.0).sin() * idle) as f32,
                    z: lerp(-1.2, 0.0, s) as f32,
                    pitch: 0.0,
                    yaw: 0.0,
                    roll: 0.0,
                }
            }
            Preset::TiltPop => {
                let s = spring(t - 0.08, 2.0 * PI * 1.1, 0.38);
                Pose {
                    x: 0.0,
                    y: lerp(-0.4, 0.0, s) as f32,
                    z: lerp(-1.6, 0.0, s) as f32,
                    pitch: lerp(deg(28.0), deg(4.0), s) as f32,
                    yaw: lerp(deg(24.0), deg(-12.0), s) as f32,
                    roll: lerp(deg(-10.0), 0.0, s) as f32,
                }
            }
            Preset::Showcase => {
                // Front, then a three-quarter turn to the side, round to the back, and home.
                let enter = spring(t - 0.1, 2.0 * PI * 0.7, 0.85);
                let side = spring(t - 2.0, 2.0 * PI * 0.45, 0.85);
                let back = spring(t - 3.8, 2.0 * PI * 0.45, 0.85);
                let home = spring(t - 5.6, 2.0 * PI * 0.45, 0.8);
                let yaw = deg(-12.0) + deg(80.0) * side + deg(100.0) * back + deg(180.0) * home;
                Pose {
                    x: 0.0,
                    y: lerp(-0.3, 0.0, enter) as f32,
                    z: (lerp(-0.8, 0.0, enter) - 0.25 * side * (1.0 - home)) as f32,
                    pitch: deg(5.0) as f32,
                    yaw: yaw as f32,
                    roll: 0.0,
                }
            }
            Preset::FlatGlide => {
                let s = spring(t - 0.1, 2.0 * PI * 0.35, 1.0);
                let stand = spring(t - 1.2, 2.0 * PI * 0.45, 0.85);
                Pose {
                    x: lerp(3.6, 0.0, s) as f32,
                    y: lerp(-0.7, 0.0, stand) as f32,
                    z: 0.0,
                    pitch: lerp(deg(-70.0), deg(5.0), stand) as f32,
                    yaw: lerp(deg(-30.0), deg(-12.0), s) as f32,
                    roll: lerp(deg(-12.0), 0.0, s) as f32,
                }
            }
            Preset::Dangle => {
                // Falls in on its string, then swings: a damped oscillation about a pivot above.
                let drop = spring(t - 0.05, 2.0 * PI * 0.9, 0.55);
                let swing_t = (t - 0.35).max(0.0);
                let decay = (-swing_t * 0.55 * (2.0 * damp).clamp(0.5, 3.0)).exp();
                let angle = deg(14.0) * decay * (2.0 * PI * swing_t / 1.6).sin() * smoothstep(0.35, 0.65, t);
                let (hx, hy, roll) = hang(angle, 2.2);
                Pose {
                    x: hx as f32,
                    y: (lerp(3.2, 0.0, drop) + hy) as f32,
                    z: 0.0,
                    pitch: deg(4.0) as f32,
                    yaw: (deg(-10.0) + 0.4 * angle) as f32,
                    roll: roll as f32,
                }
            }
            Preset::HoistDown => {
                let s = spring(t - 0.1, 2.0 * PI * 0.32, 1.05);
                let sway = deg(4.0) * (2.0 * PI * t / 3.2).sin() * smoothstep(0.1, 0.8, t) * (1.0 - smoothstep(1.0, 5.0, t));
                let (hx, hy, roll) = hang(sway, 3.0);
                Pose {
                    x: hx as f32,
                    y: (lerp(3.4, 0.0, s) + hy) as f32,
                    z: 0.0,
                    pitch: lerp(deg(-8.0), deg(4.0), s) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: roll as f32,
                }
            }
            Preset::EdgeReveal => {
                let s = spring(t - 0.15, 2.0 * PI * 0.5, 0.85);
                let turn = spring(t - 0.45, 2.0 * PI * 0.55, 0.7);
                Pose {
                    x: lerp(-3.4, 0.0, s) as f32,
                    y: 0.0,
                    z: lerp(-0.6, 0.0, s) as f32,
                    pitch: deg(4.0) as f32,
                    yaw: lerp(deg(70.0), deg(-14.0), turn) as f32,
                    roll: 0.0,
                }
            }
            Preset::RollUp => {
                let s = spring(t - 0.12, 2.0 * PI * 0.6, 0.6);
                Pose {
                    x: 0.0,
                    y: lerp(-0.35, 0.0, s) as f32,
                    z: lerp(-0.4, 0.0, s) as f32,
                    pitch: lerp(deg(-86.0), deg(4.0), s) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: lerp(deg(-90.0), 0.0, s) as f32,
                }
            }
            Preset::RiseFromAfar => {
                // Slow, even cinematic opener: overdamped by default (no overshoot), still responds to Bounce.
                let s = spring(t - 0.1, 2.0 * PI * 0.24, 1.05);
                let stand = spring(t - 0.3, 2.0 * PI * 0.24, 1.05);
                Pose {
                    x: 0.0,
                    y: lerp(0.25, 0.0, s) as f32,
                    z: lerp(-3.6, 0.0, s) as f32,
                    pitch: lerp(deg(-72.0), deg(4.0), stand) as f32,
                    yaw: lerp(deg(-4.0), deg(-10.0), s) as f32,
                    roll: 0.0,
                }
            }
            Preset::TipUp => {
                // Drops in from above, tipped forward, and tips back up to face you.
                let s = spring(t - 0.1, 2.0 * PI * 0.5, 0.85);
                let tip = spring(t - 0.18, 2.0 * PI * 0.45, 0.8);
                Pose {
                    x: 0.0,
                    y: lerp(1.5, 0.0, s) as f32,
                    z: lerp(0.3, 0.0, s) as f32,
                    pitch: lerp(deg(75.0), deg(4.0), tip) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: 0.0,
                }
            }
            Preset::TurnAndSink => {
                let s = spring(t - 0.1, 2.0 * PI * 0.5, 0.85);
                let turn = spring(t - 0.15, 2.0 * PI * 0.5, 0.75);
                Pose {
                    x: 0.0,
                    y: lerp(0.1, 0.0, s) as f32,
                    z: lerp(0.45, 0.0, s) as f32,
                    pitch: lerp(deg(-6.0), deg(4.0), s) as f32,
                    yaw: lerp(deg(-190.0), deg(-10.0), turn) as f32,
                    roll: 0.0,
                }
            }
            Preset::GrandEntrance => {
                let swoop = spring(t - 0.1, 2.0 * PI * 0.45, 0.85);
                let swing = spring(t - 1.6, 2.0 * PI * 0.4, 0.85);
                let settle = spring(t - 3.8, 2.0 * PI * 0.4, 0.9);
                let close = swoop * (1.0 - settle);
                Pose {
                    x: (-0.15 * swing * (1.0 - settle)) as f32,
                    y: (-0.12 * close) as f32,
                    z: (lerp(-5.0, 0.0, swoop) + 0.5 * close) as f32,
                    pitch: (deg(4.0) - deg(14.0) * close) as f32,
                    yaw: (lerp(deg(-89.0), deg(-30.0), swoop) + deg(66.0) * swing - deg(46.0) * settle) as f32,
                    roll: 0.0,
                }
            }
            Preset::RiseAndGrow => {
                let s = spring(t - 0.1, 2.0 * PI * 0.35, 1.0);
                let stand = spring(t - 0.25, 2.0 * PI * 0.38, 0.95);
                Pose {
                    x: 0.0,
                    y: lerp(-0.25, 0.0, s) as f32,
                    z: lerp(-3.4, 0.0, s) as f32,
                    pitch: lerp(deg(-80.0), deg(4.0), stand) as f32,
                    yaw: deg(-10.0) as f32,
                    roll: 0.0,
                }
            }
            Preset::DoubleFlip => {
                let enter = spring(t - 0.1, 2.0 * PI * 0.7, 0.7);
                let spin = spring(t - 1.1, 2.0 * PI * 0.55, 0.7);
                Pose {
                    x: 0.0,
                    y: 0.0,
                    z: (lerp(-0.6, 0.0, enter) - 0.4 * (PI * spin.clamp(0.0, 1.0)).sin()) as f32, // steps back to spin
                    pitch: deg(4.0) as f32,
                    yaw: (lerp(deg(90.0), deg(-10.0), enter) - deg(360.0) * spin) as f32,
                    roll: 0.0,
                }
            }
            Preset::ZoomLookAround => {
                let zin = spring(t - 0.4, 2.0 * PI * 0.5, 0.9);
                let left = spring(t - 1.0, 2.0 * PI * 0.4, 0.85);
                let right = spring(t - 2.4, 2.0 * PI * 0.4, 0.85);
                let zout = spring(t - 3.8, 2.0 * PI * 0.5, 0.9);
                let k = zin * (1.0 - zout);
                Pose {
                    x: 0.0,
                    y: (-0.3 * k) as f32,
                    z: (1.4 * k) as f32,
                    pitch: (deg(4.0) + deg(3.0) * k) as f32,
                    yaw: (deg(-10.0) - deg(35.0) * left + deg(70.0) * right - deg(35.0) * zout) as f32,
                    roll: 0.0,
                }
            }
            Preset::LeanIn => {
                let enter = spring(t - 0.1, 2.0 * PI * 0.7, 0.85);
                let lean = spring(t - 1.4, 2.0 * PI * 0.45, 0.9);
                let back = spring(t - 4.8, 2.0 * PI * 0.45, 0.9);
                let k = lean * (1.0 - back);
                Pose {
                    x: 0.0,
                    y: lerp(-0.3, 0.0, enter) as f32,
                    z: (lerp(-0.8, 0.0, enter) + 1.1 * k) as f32,
                    pitch: (deg(5.0) + deg(10.0) * k) as f32,
                    yaw: (deg(-12.0) + deg(26.0) * k) as f32,
                    roll: (deg(-3.0) * k) as f32,
                }
            }
        }
    }
}

/// Push in on a screen height `focus_y` (device-local, + up), hold, pull back.
fn push(t: f64, focus_y: f64, spring: &dyn Fn(f64, f64, f64) -> f64) -> Pose {
    let zin = spring(t - 1.2, 2.0 * PI * 0.55, 0.85);
    let zout = spring(t - 5.0, 2.0 * PI * 0.55, 0.85);
    let k = zin * (1.0 - zout);
    let enter = spring(t - 0.05, 2.0 * PI * 0.7, 0.9);
    Pose {
        x: 0.0,
        y: (-focus_y * k) as f32,
        z: (lerp(-0.6, 0.0, enter) + 2.3 * k) as f32,
        pitch: lerp(deg(6.0), 0.0, k) as f32,
        yaw: lerp(deg(-14.0), deg(-4.0), (1.0 - enter) + enter * k) as f32,
        roll: 0.0,
    }
}

/// A slow orbit at a fixed pitch: arrives from depth, then turns back and forth.
fn orbit(t: f64, pitch: f64, y: f64, spring: &dyn Fn(f64, f64, f64) -> f64) -> Pose {
    let s = spring(t - 0.1, 2.0 * PI * 0.6, 0.85);
    let turn = deg(-34.0) * (2.0 * PI * t / 11.0).cos();
    Pose {
        x: 0.0,
        y: lerp(y - 0.3, y, s) as f32,
        z: lerp(-1.4, 0.0, s) as f32,
        pitch: lerp(pitch * 1.3, pitch, s) as f32,
        yaw: (lerp(deg(-60.0), 0.0, s) + turn * smoothstep(0.1, 1.5, t)) as f32,
        roll: 0.0,
    }
}

/// A swing of `angle` (radians, counter-clockwise) about a pivot `length` above the device's
/// centre: where the centre ends up, and the turn it has.
fn hang(angle: f64, length: f64) -> (f64, f64, f64) {
    (length * angle.sin(), length - length * angle.cos(), angle)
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
    fn a_phone_on_a_stand_keeps_clear_of_it_and_the_desk() {
        // The first of a group is turned on a stand that isn't, the others with theirs.
        let turned = Mat3::from_rotation_y(0.3);
        let docks = [Dock { after: turned, ..Default::default() }, Dock { after: turned.transpose(), stand_yaw: -0.3, ..Default::default() }];
        for p in Preset::ALL {
            for (speed, bounce, room) in [(1.0, 0.5, 1.0), (2.0, 1.0, 1.0), (1.0, 0.5, 0.5)] {
                // (Those that start in place go down only to bring a part of the screen nearer.)
                let lands = p.pose(0.0).y.abs() > 0.05;
                // The edge of a phone can graze a stand between two frames, never for two running.
                let mut through = false;
                for i in 0..120 {
                    let pose = p.pose_on_stand(i as f64 / 60.0, speed, bounce, room, f32::INFINITY, &docks);
                    let most = docks.iter().map(|dock| behind(&pose, dock)).fold(0.0, f32::max);
                    assert!(!(through && most > 0.03), "{p:?} at {i}: a stand is {most} through its phone");
                    through = most > 0.03;
                    assert!(!lands || pose.y + lowest(&pose) > DESK - 1e-3, "{p:?} at {i}: {} is under the desk", pose.y + lowest(&pose));
                }
            }
        }
        // Where nothing's in the way it's the same pose, and it settles as it does anywhere.
        for (p, t) in [(Preset::Static, 1.0), (Preset::SlideIn, 0.4), (Preset::TiltSlide, 5.0), (Preset::SpinReveal, 5.0)] {
            let pose = p.pose_on_stand(t, 1.0, 0.5, 1.0, f32::INFINITY, &[Dock::default()]);
            assert!((pose.z - p.pose(t).z).abs() < 0.02 && pose.yaw == p.pose(t).yaw, "{p:?}");
        }
        assert!(Preset::TiltSlide.pose_on_stand(0.0, 1.0, 0.5, 1.0, f32::INFINITY, &docks).y > 2.0, "it comes down onto the desk");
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

    #[test]
    fn pitch_directions_match_view_descriptions() {
        // Negative pitch tips the top back (screen faces up, seen from above); positive tips forward (seen from below).
        assert!(Preset::OrbitHigh.pose(3.0).pitch < -0.3, "High Orbit should be seen from above");
        assert!(Preset::OrbitLow.pose(3.0).pitch > 0.2, "Low Orbit should be seen from below");
        assert!(Preset::SweepUp.pose(0.1).pitch < -0.8, "Sweep Up should face up as it rises");
        assert!(Preset::FlatGlide.pose(0.5).pitch < -0.8, "Flat Glide should lie face up");
        // A laptop's are the other way up: tipped toward the camera shows its keyboard from above,
        // and from low down it's tipped back only a little, or its base hides the screen.
        assert!(Preset::OrbitHigh.pose_on(true, 3.0, 1.0, 0.5).pitch > 0.3);
        let low = Preset::OrbitLow.pose_on(true, 3.0, 1.0, 0.5).pitch;
        assert!(low < 0.0 && low > -0.15, "{low}");
        // The two that rest tipped toward the camera rest all but square on, a laptop's lid
        // standing upright over its base.
        for p in [Preset::TiltSlide, Preset::Float] {
            let (on, off) = (p.pose_on(true, 6.0, 1.0, 0.5), p.pose(6.0));
            assert!(on.pitch.abs() < 0.07 && on.pitch < off.pitch, "{p:?} {}", on.pitch);
            assert_eq!((on.yaw, on.x, on.y, on.z), (off.yaw, off.x, off.y, off.z));
        }
        // Every other motion is the same on both.
        for p in Preset::ALL {
            if !matches!(p, Preset::OrbitHigh | Preset::OrbitLow | Preset::TiltSlide | Preset::Float) {
                assert_eq!(p.pose_on(true, 2.3, 1.0, 0.5), p.pose(2.3), "{p:?}");
            }
        }
    }

    #[test]
    fn rise_from_afar_and_dangle_have_no_velocity_kinks() {
        let eps = 0.001;
        // RiseFromAfar starts smoothly from rest at t=0.1 and responds to Bounce.
        let z_before = Preset::RiseFromAfar.pose(0.1 - eps).z;
        let z_at = Preset::RiseFromAfar.pose(0.1).z;
        let z_after = Preset::RiseFromAfar.pose(0.1 + eps).z;
        let dv_rise = ((z_after - z_at) - (z_at - z_before)).abs() / eps as f32;
        assert!(dv_rise < 0.05, "RiseFromAfar velocity kink: {dv_rise}");
        assert!((Preset::RiseFromAfar.pose_tuned(2.0, 1.0, 0.0).z - Preset::RiseFromAfar.pose_tuned(2.0, 1.0, 1.0).z).abs() > 0.5);

        // Dangle starts its pendulum swing smoothly at t=0.35.
        let x_before = Preset::Dangle.pose_tuned(0.35 - eps, 1.0, 1.0).x;
        let x_at = Preset::Dangle.pose_tuned(0.35, 1.0, 1.0).x;
        let x_after = Preset::Dangle.pose_tuned(0.35 + eps, 1.0, 1.0).x;
        let dv_dangle = ((x_after - x_at) - (x_at - x_before)).abs() / eps as f32;
        assert!(dv_dangle < 0.05, "Dangle velocity kink: {dv_dangle}");
    }
}
