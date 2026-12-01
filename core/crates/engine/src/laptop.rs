//! Procedural laptop, for a recording of a computer's screen or a window on one: a thin lid with
//! a black glass bezel round the screen, and a base opened square to it, its keyboard and
//! trackpad on top. The lid is the device as far as the rest of the engine goes (the screen is
//! in its face, at its middle, as on a phone); the base stands out of its foot toward the camera
//! and the floor goes under it.

use crate::mesh::{outline, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_GLASS, MAT_PBR};
use glam::{Mat4, Vec2, Vec3};

/// The base under a laptop's lid: from the lid's foot toward the camera, `depth` deep and
/// `thickness` thick, its top level with the lid's bottom edge.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LaptopBase {
    pub depth: f32,
    pub thickness: f32,
    /// Where it starts: just behind the lid's back face (z).
    pub back_z: f32,
}

impl LaptopBase {
    /// Its front edge's z.
    pub fn front_z(&self) -> f32 {
        self.back_z + self.depth
    }
}

/// A laptop whose screen has `screen_aspect` (width / height). The lid is 2 units tall, as every
/// device is; a 14-inch laptop's lid is about 220 mm tall, so 1 mm is about 0.009 units.
pub fn dims(screen_aspect: f32) -> PhoneDims {
    let half_h = 1.0;
    // About 6 mm of bezel round a laptop's screen.
    let screen_inset = 0.05;
    let screen_half_h = half_h - screen_inset;
    let screen_half_w = screen_aspect.max(0.3) * screen_half_h;
    // The lid is about 7 mm thick.
    let half_depth = 0.03;
    PhoneDims {
        half_w: screen_half_w + screen_inset,
        half_h,
        corner_r: 0.075,
        half_depth,
        edge_r: 0.01,
        screen_inset,
        screen: Vec2::new(screen_half_w, screen_half_h),
        screen_z: half_depth + 0.0008,
        flat: false,
        hardware_scale: 1.0,
        model: DeviceSize::Laptop,
        // About 245 mm deep and 15 mm thick.
        base: Some(LaptopBase { depth: 2.2, thickness: 0.13, back_z: -half_depth - 0.04 }),
    }
}

/// The aluminium of the lid and the base, by finish.
fn metal(color: DeviceColor) -> ([f32; 3], [f32; 2]) {
    match color {
        DeviceColor::Black => ([0.16, 0.16, 0.17], [1.0, 0.42]),
        _ => ([0.80, 0.81, 0.83], [1.0, 0.34]),
    }
}

fn vertex(pos: Vec3, normal: Vec3, material: f32, color: [f32; 3], pbr: [f32; 2]) -> Vertex {
    Vertex { pos: pos.into(), normal: normal.normalize_or_zero().into(), uv: [0.0, 0.0], material, color, pbr }
}

