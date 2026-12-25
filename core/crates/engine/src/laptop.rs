//! Procedural laptop, for a recording of a computer's screen or a window on one, built to the
//! proportions of a 14-inch laptop: a thin lid with a narrow black bezel, a notch at the top of
//! the screen and a darker strip under it, opened to 92 degrees (as Apple shows it: the lid all but
//! upright over a level base); and a base with its keyboard in
//! a black well (a full layout, speaker grilles either side), a large trackpad and a thumb scoop
//! in its front edge.
//!
//! The lid is the device as far as the rest of the engine goes (the screen is in its face, at its
//! middle, as on a phone), so seen square on, the base lies out from the lid's foot toward the
//! camera, all but level, and the keyboard shows foreshortened below the screen. What rests on the base (the floor, its
//! shadow, a reflection) lies in the base's plane.

use crate::mesh::{outline, srgb_to_linear, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_CUTOUT, MAT_GLASS, MAT_PBR};
use glam::{Mat4, Vec2, Vec3};

mod ports;

// The bottom plane includes the feet so the case clears the desk.
const FOOT: f32 = 1.45;
const TOP_ROLL: f32 = 0.78;
const BOTTOM_ROLL: f32 = 3.0;

/// Millimetres to world units: the lid is 2 units tall, a 14-inch laptop's about 212 mm.
pub(crate) const MM: f32 = 2.0 / 212.0;

/// Added to the material of every vertex of the lid and its screen: the vertex shader turns
/// those about the hinge (`LaptopBase::lid_uniform`) and takes it off again.
pub const LID: f32 = 100.0;

/// How far open the lid is (0 shut, 1 open) `t` seconds into the device's motion, when it opens
/// as the laptop enters: shut for a beat, then swung up in about 0.9 s, fast at first and
/// settling, as a lid pushed open by a thumb.
pub fn lid_open_at(t: f64) -> f32 {
    let u = ((t - 0.1) / 0.9).clamp(0.0, 1.0);
    (1.0 - (1.0 - u).powi(3)) as f32
}

/// `lid_open_at` for a lid a hand opens (`lid_hand`): it waits for the hand to come, then goes at
/// a hand's pace, as a lid key does.
pub const HAND_WAIT: f64 = 0.7;
pub fn lid_open_by_hand(t: f64) -> f32 {
    let u = ((t - HAND_WAIT) / 1.4).clamp(0.0, 1.0) as f32;
    pushed(u, 92.0, 1.4)
}

/// A key's legend, which the keyboard's light shines through (a MAT_PBR part).
pub const KEY_LEGEND: f32 = MAT_PBR + 0.2;
/// The light under the keys leaks out round their feet: how much of it (0..1), as -1 to -2 in the
/// place of the metalness, which these black parts have none of. (At the keys' edges a value runs
/// on past its range. As a part of the material's number it became some other material there; from
/// 0 down, it became a little metal.)
pub fn key_leak(share: f32) -> f32 { -1.0 - share.clamp(0.0, 1.0) }
/// How much of it the floor between the keys takes. (Any more, and the gaps were one flat
/// grey, like paint.)
pub const KEY_LEAK_FLOOR: f32 = 0.35;

