//! A laptop built from a measured model (see `measured`) in place of the drawn one in
//! `laptop.rs`. Its file holds the lid and base already posed with the lid at rest, in the lid's
//! space: x across, y up the lid, z out of the screen, the screen's middle at (0, 0, the lid's half
//! thickness). Header: the screen's half width and height and corner, the lid's top, bottom and
//! half width, its half thickness, unused, the hinge's line (y, z), the deck's back edge (y, z),
//! the base's depth and thickness, the lid's opening at rest (degrees).

use glam::{Vec2, Vec3};

use crate::laptop::{LaptopBase, LID};
use crate::measured::Raw;
use crate::mesh::{DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_GLASS, MAT_PBR};
use crate::phone_model::BACKLIT;

/// Millimetres a unit on the drawn laptop (its lid is 2 units, 212 mm, tall).
const MM: f32 = 2.0 / 212.0;

/// What a material is: as the file gives it, our aluminium, the maker's mark, or aluminium
/// perforated by the speaker grilles.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Class {
    Given,
    Aluminium,
    Mark,
    Grille,
}

#[derive(Clone, Copy, Debug)]
struct Material {
    class: Class,
    color: [f32; 3],
    pbr: [f32; 2],
    lid: bool,
}

/// The deck's aluminium against the lid's (its colour) and its light (a shade), and the keys'
/// light: each measured against Matte's render of Apple's model.
const DECK_TONE: f32 = 0.3;
const DECK_SHADE: f32 = 0.6;
const KEYS_SHADE: f32 = 0.18;

pub struct LaptopModel {
    /// The screen's half width and height, its corners' radius (mm).
    screen_half: Vec2,
    screen_corner: f32,
    /// The lid: its top (y), its half width, its half thickness (mm).
    lid_top: f32,
    lid_half_w: f32,
    half_depth: f32,
    /// The line the lid turns about (y, z), the deck's back edge (y, z), the base's depth and
    /// thickness (mm), and the lid's opening at rest (degrees).
    pivot: Vec2,
    deck_back: Vec2,
    depth: f32,
    thickness: f32,
    rest_deg: f32,
    materials: Vec<Material>,
    /// Position, normal, uv.
    vertices: Vec<[f32; 8]>,
    vertex_materials: Vec<u32>,
    indices: Vec<u32>,
    screen_points: Vec<Vec2>,
    screen_indices: Vec<u32>,
}

impl LaptopModel {
    pub(crate) fn from_raw(r: Raw) -> Result<Self, String> {
        let h = r.header;
        if h.len() < 15 {
            return Err("laptop model: short header".into());
        }
        let materials = r
            .materials
            .iter()
            .map(|m| Material {
                class: match m[0] as u32 {
                    1 => Class::Aluminium,
                    2 => Class::Mark,
                    3 => Class::Grille,
                    _ => Class::Given,
                },
                color: [m[1], m[2], m[3]],
                pbr: [m[4], m[5]],
                lid: m[7] > 0.5,
            })
            .collect::<Vec<_>>();
        Ok(LaptopModel {
            screen_half: Vec2::new(h[0], h[1]),
            screen_corner: h[2],
            lid_top: h[3],
            lid_half_w: h[5],
            half_depth: h[6],
            pivot: Vec2::new(h[8], h[9]),
            deck_back: Vec2::new(h[10], h[11]),
            depth: h[12],
            thickness: h[13],
            rest_deg: h[14],
            materials,
            vertices: r.vertices,
            vertex_materials: r.vertex_materials,
            indices: r.indices,
            screen_points: r.screen_points,
            screen_indices: r.screen_indices,
        })
    }

    /// Units per millimetre, across and up: the lid's top at 1 (as the drawn laptop's), and
    /// across stretched a little (at most 4%) so the screen takes the recording's shape.
    fn scale(&self, screen_aspect: f32) -> Vec2 {
        let s = 1.0 / self.lid_top;
        let fit = screen_aspect * self.screen_half.y / self.screen_half.x;
        Vec2::new(s * fit.clamp(0.96, 1.04), s)
    }

