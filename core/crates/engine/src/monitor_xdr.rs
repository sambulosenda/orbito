//! Procedural 3D Studio Display XDR: a thin flat-sided aluminium panel with black glass to its
//! edges, a vent along its top, the maker's mark and four ports on its back, held by a short arm
//! (a pivot at each end) on an upright plate with a cable opening, which stands on a flat foot.
//!
//! Sizes are measured off a reference model seen straight on from the front, the side, the back
//! and above: panel 623 x 362 x 22 mm with a 13.3 mm border, 169 mm clear of the desk; upright
//! 150 x 301 x 12 mm, 116 mm behind the panel; arm 87 mm wide and 33 mm tall, its middle 90 mm
//! under the panel's; foot 150 x 214 mm, reaching 35 mm in front of the glass.
//!
//! As on the Studio Display (`monitor.rs`) the screen stays centred at `(0, 0)` in device space
//! and `centre_y` is negative, so the bounding box runs from the panel's top to the foot's
//! underside (`half_h == 1`).

use crate::laptop::{slab, vertex, Part};
use crate::mesh::{DeviceColor, DeviceSize, Mesh, PhoneDims, MAT_CUTOUT, MAT_GLASS, MAT_PBR};
use glam::{Mat4, Vec2, Vec3};
use std::f32::consts::{FRAC_PI_2, PI};

/// Millimetres to world units: panel top to foot underside is 531 mm = 2.0 units.
pub(crate) const MM: f32 = 2.0 / 531.0;

const PANEL_H: f32 = 362.0 * MM;
const STAND_CLEARANCE: f32 = 169.0 * MM;
const BEZEL: f32 = 13.3 * MM;
const HALF_DEPTH: f32 = 11.2 * MM;
/// A perforated strip's flag: its vertices' `uv[0]` is minus this, less the hole column (the
/// shader's `PERFORATED`).
const PERFORATED: f32 = 2.0;

/// A 3D Studio Display XDR whose active screen has `screen_aspect` (width / height).
pub fn dims(screen_aspect: f32) -> PhoneDims {
    let panel_half_h = PANEL_H * 0.5;
    let screen_half_h = panel_half_h - BEZEL;
    let screen_half_w = screen_aspect.clamp(0.4, 3.2) * screen_half_h;
    PhoneDims {
        half_w: screen_half_w + BEZEL,
        half_h: 1.0,
        corner_r: 3.5 * MM,
        half_depth: HALF_DEPTH,
        edge_r: 0.6 * MM,
        screen_inset: BEZEL,
        screen: Vec2::new(screen_half_w, screen_half_h),
        // Just proud of the black front glass.
        screen_z: HALF_DEPTH + 0.9 * MM,
        flat: false,
        hardware_scale: 1.0,
        model: DeviceSize::MonitorXdr,
        base: None,
        centre_y: -STAND_CLEARANCE * 0.5,
    }
}

