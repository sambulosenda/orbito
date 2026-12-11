//! Procedural watch, for a recording of a watch's screen, built to the proportions of a 46 mm
//! one: a rounded aluminium case with black glass over its whole front, a crown and a side
//! button on its right, speaker slots on its left and a dark crystal on its back; on a band
//! fastened in a loop behind it, as a watch stands with no wrist in it.
//!
//! `DeviceSize::WatchUltra` is the larger, squarer one (49 mm): a titanium case with flat sides,
//! a flat crystal standing proud in a raised lip, a guard round its crown and side button, and
//! an orange action button on its left.
//!
//! The device is the watch with its band: the loop's top and bottom are the device's (`half_h`
//! is 1), and the case sits at its middle, `CASE` tall. So the body's outline, as the rest of the
//! engine has it (its framing, its shadow), is the whole watch's, and the screen is a smaller
//! share of it than a phone's.

use crate::laptop::{slab, vertex, Part};
use crate::mesh::{outline, squircle_outline, DeviceColor, DeviceSize, Mesh, PhoneDims, MAT_GLASS, MAT_PBR};
use glam::{Mat4, Vec2, Vec3};

/// The case's half height, the band's loop being 1.
/// (Two thirds of it, about: the loop stands well over the case top and bottom, so there's
/// daylight through it either side of the case when the watch turns. At 0.78 the band was a
/// tube close behind the case.)
const CASE: f32 = 0.70;
/// The band: its thickness, and how far back its loop reaches behind the case.
const BAND_T: f32 = 2.6 * 2.0 * CASE / 46.0;
const LOOP_DEPTH: f32 = 0.86;
/// How round the loop is: 1 an ellipse, less squarer.
const LOOP_ROUND: f32 = 0.9;

/// One watch's measures, in world units.
#[derive(Clone, Copy)]
struct Spec {
    /// A millimetre: the case is 46 mm tall (the larger one 49).
    mm: f32,
    /// From the screen's edge to the case's.
    bezel: f32,
    half_depth: f32,
    corner: f32,
    screen_corner: f32,
    /// How far the crystal stands proud of the case's front (the larger one's flat crystal).
    proud: f32,
    ultra: bool,
}

impl Spec {
    /// The radius of the front edge's curve: on the smaller watch most of the case's depth, so
    /// the glass is domed and the screen's own edge comes down over it; on the larger a chamfer.
    fn front_edge(&self) -> f32 {
        if self.ultra { 1.1 * self.mm } else { self.half_depth * 0.92 }
    }

    /// How far below the front's flat the glass is, `inset` in from the case's edge, and how
    /// far its normal leans outward there.
    fn dome(&self, inset: f32) -> (f32, f32) {
        let e = self.front_edge();
        if self.ultra || inset >= e {
            return (0.0, 0.0);
        }
        let x = e - inset;
        (e - (e * e - x * x).max(0.0).sqrt(), x / e)
    }
}

fn spec(model: DeviceSize) -> Spec {
    if model == DeviceSize::WatchUltra {
        let mm = 2.0 * CASE / 49.0;
        Spec { mm, bezel: 4.3 * mm, half_depth: 6.0 * mm, corner: 13.0 * mm, screen_corner: 8.4 * mm, proud: 0.55 * mm, ultra: true }
    } else {
        let mm = 2.0 * CASE / 46.0;
        // 9.7 mm thick.
        Spec { mm, bezel: 3.0 * mm, half_depth: 4.85 * mm, corner: 12.0 * mm, screen_corner: 8.6 * mm, proud: 0.0, ultra: false }
    }
}

/// A watch (`model` says which) whose screen has `screen_aspect` (width / height).
pub fn dims(screen_aspect: f32, model: DeviceSize) -> PhoneDims {
    let k = spec(model);
    let screen_half_h = CASE - k.bezel;
    let screen_half_w = screen_aspect.max(0.3) * screen_half_h;
    let half_w = screen_half_w + k.bezel;
    // The outline the engine knows is the whole watch's, band and all: a tall lozenge. The
    // screen's own corner is what's left of it inside `screen_inset` (see `screen_corner_r`).
    let corner_r = half_w * 0.75;
    let screen_corner = k.screen_corner.min(screen_half_w * 0.9);
    PhoneDims {
        half_w,
        half_h: 1.0,
        corner_r,
        half_depth: k.half_depth,
        edge_r: 3.0 * k.mm,
        screen_inset: corner_r - screen_corner,
        screen: Vec2::new(screen_half_w, screen_half_h),
        screen_z: k.half_depth + k.proud + 0.0008,
        flat: false,
        hardware_scale: 1.0,
        model,
        base: None,
        centre_y: 0.0,
    }
}

