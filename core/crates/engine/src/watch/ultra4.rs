//! Ultra 4 hardware. Dimensions here are in millimetres, converted at the mesh boundary.
use super::*;
use std::f32::consts::{FRAC_PI_2, PI, TAU};

// Material variants consumed by phone_color and screen_color in scene.wgsl.
pub(super) const SAPPHIRE: f32 = MAT_GLASS + 0.25;
pub(super) const TITANIUM: f32 = MAT_PBR + 0.15;
pub(super) const GRILLE: f32 = MAT_PBR + 0.45;
pub(super) const RUBBER: f32 = MAT_PBR + 0.4;

const CROWN_Y: f32 = 6.65;

/// Inlaid dielectric strips, following the actual curved perimeter at the two lugs.
/// The two half-round ends stop just short of the crown guard.
pub(super) fn antenna(mesh: &mut Mesh, ring: &[(Vec2, Vec2)], mm: f32, metal: Part) {
    let insert = (MAT_PBR, metal.1.map(|v| v * 0.56), [0.17, 0.56]);
    let from = mesh.indices.len();
    for sign in [-1.0, 1.0] {
        let base = mesh.vertices.len() as u32;
        let points: Vec<_> = ring.iter().filter(|(p, _)| p.y * sign >= 13.45 * mm).collect();
        let mut row = |p: Vec2, n: Vec2, half: f32| {
            for z in [3.88 - half, 3.88 + half] {
                mesh.vertices.push(vertex((p + n * (0.012 * mm)).extend(z * mm), n.extend(0.0), insert));
            }
        };
        // Terminate the strip with a semicircle tangent to the side wall.
        const CAP: usize = 12;
        for (i, &&(p, n)) in points.iter().enumerate() {
            let tangent = Vec2::new(-n.y, n.x);
            if i == 0 {
                for j in (1..=CAP).rev() {
                    let (s, c) = (FRAC_PI_2 * j as f32 / CAP as f32).sin_cos();
                    row(p - tangent * (0.6 * s * mm), n, 0.6 * c);
                }
            }
            row(p, n, 0.6);
            if i + 1 == points.len() {
                for j in 1..=CAP {
                    let (s, c) = (FRAC_PI_2 * j as f32 / CAP as f32).sin_cos();
                    row(p + tangent * (0.6 * s * mm), n, 0.6 * c);
                }
            }
        }
        skin(mesh, base, (points.len() + 2 * CAP) as u32, 2, false);
    }
    orient(mesh, from);
}

