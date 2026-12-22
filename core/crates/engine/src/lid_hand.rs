//! A hand that opens a laptop: its thumb catches the lid's lip at the notch, its fingers lie on
//! top, and the two lift it. Part of the way up the fingers come off over the lid's edge, the
//! thumb pushes it on, and it goes the rest of the way by itself.
//!
//! The hand is a pointing one (`HandModel::pointing_as`), palm down, that goes between the poses
//! `tools/hands/lid.py` fitted to the lid at a few angles. Where it is follows from the lid's own
//! angle, so the two never part while it holds it, whatever moves the lid.
use crate::laptop::LaptopBase;
use crate::mesh::PhoneDims;
use glam::{Mat3, Mat4, Vec2, Vec3};

/// The lid counts as shut under this many degrees, and as opened by a hand from this many on.
pub const SHUT: f32 = 4.0;
pub const OPENED: f32 = 45.0;
/// The hand comes in for this long before the lid stirs, its finger under the lip for the last of it.
const COME: f64 = 0.75;
const REST: f64 = 0.10;
/// It lets go of the lid as it nears this angle (or this much of the way, for one that stops sooner).
const LET_GO: f32 = 62.0;
const LET_GO_OF: f32 = 0.82;
/// How long it takes to leave.
const LEAVE: f64 = 0.95;
/// How the hand holds a lid, by how far that is open, as `tools/hands/lid.py` fitted its poses (it
/// prints this table): the degrees; where the ball of the index finger is, in from the lid's edge
/// and off its back (mm); the forearm's tilt over level and the palm's roll (degrees).
const HOLD: [[f32; 5]; 5] = [[0.0, 50.0, 6.6, -5.5, -185.6], [15.0, 48.0, 6.6, 2.7, -184.0], [30.0, 36.0, 8.6, 12.4, -180.0], [45.0, 4.0, 26.6, 23.6, -172.0], [60.0, -42.0, 32.6, 30.0, -166.7]];
/// The way the arm comes in from the side.
const YAW: f32 = 48.0;
/// The index finger is this far to the side of the laptop's middle: the thumb is at the notch.
const ASIDE: f32 = -0.013;
/// How far the fingers are off the lid as they reach round its lip.
const ROUND: f32 = 0.015;

/// `HOLD` at `deg`, and how far to each of its angles after the first. (Taken over a few degrees,
/// so that nothing turns a corner.)
fn hold(deg: f32) -> ([f32; 4], [f32; 4]) {
    let (mut at, mut to) = ([0.0; 4], [0.0; 4]);
    for near in [-4.0, 0.0, 4.0] {
        let d = (deg + near).clamp(0.0, HOLD[4][0]);
        for (k, w) in HOLD.windows(2).enumerate() {
            let u = ((d - w[0][0]) / (w[1][0] - w[0][0])).clamp(0.0, 1.0);
            to[k] += u / 3.0;
            for j in 0..4 {
                at[j] += (if k == 0 { w[0][j + 1] } else { 0.0 } + (w[1][j + 1] - w[0][j + 1]) * u) / 3.0;
            }
        }
    }
    (at, to)
}

fn ease(x: f64) -> f32 {
    let x = x.clamp(0.0, 1.0) as f32;
    x * x * (3.0 - 2.0 * x)
}

/// `x`, bending over to stay under `top`, from `soft` below it on.
fn capped(x: f32, top: f32, soft: f32) -> f32 {
    let from = top - soft;
    if x <= from { x } else { top - soft * (-(x - from) / soft).exp() }
}

/// One opening of the lid: from shut at `from` to its widest, `deg` degrees, at `to` (it may
/// settle back a little after).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Opening {
    pub from: f64,
    pub to: f64,
    pub deg: f32,
}

