//! Procedural foldable iPhone Duo: two thin Grade-5 titanium halves joined by an articulated
//! central spine, a continuous 7.6-inch folding OLED inner display that bends smoothly across the
//! hinge, a 5.4-inch outer cover display with a punch-hole camera on the front half, and a dual-lens
//! Fusion camera plateau on the rear half.
//!
//! Body dimensions:
//! - Unfolded (180°): 164.6 mm wide × 117.8 mm tall × 5.2 mm thick
//! - Folded (0°):      84.1 mm wide × 117.8 mm tall × 11.3 mm thick
//! - Inner display:    2670 × 1878 px (~1.422:1 landscape)
//! - Outer display:    1398 × 2034 px (~0.687:1 portrait)
//!
//! Normalized to height = 2.0 world units (`MM = 2.0 / 117.8`).

use std::f32::consts::{FRAC_PI_2, PI};

use glam::{Mat3, Mat4, Quat, Vec2, Vec3};

use crate::mesh::{
    outline, srgb_to_linear, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_FRAME, MAT_GLASS, MAT_GLAZED, MAT_PBR, MAT_OPTIC,
};

/// Millimetres to world units: the Duo is 117.8 mm tall = 2.0 world units.
const MM: f32 = 2.0 / 117.8;

/// Width of each half-leaf (164.6 / 2 = 82.3 mm).
const LEAF_W: f32 = 82.3 * MM;
/// Half height (117.8 / 2 = 58.9 mm = 1.0 world unit).
const HALF_H: f32 = 1.0;
/// Thickness of a single unfolded leaf (5.2 mm).
const LEAF_T: f32 = 5.2 * MM;
/// Half-gap between inner faces at fold = 0° (total closed thickness ≈ 2 * 5.2 + 0.9 = 11.3 mm).
const FOLD_GAP: f32 = 0.45 * MM;
/// Outer corner radius (squircle).
const OUTER_CORNER_R: f32 = 10.5 * MM;
/// Bezel width around both displays (~3.0 mm).
const BEZEL: f32 = 3.0 * MM;
/// How far a leaf's edge rounds over onto its inner face. Measured off Apple's own model, as
/// the rest of these are: face-on, only `RAIL_METAL_W` of that rounding is metal, and the rest
/// is the lip of the raised black bumper that runs round the folding screen.
const RAIL_FRONT_R: f32 = 1.1 * MM;
const RAIL_METAL_W: f32 = 0.42 * MM;
/// The dark gap between the metal and the bumper, along the rounding.
const SEAM_W: f32 = 0.11 * MM;
/// The bumper reaches this far in from the edge; from there to `BEZEL` is the display's own
/// unlit margin, which is darker.
const BUMPER_W: f32 = 2.4 * MM;
/// How far the flat side wall's shading leans toward each face (radians), as if crowned.
const WALL_CROWN: f32 = 0.24;
/// How far the spine's face leans at its long sides, as a slope: shading only, the face is flat.
const SPINE_CROWN: f32 = 0.12;
/// The spine, measured off Apple's model: how far it stands proud of the hinge line, and its half width.
const SPINE_PROUD: f32 = 84.1 * MM - LEAF_W;
const SPINE_HALF_W: f32 = 4.15 * MM;
/// Half the length of an antenna break along the rail.
const BREAK_HALF: f32 = 0.5 * MM;
/// Half-width of the flexible crease zone on the inner display.
const CREASE_HALF: f32 = 4.2 * MM;
// Leave clearance for the flexible display to dip below its tangent plane
// mid-fold without the dark support cutting through the glass.
const OLED_LIFT: f32 = 0.15 * MM;

/// Aspect ratio of the inner folding display (width / height, landscape unfolded).
pub const INNER_ASPECT: f32 = (2.0 * LEAF_W - 2.0 * BEZEL) / (2.0 * HALF_H - 2.0 * BEZEL);
/// Aspect ratio of the outer cover display (width / height, portrait closed).
pub const OUTER_ASPECT: f32 = (LEAF_W - 2.0 * BEZEL) / (2.0 * HALF_H - 2.0 * BEZEL);

/// Foldable posture presets matching Matte's iPhone Duo workflow.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum DuoPose {
    /// Flat unfolded (180°), showing the 7.6" inner display.
    #[default]
    Open,
    /// Partially opened like a book (~132°), cupped toward the camera.
    Book,
    /// Folded shut (0°), showing the 5.4" outer cover display (hinge on the left).
    Closed,
    /// Half-folded horizontally (~108°), bottom half resting flat on the desk like a mini laptop.
    Tabletop,
    /// Folded into an inverted-V tent (~68°), resting on its edges with the outer display forward.
    Tent,
    /// Flat unfolded (180°) and turned upright: the hinge across, the inner display tall.
    OpenPortrait,
    /// Half-folded (~120°) and held up toward the camera like a small laptop in two hands.
    Handheld,
}

impl DuoPose {
    /// Natural fold angle in degrees for this pose.
    pub fn default_fold_deg(self) -> f32 {
        match self {
            DuoPose::Open => 180.0,
            DuoPose::Book => 132.0,
            DuoPose::Closed => 0.0,
            DuoPose::Tabletop => 108.0,
            DuoPose::Tent => 68.0,
            DuoPose::OpenPortrait => 180.0,
            DuoPose::Handheld => 120.0,
        }
    }

    /// Whether the hinge lies across in this pose, so the inner display's picture is turned a
    /// quarter to stay upright.
    pub fn turns_inner(self) -> bool {
        matches!(self, DuoPose::Tabletop | DuoPose::OpenPortrait | DuoPose::Handheld)
    }

    pub fn from_name(name: &str) -> Option<Self> {
        match name.to_ascii_lowercase().as_str() {
            "open" | "unfolded" | "flat" => Some(DuoPose::Open),
            "book" | "half" | "half-open" => Some(DuoPose::Book),
            "closed" | "folded" | "cover" => Some(DuoPose::Closed),
            "tabletop" | "laptop" | "flex" => Some(DuoPose::Tabletop),
            "tent" | "stand" => Some(DuoPose::Tent),
            "open-portrait" | "portrait" | "upright" => Some(DuoPose::OpenPortrait),
            "handheld" | "held" => Some(DuoPose::Handheld),
            _ => None,
        }
    }
}

/// A timeline keyframe that smoothly folds and re-poses the iPhone Duo at `at` seconds.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FoldMarker {
    /// Output-timeline seconds when the fold transition begins.
    pub at: f64,
    /// Target Duo posture.
    pub pose: DuoPose,
    /// Target hinge opening angle in degrees (0 = closed, 180 = flat open).
    pub fold_deg: f32,
    /// Transition duration in seconds.
    pub duration: f64,
    /// The recording was turned with the phone (the simulator was, as Orbito posed it), so in a
    /// pose whose hinge lies across, the inner display's picture is already upright on it and
    /// isn't turned again.
    pub turned: bool,
}

/// Evaluated Duo posture at a point in time: fold angle (0..180) and whole-device pose orientation
/// quaternion + centering offset in device-local space.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DuoState {
    pub fold_deg: f32,
    pub pose_rot: Quat,
    pub center_offset: Vec3,
    /// Approximate bounding half-extents (w, h, d) after pose transform for framing & shadows.
    pub half_extents: Vec3,
    /// Lowest Y coordinate of the posed body in local space (for floor shadow & reflection).
    pub min_y: f32,
    /// Quarter-turn progress into Tabletop pose: the inner display rotates 90° so the UI stays upright.
    pub inner_rotation: f32,
    /// Quarter-turn progress into Tent pose: the outer cover display rotates 90° so the UI stays upright.
    pub outer_rotation: f32,
}

/// Smoothstep 0..1.
fn smoothstep(edge0: f32, edge1: f32, x: f32) -> f32 {
    let t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// A broad sweep with continuous acceleration through the midpoint, zero
/// speed at either stop. A pure piecewise cubic rushes through the reveal.
fn hinge_progress(p: f32) -> f32 {
    let p = p.clamp(0.0, 1.0);
    let cubic = p * p * (3.0 - 2.0 * p);
    let quintic = p.powi(3) * (10.0 + p * (6.0 * p - 15.0));
    (0.6 * cubic + 0.4 * quintic).clamp(0.0, 1.0)
}

/// Computes the exact orientation quaternion for a given `(pose, fold_deg)`.
fn orientation_for(pose: DuoPose, fold_deg: f32) -> Quat {
    let fold = fold_deg.clamp(0.0, 180.0);
    let alpha = ((180.0 - fold) * 0.5).to_radians();
    match pose {
        DuoPose::Open | DuoPose::Book | DuoPose::Closed => {
            // Smoothly pivot +90° around Y as the phone closes so the outer cover screen faces +Z
            // with the hinge on the left, while open/book shows the inner display straight on.
            let closed_k = smoothstep(100.0, 12.0, fold);
            Quat::from_rotation_y(FRAC_PI_2 * closed_k)
        }
        DuoPose::Tabletop => {
            // Hinge horizontal (R_z(+90°)): left leaf goes to bottom, right leaf to top.
            // Tilt around X by (alpha - 90°) so the bottom leaf rests completely flat on the floor
            // while the top leaf stands up facing the camera like a mini laptop.
            Quat::from_rotation_x(alpha - FRAC_PI_2) * Quat::from_rotation_z(FRAC_PI_2)
        }
        DuoPose::OpenPortrait => {
            // Turned a quarter, as Tabletop's hinge is, and facing the camera straight on.
            Quat::from_rotation_z(FRAC_PI_2)
        }
        DuoPose::Handheld => {
            // Tabletop lifted off the desk: the lower leaf tipped up 28° toward the camera, the
            // upper leaning back from it, as a small laptop is held to be read.
            Quat::from_rotation_x(alpha - FRAC_PI_2 + 28f32.to_radians()) * Quat::from_rotation_z(FRAC_PI_2)
        }
        DuoPose::Tent => {
            // Hinge horizontal at the top, open edges resting evenly on the desk; left leaf's
            // outer cover display faces forward and slightly upward toward the camera.
            Quat::from_rotation_x(FRAC_PI_2) * Quat::from_rotation_z(-FRAC_PI_2)
        }
    }
}

/// How far asleep each of the Duo's screens is (0 lit .. 1 off).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DuoScreens {
    /// The swinging half, which carries the cover display on its back.
    pub inner_lead: f32,
    /// The supported half, which stays lit longer as the phone shuts.
    pub inner_lag: f32,
    pub cover: f32,
}

impl DuoScreens {
    fn resting(pose: DuoPose, fold: f32) -> Self {
        let tent = pose == DuoPose::Tent;
        let inner = if tent { 1.0 } else { smoothstep(70.0, 35.0, fold) };
        Self {
            inner_lead: inner,
            inner_lag: inner,
            cover: if tent { 0.0 } else { smoothstep(75.0, 110.0, fold) },
        }
    }

    // Light the stationary half first, then bring the moving half into focus.
    // Reverse the same path on closing, including partial and interrupted moves.
    fn toward(self, target: Self, travel: f32) -> Self {
        let blend = |from: f32, to: f32, curve: fn(f32) -> f32| {
            let k = if from > to { curve(travel) } else { 1.0 - curve(1.0 - travel) };
            from + (to - from) * k
        };
        Self {
            inner_lead: blend(self.inner_lead, target.inner_lead, |x| smoothstep(0.0, 1.0, x * x.sqrt())),
            inner_lag: blend(self.inner_lag, target.inner_lag, |x| smoothstep(0.0, 0.24, x)),
            cover: blend(self.cover, target.cover, |x| {
                0.45 * smoothstep(0.07, 0.48, x) + 0.55 * smoothstep(0.54, 1.0, x)
            }),
        }
    }
}

/// How far the hinge's shade comes in over each screen from its free edge: 0 not at all, past 1
/// all the way to the hinge.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct HingeShade {
    pub inner: f32,
    pub cover: f32,
}

/// The screens and their shade from the hinge's angle alone (`Style::duo_hinge_shade`), so a
/// phone held half open looks as it does passing through. Only while the hinge stands upright:
/// laid across (tabletop, tent) each half is a screen to read, and `screens` stays as it was.
pub fn hinge_shade(state: &DuoState, screens: DuoScreens) -> (DuoScreens, HingeShade) {
    let upright = smoothstep(0.35, 0.95, (state.pose_rot * Vec3::Y).y.abs());
    let fold = state.fold_deg;
    // Most of the way in within the first 40 degrees, then slowly on.
    let reach = |off: f32, rate: f32| upright * 1.12 * (1.0 - (-(off / 180.0) / rate).exp());
    let mix = |a: f32, b: f32| a + (b - a) * upright;
    let inner = smoothstep(9.0, 1.0, fold);
    (
        DuoScreens {
            inner_lead: mix(screens.inner_lead, inner),
            inner_lag: mix(screens.inner_lag, inner),
            cover: mix(screens.cover, smoothstep(80.0, 130.0, fold)),
        },
        HingeShade { inner: reach(180.0 - fold, 0.15), cover: reach(fold, 0.09) },
    )
}

pub fn screens_at(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker], t: f64) -> DuoScreens {
    sample_at(base_pose, base_fold_deg, markers, t).1
}

pub fn state_at(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker], t: f64) -> DuoState {
    sample_at(base_pose, base_fold_deg, markers, t).0
}

