//! Procedural 3D iMac 24: a thin flat-sided panel in one of seven colours, white glass round the
//! screen and a paler chin under it; on its back the maker's mark, four ports, the power button
//! and the power socket; on its left side the headphone jack. It stands on one bent plate: a
//! blade from a hinge on the back down to the desk behind, turning forward into the foot, with an
//! opening the power cord runs through.
//!
//! Sizes are Apple's (547 x 461 mm on its stand, 147 mm deep, 11.5 mm thin), the borders and
//! chin measured off a reference model seen straight on: 13.35 mm at the sides, 13 mm over and
//! under the screen, a 58.3 mm chin; 84 mm clear of the desk.
//!
//! As on the displays (`monitor.rs`) the screen stays centred at `(0, 0)` in device space and
//! `centre_y` is negative, so the bounding box runs from the panel's top to the foot's underside
//! (`half_h == 1`).

use crate::laptop::{slab, vertex, Part};
use crate::mesh::{DeviceColor, DeviceSize, Mesh, PhoneDims, MAT_CUTOUT, MAT_GLASS, MAT_PBR};
use crate::monitor_xdr::{annulus, band, disc, holed_plate, shaded_back, stadium, take_back_face, tombstone, Occluders};
use glam::{Mat4, Vec2, Vec3};
use std::f32::consts::{FRAC_PI_2, PI};

/// Millimetres to world units: panel top to foot underside is 461 mm = 2.0 units.
pub(crate) const MM: f32 = 2.0 / 461.0;

const SCREEN_HALF_H: f32 = 146.35 * MM;
const SIDE: f32 = 13.35 * MM;
const OVER: f32 = 13.0 * MM;
/// The white glass under the screen, then the coloured chin.
const UNDER: f32 = 13.0 * MM;
const CHIN: f32 = 58.3 * MM;
const CLEARANCE: f32 = 84.0 * MM;
const HALF_DEPTH: f32 = 5.75 * MM;

const PANEL_TOP: f32 = SCREEN_HALF_H + OVER;
const CHIN_TOP: f32 = -SCREEN_HALF_H - UNDER;
const PANEL_BOTTOM: f32 = CHIN_TOP - CHIN;
const FLOOR: f32 = PANEL_BOTTOM - CLEARANCE;

/// The stand: a plate 128 mm wide and 6 mm thick. Its hinge is 125 mm up the panel's back; its
/// foot runs from 115 mm behind the panel's middle to 32 mm in front, on pads 0.9 mm thick; it
/// bends between the two on a 12 mm radius (to the plate's middle).
const STAND_HALF_W: f32 = 64.0 * MM;
const PLATE_HALF_T: f32 = 3.0 * MM;
const HINGE_UP: f32 = 125.0 * MM;
const HINGE_R: f32 = 9.0 * MM;
const FOOT_BACK: f32 = -115.0 * MM;
const FOOT_FRONT: f32 = 32.0 * MM;
const PAD_T: f32 = 0.9 * MM;
const BEND_R: f32 = 12.0 * MM;
/// The opening in the blade: its middle 85 mm down from the hinge, 27 x 50 mm.
const HOLE_DOWN: f32 = 85.0 * MM;
const HOLE_HALF: Vec2 = Vec2::new(13.5 * MM, 25.0 * MM);

/// A 3D iMac 24 whose active screen has `screen_aspect` (width / height).
pub fn dims(screen_aspect: f32) -> PhoneDims {
    let screen_half_w = screen_aspect.clamp(0.4, 3.2) * SCREEN_HALF_H;
    PhoneDims {
        half_w: screen_half_w + SIDE,
        half_h: 1.0,
        corner_r: 9.0 * MM,
        half_depth: HALF_DEPTH,
        edge_r: 1.2 * MM,
        screen_inset: SIDE,
        screen: Vec2::new(screen_half_w, SCREEN_HALF_H),
        // Just proud of the glass and its black edge.
        screen_z: HALF_DEPTH + 0.95 * MM,
        flat: false,
        hardware_scale: 1.0,
        model: DeviceSize::Imac,
        base: None,
        centre_y: (PANEL_TOP + FLOOR) * 0.5,
    }
}