/// Builds the body: panel, glass, vent, back details, arm, upright and foot.
pub fn body(d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let (al_col, al_pbr) = crate::monitor::aluminium(color);
    let (ch_col, ch_pbr) = crate::monitor::chamfer_metal(color);
    let dark_metal = al_col[0] < 0.3;

    let panel_half_h = PANEL_H * 0.5;
    let body_al: Part = (MAT_PBR, al_col, al_pbr);
    let edge_al: Part = (MAT_PBR, ch_col, ch_pbr);
    // A cut edge, polished: brighter and sharper than the blasted faces.
    let polished: Part = (MAT_PBR, [ch_col[0] * 1.12, ch_col[1] * 1.12, ch_col[2] * 1.12], [0.9, 0.12]);
    let dark_recess: Part = (MAT_PBR, [0.02, 0.021, 0.023], [0.15, 0.72]);
    let foot_pad: Part = (MAT_PBR, [0.03, 0.031, 0.033], [0.0, 0.88]);
    let glass: Part = (MAT_GLASS, [0.0; 3], [0.0; 2]);
    let cutout: Part = (MAT_CUTOUT, [0.002, 0.002, 0.003], [0.0; 2]);

    // 1. The enclosure: one flat-sided slab.
    slab(&mut mesh, Vec2::new(d.half_w, panel_half_h), d.corner_r, d.half_depth, d.edge_r, Mat4::IDENTITY, body_al, body_al, edge_al);
    // (Its back face is made further down, shaded by the stand behind it.)
    let back_rim = take_back_face(&mut mesh);

    // 2. Cover glass, black to the panel's edge (no metal rim shows from the front).
    let lip = 0.4 * MM;
    slab(
        &mut mesh,
        Vec2::new(d.half_w - lip, panel_half_h - lip),
        (d.corner_r - lip).max(0.8 * MM),
        0.45 * MM,
        0.35 * MM,
        Mat4::from_translation(Vec3::new(0.0, 0.0, d.half_depth + 0.15 * MM)),
        glass,
        glass,
        glass,
    );

    // 3. The camera, a faint dot in the middle of the top border.
    let cam = Mat4::from_translation(Vec3::new(0.0, d.screen.y + BEZEL * 0.5, d.half_depth + 0.65 * MM));
    disc(&mut mesh, cam, 1.7 * MM, 20, (MAT_PBR, [0.012, 0.014, 0.02], [0.2, 0.2]));
    disc(&mut mesh, cam * Mat4::from_translation(Vec3::Z * 0.15 * MM), 0.85 * MM, 16, cutout);

    // 4. The vents along the top and bottom edges: nine staggered rows of round holes. The top
    //    one is cut straight into the aluminium; the bottom one is a black sheet let into it.
    vent(&mut mesh, d.half_w, panel_half_h + 0.3 * MM, true, body_al);
    let sheet: Part = (MAT_PBR, [0.022, 0.022, 0.024], [0.0, 0.55]);
    let (sheet_half_w, sheet_half_d) = vent_extent(d.half_w);
    slab(
        &mut mesh,
        Vec2::new(sheet_half_w + 1.0 * MM, sheet_half_d + 0.9 * MM),
        1.2 * MM,
        0.2 * MM,
        0.1 * MM,
        Mat4::from_translation(Vec3::new(0.0, -panel_half_h - 0.1 * MM, VENT_Z)) * Mat4::from_rotation_x(FRAC_PI_2),
        sheet,
        sheet,
        sheet,
    );
    vent(&mut mesh, d.half_w, -panel_half_h - 0.45 * MM, false, sheet);

    // 5. The back: the maker's mark, four ports in a row, the round power socket low in the middle.
    // (A third of a millimetre off the metal: closer, and a long lens far away can't tell the
    // two apart in depth, and they flicker.)
    let back_z = -d.half_depth - 0.35 * MM;
    if logo {
        // Black on silver (a polished black inlay); on the black finish it reads by its gloss.
        let mark: Part = (MAT_PBR, [0.004, 0.004, 0.0045], [0.0, if dark_metal { 0.12 } else { 0.42 }]);
        let (height, mid_y) = (85.0 * MM, 50.0 * MM);
        for outline in crate::logo::OUTLINES {
            // (The outline is as seen from behind: x runs the other way there.)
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
    // Each port: a slot with a polished cut round it. The two nearest the middle are marked
    // with a bolt above, and the nearest has a pinhole under it.
    let port_y = -153.0 * MM;
    let face_back = Mat4::from_rotation_y(PI);
    let ink: Part = (MAT_PBR, [0.012, 0.012, 0.013], [0.0, 0.5]);
    for i in 0..4 {
        let x = (173.0 + 15.0 * i as f32) * MM;
        if x + 6.0 * MM > d.half_w {
            break;
        }
        let at = Mat4::from_translation(Vec3::new(x, port_y, back_z)) * face_back;
        slab(&mut mesh, Vec2::new(1.3 * MM, 4.1 * MM), 1.3 * MM, 0.05 * MM, 0.02 * MM, Mat4::from_translation(Vec3::new(x, port_y, back_z + 0.1 * MM)), cutout, cutout, cutout);
        band(&mut mesh, at, &stadium(1.85 * MM, 4.65 * MM, Vec2::ZERO, 10), 0.6 * MM, polished);
        if i < 2 {
            let bolt: Vec<Vec2> = BOLT.iter().map(|p| Vec2::new(p[0], p[1]) * 3.6 * MM + Vec2::new(0.0, 8.6 * MM)).collect();
            let first = mesh.vertices.len() as u32;
            for p in &bolt {
                mesh.vertices.push(vertex(at.transform_point3(p.extend(0.0)), Vec3::NEG_Z, ink));
            }
            for [a, b, c] in crate::hardware::ears(&bolt) {
                let (a, b, c) = (first + a as u32, first + b as u32, first + c as u32);
                mesh.indices.extend_from_slice(&[a, b, c, a, c, b]);
            }
        }
        if i == 0 {
            disc(&mut mesh, at * Mat4::from_translation(Vec3::new(0.0, -8.2 * MM, 0.0)), 0.55 * MM, 12, cutout);
        }
    }
    // The power socket: a black well, a satin collar round the pin's hole.
    let socket = Mat4::from_translation(Vec3::new(0.0, -152.0 * MM, back_z)) * face_back;
    disc(&mut mesh, socket, 15.0 * MM, 40, dark_recess);
    let collar: Part = (MAT_PBR, [0.028, 0.028, 0.03], [0.0, 0.3]);
    annulus(&mut mesh, socket, (5.2 * MM, 0.12 * MM), (9.5 * MM, 0.12 * MM), 40, collar);
    disc(&mut mesh, socket * Mat4::from_translation(Vec3::Z * 0.14 * MM), 5.2 * MM, 32, cutout);

    // 6. The stand. Everything is placed from the panel's back face and the desk.
    let lie_flat = Mat4::from_rotation_x(-FRAC_PI_2);
    let y_bottom = -panel_half_h - STAND_CLEARANCE;
    let back_face = -d.half_depth;
    let stand_half_w = (75.0 * MM).min(d.half_w * 0.6);
    let arm_len = 116.0 * MM;
    let arm_half_h = 16.5 * MM;
    let arm_half_w = (43.5 * MM).min(stand_half_w * 0.58);
    let arm_y = -90.0 * MM;
    let upright_half_t = 6.0 * MM;
    let upright_front = back_face - arm_len;
    let upright_z = upright_front - upright_half_t;
    let upright_top = -49.0 * MM;
    let pad_t = 0.9 * MM;
    let foot_t = 7.5 * MM;
    let foot_top = y_bottom + pad_t + foot_t;
    let foot_front = d.half_depth + 35.0 * MM;
    let foot_depth = 214.0 * MM;
    let foot_z = foot_front - foot_depth * 0.5;

    // The arm: a bar with round ends, a pivot through each. Its length runs along z.
    let sideways = Mat4::from_rotation_y(FRAC_PI_2);
    let arm_xf = Mat4::from_translation(Vec3::new(0.0, arm_y, back_face - arm_len * 0.5)) * sideways;
    slab(&mut mesh, Vec2::new(arm_len * 0.5, arm_half_h), arm_half_h, arm_half_w, 3.2 * MM, arm_xf, body_al, body_al, edge_al);
    // The knuckles it turns on, dark in the gaps its round ends leave against the panel and
    // the upright.
    for z in [back_face - arm_half_h * 0.5, upright_front + arm_half_h * 0.5] {
        slab(
            &mut mesh,
            Vec2::new(arm_half_w - 6.0 * MM, arm_half_h * 0.74),
            1.0 * MM,
            arm_half_h * 0.5,
            0.3 * MM,
            Mat4::from_translation(Vec3::new(0.0, arm_y, z)),
            dark_recess,
            dark_recess,
            dark_recess,
        );
    }
    // Each side of the arm: a fine seam a little inside its outline, and at each end the pivot's
    // screw, a polished countersunk head with a hex socket, in a dark seat.
    let steel: Part = (MAT_PBR, [0.66, 0.67, 0.69], [0.95, 0.2]);
    let steel_cut: Part = (MAT_PBR, [0.74, 0.75, 0.77], [0.95, 0.1]);
    let seam: Part = (MAT_PBR, [0.03, 0.03, 0.032], [0.0, 0.6]);
    for side in [-1.0f32, 1.0] {
        let turn = Mat4::from_rotation_y(side * FRAC_PI_2);
        let face = Mat4::from_translation(Vec3::new(side * (arm_half_w + 0.15 * MM), arm_y, back_face - arm_len * 0.5)) * turn;
        let inset = 4.4 * MM;
        band(&mut mesh, face * Mat4::from_rotation_z(FRAC_PI_2), &stadium(arm_half_h - inset, arm_len * 0.5 - inset, Vec2::ZERO, 16), 0.32 * MM, seam);
        for z in [back_face - arm_half_h, upright_front + arm_half_h] {
            let at = Mat4::from_translation(Vec3::new(side * (arm_half_w + 0.15 * MM), arm_y, z)) * turn;
            annulus(&mut mesh, at, (6.8 * MM, 0.0), (7.3 * MM, 0.0), 36, dark_recess);
            annulus(&mut mesh, at, (5.6 * MM, 0.5 * MM), (6.8 * MM, 0.05 * MM), 36, steel_cut);
            disc(&mut mesh, at * Mat4::from_translation(Vec3::Z * 0.5 * MM), 5.6 * MM, 36, steel);
            disc(&mut mesh, at * Mat4::from_translation(Vec3::Z * 0.6 * MM), 1.9 * MM, 6, cutout);
        }
    }

    // The upright: a plate, a tall round-ended opening through it for the cables, cut with a
    // polished bevel.
    // (Its foot end is square and stops inside the foot's plate.)
    let upright_bottom = y_bottom + pad_t + foot_t * 0.5;
    let upright_half_h = (upright_top - upright_bottom) * 0.5;
    let upright_mid = (upright_top + upright_bottom) * 0.5;
    let plate = tombstone(stand_half_w, upright_half_h, 12.0 * MM, 10);
    let hole_mid = -168.0 * MM - upright_mid;
    let hole_half_w = (23.5 * MM).min(stand_half_w * 0.4);
    let hole = stadium(hole_half_w, 46.0 * MM, Vec2::new(0.0, hole_mid), 14);
    holed_plate(
        &mut mesh,
        &plate,
        &hole,
        upright_half_t,
        (1.6 * MM, 1.8 * MM),
        Mat4::from_translation(Vec3::new(0.0, upright_mid, upright_z)),
        body_al,
        edge_al,
        polished,
    );

    // The foot: a plate lying on the desk, on two dark strips.
    slab(
        &mut mesh,
        Vec2::new(stand_half_w, foot_depth * 0.5),
        13.0 * MM,
        foot_t * 0.5,
        1.6 * MM,
        Mat4::from_translation(Vec3::new(0.0, y_bottom + pad_t + foot_t * 0.5, foot_z)) * lie_flat,
        body_al,
        body_al,
        edge_al,
    );
    for side in [-1.0f32, 1.0] {
        slab(
            &mut mesh,
            Vec2::new(8.0 * MM, foot_depth * 0.5 - 10.0 * MM),
            4.0 * MM,
            pad_t * 0.5,
            0.4 * MM,
            Mat4::from_translation(Vec3::new(side * (stand_half_w - 14.0 * MM), y_bottom + pad_t * 0.5, foot_z)) * lie_flat,
            foot_pad,
            foot_pad,
            foot_pad,
        );
    }
    // Where the upright meets the foot's top the metal sweeps round, in front and behind: the
    // stand is one piece, an upturned T from the side.
    fillet(&mut mesh, stand_half_w, foot_top, upright_front, 14.0 * MM, 1.0, body_al);
    fillet(&mut mesh, stand_half_w, foot_top, upright_front - upright_half_t * 2.0, 14.0 * MM, -1.0, body_al);

    // The upright stands a hand's width behind the panel and the arm meets it: both keep light
    // off the panel's back, softly behind the upright and closely round the arm.
    shaded_back(
        &mut mesh,
        &back_rim,
        d.corner_r + 1.0 * MM,
        &Occluders {
            plate: (Vec2::new(-stand_half_w, upright_bottom), Vec2::new(stand_half_w, upright_top)),
            opening: (Vec2::new(-hole_half_w, -168.0 * MM - 46.0 * MM), Vec2::new(hole_half_w, -168.0 * MM + 46.0 * MM)),
            arm: (Vec2::new(-arm_half_w, arm_y - arm_half_h), Vec2::new(arm_half_w, arm_y + arm_half_h)),
            gap: arm_len,
        },
        body_al,
    );

    // Bead-blasted aluminium: a fine grain on the metal faces.
    for v in &mut mesh.vertices {
        if (v.material - MAT_PBR).abs() < 0.1 && v.pbr[0] > 0.4 && v.pbr[1] > 0.2 && v.uv[0] > -1.0 {
            v.uv[1] = 0.5;
        }
    }

    mesh
}

/// What stands behind the panel, in the panel's x and y (each a rectangle's two corners), and
/// how far behind.
pub(crate) struct Occluders {
    pub plate: (Vec2, Vec2),
    pub opening: (Vec2, Vec2),
    pub arm: (Vec2, Vec2),
    pub gap: f32,
}

/// How much of the light a point of the panel's back would get from behind is cut off by a
/// rectangle parallel to it, `gap` behind: 0 none .. 1 all (the cosine-weighted share of the
/// half-space the rectangle fills).
fn cover(at: Vec2, rect: (Vec2, Vec2), gap: f32) -> f32 {
    // From under one corner of an a by b rectangle; any other point is four of these.
    let corner = |a: f32, b: f32| {
        let (sign, a, b) = (a.signum() * b.signum(), a.abs() / gap, b.abs() / gap);
        let (ra, rb) = ((1.0 + a * a).sqrt(), (1.0 + b * b).sqrt());
        sign * (a / ra * (b / ra).atan() + b / rb * (a / rb).atan()) / (2.0 * PI)
    };
    let (lo, hi) = (rect.0 - at, rect.1 - at);
    (corner(hi.x, hi.y) - corner(lo.x, hi.y) - corner(hi.x, lo.y) + corner(lo.x, lo.y)).clamp(0.0, 1.0)
}

/// Takes the back face off the slab just made (the last thing in the mesh: a fan from its
/// middle to its rim) and gives the rim, for a face made another way.
pub(crate) fn take_back_face(mesh: &mut Mesh) -> Vec<Vec3> {
    let middle = mesh.indices[mesh.indices.len() - 3] as usize;
    let rim = mesh.vertices.len() - middle - 1;
    mesh.indices.truncate(mesh.indices.len() - rim * 3);
    mesh.vertices[middle + 1..].iter().map(|v| Vec3::from(v.pos)).collect()
}

/// The panel's back face inside `rim`, darkened point by point where the stand keeps light off
/// it (the shader's baked contact shadow): a fine sheet `margin` inside the rim, joined to the
/// rim's own points so the face meets the sides with no gap.
pub(crate) fn shaded_back(mesh: &mut Mesh, rim: &[Vec3], margin: f32, behind: &Occluders, part: Part) {
    let z = rim[0].z;
    // (About the rim's middle, which is the origin but on a panel off centre, the iMac's.)
    let (lo, hi) = rim.iter().fold((Vec2::INFINITY, Vec2::NEG_INFINITY), |(lo, hi), p| (lo.min(p.truncate()), hi.max(p.truncate())));
    let mid = if (lo.y + hi.y).abs() < 1e-5 { Vec2::ZERO } else { Vec2::new(0.0, (lo.y + hi.y) * 0.5) };
    let reach = rim.iter().fold(Vec2::ZERO, |m, p| m.max((p.truncate() - mid).abs()));
    let half = reach - Vec2::splat(margin);
    let cell = 5.0 * MM;
    let (nx, ny) = ((half.x * 2.0 / cell).ceil() as usize, (half.y * 2.0 / cell).ceil() as usize);
    let first = mesh.vertices.len() as u32;
    for j in 0..=ny {
        for i in 0..=nx {
            let at = mid + Vec2::new(-half.x + half.x * 2.0 * i as f32 / nx as f32, -half.y + half.y * 2.0 * j as f32 / ny as f32);
            // The upright (less its opening) is bright metal itself, lit from the far side: it
            // takes away most of what it covers, not all.
            let plate = cover(at, behind.plate, behind.gap) - cover(at, behind.opening, behind.gap);
            // The arm is a wall standing on the back: half the light at its foot, none lost a
            // few of its heights away.
            let out = (behind.arm.0 - at).max(at - behind.arm.1).max(Vec2::ZERO).length();
            let reach = (behind.arm.1.y - behind.arm.0.y) * 1.4;
            let arm = 0.5 * (1.0 - out / (out * out + reach * reach).sqrt()) * (-out / (reach * 1.6)).exp();
            let shade = 1.0 - (1.0 - 0.78 * plate.max(0.0)) * (1.0 - 0.62 * arm);
            // (None at the sheet's edge: the strip between it and the rim is plain.)
            let edge = (half - (at - mid).abs()).min_element();
            let mut v = vertex(at.extend(z), Vec3::NEG_Z, part);
            v.uv[0] = shade * (edge / (10.0 * MM)).clamp(0.0, 1.0);
            mesh.vertices.push(v);
        }
    }
    let row = nx as u32 + 1;
    let mut faces: Vec<[u32; 3]> = Vec::new();
    for j in 0..ny as u32 {
        for i in 0..nx as u32 {
            let a = first + j * row + i;
            faces.push([a, a + 1, a + row]);
            faces.push([a + 1, a + row + 1, a + row]);
        }
    }
    // The strip between: the sheet's edge and the rim, each walked once round from the same
    // side, a triangle to whichever's next point comes first.
    let mut inner: Vec<u32> = (0..=nx as u32).map(|i| first + i).collect();
    inner.extend((1..=ny as u32).map(|j| first + j * row + nx as u32));
    inner.extend((0..nx as u32).rev().map(|i| first + ny as u32 * row + i));
    inner.extend((1..ny as u32).rev().map(|j| first + j * row));
    let outer_first = mesh.vertices.len() as u32;
    for p in rim {
        mesh.vertices.push(vertex(*p, Vec3::NEG_Z, part));
    }
    let mut outer: Vec<u32> = (0..rim.len() as u32).map(|i| outer_first + i).collect();
    // (Where a point is round its own outline, each outline squared up first: the sheet's
    // corners and the rim's then fall at the same four angles, so no triangle reaches from one
    // side of the sheet across its corner to another.)
    let angle = |mesh: &Mesh, i: u32| {
        let p = mesh.vertices[i as usize].pos;
        let own = if i >= outer_first { reach } else { half };
        ((p[1] - mid.y) / own.y).atan2(p[0] / own.x)
    };
    let around = |mesh: &Mesh, a: u32, b: u32, c: u32| {
        let p = |i: u32| Vec2::new(mesh.vertices[i as usize].pos[0], mesh.vertices[i as usize].pos[1]);
        (p(b) - p(a)).perp_dot(p(c) - p(a))
    };
    for ring in [&mut inner, &mut outer] {
        if around(mesh, ring[0], ring[ring.len() / 3], ring[ring.len() * 2 / 3]) < 0.0 {
            ring.reverse();
        }
        let start = (0..ring.len()).min_by(|a, b| angle(mesh, ring[*a]).total_cmp(&angle(mesh, ring[*b]))).unwrap_or(0);
        ring.rotate_left(start);
    }
    let (no, ni) = (outer.len(), inner.len());
    let next = |mesh: &Mesh, ring: &[u32], k: usize| if k + 1 >= ring.len() { PI * 3.0 } else { angle(mesh, ring[k + 1]) };
    let (mut i, mut j) = (0, 0);
    while i < no || j < ni {
        let step_outer = j == ni || (i < no && next(mesh, &outer, i) <= next(mesh, &inner, j));
        if step_outer {
            faces.push([outer[i % no], outer[(i + 1) % no], inner[j % ni]]);
            i += 1;
        } else {
            faces.push([outer[i % no], inner[(j + 1) % ni], inner[j % ni]]);
            j += 1;
        }
    }
    // Facing out of the back (clockwise in x and y).
    // (Summed in f64: thousands of equal small areas added in f32 drift by more than the check allows.)
    let mut covered = 0.0f64;
    for [a, b, c] in faces {
        let turn = around(mesh, a, b, c);
        covered += turn.abs() as f64 * 0.5;
        if turn > 0.0 {
            mesh.indices.extend_from_slice(&[a, c, b]);
        } else if turn < 0.0 {
            mesh.indices.extend_from_slice(&[a, b, c]);
        }
    }
    // The face covers what the rim encloses, once.
    let enclosed: f64 = (0..no).map(|k| {
        let p = |i: u32| Vec2::new(mesh.vertices[i as usize].pos[0], mesh.vertices[i as usize].pos[1]);
        p(outer[k]).perp_dot(p(outer[(k + 1) % no])) as f64 * 0.5
    }).sum();
    debug_assert!((covered - enclosed).abs() < enclosed * 1e-4, "the back face covers {covered} of {enclosed}");
}

/// Where the vents' rows sit across the edge (a little behind its middle), and their spacing.
const VENT_Z: f32 = -0.7 * MM;
const VENT_PITCH: f32 = 1.902 * MM;
const VENT_ROW_PITCH: f32 = 1.81 * MM;
const VENT_ROWS: usize = 9;

/// How many holes a vent's long rows have on a panel `half_w` wide: they start 6.8 mm inside
/// each end (321 at 16:9).
fn vent_holes(half_w: f32) -> i32 {
    (((half_w * 2.0 - 13.6 * MM) / VENT_PITCH).floor() as i32 + 1).max(2)
}

/// Half the width and half the depth the holes of a vent cover.
fn vent_extent(half_w: f32) -> (f32, f32) {
    (vent_holes(half_w) as f32 * VENT_PITCH * 0.5, VENT_ROWS as f32 * VENT_ROW_PITCH * 0.5)
}

/// A vent's rows of holes at height `y`, facing up or down, in a sheet of `part`. Each row is
/// its own strip, carrying where its holes are for the shader, which draws them (and the tone
/// they average to once they are finer than a pixel). Every other row is a hole shorter and
/// starts half a pitch in.
fn vent(mesh: &mut Mesh, half_w: f32, y: f32, up: bool, part: Part) {
    let long = vent_holes(half_w);
    let reach = VENT_ROW_PITCH * 0.5 / VENT_PITCH;
    for row in 0..VENT_ROWS {
        let holes = long - (row % 2) as i32;
        let half = holes as f32 * VENT_PITCH * 0.5;
        let z = VENT_Z + (row as f32 - (VENT_ROWS - 1) as f32 * 0.5) * VENT_ROW_PITCH;
        let b = mesh.vertices.len() as u32;
        for (x, zz, u, v) in [
            (-half, z + VENT_ROW_PITCH * 0.5, 0.0, 0.5 + reach),
            (half, z + VENT_ROW_PITCH * 0.5, holes as f32, 0.5 + reach),
            (half, z - VENT_ROW_PITCH * 0.5, holes as f32, 0.5 - reach),
            (-half, z - VENT_ROW_PITCH * 0.5, 0.0, 0.5 - reach),
        ] {
            let mut vert = vertex(Vec3::new(x, y, zz), if up { Vec3::Y } else { Vec3::NEG_Y }, part);
            vert.uv = [-(PERFORATED + u), v];
            mesh.vertices.push(vert);
        }
        mesh.indices.extend_from_slice(&if up { [b, b + 1, b + 2, b, b + 2, b + 3] } else { [b, b + 2, b + 1, b, b + 3, b + 2] });
    }
}

/// A bolt of lightning, one unit tall about its middle, anticlockwise.
const BOLT: [[f32; 2]; 6] = [[0.2, 0.5], [-0.3, -0.06], [-0.02, -0.06], [-0.2, -0.5], [0.3, 0.06], [0.02, 0.06]];

/// A flat band `width` wide just inside `outline` (anticlockwise in `xf`'s x and y), facing
/// along its z.
pub(crate) fn band(mesh: &mut Mesh, xf: Mat4, outline: &[(Vec2, Vec2)], width: f32, part: Part) {
    let base = mesh.vertices.len() as u32;
    let normal = xf.transform_vector3(Vec3::Z);
    for (p, n) in outline {
        let inner = *p - *n * width;
        mesh.vertices.push(vertex(xf.transform_point3(p.extend(0.0)), normal, part));
        mesh.vertices.push(vertex(xf.transform_point3(inner.extend(0.0)), normal, part));
    }
    let count = outline.len() as u32;
    for i in 0..count {
        let (a, b) = (base + 2 * i, base + 2 * ((i + 1) % count));
        mesh.indices.extend_from_slice(&[a, b, b + 1, a, b + 1, a + 1]);
    }
}

/// A ring about `xf`'s z, from (radius, height) `inner` to `outer`, facing along z: flat when
/// the two heights match, a cone's cut otherwise.
pub(crate) fn annulus(mesh: &mut Mesh, xf: Mat4, inner: (f32, f32), outer: (f32, f32), segs: u32, part: Part) {
    let base = mesh.vertices.len() as u32;
    let (run, rise) = (outer.0 - inner.0, outer.1 - inner.1);
    for i in 0..segs {
        let a = i as f32 / segs as f32 * std::f32::consts::TAU;
        let dir = Vec3::new(a.cos(), a.sin(), 0.0);
        let normal = xf.transform_vector3(dir * -rise + Vec3::Z * run);
        mesh.vertices.push(vertex(xf.transform_point3(dir * inner.0 + Vec3::Z * inner.1), normal, part));
        mesh.vertices.push(vertex(xf.transform_point3(dir * outer.0 + Vec3::Z * outer.1), normal, part));
    }
    for i in 0..segs {
        let (a, b) = (base + 2 * i, base + 2 * ((i + 1) % segs));
        mesh.indices.extend_from_slice(&[a, a + 1, b + 1, a, b + 1, b]);
    }
}

/// A flat disc at `xf`'s origin, facing along its z.
pub(crate) fn disc(mesh: &mut Mesh, xf: Mat4, radius: f32, segs: u32, part: Part) {
    let base = mesh.vertices.len() as u32;
    let normal = xf.transform_vector3(Vec3::Z);
    mesh.vertices.push(vertex(xf.transform_point3(Vec3::ZERO), normal, part));
    for i in 0..segs {
        let a = i as f32 / segs as f32 * std::f32::consts::TAU;
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(a.cos() * radius, a.sin() * radius, 0.0)), normal, part));
    }
    for i in 0..segs {
        mesh.indices.extend_from_slice(&[base, base + 1 + i, base + 1 + (i + 1) % segs]);
    }
}