/// Sample pose and light together so a new marker picks up exactly where it
/// interrupts the previous fold.
pub(crate) fn sample_at(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker], t: f64) -> (DuoState, DuoScreens) {
    let mut fold = base_fold_deg.clamp(0.0, 180.0);
    let mut rot = orientation_for(base_pose, fold);
    let mut inner_rotation = if base_pose.turns_inner() { 1.0 } else { 0.0 };
    let mut outer_rotation = if base_pose == DuoPose::Tent { 1.0 } else { 0.0 };

    let mut screens = DuoScreens::resting(base_pose, fold);
    let mut sorted;
    let keys = if markers.windows(2).all(|w| w[0].at <= w[1].at) {
        markers
    } else {
        sorted = markers.to_vec();
        sorted.sort_by(|a, b| a.at.total_cmp(&b.at));
        &sorted
    };
    for (index, m) in keys.iter().enumerate() {
        if t < m.at { break; }
        let sample_t = keys.get(index + 1).map_or(t, |next| t.min(next.at));
        let dur = m.duration.max(0.05);
        let target_fold = m.fold_deg.clamp(0.0, 180.0);
        let target_rot = orientation_for(m.pose, target_fold);
        let target_inner = if m.pose.turns_inner() && !m.turned { 1.0 } else { 0.0 };
        let target_outer = if m.pose == DuoPose::Tent { 1.0 } else { 0.0 };
        let target_screens = DuoScreens::resting(m.pose, target_fold);
        if sample_t >= m.at + dur {
            fold = target_fold;
            rot = target_rot;
            inner_rotation = target_inner;
            outer_rotation = target_outer;
            screens = target_screens;
        } else {
            let p = ((sample_t - m.at) / dur) as f32;
            let e = hinge_progress(p);
            let travel = target_fold - fold;
            fold += travel * e;
            let q1 = if rot.dot(target_rot) < 0.0 { -target_rot } else { target_rot };
            rot = rot.slerp(q1, e).normalize();
            // The supporting hand yields under load, then catches the leaf.
            // Keep the reaction on the hinge axis and inside the key's duration.
            if !matches!(m.pose, DuoPose::Tabletop | DuoPose::Tent) {
                let load = (PI * p).sin().powi(2) * (2.0 * PI * p).sin();
                rot *= Quat::from_rotation_y((travel * 0.032 * load).to_radians());
            }
            inner_rotation += (target_inner - inner_rotation) * e;
            outer_rotation += (target_outer - outer_rotation) * e;
            screens = screens.toward(target_screens, e);
            if sample_t >= t { break; }
        }
    }

    // Smooth the framing as the free edge passes the hinge in projection.
    // A hard bounding-box centre changes velocity abruptly when the edge
    // turns side-on. Keep exact bounds for the floor and camera clearance.
    let (left_xf, right_xf) = leaf_transforms(fold);
    let mut lo = Vec3::splat(f32::INFINITY);
    let mut hi = Vec3::splat(f32::NEG_INFINITY);
    let corners_l = leaf_corners(false);
    let corners_r = leaf_corners(true);
    let mut near_hi = Vec3::ZERO;
    let mut near_lo = Vec3::ZERO;
    let radius = 9.0 * MM;
    for p in corners_l.iter().map(|&c| left_xf.transform_point3(c)).chain(corners_r.iter().map(|&c| right_xf.transform_point3(c))) {
        let q = rot * p;
        let weight = (q / radius).exp();
        near_hi += weight;
        near_lo += weight.recip();
        lo = lo.min(q);
        hi = hi.max(q);
    }
    let center = (near_hi.ln() - near_lo.ln()) * (0.5 * radius);
    let half_extents = (hi - center).max(center - lo);
    let min_y = lo.y - center.y;

    (DuoState {
        fold_deg: fold,
        pose_rot: rot,
        center_offset: -center,
        half_extents,
        min_y,
        inner_rotation,
        outer_rotation,
    }, screens)
}

/// Returns the `(left_leaf_transform, right_leaf_transform)` in pre-pose hinge space.
/// In each leaf's local coordinates:
/// - Inner display face lies on `z = 0`, facing `+Z`.
/// - Outer face (cover screen on left leaf, rear cameras on right leaf) lies on `z = -LEAF_T`, facing `-Z`.
/// - Hinge edge lies at `x = 0`; left leaf extends to `-LEAF_W`, right leaf to `+LEAF_W`.
fn leaf_transforms(fold_deg: f32) -> (Mat4, Mat4) {
    let fold = fold_deg.clamp(0.0, 180.0);
    let alpha = ((180.0 - fold) * 0.5).to_radians();
    // Subtle outward offset of the two hinge axes as the leaves close so the inner screens keep
    // a clean 0.9 mm teardrop clearance at 0° instead of colliding.
    let sep = FOLD_GAP * alpha.sin();
    let left = Mat4::from_translation(Vec3::new(-sep, 0.0, 0.0)) * Mat4::from_rotation_y(alpha);
    let right = Mat4::from_translation(Vec3::new(sep, 0.0, 0.0)) * Mat4::from_rotation_y(-alpha);
    (left, right)
}

fn leaf_corners(right: bool) -> [Vec3; 8] {
    let (x0, x1) = if right { (0.0, LEAF_W) } else { (-LEAF_W, 0.0) };
    let (y0, y1) = (-HALF_H, HALF_H);
    let (z0, z1) = (-LEAF_T, 0.0);
    [
        Vec3::new(x0, y0, z0), Vec3::new(x1, y0, z0), Vec3::new(x0, y1, z0), Vec3::new(x1, y1, z0),
        Vec3::new(x0, y0, z1), Vec3::new(x1, y0, z1), Vec3::new(x0, y1, z1), Vec3::new(x1, y1, z1),
    ]
}

/// The free corners and hinge ends of both leaves' inner faces, posed as the meshes are: what
/// motion blur measures to see how far a fold carries the phone within a frame.
pub fn leaf_points(state: &DuoState) -> [Vec3; 6] {
    let (left, right) = leaf_transforms(state.fold_deg);
    let pose = pose_matrix(state);
    let at = |leaf: Mat4, x: f32, y: f32| pose.transform_point3(leaf.transform_point3(Vec3::new(x, y, 0.0)));
    [
        at(left, -LEAF_W, -HALF_H),
        at(left, -LEAF_W, HALF_H),
        at(right, LEAF_W, -HALF_H),
        at(right, LEAF_W, HALF_H),
        at(left, 0.0, -HALF_H),
        at(left, 0.0, HALF_H),
    ]
}

/// Whole-device pose transform (rotation + bounding-box centering) applied to every Duo mesh vertex.
fn pose_matrix(state: &DuoState) -> Mat4 {
    Mat4::from_translation(state.center_offset) * Mat4::from_quat(state.pose_rot)
}

/// How a hand holds the phone in a pose: by its right half, which stays in the hand while the
/// other opens and shuts; open and turned a quarter, by the whole phone's side; or not at all,
/// where it stands on a desk (or is held in two hands).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum HeldBy {
    Half,
    Tall,
    Nothing,
}

fn held_by(pose: DuoPose, fold_deg: f32) -> HeldBy {
    match pose {
        DuoPose::Open | DuoPose::Book | DuoPose::Closed => HeldBy::Half,
        DuoPose::OpenPortrait if fold_deg > 170.0 => HeldBy::Tall,
        _ => HeldBy::Nothing,
    }
}

/// The phone's stays: from when each pose is asked for (with the time it takes to get there
/// passed as the second) to the next, `t` in the markers' seconds.
fn stays(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker]) -> Vec<(f64, f64, f64, DuoPose, f32)> {
    let mut keys = markers.to_vec();
    keys.sort_by(|a, b| a.at.total_cmp(&b.at));
    let next = |i: usize| keys.get(i).map_or(f64::INFINITY, |m| m.at);
    let mut out = vec![(f64::NEG_INFINITY, f64::NEG_INFINITY, next(0), base_pose, base_fold_deg)];
    out.extend(keys.iter().enumerate().map(|(i, m)| (m.at, m.at + m.duration.max(0.05), next(i + 1), m.pose, m.fold_deg)));
    out
}

/// How a hand holds the phone at `t`.
pub fn held_at(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker], t: f64) -> HeldBy {
    let s = stays(base_pose, base_fold_deg, markers);
    s.iter().rev().find(|s| t >= s.0).map_or(HeldBy::Nothing, |s| held_by(s.3, s.4))
}

/// The times a hand can be on the phone, each from, to: it lets go before the phone is put down
/// or turned, and takes it again once it has come to rest.
pub fn held_spans(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker]) -> Vec<[f64; 2]> {
    let mut out: Vec<[f64; 2]> = Vec::new();
    let mut last = HeldBy::Nothing;
    for (_, there, until, pose, fold) in stays(base_pose, base_fold_deg, markers) {
        let by = held_by(pose, fold);
        match out.last_mut() {
            Some(span) if by == last && by != HeldBy::Nothing => span[1] = until,
            _ if by != HeldBy::Nothing => out.push([there, until]),
            _ => {}
        }
        last = by;
    }
    out.retain(|s| s[1] > s[0]);
    out
}

/// How long the thumb takes to lie down on the shut phone's cover, and to leave it before it opens.
const THUMB_OVER: f64 = 0.4;

/// `thumb_over` for a hand `away` from the Duo (`hand::away`): a thumb on the cover comes off it to
/// beside the edge before it opens, as it does for the fold. Straight from there to open it would
/// go through the corner.
pub fn thumb_lifted(over: f32, away: f32) -> f32 {
    let t = (away / 0.1).clamp(0.0, 1.0);
    over.min(1.0 - 0.5 * t * t * (3.0 - 2.0 * t))
}

/// Where the thumb of a hand that holds the right half is at `t`: 0 on the inner screen, 0.5
/// out beside the edge, clear of the other half as it comes over, 1 on the cover.
pub fn thumb_over(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker], fold_deg: f32, t: f64) -> f32 {
    let shut = stays(base_pose, base_fold_deg, markers).iter().filter(|s| s.4 < 1.0 && t >= s.1 && t <= s.2)
        .map(|s| ((t - s.1).min(s.2 - t) / THUMB_OVER).clamp(0.0, 1.0) as f32).fold(0.0, f32::max);
    if fold_deg < 1.0 { 0.5 + 0.5 * smoothstep(0.0, 1.0, shut) } else { 0.5 * (1.0 - smoothstep(50.0, 110.0, fold_deg)) }
}

/// The right half's frame (its middle, x away from the hinge, y along it, z out of the inner
/// screen) in the device's space.
pub fn right_half(state: &DuoState) -> Mat4 {
    halves(state)[0]
}

/// Both halves' frames, the right one first; the left's x runs towards the hinge.
pub fn halves(state: &DuoState) -> [Mat4; 2] {
    let (left, right) = leaf_transforms(state.fold_deg);
    let middle = |x: f32| Mat4::from_translation(Vec3::new(x * 0.5, 0.0, -LEAF_T * 0.5));
    [pose_matrix(state) * right * middle(LEAF_W), pose_matrix(state) * left * middle(-LEAF_W)]
}

/// What a hand that holds the right half meets, in that half's frame: the half alone, or with
/// the other shut over it.
pub fn right_half_body(shut: bool) -> crate::hand::Body {
    let over = if shut { LEAF_T + 2.0 * FOLD_GAP } else { 0.0 };
    crate::hand::Body { half: Vec3::new(LEAF_W, 2.0 * HALF_H, LEAF_T + over) * 0.5, corner: OUTER_CORNER_R, centre_y: 0.0, centre_z: over * 0.5 }
}

/// The whole phone laid open and turned a quarter, as a hand meets it.
pub fn tall_body() -> crate::hand::Body {
    crate::hand::Body { half: Vec3::new(HALF_H, LEAF_W, LEAF_T * 0.5), corner: OUTER_CORNER_R, centre_y: 0.0, centre_z: 0.0 }
}

/// The screen that faces the camera at `t` while the phone lies still: half its width and
/// height in the device's space, and how far out its glass is. None while it moves or stands.
pub fn facing_screen(base_pose: DuoPose, base_fold_deg: f32, markers: &[FoldMarker], t: f64) -> Option<(Vec2, f32, bool)> {
    let s = stays(base_pose, base_fold_deg, markers);
    let &(_, _, _, pose, fold) = s.iter().find(|s| t >= s.1 && t < s.2)?;
    let (w, h) = (LEAF_W - BEZEL, HALF_H - BEZEL);
    match held_by(pose, fold) {
        HeldBy::Half if fold > 175.0 => Some((Vec2::new(w, h), LEAF_T * 0.5, false)),
        HeldBy::Half if fold < 1.0 => Some((Vec2::new(LEAF_W * 0.5 - BEZEL, h), LEAF_T + FOLD_GAP, true)),
        HeldBy::Tall => Some((Vec2::new(h, w), LEAF_T * 0.5, false)),
        _ => None,
    }
}

/// `PhoneDims` for an iPhone Duo (used by the camera framing, shadow plane and reflection).
pub fn dims(state: &DuoState, flat: bool) -> PhoneDims {
    // Account for 3D depth foreshortening in Tabletop / Tent poses so the nearer bottom edge
    // stays comfortably framed with studio margin.
    let depth_pad = (state.half_extents.z - 0.12).max(0.0) * 0.32;
    let half_w = (state.half_extents.x + depth_pad * 0.45).max(0.45);
    let half_h = (state.half_extents.y + depth_pad).max(0.45);
    let half_depth = state.half_extents.z.max(LEAF_T * 0.5);
    let screen_half_h = (HALF_H - BEZEL).max(0.1);
    let screen_half_w = (LEAF_W - BEZEL).max(0.1);
    PhoneDims {
        half_w,
        half_h,
        corner_r: OUTER_CORNER_R,
        half_depth,
        edge_r: 1.5 * MM,
        screen_inset: BEZEL,
        screen: Vec2::new(screen_half_w, screen_half_h),
        screen_z: half_depth + 0.001,
        flat,
        hardware_scale: 1.0,
        model: DeviceSize::Duo,
        base: None,
        centre_y: 0.0,
    }
}

