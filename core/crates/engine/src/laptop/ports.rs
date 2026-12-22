//! The straight runs of the base's side walls. Each socket owns a slice of
//! the wall, from one midpoint between neighbouring openings to the next.
use super::{outline, pocket, slab, vertex, LaptopBase, Mat4, Mesh, Part, Vec2, Vec3, MAT_PBR};

#[derive(Clone, Copy, PartialEq)]
enum Socket {
    Power,
    Usb,
    Audio,
    Hdmi,
    Card,
}

const BLACK: Part = (MAT_PBR, [0.002, 0.002, 0.003], [0.75, 0.75]);
const GOLD: Part = (MAT_PBR, [0.88, 0.61, 0.24], [0.80, 0.28]);
const POLYMER: Part = (MAT_PBR, [0.076, 0.079, 0.084], [0.22, 0.42]);

pub(super) fn sides(mesh: &mut Mesh, base: LaptopBase, half_w: f32, mm: f32, metal: Part, shade: &dyn Fn(f32) -> f32) {
    use Socket::*;
    // Along the base, width, height, radius, and depth from the outside, in mm.
    let left = [
        (27.6, 16.4, 2.9, 1.45, 0.76, Power),
        (46.8, 8.4, 2.6, 1.3, 4.8, Usb),
        (62.3, 8.4, 2.6, 1.3, 4.8, Usb),
        (75.8, 3.7, 3.7, 1.85, 7.0, Audio),
    ];
    let right = [
        (27.2, 14.6, 4.5, 0.48, 5.5, Hdmi),
        (46.5, 8.4, 2.6, 1.3, 4.8, Usb),
        (72.0, 27.4, 2.2, 0.86, 7.0, Card),
    ];
    let shell: Part = (MAT_PBR, metal.1.map(|c| 0.5 * c + 0.12), [0.88, 0.24]);
    let centre = 3.6 * mm;
    let top = centre - super::TOP_ROLL * mm;
    let bottom = centre - base.thickness + super::BOTTOM_ROLL * mm;
    for (sign, ports) in [(-1.0f32, &left[..]), (1.0, &right[..])] {
        for (i, &(at, width, height, radius, depth, kind)) in ports.iter().enumerate() {
            // Local x runs along the rail, y up, z out toward the viewer.
            let xf = Mat4::from_cols(
                (-sign * base.dir()).extend(0.0),
                base.up().extend(0.0),
                (sign * Vec3::X).extend(0.0),
                base.point(sign * half_w, at * mm, centre / base.thickness).extend(1.0),
            );
            let start = if i == 0 { 9.0 } else { (at + ports[i - 1].0) * 0.5 };
            let end = ports.get(i + 1).map_or(base.depth / mm - 9.0, |p| (at + p.0) * 0.5);
            let a = (at - start) * sign * mm;
            let b = (at - end) * sign * mm;
            let corners = [
                Vec2::new(a.max(b), top),
                Vec2::new(a.min(b), top),
                Vec2::new(a.min(b), bottom),
                Vec2::new(a.max(b), bottom),
            ];
            let wall = |p: Vec2| {
                let mut v = vertex(xf.transform_point3(p.extend(0.0)), sign * Vec3::X, metal);
                // Interpolate between the two adjoining shell rows.
                let t = (p.y - bottom) / (top - bottom);
                v.uv[0] = shade(1.0 - (centre - bottom) / base.thickness) * (1.0 - t) + shade(1.0 - (centre - top) / base.thickness) * t;
                v.uv[1] = 1.18;
                v
            };
            let outer = mesh.vertices.len() as u32;
            mesh.vertices.extend(corners.map(wall));
            let mut opening = outline(width * mm * 0.5, height * mm * 0.5, radius * mm, 8);
            if kind == Hdmi {
                // The lower corners of the HDMI shell slope inwards.
                for (p, _) in &mut opening {
                    p.x -= p.x.signum() * (-p.y - 0.85 * mm).max(0.0);
                }
            }
            let n = opening.len() as u32;
            let lip = outer + 4;
            let bevel = 0.18 * mm;
            for &(p, normal) in &opening {
                mesh.vertices.push(wall(p + normal * bevel));
            }
            // Join each quadrant of the opening to its corner of the panel.
            for j in 0..n {
                let k = (j + 1) % n;
                let corner = outer + j / (n / 4);
                let next = outer + k / (n / 4);
                mesh.indices.extend_from_slice(&[corner, lip + k, lip + j]);
                if corner != next {
                    mesh.indices.extend_from_slice(&[corner, next, lip + k]);
                }
            }
            let edge = mesh.vertices.len() as u32;
            for &(p, normal) in &opening {
                let inward = xf.transform_vector3((-normal).extend(1.0));
                for q in [(p + normal * bevel).extend(0.0), p.extend(-bevel)] {
                    mesh.vertices.push(vertex(xf.transform_point3(q), inward, shell));
                }
            }
            for j in 0..n {
                let a = edge + 2 * j;
                let b = edge + 2 * ((j + 1) % n);
                mesh.indices.extend_from_slice(&[a, b, b + 1, a, b + 1, a + 1]);
            }
            let cavity = mesh.vertices.len();
            let ring: Vec<_> = opening.iter().map(|p| p.0).collect();
            pocket(
                mesh,
                &ring,
                -bevel,
                depth * mm - bevel,
                xf,
                if kind == Card { BLACK } else { shell },
                BLACK,
            );
            for v in &mut mesh.vertices[cavity..] {
                let inset = (xf.w_axis.x - v.pos[0]) * sign / mm;
                v.uv[0] = (0.3 + 0.62 * (1.0 - (-inset * 1.45).exp())).min(0.95);
            }
            let mut piece = |x: f32, y: f32, front: f32, w: f32, h: f32, r: f32, part: Part, shadow: f32| {
                let start = mesh.vertices.len();
                let half = (depth - front) * 0.5;
                let local = Mat4::from_translation(Vec3::new(x, y, -front - half) * mm);
                slab(
                    mesh,
                    Vec2::new(w, h) * (0.5 * mm),
                    r * mm,
                    half * mm,
                    0.025 * mm,
                    xf * local,
                    part,
                    part,
                    part,
                );
                for v in &mut mesh.vertices[start..] {
                    v.uv[0] = shadow;
                }
            };
            match kind {
                Power => {
                    piece(0.0, 0.0, 0.44, 13.8, 2.18, 1.09, shell, 0.18);
                    piece(0.0, 0.0, 0.38, 10.8, 1.32, 0.66, BLACK, 0.65);
                    for i in -2..=2 {
                        piece(i as f32 * 1.9, 0.0, 0.29, 0.62, 0.62, 0.31, GOLD, 0.08);
                    }
                }
                Usb | Hdmi => {
                    let usb = kind == Usb;
                    let (w, h, count, pitch) = if usb { (6.6, 0.60, 12, 0.5) } else { (10.5, 0.90, 10, 1.0) };
                    piece(0.0, 0.0, 1.35, w, h, 0.24, POLYMER, 0.44);
                    for side in [-1.0, 1.0] {
                        let pins = if !usb && side < 0.0 { count - 1 } else { count };
                        for i in 0..pins {
                            let x = (i as f32 - (pins - 1) as f32 * 0.5) * pitch;
                            piece(x, side * h * 0.5, 1.60, 0.22, 0.064, 0.03, GOLD, 0.46);
                        }
                    }
                }
                Card => {
                    for i in -4..=4 {
                        piece(i as f32 * 2.5, -0.91, 5.6, 0.85, 0.27, 0.1, GOLD, 0.86);
                    }
                }
                Audio => {}
            }
        }
    }
}
