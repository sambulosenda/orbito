//! A laptop built from a measured model (see `measured`) in place of the drawn one in
//! `laptop.rs`. Its file holds the lid and base already posed with the lid at rest, in the lid's
//! space: x across, y up the lid, z out of the screen, the screen's middle at (0, 0, the lid's half
//! thickness). Header: the screen's half width and height and corner, the lid's top, bottom and
//! half width, its half thickness, unused, the hinge's line (y, z), the deck's back edge (y, z),
//! the base's depth and thickness, the lid's opening at rest (degrees).

use glam::{Vec2, Vec3};

use crate::laptop::{key_leak, LaptopBase, KEY_LEAK_FLOOR, KEY_LEGEND, LID};
use crate::measured::Raw;
use crate::mesh::{srgb_to_linear, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_GLASS, MAT_PBR};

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

/// The keys' light (a shade down so the studio ceiling doesn't wash the keycaps grey).
const KEYS_SHADE: f32 = 0.34;

/// How much wider (each side) and taller/deeper (in total) the 16-inch OLED MacBook Pro is than
/// the 14-inch Apple AR model (millimetres). Applied piecewise so the keyboard keeps its true
/// 18.8 mm key pitch, ports and camera pill stay 1:1, and the side speaker decks & trackpad grow
/// to genuine 16-inch proportions.
const DX16: f32 = 21.5;
const DY16: f32 = 27.0;