/// Computes `screen_uv` (`[sx, sy, ox, oy]`) that cover-fits a video of aspect `src_aspect`
/// (with `crop = [cx, cy, cw, ch]`) onto a display of aspect `dst_aspect`.
pub fn cover_screen_uv(src_aspect: f32, dst_aspect: f32, crop: [f32; 4], scroll: f32) -> [f32; 4] {
    let [cx, cy, cw, ch] = crop;
    let eff_src = (src_aspect * cw / ch.max(1e-3)).max(0.05);
    let dst = dst_aspect.max(0.05);
    let (fx, fy) = if dst > eff_src {
        (1.0, (eff_src / dst).clamp(0.05, 1.0))
    } else {
        ((dst / eff_src).clamp(0.05, 1.0), 1.0)
    };
    let sx = cw * fx;
    let sy = ch * fy;
    [sx, sy, cx + cw * 0.5 - 0.5, cy + ch * 0.5 - 0.5 + scroll]
}

// ---------------------------------------------------------------------------
// Material Palette (Grade 5 Titanium: Night Sky, Star White & Orbito finishes)
// ---------------------------------------------------------------------------

#[derive(Clone, Copy)]
struct Finish {
    kind: f32,
    color: [f32; 3],
    pbr: [f32; 2],
    grain: f32,
}

const fn metal(color: [f32; 3], rough: f32) -> Finish {
    Finish { kind: MAT_PBR, color, pbr: [1.0, rough], grain: 0.0 }
}

const fn plain(color: [f32; 3], rough: f32) -> Finish {
    Finish { kind: MAT_PBR, color, pbr: [0.0, rough], grain: 0.0 }
}

const BLACK_GLASS: Finish = Finish { kind: MAT_GLASS, color: [0.0; 3], pbr: [0.0; 2], grain: 0.0 };
const FLASH_DIFFUSER: Finish = plain([0.86, 0.86, 0.84], 0.48);
const FLASH_CORE: Finish = plain([0.95, 0.93, 0.86], 0.3);
const HOLE: Finish = plain([0.004, 0.004, 0.004], 0.85);
// Metal with no colour reflects almost nothing face-on, unlike a dark plastic (4% always).
const SEAM: Finish = metal([0.002, 0.002, 0.0025], 0.9);
/// The satin black bumper round the folding screen: soft, even, with a fine grain.
// Mostly "metal" with a near-black colour so it mirrors under 2% face-on (a plain plastic
// always mirrors 4%, which reads grey under studio lights) but still lifts at a grazing angle.
const BUMPER: Finish = Finish { kind: MAT_PBR, color: [0.005, 0.005, 0.0055], pbr: [0.88, 0.6], grain: 0.35 };
/// The display's unlit margin inside the bumper.
const MARGIN: Finish = metal([0.0016, 0.0016, 0.0019], 0.6);
/// The flush sapphire Camera Control on the side.
const CAMERA_CONTROL: Finish = metal([0.03, 0.031, 0.036], 0.08);
const PORT_TONGUE: Finish = plain([0.11, 0.11, 0.12], 0.5);

#[derive(Clone, Copy)]
struct DuoPalette {
    frame: Finish,
    hinge: Finish,
    back_glass: Finish,
    plateau: Finish,
    button: Finish,
    lens_ring: Finish,
    antenna: Finish,
    logo: Finish,
    mic: Finish,
    /// The lens glass's coating tint; its sum also sets how much the cover glass may reflect
    /// (1.1 on the other phones: the full amount).
    lens: [f32; 3],
}

impl DuoPalette {
    fn of(color: DeviceColor) -> Self {
        // Apple's two official iPhone Duo finishes, measured off its launch film (linear colour):
        // - Night Sky  -> deep teal-navy glass (sRGB ~47,62,76 on a white set) in a steel-blue rail
        // - Star White -> frosted warm-white glass in a satin silver titanium frame
        let (frame_c, glass_c): ([f32; 3], [f32; 3]) = match DeviceSize::Duo.fit(color) {
            DeviceColor::StarWhite => ([0.66, 0.66, 0.645], [0.83, 0.806, 0.766]),
            _ => ([0.083, 0.100, 0.112], [0.0094, 0.0275, 0.049]),
        };
        let mut palette = Self::from_linear(frame_c, glass_c);
        if DeviceSize::Duo.fit(color) == DeviceColor::StarWhite {
            // Apple's white rail is a warm silver, sRGB 160-200 with highlights near 230 on a white
            // set. Fully metal it mirrored the studio's dim floor and sat at a flat grey 150, so part
            // of its light is its own.
            let satin = |rough| Finish { kind: MAT_PBR, color: [0.84, 0.825, 0.785], pbr: [0.75, rough], grain: 0.0 };
            palette.frame = satin(0.36);
            palette.button = satin(0.32);
            palette.hinge = Finish { grain: palette.hinge.grain, ..satin(0.36) };
        }
        palette
    }

    fn custom(srgb: [f32; 3]) -> Self {
        let frame_c = srgb_to_linear(srgb).map(|v| v.clamp(0.025, 0.80));
        let glass_c = frame_c.map(|v| (v * 0.92 + 0.006).min(0.84));
        Self::from_linear(frame_c, glass_c)
    }

    fn from_linear(frame_c: [f32; 3], glass_c: [f32; 3]) -> Self {
        let scaled = |c: [f32; 3], k: f32| c.map(|v| (v * k).min(1.0));
        let grey = (frame_c[0] + frame_c[1] + frame_c[2]) / 3.0;
        let antenna = frame_c.map(|v| (v * 0.55 + grey * 0.45) * 0.65 + 0.012);
        let light = glass_c[1] > 0.3;
        let frost = if light { 0.0 } else { 0.6 };
        DuoPalette {
            // Polished titanium on the dark finishes: crisp studio highlights along a dark rail.
            // The white phone's frame is a bright satin silver in Apple's film, light from every
            // side; polished, it mirrored the dim room and went dark grey.
            frame: metal(frame_c, if light { 0.30 } else { 0.28 }),
            // Polished brushed titanium hinge spine — slightly glossier so it gleams along the fold.
            hinge: Finish { kind: MAT_PBR, color: scaled(frame_c, 1.08), pbr: [0.96, 0.31], grain: -0.85 },
            // Frosted glass: matte, one even tone across the back, no sheen. On the dark finishes
            // the frosting takes the glass's colour (a plain dielectric's grey reflection of a
            // pale backdrop lifted the deep blue to slate), hence the part-metal mix.
            back_glass: Finish { kind: MAT_PBR, color: glass_c, pbr: [frost, 0.72], grain: 0.12 },
            // The plateau is the same sheet of glass, raised: the same finish.
            plateau: Finish { kind: MAT_PBR, color: glass_c, pbr: [frost, 0.72], grain: 0.12 },
            // Polished like the rail they sit in, a touch brighter so their edges catch a line.
            button: metal(scaled(frame_c, 1.04), if light { 0.26 } else { 0.10 }),
            // Lens rings: bright satin silver on the white phone, the body's own dark tone otherwise.
            lens_ring: if light { metal([0.80, 0.80, 0.78], 0.30) } else { plain(scaled(glass_c, 0.7), 0.55) },
            // (On a dark frame the breaks keep the rail's own finish, a shade under it: a paler
            // plastic dotted its edge.)
            antenna: if light { plain(antenna, 0.58) } else { metal(scaled(frame_c, 0.8), 0.4) },
            // Tone on tone: a glossy inlay a shade under the glass around it.
            logo: Finish { kind: MAT_PBR, color: scaled(glass_c, if light { 0.82 } else { 0.45 }), pbr: [if light { 0.0 } else { 0.85 }, if light { 0.22 } else { 0.5 }], grain: 0.0 },
            // The microphone slit beside the flash: a grey mesh, just off the glass's tone.
            mic: plain(glass_c.map(|c| c * 0.25 + 0.03), 0.6),
            // Black glass, as in Apple's film: near-black on the dark finishes, where a grey lens
            // read lighter than the body round it.
            lens: if light { [0.10, 0.19, 0.26] } else { [0.03, 0.06, 0.09] },
        }
    }
}

// ---------------------------------------------------------------------------
// Mesh Builder
// ---------------------------------------------------------------------------

struct Builder {
    mesh: Mesh,
    occ: f32,
    glazed: bool,
    xf: Mat4,
}

impl Builder {
    fn new(xf: Mat4) -> Self {
        Self { mesh: Mesh { vertices: Vec::new(), indices: Vec::new() }, occ: 0.0, glazed: false, xf }
    }

    fn vert(&mut self, p: Vec3, n: Vec3, f: Finish) -> u32 {
        let nm = Mat3::from_mat4(self.xf).inverse().transpose();
        self.mesh.vertices.push(Vertex {
            pos: self.xf.transform_point3(p).into(),
            normal: (nm * n).normalize_or_zero().into(),
            uv: [self.occ, f.grain],
            material: if self.glazed && f.kind == MAT_PBR { MAT_GLAZED } else { f.kind },
            color: f.color,
            pbr: f.pbr,
        });
        self.mesh.vertices.len() as u32 - 1
    }

    fn tri(&mut self, a: u32, b: u32, c: u32) {
        let v = |i: u32| &self.mesh.vertices[i as usize];
        let (pa, pb, pc) = (Vec3::from(v(a).pos), Vec3::from(v(b).pos), Vec3::from(v(c).pos));
        let face = (pb - pa).cross(pc - pa);
        if face.length_squared() < 1e-16 {
            return;
        }
        let facing = Vec3::from(v(a).normal) + Vec3::from(v(b).normal) + Vec3::from(v(c).normal);
        if face.dot(facing) >= 0.0 {
            self.mesh.indices.extend_from_slice(&[a, b, c]);
        } else {
            self.mesh.indices.extend_from_slice(&[a, c, b]);
        }
    }

    fn cap(&mut self, ring: &[(Vec2, Vec2)], z: f32, normal: Vec3, f: Finish) {
        let center = ring.iter().map(|(p, _)| *p).fold(Vec2::ZERO, |a, b| a + b) / ring.len().max(1) as f32;
        let c = self.vert(Vec3::new(center.x, center.y, z), normal, f);
        let ids: Vec<u32> = ring.iter().map(|(p, _)| self.vert(Vec3::new(p.x, p.y, z), normal, f)).collect();
        let n = ids.len();
        for i in 0..n {
            self.tri(c, ids[i], ids[(i + 1) % n]);
        }
    }

    fn slab(&mut self, ring: &[(Vec2, Vec2)], z_back: f32, z_front: f32, edge_r: f32, side: Finish, front: Finish, back: Finish) {
        let half_t = ((z_front - z_back) * 0.5).max(1e-5);
        let e = edge_r.min(half_t * 0.92);
        let arc_steps = 8usize;
        let mut profile: Vec<(f32, f32, f32, f32)> = Vec::new();
        for k in 0..=arc_steps {
            let phi = -FRAC_PI_2 + k as f32 / arc_steps as f32 * FRAC_PI_2;
            profile.push((e - e * phi.cos(), z_back + e + e * phi.sin(), phi.cos(), phi.sin()));
        }
        for k in 0..=arc_steps {
            let phi = k as f32 / arc_steps as f32 * FRAC_PI_2;
            profile.push((e - e * phi.cos(), z_front - e + e * phi.sin(), phi.cos(), phi.sin()));
        }
        let n = ring.len() as u32;
        let base = self.mesh.vertices.len() as u32;
        for &(inset, z, nxy, nz) in &profile {
            for &(p, rn) in ring {
                let q = p - rn * inset;
                // A narrow polished edge catches a controlled highlight above the satin rail.
                let finish = if side.grain < 0.0 && nz.abs() > 0.92 {
                    Finish { pbr: [0.96, 0.22], grain: 0.0, ..side }
                } else { side };
                self.vert(Vec3::new(q.x, q.y, z), Vec3::new(rn.x * nxy, rn.y * nxy, nz), finish);
            }
        }
        for j in 0..(profile.len() as u32 - 1) {
            for i in 0..n {
                let a = base + j * n + i;
                let b = base + j * n + (i + 1) % n;
                self.tri(a, b, b + n);
                self.tri(a, b + n, a + n);
            }
        }
        let cap_ring: Vec<(Vec2, Vec2)> = ring.iter().map(|&(p, rn)| (p - rn * e, rn)).collect();
        self.cap(&cap_ring, z_front, Vec3::Z, front);
        self.cap(&cap_ring, z_back, -Vec3::Z, back);
    }


    /// A leaf's body: a wall whose two edges round over. The front edge is metal only for
    /// `metal_w` in from the silhouette (seen face-on); then a dark seam, and `lip` carries the
    /// rest of the rounding up to the flat face. Outline points marked in `paint` take `band`
    /// (an antenna break) in place of `side`. Returns the outline of the flat front face.
    #[allow(clippy::too_many_arguments)]
    fn shell(&mut self, ring: &[(Vec2, Vec2)], paint: &[bool], z_back: f32, z_front: f32, back_r: f32, front_r: f32,
             metal_w: f32, side: Finish, band: Finish, lip: Finish, back: Finish) -> Vec<(Vec2, Vec2)> {
        let rows = edge_profile(z_back, z_front, back_r, front_r, metal_w);
        let n = ring.len() as u32;
        let base = self.mesh.vertices.len() as u32;
        for &(inset, z, nxy, nz, part) in &rows {
            for (i, &(p, rn)) in ring.iter().enumerate() {
                let f = match part {
                    EdgePart::Metal => if paint[i] { band } else { side },
                    EdgePart::Seam => SEAM,
                    EdgePart::Lip => lip,
                };
                let q = p - rn * inset;
                self.vert(Vec3::new(q.x, q.y, z), Vec3::new(rn.x * nxy, rn.y * nxy, nz), f);
            }
        }
        for j in 0..(rows.len() as u32 - 1) {
            for i in 0..n {
                let a = base + j * n + i;
                let b = base + j * n + (i + 1) % n;
                self.tri(a, b, b + n);
                self.tri(a, b + n, a + n);
            }
        }
        let back_ring: Vec<(Vec2, Vec2)> = ring.iter().map(|&(p, rn)| (p - rn * back_r, rn)).collect();
        self.cap(&back_ring, z_back, -Vec3::Z, back);
        ring.iter().map(|&(p, rn)| (p - rn * front_r, rn)).collect()
    }