/// The two colours of each finish, linear: the anodised back, sides and stand; and the paler
/// chin. (Silver's are the same metal, the chin a shade lighter.)
pub fn finish(color: DeviceColor) -> ([f32; 3], [f32; 3]) {
    let lin = |c: [f32; 3]| c.map(|v| v.powf(2.2));
    let (back, chin) = match color {
        DeviceColor::Blue => ([0.25, 0.46, 0.72], [0.75, 0.81, 0.905]),
        DeviceColor::Green => ([0.24, 0.55, 0.39], [0.755, 0.85, 0.785]),
        DeviceColor::Pink => ([0.90, 0.47, 0.54], [0.97, 0.82, 0.855]),
        DeviceColor::Yellow => ([0.95, 0.71, 0.21], [0.98, 0.935, 0.745]),
        DeviceColor::Orange => ([0.93, 0.42, 0.24], [0.97, 0.805, 0.70]),
        DeviceColor::Purple => ([0.45, 0.37, 0.71], [0.785, 0.775, 0.89]),
        _ => ([0.79, 0.80, 0.81], [0.845, 0.85, 0.855]),
    };
    (lin(back), lin(chin))
}

/// The blade's line, in (z, y): where it leaves the hinge, which way it runs down, and where it
/// meets the bend; and the bend's middle.
struct Blade {
    hinge: Vec2,
    down: Vec2,
    foot: Vec2,
    bend: Vec2,
}

fn blade() -> Blade {
    let hinge = Vec2::new(-HALF_DEPTH - 0.3 * MM - HINGE_R, PANEL_BOTTOM + HINGE_UP);
    let foot_mid = FLOOR + PAD_T + PLATE_HALF_T;
    let bend = Vec2::new(FOOT_BACK + BEND_R + PLATE_HALF_T, foot_mid + BEND_R);
    // The tangent from the hinge to the bend's circle that keeps the circle on its left (toward
    // the panel), so the plate turns forward into the foot.
    let to = bend - hinge;
    let reach = to.length();
    let angle = to.y.atan2(to.x) - (BEND_R / reach).asin();
    let down = Vec2::new(angle.cos(), angle.sin());
    Blade { hinge, down, foot: bend - left(down) * BEND_R, bend }
}

/// `v` turned a quarter anticlockwise in (z, y).
fn left(v: Vec2) -> Vec2 {
    Vec2::new(-v.y, v.x)
}

/// (z, y) to a point in the device's space at `x`.
fn at(x: f32, zy: Vec2) -> Vec3 {
    Vec3::new(x, zy.y, zy.x)
}

/// The power cord's path from the socket on the panel's back, through the stand's opening, to
/// the desk behind: in the stage's space (the desk at `y = 0`), before it runs off to the wall.
pub fn cable_path() -> Vec<Vec3> {
    let b = blade();
    let hole = b.hinge + b.down * HOLE_DOWN;
    let socket = Vec2::new(-HALF_DEPTH - 1.0 * MM, hole.y + 2.0 * MM);
    let stage = |zy: Vec2| Vec3::new(0.0, zy.y - FLOOR, zy.x);
    vec![
        stage(socket),
        stage(Vec2::new(hole.x + 8.0 * MM, hole.y + 1.0 * MM)),
        stage(Vec2::new(hole.x - 14.0 * MM, hole.y - 2.0 * MM)),
        stage(Vec2::new(hole.x - 48.0 * MM, hole.y - 34.0 * MM)),
        stage(Vec2::new(FOOT_BACK - 52.0 * MM, FLOOR + 6.0 * MM)),
        Vec3::new(0.0, 0.013, FOOT_BACK - 0.6),
    ]
}

