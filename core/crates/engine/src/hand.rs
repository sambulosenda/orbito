//! A hand holding the device: a skinned mesh loaded from a glTF binary (.glb), posed by a grip
//! and drawn in the device's own space, so it turns and moves with the device.
//!
//! The model is a right hand and forearm in metres. A grip says where the device sits in the
//! hand and how each joint is turned; `tools/hands` fits one to a device's size. The skin is
//! worked out on the CPU, so the hand draws with the device's own
//! vertex layout and needs nothing new from the GPU.

use glam::{Mat3, Mat4, Quat, Vec2, Vec3};

use crate::mesh::{Mesh, Vertex};
use crate::touch::TouchTrack;

pub struct Joint {
    pub name: String,
    pub parent: Option<usize>,
    pub translation: Vec3,
    pub rotation: Quat,
    pub scale: Vec3,
    /// Mesh space to this joint's space, at rest.
    pub inverse_bind: Mat4,
}

struct SkinVertex {
    pos: Vec3,
    normal: Vec3,
    uv: [f32; 2],
    joints: [u16; 4],
    weights: [f32; 4],
}

pub struct HandModel {
    /// Parents before children.
    pub joints: Vec<Joint>,
    /// What the skeleton's root hangs from in the file (the armature's own transform).
    root: Mat4,
    vertices: Vec<SkinVertex>,
    indices: Vec<u32>,
    /// The mesh with its knuckles' folds let out (see `HandModel::let_out`), made when first posed.
    let_out: std::sync::OnceLock<Vec<(Vec3, Vec3)>>,
    /// The vertices of each finger's end (see `HandModel::tip`).
    tips: std::sync::OnceLock<[Vec<u32>; 5]>,
}

/// A knuckle whose joint is bent, in the hand's own space at rest (metres): where the joint is,
/// the way its bone runs, the way the back of the finger faces, how far along the finger its
/// skin folds reach, and how taut the bend pulls them (0..1).
#[derive(Clone, Copy, Debug)]
struct Knuckle {
    finger: u8,
    head: Vec3,
    axis: Vec3,
    back: Vec3,
    reach: f32,
    taut: f32,
}

/// How taut a pose pulls the skin over the knuckles. Over a straight joint the skin lies slack
/// in folds (the wrinkles of a knuckle); bending the joint draws it round the bone and the folds
/// open out. The hand's skin was scanned and painted with its fingers straight, so drawn as it
/// is on a bent finger each knuckle reads as a lump of deep folds.
struct Taut {
    /// Mesh space to the hand's own, at rest.
    bind: Mat4,
    /// Which finger each joint is of (0: none, the wrist and arm).
    fingers: Vec<u8>,
    knuckles: Vec<Knuckle>,
}

/// A finger joint's finger (1 the thumb to 5) and place along it (1 nearest the palm to 3).
fn finger_joint(name: &str) -> Option<(u8, u8)> {
    let rest = name.strip_prefix("finger")?;
    let (finger, tail) = rest.split_once('-')?;
    Some((finger.parse().ok()?, tail.chars().next()?.to_digit(10)? as u8))
}

impl Taut {
    /// Bends less than this leave the folds as they lie; by `FULL` they are open.
    const SLACK: f32 = 0.17;
    const FULL: f32 = 0.66;

    fn of(model: &HandModel, rotations: &[(String, Quat)]) -> Taut {
        Self::with(model, |j| {
            let turned = rotations.iter().find(|(n, _)| *n == j.name).map_or(j.rotation, |(_, q)| *q);
            // A finger curls about its joint's x: towards the palm is the positive way.
            let d = j.rotation.inverse() * turned;
            let bend = 2.0 * (d.x * d.w.signum()).atan2(d.w.abs());
            let taut = ((bend - Self::SLACK) / (Self::FULL - Self::SLACK)).clamp(0.0, 1.0);
            taut * taut * (3.0 - 2.0 * taut)
        })
    }

    /// The knuckles, each as taut as `bent` says its joint is (0..1).
    fn with(model: &HandModel, bent: impl Fn(&Joint) -> f32) -> Taut {
        let rest = model.globals(&[]);
        let bind = model.joints.first().map_or(Mat4::IDENTITY, |j| rest[0] * j.inverse_bind);
        let fingers = model
            .joints
            .iter()
            .map(|j| finger_joint(&j.name).map(|(f, _)| f).or_else(|| j.name.strip_prefix("metacarpal").and_then(|t| t.chars().next()?.to_digit(10)).map(|d| d as u8)).unwrap_or(0))
            .collect();
        let knuckles = model
            .joints
            .iter()
            .zip(&rest)
            .filter_map(|(j, g)| {
                let (finger, place) = finger_joint(&j.name)?;
                // The thumb's first joint is in the heel of the hand: no knuckle over it.
                let reach = match (finger, place) {
                    (1, 1) => return None,
                    (1, _) | (_, 1) => 0.012,
                    (_, 2) => 0.014,
                    _ => 0.010,
                };
                // The knuckles of the fist keep some of their folds however far they bend.
                let taut = bent(j) * if place == 1 && finger != 1 { 0.6 } else { 1.0 };
                (taut > 0.0).then(|| Knuckle {
                    finger,
                    head: g.w_axis.truncate(),
                    axis: g.y_axis.truncate().normalize_or_zero(),
                    back: -g.z_axis.truncate().normalize_or_zero(),
                    reach,
                    taut,
                })
            })
            .collect();
        Taut { bind, fingers, knuckles }
    }

    /// How taut the skin at `v` is (0 slack, as scanned, to 1 drawn smooth): on the back of a
    /// bent joint, fading along the finger over the knuckle's reach and round to its sides.
    fn at(&self, v: &SkinVertex) -> f32 {
        if self.knuckles.is_empty() {
            return 0.0;
        }
        // The fingers this skin moves with; skin that moves with none (the back of the hand)
        // may lie over any finger's first knuckle.
        let mut own = 0u32;
        for k in 0..4 {
            if v.weights[k] > 0.0 {
                own |= 1 << self.fingers.get(v.joints[k] as usize).copied().unwrap_or(0);
            }
        }
        let p = self.bind.transform_point3(v.pos);
        let fade = |x: f32, from: f32, to: f32| {
            let t = ((x - from) / (to - from)).clamp(0.0, 1.0);
            t * t * (3.0 - 2.0 * t)
        };
        self.knuckles
            .iter()
            .filter(|k| own & (1 << k.finger) != 0 || own == 1)
            .map(|k| {
                let d = p - k.head;
                let along = d.dot(k.axis);
                if along.abs() >= k.reach { return 0.0; }
                let off = (d - k.axis * along).length();
                // Use the position around the bone. A wrinkle's normals can point in
                // opposite directions on its two sides even when both are stretched.
                let dorsal = fade(d.dot(k.back) / off.max(1e-6), -0.35, 0.42);
                k.taut * fade(along.abs(), k.reach, 0.4 * k.reach) * fade(off, 1.3 * k.reach, k.reach) * dorsal
            })
            .fold(0.0, f32::max)
    }
}


/// Draws the surface smooth where the skin is taut (`taut` per vertex, 0..1): the scan's folds
/// over a knuckle are in the mesh itself, a few millimetres of ridge and furrow, and stay as
/// lumps on a bent finger unless they are let out. Each taut vertex moves towards the middle of
/// its neighbours and most of the way back (so the finger keeps its girth), over and
/// over; skin that is not taut stays put and holds the edge. Normals follow the new surface.
/// Done once on the hand at rest, not for every pose.
fn relax(indices: &[u32], taut: &[f32], vertices: &mut [Vertex]) {
    const ROUNDS: usize = 60;
    let active: Vec<u32> = (0..taut.len() as u32).filter(|&i| taut[i as usize] > 0.0).collect();
    if active.is_empty() {
        return;
    }
    let mut slot = vec![u32::MAX; taut.len()];
    for (k, &i) in active.iter().enumerate() {
        slot[i as usize] = k as u32;
    }
    let mut around: Vec<Vec<u32>> = vec![Vec::new(); active.len()];
    let mut faces: Vec<[u32; 3]> = Vec::new();
    for t in indices.chunks_exact(3) {
        if t.iter().all(|&i| slot[i as usize] == u32::MAX) {
            continue;
        }
        faces.push([t[0], t[1], t[2]]);
        for (a, b) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] {
            if slot[a as usize] != u32::MAX {
                around[slot[a as usize] as usize].push(b);
            }
            if slot[b as usize] != u32::MAX {
                around[slot[b as usize] as usize].push(a);
            }
        }
    }
    let mut next = vec![Vec3::ZERO; active.len()];
    for round in 0..ROUNDS * 2 {
        let step = if round % 2 == 0 { 0.6 } else { -0.48 };
        for (k, &i) in active.iter().enumerate() {
            let p = Vec3::from(vertices[i as usize].pos);
            let near = &around[k];
            let mid = near.iter().map(|&j| Vec3::from(vertices[j as usize].pos)).sum::<Vec3>() / near.len().max(1) as f32;
            next[k] = if near.is_empty() { p } else { p + (mid - p) * step * taut[i as usize] };
        }
        for (k, &i) in active.iter().enumerate() {
            vertices[i as usize].pos = next[k].into();
        }
    }
    // The new surface's normals: each face's, weighted by its area, facing as the old one did.
    next.iter_mut().for_each(|n| *n = Vec3::ZERO);
    for f in &faces {
        let [a, b, c] = f.map(|i| Vec3::from(vertices[i as usize].pos));
        let n = (b - a).cross(c - a);
        for &i in f {
            if slot[i as usize] != u32::MAX {
                next[slot[i as usize] as usize] += n;
            }
        }
    }
    for (k, &i) in active.iter().enumerate() {
        let old = Vec3::from(vertices[i as usize].normal);
        let new = next[k].normalize_or_zero();
        let new = if new.dot(old) < 0.0 { -new } else { new };
        let t = (taut[i as usize] / 0.25).min(1.0);
        vertices[i as usize].normal = old.lerp(new, t).normalize_or_zero().into();
    }
}

impl std::fmt::Debug for HandModel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("HandModel")
            .field("joints", &self.joints.len())
            .field("vertices", &self.vertices.len())
            .field("triangles", &(self.indices.len() / 3))
            .finish()
    }
}

/// A device's body as a hand's skin meets it, in the device's units: half its width, height and
/// depth, the radius of its corners (seen from the front), and how far up and out its middle is.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Body {
    pub half: Vec3,
    pub corner: f32,
    pub centre_y: f32,
    pub centre_z: f32,
}

impl Body {
    /// How far proud of the body pressed skin lies, in millimetres: clear of the buttons on its
    /// sides, and just off its faces (skin on a face exactly would flicker against it).
    const SIDE: f32 = 0.5;
    const FACE: f32 = 0.2;
    /// Flesh gives before it is pressed flat: within this many millimetres of the surface, to
    /// either side of it, skin is eased off it, so that a pad spreads where it meets the device.
    const GIVE: f32 = 1.4;

    /// Where skin at `p` lies once the body is in its way. A grip is fitted with the fingertips
    /// and the ball of the thumb a little way into the device, as flesh that presses on it;
    /// drawn so, the device cuts the skin off along a ragged line. Flesh gives instead: skin
    /// inside the body comes out to its surface the short way, flat against it. `mm` is a
    /// millimetre in the device's units.
    pub fn pressed(&self, p: Vec3, mm: f32) -> Vec3 {
        let (side, face) = (Self::SIDE * mm, Self::FACE * mm);
        let r = self.corner.min(self.half.x).min(self.half.y);
        let (x, y, z) = (p.x, p.y - self.centre_y, p.z - self.centre_z);
        // How far outside the body's outline (a rectangle with round corners) and its faces.
        let q = Vec2::new(x.abs() - (self.half.x - r), y.abs() - (self.half.y - r));
        let out_xy = q.max(Vec2::ZERO).length() + q.x.max(q.y).min(0.0) - r;
        let out_z = z.abs() - self.half.z;
        let (by_face, by_side, give) = (face - out_z, side - out_xy, Self::GIVE * mm);
        let deep = by_face.min(by_side);
        if deep <= -give {
            return p;
        }
        let out = if deep >= give { deep } else { (deep + give) * (deep + give) / (4.0 * give) };
        if by_face <= by_side {
            return Vec3::new(p.x, p.y, p.z + out.copysign(z));
        }
        // Out through the side: straight out of a straight edge, along the radius of a corner.
        let way = if q.x > 0.0 && q.y > 0.0 { q.normalize() } else if q.x > q.y { Vec2::X } else { Vec2::Y };
        let push = way * out;
        Vec3::new(x + push.x.copysign(x), y + push.y.copysign(y) + self.centre_y, p.z)
    }
}

/// How a hand holds one device.
#[derive(Clone, Debug)]
pub struct Grip {
    /// The device in the hand's space (metres): its centre, with x to its right, y up and z out
    /// of its screen.
    pub device_in_hand: Mat4,
    /// The height of the device the grip was fitted to, in metres.
    pub device_height: f32,
    /// Each turned joint's rotation against its parent, by name. Joints not named stay at rest.
    pub rotations: Vec<(String, Quat)>,
    /// The thumb fitted to points across the screen; it presses anywhere among those it reaches
    /// by blending between them.
    pub thumb: Vec<ThumbCell>,
    /// The grip the hand shifts to before its thumb types (see `Grip::held`): the hand lower and
    /// open, the device lying on its fingers with the little finger under it, and the thumb's
    /// base round in front of the glass, so the thumb lies across the screen instead of hooking
    /// round the edge. Its `thumb` is the one that plays the touches.
    pub taps: Option<Box<Grip>>,
    /// The hand half way through that shift, open enough to clear the device as it goes: the
    /// shift bends towards it without passing through it.
    pub between: Option<Box<Grip>>,
    /// The hand that has let go of the device: open and backed off just clear of it. A hand that
    /// reaches in to take the device closes from this one, and one that leaves opens to it
    /// before it is carried off (see `Grip::pose`).
    pub free: Option<Box<Grip>>,
    /// The spot of the thumb's pad that presses, in its end joint's space (see `Grip::pad`).
    pad: std::sync::OnceLock<Option<Vec3>>,
}

/// The holding hand at one moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Held {
    /// How far it has shifted to the grip it types in: 0 the hold, 1 that grip.
    pub shift: f32,
    /// Its thumb's joints while it plays a touch, in the grip it is in.
    pub thumb: Option<[Quat; 3]>,
    /// How far it has slid along the device with its thumb (see `ThumbCell::slide`).
    pub slide: Vec2,
    /// How far it is from holding at all (see `away`): 0 holding, 1 out of the picture.
    pub away: f32,
    /// How far its grip has eased while it only holds (see `easing`): 0 as fitted, 1 at its loosest.
    pub loose: f32,
}

impl Held {
    pub const REST: Held = Held { shift: 0.0, thumb: None, slide: Vec2::ZERO, away: 0.0, loose: 0.0 };

    /// Rounded, to tell whether the hand has moved since it was last skinned.
    pub fn key(&self) -> [[i32; 4]; 5] {
        let q = |i: usize| self.thumb.map_or([i32::MAX; 4], |t| t[i].to_array().map(|v| (v * 20000.0).round() as i32));
        let n = |v: f32| (v * 20000.0).round() as i32;
        [q(0), q(1), q(2), [n(self.shift), n(self.slide.x * 50.0), n(self.slide.y * 50.0), n(self.away)], [(self.loose * 1000.0).round() as i32, 0, 0, 0]]
    }
}

/// The thumb's three joints, base to tip.
pub const THUMB: [&str; 3] = ["finger1-1.R", "finger1-2.R", "finger1-3.R"];

/// The thumb at one point of the screen.
#[derive(Clone, Debug)]
pub struct ThumbCell {
    /// The point: across and down the screen, 0..1.
    pub at: [f32; 2],
    /// How far short of the point the thumb fell, in millimetres.
    pub miss: f32,
    /// Its joints with the pad on the glass, and lifted just off it.
    pub touching: [Quat; 3],
    pub lifted: [Quat; 3],
    /// How far the hand has slid along the device for it (right and up, metres): typing, the
    /// device lies on the fingers and the hand goes with the thumb, back for what is near and in
    /// for what is far, so the thumb reaches out and is not hooked.
    pub slide: Vec2,
}

/// The thumb's joints and the hand's slide along the device.
type Reach = ([Quat; 3], Vec2);

fn mix(a: &Reach, b: &Reach, k: f32) -> Reach {
    (blend(&a.0, &b.0, k), a.1.lerp(b.1, k))
}

/// From `a` to `b`, `x` of the way in time: the thumb goes from its base and the tip follows, as
/// a limb moves, in place of every joint starting and stopping together.
fn reach(a: &Reach, b: &Reach, x: f64) -> Reach {
    let k = |lag: f64| ease((x - lag) / 0.88);
    let turned = |i: usize, k: f32| blend(&a.0, &b.0, k)[i];
    ([turned(0, k(0.0)), turned(1, k(0.06)), turned(2, k(0.12))], a.1.lerp(b.1, k(0.0)))
}

/// How high the thumb lifts on its way between its rest beside the device and the glass
/// (radians, at its base), and how much of that it does `out` of the way over: up first, over
/// the edge, and down as it arrives.
const OVER_EDGE: f32 = 0.37;
const RISE_BY: f64 = 0.18;
fn hump(out: f32) -> f32 {
    ease(out as f64 / RISE_BY) * (1.0 - ease((out as f64 - 0.3) / 0.7))
}

/// A thumb within this many millimetres of a point is taken to reach it.
const REACH_MM: f32 = 5.0;
/// How far from a fitted point the thumb still presses, in screen heights (the points are fitted
/// 0.077 by 0.125 apart), and how far it goes on following a finger that moves.
const NEAR: f32 = 0.076;
const FOLLOW: f32 = 0.11;
/// The furthest (mm) the hand slides in over the device for a touch: any further and its palm
/// goes into the device's edge. A touch that needs more is the other hand's, and a finger that
/// moves on past there is followed no further.
const INWARD: f32 = 7.2;
/// A phone's screen is this much of its height.
const SCREEN: f32 = 0.966;
/// The thumb sets off this long before a touch, is over the point this long before it, and
/// takes this long to lift and to go home.
const APPROACH: f64 = 0.48;
const PRESS: f64 = 0.06;
const LIFT: f64 = 0.10;
const LINGER: f64 = 0.22;
const HOME: f64 = 0.52;
/// The shift to the typing grip takes this long, is done this long before the thumb sets off,
/// and starts back this long after the last touch; touches this close together are typed
/// without shifting back between them.
const SHIFT: f64 = 0.95;
const SHIFT_EARLY: f64 = 0.2;
const SHIFT_STAY: f64 = 0.9;
const SHIFT_GAP: f64 = 3.8;