    pub fn dims(&self, screen_aspect: f32, size: DeviceSize) -> PhoneDims {
        let k = self.scale(screen_aspect);
        let half_depth = self.half_depth * k.y;
        let screen = self.screen_half * k;
        PhoneDims {
            half_w: self.lid_half_w * k.x,
            half_h: 1.0,
            corner_r: 9.0 * k.y,
            half_depth,
            edge_r: 0.8 * k.y,
            screen_inset: 1.0 - screen.y,
            screen,
            screen_z: half_depth + 0.0008,
            flat: false,
            hardware_scale: k.y / MM,
            model: size,
            base: Some(LaptopBase {
                depth: self.depth * k.y,
                thickness: self.thickness * k.y,
                lean: (self.rest_deg - 90.0).to_radians(),
                hinge: self.deck_back * k.y,
                pivot: Some(self.pivot * k.y),
            }),
            centre_y: 0.0,
        }
    }

    pub fn screen_corner_r(&self, d: &PhoneDims) -> f32 {
        self.screen_corner * d.screen.y / self.screen_half.y
    }

    /// Units per mm on `d`, across and up.
    fn scale_of(&self, d: &PhoneDims) -> Vec2 {
        Vec2::new(d.screen.x / self.screen_half.x, d.screen.y / self.screen_half.y)
    }

    pub fn body(&self, d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
        let k = self.scale_of(d);
        // The aluminium takes the shader's fitted finishes (see `pro_metal_light` in scene.wgsl),
        // as the iPhone from Apple's model does: Matte draws both under one studio.
        let alu: [f32; 3] = match color {
            DeviceColor::Black => [0.012, 0.012, 0.0125],
            _ => [1.0, 1.0, 1.0],
        };
        // How light the lid's back is at the hinge and at its top: silver darkens toward the
        // hinge, as Matte's does under its studio; space black already does by its lighting.
        let (lid_bottom, lid_top) = if color == DeviceColor::Black { (1.0, 1.0) } else { (0.3, 0.7) };
        let alu_pbr = [0.0, 0.39];
        let mut vertices = Vec::with_capacity(self.vertices.len());
        for (v, &mi) in self.vertices.iter().zip(&self.vertex_materials) {
            let m = self.materials[mi as usize];
            let pos = Vec3::new(v[0] * k.x, v[1] * k.y, v[2] * k.y);
            let normal = Vec3::new(v[3] / k.x, v[4] / k.y, v[5] / k.y).normalize_or_zero();
            let mut uv = [v[6], v[7]];
            let mut material = MAT_PBR;
            let (color, pbr) = match m.class {
                // The maker's mark: polished, near black (see `laptop::body`).
                Class::Mark if logo => ([0.02, 0.02, 0.0206], [1.0, 0.1]),
                // The lid's back is lighter on silver: it faces away from the key light (see
                // `laptop::body`).
                Class::Aluminium | Class::Mark | Class::Grille => {
                    material = MAT_PBR + BACKLIT;
                    // The lid's back darkens toward the hinge, as Matte's does under its studio.
                    let k = if m.lid && normal.z < -0.5 {
                        let u = ((v[1] - self.pivot.x) / (self.lid_top - self.pivot.x)).clamp(0.0, 1.0);
                        lid_bottom + (lid_top - lid_bottom) * u
                    } else if !m.lid && normal.y > 0.5 {
                        // The deck: the fits, made on a phone, light a face turned up to the
                        // studio's ceiling far brighter than Matte's deck shows.
                        uv[0] = 1.0 - DECK_SHADE;
                        DECK_TONE
                    } else {
                        1.0
                    };
                    ([alu[0] * k, alu[1] * k, alu[2] * k], alu_pbr)
                }
                Class::Given if m.color.iter().cloned().fold(0.0, f32::max) < 0.06 => {
                    if m.lid && pos.z > 0.0 {
                        // The lid's black glass: the shader's deep black (see `laptop::body`).
                        material = MAT_GLASS;
                        ([1.0, 0.0, 0.0], [0.0, 0.0])
                    } else if m.pbr[1] >= 0.75 {
                        // Openings (ports, vents, the hinge's gap): in their own shadow.
                        uv[0] = 0.9;
                        (m.color, m.pbr)
                    } else if (0.5..0.65).contains(&m.pbr[1]) {
                        // The keys.
                        // The keys, shaded down to Matte's (~47/255 seen from the front): the
                        // studio over them mirrored in their tops greyed them.
                        uv[0] = 1.0 - KEYS_SHADE;
                        ([0.007, 0.007, 0.008], [0.0, 0.46])
                    } else {
                        uv[0] = 0.5;
                        (m.color, m.pbr)
                    }
                }
                Class::Given => (m.color, m.pbr),
            };
            let mut out = Vertex { pos: pos.into(), normal: normal.into(), uv, material, color, pbr };
            if m.lid {
                out.material += LID;
            }
            vertices.push(out);
        }
        Mesh { vertices, indices: self.indices.clone() }
    }

