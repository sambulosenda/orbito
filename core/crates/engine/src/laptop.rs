//! Procedural laptop, for a recording of a computer's screen or a window on one, built to the
//! proportions of a 14-inch laptop: a thin lid with a narrow black bezel, a notch at the top of
//! the screen and a darker strip under it, opened to about 100 degrees; and a base with its keyboard in
//! a black well (a full layout, speaker grilles either side), a large trackpad and a thumb scoop
//! in its front edge.
//!
//! The lid is the device as far as the rest of the engine goes (the screen is in its face, at its
//! middle, as on a phone), so seen square on, the base slopes away from the lid's foot toward the
//! camera and the keyboard shows below the screen. What rests on the base (the floor, its
//! shadow, a reflection) lies in the base's plane.

use crate::mesh::{outline, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_CUTOUT, MAT_GLASS, MAT_PBR};
use glam::{Mat4, Vec2, Vec3};

/// Millimetres to world units: the lid is 2 units tall, a 14-inch laptop's about 212 mm.
const MM: f32 = 2.0 / 212.0;

/// The base under a laptop's lid, in the lid's own space: from the hinge (the lid's foot, at its
/// back) out along `dir()` toward the camera and down, `depth` deep and `thickness` thick.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LaptopBase {
    pub depth: f32,
    pub thickness: f32,
    /// How far past upright the lid leans back from the base (radians): 11 degrees.
    pub lean: f32,
    /// The hinge line: where the base's top meets the lid's back at its foot (y, z).
    pub hinge: Vec2,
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
// (A 14-inch MacBook Pro's notch is an eighth of its screen across and the menu bar deep.)
const NOTCH: Vec2 = Vec2::new(38.0 * MM, 7.0 * MM);

/// A laptop whose screen has `screen_aspect` (width / height).
pub fn dims(screen_aspect: f32) -> PhoneDims {
    let half_h = 1.0;
    // About 3.5 mm of black round the screen, inside the lid's rolled metal edge (the chin's
    // strip is added under it).
    let screen_inset = 5.0 * MM;
    let screen_half_h = half_h - screen_inset;
    let screen_half_w = screen_aspect.max(0.3) * screen_half_h;
    // The lid is about 4.5 mm thick.
    let half_depth = 2.3 * MM;
    PhoneDims {
        half_w: screen_half_w + screen_inset,
        half_h,
        corner_r: 9.0 * MM,
        half_depth,
        edge_r: 1.2 * MM,
        screen_inset,
        screen: Vec2::new(screen_half_w, screen_half_h),
        screen_z: half_depth + 0.0008,
        flat: false,
        hardware_scale: 1.0,
        model: DeviceSize::Laptop,
        // About 221 mm deep and 9.5 mm thick, opened to about 100 degrees.
        base: Some(LaptopBase {
            depth: 221.0 * MM,
            thickness: 9.5 * MM,
            lean: 11f32.to_radians(),
            hinge: Vec2::new(-half_h - CHIN, -half_depth - 1.5 * MM),
        }),
        centre_y: 0.0,
    }
}

/// The aluminium of the lid and the base, by finish.
fn metal(color: DeviceColor) -> ([f32; 3], [f32; 2]) {
    match color {
        // Bead-blasted aluminium: as much its own grey as a mirror of the room, so it stays silver
        // on a coloured backdrop.
        DeviceColor::Black => ([0.10, 0.10, 0.11], [0.55, 0.42]),
        _ => ([0.60, 0.61, 0.63], [0.55, 0.36]),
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
    let plain = Finish { edges: (edge_r, edge_r), side_shade: &|_| 0.0, front_shade: &|_| 0.0, back_shade: 0.0 };
    shell(mesh, half, corner_r, half_depth, xf, (front, back, side), &plain);
}

/// How a slab is finished: the radii of its back and front edges, and how much light each
/// surface loses (the shader's baked contact shadow): the sides by height (0 at the back face, 1
/// at the front), the front face by where on it (its local x and y), the back face throughout.
struct Finish<'a> {
    edges: (f32, f32),
    side_shade: &'a dyn Fn(f32) -> f32,
    front_shade: &'a dyn Fn(Vec2) -> f32,
    back_shade: f32,
}