/// The flat look: the case alone as a thin slab, no band and nothing on it.
pub fn flat_dims(screen_aspect: f32, model: DeviceSize) -> PhoneDims {
    let screen_inset = 0.07;
    let screen_half_h = 1.0 - screen_inset;
    let screen_half_w = screen_aspect.max(0.3) * screen_half_h;
    let half_w = screen_half_w + screen_inset;
    let half_depth = 0.008;
    PhoneDims {
        half_w,
        half_h: 1.0,
        corner_r: half_w * 0.52,
        half_depth,
        edge_r: 0.004,
        screen_inset,
        screen: Vec2::new(screen_half_w, screen_half_h),
        screen_z: half_depth + 0.0008,
        flat: true,
        hardware_scale: 1.0,
        model,
        base: None,
        centre_y: 0.0,
    }
}

/// The case's half width and height.
pub fn case_half(d: &PhoneDims) -> Vec2 {
    d.screen + Vec2::splat(spec(d.model).bezel)
}

/// The case's metal and the band, by finish.
fn finish(color: DeviceColor, ultra: bool) -> (Part, Part) {
    let color = color.nearest_apple();
    let (mut metal, mut rough, band): ([f32; 3], f32, [f32; 3]) = match color {
        DeviceColor::Silver => ([0.56, 0.565, 0.58], 0.38, [0.115, 0.15, 0.21]),
        // Jet black: glossy, but not a mirror. (At a mirror's finish its edge caught the studio
        // as a white hairline all the way round, an outline drawn on the watch.)
        // (Its band is slate, a tone up from the case: black on black, watch and band were one
        // dark shape.)
        DeviceColor::Black => ([0.026, 0.027, 0.03], 0.3, [0.031, 0.038, 0.042]),
        DeviceColor::Blue => ([0.05, 0.075, 0.15], 0.36, [0.035, 0.06, 0.13]),
        // Natural titanium with an orange band.
        DeviceColor::Orange => ([0.50, 0.47, 0.43], 0.34, [0.80, 0.22, 0.04]),
        // Rose gold with a plum band.
        DeviceColor::Burgundy => ([0.62, 0.42, 0.36], 0.36, [0.16, 0.02, 0.04]),
        DeviceColor::Glacier => ([0.56, 0.565, 0.58], 0.38, [0.36, 0.48, 0.62]),
        // (`nearest_apple` leaves none of the others.)
        _ => ([0.56, 0.565, 0.58], 0.38, [0.115, 0.15, 0.21]),
    };
    if ultra {
        // Titanium: natural, or black.
        (metal, rough) = if color == DeviceColor::Black { ([0.045, 0.045, 0.05], 0.3) } else { ([0.50, 0.47, 0.43], 0.34) };
    }
    ((MAT_PBR, metal, [0.9, rough]), (MAT_PBR, band, [0.0, 0.56]))
}

/// Turns each triangle added since `from` to face the way its vertices' normals say.
fn orient(mesh: &mut Mesh, from: usize) {
    for t in mesh.indices[from..].chunks_mut(3) {
        let [a, b, c] = [t[0], t[1], t[2]].map(|i| &mesh.vertices[i as usize]);
        let (pa, pb, pc) = (Vec3::from(a.pos), Vec3::from(b.pos), Vec3::from(c.pos));
        let n = Vec3::from(a.normal) + Vec3::from(b.normal) + Vec3::from(c.normal);
        if (pb - pa).cross(pc - pa).dot(n) < 0.0 {
            t.swap(1, 2);
        }
    }
}

/// Joins `rows` of `n` vertices each, added from `base` on, into a skin; `closed` joins each
/// row's end to its start.
fn skin(mesh: &mut Mesh, base: u32, rows: u32, n: u32, closed: bool) {
    for j in 0..rows.saturating_sub(1) {
        for i in 0..if closed { n } else { n - 1 } {
            let a = base + j * n + i;
            let b = base + j * n + (i + 1) % n;
            mesh.indices.extend_from_slice(&[a, b, b + n, a, b + n, a + n]);
        }
    }
}