/// A rectangle about the origin with its two top corners rounded to `r`, anticlockwise from its
/// bottom right corner: (point, outward normal). The square bottom corners are each two points,
/// one per side they join.
pub(crate) fn tombstone(half_w: f32, half_h: f32, r: f32, steps: usize) -> Vec<(Vec2, Vec2)> {
    let mut out = vec![(Vec2::new(half_w, -half_h), Vec2::X)];
    for (cx, start) in [(half_w - r, 0.0f32), (-half_w + r, FRAC_PI_2)] {
        for s in 0..=steps {
            let a = start + s as f32 / steps as f32 * FRAC_PI_2;
            let n = Vec2::new(a.cos(), a.sin());
            out.push((Vec2::new(cx, half_h - r) + n * r, n));
        }
    }
    out.push((Vec2::new(-half_w, -half_h), Vec2::NEG_X));
    out.push((Vec2::new(-half_w, -half_h), Vec2::NEG_Y));
    out.push((Vec2::new(half_w, -half_h), Vec2::NEG_Y));
    out
}

/// An upright round-ended outline about `centre`, anticlockwise: (point, outward normal). Each
/// end is a half circle of `steps` spans.
pub(crate) fn stadium(half_w: f32, half_h: f32, centre: Vec2, steps: usize) -> Vec<(Vec2, Vec2)> {
    let r = half_w.min(half_h);
    let lift = half_h - r;
    let mut out = Vec::with_capacity(2 * (steps + 1));
    for (end, start) in [(1.0f32, 0.0f32), (-1.0, PI)] {
        for s in 0..=steps {
            let a = start + s as f32 / steps as f32 * PI;
            let n = Vec2::new(a.cos(), a.sin());
            out.push((centre + Vec2::new(0.0, end * lift) + n * r, n));
        }
    }
    out
}