    /// A flat band from an outline to the same outline drawn `width(point, normal)` further in.
    fn band(&mut self, ring: &[(Vec2, Vec2)], width: impl Fn(Vec2, Vec2) -> f32, z: f32, normal: Vec3, f: Finish) {
        let n = ring.len() as u32;
        let base = self.mesh.vertices.len() as u32;
        for &(p, _) in ring {
            self.vert(Vec3::new(p.x, p.y, z), normal, f);
        }
        for &(p, rn) in ring {
            let q = p - rn * width(p, rn);
            self.vert(Vec3::new(q.x, q.y, z), normal, f);
        }
        for i in 0..n {
            let a = base + i;
            let b = base + (i + 1) % n;
            self.tri(a, b, b + n);
            self.tri(a, b + n, a + n);
        }
    }

    fn disc(&mut self, center: Vec2, radius: f32, z: f32, normal: Vec3, segs: usize, f: Finish) {
        let c = self.vert(Vec3::new(center.x, center.y, z), normal, f);
        let mut ids = Vec::with_capacity(segs);
        for i in 0..segs {
            let a = i as f32 / segs as f32 * 2.0 * PI;
            ids.push(self.vert(Vec3::new(center.x + radius * a.cos(), center.y + radius * a.sin(), z), normal, f));
        }
        for i in 0..segs {
            self.tri(c, ids[i], ids[(i + 1) % segs]);
        }
    }

    /// A raised island whose sides blend into the surface it stands on: a hollow fillet at the
    /// foot, then a rounded shoulder, as glass that swells up into a camera plateau does. `ring`
    /// is where the two curves meet, halfway up the slope. `shade` is the soft shadow it stands
    /// in under light from above: deepest and widest below it, a trace above.
    fn mound(&mut self, ring: &[(Vec2, Vec2)], z_back: f32, height: f32, foot_r: f32, shade: f32, f: Finish) {
        let slope = 72f32.to_radians();
        let shoulder_r = height / (1.0 - slope.cos()) - foot_r;
        let steps = 10usize;
        // How much of the shadow a point of the outline takes: all of it facing down, a quarter up.
        let under = |rn: Vec2| 0.25 + 0.75 * smoothstep(-0.2, 1.0, -rn.y);
        // (inset from `ring`, z, outward part of the normal, z part of the normal, share of the shade)
        let mut profile: Vec<(f32, f32, f32, f32, f32)> = Vec::new();
        let foot = -foot_r * slope.sin();
        // The shadow on the surface around the foot, fading out over up to 4.5 mm.
        let halo = 6usize;
        for k in 0..halo {
            let t = 1.0 - k as f32 / halo as f32;
            profile.push((foot - t, z_back - 0.00015, 0.0, 1.0, (1.0 - t) * (1.0 - t)));
        }
        for k in 0..=steps {
            let a = k as f32 / steps as f32 * slope;
            profile.push((foot + foot_r * a.sin(), z_back + foot_r * (1.0 - a.cos()), a.sin(), a.cos(), 1.0 - 0.5 * k as f32 / steps as f32));
        }
        for k in 1..=steps {
            let a = slope * (1.0 - k as f32 / steps as f32);
            profile.push((shoulder_r * (slope.sin() - a.sin()), z_back + height - shoulder_r * (1.0 - a.cos()), a.sin(), a.cos(), 0.5 * (1.0 - k as f32 / steps as f32)));
        }
        let n = ring.len() as u32;
        let base = self.mesh.vertices.len() as u32;
        let occ = self.occ;
        for (j, &(inset, z, nxy, nz, share)) in profile.iter().enumerate() {
            for &(p, rn) in ring {
                // The halo rows reach out by the shadow's width on that side.
                // (Above and beside the plateau there is half a millimetre of glass before the
                // frame: wider there, the shadow lay over the rail as a hard-edged patch.)
                let reach = if j < halo { foot - (foot - inset) * (0.5 + 3.9 * smoothstep(0.15, 1.0, -rn.y)) * MM } else { inset };
                let q = p - rn * reach;
                self.occ = shade * share * under(rn);
                self.vert(Vec3::new(q.x, q.y, z), Vec3::new(rn.x * nxy, rn.y * nxy, nz), f);
            }
        }
        self.occ = occ;
        for j in 0..(profile.len() as u32 - 1) {
            for i in 0..n {
                let a = base + j * n + i;
                let b = base + j * n + (i + 1) % n;
                self.tri(a, b, b + n);
                self.tri(a, b + n, a + n);
            }
        }
        let top = profile.last().unwrap().0;
        let cap_ring: Vec<(Vec2, Vec2)> = ring.iter().map(|&(p, rn)| (p - rn * top, rn)).collect();
        self.cap(&cap_ring, z_back + height, Vec3::Z, f);
    }

    /// One sapphire window over a shaded optical cavity. Disc UVs let the shader
    /// evaluate the pupil and curved elements in the camera's own tangent frame.
    fn optic(&mut self, center: Vec2, radius: f32, z: f32, pupil: f32, depth: f32, tint: [f32; 3]) {
        let start = self.mesh.vertices.len();
        let finish = Finish { kind: MAT_OPTIC, color: tint, pbr: [pupil, depth], grain: 0.0 };
        let c = self.vert(Vec3::new(center.x, center.y, z), Vec3::Z, finish);
        self.mesh.vertices[start].uv = [0.0, 0.0];
        let segments = 96u32;
        for i in 0..segments {
            let a = i as f32 / segments as f32 * 2.0 * PI;
            let uv = Vec2::new(a.cos(), a.sin());
            let id = self.vert(Vec3::new(center.x + uv.x * radius, center.y + uv.y * radius, z), Vec3::Z, finish);
            self.mesh.vertices[id as usize].uv = uv.to_array();
        }
        for i in 0..segments { self.tri(c, c + 1 + i, c + 1 + (i + 1) % segments); }
    }

    /// Turned lens collar with a rounded shoulder and recessed inner lip.
    fn lens_collar(&mut self, center: Vec2, radius: f32, inner: f32, z: f32, height: f32, finish: Finish) {
        let bevel = 0.25 * MM;
        let mut profile = vec![(radius, z, 1.0, 0.0)];
        for k in 0..=8 {
            let a = k as f32 / 8.0 * FRAC_PI_2;
            profile.push((radius - bevel + bevel * a.cos(), z + height - bevel + bevel * a.sin(), a.cos(), a.sin()));
        }
        profile.push((radius * inner + bevel, z + height, 0.0, 1.0));
        for k in 0..=8 {
            let a = k as f32 / 8.0 * FRAC_PI_2;
            profile.push((radius * inner + bevel - bevel * a.sin(), z + height - bevel + bevel * a.cos(), -a.sin(), a.cos()));
        }
        let segs = 64u32;
        let base = self.mesh.vertices.len() as u32;
        for &(r, zz, nr, nz) in &profile {
            for i in 0..segs {
                let a = i as f32 / segs as f32 * 2.0 * PI;
                self.vert(Vec3::new(center.x + r * a.cos(), center.y + r * a.sin(), zz),
                    Vec3::new(nr * a.cos(), nr * a.sin(), nz), finish);
            }
        }
        for j in 0..profile.len() as u32 - 1 {
            for i in 0..segs {
                let a = base + j * segs + i;
                let b = base + j * segs + (i + 1) % segs;
                self.tri(a, b, b + segs);
                self.tri(a, b + segs, a + segs);
            }
        }
    }

    fn annulus(&mut self, center: Vec2, r_inner: f32, r_outer: f32, z: f32, normal: Vec3, segs: usize, f: Finish) {
        let base = self.mesh.vertices.len() as u32;
        for r in [r_inner, r_outer] {
            for i in 0..segs {
                let a = i as f32 / segs as f32 * 2.0 * PI;
                self.vert(Vec3::new(center.x + r * a.cos(), center.y + r * a.sin(), z), normal, f);
            }
        }
        let n = segs as u32;
        for i in 0..n {
            let a = base + i;
            let b = base + (i + 1) % n;
            self.tri(a, b, b + n);
            self.tri(a, b + n, a + n);
        }
    }
}

#[derive(Clone, Copy, PartialEq)]
enum EdgePart { Metal, Seam, Lip }

/// A leaf wall's cross-section from its back face round to its front one, as rows of
/// `(inset from the outline, z, normal's share along the outline's normal, normal's z, part)`.
fn edge_profile(z_back: f32, z_front: f32, back_r: f32, front_r: f32, metal_w: f32) -> Vec<(f32, f32, f32, f32, EdgePart)> {
    let mut rows = Vec::new();
    // The wall between the two rounded edges is flat, so buttons and ports sit true on it, but
    // it is shaded as gently crowned (`WALL_CROWN` each way): a flat mirror shows one even tone,
    // where the real rail carries a soft gradient across its width.
    let mut arc = |r: f32, zc: f32, a0: f32, a1: f32, steps: usize, part: EdgePart| {
        for k in 0..=steps {
            let phi = a0 + (a1 - a0) * k as f32 / steps as f32;
            let toward = if a0 < 0.0 { -1.0 } else { 1.0 };
            let shade = toward * (WALL_CROWN + phi.abs() * (1.0 - WALL_CROWN / FRAC_PI_2));
            rows.push((r - r * phi.cos(), zc + r * phi.sin(), shade.cos(), shade.sin(), part));
        }
    };
    arc(back_r, z_back + back_r, -FRAC_PI_2, 0.0, 8, EdgePart::Metal);
    let phi_m = (1.0 - (metal_w / front_r).min(1.0)).acos();
    let phi_s = (phi_m + SEAM_W / front_r).min(FRAC_PI_2);
    let zc = z_front - front_r;
    arc(front_r, zc, 0.0, phi_m, 8, EdgePart::Metal);
    arc(front_r, zc, phi_m, phi_s, 1, EdgePart::Seam);
    arc(front_r, zc, phi_s, FRAC_PI_2, 6, EdgePart::Lip);
    rows
}

/// Cuts antenna breaks into an outline. Each break is a point on a straight stretch of it; the
/// outline comes back with doubled points at each break's two ends (so its colour starts and
/// stops sharply) and, for every point, whether it lies inside a break.
fn with_breaks(ring: &[(Vec2, Vec2)], breaks: &[Vec2]) -> (Vec<(Vec2, Vec2)>, Vec<bool>) {
    let mut out = Vec::with_capacity(ring.len() + breaks.len() * 4);
    let mut paint = Vec::with_capacity(out.capacity());
    for i in 0..ring.len() {
        let (p, n) = ring[i];
        let q = ring[(i + 1) % ring.len()].0;
        out.push((p, n));
        paint.push(false);
        let len = (q - p).length();
        if len < 6.0 * BREAK_HALF {
            continue;
        }
        let dir = (q - p) / len;
        let mut on: Vec<f32> = breaks
            .iter()
            .filter(|c| ((**c - p) - dir * (**c - p).dot(dir)).length() < 0.05 * MM)
            .map(|c| (*c - p).dot(dir))
            .filter(|t| *t > 2.0 * BREAK_HALF && *t < len - 2.0 * BREAK_HALF)
            .collect();
        on.sort_by(|a, b| a.total_cmp(b));
        for t in on {
            for (at, inside) in [(t - BREAK_HALF, false), (t - BREAK_HALF, true), (t + BREAK_HALF, true), (t + BREAK_HALF, false)] {
                out.push((p + dir * at, n));
                paint.push(inside);
            }
        }
    }
    (out, paint)
}

fn corner_sample(angle: f32) -> (Vec2, Vec2) {
    let v = Vec2::new(angle.cos(), angle.sin());
    let point = v.signum() * v.abs().powf(2.0 / 2.6);
    let normal = (v.signum() * v.abs().powf(2.0 - 2.0 / 2.6)).normalize();
    (point, normal)
}

/// Asymmetric leaf outline: squircle corners (`r_outer`) on the outer edge and tight chamfer
/// corners (`r_hinge`) along the hinge edge `x = 0`.
/// For `right == true`: `x ∈ [x_hinge, x_outer]`.
/// For `right == false`: `x ∈ [-x_outer, -x_hinge]`.
fn leaf_outline(right: bool, inset: f32, r_outer: f32, r_hinge: f32, segs: usize) -> Vec<(Vec2, Vec2)> {
    let x_hi = LEAF_W - inset;
    let x_lo = inset.min(0.6 * MM);
    let y_hi = HALF_H - inset;
    let (xmin, xmax) = if right { (x_lo, x_hi) } else { (-x_hi, -x_lo) };
    let (r_tr, r_tl, r_bl, r_br) = if right {
        (r_outer, r_hinge, r_hinge, r_outer)
    } else {
        (r_hinge, r_outer, r_outer, r_hinge)
    };
    let [r_tr, r_tl, r_bl, r_br] = [r_tr, r_tl, r_bl, r_br].map(|r| r * 1.2515);
    let radii = [r_tr, r_tl, r_bl, r_br];
    let anchors = [
        Vec2::new(xmax - r_tr, y_hi - r_tr),
        Vec2::new(xmin + r_tl, y_hi - r_tl),
        Vec2::new(xmin + r_bl, -y_hi + r_bl),
        Vec2::new(xmax - r_br, -y_hi + r_br),
    ];
    let mut out = Vec::with_capacity(4 * (segs + 1));
    for i in 0..4 {
        let a0 = i as f32 * FRAC_PI_2;
        let r = radii[i].max(0.001);
        let c = anchors[i];
        for s in 0..=segs {
            let a = a0 + s as f32 / segs as f32 * FRAC_PI_2;
            let (p, n) = corner_sample(a);
            out.push((c + p * r, n));
        }
    }
    out
}

/// Builds the full procedural iPhone Duo body mesh at `state`.
pub fn body(state: &DuoState, color: DeviceColor, logo: bool, flat: bool) -> Mesh {
    body_with(state, color, logo, flat, None)
}