fn smooth(x: f32, lo: f32, hi: f32) -> f32 {
    let t = ((x - lo) / (hi - lo)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// How brightly the keys are lit (0..1) with the lid `open` (0 shut, 1 at rest): by the style's
/// own level, or by how dark the scene is, and coming on as the lid opens.
pub fn key_light(st: &crate::Style, bg_top: [f32; 3], bg_bottom: [f32; 3], open: f32) -> f32 {
    let level = if st.key_light_auto { scene_dark(st, bg_top, bg_bottom) } else { st.key_light.clamp(0.0, 1.0) };
    level * smooth(open, 0.3, 0.95)
}

/// How much of the studio's light is left on a laptop whose keys light by themselves: the lights go
/// down on an all but black backdrop, or its body stays a mid grey the keys can't glow against.
/// (On a deep colour the keys light, but the laptop keeps its own light: dimmed there too, a
/// silver one went dull. A desk has its own light.)
pub fn room_light(st: &crate::Style, bg_top: [f32; 3], bg_bottom: [f32; 3]) -> f32 {
    if !st.key_light_auto || st.env_background || st.stage != crate::stage::Stage::None { return 1.0; }
    // (By its brightest channel: a pure deep blue is dark to the eye, and no dark room.)
    let light = |c: [f32; 3]| Vec3::from(srgb_to_linear(c)).max_element();
    1.0 - ROOM_DIM * (1.0 - smooth(light(bg_top).max(light(bg_bottom)), 0.02, 0.10))
}

/// How far they go down in the darkest scene.
const ROOM_DIM: f32 = 0.72;

fn luminance(c: [f32; 3]) -> f32 { Vec3::from(srgb_to_linear(c)).dot(Vec3::new(0.2126, 0.7152, 0.0722)) }

/// How dark the room the laptop is in is, 0 a bright one and 1 a dark one: the desk's own light
/// where there is a desk, else the backdrop's.
fn scene_dark(st: &crate::Style, bg_top: [f32; 3], bg_bottom: [f32; 3]) -> f32 {
    use crate::stage::{Stage, StageMood};
    if st.stage != Stage::None {
        return match (st.stage_mood, st.stage) {
            (StageMood::Night, _) => 1.0,
            (StageMood::Daylight, _) => 0.0,
            (StageMood::GoldenHour, _) | (StageMood::Auto, Stage::Loft) => 0.4,
            (StageMood::Auto, Stage::Walnut | Stage::Obsidian | Stage::Midnight) => 1.0,
            (StageMood::Auto, _) => 0.0,
        };
    }
    1.0 - smooth((luminance(bg_top) + luminance(bg_bottom)) * 0.5, 0.05, 0.40)
}

/// A lid key's ease: how far of the way at `u` (0..1) of its time.
fn eased(u: f32) -> f32 {
    let s = u * u * (3.0 - 2.0 * u);
    1.0 - (1.0 - s).powf(1.6)
}

/// `eased` for a lid a hand opens by `deg` degrees in `takes` seconds: it holds back a little as
/// it comes off its magnets, and as the hand has let go of it before it is there, it swings a
/// little past and settles back. It is there on time all the same.
fn pushed(u: f32, deg: f32, takes: f64) -> f32 {
    let hump = |from: f32, to: f32| (std::f32::consts::PI * ((u - from) / (to - from)).clamp(0.0, 1.0)).sin().powi(2);
    // (a slow lid has no swing to it)
    let past = 2.6 * (1.5 / takes.max(0.1) as f32).min(1.0);
    eased(u - 0.035 * hump(0.02, 0.32)) + past / deg.max(1.0) * hump(0.70, 1.0)
}

/// The widest a lid opens, degrees from shut (a MacBook Pro's stops at about 135).
pub const LID_MAX_DEG: f32 = 135.0;

/// How far open the lid is (0 shut, 1 at rest, more leaning further back) at `t` seconds of the
/// video, with lid keys on the timeline. Each marker eases the lid from wherever it is to its own
/// angle (`fold_deg`, degrees from shut; its pose is a foldable's and unused), starting gently
/// and landing softly, as a hand does it. Before the first marker the lid is where `base_at`
/// (the opening as the laptop enters, or at rest) puts it.
pub fn lid_open_with(markers: &[crate::FoldMarker], rest_deg: f32, t: f64, base_at: impl Fn(f64) -> f32) -> f32 {
    keyed(markers, rest_deg, t, base_at, false)
}

/// `lid_open_with`, a hand opening the lid wherever it opens from shut (`pushed`).
pub fn lid_opened_by_hand(markers: &[crate::FoldMarker], rest_deg: f32, t: f64, base_at: impl Fn(f64) -> f32) -> f32 {
    keyed(markers, rest_deg, t, base_at, true)
}

fn keyed(markers: &[crate::FoldMarker], rest_deg: f32, t: f64, base_at: impl Fn(f64) -> f32, hand: bool) -> f32 {
    let mut sorted: Vec<&crate::FoldMarker> = markers.iter().collect();
    sorted.sort_by(|a, b| a.at.partial_cmp(&b.at).unwrap_or(std::cmp::Ordering::Equal));
    let Some(first) = sorted.first() else { return base_at(t) };
    if t < first.at {
        return base_at(t);
    }
    let mut open = base_at(first.at);
    for (i, m) in sorted.iter().enumerate() {
        if t < m.at {
            break;
        }
        // A marker cut short by the next one hands over from where it got to.
        let sample = sorted.get(i + 1).map_or(t, |next| t.min(next.at));
        let target = m.fold_deg.clamp(0.0, LID_MAX_DEG) / rest_deg.max(1.0);
        let u = (((sample - m.at) / m.duration.max(0.05)) as f32).clamp(0.0, 1.0);
        let pushes = hand && open * rest_deg <= crate::lid_hand::SHUT && target * rest_deg >= crate::lid_hand::OPENED;
        open += (target - open) * if pushes { pushed(u, (target - open) * rest_deg, m.duration) } else { eased(u) };
    }
    open
}

/// The base under a laptop's lid, in the lid's own space: from the hinge (the lid's foot, at its
/// back) out along `dir()` toward the camera and down, `depth` deep and `thickness` thick.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LaptopBase {
    pub depth: f32,
    pub thickness: f32,
    /// How far past upright the lid leans back from the base (radians): 2 degrees.
    pub lean: f32,
    /// The hinge line: where the base's top meets the lid's back at its foot (y, z).
    pub hinge: Vec2,
    /// The line the lid turns about (y, z), where a measured model gives it (Apple's has its
    /// own); else `lid_pivot`, and a slide as it shuts.
    pub pivot: Option<Vec2>,
}

impl LaptopBase {
    /// Along the base from its back edge to its front, in the lid's space.
    pub fn dir(&self) -> Vec3 {
        Vec3::new(0.0, -self.lean.sin(), self.lean.cos())
    }

    /// The base's top face's outward normal (the desk's up), in the lid's space.
    pub fn up(&self) -> Vec3 {
        Vec3::new(0.0, self.lean.cos(), self.lean.sin())
    }

    /// A point on the base's top (`below` 0) or underside (`below` 1), `along` from its back edge.
    pub fn point(&self, x: f32, along: f32, below: f32) -> Vec3 {
        Vec3::new(x, self.hinge.x, self.hinge.y) + self.dir() * along - self.up() * self.thickness * below
    }

    /// The line the lid turns about to shut (y, z in the lid's space): on the base's top, in the
    /// plane just in front of the lid's face, so shut it lies flat on the deck, its face down.
    /// (The hinge itself is behind the lid's back: turned about that, the lid sank into the base.)
    pub fn lid_pivot(&self, lid_half_depth: f32) -> Vec2 {
        let z = lid_half_depth + 0.6 * MM;
        Vec2::new(self.hinge.x - (z - self.hinge.y) * self.lean.tan(), z)
    }

    /// How far the lid turns from open to shut (radians): upright, plus its lean.
    pub fn shut_angle(&self) -> f32 {
        std::f32::consts::FRAC_PI_2 + self.lean
    }

    /// The lid's opening at rest, degrees from shut (92).
    pub fn rest_deg(&self) -> f32 {
        self.shut_angle().to_degrees()
    }

    /// The shader's `lid` and `lid_slide` for a lid `open` (0 shut, 1 at rest, past 1 leaning
    /// further back, to `LID_MAX_DEG`), `lid_half_h` the
    /// lid's half height over its middle: the cosine and sine of its turn toward the deck and the
    /// pivot (y, z); then how far it slides back toward the hinge as it shuts (y, z), so shut its
    /// top edge is flush with the base's front.
    pub fn lid_uniform(&self, lid_half_h: f32, lid_half_depth: f32, open: f32) -> ([f32; 4], [f32; 4]) {
        let open = open.clamp(0.0, LID_MAX_DEG / self.rest_deg());
        let a = (1.0 - open) * self.shut_angle();
        if let Some(p) = self.pivot {
            return ([a.cos(), a.sin(), p.x, p.y], [0.0, 0.0, open, 0.0]);
        }
        let shut = (1.0 - open).max(0.0);
        let p = self.lid_pivot(lid_half_depth);
        // Shut, the top edge is this far along the deck from its back.
        let reach = (p - self.hinge).dot(Vec2::new(-self.lean.sin(), self.lean.cos())) + lid_half_h - p.x;
        // (Either way: a lid shorter above the deck than the base is deep slides forward, and
        // its foot, which hangs behind the base when open, comes up over the deck's back.)
        let back = (reach - (self.depth - 0.5 * MM)) * shut;
        let slide = Vec2::new(self.lean.sin(), -self.lean.cos()) * back;
        ([a.cos(), a.sin(), p.x, p.y], [slide.x, slide.y, open, 0.0])
    }

    /// Where its underside's front edge is (y, z): the lowest point, and the nearest the camera.
    pub fn front_bottom(&self) -> Vec2 {
        let p = self.point(0.0, self.depth, 1.0);
        Vec2::new(p.y, p.z)
    }

    /// Reflects across the plane the base stands on (in the lid's space): a floor that's the desk.
    pub fn floor_mirror(&self) -> Mat4 {
        let n = self.up();
        let p0 = self.point(0.0, 0.0, 1.0);
        let reflect = Mat4::from_cols_array(&[
            1.0 - 2.0 * n.x * n.x, -2.0 * n.x * n.y, -2.0 * n.x * n.z, 0.0,
            -2.0 * n.y * n.x, 1.0 - 2.0 * n.y * n.y, -2.0 * n.y * n.z, 0.0,
            -2.0 * n.z * n.x, -2.0 * n.z * n.y, 1.0 - 2.0 * n.z * n.z, 0.0,
            0.0, 0.0, 0.0, 1.0,
        ]);
        Mat4::from_translation(p0) * reflect * Mat4::from_translation(-p0)
    }
}

/// The black strip under the screen, below the lid's ordinary bezel, and the notch's size.
const CHIN: f32 = 6.0 * MM;
/// The OLED model's: its screen reaches nearer the lid's foot.
const OLED_CHIN: f32 = 3.3 * MM;
/// The OLED model's camera: a pill in the screen, 1.8 mm under its top edge, the lens toward its
/// right end (measured off Matte's render of Apple's own model).
const PILL: Vec2 = Vec2::new(11.6 * MM, 6.1 * MM);
const PILL_GAP: f32 = 1.8 * MM;
const PILL_LENS_X: f32 = 2.6 * MM;
/// The OLED model's screen corners, all four rounded alike.
pub(crate) const OLED_SCREEN_CORNER: f32 = 6.8 * MM;

/// The black under the screen on this laptop, in its own millimetres.
/// How far the lid reaches down behind the base's back edge, below the deck: what's left of a
/// lid as long as the base is deep (a MacBook Pro shut is one block), so about 5 mm on the OLED
/// model and 2 on the one with the notch, whose screen sits higher over the deck.
fn lid_foot(d: &PhoneDims) -> f32 {
    let Some(base) = d.base else { return 0.0 };
    (base.depth - 0.8 * MM * d.hardware_scale - (d.half_h - base.hinge.x)).max(0.0)
}

fn chin(size: DeviceSize) -> f32 {
    if size.laptop_oled() { OLED_CHIN } else { CHIN }
}
// (A 14-inch MacBook Pro's notch is an eighth of its screen across and the menu bar deep.)
const NOTCH: Vec2 = Vec2::new(38.0 * MM, 7.0 * MM);

/// A laptop whose screen has `screen_aspect` (width / height): a 14-inch MacBook Pro, or
/// (`size` `Laptop16`) a 16-inch, whose lid is 239 mm tall to the 14-inch's 212; either with the
/// notch, or the OLED model (`LaptopOled`, `Laptop16Oled`): a camera pill in the screen, its
/// corners all round, its bezels a little slimmer.
pub fn dims(screen_aspect: f32, size: DeviceSize) -> PhoneDims {
    let half_h = 1.0;
    let sixteen = matches!(size, DeviceSize::Laptop16 | DeviceSize::Laptop16Oled);
    let oled = size.laptop_oled();
    // Its millimetres against the 14-inch's: the lid is 2 units tall on either.
    let k = if sixteen { 212.0 / 239.4 } else { 1.0 };
    let mm = MM * k;
    // About 4.4 mm of black round the screen, inside the lid's fine metal edge (the chin's
    // strip is added under it).
    // (3.9 mm on the OLED model. Measured off Matte's render of Apple's own models, as is the
    // edge: 0.8 mm of metal seen from the front. At 1.2 it was a white outline round the lid.)
    let screen_inset = if oled { 4.7 } else { 5.2 } * mm;
    let screen_half_h = half_h - screen_inset;
    let screen_half_w = screen_aspect.max(0.3) * screen_half_h;
    // The lid is about 4.5 mm thick.
    let half_depth = 2.3 * mm;
    PhoneDims {
        half_w: screen_half_w + screen_inset,
        half_h,
        corner_r: 9.0 * mm,
        half_depth,
        edge_r: 0.8 * mm,
        screen_inset,
        screen: Vec2::new(screen_half_w, screen_half_h),
        screen_z: half_depth + 0.0008,
        flat: false,
        hardware_scale: k,
        model: size,
        // About 221 mm deep and 9.5 mm thick before feet (16-inch 248 mm and 10.8 mm), opened to 92
        // degrees.
        base: Some(LaptopBase {
            depth: if sixteen { 248.1 } else { 221.0 } * mm,
            thickness: (if sixteen { 10.8 } else { 9.5 } + FOOT) * mm,
            lean: 2f32.to_radians(),
            // (The base's back edge is just in front of the lid's face: the lid's foot hangs
            // behind it, as a MacBook Pro's does, see `lid_foot`.)
            hinge: Vec2::new(-half_h - chin(size) * k, half_depth + 0.6 * mm),
            pivot: Option::None,
        }),
        centre_y: 0.0,
    }
}

/// Where a laptop's trackpad is on its deck.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Trackpad {
    /// Its middle, along the deck from the back edge (it is in the middle across), and half its
    /// width and depth.
    pub along: f32,
    pub half: Vec2,
}

/// The keys' pitch: a MacBook Pro's own 18.8 mm, smaller only where a narrow lid leaves no room.
fn pitch(d: &PhoneDims) -> f32 {
    (18.8 * MM * d.hardware_scale).min(d.half_w * 2.0 * 0.885 / 14.5)
}

/// How far the keys' first row is from the deck's back edge (mm).
const KEYS_BACK: f32 = 16.5;

pub fn trackpad(d: &PhoneDims) -> Trackpad {
    let depth = d.base.map_or(0.0, |b| b.depth);
    let mm = MM * d.hardware_scale;
    let sixteen = matches!(d.model, DeviceSize::Laptop16 | DeviceSize::Laptop16Oled);
    if d.base.is_some_and(|b| b.pivot.is_some()) {
        // Apple's own model (`laptop_model`): the pad's edges as `body` there tells it from the deck.
        let (back, front, half_w) = if sixteen { (140.5, 239.0, 77.0) } else { (133.5, 212.0, 62.5) };
        return Trackpad { along: (back + front) / 2.0 * mm, half: Vec2::new(half_w, (front - back) / 2.0) * mm };
    }
    let (w, deep) = if sixteen { (160.0, 99.0) } else { (131.0, 82.0) };
    let (w, deep) = ((w * mm).min(d.half_w * 2.0 * 0.45), (deep * mm).min(depth * 0.38));
    let along = (depth - 4.5 * mm - deep / 2.0).max((KEYS_BACK + 5.0) * mm + pitch(d) * 6.0 + deep / 2.0);
    Trackpad { along, half: Vec2::new(w, deep) / 2.0 }
}

/// The aluminium of the lid and the base, by finish.
fn metal(color: DeviceColor) -> ([f32; 3], [f32; 2]) {
    match DeviceSize::Laptop.fit(color) {
        // Bead-blasted aluminium: as much its own grey as a mirror of the room, so it stays silver
        // on a coloured backdrop.
        DeviceColor::SpaceBlack => ([0.10, 0.10, 0.11], [0.55, 0.42]),
        _ => ([0.50, 0.51, 0.53], [0.55, 0.36]),
    }
}

pub(crate) type Part = (f32, [f32; 3], [f32; 2]);

pub(crate) fn vertex(pos: Vec3, normal: Vec3, part: Part) -> Vertex {
    Vertex { pos: pos.into(), normal: normal.normalize_or_zero().into(), uv: [0.0, 0.0], material: part.0, color: part.1, pbr: part.2 }
}

/// A rounded slab placed by `xf`: its outline in x and y, its thickness along z; the front face
/// (+z) `front`, the back `back`, the sides `side`.
#[allow(clippy::too_many_arguments)]
pub(crate) fn slab(mesh: &mut Mesh, half: Vec2, corner_r: f32, half_depth: f32, edge_r: f32, xf: Mat4, front: Part, back: Part, side: Part) {
    let plain = Finish { edges: (edge_r, edge_r), side_shade: &|_| 0.0, front_shade: &|_| 0.0, back_shade: 0.0, hole: Option::None, chassis_mm: Option::None, dish: 0.0 };
    shell(mesh, half, corner_r, half_depth, xf, (front, back, side), &plain);
}