/// A plate (its outline `outer` in x and y, anticlockwise, with outward normals) with an opening
/// `hole` cut through it (the same, inside it), `half_t` thick each way along z. `bevels` are the
/// widths of the cut round the outline and round the opening. Faces are `face`, the outline's
/// wall and bevel `edge`, the opening's wall and bevel `cut`.
#[allow(clippy::too_many_arguments)]
pub(crate) fn holed_plate(
    mesh: &mut Mesh,
    outer: &[(Vec2, Vec2)],
    hole: &[(Vec2, Vec2)],
    half_t: f32,
    bevels: (f32, f32),
    xf: Mat4,
    face: Part,
    edge: Part,
    cut: Part,
) {
    let (bo, bh) = bevels;
    let quad = |mesh: &mut Mesh, pts: [(Vec3, Vec3); 4], part: Part| {
        let b = mesh.vertices.len() as u32;
        for (p, n) in pts {
            mesh.vertices.push(vertex(xf.transform_point3(p), xf.transform_vector3(n), part));
        }
        mesh.indices.extend_from_slice(&[b, b + 1, b + 2, b, b + 2, b + 3]);
    };
    // (The outline's first point has to see the opening's first point: the cut between them
    // must not cross the opening.)
    // Both faces: the outline (drawn in by its bevel) round to its start, across to the opening
    // (let out by its bevel), round that the other way and back.
    let rim: Vec<Vec2> = outer.iter().map(|(p, n)| *p - *n * bo).collect();
    let lip: Vec<Vec2> = hole.iter().map(|(p, n)| *p + *n * bh).collect();
    let mut points = rim.clone();
    points.push(rim[0]);
    points.push(lip[0]);
    points.extend(lip[1..].iter().rev());
    points.push(lip[0]);
    let triangles = crate::hardware::ears(&points);
    for (z, normal, flip) in [(half_t, Vec3::Z, false), (-half_t, Vec3::NEG_Z, true)] {
        let c = mesh.vertices.len() as u32;
        for p in &points {
            mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, z)), xf.transform_vector3(normal), face));
        }
        for [i, j, k] in &triangles {
            let (i, j, k) = (c + *i as u32, c + *j as u32, c + *k as u32);
            mesh.indices.extend_from_slice(&if flip { [i, k, j] } else { [i, j, k] });
        }
    }
    // Round the outline: the back bevel, the wall, the front bevel.
    let n = outer.len();
    for i in 0..n {
        let ((p0, n0), (p1, n1)) = (outer[i], outer[(i + 1) % n]);
        let at = |p: Vec2, z: f32| Vec3::new(p.x, p.y, z);
        let (w0, w1) = (n0.extend(0.0), n1.extend(0.0));
        let wall = half_t - bo;
        quad(mesh, [(at(p0, -wall), w0), (at(p1, -wall), w1), (at(p1, wall), w1), (at(p0, wall), w0)], edge);
        let (f0, f1) = (n0.extend(1.0), n1.extend(1.0));
        quad(mesh, [(at(p0, wall), f0), (at(p1, wall), f1), (at(p1 - n1 * bo, half_t), f1), (at(p0 - n0 * bo, half_t), f0)], edge);
        let (b0, b1) = (n0.extend(-1.0), n1.extend(-1.0));
        quad(mesh, [(at(p0 - n0 * bo, -half_t), b0), (at(p1 - n1 * bo, -half_t), b1), (at(p1, -wall), b1), (at(p0, -wall), b0)], edge);
    }
    // Through the opening, facing into it: the same three bands, wound the other way.
    let n = hole.len();
    for i in 0..n {
        let ((p0, n0), (p1, n1)) = (hole[i], hole[(i + 1) % n]);
        let at = |p: Vec2, z: f32| Vec3::new(p.x, p.y, z);
        let (w0, w1) = ((-n0).extend(0.0), (-n1).extend(0.0));
        let wall = half_t - bh;
        quad(mesh, [(at(p1, -wall), w1), (at(p0, -wall), w0), (at(p0, wall), w0), (at(p1, wall), w1)], cut);
        let (f0, f1) = ((-n0).extend(1.0), (-n1).extend(1.0));
        quad(mesh, [(at(p1, wall), f1), (at(p0, wall), f0), (at(p0 + n0 * bh, half_t), f0), (at(p1 + n1 * bh, half_t), f1)], cut);
        let (b0, b1) = ((-n0).extend(-1.0), (-n1).extend(-1.0));
        quad(mesh, [(at(p1 + n1 * bh, -half_t), b1), (at(p0 + n0 * bh, -half_t), b0), (at(p0, -wall), b0), (at(p1, -wall), b1)], cut);
    }
}