/// A slab (see [`slab`]) finished as `finish` says; `parts` are its front, back and sides.
fn shell(mesh: &mut Mesh, half: Vec2, corner_r: f32, half_depth: f32, xf: Mat4, parts: (Part, Part, Part), finish: &Finish) {
    let (front, back, side) = parts;
    let (eb, ef) = (finish.edges.0.min(half_depth * 0.95), finish.edges.1.min(half_depth * 0.95));
    let r = corner_r.min(half.x).min(half.y).max(eb.max(ef) + 1e-4);
    let ring = outline(half.x, half.y, r, if r > 0.02 { 10 } else { 4 });
    let steps = |e: f32| if e > 0.004 { 4 } else { 1 };
    // Rows round the edge, back face to front: (inset, z, the normal's outward and z parts, part).
    let mut profile: Vec<(f32, f32, f32, f32, Part)> = Vec::new();
    let sb = steps(eb);
    for k in 0..=sb {
        let phi = -std::f32::consts::FRAC_PI_2 + k as f32 / sb as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((eb - eb * phi.cos(), -half_depth + eb + eb * phi.sin(), phi.cos(), phi.sin(), side));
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
            let pos = *p - *nrm * *inset;
            let mut v = vertex(xf.transform_point3(Vec3::new(pos.x, pos.y, *z)),
                               xf.transform_vector3(Vec3::new(nrm.x * nxy, nrm.y * nxy, *nz)), *part);
            v.uv[0] = shade;
            mesh.vertices.push(v);
        }
    }
    for j in 0..profile.len() as u32 - 1 {
        for i in 0..n {
            let a = base + j * n + i;
            let b = base + j * n + (i + 1) % n;
            mesh.indices.extend_from_slice(&[a, b, b + n, a, b + n, a + n]);
        }
    }
    let back_shade = |_: Vec2| finish.back_shade;
    let faces: [(f32, f32, Vec3, Part, bool, &dyn Fn(Vec2) -> f32); 2] =
        [(half_depth, ef, Vec3::Z, front, false, finish.front_shade), (-half_depth, eb, -Vec3::Z, back, true, &back_shade)];
    for (z, inset, normal, part, flip, shade) in faces {
        let cap: Vec<Vec2> = ring.iter().map(|(p, nrm)| *p - *nrm * inset).collect();
        let c = mesh.vertices.len() as u32;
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

/// The keyboard's rows, back to front: each key's width in key pitches (a row is 15) and label.
const ROWS: [&[(f32, Label)]; 6] = [
    &[(1.55, Left("esc")), (1.04, Fkey('\u{E001}', "F1")), (1.04, Fkey('\u{E002}', "F2")), (1.04, Fkey('\u{E003}', "F3")),
      (1.04, Fkey('\u{E004}', "F4")), (1.04, Fkey('\u{E005}', "F5")), (1.04, Fkey('\u{E006}', "F6")),
      (1.04, Fkey('\u{E007}', "F7")), (1.04, Fkey('\u{E008}', "F8")), (1.04, Fkey('\u{E009}', "F9")),
      (1.04, Fkey('\u{E00A}', "F10")), (1.04, Fkey('\u{E00B}', "F11")), (1.04, Fkey('\u{E00C}', "F12")), (1.0, TouchId)],
    &[(1., Pair('~', '`')), (1., Pair('!', '1')), (1., Pair('@', '2')), (1., Pair('#', '3')), (1., Pair('$', '4')),
      (1., Pair('%', '5')), (1., Pair('^', '6')), (1., Pair('&', '7')), (1., Pair('*', '8')), (1., Pair('(', '9')),
      (1., Pair(')', '0')), (1., Pair('_', '-')), (1., Pair('+', '=')), (2., Right("delete"))],
    &[(1.5, Left("tab")), (1., Big('Q')), (1., Big('W')), (1., Big('E')), (1., Big('R')), (1., Big('T')), (1., Big('Y')),
      (1., Big('U')), (1., Big('I')), (1., Big('O')), (1., Big('P')), (1., Pair('{', '[')), (1., Pair('}', ']')),
      (1.5, Pair('|', '\\'))],
    &[(1.8, Caps), (1., Big('A')), (1., Big('S')), (1., Big('D')), (1., Big('F')), (1., Big('G')), (1., Big('H')),
      (1., Big('J')), (1., Big('K')), (1., Big('L')), (1., Pair(':', ';')), (1., Pair('"', '\'')), (2.2, Right("return"))],
    &[(2.35, Left("shift")), (1., Big('Z')), (1., Big('X')), (1., Big('C')), (1., Big('V')), (1., Big('B')), (1., Big('N')),
      (1., Big('M')), (1., Pair('<', ',')), (1., Pair('>', '.')), (1., Pair('?', '/')), (2.65, Right("shift"))],
    &[(1., Globe), (1., LeftMod('⌃', "control")), (1., LeftMod('⌥', "option")), (1.25, LeftMod('⌘', "command")), (5.25, None),
      (1.25, RightMod('⌘', "command")), (1., RightMod('⌥', "option")), (3., Arrows)],
];

/// Whether `text` is drawn in strokes: an icon (private-use code points) always is, and anything
/// on a system without SF Pro.
fn stroked(text: &str) -> bool {
    text.chars().any(|c| ('\u{E000}'..='\u{F8FF}').contains(&c) || c == '○')
}

/// Draws `text` set in SF Pro (filled), or else in thin strokes, capitals `cap` tall, its
/// baseline's left end at `at` in the plane of `xf` (x across, y up the letters, facing +z);
/// returns its width.
fn text(mesh: &mut Mesh, text: &str, cap: f32, at: Vec2, xf: Mat4, part: Part) -> f32 {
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
    let w = unit * 0.62;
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
fn text_width(text: &str, cap: f32) -> f32 {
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

/// The lid with its bezel, chin, camera notch and hinge, and the base with its keyboard,
/// speaker grilles, trackpad and thumb scoop.
pub fn body(d: &PhoneDims, color: DeviceColor) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let (alu, alu_pbr) = metal(color);
    let aluminium: Part = (MAT_PBR, alu, alu_pbr);
    // (Its colour's red asks the shader for the deep black a phone's border has: the plain one
    // was lighter than a dark backdrop, a grey frame round the picture.)
    let glass: Part = (MAT_GLASS, [1.0, 0.0, 0.0], [0.0; 2]);
    let black: Part = (MAT_PBR, [0.012, 0.012, 0.014], [0.0, 0.32]);

    // The lid, reaching below the screen's bezel by the chin, its front black glass.
    let lid_bottom = -d.half_h - CHIN;
    let lid_half = Vec2::new(d.half_w, (d.half_h - lid_bottom) / 2.0);
    let lid_mid = (d.half_h + lid_bottom) / 2.0;
    slab(&mut mesh, lid_half, d.corner_r, d.half_depth, d.edge_r, Mat4::from_translation(Vec3::new(0.0, lid_mid, 0.0)), glass, aluminium, aluminium);
    // The notch: a black tab hanging into the top of the screen, over the picture.
    let notch_z = d.screen_z + 0.0006;
    // (It runs up into the bezel by more than its corners' radius, so only its lower corners
    // are round: stopping at the screen's edge, the upper two showed the picture round them and
    // it read as a pill laid on the screen.)
    let notch_y = d.screen.y - NOTCH.y / 2.0;
    let over = 3.0 * MM;
    slab(&mut mesh, Vec2::new(NOTCH.x / 2.0, (NOTCH.y + over) / 2.0), 2.0 * MM, 0.0004, 0.0001,
         Mat4::from_translation(Vec3::new(0.0, notch_y + over / 2.0, notch_z)), glass, black, black);
    // The camera in it: a small lens, a faint blue, with a black pupil.
    for (r, c) in [(1.3 * MM, [0.0035, 0.005, 0.014]), (0.55 * MM, [0.0008, 0.001, 0.002])] {
        let lens: Part = (MAT_CUTOUT, c, [0.0, 0.09]);
        let z = notch_z + 0.0005 + if r < MM { 0.0001 } else { 0.0 };
        slab(&mut mesh, Vec2::splat(r), r, 0.00005, 0.00001, Mat4::from_translation(Vec3::new(0.0, notch_y + 0.6 * MM, z)), lens, lens, lens);
    }

    let Some(base) = d.base else { return mesh };
    // The base: a slab lying in its own plane, its top along `dir` from the hinge. Its local x is
    // across, y from front (-) to back (+), z its up.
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
    let finish = Finish {
        edges: (3.6 * MM, 1.2 * MM),
        // Bright at the top, near black where it rolls under toward the floor.
        side_shade: &|t| 0.95 * (1.0 - t).powf(1.1),
        front_shade: &|p| 0.32 * (p.y / depth + 0.5).clamp(0.0, 1.0),
        back_shade: 0.9,
    };
    shell(&mut mesh, Vec2::new(d.half_w, depth / 2.0), 9.0 * MM, half_t, frame(base.point(0.0, depth / 2.0, 0.5)),
          (aluminium, aluminium, aluminium), &finish);
    // The hinge: a dark bar along the lid's foot, behind the chin. Matte and in the lid's
    // shadow: glossier, it caught the studio and read as a grey rail laid across the deck.
    let hinge: Part = (MAT_PBR, [0.005, 0.005, 0.006], [0.0, 0.7]);
    let hinge_from = mesh.vertices.len();
    slab(&mut mesh, Vec2::new(d.half_w * 0.84, 3.0 * MM), 2.5 * MM, d.half_depth * 1.3, 1.2 * MM,
         Mat4::from_translation(Vec3::new(0.0, lid_bottom + 1.5 * MM, -0.5 * MM)), hinge, hinge, hinge);
    for v in &mut mesh.vertices[hinge_from..] { v.uv[0] = 0.82; }
    // The thumb scoop: a shallow dip in the middle of the front edge, cut down into the front
    // face from the top and into the deck behind it, its inside in shadow.
    let scoop: Part = (MAT_PBR, [alu[0] * 0.55, alu[1] * 0.55, alu[2] * 0.56], [1.0, 0.35]);
    slab(&mut mesh, Vec2::new(18.0 * MM, 1.6 * MM), 1.5 * MM, 0.0006, 0.0002,
         frame(on_top(0.0, base.depth - 1.4 * MM, 0.0006)), scoop, scoop, scoop);
    let face = |at: Vec3| Mat4::from_cols(Vec3::X.extend(0.0), up.extend(0.0), along.extend(0.0), at.extend(1.0));
    // From the front: the cut's curved inside, in aluminium a shade down.
    let notch = 2.4 * MM;
    let inside: Part = (MAT_PBR, [alu[0] * 0.8, alu[1] * 0.8, alu[2] * 0.81], alu_pbr);
    slab(&mut mesh, Vec2::new(17.0 * MM, notch / 2.0), 1.2 * MM, 0.0002, 0.00005,
         face(base.point(0.0, base.depth + 0.0003, notch / 2.0 / base.thickness)), inside, inside, inside);

    // The keyboard well: black, 88% of the width, 10 mm in from the back edge; the function row
    // nearly as tall as the others, as on a MacBook Pro since 2021.
    let width = d.half_w * 2.0 * 0.885;
    let pitch = width / 15.0;
    let fn_row = pitch * 0.9;
    let rows_depth = pitch * 5.0 + fn_row;
    let kb_back = 10.0 * MM;
    let well: Part = (MAT_PBR, [0.004, 0.004, 0.005], [0.0, 0.85]);
    let keyboard_from = mesh.vertices.len();
    slab(&mut mesh, Vec2::new(width / 2.0 + 1.5 * MM, rows_depth / 2.0 + 1.5 * MM), 2.5 * MM, 0.0005, 0.0002,
         frame(on_top(0.0, kb_back + rows_depth / 2.0, 0.0005)), well, well, well);
    // The speaker grilles either side of the keyboard: rows of fine holes.
    let hole: Part = (MAT_PBR, [0.02, 0.02, 0.022], [0.0, 0.8]);
    let side = (d.half_w + width / 2.0 + 1.5 * MM) / 2.0;
    let strip = ((d.half_w - width / 2.0) * 0.36).max(0.004);
    let step = 1.35 * MM;
    let (cols, rows) = (((strip * 2.0) / step) as i32, (rows_depth / step) as i32);
    for sx in [-1.0f32, 1.0] {
        for i in 0..cols.max(1) {
            for j in 0..rows.max(1) {
                // Every other row set half a step across, as such holes are drilled.
                let x = sx * side - strip + step * (i as f32 + 0.5 + if j % 2 == 0 { 0.0 } else { 0.5 });
                if (x - sx * side).abs() > strip { continue; }
                let z = kb_back + step * (j as f32 + 0.5);
                slab(&mut mesh, Vec2::splat(0.32 * MM), 0.3 * MM, 0.0002, 0.00005, frame(on_top(x, z, 0.0003)), hole, hole, hole);
            }
        }
    }
    // The keys: black satin, standing proud of the matte black well, each with its legend.
    let key: Part = (MAT_PBR, [0.007, 0.007, 0.008], [0.0, 0.46]);
    let ink: Part = (MAT_PBR, [0.78, 0.78, 0.8], [0.0, 0.65]);
    let gap = pitch * 0.15;
    // About a millimetre proud of the well, half of it the cap's own thickness. Its edges are
    // square: a chamfer this fine would be under a pixel and sparkle along the gaps.
    let key_half = 0.25 * MM;
    let key_lift = 0.5 * MM + key_half;
    let legend_lift = key_lift + key_half + 0.0001;
    let mut from_back = kb_back;
    for (r, row) in ROWS.iter().enumerate() {
        let row_d = if r == 0 { fn_row } else { pitch };
        let mut x = -width / 2.0;
        for &(w, label) in row.iter() {
            let span = w * pitch;
            let key_at = |cx: f32, cz: f32, kw: f32, kh: f32, label: Label, mesh: &mut Mesh| {
                slab(mesh, Vec2::new((kw - gap) / 2.0, (kh - gap) / 2.0), 1.4 * MM, key_half, 0.00002, frame(on_top(cx, cz, key_lift)), key, key, key);
                let top = frame(on_top(cx, cz, legend_lift));
                let (half_w, half_h) = ((kw - gap) / 2.0, (kh - gap) / 2.0);
                let inset = pitch * 0.1;
                match label {
                    None | Arrows => {}
                    Big(c) => {
                        let cap = pitch * 0.19;
                        let s = c.to_string();
                        text(mesh, &s, cap, Vec2::new(-text_width(&s, cap) / 2.0, -cap / 2.0), top, ink);
                    }
                    Pair(upper, lower) => {
                        let cap = pitch * 0.145;
                        let (u, l) = (upper.to_string(), lower.to_string());
                        text(mesh, &u, cap, Vec2::new(-text_width(&u, cap) / 2.0, cap * 0.35), top, ink);
                        text(mesh, &l, cap, Vec2::new(-text_width(&l, cap) / 2.0, -cap * 1.25), top, ink);
                    }
                    Left(word) | Right(word) => {
                        // As large as fits across the key (control and option on their narrow keys
                        // come out smaller, as they're printed).
                        let room = 2.0 * half_w - 1.6 * inset;
                        let cap = (pitch * 0.17).min(pitch * 0.17 * room / text_width(word, pitch * 0.17).max(1e-4));
                        let x = if let Left(_) = label { -half_w + inset * 0.8 } else { half_w - inset * 0.8 - text_width(word, cap) };
                        text(mesh, word, cap, Vec2::new(x, -half_h + inset), top, ink);
                    }
                    // A fine groove in the key, not a printed circle.
                    TouchId => ring(mesh, Vec2::ZERO, (kh - gap) * 0.36, 0.3 * MM, top, (MAT_PBR, [0.035, 0.035, 0.038], [0.0, 0.4])),
                    Fkey(icon, name) => {
                        // The icon over the key's middle, its name small at the bottom.
                        let (ic, nc) = (pitch * 0.3, pitch * 0.12);
                        let i = icon.to_string();
                        text(mesh, &i, ic, Vec2::new(-text_width(&i, ic) / 2.0, -ic * 0.5 + pitch * 0.08), top, ink);
                        text(mesh, name, nc, Vec2::new(-text_width(name, nc) / 2.0, -half_h + inset * 0.7), top, ink);
                    }
                    LeftMod(sym, word) | RightMod(sym, word) => {
                        let room = 2.0 * half_w - 1.6 * inset;
                        let cap = (pitch * 0.15).min(pitch * 0.15 * room / text_width(word, pitch * 0.15).max(1e-4));
                        let s = sym.to_string();
                        let sc = pitch * 0.18;
                        let left = matches!(label, LeftMod(..));
                        let wx = if left { -half_w + inset * 0.8 } else { half_w - inset * 0.8 - text_width(word, cap) };
                        let sx = if left { half_w - inset * 0.8 - text_width(&s, sc) } else { -half_w + inset * 0.8 };
                        text(mesh, word, cap, Vec2::new(wx, -half_h + inset), top, ink);
                        text(mesh, &s, sc, Vec2::new(sx, half_h - inset - sc), top, ink);
                    }
                    Caps => {
                        let cap = pitch * 0.15;
                        text(mesh, "caps lock", cap, Vec2::new(-half_w + inset * 0.8, -half_h + inset), top, ink);
                        let dot = "\u{E00E}";
                        text(mesh, dot, pitch * 0.2, Vec2::new(-half_w + inset * 0.4, half_h - inset - pitch * 0.2), top, ink);
                    }
                    Globe => {
                        let g = "\u{E00D}";
                        let gc = pitch * 0.25;
                        text(mesh, g, gc, Vec2::new(-half_w + inset * 0.8, -half_h + inset), top, ink);
                        let fc = pitch * 0.15;
                        text(mesh, "fn", fc, Vec2::new(half_w - inset * 0.8 - text_width("fn", fc), half_h - inset - fc), top, ink);
                    }
                }
            };
            if let Arrows = label {
                // Left and right half height at the bottom, up and down stacked between.
                let (u, h) = (pitch, row_d / 2.0);
                let front = from_back + row_d * 0.75;
                // Each a small filled triangle pointing its way (`dir` in the key's plane, y up the
                // legends).
                let t = pitch * 0.075;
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
    // aluminium: the well and the gaps between keys darkest, the keys a little less, the
    // legends least (the shader's baked contact shadow).
    for v in &mut mesh.vertices[keyboard_from..] {
        v.uv[0] = if v.color == well.1 { 0.92 } else if v.color == key.1 { 0.6 } else if v.color == ink.1 { 0.1 } else { 0.0 };
    }
    // The trackpad: wide and deep, a shade darker and smoother than the deck, near the front.
    // (Glass over the sensor: a satin finish, not a mirror, so it reads as one even tone.)
    let pad: Part = (MAT_PBR, [alu[0] * 0.72, alu[1] * 0.72, alu[2] * 0.74], [0.3, 0.5]);
    let (pad_w, pad_d) = (d.half_w * 2.0 * 0.45, base.depth * 0.38);
    let pad_at = (base.depth - 12.0 * MM - pad_d / 2.0).max(kb_back + rows_depth + pad_d / 2.0 + 6.0 * MM);
    slab(&mut mesh, Vec2::new(pad_w / 2.0, pad_d / 2.0), 4.0 * MM, 0.0006, 0.0003, frame(on_top(0.0, pad_at, 0.0006)), pad, pad, pad);
    // The hairline gap round its edge.
    let seam: Part = (MAT_PBR, [alu[0] * 0.4, alu[1] * 0.4, alu[2] * 0.42], [0.3, 0.6]);
    slab(&mut mesh, Vec2::new(pad_w / 2.0 + 0.35 * MM, pad_d / 2.0 + 0.35 * MM), 4.35 * MM, 0.0004, 0.0002,
         frame(on_top(0.0, pad_at, 0.0004)), seam, seam, seam);
    // The ports along the base's sides, as on a 14-inch MacBook Pro: MagSafe, two Thunderbolt and
    // the headphone jack on the left; HDMI, Thunderbolt and the SD slot on the right. Each is
    // (mm from the back, length, height, corner radius).
    let port: Part = (MAT_PBR, [0.008, 0.008, 0.009], [0.0, 0.6]);
    let left = [(28.0, 17.0, 2.6, 1.3), (47.0, 8.4, 2.6, 1.3), (60.0, 8.4, 2.6, 1.3), (175.0, 3.6, 3.6, 1.8)];
    let right = [(30.0, 14.0, 4.4, 0.7), (50.0, 8.4, 2.6, 1.3), (168.0, 24.0, 2.0, 0.6)];
    for (sx, ports) in [(-1.0f32, &left[..]), (1.0, &right[..])] {
        // Across the side: along the base (outward-facing for either side), up, then out.
        let out = Vec3::X * sx;
        let xf = |at: Vec3| Mat4::from_cols((-along * sx).extend(0.0), up.extend(0.0), out.extend(0.0), at.extend(1.0));
        for &(from_back, len, h, r) in ports {
            slab(&mut mesh, Vec2::new(len * MM / 2.0, h * MM / 2.0), r * MM, 0.00015, 0.00005,
                 xf(base.point(sx * (d.half_w + 0.00005), from_back * MM, 0.5)), port, port, port);
        }
    }
    mesh
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_screen_takes_the_recording_and_the_base_slopes_toward_the_camera() {
        let d = dims(1.6);
        assert!((d.screen.x / d.screen.y - 1.6).abs() < 1e-5);
        assert_eq!(d.model, DeviceSize::Laptop);
        let base = d.base.expect("a laptop has a base");
        let front = base.front_bottom();
        assert!(front.y > 1.5, "the base comes toward the camera");
        assert!(front.x < -d.half_h - 0.5, "and down from the lid's foot");
        let mesh = body(&d, DeviceColor::Silver);
        assert!(!mesh.indices.is_empty());
        // Nothing reaches lower than the base's front edge, or nearer the camera.
        let lowest = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::INFINITY, f32::min);
        let nearest = mesh.vertices.iter().map(|v| v.pos[2]).fold(f32::NEG_INFINITY, f32::max);
        assert!(lowest >= front.x - 0.02, "{lowest} vs {}", front.x);
        assert!(nearest <= front.y + base.thickness, "{nearest}");
        // The mirror leaves the base's underside where it is.
        let p = base.point(0.3, 1.0, 1.0);
        assert!((base.floor_mirror().transform_point3(p) - p).length() < 1e-4);
    }
}