pub fn body_with(state: &DuoState, color: DeviceColor, logo: bool, flat: bool, custom_color: Option<[f32; 3]>) -> Mesh {
    let pal = match custom_color {
        Some(srgb) => DuoPalette::custom(srgb),
        None => DuoPalette::of(color),
    };
    let pose_xf = pose_matrix(state);
    let (left_leaf, right_leaf) = leaf_transforms(state.fold_deg);
    let mut b = Builder::new(Mat4::IDENTITY);

    let frame_f = if flat { Finish { kind: MAT_FRAME, color: [0.0; 3], pbr: [0.0; 2], grain: 0.0 } } else { pal.frame };
    let back_f = if flat { frame_f } else { pal.back_glass };
    let hinge_f = if flat { frame_f } else { pal.hinge };
    let edge_r = if flat { 0.8 * MM } else { 0.85 * MM };
    // In the Realistic look the inner face follows Apple's own model: a polished rail, a dark
    // seam, the raised bumper's lip, the bumper, then the display's unlit margin.
    let rail_front = if flat { edge_r } else { RAIL_FRONT_R };
    // The bumper narrows to nothing along a leaf's hinge edge (`toward` points from the leaf to
    // the hinge), where the folding strips carry it across.
    let bumper_w = |toward: f32| move |_: Vec2, rn: Vec2| (BUMPER_W - RAIL_FRONT_R) * (1.0 - (rn.x * toward).max(0.0)).powi(2);

    // 1. Left leaf (cover screen half)
    b.xf = pose_xf * left_leaf;
    let left_ring = leaf_outline(false, 0.0, OUTER_CORNER_R, 1.2 * MM, 24);
    // Front (+Z) is inner bezel glass, back (-Z) is outer cover glass!
    if flat {
        b.slab(&left_ring, -LEAF_T, 0.0, edge_r, frame_f, BLACK_GLASS, BLACK_GLASS);
    } else {
        let c = -LEAF_W * 0.5;
        let (ring, paint) = with_breaks(&left_ring, &[
            Vec2::new(-LEAF_W, 44.0 * MM), Vec2::new(-LEAF_W, -44.0 * MM),
            Vec2::new(-12.0 * MM, HALF_H), Vec2::new(-66.0 * MM, HALF_H),
            Vec2::new(c - 9.5 * MM, -HALF_H), Vec2::new(c + 9.5 * MM, -HALF_H),
        ]);
        let face = b.shell(&ring, &paint, -LEAF_T, 0.0, edge_r, RAIL_FRONT_R, RAIL_METAL_W, frame_f, pal.antenna, BUMPER, BLACK_GLASS);
        b.cap(&face, 0.0, Vec3::Z, MARGIN);
        b.band(&face, bumper_w(1.0), 0.0004, Vec3::Z, BUMPER);
    }

    if !flat {
        // Outer cover display pinhole selfie camera (real iPhone Duo uses side Touch ID instead of
        // Face ID, so the cover screen has a clean punch-hole camera in the upper-right when viewed
        // closed, plus an ultra-slim earpiece slit in the top bezel).
        // Viewed from outside (-Z), `-LEAF_W` is the right edge and `0` is the left (hinge) edge.
        // Where a recording of the cover screen has its own black cutout: 6 mm across, its
        // centre 7.9 mm in from the screen's top and outer edges (measured on the Simulator's
        // 1398×2034 screen: 110 px across, centred 144 px in from each).
        let cam_cx = -LEAF_W + BEZEL + 7.86 * MM;
        let cam_cy = HALF_H - BEZEL - 7.86 * MM;
        // Use the same view-dependent lens coating and recessed pupil as the
        // rear cameras. The window sits flush inside a black mask.
        let cover_xf = b.xf;
        b.xf = cover_xf * Mat4::from_translation(Vec3::new(cam_cx, cam_cy, -LEAF_T - 0.0018))
            * Mat4::from_rotation_y(PI);
        b.disc(Vec2::ZERO, 3.0 * MM, 0.0, Vec3::Z, 64, BLACK_GLASS);
        b.annulus(Vec2::ZERO, 1.49 * MM, 1.64 * MM, 0.00015, Vec3::Z, 48, SEAM);
        b.optic(Vec2::ZERO, 1.5 * MM, 0.0003, 0.43, 0.19, pal.lens);
        b.xf = cover_xf;
        // Micro-slit earpiece tucked cleanly in the top bezel
        let ear_ring = outline(6.2 * MM, 0.45 * MM, 0.42 * MM, 6);
        let shifted_ear: Vec<(Vec2, Vec2)> = ear_ring
            .into_iter()
            .map(|(p, n)| (p + Vec2::new(-LEAF_W * 0.5, HALF_H - BEZEL * 0.48), n))
            .collect();
        b.cap(&shifted_ear, -LEAF_T - 0.0005, -Vec3::Z, HOLE);

        // Bottom edge: the USB-C port with a microphone hole each side of it.
        let prev_xf = b.xf;
        b.xf = prev_xf * Mat4::from_cols(Vec3::X.extend(0.0), Vec3::Z.extend(0.0), (-Vec3::Y).extend(0.0), Vec3::new(-LEAF_W * 0.5, -HALF_H, -LEAF_T * 0.5).extend(1.0));
        let usb_rim = outline(4.55 * MM, 1.7 * MM, 1.6 * MM, 8);
        b.cap(&usb_rim, 0.0004, Vec3::Z, pal.button);
        let usb_ring = outline(4.2 * MM, 1.35 * MM, 1.25 * MM, 8);
        b.cap(&usb_ring, 0.0006, Vec3::Z, HOLE);
        let tongue = outline(2.8 * MM, 0.35 * MM, 0.25 * MM, 4);
        b.cap(&tongue, 0.0008, Vec3::Z, PORT_TONGUE);
        for hx in [-6.6f32, 6.6] {
            b.disc(Vec2::new(hx * MM, 0.0), 0.5 * MM, 0.0005, Vec3::Z, 12, HOLE);
        }
        // Top edge: the earpiece speaker's six holes.
        b.xf = prev_xf * Mat4::from_cols(Vec3::X.extend(0.0), (-Vec3::Z).extend(0.0), Vec3::Y.extend(0.0), Vec3::new(-42.0 * MM, HALF_H, -LEAF_T * 0.5).extend(1.0));
        for k in 0..6 {
            b.disc(Vec2::new((k as f32 - 2.5) * 3.0 * MM, 0.0), 0.6 * MM, 0.0005, Vec3::Z, 12, HOLE);
        }
        b.xf = prev_xf;
    }

    // 2. Right leaf (rear dual camera half)
    b.xf = pose_xf * right_leaf;
    let right_ring = leaf_outline(true, 0.0, OUTER_CORNER_R, 1.2 * MM, 24);
    // Front (+Z) is inner bezel glass; back (-Z) is Grade-5 titanium perimeter rail with recessed
    // colour-matched frosted Ceramic Shield back glass panel inset cleanly inside it.
    if flat {
        b.slab(&right_ring, -LEAF_T, 0.0, edge_r, frame_f, BLACK_GLASS, back_f);
    } else {
        let (ring, paint) = with_breaks(&right_ring, &[
            Vec2::new(LEAF_W, 44.0 * MM), Vec2::new(LEAF_W, -44.0 * MM),
            Vec2::new(12.0 * MM, HALF_H), Vec2::new(66.0 * MM, HALF_H),
            Vec2::new(24.0 * MM, -HALF_H), Vec2::new(60.0 * MM, -HALF_H),
        ]);
        let face = b.shell(&ring, &paint, -LEAF_T, 0.0, edge_r, RAIL_FRONT_R, RAIL_METAL_W, frame_f, pal.antenna, BUMPER, pal.frame);
        b.cap(&face, 0.0, Vec3::Z, MARGIN);
        b.band(&face, bumper_w(-1.0), 0.0004, Vec3::Z, BUMPER);
    }

    if !flat {
        // Rear Dual Fusion camera plateau on the -Z back of the right leaf (top outer corner).
        // Seen from behind (-Z), the outer edge of the right leaf is at +LEAF_W (which appears on
        // the top-left when viewing the back of the closed phone!).
        let prev_xf = b.xf;
        // Local camera-back frame: +Z points out of the rear back glass (-Z in leaf space),
        // +X points from outer edge toward hinge (-X in leaf space).
        let back_xf = prev_xf * Mat4::from_cols((-Vec3::X).extend(0.0), Vec3::Y.extend(0.0), (-Vec3::Z).extend(0.0), Vec3::new(0.0, 0.0, -LEAF_T).extend(1.0));
        b.xf = back_xf;

        // Inset colour-matched frosted Ceramic Shield back glass panel with delicate seam occlusion
        // so the brushed titanium perimeter frame reads distinctly around the glass edge.
        let glass_inset = 0.9 * MM;
        let glass_ring: Vec<(Vec2, Vec2)> = leaf_outline(false, glass_inset, (OUTER_CORNER_R - glass_inset).max(2.0 * MM), 1.0 * MM, 12);
        b.occ = 0.22;
        b.cap(&glass_ring, 0.0002, Vec3::Z, pal.frame);
        b.occ = 0.0;
        let glass_inner: Vec<(Vec2, Vec2)> = leaf_outline(false, glass_inset + 0.35 * MM, (OUTER_CORNER_R - glass_inset - 0.35 * MM).max(2.0 * MM), 0.9 * MM, 12);
        b.cap(&glass_inner, 0.00045, Vec3::Z, pal.back_glass);

        // The camera plateau, to the sizes in Apple's launch film: a pill 55.5 x 21.6 mm in the
        // top outer corner, 3.8 mm in from both edges, its sides blending into the back glass.
        // Two lenses fill its outer end; the microphone slit and the flash sit at the other.
        let plat_hw = 27.75 * MM;
        let plat_hh = 10.8 * MM;
        let plat_cx = -LEAF_W + 3.8 * MM + plat_hw;
        let plat_cy = HALF_H - 3.8 * MM - plat_hh;
        let plat_h = 2.3 * MM;
        let pill = |grow: f32| -> Vec<(Vec2, Vec2)> {
            outline(plat_hw + grow, plat_hh + grow, plat_hh + grow - 0.05 * MM, 24)
                .into_iter()
                .map(|(p, n)| (p + Vec2::new(plat_cx, plat_cy), n))
                .collect()
        };
        // (Its foot starts a hair above the glass: level with it, the two flickered along the rim.)
        b.mound(&pill(0.0), 0.0008, plat_h - 0.0003, 1.0 * MM, 0.42, pal.plateau);

        // Two lenses, 15.5 mm across and 17.9 mm apart, the first centred in the pill's round end.
        let lens_r = 7.75 * MM;
        let lens_h = 1.5 * MM;
        let lx0 = plat_cx - plat_hw + plat_hh;
        let lx1 = lx0 + 17.9 * MM;
        for (idx, lx) in [lx0, lx1].iter().enumerate() {
            let c = Vec2::new(*lx, plat_cy);
            // Soft ambient occlusion collar where each ring rises from the plateau
            b.occ = 0.2;
            b.annulus(c, lens_r * 0.96, lens_r + 0.6 * MM, plat_h + 0.0003, Vec3::Z, 48, pal.plateau);
            b.occ = 0.0;
            // A thin trim ring around one wide black window. The glass runs out to the ring's
            // inner bevel and meets it there: a hairline seat between the two caught the lights
            // as a broken white line.
            b.lens_collar(c, lens_r, 0.90, plat_h, lens_h, pal.lens_ring);
            // Pupil depth and curvature differ between the wide and telephoto cameras.
            b.optic(c, lens_r * 0.90 + 0.02 * MM, plat_h + lens_h * 0.90,
                if idx == 0 { 0.287 } else { 0.23 }, if idx == 0 { 0.20 } else { 0.30 }, pal.lens);
        }

        // Centred in the pill's inner end: the microphone slit above, the flash below. The flash
        // is a plain pale disc, no ring.
        let fx = plat_cx + plat_hw - plat_hh;
        let mic: Vec<(Vec2, Vec2)> = outline(1.55 * MM, 0.68 * MM, 0.66 * MM, 8)
            .into_iter()
            .map(|(p, n)| (p + Vec2::new(fx, plat_cy + 4.2 * MM), n))
            .collect();
        b.cap(&mic, plat_h + 0.0008, Vec3::Z, pal.mic);
        let flash_c = Vec2::new(fx, plat_cy - 5.0 * MM);
        b.disc(flash_c, 1.9 * MM, plat_h + 0.0006, Vec3::Z, 32, FLASH_DIFFUSER);
        b.disc(flash_c, 0.9 * MM, plat_h + 0.0008, Vec3::Z, 24, FLASH_CORE);

        // Optional logo centered on the back glass (ear-clipped so concave bite is crisp)
        if logo {
            let logo_cx = -LEAF_W * 0.5;
            let logo_cy = -2.1 * MM;
            let logo_scale = 19.0 * MM;
            for outline in crate::logo::OUTLINES {
                let pts: Vec<Vec2> = outline.iter().map(|p| Vec2::new(logo_cx + p[0] * logo_scale, logo_cy + p[1] * logo_scale)).collect();
                let ids: Vec<u32> = pts.iter().map(|p| b.vert(Vec3::new(p.x, p.y, 0.0007), Vec3::Z, pal.logo)).collect();
                for [i0, i1, i2] in crate::hardware::ears(&pts) {
                    b.tri(ids[i0], ids[i1], ids[i2]);
                }
            }
        }

        // Right outer edge (+LEAF_W), placed as on Apple's model: the long Touch ID power button
        // standing proud, and below it the flush Camera Control.
        b.xf = prev_xf * Mat4::from_cols((-Vec3::Z).extend(0.0), Vec3::Y.extend(0.0), Vec3::X.extend(0.0), Vec3::new(LEAF_W, 0.0, -LEAF_T * 0.5).extend(1.0));
        let at = |ring: Vec<(Vec2, Vec2)>, c: Vec2| -> Vec<(Vec2, Vec2)> { ring.into_iter().map(|(p, n)| (p + c, n)).collect() };
        let well = at(outline(1.32 * MM, 9.4 * MM, 1.3 * MM, 8), Vec2::new(0.0, 15.85 * MM));
        b.cap(&well, 0.0004, Vec3::Z, SEAM);
        let pwr = at(outline(1.12 * MM, 9.15 * MM, 1.1 * MM, 8), Vec2::new(0.0, 15.85 * MM));
        b.slab(&pwr, 0.0, 0.5 * MM, 0.3 * MM, pal.frame, pal.button, pal.button);
        let cc_well = at(outline(1.3 * MM, 8.2 * MM, 1.28 * MM, 8), Vec2::new(0.0, -28.0 * MM));
        b.cap(&cc_well, 0.0004, Vec3::Z, SEAM);
        let cc = at(outline(1.12 * MM, 8.0 * MM, 1.1 * MM, 8), Vec2::new(0.0, -28.0 * MM));
        b.cap(&cc, 0.0007, Vec3::Z, CAMERA_CONTROL);

        // Top edge: the two volume buttons.
        b.xf = prev_xf * Mat4::from_cols(Vec3::X.extend(0.0), (-Vec3::Z).extend(0.0), Vec3::Y.extend(0.0), Vec3::new(0.0, HALF_H, -LEAF_T * 0.5).extend(1.0));
        for x_mm in [42.65f32, 56.0] {
            let c = Vec2::new(x_mm * MM, 0.0);
            b.cap(&at(outline(5.6 * MM, 1.32 * MM, 1.3 * MM, 8), c), 0.0004, Vec3::Z, SEAM);
            b.slab(&at(outline(5.35 * MM, 1.12 * MM, 1.1 * MM, 8), c), 0.0, 0.42 * MM, 0.28 * MM, pal.frame, pal.button, pal.button);
        }

        // Bottom edge: speaker grilles.
        b.xf = prev_xf * Mat4::from_cols(Vec3::X.extend(0.0), Vec3::Z.extend(0.0), (-Vec3::Y).extend(0.0), Vec3::new(0.0, -HALF_H, -LEAF_T * 0.5).extend(1.0));
        for x0 in [31.0f32, 66.0] {
            for k in 0..4 {
                b.disc(Vec2::new((x0 + k as f32 * 1.9) * MM, 0.0), 0.5 * MM, 0.0005, Vec3::Z, 12, HOLE);
            }
        }
        b.xf = prev_xf;
    }

    // 3. The hinge. The two leaves' hinge edges meet along `x = ±sep, z = 0` on the inner side
    // and extend to `x = ±(sep + LEAF_T * sin α), z = -LEAF_T * cos α` on the outer side.
    b.xf = pose_xf;
    let fold_rad = ((180.0 - state.fold_deg.clamp(0.0, 180.0)) * 0.5).to_radians();
    let sep = FOLD_GAP * fold_rad.sin();
    if flat {
        // The Flat look keeps a simple rounded spine right across that outer span.
        let outer_x = sep + (LEAF_T - edge_r * 0.4) * fold_rad.sin();
        let outer_z = -LEAF_T * fold_rad.cos();
        let spine_rx = outer_x.max(1.6 * MM);
        // Protrudes smoothly behind the hinge when folded (making the iconic rounded titanium spine),
        // and flattens nearly flush into the seam when fully unfolded at 180°.
        let spine_rz = (LEAF_T * 0.48) * fold_rad.sin() + 0.35 * MM;
        let spine_half_h = HALF_H - 0.95 * MM;
        let end_round = 1.2 * MM;
        let spine_segs = 48usize;
        // Rounded terminal shoulders replace the old triangular caps. Each row
        // is an elliptical section; the last rows roll inward into a flat end face.
        let mut profile = Vec::new();
        for sign in [-1.0f32, 1.0] {
            for k in 0..=8 {
                let t = if sign < 0.0 { 8 - k } else { k } as f32 / 8.0;
                let angle = t * FRAC_PI_2;
                let y = sign * (spine_half_h - end_round + end_round * angle.sin());
                let inset = end_round * (1.0 - angle.cos());
                profile.push((y, inset, angle.cos(), sign * angle.sin()));
            }
        }
        let base = b.mesh.vertices.len() as u32;
        for &(y, inset, radial_n, end_n) in &profile {
            let rx = (spine_rx - inset).max(spine_rx * 0.25);
            let rz = (spine_rz - inset * 0.35).max(spine_rz * 0.25);
            for i in 0..=spine_segs {
                let a = i as f32 / spine_segs as f32 * PI;
                let (sa, ca) = a.sin_cos();
                let radial = Vec3::new(ca / rx, 0.0, -sa / rz).normalize();
                let n = (radial * radial_n + Vec3::Y * end_n).normalize();
                b.vert(Vec3::new(ca * rx, y, outer_z - sa * rz), n, hinge_f);
            }
        }
        let row = (spine_segs + 1) as u32;
        for j in 0..profile.len() as u32 - 1 {
            for i in 0..spine_segs as u32 {
                let a = base + j * row + i;
                b.tri(a, a + 1, a + row + 1);
                b.tri(a, a + row + 1, a + row);
            }
        }
        for &(y, inset, _, sign) in &[profile[0], profile[profile.len() - 1]] {
            let rx = (spine_rx - inset).max(spine_rx * 0.25);
            let rz = (spine_rz - inset * 0.35).max(spine_rz * 0.25);
            let n = Vec3::Y * sign;
            let c = b.vert(Vec3::new(0.0, y, outer_z), n, hinge_f);
            let start = b.mesh.vertices.len() as u32;
            for i in 0..=spine_segs {
                let a = i as f32 / spine_segs as f32 * PI;
                b.vert(Vec3::new(a.cos() * rx, y, outer_z - a.sin() * rz), n, hinge_f);
            }
            for i in 0..spine_segs as u32 { b.tri(c, start + i, start + i + 1); }
        }
    } else {
        // Realistic follows Apple's own model: no barrel. Open flat, the leaves' polished back
        // edges meet in a fine seam; as the Duo folds, a flat blasted cover plate rises between
        // them until, shut, it is the spine. A dark core closes the hollow under the plate and
        // shows as the gap between the leaves' rounded ends at the top and bottom.
        let (sa, ca) = fold_rad.sin_cos();
        // The spine never moves: a satin pillow standing proud of the hinge line. Shut, it shows
        // whole between the two leaves' rails; as the device opens the leaves' walls close over
        // its sides, and flat it lies wholly inside them.
        {
            // The frame's own metal, blasted. (Darker than the frame, it read near-black on the
            // deep blue; in Apple's film the shut phone's hinge side is as light as its rails.)
            let spine = Finish { kind: MAT_PBR, color: pal.frame.color, pbr: [1.0, 0.4], grain: 1.5 };
            let (hw, half_h) = (SPINE_HALF_W, HALF_H - 1.3 * MM);
            let (roll, corner) = (1.1 * MM, 1.8 * MM);
            // Its skirt ends inside the leaves at every angle: just under the display when
            // flat, just past the walls when shut.
            let skirt = SPINE_PROUD - 0.3 * MM * ca;
            let segs = 10usize;
            let n = 4 * (segs as u32 + 1);
            let mut rows: Vec<(f32, f32, f32)> = vec![(0.0, -skirt, 0.0)]; // (inset, height, lean)
            for i in 0..=8 {
                let lean = FRAC_PI_2 * i as f32 / 8.0;
                rows.push((roll * (1.0 - lean.cos()), roll * (lean.sin() - 1.0), lean));
            }
            for i in 1..=3 {
                rows.push((roll + (hw - roll) * i as f32 / 3.0, 0.0, FRAC_PI_2));
            }
            let prev_xf = b.xf;
            b.xf = pose_xf * Mat4::from_translation(Vec3::new(0.0, 0.0, -SPINE_PROUD)) * Mat4::from_rotation_y(PI);
            let base = b.mesh.vertices.len() as u32;
            for (k, &(d, z, lean)) in rows.iter().enumerate() {
                b.occ = if k == 0 { 0.35 } else { 0.0 };
                for (p, n2) in outline(hw - d, half_h - d, (corner - d).max(1e-5), segs) {
                    // The face leans a touch toward each long side, in its shading only.
                    let crown = Vec3::X * (SPINE_CROWN * p.x / hw * lean.sin());
                    b.vert(Vec3::new(p.x, p.y, z), (n2 * lean.cos()).extend(lean.sin()) + crown, spine);
                }
            }
            b.occ = 0.0;
            for k in 0..rows.len() as u32 - 1 {
                for i in 0..n {
                    let (a0, a1) = (base + k * n + i, base + k * n + (i + 1) % n);
                    b.tri(a0, a1, a1 + n);
                    b.tri(a0, a1 + n, a0 + n);
                }
            }
            b.xf = prev_xf;
        }
        // Between the leaves' rounded ends, above where the display's border strips stop, a
        // dark ribbon follows the bend a little below the surface: without it the lit screen
        // glows out through the gap at the top and bottom of the shut spine.
        for sign in [1.0f32, -1.0] {
            let base = b.mesh.vertices.len() as u32;
            let steps = 16u32;
            for i in 0..=steps {
                let s = (-1.0 + 2.0 * i as f32 / steps as f32) * 1.7 * MM;
                for y in [HALF_H - 1.25 * MM, HALF_H - 0.15 * MM] {
                    let (p, n) = inner_surface_point(s, sign * y, state.fold_deg);
                    b.vert(p - n * (1.2 * MM), n, SEAM);
                    b.vert(p - n * (1.2 * MM), -n, SEAM);
                }
            }
            for i in 0..steps {
                for face in 0..2 {
                    let a = base + i * 4 + face;
                    b.tri(a, a + 4, a + 6);
                    b.tri(a, a + 6, a + 2);
                }
            }
        }
        // Past the spine's ends the gap between the leaves is open, and flat there is a notch
        // between their rounded corners: a dark floor closes both, a little above the hinge
        // line, always wider than the gap at its depth so its long sides stay inside the leaves.
        let z = -0.12 * MM - 1.13 * MM * ca;
        let x = (sep + 1.5 * MM + 0.3 * MM * sa).min(SPINE_HALF_W - 0.4 * MM);
        let y = HALF_H - 0.6 * MM;
        for n in [-Vec3::Z, Vec3::Z] {
            let ids = [Vec3::new(-x, -y, z), Vec3::new(x, -y, z), Vec3::new(x, y, z), Vec3::new(-x, y, z)].map(|q| b.vert(q, n, SEAM));
            b.tri(ids[0], ids[1], ids[2]);
            b.tri(ids[0], ids[2], ids[3]);
        }
    }
    // Flexible top and bottom bezel strips share the OLED bend, at every fold angle.
    // The folding strips carry the leaves' borders across the hinge at the top and bottom, and
    // share the OLED's bend at every fold angle: the display's margin, then the bumper.
    let top = HALF_H - rail_front;
    let strips: &[(f32, f32, Finish)] = if flat {
        &[(HALF_H - BEZEL, top, BLACK_GLASS), (-top, -HALF_H + BEZEL, BLACK_GLASS)]
    } else {
        &[
            (HALF_H - BEZEL, HALF_H - BUMPER_W, MARGIN),
            (HALF_H - BUMPER_W, top, BUMPER),
            (-HALF_H + BUMPER_W, -HALF_H + BEZEL, MARGIN),
            (-top, -HALF_H + BUMPER_W, BUMPER),
        ]
    };
    for &(y0, y1, f) in strips {
        let base = b.mesh.vertices.len() as u32;
        let steps = 48;
        for i in 0..=steps {
            let s = -CREASE_HALF + 2.0 * CREASE_HALF * i as f32 / steps as f32;
            for y in [y0, y1] {
                let (p, n) = inner_surface_point(s, y, state.fold_deg);
                b.vert(p, n, f);
            }
        }
        for i in 0..steps {
            let a = base + i * 2;
            b.tri(a, a + 2, a + 3);
            b.tri(a, a + 3, a + 1);
        }
    }

    b.mesh
}