/// A turned part round the local z axis of `xf`: `profile` is its rows (radius, z, the normal's
/// outward and z parts, and whether the row is knurled: cut with `KNURLS` grooves `knurl` deep,
/// their floors in shadow).
fn lathe(mesh: &mut Mesh, xf: Mat4, profile: &[(f32, f32, f32, f32, bool)], part: Part, knurl: f32) {
    let segs = 4 * KNURLS;
    let (base, from) = (mesh.vertices.len() as u32, mesh.indices.len());
    for &(r, z, nr, nz, knurled) in profile {
        for i in 0..segs {
            let a = i as f32 / segs as f32 * std::f32::consts::TAU;
            let d = Vec3::new(a.cos(), a.sin(), 0.0);
            let groove = knurled && i % 4 >= 2;
            let r = if groove { r - knurl } else { r };
            let mut v = vertex(xf.transform_point3(d * r + Vec3::Z * z), xf.transform_vector3(d * nr + Vec3::Z * nz), part);
            if groove {
                v.uv[0] = 0.55;
            }
            mesh.vertices.push(v);
        }
    }
    skin(mesh, base, profile.len() as u32, segs, true);
    orient(mesh, from);
}
const KNURLS: u32 = 26;

/// A flat disc or ring facing the local z of `xf`, from radius `r0` out to `r1`.
fn disc(mesh: &mut Mesh, xf: Mat4, r0: f32, r1: f32, part: Part) {
    lathe(mesh, xf, &[(r0, 0.0, 0.0, 1.0, false), (r1, 0.0, 0.0, 1.0, false)], part, 0.0);
}

/// The band's loop in the device's y and z at `angle` (0 at the case's front, a quarter turn at
/// the loop's top, half a turn at its back): nearly a circle, as a fastened band with no wrist in
/// it is, so it leaves the case leaning back. (Squarer and shallower, it was a cuff the case's
/// own depth behind it.)
fn loop_point(angle: f32, centre_z: f32) -> Vec2 {
    let (s, c) = angle.sin_cos();
    let bend = |v: f32| v.abs().powf(LOOP_ROUND).copysign(v);
    Vec2::new((1.0 - BAND_T / 2.0) * bend(s), centre_z + LOOP_DEPTH * bend(c))
}

/// Where the band leaves the case (the loop's angle there) and the loop's middle, front to back.
fn loop_lug(d: &PhoneDims) -> (f32, f32) {
    let k = spec(d.model);
    let lug_y = case_half(d).y - 3.0 * k.mm;
    let lug = (lug_y / (1.0 - BAND_T / 2.0)).clamp(0.0, 1.0).powf(1.0 / LOOP_ROUND).asin();
    (lug, -0.25 * k.half_depth - loop_point(lug, 0.0).y)
}

/// The band's loop behind the case, as points round it (x, y, z), for keeping the whole watch in
/// the frame as it turns: it reaches well behind the case, where the device's own depth doesn't.
/// None in the flat look, which has no band.
pub fn loop_reach(d: &PhoneDims) -> Vec<Vec3> {
    if d.flat {
        return Vec::new();
    }
    let (lug, centre_z) = loop_lug(d);
    let half_w = case_half(d).x * 0.6;
    (0..=16)
        .flat_map(|i| {
            let p = loop_point(lug + i as f32 / 16.0 * (std::f32::consts::TAU - 2.0 * lug), centre_z);
            [Vec3::new(half_w, p.x, p.y), Vec3::new(-half_w, p.x, p.y)]
        })
        .collect()
}

/// The screen: flat over the middle of the glass, and on the smaller watch following the
/// glass down where its dome begins, so the picture's edge bends away with it and catches the
/// light as the glass does. UV (0,0) is the top-left of the video frame.
pub fn screen(d: &PhoneDims) -> Mesh {
    let k = spec(d.model);
    let sh = d.screen_half();
    let r = d.screen_corner_r();
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    // Rings from the screen's edge in to where the glass is flat, then one across the middle.
    let curved = (k.front_edge() - k.bezel).max(0.0);
    let rings = if curved > 0.0 { 6 } else { 1 };
    let glass: Part = (MAT_GLASS, [0.0; 3], [0.0; 2]);
    let uv = |p: Vec2| [(p.x + sh.x) / (2.0 * sh.x), 1.0 - (p.y + sh.y) / (2.0 * sh.y)];
    let base = mesh.vertices.len() as u32;
    let mut n = 0u32;
    for j in 0..rings {
        let t = if rings > 1 { curved * j as f32 / (rings - 1) as f32 } else { 0.0 };
        let (drop, lean) = k.dome(k.bezel + t);
        let ring = squircle_outline(sh.x - t, sh.y - t, (r - t).max(0.002), 64);
        n = ring.len() as u32;
        for (p, out) in &ring {
            let mut v = vertex(Vec3::new(p.x, p.y, d.screen_z - drop), Vec3::new(out.x * lean, out.y * lean, (1.0 - lean * lean).max(0.0).sqrt()), glass);
            v.uv = uv(*p);
            mesh.vertices.push(v);
        }
    }
    skin(&mut mesh, base, rings, n, true);
    let centre = mesh.vertices.len() as u32;
    let mut v = vertex(Vec3::new(0.0, 0.0, d.screen_z), Vec3::Z, glass);
    v.uv = uv(Vec2::ZERO);
    mesh.vertices.push(v);
    let last = base + (rings - 1) * n;
    for i in 0..n {
        mesh.indices.extend_from_slice(&[centre, last + i, last + (i + 1) % n]);
    }
    orient(&mut mesh, 0);
    mesh
}

