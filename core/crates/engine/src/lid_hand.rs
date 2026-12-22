//! A hand that opens a laptop: its index finger catches the lid's lip at the front, pushes it
//! up and back, and lets it go on by itself while the hand draws away.
//!
//! The hand is a pointing one (`HandModel::pointing_as`), palm up, that goes between a few poses.
//! Where it is follows from the lid's own angle, so the two never part while it pushes, whatever
//! moves the lid.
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
/// The fingertip is a ball of this radius (metres): the hand's own space has its middle at 0.
const TIP: f32 = 0.0072;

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

/// The hand at one moment of an opening.
#[derive(Clone, Copy, Debug)]
pub struct Opener {
    /// Its own space (metres) to the device's.
    pub place: Mat4,
    /// How far it is to each of its other poses (`HandModel::pointing_as`): reaching in, high
    /// with the lid, and at ease as it leaves.
    pub to: [[f32; 6]; 3],
}

/// Where the hand goes at `t`: its own space (metres) to the device's (`unit` to a metre), or
/// None while it is out of the picture. A left hand comes from the left.
pub fn placement(d: &PhoneDims, base: &LaptopBase, unit: f32, openings: &[Opening], angle: impl Fn(f64) -> f32, t: f64, left: bool) -> Option<Opener> {
    let o = openings.iter().find(|o| t < o.to + LEAVE + 1.0 && t > o.from - COME)?;
    let let_go = LET_GO.min(o.deg * LET_GO_OF);
    // The time the hand lets go: when the lid passes that angle.
    let passes = {
        let (mut a, mut b) = (o.from, o.to);
        for _ in 0..24 {
            let m = (a + b) / 2.0;
            if angle(m) < let_go { a = m } else { b = m }
        }
        b
    };
    let coming = 1.0 - ((t - (o.from - COME)) / (COME - REST)).clamp(0.0, 1.0);
    let coming = (coming * coming * coming) as f32;
    let leaving = ((t - passes + 0.12) / LEAVE).clamp(0.0, 1.0);
    if leaving >= 1.0 {
        return None;
    }
    let deg = capped(if t < o.from { angle(o.from) } else { angle(t) }, let_go, 14.0);
    let (up, front) = (base.up(), base.dir());
    let turn = deg.to_radians();
    // The lip: the edge of the lid's face that is at the front when it is shut.
    let lip = lid_point(d, base, deg, Vec2::new(d.half_h - 0.0012 * unit, d.half_depth));
    // The finger pushes from in front of it and under, and comes round to its face as that turns
    // to the camera (0 straight up, a quarter turn straight back).
    let from = (70f32.to_radians() - turn * 0.5).max(48f32.to_radians()).max(turn);
    let normal = front * from.sin() - up * from.cos();
    // The arm turns about its elbow, which stays about as high over the desk: down to the lip of a
    // shut lid, the hand clear of the desk, and a little up to an open one's. As it rises it goes
    // out to the side, off the screen.
    let height = (Vec3::new(0.0, lip.x, lip.y) - base.point(0.0, 0.0, 0.0)).dot(up) / (2.0 * d.half_h);
    let k = height.clamp(0.0, 1.0);
    let mixed = |shut: f32, open: f32| (shut + (open - shut) * k).to_radians();
    let (slope, yaw, roll) = (mixed(-11.0, 10.0), mixed(55.0, 68.0), mixed(-2.0, 12.0));
    // The fingers don't all move at once: the index first, the little finger last.
    const LAG: [f64; 6] = [0.0, 0.05, 0.0, 0.03, 0.07, 0.10];
    let to = [
        LAG.map(|lag| 1.0 - ease((t - (o.from - 0.42 + lag)) / 0.36)),
        [ease(k as f64 / 0.9); 6],
        LAG.map(|lag| ease((t - (passes - 0.08 + lag)) / 0.45)),
    ];
    // Let go, the arm sinks from the shoulder and the hand hangs off the wrist: the palm stays up.
    let sinks = ease((t - (passes - 0.10)) / 0.60);
    let (slope, roll) = (slope - 16f32.to_radians() * sinks, roll - 20f32.to_radians() * sinks);
    let level = -front * yaw.cos() - Vec3::X * yaw.sin();
    let axis = (level * slope.cos() + up * slope.sin()).normalize();
    let palm = (up - axis * up.dot(axis)).normalize();
    let palm = Mat3::from_axis_angle(axis, -roll) * palm;
    // Off where it pushes: back the way it came, and to its own side.
    let back = -axis * 3.6;
    let gone = ease(leaving) * leaving as f32;
    let shift = back * coming - level * 4.2 * gone - (up * 0.75 - front * 0.12) * sinks;
    let centre = Vec3::new(0.0, lip.x, lip.y) + Vec3::X * 0.012 * unit + normal * TIP * unit + shift;
    let own = Mat4::from_mat3(Mat3::from_cols(axis, palm, axis.cross(palm))) * Mat4::from_scale(Vec3::splat(unit));
    let place = Mat4::from_translation(centre) * own;
    Some(Opener { place: if left { Mat4::from_scale(Vec3::new(-1.0, 1.0, 1.0)) * place } else { place }, to })
}

