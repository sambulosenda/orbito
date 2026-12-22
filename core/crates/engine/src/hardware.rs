//! The detailed procedural phone: the body shell plus its hardware, all generated (no model
//! file). Everything is built from two primitives: an outline swept along a profile (walls,
//! fillets, rings, lens barrels) and a flat cap.
//!
//! Parts are built in a local frame where +Z points out of the surface they sit on, then placed
//! with a transform: the back, a side, the bottom edge. Sizes are in body units (the body is 2
//! tall, about 150 mm, so 1 mm is about 0.0133).

use std::f32::consts::{FRAC_PI_2, PI};

use glam::{Mat3, Mat4, Vec2, Vec3};

use crate::mesh::{
    is_tablet, outline, squircle_outline, squircle_span, srgb_to_linear, BodyOptions, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_GLASS, MAT_GLAZED, MAT_PBR, MAT_OPTIC, MAT_COATED, MAT_CUTOUT,
};

/// A surface finish: which shader path, and for MAT_PBR the linear colour, metalness, roughness.
#[derive(Clone, Copy)]
pub(crate) struct Finish {
    pub kind: f32,
    pub color: [f32; 3],
    pub pbr: [f32; 2],
    /// Fine surface grain, 0 (none) to 1: the sparkle of blasted metal in a close-up.
    pub grain: f32,
}

/// Blasted, anodised metal: mostly a reflection, with some of the matte body the texture gives
/// it, so it keeps its colour in a dark studio instead of going black.
const fn satin(color: [f32; 3], rough: f32) -> Finish {
    Finish { kind: MAT_PBR, color, pbr: [0.62, rough], grain: 1.0 }
}

const fn metal(color: [f32; 3], rough: f32) -> Finish {
    Finish { kind: MAT_PBR, color, pbr: [1.0, rough], grain: 0.0 }
}

const fn plain(color: [f32; 3], rough: f32) -> Finish {
    Finish { kind: MAT_PBR, color, pbr: [0.0, rough], grain: 0.0 }
}

/// Black front glass (the bezel shader): also the camera pill over the screen.
/// (Its colour isn't one: red set asks the bezel shader for the deeper black of a phone's border.)
const BLACK_GLASS: Finish = Finish { kind: MAT_GLASS, color: [1.0, 0.0, 0.0], pbr: [0.0; 2], grain: 0.0 };
/// Cover glass over a black interior: a faint, sharp reflection (kept as a dark mirror so it
/// reads black, not grey, under a bright studio).
const LENS_GLASS: Finish = metal([0.011, 0.011, 0.013], 0.035);
const LENS_BARREL: Finish = metal([0.015, 0.015, 0.018], 0.28);
/// Thin polished ring at the mouth of the barrel.
const LENS_TRIM: Finish = metal([0.16, 0.16, 0.18], 0.14);
/// Machined inner chamfer under the sapphire seat (dark anodized aluminium).
const LENS_SEAT: Finish = metal([0.025, 0.025, 0.029], 0.18);
/// The anti-reflection coating seen at an angle, round the front element.
const LENS_TINT: Finish = metal([0.042, 0.015, 0.068], 0.11);
const LENS_STOP: Finish = plain([0.0025, 0.0025, 0.003], 0.9);
/// Six-blade mechanical variable-aperture iris (matte polymer-composite with crisp blade bevels).
const IRIS_BLADE: Finish = Finish { kind: MAT_PBR, color: [0.020, 0.021, 0.025], pbr: [0.34, 0.34], grain: 0.25 };
const IRIS_EDGE: Finish = metal([0.078, 0.080, 0.092], 0.20);
/// Coated front element: a deep mirror with a blue-violet cast.
const LENS_COATING: Finish = metal([0.009, 0.013, 0.048], 0.055);
const FLASH_DIFFUSER: Finish = plain([0.92, 0.89, 0.78], 0.50);
const FLASH_RING: Finish = plain([0.70, 0.66, 0.56], 0.46);
const FLASH_LED: Finish = plain([0.95, 0.80, 0.38], 0.36);
const FLASH_CORE: Finish = plain([0.98, 0.95, 0.86], 0.30);
const SENSOR: Finish = metal([0.010, 0.010, 0.013], 0.045);
const SENSOR_CORE: Finish = metal([0.022, 0.014, 0.028], 0.12);
const HOLE: Finish = plain([0.004, 0.004, 0.004], 0.8);
const PORT_TONGUE: Finish = plain([0.10, 0.10, 0.11], 0.5);

/// The parts that take the device's colour.
#[derive(Clone, Copy)]
struct Palette {
    /// Blasted aluminium: the frame, the back and the camera plateau are one piece.
    body: Finish,
    button: Finish,
    /// Polished ring around each lens.
    lens_ring: Finish,
    /// The glass panel set into the lower back.
    back_glass: Finish,
    antenna: Finish,
    screw: Finish,
    camera_control: Finish,
    /// The maker's mark: a mirror in the back glass's colour.
    logo: Finish,
    /// The iPhone 17's camera pill: anodised aluminium a deeper shade of the glass's colour.
    accent: [f32; 3],
}

/// A phone's finish for a measured model that comes in one colour (see `phone_model`): the
/// frame's metal, the back glass and the camera pill, linear.
pub(crate) fn phone_finish(model: DeviceSize, color: DeviceColor, custom: Option<[f32; 3]>) -> ([f32; 3], [f32; 3], [f32; 3]) {
    let pal = custom.map_or_else(|| Palette::of_device(model, color), Palette::custom);
    (pal.body.color, pal.back_glass.color, pal.accent)
}

/// What Samsung's own model of the Galaxy (see `galaxy_model`) is painted with: the drawn one's.
pub(crate) struct GalaxyFinish {
    pub body: Finish,
    pub glass: Finish,
    pub collar: Finish,
    pub bevel: Finish,
}

pub(crate) fn galaxy_finish(color: DeviceColor, custom: Option<[f32; 3]>) -> GalaxyFinish {
    let mut pal = custom.map_or_else(|| Palette::of_device(DeviceSize::Galaxy, color), Palette::custom);
    pal.galaxy();
    GalaxyFinish { body: pal.body, glass: pal.back_glass, collar: GRAPHITE, bevel: BRIGHT_BEVEL }
}

/// What Samsung's model lacks: the soft shadows round the camera island and the lenses, and a
/// flash that isn't a photograph. Places and heights are the file's, in millimetres, `place` taking them to the scene.
pub(crate) fn galaxy_details(mesh: &mut Mesh, place: Mat4, f: &GalaxyFinish, half_depth: f32) {
    let mut pal = Palette::of(DeviceColor::Black);
    pal.back_glass = f.glass;
    let mut b = Builder { mesh: std::mem::replace(mesh, Mesh { vertices: Vec::new(), indices: Vec::new() }), pal, occ: 0.0, glazed: false, xf: place };
    let lift = 0.05;
    let island = outline(10.6, 28.8, 10.5, 32);
    let (large, small) = (circle(8.46, 96), circle(4.7, 64));
    // (x is as from the front, the back's outline being the same either way.)
    for (ring, x, y, z, width, strength) in [
        (&island, 24.2, 48.7, half_depth, 2.2, 0.34),
        (&large, 24.17, 66.9, 6.62, 0.8, 0.5),
        (&large, 24.17, 48.69, 6.62, 0.8, 0.5),
        (&large, 24.17, 30.49, 6.62, 0.8, 0.5),
        (&small, 6.17, 66.89, half_depth, 1.6, 0.5),
        (&small, 6.17, 48.7, half_depth, 1.6, 0.5),
    ] {
        b.at(translate(x, y, -z) * Mat4::from_rotation_y(PI), |b| b.skirt_onto(ring, width, lift, 0.01, f.glass, strength));
    }
    b.at(translate(6.17, 57.76, -half_depth) * Mat4::from_rotation_y(PI), |b| galaxy_flash(b, 1.95, 1.0, 0.02));
    *mesh = b.mesh;
}

impl Palette {
    /// `color` as `model` has it: the iPhone 17's black and white are its own (a grey glass, a
    /// warmer white), not the Pro's or the Galaxy's.
    fn of_device(model: DeviceSize, color: DeviceColor) -> Self {
        let mut pal = Palette::of(color);
        // The 17's pill, from Matte's flat-on render of Apple's model: lavender reads 161,147,175
        // over its top, sage 131,146,127, mist blue 132,152,173, white 170, black 100.
        if model == DeviceSize::Iphone17 {
            pal.accent = match color {
                DeviceColor::Lavender => [0.172, 0.13, 0.215],
                DeviceColor::Sage => [0.097, 0.134, 0.086],
                DeviceColor::MistBlue => [0.088, 0.142, 0.205],
                DeviceColor::White => [0.195, 0.195, 0.198],
                _ => [0.02, 0.02, 0.02],
            };
        }
        match (model, color) {
            (DeviceSize::Iphone17, DeviceColor::Black) => pal.recolor([0.105, 0.11, 0.113], [0.063, 0.063, 0.063]),
            (DeviceSize::Iphone17, DeviceColor::White) => pal.recolor([0.708, 0.715, 0.72], [0.899, 0.899, 0.908]),
            (DeviceSize::Galaxy, DeviceColor::Black) => pal.recolor([0.044, 0.047, 0.053], [0.021, 0.0235, 0.027]),
            (DeviceSize::Galaxy, DeviceColor::SkyBlue) => pal.recolor([0.46, 0.59, 0.72], [0.56, 0.70, 0.83]),
            _ => {}
        }
        pal
    }

    /// A Galaxy's materials in the colours it has.
    fn galaxy(&mut self) {
        self.body = Finish { kind: MAT_PBR, color: self.body.color, pbr: [0.85, 0.34], grain: 0.0 };
        self.button = Finish { pbr: [0.85, 0.3], ..self.body };
        self.back_glass = Finish { kind: ETCHED, color: self.back_glass.color, pbr: [0.0, 0.42], grain: 0.5 };
    }

    /// The same parts in other colours: `metal_c` for the frame and `glass_c` for the back glass.
    fn recolor(&mut self, metal_c: [f32; 3], glass_c: [f32; 3]) {
        *self = Palette { accent: self.accent, ..Palette::with(metal_c, glass_c) };
    }

    fn of(color: DeviceColor) -> Self {
        // Linear colours: bead-blasted aluminium and iPhone 18 Pro's colour-matched frosted back glass.
        let (metal_c, glass_c): ([f32; 3], [f32; 3]) = match color {
            DeviceColor::Silver => ([0.54, 0.545, 0.56], [0.58, 0.582, 0.588]),
            DeviceColor::Black => ([0.024, 0.025, 0.028], [0.028, 0.029, 0.032]),
            DeviceColor::Burgundy => ([0.115, 0.015, 0.030], [0.128, 0.018, 0.034]),
            DeviceColor::Glacier => ([0.36, 0.445, 0.545], [0.39, 0.475, 0.575]),
            DeviceColor::Blue => ([0.05, 0.075, 0.15], [0.058, 0.086, 0.168]),
            DeviceColor::Orange => ([0.78, 0.25, 0.075], [0.82, 0.29, 0.10]),
            // Pixel 10 Pro: a gunmetal frame round greenish charcoal glass, cream, blue-grey and
            // pale green, whose frame is champagne (measured off Google's own pictures).
            DeviceColor::Obsidian => ([0.15, 0.16, 0.16], [0.040, 0.047, 0.047]),
            DeviceColor::Porcelain => ([0.76, 0.69, 0.58], [0.86, 0.81, 0.74]),
            DeviceColor::Moonstone => ([0.50, 0.535, 0.63], [0.225, 0.24, 0.31]),
            DeviceColor::Jade => ([0.74, 0.65, 0.51], [0.68, 0.78, 0.59]),
            // Galaxy S26 Ultra's.
            DeviceColor::CobaltViolet => ([0.138, 0.140, 0.250], [0.090, 0.087, 0.170]),
            DeviceColor::SilverShadow => ([0.43, 0.435, 0.45], [0.33, 0.335, 0.345]),
            DeviceColor::White => ([0.62, 0.62, 0.62], [0.80, 0.80, 0.79]),
            DeviceColor::PinkGold => ([0.74, 0.61, 0.53], [0.86, 0.72, 0.63]),
            // iPhone 17's: an anodised frame a shade off its colour glass.
            DeviceColor::Lavender => ([0.61, 0.55, 0.665], [0.899, 0.832, 0.923]),
            DeviceColor::Sage => ([0.407, 0.479, 0.381], [0.561, 0.67, 0.561]),
            DeviceColor::MistBlue => ([0.468, 0.571, 0.658], [0.485, 0.656, 0.847]),
            // iPhone Air's: polished titanium round frosted glass.
            DeviceColor::SkyBlue => ([0.515, 0.571, 0.61], [0.744, 0.806, 0.83]),
            DeviceColor::LightGold => ([0.617, 0.584, 0.515], [0.806, 0.791, 0.751]),
            DeviceColor::CloudWhite => ([0.617, 0.617, 0.61], [0.791, 0.798, 0.788]),
            DeviceColor::SpaceBlack => ([0.184, 0.184, 0.178], [0.005, 0.005, 0.005]),
            // Finishes owned by other devices (iMac, Duo, Watch), on a phone: nearest iPhone Pro finish.
            DeviceColor::Green
            | DeviceColor::Pink
            | DeviceColor::Yellow
            | DeviceColor::Purple
            | DeviceColor::NightSky
            | DeviceColor::StarWhite
            | DeviceColor::JetBlack
            | DeviceColor::SpaceGray
            | DeviceColor::RoseGold
            | DeviceColor::NaturalTitanium
            | DeviceColor::BlackTitanium => return Self::of(color.nearest_apple()),
        };
        Palette::with(metal_c, glass_c)
    }

    fn custom(srgb: [f32; 3]) -> Self {
        let lin = srgb_to_linear(srgb);
        // Keep a narrow floor/ceiling so deep black still catches metallic studio highlights and
        // pure white doesn't clip specular edges.
        let metal_c = lin.map(|v| v.clamp(0.018, 0.80));
        let glass_c = metal_c.map(|v| (v * 1.06 + 0.008).min(0.86));
        Palette::with(metal_c, glass_c)
    }

    fn with(metal_c: [f32; 3], glass_c: [f32; 3]) -> Self {
        let scaled = |c: [f32; 3], k: f32| c.map(|v| (v * k).min(1.0));
        // Antenna lines: plastic matched to the metal, a little duller and greyer.
        let grey = (metal_c[0] + metal_c[1] + metal_c[2]) / 3.0;
        let antenna = metal_c.map(|v| (v * 0.6 + grey * 0.4) * 0.8 + 0.010);
        Palette {
            body: satin(metal_c, 0.44),
            button: satin(scaled(metal_c, 1.03), 0.34),
            lens_ring: metal(scaled(metal_c, 0.92), 0.22),
            // Colour-matched frosted Ceramic Shield back glass: cohesive with the unibody
            // aluminium, distinguished by a cleaner, smoother satin reflection than bead-blasted metal.
            back_glass: Finish { kind: MAT_PBR, color: glass_c, pbr: [0.36, 0.28], grain: 0.20 },
            // It takes the light as the metal does, or on the shaded side of the frame a matt
            // band stands out pale and reads as a step in the edge.
            antenna: Finish { kind: MAT_PBR, color: antenna, pbr: [0.5, 0.5], grain: 0.0 },
            screw: metal(scaled(metal_c, 0.85), 0.3),
            camera_control: metal(scaled(metal_c, 0.78), 0.10),
            // Lifted a little, or on the dark finishes a mirror would vanish into the glass.
            // Polished, not a mirror: a mirror is white facing the light and near black off
            // it, and either way the first thing on the back the eye goes to.
            logo: Finish { kind: MAT_PBR, color: glass_c.map(|c| (c * 1.2 + 0.03).min(1.0)), pbr: [0.4, 0.24], grain: 0.0 },
            accent: glass_c.map(|c| c * 0.19 + 0.012),
        }
    }
}