/// The times the lid opens from shut. `starts` are the times it may begin to move, `angle` how
/// far open it is (degrees).
pub fn openings(starts: &[f64], angle: impl Fn(f64) -> f32) -> Vec<Opening> {
    const STEP: f64 = 1.0 / 60.0;
    let mut starts = starts.to_vec();
    starts.sort_by(f64::total_cmp);
    let mut out: Vec<Opening> = Vec::new();
    for (i, &s) in starts.iter().enumerate() {
        if angle(s) > SHUT {
            continue;
        }
        let until = starts.get(i + 1).copied().unwrap_or(f64::INFINITY).min(s + 30.0);
        let (mut t, mut from, mut top) = (s, None, angle(s));
        // (until it stands still: a key may hold a moment before it moves)
        let mut still = 0;
        while t < until && still < 30 {
            t += STEP;
            let a = angle(t);
            if a > top + 0.01 {
                from.get_or_insert(t - STEP);
                (top, still) = (a, 0);
            } else {
                still += 1;
            }
        }
        if let Some(from) = from.filter(|_| top >= OPENED) {
            out.push(Opening { from, to: t - still as f64 * STEP, deg: top });
        }
    }
    out
}

/// Where an arm is over a laptop's deck, for a right hand: the middle of its index fingertip's
/// ball, and the forearm's way in degrees of turn (radians): `yaw` in from the side, `slope` over
/// level, `roll` about itself, 0 the palm up and half a turn the palm down.
#[derive(Clone, Copy, Debug)]
pub struct Arm {
    pub ball: Vec3,
    pub yaw: f32,
    pub slope: f32,
    pub roll: f32,
}

impl Arm {
    /// The way the forearm points, level.
    pub fn level(&self, base: &LaptopBase) -> Vec3 {
        -base.dir() * self.yaw.cos() - Vec3::X * self.yaw.sin()
    }

    /// The hand's own space (metres) to the device's; a left hand is the mirror image.
    pub fn place(&self, base: &LaptopBase, unit: f32, left: bool) -> Mat4 {
        let up = base.up();
        let axis = (self.level(base) * self.slope.cos() + up * self.slope.sin()).normalize();
        let palm = Mat3::from_axis_angle(axis, self.roll) * (up - axis * up.dot(axis)).normalize();
        let place = Mat4::from_translation(self.ball) * Mat4::from_mat3(Mat3::from_cols(axis, palm, axis.cross(palm))) * Mat4::from_scale(Vec3::splat(unit));
        if left { Mat4::from_scale(Vec3::new(-1.0, 1.0, 1.0)) * place } else { place }
    }
}

/// When the hand lets go of the lid: as it passes an angle.
pub fn lets_go(o: &Opening, angle: impl Fn(f64) -> f32) -> f64 {
    let let_go = LET_GO.min(o.deg * LET_GO_OF);
    let (mut a, mut b) = (o.from, o.to);
    for _ in 0..24 {
        let m = (a + b) / 2.0;
        if angle(m) < let_go { a = m } else { b = m }
    }
    b
}

/// How many poses `lid.txt` has after its first.
pub const POSES: usize = 6;

/// The hand at one moment of an opening.
#[derive(Clone, Copy, Debug)]
pub struct Opener {
    pub arm: Arm,
    /// How far it is to each of its other poses (`HandModel::pointing_as`): open round the lip,
    /// the holds of a lid open by `HOLD`'s angles, and at ease as it leaves.
    pub to: [[f32; 6]; POSES],
}