fn blend(a: &[Quat; 3], b: &[Quat; 3], k: f32) -> [Quat; 3] {
    std::array::from_fn(|i| {
        let b_i = if a[i].dot(b[i]) < 0.0 { -b[i] } else { b[i] };
        (a[i] * (1.0 - k) + b_i * k).normalize()
    })
}

fn ease(x: f64) -> f32 {
    let x = x.clamp(0.0, 1.0) as f32;
    x * x * (3.0 - 2.0 * x)
}

/// As `ease`, gentler at both ends: a whole hand moving, not a finger.
fn glide(x: f64) -> f32 {
    let x = x.clamp(0.0, 1.0) as f32;
    x * x * x * (x * (x * 6.0 - 15.0) + 10.0)
}

/// From `a` to `b` bending towards `m`.
/// A hand reaches in over this long from the start of a time it is in the picture for, and
/// leaves over this long before its end.
pub const REACH_IN: f64 = 1.0;
pub const REACH_OUT: f64 = 0.8;
/// The share of that it spends closing on the device (or letting go of it), and how far off it
/// comes from (metres): out of any picture the device fills.
const LET_GO: f32 = 0.45;
const OFF: f32 = 0.6;
/// How far it is turned about its forearm when it is that far off (radians): a hand comes
/// in part way to palm up and rolls onto what it takes.
const ROLL: f32 = 0.35;

/// How open a joint of a hand `away` is: 1 let go, 0 closed on the device. The palm meets the
/// device first; then the fingers close on it one after another, the little finger to the
/// index and last the thumb, each from its knuckle to its tip.
fn opened(away: f32, joint: Option<(u8, u8)>) -> f32 {
    const EACH: f32 = 0.24;         // the share of the way in that one of them takes
    let last = match joint {        // when it is done, as `away`
        None => LET_GO - EACH,
        Some((finger, along)) => (LET_GO - EACH) * 0.8 * if finger == 1 { 0.12 } else { (finger - 1) as f32 / 4.0 } - (along - 1) as f32 * 0.008,
    };
    glide(((away - last.max(0.0)) / EACH) as f64)
}

/// How far the hands are from the device at `t`: 0 there, 1 out of the picture. `spans` are the
/// times they are in the picture for, each from, to; with none they are always there.
pub fn away(spans: &[[f64; 2]], t: f64) -> f32 {
    if spans.is_empty() {
        return 0.0;
    }
    let near = |&[from, to]: &[f64; 2]| if t <= from || t >= to { 1.0 } else { (1.0 - (t - from) / REACH_IN).max(1.0 - (to - t) / REACH_OUT).clamp(0.0, 1.0) };
    spans.iter().map(near).fold(1.0, f64::min) as f32
}

/// Whether the pointing hand can come, make the touch and go again with nothing of a hand's `spans`
/// (see `away`) in the way.
pub fn clear_of(spans: &[[f64; 2]], tr: &TouchTrack) -> bool {
    !spans.is_empty() && spans.iter().all(|&[from, to]| tr.end() + 0.8 <= from || tr.begin() - 0.8 >= to)
}

/// Whose each touch is: the holding hand's thumb's, and the pointing hand's. A touch made while
/// no hand is in the picture (see `away`) is nobody's. The thumb takes what it reaches (see
/// `Grip::held`) if it is let (`thumb`) and has the time: after a hand has come in it must
/// first shift its grip, and shift back before it leaves. What it doesn't take is the pointing
/// hand's.
pub fn dealt(spans: &[[f64; 2]], tracks: &[TouchTrack], hold: Option<(&Grip, bool)>, thumb: bool, aspect: f32) -> (Vec<TouchTrack>, Vec<TouchTrack>) {
    let (mut thumbs, mut points) = (Vec::new(), Vec::new());
    for tr in tracks.iter().filter(|tr| !tr.points.is_empty()) {
        let inside = |lead: f64, tail: f64| spans.is_empty() || spans.iter().any(|&[from, to]| tr.begin() >= from + REACH_IN + lead && tr.end() <= to - REACH_OUT - tail);
        if !inside(0.0, 0.0) {
            continue;
        }
        let reached = hold.filter(|_| thumb).is_some_and(|(g, left)| {
            let p = tr.position(tr.begin());
            let (lead, tail) = if g.taps.is_some() { (APPROACH + SHIFT_EARLY + SHIFT, SHIFT_STAY + SHIFT) } else { (APPROACH, HOME) };
            g.typing().thumb_at(if left { [1.0 - p[0], p[1]] } else { p }, aspect).is_some() && inside(lead, tail)
        });
        if reached { thumbs.push(tr.clone()) } else { points.push(tr.clone()) }
    }
    (thumbs, points)
}

fn bend(a: Quat, m: Quat, b: Quat, k: f32) -> Quat {
    a.slerp(m, k).slerp(m.slerp(b, k), k)
}

impl Grip {
    /// Reads a grip as `tools/hands/grip.py` writes it: a line `height <metres>`, a line `device`
    /// with the sixteen numbers of the matrix row by row, a line `joint <name> x y z w` for each
    /// turned joint and a line `thumb …` for each fitted point of the screen. After a line `taps`
    /// the lines are the typing grip's, after `between` the half-way hand's and after `free`
    /// the hand's that has let go (`regrip.py`).
    pub fn parse(text: &str) -> Result<Self, String> {
        let blank = || Grip { device_in_hand: Mat4::IDENTITY, device_height: 0.0, rotations: Vec::new(), thumb: Vec::new(), taps: None, between: None, free: None, pad: Default::default() };
        let mut done: Vec<(&str, Grip)> = Vec::new();
        let (mut part, mut grip) = ("", blank());
        for line in text.lines() {
            let mut words = line.split_whitespace();
            let Some(kind) = words.next() else { continue };
            if let Some(next) = ["taps", "between", "free"].into_iter().find(|k| *k == kind) {
                done.push((part, std::mem::replace(&mut grip, blank())));
                part = next;
                continue;
            }
            let name = if kind == "joint" { words.next().ok_or("a joint with no name")?.to_string() } else { String::new() };
            let n: Vec<f32> = words.map(|w| w.parse::<f32>().map_err(|e| format!("{w}: {e}"))).collect::<Result<_, _>>()?;
            match (kind, n.len()) {
                ("height", 1) => grip.device_height = n[0],
                ("device", 16) => grip.device_in_hand = Mat4::from_cols_slice(&n).transpose(),
                ("joint", 4) => grip.rotations.push((name, Quat::from_xyzw(n[0], n[1], n[2], n[3]).normalize())),
                ("thumb", 27 | 29) => {
                    let q = |i: usize| Quat::from_xyzw(n[3 + 4 * i], n[4 + 4 * i], n[5 + 4 * i], n[6 + 4 * i]).normalize();
                    let slide = if n.len() == 29 { Vec2::new(n[27], n[28]) } else { Vec2::ZERO };
                    grip.thumb.push(ThumbCell { at: [n[0], n[1]], miss: n[2], touching: [q(0), q(1), q(2)], lifted: [q(3), q(4), q(5)], slide });
                }
                _ => return Err(format!("not a grip line: {line}")),
            }
        }
        done.push((part, grip));
        let mut parts = done.into_iter();
        let (_, mut grip) = parts.next().expect("the hold comes first");
        if grip.device_height <= 0.0 {
            return Err("the grip has no device height".into());
        }
        for (part, mut other) in parts {
            other.device_height = grip.device_height;
            match part {
                "taps" => grip.taps = Some(Box::new(other)),
                "between" => grip.between = Some(Box::new(other)),
                _ => grip.free = Some(Box::new(other)),
            }
        }
        Ok(grip)
    }
}

impl Grip {
    /// The grip's rotations with the thumb's joints turned to `thumb`.
    fn with_thumb(&self, thumb: Option<[Quat; 3]>) -> Vec<(String, Quat)> {
        let mut rotations = self.rotations.clone();
        if let Some(thumb) = thumb {
            rotations.retain(|(n, _)| !THUMB.contains(&n.as_str()));
            rotations.extend(THUMB.iter().zip(thumb).map(|(n, q)| (n.to_string(), q)));
        }
        rotations
    }

    /// The thumb's joints as the grip rests them.
    fn thumb_rest(&self, model: &HandModel) -> [Quat; 3] {
        THUMB.map(|name| {
            self.rotations
                .iter()
                .find(|(n, _)| n == name)
                .map(|(_, q)| *q)
                .or_else(|| model.joints.iter().find(|j| j.name == name).map(|j| j.rotation))
                .unwrap_or(Quat::IDENTITY)
        })
    }

    /// The thumb at a point of the screen (across, down, 0..1; `aspect` the screen's width to
    /// its height): touching and lifted, or None where it can't reach. Blended from the fitted
    /// points round it, nearest counting most.
    pub fn thumb_at(&self, at: [f32; 2], aspect: f32) -> Option<(Reach, Reach)> {
        self.thumb_within(NEAR, INWARD, at, aspect)
    }

    fn thumb_within(&self, reach: f32, inward: f32, at: [f32; 2], aspect: f32) -> Option<(Reach, Reach)> {
        let mut near: Vec<(f32, &ThumbCell)> = self
            .thumb
            .iter()
            .filter(|c| c.miss < REACH_MM)
            .map(|c| ((((c.at[0] - at[0]) * aspect).powi(2) + (c.at[1] - at[1]).powi(2)).sqrt(), c))
            .collect();
        near.sort_by(|a, b| a.0.total_cmp(&b.0));
        let (d0, first) = *near.first()?;
        if d0 > reach {
            return None;
        }
        let (mut touching, mut lifted, mut slide, mut total) = (first.touching, first.lifted, first.slide, 0.0f32);
        let (mut on, mut miss) = (Vec2::ZERO, 0.0f32);
        for (d, c) in near.iter().take(4) {
            let w = 1.0 / (d * d + 1e-4);
            total += w;
            touching = blend(&touching, &c.touching, w / total);
            lifted = blend(&lifted, &c.lifted, w / total);
            slide = slide.lerp(c.slide, w / total);
            on = on.lerp(self.on_screen(c.at, aspect), w / total);
            miss += (c.miss - miss) * w / total;
        }
        // Where the hand has to slide to for it, near enough (`aimed` does it to the point).
        if (slide.x + self.on_screen(at, aspect).x - on.x) * 1000.0 - miss < -inward {
            return None;
        }
        Some(((touching, slide), (lifted, slide)))
    }

    /// The thumb's end joint, in the device's space (metres), with its joints as `thumb`.
    fn thumb_end(&self, model: &HandModel, thumb: [Quat; 3]) -> Option<Mat4> {
        let tip = model.joints.iter().position(|j| j.name == THUMB[2])?;
        Some(self.device_in_hand.inverse() * model.globals(&self.with_thumb(Some(thumb)))[tip])
    }

    /// A point of the screen from the device's middle, right and up, in metres.
    fn on_screen(&self, at: [f32; 2], aspect: f32) -> Vec2 {
        Vec2::new((at[0] - 0.5) * aspect, 0.5 - at[1]) * self.device_height * SCREEN
    }

    /// The spot of its pad the thumb was fitted to press with, in its end joint's space: where
    /// the fitted points are, from the thumb that is on them.
    fn pad(&self, model: &HandModel, aspect: f32) -> Option<Vec3> {
        *self.pad.get_or_init(|| {
            let spots: Vec<Vec3> = self.thumb.iter().filter(|c| c.miss < 0.6).filter_map(|c| {
                let glass = (self.on_screen(c.at, aspect) - c.slide).extend(0.0042);
                Some(self.thumb_end(model, c.touching)?.inverse().transform_point3(glass))
            }).collect();
            (!spots.is_empty()).then(|| spots.iter().sum::<Vec3>() / spots.len() as f32)
        })
    }

    /// `thumb_within`, on the touch: between the fitted points and past the last of them the
    /// blended thumb comes down some way off, and the hand slides along the device by that much.
    fn aimed(&self, model: &HandModel, reach: f32, inward: f32, at: [f32; 2], aspect: f32) -> Option<(Reach, Reach)> {
        let (mut touching, mut lifted) = self.thumb_within(reach, inward, at, aspect)?;
        if let (Some(pad), Some(end)) = (self.pad(model, aspect), self.thumb_end(model, touching.0)) {
            let off = self.on_screen(at, aspect) - end.transform_point3(pad).truncate() - touching.1;
            touching.1 += off;
            touching.1.x = touching.1.x.max(-INWARD / 1000.0);
            lifted.1 = touching.1;
        }
        Some((touching, lifted))
    }

    /// The grip whose thumb plays the touches: the typing grip, or this one where there is none.
    pub fn typing(&self) -> &Grip {
        self.taps.as_deref().unwrap_or(self)
    }

    /// The hand at `t` as it plays the touches its thumb can reach (`start` is the time the
    /// picture begins, in the touches' seconds). With a typing grip it shifts to it in good time
    /// for the first of them, types that one and those that follow soon after, and shifts back;
    /// touches too early to shift for find it already there.
    pub fn held(&self, model: &HandModel, tracks: &[TouchTrack], t: f64, start: f64, aspect: f32, left: bool) -> Held {
        let playing = |g: &Grip| g.thumb_playing(model, tracks, t, aspect, left).map_or((None, Vec2::ZERO), |(joints, slide)| (Some(joints), slide));
        let Some(taps) = &self.taps else {
            let (thumb, slide) = playing(self);
            return Held { shift: 0.0, thumb, slide, away: 0.0, loose: 0.0 };
        };
        let place = |p: [f32; 2]| if left { [1.0 - p[0], p[1]] } else { p };
        let mut mine: Vec<&TouchTrack> = tracks.iter().filter(|tr| !tr.points.is_empty() && taps.thumb_at(place(tr.position(tr.begin())), aspect).is_some()).collect();
        mine.sort_by(|a, b| a.begin().total_cmp(&b.begin()));
        let mut shift = 0.0f32;
        let mut i = 0;
        while i < mine.len() {
            let (first, mut last) = (mine[i].begin(), mine[i].end());
            while i + 1 < mine.len() && mine[i + 1].begin() - last < SHIFT_GAP {
                i += 1;
                last = last.max(mine[i].end());
            }
            i += 1;
            let go = first - APPROACH - SHIFT_EARLY - SHIFT;
            let there = if go < start { 1.0 } else { glide((t - go) / SHIFT) };
            shift = shift.max(there.min(1.0 - glide((t - last - SHIFT_STAY) / SHIFT)));
        }
        let (thumb, slide) = if shift >= 1.0 { playing(taps) } else { (None, Vec2::ZERO) };
        Held { shift, thumb, slide, away: 0.0, loose: 0.0 }
    }

    /// Where the hand is for `held` and how its joints are turned: the hand's space to the
    /// device's (metres both), and each turned joint against its parent. Part way through a
    /// shift every joint is between the two grips', bent towards the half-way hand's, and the
    /// hand turns and travels about its wrist. A hand away from the device (`Held::away`) has
    /// let go of it: open, and off along its forearm the further away it is.
    pub fn pose(&self, model: &HandModel, held: Held) -> (Mat4, Vec<(String, Quat)>) {
        let (placed, mut rotations) = self.gripped(model, held);
        // An easing hand opens a little of the way to one that has let go: off the device, never into it.
        if let Some(free) = self.free.as_ref().filter(|_| held.loose > 0.0) {
            for (name, q) in &mut rotations {
                if let (Some((finger, _)), Some((_, open))) = (finger_joint(name), free.rotations.iter().find(|(n, _)| n == name)) {
                    *q = q.slerp(*open, held.loose * if finger == 1 { LOOSE_THUMB } else { LOOSE_FINGERS });
                }
            }
        }
        if held.away <= 0.0 {
            return (placed, rotations);
        }
        let wrist = model.wrist();
        let (mut r, mut p) = (Quat::from_mat4(&placed).normalize(), placed.transform_point3(wrist));
        if let Some(free) = &self.free {
            let open = opened(held.away, None);
            let rest = |name: &str| model.joints.iter().find(|j| j.name == name).map_or(Quat::IDENTITY, |j| j.rotation);
            let turn = |list: &[(String, Quat)], name: &str| list.iter().find(|(n, _)| n == name).map_or_else(|| rest(name), |(_, q)| *q);
            let mut names: Vec<&String> = rotations.iter().chain(&free.rotations).map(|(n, _)| n).collect();
            names.sort();
            names.dedup();
            rotations = names.into_iter().map(|name| (name.clone(), turn(&rotations, name).slerp(turn(&free.rotations, name), opened(held.away, finger_joint(name))))).collect();
            let to = free.device_in_hand.inverse();
            r = r.slerp(Quat::from_mat4(&to).normalize(), open);
            p = p.lerp(to.transform_point3(wrist), open);
        }
        let go = ((held.away - LET_GO * 0.5) / (1.0 - LET_GO * 0.5)).clamp(0.0, 1.0);
        p += r * model.arm() * (go * go * OFF);
        r = r * Quat::from_axis_angle(model.arm(), go * go * ROLL);
        (Mat4::from_rotation_translation(r, p - r * wrist), rotations)
    }

