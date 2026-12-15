//! An iPhone built from a measured model (see `measured`) in place of the drawn one in
//! `hardware.rs`. Its file holds the phone upright, screen to +z: x across, y up, millimetres, the
//! screen's middle at the origin and the body's middle depth at z 0. Header: the screen's half
//! width and height and corner, the body's half width and height and half thickness, the body's
//! middle (y). Its colours are the maker's own, sampled into the vertices.

use glam::{Vec2, Vec3};

use crate::measured::{Colour, Raw};
use crate::mesh::{DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_COATED, MAT_CUTOUT, MAT_GLASS, MAT_GLAZED, MAT_PBR};

pub struct PhoneModel {
    screen_half: Vec2,
    screen_corner: f32,
    body_half: Vec2,
    half_depth: f32,
    /// Each material's class: 0 as given, 4 the front's black glass, 5 seen through a camera's
    /// cover glass, 6 the maker's mark and 7 the window under the back's frosted coat, 8 the
    /// finish's metal (9 the most of it: the frame and plateau), 10 black glass mirroring the
    /// studio (the LiDAR window), 12 the lenses' rings, 13 their covers, 14 the
    /// flash seen through its cover, 15 the island, 16 the front camera in it.
    classes: Vec<u32>,
    /// Position, normal, uv.
    vertices: Vec<[f32; 8]>,
    vertex_materials: Vec<u32>,
    indices: Vec<u32>,
    screen_points: Vec<Vec2>,
    screen_indices: Vec<u32>,
    colours: Vec<Colour>,
}

/// How the model sits in the scene: units per mm across and up the phone, and whether it lies
/// on its side (a landscape recording) with its top to the left.
#[derive(Clone, Copy)]
struct Fit {
    k: Vec2,
    landscape: bool,
}

impl Fit {
    fn place(&self, p: Vec3) -> Vec3 {
        let q = Vec3::new(p.x * self.k.x, p.y * self.k.y, p.z * self.k.x.min(self.k.y));
        if self.landscape { Vec3::new(-q.y, q.x, q.z) } else { q }
    }
    fn turn(&self, n: Vec3) -> Vec3 {
        let q = Vec3::new(n.x / self.k.x, n.y / self.k.y, n.z / self.k.x.min(self.k.y)).normalize_or_zero();
        if self.landscape { Vec3::new(-q.y, q.x, q.z) } else { q }
    }
}

/// How much of its own colour the front camera shows through the island's black.
const FRONT_CAMERA: f32 = 0.08;

/// The island's black (Matte's reads ~10/255 on a light app).
const ISLAND: f32 = 0.002;

/// Studio PBR palettes per Apple finish: `(metal, back_glass, logo)` in linear RGB.
/// Kept distinct and faithful across every pitch angle and studio preset without blowing out
/// Silver/Glacier to pure white or washing out Space Black/Burgundy.
fn finish(name: &str) -> (Vec3, Vec3, Vec3) {
    let (m, g, l) = match name {
        "black" => ([0.030, 0.030, 0.033], [0.018, 0.018, 0.021], [0.062, 0.062, 0.068]),
        "glacier" => ([0.35, 0.44, 0.67], [0.34, 0.43, 0.65], [0.54, 0.66, 0.92]),
        "burgundy" => ([0.095, 0.024, 0.034], [0.072, 0.016, 0.025], [0.17, 0.046, 0.062]),
        _ => ([0.54, 0.545, 0.56], [0.64, 0.645, 0.66], [0.80, 0.80, 0.82]),
    };
    (Vec3::from(m), Vec3::from(g), Vec3::from(l))
}