/// Sweep two concave guards around the barrel. Each section runs from the round
/// end to the wheel's clearance circle. At the foot the metal flares into the case.
pub(super) fn guard(mesh: &mut Mesh, xf: Mat4, mm: f32, metal: Part) {
    let start = mesh.indices.len();
    for sign in [-1.0, 1.0] {
        let base = mesh.vertices.len() as u32;
        let layers = [
            // height, extra width, angle of the normal from the side
            (-1.0, 1.15, 0.0),
            (0.0, 0.82, 1.5),
            (0.08, 0.48, 1.13),
            (0.29, 0.21, 0.67),
            (0.58, 0.06, 0.28),
            (1.05, 0.0, 0.0),
            (1.78, 0.0, 0.0),
            (1.81, -0.01, 0.66),
            (1.94, -0.14, 0.90),
            (1.95, -0.17, FRAC_PI_2),
        ];
        const N: u32 = 48;
        for (layer, &(h, extra, tilt)) in layers.iter().enumerate() {
            let radius = 3.52 + extra;
            let cut = 5.0 + (h - 1.8_f32).max(0.0) * 0.7;
            let edge = layer == 7 || layer == 8;
            let part = if edge { (MAT_PBR, metal.1, [0.96, 0.19]) } else { metal };
            for i in 0..=N {
                let (s, c) = (PI * (i as f32 / N as f32 - 0.5)).sin_cos();
                let z = s * radius;
                let delta = (cut * cut - z * z).sqrt();
                let inner = CROWN_Y + sign * delta;
                let outer = sign * (10.62 + c * radius);
                let emit = |y, n: Vec3| {
                    let mut v = vertex(xf.transform_point3(Vec3::new(y, z, h) * mm), xf.transform_vector3(n), part);
                    v.uv[0] = if h <= 0.29 { 0.24 } else { 0.0 };
                    v
                };
                let face = layer == layers.len() - 1;
                let wall = Vec3::new(-sign * delta, -z, 0.0).normalize();
                mesh.vertices.push(emit(inner, if face { Vec3::Z } else { wall }));
                mesh.vertices.push(emit(outer, Vec3::new(sign * c * tilt.cos(), s * tilt.cos(), tilt.sin())));
            }
        }
        let stride = 2 * (N + 1);
        // Split the straight flanks from the clearance circle. Sharing the
        // circle's inward normals would put a dark crease through each flank.
        for i in [0, stride - 2] {
            let flank = mesh.vertices.len() as u32;
            for j in 0..layers.len() as u32 {
                let a = (base + j * stride + i) as usize;
                let mut v = mesh.vertices[a];
                let outer = mesh.vertices[a + 1];
                v.normal = outer.normal;
                mesh.vertices.extend([v, outer]);
            }
            skin(mesh, flank, layers.len() as u32, 2, false);
        }
        for j in 0..layers.len() as u32 - 1 {
            for i in 1..stride - 1 {
                let a = base + j * stride + i;
                let b = if i % 2 == 0 { a - 2 } else { a + 2 };
                mesh.indices.extend_from_slice(&[a, b, b + stride, a, b + stride, a + stride]);
            }
        }
        skin(mesh, base + (layers.len() as u32 - 1) * stride, N + 1, 2, false);
    }
    orient(mesh, start);
}

/// A rounded milling cutter leaves scoops which die away as the barrel rolls
/// onto the face. Use the same displacement for positions and shading normals.
pub(super) fn crown(mesh: &mut Mesh, xf: Mat4, mm: f32, metal: Part, orange: Part) {
    let start = mesh.indices.len();
    const FLUTES: u32 = 20;
    const N: u32 = FLUTES * 24;
    let base = mesh.vertices.len() as u32;
    // Radius, height above the spindle, depth of cut.
    let profile = [
        (4.29, 0.14, 0.0),
        (4.56, 0.19, 0.17),
        (4.78, 0.35, 0.29),
        (4.84, 0.56, 0.30),
        (4.86, 1.39, 0.30),
        (4.83, 1.73, 0.29),
        (4.76, 1.94, 0.26),
        (4.64, 2.13, 0.19),
        (4.50, 2.29, 0.09),
        (4.35, 2.41, 0.015),
        (4.22, 2.48, 0.0),
        (4.06, 2.52, 0.0),
        (3.90, 2.52, 0.0),
        (3.83, 2.47, 0.0),
    ];
    let point = |i: usize, a: f32| {
        let (r, z, depth) = profile[i];
        // Narrow the cutter footprint at the rounded ends of each groove.
        let t = ((0.5 * (a * FLUTES as f32).cos() + 0.5) - (0.30 - depth) * 1.46).clamp(0.0, 1.0);
        let groove = t * t * (3.0 - 2.0 * t);
        let rad = r - depth * groove;
        (Vec3::new(a.cos() * rad, a.sin() * rad, z), depth * groove)
    };
    for i in 0..profile.len() {
        for j in 0..N {
            let a = TAU * j as f32 / N as f32;
            let (p, occlusion) = point(i, a);
            let du = point(i, a + 0.002).0 - point(i, a - 0.002).0;
            let dv = point((i + 1).min(profile.len() - 1), a).0 - point(i.saturating_sub(1), a).0;
            let mut v = vertex(xf.transform_point3(p * mm), xf.transform_vector3(du.cross(dv)), metal);
            v.uv[0] = occlusion * 1.85;
            mesh.vertices.push(v);
        }
    }
    skin(mesh, base, profile.len() as u32, N, true);
    orient(mesh, start);
    lathe(
        mesh,
        xf,
        &[
            (3.83 * mm, 2.47 * mm, 0.8, 0.6, false),
            (3.76 * mm, 2.55 * mm, 0.38, 0.92, false),
            (3.60 * mm, 2.59 * mm, 0.0, 1.0, false),
            (3.32 * mm, 2.56 * mm, -0.2, 0.98, false),
            (3.24 * mm, 2.47 * mm, -0.8, 0.6, false),
        ],
        orange,
        0.0,
    );
    lathe(
        mesh,
        xf,
        &[
            (3.24 * mm, 2.47 * mm, 0.9, 0.44, false),
            (3.18 * mm, 2.58 * mm, 0.48, 0.88, false),
            (3.10 * mm, 2.60 * mm, 0.0, 1.0, false),
            (0.0, 2.60 * mm, 0.0, 1.0, false),
        ],
        metal,
        0.0,
    );
}