/// A laptop's picture is wider than the arm is long: past `FROM` metres from the fingertip the
/// arm is drawn out, so that it runs out of the picture and its end is never seen.
pub fn lengthen(vertices: &mut [crate::mesh::Vertex]) {
    const FROM: f32 = 0.20;
    const MORE: f32 = 8.0;
    for v in vertices {
        let over = -v.pos[0] - FROM;
        if over > 0.0 {
            // (gently at first: no line where it starts)
            v.pos[0] -= over * (MORE - 1.0) * (over / (over + 0.2));
        }
    }
}

/// Where a point of the open lid (y, z) is with the lid at `deg` degrees, as the shader turns it.
pub fn lid_point(d: &PhoneDims, base: &LaptopBase, deg: f32, p: Vec2) -> Vec2 {
    let ([c, s, py, pz], [sy, sz, ..]) = base.lid_uniform(d.half_h, d.half_depth, deg / base.rest_deg());
    let q = p - Vec2::new(py, pz);
    Vec2::new(q.x * c - q.y * s + py + sy, q.x * s + q.y * c + pz + sz)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hand::{HandModel, Pointer};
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
        assert_eq!(pose.poses.len(), 3);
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
                    let Some(Opener { place: m, to }) = placement(&d, &base, unit, &opened, angle, t, left) else { continue };
                    let mut own = model.pointing_as(&pose, &to);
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

    /// While it pushes, the fingertip is on the lip; then the lid goes on without it, and the
    /// hand leaves without a jump.
    #[test]
    fn the_finger_stays_on_the_lip_until_it_lets_go() {
        let d = laptop::dims(3024.0 / 1964.0, DeviceSize::Laptop);
        let base = d.base.unwrap();
        let unit = 2.0 * d.half_h / 0.212;
        let mm = unit / 1000.0;
        let keys = [key(0.0, 0.0, 0.05), key(1.0, 92.0, 1.5)];
        let angle = |t: f64| laptop::lid_opened_by_hand(&keys, base.rest_deg(), t, |_| 0.0) * base.rest_deg();
        let opened = openings(&[0.0, 1.0], angle);
        let tip = |t: f64| placement(&d, &base, unit, &opened, angle, t, false).map(|o| o.place.transform_point3(Vec3::ZERO));
        let off = |t: f64| {
            let lip = lid_point(&d, &base, angle(t), Vec2::new(d.half_h, d.half_depth));
            tip(t).map(|p| (Vec2::new(p.y, p.z).distance(lip) / mm - TIP * 1000.0).abs())
        };
        let mut t = 0.95;
        while angle(t) < LET_GO - 14.0 {
            assert!(off(t).unwrap() < 1.5, "{:.1} mm off the lip at {t:.2} s", off(t).unwrap());
            t += 0.02;
        }
        assert!(off(2.2).is_none_or(|v| v > 20.0), "still on the lid");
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