/// Builds the body: panel, glass, chin, back details and stand.
pub fn body(d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let (back_c, chin_c) = finish(color);
    let silver = !matches!(color, DeviceColor::Blue | DeviceColor::Green | DeviceColor::Pink | DeviceColor::Yellow | DeviceColor::Orange | DeviceColor::Purple);
    // Anodised aluminium, bead-blasted; its cut edges a touch brighter.
    let metal: Part = (MAT_PBR, back_c, [0.55, 0.36]);
    let edge: Part = (MAT_PBR, back_c.map(|v| (v * 1.1).min(1.0)), [0.7, 0.24]);
    let polished: Part = (MAT_PBR, back_c.map(|v| (v * 1.15).min(1.0)), [0.9, 0.14]);
    let chin: Part = (MAT_PBR, chin_c, [0.15, 0.42]);
    // The border: white under glossy glass.
    let white: Part = (MAT_PBR, [0.87, 0.873, 0.877], [0.0, 0.1]);
    let dark_recess: Part = (MAT_PBR, [0.02, 0.021, 0.023], [0.15, 0.72]);
    let pad: Part = (MAT_PBR, [0.03, 0.031, 0.033], [0.0, 0.88]);
    let cutout: Part = (MAT_CUTOUT, [0.002, 0.002, 0.003], [0.0; 2]);

    let panel_mid = (PANEL_TOP + PANEL_BOTTOM) * 0.5;
    let panel_half_h = (PANEL_TOP - PANEL_BOTTOM) * 0.5;

    // 1. The enclosure: one flat-sided slab, its back face made further down.
    slab(&mut mesh, Vec2::new(d.half_w, panel_half_h), d.corner_r, d.half_depth, d.edge_r, Mat4::from_translation(Vec3::Y * panel_mid), chin, metal, metal);
    let back_rim = take_back_face(&mut mesh);

    // 2. The front: white glass from the top to under the screen, rounded at its top corners
    //    only; the chin below it, rounded at its bottom ones. Flush with each other.
    let lip = 0.4 * MM;
    let face_z = d.half_depth + 0.15 * MM;
    let glass_half = Vec2::new(d.half_w - lip, (PANEL_TOP - lip - CHIN_TOP) * 0.5);
    prism(
        &mut mesh,
        &tombstone(glass_half.x, glass_half.y, d.corner_r - lip, 10),
        0.3 * MM,
        Mat4::from_translation(Vec3::new(0.0, CHIN_TOP + glass_half.y, face_z + 0.3 * MM)),
        white,
        white,
    );
    let chin_half = Vec2::new(d.half_w - lip, (CHIN_TOP - PANEL_BOTTOM - lip) * 0.5);
    prism(
        &mut mesh,
        &tombstone(chin_half.x, chin_half.y, d.corner_r - lip, 10),
        0.3 * MM,
        Mat4::from_translation(Vec3::new(0.0, CHIN_TOP - chin_half.y, face_z + 0.3 * MM)) * Mat4::from_rotation_z(PI),
        chin,
        chin,
    );
    // The glass's black edge round the screen, and the camera in the border over it.
    // (The glass's face is at `face_z + 0.6 mm`, the screen at `face_z + 0.8 mm`.)
    let front = face_z + 0.62 * MM;
    let line = 1.0 * MM;
    slab(
        &mut mesh,
        d.screen + Vec2::splat(line),
        line,
        0.02 * MM,
        0.0,
        Mat4::from_translation(Vec3::Z * front),
        (MAT_GLASS, [0.0; 3], [0.0; 2]),
        (MAT_GLASS, [0.0; 3], [0.0; 2]),
        (MAT_GLASS, [0.0; 3], [0.0; 2]),
    );
    let cam = Mat4::from_translation(Vec3::new(0.0, SCREEN_HALF_H + OVER * 0.5, front));
    disc(&mut mesh, cam, 1.6 * MM, 20, (MAT_PBR, [0.02, 0.022, 0.026], [0.2, 0.2]));
    disc(&mut mesh, cam * Mat4::from_translation(Vec3::Z * 0.02 * MM), 0.8 * MM, 16, cutout);

    // 3. The back: the maker's mark, lighter than the metal; four ports at the right (seen
    //    from behind, the left); the power button at the other side; the socket behind the
    //    stand's opening.
    let back_z = -d.half_depth - 0.35 * MM;
    let face_back = Mat4::from_rotation_y(PI);
    if logo {
        // A paler tone of the colour; on silver, polished and a shade darker, reading by its gloss.
        let mark: Part = if silver { (MAT_PBR, back_c.map(|v| v * 0.72), [0.92, 0.14]) } else { (MAT_PBR, back_c.map(|v| v + (1.0 - v) * 0.42), [0.35, 0.3]) };
        let (height, mid_y) = (87.0 * MM, PANEL_TOP - 144.5 * MM);
        for outline in crate::logo::OUTLINES {
            let points: Vec<Vec2> = outline.iter().map(|p| Vec2::from(*p) * height).collect();
            let first = mesh.vertices.len() as u32;
            for p in &points {
                mesh.vertices.push(vertex(Vec3::new(-p.x, mid_y + p.y, back_z), Vec3::NEG_Z, mark));
            }
            for [a, b, c] in crate::hardware::ears(&points) {
                let (a, b, c) = (first + a as u32, first + b as u32, first + c as u32);
                mesh.indices.extend_from_slice(&[a, b, c, a, c, b]);
            }
        }
    }
    let low = PANEL_BOTTOM + 26.0 * MM;
    for i in 0..4 {
        let x = (141.0 + 15.0 * i as f32) * MM;
        if x + 8.0 * MM > d.half_w {
            break;
        }
        let at = Mat4::from_translation(Vec3::new(x, low, back_z)) * face_back;
        slab(&mut mesh, Vec2::new(1.3 * MM, 4.2 * MM), 1.3 * MM, 0.05 * MM, 0.02 * MM, Mat4::from_translation(Vec3::new(x, low, back_z + 0.1 * MM)), cutout, cutout, cutout);
        band(&mut mesh, at, &stadium(1.8 * MM, 4.7 * MM, Vec2::ZERO, 10), 0.5 * MM, polished);
    }
    let button_x = (d.half_w - 37.0 * MM).max(d.half_w * 0.5);
    let button = Mat4::from_translation(Vec3::new(-button_x, low, back_z)) * face_back;
    annulus(&mut mesh, button, (6.4 * MM, 0.05 * MM), (7.2 * MM, 0.0), 40, dark_recess);
    disc(&mut mesh, button * Mat4::from_translation(Vec3::Z * 0.05 * MM), 6.4 * MM, 40, (MAT_PBR, back_c, [0.6, 0.28]));
    let b = blade();
    let hole = b.hinge + b.down * HOLE_DOWN;
    let socket = Mat4::from_translation(Vec3::new(0.0, hole.y + 2.0 * MM, back_z)) * face_back;
    disc(&mut mesh, socket, 7.5 * MM, 32, dark_recess);
    disc(&mut mesh, socket * Mat4::from_translation(Vec3::Z * 0.1 * MM), 4.0 * MM, 24, cutout);
    // The headphone jack, low on the left side.
    let jack = Mat4::from_translation(Vec3::new(-d.half_w - 0.05 * MM, low + 6.0 * MM, 0.0)) * Mat4::from_rotation_y(-FRAC_PI_2);
    disc(&mut mesh, jack, 1.9 * MM, 20, cutout);

    // 4. The stand. The hinge: a barrel across the blade's top, against the panel's back, a
    //    polished cap at each end.
    barrel(&mut mesh, STAND_HALF_W, b.hinge, HINGE_R, metal, edge);
    for side in [-1.0f32, 1.0] {
        let cap = Mat4::from_translation(at(side * (STAND_HALF_W + 0.1 * MM), b.hinge)) * Mat4::from_rotation_y(side * FRAC_PI_2);
        annulus(&mut mesh, cap, (4.6 * MM, 0.0), (5.4 * MM, 0.0), 32, dark_recess);
        disc(&mut mesh, cap, 4.6 * MM, 32, (MAT_PBR, [0.62, 0.63, 0.65], [0.95, 0.2]));
    }
    // The blade, from a little over the hinge down to the bend, the opening through it.
    let top = b.hinge - b.down * 8.0 * MM;
    let length = (b.foot - top).length();
    let mid = (top + b.foot) * 0.5;
    let up = -b.down;
    let normal = left(b.down);
    let plate_xf = Mat4::from_cols(Vec3::X.extend(0.0), at(0.0, up).extend(0.0), at(0.0, normal).extend(0.0), at(0.0, mid).extend(1.0));
    let hole_local = (hole - mid).dot(up);
    holed_plate(
        &mut mesh,
        &tombstone(STAND_HALF_W, length * 0.5, 4.0 * MM, 8),
        &stadium(HOLE_HALF.x, HOLE_HALF.y, Vec2::new(0.0, hole_local), 14),
        PLATE_HALF_T,
        (0.8 * MM, 1.0 * MM),
        plate_xf,
        metal,
        edge,
        polished,
    );
    // The bend, then the foot forward to its rounded front, on two dark strips.
    bend(&mut mesh, STAND_HALF_W, b.bend, b.down, metal, edge);
    let foot_mid = FLOOR + PAD_T + PLATE_HALF_T;
    let foot_len = FOOT_FRONT - b.bend.x;
    let lie = Mat4::from_translation(Vec3::new(0.0, foot_mid, b.bend.x + foot_len * 0.5)) * Mat4::from_rotation_x(FRAC_PI_2);
    prism(&mut mesh, &tombstone(STAND_HALF_W, foot_len * 0.5, 10.0 * MM, 10), PLATE_HALF_T, lie, metal, edge);
    for side in [-1.0f32, 1.0] {
        slab(
            &mut mesh,
            Vec2::new(7.0 * MM, (foot_len - 16.0 * MM) * 0.5),
            3.5 * MM,
            PAD_T * 0.5,
            0.3 * MM,
            Mat4::from_translation(Vec3::new(side * (STAND_HALF_W - 13.0 * MM), FLOOR + PAD_T * 0.5, b.bend.x + foot_len * 0.5)) * Mat4::from_rotation_x(-FRAC_PI_2),
            pad,
            pad,
            pad,
        );
    }

    // The blade keeps light off the panel's back behind it, the barrel round itself.
    let blade_bottom = b.foot.y.max(PANEL_BOTTOM - 40.0 * MM);
    shaded_back(
        &mut mesh,
        &back_rim,
        d.corner_r + 1.0 * MM,
        &Occluders {
            plate: (Vec2::new(-STAND_HALF_W, blade_bottom), Vec2::new(STAND_HALF_W, top.y)),
            opening: (Vec2::new(-HOLE_HALF.x, hole.y - HOLE_HALF.y), Vec2::new(HOLE_HALF.x, hole.y + HOLE_HALF.y)),
            arm: (Vec2::new(-STAND_HALF_W, b.hinge.y - HINGE_R), Vec2::new(STAND_HALF_W, b.hinge.y + HINGE_R)),
            gap: (-HALF_DEPTH - hole.x).max(10.0 * MM),
        },
        metal,
    );

    // Bead-blasted aluminium: a fine grain on the metal faces.
    for v in &mut mesh.vertices {
        if (v.material - MAT_PBR).abs() < 0.1 && v.pbr[0] > 0.4 && v.pbr[1] > 0.2 && v.uv[0] > -1.0 {
            v.uv[1] = 0.5;
        }
    }
    mesh
}