/// Moving frame along the strap. Coordinates are across it, along it, and out
/// from the wrist. An arc-length table keeps the tube pitch even around bends.
#[derive(Clone, Copy)]
struct Section {
    centre: Vec3,
    tangent: Vec3,
    out: Vec3,
}

struct Band {
    path: Vec<Vec2>,
    lengths: Vec<f32>,
    mm: f32,
    half: f32,
    pitch: f32,
    rubber: Part,
}

const TUBES: usize = 30;
const STEPS: usize = 24;
// Five points across the rolled edge and one at the centre strip on each face.
const HALF_ROW: u32 = 6;
const STRIDE: u32 = 2 * HALF_ROW;
const EDGE: f32 = 0.53;

impl Band {
    fn new(d: &PhoneDims, rubber: Part) -> Self {
        let mm = spec(d.model).mm;
        let (lug, centre) = loop_lug(d);
        let path: Vec<_> = (0..=512)
            .map(|i| {
                let p = loop_point(lug + (TAU - 2.0 * lug) * (i as f32 / 512.0), centre);
                // Leave room for the crests at the top and bottom.
                // The moulded tongue enters the centre of the case slot, then
                // rolls back onto the loop over the first two ribs.
                let end = i.min(512 - i) as f32 / 38.0;
                Vec2::new(p.x * 0.981, p.y + 2.2 * mm * (-end * end).exp())
            })
            .collect();
        let mut lengths = vec![0.0];
        for seg in path.windows(2) {
            lengths.push(lengths.last().unwrap() + seg[0].distance(seg[1]) / mm);
        }
        let pitch = lengths.last().unwrap() / TUBES as f32;
        Self { path, lengths, mm, half: d.half_w * 0.58 / mm, pitch, rubber: (RUBBER, rubber.1, [0.0, 0.43]) }
    }

    fn point(&self, s: f32) -> Vec3 {
        let i = self.lengths.partition_point(|v| *v < s).clamp(1, self.path.len() - 1);
        let t = (s - self.lengths[i - 1]) / (self.lengths[i] - self.lengths[i - 1]);
        let p = self.path[i - 1].lerp(self.path[i], t);
        Vec3::new(0.0, p.x, p.y)
    }

    fn section(&self, s: f32, lift: f32) -> Section {
        // Offset the folded tail by half a pitch to nest its ridges in the
        // valleys below. The keeper bars sit in valleys on the outer face.
        let s = if lift > 0.0 { s - 0.5 * self.pitch } else { s };
        let tangent = (self.point(s + 0.22) - self.point(s - 0.22)).normalize();
        let out = Vec3::X.cross(tangent);
        Section { centre: self.point(s) + out * (lift * self.mm), tangent, out }
    }

    fn vertex(&self, pos: Vec3, normal: Vec3, shade: f32, transmission: f32) -> crate::mesh::Vertex {
        let mut v = vertex(pos, normal, self.rubber);
        v.uv = [shade.clamp(0.0, 0.94), transmission];
        v
    }

    // Rise and derivative in mm. Flatten the first valley into the solid lug.
    fn profile(&self, u: f32) -> (f32, f32) {
        let (sin, cos) = (u * TAU).sin_cos();
        let end = u.min(TUBES as f32 - u);
        let t = end.min(1.0);
        let blend = t * t * (3.0 - 2.0 * t);
        let derivative = 6.0 * t * (1.0 - t) * (TUBES as f32 * 0.5 - u).signum();
        let h = 1.60 - 0.44 * cos * blend;
        (h, 0.44 * (TAU * sin * blend - cos * derivative) / self.pitch)
    }