fn linear(c: u8) -> f32 {
    let c = c as f32 / 255.0;
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

impl PhoneModel {
    pub(crate) fn from_raw(r: Raw) -> Result<Self, String> {
        let h = r.header;
        if h.len() < 7 {
            return Err("phone model: short header".into());
        }
        if r.colours.is_empty() || r.colours.iter().any(|c| c.rgb.len() != r.vertices.len()) {
            return Err("phone model: no colours".into());
        }
        Ok(PhoneModel {
            screen_half: Vec2::new(h[0], h[1]),
            screen_corner: h[2],
            body_half: Vec2::new(h[3], h[4]),
            half_depth: h[5],
            classes: r.materials.iter().map(|m| m[0] as u32).collect(),
            vertices: r.vertices,
            vertex_materials: r.vertex_materials,
            indices: r.indices,
            screen_points: r.screen_points,
            screen_indices: r.screen_indices,
            colours: r.colours,
        })
    }

    /// The model's size in the scene: the body's long side 2 units (its short side, on its side,
    /// as the drawn phone), and across stretched a little (at most 4%) so the screen takes the
    /// recording's shape.
    fn fit(&self, screen_aspect: f32) -> Fit {
        let landscape = screen_aspect > 1.0;
        let upright = if landscape { 1.0 / screen_aspect } else { screen_aspect };
        let fit = (upright * self.screen_half.y / self.screen_half.x).clamp(0.96, 1.04);
        let k = if landscape {
            let s = 1.0 / self.body_half.x;
            Vec2::new(s, s / fit)
        } else {
            let s = 1.0 / self.body_half.y;
            Vec2::new(s * fit, s)
        };
        Fit { k, landscape }
    }

    fn fit_of(&self, d: &PhoneDims) -> Fit {
        let landscape = d.screen.x > d.screen.y;
        let (across, up) = if landscape { (d.screen.y, d.screen.x) } else { (d.screen.x, d.screen.y) };
        Fit { k: Vec2::new(across / self.screen_half.x, up / self.screen_half.y), landscape }
    }

    pub fn dims(&self, screen_aspect: f32, size: DeviceSize) -> PhoneDims {
        let f = self.fit(screen_aspect);
        let s = f.k.x.min(f.k.y);
        let body = f.place(self.body_half.extend(0.0)).truncate().abs();
        let screen = f.place(self.screen_half.extend(0.0)).truncate().abs();
        let half_depth = self.half_depth * s;
        PhoneDims {
            half_w: body.x,
            half_h: body.y,
            corner_r: (self.screen_corner + self.body_half.x - self.screen_half.x) * s,
            half_depth,
            edge_r: 1.05 * s,
            screen_inset: body.y - screen.y,
            screen,
            screen_z: half_depth + 0.0008,
            flat: false,
            hardware_scale: s * 75.0,
            model: size,
            base: None,
            centre_y: 0.0,
        }
    }

    pub fn screen_corner_r(&self, d: &PhoneDims) -> f32 {
        self.screen_corner * self.fit_of(d).k.min_element()
    }

    fn colour(&self, color: DeviceColor) -> &Colour {
        let name = match color {
            DeviceColor::Black | DeviceColor::SpaceBlack | DeviceColor::Obsidian => "black",
            DeviceColor::Burgundy | DeviceColor::Orange | DeviceColor::Pink | DeviceColor::Purple | DeviceColor::Lavender => "burgundy",
            DeviceColor::Glacier | DeviceColor::Blue | DeviceColor::MistBlue | DeviceColor::SkyBlue | DeviceColor::Moonstone => "glacier",
            _ => "silver",
        };
        self.colours.iter().find(|c| c.name == name).unwrap_or(&self.colours[0])
    }

    pub fn body(&self, d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
        let f = self.fit_of(d);
        let c = self.colour(color);
        let class = |mi: u32| self.classes[mi as usize];
        let lin = |rgb: &[u8; 3]| Vec3::new(linear(rgb[0]), linear(rgb[1]), linear(rgb[2]));
        // Studio PBR finishes: frame/plateau metal and frosted Ceramic Shield back glass respond
        // naturally to every studio preset and pitch angle, preserving per-vertex variations
        // (antenna bands, button grooves, glass gradient) in proportion to the finish.
        let (metal, glass, mark) = finish(&c.name);
        let (metal_pbr, ring_pbr, glass_pbr) = match c.name.as_str() {
            "black" => ([0.64, 0.38], [0.80, 0.20], [0.55, 0.46]),
            "burgundy" => ([0.58, 0.37], [0.78, 0.22], [0.52, 0.46]),
            "glacier" => ([0.56, 0.36], [0.78, 0.22], [0.32, 0.44]),
            _ => ([0.58, 0.35], [0.78, 0.20], [0.22, 0.44]),
        };
        let median = |want: u32| {
            let mut v: Vec<Vec3> = self.vertex_materials.iter().zip(&c.rgb).filter(|(&mi, _)| class(mi) == want).map(|(_, rgb)| lin(rgb)).collect();
            if v.is_empty() {
                return Vec3::ONE;
            }
            let mid = v.len() / 2;
            let at = |k: usize, v: &mut Vec<Vec3>| {
                v.sort_by(|a, b| a[k].total_cmp(&b[k]));
                v[mid][k]
            };
            Vec3::new(at(0, &mut v), at(1, &mut v), at(2, &mut v)).max(Vec3::splat(1e-4))
        };
        let (metal_k, glass_k) = (metal / median(9), glass / median(7));
        let vertices = self
            .vertices
            .iter()
            .zip(&self.vertex_materials)
            .zip(&c.rgb)
            .map(|((v, &mi), rgb)| {
                let pos = f.place(Vec3::new(v[0], v[1], v[2])).into();
                let normal = f.turn(Vec3::new(v[3], v[4], v[5])).into();
                let mut uv = [0.0f32; 2];
                let (material, color, pbr) = match class(mi) {
                    // The front's black glass: the shader's deep black (as the drawn phone's).
                    4 => (MAT_GLASS, Vec3::new(1.0, 0.0, 0.0), [0.0; 2]),
                    // Multi-element camera optics & stepped barrels seen through the sapphire cover
                    // pane (class 13 opaque cover discs are omitted from indices below so these
                    // real 3D optical elements are visible). Internal baffles and aperture blades
                    // use high-metalness near-black anodising (f0 ≈ albedo instead of dielectric
                    // 0.04) so they stay deep light-absorbing black rather than grey/slate under
                    // bright overhead studios, while the curved optical elements keep their AR sheen.
                    5 => {
                        let p = c.pbr[mi as usize];
                        if p[1] > 0.9 {
                            (MAT_GLAZED, Vec3::splat(0.003), [0.95, 0.82])
                        } else if p[1] > 0.4 {
                            let col = lin(rgb) * 0.35 + Vec3::splat(0.004);
                            (MAT_GLAZED, col, [p[0].max(0.85), p[1].min(0.55)])
                        } else {
                            (MAT_GLAZED, lin(rgb), p)
                        }
                    }
                    // The maker's mark: mirror-polished into the frosted back glass; without it,
                    // seamless frosted back glass.
                    6 if logo => (MAT_PBR, mark, [0.85, 0.12]),
                    6 => (MAT_COATED, glass, glass_pbr),
                    // Frosted Ceramic Shield back glass window.
                    7 => (MAT_COATED, (lin(rgb) * glass_k).min(Vec3::splat(0.92)), glass_pbr),
                    // Bead-blasted anodised aluminium unibody, plateau, buttons and antenna bands.
                    8 | 9 => {
                        uv[1] = 0.42;
                        (MAT_PBR, (lin(rgb) * metal_k).min(Vec3::splat(0.95)), metal_pbr)
                    }
                    // LiDAR scanner: deep glossy infrared-black optical glass (softly rolled-off
                    // reflection so it never flashes into flat grey under overhead softboxes).
                    10 => (MAT_GLASS, Vec3::new(1.0, 0.0, 0.0), [0.0; 2]),
                    // Machined polished rings round the camera lenses.
                    12 => {
                        let lift = if matches!(c.name.as_str(), "black" | "burgundy") { 1.15 } else { 1.04 };
                        (MAT_PBR, (metal * lift).min(Vec3::splat(0.95)), ring_pbr)
                    }
                    // Lens cover discs (class 13) are omitted from indices so class 5 optics show.
                    13 => (MAT_GLASS, Vec3::new(1.0, 0.0, 0.0), [0.0; 2]),
                    // True Tone flash Fresnel lens behind clear glass: warm pearl-cream tint
                    // lifted for `MAT_GLAZED`'s 0.54 interior transmission so the concentric rings
                    // read crisply.
                    14 => {
                        let luma = lin(rgb).dot(Vec3::new(0.2126, 0.7152, 0.0722));
                        let tone = (0.55 + 0.55 * luma).min(1.0);
                        (MAT_GLAZED, Vec3::new(1.0, 0.95, 0.86) * tone, [0.06, 0.34])
                    }
                    // The island: the display's own absorbing black.
                    15 => (MAT_CUTOUT, Vec3::splat(ISLAND), [0.0, 0.09]),
                    // The front camera in it: the island's black with its lens a faint dark blue.
                    16 => (MAT_CUTOUT, Vec3::splat(ISLAND) + lin(rgb) * FRONT_CAMERA, [0.0, 0.09]),
                    _ => (MAT_PBR, lin(rgb), c.pbr[mi as usize]),
                };
                Vertex { pos, normal, uv, material, color: color.into(), pbr }
            })
            .collect();
        // Drop the opaque lens-cover discs (class 13) so the multi-element 3D camera optics
        // underneath (class 5, `MAT_GLAZED`) are visible instead of occluded behind grey discs.
        let mut indices = Vec::with_capacity(self.indices.len());
        for tri in self.indices.chunks_exact(3) {
            if tri.iter().any(|&i| class(self.vertex_materials[i as usize]) == 13) {
                continue;
            }
            indices.extend_from_slice(tri);
        }
        Mesh { vertices, indices }
    }

    pub fn screen(&self, d: &PhoneDims) -> Mesh {
        let f = self.fit_of(d);
        let vertices = self
            .screen_points
            .iter()
            .map(|p| {
                let q = f.place(p.extend(0.0));
                let uv = [(q.x / d.screen.x) * 0.5 + 0.5, 0.5 - (q.y / d.screen.y) * 0.5];
                Vertex::new([q.x, q.y, d.screen_z], [0.0, 0.0, 1.0], uv, MAT_GLASS)
            })
            .collect();
        Mesh { vertices, indices: self.screen_indices.clone() }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bundled() -> Option<PhoneModel> {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/AppleModels/iphone-18-pro.bclm");
        let bytes = std::fs::read(path).ok()?;
        Some(PhoneModel::from_raw(crate::measured::parse(&bytes).expect("parses")).expect("a phone"))
    }

    #[test]
    fn apples_phone_stands_as_the_drawn_one_and_takes_the_recording() {
        let Some(m) = bundled() else { return };
        for aspect in [1206.0 / 2622.0, 2622.0 / 1206.0] {
            let d = m.dims(aspect, DeviceSize::Pro);
            assert!((d.screen.x / d.screen.y - aspect).abs() < 1e-3, "the screen takes the recording's shape");
            assert!((d.half_h - 1.0).abs() < 0.05, "the drawn phone's height: {}", d.half_h);
            let body = m.body(&d, DeviceColor::Silver, true);
            let (lo, hi) = body.vertices.iter().fold((Vec3::splat(f32::MAX), Vec3::splat(f32::MIN)), |(lo, hi), v| (lo.min(v.pos.into()), hi.max(v.pos.into())));
            assert!((hi.x - d.half_w).abs() < 0.01 && (hi.y - d.half_h).abs() < 0.01, "{hi:?} {d:?}");
            assert!(hi.z <= d.screen_z && lo.z < -d.half_depth, "the cameras stand proud of the back");
            for v in m.screen(&d).vertices {
                assert!(v.uv[0] > -0.01 && v.uv[0] < 1.01 && v.uv[1] > -0.01 && v.uv[1] < 1.01);
            }
        }
        // Each colour of Apple's own differs.
        let d = m.dims(0.46, DeviceSize::Pro);
        // Opaque lens-cover discs (class 13) must be omitted so real 3D camera optics (class 5) show.
        let silver = m.body(&d, DeviceColor::Silver, true);
        assert!(silver.indices.iter().all(|&i| m.classes[m.vertex_materials[i as usize] as usize] != 13));
        assert!(silver.indices.iter().any(|&i| m.classes[m.vertex_materials[i as usize] as usize] == 5));
        let back = |c| m.body(&d, c, true).vertices.iter().map(|v| v.color[0] + v.color[1] * 3.0 + v.color[2] * 7.0).sum::<f32>();
        let all = [DeviceColor::Silver, DeviceColor::Black, DeviceColor::Glacier, DeviceColor::Burgundy].map(back);
        for i in 0..4 {
            for j in 0..i {
                assert!((all[i] - all[j]).abs() > 1.0, "colours {i} and {j} look the same");
            }
        }
    }
}
