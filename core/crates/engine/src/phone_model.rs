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

/// How much brighter the flash's lens shows through its cover than its own colour.
const FLASH_LIFT: f32 = 1.5;

/// Added to a material: the shader lights it with the iPhone Pro's fitted finishes.
pub(crate) const BACKLIT: f32 = 0.3;

/// The finishes' metal and glass as the shader's fits take them (measured against Matte's render
/// of Apple's model: silver is 1).
fn finish(name: &str) -> (Vec3, Vec3) {
    let (m, g) = match name {
        "black" => ([0.00226, 0.00216, 0.00212], [0.00153, 0.00153, 0.00153]),
        "glacier" => ([0.42091, 0.57542, 1.17834], [0.28688, 0.40476, 0.85493]),
        "burgundy" => ([0.01476, 0.00397, 0.00528], [0.00839, 0.00345, 0.00397]),
        _ => ([1.0, 1.0, 0.985], [1.0, 1.0, 1.0]),
    };
    (Vec3::from(m), Vec3::from(g))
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
        // The finish's metal and glass take the shader's fitted finishes (see `pro_metal_light` in
        // scene.wgsl): its colour sets the frame and plateau and the window, each other part kept
        // in its own proportion to them.
        let (metal, glass) = finish(&c.name);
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
                let (material, color, pbr) = match class(mi) {
                    // The front's black glass: the shader's deep black (as the drawn phone's).
                    4 => (MAT_GLASS, Vec3::new(1.0, 0.0, 0.0), [0.0; 2]),
                    5 => (MAT_GLAZED, lin(rgb), c.pbr[mi as usize]),
                    // The mark is the glass's own colour, polished (the shader knows it by its
                    // metalness); without it, plain glass.
                    6 => (MAT_COATED + BACKLIT, glass, if logo { [0.3, 0.42] } else { [0.0, 0.42] }),
                    7 => (MAT_COATED + BACKLIT, lin(rgb) * glass_k, [0.0, 0.42]),
                    8 | 9 => (MAT_PBR + BACKLIT, lin(rgb) * metal_k, [0.0, 0.39]),
                    // Black glass mirroring the studio: the LiDAR window, the lenses' covers.
                    10 => (MAT_PBR + BACKLIT, Vec3::ZERO, [1.0, 0.0]),
                    // The rings round the lenses: the finish's metal, a little smoother.
                    12 => (MAT_PBR + BACKLIT, metal, [0.0, 0.34]),
                    // The lenses' covers: mirroring the studio, softly (as Matte draws them).
                    13 => (MAT_PBR + BACKLIT, Vec3::ZERO, [1.0, 0.15]),
                    // The flash's Fresnel lens, seen through its cover: a pale neutral grey by its
                    // own shading, softened (its texture takes a tint from each finish, and rings
                    // darker than Matte's show), lifted by what the cover adds.
                    14 => (MAT_PBR + BACKLIT, Vec3::splat(((0.4 + 0.6 * lin(rgb).dot(Vec3::new(0.2126, 0.7152, 0.0722))) * FLASH_LIFT).min(1.0)), [0.0, 0.4]),
                    // The island: the display's own absorbing black.
                    15 => (MAT_CUTOUT, Vec3::splat(ISLAND), [0.0, 0.09]),
                    // The front camera in it: the island's black with its lens a faint dark blue.
                    16 => (MAT_CUTOUT, Vec3::splat(ISLAND) + lin(rgb) * FRONT_CAMERA, [0.0, 0.09]),
                    _ => (MAT_PBR, lin(rgb), c.pbr[mi as usize]),
                };
                Vertex { pos, normal, uv: [0.0; 2], material, color: color.into(), pbr }
            })
            .collect();
        Mesh { vertices, indices: self.indices.clone() }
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
        let back = |c| m.body(&d, c, true).vertices.iter().map(|v| v.color[0] + v.color[1] * 3.0 + v.color[2] * 7.0).sum::<f32>();
        let all = [DeviceColor::Silver, DeviceColor::Black, DeviceColor::Glacier, DeviceColor::Burgundy].map(back);
        for i in 0..4 {
            for j in 0..i {
                assert!((all[i] - all[j]).abs() > 1.0, "colours {i} and {j} look the same");
            }
        }
    }
}