    /// `pose` for a hand that is holding.
    fn gripped(&self, model: &HandModel, held: Held) -> (Mat4, Vec<(String, Quat)>) {
        let k = held.shift;
        let slid = Mat4::from_translation(held.slide.extend(0.0));
        let Some(taps) = self.taps.as_deref().filter(|_| k > 0.0) else { return (slid * self.device_in_hand.inverse(), self.with_thumb(held.thumb)) };
        if k >= 1.0 {
            return (slid * taps.device_in_hand.inverse(), taps.with_thumb(held.thumb));
        }
        let mid = self.between.as_deref();
        let find = |g: &Grip, name: &str| g.rotations.iter().find(|(n, _)| n == name).map(|(_, q)| *q);
        let turn = |g: &Grip, name: &str| find(g, name).or_else(|| model.joints.iter().find(|j| j.name == name).map(|j| j.rotation)).unwrap_or(Quat::IDENTITY);
        let mut names: Vec<&String> = self.rotations.iter().chain(&taps.rotations).chain(mid.iter().flat_map(|m| &m.rotations)).map(|(n, _)| n).collect();
        names.sort();
        names.dedup();
        let rotations = names
            .into_iter()
            .map(|name| {
                let (a, b) = (turn(self, name), turn(taps, name));
                let m = mid.and_then(|m| find(m, name)).unwrap_or_else(|| a.slerp(b, 0.5));
                (name.clone(), bend(a, m, b, k))
            })
            .collect();
        let wrist = model.wrist();
        let place = |g: &Grip| {
            let m = g.device_in_hand.inverse();
            (Quat::from_mat4(&m).normalize(), m.transform_point3(wrist))
        };
        let ((ra, pa), (rb, pb)) = (place(self), place(taps));
        let (rm, pm) = mid.map_or((ra.slerp(rb, 0.5), (pa + pb) * 0.5), place);
        let r = bend(ra, rm, rb, k);
        let p = pa.lerp(pm, k).lerp(pm.lerp(pb, k), k);
        (Mat4::from_rotation_translation(r, p - r * wrist), rotations)
    }

    /// The thumb's base joint turned a further `angle` up off the glass from `at`.
    fn raised(&self, model: &HandModel, at: &Reach, angle: f32) -> Quat {
        let find = |name: &str| model.joints.iter().position(|j| j.name == name);
        let (Some(base), Some(tip)) = (find(THUMB[0]), find(THUMB[2])) else { return at.0[0] };
        let globals = model.globals(&self.with_thumb(Some(at.0)));
        let to_device = self.device_in_hand.inverse();
        let along = to_device.transform_vector3((globals[tip].w_axis - globals[base].w_axis).truncate());
        let parent = model.joints[base].parent.map_or(Mat4::IDENTITY, |p| globals[p]);
        let axis = (to_device * parent).inverse().transform_vector3(along.cross(Vec3::Z)).normalize_or_zero();
        if axis == Vec3::ZERO { at.0[0] } else { (Quat::from_axis_angle(axis, angle) * at.0[0]).normalize() }
    }

    /// The thumb at `t` as it plays the touches it can reach (times and places as the touches',
    /// `t` in their seconds): it leaves its rest in time to be over each one, presses for as
    /// long as the finger was down, following it if it moved, lifts, and goes home unless the
    /// next is soon. None while it rests.
    pub fn thumb_playing(&self, model: &HandModel, tracks: &[TouchTrack], t: f64, aspect: f32, left: bool) -> Option<Reach> {
        let place = |p: [f32; 2]| if left { [1.0 - p[0], p[1]] } else { p };
        let rest: Reach = (self.thumb_rest(model), Vec2::ZERO);
        // The touches the thumb takes: those that start where it reaches.
        let mine: Vec<&TouchTrack> = tracks.iter().filter(|tr| !tr.points.is_empty() && self.thumb_at(place(tr.position(tr.begin())), aspect).is_some()).collect();
        let pose = |tr: &TouchTrack, at: f64| self.aimed(model, FOLLOW, f32::MAX, place(tr.position(at)), aspect).or_else(|| self.aimed(model, FOLLOW, f32::MAX, place(tr.position(tr.begin())), aspect));
        // Where the thumb is after the last touch that began by now, were no other to come.
        let before = mine.iter().filter(|tr| tr.begin() <= t).max_by(|a, b| a.begin().total_cmp(&b.begin()));
        let mut now = rest;
        let mut out = 0.0f32;           // how far it is from its rest to over the glass
        let mut busy = false;
        if let Some(tr) = before {
            if let Some((touching, lifted)) = pose(tr, t.min(tr.end())) {
                let since = t - tr.end();
                if since <= 0.0 {
                    (now, out, busy) = (touching, 1.0, true);
                } else if since < LIFT + LINGER + HOME {
                    let home = (since - LIFT - LINGER) / HOME;
                    let up = mix(&touching, &lifted, ease(since / LIFT));
                    (now, out, busy) = (reach(&up, &rest, home), 1.0 - ease(home), true);
                }
            }
        }
        // And the next one drawing it over.
        let next = mine.iter().filter(|tr| tr.begin() > t).min_by(|a, b| a.begin().total_cmp(&b.begin()));
        if let Some(tr) = next {
            let until = tr.begin() - t;
            if until < APPROACH && !before.is_some_and(|b| t <= b.end()) {
                if let Some((touching, lifted)) = pose(tr, tr.begin()) {
                    let go = (APPROACH - until) / (APPROACH - PRESS);
                    let over = reach(&now, &lifted, go);
                    out += (1.0 - out) * ease(go);
                    (now, busy) = (mix(&over, &touching, ease((PRESS - until) / PRESS)), true);
                }
            }
        }
        if out < 1.0 {
            now.0[0] = self.raised(model, &now, OVER_EDGE * hump(out));
        }
        busy.then_some(now)
    }
}

/// A second hand, pointing: its index finger out to press what the thumb can't reach.
#[derive(Clone, Debug)]
pub struct Pointer {
    /// The fingertip's pad in the hand's space (metres), the way the finger points and the way
    /// the pad faces.
    pub tip: Vec3,
    pub axis: Vec3,
    pub pad: Vec3,
    pub rotations: Vec<(String, Quat)>,
    /// Other poses of the same hand, for one that moves its fingers (`lid_hand`): the joints in
    /// each, in the order of the file's `pose` lines.
    pub poses: Vec<Vec<(String, Quat)>>,
    /// It is placed by its palm: `tip` is where the index's was in the first pose, whatever the
    /// finger does since.
    pub fixed: bool,
}

impl Pointer {
    /// From the text `tools/hands/point.py` writes: `tip`, `axis` and `pad` lines of three
    /// numbers, then `joint` lines as a grip's. A `pose` line starts the joints of another pose.
    pub fn parse(text: &str) -> Result<Self, String> {
        let mut p = Pointer { tip: Vec3::ZERO, axis: Vec3::ZERO, pad: Vec3::ZERO, rotations: Vec::new(), poses: Vec::new(), fixed: false };
        for line in text.lines() {
            let mut words = line.split_whitespace();
            let Some(kind) = words.next() else { continue };
            let name = if kind == "joint" { words.next().ok_or("a joint with no name")?.to_string() } else { String::new() };
            let n: Vec<f32> = words.map(|w| w.parse::<f32>().map_err(|e| format!("{w}: {e}"))).collect::<Result<_, _>>()?;
            match (kind, n.len()) {
                ("tip", 3) => p.tip = Vec3::new(n[0], n[1], n[2]),
                ("axis", 3) => p.axis = Vec3::new(n[0], n[1], n[2]).normalize_or_zero(),
                ("pad", 3) => p.pad = Vec3::new(n[0], n[1], n[2]).normalize_or_zero(),
                ("pose", 0) => p.poses.push(Vec::new()),
                ("fixed", 0) => p.fixed = true,
                ("joint", 4) => p.poses.last_mut().unwrap_or(&mut p.rotations).push((name, Quat::from_xyzw(n[0], n[1], n[2], n[3]).normalize())),
                _ => return Err(format!("not a pointer line: {line}")),
            }
        }
        if p.axis == Vec3::ZERO || p.pad == Vec3::ZERO {
            return Err("the pointer has no finger axis or pad".into());
        }
        Ok(p)
    }
}

/// A moving hand's joints: those of a file, `to` how far to each of its other poses (the wrist's
/// first and then each finger's), and, while it `turning`s into another file's, that one's and
/// how far. The two files' joints are in one order.
#[derive(Clone, Copy, Debug)]
pub struct Pointing<'a> {
    pub of: &'a Pointer,
    pub to: &'a [[f32; 6]],
    pub turning: Option<(&'a Pointer, &'a [[f32; 6]], f32)>,
}

/// Where the pointing hand is at one moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PointerPose {
    /// The screen point under its fingertip: across and down, 0..1.
    pub at: [f32; 2],
    /// How far the fingertip is off the glass: 0 pressing, 1 hovering, more as it arcs across.
    pub lift: f32,
    /// How far it has drawn back out of the picture: 0 here, 1 gone.
    pub away: f32,
    /// How hard the fingertip presses the glass: 0 touching, 1 its pad squashed as far as a tap does.
    pub press: f32,
}

/// How much of the way to an open hand the thumb and the fingers ease at the most.
const LOOSE_THUMB: f32 = 0.16;
const LOOSE_FINGERS: f32 = 0.025;

/// A slow wander about 0, within -1 to 1, that doesn't come round again in a clip's time.
pub(crate) fn wander(t: f64, seed: f64) -> f32 {
    let w = |period: f64, k: f64| (t / period * std::f64::consts::TAU + seed * k).sin();
    (0.5 * w(5.3, 1.0) + 0.32 * w(3.1, 2.3) + 0.18 * w(1.9, 4.1)) as f32
}

/// How much a hand at `t` only holds: 1 while it does, coming to 0 as it takes the device or
/// lets it go (`spans`, see `away`).
fn holding(spans: &[[f64; 2]], t: f64) -> f32 {
    (1.0 - away(spans, t - REACH_IN)) * (1.0 - away(spans, t)) * (1.0 - away(spans, t + REACH_OUT))
}

/// How far a holding hand's grip has eased at `t`: people settle a phone in their hand every few
/// seconds. Not near a touch, where the thumb has work to do.
pub fn easing(spans: &[[f64; 2]], tracks: &[TouchTrack], t: f64) -> f32 {
    const CLEAR: f64 = 0.7;
    let busy = |tr: &TouchTrack| {
        let (from, to) = (tr.begin() - APPROACH, tr.end() + LIFT + LINGER + HOME);
        ease(1.0 - (from - t).max(t - to).max(0.0) / CLEAR)
    };
    let quiet = tracks.iter().filter(|tr| !tr.points.is_empty()).map(busy).fold(1.0f32, |k, b| k.min(1.0 - b));
    // Every step has the hand skinned anew: thirty a second are smooth at this pace, and the
    // moments a frame's motion blur is made of share one.
    let t = (t * 30.0).round() / 30.0;
    let w = 0.5 + 0.5 * wander(t, 0.7);
    holding(spans, t) * quiet * w * w
}

/// How a held device and its hand drift together at `t`: no one holds a phone quite still. It
/// turns about the wrist, below the device, by a fraction of a degree. `half` as for `nudge`.
pub fn sway(spans: &[[f64; 2]], t: f64, half: Vec2) -> Mat4 {
    const TURN: Vec3 = Vec3::new(0.0075, 0.0105, 0.005);    // radians: nod, turn, tilt
    const RISE: f32 = 0.006;                                // of the device's height
    let k = holding(spans, t);
    if away(spans, t) > 0.0 {
        return Mat4::IDENTITY;
    }
    let turn = TURN * k * Vec3::new(wander(t, 1.9), wander(t * 0.83, 5.2), wander(t * 0.91, 3.4));
    // And it gives as the hand closes on it: down into the palm, and up again.
    let taken = spans.iter().map(|s| ((t - s[0] - REACH_IN) / 0.22) as f32).filter(|s| (0.0..9.0).contains(s)).map(|s| (s * (1.0 - s).exp()).powi(2)).fold(0.0, f32::max);
    // (Over before the hand leaves, when it has it only for a moment.)
    let left = spans.iter().filter(|s| t < s[1]).map(|s| ((s[1] - REACH_OUT - t) / 0.2) as f32).fold(f32::INFINITY, f32::min);
    let taken = taken * left.clamp(0.0, 1.0);
    let wrist = Vec3::new(0.0, -1.3 * half.y, 0.0);
    Mat4::from_translation(wrist + Vec3::new(0.0, (wander(t * 0.77, 8.6) * k - taken) * RISE * 2.0 * half.y, 0.0))
        * Mat4::from_quat(Quat::from_euler(glam::EulerRot::YXZ, turn.y, turn.x, turn.z))
        * Mat4::from_translation(-wrist)
}

/// The pointing hand stays over the screen when the next touch is this soon; else it leaves and
/// comes back.
const P_STAY: f64 = 1.7;
const P_IN: f64 = 0.62;
const P_OUT: f64 = 0.74;
/// How a held device gives under a touch: the pressed spot goes back a little and springs out
/// again, the device turning about where it lies in the hand (low on its back). `half`: the
/// screen's half width and height, device units. The device's own transform, to go after the
/// rest of its pose; the hand, being placed on the device, goes with it.
pub fn nudge(tracks: &[TouchTrack], t: f64, half: Vec2) -> Mat4 {
    const SETTLE: f64 = 0.075;      // seconds to the deepest point; back out over a few times that
    const TURN: f32 = 0.03;         // radians, pressed a device's height from where it is held
    const PUSH: f32 = 0.004;        // and straight back, of its height
    let (mut pitch, mut yaw, mut push) = (0.0f32, 0.0f32, 0.0f32);
    for track in tracks {
        let (Some(first), since) = (track.points.first(), t - track.begin()) else { continue };
        if !(0.0..SETTLE * 9.0).contains(&since) {
            continue;
        }
        let s = (since / SETTLE) as f32;
        let give = s * (1.0 - s).exp();
        pitch += (0.8 - first.y) * give;
        yaw += (first.x - 0.5) * half.x / half.y * give;
        push += give;
    }
    let held = Vec3::new(0.0, -0.6 * half.y, 0.0);
    Mat4::from_translation(held + Vec3::new(0.0, 0.0, -push * PUSH * 2.0 * half.y))
        * Mat4::from_rotation_x(-pitch * TURN)
        * Mat4::from_rotation_y(yaw * TURN)
        * Mat4::from_translation(-held)
}

pub(crate) const P_PRESS: f64 = 0.075;
pub(crate) const P_LIFT: f64 = 0.13;
const P_LINGER: f64 = 0.16;
/// A hovering fingertip is this far off the glass, in the device's units (2 to its height).
const P_HOVER: f32 = 0.13;

/// A tap's fingertip goes this much further than the glass (metres), as its pad gives; it takes
/// this long to, from when it lands, and as long to come round again.
const P_DEEP: f32 = 0.0014;
const P_GIVE: f64 = 0.07;

/// How hard the finger that plays `tr` presses at `t` (`PointerPose::press`).
fn pressing(tr: &TouchTrack, t: f64) -> f32 {
    ease((t.min(tr.end()) - tr.begin()) / P_GIVE) * (1.0 - ease((t - tr.end()) / P_GIVE))
}

/// A reach is quick off the mark and slow to arrive.
fn settle(x: f64) -> f32 {
    let x = x.clamp(0.0, 1.0) as f32;
    1.0 - (1.0 - x).powi(3)
}

/// The pointing hand at `t` as it plays the touches the thumb leaves it (all of them with no
/// `grip`): it reaches in for the first, hovers from one to the next while they come close
/// together, and draws back out when there is a wait. None while it is out of the picture.
pub fn pointer_playing(grip: Option<(&Grip, bool)>, tracks: &[TouchTrack], t: f64, aspect: f32) -> Option<PointerPose> {
    let thumbs = |tr: &TouchTrack| {
        grip.is_some_and(|(g, left)| {
            let p = tr.position(tr.begin());
            g.typing().thumb_at(if left { [1.0 - p[0], p[1]] } else { p }, aspect).is_some()
        })
    };
    let mut mine: Vec<&TouchTrack> = tracks.iter().filter(|tr| !tr.points.is_empty() && !thumbs(tr)).collect();
    mine.sort_by(|a, b| a.begin().total_cmp(&b.begin()));
    // One finger: a touch that starts while another is down is not played.
    let mut kept: Vec<&TouchTrack> = Vec::new();
    for tr in mine {
        if kept.last().is_none_or(|k| tr.begin() > k.end()) {
            kept.push(tr);
        }
    }
    let prev = kept.iter().rev().find(|tr| tr.begin() <= t);
    let next = kept.iter().find(|tr| tr.begin() > t);
    if let Some(p) = prev {
        if t <= p.end() {
            return Some(PointerPose { at: p.position(t), lift: 0.0, away: 0.0, press: pressing(p, t) });
        }
    }
    if let (Some(p), Some(n)) = (prev, next) {
        let gap = n.begin() - p.end();
        if gap < P_STAY {
            let (since, until) = (t - p.end(), n.begin() - t);
            let (from, to) = (p.position(p.end()), n.position(n.begin()));
            let k = ease((since - P_LIFT * 0.4) / (gap - P_LIFT * 0.4 - P_PRESS).max(1e-3));
            let far = (((to[0] - from[0]) * aspect).powi(2) + (to[1] - from[1]).powi(2)).sqrt();
            // It lifts, crosses in an arc that is higher the further it has to go, and comes down.
            let up = ease(since / P_LIFT).min(ease(until / P_PRESS));
            let lift = up * (1.0 + 1.4 * far.min(1.0) * (std::f32::consts::PI * k).sin());
            return Some(PointerPose { at: [from[0] + (to[0] - from[0]) * k, from[1] + (to[1] - from[1]) * k], lift, away: 0.0, press: pressing(p, t) });
        }
    }
    if let Some(n) = next {
        let until = n.begin() - t;
        if until < P_IN {
            return Some(PointerPose { at: n.position(n.begin()), lift: ease(until / P_PRESS), away: 1.0 - settle((P_IN - until) / (P_IN - P_PRESS)), press: 0.0 });
        }
    }
    if let Some(p) = prev {
        let since = t - p.end();
        if since < P_LIFT + P_LINGER + P_OUT {
            let out = ((since - P_LIFT - P_LINGER) / P_OUT).clamp(0.0, 1.0) as f32;
            return Some(PointerPose { at: p.position(p.end()), lift: ease(since / P_LIFT), away: out * out * out, press: pressing(p, t) });
        }
    }
    None
}