/// How far the front glass stands proud of the frame.
pub(crate) const GLASS_PROUD: f32 = 0.0010;

/// How far a decal (a flat mark with no depth of its own) sits above its surface.
const DECAL: f32 = 0.0007;

/// Flush decal lift for antenna bands wrapping the outer rail: enough to stay cleanly above the
/// 32-bit depth buffer while remaining invisible on the phone's silhouette.
const ANTENNA_LIFT: f32 = 0.00008;

struct Builder {
    mesh: Mesh,
    pal: Palette,
    /// Occlusion of the vertices being added, 0 (open) to 1 (black): the soft darkening where
    /// parts meet. Carried in the body's otherwise unused UV.
    occ: f32,
    /// The parts being added sit behind a pane of glass.
    glazed: bool,
    /// Local frame to the device's frame.
    xf: Mat4,
}

impl Builder {
    fn vert(&mut self, p: Vec3, n: Vec3, f: Finish) -> u32 {
        // Inverse transpose, so normals stay right under the landscape frame's uneven scale.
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

    /// A triangle wound counter-clockwise seen from outside (the side its normals face), whatever
    /// order it's given in. Degenerate triangles are dropped.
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

    /// Sweeps an outline along a profile. Each profile point is (offset, z): the outline moved
    /// outward by `offset` (negative is inward) at height `z`. The surface faces right of the
    /// direction of travel, so: up an outer wall, inward across a top, down an inner wall.
    /// Neighbouring segments within 40 degrees are shaded as one curve; sharper joins stay crisp.
    fn sweep(&mut self, ring: &[(Vec2, Vec2)], path: &[(f32, f32)], f: Finish) {
        self.sweep_leaving(ring, path, f, &[]);
    }

    /// A sweep that leaves the upright wall open over some spans of the outline (each from the
    /// point given to the next), for panels with openings to fill.
    fn sweep_leaving(&mut self, ring: &[(Vec2, Vec2)], path: &[(f32, f32)], f: Finish, gaps: &[u32]) {
        // Each segment: its two ends and its normal in profile space.
        let segs: Vec<(Vec2, Vec2, Vec2)> = path
            .windows(2)
            .filter_map(|w| {
                let (p0, p1) = (Vec2::from(w[0]), Vec2::from(w[1]));
                let t = p1 - p0;
                (t.length_squared() > 1e-14).then(|| (p0, p1, Vec2::new(t.y, -t.x).normalize()))
            })
            .collect();
        let smooth = |a: Vec2, b: Vec2| if a.dot(b) > 0.766 { (a + b).normalize() } else { a };
        let n = ring.len() as u32;
        for (j, &(p0, p1, normal)) in segs.iter().enumerate() {
            let n0 = if j > 0 { smooth(normal, segs[j - 1].2) } else { normal };
            let n1 = if j + 1 < segs.len() { smooth(normal, segs[j + 1].2) } else { normal };
            let base = self.mesh.vertices.len() as u32;
            for (at, pn) in [(p0, n0), (p1, n1)] {
                for (p, rn) in ring {
                    let q = *p + *rn * at.x;
                    self.vert(Vec3::new(q.x, q.y, at.y), Vec3::new(rn.x * pn.x, rn.y * pn.x, pn.y), f);
                }
            }
            for i in 0..n {
                if normal.x > 0.999 && gaps.contains(&i) {
                    continue;
                }
                let (a, b) = (base + i, base + (i + 1) % n);
                self.tri(a, b, b + n);
                self.tri(a, b + n, a + n);
            }
        }
    }

    /// Sweeps an outline along a profile with explicit analytic normals `(offset, z, n_out, n_z)`
    /// at every sample, avoiding normal discontinuities where curved rails meet flat side panels
    /// or front/back caps.
    fn sweep_leaving_normals(&mut self, ring: &[(Vec2, Vec2)], path: &[(f32, f32, f32, f32)], f: Finish, gaps: &[u32]) {
        let n = ring.len() as u32;
        for w in path.windows(2) {
            let (o0, z0, nx0, nz0) = w[0];
            let (o1, z1, nx1, nz1) = w[1];
            let (do_, dz) = (o1 - o0, z1 - z0);
            if do_ * do_ + dz * dz <= 1e-14 {
                continue;
            }
            let flat_wall = do_.abs() < 1e-6 && dz > 0.0 && nx0 > 0.999 && nx1 > 0.999;
            let base = self.mesh.vertices.len() as u32;
            for (o, z, nx, nz) in [(o0, z0, nx0, nz0), (o1, z1, nx1, nz1)] {
                let pn = Vec2::new(nx, nz).normalize_or_zero();
                for (p, rn) in ring {
                    let q = *p + *rn * o;
                    self.vert(Vec3::new(q.x, q.y, z), Vec3::new(rn.x * pn.x, rn.y * pn.x, pn.y), f);
                }
            }
            for i in 0..n {
                if flat_wall && gaps.contains(&i) {
                    continue;
                }
                let (a, b) = (base + i, base + (i + 1) % n);
                self.tri(a, b, b + n);
                self.tri(a, b + n, a + n);
            }
        }
    }

    /// A flat panel at z = 0 filling the rectangle `lo`..`hi`, with an opening for each hole:
    /// (centre x, outline). Holes are in order of x, each convex and clear of its neighbours.
    fn panel_with_holes(&mut self, lo: Vec2, hi: Vec2, holes: &[(f32, Vec<Vec2>)], f: Finish) {
        // One cell of the panel per hole, the cells meeting midway between holes.
        for (k, (cx, hole)) in holes.iter().enumerate() {
            let x0 = if k == 0 { lo.x } else { (holes[k - 1].0 + cx) * 0.5 };
            let x1 = if k + 1 == holes.len() { hi.x } else { (cx + holes[k + 1].0) * 0.5 };
            let centre = Vec2::new(*cx, 0.0);
            // Where the ray from the hole's centre through each of its points meets the cell's
            // edge, and which edge: 0 right, 1 top, 2 left, 3 bottom.
            let reach = |p: Vec2| -> (Vec2, usize) {
                let dir = p - centre;
                let mut best = (f32::MAX, 0);
                for (side, t) in [(x1 - cx) / dir.x, (hi.y) / dir.y, (x0 - cx) / dir.x, (lo.y) / dir.y].into_iter().enumerate() {
                    if t.is_finite() && t > 0.0 && t < best.0 {
                        best = (t, side);
                    }
                }
                (centre + dir * best.0, best.1)
            };
            let corners = [Vec2::new(x1, hi.y), Vec2::new(x0, hi.y), Vec2::new(x0, lo.y), Vec2::new(x1, lo.y)];
            let v = |b: &mut Builder, p: Vec2| b.vert(Vec3::new(p.x, p.y, 0.0), Vec3::Z, f);
            let n = hole.len();
            for i in 0..n {
                let (h0, h1) = (hole[i], hole[(i + 1) % n]);
                let ((e0, s0), (e1, s1)) = (reach(h0), reach(h1));
                // The fan h0, e0, any corners passed on the way round, e1, h1.
                let mut rim = vec![e0];
                let mut side = s0;
                while side != s1 {
                    rim.push(corners[side]);
                    side = (side + 1) % 4;
                }
                rim.push(e1);
                rim.push(h1);
                let apex = v(self, h0);
                let ids: Vec<u32> = rim.iter().map(|p| v(self, *p)).collect();
                for pair in ids.windows(2) {
                    self.tri(apex, pair[0], pair[1]);
                }
            }
        }
    }

    /// An opening sunk into the surface: a chamfered lip, walls going dark with depth, and a
    /// floor. The panel's hole is the outline moved out by `lip`.
    fn recess(&mut self, ring: &[(Vec2, Vec2)], lip: f32, depth: f32, lip_finish: Finish, wall: Finish) {
        self.sweep(ring, &[(lip, 0.0), (0.0, -lip)], lip_finish);
        self.shaded(0.45, |b| b.sweep(ring, &[(0.0, -lip), (0.0, -depth * 0.4)], wall));
        self.shaded(0.8, |b| b.sweep(ring, &[(0.0, -depth * 0.4), (0.0, -depth)], wall));
        self.cap(ring, 0.0, -depth, HOLE);
    }

    /// A flat face filling any simple closed outline (it need not be convex) at height `z`,
    /// facing +Z. Cut into triangles an ear at a time.
    fn fill(&mut self, points: &[Vec2], z: f32, f: Finish) {
        let ids: Vec<u32> = points.iter().map(|p| self.vert(Vec3::new(p.x, p.y, z), Vec3::Z, f)).collect();
        for [a, b, c] in ears(points) {
            self.tri(ids[a], ids[b], ids[c]);
        }
    }

    /// A flat face filling the outline (moved outward by `offset`) at height `z`, facing +Z.
    fn cap(&mut self, ring: &[(Vec2, Vec2)], offset: f32, z: f32, f: Finish) {
        self.cap_facing(ring, offset, z, Vec3::Z, f);
    }

    fn cap_facing(&mut self, ring: &[(Vec2, Vec2)], offset: f32, z: f32, normal: Vec3, f: Finish) {
        let centre = self.vert(Vec3::new(0.0, 0.0, z), normal, f);
        let first = self.mesh.vertices.len() as u32;
        for (p, rn) in ring {
            let q = *p + *rn * offset;
            self.vert(Vec3::new(q.x, q.y, z), normal, f);
        }
        let n = ring.len() as u32;
        for i in 0..n {
            self.tri(centre, first + i, first + (i + 1) % n);
        }
    }

    /// A raised pad: a wall up from z = 0 to `height`, a rounded top edge, and a flat top.
    fn pad(&mut self, ring: &[(Vec2, Vec2)], height: f32, fillet: f32, f: Finish) {
        let fillet = fillet.min(height);
        let mut path = vec![(0.0, 0.0)];
        arc(&mut path, -fillet, height - fillet, fillet, 0.0, FRAC_PI_2, 12);
        self.sweep(ring, &path, f);
        self.cap(ring, -fillet, height, f);
    }

    /// A contact shadow on the surface around a part: a band `width` wide outside the outline, in
    /// the surface's own finish, darkest against the part and fading to nothing.
    fn skirt(&mut self, ring: &[(Vec2, Vec2)], width: f32, z: f32, f: Finish, strength: f32) {
        self.skirt_onto(ring, width, z, z, f, strength);
    }

    /// The same, coming down from `z` at the part to `foot` at its outer edge: level with the
    /// surface there, or the edge of the band shows as a hairline.
    fn skirt_onto(&mut self, ring: &[(Vec2, Vec2)], width: f32, z: f32, foot: f32, f: Finish, strength: f32) {
        let rows = [(0.0, 1.0), (0.22, 0.55), (0.5, 0.22), (0.78, 0.06), (1.0, 0.0)];
        let n = ring.len() as u32;
        let base = self.mesh.vertices.len() as u32;
        let open = self.occ;
        for (at, shade) in rows {
            self.occ = strength * shade;
            for (p, rn) in ring {
                let q = *p + *rn * (width * at);
                self.vert(Vec3::new(q.x, q.y, z + (foot - z) * at), Vec3::Z, f);
            }
        }
        self.occ = open;
        for j in 0..rows.len() as u32 - 1 {
            for i in 0..n {
                let (a, b) = (base + j * n + i, base + j * n + (i + 1) % n);
                self.tri(a, b, b + n);
                self.tri(a, b + n, a + n);
            }
        }
    }

    /// Runs `build` with `occlusion` on everything it adds (a recess that sees little light).
    fn shaded(&mut self, occlusion: f32, build: impl FnOnce(&mut Builder)) {
        let open = self.occ;
        self.occ = occlusion;
        build(self);
        self.occ = open;
    }

    /// Runs `build` with the local frame moved by `local` (applied inside the current frame).
    fn at(&mut self, local: Mat4, build: impl FnOnce(&mut Builder)) {
        let outer = self.xf;
        self.xf = outer * local;
        build(self);
        self.xf = outer;
    }
}

/// Cuts a simple closed outline into triangles (indices into `points`), clipping one ear at a
/// time: a corner that turns the outline's way and has no other point inside it.
pub(crate) fn ears(points: &[Vec2]) -> Vec<[usize; 3]> {
    let cross = |a: Vec2, b: Vec2, c: Vec2| (b - a).perp_dot(c - a);
    let area: f32 = (0..points.len()).map(|i| points[i].perp_dot(points[(i + 1) % points.len()])).sum();
    let turn = area.signum();
    let mut left: Vec<usize> = (0..points.len()).collect();
    let mut out = Vec::with_capacity(points.len().saturating_sub(2));
    while left.len() > 3 {
        let n = left.len();
        let ear = (0..n).find(|&i| {
            let (a, b, c) = (points[left[(i + n - 1) % n]], points[left[i]], points[left[(i + 1) % n]]);
            cross(a, b, c) * turn > 1e-12
                && !left.iter().any(|&j| {
                    let p = points[j];
                    p != a && p != b && p != c && cross(a, b, p) * turn >= 0.0 && cross(b, c, p) * turn >= 0.0 && cross(c, a, p) * turn >= 0.0
                })
        });
        // A degenerate outline has no clean ear left: take any corner, so this always ends.
        let i = ear.unwrap_or(0);
        out.push([left[(i + n - 1) % n], left[i], left[(i + 1) % n]]);
        left.remove(i);
    }
    if left.len() == 3 {
        out.push([left[0], left[1], left[2]]);
    }
    out
}

/// Appends a circular arc in profile space: centre (co, cz), radius r, from angle a0 to a1
/// (0 points outward, a quarter turn points up).
fn arc(path: &mut Vec<(f32, f32)>, co: f32, cz: f32, r: f32, a0: f32, a1: f32, steps: usize) {
    for k in 0..=steps {
        let a = a0 + (a1 - a0) * k as f32 / steps as f32;
        path.push((co + r * a.cos(), cz + r * a.sin()));
    }
}

fn circle(r: f32, segs: usize) -> Vec<(Vec2, Vec2)> {
    (0..segs)
        .map(|i| {
            let a = i as f32 / segs as f32 * 2.0 * PI;
            let n = Vec2::new(a.cos(), a.sin());
            (n * r, n)
        })
        .collect()
}

fn translate(x: f32, y: f32, z: f32) -> Mat4 {
    Mat4::from_translation(Vec3::new(x, y, z))
}

/// The edge profile of the body from the back face round to the front face: smooth contoured
/// unibody rail with exact analytic normals `(offset, z, n_out, n_z)` so highlights flow without
/// a crease into the flat side walls, front glass and rear aluminium.
fn shell_profile(d: &PhoneDims) -> Vec<(f32, f32, f32, f32)> {
    // A quarter of an ellipse at each face: `e` in from the outline, `ez` along the side.
    let (e, ez) = (d.edge_r, d.edge_z());
    let steps = 24usize;
    let mut path = Vec::with_capacity(2 * (steps + 1));
    let normal = |a: f32| {
        let n = Vec2::new(a.cos() / e, a.sin() / ez).normalize();
        (n.x, n.y)
    };
    for k in 0..=steps {
        let a = -FRAC_PI_2 + FRAC_PI_2 * k as f32 / steps as f32;
        let (nx, nz) = normal(a);
        path.push((-e + e * a.cos(), -d.half_depth + ez + ez * a.sin(), nx, nz));
    }
    for k in 0..=steps {
        let a = FRAC_PI_2 * k as f32 / steps as f32;
        let (nx, nz) = normal(a);
        path.push((-e + e * a.cos(), d.half_depth - ez + ez * a.sin(), nx, nz));
    }
    path
}

#[cfg(test)]
pub(crate) fn detailed_body(d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
    detailed_body_with(d, color, logo, BodyOptions::default())
}

/// `opts`: custom metallic finish, notch/island toggle, and recorded island size.
pub(crate) fn detailed_body_with(d: &PhoneDims, color: DeviceColor, logo: bool, opts: BodyOptions) -> Mesh {
    let island = opts.island;
    let fitted = d.model.fit(color);
    let mut pal = match opts.custom_color {
        Some(srgb) => Palette::custom(srgb),
        None => Palette::of_device(d.model, fitted),
    };
    let tablet = is_tablet(d.screen.x / d.screen.y);
    let android = !tablet && d.model.android();
    if !tablet && !android {
        // Clean, smooth bead-blasted unibody aluminium and satin frosted back glass with zero
        // blocky procedural grain so edges and rails stay crisp and smooth at every zoom level.
        pal.body.pbr = [0.82, 0.39];
        pal.body.grain = 0.0;
        pal.button.pbr = [0.82, 0.34];
        pal.button.grain = 0.0;
        pal.back_glass.kind = MAT_COATED;
        pal.back_glass.pbr = [0.0, 0.40];
        pal.back_glass.grain = 0.0;
        if d.model == DeviceSize::Air {
            // The Air's frame and camera bar are polished titanium.
            pal.body = metal(pal.body.color, 0.16);
            pal.button = metal(pal.button.color, 0.14);
        }
    }
    if tablet {
        // The mark is polished into the aluminium and reads lighter than the blasted metal round
        // it (as metal here it would mirror the dark studio instead).
        pal.logo = Finish { kind: MAT_PBR, color: pal.body.color.map(|c| (c * 1.6 + 0.1).min(1.0)), pbr: [0.0, 0.3], grain: 0.0 };
        // A soft, evenly blasted back, as Matte's iPad: the studio's light spread over it.
        pal.body.pbr = [0.5, 0.62];
    }
    if android && d.model == DeviceSize::Galaxy {
        // Satin metal round frosted glass.
        pal.galaxy();
    } else if android {
        // A Pixel's frame is polished, where the others' is blasted; its back frosted glass.
        pal.body = metal(pal.body.color, 0.2);
        pal.button = metal(pal.button.color, 0.16);
        pal.back_glass = Finish { kind: ETCHED, color: pal.back_glass.color, pbr: [0.0, 0.42], grain: 0.5 };
    }
    let mut b = Builder { mesh: Mesh { vertices: Vec::new(), indices: Vec::new() }, pal, occ: 0.0, glazed: false, xf: Mat4::IDENTITY };

    // Shell: the frame swept round the outline, the glass front and the metal back.
    // On a phone or tablet the bottom edge's flat wall is left open: a panel with the port and speaker
    // openings cut in it goes there instead. (The outline runs right, top, left, bottom, each
    // corner SEGS + 1 points; a landscape phone's bottom is the outline's right-hand edge.)
    const SEGS: usize = 64;
    let ring = squircle_outline(d.half_w, d.half_h, d.corner_r, SEGS);
    // The same goes for the two long sides, where the buttons sit in cut recesses.
    let span = |corner: usize| (corner * (SEGS + 1) - 1) as u32;
    let (right_span, left_span, bottom_span, top_span) =
        if d.half_w > d.half_h { (span(1), span(3), span(4), span(2)) } else { (span(4), span(2), span(3), span(1)) };
    // A tablet has its buttons on the top and right edges, and grilles top and bottom.
    // The Android phone has both buttons on the right, and nothing on the left.
    let open: &[u32] = if tablet {
        &[top_span, right_span, bottom_span]
    } else if android {
        &[right_span, bottom_span]
    } else {
        &[right_span, left_span, bottom_span]
    };
    b.sweep_leaving_normals(&ring, &shell_profile(d), pal.body, open);
    // Front glass: rises gently and cleanly from the exact inner edge of the rail with no
    // sub-pixel 90° bevel or Z-overlap, keeping the bezel border smooth and free of edge sparkle.
    let glass_z = d.half_depth + GLASS_PROUD;
    let bevel_w = 0.0024;
    let glass_profile = [
        (-d.edge_r, d.half_depth, 0.34, 0.94),
        (-d.edge_r - bevel_w * 0.5, d.half_depth + GLASS_PROUD * 0.72, 0.16, 0.987),
        (-d.edge_r - bevel_w, glass_z, 0.0, 1.0),
    ];
    b.sweep_leaving_normals(&ring, &glass_profile, BLACK_GLASS, &[]);
    b.cap(&ring, -d.edge_r - bevel_w, glass_z, BLACK_GLASS);
    b.cap_facing(&ring, -d.edge_r, -d.half_depth, -Vec3::Z, pal.body);

    if tablet {
        tablet_hardware(&mut b, d, logo);
        return b.mesh;
    }
    if android {
        android_hardware(&mut b, d, logo, opts.hide_notch);
        return b.mesh;
    }

    // Hardware is laid out for an upright phone 2 units tall. A landscape phone is the same
    // phone on its side, and larger (its short side is the 2 units), so turn and scale the
    // layout in the plane of the screen; depth stays as it is.
    let landscape = d.half_w > d.half_h;
    let (short, long) = if landscape { (d.half_h, d.half_w) } else { (d.half_w, d.half_h) };
    let frame = if landscape {
        Mat4::from_rotation_z(FRAC_PI_2) * Mat4::from_scale(Vec3::new(long, long, 1.0))
    } else {
        Mat4::from_scale(Vec3::new(long, long, 1.0))
    };
    let w = short / long; // half width of the upright phone, its half height being 1
    let corner = d.corner_r / long;
    let hd = d.half_depth;
    let k = d.hardware_scale;
    // Straight run of each edge, clear of the continuous corners.
    let corner_span = squircle_span(short, long, d.corner_r) / long;
    let side_run = 1.0 - corner_span;
    let end_run = w - corner_span;

    b.at(frame, |b| {
        // ----- back (local +X is the viewer's right when looking at the back) -----
        // The hardware is the same size in millimetres on every phone, so on a larger body it is
        // built `k` times smaller, and the layout measures the body in the hardware's units.
        b.at(translate(0.0, 0.0, -hd) * Mat4::from_rotation_y(PI), |b| {
            // Shrunk about the top edge, which the camera is set against.
            b.at(translate(0.0, 1.0, 0.0) * Mat4::from_scale(Vec3::splat(k)) * translate(0.0, -1.0, 0.0), |b| {
                match d.model {
                    DeviceSize::Iphone17 => iphone17_back(b, w / k, corner / k, 2.0 / k, logo),
                    DeviceSize::Air => air_back(b, w / k, corner / k, 2.0 / k, logo),
                    _ => back_hardware(b, w / k, corner / k, 2.0 / k, logo),
                }
            });
        });

        // ----- sides: local +Z out of the side, local X up the phone -----
        // Each side's flat wall is a panel with a recess cut for every button; the button
        // stands in its recess with a gap all round. (centre, half length, height, finish)
        let half_t = (hd - d.edge_z()) * 0.5; // half thickness of a button
        // The camera control: a flush strip of dark sapphire in a polished surround.
        let sapphire = metal(pal.camera_control.color.map(|c| c * 0.55), 0.05);
        // Placed by their distance from the top edge, which is the same on every phone.
        let at = |y: f32, half_len: f32, height: f32, f: Finish| (1.0 - (1.0 - y) * k, half_len * k, height, f);
        // On the 17 and the Air, as Matte's renders of Apple's models measure them: (middle, length)
        // in millimetres from the top edge.
        let mm = |middle: f32, length: f32, height: f32, f: Finish| at(1.0 - middle / 75.0, length / 150.0, height, f);
        let (right, left) = match d.model {
            DeviceSize::Iphone17 => (
                [mm(102.7, 18.6, 0.0006, sapphire), mm(56.2, 18.8, 0.0062, pal.button)],
                [mm(64.1, 11.8, 0.0062, pal.button), mm(48.7, 11.8, 0.0062, pal.button), mm(33.25, 7.1, 0.0062, pal.button)],
            ),
            DeviceSize::Air => (
                [mm(105.95, 17.1, 0.0006, sapphire), mm(54.15, 17.9, 0.0062, pal.button)],
                [mm(61.55, 11.1, 0.0062, pal.button), mm(46.65, 11.1, 0.0062, pal.button), mm(31.9, 6.6, 0.0062, pal.button)],
            ),
            _ => (
                [at(-0.33, 0.078, 0.0006, sapphire), at(0.36, 0.115, 0.0062, pal.button)],
                [at(0.25, 0.066, 0.0062, pal.button), at(0.43, 0.066, 0.0062, pal.button), at(0.615, 0.036, 0.0062, pal.button)],
            ),
        };
        for (side, buttons) in [(1.0, &right[..]), (-1.0, &left[..])] {
            let frame = translate(side * w, 0.0, 0.0) * Mat4::from_rotation_y(side * FRAC_PI_2) * Mat4::from_rotation_z(FRAC_PI_2);
            // The frame scales local Z here (it's the phone's X), so undo it: buttons stand the
            // same height off the frame on any phone.
            b.at(frame * Mat4::from_scale(Vec3::new(1.0, 1.0, 1.0 / long)), |b| {
                let (gap, lip, depth) = (0.0022, 0.001, 0.007);
                let placed: Vec<(f32, f32, f32, Finish)> = buttons
                    .iter()
                    .map(|&(y, half_len, height, f)| (y.clamp(-side_run + half_len + 0.01, side_run - half_len - 0.01), half_len, height, f))
                    .collect();
                let well = |half_len: f32| outline(half_len + gap, half_t + gap, (half_t + gap) * 0.98, 20);
                let cut: Vec<(f32, Vec<Vec2>)> = placed
                    .iter()
                    .map(|&(x, half_len, _, _)| (x, well(half_len).iter().map(|(p, n)| Vec2::new(x, 0.0) + *p + *n * lip).collect()))
                    .collect();
                b.panel_with_holes(Vec2::new(-side_run, -(hd - d.edge_z())), Vec2::new(side_run, hd - d.edge_z()), &cut, pal.body);
                let soft_lip = Finish { pbr: [pal.body.pbr[0] * 0.75, 0.62], ..pal.body };
                for &(x, half_len, height, f) in &placed {
                    let flush = height < 0.002;
                    b.at(translate(x, 0.0, 0.0), |b| {
                        if flush {
                            b.recess(&well(half_len), lip, depth, pal.lens_ring, pal.body);
                        } else {
                            b.shaded(0.42, |b| b.recess(&well(half_len), lip, depth, soft_lip, pal.body));
                        }
                        b.at(translate(0.0, 0.0, -depth), |b| {
                            let cap = outline(half_len, half_t, half_t * 0.98, 20);
                            if flush {
                                b.glazed = true;
                                b.pad(&cap, depth + height, 0.0008, f);
                                b.glazed = false;
                            } else {
                                b.pad(&cap, depth + height, 0.0032, f);
                            }
                        });
                    });
                }
            });
        }

        // ----- bottom edge: local +Z out of the bottom, local X along it, local Y front to back -----
        b.at(translate(0.0, -1.0, 0.0) * Mat4::from_rotation_x(FRAC_PI_2), |b| {
            b.at(Mat4::from_scale(Vec3::new(k, k, k / long)), |b| bottom_hardware(b, end_run / k, (hd - d.edge_z()) / k));
        });

        // ----- front: the earpiece slit in the bezel above the screen -----
        let screen_top = d.screen.x.max(d.screen.y) / long;
        let glass_top = 1.0 - d.edge_r / long;
        b.at(translate(0.0, (screen_top + glass_top) * 0.5, hd + GLASS_PROUD + DECAL), |b| {
            let half = ((glass_top - screen_top) * 0.16).max(0.0015);
            // Under the glass it's a shade off the border's black, no more: a grey bar there
            // is the first thing the eye finds on a dark phone.
            b.cap(&outline(0.05, half, half * 0.99, 6), 0.0, 0.0, Finish { kind: MAT_CUTOUT, color: [0.0004; 3], pbr: [0.0, 0.09], grain: 0.0 });
        });

        // ----- front: the compact iPhone 18 Pro Dynamic Island pill over the screen -----
        if !opts.hide_notch && (0.43..=0.49).contains(&(d.screen.x.min(d.screen.y) / d.screen.x.max(d.screen.y))) {
            let (sw, sh) = (d.screen.x.min(d.screen.y) / long, d.screen.x.max(d.screen.y) / long);
            // ~35% narrower than iPhone 17 Pro's pill; fixed millimetre size across Pro / Pro Max.
            // The 17 and the Air keep the 17 Pro's wider one.
            let wide = if matches!(d.model, DeviceSize::Iphone17 | DeviceSize::Air) { 1.0 / 0.65 } else { 1.0 };
            let (mut half_w, mut half_h) = (0.205 * sw * k * wide, 0.039 * sh * k);
            let mut mid = sh * (1.0 - 0.068 * k);
            if island[0] > 0.0 && island[1] > 0.0 {
                // The recording's island, a touch over (its edge is soft), and this one, as one pill.
                let (w, h, y) = (island[0] * sw * 1.03, island[1] * sh * 1.06, sh * (1.0 - 2.0 * island[2]));
                let (top, bottom) = ((mid + half_h).max(y + h), (mid - half_h).min(y - h));
                half_w = half_w.max(w);
                half_h = (top - bottom) / 2.0;
                mid = (top + bottom) / 2.0;
            }
            b.at(translate(0.0, mid, d.screen_z + 0.0012), |b| {
                let cutout = Finish { kind: MAT_CUTOUT, color: [0.001, 0.0012, 0.0015], pbr: [0.0, 0.09], grain: 0.0 };
                b.cap(&outline(half_w, half_h, half_h * 0.995, 32), 0.0, 0.0, cutout);
                // The front camera behind the pill's glass: a lens just told from the black round
                // it by its coating's deep blue, and the dark of its opening in the middle.
                b.at(translate(half_w * 0.50, 0.0, 0.0003), |b| {
                    b.cap(&circle(half_h * 0.40, 32), 0.0, 0.0002,
                        Finish { color: [0.0035, 0.005, 0.014], ..cutout });
                    b.cap(&circle(half_h * 0.17, 24), 0.0, 0.0004,
                        Finish { color: [0.0008, 0.001, 0.002], ..cutout });
                });
            });
        }
    });

    // Antenna lines: thin bands of plastic running across the frame. Built in the device's own
    // units so they follow the edge profile exactly.
    let turn = if landscape { Mat4::from_rotation_z(FRAC_PI_2) } else { Mat4::IDENTITY };
    b.at(turn, |b| {
        let profile = shell_profile(d);
        let half_band = 0.0065 * long;
        let side_y = (side_run * long - 0.05 * long).min(0.8 * long);
        let end_x = (end_run * long * 0.62).min(0.21 * long);
        for (sx, sy) in [(1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0)] {
            antenna_band(b, &profile, Vec3::new(sx * short, sy * side_y, 0.0), Vec3::new(sx, 0.0, 0.0), Vec3::Y * half_band);
        }
        antenna_band(b, &profile, Vec3::new(end_x, long, 0.0), Vec3::Y, Vec3::X * half_band);
        antenna_band(b, &profile, Vec3::new(-end_x, -long, 0.0), -Vec3::Y, Vec3::X * half_band);
    });

    b.mesh
}

/// A band across the frame at `at` (a point on the outline, mid-depth): `out` is the outline's
/// outward direction there and `half` half the band, along the edge. Uses the exact analytic
/// shell profile normals and a flush lift so it never breaks the silhouette.
fn antenna_band(b: &mut Builder, profile: &[(f32, f32, f32, f32)], at: Vec3, out: Vec3, half: Vec3) {
    let pal = b.pal;
    let rows: Vec<(u32, u32)> = profile
        .iter()
        .map(|&(o, z, no, nz)| {
            let normal = (out * no + Vec3::Z * nz).normalize();
            let p = at + out * o + Vec3::Z * z + normal * ANTENNA_LIFT;
            (b.vert(p - half, normal, pal.antenna), b.vert(p + half, normal, pal.antenna))
        })
        .collect();
    for r in rows.windows(2) {
        b.tri(r[0].0, r[0].1, r[1].1);
        b.tri(r[0].0, r[1].1, r[1].0);
    }
}

/// Everything on the back: the glass panel, the camera plateau, lenses, flash, sensor, mic.
/// `w` is the phone's half width, `corner` its corner radius and `tall` its height, its top
/// edge being at y = 1.
fn back_hardware(b: &mut Builder, w: f32, corner: f32, tall: f32, logo: bool) {
    let pal = b.pal;
    // Camera plateau: forged continuously out of the aluminium unibody with a flowing G2-like
    // S-curve transition from the backplane up into the top flat face, slightly deeper on iPhone 18 Pro.
    let margin = 0.036;
    let (plat_w, plat_h) = (w - margin, 0.242);
    let plat_y = 1.0 - margin - plat_h;
    let plat_r = (corner - margin).clamp(0.06, plat_h * 0.9);
    let plat_z = 0.0325;
    b.at(translate(0.0, plat_y, 0.0), |b| {
        let ring = squircle_outline(plat_w, plat_h, plat_r, 48);
        // Smooth S-curve profile: sweeps gently out of the backplane (foot) and rolls cleanly
        // into the plateau top (shoulder) in one continuous pass with zero normal seam.
        let (foot, shoulder) = (0.015, 0.011);
        b.skirt(&ring, foot + 0.022, DECAL, pal.body, 0.32);
        let steps = 16usize;
        let mut s_curve = Vec::with_capacity(steps + 1);
        for k in 0..=steps {
            let t = k as f32 / steps as f32;
            // Smoothstep in Z paired with an S-eased inward offset for a CNC-milled cove-to-shoulder flow.
            let ease = t * t * (3.0 - 2.0 * t);
            let z = plat_z * ease;
            // Concave cove at bottom (positive outward offset), transitioning to convex shoulder (negative).
            let o = foot * (1.0 - t).powf(1.85) - shoulder * t.powf(1.65);
            s_curve.push((o, z));
        }
        b.sweep(&ring, &s_curve, pal.body);
        b.cap(&ring, -shoulder, plat_z, pal.body);
    });

    // Colour-matched Ceramic Shield glass panel set into the lower back.
    let top = plat_y - plat_h - 0.048;
    let bottom = 1.0 - tall + 0.072;
    let glass_w = w - 0.048;
    b.at(translate(0.0, (top + bottom) * 0.5, 0.0), |b| {
        let r = (corner - 0.048).clamp(0.05, glass_w * 0.6);
        let ring = squircle_outline(glass_w, (top - bottom) * 0.5, r, 48);
        // Soft, pixel-wide seam shadow and gentle flush edge so the glass join reads cleanly
        // without sub-pixel aliasing or dashed specular lines at video resolutions.
        b.skirt(&ring, 0.0055, DECAL, pal.body, 0.20);
        b.sweep(&ring, &[(0.0, DECAL), (-0.0032, 1.5 * DECAL)], pal.back_glass);
        b.cap(&ring, -0.0032, 1.5 * DECAL, pal.back_glass);
        // The maker's mark, PVD-mirror polished into the middle of the frosted glass.
        if logo {
            for outline in crate::logo::OUTLINES {
                let points: Vec<Vec2> = outline.iter().map(|p| Vec2::from(*p) * 0.215).collect();
                b.fill(&points, 2.5 * DECAL, pal.logo);
            }
        }
    });

    // Three lenses in a triangle at the viewer's left:
    // top-left = 48MP Fusion Main (6-blade variable aperture),
    // bottom-left = 48MP Ultra Wide, middle-right = Tetraprism Telephoto.
    let lens_r = (0.104f32).min(plat_h * 0.43).min(plat_w * 0.24);
    let col_x = -plat_w + 0.034 + lens_r;
    let stack = plat_h - lens_r - 0.023;
    let lenses = [
        (col_x, plat_y + stack, 0.60, 0.34, LensKind::VariableAperture),
        (col_x, plat_y - stack, 0.52, 0.25, LensKind::Standard),
        (col_x + lens_r * 2.14, plat_y, 0.60, 0.34, LensKind::Tetraprism),
    ];
    for (x, y, barrel, element, kind) in lenses {
        b.at(translate(x, y, plat_z), |b| lens(b, lens_r, barrel, element, kind, pal.body));
    }

    // Flash, microphone and enlarged LiDAR scanner in a column at the right.
    let aux_x = plat_w - 0.034 - lens_r * 0.62;
    let aux_trim = Finish { pbr: [pal.body.pbr[0], 0.46], ..pal.body };
    b.at(translate(aux_x, plat_y + stack, plat_z), |b| flash(b, lens_r * 0.36, aux_trim));
    b.at(translate(aux_x, plat_y - stack, plat_z), |b| {
        // LiDAR scanner: larger transmitter window flush in a smooth machined trim bezel, behind glass.
        let r = lens_r * 0.37;
        let ring = circle(r, 64);
        b.skirt(&ring, 0.0045, DECAL, pal.body, 0.16);
        let z = 0.0006 + DECAL;
        let rim = [(0.0, DECAL, 0.28, 0.96), (-r * 0.16, z, 0.0, 1.0)];
        b.sweep_leaving_normals(&ring, &rim, aux_trim, &[]);
        b.glazed = true;
        b.cap(&ring, -r * 0.16, z, SENSOR);
        b.cap(&ring, -r * 0.56, z + DECAL, SENSOR_CORE);
        b.glazed = false;
    });
    b.at(translate(aux_x, plat_y, plat_z), mic);
}

/// The flash, `r` across: an Adaptive True Tone diffuser with moulded Fresnel rings over the
/// dual-tone LED, in a `trim` rim.
fn flash(b: &mut Builder, r: f32, trim: Finish) {
    let pal = b.pal;
    let ring = circle(r, 64);
    b.skirt(&ring, 0.0045, DECAL, pal.body, 0.16);
    let z = 0.0006 + DECAL;
    let rim = [(0.0, DECAL, 0.28, 0.96), (-r * 0.14, z, 0.0, 1.0)];
    b.sweep_leaving_normals(&ring, &rim, trim, &[]);
    b.cap(&ring, -r * 0.14, z, FLASH_DIFFUSER);
    for at in [0.30, 0.46, 0.60] {
        b.sweep(&ring, &[(-r * at, z + DECAL), (-r * (at + 0.045), z + DECAL)], FLASH_RING);
    }
    b.cap(&ring, -r * 0.68, z + 2.0 * DECAL, FLASH_LED);
    b.cap(&ring, -r * 0.84, z + 3.0 * DECAL, FLASH_CORE);
}

/// The rear microphone: a hole with a subtle chamfered rim.
fn mic(b: &mut Builder) {
    let pal = b.pal;
    let r = 0.0078;
    let ring = circle(r, 18);
    b.sweep(&ring, &[(0.0022, DECAL), (0.0, DECAL)], pal.lens_ring);
    b.cap(&ring, 0.0, DECAL, HOLE);
}

/// A raised camera plateau `half_w` × `half_h` round its middle, its ends round (a pill),
/// standing `z` off the back: a cove sweeping out of the surface it stands on and rolling over
/// into its flat top.
fn plateau(b: &mut Builder, half_w: f32, half_h: f32, z: f32, foot: f32, shoulder: f32, finish: Finish) {
    let ring = outline(half_w, half_h, half_w.min(half_h) * 0.999, 40);
    b.skirt(&ring, foot + z * 0.68, DECAL, finish, 0.32);
    let steps = 16usize;
    let s_curve: Vec<(f32, f32)> = (0..=steps)
        .map(|k| {
            let t = k as f32 / steps as f32;
            let ease = t * t * (3.0 - 2.0 * t);
            (foot * (1.0 - t).powf(1.85) - shoulder * t.powf(1.65), z * ease)
        })
        .collect();
    b.sweep(&ring, &s_curve, finish);
    b.cap(&ring, -shoulder, z, finish);
}

/// Colour glass over the whole back, `inset` in from the outline, with the maker's mark in its
/// middle. `w` is the phone's half width, `corner` its corner and `tall` its height, its top edge
/// at y = 1.
fn glass_back(b: &mut Builder, w: f32, corner: f32, tall: f32, inset: f32, logo: bool) {
    let pal = b.pal;
    b.at(translate(0.0, 1.0 - tall * 0.5, 0.0), |b| {
        let ring = squircle_outline(w - inset, tall * 0.5 - inset, (corner - inset).max(0.02), 64);
        b.skirt(&ring, 0.0035, DECAL, pal.body, 0.16);
        b.sweep(&ring, &[(0.0, DECAL), (-0.0024, 1.5 * DECAL)], pal.back_glass);
        b.cap(&ring, -0.0024, 1.5 * DECAL, pal.back_glass);
        if logo {
            for outline in crate::logo::OUTLINES {
                let points: Vec<Vec2> = outline.iter().map(|p| Vec2::from(*p) * 0.215).collect();
                b.fill(&points, 2.5 * DECAL, pal.logo);
            }
        }
    });
}

/// iPhone 17's back, measured off Matte's render of Apple's model (millimetres from the
/// viewer's left and from the top, looking at the back): colour glass to the frame, the wide
/// and ultra-wide lenses one over the other in a pill 21.5 × 39 mm, the microphone between
/// them at its edge and the flash on the glass beside it.
fn iphone17_back(b: &mut Builder, w: f32, corner: f32, tall: f32, logo: bool) {
    // The pill and the mark are the glass's colour, deeper: the pill's anodised aluminium about
    // a third as bright and twice as saturated (Matte's lavender pill measures 133,121,145 on
    // glass of 214,207,217), the mark the glass's shade a little more saturated.
    let glass = b.pal.back_glass.color;
    let mean = (glass[0] + glass[1] + glass[2]) / 3.0;
    let saturated = glass.map(|c| (mean + (c - mean) * 1.4).max(0.0));
    b.pal.logo = Finish { kind: MAT_COATED, color: saturated.map(|c| (c * 0.98 + 0.01).min(1.0)), pbr: [0.0, 0.3], grain: 0.0 };
    let pal = b.pal;
    let mm = 1.0 / 75.0;
    let at = |x: f32, y: f32| (-w + x * mm, 1.0 - y * mm);
    glass_back(b, w, corner, tall, 0.8 * mm, logo);
    let top = 1.5 * DECAL;
    let pill_z = 0.75 * mm;
    let pill = Finish { kind: MAT_PBR, color: b.pal.accent, pbr: [0.3, 0.42], grain: 0.0 };
    let (px, py) = at(13.75, 22.0);
    b.at(translate(px, py, top), |b| plateau(b, 10.75 * mm, 19.5 * mm, pill_z, 0.5 * mm, 0.45 * mm, pill));
    b.pal.body = Finish { kind: MAT_PBR, color: pill.color, pbr: [0.6, 0.36], grain: 0.0 };
    // The lens rings are satin aluminium a light shade of the glass's colour (flat-on, polished
    // metal would mirror the dark studio).
    b.pal.lens_ring = Finish { kind: MAT_PBR, color: saturated.map(|c| c * 0.55), pbr: [0.25, 0.4], grain: 0.0 };
    for (y, barrel, element) in [(12.8, 0.60, 0.34), (30.75, 0.52, 0.25)] {
        let (x, y) = at(13.2, y);
        b.at(translate(x, y, top + pill_z), |b| lens(b, 8.0 * mm, barrel, element, LensKind::Standard, pill));
    }
    b.pal = pal;
    let (x, y) = at(20.6, 21.9);
    b.at(translate(x, y, top + pill_z), mic);
    let trim = Finish { pbr: [pal.body.pbr[0], 0.46], ..pal.body };
    let (x, y) = at(30.4, 22.35);
    b.at(translate(x, y, top), |b| flash(b, 3.0 * mm, trim));
}

/// iPhone Air's back, measured as the 17's: frosted glass to the frame and a polished bar across
/// the top, 66.3 × 24.3 mm and 3 mm proud, with the lens at its left and the microphone and
/// flash at its right.
fn air_back(b: &mut Builder, w: f32, corner: f32, tall: f32, logo: bool) {
    let pal = b.pal;
    let mm = 1.0 / 75.0;
    let at = |x: f32, y: f32| (-w + x * mm, 1.0 - y * mm);
    glass_back(b, w, corner, tall, 0.8 * mm, logo);
    let top = 1.5 * DECAL;
    let bar_z = 3.0 * mm;
    // The bar is satin, the frame's colour a little lighter than the glass; only the frame is
    // polished.
    let bar = Finish { kind: MAT_COATED, color: pal.back_glass.color.map(|c| (c * 1.25 + 0.012).min(1.0)), pbr: [0.0, 0.46], grain: 0.0 };
    let (_, by) = at(0.0, 15.15);
    b.at(translate(0.0, by, top), |b| plateau(b, w - 4.2 * mm, 12.15 * mm, bar_z, 1.0 * mm, 0.8 * mm, bar));
    b.pal.body = Finish { kind: MAT_PBR, color: bar.color, pbr: [0.6, 0.36], grain: 0.0 };
    // Its lens ring is the frame's polished titanium.
    b.pal.lens_ring = metal(pal.body.color.map(|c| (c * 1.1).min(1.0)), 0.12);
    let (x, y) = at(15.7, 15.3);
    b.at(translate(x, y, top + bar_z), |b| lens(b, 7.8 * mm, 0.60, 0.34, LensKind::Standard, bar));
    let (x, y) = at(51.3, 15.3);
    b.at(translate(x, y, top + bar_z), mic);
    let trim = Finish { pbr: [pal.body.pbr[0], 0.46], ..pal.body };
    let (x, y) = at(58.5, 15.3);
    b.at(translate(x, y, top + bar_z), |b| flash(b, 3.05 * mm, trim));
    b.pal = pal;
}

/// A camera's cover glass and what's seen through it, drawn by the shader (`MAT_OPTIC`): a disc
/// of `radius` at `z`, its UV running out to the unit circle at its edge.
fn optic(b: &mut Builder, radius: f32, z: f32, kind: LensKind) {
    let pupil = match kind { LensKind::VariableAperture => 0.37, LensKind::Tetraprism => 0.30, LensKind::Standard => 0.43 };
    let depth = match kind { LensKind::Tetraprism => 0.32, _ => 0.21 };
    let material = match kind { LensKind::VariableAperture => MAT_OPTIC + 0.1, LensKind::Tetraprism => MAT_OPTIC + 0.2, LensKind::Standard => MAT_OPTIC };
    let finish = Finish { kind: material, color: [0.20, 0.38, 0.52], pbr: [pupil, depth], grain: 0.0 };
    let center = b.vert(Vec3::new(0.0, 0.0, z), Vec3::Z, finish);
    b.mesh.vertices[center as usize].uv = [0.0, 0.0];
    for i in 0..96u32 {
        let a = i as f32 / 96.0 * 2.0 * PI;
        let uv = Vec2::new(a.cos(), a.sin());
        let id = b.vert(Vec3::new(uv.x * radius, uv.y * radius, z), Vec3::Z, finish);
        b.mesh.vertices[id as usize].uv = uv.to_array();
    }
    for i in 0..96u32 { b.tri(center, center + 1 + i, center + 1 + (i + 1) % 96); }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum LensKind {
    Standard,
    /// iPhone 18 Pro Main camera: six-blade mechanical variable-aperture iris around the optical core.
    VariableAperture,
    /// Tetraprism telephoto: folded light path with a rounded-square aperture opening.
    Tetraprism,
}

/// One camera: a polished ring around black cover glass, a thin trim ring, a barrel stepping
/// down in two stages, a tinted coating ring and a domed front element with a dark pupil.
/// `barrel` and `element` are radii as a share of `r`; `ground` is the finish of the surface it
/// stands on, which its contact shadow is drawn in.
fn lens(b: &mut Builder, r: f32, barrel: f32, element: f32, kind: LensKind, ground: Finish) {
    let pal = b.pal;
    let ring = circle(r, 80);
    let h = 0.019;
    let wall = r * 0.13;
    let o = |radius: f32| radius - r; // a radius as an offset from the outline

    // Contact shadow on the surface the lens stands on, plus a crisp machined seat groove.
    b.skirt(&ring, 0.014, DECAL, ground, 0.46);

    // Stepped double-bevel machined collar:
    // 1) satin anodized outer cylindrical wall rising from the plateau,
    // 2) smooth machined shoulder bevel catching clean studio rim light,
    // 3) narrow flat top lip,
    // 4) dark recessed inner sapphire glass seat.
    let step_h = h * 0.66;
    let outer_wall = [(0.0, 0.0), (0.0, step_h)];
    b.sweep(&ring, &outer_wall, pal.body);

    let mut collar = vec![(0.0, step_h)];
    arc(&mut collar, -0.0038, h - 0.0032, 0.0038, 0.0, FRAC_PI_2, 8);
    collar.push((-wall * 0.72, h));
    collar.push((-wall * 0.88, h - 0.0012));
    b.sweep(&ring, &collar, pal.lens_ring);

    // Dark recessed anodized seat stepping down to the sapphire cover glass.
    let glass_z = h - 0.0034;
    b.shaded(0.35, |b| {
        b.sweep(&ring, &[(-wall * 0.88, h - 0.0012), (-wall, glass_z)], LENS_SEAT);
    });

    if pal.back_glass.kind == MAT_COATED {
        optic(b, r - wall, glass_z, kind);
        return;
    }

    // Cover glass out to a thin machined trim ring at the mouth of the barrel.
    let (barrel_r, element_r) = (r * barrel, r * element);
    let trim = r * 0.032;
    b.sweep(&ring, &[(-wall, glass_z), (o(barrel_r + trim), glass_z)], LENS_GLASS);
    b.sweep(
        &ring,
        &[(o(barrel_r + trim), glass_z), (o(barrel_r + trim * 0.5), glass_z + 0.0006), (o(barrel_r), glass_z - 0.0005)],
        LENS_TRIM,
    );

    // Barrel: multi-step optical baffles stepping down to the iris/element (like real anti-flare
    // lens barrel threads), behind the continuous sapphire cover glass.
    let stop_z = (glass_z - r * 0.17).max(0.0015);
    let z1 = glass_z + (stop_z - glass_z) * 0.34;
    let z2 = glass_z + (stop_z - glass_z) * 0.68;
    let rim_r = element_r * 1.32;
    let r1 = rim_r + (barrel_r - rim_r) * 0.68;
    let r2 = rim_r + (barrel_r - rim_r) * 0.34;
    let mid_z = z2;
    let mid_r = r2;
    // Everything from here in is behind the cover glass, which carries on across the opening.
    b.glazed = true;
    b.shaded(0.22, |b| {
        b.sweep(&ring, &[(o(barrel_r), glass_z - 0.0005), (o(r1), z1)], LENS_BARREL);
        b.sweep(&ring, &[(o(r1), z1), (o(r1 * 0.95), z1)], LENS_STOP);
        b.sweep(&ring, &[(o(r1 * 0.95), z1), (o(r2), z2)], LENS_BARREL);
        b.sweep(&ring, &[(o(r2), z2), (o(r2 * 0.93), z2)], LENS_STOP);
    });
    b.shaded(0.38, |b| {
        b.sweep(&ring, &[(o(r2 * 0.93), z2), (o(rim_r), stop_z)], LENS_BARREL);
        if kind == LensKind::Standard {
            b.sweep(&ring, &[(o(rim_r), stop_z), (o(element_r), stop_z)], LENS_TINT);
        }
    });
    if kind == LensKind::Tetraprism {
        // A telephoto looks down a folded light path: its opening is a rounded square in a
        // dark floor, not a round element.
        b.shaded(0.35, |b| b.cap(&ring, o(rim_r), stop_z, LENS_STOP));
        let half = element_r * 0.8;
        let square = outline(half, half, half * 0.42, 8);
        b.shaded(0.35, |b| b.sweep(&square, &[(half * 0.2, stop_z + DECAL), (0.0, stop_z + DECAL)], LENS_TINT));
        b.cap(&square, 0.0, stop_z + DECAL, LENS_COATING);
        b.cap(&outline(half * 0.5, half * 0.5, half * 0.2, 6), 0.0, stop_z + 2.0 * DECAL, LENS_GLASS);
        b.glazed = false;
        return;
    }

    if kind == LensKind::VariableAperture {
        // Six-blade mechanical iris: six overlapping matte blades framing a hexagonal opening,
        // with crisp leading edges that catch studio highlights over the optical element beneath.
        let iris_outer = mid_r * 0.96;
        let iris_inner = element_r * 0.84;
        let iris_z = stop_z + (mid_z - stop_z) * 0.52;
        let bevel = iris_inner * 0.085;
        let hex = |k: usize, rad: f32| {
            let a = k as f32 * PI / 3.0 + PI / 6.0;
            Vec2::new(a.cos() * rad, a.sin() * rad)
        };
        let outer_pt = |a: f32| Vec2::new(a.cos() * iris_outer, a.sin() * iris_outer);
        for k in 0..6 {
            let p0 = hex(k, iris_inner);
            let p1 = hex((k + 1) % 6, iris_inner);
            let a0 = k as f32 * PI / 3.0 + PI / 6.0;
            let a1 = (k + 1) as f32 * PI / 3.0 + PI / 6.0;
            let mid_a = 0.5 * (a0 + a1);
            // Slightly tilted normal per blade so neighbouring blades catch distinct light.
            let blade_n = Vec3::new(mid_a.cos() * 0.09, mid_a.sin() * 0.09, 1.0).normalize();
            // Subtle step in z along the leading overlap edge of each blade.
            let z_lead = iris_z + 0.00055;
            let z_trail = iris_z + 0.0001;
            let q0 = outer_pt(a0);
            let qm = outer_pt(mid_a);
            let q1 = outer_pt(a1);
            // Inner blade body (3 triangles fanning cleanly over the 60° sector).
            let i_p0 = b.vert(Vec3::new(p0.x, p0.y, z_lead), blade_n, IRIS_BLADE);
            let i_p1 = b.vert(Vec3::new(p1.x, p1.y, z_trail), blade_n, IRIS_BLADE);
            let i_q0 = b.vert(Vec3::new(q0.x, q0.y, z_lead), blade_n, IRIS_BLADE);
            let i_qm = b.vert(Vec3::new(qm.x, qm.y, (z_lead + z_trail) * 0.5), blade_n, IRIS_BLADE);
            let i_q1 = b.vert(Vec3::new(q1.x, q1.y, z_trail), blade_n, IRIS_BLADE);
            b.tri(i_p0, i_q0, i_qm);
            b.tri(i_p0, i_qm, i_p1);
            b.tri(i_p1, i_qm, i_q1);
            // Crisp specular strip along the straight inner edge of each iris blade.
            let edge_dir = (p1 - p0).normalize();
            let out_dir = Vec2::new(edge_dir.y, -edge_dir.x);
            let out_dir = if out_dir.dot(p0 + p1) < 0.0 { -out_dir } else { out_dir };
            let e_n = Vec3::new(-out_dir.x * 0.35, -out_dir.y * 0.35, 0.93).normalize();
            let e0 = b.vert(Vec3::new(p0.x, p0.y, z_lead + 0.00015), e_n, IRIS_EDGE);
            let e1 = b.vert(Vec3::new(p1.x, p1.y, z_trail + 0.00015), e_n, IRIS_EDGE);
            let e2 = b.vert(Vec3::new(p1.x + out_dir.x * bevel, p1.y + out_dir.y * bevel, z_trail + 0.00015), e_n, IRIS_EDGE);
            let e3 = b.vert(Vec3::new(p0.x + out_dir.x * bevel, p0.y + out_dir.y * bevel, z_lead + 0.00015), e_n, IRIS_EDGE);
            b.tri(e0, e1, e2);
            b.tri(e0, e2, e3);
            // Radial seam bevel where this blade overlaps the previous blade.
            let seam_w = bevel * 0.7;
            let tang = Vec2::new(-a0.sin(), a0.cos());
            let s_n = Vec3::new(-tang.x * 0.45, -tang.y * 0.45, 0.89).normalize();
            let s0 = b.vert(Vec3::new(p0.x, p0.y, z_lead + 0.0002), s_n, IRIS_EDGE);
            let s1 = b.vert(Vec3::new(q0.x, q0.y, z_lead + 0.0002), s_n, IRIS_EDGE);
            let s2 = b.vert(Vec3::new(q0.x + tang.x * seam_w, q0.y + tang.y * seam_w, z_lead + 0.0001), s_n, IRIS_EDGE);
            let s3 = b.vert(Vec3::new(p0.x + tang.x * seam_w, p0.y + tang.y * seam_w, z_lead + 0.0001), s_n, IRIS_EDGE);
            b.tri(s0, s1, s2);
            b.tri(s0, s2, s3);
        }
        // Coated optical glass element visible through the hexagonal iris opening.
        b.shaded(0.35, |b| b.sweep(&ring, &[(o(rim_r), stop_z), (o(element_r), stop_z)], LENS_TINT));
    }

    // Front element: a shallow dome, with the dark pupil at its centre.
    let pupil = 0.34;
    let mut dome = Vec::new();
    let steps = 8;
    for k in 0..=steps {
        let t = (1.0 - pupil) * k as f32 / steps as f32; // 0 at the rim, towards 1 at the centre
        let rise = element_r * 0.14 * (1.0 - (1.0 - t).powi(2));
        dome.push((o(element_r * (1.0 - t)), stop_z + rise));
    }
    b.sweep(&ring, &dome, LENS_COATING);
    let &(tip_o, tip_z) = dome.last().unwrap();
    b.cap(&ring, tip_o, tip_z, LENS_GLASS);
    b.glazed = false;
}

/// The bottom edge: charging port, two screws, speaker and microphone holes. `run` is half the
/// straight length of the edge and `half_t` half its flat thickness.
fn bottom_hardware(b: &mut Builder, run: f32, half_t: f32) {
    let pal = b.pal;
    // Openings, left to right: microphone holes, the port, the speaker grille. Each is
    // (centre x, outline, lip, depth).
    let port_h = (0.0165f32).min(half_t * 0.55);
    let port = outline(0.056, port_h, port_h * 0.995, 10);
    let hole = circle(0.0066, 16);
    let (first, pitch) = (0.118, 0.0265);
    let fits = |k: usize| first + pitch * k as f32 + 0.012 < run;
    type Opening<'a> = (f32, &'a [(Vec2, Vec2)], f32, f32);
    let mut openings: Vec<Opening> = Vec::new();
    for k in (0..4).rev().filter(|k| fits(*k)) {
        openings.push((-(first + pitch * k as f32), &hole, 0.0012, 0.014));
    }
    openings.push((0.0, &port, 0.003, 0.034));
    for k in (0..5).filter(|k| fits(*k)) {
        openings.push((first + pitch * k as f32, &hole, 0.0012, 0.014));
    }

    // The edge's flat wall, with the openings cut out of it.
    let cut: Vec<(f32, Vec<Vec2>)> = openings
        .iter()
        .map(|&(x, ring, lip, _)| (x, ring.iter().map(|(p, n)| Vec2::new(x, 0.0) + *p + *n * lip).collect()))
        .collect();
    b.panel_with_holes(Vec2::new(-run, -half_t), Vec2::new(run, half_t), &cut, pal.body);

    for &(x, ring, lip, depth) in &openings {
        let is_port = lip > 0.002;
        b.at(translate(x, 0.0, 0.0), |b| {
            // The port has a polished lip and a bright shell; the small holes are plain.
            let lip_finish = if is_port { pal.lens_ring } else { pal.body };
            b.recess(ring, lip, depth, lip_finish, if is_port { pal.screw } else { pal.body });
            if is_port {
                // The contact tongue standing in the middle of the port.
                b.at(translate(0.0, 0.0, -depth), |b| {
                    b.shaded(0.25, |b| b.pad(&outline(0.041, port_h * 0.3, port_h * 0.25, 4), depth * 0.72, 0.002, PORT_TONGUE));
                });
            }
        });
    }

    // A screw either side of the port.
    for side in [-1.0, 1.0] {
        b.at(translate(side * 0.084, 0.0, 0.0), |b| {
            b.cap(&circle(0.0068, 16), 0.0, DECAL, pal.screw);
            b.cap(&circle(0.0028, 10), 0.0, 2.0 * DECAL, HOLE);
        });
    }
}

/// An opening cut into an edge's flat wall, at `x` along it.
enum Cut {
    Hole { x: f32, r: f32 },
    Port { x: f32, half_len: f32, half_h: f32 },
    /// A plain slot, such as a speaker's.
    Slot { x: f32, half_len: f32, half_h: f32 },
    Button { x: f32, half_len: f32, half_t: f32, height: f32, finish: Finish },
}

/// One edge's flat wall, as a panel with a well cut for each opening (given in order of x) and
/// what sits in it. Local X runs along the edge and +Z out of it; `run` is half the wall's
/// length and `flat` half its thickness.
fn edge(b: &mut Builder, run: f32, flat: f32, cuts: &[Cut]) {
    let pal = b.pal;
    // For each opening: its centre, the outline of its well, the lip round it, how deep it goes.
    type Well = (f32, Vec<(Vec2, Vec2)>, f32, f32);
    let wells: Vec<Well> = cuts
        .iter()
        .map(|cut| match *cut {
            Cut::Hole { x, r } => (x, circle(r, 16), r * 0.18, r * 2.2),
            Cut::Port { x, half_len, half_h } => (x, outline(half_len, half_h, half_h * 0.995, 10), half_h * 0.2, half_len * 0.6),
            Cut::Slot { x, half_len, half_h } => (x, outline(half_len, half_h, half_h * 0.995, 8), half_h * 0.2, half_h * 2.4),
            Cut::Button { x, half_len, half_t, .. } => {
                let gap = half_t * 0.3;
                (x, outline(half_len + gap, half_t + gap, (half_t + gap) * 0.98, 8), half_t * 0.12, half_t)
            }
        })
        .collect();
    let holes: Vec<(f32, Vec<Vec2>)> =
        wells.iter().map(|(x, ring, lip, _)| (*x, ring.iter().map(|(p, n)| Vec2::new(*x, 0.0) + *p + *n * *lip).collect())).collect();
    b.panel_with_holes(Vec2::new(-run, -flat), Vec2::new(run, flat), &holes, pal.body);
    for (cut, (x, ring, lip, depth)) in cuts.iter().zip(&wells) {
        let (lip, depth) = (*lip, *depth);
        b.at(translate(*x, 0.0, 0.0), |b| match *cut {
            Cut::Hole { .. } | Cut::Slot { .. } => b.recess(ring, lip, depth, pal.body, pal.body),
            Cut::Port { half_len, half_h, .. } => {
                // A polished lip, a bright shell, and the contact tongue standing in the middle.
                b.recess(ring, lip, depth, pal.lens_ring, pal.screw);
                b.at(translate(0.0, 0.0, -depth), |b| {
                    b.shaded(0.25, |b| b.pad(&outline(half_len * 0.73, half_h * 0.3, half_h * 0.25, 4), depth * 0.72, half_h * 0.1, PORT_TONGUE));
                });
            }
            Cut::Button { half_len, half_t, height, finish, .. } => {
                b.recess(ring, lip, depth, pal.body, pal.body);
                b.at(translate(0.0, 0.0, -depth), |b| b.pad(&outline(half_len, half_t, half_t * 0.98, 8), depth + height, height * 0.45, finish));
            }
        });
    }
}

/// A tablet's hardware, laid out for one held upright, 2 units tall (about 250 mm, so 1 mm is
/// about 0.008). Held that way its top button is on the top edge at the right, the volume
/// buttons on the right edge near the top, the port on the bottom edge, speaker grilles top and
/// bottom, and the front camera in the bezel beside the screen, which is the top once the
/// tablet is turned on its side. The rear camera is in the corner behind the top button.
fn tablet_hardware(b: &mut Builder, d: &PhoneDims, logo: bool) {
    let pal = b.pal;
    // As for a phone: a landscape tablet is the same tablet on its side, and larger.
    let landscape = d.half_w > d.half_h;
    let (short, long) = if landscape { (d.half_h, d.half_w) } else { (d.half_w, d.half_h) };
    let frame = if landscape {
        Mat4::from_rotation_z(FRAC_PI_2) * Mat4::from_scale(Vec3::new(long, long, 1.0))
    } else {
        Mat4::from_scale(Vec3::new(long, long, 1.0))
    };
    let (w, hd) = (short / long, d.half_depth);
    let flat = hd - d.edge_r;
    let corner_span = squircle_span(short, long, d.corner_r) / long;
    let (side_run, end_run) = (1.0 - corner_span, w - corner_span);
    // A millimetre in these units: the tablet is 2 long.
    let mm = 2.0 / crate::mesh::tablet_long_mm(d.screen.x / d.screen.y);

    b.at(frame, |b| {
        // ----- back (local +X is the viewer's right when looking at the back) -----
        b.at(translate(0.0, 0.0, -hd) * Mat4::from_rotation_y(PI), |b| {
            // Camera: a low square of the back's aluminium in the top corner, 27.8 mm across with 6 mm corners,
            // its middle 20.3 mm in from the side and 19.6 down from the top; the lens above the
            // LiDAR window down its outer side, a sensor, the flash and a microphone down its inner
            // side. Measured off Matte's iPad Pro 13", flat on, in millimetres.
            let (half, lift) = (13.9 * mm, 0.01);
            b.at(translate(-w + 20.3 * mm, 1.0 - 19.6 * mm, 0.0), |b| {
                let ring = squircle_outline(half, half, 6.0 * mm, 16);
                b.skirt(&ring, 0.012, DECAL, pal.body, 0.4);
                // Like the phone's plateau, it grows out of the back: a hollow curve at its
                // foot, a metal wall and a rounded shoulder, with a face of glass.
                let (foot, shoulder) = (0.0035, 0.0045);
                let mut rise = Vec::new();
                arc(&mut rise, foot, foot, foot, -FRAC_PI_2, -PI, 5);
                b.shaded(0.16, |b| b.sweep(&ring, &rise, pal.body));
                let mut top = vec![(0.0, foot)];
                arc(&mut top, -shoulder, lift - shoulder, shoulder, 0.0, FRAC_PI_2, 6);
                b.sweep(&ring, &top, pal.body);
                b.cap(&ring, -shoulder, lift, pal.body);
                // The lens is built to a phone's measure (a ring 0.074 across), scaled to 5.3 mm.
                b.at(translate(-6.6 * mm, 6.05 * mm, lift) * Mat4::from_scale(Vec3::splat(5.3 * mm / 0.074)), |b| {
                    lens(b, 0.074, 0.56, 0.30, LensKind::Standard, pal.body);
                });
                // LiDAR: black glass in a thin trim ring.
                b.at(translate(-6.6 * mm, -6.25 * mm, lift), |b| {
                    let window = circle(4.2 * mm, 32);
                    b.sweep(&window, &[(0.0028, DECAL), (0.0, DECAL)], LENS_TRIM);
                    b.cap(&window, 0.0, DECAL, SENSOR);
                });
                b.at(translate(6.3 * mm, 7.95 * mm, lift), |b| b.cap(&circle(1.8 * mm, 20), 0.0, DECAL, SENSOR));
                b.at(translate(6.1 * mm, -0.15 * mm, lift), |b| {
                    let ring = circle(3.0 * mm, 24);
                    b.pad(&ring, 0.0014, 0.001, pal.lens_ring);
                    b.cap(&ring, -0.0024, 0.0014 + DECAL, FLASH_DIFFUSER);
                    b.cap(&ring, -0.008, 0.0014 + 2.0 * DECAL, FLASH_LED);
                });
                b.at(translate(6.2 * mm, -8.05 * mm, lift), |b| b.cap(&circle(0.9 * mm, 12), 0.0, DECAL, HOLE));
            });
            // The maker's mark, upright, 35 mm tall, its middle 2.8 mm above the back's.
            if logo {
                for outline in crate::logo::OUTLINES {
                    let points: Vec<Vec2> = outline.iter().map(|p| (Vec2::from(*p) * 35.1 + Vec2::new(0.0, 2.8)) * mm).collect();
                    b.fill(&points, DECAL, pal.logo);
                }
            }
            // Three contacts for a keyboard, 5.25 mm apart, 11.8 mm up from the bottom edge:
            // pads under a light satin coat, lighter than the blasted metal, in a fine seam.
            let contact = Finish { kind: MAT_PBR, color: pal.body.color.map(|c| (c * 0.9 + 0.12).min(1.0)), pbr: [0.1, 0.45], grain: 0.0 };
            for x in [-5.25, 0.0, 5.25] {
                b.at(translate(x * mm, -1.0 + 11.8 * mm, 0.0), |b| {
                    let pad = circle(2.1 * mm, 24);
                    b.skirt(&pad, 0.0015, DECAL, pal.body, 0.3);
                    b.cap(&pad, 0.0, 2.0 * DECAL, contact);
                });
            }
        });

        // ----- edges: each a panel with its openings cut in. Local +Z out of the edge; the
        // frame scales that axis on a landscape tablet, so it is undone. -----
        let out = Mat4::from_scale(Vec3::new(1.0, 1.0, 1.0 / long));
        let half_t = flat * 0.48; // half thickness of a button
        let grille = |centre: f32| (0..7).map(move |i| Cut::Hole { x: centre + (i as f32 - 3.0) * 0.019, r: 0.0046 });
        // The top button, towards the right; the grilles keep clear of it.
        let (button_x, button_len) = (end_run - 0.075, 0.046);
        let grille_x = (w * 0.42).min(button_x - button_len - 0.085);

        let mut top: Vec<Cut> = grille(-grille_x).chain(grille(grille_x)).collect();
        top.push(Cut::Button { x: button_x, half_len: button_len, half_t, height: 0.004, finish: pal.button });
        b.at(translate(0.0, 1.0, 0.0) * Mat4::from_rotation_x(-FRAC_PI_2) * out, |b| edge(b, end_run, flat, &top));

        let port = Cut::Port { x: 0.0, half_len: 0.034, half_h: (0.0105f32).min(flat * 0.6) };
        let bottom: Vec<Cut> = grille(-grille_x).chain([port]).chain(grille(grille_x)).collect();
        b.at(translate(0.0, -1.0, 0.0) * Mat4::from_rotation_x(FRAC_PI_2) * out, |b| edge(b, end_run, flat, &bottom));

        // Volume up and down on the right edge (local X runs up the tablet here).
        let up = (0.78f32).min(side_run - 0.052);
        let volume = [up - 0.105, up].map(|x| Cut::Button { x, half_len: 0.042, half_t, height: 0.004, finish: pal.button });
        let side = translate(w, 0.0, 0.0) * Mat4::from_rotation_y(FRAC_PI_2) * Mat4::from_rotation_z(FRAC_PI_2);
        b.at(side * out, |b| edge(b, side_run, flat, &volume));

        // ----- front: the camera in the bezel beside the screen -----
        let screen_edge = d.screen.x.min(d.screen.y) / long;
        let glass_edge = w - d.edge_r / long;
        b.at(translate((screen_edge + glass_edge) * 0.5, 0.0, hd + GLASS_PROUD + DECAL), |b| {
            b.cap(&circle(0.0075, 20), 0.0, 0.0, LENS_GLASS);
            b.cap(&circle(0.0034, 14), 0.0, DECAL, LENS_COATING);
        });
    });
}

/// An Android phone's hardware, laid out for one held upright, 2 units tall: its camera on the
/// back (`pixel_back`, `galaxy_back`), power and volume on the right edge, a port, a speaker and
/// a microphone on the bottom, and a punch-hole camera at the top of the screen. Placed as on
/// Matte's models of them, measured straight on at 4K.
fn android_hardware(b: &mut Builder, d: &PhoneDims, logo: bool, hide_notch: bool) {
    let pal = b.pal;
    let galaxy = d.model == DeviceSize::Galaxy;
    let landscape = d.half_w > d.half_h;
    let (short, long) = if landscape { (d.half_h, d.half_w) } else { (d.half_w, d.half_h) };
    let frame = if landscape {
        Mat4::from_rotation_z(FRAC_PI_2) * Mat4::from_scale(Vec3::splat(long))
    } else {
        Mat4::from_scale(Vec3::splat(long))
    };
    let (w, corner, hd) = (short / long, d.corner_r / long, d.half_depth / long);
    let flat = hd - d.edge_r / long;
    let corner_span = squircle_span(short, long, d.corner_r) / long;
    let (side_run, end_run) = (1.0 - corner_span, w - corner_span);
    // A millimetre in these units: the phone is 2 tall.
    let mm = 2.0 / if galaxy { 163.6 } else if d.model == DeviceSize::PixelXl { 162.8 } else { 152.8 };

    b.at(frame, |b| {
        // ----- back (local +X is the viewer's right when looking at the back) -----
        b.at(translate(0.0, 0.0, -hd) * Mat4::from_rotation_y(PI), |b| {
            // The back is one sheet of frosted glass inside the frame.
            let inset = d.edge_r / long + 0.004;
            let sheet = squircle_outline(w - inset, 1.0 - inset, (corner - inset).max(0.02), 24);
            b.skirt(&sheet, 0.003, DECAL, pal.body, 0.5);
            b.cap(&sheet, 0.0, DECAL, pal.back_glass);
            if galaxy { galaxy_back(b, w, mm) } else { pixel_back(b, w, w - inset, mm) }
            // The maker's mark, as Matte's is: Google's G in the middle of a Pixel's back, 14 mm
            // across; SAMSUNG 81.5% of the way down a Galaxy's, 23.8 mm wide.
            if logo {
                if galaxy { samsung_mark(b, mm) } else { google_mark(b, mm) }
            }
        });

        // ----- edges -----
        let half_t = flat * 0.42;
        // Right edge (local X runs up the phone): a Pixel's power key above its long volume key,
        // a Galaxy's volume key above its power key.
        let key = |x: f32, half_len: f32| Cut::Button { x: x.min(side_run - half_len - 0.02), half_len, half_t, height: 0.006, finish: pal.button };
        let right = if galaxy { [key(0.186, 0.08), key(0.506, 0.123)] } else { [key(0.058, 0.134), key(0.368, 0.08)] };
        let side = translate(w, 0.0, 0.0) * Mat4::from_rotation_y(FRAC_PI_2) * Mat4::from_rotation_z(FRAC_PI_2);
        b.at(side, |b| edge(b, side_run, flat, &right));

        // Bottom edge: a microphone, the port, the speaker slot.
        let slot_x = (0.19f32).min(end_run - 0.085);
        let bottom = [
            Cut::Hole { x: -slot_x, r: 0.006 },
            Cut::Port { x: 0.0, half_len: 0.056, half_h: (0.0165f32).min(flat * 0.5) },
            Cut::Slot { x: slot_x, half_len: 0.065, half_h: 0.0075 },
        ];
        b.at(translate(0.0, -1.0, 0.0) * Mat4::from_rotation_x(FRAC_PI_2), |b| edge(b, end_run, flat, &bottom));

        // ----- front: the earpiece slit, and the camera in a hole punched in the screen -----
        let screen_top = d.screen.x.max(d.screen.y) / long;
        let glass_top = 1.0 - d.edge_r / long;
        b.at(translate(0.0, (screen_top + glass_top) * 0.5, hd + GLASS_PROUD / long + DECAL), |b| {
            let half = ((glass_top - screen_top) * 0.16).max(0.0015);
            b.cap(&outline(0.05, half, half * 0.99, 6), 0.0, 0.0, HOLE);
        });
        // The front camera, 4.4 mm across on a Pixel and 3.2 on a Galaxy, its middle 8.1 and
        // 6.1 mm from the top (Matte's, flat-on): a black hole with the lens a shade lighter in it.
        if !hide_notch {
            let (hole, below) = if galaxy { (1.6 * mm, 6.1 * mm) } else { (2.2 * mm, 8.1 * mm) };
            b.at(translate(0.0, 1.0 - below, (d.screen_z + 0.0012) / long), |b| {
                // A cutout as the iPhone's island is (plain paint here caught the screen glass's
                // light and read as a grey button): the lens told from the black by its coating's blue.
                let cutout = Finish { kind: MAT_CUTOUT, color: [0.001, 0.0012, 0.0015], pbr: [0.0, 0.09], grain: 0.0 };
                b.cap(&circle(hole, 40), 0.0, 0.0, cutout);
                b.cap(&circle(hole * 0.6, 32), 0.0, 0.0002, Finish { color: [0.0035, 0.005, 0.014], ..cutout });
                b.cap(&circle(hole * 0.26, 24), 0.0, 0.0004, Finish { color: [0.0008, 0.001, 0.002], ..cutout });
            });
        }
    });

    // Antenna lines across the frame, in the device's own units so they follow its edge.
    let turn = if landscape { Mat4::from_rotation_z(FRAC_PI_2) } else { Mat4::IDENTITY };
    b.at(turn, |b| {
        let profile = shell_profile(d);
        let half_band = 0.006 * long;
        let side_y = (side_run * long - 0.05 * long).min(0.82 * long);
        for (sx, sy) in [(1.0, 1.0), (1.0, -1.0), (-1.0, 1.0), (-1.0, -1.0)] {
            antenna_band(b, &profile, Vec3::new(sx * short, sy * side_y, 0.0), Vec3::new(sx, 0.0, 0.0), Vec3::Y * half_band);
        }
    });
}

/// A Pixel 10 Pro's camera bar: a polished pill across the back, 3.5 mm in from each side,
/// 22.7 mm tall with its top 13 mm from the phone's, standing 3 mm off it. A window of black
/// glass fills its left three quarters, over the ultra wide, the main camera and the periscope
/// telephoto's square window; the flash and a sensor share the metal at its right.
/// Google's G, 14 mm across, at the middle of a Pixel's back: a ring open at its upper right, a
/// bar into it from the right. Its proportions measured off Matte's (the ring 0.45 of the radius
/// thick, the bar from 0.11 above the middle to 0.27 below, the cut at about 45°).
fn google_mark(b: &mut Builder, mm: f32) {
    let r_out = 7.0 * mm;
    let r_in = 0.55 * r_out;
    let (top, bottom, left) = (0.11 * r_out, -0.27 * r_out, 0.02 * r_out);
    let at = |r: f32, deg: f32| Vec2::new(deg.to_radians().cos(), deg.to_radians().sin()) * r;
    let mut points = Vec::new();
    // Round the outside from the cut to where the bar's top meets it.
    let end = 360.0 + (top / r_out).asin().to_degrees();
    for i in 0..=96 {
        points.push(at(r_out, 48.0 + (end - 48.0) * i as f32 / 96.0));
    }
    // Along the bar's top, down its end, back along its bottom to the inside of the ring.
    points.push(Vec2::new(left, top));
    points.push(Vec2::new(left, bottom));
    let start = (bottom / r_in).asin().to_degrees();
    // Round the inside back to the cut.
    for i in 0..=72 {
        points.push(at(r_in, start - (start + 360.0 - 43.0) * i as f32 / 72.0));
    }
    // Polished and pale on every finish, as Matte's reads (~190/255 on Obsidian's ~47).
    let pal = b.pal;
    let mark = Finish { kind: MAT_PBR, color: pal.back_glass.color.map(|c| (c * 0.4 + 0.45).min(1.0)), pbr: [0.6, 0.18], grain: 0.0 };
    b.fill(&points, 2.0 * DECAL, mark);
}

/// SAMSUNG, set bold and extended with the A open at its foot as the wordmark is, 3.5 mm tall and
/// 23.8 mm wide, 81.5% of the way down a Galaxy's back: printed in the glass a shade glossier
/// than it, with a fine dark edge (as Matte's reads).
fn samsung_mark(b: &mut Builder, mm: f32) {
    let word: Vec<String> = "SΛMSUNG".chars().map(String::from).collect();
    let word: Vec<String> = if word.iter().all(|c| crate::keyfont::filled_bold(c).is_some()) { word } else { "SAMSUNG".chars().map(String::from).collect() };
    let letters: Vec<_> = word.iter().filter_map(|c| crate::keyfont::filled_bold(c)).collect();
    let (cap, stretch, width) = (3.5 * mm, 1.2, 23.8 * mm);
    let set: f32 = letters.iter().map(|l| l.2).sum::<f32>() * cap * stretch;
    let gap = ((width - set) / (letters.len() as f32 - 1.0)).max(0.0);
    let pal = b.pal;
    // The same frosted glass, a shade lighter, so only the edge tells the letters apart.
    let ink = Finish { color: pal.back_glass.color.map(|c| (c * 1.12 + 0.002).min(1.0)), ..pal.back_glass };
    let edge = Finish { kind: MAT_PBR, color: pal.back_glass.color.map(|c| c * 0.35), pbr: [0.0, 0.5], grain: 0.0 };
    let base = Vec2::new(-(set + gap * (letters.len() as f32 - 1.0)) * 0.5, -0.63 - cap * 0.5);
    // The edge: the letters again just under them, nudged a hair each way.
    let hair = 0.07 * mm;
    for (nudge, z, finish) in [
        (Vec2::new(hair, 0.0), 1.5 * DECAL, edge),
        (Vec2::new(-hair, 0.0), 1.5 * DECAL, edge),
        (Vec2::new(0.0, hair), 1.5 * DECAL, edge),
        (Vec2::new(0.0, -hair), 1.5 * DECAL, edge),
        (Vec2::ZERO, 2.0 * DECAL, ink),
    ] {
        let mut x = base.x;
        for (corners, indices, advance) in &letters {
            let ids: Vec<u32> = corners
                .iter()
                .map(|c| b.vert(Vec3::new(x + c[0] * cap * stretch + nudge.x, base.y + c[1] * cap + nudge.y, z), Vec3::Z, finish))
                .collect();
            for t in indices.chunks_exact(3) {
                b.tri(ids[t[0] as usize], ids[t[1] as usize], ids[t[2] as usize]);
            }
            x += advance * cap * stretch + gap;
        }
    }
}

/// An Android phone's back glass: MAT_COATED, etched finer.
const ETCHED: f32 = MAT_COATED + 0.2;

/// The glass over an Android phone's cameras and what's under it, drawn by the shader: MAT_OPTIC
/// and one of these.
pub(crate) const STACK: f32 = MAT_OPTIC + 0.3;
const PERISCOPE: f32 = MAT_OPTIC + 0.35;
const PANE: f32 = MAT_OPTIC + 0.4;
pub(crate) const FLASH: f32 = MAT_OPTIC + 0.45;

/// A Galaxy's lens collars, the bevel round each one's mouth, and its lenses' coating.
const GRAPHITE: Finish = metal([0.075, 0.077, 0.086], 0.30);
const BRIGHT_BEVEL: Finish = metal([0.40, 0.41, 0.44], 0.16);
pub(crate) const GALAXY_COATING: [f32; 3] = [0.16, 0.24, 1.0];

/// A flat window filling `ring` at `z`, its UV the place across it with `unit` as 1.
fn window(b: &mut Builder, ring: &[(Vec2, Vec2)], unit: f32, z: f32, kind: f32, color: [f32; 3], glass: f32) {
    let first = b.mesh.vertices.len();
    b.cap(ring, 0.0, z, Finish { kind, color, pbr: [glass, 0.0], grain: 0.0 });
    b.mesh.vertices[first].uv = [0.0, 0.0];
    for (vertex, (p, _)) in b.mesh.vertices[first + 1..].iter_mut().zip(ring) {
        vertex.uv = (*p / unit).to_array();
    }
}

/// `edge` is how far out the back's glass goes.
fn pixel_back(b: &mut Builder, w: f32, edge: f32, mm: f32) {
    let pal = b.pal;
    let (bar_len, bar_h, lift) = (w - 3.5 * mm, 11.35 * mm, 2.6 * mm);
    let bar_y = 1.0 - 13.1 * mm - bar_h;
    // Along the bar from its left end, as a share of its length.
    let along = |share: f32| -bar_len + 2.0 * bar_len * share;
    b.at(translate(0.0, bar_y, DECAL), |b| {
        let bar = outline(bar_len, bar_h, bar_h * 0.995, 24);
        // Its shadow, kept to the glass: the bar's ends come within it of the frame.
        let (first, tris) = (b.mesh.vertices.len(), b.mesh.indices.len());
        b.skirt_onto(&bar, 3.2 * mm, DECAL, 0.02 * DECAL, pal.back_glass, 0.42);
        let to_local = b.xf.inverse();
        for vertex in &mut b.mesh.vertices[first..] {
            let mut p = to_local.transform_point3(Vec3::from(vertex.pos));
            p.x = p.x.clamp(-edge, edge);
            vertex.pos = b.xf.transform_point3(p).into();
        }
        // The triangles that flattened against the edge go.
        for t in b.mesh.indices.split_off(tris).chunks_exact(3) {
            b.tri(t[0], t[1], t[2]);
        }
        // A hollow foot, a polished wall, a rounded shoulder.
        let (foot, shoulder) = (0.005, 0.42 * mm);
        let mut rise = Vec::new();
        arc(&mut rise, foot, foot, foot, -FRAC_PI_2, -PI, 6);
        b.shaded(0.16, |b| b.sweep(&bar, &rise, pal.lens_ring));
        let mut top = vec![(0.0, foot)];
        arc(&mut top, -shoulder, lift - shoulder, shoulder, 0.0, FRAC_PI_2, 8);
        b.sweep(&bar, &top, pal.lens_ring);
        // Its top bead-blasted where the wall is polished.
        b.cap(&bar, -shoulder, lift, Finish { kind: MAT_PBR, color: pal.body.color.map(|c| c * 0.76), pbr: [0.42, 0.52], grain: 1.0 });

        // The window, 0.7 mm in from the bar's edge: its left end follows the bar's, its right
        // end is three quarters along. A bright chamfer runs round it.
        let rim = 0.7 * mm;
        let (left, right) = (-bar_len + rim, along(0.751));
        let (win_len, win_h) = ((right - left) * 0.5, bar_h - rim);
        let (cut, proud) = (0.22 * mm, 0.16 * mm);
        let glass_z = lift + DECAL + proud;
        b.at(translate((left + right) * 0.5, 0.0, 0.0), |b| {
            let pane = outline(win_len, win_h, win_h * 0.995, 32);
            b.sweep(&pane, &[(cut, lift + DECAL), (0.0, glass_z)], metal(pal.lens_ring.color.map(|c| (c * 1.1 + 0.05).min(1.0)), 0.14));
            window(b, &pane, win_h, glass_z, PANE, [0.0; 3], 0.0);
        });
        // The cameras lie flush under it, measured off Google's own picture of the phone: the
        // ultra wide, the main camera (their elements 1.8 and 2.9 mm in radius) and the telephoto.
        let violet = [0.30, 0.17, 0.95];
        for (share, face, element) in [(0.154, 4.1 * mm, 1.85 * mm), (0.397, 6.5 * mm, 3.0 * mm)] {
            b.at(translate(along(share), 0.0, glass_z + DECAL), |b| window(b, &circle(face, 96), face, 0.0, STACK, violet, element / face));
        }
        b.at(translate(along(0.592), 0.0, glass_z + DECAL), |b| {
            window(b, &outline(3.8 * mm, 5.0 * mm, 1.1 * mm, 10), 5.0 * mm, 0.0, PERISCOPE, violet, 0.0);
        });

        // The flash above a sensor on the metal, each set in a hair-thin dark seat.
        let aux_x = along(0.848);
        for (y, r) in [(4.5 * mm, 3.05 * mm), (-4.55 * mm, 3.15 * mm)] {
            b.at(translate(aux_x, y, lift), |b| {
                let ring = circle(r, 64);
                b.sweep(&ring, &[(0.10 * mm, DECAL), (0.0, DECAL)], metal(pal.lens_ring.color.map(|c| c * 0.35), 0.3));
                if y > 0.0 {
                    window(b, &ring, r, DECAL, FLASH, [1.0, 0.90, 0.74], 0.0);
                } else {
                    // A smoked window: it holds a trace of the metal's colour.
                    let smoke = pal.lens_ring.color.map(|c| 0.02 + 0.2 * c);
                    b.cap(&ring, 0.0, DECAL, Finish { kind: MAT_COATED, color: smoke, pbr: [0.0, 0.3], grain: 0.0 });
                }
            });
        }
    });
}

/// A Galaxy S26 Ultra's cameras: three large lenses in a column on a raised island
/// 21 by 58 mm, 4.3 mm from the left edge (seen from behind) and 3.9 mm from the top, and two
/// smaller lenses standing on the glass beside it with the flash between them.
fn galaxy_back(b: &mut Builder, w: f32, mm: f32) {
    let pal = b.pal;
    let (half_w, half_h) = (10.5 * mm, 28.9 * mm);
    let (x, y) = (-w + 4.3 * mm + half_w, 1.0 - 3.9 * mm - half_h);
    // The island is the back's own glass, moulded up in two steps, each with a glossy edge.
    let edge = Finish { kind: MAT_PBR, color: pal.body.color, pbr: [0.8, 0.2], grain: 0.0 };
    let (step, tread) = (0.62 * mm, 0.85 * mm);
    let rise = 2.0 * step;
    b.at(translate(x, y, DECAL), |b| {
        for level in 0..2 {
            let set = tread * level as f32;
            let pill = outline(half_w - set, half_h - set, (half_w - set) * 0.995, 32);
            b.at(translate(0.0, 0.0, step * level as f32), |b| {
                b.skirt_onto(&pill, if level == 0 { 2.2 * mm } else { tread * 0.45 }, DECAL, 0.02 * DECAL, pal.back_glass, 0.34);
                let mut wall = vec![(0.0, 0.0)];
                let fillet = step * 0.7;
                arc(&mut wall, -fillet, step - fillet, fillet, 0.0, FRAC_PI_2, 8);
                b.sweep(&pill, &wall, edge);
                b.cap(&pill, -fillet, step, pal.back_glass);
            });
        }
    });
    for from_top in [14.1, 32.3, 50.7] {
        b.at(translate(x, 1.0 - from_top * mm, DECAL + rise), |b| galaxy_lens(b, 8.35 * mm, 0.33, 0.8 * mm, mm));
    }
    let side_x = -w + 33.0 * mm;
    for from_top in [14.5, 32.8] {
        b.at(translate(side_x, 1.0 - from_top * mm, DECAL), |b| galaxy_lens(b, 4.6 * mm, 0.36, 1.6 * mm, mm));
    }
    b.at(translate(side_x, 1.0 - 23.8 * mm, DECAL), |b| galaxy_flash(b, 1.9 * mm, mm, DECAL));
}

/// Its flash, in a hair-thin dark seat.
fn galaxy_flash(b: &mut Builder, r: f32, mm: f32, z: f32) {
    let ring = circle(r, 48);
    b.sweep(&ring, &[(0.14 * mm, z), (0.0, z)], LENS_TRIM);
    window(b, &ring, r, z, FLASH, [1.0, 0.84, 0.58], 0.0);
}

/// One of a Galaxy's cameras, standing on its own: a graphite collar whatever the phone's
/// colour, a fine bright bevel round its mouth, and black glass almost to its edge. `glass` is
/// the front element's radius as a share of the glass, `shadow` how far its shadow has to spread.
fn galaxy_lens(b: &mut Builder, r: f32, glass: f32, shadow: f32, mm: f32) {
    let (graphite, bevel) = (GRAPHITE, BRIGHT_BEVEL);
    let (h, turn, lip) = (1.5 * mm, 0.20 * mm, 0.30 * mm);
    let ring = circle(r, 96);
    b.skirt_onto(&ring, shadow, DECAL, 0.02 * DECAL, b.pal.back_glass, 0.5);
    b.sweep(&ring, &[(0.0, 0.0), (0.0, h - turn)], graphite);
    let mut round = Vec::new();
    arc(&mut round, -turn, h - turn, turn, 0.0, FRAC_PI_2, 8);
    b.sweep(&ring, &round, bevel);
    b.sweep(&ring, &[(-turn, h), (-turn - lip, h), (-turn - lip, h - 0.18 * mm)], graphite);
    let pane = r - turn - lip;
    window(b, &circle(pane, 96), pane, h - 0.18 * mm, STACK, GALAXY_COATING, glass);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bounds(m: &Mesh) -> (Vec3, Vec3) {
        m.vertices.iter().fold((Vec3::splat(f32::MAX), Vec3::splat(f32::MIN)), |(lo, hi), v| {
            (lo.min(Vec3::from(v.pos)), hi.max(Vec3::from(v.pos)))
        })
    }

    /// Every triangle is wound to face the way its normals point (the reflection pass culls by
    /// winding), and every normal is a unit vector.
    fn assert_sound(m: &Mesh) {
        assert_eq!(m.indices.len() % 3, 0);
        for v in &m.vertices {
            assert!((Vec3::from(v.normal).length() - 1.0).abs() < 1e-3, "normal {:?}", v.normal);
            assert!(v.pos.iter().all(|c| c.is_finite()));
        }
        for t in m.indices.chunks_exact(3) {
            let [a, b, c] = [t[0], t[1], t[2]].map(|i| &m.vertices[i as usize]);
            let face = (Vec3::from(b.pos) - Vec3::from(a.pos)).cross(Vec3::from(c.pos) - Vec3::from(a.pos));
            let facing = Vec3::from(a.normal) + Vec3::from(b.normal) + Vec3::from(c.normal);
            assert!(face.dot(facing) >= 0.0);
        }
    }

    #[test]
    fn optical_windows_have_valid_tangent_frames_in_both_orientations() {
        for model in [DeviceSize::Pro, DeviceSize::ProMax, DeviceSize::Android, DeviceSize::PixelXl, DeviceSize::Galaxy] {
            for aspect in [1206.0 / 2622.0, 2622.0 / 1206.0] {
                let dims = PhoneDims::for_device(aspect, 0.134, false, model);
                let mesh = detailed_body(&dims, DeviceColor::Black, true);
                assert_sound(&mesh);
                let mut optical_triangles = 0;
                for tri in mesh.indices.chunks_exact(3) {
                    let [a, b, c] = [tri[0], tri[1], tri[2]].map(|i| &mesh.vertices[i as usize]);
                    if (MAT_OPTIC..MAT_COATED).contains(&a.material) {
                        let u = Vec2::from(b.uv) - Vec2::from(a.uv);
                        let v = Vec2::from(c.uv) - Vec2::from(a.uv);
                        let determinant = u.perp_dot(v);
                        assert!(determinant.abs() > 1e-5, "singular optical UV frame");
                        let tangent = ((Vec3::from(b.pos) - Vec3::from(a.pos)) * v.y
                            - (Vec3::from(c.pos) - Vec3::from(a.pos)) * u.y) / determinant;
                        assert!(tangent.is_finite() && tangent.length() > 0.01);
                        optical_triangles += 1;
                    }
                }
                assert!(optical_triangles > 0);
            }
        }
        // A tablet's camera is drawn plainly.
        let dims = PhoneDims::for_device(0.75, 0.134, false, DeviceSize::Pro);
        let mesh = detailed_body(&dims, DeviceColor::Black, true);
        assert!(mesh.vertices.iter().all(|v| v.material < MAT_OPTIC));
    }

    #[test]
    fn phone_has_hardware_within_reach_of_the_body() {
        let d = PhoneDims::for_screen_aspect(1206.0 / 2622.0, 0.134, false);
        let m = detailed_body(&d, DeviceColor::Silver, true);
        assert_sound(&m);
        let (lo, hi) = bounds(&m);
        // The camera stands off the back; nothing else leaves the body by more than a button.
        assert!(lo.z < -d.half_depth - 0.03 && lo.z > -d.half_depth - 0.06, "camera depth {}", lo.z);
        assert!(hi.z <= d.screen_z + 0.003);
        assert!(hi.x <= d.half_w + 0.01 && lo.x >= -d.half_w - 0.01);
        // The screws by the port are two decals deep on the bottom edge.
        assert!(hi.y <= d.half_h + 0.001 && lo.y >= -d.half_h - 2.5 * DECAL);
        // Contact shadows are baked in, and fade out to nothing.
        let shaded = m.vertices.iter().filter(|v| v.uv[0] > 0.0).count();
        assert!(shaded > 500 && shaded < m.vertices.len() / 2, "{shaded} of {}", m.vertices.len());
    }

    #[test]
    fn every_colour_builds_the_same_shape() {
        let d = PhoneDims::for_screen_aspect(0.4615, 0.134, false);
        let silver = detailed_body(&d, DeviceColor::Silver, true);
        for color in [DeviceColor::Black, DeviceColor::Blue, DeviceColor::Orange, DeviceColor::Burgundy, DeviceColor::Glacier] {
            let m = detailed_body(&d, color, true);
            assert_eq!(m.indices, silver.indices);
            assert!(m.vertices.iter().zip(&silver.vertices).all(|(a, b)| a.pos == b.pos));
            assert!(m.vertices.iter().zip(&silver.vertices).any(|(a, b)| a.color != b.color));
        }
    }

    #[test]
    fn a_larger_phone_carries_the_same_hardware_smaller() {
        use crate::mesh::DeviceSize;
        let pro = PhoneDims::for_device(0.46, 0.134, false, DeviceSize::Pro);
        let max = PhoneDims::for_device(0.46, 0.134, false, DeviceSize::ProMax);
        let (a, b) = (detailed_body(&pro, DeviceColor::Silver, true), detailed_body(&max, DeviceColor::Silver, true));
        assert_sound(&b);
        assert_eq!(a.indices.len(), b.indices.len(), "same parts on both");
        // Thinner, and its camera stands less far off the back, by the ratio of the two heights.
        let k = 150.0 / 163.4;
        assert!((max.half_depth / pro.half_depth - k).abs() < 1e-4);
        let stand = |m: &Mesh, d: &PhoneDims| -bounds(m).0.z - d.half_depth;
        assert!((stand(&b, &max) / stand(&a, &pro) - k).abs() < 0.01, "{} vs {}", stand(&b, &max), stand(&a, &pro));
        // Still inside its own body.
        let (lo, hi) = bounds(&b);
        assert!(hi.x <= max.half_w + 0.01 && lo.x >= -max.half_w - 0.01 && lo.y >= -max.half_h - 0.003);
    }

    #[test]
    fn the_mark_fills_its_outline_and_can_be_left_off() {
        // Each outline is cut into triangles that cover exactly its area.
        for outline in crate::logo::OUTLINES {
            let points: Vec<Vec2> = outline.iter().map(|p| Vec2::from(*p)).collect();
            let area: f32 = (0..points.len()).map(|i| points[i].perp_dot(points[(i + 1) % points.len()])).sum::<f32>().abs() / 2.0;
            let tris = ears(&points);
            assert_eq!(tris.len(), points.len() - 2);
            let covered: f32 = tris.iter().map(|[a, b, c]| (points[*b] - points[*a]).perp_dot(points[*c] - points[*a]).abs() / 2.0).sum();
            assert!((covered - area).abs() < 1e-4, "{covered} of {area}");
        }
        // One unit tall, and off means no part of it is built.
        let ys = crate::logo::OUTLINES.iter().flat_map(|o| o.iter().map(|p| p[1]));
        let (lo, hi) = ys.fold((f32::MAX, f32::MIN), |(lo, hi), y| (lo.min(y), hi.max(y)));
        assert!((hi - lo - 1.0).abs() < 1e-3);
        let d = PhoneDims::for_screen_aspect(0.46, 0.134, false);
        let (with, without) = (detailed_body(&d, DeviceColor::Silver, true), detailed_body(&d, DeviceColor::Silver, false));
        assert_sound(&with);
        let points: usize = crate::logo::OUTLINES.iter().map(|o| o.len()).sum();
        assert_eq!(with.vertices.len() - without.vertices.len(), points);
    }

    #[test]
    fn a_tablet_has_its_own_hardware() {
        for aspect in [1668.0 / 2420.0, 2420.0 / 1668.0] {
            let d = PhoneDims::for_screen_aspect(aspect, 0.134, false);
            let (with, without) = (detailed_body(&d, DeviceColor::Silver, true), detailed_body(&d, DeviceColor::Silver, false));
            assert_sound(&with);
            let (lo, hi) = bounds(&with);
            // The camera stands off the back a little; buttons stand off the edges a little.
            assert!(lo.z < -d.half_depth - 0.008 && lo.z > -d.half_depth - 0.03, "camera depth {}", lo.z);
            assert!(hi.x <= d.half_w + 0.006 && lo.x >= -d.half_w - 0.006 && hi.y <= d.half_h + 0.006 && lo.y >= -d.half_h - 0.006);
            assert!(with.vertices.len() > 8000, "{} vertices", with.vertices.len());
            let mark: usize = crate::logo::OUTLINES.iter().map(|o| o.len()).sum();
            assert_eq!(with.vertices.len() - without.vertices.len(), mark);
        }
    }

    #[test]
    fn each_ipad_is_true_to_size() {
        // (screen pixels, the iPad's long side and thickness in millimetres), upright and on its side.
        for (w, h, long, thick) in [(1668.0, 2420.0, 249.7, 5.3), (2064.0, 2752.0, 281.6, 5.1)] {
            for aspect in [w / h, h / w] {
                let d = PhoneDims::for_screen_aspect(aspect, 0.134, false);
                // A millimetre in its units: its long side is 2 * the longer half.
                let mm = d.half_w.max(d.half_h) * 2.0 / long;
                let short = d.half_w.min(d.half_h) * 2.0 / mm;
                assert!((short - if long > 260.0 { 215.5 } else { 177.5 }).abs() < 1.0, "{long}: {short} mm wide");
                assert!((d.screen_inset / mm - 8.45).abs() < 0.01, "{long}: border {}", d.screen_inset / mm);
                assert!((d.half_depth * 2.0 / mm - thick).abs() < 0.01, "{long}: {} mm thick", d.half_depth * 2.0 / mm);
            }
        }
    }

    #[test]
    fn an_android_phone_is_the_same_phone_on_its_side() {
        for model in [DeviceSize::Android, DeviceSize::PixelXl, DeviceSize::Galaxy] {
            let aspect = 1280.0 / 2856.0;
            let up = PhoneDims::for_device(aspect, 0.134, false, model);
            let side = PhoneDims::for_device(1.0 / aspect, 0.134, false, model);
            // Everything in proportion to its length.
            for (a, b) in [(up.half_w, side.half_h), (up.corner_r, side.corner_r), (up.half_depth, side.half_depth), (up.edge_r, side.edge_r), (up.screen_inset, side.screen_inset)] {
                assert!((a / up.half_h - b / side.half_w).abs() < 1e-4, "{model:?}: {a} up, {b} on its side");
            }
            let (a, b) = (detailed_body(&up, DeviceColor::Obsidian, true), detailed_body(&side, DeviceColor::Obsidian, true));
            assert_sound(&b);
            // Its camera stands as far off its back.
            let stand = |m: &Mesh, d: &PhoneDims| (-bounds(m).0.z - d.half_depth) / d.half_h.max(d.half_w);
            assert!((stand(&a, &up) - stand(&b, &side)).abs() < 1e-3);
        }
    }

    #[test]
    fn each_android_phone_has_its_own_hardware() {
        for model in [DeviceSize::Android, DeviceSize::PixelXl, DeviceSize::Galaxy] {
            for aspect in [1280.0 / 2856.0, 2856.0 / 1280.0, 0.5625] {
                let d = PhoneDims::for_device(aspect, 0.134, false, model);
                let m = detailed_body(&d, DeviceColor::Black, true);
                assert_sound(&m);
                let (lo, hi) = bounds(&m);
                // The cameras stand 2.5 to 4 mm off the back; nothing else leaves the body by
                // more than a button.
                let long = d.half_h.max(d.half_w);
                let stand = (-lo.z - d.half_depth) / long;
                assert!(stand > 0.025 && stand < 0.05, "{model:?}: camera depth {stand}");
                let reach = 0.01 * long;
                assert!(hi.x <= d.half_w + reach && lo.x >= -d.half_w - reach && hi.y <= d.half_h + reach && lo.y >= -d.half_h - reach);
                // Its maker's mark, only while the switch is on.
                assert!(m.vertices.len() > detailed_body(&d, DeviceColor::Black, false).vertices.len() + 100, "{model:?}: no mark");
            }
            // Only an antenna line stands off its left edge: both buttons are on the right.
            let d = PhoneDims::for_device(0.448, 0.134, false, model);
            let (lo, hi) = bounds(&detailed_body(&d, DeviceColor::Obsidian, true));
            assert!(lo.x >= -d.half_w - 1.5 * DECAL && hi.x > d.half_w + 0.003, "{model:?}: {} .. {}", lo.x + d.half_w, hi.x - d.half_w);
        }
        // True to size: 8.6, 8.5 and 7.9 mm thick, a Galaxy's corners tighter than a Pixel's.
        let mm = |model: DeviceSize, height: f32| {
            let d = PhoneDims::for_device(0.45, 0.134, false, model);
            (d.half_depth * height, d.corner_r * height / 2.0)
        };
        let (pixel, xl, galaxy) = (mm(DeviceSize::Android, 152.8), mm(DeviceSize::PixelXl, 162.8), mm(DeviceSize::Galaxy, 163.6));
        for (got, want) in [(pixel.0, 8.6), (xl.0, 8.5), (galaxy.0, 7.9)] {
            assert!((got - want).abs() < 0.05, "{got} mm thick, not {want}");
        }
        assert!((pixel.1 - xl.1).abs() < 0.05 && galaxy.1 < pixel.1 * 0.7, "corners {pixel:?} {xl:?} {galaxy:?}");
    }

    #[test]
    fn iphone_17_and_air_are_true_to_size() {
        for model in [DeviceSize::Iphone17, DeviceSize::Air] {
            for color in [DeviceColor::Black, DeviceColor::Lavender, DeviceColor::SkyBlue] {
                let d = PhoneDims::for_device(1206.0 / 2622.0, 0.134, false, model);
                let m = detailed_body(&d, color, true);
                assert_sound(&m);
                let (lo, hi) = bounds(&m);
                assert!(hi.y <= d.half_h + 0.01 && lo.y >= -d.half_h - 0.01, "{model:?}");
                assert!(m.vertices.len() > detailed_body(&d, color, false).vertices.len() + 100, "{model:?}: no logo");
            }
        }
        // 7.95 and 5.64 mm thick; the Air's camera bar stands about 3 mm off its back, its lens
        // another 1.5 on top.
        let thick = |model: DeviceSize, height: f32| {
            let d = PhoneDims::for_device(0.46, 0.134, false, model);
            (d.half_depth * height, d)
        };
        let ((t17, _), (tair, air)) = (thick(DeviceSize::Iphone17, 149.6), thick(DeviceSize::Air, 156.2));
        assert!((t17 - 7.95).abs() < 0.05 && (tair - 5.64).abs() < 0.05, "{t17} {tair}");
        let (lo, _) = bounds(&detailed_body(&air, DeviceColor::SkyBlue, true));
        let proud = (-lo.z - air.half_depth) * 156.2 / 2.0;
        assert!(proud > 4.0 && proud < 5.0, "the Air's camera stands {proud} mm proud");
    }

    #[test]
    fn every_shape_of_device_builds() {
        for (aspect, corner) in [(0.4615, 0.05), (0.4615, 0.25), (0.5625, 0.134), (2.167, 0.134), (0.75, 0.134), (1.333, 0.2)] {
            let d = PhoneDims::for_screen_aspect(aspect, corner, false);
            let m = detailed_body(&d, DeviceColor::Silver, true);
            assert_sound(&m);
            let (lo, hi) = bounds(&m);
            assert!(hi.x <= d.half_w + 0.02 && lo.x >= -d.half_w - 0.02, "aspect {aspect}: x {} .. {}", lo.x, hi.x);
            assert!(hi.y <= d.half_h + 0.02 && lo.y >= -d.half_h - 0.02, "aspect {aspect}: y {} .. {}", lo.y, hi.y);
        }
    }
}