/// A flat plate of outline `outer` (anticlockwise in `xf`'s x and y, with outward normals),
/// `half_t` thick each way along z: its two faces `face`, its wall `side`.
fn prism(mesh: &mut Mesh, outer: &[(Vec2, Vec2)], half_t: f32, xf: Mat4, face: Part, side: Part) {
    // (A square corner is two points in one place: the faces take it once.)
    let mut points: Vec<Vec2> = Vec::with_capacity(outer.len());
    for (p, _) in outer {
        if points.last().is_none_or(|q: &Vec2| (*q - *p).length_squared() > 1e-12) {
            points.push(*p);
        }
    }
    if points.len() > 1 && (points[0] - points[points.len() - 1]).length_squared() <= 1e-12 {
        points.pop();
    }
    let triangles = crate::hardware::ears(&points);
    for (z, normal, flip) in [(half_t, Vec3::Z, false), (-half_t, Vec3::NEG_Z, true)] {
        let c = mesh.vertices.len() as u32;
        for p in &points {
            mesh.vertices.push(vertex(xf.transform_point3(p.extend(z)), xf.transform_vector3(normal), face));
        }
        for [i, j, k] in &triangles {
            let (i, j, k) = (c + *i as u32, c + *j as u32, c + *k as u32);
            mesh.indices.extend_from_slice(&if flip { [i, k, j] } else { [i, j, k] });
        }
    }
    let n = outer.len();
    for i in 0..n {
        let ((p0, n0), (p1, n1)) = (outer[i], outer[(i + 1) % n]);
        if (p1 - p0).length_squared() < 1e-12 {
            continue;
        }
        let b = mesh.vertices.len() as u32;
        // (A square corner's two points share a place: its sides take the side's own normal.)
        let wall = Vec2::new((p1 - p0).y, -(p1 - p0).x).normalize();
        let (m0, m1) = if n0.dot(n1) < 0.5 { (wall, wall) } else { (n0, n1) };
        for (p, m, z) in [(p0, m0, -half_t), (p1, m1, -half_t), (p1, m1, half_t), (p0, m0, half_t)] {
            mesh.vertices.push(vertex(xf.transform_point3(p.extend(z)), xf.transform_vector3(m.extend(0.0)), side));
        }
        mesh.indices.extend_from_slice(&[b, b + 1, b + 2, b, b + 2, b + 3]);
    }
}