/// A laptop's touches by the hand that plays them: first the one that does most (the `left`, or
/// the right), then the other, which has what is on its own side. Reached for by the first, the
/// far side would have the whole screen behind its arm.
pub fn by_side(tracks: &[TouchTrack], left: bool) -> [Vec<TouchTrack>; 2] {
    const FAR: f32 = 0.60;
    const NEAR: f32 = 0.45;
    let mut sorted: Vec<&TouchTrack> = tracks.iter().filter(|tr| !tr.points.is_empty()).collect();
    sorted.sort_by(|a, b| a.begin().total_cmp(&b.begin()));
    let mut out = [Vec::new(), Vec::new()];
    let mut last: Option<(f64, usize)> = None;
    for tr in sorted {
        // How far over from the first hand's side it is, along all of a drag.
        let x = tr.points.iter().map(|p| p.x).sum::<f32>() / tr.points.len() as f32;
        let over = if left { x } else { 1.0 - x };
        // In the middle, whichever hand is there already.
        let there = last.filter(|(end, _)| tr.begin() - end < P_STAY).map_or(0, |l| l.1);
        let who = if over > FAR { 1 } else if over < NEAR { 0 } else { there };
        last = Some((tr.end(), who));
        out[who].push(tr.clone());
    }
    out
}

/// Where the pointing hand goes for `pose`: its own space (see `HandModel::pointing`) to the
/// device's. `screen` is the screen's half size and `screen_z` its glass, in the device's units;
/// `unit` is those units to a metre. A left hand comes in from the left.
pub fn pointer_placement(pose: PointerPose, screen: Vec2, screen_z: f32, unit: f32, left: bool) -> Mat4 {
    // Worked out for a right hand, which comes up from the lower right, and mirrored for a left.
    let side = if left { -1.0 } else { 1.0 };
    let target = Vec3::new(side * (pose.at[0] - 0.5) * 2.0 * screen.x, (0.5 - pose.at[1]) * 2.0 * screen.y, screen_z + pose.lift * P_HOVER - pose.press * P_DEEP * unit);
    // The pad in pointer.txt is measured at this angle of approach. Keep the curled
    // fingers above the glass even when the index reaches across the whole screen.
    let d = (Vec3::new(-0.40, 0.56, -0.96) + Vec3::Z * 0.10 * pose.lift.min(1.5)).normalize();
    let m = (-Vec3::Z - d * (-Vec3::Z).dot(d)).normalize();
    let back = Vec3::new(-d.x, -d.y, 0.0).normalize() * 5.5 + Vec3::Z * 0.6;
    let place = Mat4::from_translation(target + back * pose.away) * Mat4::from_mat3(Mat3::from_cols(d, m, d.cross(m))) * Mat4::from_scale(Vec3::splat(unit));
    if left { Mat4::from_scale(Vec3::new(-1.0, 1.0, 1.0)) * place } else { place }
}

/// How long before a touch the pointing hand comes in, and after it is out again.
pub const POINT_IN: f64 = P_IN;
pub const POINT_OUT: f64 = P_LIFT + P_LINGER + P_OUT;

/// The same for a laptop's screen: the arm comes over the deck (`base`), not up from under it, as
/// level as it has to be to keep clear of it: `own` is the hand in its own space.
pub fn laptop_placement(own: &[Vertex], pose: PointerPose, screen: Vec2, screen_z: f32, unit: f32, left: bool, base: &crate::laptop::LaptopBase) -> Mat4 {
    let mirror = Mat4::from_scale(Vec3::new(if left { -1.0 } else { 1.0 }, 1.0, 1.0));
    let still = mirror * pointer_placement(PointerPose { away: 0.0, ..pose }, screen, screen_z, unit, left);
    let tip = still.w_axis.truncate();
    // How far it is over the deck; past its front edge it may go down again, but not steeply.
    let over = |p: Vec3| {
        let p = p - base.point(0.0, 0.0, 0.0);
        (p.dot(base.up()) + (p.dot(base.dir()) - base.depth).max(0.0)) / unit
    };
    let skin: Vec<Vec3> = own.iter().step_by(37).filter(|v| v.pos[0] > -0.55).map(|v| Vec3::from(v.pos)).collect();
    let turned = |a: f32| Mat4::from_translation(tip) * Mat4::from_rotation_x(-a) * Mat4::from_translation(-tip) * still;
    // (a finger low on the screen can't be further over the deck than it is)
    let least = (over(tip) - 0.008).clamp(0.002, 0.014);
    let clear = |a: f32| { let m = turned(a); skin.iter().map(|p| over(m.transform_point3(*p))).fold(f32::MAX, f32::min) - least };
    let (mut lo, mut hi) = (0.0f32, 70.0f32.to_radians());
    if clear(lo) >= 0.0 { hi = lo } else {
        for _ in 0..14 {
            let mid = (lo + hi) / 2.0;
            if clear(mid) >= 0.0 { hi = mid } else { lo = mid }
        }
    }
    let back = Vec3::new(0.34, 0.0, 0.0) + base.dir() * 0.62 + base.up() * 0.05;
    mirror * Mat4::from_translation(back * unit * pose.away) * turned(hi)
}

/// One of the hand's pictures (its skin, its detail map) as sRGB RGBA8, rows from the top:
/// `name` in `folder`, whatever ending it is asked for by. A JPEG (`.jpg`) is taken first: a
/// skin as PNG is 15 MB, as JPEG under 2 with nothing to see between them. A JPEG has no fourth
/// channel, so that comes from a grey PNG beside it (`<name>_a.png`) where there is one. Else
/// the PNG itself.
pub fn picture(folder: &std::path::Path, name: &str) -> Result<(Vec<u8>, u32, u32), String> {
    let stem = name.rsplit_once('.').map_or(name, |(stem, _)| stem);
    let fail = |path: &std::path::Path, e: &dyn std::fmt::Display| format!("{}: {e}", path.display());
    let png = |path: &std::path::Path| -> Result<(Vec<u8>, png::ColorType, u32, u32), String> {
        let mut reader = png::Decoder::new(std::fs::File::open(path).map_err(|e| fail(path, &e))?).read_info().map_err(|e| fail(path, &e))?;
        let mut px = vec![0u8; reader.output_buffer_size()];
        let info = reader.next_frame(&mut px).map_err(|e| fail(path, &e))?;
        if info.bit_depth != png::BitDepth::Eight { return Err(fail(path, &"not 8 bits a channel")); }
        px.truncate(info.buffer_size());
        Ok((px, info.color_type, info.width, info.height))
    };
    let jpeg = folder.join(format!("{stem}.jpg"));
    if jpeg.exists() {
        use zune_jpeg::zune_core::{bytestream::ZCursor, colorspace::ColorSpace, options::DecoderOptions};
        let bytes = std::fs::read(&jpeg).map_err(|e| fail(&jpeg, &e))?;
        let mut decoder = zune_jpeg::JpegDecoder::new_with_options(ZCursor::new(&bytes), DecoderOptions::default().jpeg_set_out_colorspace(ColorSpace::RGBA));
        let mut rgba = decoder.decode().map_err(|e| fail(&jpeg, &e))?;
        let info = decoder.info().ok_or_else(|| fail(&jpeg, &"no size"))?;
        let (width, height) = (info.width as u32, info.height as u32);
        if rgba.len() != (width * height * 4) as usize { return Err(fail(&jpeg, &"not RGB")); }
        let fourth = folder.join(format!("{stem}_a.png"));
        if fourth.exists() {
            let (a, kind, w, h) = png(&fourth)?;
            if kind != png::ColorType::Grayscale || (w, h) != (width, height) { return Err(fail(&fourth, &"not a grey picture the size of its JPEG")); }
            for (p, a) in rgba.chunks_exact_mut(4).zip(a) { p[3] = a; }
        }
        return Ok((rgba, width, height));
    }
    let path = folder.join(format!("{stem}.png"));
    let (px, kind, width, height) = png(&path)?;
    let rgba = match kind {
        png::ColorType::Rgba => px,
        png::ColorType::Rgb => px.chunks_exact(3).flat_map(|p| [p[0], p[1], p[2], 255]).collect(),
        other => return Err(fail(&path, &format!("{other:?} is not RGB"))),
    };
    Ok((rgba, width, height))
}

/// A bone of the hand as a round limb, for the shadows it casts: from `a` to `b`, `r` thick.
/// `part` says which bones are one limb end to end (a finger's three share theirs: 1 the thumb
/// to 5), and which are the palm (`Limb::PALM` and up), whose shade falls on the device alone.
#[derive(Clone, Copy, Debug)]
pub struct Limb {
    pub a: Vec3,
    pub b: Vec3,
    pub r: f32,
    pub part: f32,
}

impl Limb {
    pub const PALM: f32 = 100.0;

    pub fn transformed(&self, m: &Mat4, scale: f32) -> Limb {
        Limb { a: m.transform_point3(self.a), b: m.transform_point3(self.b), r: self.r * scale, part: self.part }
    }
}

/// `mesh` moved by `m`; `flip` turns its faces over, for a mirroring `m`.
pub fn moved(mesh: &Mesh, m: &Mat4, flip: bool) -> Mesh {
    moved_above(mesh, m, flip, f32::NEG_INFINITY)
}

/// A fingertip pressed on glass: where (the middle of what touches), how deep its skin would be
/// in the glass if it didn't give, the glass's height, and a millimetre, in the device's units.
///
/// Flesh keeps its bulk: what the glass pushes up out of the pad goes out to the sides, most just
/// over the glass, so a pressed fingertip is broader; and the blood goes out of it, so its nail
/// pales. (A fingertip under a tap's weight is a tenth or so broader.)
#[derive(Clone, Copy, Debug)]
pub(crate) struct Squash {
    at: Vec3,
    deep: f32,
    mm: f32,
}

impl Squash {
    /// The most a pad gives, and how far from the middle of what touches it spreads and pales (mm).
    const MOST: f32 = 2.0;
    const SPREADS: f32 = 13.0;
    const PALES: f32 = 19.0;

    /// The press of the skin at `tip` on glass at height `glass`, within `half` of the middle; None if none of it is in the glass.
    fn of(tip: impl Iterator<Item = Vec3>, glass: f32, half: Vec2, mm: f32) -> Option<Self> {
        let (mut sum, mut total, mut deep) = (Vec3::ZERO, 0.0f32, 0.0f32);
        for p in tip {
            let d = glass - p.z;
            if d > 0.0 && p.x.abs() < half.x && p.y.abs() < half.y {
                (sum, total, deep) = (sum + p * d, total + d, deep.max(d));
            }
        }
        (total > 0.0).then(|| Squash { at: (sum / total).truncate().extend(glass), deep: deep.min(Self::MOST * mm), mm })
    }

    /// Where skin at `p`, facing `n`, goes.
    fn spread(&self, p: Vec3, n: Vec3) -> Vec3 {
        let near = 1.0 - (p.distance(self.at) / (Self::SPREADS * self.mm)).min(1.0);
        let over = ((p.z - self.at.z) / self.mm).max(0.0);
        let out = 0.62 * self.deep * near * near * (3.0 - 2.0 * near) * (1.0 - (over / 9.0).min(1.0)).powi(2);
        p + n.truncate().extend(0.0) * out
    }

    /// How pale it is there, 0 to 1.
    fn pale(&self, p: Vec3) -> f32 {
        let near = 1.0 - (p.distance(self.at) / (Self::PALES * self.mm)).min(1.0);
        near * near * (3.0 - 2.0 * near) * (self.deep / (1.4 * self.mm)).min(1.0)
    }
}

/// Compress the pointing pad against the glass as it lands. Only the very
/// end of the finger reaches this plane, and it recovers as the hand lifts.
pub(crate) fn moved_above(mesh: &Mesh, m: &Mat4, flip: bool, glass: f32) -> Mesh {
    let vertices = moved_vertices(&mesh.vertices, m, glass);
    let mut indices = mesh.indices.clone();
    if flip {
        indices.chunks_exact_mut(3).for_each(|t| t.swap(1, 2));
    }
    Mesh { vertices, indices }
}

/// The pointing hand's vertices (`HandModel::pointing`) where `m` puts them, its fingertip squashed
/// on the glass at height `glass`. `tip` are the fingertip's own, `mm` a millimetre there.
pub(crate) fn pointing_vertices(vertices: &[Vertex], tip: &[u32], m: &Mat4, glass: f32, mm: f32) -> Vec<Vertex> {
    let Some(squash) = Squash::of(tip.iter().map(|&i| m.transform_point3(Vec3::from(vertices[i as usize].pos))), glass, Vec2::INFINITY, mm) else {
        return moved_vertices(vertices, m, glass);
    };
    let normal_m = Mat3::from_mat4(*m).inverse().transpose();
    shared_out(vertices.len(), |i| {
        let mut out = vertices[i];
        let (p, n) = (m.transform_point3(Vec3::from(out.pos)), (normal_m * Vec3::from(out.normal)).normalize_or_zero());
        let spread = squash.spread(p, n);
        // (eased onto the glass, not cut off flat at it, as skin on what it holds: `Body::pressed`;
        // the more the harder it presses, so that nothing jumps as it lands)
        let (over, give) = (spread.z - glass, (Body::GIVE * mm).min(squash.deep * 2.0).max(1e-9));
        let over = if over >= give { over } else if over <= -give { 0.0 } else { (over + give).powi(2) / (4.0 * give) };
        out.pos = spread.with_z(glass + over).into();
        out.normal = n.into();
        out.pbr[1] = squash.pale(p);
        out
    })
}

/// The vertices of `moved_above`.
pub(crate) fn moved_vertices(vertices: &[Vertex], m: &Mat4, glass: f32) -> Vec<Vertex> {
    let normal_m = Mat3::from_mat4(*m).inverse().transpose();
    shared_out(vertices.len(), |i| {
        let mut out = vertices[i];
        out.pos = m.transform_point3(Vec3::from(out.pos)).into();
        out.pos[2] = out.pos[2].max(glass);
        out.normal = (normal_m * Vec3::from(out.normal)).normalize_or_zero().into();
        out
    })
}

/// `make` for each of `n` vertices, a hand's shared out over a few cores: it is posed again for
/// every frame, and each vertex by itself.
fn shared_out(n: usize, make: impl Fn(usize) -> Vertex + Sync) -> Vec<Vertex> {
    const CORES: usize = 4;
    if n < 8192 {
        return (0..n).map(make).collect();
    }
    let mut out = vec![<Vertex as bytemuck::Zeroable>::zeroed(); n];
    let each = n.div_ceil(CORES);
    std::thread::scope(|s| {
        for (c, part) in out.chunks_mut(each).enumerate() {
            let make = &make;
            s.spawn(move || part.iter_mut().enumerate().for_each(|(i, v)| *v = make(c * each + i)));
        }
    });
    out
}

impl HandModel {
    /// The fingers' bones as limbs, in the hand's space (metres), for joints placed as `globals`.
    /// Drawn a little thinner than the flesh, so skin never sits inside its own limb.
    pub fn limbs(&self, globals: &[Mat4]) -> Vec<Limb> {
        let mut out = Vec::new();
        for finger in 1..=5 {
            // Stop each shadow capsule one radius short of the end of the
            // scanned digit. A short capsule leaves a bright gap under a tap.
            let (radii, tip) = match finger {
                1 => ([0.0125, 0.0100, 0.0088], 0.030),
                2 => ([0.0086, 0.0075, 0.0065], 0.025),
                3 => ([0.0086, 0.0075, 0.0065], 0.022),
                4 => ([0.0086, 0.0075, 0.0065], 0.023),
                _ => ([0.0074, 0.0064, 0.0056], 0.021),
            };
            let at: Vec<Option<usize>> = (1..=3).map(|k| self.joints.iter().position(|j| j.name == format!("finger{finger}-{k}.R"))).collect();
            for k in 0..3 {
                let Some(i) = at[k] else { continue };
                let a = globals[i].w_axis.truncate();
                let b = match at.get(k + 1).copied().flatten() {
                    Some(n) => globals[n].w_axis.truncate(),
                    None => a + globals[i].y_axis.truncate().normalize_or_zero() * tip,
                };
                out.push(Limb { a, b, r: radii[k] * 0.86, part: finger as f32 });
            }
        }
        out
    }

    /// The palm as limbs: a bar from the wrist to each finger's knuckle.
    pub fn palm(&self, globals: &[Mat4]) -> Vec<Limb> {
        let at = |name: String| self.joints.iter().position(|j| j.name == name).map(|i| globals[i].w_axis.truncate());
        let Some(wrist) = at("wrist.R".into()) else { return Vec::new() };
        (2..=5).filter_map(|finger| at(format!("finger{finger}-1.R")).map(|b| Limb { a: wrist, b, r: 0.0115, part: Limb::PALM + finger as f32 })).collect()
    }

    /// Skin both hands the same way. Keep the device scale and left-hand reflection
    /// outside the joint transforms, and press the skin only after posing it.
    fn deform(&self, globals: &[Mat4], rotations: &[(String, Quat)], place: Mat4, body: Option<(Body, f32)>) -> Vec<Vertex> {
        // The thumb of a hand that holds a device, pressed on its screen.
        let squash = body.and_then(|(b, mm)| {
            let skin: Vec<_> = globals.iter().zip(&self.joints).map(|(g, j)| *g * j.inverse_bind).collect();
            let at = |&i: &u32| {
                let v = &self.vertices[i as usize];
                let m = v.joints.iter().zip(&v.weights).fold(Mat4::ZERO, |m, (&j, &w)| m + skin[j as usize] * w);
                place.transform_point3(m.transform_point3(v.pos)) - Vec3::new(0.0, b.centre_y, b.centre_z)
            };
            let on = Squash::of(self.tip(1).iter().map(at), b.half.z + Body::FACE * mm, b.half.truncate(), mm)?;
            // (a thumb behind the device, or on its edge, is not on the screen)
            (on.deep < b.half.z).then(|| Squash { at: on.at + Vec3::new(0.0, b.centre_y, b.centre_z), ..on })
        });
        let skin: Vec<_> = globals.iter().zip(&self.joints).map(|(g, j)| *g * j.inverse_bind).collect();
        let normal_m = Mat3::from_mat4(place).inverse().transpose();
        let taut = Taut::of(self, rotations);
        let let_out = self.let_out();
        shared_out(self.vertices.len(), |i| {
            let (v, out) = (&self.vertices[i], &let_out[i]);
            let t = taut.at(v);
            let mut m = Mat4::ZERO;
            for (&joint, &weight) in v.joints.iter().zip(&v.weights) {
                if weight > 0.0 {
                    m += skin[joint as usize] * weight;
                }
            }
            let pos = place.transform_point3(m.transform_point3(v.pos.lerp(out.0, t)));
            let normal = (normal_m * Mat3::from_mat4(m) * v.normal.lerp(out.1, t)).normalize_or_zero();
            let pale = squash.map_or(0.0, |s| s.pale(pos));
            let pos = squash.map_or(pos, |s| s.spread(pos, normal));
            let pos = body.map_or(pos, |(b, mm)| b.pressed(pos, mm));
            Vertex { pbr: [t, pale], ..Vertex::new(pos.into(), normal.into(), v.uv, 0.0) }
        })
    }

