//! Procedural 3D Studio Display: a flat-sided machined aluminium enclosure with a thin silver
//! perimeter around edge-to-edge black glass, subtle top webcam, rear hinge boss, and the iconic
//! L-shaped aluminium stand with a real cable pass-through opening and weighted foot resting flat
//! on the desk.
//!
//! The screen stays centred at `(0, 0)` in device space (as on every other device) so camera
//! framing, screen-space highlights and taps line up automatically; `centre_y` is negative so the
//! bounding box covers from the panel's top down to the stand foot's underside (`half_h == 1`).

use crate::laptop::{slab, vertex, Part};
use crate::mesh::{DeviceColor, DeviceSize, Mesh, PhoneDims, MAT_CUTOUT, MAT_GLASS, MAT_PBR};
use glam::{Mat4, Vec2, Vec3};

/// Millimetres to world units: total height from panel top to foot bottom is 478 mm = 2.0 units.
const MM: f32 = 2.0 / 478.0;

/// Panel height (362 mm) and clearance under the panel to the desk (116 mm).
const PANEL_H: f32 = 362.0 * MM;
const STAND_CLEARANCE: f32 = 116.0 * MM;
const BEZEL: f32 = 13.0 * MM;
const HALF_DEPTH: f32 = 8.4 * MM;

/// A 3D Studio Display whose active screen has `screen_aspect` (width / height).
pub fn dims(screen_aspect: f32) -> PhoneDims {
    let panel_half_h = PANEL_H * 0.5;
    let screen_half_h = panel_half_h - BEZEL;
    let screen_half_w = screen_aspect.clamp(0.4, 3.2) * screen_half_h;
    let half_w = screen_half_w + BEZEL;
    // Top of panel: +panel_half_h; underside of foot: -(panel_half_h + STAND_CLEARANCE).
    // Total span is PANEL_H + STAND_CLEARANCE = 2.0 -> half_h = 1.0.
    let centre_y = -STAND_CLEARANCE * 0.5;
    PhoneDims {
        half_w,
        half_h: 1.0,
        corner_r: 3.2 * MM,
        half_depth: HALF_DEPTH,
        edge_r: 1.0 * MM,
        screen_inset: BEZEL,
        screen: Vec2::new(screen_half_w, screen_half_h),
        // Slightly proud of the black front glass pane.
        screen_z: HALF_DEPTH + 0.9 * MM,
        flat: false,
        hardware_scale: 1.0,
        model: DeviceSize::Monitor,
        base: None,
        centre_y,
    }
}

/// Anodised aluminium finish for the enclosure and stand.
pub(crate) fn aluminium(color: DeviceColor) -> ([f32; 3], [f32; 2]) {
    match color {
        DeviceColor::Black | DeviceColor::Obsidian => ([0.11, 0.115, 0.125], [0.58, 0.40]),
        _ => ([0.54, 0.55, 0.57], [0.58, 0.34]),
    }
}

/// Slightly brighter machined chamfer highlight finish.
pub(crate) fn chamfer_metal(color: DeviceColor) -> ([f32; 3], [f32; 2]) {
    match color {
        DeviceColor::Black | DeviceColor::Obsidian => ([0.15, 0.155, 0.165], [0.68, 0.26]),
        _ => ([0.62, 0.63, 0.65], [0.68, 0.22]),
    }
}