    /// A row of raised tubes joined at their valleys. The adjustment slots pass
    /// through the web between tubes, leaving the transverse bores intact.
    fn strip(&self, mesh: &mut Mesh, first: usize, end: usize, lift: f32) {
        let p = self.pitch;
        let mut rows = Vec::new();
        for i in first * STEPS..=end * STEPS {
            let u = i as f32 / STEPS as f32;
            let frame = self.section(u * p, lift);
            let lug = u.min(TUBES as f32 - u) * p;
            let (h, slope) = self.profile(u);
            // A broad fillet at the case dies away before the second bore.
            let flare = (1.0 - lug / (1.12 * p)).max(0.0);
            let width = self.half * (1.0 + 0.29 * flare * flare * (3.0 - 2.0 * flare));
            let valley = 0.5 + 0.5 * (u * TAU).cos();
            let shade = 0.57 * (-(lug - 2.0).max(0.0) / 2.7).exp() + 0.23 * valley * valley;
            rows.push((frame, h, slope, width, shade));
        }

        // Each half of the strap goes from the rounded outer edge to a strip
        // down the middle. Keep the edges evenly sampled through the bends,
        // independently of the capsule-shaped punches in the middle strip.
        let centre_width = self.half.min(3.1);
        for side in [-1.0, 1.0] {
            let x = Vec3::X * side;
            let base = mesh.vertices.len() as u32;
            for (i, &(f, h, slope, width, shade)) in rows.iter().enumerate() {
                let prev = rows[i.saturating_sub(1)].3;
                let next = rows[(i + 1).min(rows.len() - 1)].3;
                let lateral = (x - f.tangent * ((next - prev) * STEPS as f32 / (2.0 * p))).normalize();
                let u = first as f32 + i as f32 / STEPS as f32;
                let keeper = (u - 13.0).abs().min((u - 17.0).abs());
                for face in [1.0, -1.0] {
                    let n = (f.out * face - f.tangent * slope).normalize();
                    let contact = if lift > 0.0 && face > 0.0 {
                        0.65 * (-keeper * 3.4).exp()
                    } else if lift > 0.0 || face > 0.0 && (10.5..=16.5).contains(&u) {
                        0.65
                    } else if face < 0.0 {
                        // Light enters the wrist opening from the sides.
                        0.42
                    } else {
                        0.0
                    };
                    let edge = |j: u32| {
                        let (a, b) = (FRAC_PI_2 * j as f32 / 4.0).sin_cos();
                        let pos = f.centre + (x * (width - EDGE + EDGE * b) + f.out * (face * (h - EDGE + EDGE * a))) * self.mm;
                        self.vertex(pos, lateral * b + n * a, shade + contact * (0.32 + 0.4 * a), 0.74 - 0.46 * a)
                    };
                    let pos = f.centre + (x * centre_width + f.out * (face * h)) * self.mm;
                    let surface = self.vertex(pos, n, shade + contact, 0.25);
                    if face > 0.0 {
                        mesh.vertices.extend((0..=4).map(edge));
                        mesh.vertices.push(surface);
                    } else {
                        mesh.vertices.push(surface);
                        mesh.vertices.extend((0..=4).rev().map(edge));
                    }
                }
            }
            for i in 0..rows.len() as u32 - 1 {
                for j in 0..STRIDE - 1 {
                    if j == HALF_ROW - 1 { continue; }
                    let a = base + STRIDE * i + j;
                    mesh.indices.extend_from_slice(&[a, a + 1, a + 1 + STRIDE, a, a + 1 + STRIDE, a + STRIDE]);
                }
            }
            self.centre_strip(mesh, base, first, end, lift, x);
            // Connect each scalloped side to a round opening, roll the lip and
            // carry its wall to the centre plane where it meets the other half.
            for tube in first..end {
                let f = self.section((tube as f32 + 0.5) * p, lift);
                let row = base + STRIDE * (STEPS * (tube - first)) as u32;
                if tube == 0 || tube == TUBES - 1 {
                    // Solid moulded ends where the strap meets the case.
                    let start = mesh.vertices.len() as u32;
                    for i in 0..=STEPS {
                        for j in [0, STRIDE - 1] {
                            mesh.vertices.push(mesh.vertices[(row + i as u32 * STRIDE + j) as usize]);
                        }
                    }
                    skin(mesh, start, STEPS as u32 + 1, 2, false);
                    continue;
                }
                let mut rim = Vec::new();
                for (offset, dir) in [(0, 1), (STRIDE - 1, -1)] {
                    for j in 0..=STEPS {
                        let k = if dir > 0 { j } else { STEPS - j };
                        let v = mesh.vertices[(row + k as u32 * STRIDE + offset) as usize];
                        rim.push(v);
                    }
                    let r = *rim.last().unwrap();
                    let end_row = if dir > 0 { STEPS } else { 0 };
                    let other = mesh.vertices[(row + end_row as u32 * STRIDE + STRIDE - 1 - offset) as usize];
                    for k in 1..5 {
                        let t = k as f32 / 5.0;
                        let mut v = r;
                        v.pos = Vec3::from(r.pos).lerp(other.pos.into(), t).into();
                        v.uv[0] += (other.uv[0] - r.uv[0]) * t;
                        rim.push(v);
                    }
                }
                let start = mesh.vertices.len() as u32;
                for &r in &rim {
                    let q = Vec3::from(r.pos) - f.centre;
                    let radial = (q - x * q.dot(x)).normalize();
                    let depth = q.dot(x) / self.mm;
                    let rim_shade = 0.13 + 0.13 * (1.0 - radial.dot(f.out).abs());
                    mesh.vertices.push(r);
                    for (radius, along, tilt, ao) in [
                        (1.38, depth, 0.0, rim_shade),
                        (1.19, depth - 0.08, 0.78, 0.20),
                        (1.11, depth - 0.27, FRAC_PI_2, 0.34),
                        (1.11, depth - 1.65, FRAC_PI_2, 0.69),
                        (1.11, 0.0, FRAC_PI_2, 0.96),
                    ] {
                        let pos = f.centre + (x * along + radial * radius) * self.mm;
                        mesh.vertices.push(self.vertex(pos, x * tilt.cos() - radial * tilt.sin(), ao, 0.53));
                    }
                }
                mesh.vertices.extend_from_within(start as usize..start as usize + 6);
                skin(mesh, start, rim.len() as u32 + 1, 6, false);
            }
        }
        if lift > 0.0 {
            for (i, sign) in [(0, -1.0), (rows.len() - 1, 1.0)] {
                let (f, h, _, width, _) = rows[i];
                let base = mesh.vertices.len() as u32;
                // Round the free end of the folded strap into a half cylinder.
                for j in 0..=16 {
                    let (a, b) = (PI * j as f32 / 16.0).sin_cos();
                    let normal = f.out * b + f.tangent * (sign * a);
                    for side in [-1.0, 1.0] {
                        mesh.vertices.push(self.vertex(
                            f.centre + (Vec3::X * side * (width - EDGE) + normal * h) * self.mm,
                            normal,
                            0.12,
                            0.4,
                        ));
                    }
                }
                skin(mesh, base, 17, 2, false);
                for side in [-1.0, 1.0] {
                    let base = mesh.vertices.len() as u32;
                    let axis = Vec3::X * side;
                    for j in 0..=16 {
                        let (a, b) = (PI * j as f32 / 16.0).sin_cos();
                        let normal = f.out * b + f.tangent * (sign * a);
                        for k in 0..=4 {
                            let (u, v) = (FRAC_PI_2 * k as f32 / 4.0).sin_cos();
                            let n = normal * v + axis * u;
                            let q = axis * (width - EDGE) + normal * (h - EDGE) + n * EDGE;
                            mesh.vertices.push(self.vertex(f.centre + q * self.mm, n, 0.12, 0.4));
                        }
                        mesh.vertices.push(self.vertex(f.centre + axis * (width * self.mm), axis, 0.12, 0.4));
                    }
                    skin(mesh, base, 17, 6, false);
                }
            }
        }
    }