    /// The vertices of a finger's end (1 the thumb to 5).
    pub(crate) fn tip(&self, finger: usize) -> &[u32] {
        &self.tips.get_or_init(|| std::array::from_fn(|f| {
            let of = |s: &SkinVertex| s.joints.iter().zip(s.weights).any(|(&j, w)| w > 0.5 && finger_joint(&self.joints[j as usize].name) == Some((f as u8 + 1, 3)));
            self.vertices.iter().enumerate().filter(|(_, s)| of(s)).map(|(i, _)| i as u32).collect()
        }))[finger - 1]
    }

    /// The hand pointing, in the pointer's own space: metres, the fingertip's pad at the origin,
    /// x the way the finger points, y the way the pad faces. With its fingers' limbs.
    pub fn pointing(&self, pointer: &Pointer) -> (Mesh, Vec<Limb>) {
        let globals = self.globals(&pointer.rotations);
        let basis = Mat3::from_cols(pointer.axis, pointer.pad, pointer.axis.cross(pointer.pad));
        let to_own = Mat4::from_mat3(basis.inverse()) * Mat4::from_translation(-pointer.tip);
        let vertices = self.deform(&globals, &pointer.rotations, to_own, None);
        let limbs = self.limbs(&globals).iter().map(|l| l.transformed(&to_own, 1.0)).collect();
        (Mesh { vertices, indices: self.indices.clone() }, limbs)
    }

    /// The hand that opens a lid, its joints part of the way to its other poses: `to` has how far
    /// for each pose, the wrist's first and then each finger's. In the pointer's own space with
    /// the index fingertip at the origin whatever the pose.
    pub fn pointing_as(&self, pose: &Pointing) -> Vec<Vertex> {
        let (rotations, globals, to_own) = self.pose_across(pose);
        self.deform(&globals, &rotations, to_own, None)
    }

    /// `pointer` with the wrist that its file leaves as the model has it, so it can turn into
    /// another file's (`Pointing::turning`).
    pub fn with_wrist(&self, pointer: &Pointer) -> Pointer {
        let mut p = pointer.clone();
        if !p.rotations.iter().any(|(n, _)| n == "wrist.R") {
            p.rotations.extend(self.joints.iter().find(|j| j.name == "wrist.R").map(|j| (j.name.clone(), j.rotation)));
        }
        p
    }

    /// The same hand's fingers, palm and forearm as limbs.
    pub fn pointing_limbs(&self, pose: &Pointing) -> Vec<Limb> {
        let (_, globals, to_own) = self.pose_across(pose);
        let mut limbs = self.limbs(&globals);
        // (the palm and the arm are in the light's way here as the fingers are, so not `Limb::PALM`)
        limbs.extend(self.palm(&globals).into_iter().map(|l| Limb { part: l.part - Limb::PALM + 20.0, ..l }));
        let at = |name: &str| self.joints.iter().position(|j| j.name == name).map(|i| globals[i].w_axis.truncate());
        if let (Some(elbow), Some(wrist)) = (at("lowerarm01.R"), at("wrist.R")) {
            // (thicker past its middle; and on past the elbow)
            let thick = wrist.lerp(elbow, 0.45);
            limbs.push(Limb { a: wrist, b: thick, r: 0.027, part: 30.0 });
            limbs.push(Limb { a: thick, b: wrist + (elbow - wrist) * 2.4, r: 0.035, part: 30.0 });
        }
        limbs.iter().map(|l| l.transformed(&to_own, 1.0)).collect()
    }

    fn pose_across(&self, pose: &Pointing) -> (Vec<(String, Quat)>, Vec<Mat4>, Mat4) {
        let mut rotations = Self::pose_between(pose.of, pose.to);
        let (mut own, mut over) = (pose.of.pad, 0.0);
        if let Some((other, to, k)) = pose.turning {
            for ((_, q), (_, o)) in rotations.iter_mut().zip(Self::pose_between(other, to)) {
                *q = q.slerp(o, k);
            }
            (own, over) = (own.lerp(other.pad, k), k);
        }
        let globals = self.globals(&rotations);
        // (the same point of the fingertip in either file, to a hair)
        let tip = |p: &Pointer| if p.fixed { p.tip } else { match self.joints.iter().position(|j| j.name == "finger2-3.R") {
            Some(i) => (globals[i] * self.globals(&p.rotations)[i].inverse()).transform_point3(p.tip),
            None => p.tip,
        } };
        let at = pose.turning.map_or(tip(pose.of), |(other, ..)| tip(pose.of).lerp(tip(other), over));
        // (`pointer.txt`'s is along its finger, the others' along the arm)
        let axis = match pose.turning {
            Some((other, _, k)) if other.axis != pose.of.axis => pose.of.axis.lerp(other.axis, k).normalize(),
            _ => pose.of.axis,
        };
        let own = (own - axis * own.dot(axis)).normalize();
        let basis = Mat3::from_cols(axis, own, axis.cross(own));
        (rotations, globals, Mat4::from_mat3(basis.inverse()) * Mat4::from_translation(-at))
    }

    /// The joints of `pointer` part of the way to its other poses.
    fn pose_between(pointer: &Pointer, to: &[[f32; 6]]) -> Vec<(String, Quat)> {
        pointer.rotations.iter().map(|(name, q)| {
            let which = finger_joint(name).map_or(0, |(f, _)| f as usize).min(5);
            let q = pointer.poses.iter().zip(to).fold(*q, |q, (pose, k)| {
                pose.iter().find(|(n, _)| n == name).map_or(q, |(_, other)| q.slerp(*other, k[which]))
            });
            (name.clone(), q)
        }).collect()
    }

    /// The holding hand's fingers and palm as limbs in the device's space, the hand as `held` has it.
    pub fn held_limbs(&self, grip: &Grip, held: Held, half_h: f32, left: bool) -> Vec<Limb> {
        let unit = 2.0 * half_h / grip.device_height;
        let mirror = if left { Vec3::new(-1.0, 1.0, 1.0) } else { Vec3::ONE };
        let (placed, rotations) = grip.pose(self, held);
        let to_device = Mat4::from_scale(mirror * unit) * placed;
        let globals = self.globals(&rotations);
        self.limbs(&globals).iter().chain(&self.palm(&globals)).map(|l| l.transformed(&to_device, unit)).collect()
    }

    /// The way the forearm leaves the hand, in the hand's space; no grip turns it.
    pub fn arm(&self) -> Vec3 {
        let globals = self.globals(&[]);
        let at = |name: &str| self.joints.iter().position(|j| j.name == name).map(|i| globals[i].w_axis.truncate());
        match (at("lowerarm01.R"), at("wrist.R")) {
            (Some(elbow), Some(wrist)) => (elbow - wrist).normalize_or(Vec3::NEG_Y),
            _ => Vec3::NEG_Y,
        }
    }

    /// Where the wrist is in the hand's space (metres); no grip moves it.
    pub fn wrist(&self) -> Vec3 {
        let globals = self.globals(&[]);
        self.joints.iter().position(|j| j.name == "wrist.R").map_or(Vec3::ZERO, |i| globals[i].w_axis.truncate())
    }

    pub fn load(path: &std::path::Path) -> Result<Self, String> {
        let bytes = std::fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
        Self::from_glb(&bytes)
    }

    pub fn from_glb(bytes: &[u8]) -> Result<Self, String> {
        let gltf = gltf::Gltf::from_slice(bytes).map_err(|e| format!("not a readable glTF: {e}"))?;
        let blob = gltf.blob.as_deref();
        let buffer = |b: gltf::Buffer| match b.source() {
            gltf::buffer::Source::Bin => blob,
            gltf::buffer::Source::Uri(_) => None,
        };
        let skin = gltf.document.skins().next().ok_or("the file has no skin")?;
        let nodes: Vec<gltf::Node> = skin.joints().collect();
        let index_of = |node: usize| nodes.iter().position(|n| n.index() == node);
        // Each node's parent, and its transform in the scene.
        let mut parent_of = std::collections::HashMap::new();
        let mut world_of = std::collections::HashMap::new();
        let scene = gltf.document.default_scene().or_else(|| gltf.document.scenes().next()).ok_or("the file has no scene")?;
        let mut stack: Vec<(gltf::Node, Mat4)> = scene.nodes().map(|n| (n, Mat4::IDENTITY)).collect();
        while let Some((node, above)) = stack.pop() {
            let world = above * Mat4::from_cols_array_2d(&node.transform().matrix());
            world_of.insert(node.index(), (above, world));
            for child in node.children() {
                parent_of.insert(child.index(), node.index());
                stack.push((child, world));
            }
        }
        let inverse_binds: Vec<Mat4> = skin
            .reader(buffer)
            .read_inverse_bind_matrices()
            .ok_or("the skin has no inverse bind matrices")?
            .map(|m| Mat4::from_cols_array_2d(&m))
            .collect();
        let mut root = Mat4::IDENTITY;
        let mut joints = Vec::with_capacity(nodes.len());
        for (i, node) in nodes.iter().enumerate() {
            let parent = parent_of.get(&node.index()).and_then(|p| index_of(*p));
            if parent.is_none() {
                root = world_of.get(&node.index()).map(|w| w.0).unwrap_or(Mat4::IDENTITY);
            }
            if parent.is_some_and(|p| p >= i) {
                return Err("the skin lists a joint before its parent".into());
            }
            let (t, r, s) = node.transform().decomposed();
            joints.push(Joint {
                name: node.name().unwrap_or("").to_string(),
                parent,
                translation: Vec3::from(t),
                rotation: Quat::from_array(r),
                scale: Vec3::from(s),
                inverse_bind: inverse_binds.get(i).copied().unwrap_or(Mat4::IDENTITY),
            });
        }

        let mut vertices = Vec::new();
        let mut indices = Vec::new();
        for node in gltf.document.nodes().filter(|n| n.skin().is_some()) {
            let Some(mesh) = node.mesh() else { continue };
            for prim in mesh.primitives() {
                if prim.mode() != gltf::mesh::Mode::Triangles {
                    continue;
                }
                let reader = prim.reader(buffer);
                let Some(positions) = reader.read_positions() else { continue };
                let positions: Vec<[f32; 3]> = positions.collect();
                let normals: Vec<[f32; 3]> = reader.read_normals().ok_or("the hand has no normals")?.collect();
                let uvs: Vec<[f32; 2]> = reader.read_tex_coords(0).ok_or("the hand has no texture coordinates")?.into_f32().collect();
                let js: Vec<[u16; 4]> = reader.read_joints(0).ok_or("the hand has no joints")?.into_u16().collect();
                let ws: Vec<[f32; 4]> = reader.read_weights(0).ok_or("the hand has no weights")?.into_f32().collect();
                let base = vertices.len() as u32;
                for i in 0..positions.len() {
                    let mut w = ws[i];
                    let sum: f32 = w.iter().sum();
                    if sum > 0.0 {
                        w.iter_mut().for_each(|x| *x /= sum);
                    }
                    if js[i].iter().any(|j| *j as usize >= joints.len()) {
                        return Err("a vertex names a joint the skin doesn't have".into());
                    }
                    vertices.push(SkinVertex { pos: positions[i].into(), normal: normals[i].into(), uv: uvs[i], joints: js[i], weights: w });
                }
                match reader.read_indices() {
                    Some(idx) => indices.extend(idx.into_u32().map(|i| base + i)),
                    None => indices.extend(base..base + positions.len() as u32),
                }
            }
        }
        if vertices.is_empty() {
            return Err("the file has no skinned mesh".into());
        }
        Ok(HandModel { joints, root, vertices, indices, let_out: Default::default(), tips: Default::default() })
    }

    /// Metres of skin to a unit of the texture's coordinates, on the hand: the forearm's island
    /// is drawn smaller (the hand has the texels), so this is the scale most of the texture is
    /// at, not the mean over the skin.
    pub fn uv_scale(&self) -> f32 {
        let mut scales: Vec<(f32, f32)> = Vec::with_capacity(self.indices.len() / 3);
        for t in self.indices.chunks_exact(3) {
            let [a, b, c] = [&self.vertices[t[0] as usize], &self.vertices[t[1] as usize], &self.vertices[t[2] as usize]];
            let skin = (b.pos - a.pos).cross(c.pos - a.pos).length();
            let (e1, e2) = ([b.uv[0] - a.uv[0], b.uv[1] - a.uv[1]], [c.uv[0] - a.uv[0], c.uv[1] - a.uv[1]]);
            let uv = (e1[0] * e2[1] - e1[1] * e2[0]).abs();
            if uv > 0.0 && skin > 0.0 { scales.push(((skin / uv).sqrt(), uv)); }
        }
        // The scale half the texture (by its own area) is finer than.
        scales.sort_by(|a, b| a.0.total_cmp(&b.0));
        let half = scales.iter().map(|s| s.1).sum::<f32>() * 0.5;
        let mut under = 0.0;
        for (scale, uv) in &scales {
            under += uv;
            if under >= half { return *scale; }
        }
        1.0
    }

    /// Each joint's place in the hand's space, with `rotations` in place of the rest pose.
    /// The mesh at rest (each vertex's place and normal) with the folds over every knuckle let
    /// out, as they are when its joint is bent right over. A pose takes each vertex part of the
    /// way there, as far as its own knuckle is bent.
    fn let_out(&self) -> &[(Vec3, Vec3)] {
        self.let_out.get_or_init(|| {
            let every = Taut::with(self, |_| 1.0);
            let mut vertices: Vec<Vertex> = self.vertices.iter().map(|v| Vertex::new(v.pos.into(), v.normal.into(), v.uv, 0.0)).collect();
            relax(&self.indices, &self.vertices.iter().map(|v| every.at(v)).collect::<Vec<_>>(), &mut vertices);
            vertices.iter().map(|v| (v.pos.into(), v.normal.into())).collect()
        })
    }

    fn globals(&self, rotations: &[(String, Quat)]) -> Vec<Mat4> {
        let mut out: Vec<Mat4> = Vec::with_capacity(self.joints.len());
        for j in &self.joints {
            let r = rotations.iter().find(|(n, _)| *n == j.name).map(|(_, q)| *q).unwrap_or(j.rotation);
            let local = Mat4::from_scale_rotation_translation(j.scale, r, j.translation);
            out.push(match j.parent {
                Some(p) => out[p] * local,
                None => self.root * local,
            });
        }
        out
    }

    /// The hand's shadow in `grip`, as four limbs in the device's plane (forearm, palm, fingers,
    /// thumb): each a line from x, y to x, y, and its half width, in the device's units. Soft
    /// shadows of a few round limbs read as a hand's; its outline never shows in one. `on` is
    /// the frame of the part it holds, in the device's.
    pub fn shadow_limbs(&self, grip: &Grip, held: Held, half_h: f32, left: bool, on: Mat4) -> ([[f32; 4]; 4], [f32; 4]) {
        let unit = 2.0 * half_h / grip.device_height;
        let mirror = if left { Vec3::new(-1.0, 1.0, 1.0) } else { Vec3::ONE };
        let (placed, rotations) = grip.pose(self, held);
        let to_device = on * Mat4::from_scale(mirror * unit) * placed;
        let globals = self.globals(&rotations);
        let at = |name: &str| self.joints.iter().position(|j| j.name == name).map(|i| to_device.transform_point3(globals[i].w_axis.truncate()));
        let mean = |names: &[&str]| {
            let found: Vec<Vec3> = names.iter().filter_map(|n| at(n)).collect();
            (!found.is_empty()).then(|| found.iter().copied().sum::<Vec3>() / found.len() as f32)
        };
        let limb = |a: Option<Vec3>, b: Option<Vec3>, width: f32| match (a, b) {
            (Some(a), Some(b)) => ([a.x, a.y, b.x, b.y], width * unit),
            _ => ([0.0; 4], 0.0),
        };
        let knuckles = mean(&["finger2-1.R", "finger3-1.R", "finger4-1.R", "finger5-1.R"]);
        let tips = mean(&["finger2-3.R", "finger3-3.R", "finger4-3.R", "finger5-3.R"]);
        let parts = [
            limb(at("lowerarm01.R"), at("wrist.R"), 0.034),
            limb(at("wrist.R"), knuckles, 0.040),
            limb(knuckles, tips, 0.034),
            limb(at("finger1-1.R"), at("finger1-3.R"), 0.014),
        ];
        (parts.map(|p| p.0), parts.map(|p| p.1))
    }

    /// The hand in `grip`, as a mesh in the device's space: `half_h` is half the device's height
    /// there. `left` gives the other hand, holding the device from its other side.
    pub fn posed(&self, grip: &Grip, half_h: f32, left: bool) -> Mesh {
        self.posed_with(grip, Held::REST, half_h, left)
    }

    /// As `posed`, the hand as `held` has it (see `Grip::held`).
    pub fn posed_with(&self, grip: &Grip, held: Held, half_h: f32, left: bool) -> Mesh {
        self.posed_on(grip, held, half_h, left, None)
    }

    /// As `posed_with`, the skin pressed flat where it meets `body` (see `Body::pressed`).
    pub fn posed_on(&self, grip: &Grip, held: Held, half_h: f32, left: bool, body: Option<Body>) -> Mesh {
        Mesh { vertices: self.posed_vertices(grip, held, half_h, left, body), indices: self.triangles(left) }
    }

    /// The hand's triangles, the same however it is posed: the left hand is the right mirrored,
    /// so its are wound the other way.
    pub fn triangles(&self, left: bool) -> Vec<u32> {
        let mut indices = self.indices.clone();
        if left {
            indices.chunks_exact_mut(3).for_each(|t| t.swap(1, 2));
        }
        indices
    }