/// Evaluates a point `(s, y)` on the continuous inner folding OLED surface (where `s ∈ [-inner_hw, +inner_hw]`
/// is the unfolded coordinate from the hinge center and `y ∈ [-inner_hh, +inner_hh]`) in pre-pose hinge space.
/// Returns `(position, unit_normal)`.
fn inner_surface_point(s: f32, y: f32, fold_deg: f32) -> (Vec3, Vec3) {
    let fold = fold_deg.clamp(0.0, 180.0);
    let alpha = ((180.0 - fold) * 0.5).to_radians();
    let sep = FOLD_GAP * alpha.sin();
    let z_lift = OLED_LIFT;

    if alpha < 1e-4 {
        return (Vec3::new(s, y, z_lift), Vec3::Z);
    }

    // Smooth bend zone `|s| <= CREASE_HALF` joins the two flat hinged planes with C1 tangent continuity.
    let c = CREASE_HALF;
    let abs_s = s.abs();
    let sign = if s >= 0.0 { 1.0 } else { -1.0 };

    if abs_s >= c {
        let (left_xf, right_xf) = leaf_transforms(fold);
        let xf = if s >= 0.0 { right_xf } else { left_xf };
        let p = xf.transform_point3(Vec3::new(s, y, z_lift));
        let n = xf.transform_vector3(Vec3::Z).normalize_or_zero();
        return (p, n);
    }

    // Symmetric Hermite bend: exact leaf endpoints and tangents. The normal comes
    // from the actual derivative, including the narrowing of the closed hinge.
    let t = abs_s / c;
    let end_x = sep + c * alpha.cos() - z_lift * alpha.sin();
    let end_z = c * alpha.sin() + z_lift * alpha.cos();
    let end_dx = c * alpha.cos();
    let end_dz = c * alpha.sin();
    let cubic = (end_dx - end_x) * 0.5;
    let linear = end_x - cubic;
    let x = sign * (linear * t + cubic * t * t * t);
    // Feed the film into the hinge cavity as the gap narrows. A quadratic
    // alone loses almost half the film length at closure. This extra term
    // vanishes with its slope at the rails and keeps the centre above the spine.
    let feed = 0.47 * alpha.sin();
    let u = 1.0 - t * t;
    // Expand about the centre to avoid subtracting nearly equal depths
    // when the bend is tight.
    let centre_z = end_z - end_dz * (0.5 + feed);
    let z = centre_z + end_dz * t * t * (0.5 + feed * (1.0 + u));
    let dx = linear + 3.0 * cubic * t * t;
    let dz = end_dz * t * (1.0 + 4.0 * feed * u);
    let n = Vec3::new(-sign * dz, 0.0, dx).normalize();
    (Vec3::new(x, y, z), n)
}