/// The case with its glass, crown, side button, speaker slots and back crystal, and the band.
pub fn body(d: &PhoneDims, color: DeviceColor) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let half = case_half(d);
    let k = spec(d.model);
    let (mm, ultra) = (k.mm, k.ultra);
    let (metal, band) = finish(color, ultra);
    let glass: Part = (MAT_GLASS, [0.0; 3], [0.0; 2]);
    let hd = k.half_depth;

    // The case: a pebble, rounder at the back than the front, the glass coming down over the
    // front's curve to meet the metal part way round it.
    let ring = squircle_outline(half.x, half.y, k.corner.min(half.x * 0.8), 24);
    // (The larger one: flat sides, a tight chamfer front and back, a flat lip round the front
    // and the crystal standing proud inside it.)
    let (eb, ef) = (if ultra { hd * 0.55 } else { hd * 0.9 }, k.front_edge());
    let seam = 30f32.to_radians();
    let mut profile: Vec<(f32, f32, f32, f32, Part)> = Vec::new();
    for k in 0..=10 {
        let phi = -std::f32::consts::FRAC_PI_2 + k as f32 / 10.0 * std::f32::consts::FRAC_PI_2;
        profile.push((eb - eb * phi.cos(), -hd + eb + eb * phi.sin(), phi.cos(), phi.sin(), metal));
    }
    let arc = |phi: f32, part: Part| (ef - ef * phi.cos(), hd - ef + ef * phi.sin(), phi.cos(), phi.sin(), part);
    // Where the front's flat begins: its inset from the case's edge and its height.
    let (mut front_inset, mut front_z) = (ef, hd);
    if ultra {
        for k in 0..=6 {
            profile.push(arc(k as f32 / 6.0 * std::f32::consts::FRAC_PI_2, metal));
        }
        let lip = ef + 1.5 * mm;
        profile.push((ef, hd, 0.0, 1.0, metal));
        profile.push((lip, hd, 0.0, 1.0, metal));
        profile.push((lip, hd, 1.0, 0.0, glass));
        profile.push((lip, hd + k.proud * 0.6, 1.0, 0.0, glass));
        profile.push((lip + k.proud * 0.4, hd + k.proud, 0.6, 0.8, glass));
        (front_inset, front_z) = (lip + k.proud * 0.4, hd + k.proud);
    } else {
        for k in 0..=4 {
            profile.push(arc(k as f32 / 4.0 * seam, metal));
        }
        for k in 0..=8 {
            profile.push(arc(seam + k as f32 / 8.0 * (std::f32::consts::FRAC_PI_2 - seam), glass));
        }
    }
    let (base, from) = (mesh.vertices.len() as u32, mesh.indices.len());
    for (inset, z, nxy, nz, part) in &profile {
        for (p, n) in &ring {
            let pos = *p - *n * *inset;
            mesh.vertices.push(vertex(Vec3::new(pos.x, pos.y, *z), Vec3::new(n.x * nxy, n.y * nxy, *nz), *part));
        }
    }
    skin(&mut mesh, base, profile.len() as u32, ring.len() as u32, true);
    for (z, inset, normal, part) in [(front_z, front_inset, Vec3::Z, glass), (-hd, eb, -Vec3::Z, metal)] {
        let c = mesh.vertices.len() as u32;
        mesh.vertices.push(vertex(Vec3::new(0.0, 0.0, z), normal, part));
        for (p, n) in &ring {
            let pos = *p - *n * inset;
            mesh.vertices.push(vertex(Vec3::new(pos.x, pos.y, z), normal, part));
        }
        let m = ring.len() as u32;
        for i in 0..m {
            mesh.indices.extend_from_slice(&[c, c + 1 + i, c + 1 + (i + 1) % m]);
        }
    }
    orient(&mut mesh, from);
    // Blasted aluminium's fine grain (a polished black case has none).
    if ultra || color != DeviceColor::Black {
        for v in &mut mesh.vertices {
            if v.material == MAT_PBR {
                v.uv[1] = 0.5;
            }
        }
    }

    // The back: a low dark crystal dome in a polished ring, the sensors' windows under it.
    let crystal: Part = (MAT_PBR, [0.015, 0.015, 0.02], [0.0, 0.08]);
    let (cr, ch) = ((15.0 * mm).min(half.x * 0.78), 1.3 * mm);
    let dome: Vec<(f32, f32, f32, f32, bool)> = (0..=8)
        .map(|k| {
            let u = k as f32 / 8.0;
            (cr * u, ch * (1.0 - u * u), 2.0 * ch * u / cr, 1.0, false)
        })
        .collect();
    // Its local z is the device's back.
    let back = |x: f32, y: f32, out: f32| {
        Mat4::from_cols(Vec3::X.extend(0.0), (-Vec3::Y).extend(0.0), (-Vec3::Z).extend(0.0), Vec3::new(x, y, -hd - out).extend(1.0))
    };
    lathe(&mut mesh, back(0.0, 0.0, 0.0), &dome, crystal, 0.0);
    let polished: Part = (MAT_PBR, metal.1, [1.0, 0.1]);
    disc(&mut mesh, back(0.0, 0.0, 0.0004), cr, cr + 1.1 * mm, polished);
    let window: Part = (MAT_PBR, [0.03, 0.10, 0.06], [0.0, 0.1]);
    let lens: Part = (MAT_PBR, [0.13, 0.13, 0.14], [0.8, 0.2]);
    for (x, y) in [(-4.6f32, 4.6f32), (4.6, 4.6), (-4.6, -4.6), (4.6, -4.6)] {
        let u2 = (x * x + y * y) * mm * mm / (cr * cr);
        disc(&mut mesh, back(x * mm, y * mm, ch * (1.0 - u2) + 0.0005), 0.0, 2.3 * mm, window);
    }
    disc(&mut mesh, back(0.0, 0.0, ch + 0.0005), 0.0, 2.8 * mm, lens);
    disc(&mut mesh, back(0.0, 0.0, ch + 0.0003), 7.6 * mm, 8.3 * mm, lens);

    // What's on the right side, facing +x: local x up the case, y toward its front.
    let right = |y: f32, out: f32| Mat4::from_cols(Vec3::Y.extend(0.0), Vec3::Z.extend(0.0), Vec3::X.extend(0.0), Vec3::new(half.x + out, y, 0.0).extend(1.0));
    let knob: Part = (MAT_PBR, metal.1, [0.9, (metal.2[1] * 0.8).max(0.1)]);
    let orange: Part = (MAT_PBR, [0.85, 0.24, 0.03], [0.3, 0.38]);
    // The larger one's guard: a block standing out from the side round the crown and the button.
    let stand = if ultra { 2.1 * mm } else { 0.0 };
    if ultra {
        slab(&mut mesh, Vec2::new(12.5 * mm, hd * 0.74), 3.2 * mm, (stand + 1.0 * mm) / 2.0, 0.6 * mm, right(0.5 * mm, (stand - 1.0 * mm) / 2.0), metal, metal, metal);
    }
    // The crown: a short knurled cylinder with a bevelled face, its foot inside the case; on
    // its face a fine ring (orange on the larger one).
    let (rc, len, bevel) = if ultra { (3.7 * mm, 2.9 * mm, 0.5 * mm) } else { (3.85 * mm, 2.4 * mm, 0.5 * mm) };
    let crown_y = if ultra { 6.2 * mm } else { 7.0 * mm };
    let crown = [
        (rc, -1.5 * mm, 1.0, 0.0, false),
        (rc, 0.35 * mm, 1.0, 0.0, false),
        (rc, 0.35 * mm, 1.0, 0.0, true),
        (rc, len - bevel, 1.0, 0.0, true),
        (rc, len - bevel, 1.0, 0.0, false),
        (rc - bevel, len, 0.7, 0.7, false),
        (rc - bevel, len, 0.0, 1.0, false),
        (0.0, len, 0.0, 1.0, false),
    ];
    lathe(&mut mesh, right(crown_y, stand), &crown, knob, 0.22 * mm);
    let ring: Part = if ultra { orange } else { (MAT_PBR, [metal.1[0] * 0.35, metal.1[1] * 0.35, metal.1[2] * 0.36], [0.9, 0.3]) };
    disc(&mut mesh, right(crown_y, stand + len + 0.0003), rc * 0.5, rc * 0.64, ring);
    // The side button: a long pill, nearly flush, in a hairline seam.
    let seam: Part = (MAT_PBR, [0.01, 0.01, 0.012], [0.0, 0.7]);
    let button_y = if ultra { -6.4 * mm } else { -7.5 * mm };
    slab(&mut mesh, Vec2::new(5.75 * mm, 2.25 * mm), 2.25 * mm, 0.0003, 0.0001, right(button_y, stand), seam, seam, seam);
    slab(&mut mesh, Vec2::new(5.5 * mm, 2.0 * mm), 2.0 * mm, 0.45 * mm, 0.2 * mm, right(button_y, stand), knob, knob, knob);
    // The microphone, between them.
    let hole: Part = (MAT_PBR, [0.006, 0.006, 0.007], [0.0, 0.8]);
    disc(&mut mesh, right(0.4 * mm, stand + 0.0003), 0.0, 0.45 * mm, hole);
    // On the left, facing -x: the speaker slots, and on the larger one the action button.
    let left = |y: f32, out: f32| Mat4::from_cols(Vec3::Y.extend(0.0), (-Vec3::Z).extend(0.0), (-Vec3::X).extend(0.0), Vec3::new(-half.x - out, y, 0.0).extend(1.0));
    for y in if ultra { [-5.5f32, -11.0] } else { [3.5f32, -6.0] } {
        slab(&mut mesh, Vec2::new(if ultra { 2.4 } else { 3.6 } * mm, 0.55 * mm), 0.55 * mm, 0.0003, 0.0001, left(y * mm, 0.0002), hole, hole, hole);
    }
    if ultra {
        slab(&mut mesh, Vec2::new(6.6 * mm, 2.6 * mm), 2.6 * mm, 0.0003, 0.0001, left(6.0 * mm, 0.0), seam, seam, seam);
        slab(&mut mesh, Vec2::new(6.3 * mm, 2.3 * mm), 2.3 * mm, 0.5 * mm, 0.25 * mm, left(6.0 * mm, 0.0), orange, orange, orange);
    }

    // The band: one strip from the case's top round the back of the loop to its bottom, its
    // ends inside the case. Where it leaves the case it's a little behind the case's middle,
    // and as wide as the case lets it be; it narrows over the first centimetre. It's shaded as
    // it stands (the shader's baked shadow): darker inside the loop, toward its back, and
    // where it goes into the case.
    let (lug, centre_z) = loop_lug(d);
    let centre = Vec2::new(0.0, centre_z);
    let section = outline(1.0, BAND_T / 2.0, BAND_T * 0.46, 6);
    // Enough steps that the loop's turn is a curve at 4K, not a run of flats. (The larger one's
    // band is ribbed across, which takes a few more.)
    let steps = if ultra { 560u32 } else { 512 };
    let rib = 3.4 * mm;
    let angle = |k: f32| lug + k / steps as f32 * (std::f32::consts::TAU - 2.0 * lug);
    let frame = |a: f32| {
        let p = loop_point(a, centre_z);
        let t = (loop_point(a + 0.004, centre_z) - loop_point(a - 0.004, centre_z)).normalize_or(Vec2::X);
        // Outward from the loop: the tangent turned a quarter, whichever way points out.
        let n = Vec2::new(-t.y, t.x);
        let n = if n.dot(p - centre) < 0.0 { -n } else { n };
        (p, Vec3::new(0.0, n.x, n.y))
    };
    let (base, from) = (mesh.vertices.len() as u32, mesh.indices.len());
    let front_z = loop_point(lug, centre_z).y;
    let mut along = 0.0f32;
    let mut lengths = Vec::with_capacity(steps as usize + 1);
    for k in 0..=steps {
        if k > 0 {
            along += (loop_point(angle(k as f32), centre_z) - loop_point(angle(k as f32 - 1.0), centre_z)).length();
        }
        lengths.push(along);
    }
    for k in 0..=steps {
        let (p, out) = frame(angle(k as f32));
        // From the nearer lug, along the band.
        let from_lug = lengths[k as usize].min(along - lengths[k as usize]);
        let flare = (-from_lug / (7.0 * mm)).exp();
        // (A 24 mm band on a 39.5 mm case: at seven tenths of the case all the way round, the
        // loop was a cuff.)
        let half_w = half.x * (0.60 + 0.22 * flare);
        let behind = ((front_z - p.y) / (2.0 * LOOP_DEPTH)).clamp(0.0, 1.0);
        // The ribs: the outer face rises and falls along the band, their valleys in shadow;
        // none in the first few millimetres, where the band goes into the case.
        let wave = 0.5 - 0.5 * (from_lug / rib * std::f32::consts::TAU).cos();
        let ribbed = if ultra { ((from_lug - 4.0 * mm) / (3.0 * mm)).clamp(0.0, 1.0) } else { 0.0 };
        for (q, n) in &section {
            let x = q.x.signum() * (half_w - (1.0 - q.x.abs()));
            let outer = n.y > 0.3;
            let lift = if outer { 0.75 * mm * ribbed * wave } else { 0.0 };
            let mut v = vertex(Vec3::new(x, p.x, p.y) + out * (q.y + lift), Vec3::X * n.x + out * n.y, band);
            // Inside the loop: the back of it faces the light past the case and is the band's
            // palest part; under the arch at the top and over the one at the bottom it's in
            // the band's own shade. (Darkest at the back, the loop read as a solid tube.)
            let inner_face = n.y < -0.3;
            let inside = if inner_face { 0.1 + 0.5 * (1.0 - (-out.z).clamp(0.0, 1.0)).powf(1.5) } else { 0.0 };
            let behind = if inner_face { 0.0 } else { behind };
            let valley = if outer { 0.4 * ribbed * (1.0 - wave) } else { 0.0 };
            v.uv[0] = (0.3 * behind + inside + valley + 0.3 * (-from_lug / (2.5 * mm)).exp()).min(0.85);
            // Over the top of the loop the band's outside faces the studio's top light, which
            // the key light's shading alone leaves as dark as its underside.
            if outer {
                let top = 1.0 + 0.55 * out.y.max(0.0);
                v.color = [v.color[0] * top, v.color[1] * top, v.color[2] * top];
            }
            mesh.vertices.push(v);
        }
    }
    skin(&mut mesh, base, steps + 1, section.len() as u32, true);
    orient(&mut mesh, from);
    // At the back of the loop, where it fastens: the pin, and the holes it could go in.
    let on_band = |a: f32, lift: f32| {
        let (p, out) = frame(a);
        Mat4::from_cols(Vec3::X.extend(0.0), out.cross(Vec3::X).extend(0.0), out.extend(0.0), (Vec3::new(0.0, p.x, p.y) + out * (BAND_T / 2.0 + lift)).extend(1.0))
    };
    let pi = std::f32::consts::PI;
    let stud: Vec<(f32, f32, f32, f32, bool)> = (0..=5)
        .map(|k| {
            let u = k as f32 / 5.0;
            (2.6 * mm * u, 0.8 * mm * (1.0 - u * u), 0.6 * u, 1.0, false)
        })
        .collect();
    if ultra {
        return mesh;
    }
    // The pin: a small domed head outside, the brightest thing on the band.
    // (Satin, not mirror: a mirror shows the dark studio and the pin went black.)
    let steel: Part = (MAT_PBR, [0.74, 0.75, 0.77], [0.55, 0.45]);
    lathe(&mut mesh, on_band(pi + 0.16, 0.0), &stud, steel, 0.0);
    // And its foot, a flat steel disc on the band's inside: what shows through the loop from
    // the front when the watch turns.
    let (p, out) = frame(pi + 0.16);
    let inner = Mat4::from_cols(Vec3::X.extend(0.0), Vec3::X.cross(out).extend(0.0), (-out).extend(0.0), (Vec3::new(0.0, p.x, p.y) - out * (BAND_T / 2.0 + 0.0006)).extend(1.0));
    // (Standing 0.5 mm off it: the band curves, and a disc flat against it was buried top and
    // bottom, a bar.)
    let (fr, fh) = (4.6 * mm, 0.5 * mm);
    lathe(&mut mesh, inner, &[(0.0, fh, 0.0, 1.0, false), (fr, fh, 0.0, 1.0, false), (fr, fh, 1.0, 0.0, false), (fr, -fh, 1.0, 0.0, false)], steel, 0.0);
    let punched: Part = (MAT_PBR, [band.1[0] * 0.12, band.1[1] * 0.12, band.1[2] * 0.12], [0.0, 0.8]);
    for k in 1..=5 {
        disc(&mut mesh, on_band(pi + 0.16 + 0.13 + 0.085 * k as f32, 0.0003), 0.0, 1.0 * mm, punched);
    }
    mesh
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_larger_watch_is_squarer_thicker_and_guards_its_crown() {
        let (d, u) = (dims(416.0 / 496.0, DeviceSize::Watch), dims(410.0 / 502.0, DeviceSize::WatchUltra));
        assert_eq!(u.model, DeviceSize::WatchUltra);
        assert!((u.screen.x / u.screen.y - 410.0 / 502.0).abs() < 1e-5);
        assert!(u.half_depth > d.half_depth && u.screen_z > u.half_depth + 0.01);
        let reach = |d: &PhoneDims| body(d, DeviceColor::Orange).vertices.iter().map(|v| v.pos[0]).fold(0.0f32, f32::max) - case_half(d).x;
        // The guard carries the crown further out than the smaller watch's stands.
        assert!(reach(&u) > reach(&d) + 0.03, "{} vs {}", reach(&u), reach(&d));
        // Nothing in front of the screen, and the loop is still the device's height.
        let mesh = body(&u, DeviceColor::Black);
        assert!(mesh.vertices.iter().all(|v| v.pos[2] <= u.screen_z && v.pos[1].abs() <= 1.03));
        // Its screen is flat; the smaller watch's comes down at its edge with the glass, and
        // both show the whole picture.
        for (d, bends) in [(&u, false), (&d, true)] {
            let s = screen(d);
            let low = s.vertices.iter().map(|v| v.pos[2]).fold(f32::INFINITY, f32::min);
            assert_eq!(low < d.screen_z - 1e-4, bends, "{low} vs {}", d.screen_z);
            assert!(d.screen_z - low < 0.02);
            let (lo, hi) = s.vertices.iter().fold((1.0f32, 0.0f32), |(lo, hi), v| (lo.min(v.uv[0]).min(v.uv[1]), hi.max(v.uv[0]).max(v.uv[1])));
            assert!(lo.abs() < 1e-4 && (hi - 1.0).abs() < 1e-4, "{lo} {hi}");
        }
        // The loop's reach is the band's own: as tall as the device, well behind the case, and
        // none in the flat look.
        let reach = loop_reach(&d);
        assert!(reach.iter().all(|p| p.y.abs() <= 1.0) && reach.iter().any(|p| p.z < -1.2), "{reach:?}");
        assert!(loop_reach(&flat_dims(0.84, DeviceSize::Watch)).is_empty());
        // The flat look keeps which watch it is.
        assert_eq!(flat_dims(0.82, DeviceSize::WatchUltra).model, DeviceSize::WatchUltra);
    }

    #[test]
    fn the_screen_takes_the_recording_and_the_band_is_the_devices_height() {
        let d = dims(416.0 / 496.0, DeviceSize::Watch);
        assert!((d.screen.x / d.screen.y - 416.0 / 496.0).abs() < 1e-5);
        assert_eq!(d.model, DeviceSize::Watch);
        assert!(d.screen_corner_r() > 0.0 && d.screen_corner_r() < d.screen.x);
        // 46 by about 39.5 mm.
        let half = case_half(&d);
        assert!((half.x / half.y - 39.5 / 46.0).abs() < 0.03, "{}", half.x / half.y);
        let mesh = body(&d, DeviceColor::Silver);
        let reach = |axis: usize| mesh.vertices.iter().map(|v| v.pos[axis].abs()).fold(0.0f32, f32::max);
        // The band's loop reaches the device's top and bottom and no further; the crown stands
        // out past the case on the right, a little.
        assert!((reach(1) - 1.0).abs() < 0.01, "{}", reach(1));
        assert!(reach(0) > half.x && reach(0) < half.x + 0.12, "{}", reach(0));
        // The screen lies on the flat of the glass, clear of the band and proud of the case.
        assert!(d.screen.y < half.y - d.half_depth * 0.6 && d.screen_z > d.half_depth);
        let front = mesh.vertices.iter().map(|v| v.pos[2]).fold(f32::NEG_INFINITY, f32::max);
        assert!(front <= d.screen_z, "{front}");
        // Every triangle faces the way its normals do.
        for t in mesh.indices.chunks(3) {
            let [a, b, c] = [t[0], t[1], t[2]].map(|i| &mesh.vertices[i as usize]);
            let (pa, pb, pc) = (Vec3::from(a.pos), Vec3::from(b.pos), Vec3::from(c.pos));
            let n = Vec3::from(a.normal) + Vec3::from(b.normal) + Vec3::from(c.normal);
            assert!((pb - pa).cross(pc - pa).dot(n) >= -1e-7, "{} at {pa} {pb} {pc}, normals {:?} {:?} {:?}", (pb - pa).cross(pc - pa).dot(n), a.normal, b.normal, c.normal);
        }
    }
}