    /// Sweep the middle faces out to each punch. Sample the rounded ends by
    /// angle so that the two halves meet on straight, parallel slot walls.
    fn centre_strip(&self, mesh: &mut Mesh, base: u32, first: usize, end: usize, lift: f32, x: Vec3) {
        for i in first * STEPS..=end * STEPS {
            let u = i as f32 / STEPS as f32;
            let centre = u.round();
            let delta = u - centre;
            let slot = lift == 0.0 && (17..=26).contains(&(centre as usize)) && delta.abs() <= 0.25;
            let arc_steps = STEPS / 4 - 1;
            let angle = (delta * STEPS as f32 / arc_steps as f32).clamp(-1.0, 1.0) * FRAC_PI_2;
            let (sin, cos) = angle.sin_cos();
            let edge = if slot { centre + 0.74 * sin / self.pitch } else { u };
            let width = if slot && delta.abs() < 0.25 { 1.18 + 0.74 * cos } else { 0.0 };
            let f = self.section(edge * self.pitch, lift);
            let (h, slope) = self.profile(edge);
            let wall = -x * cos.max(0.0) - f.tangent * sin;
            let row = base as usize + (i - first * STEPS) * STRIDE as usize;
            for (face, index) in [(1.0, HALF_ROW as usize - 1), (-1.0, HALF_ROW as usize)] {
                let outer = mesh.vertices[row + index];
                let n = (f.out * face - f.tangent * slope).normalize();
                let pos = f.centre + (x * width + f.out * (face * h)) * self.mm;
                let ao = outer.uv[0];
                let bevel = if slot { 0.10 * self.mm } else { 0.0 };
                let surface = self.vertex(pos - wall * bevel, n, ao, 0.25);
                let inner = self.vertex(pos - f.out * (face * bevel), wall, 0.72, 0.15);
                if face > 0.0 {
                    mesh.vertices.extend([outer, surface, inner]);
                } else {
                    mesh.vertices.extend([inner, surface, outer]);
                }
            }
            if i == first * STEPS { continue; }
            let prev = mesh.vertices.len() as u32 - 12;
            for j in 0..5 {
                // Only connect the faces through the thickness inside a slot.
                if (1..=3).contains(&j) && !(slot && delta > -0.25) { continue; }
                let a = prev + j;
                mesh.indices.extend_from_slice(&[a, a + 1, a + 7, a, a + 7, a + 6]);
            }
        }
    }