/// Where the hand is at `t` (`unit` to a metre), or None while it is out of the picture. One that
/// `stays` doesn't leave when it has let go: it is on its way elsewhere (`pad_hand`).
pub fn placement(d: &PhoneDims, base: &LaptopBase, unit: f32, openings: &[Opening], angle: impl Fn(f64) -> f32, t: f64, stays: bool) -> Option<Opener> {
    let passes = |o: &Opening| if stays { f64::INFINITY } else { lets_go(o, &angle) };
    // (Not one it has left already: the next may have begun.)
    let gone = |o: &Opening| t - passes(o) + 0.12 >= LEAVE;
    let o = openings.iter().find(|o| t < o.to + LEAVE + 1.0 && t > o.from - COME && !gone(o))?;
    let let_go = LET_GO.min(o.deg * LET_GO_OF);
    let passes = passes(o);
    let coming = 1.0 - ((t - (o.from - COME)) / (COME - REST)).clamp(0.0, 1.0);
    let coming = (coming * coming * coming) as f32;
    let leaving = ((t - passes + 0.12) / LEAVE).clamp(0.0, 1.0);
    let deg = capped(if t < o.from { angle(o.from) } else { angle(t) }, let_go, 14.0);
    let (up, front) = (base.up(), base.dir());
    let ([inward, off, slope, roll], holds) = hold(deg);
    // The fingers don't all move at once: the index first, the little finger last.
    const LAG: [f64; 6] = [0.0, 0.05, 0.0, 0.03, 0.07, 0.10];
    let closed = |lag: f64| ease((t - (o.from - 0.36 + lag * 0.6)) / 0.28);
    let eased = |lag: f64| ease((t - (passes - 0.02 + lag)) / 0.45);
    let to = [
        LAG.map(|lag| 1.0 - closed(lag)),
        [holds[0]; 6],
        [holds[1]; 6],
        [holds[2]; 6],
        [holds[3]; 6],
        LAG.map(eased),
    ];
    // The index finger's ball, on the lid's back or over its edge. (The face's edge at the front
    // is its lip: `half_depth` is towards the face.)
    let mm = unit / 1000.0;
    let at = lid_point(d, base, deg, Vec2::new(d.half_h - inward * mm, -d.half_depth - off * mm));
    let turn = deg.to_radians();
    let out = up * turn.cos() - front * turn.sin();
    // Let go, it draws back off the lid's edge before it sinks.
    let (backs, sinks) = (eased(0.0), eased(0.12));
    let mut arm = Arm { ball: Vec3::ZERO, yaw: YAW.to_radians(), slope: slope.to_radians() - 8f32.to_radians() * sinks, roll: roll.to_radians() };
    let level = arm.level(base);
    let axis = (level * slope.to_radians().cos() + up * slope.to_radians().sin()).normalize();
    // Off where it holds: back the way it came, and to its own side.
    let gone = ease(leaving) * leaving as f32;
    let shift = (up * 0.35 - axis * 3.6) * coming - level * 4.2 * gone + front * 0.30 * backs - up * 0.45 * sinks + (out * ROUND + up * 0.002) * unit * (1.0 - closed(0.0));
    arm.ball = Vec3::new(ASIDE * unit, at.x, at.y) + shift;
    Some(Opener { arm, to })
}

/// The arm ends below the shoulder, `ARM` metres from the fingertip. A picture taken from far off is
/// wider than that: the last of it is drawn out, so that it runs out of the picture and its end is
/// never seen. The forearm and the elbow keep their own shape.
pub fn lengthen(vertices: &mut [crate::mesh::Vertex]) {
    const FROM: f32 = ARM - 0.14;
    const MORE: f32 = 9.0;
    // The way the upper arm goes, bent at the elbow: from the middle of its flesh at `FROM` to that at its end.
    let middle = |from: f32, to: f32| {
        let (sum, n) = vertices.iter().filter(|v| (from..to).contains(&-v.pos[0])).fold((Vec3::ZERO, 0.0f32), |(s, n), v| (s + Vec3::from(v.pos), n + 1.0));
        (n > 0.0).then(|| sum / n)
    };
    let (Some(a), Some(b)) = (middle(FROM - 0.02, FROM + 0.02), middle(FROM + 0.06, FROM + 0.10)) else { return };
    let way = (b - a).normalize_or(Vec3::NEG_X);
    for v in vertices {
        let over = (Vec3::from(v.pos) - a).dot(way);
        if over > 0.0 && -v.pos[0] > FROM - 0.1 {
            // (gently at first: no line where it starts)
            v.pos = (Vec3::from(v.pos) + way * over * (MORE - 1.0) * (over / (over + 0.05))).into();
        }
    }
}

/// How far the arm goes from its index fingertip (metres), as `tools/hands/arm.py` builds it.
const ARM: f32 = 0.70;