/// How a slab is finished: the radii of its back and front edges, and how much light each
/// surface loses (the shader's baked contact shadow): the sides by height (0 at the back face, 1
/// at the front), the front face by where on it (its local x and y), the back face throughout.
/// `hole` is an outline cut out of the front face (anticlockwise, inside the face), for a
/// [`pocket`] sunk into it; `dish` hollows the front face, its rim's slope (0 is flat).
struct Finish<'a> {
    edges: (f32, f32),
    side_shade: &'a dyn Fn(f32) -> f32,
    front_shade: &'a dyn Fn(Vec2) -> f32,
    back_shade: f32,
    hole: Option<&'a [Vec2]>,
    dish: f32,
    /// Only the base needs a front recess and separate side walls for connectors.
    chassis_mm: Option<f32>,
}

/// A slab (see [`slab`]) finished as `finish` says; `parts` are its front, back and sides.
fn shell(mesh: &mut Mesh, half: Vec2, corner_r: f32, half_depth: f32, xf: Mat4, parts: (Part, Part, Part), finish: &Finish) {
    let (front, back, side) = parts;
    let (eb, ef) = (finish.edges.0.min(half_depth * 0.95), finish.edges.1.min(half_depth * 0.95));
    let r = corner_r.min(half.x).min(half.y).max(eb.max(ef) + 1e-4);
    let mut ring = outline(half.x, half.y, r, if r > 0.02 { 10 } else { 4 });
    let left_side = ring.len() / 2 - 1;
    // The thumb recess is milled into the front wall. Sample both shoulders,
    // leaving the flat centre as a single span.
    let recess = finish.chassis_mm.filter(|mm| half.x - r > 32.0 * mm);
    if let Some(mm) = recess {
        let start = ring.len() * 3 / 4;
        let samples = (-8..=8).filter(|&i| i != 0).map(|i: i32| {
            let x = i.signum() as f32 * (26.0 + i.abs() as f32 * 0.75) * mm;
            (Vec2::new(x, -half.y), Vec2::NEG_Y)
        });
        ring.splice(start..start, samples);
    }
    let scoop = |p: Vec2, z: f32| {
        let Some(mm) = recess else { return Vec3::ZERO };
        if p.y > -half.y + 0.01 * mm { return Vec3::ZERO; }
        let u = ((32.0 - p.x.abs() / mm) / 5.25).clamp(0.0, 1.0);
        let v = ((z - half_depth + 3.8 * mm) / (3.0 * mm)).clamp(0.0, 1.0);
        let smooth = |t: f32| t * t * (3.0 - 2.0 * t);
        // Offset in the deck plane, then its derivatives along x and z.
        Vec3::new(2.65 * mm * smooth(u) * smooth(v),
            -p.x.signum() * 2.65 / 5.25 * 6.0 * u * (1.0 - u) * smooth(v),
            2.65 / 3.0 * 6.0 * v * (1.0 - v) * smooth(u))
    };
    let steps = |e: f32| if e > 0.004 { 4 } else { 1 };
    // Rows round the edge, back face to front: (inset, z, the normal's outward and z parts, part).
    let mut profile: Vec<(f32, f32, f32, f32, Part)> = Vec::new();
    let sb = steps(eb);
    for k in 0..=sb {
        let phi = -std::f32::consts::FRAC_PI_2 + k as f32 / sb as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((eb - eb * phi.cos(), -half_depth + eb + eb * phi.sin(), phi.cos(), phi.sin(), side));
    }
    if let Some(mm) = recess {
        for j in 0..7 {
            profile.push((0.0, half_depth - (3.8 - 0.5 * j as f32) * mm, 1.0, 0.0, side));
        }
    }
    let sf = steps(ef);
    for k in 0..=sf {
        let phi = k as f32 / sf as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((ef - ef * phi.cos(), half_depth - ef + ef * phi.sin(), phi.cos(), phi.sin(), side));
    }
    let base = mesh.vertices.len() as u32;
    let n = ring.len() as u32;
    for (inset, z, nxy, nz, part) in &profile {
        let shade = (finish.side_shade)((z + half_depth) / (2.0 * half_depth));
        for (p, nrm) in &ring {
            let cut = scoop(*p, *z);
            let pos = *p - *nrm * *inset + Vec2::Y * cut.x;
            let normal = Vec3::new((nrm.x + cut.y) * nxy, nrm.y * nxy, nz + cut.z * nxy);
            let mut v = vertex(xf.transform_point3(pos.extend(*z)), xf.transform_vector3(normal), *part);
            v.uv[0] = shade * (1.0 - 0.34 * cut.z);
            mesh.vertices.push(v);
        }
    }
    for j in 0..profile.len() as u32 - 1 {
        for i in 0..n {
            // Leave the straight run between the two edge rolls to ports::sides.
            if finish.chassis_mm.is_some() && j >= sb as u32 && j < (profile.len() - sf - 1) as u32
                && (i as usize == left_side || i + 1 == n) {
                continue;
            }
            let a = base + j * n + i;
            let b = base + j * n + (i + 1) % n;
            mesh.indices.extend_from_slice(&[a, b, b + n, a, b + n, a + n]);
        }
    }
    let back_shade = |_: Vec2| finish.back_shade;
    let faces: [(f32, f32, Vec3, Part, bool, &dyn Fn(Vec2) -> f32); 2] =
        [(half_depth, ef, Vec3::Z, front, false, finish.front_shade), (-half_depth, eb, -Vec3::Z, back, true, &back_shade)];
    for (z, inset, normal, part, flip, shade) in faces {
        let cap: Vec<Vec2> = ring.iter().map(|(p, nrm)| *p - *nrm * inset + Vec2::Y * scoop(*p, z).x).collect();
        let c = mesh.vertices.len() as u32;
        if let (Some(hole), false) = (finish.hole, flip) {
            // One outline: round the face, across a cut to the hole, round it the other way and
            // back along the cut.
            let mut points = cap.clone();
            points.push(cap[0]);
            points.push(hole[0]);
            points.extend(hole[1..].iter().rev());
            points.push(hole[0]);
            for p in &points {
                let mut v = vertex(xf.transform_point3(Vec3::new(p.x, p.y, z)), xf.transform_vector3(normal), part);
                v.uv[0] = shade(*p);
                mesh.vertices.push(v);
            }
            for [i, j, k] in crate::hardware::ears(&points) {
                mesh.indices.extend_from_slice(&[c + i as u32, c + j as u32, c + k as u32]);
            }
            continue;
        }
        for p in std::iter::once(Vec2::ZERO).chain(cap.iter().copied()) {
            let mut v = vertex(xf.transform_point3(Vec3::new(p.x, p.y, z)), xf.transform_vector3(normal), part);
            v.uv[0] = shade(p);
            mesh.vertices.push(v);
        }
        let m = cap.len() as u32;
        for i in 0..m {
            let (a, b) = (c + 1 + i, c + 1 + (i + 1) % m);
            if flip {
                mesh.indices.extend_from_slice(&[c, b, a]);
            } else {
                mesh.indices.extend_from_slice(&[c, a, b]);
            }
        }
        if finish.dish != 0.0 && !flip {
            // A continuous parabolic dish. Its slope is affine in position,
            // so no diagonal seams appear between triangles on wide keys.
            for (i, pos) in cap.iter().enumerate() {
                let lean = (-*pos / half * finish.dish).extend(1.0);
                mesh.vertices[c as usize + 1 + i].normal = xf.transform_vector3(lean).normalize_or_zero().into();
            }
        }
    }
}

/// A pocket sunk into a face: walls straight down from `ring` (an anticlockwise outline at
/// height `top`) to a floor `depth` below, all facing into it.
fn pocket(mesh: &mut Mesh, ring: &[Vec2], top: f32, depth: f32, xf: Mat4, part: Part, floor: Part) {
    let n = ring.len();
    let first = mesh.vertices.len() as u32;
    for (i, p) in ring.iter().enumerate() {
        let (before, after) = (ring[(i + n - 1) % n], ring[(i + 1) % n]);
        let inward = (after - before).perp().normalize_or_zero();
        for z in [top - depth, top] {
            mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, z)), xf.transform_vector3(inward.extend(0.0)), part));
        }
    }
    for i in 0..n as u32 {
        let (a, b) = (first + i * 2, first + (i + 1) % n as u32 * 2);
        mesh.indices.extend_from_slice(&[a, b + 1, b, a, a + 1, b + 1]);
    }
    let c = mesh.vertices.len() as u32;
    for p in std::iter::once(ring.iter().sum::<Vec2>() / n as f32).chain(ring.iter().copied()) {
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, top - depth)), xf.transform_vector3(Vec3::Z), floor));
    }
    for i in 0..n as u32 {
        mesh.indices.extend_from_slice(&[c, c + 1 + i, c + 1 + (i + 1) % n as u32]);
    }
}