/// Builds the 3D Studio Display body (enclosure + glass front + webcam + stand + foot).
pub fn body(d: &PhoneDims, color: DeviceColor, _logo: bool) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let (al_col, al_pbr) = aluminium(color);
    let (ch_col, ch_pbr) = chamfer_metal(color);

    let panel_half_h = PANEL_H * 0.5;
    let body_al: Part = (MAT_PBR, al_col, al_pbr);
    let edge_al: Part = (MAT_PBR, ch_col, ch_pbr);
    let dark_recess: Part = (MAT_PBR, [0.025, 0.026, 0.028], [0.15, 0.72]);
    let foot_pad: Part = (MAT_PBR, [0.035, 0.036, 0.038], [0.0, 0.88]);
    let glass: Part = (MAT_GLASS, [0.0; 3], [0.0; 2]);
    let cutout: Part = (MAT_CUTOUT, [0.002, 0.002, 0.003], [0.0; 2]);

    // 1. Main machined aluminium enclosure.
    slab(
        &mut mesh,
        Vec2::new(d.half_w, panel_half_h),
        d.corner_r,
        d.half_depth,
        d.edge_r,
        Mat4::IDENTITY,
        body_al,
        body_al,
        edge_al,
    );

    // 2. Edge-to-edge front cover glass inset just inside the aluminium rim so a crisp silver
    //    perimeter frames the black bezel.
    let rim = 1.6 * MM;
    let glass_half_t = 0.45 * MM;
    slab(
        &mut mesh,
        Vec2::new(d.half_w - rim, panel_half_h - rim),
        (d.corner_r - rim).max(0.8 * MM),
        glass_half_t,
        0.35 * MM,
        Mat4::from_translation(Vec3::new(0.0, 0.0, d.half_depth + 0.15 * MM)),
        glass,
        glass,
        glass,
    );

    // 3. Center Stage webcam dot centred in the top black bezel.
    let cam_y = d.screen.y + BEZEL * 0.5;
    let cam_z = d.half_depth + 0.65 * MM;
    push_disc(&mut mesh, Vec3::new(0.0, cam_y, cam_z), 2.1 * MM, 20, (MAT_PBR, [0.015, 0.018, 0.024], [0.2, 0.2]));
    push_disc(&mut mesh, Vec3::new(0.0, cam_y, cam_z + 0.15 * MM), 1.05 * MM, 16, cutout);

    // 4. Subtle top rear thermal vent strip along the back edge.
    let vent_w = (d.half_w * 0.42).min(130.0 * MM);
    slab(
        &mut mesh,
        Vec2::new(vent_w, 1.8 * MM),
        0.8 * MM,
        0.4 * MM,
        0.2 * MM,
        Mat4::from_translation(Vec3::new(0.0, panel_half_h - 9.0 * MM, -d.half_depth - 0.1 * MM)),
        dark_recess,
        dark_recess,
        dark_recess,
    );

    // 5. Rear hinge housing & neck arm (L-shaped tilt-adjustable stand).
    let y_bottom = -panel_half_h - STAND_CLEARANCE;
    let foot_t = 4.4 * MM;
    let pad_t = 1.4 * MM;
    let foot_top_y = y_bottom + pad_t + foot_t;
    let foot_half_w = (106.0 * MM).min(d.half_w * 0.42);
    let foot_depth = 168.0 * MM;
    // Foot sits cleanly centred slightly behind the screen plane for balanced silhouette.
    let foot_center_z = -40.0 * MM;
    let foot_back_z = foot_center_z - foot_depth * 0.5;

    // Rear hinge mount boss recessed into the back of the display.
    let hinge_y = -18.0 * MM;
    let neck_half_w = (62.0 * MM).min(foot_half_w * 0.68);
    let neck_half_t = 3.8 * MM;
    slab(
        &mut mesh,
        Vec2::new(neck_half_w * 0.88, 15.0 * MM),
        4.0 * MM,
        10.0 * MM,
        1.5 * MM,
        Mat4::from_translation(Vec3::new(0.0, hinge_y, -d.half_depth - 8.5 * MM)),
        body_al,
        body_al,
        edge_al,
    );

    // Neck arm runs from the rear hinge boss smoothly down to just inside the foot's rear edge.
    let neck_top = Vec3::new(0.0, hinge_y - 4.0 * MM, -d.half_depth - 16.0 * MM);
    let neck_bot = Vec3::new(0.0, foot_top_y - 2.0 * MM, foot_back_z + 24.0 * MM);
    let neck_vec = neck_bot - neck_top;
    let neck_len = neck_vec.length();
    let neck_angle = (-neck_vec.z).atan2(-neck_vec.y);
    let neck_mid = (neck_top + neck_bot) * 0.5;
    let neck_xf = Mat4::from_translation(neck_mid) * Mat4::from_rotation_x(-neck_angle);

    // Real circular/oval cable pass-through hole in the lower portion of the neck, built cleanly
    // with a curved inner wall (segmented around a rounded stadium cutout) so light passes through
    // and there are no harsh square corners.
    let hole_r = 16.0 * MM;
    let hole_center_y = -neck_len * 0.22;
    let neck_half_h = neck_len * 0.5;
    push_holed_neck(&mut mesh, neck_half_w, neck_half_h, neck_half_t, hole_center_y, hole_r, neck_xf, body_al, edge_al);

    // 6. Horizontal machined aluminium foot plate (rotated so slab's Z thickness lies along Y).
    let foot_xf = Mat4::from_translation(Vec3::new(0.0, y_bottom + pad_t + foot_t * 0.5, foot_center_z))
        * Mat4::from_rotation_x(-std::f32::consts::FRAC_PI_2);
    slab(
        &mut mesh,
        Vec2::new(foot_half_w, foot_depth * 0.5),
        7.5 * MM,
        foot_t * 0.5,
        1.2 * MM,
        foot_xf,
        body_al,
        body_al,
        edge_al,
    );

    // 7. Dark non-slip elastomer rubber pad underneath the foot, resting dead-flat at `y_bottom`.
    let pad_xf = Mat4::from_translation(Vec3::new(0.0, y_bottom + pad_t * 0.5, foot_center_z))
        * Mat4::from_rotation_x(-std::f32::consts::FRAC_PI_2);
    slab(
        &mut mesh,
        Vec2::new(foot_half_w - 3.5 * MM, foot_depth * 0.5 - 3.5 * MM),
        5.0 * MM,
        pad_t * 0.5,
        0.5 * MM,
        pad_xf,
        foot_pad,
        foot_pad,
        foot_pad,
    );

    // Apply subtle bead-blasted aluminium micro-grain to all metallic PBR surfaces.
    for v in &mut mesh.vertices {
        if (v.material - MAT_PBR).abs() < 0.1 && v.pbr[0] > 0.4 {
            v.uv[1] = 0.5;
        }
    }

    mesh
}