/// Builds the continuous 7.6" inner folding OLED display mesh (smoothly curved across the hinge,
/// squircle-clipped at the 4 outer corners, UV `(0,0)` = top-left of inner video).
pub fn inner_screen(state: &DuoState) -> Mesh {
    let hw = LEAF_W - BEZEL;
    let hh = HALF_H - BEZEL;
    let corner_r = (OUTER_CORNER_R - BEZEL).max(0.01) * 1.2515;
    let pose_xf = pose_matrix(state);
    let nm = Mat3::from_mat4(pose_xf).inverse().transpose();

    // X columns: dense across the hinge crease + clean spacing across left/right halves + corners.
    let mut xs: Vec<f32> = Vec::new();
    let push_span = |xs: &mut Vec<f32>, a: f32, b: f32, steps: usize| {
        for i in 0..steps {
            xs.push(a + (b - a) * (i as f32 / steps as f32));
        }
    };
    push_span(&mut xs, -hw, -hw + corner_r, 6);
    push_span(&mut xs, -hw + corner_r, -CREASE_HALF, 4);
    push_span(&mut xs, -CREASE_HALF, CREASE_HALF, 48);
    push_span(&mut xs, CREASE_HALF, hw - corner_r, 4);
    push_span(&mut xs, hw - corner_r, hw, 6);
    xs.push(hw);

    let mut ys: Vec<f32> = Vec::new();
    push_span(&mut ys, -hh, -hh + corner_r, 6);
    push_span(&mut ys, -hh + corner_r, hh - corner_r, 4);
    push_span(&mut ys, hh - corner_r, hh, 6);
    ys.push(hh);

    // Clamp each grid vertex onto the rounded rectangle boundary so corners are crisp squircles.
    let clamp_to_rrect = |x: f32, y: f32| -> (f32, f32) {
        let ax = x.abs() - (hw - corner_r);
        let ay = y.abs() - (hh - corner_r);
        if ax > 0.0 && ay > 0.0 {
            let d = (ax.powf(2.6) + ay.powf(2.6)).powf(1.0 / 2.6);
            if d > corner_r {
                let s = corner_r / d;
                return (x.signum() * (hw - corner_r + ax * s), y.signum() * (hh - corner_r + ay * s));
            }
        }
        (x, y)
    };

    let cols = xs.len();
    let rows = ys.len();
    let mut mesh = Mesh { vertices: Vec::with_capacity(cols * rows), indices: Vec::with_capacity((cols - 1) * (rows - 1) * 6) };

    for &raw_y in &ys {
        for &raw_x in &xs {
            let (sx, sy) = clamp_to_rrect(raw_x, raw_y);
            let (p, n) = inner_surface_point(sx, sy, state.fold_deg);
            let [u, v] = rotated_uv([(sx + hw) / (2.0 * hw), (hh - sy) / (2.0 * hh)], state.inner_rotation);
            let mut vertex = Vertex::new(
                pose_xf.transform_point3(p).into(),
                (nm * n).normalize_or_zero().into(),
                [u, v],
                MAT_GLASS,
            );
            // Unrotated physical coordinates for screen_color. The content may
            // turn through 90° but neither the hinge nor the moving leaf does.
            vertex.pbr = [sx / CREASE_HALF, sx / hw];
            // Screen vertices carry no paint. Supply the height, aspect and
            // hinge clearance for reflected rays in the two panels' planes.
            vertex.color = [sy / hh, hw / hh, (FOLD_GAP - OLED_LIFT) / hw];
            mesh.vertices.push(vertex);
        }
    }

    for r in 0..(rows - 1) {
        for c in 0..(cols - 1) {
            let a = (r * cols + c) as u32;
            let b = a + 1;
            let d = ((r + 1) * cols + c) as u32;
            let e = d + 1;
            mesh.indices.extend_from_slice(&[a, b, e, a, e, d]);
        }
    }

    mesh
}

/// Rotate about the screen centre, retaining coverage throughout the transition.
fn rotated_uv(uv: [f32; 2], turns: f32) -> [f32; 2] {
    let (sin, cos) = (turns * FRAC_PI_2).sin_cos();
    let extent = cos.abs() + sin.abs();
    let x = uv[0] - 0.5;
    let y = uv[1] - 0.5;
    [0.5 + (cos * x + sin * y) / extent, 0.5 + (-sin * x + cos * y) / extent]
}

pub fn rotated_aspect(aspect: f32, turns: f32) -> f32 {
    aspect.powf(1.0 - 2.0 * turns)
}