/// What's printed on a key.
#[derive(Clone, Copy)]
enum Label {
    None,
    /// A letter, large in the middle.
    Big(char),
    /// A shifted character over its own (a digit, a punctuation mark).
    Pair(char, char),
    /// A word, small, at the bottom left (a left-hand modifier) or right.
    Left(&'static str),
    Right(&'static str),
    /// Touch ID: a ring.
    TouchId,
    /// A function key: its icon, and its name small under it.
    Fkey(char, &'static str),
    /// A modifier with its symbol: the word at the bottom left and the symbol top right (a
    /// left-hand key), or mirrored (a right-hand one).
    LeftMod(char, &'static str),
    RightMod(char, &'static str),
    /// Caps lock: its light top left, its words bottom left.
    Caps,
    /// fn: the globe bottom left, "fn" top right.
    Globe,
    /// The arrows' cluster (three keys wide).
    Arrows,
}

use Label::*;

/// The keyboard's rows, back to front: each key's width in key pitches (a row is 14.5, as a
/// MacBook's) and label.
const ROWS: [&[(f32, Label)]; 6] = [
    &[(1.5, Left("esc")), (1., Fkey('\u{E001}', "F1")), (1., Fkey('\u{E002}', "F2")), (1., Fkey('\u{E003}', "F3")),
      (1., Fkey('\u{E004}', "F4")), (1., Fkey('\u{E005}', "F5")), (1., Fkey('\u{E006}', "F6")),
      (1., Fkey('\u{E007}', "F7")), (1., Fkey('\u{E008}', "F8")), (1., Fkey('\u{E009}', "F9")),
      (1., Fkey('\u{E00A}', "F10")), (1., Fkey('\u{E00B}', "F11")), (1., Fkey('\u{E00C}', "F12")), (1., TouchId)],
    &[(1., Pair('~', '`')), (1., Pair('!', '1')), (1., Pair('@', '2')), (1., Pair('#', '3')), (1., Pair('$', '4')),
      (1., Pair('%', '5')), (1., Pair('^', '6')), (1., Pair('&', '7')), (1., Pair('*', '8')), (1., Pair('(', '9')),
      (1., Pair(')', '0')), (1., Pair('_', '-')), (1., Pair('+', '=')), (1.5, Right("delete"))],
    &[(1.5, Left("tab")), (1., Big('Q')), (1., Big('W')), (1., Big('E')), (1., Big('R')), (1., Big('T')), (1., Big('Y')),
      (1., Big('U')), (1., Big('I')), (1., Big('O')), (1., Big('P')), (1., Pair('{', '[')), (1., Pair('}', ']')),
      (1., Pair('|', '\\'))],
    &[(1.75, Caps), (1., Big('A')), (1., Big('S')), (1., Big('D')), (1., Big('F')), (1., Big('G')), (1., Big('H')),
      (1., Big('J')), (1., Big('K')), (1., Big('L')), (1., Pair(':', ';')), (1., Pair('"', '\'')), (1.75, Right("return"))],
    &[(2.25, Left("shift")), (1., Big('Z')), (1., Big('X')), (1., Big('C')), (1., Big('V')), (1., Big('B')), (1., Big('N')),
      (1., Big('M')), (1., Pair('<', ',')), (1., Pair('>', '.')), (1., Pair('?', '/')), (2.25, Right("shift"))],
    &[(1., Globe), (1., LeftMod('⌃', "control")), (1., LeftMod('⌥', "option")), (1.25, LeftMod('⌘', "command")), (5., None),
      (1.25, RightMod('⌘', "command")), (1., RightMod('⌥', "option")), (3., Arrows)],
];

/// Where a key is on the deck: its middle across, and along from the deck's back edge, and half its
/// width (the device's units). A key is known by what it types without shift ('a', '1', ';', ' '),
/// or by one of `key`'s names.
pub fn key_place(d: &PhoneDims, which: char) -> Option<(Vec2, f32)> {
    let pitch = pitch(d);
    let mut along = KEYS_BACK * MM * d.hardware_scale;
    for row in ROWS.iter() {
        let mut x = -pitch * 14.5 / 2.0;
        for &(w, label) in row.iter() {
            let span = w * pitch;
            let here = match label {
                Big(c) => c.to_ascii_lowercase() == which,
                Pair(_, lower) => lower == which,
                None => which == ' ',
                Left("tab") => which == key::TAB,
                Left("esc") => which == key::ESC,
                Right("delete") => which == key::DELETE,
                Right("return") => which == key::RETURN,
                Left("shift") => which == key::SHIFT_LEFT,
                Right("shift") => which == key::SHIFT_RIGHT,
                LeftMod(_, "command") => which == key::COMMAND_LEFT,
                RightMod(_, "command") => which == key::COMMAND_RIGHT,
                LeftMod(_, "control") => which == key::CONTROL,
                LeftMod(_, "option") => which == key::OPTION,
                Arrows => {
                    let at = [key::LEFT, key::UP, key::DOWN, key::RIGHT].iter().position(|k| *k == which);
                    if let Some(k) = at {
                        let (cx, cy) = [(0.5, 0.75), (1.5, 0.25), (1.5, 0.75), (2.5, 0.75)][k];
                        return Some((Vec2::new(x + cx * pitch, along + cy * pitch), pitch / 2.0));
                    }
                    false
                }
                _ => false,
            };
            if here {
                return Some((Vec2::new(x + span / 2.0, along + pitch / 2.0), span / 2.0));
            }
            x += span;
        }
        along += pitch;
    }
    Option::None
}

/// Half of a key from back to front (the up and down arrows share one key's room).
pub fn key_depth(d: &PhoneDims, which: char) -> f32 {
    pitch(d) * if [key::LEFT, key::UP, key::DOWN, key::RIGHT].contains(&which) { 0.25 } else { 0.5 }
}

/// The keys that type nothing of their own.
pub mod key {
    pub const RETURN: char = '\n';
    pub const TAB: char = '\t';
    pub const DELETE: char = '\u{8}';
    pub const ESC: char = '\u{1b}';
    pub const LEFT: char = '←';
    pub const RIGHT: char = '→';
    pub const UP: char = '↑';
    pub const DOWN: char = '↓';
    pub const SHIFT_LEFT: char = '⇧';
    pub const SHIFT_RIGHT: char = '\u{F001}';
    pub const COMMAND_LEFT: char = '⌘';
    pub const COMMAND_RIGHT: char = '\u{F002}';
    pub const CONTROL: char = '⌃';
    pub const OPTION: char = '⌥';
}

/// Whether `text` is drawn in strokes: an icon (private-use code points) always is, and anything
/// on a system without SF Pro.
fn stroked(text: &str) -> bool {
    text.chars().any(|c| ('\u{E000}'..='\u{F8FF}').contains(&c) || c == '○')
}

/// Draws `text` set in SF Pro (filled), or else in thin strokes, capitals `cap` tall, its
/// baseline's left end at `at` in the plane of `xf` (x across, y up the letters, facing +z);
/// returns its width.
pub(crate) fn text(mesh: &mut Mesh, text: &str, cap: f32, at: Vec2, xf: Mat4, part: Part) -> f32 {
    let up = xf.transform_vector3(Vec3::Z);
    if !stroked(text) {
        if let Some((corners, indices, width)) = crate::keyfont::filled(text) {
            let base = mesh.vertices.len() as u32;
            for c in &corners {
                let p = at + Vec2::new(c[0], c[1]) * cap;
                mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, 0.0)), up, part));
            }
            // Both windings: it reads from above whichever way the outline runs.
            for t in indices.chunks(3) {
                mesh.indices.extend_from_slice(&[base + t[0], base + t[1], base + t[2], base + t[0], base + t[2], base + t[1]]);
            }
            return width * cap;
        }
    }
    let unit = cap / 6.0;
    // (The keys' icons are fine line drawings; the stroke font standing in for letters is as
    // heavy as the printed ones.)
    let w = unit * if stroked(text) { 0.34 } else { 0.62 };
    let (lines, width) = crate::keyfont::line(text);
    for line in lines {
        for seg in line.windows(2) {
            let a = at + Vec2::new(seg[0].0, seg[0].1) * unit;
            let b = at + Vec2::new(seg[1].0, seg[1].1) * unit;
            let d = (b - a).normalize_or(Vec2::X) * (w / 2.0);
            let n = Vec2::new(-d.y, d.x);
            let base = mesh.vertices.len() as u32;
            for p in [a - d - n, b + d - n, b + d + n, a - d + n] {
                mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, 0.0)), up, part));
            }
            // Both windings: it reads from above whichever way the stroke runs.
            mesh.indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 3, base, base + 2, base + 1, base, base + 3, base + 2]);
        }
    }
    width * unit
}

/// How wide `text` is set with capitals `cap` tall.
pub(crate) fn text_width(text: &str, cap: f32) -> f32 {
    match (!stroked(text)).then(|| crate::keyfont::filled(text)).flatten() {
        Some((_, _, width)) => width * cap,
        Option::None => crate::keyfont::line(text).1 * cap / 6.0,
    }
}

/// A filled triangle (an arrow key's) in the plane of `xf`.
fn triangle(mesh: &mut Mesh, corners: [Vec2; 3], xf: Mat4, part: Part) {
    let up = xf.transform_vector3(Vec3::Z);
    let base = mesh.vertices.len() as u32;
    for p in corners {
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, 0.0)), up, part));
    }
    mesh.indices.extend_from_slice(&[base, base + 1, base + 2, base, base + 2, base + 1]);
}

/// A thin ring (Touch ID's), `radius` out from `centre` in the plane of `xf`.
fn ring(mesh: &mut Mesh, centre: Vec2, radius: f32, width: f32, xf: Mat4, part: Part) {
    let up = xf.transform_vector3(Vec3::Z);
    let n = 48;
    let base = mesh.vertices.len() as u32;
    for i in 0..n {
        let a = i as f32 / n as f32 * std::f32::consts::TAU;
        let d = Vec2::new(a.cos(), a.sin());
        for r in [radius - width / 2.0, radius + width / 2.0] {
            let p = centre + d * r;
            mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, 0.0)), up, part));
        }
    }
    for i in 0..n {
        let (a, b) = (base + 2 * i, base + 2 * ((i + 1) % n));
        mesh.indices.extend_from_slice(&[a, b, b + 1, a, b + 1, a + 1, a, b + 1, b, a, a + 1, b + 1]);
    }
}

/// The bottom cover sits above the floor on four rubber feet. The panel joint,
/// countersunk fasteners and engraving all face down in the base's own frame.
fn underside(mesh: &mut Mesh, base: LaptopBase, half_w: f32, mm: f32, alu: Part, logo: bool) {
    let rubber: Part = (MAT_PBR, [0.009, 0.009, 0.011], [0.06, 0.63]);
    let seam: Part = (MAT_PBR, [0.004, 0.004, 0.005], [0.76, 0.54]);
    let steel: Part = (MAT_PBR, alu.1.map(|c| 0.42 * c + 0.03), [0.85, 0.3]);
    let down = -base.up();
    let at = |x: f32, z: f32, height: f32| Mat4::from_cols(
        Vec3::X.extend(0.0), base.dir().extend(0.0), down.extend(0.0),
        (base.point(x, z, 1.0) + down * height * mm).extend(1.0),
    );
    let middle = at(0.0, base.depth / 2.0, 0.025);
    let half = Vec2::new(half_w, base.depth * 0.5) - 4.0 * mm;
    let joint = outline(half.x, half.y, 5.0 * mm, 12);
    let first = mesh.vertices.len() as u32;
    for (i, (p, n)) in joint.iter().enumerate() {
        for offset in [-0.11, 0.11] {
            let q = *p + *n * (mm * offset);
            mesh.vertices.push(vertex(middle.transform_point3(q.extend(0.0)), down, seam));
        }
        let a = first + i as u32 * 2;
        let b = first + ((i + 1) % joint.len()) as u32 * 2;
        mesh.indices.extend_from_slice(&[a, a + 1, b + 1, a, b + 1, b]);
    }
    for side in [-1.0, 1.0] {
        let x = side * (half_w - 26.0 * mm);
        for z in [24.0 * mm, base.depth - 24.0 * mm] {
            let r = 9.4 * mm;
            ring(mesh, Vec2::ZERO, r, 0.95 * mm, at(x, z, 0.035), steel);
            ring(mesh, Vec2::ZERO, r, 0.42 * mm, at(x, z, 0.05), seam);
            slab(mesh, Vec2::splat(r), r, FOOT * mm / 2.0, 0.68 * mm, at(x, z, FOOT / 2.0), rubber, rubber, rubber);
        }
        for (x, z) in [(half_w - 10.6 * mm, 10.6 * mm), (half_w - 10.6 * mm, base.depth - 10.6 * mm),
                       (half_w * 0.39, 8.8 * mm), (half_w * 0.39, base.depth - 8.8 * mm)] {
            let x = side * x;
            ring(mesh, Vec2::ZERO, 1.55 * mm, 0.46 * mm, at(x, z, 0.04), seam);
            slab(mesh, Vec2::splat(1.49 * mm), 1.49 * mm, 0.07 * mm, 0.06 * mm, at(x, z, 0.045), steel, steel, steel);
            let star = at(x, z, 0.15);
            let point = |i: usize| {
                let angle = i as f32 * std::f32::consts::TAU / 40.0;
                Vec2::from_angle(angle) * (0.60 + 0.14 * (5.0 * angle).cos()) * mm
            };
            for i in 0..40 {
                triangle(mesh, [Vec2::ZERO, point(i), point(i + 1)], star, seam);
            }
        }
    }
    if logo {
        let cap = 4.5 * mm;
        let width = text_width("MacBook Pro", cap);
        let etched = (MAT_PBR, alu.1.map(|c| c * 0.10), [0.54, 0.52]);
        text(mesh, "MacBook Pro", cap, Vec2::new(-width, -cap) * 0.5, at(0.0, base.depth / 2.0, 0.055), etched);
    }
}