fn ramp(x: f32, lo: f32, hi: f32) -> f32 {
    ((x - lo) / (hi - lo)).clamp(0.0, 1.0)
}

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

    /// Effective (screen_half, lid_top, lid_half_w, pivot, deck_back, depth) in mm for `size`.
    fn sized_metrics(&self, size: DeviceSize) -> (Vec2, f32, f32, Vec2, Vec2, f32) {
        if size == DeviceSize::Laptop16Oled {
            let hy = DY16 * 0.5;
            (
                Vec2::new(self.screen_half.x + DX16, self.screen_half.y + hy),
                self.lid_top + hy,
                self.lid_half_w + DX16,
                Vec2::new(self.pivot.x - hy, self.pivot.y),
                Vec2::new(self.deck_back.x - hy, self.deck_back.y),
                self.depth + DY16,
            )
        } else {
            (self.screen_half, self.lid_top, self.lid_half_w, self.pivot, self.deck_back, self.depth)
        }
    }

    /// Units per millimetre, across and up: the lid's top at 1 (as the drawn laptop's), and
    /// across stretched a little (at most 4%) so the screen takes the recording's shape.
    fn scale(&self, screen_aspect: f32, size: DeviceSize) -> Vec2 {
        let (screen_half, lid_top, ..) = self.sized_metrics(size);
        let s = 1.0 / lid_top;
        let fit = screen_aspect * screen_half.y / screen_half.x;
        Vec2::new(s * fit.clamp(0.96, 1.04), s)
    }

    pub fn dims(&self, screen_aspect: f32, size: DeviceSize) -> PhoneDims {
        let (screen_half, _, lid_half_w, pivot, deck_back, depth) = self.sized_metrics(size);
        let k = self.scale(screen_aspect, size);
        let half_depth = self.half_depth * k.y;
        let screen = screen_half * k;
        PhoneDims {
            half_w: lid_half_w * k.x,
            half_h: 1.0,
            corner_r: 9.0 * k.y,
            half_depth,
            edge_r: 0.8 * k.y,
            screen_inset: 1.0 - screen.y,
            screen,
            screen_z: half_depth + 0.00015,
            flat: false,
            hardware_scale: k.y / MM,
            model: size,
            base: Some(LaptopBase {
                depth: depth * k.y,
                thickness: self.thickness * k.y,
                lean: (self.rest_deg - 90.0).to_radians(),
                hinge: deck_back * k.y,
                pivot: Some(pivot * k.y),
            }),
            centre_y: 0.0,
        }
    }

    pub fn screen_corner_r(&self, d: &PhoneDims) -> f32 {
        let (screen_half, ..) = self.sized_metrics(d.model);
        self.screen_corner * d.screen.y / screen_half.y
    }

    /// Units per mm on `d`, across and up.
    fn scale_of(&self, d: &PhoneDims) -> Vec2 {
        let (screen_half, ..) = self.sized_metrics(d.model);
        Vec2::new(d.screen.x / screen_half.x, d.screen.y / screen_half.y)
    }

    /// Maps a lid/screen `(x, y)` (mm) from 14-inch to 16-inch piecewise so the Apple logo, camera
    /// pill, hinge knuckles, and rounded corners remain 1:1.
    fn lid_16(x: f32, y: f32) -> (f32, f32) {
        let nx = x + x.signum() * DX16 * ramp(x.abs(), 122.0, 138.0);
        let ny = y + (DY16 * 0.5) * (ramp(y, 30.0, 60.0) - ramp(-y, 30.0, 60.0));
        (nx, ny)
    }

    pub fn body(&self, d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
        self.body_with(d, color, logo, None, false)
    }

    pub fn body_with(&self, d: &PhoneDims, color: DeviceColor, logo: bool, custom_color: Option<[f32; 3]>, hide_notch: bool) -> Mesh {
        let sixteen = d.model == DeviceSize::Laptop16Oled;
        let (screen_half, lid_top, _, pivot, ..) = self.sized_metrics(d.model);
        let k = self.scale_of(d);
        // Bead-blasted anodised aluminium lit by the scene's own studio PBR (as `laptop::body`
        // does): reacts to every studio preset, keeps Space Black genuinely dark, and stays
        // consistent across pitch angles without brightness cliffs between deck and edges.
        let (black, alu, alu_pbr): (bool, [f32; 3], [f32; 2]) = match custom_color {
            Some(srgb) => {
                let lin = srgb_to_linear(srgb).map(|v| v.clamp(0.025, 0.78));
                let luma = lin[0] * 0.2126 + lin[1] * 0.7152 + lin[2] * 0.0722;
                let dark = luma < 0.16;
                (dark, lin, [if dark { 0.64 } else { 0.58 }, if dark { 0.40 } else { 0.36 }])
            }
            None => {
                let is_black = DeviceSize::Laptop.fit(color) == DeviceColor::SpaceBlack;
                if is_black {
                    (true, [0.036, 0.037, 0.041], [0.64, 0.40])
                } else {
                    (false, [0.50, 0.51, 0.53], [0.58, 0.36])
                }
            }
        };
        // Etched Force Touch glass trackpad: subtly cooler & smoother satin finish than the
        // surrounding bead-blasted aluminium.
        let (pad_col, pad_pbr): ([f32; 3], [f32; 2]) = if black {
            ([alu[0] * 0.88, alu[1] * 0.90, alu[2] * 0.95], [0.40, 0.25])
        } else {
            ([alu[0] * 0.91, alu[1] * 0.92, alu[2] * 0.95], [0.34, 0.24])
        };
        let lean = (self.rest_deg - 90.0).to_radians();
        let base_dir = Vec2::new(-lean.sin(), lean.cos());
        let base_up = Vec2::new(lean.cos(), lean.sin());
        let mut vertices = Vec::with_capacity(self.vertices.len() + 4);
        for (v, &mi) in self.vertices.iter().zip(&self.vertex_materials) {
            let m = self.materials[mi as usize];
            let (mut vx, mut vy, mut vz) = (v[0], v[1], v[2]);
            let mut uv = [v[6], v[7]];
            // Measure deck-relative coordinates in the original 14" space before any 16" remap so
            // trackpad, hinge, and port classification stays exact.
            let rel14 = Vec2::new(v[1], v[2]) - self.deck_back;
            let along14 = rel14.dot(base_dir);
            let h14 = rel14.dot(base_up);
            // The card socket extends inboard of the speaker strip. Move the
            // complete connector rigidly, including the metal spring contacts.
            let port = !m.lid && m.class == Class::Given && v[0].abs() > 137.0
                && (18.0..85.0).contains(&along14) && (-8.5..-1.0).contains(&h14);
            let is_legend = m.class == Class::Given && !m.lid && m.color.iter().cloned().fold(1.0, f32::min) > 0.7;
            if sixteen {
                if m.lid {
                    (vx, vy) = Self::lid_16(vx, vy);
                } else {
                    if m.class == Class::Grille {
                        // Keep inner grille edge beside the 1:1 keyboard well and widen the outer
                        // edge into the 16-inch speaker deck, scaling hole columns proportionally
                        // so every perforation stays circular at ~0.78 mm pitch.
                        let inner = 140.88;
                        let old_w = 153.50 - inner;
                        let new_w = old_w + DX16;
                        let t = ((vx.abs() - inner) / old_w).clamp(0.0, 1.0);
                        vx = vx.signum() * (inner + t * new_w);
                        if uv[0] < -2.0 {
                            let cols = (-2.0 - uv[0]) * (new_w / old_w);
                            uv[0] = -2.0 - cols.round();
                        }
                    } else if port || (m.class == Class::Given && vx.abs() > 140.5) {
                        // Side port interiors and outer screws shift rigidly with the wall.
                        vx += vx.signum() * DX16;
                    } else {
                        // Move the feet and their seats toward the corners as a unit.
                        // Widen the pad through its flat centre, keeping the edge radii.
                        let bottom = h14 < -9.5;
                        let palm = (132.0..212.0).contains(&along14) && h14 > -1.0;
                        let shift = if bottom {
                            DX16 * ramp(vx.abs(), 80.0, 110.0)
                        } else if palm {
                            14.5 * ramp(vx.abs(), 0.0, 52.0) + (DX16 - 14.5) * ramp(vx.abs(), 79.0, 138.0)
                        } else {
                            DX16 * ramp(vx.abs(), 139.6, 140.8)
                        };
                        vx += vx.signum() * shift;
                    }
                    // Shift base down with the taller lid's hinge pivot, then deepen the gap behind
                    // the trackpad (+7 mm) and the straight middle of the trackpad (+20 mm = +27 mm).
                    let da = 7.0 * ramp(along14, 131.0, 133.2) + 20.0 * ramp(along14, 145.0, 174.0);
                    vy = vy - DY16 * 0.5 + base_dir.x * da;
                    vz += base_dir.y * da;
                }
            }
            let normal = Vec3::new(v[3] / k.x, v[4] / k.y, v[5] / k.y).normalize_or_zero();
            // Lift printed key legends an extra 0.03 mm (0.05 mm total, matching `laptop::body`)
            // so shallow grazing angles never fight the keycap in the depth buffer.
            let mut pos = Vec3::new(vx * k.x, vy * k.y, vz * k.y);
            if is_legend {
                pos += normal * (0.03 * k.y);
            }
            let mut material = MAT_PBR;
            let (color, pbr) = match m.class {
                // The maker's mark: mirror-polished, near black (see `laptop::body`).
                Class::Mark if logo => {
                    let t = if black { 0.008 } else { 0.018 };
                    ([t, t, t * 1.05], [1.0, 0.07])
                }
                // Perforated speaker grilles flanking the keyboard: preserve `uv` untouched
                // (`uv.x` encodes `-2 - col`, `uv.y` row position) so the shader drills the holes
                // into the exact same aluminium as the surrounding deck.
                Class::Grille => (alu, alu_pbr),
                Class::Aluminium | Class::Mark => {
                    // The satin finish breaks up highlights at close range.
                    uv[1] = if black { 1.18 } else { 1.24 };
                    if m.lid {
                        // Smoothly soften the lid's back so it carries a gentle studio gradient
                        // instead of a harsh softbox stripe, and stays true to finish across
                        // pitch angles without blowing out or turning charcoal.
                        let b = (-normal.z).clamp(0.0, 1.0);
                        let back = b * b * (3.0 - 2.0 * b);
                        let u = ((vy - pivot.x) / (lid_top - pivot.x)).clamp(0.0, 1.0);
                        let lift = if black { 0.88 + 0.08 * u } else { 1.04 + 0.10 * u };
                        let tone = 1.0 + (lift - 1.0) * back;
                        let rough = alu_pbr[1] + (if black { 0.06 } else { 0.14 }) * back;
                        ([alu[0] * tone, alu[1] * tone, alu[2] * tone], [alu_pbr[0], rough])
                    } else if v[0].abs() > 144.0 && (18.0..85.0).contains(&along14)
                        && (-7.6..-1.2).contains(&h14) && normal.x.abs() < 0.33
                    {
                        // Inner socket walls are shielded from the studio. A small
                        // bright chamfer survives along the edge of each opening.
                        let depth = self.lid_half_w - v[0].abs();
                        uv[0] = 0.30 + 0.66 * ramp(depth, 0.1, 2.7);
                        (alu.map(|c| 0.56 * c + 0.10), [0.88, 0.24])
                    } else if v[0].abs() > 149.0 && (87.0..191.0).contains(&along14)
                        && (-9.0..-5.0).contains(&h14) && normal.x * v[0].signum() * 0.8 - normal.y * 0.6 < 0.14
                    {
                        // Inside the long diagonal cooling slots under the side rail.
                        uv[0] = 0.78 + 0.20 * ramp(self.lid_half_w - v[0].abs(), 1.0, 3.2);
                        (alu, alu_pbr)
                    } else if v[0].abs() <= 63.0 && (133.0..=212.0).contains(&along14) && h14 <= -0.05 && h14 > -0.8 {
                        if h14 < -0.15 {
                            // Recessed hairline seam groove around the trackpad.
                            uv[0] = 0.72;
                            uv[1] = 0.2;
                            (alu, alu_pbr)
                        } else if normal.y > 0.9 {
                            // Etched Force Touch glass pad top face.
                            uv[1] = 0.14;
                            (pad_col, pad_pbr)
                        } else {
                            // Bevel edge of the glass trackpad dropping into the groove.
                            uv[0] = 0.36;
                            uv[1] = 0.14;
                            (pad_col, pad_pbr)
                        }
                    } else {
                        // Smooth underside darkening where the base rolls under toward the desk,
                        // plus a soft occlusion right behind the keyboard under the lid hinge
                        // (fading out before the speaker grilles so there's no seam).
                        let down = (-normal.y).clamp(0.0, 1.0);
                        let under = 0.58 * down * down;
                        let up = normal.y.clamp(0.0, 1.0);
                        let hinge_ao = 0.18 * (1.0 - (along14 / 20.0).clamp(0.0, 1.0)).powi(2) * up;
                        uv[0] = under.max(hinge_ao);
                        (alu, alu_pbr)
                    }
                }
                Class::Given if port => {
                    let depth = self.lid_half_w - v[0].abs();
                    uv[0] = 0.18 + 0.76 * ramp(depth, 1.2, 7.0);
                    if m.pbr[0] >= 0.7 && m.color[0] > 0.06 {
                        // Plated MagSafe, Thunderbolt, HDMI and SD contacts.
                        // The exposed power pins catch the key. Deeper strips
                        // reflect mostly the black socket surrounding them.
                        let exposure = 1.0 - 0.90 * ramp(depth, 0.6, 4.0);
                        ([0.79 * exposure, 0.56 * exposure, 0.24 * exposure], [0.83, 0.31])
                    } else if m.color[0] > 0.04 && along14 > 35.0 {
                        ([0.055, 0.058, 0.065], [0.18, 0.46])
                    } else {
                        uv[0] = uv[0].max(0.70);
                        ([0.005, 0.005, 0.006], [0.62, 0.52])
                    }
                }
                Class::Given if !m.lid && h14 < -10.0 && (m.pbr[1] - 0.7).abs() < 0.001 => {
                    // Fasteners: darken the recessed drive, leave the head metallic.
                    uv[0] = 0.16 + 0.78 * ramp(h14, -11.10, -10.75);
                    (alu.map(|c| 0.46 * c + 0.035), [0.86, 0.28])
                }
                Class::Given if m.color.iter().cloned().fold(0.0, f32::max) < 0.06 => {
                    if m.lid && pos.z > 0.0 {
                        if m.pbr[1] > 0.7 && m.pbr[1] < 0.95 {
                            // The lid's matte rubber gasket around the display glass: keep it
                            // dark and non-glossy so it never glints along angled lid edges.
                            uv[0] = 0.6;
                            ([0.003, 0.003, 0.004], [0.0, 0.80])
                        } else {
                            // The lid's black glass bezel & camera pill: the shader's deep black.
                            material = MAT_GLASS;
                            ([1.0, 0.0, 0.0], [0.0, 0.0])
                        }
                    } else if m.pbr[1] >= 0.75 {
                        // Openings (ports, vents, the hinge's gap): in their own shadow.
                        uv[0] = 0.9;
                        (m.color, m.pbr)
                    } else if (0.5..0.65).contains(&m.pbr[1]) {
                        // The keyboard well (`ro ~ 0.60`) sits slightly deeper than the satin keycaps (`ro ~ 0.55`).
                        let well = m.pbr[1] >= 0.59;
                        let sensor = (m.pbr[1] - 0.58).abs() < 0.001;
                        if sensor {
                            uv[0] = 0.52;
                            ([0.009, 0.009, 0.011], [0.44, 0.20])
                        } else {
                            let light = KEYS_SHADE * ramp(h14, -0.50, 0.07);
                            // The keyboard's light: brightest at the keys' feet, a little of it on
                            // the plate between them. (The hinge's black parts share the finish.)
                            let leak = if (0.545..0.575).contains(&m.pbr[1]) && h14 > -1.5 {
                                key_leak(1.0 - ramp(h14, -1.1, -0.1))
                            } else if well && h14 < -0.5 {
                                key_leak(KEY_LEAK_FLOOR)
                            } else {
                                0.0
                            };
                            uv[0] = if well { 0.90 } else { 1.0 - light.max(0.04) };
                            uv[1] = if well { 0.0 } else { 1.20 };
                            ([0.007, 0.007, 0.008], [leak, if well { 0.58 } else { 0.46 }])
                        }
                    } else {
                        uv[0] = 0.5;
                        (m.color, m.pbr)
                    }
                }
                // Printed white key legends: matte ink so small glyphs don't sparkle at grazing angles.
                Class::Given if is_legend => {
                    // (All but caps lock's own light, which is off.)
                    let caps = v[0] < -131.5 && (76.5..79.5).contains(&along14);
                    if !caps { material = KEY_LEGEND; }
                    ([0.78, 0.78, 0.80], [0.0, 0.68])
                }
                Class::Given => (m.color, m.pbr),
            };
            let mut out = Vertex { pos: pos.into(), normal: normal.into(), uv, material, color, pbr };
            if m.lid {
                out.material += LID;
            }
            vertices.push(out);
        }
        let mut indices = if hide_notch {
            // Omit camera housing & blue lens triangles sitting inside the top screen pill so the
            // uninterrupted screen covers the pill region cleanly.
            let mut filtered = Vec::with_capacity(self.indices.len());
            for tri in self.indices.chunks_exact(3) {
                let in_pill = tri.iter().any(|&i| {
                    let v = self.vertices[i as usize];
                    let m = self.materials[self.vertex_materials[i as usize] as usize];
                    m.lid && m.class == Class::Given && v[0].abs() < 16.0 && v[1] > self.screen_half.y - 12.0 && v[1] < self.screen_half.y - 0.5 && v[2] > 0.5
                });
                if !in_pill {
                    filtered.extend_from_slice(tri);
                }
            }
            filtered
        } else {
            self.indices.clone()
        };
        // Opaque black backing inside the lid behind the display & camera pill (behind the lens at
        // ~1.39 mm, in front of the back aluminium at -1.67 mm) so steep oblique angles never leak
        // backdrop pixels through the sub-pixel boundary between the screen and bezel cutout.
        let bx = (screen_half.x + 0.8) * k.x;
        let by = (screen_half.y + 0.8) * k.y;
        let bz = 0.2 * k.y;
        let b0 = vertices.len() as u32;
        for (px, py) in [(-bx, -by), (bx, -by), (bx, by), (-bx, by)] {
            vertices.push(Vertex {
                pos: [px, py, bz],
                normal: [0.0, 0.0, 1.0],
                uv: [0.0, 0.0],
                material: MAT_GLASS + LID,
                color: [1.0, 0.0, 0.0],
                pbr: [0.0, 0.0],
            });
        }
        indices.extend_from_slice(&[b0, b0 + 1, b0 + 2, b0, b0 + 2, b0 + 3]);
        Mesh { vertices, indices }
    }

    pub fn screen(&self, d: &PhoneDims) -> Mesh {
        let sixteen = d.model == DeviceSize::Laptop16Oled;
        let (h, ..) = self.sized_metrics(d.model);
        let k = self.scale_of(d);
        let vertices = self
            .screen_points
            .iter()
            .map(|p| {
                let (px, py) = if sixteen { Self::lid_16(p.x, p.y) } else { (p.x, p.y) };
                let uv = [(px / h.x) * 0.5 + 0.5, 0.5 - (py / h.y) * 0.5];
                let mut v = Vertex::new([px * k.x, py * k.y, d.screen_z], [0.0, 0.0, 1.0], uv, MAT_GLASS);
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
    fn the_larger_deck_widens_the_pad_but_preserves_the_feet_and_connectors() {
        let Some(bytes) = bundled() else { return };
        let m = LaptopModel::from_raw(crate::measured::parse(&bytes).unwrap()).unwrap();
        let spans = |size| {
            let d = m.dims(1.54, size);
            let k = m.scale_of(&d);
            let base = d.base.unwrap();
            let body = m.body(&d, DeviceColor::Silver, true);
            let mut pad = 0.0f32;
            let mut pad_along = Vec2::new(f32::INFINITY, 0.0);
            let mut foot_min = Vec2::splat(f32::INFINITY);
            let mut foot_max = -foot_min;
            let mut contacts = Vec::new();
            for v in body.vertices.iter().filter(|v| v.material < LID) {
                let pos = Vec3::from(v.pos) - base.point(0.0, 0.0, 0.0);
                let x = pos.x / k.x;
                let along = pos.dot(base.dir()) / k.y;
                let height = pos.dot(base.up()) / k.y;
                if v.pbr == [0.34, 0.24] {
                    pad = pad.max(x);
                    pad_along = Vec2::new(pad_along.x.min(along), pad_along.y.max(along));
                }
                if height < -11.5 && x > 0.0 && along > 150.0 {
                    let p = Vec2::new(x, along);
                    foot_min = foot_min.min(p);
                    foot_max = foot_max.max(p);
                }
                if v.pbr == [0.83, 0.31] {
                    contacts.push(d.half_w / k.x - x.abs());
                }
            }
            // (where the hand takes the pad to be)
            let on = crate::laptop::trackpad(&d);
            let (half_w, ends) = (on.half.x / k.y, Vec2::new(on.along - on.half.y, on.along + on.half.y) / k.y);
            assert!((half_w - pad).abs() < 2.0 && ends.distance(pad_along) < 3.0, "{half_w} {ends} is not the pad's {pad} {pad_along}");
            (pad, foot_max - foot_min, contacts)
        };
        let (small, feet, pins) = spans(DeviceSize::LaptopOled);
        let (large, feet16, pins16) = spans(DeviceSize::Laptop16Oled);
        assert!((large - small - 14.5).abs() < 0.01);
        assert!(feet.min_element() > 10.0 && feet.distance(feet16) < 0.01);
        assert!(!pins.is_empty() && pins.len() == pins16.len());
        assert!(pins.iter().zip(pins16).all(|(a, b)| (a - b).abs() < 0.01));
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
        // Speaker grilles must keep their negative perforation UVs (`uv.x < -1.5`) so the shader
        // drills the hole pattern into the deck rather than overwriting them with deck shading.
        let grille_verts = body.vertices.iter().filter(|v| v.uv[0] < -1.5 && v.material < LID).count();
        assert!(grille_verts > 100, "expected perforated speaker grille vertices, got {grille_verts}");
        // Silver and Space Black produce distinct base finishes.
        let black_body = m.body(&d, DeviceColor::Black, true);
        let lum = |mesh: &Mesh| mesh.vertices.iter().map(|v| v.color[0] + v.color[1] + v.color[2]).sum::<f32>();
        assert!(lum(&body) > lum(&black_body) * 2.0, "silver should be substantially lighter than space black");
        // Trackpad glass top has its own smoother satin material distinct from the aluminium deck.
        let pad_verts = body.vertices.iter().filter(|v| v.material < LID && v.pbr[0] > 0.25 && v.pbr[0] < 0.45 && v.pbr[1] < 0.28).count();
        assert!(pad_verts >= 20, "expected etched glass trackpad vertices, got {pad_verts}");
        // Shut, the screen lies face down just over the deck, from the hinge to the front.
        for (size, aspect) in [(DeviceSize::LaptopOled, 3024.0 / 1964.0), (DeviceSize::Laptop16Oled, 3456.0 / 2234.0)] {
            let ds = m.dims(aspect, size);
            let bs = ds.base.expect("a base");
            let mb = m.body(&ds, DeviceColor::Silver, true);
            let (lid, _) = bs.lid_uniform(ds.half_h, ds.half_depth, 0.0);
            let (c, s, p) = (lid[0], lid[1], Vec2::new(lid[2], lid[3]));
            let shut = |v: Vec3| {
                let q = Vec2::new(v.y, v.z) - p;
                Vec3::new(v.x, q.x * c - q.y * s + p.x, q.x * s + q.y * c + p.y)
            };
            let top = bs.point(0.0, 0.0, 0.0);
            let mm = m.scale_of(&ds).y;
            for v in m.screen(&ds).vertices {
                let h = (shut(Vec3::from(v.pos)) - top).dot(bs.up());
                assert!(h > 0.0 && h < 3.0 * mm, "{size:?}: {} mm over the deck", h / mm);
            }
            let feet = bs.point(0.0, 0.0, 1.0);
            let lowest = mb.vertices.iter().map(|v| (Vec3::from(v.pos) - feet).dot(bs.up())).fold(f32::INFINITY, f32::min);
            assert!(lowest > -1.0 * mm, "{size:?}: {}", lowest / mm);
        }
        // 16-inch OLED widens the side speaker grilles with more columns while keeping key pitch true.
        let d16 = m.dims(3456.0 / 2234.0, DeviceSize::Laptop16Oled);
        let b16 = m.body(&d16, DeviceColor::Silver, true);
        let max_cols = |mesh: &Mesh| mesh.vertices.iter().filter(|v| v.uv[0] < -1.5).map(|v| -2.0 - v.uv[0]).fold(0.0f32, f32::max);
        assert!(max_cols(&b16) > max_cols(&body) * 2.0, "16-inch grille columns ({}) should exceed 14-inch ({})", max_cols(&b16), max_cols(&body));
    }
}