/// Builds the 5.4" outer cover display mesh on the `-Z` face of the left leaf.
/// UV `(0,0)` is top-left when viewing the closed phone upright (hinge on the left!).
pub fn outer_screen(state: &DuoState) -> Mesh {
    let pose_xf = pose_matrix(state);
    let (left_leaf, _) = leaf_transforms(state.fold_deg);
    let xf = pose_xf * left_leaf;
    let nm = Mat3::from_mat4(xf).inverse().transpose();

    // Outer cover display sits on the -Z face of the left leaf (x ∈ [-LEAF_W + BEZEL, -BEZEL]).
    let x_min = -LEAF_W + BEZEL;
    let x_max = -BEZEL;
    let hh = HALF_H - BEZEL;
    let cx = (x_min + x_max) * 0.5;
    let hw = (x_max - x_min) * 0.5;
    let r_outer = (OUTER_CORNER_R - BEZEL).max(0.01) * 1.2515;
    let r_hinge = 3.2 * MM * 1.2515;

    // Build rounded outline with slightly tighter corners near the hinge edge (x_max) and full
    // squircle corners on the outer edge (x_min).
    let segs = 14usize;
    let radii = [r_hinge, r_outer, r_outer, r_hinge];
    let anchors = [
        Vec2::new(x_max - r_hinge, hh - r_hinge),
        Vec2::new(x_min + r_outer, hh - r_outer),
        Vec2::new(x_min + r_outer, -hh + r_outer),
        Vec2::new(x_max - r_hinge, -hh + r_hinge),
    ];
    let mut ring: Vec<Vec2> = Vec::with_capacity(4 * (segs + 1));
    for i in 0..4 {
        let a0 = i as f32 * FRAC_PI_2;
        let r = radii[i];
        let c = anchors[i];
        for s in 0..=segs {
            let a = a0 + s as f32 / segs as f32 * FRAC_PI_2;
            ring.push(c + corner_sample(a).0 * r);
        }
    }

    // Just outside the cover glass (-LEAF_T), facing -Z in leaf space (which points +Z toward camera when closed!).
    let z = -LEAF_T - 0.0014;
    let normal: [f32; 3] = (nm * (-Vec3::Z)).normalize_or_zero().into();
    // When looking at the -Z face from outside: +X in leaf space (hinge, x_max) is on the LEFT (u = 0),
    // and -X in leaf space (outer edge, x_min) is on the RIGHT (u = 1). In Tent pose, the hinge sits
    // along the top horizontal edge so UVs rotate 90° to stay upright for the viewer.
    let uv_of = |p: Vec2| -> [f32; 2] {
        rotated_uv([(x_max - p.x) / (2.0 * hw), (hh - p.y) / (2.0 * hh)], -state.outer_rotation)
    };

    let mut mesh = Mesh { vertices: Vec::with_capacity(ring.len() + 1), indices: Vec::with_capacity(ring.len() * 3) };
    mesh.vertices.push(Vertex::new(xf.transform_point3(Vec3::new(cx, 0.0, z)).into(), normal, uv_of(Vec2::new(cx, 0.0)), MAT_GLASS));
    for p in &ring {
        mesh.vertices.push(Vertex::new(xf.transform_point3(Vec3::new(p.x, p.y, z)).into(), normal, uv_of(*p), MAT_GLASS));
    }
    // How far each point is from the hinge edge, 0..1, whichever way up the picture is.
    for v in std::iter::once((cx, 0)).chain(ring.iter().enumerate().map(|(i, p)| (p.x, i + 1))) {
        mesh.vertices[v.1].pbr = [0.0, (x_max - v.0) / (2.0 * hw)];
    }
    let n = ring.len() as u32;
    for i in 0..n {
        let a = 1 + i;
        let b = 1 + (i + 1) % n;
        // Flipped winding because normal faces -Z in leaf space.
        mesh.indices.extend_from_slice(&[0, b, a]);
    }
    mesh
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detailed_meshes_remain_finite_and_consistently_wound_through_folds() {
        for pose in [DuoPose::Open, DuoPose::Book, DuoPose::Closed, DuoPose::Tabletop, DuoPose::Tent, DuoPose::OpenPortrait, DuoPose::Handheld] {
            for fold in [0.0, 1.0, 25.0, 68.0, 90.0, 108.0, 120.0, 132.0, 179.0, 180.0] {
                let state = state_at(pose, fold, &[], 0.0);
                for flat in [false, true] {
                    let mesh = body(&state, DeviceColor::Silver, true, flat);
                    for v in &mesh.vertices {
                        assert!(Vec3::from(v.pos).is_finite());
                        assert!((Vec3::from(v.normal).length() - 1.0).abs() < 1e-4);
                        assert!(v.color.iter().chain(v.pbr.iter()).all(|x| x.is_finite()));
                    }
                    for tri in mesh.indices.chunks_exact(3) {
                        let a = &mesh.vertices[tri[0] as usize];
                        let b = &mesh.vertices[tri[1] as usize];
                        let c = &mesh.vertices[tri[2] as usize];
                        let face = (Vec3::from(b.pos) - Vec3::from(a.pos)).cross(Vec3::from(c.pos) - Vec3::from(a.pos));
                        let n = Vec3::from(a.normal) + Vec3::from(b.normal) + Vec3::from(c.normal);
                        assert!(face.dot(n) >= -1e-10, "inverted triangle at {pose:?}, {fold}");
                    }
                }
            }
        }
    }

    #[test]
    fn closing_orientation_has_no_threshold_jump() {
        let a = state_at(DuoPose::Closed, 24.999, &[], 0.0);
        let b = state_at(DuoPose::Closed, 25.001, &[], 0.0);
        assert!(a.pose_rot.dot(b.pose_rot).abs() > 0.999999);
    }

    #[test]
    fn overlapping_markers_start_from_the_interrupted_pose() {
        let markers = [
            FoldMarker { at: 0.0, pose: DuoPose::Closed, fold_deg: 0.0, duration: 2.0, turned: false },
            FoldMarker { at: 1.0, pose: DuoPose::Open, fold_deg: 180.0, duration: 1.0, turned: false },
        ];
        let before = state_at(DuoPose::Open, 180.0, &markers, 0.99999);
        let after = state_at(DuoPose::Open, 180.0, &markers, 1.00001);
        assert!((before.fold_deg - after.fold_deg).abs() < 0.01);
        let end = state_at(DuoPose::Open, 180.0, &markers, 2.0);
        assert!((end.fold_deg - 180.0).abs() < 0.001);
    }

    #[test]
    fn oled_keeps_its_length_and_clears_the_spine() {
        for angle in 0..=180 {
            let point = |i: u32| inner_surface_point(CREASE_HALF * i as f32 / 96.0, 0.0, angle as f32).0;
            let length: f32 = (0..96).map(|i| point(i).distance(point(i + 1))).sum();
            assert!((length / CREASE_HALF - 1.0).abs() < 0.025, "film length at {angle}°");
            assert!(point(0).z > 0.0, "spine contact at {angle}°");
        }
    }

    #[test]
    fn interrupted_handover_continues_from_the_visible_frame_and_stops_on_time() {
        let open = FoldMarker { at: 0.0, pose: DuoPose::Open, fold_deg: 180.0, duration: 1.0, turned: false };
        for at in [0.3, 0.51, 0.82, 0.98, 1.05] {
            let close = FoldMarker { at, pose: DuoPose::Closed, fold_deg: 0.0, duration: 0.7, turned: false };
            let sample = |keys: &[FoldMarker], t| sample_at(DuoPose::Closed, 0.0, keys, t);
            let (before, light) = sample(&[open], at);
            let (after, resumed) = sample(&[close, open], at + 1e-6);
            assert!(before.pose_rot.dot(after.pose_rot).abs() > 0.999999);
            assert!(before.center_offset.distance(after.center_offset) < 1e-5);
            assert!((light.inner_lead - resumed.inner_lead).abs() < 1e-5);
            assert!((light.inner_lag - resumed.inner_lag).abs() < 1e-5);
            assert!((light.cover - resumed.cover).abs() < 1e-5);
            assert_eq!(sample(&[open, close], at + close.duration), sample(&[], 0.0));
        }
    }

    #[test]
    fn hinge_coordinates_survive_content_rotation() {
        let pose = state_at(DuoPose::Book, 120.0, &[], 0.0);
        let original = inner_screen(&pose);
        for turn in [0.25, 0.5, 0.75, 1.0] {
            let rotated = inner_screen(&DuoState { inner_rotation: turn, ..pose });
            assert!(original.vertices.iter().any(|v| v.pbr[0] < -1.0));
            assert!(original.vertices.iter().any(|v| v.pbr[0] > 1.0));
            for (a, b) in original.vertices.iter().zip(&rotated.vertices) {
                assert_eq!(a.pbr, b.pbr);
                assert_eq!(a.color, b.color);
            }
        }
    }

    #[test]
    fn bend_matches_leaf_positions_and_geometric_normals_at_every_angle() {
        for deg in 0..=180 {
            for sign in [-1.0, 1.0] {
                let edge = sign * CREASE_HALF;
                let (p, n) = inner_surface_point(edge, 0.0, deg as f32);
                let (inside, inside_n) = inner_surface_point(edge - sign * 1e-6, 0.0, deg as f32);
                assert!(p.distance(inside) < 3e-6, "seam at {deg}");
                assert!(n.dot(inside_n) > 0.9999, "normal seam at {deg}");
                for i in 1..48 {
                    let x = sign * CREASE_HALF * i as f32 / 48.0;
                    let (point, normal) = inner_surface_point(x, 0.0, deg as f32);
                    let clearance = OLED_LIFT + (point - p).dot(n);
                    assert!(clearance > 0.02 * MM, "OLED intersects its support at {deg}°");
                    let (a, _) = inner_surface_point(x - 1e-5, 0.0, deg as f32);
                    let (b, _) = inner_surface_point(x + 1e-5, 0.0, deg as f32);
                    let tangent = (b - a).normalize();
                    assert!(normal.dot(tangent).abs() < 0.003, "incorrect normal at {deg}");
                    assert!(b.x >= a.x, "fold doubles back at {deg}");
                }
            }
        }
    }

    #[test]
    fn display_orientation_is_continuous_across_transition_midpoint() {
        for pose in [DuoPose::Tabletop, DuoPose::Tent] {
            let markers = [FoldMarker { at: 0.0, pose, fold_deg: pose.default_fold_deg(), duration: 1.0, turned: false }];
            let a = state_at(DuoPose::Open, 180.0, &markers, 0.4999);
            let b = state_at(DuoPose::Open, 180.0, &markers, 0.5001);
            for (ma, mb) in [(inner_screen(&a), inner_screen(&b)), (outer_screen(&a), outer_screen(&b))] {
                for (va, vb) in ma.vertices.iter().zip(&mb.vertices) {
                    assert!(Vec2::from(va.uv).distance(Vec2::from(vb.uv)) < 0.002);
                }
            }
        }
    }

    #[test]
    fn bezel_topology_does_not_pop_at_120_degrees() {
        let meshes: Vec<_> = [119.99, 120.0, 120.01].into_iter().map(|fold|
            body(&state_at(DuoPose::Book, fold, &[], 0.0), DeviceColor::Black, true, false)
        ).collect();
        for pair in meshes.windows(2) {
            assert_eq!(pair[0].indices, pair[1].indices);
            for (a, b) in pair[0].vertices.iter().zip(&pair[1].vertices) {
                assert!(Vec3::from(a.pos).distance(Vec3::from(b.pos)) < 0.001);
            }
        }
    }

    #[test]
    fn closed_outer_screen_faces_camera_with_hinge_on_left() {
        let st = state_at(DuoPose::Closed, 0.0, &[], 0.0);
        let outer = outer_screen(&st);
        assert!(!outer.indices.is_empty());
        // Center vertex normal must point directly toward +Z (the camera).
        let n = Vec3::from(outer.vertices[0].normal);
        assert!(n.z > 0.99, "closed outer screen normal should face +Z, got {n:?}");
        // Left side of screen (u ≈ 0, hinge) must be at negative X; right side (u ≈ 1) at positive X.
        let left_v = outer.vertices.iter().min_by(|a, b| a.uv[0].partial_cmp(&b.uv[0]).unwrap()).unwrap();
        let right_v = outer.vertices.iter().max_by(|a, b| a.uv[0].partial_cmp(&b.uv[0]).unwrap()).unwrap();
        assert!(left_v.pos[0] < -0.3 && right_v.pos[0] > 0.3, "u=0 at {:?}, u=1 at {:?}", left_v.pos, right_v.pos);
    }

    #[test]
    fn open_portrait_stands_the_inner_screen_upright_and_handheld_leans_it_back() {
        let st = state_at(DuoPose::OpenPortrait, 180.0, &[], 0.0);
        assert_eq!(st.inner_rotation, 1.0);
        let inner = inner_screen(&st);
        let n = Vec3::from(inner.vertices[inner.vertices.len() / 2].normal);
        assert!(n.z > 0.99, "open-portrait inner screen should face +Z, got {n:?}");
        let span = |axis: usize| {
            let (lo, hi) = inner.vertices.iter().fold((f32::INFINITY, f32::NEG_INFINITY), |(lo, hi), v| (lo.min(v.pos[axis]), hi.max(v.pos[axis])));
            hi - lo
        };
        assert!(span(1) > span(0) * 1.3, "taller than wide: {} by {}", span(0), span(1));
        // The picture's top (v = 0) is at the top.
        let top = inner.vertices.iter().min_by(|a, b| a.uv[1].partial_cmp(&b.uv[1]).unwrap()).unwrap();
        let bottom = inner.vertices.iter().max_by(|a, b| a.uv[1].partial_cmp(&b.uv[1]).unwrap()).unwrap();
        assert!(top.pos[1] > 0.5 && bottom.pos[1] < -0.5, "v=0 at {:?}, v=1 at {:?}", top.pos, bottom.pos);

        // Handheld: both leaves face the camera's side, the upper leaning back, the lower tipped up.
        let st = state_at(DuoPose::Handheld, 120.0, &[], 0.0);
        assert_eq!(st.inner_rotation, 1.0);
        let inner = inner_screen(&st);
        let upper = inner.vertices.iter().max_by(|a, b| a.pos[1].partial_cmp(&b.pos[1]).unwrap()).unwrap();
        let lower = inner.vertices.iter().min_by(|a, b| a.pos[1].partial_cmp(&b.pos[1]).unwrap()).unwrap();
        assert!(upper.normal[2] > 0.5 && lower.normal[2] > 0.2 && lower.normal[1] > 0.5, "upper {:?}, lower {:?}", upper.normal, lower.normal);
        // A recording turned with the phone is already upright on it.
        let turned = [FoldMarker { at: 0.0, pose: DuoPose::OpenPortrait, fold_deg: 180.0, duration: 0.5, turned: true }];
        assert_eq!(state_at(DuoPose::Open, 180.0, &turned, 1.0).inner_rotation, 0.0);
        assert_eq!(DuoPose::from_name("open-portrait"), Some(DuoPose::OpenPortrait));
        assert_eq!(DuoPose::from_name("handheld"), Some(DuoPose::Handheld));
    }

    #[test]
    fn open_inner_screen_faces_camera_and_spans_full_width() {
        let st = state_at(DuoPose::Open, 180.0, &[], 0.0);
        let inner = inner_screen(&st);
        let n = Vec3::from(inner.vertices[inner.vertices.len() / 2].normal);
        assert!(n.z > 0.99, "open inner screen should face +Z, got {n:?}");
        let min_x = inner.vertices.iter().map(|v| v.pos[0]).fold(f32::INFINITY, f32::min);
        let max_x = inner.vertices.iter().map(|v| v.pos[0]).fold(f32::NEG_INFINITY, f32::max);
        let aspect = (max_x - min_x) / (2.0 * (HALF_H - BEZEL));
        assert!((aspect - INNER_ASPECT).abs() < 0.02, "inner aspect {aspect} vs {INNER_ASPECT}");
    }

    #[test]
    fn tabletop_and_tent_build_valid_centered_geometry() {
        for pose in [DuoPose::Open, DuoPose::Book, DuoPose::Closed, DuoPose::Tabletop, DuoPose::Tent, DuoPose::OpenPortrait, DuoPose::Handheld] {
            let st = state_at(pose, pose.default_fold_deg(), &[], 0.0);
            let b = body(&st, DeviceColor::Black, true, false);
            let i = inner_screen(&st);
            let o = outer_screen(&st);
            assert!(!b.indices.is_empty() && !i.indices.is_empty() && !o.indices.is_empty());
            // Outer screen in Tent pose should face forward (+Z) and slightly upward (+Y).
            if pose == DuoPose::Tent {
                let n = Vec3::from(o.vertices[0].normal);
                assert!(n.z > 0.3 && n.y > 0.3, "tent outer screen should angle up toward camera, got {n:?}");
            }
        }
    }

    #[test]
    fn fold_markers_smoothly_interpolate_between_poses() {
        let markers = vec![
            FoldMarker { at: 1.0, pose: DuoPose::Open, fold_deg: 180.0, duration: 1.0, turned: false },
            FoldMarker { at: 3.0, pose: DuoPose::Book, fold_deg: 132.0, duration: 0.8, turned: false },
        ];
        let s0 = state_at(DuoPose::Closed, 0.0, &markers, 0.5);
        assert!((s0.fold_deg - 0.0).abs() < 1e-4);
        let smid = state_at(DuoPose::Closed, 0.0, &markers, 1.5);
        assert!((smid.fold_deg - 90.0).abs() < 1.0, "mid fold should be ~90°, got {}", smid.fold_deg);
        let s1 = state_at(DuoPose::Closed, 0.0, &markers, 2.2);
        assert!((s1.fold_deg - 180.0).abs() < 1e-4);
        let s2 = state_at(DuoPose::Closed, 0.0, &markers, 4.0);
        assert!((s2.fold_deg - 132.0).abs() < 1e-4);
    }

    #[test]
    fn a_fold_hands_over_from_one_screen_to_the_other() {
        let open = FoldMarker { at: 1.0, pose: DuoPose::Open, fold_deg: 180.0, duration: 0.8, turned: false };
        let shut = FoldMarker { at: 5.0, pose: DuoPose::Closed, fold_deg: 0.0, duration: 0.8, turned: false };
        let markers = [open, shut];
        let at = |t: f64| screens_at(DuoPose::Closed, 0.0, &markers, t);
        // Shut: the cover's lit, the inner display off.
        assert_eq!(at(0.5), DuoScreens { inner_lead: 1.0, inner_lag: 1.0, cover: 0.0 });
        // Opening: both stay lit through the turn. The cover softens as it turns away, the half
        // that stays put is sharp, the half swinging in arrives soft.
        assert!(at(1.3).cover > 0.2 && at(1.3).cover < 0.7);
        let mid = at(1.4);
        assert!(mid.inner_lag == 0.0 && mid.inner_lead > 0.3 && mid.inner_lead < 0.9 && mid.cover < 1.0);
        assert_eq!(at(3.0), DuoScreens { inner_lead: 0.0, inner_lag: 0.0, cover: 1.0 });
        // Shutting: the half that swings over softens, the other stays lit until it's covered,
        // and the cover comes round lit.
        assert!(at(5.3).inner_lead > 0.3 && at(5.3).inner_lead < 0.9 && at(5.3).inner_lag == 0.0);
        assert!(at(5.6).cover < 0.7 && at(5.6).cover > 0.1 && at(5.6).inner_lag < 1.0);
        assert_eq!(at(6.5), DuoScreens { inner_lead: 1.0, inner_lag: 1.0, cover: 0.0 });
        // Nothing jumps: a frame apart is never far apart.
        let mut t = 0.0;
        while t < 7.0 {
            let (a, b) = (at(t), at(t + 1.0 / 60.0));
            assert!((a.inner_lead - b.inner_lead).abs() < 0.2 && (a.inner_lag - b.inner_lag).abs() < 0.2 && (a.cover - b.cover).abs() < 0.2, "{t}");
            t += 1.0 / 60.0;
        }
        // A fold between two open poses changes nothing, and a pose at rest is as it was.
        let book = [FoldMarker { at: 1.0, pose: DuoPose::Book, fold_deg: 110.0, duration: 0.8, turned: false }];
        assert_eq!(screens_at(DuoPose::Open, 180.0, &book, 1.4).inner_lead, 0.0);
        assert_eq!(screens_at(DuoPose::Tent, DuoPose::Tent.default_fold_deg(), &[], 0.0), DuoScreens { inner_lead: 1.0, inner_lag: 1.0, cover: 0.0 });
    }

    #[test]
    fn hinge_shade_follows_the_angle() {
        let at = |pose: DuoPose, fold: f32| {
            let (state, screens) = sample_at(pose, fold, &[], 0.0);
            hinge_shade(&state, screens)
        };
        // Flat, the inner display is clear; shut, the cover is.
        let (open, shade) = at(DuoPose::Open, 180.0);
        assert!(shade.inner.abs() < 1e-4 && open.inner_lead == 0.0 && open.inner_lag == 0.0);
        let (shut, shade) = at(DuoPose::Closed, 0.0);
        assert!(shade.cover.abs() < 1e-4 && shut.cover == 0.0);
        // It comes in steadily with the angle, held still at any of them, and never jumps.
        let mut last = at(DuoPose::Book, 180.0);
        for step in 1..=360 {
            let now = at(DuoPose::Book, 180.0 - step as f32 * 0.5);
            assert!(now.1.inner >= last.1.inner && now.1.cover <= last.1.cover, "{step}");
            assert!((now.1.inner - last.1.inner).abs() < 0.05 && (now.1.cover - last.1.cover).abs() < 0.05, "{step}");
            last = now;
        }
        // Laid across the hinge each half is a screen to read: no shade, and lit as it was.
        for pose in [DuoPose::Tabletop, DuoPose::Handheld, DuoPose::Tent] {
            let (state, screens) = sample_at(pose, pose.default_fold_deg(), &[], 0.0);
            let (now, shade) = hinge_shade(&state, screens);
            assert_eq!(now, screens);
            assert_eq!(shade, HingeShade { inner: 0.0, cover: 0.0 });
        }
    }
}