    /// A rounded tang turns around the buckle and passes down through the
    /// first adjustment slot. The two straight runs meet on a quarter circle.
    fn tang(&self, mesh: &mut Mesh, metal: Part) {
        let f = self.section(17.0 * self.pitch, 0.0);
        let base = mesh.vertices.len() as u32;
        let section = outline(1.05, 0.48, 0.32, 5);
        for i in 0..=20 {
            let (s, c) = (FRAC_PI_2 * ((i as f32 - 1.0) / 16.0).clamp(0.0, 1.0)).sin_cos();
            let along = match i {
                0 => -3.1,
                18 => 1.80,
                19 | 20 => 0.0,
                _ => 1.9 - 1.45 * (1.0 - s),
            };
            let height = match i {
                18 => 3.6,
                19 => 1.55,
                20 => -1.35,
                _ => 4.48 + 1.45 * c,
            };
            let axis = f.tangent * s + f.out * c;
            let centre = f.centre + (f.tangent * along + f.out * height) * self.mm;
            for (p, n) in &section {
                let pos = centre + (Vec3::X * p.x + axis * p.y) * self.mm;
                mesh.vertices.push(vertex(pos, Vec3::X * n.x + axis * n.y, metal));
            }
        }
        let n = section.len() as u32;
        skin(mesh, base, 21, n, true);
        let cap = mesh.vertices.len() as u32;
        for i in 0..n {
            let mut v = mesh.vertices[(base + 20 * n + i) as usize];
            v.normal = (-f.out).into();
            mesh.vertices.push(v);
        }
        for i in 1..n - 1 {
            mesh.indices.extend_from_slice(&[cap, cap + i, cap + i + 1]);
        }
    }