fn push_disc(mesh: &mut Mesh, center: Vec3, radius: f32, segs: u32, part: Part) {
    let base = mesh.vertices.len() as u32;
    mesh.vertices.push(vertex(center, Vec3::Z, part));
    for i in 0..segs {
        let a = i as f32 / segs as f32 * std::f32::consts::TAU;
        mesh.vertices.push(vertex(center + Vec3::new(a.cos() * radius, a.sin() * radius, 0.0), Vec3::Z, part));
    }
    for i in 0..segs {
        mesh.indices.extend_from_slice(&[base, base + 1 + i, base + 1 + (i + 1) % segs]);
    }
}

/// Builds the Studio Display's machined aluminium neck arm with a clean circular cable cutout
/// (front face, back face, outer side walls, and smooth cylindrical inner bore).
#[allow(clippy::too_many_arguments)]
fn push_holed_neck(
    mesh: &mut Mesh,
    hw: f32,
    hh: f32,
    ht: f32,
    hole_y: f32,
    hole_r: f32,
    xf: Mat4,
    face: Part,
    edge: Part,
) {
    let segs = 32u32;
    let hole_r = hole_r.min(hw * 0.65).min((hh - hole_y.abs()) * 0.7);
    let hole_c = Vec2::new(0.0, hole_y);
    // Project each ray from `hole_c` onto the outer rectangle `[-hw..hw] x [-hh..hh]` so front and
    // back faces tile cleanly as a single ring of quads around the circular cutout!
    let mut inner = Vec::with_capacity(segs as usize);
    let mut outer = Vec::with_capacity(segs as usize);
    for i in 0..segs {
        let a = i as f32 / segs as f32 * std::f32::consts::TAU;
        let d = Vec2::new(a.cos(), a.sin());
        inner.push(hole_c + d * hole_r);
        let tx = if d.x > 1e-5 { (hw - hole_c.x) / d.x } else if d.x < -1e-5 { (-hw - hole_c.x) / d.x } else { f32::INFINITY };
        let ty = if d.y > 1e-5 { (hh - hole_c.y) / d.y } else if d.y < -1e-5 { (-hh - hole_c.y) / d.y } else { f32::INFINITY };
        outer.push(hole_c + d * tx.min(ty));
    }
    let add_quad = |mesh: &mut Mesh, pts: [Vec3; 4], n: Vec3, part: Part| {
        let b = mesh.vertices.len() as u32;
        let wn = xf.transform_vector3(n);
        for p in pts {
            mesh.vertices.push(vertex(xf.transform_point3(p), wn, part));
        }
        mesh.indices.extend_from_slice(&[b, b + 1, b + 2, b, b + 2, b + 3]);
    };
    for i in 0..segs as usize {
        let j = (i + 1) % segs as usize;
        let (i0, i1, o0, o1) = (inner[i], inner[j], outer[i], outer[j]);
        // Front face (+Z)
        add_quad(mesh, [Vec3::new(i0.x, i0.y, ht), Vec3::new(o0.x, o0.y, ht), Vec3::new(o1.x, o1.y, ht), Vec3::new(i1.x, i1.y, ht)], Vec3::Z, face);
        // Back face (-Z)
        add_quad(mesh, [Vec3::new(i1.x, i1.y, -ht), Vec3::new(o1.x, o1.y, -ht), Vec3::new(o0.x, o0.y, -ht), Vec3::new(i0.x, i0.y, -ht)], -Vec3::Z, face);
        // Inner cylindrical bore (inward normal pointing toward `hole_c`)
        let b = mesh.vertices.len() as u32;
        let n0 = Vec3::new(-(i0.x - hole_c.x), -(i0.y - hole_c.y), 0.0).normalize();
        let n1 = Vec3::new(-(i1.x - hole_c.x), -(i1.y - hole_c.y), 0.0).normalize();
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(i0.x, i0.y, -ht)), xf.transform_vector3(n0), edge));
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(i0.x, i0.y, ht)), xf.transform_vector3(n0), edge));
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(i1.x, i1.y, ht)), xf.transform_vector3(n1), edge));
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(i1.x, i1.y, -ht)), xf.transform_vector3(n1), edge));
        mesh.indices.extend_from_slice(&[b, b + 1, b + 2, b, b + 2, b + 3]);
        // Outer perimeter wall
        let dir = (o1 - o0).normalize_or_zero();
        let out_n = Vec3::new(dir.y, -dir.x, 0.0);
        add_quad(mesh, [Vec3::new(o0.x, o0.y, ht), Vec3::new(o0.x, o0.y, -ht), Vec3::new(o1.x, o1.y, -ht), Vec3::new(o1.x, o1.y, ht)], out_n, edge);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn studio_display_dims_span_exact_two_units() {
        let d = dims(16.0 / 9.0);
        assert_eq!(d.model, DeviceSize::Monitor);
        assert!((d.half_h - 1.0).abs() < 1e-5);
        assert!(d.centre_y < 0.0);
        let mesh = body(&d, DeviceColor::Silver, false);
        assert!(!mesh.vertices.is_empty());
        let min_y = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::INFINITY, f32::min);
        let max_y = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::NEG_INFINITY, f32::max);
        assert!((min_y - (d.centre_y - d.half_h)).abs() < 0.01, "min_y={min_y} expected {}", d.centre_y - d.half_h);
        assert!((max_y - (d.centre_y + d.half_h)).abs() < 0.01, "max_y={max_y} expected {}", d.centre_y + d.half_h);
    }
}