/// The lid with its bezel, chin, camera notch and hinge, and the base with its keyboard,
/// speaker grilles, trackpad and thumb scoop.
pub fn body(d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
    body_with(d, color, logo, Option::None, false)
}

pub fn body_with(d: &PhoneDims, color: DeviceColor, logo: bool, custom_color: Option<[f32; 3]>, hide_notch: bool) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    // Millimetres on this laptop: the 16-inch's lid is taller, so its hardware (the same size
    // as the 14-inch's) is smaller against it.
    let mm = MM * d.hardware_scale;
    let (chin, notch_size) = (self::chin(d.model) * d.hardware_scale, NOTCH * d.hardware_scale);
    let sixteen = matches!(d.model, DeviceSize::Laptop16 | DeviceSize::Laptop16Oled);
    let (alu, alu_pbr, dark) = match custom_color {
        Some(srgb) => {
            let lin = srgb_to_linear(srgb).map(|v| v.clamp(0.025, 0.78));
            let luma = lin[0] * 0.2126 + lin[1] * 0.7152 + lin[2] * 0.0722;
            let is_dark = luma < 0.16;
            (lin, [0.55, if is_dark { 0.42 } else { 0.36 }], is_dark)
        }
        Option::None => {
            let (a, p) = metal(color);
            (a, p, DeviceSize::Laptop.fit(color) == DeviceColor::SpaceBlack)
        }
    };
    let aluminium: Part = (MAT_PBR, alu, alu_pbr);
    // (Its colour's red asks the shader for the deep black a phone's border has: the plain one
    // was lighter than a dark backdrop, a grey frame round the picture.)
    let glass: Part = (MAT_GLASS, [1.0, 0.0, 0.0], [0.0; 2]);
    let black: Part = (MAT_PBR, [0.012, 0.012, 0.014], [0.0, 0.32]);

    // The lid, reaching below the screen's bezel by the chin, its front black glass; and on down
    // behind the base's back edge.
    let lid_bottom = -d.half_h - chin - lid_foot(d);
    let lid_half = Vec2::new(d.half_w, (d.half_h - lid_bottom) / 2.0);
    let lid_mid = (d.half_h + lid_bottom) / 2.0;
    // The lid's back: the same aluminium, but rougher on silver. (At the base's 0.36 it mirrored
    // the softbox as a hard diagonal band across the lid; a real one, and Matte's, is one soft
    // gradient. Space black, rougher already, was soft.)
    // (And lighter: it faces away from the key light, and in the deck's own tone it was a mid
    // grey, Space Grey more than Silver, 45 levels under Matte's on the same backdrop.)
    let k = 1.7;
    let lid_back: Part = if dark { (MAT_PBR, alu, alu_pbr) } else { (MAT_PBR, [(alu[0] * k).min(0.95), (alu[1] * k).min(0.95), (alu[2] * k).min(0.95)], [alu_pbr[0], 0.55]) };
    slab(&mut mesh, lid_half, d.corner_r, d.half_depth, d.edge_r, Mat4::from_translation(Vec3::new(0.0, lid_mid, 0.0)), glass, lid_back, aluminium);
    if !hide_notch {
        let notch_z = d.screen_z + 0.0006;
        let lens_at = if d.model.laptop_oled() {
            // The OLED model's camera: a black pill in the screen under its top edge, over the
            // picture, the lens toward its right end.
            let pill = PILL * d.hardware_scale;
            let y = d.screen.y - PILL_GAP * d.hardware_scale - pill.y / 2.0;
            slab(&mut mesh, pill / 2.0, pill.y / 2.0, 0.0004, 0.0001, Mat4::from_translation(Vec3::new(0.0, y, notch_z)), glass, black, black);
            Vec2::new(PILL_LENS_X * d.hardware_scale, y)
        } else {
            // The notch: a black tab hanging into the top of the screen, over the picture.
            // (It runs up into the bezel by more than its corners' radius, so only its lower corners
            // are round: stopping at the screen's edge, the upper two showed the picture round them
            // and it read as a pill laid on the screen.)
            let notch_y = d.screen.y - notch_size.y / 2.0;
            let over = 3.0 * mm;
            slab(&mut mesh, Vec2::new(notch_size.x / 2.0, (notch_size.y + over) / 2.0), 2.0 * mm, 0.0004, 0.0001,
                 Mat4::from_translation(Vec3::new(0.0, notch_y + over / 2.0, notch_z)), glass, black, black);
            Vec2::new(0.0, notch_y + 0.6 * mm)
        };
        // The camera: a small lens, a faint blue, with a black pupil.
        for (r, c) in [(1.3 * mm, [0.0035, 0.005, 0.014]), (0.55 * mm, [0.0008, 0.001, 0.002])] {
            let lens: Part = (MAT_CUTOUT, c, [0.0, 0.09]);
            let z = notch_z + 0.0005 + if r < mm { 0.0001 } else { 0.0 };
            slab(&mut mesh, Vec2::splat(r), r, 0.00005, 0.00001, Mat4::from_translation(lens_at.extend(z)), lens, lens, lens);
        }
    }

    // The maker's mark, mirror-polished into the middle of the lid's back (a fifth of its height).
    if logo {
        // (Near black, as polished metal is against blasted, on either colour: it mirrors the
        // studio's dark, so it reads as a crisp black mark from every side, as a real one does
        // and Matte's. Mid-grey, it was the lid's own tone whenever both faced the light, and on
        // space black it all but vanished turned a little away.)
        let tone = 0.02;
        let mark: Part = (MAT_PBR, [tone, tone, tone * 1.03], [1.0, 0.1]);
        let z = -d.half_depth - 0.0003;
        for outline in crate::logo::OUTLINES {
            // (The outline is as seen from behind: x runs the other way there.)
            let points: Vec<Vec2> = outline.iter().map(|p| Vec2::from(*p) * 0.42 * d.hardware_scale).collect();
            let first = mesh.vertices.len() as u32;
            for p in &points {
                mesh.vertices.push(vertex(Vec3::new(-p.x, lid_mid + p.y, z), Vec3::NEG_Z, mark));
            }
            for [a, b, c] in crate::hardware::ears(&points) {
                let (a, b, c) = (first + a as u32, first + b as u32, first + c as u32);
                mesh.indices.extend_from_slice(&[a, b, c, a, c, b]);
            }
        }
    }

    let Some(base) = d.base else { return mesh };
    // Everything so far is the lid's, and turns with it.
    for v in &mut mesh.vertices {
        v.material += LID;
    }
    // The base: a slab lying in its own plane, its top along `dir` from the hinge. Its local x is
    // across, y from front (-) to back (+), z its up.
    // Reserve the bottom of the envelope for the rubber pads.
    let base = LaptopBase { thickness: base.thickness - FOOT * mm, ..base };
    let up = base.up();
    let along = base.dir();
    let frame = |at: Vec3| Mat4::from_cols(Vec3::X.extend(0.0), (-along).extend(0.0), up.extend(0.0), at.extend(1.0));
    let on_top = |x: f32, from_back: f32, lift: f32| base.point(x, from_back, 0.0) + up * lift;
    let half_t = base.thickness / 2.0;
    // A tight edge round its top and a rounder one under it, as a MacBook Pro's, all blasted
    // aluminium (it has no polished chamfers, and one this fine would be under a pixel and
    // sparkle). Its sides darken toward the floor, which they face more than the studio, and its
    // underside is darker still; the deck dims toward the hinge, where the lid hides half the
    // studio from it.
    let depth = base.depth;
    // The keyboard well: a MacBook Pro's own, its keys at their true 18.8 mm pitch (smaller only
    // where a narrow lid leaves no room), six rows all one height, a strip of aluminium between
    // it and the hinge. It's sunk into the deck, the keys standing on its floor with their tops
    // just under the aluminium. (A black plate on the deck with the keys on that, the caps stood
    // 2 mm over the aluminium and looked hung above it.)
    let pitch = pitch(d);
    let width = pitch * 14.5;
    let rows_depth = pitch * 6.0;
    let kb_back = KEYS_BACK * mm;
    let well: Part = (MAT_PBR, [0.004, 0.004, 0.005], [0.0, 0.85]);
    // (Its floor is the keys' own black, lit a little less: between keys it shows as dark grey
    // with each key's wall a fine black line against it. Black as the walls, every gap was one
    // wide black moat and the keys were tiles afloat in it.)
    let floor: Part = (MAT_PBR, [0.0068, 0.0068, 0.0078], [0.0, 0.5]);
    let well_depth = 1.4 * mm;
    let deck = frame(base.point(0.0, depth / 2.0, 0.5));
    let well_ring: Vec<Vec2> = outline(width / 2.0 + 1.5 * mm, rows_depth / 2.0 + 1.5 * mm, 4.5 * mm, 4).iter()
        .map(|(p, _)| *p + Vec2::new(0.0, depth / 2.0 - kb_back - rows_depth / 2.0)).collect();
    let finish = Finish {
        edges: (BOTTOM_ROLL * mm, TOP_ROLL * mm),
        // In shade all the way down, near black where it rolls under toward the floor, and lit
        // only along the rolled edge at the top: one fine bright line round the deck over a dark
        // side. (Bright from the top down, the side was a tall pale gradient that made the whole
        // base look soft.)
        side_shade: &|t| (0.36 + 0.46 * (1.0 - t)) * (1.0 - ((t - 0.92) / 0.08).clamp(0.0, 1.0)),
        front_shade: &|p| 0.32 * (p.y / depth + 0.5).clamp(0.0, 1.0),
        back_shade: 0.52,
        hole: Some(&well_ring),
        dish: 0.0,
        chassis_mm: Some(mm),
    };
    let chassis = mesh.vertices.len();
    shell(&mut mesh, Vec2::new(d.half_w, depth / 2.0), 9.0 * mm, half_t, deck,
          (aluminium, aluminium, aluminium), &finish);
    for v in &mut mesh.vertices[chassis..] { v.uv[1] = 1.18; }
    ports::sides(&mut mesh, base, d.half_w, mm, aluminium, finish.side_shade);
    underside(&mut mesh, base, d.half_w, mm, aluminium, logo);

    // The hinge's cover: a black strip let into the base's back face, behind the lid's foot.
    // Open, the lid hides all but a dark line under its bottom edge; shut, it's the black bar
    // along the back of a MacBook Pro.
    let hinge: Part = (MAT_PBR, [0.005, 0.005, 0.006], [0.0, 0.7]);
    let hinge_from = mesh.vertices.len();
    let behind = Mat4::from_cols((-Vec3::X).extend(0.0), up.extend(0.0), (-along).extend(0.0), (base.point(0.0, 0.0, 0.31) - along * 0.0003).extend(1.0));
    slab(&mut mesh, Vec2::new(d.half_w * 0.84, base.thickness * 0.27), 1.0 * mm, 0.0003, 0.00005, behind, hinge, hinge, hinge);
    for v in &mut mesh.vertices[hinge_from..] { v.uv[0] = 0.82; }
    // Segmented exhaust below the hinge, with metal ribs between the slots.
    for side in [-1.0, 1.0] {
        let width = (d.half_w - 25.0 * mm) * 0.5;
        let vent = frame(on_top(side * (width + 4.0 * mm), 5.5 * mm, 0.0));
        slab(&mut mesh, Vec2::new(width, 1.15 * mm), 1.1 * mm, 0.04 * mm, 0.02 * mm, vent, hinge, hinge, hinge);
        for i in -7..=7 {
            let rib = vent * Mat4::from_translation(Vec3::X * (i as f32 * width / 8.0));
            slab(&mut mesh, Vec2::new(0.32 * mm, 1.16 * mm), 0.16 * mm, 0.075 * mm, 0.03 * mm, rib, aluminium, aluminium, aluminium);
        }
    }

    // The well's walls and floor.
    let keyboard_from = mesh.vertices.len();
    pocket(&mut mesh, &well_ring, half_t, well_depth, deck, well, floor);
    // The same filtered perforations as on the measured laptop. A single
    // sheet per side avoids thousands of little raised discs and their aliasing.
    let free = d.half_w - width / 2.0 - 1.5 * mm;
    let spacing = 0.78 * mm;
    let cols = ((free - 5.5 * mm) / spacing).floor().clamp(1.0, if sixteen { 43.0 } else { 18.0 });
    let rows = ((rows_depth - 5.5 * mm) / spacing).floor().max(1.0);
    for sign in [-1.0f32, 1.0] {
        let side = sign * (width / 2.0 + 4.0 * mm + cols * spacing * 0.5);
        let first = mesh.vertices.len() as u32;
        for (x, y) in [(0.0, 0.0), (cols, 0.0), (cols, rows), (0.0, rows)] {
            let z = kb_back + rows_depth * 0.5 + (y - rows * 0.5) * spacing;
            let mut v = vertex(on_top(side + (x - cols * 0.5) * spacing, z, 0.035 * mm), up, aluminium);
            v.uv = [-2.0 - x, y];
            v.material = MAT_PBR + 0.1; // deck occlusion on the procedural grille
            mesh.vertices.push(v);
        }
        mesh.indices.extend_from_slice(&[first, first + 2, first + 1, first, first + 3, first + 2]);
    }
    // The keys: black satin blocks standing on the well's floor, each with its legend.
    // (Satin, so they're deeper seen from above than from the front, as Matte's and a real
    // MacBook's are: more matte, they were the same charcoal from everywhere.)
    let key: Part = (MAT_PBR, [0.007, 0.007, 0.008], [0.0, 0.46]);
    // A cap's top is very slightly hollowed, so each carries its own soft gradient; its rim is
    // tight, and its walls are in the well's shadow from the rim down, black: seen from the
    // front they're the dark face under each cap, from above a fine line round it. (Walls
    // lighter than the tops were a pale rim that made each cap float; walls fading from the
    // top's tone made the caps soft pillows with no clean edge.)
    let cap = Finish {
        edges: (0.00002, 0.15 * mm),
        side_shade: &|t| if t > 0.97 { 0.62 } else { 0.97 },
        front_shade: &|_| 0.62,
        back_shade: 0.98,
        hole: Option::None,
        dish: 0.05,
        chassis_mm: Option::None,
    };
    // (Printed legends are near white.)
    let ink: Part = (KEY_LEGEND, [0.97, 0.97, 0.98], [0.0, 0.65]);
    // (Caps lock's own light, which is off.)
    let unlit: Part = (MAT_PBR, ink.1, ink.2);
    // The bars on F and J, and Touch ID's sensor: a glossier black disc set in its key.
    let bar: Part = (MAT_PBR, [0.1, 0.1, 0.105], [0.0, 0.5]);
    let sensor: Part = (MAT_PBR, [0.009, 0.009, 0.011], [0.42, 0.21]);
    let rim: Part = (MAT_PBR, [0.03, 0.03, 0.032], [0.0, 0.4]);
    // (A tenth of the pitch between caps, as a MacBook's: at 15% the keyboard was more gap than
    // it should be and the caps looked small.)
    let gap = pitch * 0.104;
    // From the floor to 0.2 mm under the deck: caps 1.2 mm tall.
    let key_half = (well_depth - 0.2 * mm) / 2.0;
    let key_lift = -well_depth + key_half;
    // (A twentieth of a millimetre over the cap: at a fifth of that, seen from above, the depth
    // buffer couldn't tell a legend from its key and the middle keys' letters broke up.)
    let legend_lift = key_lift + key_half + 0.0005;
    let mut from_back = kb_back;
    for row in ROWS.iter() {
        let row_d = pitch;
        let mut x = -width / 2.0;
        for &(w, label) in row.iter() {
            let span = w * pitch;
            let key_at = |cx: f32, cz: f32, kw: f32, kh: f32, label: Label, mesh: &mut Mesh| {
                shell(mesh, Vec2::new((kw - gap) / 2.0, (kh - gap) / 2.0), 1.5 * mm, key_half, frame(on_top(cx, cz, key_lift)), (key, key, key), &cap);
                let top = frame(on_top(cx, cz, legend_lift));
                let (half_w, half_h) = ((kw - gap) / 2.0, (kh - gap) / 2.0);
                // As a MacBook's are printed: words small along the bottom, a tenth of the pitch
                // in from the key's side; letters large in the middle; a number large under its
                // small symbol.
                let inset = pitch * 0.105;
                let foot = -half_h + pitch * 0.145;
                let small = pitch * 0.15;
                let fit = |word: &str| small.min(small * (2.0 * half_w - 2.0 * inset) / text_width(word, small).max(1e-4));
                match label {
                    None | Arrows => {}
                    Big(c) => {
                        let cap = pitch * 0.235;
                        let s = c.to_string();
                        text(mesh, &s, cap, Vec2::new(-text_width(&s, cap) / 2.0, -cap / 2.0), top, ink);
                        if c == 'F' || c == 'J' {
                            slab(mesh, Vec2::new(pitch * 0.075, 0.18 * mm), 0.18 * mm, 0.00003, 0.00001,
                                 top * Mat4::from_translation(Vec3::new(0.0, -pitch * 0.3, 0.0)), bar, bar, bar);
                        }
                    }
                    Pair(upper, lower) => {
                        let (uc, lc) = if lower.is_ascii_digit() { (pitch * 0.15, pitch * 0.215) } else { (pitch * 0.17, pitch * 0.17) };
                        let (u, l) = (upper.to_string(), lower.to_string());
                        text(mesh, &u, uc, Vec2::new(-text_width(&u, uc) / 2.0, pitch * 0.175 - uc / 2.0), top, ink);
                        text(mesh, &l, lc, Vec2::new(-text_width(&l, lc) / 2.0, -pitch * 0.16 - lc / 2.0), top, ink);
                    }
                    Left(word) | Right(word) => {
                        let cap = fit(word);
                        let x = if let Left(_) = label { -half_w + inset } else { half_w - inset * 1.2 - text_width(word, cap) };
                        text(mesh, word, cap, Vec2::new(x, foot), top, ink);
                    }
                    TouchId => {
                        // The sensor: a fine ring round a disc a touch glossier than the cap.
                        // (A black disc filling the key read as a hole in it.)
                        let r = half_h.min(half_w) * 0.6;
                        ring(mesh, Vec2::ZERO, r / 2.0, r, top, sensor);
                        ring(mesh, Vec2::ZERO, r, 0.22 * mm, top * Mat4::from_translation(Vec3::new(0.0, 0.0, 0.00002)), rim);
                    }
                    Fkey(icon, name) => {
                        // The icon above the key's middle, its name small at the bottom.
                        let (ic, nc) = (pitch * 0.28, pitch * 0.1);
                        let i = icon.to_string();
                        text(mesh, &i, ic, Vec2::new(-text_width(&i, ic) / 2.0, -ic * 0.5 + pitch * 0.12), top, ink);
                        text(mesh, name, nc, Vec2::new(-text_width(name, nc) / 2.0, foot), top, ink);
                    }
                    LeftMod(sym, word) | RightMod(sym, word) => {
                        // The word bottom left on either hand; the symbol in the top corner
                        // toward the space bar's far side (right on the left hand's keys).
                        let cap = fit(word);
                        let s = sym.to_string();
                        let sc = pitch * 0.19;
                        let sx = if matches!(label, LeftMod(..)) { half_w - inset * 1.2 - text_width(&s, sc) } else { -half_w + inset * 1.2 };
                        text(mesh, word, cap, Vec2::new(-half_w + inset, foot), top, ink);
                        text(mesh, &s, sc, Vec2::new(sx, half_h - pitch * 0.115 - sc), top, ink);
                    }
                    Caps => {
                        text(mesh, "caps lock", small, Vec2::new(-half_w + inset, foot), top, ink);
                        let dot = "\u{E00E}";
                        text(mesh, dot, pitch * 0.4, Vec2::new(-half_w + pitch * 0.107, half_h - pitch * 0.543), top, unlit);
                    }
                    Globe => {
                        let g = "\u{E00D}";
                        let gc = pitch * 0.31;
                        text(mesh, g, gc, Vec2::new(-half_w + pitch * 0.148, -half_h + pitch * 0.096), top, ink);
                        let fc = pitch * 0.16;
                        text(mesh, "fn", fc, Vec2::new(half_w - inset * 1.2 - text_width("fn", fc), half_h - pitch * 0.115 - fc), top, ink);
                    }
                }
            };
            if let Arrows = label {
                // Left and right half height at the bottom, up and down stacked between.
                let (u, h) = (pitch, row_d / 2.0);
                let front = from_back + row_d * 0.75;
                // Each a small filled triangle pointing its way (`dir` in the key's plane, y up the
                // legends).
                let t = pitch * 0.052;
                for (cx, cz, dir) in [(x + u * 0.5, front, Vec2::NEG_X), (x + u * 1.5, from_back + row_d * 0.25, Vec2::Y),
                                      (x + u * 1.5, front, Vec2::NEG_Y), (x + u * 2.5, front, Vec2::X)] {
                    key_at(cx, cz, u, h, None, &mut mesh);
                    let side = Vec2::new(-dir.y, dir.x);
                    triangle(&mut mesh, [dir * t, -dir * t * 0.7 + side * t, -dir * t * 0.7 - side * t],
                             frame(on_top(cx, cz, legend_lift)), ink);
                }
            } else {
                key_at(x + span / 2.0, from_back + row_d / 2.0, span, row_d, label, &mut mesh);
            }
            x += span;
        }
        from_back += row_d;
    }
    // Sunk into the deck under the lid, the keyboard sees less of the studio than the open
    // aluminium: the well and the gaps between keys darkest, the keys a little less (their own
    // finish, above), the legends least (the shader's baked contact shadow).
    for v in &mut mesh.vertices[keyboard_from..] {
        // The keyboard's light, brightest at the keys' feet and gone by their tops.
        if v.color == floor.1 {
            v.pbr[0] = key_leak(KEY_LEAK_FLOOR);
        } else if v.color == key.1 {
            let down = -(Vec3::from(v.pos) - base.point(0.0, 0.0, 0.0)).dot(up) / well_depth;
            v.pbr[0] = key_leak((down - 0.2) / 0.8);
        }
        if v.color == well.1 { v.uv[0] = 0.96 } else if v.color == floor.1 { v.uv[0] = 0.72 } else if v.color == sensor.1 { v.uv[0] = 0.54 } else if v.color == key.1 { v.uv[1] = 1.20 }
    }
    // The trackpad: wide and deep, a shade darker and smoother than the deck, near the front.
    // A satin finish over the glass sensor.
    let pad: Part = (MAT_PBR, [alu[0] * 0.76, alu[1] * 0.78, alu[2] * 0.81], [0.32, 0.32]);
    // (131 by 82 mm on a 14-inch MacBook Pro, 160 by 99 on the 16-inch; 3.5 mm under the well.)
    let on = trackpad(d);
    let (pad_w, pad_d, pad_at) = (on.half.x * 2.0, on.half.y * 2.0, on.along);
    slab(&mut mesh, Vec2::new(pad_w / 2.0, pad_d / 2.0), 4.0 * mm, 0.0006, 0.00005, frame(on_top(0.0, pad_at, 0.0006)), pad, pad, pad);
    // The hairline gap round its edge: a crisp dark line, in shadow. (Mid-grey, with the pad's
    // edge rolled and catching the light beside it, the pad had no outline and read as a patch.)
    let seam: Part = (MAT_PBR, [0.02, 0.02, 0.022], [0.0, 0.7]);
    let seam_from = mesh.vertices.len();
    slab(&mut mesh, Vec2::new(pad_w / 2.0 + 0.3 * mm, pad_d / 2.0 + 0.3 * mm), 4.3 * mm, 0.0004, 0.00005,
         frame(on_top(0.0, pad_at, 0.0004)), seam, seam, seam);
    for v in &mut mesh.vertices[seam_from..] { v.uv[0] = 0.8; }
    let port: Part = (MAT_PBR, [0.004, 0.004, 0.005], [0.0, 0.7]);
    let lip: Part = (MAT_PBR, alu.map(|v| v * 0.5), alu_pbr);
    let ports_from = mesh.vertices.len();
    // The air intakes: two long slots each side, cut into the round of the base's lower edge,
    // from its middle toward the front.
    let turn = 45f32.to_radians();
    let round = BOTTOM_ROLL * mm;
    for sx in [-1.0f32, 1.0] {
        let out = Vec3::X * sx;
        let (normal, rise) = (out * turn.cos() - up * turn.sin(), out * turn.sin() + up * turn.cos());
        for middle in [0.53, 0.775] {
            let on_round = base.point(sx * (d.half_w - round * (1.0 - turn.cos())), base.depth * middle, 0.0)
                - up * (base.thickness - round + round * turn.sin());
            for (grow, part, lift) in [(0.35 * mm, lip, 0.0003), (0.0, port, 0.0006)] {
                let xf = Mat4::from_cols((-along * sx).extend(0.0), rise.extend(0.0), normal.extend(0.0), (on_round + normal * lift).extend(1.0));
                slab(&mut mesh, Vec2::new(base.depth * 0.113 + grow, 0.45 * mm + grow), 0.45 * mm + grow, 0.0003, 0.00005, xf, part, part, part);
            }
        }
    }
    // An opening is in its own shadow: black, the connector in it barely lit. (Lit as the wall
    // is, its black mirrored the studio and came out a pale grey.)
    for v in &mut mesh.vertices[ports_from..] {
        v.uv[0] = if v.color == port.1 { 0.97 } else if v.color == lip.1 { 0.0 } else { 0.55 };
    }
    mesh
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_keys_light_in_the_dark_and_with_the_lid_open() {
        let mut st = crate::Style::default();
        let (black, white) = ([0.02; 3], [1.0; 3]);
        assert!(st.key_light_auto);
        assert!(key_light(&st, black, black, 1.0) > 0.95);
        assert_eq!(key_light(&st, white, white, 1.0), 0.0);
        assert_eq!(key_light(&st, black, black, 0.0), 0.0, "a shut lid's keys are out");
        // On a desk it's the desk's light that counts, not the backdrop behind it.
        st.stage = crate::stage::Stage::Oak;
        assert_eq!(key_light(&st, black, black, 1.0), 0.0);
        st.stage_mood = crate::stage::StageMood::Night;
        assert_eq!(key_light(&st, white, white, 1.0), 1.0);
        // Set by hand, it's what was asked for in any light.
        (st.key_light_auto, st.key_light) = (false, 0.6);
        assert!((key_light(&st, white, white, 1.0) - 0.6).abs() < 1e-6);
        st.key_light = 0.0;
        assert_eq!(key_light(&st, black, black, 1.0), 0.0);
        // The room goes down with it, by itself and in a dark scene only.
        let mut st = crate::Style::default();
        assert!(room_light(&st, black, black) < 0.4);
        assert_eq!(room_light(&st, white, white), 1.0);
        assert_eq!(room_light(&st, [0.36, 0.42, 0.98], [0.09, 0.07, 0.25]), 1.0, "the default indigo isn't a dark room");
        assert_eq!(room_light(&st, [0.0, 0.0, 0.8], [0.0, 0.0, 0.24]), 1.0, "nor is a deep blue");
        st.stage = crate::stage::Stage::Obsidian;
        assert_eq!(room_light(&st, black, black), 1.0, "a desk has its own light");
        (st.stage, st.key_light_auto) = (crate::stage::Stage::None, false);
        assert_eq!(room_light(&st, black, black), 1.0, "a project from before is as it was");
        // The light is the keyboard's alone.
        let d = dims(1.54, DeviceSize::Laptop);
        let mesh = body(&d, DeviceColor::Silver, true);
        let (base, mm) = (d.base.unwrap(), MM * d.hardware_scale);
        let lit: Vec<_> = mesh.vertices.iter().filter(|v| v.material == KEY_LEGEND || v.pbr[0] < -1.0).collect();
        assert!(lit.iter().any(|v| v.material == KEY_LEGEND) && lit.iter().any(|v| v.material != KEY_LEGEND));
        for v in lit {
            let along = (Vec3::from(v.pos) - base.point(0.0, 0.0, 0.0)).dot(base.dir()) / mm;
            assert!((KEYS_BACK - 2.0..KEYS_BACK + 6.0 * 18.8 + 2.0).contains(&along), "lit {along} mm from the deck's back");
        }
    }

    #[test]
    fn the_screen_takes_the_recording_and_the_base_lies_before_it() {
        let d = dims(1.6, DeviceSize::Laptop);
        assert!((d.screen.x / d.screen.y - 1.6).abs() < 1e-5);
        assert_eq!(d.model, DeviceSize::Laptop);
        let base = d.base.expect("a laptop has a base");
        let front = base.front_bottom();
        assert!(front.y > 1.5, "the base comes toward the camera");
        assert!(front.x < -d.half_h - base.thickness, "under the lid's foot");
        // All but level: the lid stands 92 degrees open, as Apple shows a MacBook Pro.
        assert!((base.rest_deg() - 92.0).abs() < 1e-3);
        assert!(front.x > -d.half_h - 0.3, "{}", front.x);
        // The base's back edge is in front of the lid's face, the lid's foot hanging behind it:
        // as long as the base is deep, so shut the two are one block.
        assert!(base.hinge.y > d.screen_z);
        let foot = lid_foot(&d);
        assert!(foot > 1.5 * MM && foot < 8.0 * MM, "{foot}");
        assert!(((d.half_h - base.hinge.x) + foot - base.depth).abs() < 1.0 * MM);
        let mesh = body(&d, DeviceColor::Silver, true);
        assert!(!mesh.indices.is_empty());
        // Nothing reaches lower than the base's front edge, or nearer the camera.
        let lowest = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::INFINITY, f32::min);
        let nearest = mesh.vertices.iter().map(|v| v.pos[2]).fold(f32::NEG_INFINITY, f32::max);
        assert!(lowest >= front.x - 0.02, "{lowest} vs {}", front.x);
        assert!(nearest <= front.y + base.thickness, "{nearest}");
        // The deck's top is cut round the keyboard well: its aluminium at deck height is the
        // deck less the well (the trackpad and the rest lie on it), and the well's floor is below.
        let (top, up) = (base.point(0.0, 0.0, 0.0), base.up());
        let height = |v: &Vertex| (Vec3::from(v.pos) - top).dot(up);
        let silver = metal(DeviceColor::Silver).0;
        let deck: f32 = mesh.indices.chunks(3).map(|t| [0, 1, 2].map(|i| mesh.vertices[t[i] as usize]))
            .filter(|t| t.iter().all(|v| v.color == silver && height(v).abs() < 1e-5))
            .map(|[a, b, c]| (Vec3::from(b.pos) - Vec3::from(a.pos)).cross(Vec3::from(c.pos) - Vec3::from(a.pos)).length() / 2.0)
            .sum();
        let whole = d.half_w * 2.0 * base.depth;
        assert!(deck > whole * 0.52 && deck < whole * 0.57, "the deck's top is {} of the whole", deck / whole);
        assert!(mesh.vertices.iter().any(|v| height(v) < -1.2 * MM && height(v) > -1.6 * MM), "the well has a floor");
        // Every row of keys is 14.5 units across.
        for row in ROWS { assert!((row.iter().map(|k| k.0).sum::<f32>() - 14.5).abs() < 1e-4); }
        // The mirror leaves the base's underside where it is.
        let p = base.point(0.3, 1.0, 1.0);
        assert!((base.floor_mirror().transform_point3(p) - p).length() < 1e-4);
    }

    #[test]
    fn ports_are_recessed_and_the_feet_touch_the_floor() {
        for model in [DeviceSize::Laptop, DeviceSize::Laptop16] {
            let d = dims(1.54, model);
            let mm = MM * d.hardware_scale;
            let base = d.base.unwrap();
            let mesh = body(&d, DeviceColor::Silver, true);
            let floor = base.point(0.0, 0.0, 1.0);
            let mut feet = [false; 4];
            let mut contacts = [false; 2];
            for v in mesh.vertices.iter().filter(|v| v.material < LID) {
                let p = Vec3::from(v.pos) - floor;
                let h = p.dot(base.up()) / mm;
                assert!(h >= -0.001, "below floor by {} mm", -h);
                let side = usize::from(p.x > 0.0);
                if h.abs() < 0.001 {
                    feet[side + 2 * usize::from(p.dot(base.dir()) > base.depth * 0.5)] = true;
                }
                if v.color == [0.88, 0.61, 0.24] {
                    let depth = (d.half_w - p.x.abs()) / mm;
                    assert!((0.25..7.01).contains(&depth));
                    contacts[side] = true;
                }
            }
            assert_eq!(feet, [true; 4]);
            assert_eq!(contacts, [true; 2]);
        }
    }

    /// Under a hand it goes a little past its angle and is back on it in time; without one, or
    /// opening slowly, it doesn't (much).
    #[test]
    fn a_pushed_lid_swings_past_and_settles() {
        let key = |at: f64, deg: f32, takes: f64| crate::FoldMarker { at, pose: crate::DuoPose::Open, fold_deg: deg, duration: takes, turned: false };
        let top = |takes: f64, hand: bool| {
            let keys = [key(0.0, 0.0, 0.05), key(1.0, 92.0, takes)];
            let at = |t: f64| 92.0 * if hand { lid_opened_by_hand(&keys, 92.0, t, |_| 0.0) } else { lid_open_with(&keys, 92.0, t, |_| 0.0) };
            assert!((at(1.0 + takes) - 92.0).abs() < 0.01 && at(1.0).abs() < 0.01);
            // It never turns back before it is there.
            let path: Vec<f32> = (0..=200).map(|i| at(1.0 + takes * i as f64 / 200.0)).collect();
            assert!(path.windows(2).all(|w| w[1] >= w[0] - 1e-4 || w[0] > 92.0), "{path:?}");
            path.iter().fold(0.0f32, |m, a| m.max(*a))
        };
        assert!((93.0..95.0).contains(&top(1.5, true)), "{}", top(1.5, true));
        assert!(top(1.5, false) < 92.01 && top(5.0, true) < 92.9);
        assert!((lid_open_by_hand(HAND_WAIT + 1.4) - 1.0).abs() < 1e-4);
        // From half open, no hand has it.
        let keys = [key(0.0, 50.0, 0.05), key(1.0, 92.0, 1.5)];
        assert_eq!(lid_opened_by_hand(&keys, 92.0, 2.2, |_| 0.0), lid_open_with(&keys, 92.0, 2.2, |_| 0.0));
    }

    #[test]
    fn the_lid_opens_from_flat_on_the_deck() {
        let d = dims(16.0 / 10.0, DeviceSize::Laptop);
        let base = d.base.unwrap();
        // As the shader turns a point of the lid.
        let turn = |p: Vec3, open: f32| {
            let ([c, s, py, pz], [sy, sz, _, _]) = base.lid_uniform(d.half_h, d.half_depth, open);
            let q = Vec2::new(p.y - py, p.z - pz);
            Vec3::new(p.x, q.x * c - q.y * s + py + sy, q.x * s + q.y * c + pz + sz)
        };
        let corner = Vec3::new(d.half_w, d.half_h, d.screen_z);
        assert!((turn(corner, 1.0) - corner).length() < 1e-5);
        // Shut, the face lies just over the deck all along, the lid's back above it.
        let over = |p: Vec3| (p - base.point(0.0, 0.0, 0.0)).dot(base.up());
        for y in [-d.half_h, 0.0, d.half_h] {
            let face = over(turn(Vec3::new(0.0, y, d.screen_z), 0.0));
            assert!(face > 0.0 && face < 1.5 * MM, "{face}");
            assert!(over(turn(Vec3::new(0.0, y, -d.half_depth), 0.0)) > face);
        }
        // The top edge lands over the deck, not past its front.
        let top = (turn(Vec3::new(0.0, d.half_h, 0.0), 0.0) - base.point(0.0, 0.0, 0.0)).dot(base.dir());
        assert!(top < base.depth && top > base.depth - 1.0 * MM, "{top} {}", base.depth);
        assert_eq!(lid_open_at(0.0), 0.0);
        assert_eq!(lid_open_at(2.0), 1.0);
    }

    #[test]
    fn lid_keys_ease_the_lid_between_angles() {
        use crate::{DuoPose, FoldMarker};
        let rest = dims(1.54, DeviceSize::Laptop).base.unwrap().rest_deg();
        let key = |at: f64, deg: f32, duration: f64| FoldMarker { at, pose: DuoPose::Open, fold_deg: deg, duration, turned: false };
        let keys = [key(1.0, 0.0, 2.0), key(5.0, rest, 2.5), key(9.0, 135.0, 1.0)];
        let at = |t: f64| lid_open_with(&keys, rest, t, |_| 1.0);
        // Before the first key it's where the laptop had it; then it shuts, opens, leans back.
        assert_eq!(at(0.5), 1.0);
        assert!(at(2.0) < 0.6 && at(2.0) > 0.2, "{}", at(2.0));
        assert!(at(3.0).abs() < 1e-5 && at(4.9).abs() < 1e-5);
        assert!(at(5.2) < 0.05 && at(7.3) > 0.98, "starts gently and lands softly");
        assert!((at(7.5) - 1.0).abs() < 1e-5);
        assert!((at(10.5) - 135.0 / rest).abs() < 1e-5);
        // With none, the laptop's own opening.
        assert_eq!(lid_open_with(&[], rest, 0.3, |t| t as f32), 0.3);
        // Past its resting angle the lid leans further back, without sliding.
        let base = dims(1.54, DeviceSize::Laptop).base.unwrap();
        let (turn, slide) = base.lid_uniform(1.0, 0.02, 135.0 / rest);
        assert!(turn[1] < 0.0 && slide[0] == 0.0 && slide[1] == 0.0);
    }

    /// The 16-inch is the 14-inch grown as Apple's is: its lid 1.14 times as wide (355.7 mm to
    /// 312.6), its base 248 mm deep to 221; the hardware the same size, so smaller against the lid.
    #[test]
    fn the_16_inch_is_true_to_size_against_the_14_inch() {
        let (a, b) = (dims(1.540, DeviceSize::Laptop), dims(1.547, DeviceSize::Laptop16));
        assert_eq!(b.model, DeviceSize::Laptop16);
        let mm = |d: &PhoneDims| MM * d.hardware_scale;
        let ratio = (b.half_w / mm(&b)) / (a.half_w / mm(&a));
        assert!((ratio - 355.7 / 312.6).abs() < 0.01, "width ratio {ratio}");
        let (da, db) = (a.base.unwrap().depth / mm(&a), b.base.unwrap().depth / mm(&b));
        assert!((da - 221.0).abs() < 0.1 && (db - 248.1).abs() < 0.1, "{da} {db}");
        assert!(b.hardware_scale < 0.9 && b.hardware_scale > 0.87);
        let mesh = body(&b, DeviceColor::Silver, true);
        assert_eq!(mesh.indices.len() % 3, 0);
        assert!(mesh.indices.iter().all(|i| (*i as usize) < mesh.vertices.len()));
    }

    /// The OLED model is the same laptop with its screen's corners all round (6.8 mm), a little
    /// slimmer bezels, and its camera in a pill in the screen in place of the notch.
    #[test]
    fn the_oled_model_has_round_screen_corners_and_a_pill() {
        for (notch, oled) in [(DeviceSize::Laptop, DeviceSize::LaptopOled), (DeviceSize::Laptop16, DeviceSize::Laptop16Oled)] {
            let (a, b) = (dims(1.54, notch), dims(1.54, oled));
            assert_eq!(b.model, oled);
            assert!(b.model.laptop() && b.model.laptop_oled() && !a.model.laptop_oled());
            assert_eq!(a.hardware_scale, b.hardware_scale);
            assert!((b.screen_corner_r() / (MM * b.hardware_scale) - 6.8).abs() < 1e-3);
            assert!(b.screen_inset < a.screen_inset);
            let mesh = body(&b, DeviceColor::Black, true);
            assert!(mesh.indices.iter().all(|i| (*i as usize) < mesh.vertices.len()));
            // Nothing of the notch (3 mm up into the bezel) above the screen's top edge in the
            // screen's plane: the pill sits inside the screen.
            let top = b.screen.y;
            let z = b.screen_z + 0.0006;
            assert!(mesh.vertices.iter().filter(|v| (v.pos[2] - z).abs() < 0.0005 && v.material < LID + 3.5)
                .all(|v| v.pos[1] < top), "a black tab above the screen");
        }
    }
}