    /// The vertices of `posed_on`.
    pub fn posed_vertices(&self, grip: &Grip, held: Held, half_h: f32, left: bool, body: Option<Body>) -> Vec<Vertex> {
        let (placed, rotations) = grip.pose(self, held);
        let globals = self.globals(&rotations);
        let mirror = if left { Vec3::new(-1.0, 1.0, 1.0) } else { Vec3::ONE };
        let to_device = Mat4::from_scale(mirror * (2.0 * half_h / grip.device_height)) * placed;
        let mm = 2.0 * half_h / grip.device_height / 1000.0;
        self.deform(&globals, &rotations, to_device, body.map(|b| (b, mm)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn two_joint_hand() -> HandModel {
        // A joint at the origin and a child one unit up it; one vertex riding the child.
        let joint = |name: &str, parent, y: f32, bind_y: f32| Joint {
            name: name.into(),
            parent,
            translation: Vec3::new(0.0, y, 0.0),
            rotation: Quat::IDENTITY,
            scale: Vec3::ONE,
            inverse_bind: Mat4::from_translation(Vec3::new(0.0, -bind_y, 0.0)),
        };
        HandModel {
            joints: vec![joint("a", None, 0.0, 0.0), joint("b", Some(0), 1.0, 1.0)],
            root: Mat4::IDENTITY,
            vertices: vec![SkinVertex { pos: Vec3::new(0.0, 2.0, 0.0), normal: Vec3::Z, uv: [0.0; 2], joints: [1, 0, 0, 0], weights: [1.0, 0.0, 0.0, 0.0] }],
            indices: vec![0, 0, 0],
            let_out: Default::default(), tips: Default::default(),
        }
    }

    fn grip(rotations: Vec<(String, Quat)>) -> Grip {
        Grip { device_in_hand: Mat4::IDENTITY, device_height: 2.0, rotations, thumb: vec![], taps: None, between: None, free: None, pad: Default::default() }
    }

    /// The texture's scale on skin is the hand's: a forearm drawn at half the scale has a
    /// quarter of the texture for as much skin, and doesn't pull the measure its way.
    #[test]
    fn a_laptops_screen_is_touched_by_the_hand_nearer() {
        let tap = |t: f32, x: f32| TouchTrack { points: vec![crate::touch::TouchPoint { t, x, y: 0.5 }, crate::touch::TouchPoint { t: t + 0.1, x, y: 0.5 }] };
        let xs = |v: &[TouchTrack]| v.iter().map(|t| t.points[0].x).collect::<Vec<_>>();
        // (0.5 straight after one on the right is that hand's; after a wait, the first's again)
        let taps = [tap(1.0, 0.1), tap(2.0, 0.9), tap(3.0, 0.5), tap(9.0, 0.5)];
        let [first, other] = by_side(&taps, true);
        assert_eq!((xs(&first), xs(&other)), (vec![0.1, 0.5], vec![0.9, 0.5]));
        let [first, other] = by_side(&taps, false);
        assert_eq!((xs(&first), xs(&other)), (vec![0.9, 0.5, 0.5], vec![0.1]));
    }

    #[test]
    fn the_textures_scale_is_the_hands_not_the_forearms() {
        let mut m = two_joint_hand();
        let v = |x: f32, y: f32, u: f32, w: f32| SkinVertex { pos: Vec3::new(x, y, 0.0), normal: Vec3::Z, uv: [u, w], joints: [0; 4], weights: [1.0, 0.0, 0.0, 0.0] };
        // The hand: 0.2 m of skin square over 0.8 of the texture (0.25 m to a unit). The forearm:
        // as much skin over 0.4 (0.5 m to a unit).
        m.vertices = vec![v(0.0, 0.0, 0.0, 0.0), v(0.2, 0.0, 0.8, 0.0), v(0.0, 0.2, 0.0, 0.8),
                          v(1.0, 0.0, 0.0, 0.0), v(1.2, 0.0, 0.4, 0.0), v(1.0, 0.2, 0.0, 0.4)];
        m.indices = vec![0, 1, 2, 3, 4, 5];
        assert!((m.uv_scale() - 0.25).abs() < 1e-5, "{}", m.uv_scale());
    }

    /// Skin inside the device comes out to its surface the short way and lies just proud of it;
    /// skin clear of the device stays where it is.
    #[test]
    fn skin_inside_the_device_is_pressed_flat_against_it() {
        let body = Body { half: Vec3::new(0.48, 1.0, 0.06), corner: 0.1, centre_y: 0.0, centre_z: 0.0 };
        let mm = 0.013;                                   // 2 units is a 150 mm phone
        // A fingertip 2 mm into the back: out through the back, where it was across the phone.
        let p = body.pressed(Vec3::new(0.1, 0.3, -0.06 + 2.0 * mm), mm);
        assert!((p - Vec3::new(0.1, 0.3, -0.06 - 0.2 * mm)).length() < 1e-6, "{p}");
        // The ball of the thumb 1 mm into the right edge: out through the edge, past the buttons.
        let p = body.pressed(Vec3::new(0.48 - mm, -0.2, 0.01), mm);
        assert!((p - Vec3::new(0.48 + 0.5 * mm, -0.2, 0.01)).length() < 1e-6, "{p}");
        // Into a corner: out along its radius, as far from the corner's own middle as its edge is.
        let p = body.pressed(Vec3::new(0.44, 0.96, 0.0), mm);
        assert!(((p.truncate() - Vec2::new(0.38, 0.9)).length() - (0.1 + 0.5 * mm)).abs() < 1e-5, "{p}");
        // Clear of it: untouched. So is skin on the left, mirrored.
        let clear = Vec3::new(0.6, 0.0, 0.0);
        assert_eq!(body.pressed(clear, mm), clear);
        let p = body.pressed(Vec3::new(-0.48 + mm, -0.2, 0.01), mm);
        assert!((p.x + 0.48 + 0.5 * mm).abs() < 1e-6, "{p}");
    }

    /// Skin on the back of a bent finger joint is taut, and only there: not with the joint
    /// straight, not on the pad's side of it, not further along the finger than a knuckle is.
    #[test]
    fn skin_over_a_bent_knuckle_is_taut() {
        let joint = |name: &str, parent, y: f32, bind_y: f32| Joint {
            name: name.into(),
            parent,
            translation: Vec3::new(0.0, y, 0.0),
            rotation: Quat::IDENTITY,
            scale: Vec3::ONE,
            inverse_bind: Mat4::from_translation(Vec3::new(0.0, -bind_y, 0.0)),
        };
        // A finger up y, its middle joint 4 cm up; the joints' z is the pad's side.
        let skin = |y: f32, z: f32| SkinVertex { pos: Vec3::new(0.0, y, z * 0.008), normal: Vec3::new(0.0, 0.0, z), uv: [0.0; 2], joints: [1, 0, 0, 0], weights: [1.0, 0.0, 0.0, 0.0] };
        let h = HandModel {
            joints: vec![joint("finger2-1.R", None, 0.0, 0.0), joint("finger2-2.R", Some(0), 0.04, 0.04)],
            root: Mat4::IDENTITY,
            vertices: vec![skin(0.04, -1.0), skin(0.04, 1.0), skin(0.06, -1.0)],
            indices: vec![0, 1, 2],
            let_out: Default::default(), tips: Default::default(),
        };
        let taut = |bend: f32| -> Vec<f32> {
            let g = Grip { device_height: 0.15, ..grip(vec![("finger2-2.R".into(), Quat::from_rotation_x(bend))]) };
            h.posed(&g, 1.0, false).vertices.iter().map(|v| v.pbr[0]).collect()
        };
        assert_eq!(taut(0.0), vec![0.0; 3]);
        let bent = taut(60f32.to_radians());
        assert!(bent[0] > 0.99, "{bent:?}");
        assert_eq!(bent[1..], [0.0, 0.0]);
        // Bent back the other way (a finger pressed flat) nothing is drawn taut.
        assert_eq!(taut(-0.5), vec![0.0; 3]);
        let half = taut(24f32.to_radians())[0];
        assert!(half > 0.3 && half < 0.7, "{half}");
    }

    /// A picture is read from a JPEG, its fourth channel from the grey PNG beside it, and from a
    /// PNG where there is no JPEG, whichever ending it is asked for by.
    #[test]
    fn a_picture_is_read_as_jpeg_or_png() {
        // 16 x 8 of one colour (200, 120, 80).
        const JPEG: &[u8] = &[255, 216, 255, 224, 0, 16, 74, 70, 73, 70, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0, 255, 219, 0, 67, 0, 2, 1, 1, 1, 1, 1, 2, 1, 1, 1, 2, 2, 2, 2, 2, 4, 3, 2, 2, 2, 2, 5, 4, 4, 3, 4, 6, 5, 6, 6, 6, 5, 6, 6, 6, 7, 9, 8, 6, 7, 9, 7, 6, 6, 8, 11, 8, 9, 10, 10, 10, 10, 10, 6, 8, 11, 12, 11, 10, 12, 9, 10, 10, 10, 255, 219, 0, 67, 1, 2, 2, 2, 2, 2, 2, 5, 3, 3, 5, 10, 7, 6, 7, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 255, 192, 0, 17, 8, 0, 8, 0, 16, 3, 1, 17, 0, 2, 17, 1, 3, 17, 1, 255, 196, 0, 21, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 255, 196, 0, 20, 16, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 196, 0, 21, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 255, 196, 0, 20, 17, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 255, 218, 0, 12, 3, 1, 0, 2, 17, 3, 17, 0, 63, 0, 172, 79, 106, 176, 7, 255, 217];
        let dir = std::env::temp_dir().join(format!("hand-picture-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let write = |name: &str, kind: png::ColorType, px: &[u8]| {
            let mut enc = png::Encoder::new(std::fs::File::create(dir.join(name)).unwrap(), 16, 8);
            enc.set_color(kind);
            enc.set_depth(png::BitDepth::Eight);
            enc.write_header().unwrap().write_image_data(px).unwrap();
        };
        write("plain.png", png::ColorType::Rgb, &[10, 20, 30].repeat(128));
        let (px, w, h) = picture(&dir, "plain.png").unwrap();
        assert_eq!((w, h, &px[..4]), (16, 8, &[10, 20, 30, 255][..]));

        std::fs::write(dir.join("skin.jpg"), JPEG).unwrap();
        let (px, w, h) = picture(&dir, "skin.png").unwrap();
        assert_eq!((w, h, px.len()), (16, 8, 16 * 8 * 4));
        for (got, want) in px[..4].iter().zip([200, 120, 80, 255]) { assert!((*got as i32 - want).abs() <= 3, "{:?}", &px[..4]); }

        let alpha: Vec<u8> = (0..128).collect();
        write("skin_a.png", png::ColorType::Grayscale, &alpha);
        let (px, ..) = picture(&dir, "skin").unwrap();
        assert_eq!(px.chunks_exact(4).map(|p| p[3]).collect::<Vec<_>>(), alpha);

        assert!(picture(&dir, "none.png").is_err());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    /// A ridge in taut skin is let out; the same ridge in slack skin stays.
    #[test]
    fn taut_skin_is_drawn_smooth() {
        // A sheet of skin, flat but for one vertex in its middle raised 1 above it.
        let n = 21u32;
        let at = |x: u32, y: u32| (y * n + x) as usize;
        let mut vertices: Vec<Vertex> = (0..n * n).map(|i| Vertex::new([(i % n) as f32, (i / n) as f32, 0.0], [0.0, 0.0, 1.0], [0.0; 2], 0.0)).collect();
        let indices: Vec<u32> = (0..n - 1)
            .flat_map(|y| (0..n - 1).map(move |x| (x, y)))
            .flat_map(|(x, y)| { let i = y * n + x; [i, i + 1, i + n, i + n, i + 1, i + n + 1] })
            .collect();
        vertices[at(10, 10)].pos[2] = 1.0;
        let mut slack = vertices.clone();
        relax(&indices, &vec![0.0; vertices.len()], &mut slack);
        assert_eq!(slack[at(10, 10)].pos[2], 1.0);
        // Taut in the middle of the sheet, slack round its edge.
        let taut: Vec<f32> = (0..n * n).map(|i| if (4..17).contains(&(i % n)) && (4..17).contains(&(i / n)) { 1.0 } else { 0.0 }).collect();
        relax(&indices, &taut, &mut vertices);
        let mid = vertices[at(10, 10)];
        assert!(mid.pos[2] < 0.3, "{:?}", mid.pos);
        assert!((mid.pos[0] - 10.0).abs() < 0.05 && (mid.pos[1] - 10.0).abs() < 0.05, "{:?}", mid.pos);
        assert!(mid.normal[2] > 0.9, "{:?}", mid.normal);
        assert_eq!(vertices[at(2, 10)].pos, [2.0, 10.0, 0.0]);
    }

    #[test]
    fn rest_pose_leaves_the_mesh_where_it_was() {
        let m = two_joint_hand().posed(&grip(vec![]), 1.0, false);
        assert!((Vec3::from(m.vertices[0].pos) - Vec3::new(0.0, 2.0, 0.0)).length() < 1e-5);
    }

    #[test]
    fn a_turned_joint_carries_its_vertices() {
        // The child turns a quarter about z: the vertex one unit past it swings from +y to -x.
        let q = Quat::from_rotation_z(std::f32::consts::FRAC_PI_2);
        let m = two_joint_hand().posed(&grip(vec![("b".into(), q)]), 1.0, false);
        assert!((Vec3::from(m.vertices[0].pos) - Vec3::new(-1.0, 1.0, 0.0)).length() < 1e-5);
    }

    #[test]
    fn the_hand_is_sized_to_the_device() {
        // A device 0.15 m tall is 2 units here: a point 0.15 m up the hand lands 2 units up.
        let mut h = two_joint_hand();
        h.vertices[0].pos = Vec3::new(0.0, 0.15, 0.0);
        h.vertices[0].joints = [0; 4];
        let g = Grip { device_height: 0.15, ..grip(vec![]) };
        assert!((m_y(&h.posed(&g, 1.0, false)) - 2.0).abs() < 1e-5);
    }

    #[test]
    fn the_left_hand_is_the_right_mirrored() {
        let mut h = two_joint_hand();
        h.vertices[0].pos = Vec3::new(0.5, 2.0, 0.0);
        h.indices = vec![0, 1, 2];
        let m = h.posed(&grip(vec![]), 1.0, true);
        assert!((m.vertices[0].pos[0] + 0.5).abs() < 1e-5);
        assert_eq!(m.indices, vec![0, 2, 1]);
    }

    #[test]
    fn a_grip_reads_back() {
        let g = Grip::parse("height 0.15\ndevice 1 0 0 0.01  0 1 0 0.02  0 0 1 0.03  0 0 0 1\njoint wrist.R 0 0 0.7071068 0.7071068\n").unwrap();
        assert_eq!(g.device_height, 0.15);
        assert!((g.device_in_hand.transform_point3(Vec3::ZERO) - Vec3::new(0.01, 0.02, 0.03)).length() < 1e-6);
        assert_eq!(g.rotations[0].0, "wrist.R");
        assert!(Grip::parse("device 1 2 3").is_err());
    }

    fn thumb_grip() -> Grip {
        // The thumb reaches the right half: fitted at two points there, turned differently at each.
        let cell = |u: f32, v: f32, miss: f32, turn: f32| ThumbCell {
            at: [u, v],
            miss,
            touching: [Quat::from_rotation_z(turn); 3],
            lifted: [Quat::from_rotation_z(turn + 0.2); 3],
            slide: Vec2::ZERO,
        };
        let mut g = grip(vec![]);
        g.thumb = vec![cell(0.9, 0.5, 1.0, 0.4), cell(0.9, 0.7, 1.0, 0.8), cell(0.1, 0.5, 30.0, 1.5)];
        g
    }

    fn tap(t: f32, x: f32, y: f32) -> TouchTrack {
        TouchTrack { points: vec![crate::touch::TouchPoint { t, x, y }, crate::touch::TouchPoint { t: t + 0.1, x, y }] }
    }

    fn turn(reach: Reach) -> f32 {
        reach.0[0].to_axis_angle().1
    }

    /// A hold whose thumb reaches nothing, and a typing grip a little lower whose thumb does.
    fn typing_grip() -> Grip {
        let mut g = grip(vec![("b".into(), Quat::IDENTITY)]);
        let mut taps = thumb_grip();
        taps.device_in_hand = Mat4::from_translation(Vec3::new(0.0, 0.4, 0.0));
        taps.rotations = vec![("b".into(), Quat::from_rotation_z(1.0))];
        taps.thumb[0].slide = Vec2::new(0.01, 0.0);
        g.taps = Some(Box::new(taps));
        g
    }

    #[test]
    fn a_typing_grip_reads_back() {
        let q = "0 0 0 1 ";
        let text = format!("height 0.15\njoint a 0 0 0 1\ntaps\njoint a 0 0 1 0\nthumb 0.9 0.5 1 {}0.004 -0.002\nbetween\njoint a 1 0 0 0\n", q.repeat(6));
        let g = Grip::parse(&text).unwrap();
        let (taps, between) = (g.taps.as_ref().unwrap(), g.between.as_ref().unwrap());
        assert_eq!((g.rotations[0].1, taps.rotations[0].1, between.rotations[0].1), (Quat::IDENTITY, Quat::from_xyzw(0.0, 0.0, 1.0, 0.0), Quat::from_xyzw(1.0, 0.0, 0.0, 0.0)));
        assert_eq!((taps.device_height, taps.thumb[0].slide), (0.15, Vec2::new(0.004, -0.002)));
        assert!(g.thumb.is_empty() && std::ptr::eq(g.typing(), &**taps));
    }

    #[test]
    fn the_hand_shifts_to_type_and_shifts_back() {
        let (g, h) = (typing_grip(), two_joint_hand());
        let tracks = vec![tap(5.0, 0.9, 0.5), tap(6.5, 0.9, 0.7), tap(20.0, 0.1, 0.5)];
        let at = |t: f64| g.held(&h, &tracks, t, 0.0, 0.46, false);
        assert_eq!(at(2.0), Held::REST);                                       // holding
        let going = at(5.0 - APPROACH - SHIFT_EARLY - SHIFT / 2.0);
        assert!((going.shift - 0.5).abs() < 1e-3 && going.thumb.is_none(), "{going:?}");
        let there = at(5.0 - APPROACH - SHIFT_EARLY);
        assert_eq!((there.shift, there.thumb), (1.0, None));                   // shifted before the thumb sets off
        let down = at(5.05);
        assert!(down.shift == 1.0 && down.thumb.is_some() && (down.slide.x - 0.01).abs() < 1e-4, "{down:?}");
        assert_eq!(at(5.9).shift, 1.0);                                        // the next touch is soon: it stays
        assert_eq!(at(6.6 + SHIFT_STAY + SHIFT + 0.01), Held::REST);           // back in the hold
        assert_eq!(at(20.05), Held::REST);                                     // out of the thumb's reach: no shift for it
        // A touch too early to shift for finds the hand already typing.
        let early = vec![tap(1.0, 0.9, 0.5)];
        assert_eq!(g.held(&h, &early, 0.0, 0.0, 0.46, false).shift, 1.0);
        assert_eq!(g.held(&h, &early, 0.5, 0.5, 0.46, false).shift, 1.0);
    }

    #[test]
    fn a_shifting_hand_is_between_its_grips() {
        let (g, h) = (typing_grip(), two_joint_hand());
        let pose = |shift: f32| g.pose(&h, Held { shift, ..Held::REST });
        let (start, mid, end) = (pose(0.0), pose(0.5), pose(1.0));
        let joint = |p: &(Mat4, Vec<(String, Quat)>)| p.1.iter().find(|(n, _)| n == "b").unwrap().1.to_axis_angle().1;
        assert!(joint(&start).abs() < 1e-5 && (joint(&mid) - 0.5).abs() < 1e-4 && (joint(&end) - 1.0).abs() < 1e-5);
        assert!((start.0.w_axis.y, end.0.w_axis.y) == (0.0, -0.4) && (mid.0.w_axis.y + 0.2).abs() < 1e-5);
        // Typing, the hand slides along the device with its thumb.
        let slid = g.pose(&h, Held { shift: 1.0, slide: Vec2::new(0.01, 0.0), ..Held::REST });
        assert!((slid.0.w_axis.x - 0.01).abs() < 1e-6);
    }

    #[test]
    fn hands_come_in_and_leave_with_their_time_in_the_picture() {
        assert_eq!(away(&[], 3.0), 0.0);                                           // no times given: always there
        let spans = [[2.0, 8.0], [20.0, 30.0]];
        assert_eq!((away(&spans, 1.0), away(&spans, 2.0), away(&spans, 5.0), away(&spans, 8.0), away(&spans, 12.0)), (1.0, 1.0, 0.0, 1.0, 1.0));
        assert!((away(&spans, 2.0 + REACH_IN / 2.0) - 0.5).abs() < 1e-6 && (away(&spans, 8.0 - REACH_OUT / 4.0) - 0.75).abs() < 1e-6);
        assert_eq!(away(&spans, 25.0), 0.0);
    }

    #[test]
    fn a_hand_away_has_let_go_and_gone_off_along_its_arm() {
        let (mut g, h) = (grip(vec![("b".into(), Quat::from_rotation_z(1.0))]), two_joint_hand());
        let mut free = grip(vec![("b".into(), Quat::IDENTITY)]);
        free.device_in_hand = Mat4::from_translation(Vec3::new(0.0, 0.0, 0.02));
        g.free = Some(Box::new(free));
        let pose = |away: f32| g.pose(&h, Held { away, ..Held::REST });
        let joint = |p: &(Mat4, Vec<(String, Quat)>)| p.1.iter().find(|(n, _)| n == "b").unwrap().1.to_axis_angle().1;
        let (there, opening, open, gone) = (pose(0.0), pose(LET_GO - 0.12), pose(LET_GO), pose(1.0));
        assert!((joint(&there) - 1.0).abs() < 1e-5 && there.0.w_axis.truncate().length() < 1e-6);
        assert!((joint(&opening) - 0.5).abs() < 1e-4 && joint(&open).abs() < 1e-4);                  // it opens first
        assert!((open.0.w_axis.truncate() - Vec3::new(0.0, 0.0, -0.02)).length() < OFF * 0.2);      // near the device still
        let off = gone.0.w_axis.truncate() - Vec3::new(0.0, 0.0, -0.02);
        assert!((off.length() - OFF).abs() < 1e-4 && off.normalize().dot(h.arm()) > 0.999, "{off}");  // then off along its arm
    }

    #[test]
    fn touches_are_dealt_to_the_hands_in_the_picture() {
        let g = typing_grip();
        let tracks = vec![tap(1.0, 0.9, 0.5), tap(3.25, 0.9, 0.5), tap(6.0, 0.9, 0.5), tap(6.5, 0.1, 0.5), tap(10.0, 0.9, 0.5), tap(11.5, 0.9, 0.5)];
        let times = |list: &[TouchTrack]| list.iter().map(|t| t.begin()).collect::<Vec<_>>();
        let deal = |spans: &[[f64; 2]], thumb: bool| {
            let (a, b) = dealt(spans, &tracks, Some((&g, false)), thumb, 0.46);
            (times(&a), times(&b))
        };
        // Always there: the thumb takes what it reaches, the pointing hand the rest.
        assert_eq!(deal(&[], true), (vec![1.0, 3.25, 6.0, 10.0, 11.5], vec![6.5]));
        // Not let: all the pointing hand's.
        assert_eq!(deal(&[], false).0, Vec::<f64>::new());
        // In the picture from 2 to 12: the touches before it has come in and after it has begun
        // to leave are nobody's; the one too soon after it came in to shift its grip for, and the
        // one too late to shift back from, are the pointing hand's, though the thumb reaches them.
        assert_eq!(deal(&[[2.0, 12.0]], true), (vec![6.0], vec![3.25, 6.5, 10.0]));
    }

    #[test]
    fn a_held_device_gives_under_a_touch_and_comes_back() {
        let (tracks, half) = (vec![tap(2.0, 0.5, 0.2)], Vec2::new(0.46, 1.0));
        let top = |t: f64| nudge(&tracks, t, half).transform_point3(Vec3::new(0.0, 0.6, 0.0)).z;
        assert_eq!(nudge(&tracks, 1.9, half), Mat4::IDENTITY);
        let (deep, later) = (top(2.075), top(2.3));
        assert!(deep < -0.02 && deep > -0.06, "{deep}");              // the pressed spot goes back, a little
        assert!(later < 0.0 && later > deep * 0.4, "{later}");        // and is on its way out again
        assert_eq!(nudge(&tracks, 3.0, half), Mat4::IDENTITY);
        // Where it lies in the hand stays put but for the push straight back.
        let held = nudge(&tracks, 2.075, half).transform_point3(Vec3::new(0.0, -0.6, 0.0));
        assert!(held.x == 0.0 && (held.y + 0.6).abs() < 1e-6 && (held.z + 0.008).abs() < 1e-4, "{held}");
    }

    #[test]
    fn a_holding_hand_is_never_quite_still_and_never_jumps() {
        let half = Vec2::new(0.46, 1.0);
        let top = |spans: &[[f64; 2]], t: f64| sway(spans, t, half).transform_point3(Vec3::new(0.0, 1.0, 0.0)) - Vec3::Y;
        let throughout: Vec<Vec3> = (0..600).map(|i| top(&[], i as f64 / 30.0)).collect();
        let far = throughout.iter().map(|p| p.length()).fold(0.0, f32::max);
        assert!(far > 0.01 && far < 0.05, "{far}");
        // In the picture for a time: still before it has the device and after, no jump in between.
        let spans = [[2.0, 9.0]];
        assert_eq!(sway(&spans, 2.0, half), Mat4::IDENTITY);
        assert_eq!(sway(&spans, 9.0, half), Mat4::IDENTITY);
        for i in 0..660 {
            let t = i as f64 / 60.0;
            assert!((top(&spans, t + 1.0 / 60.0) - top(&spans, t)).length() < 0.002, "{t}");
            assert!((easing(&spans, &[tap(5.0, 0.5, 0.5)], t + 1.0 / 60.0) - easing(&spans, &[tap(5.0, 0.5, 0.5)], t)).abs() < 0.05, "{t}");
            // As short a time as it can have it for.
            let short = [[2.0, 4.02]];
            assert!((top(&short, t + 1.0 / 60.0) - top(&short, t)).length() < 0.003, "{t}");
        }
    }

    #[test]
    fn a_grip_is_firm_round_a_touch() {
        let tracks = [tap(5.0, 0.5, 0.5)];
        for i in 0..=20 {
            assert_eq!(easing(&[], &tracks, 5.0 - APPROACH + i as f64 / 20.0 * APPROACH), 0.0);
        }
        assert!((0..100).any(|i| easing(&[], &tracks, 10.0 + i as f64 / 10.0) > 0.5));
    }

    #[test]
    fn the_pointer_leaves_the_typing_thumb_its_touches() {
        let g = typing_grip();
        let tracks = vec![tap(5.0, 0.9, 0.5)];
        assert_eq!(pointer_playing(Some((&g, false)), &tracks, 5.05, 0.46), None);
    }

    #[test]
    fn the_thumb_presses_only_where_it_reaches() {
        let g = thumb_grip();
        assert!((turn(g.thumb_at([0.9, 0.5], 0.46).unwrap().0) - 0.4).abs() < 1e-3);
        // Between two fitted points: between their poses.
        let mid = turn(g.thumb_at([0.9, 0.57], 0.46).unwrap().0);
        assert!(mid > 0.45 && mid < 0.75, "{mid}");
        // The far side was fitted but missed by 30 mm, and nothing fitted is near the top.
        assert!(g.thumb_at([0.1, 0.5], 0.46).is_none());
        assert!(g.thumb_at([0.9, 0.1], 0.46).is_none());
    }

    #[test]
    fn the_thumb_goes_to_a_touch_presses_and_comes_home() {
        let (g, h) = (thumb_grip(), two_joint_hand());
        let tracks = vec![tap(2.0, 0.9, 0.5), tap(5.0, 0.1, 0.5)];
        let at = |t: f64| g.thumb_playing(&h, &tracks, t, 0.46, false).map(turn);
        assert_eq!(at(1.0), None);                                   // resting
        let over = at(2.0 - PRESS).unwrap();
        assert!((over - 0.6).abs() < 1e-3, "{over}");                // lifted over the point, about to press
        assert!((at(2.05).unwrap() - 0.4).abs() < 1e-3);             // down while the finger is
        let leaving = at(2.1 + LIFT).unwrap();
        assert!((leaving - 0.6).abs() < 1e-3, "{leaving}");          // lifted again
        assert_eq!(at(2.1 + LIFT + LINGER + HOME + 0.01), None);     // home
        assert_eq!(at(5.05), None);                                  // the touch out of reach is not its to make
    }

    #[test]
    fn the_left_thumb_reaches_the_other_side() {
        let (g, h) = (thumb_grip(), two_joint_hand());
        let tracks = vec![tap(2.0, 0.1, 0.5)];
        assert!(g.thumb_playing(&h, &tracks, 2.05, 0.46, true).is_some());
        assert!(g.thumb_playing(&h, &tracks, 2.05, 0.46, false).is_none());
    }

    #[test]
    fn the_pointer_takes_what_the_thumb_leaves() {
        let g = thumb_grip();
        let tracks = vec![tap(2.0, 0.9, 0.5), tap(5.0, 0.1, 0.5)];
        let at = |t: f64| pointer_playing(Some((&g, false)), &tracks, t, 0.46);
        assert_eq!(at(2.05), None);                                              // the thumb's
        let down = at(5.05).unwrap();
        assert_eq!((down.at, down.lift, down.away), ([0.1, 0.5], 0.0, 0.0));
        assert_eq!(at(3.0), None);                                               // not yet in the picture
        let coming = at(5.0 - 0.3).unwrap();
        assert!(coming.away > 0.0 && coming.away < 0.5 && coming.lift == 1.0, "{coming:?}");
        let hover = at(5.1 + P_LIFT + 0.05).unwrap();
        assert!(hover.away == 0.0 && hover.lift == 1.0, "{hover:?}");
        assert_eq!(at(5.1 + P_LIFT + P_LINGER + P_OUT + 0.01), None);            // gone again
        // With no hand holding, every touch is the pointer's.
        assert!(pointer_playing(None, &tracks, 2.05, 0.46).is_some());
    }

    #[test]
    fn the_pointer_hovers_between_touches_close_together() {
        let tracks = vec![tap(2.0, 0.2, 0.3), tap(3.0, 0.8, 0.7)];
        let mid = pointer_playing(None, &tracks, 2.55, 0.46).unwrap();
        assert!(mid.away == 0.0 && mid.lift > 1.0, "{mid:?}");                    // arcing across, still here
        assert!(mid.at[0] > 0.3 && mid.at[0] < 0.7);
        let down = pointer_playing(None, &tracks, 3.0 - 0.001, 0.46).unwrap();
        assert!(down.lift < 0.05 && (down.at[0] - 0.8).abs() < 1e-3, "{down:?}");
    }

    #[test]
    fn the_pointing_fingertip_lands_on_the_touch() {
        let pose = PointerPose { at: [0.25, 0.75], lift: 0.0, away: 0.0, press: 0.0 };
        let (screen, z) = (Vec2::new(0.45, 0.96), 0.06);
        let right = pointer_placement(pose, screen, z, 13.0, false).transform_point3(Vec3::ZERO);
        assert!((right - Vec3::new(-0.225, -0.48, 0.06)).length() < 1e-5, "{right}");
        // A left hand lands on the same point, coming from the other side.
        let m = pointer_placement(pose, screen, z, 13.0, true);
        assert!((m.transform_point3(Vec3::ZERO) - right).length() < 1e-5);
        let wrist_side = |m: Mat4| m.transform_point3(Vec3::new(-0.1, 0.0, 0.0)).x - right.x;
        assert!(wrist_side(m) < 0.0 && wrist_side(pointer_placement(pose, screen, z, 13.0, false)) > 0.0);
    }

    // Measure the scanned surface, not just the skeleton's target. A change to
    // the grip or pointer calibration can move the skin while the target stays put.
    #[test]
    fn bundled_grips_support_the_bottom_and_touch_with_the_index_pad() {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let hand = HandModel::load(&dir.join("hand_r.glb")).unwrap();
        let read = |file: &str| std::fs::read_to_string(dir.join(file)).unwrap();
        let (finger, _) = hand.pointing(&Pointer::parse(&read("pointer.txt")).unwrap());
        for (file, left) in [("grip.txt", false), ("grip_max.txt", true)] {
            let grip = Grip::parse(&read(file)).unwrap();
            let unit = 2.0 / grip.device_height;
            let mm = unit / 1000.0;
            let held = hand.posed(&grip, 1.0, left);
            let touches_bottom = held.vertices.iter().zip(&hand.vertices).any(|(v, skin)| {
                let [x, y, z] = v.pos;
                x.abs() < 12.0 * mm && (y + 1.0).abs() < 1.5 * mm && z.abs() < 4.0 * mm
                    && skin.joints.iter().zip(skin.weights).any(|(&i, w)| w > 0.5 && hand.joints[i as usize].name == "finger5-3.R")
            });
            assert!(touches_bottom, "{file} lacks support under the bottom edge");

            let down = PointerPose { at: [0.5, 0.5], lift: 0.0, away: 0.0, press: 0.0 };
            let place = pointer_placement(down, Vec2::new(0.45, 0.96), 0.0, unit, !left);
            let glass = 0.2 * mm;
            let pressed = moved_above(&finger, &place, !left, glass);
            let mut count = 0;
            for v in &pressed.vertices {
                let [x, y, z] = v.pos;
                assert!(z >= glass);
                if z == glass {
                    assert!(x.hypot(y) < 6.0 * mm, "contact outside the pad at {x}, {y}");
                    count += 1;
                }
            }
            assert!(count > 5, "no contact patch on {file}");
        }
    }

    /// How far the hand's skin is inside a phone, in mm, at its deepest (before it is pressed out
    /// to the surface), on its way in and as its thumb goes to touches and home.
    fn deepest(hand: &HandModel, grip: &Grip, held: Held, phone: Vec3) -> f32 {
        let mm = grip.device_height * 500.0;
        hand.posed_with(grip, held, 1.0, false).vertices.iter().map(|v| (phone * 0.5 - (Vec3::from(v.pos) * mm).abs()).min_element()).fold(0.0, f32::max)
    }

    #[test]
    fn a_moving_hand_goes_round_the_device_not_through_it() {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let hand = HandModel::load(&dir.join("hand_r.glb")).unwrap();
        for (file, phone) in [("grip.txt", Vec3::new(71.9, 150.0, 8.8)), ("grip_17.txt", Vec3::new(71.9, 150.0, 8.0)), ("grip_max.txt", Vec3::new(78.0, 163.4, 8.8)), ("grip_galaxy.txt", Vec3::new(78.1, 163.4, 7.9))] {
            let grip = Grip::parse(&std::fs::read_to_string(dir.join(file)).unwrap()).unwrap();
            let still = deepest(&hand, &grip, Held::REST, phone);
            let coming: Vec<f32> = (0..=20).map(|i| deepest(&hand, &grip, Held { away: i as f32 / 20.0 * 0.6, ..Held::REST }, phone)).collect();
            // (grips are fitted with flesh up to 3 mm in, which is pressed out to the surface)
            assert!(coming.iter().all(|&d| d < 3.1), "{file}: holding {still:.2}, coming in {coming:.2?}");
            // The thumb goes over the edge to the glass and back over it, not through (that is half
            // the phone's depth, 4.4 mm). Its pad is pressed a little way into the glass by the touch.
            let typing = deepest(&hand, &grip, Held { shift: 1.0, ..Held::REST }, phone);
            for (x, y) in [(0.8, 0.75), (0.5, 0.6), (0.6, 0.85), (0.75, 0.45)] {
                let tracks = [tap(5.0, x, y)];
                for i in 0..=24 {
                    let t = 5.0 - APPROACH + i as f64 / 24.0 * (APPROACH + 0.1 + LIFT + LINGER + HOME);
                    let d = deepest(&hand, &grip, grip.held(&hand, &tracks, t, 0.0, 0.46, false), phone);
                    assert!(d < typing + 0.8, "{file}: {d:.2} mm in at {t:.2}, for a touch at {x}, {y}");
                }
            }
        }
    }

    /// The thumb comes down where the touch is, all over what it reaches, and not only at the
    /// points it was fitted to. The spot it presses with is a point of its skin: the one that is
    /// on the glass at the best fitted point.
    #[test]
    fn the_thumb_lands_on_the_touch() {
        let hand = shipped_hand();
        for (file, half, thick) in [("grip", Vec2::new(33.3, 72.35), 8.75), ("grip_17", Vec2::new(33.3, 72.35), 7.95), ("grip_air", Vec2::new(33.3, 72.35), 5.64), ("grip_pixel", Vec2::new(32.4, 72.1), 8.6), ("grip_max", Vec2::new(36.4, 79.0), 8.75), ("grip_pixel_xl", Vec2::new(35.4, 78.8), 8.5), ("grip_galaxy", Vec2::new(36.6, 79.2), 7.9)] {
            let (grip, aspect) = (shipped(&format!("{file}.txt")), half.x / half.y);
            let mm = grip.device_height * 500.0;
            let skin = |(thumb, slide): Reach| hand.posed_with(&grip, Held { shift: 1.0, thumb: Some(thumb), slide, ..Held::REST }, 1.0, false).vertices;
            let target = |at: [f32; 2]| Vec2::new((at[0] - 0.5) * 2.0 * half.x, (0.5 - at[1]) * 2.0 * half.y);
            let typing = grip.typing();
            let best = typing.thumb.iter().min_by(|a, b| a.miss.total_cmp(&b.miss)).unwrap();
            let on = target(best.at).extend(thick * 0.5);
            let far = |v: &Vertex| (Vec3::from(v.pos) * mm).distance(on);
            let fitted = skin((best.touching, best.slide));
            let pad = (0..fitted.len()).min_by(|&a, &b| far(&fitted[a]).total_cmp(&far(&fitted[b]))).unwrap();
            let mut off: Vec<(f32, [f32; 2], f32)> = Vec::new();
            let mut deep = 0.0f32;
            for y in 0..20 { for x in 0..10 {
                let at = [(x as f32 + 0.5) / 10.0, (y as f32 + 0.5) / 20.0];
                if typing.thumb_at(at, aspect).is_none() { continue; }
                let (reach, plain) = (typing.aimed(&hand, NEAR, INWARD, at, aspect).unwrap().0, typing.thumb_at(at, aspect).unwrap().0);
                let miss = |r: Reach| (Vec3::from(skin(r)[pad].pos) * mm).truncate().distance(target(at));
                deep = deep.max(deepest(&hand, &grip, Held { shift: 1.0, thumb: Some(reach.0), slide: reach.1, ..Held::REST }, Vec3::new(half.x * 2.0 + 5.3, mm * 2.0, thick)));
                off.push((miss(reach), at, miss(plain)));
            } }
            let sorted = |f: fn(&(f32, [f32; 2], f32)) -> f32| { let mut v: Vec<f32> = off.iter().map(f).collect(); v.sort_by(f32::total_cmp); (v[v.len() / 2], v[v.len() * 9 / 10], v[v.len() - 1]) };
            println!("THUMB {file}: {} of 200; off by (middle, 90%, most) {:.1?} mm, was {:.1?}; into the phone {deep:.1}", off.len(), sorted(|o| o.0), sorted(|o| o.2));
            assert!(sorted(|o| o.0).2 < 1.3, "{file}: {:.1?}", sorted(|o| o.0));
            assert!(off.len() > 75, "{file} reaches {} of 200", off.len());
            assert!(deep < 3.1, "{file} goes {deep:.1} mm into the phone");
        }
    }

    /// A pressed fingertip is broader than one that only touches, comes round again, and never
    /// goes through the glass; a press lands and lifts with the touch, not at once.
    #[test]
    fn a_pressed_fingertip_spreads_and_comes_round_again() {
        let hand = shipped_hand();
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let (finger, _) = hand.pointing(&Pointer::parse(&std::fs::read_to_string(dir.join("pointer.txt")).unwrap()).unwrap());
        let (unit, screen) = (13.0, Vec2::new(0.45, 0.96));
        let (mm, glass) = (unit / 1000.0, 0.2 * unit / 1000.0);
        let tip = hand.tip(2);
        let at = |lift: f32, press: f32, left: bool| {
            let m = pointer_placement(PointerPose { at: [0.5, 0.5], lift, away: 0.0, press }, screen, 0.0, unit, left);
            let posed = pointing_vertices(&finger.vertices, tip, &m, glass, mm);
            assert!(posed.iter().all(|v| v.pos[2] >= glass - 1e-6), "through the glass");
            // How broad the end of the finger is near the glass (area of its outline's box, mm).
            let low: Vec<Vec3> = tip.iter().map(|&i| Vec3::from(posed[i as usize].pos) / mm).filter(|p| p.z < 4.0).collect();
            let (a, b) = low.iter().fold((Vec3::MAX, Vec3::MIN), |(a, b), p| (a.min(*p), b.max(*p)));
            let pale = tip.iter().map(|&i| posed[i as usize].pbr[1]).fold(0.0, f32::max);
            ((b - a).truncate(), pale)
        };
        for left in [false, true] {
            let ((touch, _), (press, pale)) = (at(0.0, 0.0, left), at(0.0, 1.0, left));
            let wider = press / touch;
            assert!(wider.min_element() > 1.02 && wider.max_element() < 1.35, "{touch} -> {press}");
            assert!(pale > 0.5 && at(1.0, 0.0, left).1 == 0.0, "{pale}");
        }
        let tr = tap(5.0, 0.5, 0.5);
        assert!(pressing(&tr, 5.0) == 0.0 && pressing(&tr, 5.09) > 0.9 && pressing(&tr, 5.4) == 0.0);
    }

    /// Each phone has a hold of its own, fitted to its width and thickness.
    #[test]
    fn every_phone_has_all_five_fingers_on_it() {
        use crate::mesh::{DeviceSize as D, PhoneDims};
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let hand = HandModel::load(&dir.join("hand_r.glb")).unwrap();
        for (size, file, aspect) in [(D::Pro, "grip", 0.46), (D::Iphone17, "grip_17", 0.46), (D::Air, "grip_air", 0.4605), (D::Android, "grip_pixel", 0.448), (D::ProMax, "grip_max", 0.4603), (D::PixelXl, "grip_pixel_xl", 0.449), (D::Galaxy, "grip_galaxy", 0.4615)] {
            let grip = Grip::parse(&std::fs::read_to_string(dir.join(format!("{file}.txt"))).unwrap()).unwrap();
            assert!(grip.taps.is_some() && grip.between.is_some() && grip.free.is_some(), "{file} only holds");
            let d = PhoneDims::for_device(aspect, 0.17, false, size);
            let (mm, half) = (2.0 * d.half_h / grip.device_height / 1000.0, Vec3::new(d.half_w, d.half_h, d.half_depth));
            let m = hand.posed_with(&grip, Held::REST, d.half_h, false);
            for f in 1..=5 {
                let on = |s: &SkinVertex| s.joints.iter().zip(s.weights).any(|(&i, w)| w > 0.5 && finger_joint(&hand.joints[i as usize].name).is_some_and(|(n, k)| n == f && k >= 2));
                let off = m.vertices.iter().zip(&hand.vertices).filter(|(_, s)| on(s)).map(|(v, _)| {
                    let q = (Vec3::from(v.pos) - Vec3::Y * d.centre_y).abs() - half;
                    (q.max(Vec3::ZERO).length() + q.max_element().min(0.0)) / mm
                }).fold(f32::MAX, f32::min);
                assert!((-2.0..=-0.4).contains(&off), "finger {f} is {off:.1} mm off {size:?}");
            }
        }
    }

    /// How far each finger's end (thumb first) is off `body`, in millimetres.
    fn tips_off(hand: &HandModel, m: &Mesh, body: Body, mm: f32) -> [f32; 5] {
        std::array::from_fn(|i| {
            let on = |s: &SkinVertex| s.joints.iter().zip(s.weights).any(|(&j, w)| w > 0.5 && finger_joint(&hand.joints[j as usize].name).is_some_and(|(n, k)| n as usize == i + 1 && k >= 2));
            m.vertices.iter().zip(&hand.vertices).filter(|(_, s)| on(s)).map(|(v, _)| {
                let q = (Vec3::from(v.pos) - Vec3::new(0.0, body.centre_y, body.centre_z)).abs() - body.half;
                (q.max(Vec3::ZERO).length() + q.max_element().min(0.0)) / mm
            }).fold(f32::MAX, f32::min)
        })
    }

    fn shipped(file: &str) -> Grip {
        Grip::parse(&std::fs::read_to_string(std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands").join(file)).unwrap()).unwrap()
    }

    fn shipped_hand() -> HandModel {
        HandModel::load(&std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands/hand_r.glb")).unwrap()
    }

    /// A phone on its side and an iPad are held by their side edge, each with a hold fitted to
    /// it, and the hand takes hold and lets go round it.
    #[test]
    fn every_side_hold_has_all_five_fingers_on_it() {
        let hand = shipped_hand();
        // (their sizes in millimetres: the measured phones' own models aren't loaded in a test)
        for (file, w, h, t) in [
            ("side", 150.0, 71.9, 8.75), ("side_17", 150.0, 71.9, 7.95), ("side_air", 150.0, 71.8, 5.4), ("side_pixel", 150.0, 70.3, 8.4),
            ("side_max", 163.4, 78.1, 8.75), ("side_pixel_xl", 163.4, 76.6, 8.5), ("side_galaxy", 163.4, 78.1, 7.9),
            ("tablet_13", 214.9, 281.6, 5.1), ("tablet_13_wide", 281.6, 214.9, 5.1), ("tablet_11", 177.5, 249.7, 5.3), ("tablet_11_wide", 249.7, 177.5, 5.3),
            ("duo_tall", 117.8, 164.6, 5.2),
        ] {
            let grip = shipped(&format!("{file}.txt"));
            assert!(grip.free.is_some(), "{file} can't let go");
            let (phone, mm) = (Vec3::new(w, h, t), 2.0 / h);
            assert!((grip.device_height * 1000.0 - h).abs() < 0.1, "{file} is fitted to another height");
            let body = Body { half: phone * 0.5 * mm, corner: 0.0, centre_y: 0.0, centre_z: 0.0 };
            let off = tips_off(&hand, &hand.posed_with(&grip, Held::REST, 1.0, false), body, mm);
            let deep: Vec<f32> = (0..=20).map(|i| deepest(&hand, &grip, Held { away: i as f32 / 20.0 * 0.6, ..Held::REST }, phone)).collect();
            assert!(off.iter().all(|o| (-2.6..=-0.2).contains(o)), "{file}: {off:.1?}");
            // (flesh up to 3 mm in is pressed out to the surface, as the upright holds')
            assert!(deep.iter().all(|&d| d < 3.1), "{file}: holding and letting go {deep:.1?}");
        }
    }

    /// A hand on the Duo's right half stays on it, and out of the other half, as that opens and
    /// shuts, its fingers going from its back to round the hinge and back. The left hand holds the
    /// left half the same way.
    #[test]
    fn a_hand_on_the_duo_keeps_clear_of_the_half_that_folds() {
        use crate::duo::{self, DuoPose, FoldMarker};
        let (hand, grip) = (shipped_hand(), shipped("duo.txt"));
        let shut = [FoldMarker { at: 1.0, pose: DuoPose::Closed, fold_deg: 0.0, duration: 1.2, turned: false }, FoldMarker { at: 4.0, pose: DuoPose::Open, fold_deg: 180.0, duration: 1.2, turned: false }];
        let (half, mm) = (duo::right_half_body(false), 2.0 / 117.8);
        let mut over = Vec::new();
        for i in 0..=60 {
            let t = i as f64 * 0.1;
            let state = duo::state_at(DuoPose::Open, 180.0, &shut, t);
            let shift = duo::fingers_round(state.fold_deg);
            let m = hand.posed_with(&grip, Held { shift, ..Held::REST }, half.half.y, false);
            let [right, left] = duo::halves(&state);
            let to_left = left.inverse() * right;
            let deep = m.vertices.iter().flat_map(|v| [Vec3::from(v.pos), to_left.transform_point3(Vec3::from(v.pos))]).map(|p| (half.half - p.abs()).min_element() / mm).fold(0.0, f32::max);
            // (flesh pressed into what it holds, as the other grips')
            assert!(deep < 3.1, "{deep:.2} mm in at {t:.1} s, {:.0} degrees open", state.fold_deg);
            if shift == 0.0 || shift == 1.0 {
                over.push(shift);
                let off = tips_off(&hand, &m, duo::right_half_body(shift == 1.0), mm);
                assert!(off.iter().all(|o| (-2.6..=-0.2).contains(o)), "at {t:.1} s: {off:.1?}");
            }
        }
        // It lets go of it, open or shut, going round it.
        for shift in [0.0, 1.0] {
            let body = duo::right_half_body(shift == 1.0);
            let deep: Vec<f32> = (0..=20).map(|i| {
                let away = i as f32 / 20.0 * 0.6;
                let m = hand.posed_with(&grip, Held { shift, away, ..Held::REST }, half.half.y, false);
                m.vertices.iter().map(|v| (body.half - (Vec3::from(v.pos) - Vec3::new(0.0, body.centre_y, body.centre_z)).abs()).min_element() / mm).fold(0.0, f32::max)
            }).collect();
            assert!(deep.iter().all(|&d| d < 3.1), "letting go of it {}: {deep:.1?}", if shift == 1.0 { "shut" } else { "open" });
        }
        over.dedup();
        assert_eq!(over, [0.0, 1.0, 0.0], "the fingers go round the hinge and back");
    }

    /// Two hands on an open Duo stay out of each other, however far it is open, and the second is
    /// there only while it is.
    #[test]
    fn two_hands_hold_an_open_duo() {
        use crate::duo::{self, DuoPose::*, FoldMarker};
        let (hand, grip, half, mm) = (shipped_hand(), shipped("duo.txt"), duo::right_half_body(false).half, 2.0 / 117.8);
        for fold in [100.0, 130.0, 150.0, 165.0, 180.0] {
            let [right, left] = duo::halves(&duo::state_at(Book, fold, &[], 0.0));
            let held = Held { shift: duo::fingers_round(fold), ..Held::REST };
            let skin = |on: Mat4, is_left: bool| hand.posed_with(&grip, held, half.y, is_left).vertices.iter().step_by(6).map(|v| on.transform_point3(Vec3::from(v.pos)) / mm).collect::<Vec<_>>();
            let (r, l) = (skin(right, false), skin(left, true));
            // How far each is over the plane between them: the hinge's, down the middle.
            let (across_r, across_l) = (r.iter().map(|p| -p.x).fold(f32::MIN, f32::max), l.iter().map(|p| p.x).fold(f32::MIN, f32::max));
            assert!(across_r < 0.5 && across_l < 0.5, "{fold} degrees: {across_r:.1} and {across_l:.1} mm over the middle");
        }
        let to = |at, pose, fold_deg| FoldMarker { at, pose, fold_deg, duration: 1.0, turned: false };
        assert_eq!(duo::held_open_spans(Closed, 0.0, &[to(2.0, Book, 150.0), to(5.0, Open, 180.0), to(9.0, Closed, 0.0), to(12.0, OpenPortrait, 180.0)]), [[3.0, 9.0]]);
        assert_eq!(duo::held_open_spans(Open, 180.0, &[]), [[f64::NEG_INFINITY, f64::INFINITY]]);
        assert!(duo::held_open_spans(Closed, 0.0, &[]).is_empty());
        // An opening another cuts short: the hand comes once the phone is open, not when the first
        // would have been. A shutting cut short still sends it away.
        let slow = |at, pose, fold_deg| FoldMarker { duration: 5.0, ..to(at, pose, fold_deg) };
        assert_eq!(duo::held_open_spans(Closed, 0.0, &[slow(2.0, Open, 180.0), to(3.0, Open, 180.0)]), [[4.0, f64::INFINITY]]);
        assert_eq!(duo::held_open_spans(Open, 180.0, &[slow(2.0, Closed, 0.0), to(3.0, Open, 180.0)]), [[f64::NEG_INFINITY, 2.0], [4.0, f64::INFINITY]]);
        assert_eq!(duo::held_open_spans(Open, 180.0, &[slow(2.0, Book, 150.0), to(3.0, Open, 180.0)]), [[f64::NEG_INFINITY, f64::INFINITY]]);
        assert_eq!(duo::held_spans(Tabletop, 100.0, &[slow(2.0, Open, 180.0), to(3.0, Open, 180.0)]), [[4.0, f64::INFINITY]]);
        // No third hand presses it meanwhile, however long the touch.
        let touch = |from: f32, to: f32| TouchTrack { points: [from, to].map(|t| crate::touch::TouchPoint { t, x: 0.5, y: 0.5 }).to_vec() };
        let two = [[3.0, 10.0]];
        assert!(clear_of(&two, &touch(1.0, 2.0)) && clear_of(&two, &touch(11.0, 12.0)) && clear_of(&[[f64::NEG_INFINITY; 2]], &touch(1.0, 12.0)));
        assert!(!clear_of(&two, &touch(1.0, 12.0)) && !clear_of(&two, &touch(1.0, 2.5)) && !clear_of(&two, &touch(5.0, 6.0)) && !clear_of(&[], &touch(1.0, 2.0)));
    }

    #[test]
    fn a_hand_lets_go_of_a_duo_that_is_put_down() {
        use crate::duo::{held_at, held_spans, DuoPose::*, FoldMarker, HeldBy};
        let to = |at, pose, fold_deg| FoldMarker { at, pose, fold_deg, duration: 1.0, turned: false };
        let markers = [to(2.0, Closed, 0.0), to(5.0, Tabletop, 100.0), to(8.0, Open, 180.0), to(12.0, OpenPortrait, 180.0)];
        assert_eq!(held_spans(Open, 180.0, &markers), [[f64::NEG_INFINITY, 5.0], [9.0, 12.0], [13.0, f64::INFINITY]]);
        assert_eq!([1.0, 6.0, 9.5, 14.0].map(|t| held_at(Open, 180.0, &markers, t)), [HeldBy::Half, HeldBy::Nothing, HeldBy::Half, HeldBy::Tall]);
        assert!(held_spans(Tent, 100.0, &[]).is_empty());
        assert_eq!(away(&[[f64::NEG_INFINITY, 5.0]], -3.0), 0.0);
        assert_eq!(away(&[[f64::NEG_INFINITY; 2]], 3.0), 1.0);
    }

    fn m_y(m: &Mesh) -> f32 {
        m.vertices[0].pos[1]
    }
}