/// The hollow sweep of radius `r` between a floor at height `floor_y` and a wall at `wall_z`
/// facing along z (`facing` 1 for +z, -1 for -z), from `-half_w` to `half_w` across, with its
/// two ends closed.
fn fillet(mesh: &mut Mesh, half_w: f32, floor_y: f32, wall_z: f32, r: f32, facing: f32, part: Part) {
    let steps = 12;
    let (cy, cz) = (floor_y + r, wall_z + facing * r);
    let at = |k: usize| {
        let a = k as f32 / steps as f32 * FRAC_PI_2;
        (cy - r * a.cos(), cz - facing * r * a.sin(), Vec3::new(0.0, a.cos(), facing * a.sin()))
    };
    let front = facing > 0.0;
    for k in 0..steps {
        let ((y0, z0, n0), (y1, z1, n1)) = (at(k), at(k + 1));
        let b = mesh.vertices.len() as u32;
        mesh.vertices.push(vertex(Vec3::new(-half_w, y0, z0), n0, part));
        mesh.vertices.push(vertex(Vec3::new(half_w, y0, z0), n0, part));
        mesh.vertices.push(vertex(Vec3::new(half_w, y1, z1), n1, part));
        mesh.vertices.push(vertex(Vec3::new(-half_w, y1, z1), n1, part));
        mesh.indices.extend_from_slice(&if front { [b, b + 1, b + 2, b, b + 2, b + 3] } else { [b, b + 2, b + 1, b, b + 3, b + 2] });
        for side in [-1.0f32, 1.0] {
            let c = mesh.vertices.len() as u32;
            let x = side * half_w;
            mesh.vertices.push(vertex(Vec3::new(x, floor_y, wall_z), Vec3::X * side, part));
            mesh.vertices.push(vertex(Vec3::new(x, y0, z0), Vec3::X * side, part));
            mesh.vertices.push(vertex(Vec3::new(x, y1, z1), Vec3::X * side, part));
            mesh.indices.extend_from_slice(&if (side > 0.0) == front { [c, c + 2, c + 1] } else { [c, c + 1, c + 2] });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn xdr_dims_span_exact_two_units() {
        let d = dims(16.0 / 9.0);
        assert_eq!(d.model, DeviceSize::MonitorXdr);
        assert!((d.half_h - 1.0).abs() < 1e-5);
        assert!(d.centre_y < 0.0);
        let mesh = body(&d, DeviceColor::Silver, true);
        let min_y = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::INFINITY, f32::min);
        let max_y = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::NEG_INFINITY, f32::max);
        assert!((min_y - (d.centre_y - d.half_h)).abs() < 0.01, "min_y={min_y} expected {}", d.centre_y - d.half_h);
        assert!((max_y - (d.centre_y + d.half_h)).abs() < 0.01, "max_y={max_y} expected {}", d.centre_y + d.half_h);
    }

    /// True to the measurements: a 623 mm panel at 16:9, 22.4 mm thick, the upright 116 mm
    /// behind it, the foot's front 35 mm ahead of the glass and its back 29 mm behind the upright.
    #[test]
    fn xdr_is_true_to_size() {
        let d = dims(16.0 / 9.0);
        assert!((d.half_w * 2.0 / MM - 623.0).abs() < 1.0, "width {}", d.half_w * 2.0 / MM);
        let mesh = body(&d, DeviceColor::Silver, false);
        let z = |f: fn(f32, f32) -> f32, start: f32| mesh.vertices.iter().map(|v| v.pos[2]).fold(start, f) / MM;
        let (front, back) = (z(f32::max, f32::NEG_INFINITY), z(f32::min, f32::INFINITY));
        assert!((front - (11.2 + 35.0)).abs() < 0.5, "front {front}");
        assert!((back + (11.2 + 116.0 + 12.0 + 29.0 - 0.2)).abs() < 0.5, "back {back}");
    }

    /// Every triangle is well formed: no index out of range, no normal of zero length.
    #[test]
    fn xdr_mesh_is_sound() {
        for aspect in [16.0 / 9.0, 1.6, 0.75, 2.4] {
            let d = dims(aspect);
            for color in [DeviceColor::Silver, DeviceColor::Black] {
                let mesh = body(&d, color, true);
                assert_eq!(mesh.indices.len() % 3, 0);
                assert!(mesh.indices.iter().all(|i| (*i as usize) < mesh.vertices.len()));
                assert!(mesh.vertices.iter().all(|v| Vec3::from(v.normal).length() > 0.9), "aspect {aspect}");
            }
        }
    }

    /// The upright's opening is open: nothing of the stand covers its middle. (The plate's two
    /// faces are cut from one outline joined to the opening's; a join that crosses the opening
    /// fills part of it.)
    #[test]
    fn xdr_opening_is_open() {
        for aspect in [16.0 / 9.0, 0.75] {
            let d = dims(aspect);
            let mesh = body(&d, DeviceColor::Silver, true);
            let behind_panel = -d.half_depth - 100.0 * MM;
            for at in [Vec2::new(0.0, -168.0 * MM), Vec2::new(-10.0 * MM, -200.0 * MM), Vec2::new(12.0 * MM, -135.0 * MM)] {
                for t in mesh.indices.chunks_exact(3) {
                    let p: Vec<Vec3> = t.iter().map(|i| Vec3::from(mesh.vertices[*i as usize].pos)).collect();
                    if p.iter().any(|v| v.z > behind_panel) {
                        continue;
                    }
                    let (a, b, c) = (p[0].truncate(), p[1].truncate(), p[2].truncate());
                    let side = |u: Vec2, v: Vec2| (v - u).perp_dot(at - u);
                    let (s0, s1, s2) = (side(a, b), side(b, c), side(c, a));
                    let inside = (s0 > 0.0 && s1 > 0.0 && s2 > 0.0) || (s0 < 0.0 && s1 < 0.0 && s2 < 0.0);
                    assert!(!inside, "aspect {aspect}: a triangle covers the opening at {at}");
                }
            }
        }
    }

    /// The back face (a shaded sheet joined to the slab's rim) covers the whole back once: its
    /// triangles' areas add up to the rim's, and none is turned over.
    #[test]
    fn xdr_back_face_is_whole() {
        for aspect in [16.0 / 9.0, 0.75, 2.4] {
            let d = dims(aspect);
            let mesh = body(&d, DeviceColor::Silver, false);
            let back = -d.half_depth;
            let (mut area, mut reach) = (0.0f64, Vec2::ZERO);
            for t in mesh.indices.chunks_exact(3) {
                let v: Vec<&crate::mesh::Vertex> = t.iter().map(|i| &mesh.vertices[*i as usize]).collect();
                if v.iter().any(|v| (v.pos[2] - back).abs() > 1e-6 || v.normal[2] > -0.99) {
                    continue;
                }
                let p: Vec<Vec2> = v.iter().map(|v| Vec2::new(v.pos[0], v.pos[1])).collect();
                let turn = (p[1] - p[0]).perp_dot(p[2] - p[0]);
                assert!(turn < 0.0, "aspect {aspect}: a back triangle faces in");
                area += -turn as f64 * 0.5;
                reach = p.iter().fold(reach, |m, q| m.max(q.abs()));
            }
            // (The rim is a rectangle with its corners rounded: a little less than the rectangle.)
            let whole = (reach.x * reach.y * 4.0) as f64;
            assert!(reach.x > d.half_w * 0.98 && reach.y > PANEL_H * 0.49);
            assert!(area < whole && area > whole * 0.995, "aspect {aspect}: {area} of {whole}");
        }
    }

    /// Each vent's long rows start and end the same distance inside the panel's ends, whatever
    /// the screen's shape.
    #[test]
    fn xdr_vents_stay_inside_the_panel() {
        for aspect in [16.0 / 9.0, 1.6, 0.75, 2.4] {
            let d = dims(aspect);
            let (half_w, half_d) = vent_extent(d.half_w);
            // (The first hole's middle is 6.8 mm in at most, a pitch less at least; the strip
            // reaches half a pitch past it.)
            let margin = (d.half_w - half_w) / MM;
            assert!(margin > 5.8 && margin < 6.9, "aspect {aspect}: {margin} mm");
            assert!(half_d + VENT_Z.abs() < d.half_depth - 2.0 * MM);
            let mesh = body(&d, DeviceColor::Silver, true);
            let strips = mesh.vertices.iter().filter(|v| v.uv[0] < -1.5).count();
            assert_eq!(strips, 2 * VENT_ROWS * 4);
        }
    }
}