    pub fn screen(&self, d: &PhoneDims) -> Mesh {
        let k = self.scale_of(d);
        let h = self.screen_half;
        let vertices = self
            .screen_points
            .iter()
            .map(|p| {
                let uv = [(p.x / h.x) * 0.5 + 0.5, 0.5 - (p.y / h.y) * 0.5];
                let mut v = Vertex::new([p.x * k.x, p.y * k.y, d.screen_z], [0.0, 0.0, 1.0], uv, MAT_GLASS);
                if d.base.is_some() {
                    v.material += LID;
                }
                v
            })
            .collect();
        Mesh { vertices, indices: self.screen_indices.clone() }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn bundled() -> Option<Vec<u8>> {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/AppleModels/macbook-pro-oled.bclm");
        std::fs::read(path).ok()
    }

    #[test]
    fn a_broken_file_is_refused() {
        assert!(crate::measured::parse(b"BCLM").is_err());
        assert!(crate::measured::parse(b"nope, not a model at all").is_err());
        if let Some(mut bytes) = bundled() {
            bytes.truncate(bytes.len() - 7);
            assert!(crate::measured::parse(&bytes).is_err());
            assert!(crate::measured::register(DeviceSize::Pro, &bundled().unwrap()).is_err(), "a laptop isn't a phone");
        }
    }

    #[test]
    fn apples_model_shuts_flat_on_its_deck_about_its_own_hinge() {
        let Some(bytes) = bundled() else { return };
        let m = LaptopModel::from_raw(crate::measured::parse(&bytes).expect("parses")).expect("a laptop");
        let d = m.dims(3024.0 / 1964.0, DeviceSize::LaptopOled);
        let base = d.base.expect("a base");
        assert!((base.rest_deg() - 92.0).abs() < 1e-3);
        assert!((d.screen.x / d.screen.y - 3024.0 / 1964.0).abs() < 1e-4, "the screen takes a Mac's shape");
        let body = m.body(&d, DeviceColor::Silver, true);
        assert!(body.vertices.iter().any(|v| v.material >= LID) && body.vertices.iter().any(|v| v.material < LID));
        // Shut, the screen lies face down just over the deck, from the hinge to the front.
        let (lid, _) = base.lid_uniform(d.half_h, d.half_depth, 0.0);
        let (c, s, p) = (lid[0], lid[1], Vec2::new(lid[2], lid[3]));
        let shut = |v: Vec3| {
            let q = Vec2::new(v.y, v.z) - p;
            Vec3::new(v.x, q.x * c - q.y * s + p.x, q.x * s + q.y * c + p.y)
        };
        let top = base.point(0.0, 0.0, 0.0);
        let mm = 1.0 / m.lid_top;
        for v in m.screen(&d).vertices {
            let h = (shut(Vec3::from(v.pos)) - top).dot(base.up());
            assert!(h > 0.0 && h < 3.0 * mm, "{} mm over the deck", h / mm);
        }
        // And nothing of the body ends up far below the feet.
        let feet = base.point(0.0, 0.0, 1.0);
        let lowest = body.vertices.iter().map(|v| (Vec3::from(v.pos) - feet).dot(base.up())).fold(f32::INFINITY, f32::min);
        assert!(lowest > -1.0 * mm, "{}", lowest / mm);
    }
}