/// Where a point of the open lid (y, z) is with the lid at `deg` degrees, as the shader turns it.
pub fn lid_point(d: &PhoneDims, base: &LaptopBase, deg: f32, p: Vec2) -> Vec2 {
    let ([c, s, py, pz], [sy, sz, ..]) = base.lid_uniform(d.half_h, d.half_depth, deg / base.rest_deg());
    let q = p - Vec2::new(py, pz);
    Vec2::new(q.x * c - q.y * s + py + sy, q.x * s + q.y * c + pz + sz)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hand::{HandModel, Pointer, Pointing};
    use crate::laptop;
    use crate::mesh::DeviceSize;

    fn hand() -> (HandModel, Pointer) {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        (HandModel::load(&dir.join("hand_r.glb")).unwrap(), Pointer::parse(&std::fs::read_to_string(dir.join("lid.txt")).unwrap()).unwrap())
    }

    fn key(at: f64, deg: f32, takes: f64) -> crate::FoldMarker {
        crate::FoldMarker { at, pose: crate::DuoPose::Open, fold_deg: deg, duration: takes, turned: false }
    }

    /// Millimetres a point is inside a box: over 0 inside.
    fn inside(p: Vec3, half: Vec3) -> f32 {
        (half - p.abs()).min_element()
    }

    #[test]
    fn the_hand_keeps_out_of_the_laptop_and_the_desk() {
        let (model, pose) = hand();
        assert_eq!(pose.poses.len(), POSES);
        let mut bad = Vec::new();
        for size in [DeviceSize::Laptop, DeviceSize::Laptop16] {
            let d = laptop::dims(3024.0 / 1964.0, size);
            let base = d.base.unwrap();
            let unit = 2.0 * d.half_h * d.hardware_scale / 0.212;
            let mm = unit / 1000.0;
            let keys = [key(0.0, 0.0, 0.05), key(1.0, 92.0, 1.5)];
            let angle = |t: f64| laptop::lid_opened_by_hand(&keys, base.rest_deg(), t, |_| 0.0) * base.rest_deg();
            let opened = openings(&[0.0, 1.0], angle);
            assert_eq!(opened.len(), 1, "{opened:?}");
            for left in [false, true] {
                for i in 0..56 {
                    let t = 0.3 + i as f64 * 0.05;
                    let Some(Opener { arm, to }) = placement(&d, &base, unit, &opened, angle, t, false) else { continue };
                    let m = arm.place(&base, unit, left);
                    let mut own = model.pointing_as(&Pointing { of: &pose, to: &to, turning: None });
                    lengthen(&mut own);
                    let ([c, s, py, pz], [sy, sz, ..]) = base.lid_uniform(d.half_h, d.half_depth, angle(t) / base.rest_deg());
                    let (mut lid, mut deck, mut desk) = (f32::MIN, f32::MIN, f32::MIN);
                    for v in own.iter().step_by(7) {
                        let p = m.transform_point3(Vec3::from(v.pos));
                        let q = Vec2::new(p.y - sy - py, p.z - sz - pz);
                        lid = lid.max(inside(Vec3::new(p.x, q.x * c + q.y * s + py - d.centre_y, -q.x * s + q.y * c + pz), Vec3::new(d.half_w, d.half_h, d.half_depth)) / mm);
                        let r = p - base.point(0.0, 0.0, 0.0);
                        let (along, over) = (r.dot(base.dir()), r.dot(base.up()));
                        deck = deck.max(inside(Vec3::new(r.x, along - base.depth / 2.0, over + base.thickness / 2.0), Vec3::new(d.half_w, base.depth / 2.0, base.thickness / 2.0)) / mm);
                        // (past the elbow the arm is drawn out, and out of the picture)
                        if v.pos[0] > -0.42 {
                            desk = desk.max(-(over + base.thickness) / mm);
                        }
                    }
                    // (a fingertip gives a couple of millimetres)
                    if lid > 2.0 || deck > 3.0 || desk > 3.0 {
                        bad.push(format!("{size:?} at {t:.2} s, the lid at {:.0} degrees: {lid:.1} mm into the lid, {deck:.1} into the base, {desk:.1} under the desk", angle(t)));
                    }
                }
            }
        }
        assert!(bad.is_empty(), "{}", bad.join("\n"));
    }

    /// While it holds the lid, the thumb is on its face and, for as long as they lift it, the
    /// fingers on its back; then the lid goes on without it, and the hand leaves without a jump.
    #[test]
    fn the_hand_stays_on_the_lid_until_it_lets_go() {
        let (model, pose) = hand();
        let d = laptop::dims(3024.0 / 1964.0, DeviceSize::Laptop);
        let base = d.base.unwrap();
        let unit = 2.0 * d.half_h / 0.212;
        let mm = unit / 1000.0;
        let keys = [key(0.0, 0.0, 0.05), key(1.0, 92.0, 1.5)];
        let angle = |t: f64| laptop::lid_opened_by_hand(&keys, base.rest_deg(), t, |_| 0.0) * base.rest_deg();
        let opened = openings(&[0.0, 1.0], angle);
        let tip = |t: f64| placement(&d, &base, unit, &opened, angle, t, false).map(|o| o.arm.ball);
        // How far the nearest skin is off the lid's face, and off its back (mm).
        let off = |t: f64| {
            let Opener { arm, to } = placement(&d, &base, unit, &opened, angle, t, false).unwrap();
            let m = arm.place(&base, unit, false);
            let ([c, s, py, pz], [sy, sz, ..]) = base.lid_uniform(d.half_h, d.half_depth, angle(t) / base.rest_deg());
            let (mut face, mut back) = (f32::MAX, f32::MAX);
            for v in model.pointing_as(&Pointing { of: &pose, to: &to, turning: None }) {
                let p = m.transform_point3(Vec3::from(v.pos));
                let q = Vec2::new(p.y - sy - py, p.z - sz - pz);
                let (y, z) = (q.x * c + q.y * s + py, -q.x * s + q.y * c + pz);
                if y < d.half_h && z > 0.0 { face = face.min((z - d.half_depth) / mm) }
                if y < d.half_h && z < 0.0 { back = back.min((-z - d.half_depth) / mm) }
            }
            (face, back)
        };
        let mut t = 1.0;
        while angle(t) < LET_GO - 16.0 {
            let (face, back) = off(t);
            // (shut, the thumb is at the lip's edge, not under it yet)
            assert!(angle(t) < 14.0 || face.abs() < 3.0, "the thumb is {face:.1} mm off the face, the lid at {:.0}", angle(t));
            assert!(angle(t) > 22.0 || back.abs() < 2.5, "the fingers are {back:.1} mm off the back, the lid at {:.0}", angle(t));
            t += 0.04;
        }
        assert!(off(2.3).0 > 20.0, "still on the lid");
        assert!(tip(0.1).is_none() && tip(4.0).is_none(), "in the picture with nothing to do");
        // No step between frames is much longer than the last: 1/60 s apart.
        let path: Vec<Vec3> = (0..240).filter_map(|i| tip(0.26 + i as f64 / 60.0)).collect();
        for w in path.windows(3).skip(1) {
            assert!((w[2] - w[1] - (w[1] - w[0])).length() / mm < 9.0, "a jump of {:.1} mm", (w[2] - w[1] - (w[1] - w[0])).length() / mm);
        }
    }

    #[test]
    fn only_an_opening_from_shut_brings_the_hand() {
        let base = laptop::dims(1.54, DeviceSize::Laptop).base.unwrap();
        let run = |keys: &[crate::FoldMarker]| {
            let starts: Vec<f64> = keys.iter().map(|k| k.at).collect();
            openings(&starts, |t| laptop::lid_opened_by_hand(keys, base.rest_deg(), t, |_| 1.0) * base.rest_deg())
        };
        assert!(run(&[]).is_empty());
        assert!(run(&[key(1.0, 0.0, 1.0)]).is_empty(), "shutting");
        assert!(run(&[key(1.0, 60.0, 1.0), key(4.0, 92.0, 1.0)]).is_empty(), "from half open");
        assert!(run(&[key(1.0, 0.0, 1.0), key(4.0, 20.0, 1.0)]).is_empty(), "only ajar");
        let twice = run(&[key(1.0, 0.0, 1.0), key(4.0, 92.0, 1.0), key(8.0, 0.0, 1.0), key(12.0, 92.0, 2.0)]);
        assert_eq!(twice.len(), 2, "{twice:?}");
        assert!((twice[0].from - 4.0).abs() < 0.05 && (13.6..14.0).contains(&twice[1].to), "{twice:?}");
    }
}