    /// The keeper runs through one tube, then over the second layer of the band.
    fn keeper(&self, mesh: &mut Mesh, tube: usize, metal: Part) {
        let f = self.section((tube as f32 + 0.5) * self.pitch, 0.0);
        let base = mesh.vertices.len() as u32;
        let path = outline(self.half + 1.62, 2.92, 2.6, 16);
        for (p, n) in &path {
            for j in 0..24 {
                let (s, c) = (TAU * j as f32 / 24.0).sin_cos();
                let normal = (Vec3::X * n.x + f.out * n.y) * c + f.tangent * s;
                let pos = f.centre + (Vec3::X * p.x + f.out * (p.y + 2.92) + normal * 1.05) * self.mm;
                mesh.vertices.push(vertex(pos, normal, metal));
            }
        }
        mesh.vertices.extend_from_within(base as usize..base as usize + 24);
        skin(mesh, base, path.len() as u32 + 1, 24, true);
    }
}

pub(super) fn ocean(mesh: &mut Mesh, d: &PhoneDims, metal: Part, rubber: Part) {
    let start = mesh.indices.len();
    let band = Band::new(d, rubber);
    band.strip(mesh, 0, TUBES, 0.0);
    band.strip(mesh, 11, 17, 3.24);
    for tube in [12, 16] {
        band.keeper(mesh, tube, metal);
    }
    band.tang(mesh, metal);
    orient(mesh, start);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ocean_adjustment_slots_have_open_centres_and_solid_shoulders() {
        let d = dims(422.0 / 514.0, DeviceSize::WatchUltra4);
        let (_, rubber) = finish(DeviceColor::NaturalTitanium, d.model);
        let band = Band::new(&d, rubber);
        let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
        band.strip(&mut mesh, 0, TUBES, 0.0);
        // Project along the local outward normal. Ignore the opposite side
        // of the wrist loop and probe off the join between the two halves.
        for i in 16..=27 {
            let f = band.section(i as f32 * band.pitch, 0.0);
            for x in [-2.3_f32, -0.4, 0.4, 2.3] {
                let origin = f.centre + Vec3::X * (x * band.mm);
                let solid = mesh.indices.chunks_exact(3).any(|tri| {
                    let [a, b, c] = [tri[0], tri[1], tri[2]].map(|k| Vec3::from(mesh.vertices[k as usize].pos) - origin);
                    if a.dot(f.out).abs() > 3.0 * band.mm { return false; }
                    let edges = [a.cross(b), b.cross(c), c.cross(a)].map(|v| v.dot(f.out));
                    edges.iter().sum::<f32>().abs() > 1e-9 && (edges.iter().all(|x| *x >= -1e-9) || edges.iter().all(|x| *x <= 1e-9))
                });
                assert_eq!(solid, x.abs() > 2.0 || !(17..=26).contains(&i), "valley {i}, x={x}");
            }
        }
    }

    #[test]
    fn ocean_tubes_are_open_except_for_the_two_keeper_pins() {
        let d = dims(422.0 / 514.0, DeviceSize::WatchUltra4);
        let (metal, rubber) = finish(DeviceColor::NaturalTitanium, d.model);
        let band = Band::new(&d, rubber);
        let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
        ocean(&mut mesh, &d, metal, rubber);
        // Cast along X through each bore. Project triangles to the loop plane
        // and test the ray against the three edges in winding order.
        for i in 1..TUBES - 1 {
            let p = band.point((i as f32 + 0.5) * band.pitch);
            let blocked = mesh.indices.chunks_exact(3).any(|tri| {
                let [a, b, c] = [tri[0], tri[1], tri[2]].map(|k| Vec3::from(mesh.vertices[k as usize].pos) - p);
                let edges = [a.cross(b).x, b.cross(c).x, c.cross(a).x];
                edges.iter().sum::<f32>().abs() > 1e-9 && (edges.iter().all(|x| *x >= -1e-9) || edges.iter().all(|x| *x <= 1e-9))
            });
            assert_eq!(blocked, matches!(i, 12 | 16), "tube {i}");
        }
    }
}