/// A round bar along x, `half_w` each way, its middle at `zy`, its ends closed.
fn barrel(mesh: &mut Mesh, half_w: f32, zy: Vec2, r: f32, face: Part, end: Part) {
    let segs = 32u32;
    let b = mesh.vertices.len() as u32;
    for i in 0..segs {
        let a = i as f32 / segs as f32 * std::f32::consts::TAU;
        let n = Vec2::new(a.cos(), a.sin());
        for x in [-half_w, half_w] {
            mesh.vertices.push(vertex(at(x, zy + n * r), at(0.0, n), face));
        }
    }
    for i in 0..segs {
        let (a, c) = (b + 2 * i, b + 2 * ((i + 1) % segs));
        mesh.indices.extend_from_slice(&[a, c, c + 1, a, c + 1, a + 1]);
    }
    for side in [-1.0f32, 1.0] {
        disc(mesh, Mat4::from_translation(at(side * half_w, zy)) * Mat4::from_rotation_y(side * FRAC_PI_2), r, segs, end);
    }
}

/// The plate's turn from running `down` the blade to running forward along the foot, about
/// `centre` (in z, y) at `BEND_R` to the plate's middle: its outside and inside, and its two
/// ends' walls.
fn bend(mesh: &mut Mesh, half_w: f32, centre: Vec2, down: Vec2, face: Part, side: Part) {
    let steps = 16;
    let (a0, a1) = (down.y.atan2(down.x), 0.0f32);
    let ring = |k: usize| {
        let a = a0 + (a1 - a0) * k as f32 / steps as f32;
        let heading = Vec2::new(a.cos(), a.sin());
        let n = left(heading);
        (centre - n * BEND_R, n)
    };
    for k in 0..steps {
        let ((p0, n0), (p1, n1)) = (ring(k), ring(k + 1));
        // The outside (away from the centre) and the inside.
        for (sign, outward) in [(-1.0f32, true), (1.0, false)] {
            let (q0, q1) = (p0 + n0 * PLATE_HALF_T * sign, p1 + n1 * PLATE_HALF_T * sign);
            let b = mesh.vertices.len() as u32;
            for (q, n, x) in [(q0, n0, -half_w), (q0, n0, half_w), (q1, n1, half_w), (q1, n1, -half_w)] {
                mesh.vertices.push(vertex(at(x, q), at(0.0, n * sign), face));
            }
            mesh.indices.extend_from_slice(&if outward { [b, b + 2, b + 1, b, b + 3, b + 2] } else { [b, b + 1, b + 2, b, b + 2, b + 3] });
        }
        for s in [-1.0f32, 1.0] {
            let b = mesh.vertices.len() as u32;
            let x = s * half_w;
            for q in [p0 - n0 * PLATE_HALF_T, p0 + n0 * PLATE_HALF_T, p1 + n1 * PLATE_HALF_T, p1 - n1 * PLATE_HALF_T] {
                mesh.vertices.push(vertex(at(x, q), Vec3::X * s, side));
            }
            mesh.indices.extend_from_slice(&if s > 0.0 { [b, b + 1, b + 2, b, b + 2, b + 3] } else { [b, b + 2, b + 1, b, b + 3, b + 2] });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn imac_dims_span_exact_two_units() {
        let d = dims(16.0 / 9.0);
        assert_eq!(d.model, DeviceSize::Imac);
        let mesh = body(&d, DeviceColor::Blue, true);
        let min_y = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::INFINITY, f32::min);
        let max_y = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::NEG_INFINITY, f32::max);
        assert!((min_y - (d.centre_y - d.half_h)).abs() < 0.005, "min_y={min_y} expected {}", d.centre_y - d.half_h);
        assert!((max_y - (d.centre_y + d.half_h)).abs() < 0.005, "max_y={max_y} expected {}", d.centre_y + d.half_h);
    }

    /// True to Apple's sizes: 547 mm wide at 16:9, 147 mm deep on its stand, the stand 128 mm
    /// wide, the panel 11.5 mm thin.
    #[test]
    fn imac_is_true_to_size() {
        let d = dims(16.0 / 9.0);
        assert!((d.half_w * 2.0 / MM - 547.0).abs() < 1.0, "width {}", d.half_w * 2.0 / MM);
        assert!((d.half_depth * 2.0 / MM - 11.5).abs() < 0.01);
        let mesh = body(&d, DeviceColor::Silver, false);
        let z = |f: fn(f32, f32) -> f32, start: f32| mesh.vertices.iter().map(|v| v.pos[2]).fold(start, f) / MM;
        let (front, back) = (z(f32::max, f32::NEG_INFINITY), z(f32::min, f32::INFINITY));
        assert!((front - back - 147.0).abs() < 1.0, "depth {}", front - back);
        let stand = mesh.vertices.iter().filter(|v| v.pos[1] < PANEL_BOTTOM - 1.0 * MM).map(|v| v.pos[0].abs()).fold(0.0, f32::max) / MM;
        assert!((stand - 64.1).abs() < 0.5, "stand half width {stand}");
    }

    /// Every triangle is well formed: no index out of range, no normal of zero length.
    #[test]
    fn imac_mesh_is_sound() {
        for aspect in [16.0 / 9.0, 1.6, 0.75, 2.4] {
            let d = dims(aspect);
            for color in [DeviceColor::Silver, DeviceColor::Blue, DeviceColor::Yellow] {
                let mesh = body(&d, color, true);
                assert_eq!(mesh.indices.len() % 3, 0);
                assert!(mesh.indices.iter().all(|i| (*i as usize) < mesh.vertices.len()));
                assert!(mesh.vertices.iter().all(|v| Vec3::from(v.normal).length() > 0.9), "aspect {aspect}");
            }
        }
    }

    /// The blade runs from the hinge down and back into the bend, the cord's path goes through
    /// its opening, and it ends on the desk.
    #[test]
    fn imac_stand_and_cord_line_up() {
        let b = blade();
        assert!(b.down.x < 0.0 && b.down.y < 0.0, "the blade leans back as it goes down");
        let tilt = (-b.down.x).atan2(-b.down.y).to_degrees();
        assert!((20.0..32.0).contains(&tilt), "tilt {tilt}");
        // The tangent point is on the bend's circle, at its radius.
        assert!(((b.foot - b.bend).length() - BEND_R).abs() < 1e-4);
        let hole = b.hinge + b.down * HOLE_DOWN;
        let path = cable_path();
        // Some point of the path is in the opening's middle third, from in front of it to behind.
        let through = path.windows(2).any(|w| {
            let (p, q) = (w[0], w[1]);
            let (pz, qz) = (p.z, q.z);
            pz > hole.x && qz < hole.x && {
                let t = (hole.x - pz) / (qz - pz);
                let y = p.y + (q.y - p.y) * t + FLOOR;
                (y - hole.y).abs() < HOLE_HALF.y * 0.6
            }
        });
        assert!(through, "the cord runs through the opening");
        assert!(path.last().unwrap().y < 0.02);
    }
}