/// A rounded slab (as the flat phone is built), placed by `xf`: its outline in x and y, its
/// thickness along z, the front face (+z) `front`, the back `back`, the sides `side`.
#[allow(clippy::too_many_arguments)]
fn slab(
    mesh: &mut Mesh,
    half: Vec2,
    corner_r: f32,
    half_depth: f32,
    edge_r: f32,
    xf: Mat4,
    front: (f32, [f32; 3], [f32; 2]),
    back: (f32, [f32; 3], [f32; 2]),
    side: (f32, [f32; 3], [f32; 2]),
) {
    let ring = outline(half.x, half.y, corner_r.min(half.x).min(half.y).max(edge_r + 1e-3), 10);
    let e = edge_r.min(half_depth * 0.9);
    let steps = 4;
    let mut profile: Vec<(f32, f32, f32, f32)> = Vec::new();
    for k in 0..=steps {
        let phi = -std::f32::consts::FRAC_PI_2 + k as f32 / steps as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((e - e * phi.cos(), -half_depth + e + e * phi.sin(), phi.cos(), phi.sin()));
    }
    for k in 0..=steps {
        let phi = k as f32 / steps as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((e - e * phi.cos(), half_depth - e + e * phi.sin(), phi.cos(), phi.sin()));
    }
    let base = mesh.vertices.len() as u32;
    let n = ring.len() as u32;
    for (inset, z, nxy, nz) in &profile {
        for (p, nrm) in &ring {
            let pos = *p - *nrm * *inset;
            let normal = Vec3::new(nrm.x * nxy, nrm.y * nxy, *nz);
            mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(pos.x, pos.y, *z)), xf.transform_vector3(normal), side.0, side.1, side.2));
        }
    }
    for j in 0..profile.len() as u32 - 1 {
        for i in 0..n {
            let a = base + j * n + i;
            let b = base + j * n + (i + 1) % n;
            mesh.indices.extend_from_slice(&[a, b, b + n, a, b + n, a + n]);
        }
    }
    let cap: Vec<Vec2> = ring.iter().map(|(p, nrm)| *p - *nrm * e).collect();
    for (z, normal, part, flip) in [(half_depth, Vec3::Z, front, false), (-half_depth, -Vec3::Z, back, true)] {
        let c = mesh.vertices.len() as u32;
        mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(0.0, 0.0, z)), xf.transform_vector3(normal), part.0, part.1, part.2));
        for p in &cap {
            mesh.vertices.push(vertex(xf.transform_point3(Vec3::new(p.x, p.y, z)), xf.transform_vector3(normal), part.0, part.1, part.2));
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

/// The lid, its bezel and camera, and the base with its keyboard and trackpad.
pub fn body(d: &PhoneDims, color: DeviceColor) -> Mesh {
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    let (alu, alu_pbr) = metal(color);
    let aluminium = (MAT_PBR, alu, alu_pbr);
    let glass = (MAT_GLASS, [0.0; 3], [0.0; 2]);
    // The lid: the bezel is the front glass; aluminium behind and round the edge.
    slab(&mut mesh, Vec2::new(d.half_w, d.half_h), d.corner_r, d.half_depth, d.edge_r, Mat4::IDENTITY, glass, aluminium, aluminium);
    // The camera, a dark dot in the bezel above the screen.
    let dark = (MAT_PBR, [0.01, 0.01, 0.012], [0.0, 0.25]);
    let cam_y = d.screen.y + d.screen_inset * 0.5;
    slab(&mut mesh, Vec2::splat(0.011), 0.011, 0.0006, 0.0002,
         Mat4::from_translation(Vec3::new(0.0, cam_y, d.half_depth + 0.0006)), dark, dark, dark);

    let Some(base) = d.base else { return mesh };
    // The base, level, its top meeting the lid's foot. Built as a slab lying on its back:
    // turned so its front face is the top (+y) and its outline runs from back (-z) to front.
    let top_y = -d.half_h;
    let centre = Vec3::new(0.0, top_y - base.thickness / 2.0, base.back_z + base.depth / 2.0);
    let lying = Mat4::from_translation(centre) * Mat4::from_rotation_x(-std::f32::consts::FRAC_PI_2);
    let deck = (MAT_PBR, alu, alu_pbr);
    slab(&mut mesh, Vec2::new(d.half_w, base.depth / 2.0), 0.08, base.thickness / 2.0, 0.035, lying, deck, aluminium, aluminium);
    // A dark hinge along the lid's foot.
    let hinge = (MAT_PBR, [0.03, 0.03, 0.035], [0.6, 0.5]);
    slab(&mut mesh, Vec2::new(d.half_w * 0.86, 0.022), 0.02, d.half_depth * 1.05, 0.01,
         Mat4::from_translation(Vec3::new(0.0, top_y + 0.012, 0.0)), hinge, hinge, hinge);

    // On the deck, from its back: the keyboard, then the trackpad. Positions as distance from
    // the deck's back edge (z) and across (x).
    let on_deck = |x: f32, from_back: f32, lift: f32| Vec3::new(x, top_y + lift, base.back_z + from_back);
    let key = (MAT_PBR, [0.018, 0.018, 0.02], [0.0, 0.55]);
    let width = d.half_w * 2.0 * 0.86;
    let (kb_back, kb_depth) = (base.depth * 0.08, base.depth * 0.40);
    let pitch_x = width / 14.0;
    let row_d = kb_depth / 6.0;
    for row in 0..6 {
        let z = kb_back + row_d * (row as f32 + 0.5);
        // The function row's keys are half height.
        let key_d = if row == 0 { row_d * 0.45 } else { row_d * 0.8 };
        let mut keys: Vec<(f32, f32)> = (0..14).map(|i| (-width / 2.0 + pitch_x * (i as f32 + 0.5), pitch_x * 0.8)).collect();
        if row == 5 {
            // The bottom row: modifiers either side of a long space bar.
            keys = vec![-6.0, -5.0, -4.0, -3.0, 3.0, 4.0, 5.5].into_iter().map(|i| (i * pitch_x, pitch_x * 0.8)).collect();
            keys.push((0.0, pitch_x * 5.0));
        }
        for (x, w) in keys {
            let at = on_deck(x, z, 0.004);
            slab(&mut mesh, Vec2::new(w / 2.0, key_d / 2.0), 0.006, 0.004, 0.002,
                 Mat4::from_translation(at) * Mat4::from_rotation_x(-std::f32::consts::FRAC_PI_2), key, key, key);
        }
    }
    // The trackpad: a wide glass-smooth plate, a shade off the deck, nearly flush with it.
    let pad = (MAT_PBR, [alu[0] * 0.92, alu[1] * 0.92, alu[2] * 0.93], [1.0, 0.22]);
    let pad_at = on_deck(0.0, kb_back + kb_depth + base.depth * 0.22, 0.0015);
    slab(&mut mesh, Vec2::new(width * 0.26, base.depth * 0.16), 0.03, 0.0015, 0.001,
         Mat4::from_translation(pad_at) * Mat4::from_rotation_x(-std::f32::consts::FRAC_PI_2), pad, pad, pad);
    mesh
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_screen_takes_the_recording_and_the_base_sits_under_the_lid() {
        let d = dims(1.6);
        assert!((d.screen.x / d.screen.y - 1.6).abs() < 1e-5);
        assert_eq!(d.model, DeviceSize::Laptop);
        let base = d.base.expect("a laptop has a base");
        assert!(base.front_z() > 1.5, "the base comes toward the camera");
        let mesh = body(&d, DeviceColor::Silver);
        assert!(!mesh.indices.is_empty());
        // Nothing hangs below the base, and the base's top is level with the lid's foot.
        let lowest = mesh.vertices.iter().map(|v| v.pos[1]).fold(f32::INFINITY, f32::min);
        assert!((lowest - (-d.half_h - base.thickness)).abs() < 0.01, "{lowest}");
    }
}
