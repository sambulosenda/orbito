//! An iPhone built from a measured model (see `measured`) in place of the drawn one in
//! `hardware.rs`. Its file holds the phone upright, screen to +z: x across, y up, millimetres, the
//! screen's middle at the origin and the body's middle depth at z 0. Header: the screen's half
//! width and height and corner, the body's half width and height and half thickness, the body's
//! middle (y). Its colours are the maker's own, sampled into the vertices.

use glam::{Mat4, Vec2, Vec3, Vec4};

use crate::measured::{Colour, Raw};
use crate::mesh::{srgb_to_linear, DeviceColor, DeviceSize, Mesh, PhoneDims, Vertex, MAT_COATED, MAT_CUTOUT, MAT_GLASS, MAT_GLAZED, MAT_PBR};

pub struct PhoneModel {
    screen_half: Vec2,
    screen_corner: f32,
    body_half: Vec2,
    half_depth: f32,
    /// Each material's class: 0 as given, 4 the front's black glass, 5 seen through a camera's
    /// cover glass, 6 the maker's mark and 7 the window under the back's frosted coat, 8 the
    /// finish's metal (9 the most of it: the frame and plateau), 10 black glass mirroring the
    /// studio (the LiDAR window), 12 the lenses' rings, 13 their covers, 14 the
    /// flash seen through its cover, 15 the island, 16 the front camera in it, 17 the iPhone
    /// 17's camera pill.
    classes: Vec<u32>,
    /// The middle of each lens, for the models that come in one colour (the iPhone 17 and Air),
    /// which take their finishes from `hardware`; empty for the Pros, which come in their own.
    lenses: Vec<Vec2>,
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
    fn matrix(&self) -> Mat4 {
        Mat4::from_cols(self.place(Vec3::X).extend(0.0), self.place(Vec3::Y).extend(0.0), self.place(Vec3::Z).extend(0.0), Vec4::W)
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

/// Where the shader's `barrel_offset` has the Pro's first lens: another phone's lenses are each
/// laid there, so they're drawn by the same optics.
const PRO_LENS: Vec2 = Vec2::new(-9.08, 0.09);

/// The middles of the lenses' covers (class 13), one per lens.
fn lens_middles(r: &Raw) -> Vec<Vec2> {
    let mut seen: Vec<(Vec2, Vec2)> = Vec::new();
    for (v, &m) in r.vertices.iter().zip(&r.vertex_materials) {
        if r.materials[m as usize][0] as u32 != 13 {
            continue;
        }
        let p = Vec2::new(v[0], v[1]);
        // (A cover is 13 mm across, and the 17's two are 18 mm apart.)
        match seen.iter_mut().find(|(lo, hi)| p.distance(*lo).min(p.distance(*hi)) < 14.0 && (hi.max(p) - lo.min(p)).max_element() < 14.0) {
            Some((lo, hi)) => (*lo, *hi) = (lo.min(p), hi.max(p)),
            None => seen.push((p, p)),
        }
    }
    seen.into_iter().map(|(lo, hi)| (lo + hi) * 0.5).collect()
}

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
        let lenses = if r.colours.len() == 1 { lens_middles(&r) } else { Vec::new() };
        let h = r.header;
        if h.len() < 7 {
            return Err("phone model: short header".into());
        }
        if r.colours.is_empty() || r.colours.iter().any(|c| c.rgb.len() != r.vertices.len()) {
            return Err("phone model: no colours".into());
        }
        Ok(PhoneModel {
            lenses,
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
            DeviceColor::Black
            | DeviceColor::SpaceBlack
            | DeviceColor::Obsidian
            | DeviceColor::NightSky
            | DeviceColor::JetBlack
            | DeviceColor::SpaceGray
            | DeviceColor::BlackTitanium => "black",
            DeviceColor::Burgundy
            | DeviceColor::Orange
            | DeviceColor::Pink
            | DeviceColor::Purple
            | DeviceColor::Lavender
            | DeviceColor::PinkGold
            | DeviceColor::RoseGold => "burgundy",
            DeviceColor::Glacier | DeviceColor::Blue | DeviceColor::MistBlue | DeviceColor::SkyBlue | DeviceColor::Moonstone => "glacier",
            _ => "silver",
        };
        self.colours.iter().find(|c| c.name == name).unwrap_or(&self.colours[0])
    }

    pub fn body(&self, d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
        self.body_with(d, color, logo, None, false)
    }

    pub fn body_with(&self, d: &PhoneDims, color: DeviceColor, logo: bool, custom_color: Option<[f32; 3]>, hide_notch: bool) -> Mesh {
        if self.classes.iter().any(|&c| c >= crate::galaxy_model::FIRST) {
            return self.galaxy_body(d, color, logo, custom_color, hide_notch);
        }
        let f = self.fit_of(d);
        // Custom finishes start from the neutral Silver vertex map so per-vertex contrast
        // (antenna lines, Camera Control, buttons, ports) scales cleanly into any colour.
        let c = match custom_color {
            Some(_) => self.colour(DeviceColor::Silver),
            None => self.colour(color),
        };
        let class = |mi: u32| self.classes[mi as usize];
        let lin = |rgb: &[u8; 3]| Vec3::new(linear(rgb[0]), linear(rgb[1]), linear(rgb[2]));
        // Studio PBR finishes: frame/plateau metal and frosted Ceramic Shield back glass respond
        // naturally to every studio preset and pitch angle, preserving per-vertex variations
        // (antenna bands, button grooves, glass gradient) in proportion to the finish.
        let own = !self.lenses.is_empty();
        let mut pill = Vec3::ZERO;
        let (metal, glass, mark, metal_pbr, ring_pbr, glass_pbr, ring_lift) = match custom_color {
            _ if own => {
                let (m, g, p) = crate::hardware::phone_finish(d.model, color, custom_color);
                let (m, g) = (Vec3::from(m), Vec3::from(g));
                pill = Vec3::from(p) * 1.45;
                // Dark glass and its lens ring hold their depth under a bright studio, as the
                // Pro's black does.
                let dark = 1.0 - (g.dot(Vec3::new(0.2126, 0.7152, 0.0722)) / 0.25).clamp(0.0, 1.0);
                let gp = [0.10 + 0.45 * dark, 0.44 + 0.02 * dark];
                let lift = 1.04 - 0.55 * dark;
                if d.model == DeviceSize::Air {
                    // Polished titanium round frosted glass, its mark as pale as the glass.
                    (m, g, g + Vec3::splat(0.03), [0.88, 0.20], [0.90, 0.14], gp, lift)
                } else {
                    // Anodised aluminium round glass coloured through, its mark a shade deeper.
                    (m, g, g * 0.72 + Vec3::splat(0.03 + 0.10 * dark), [0.58, 0.35], [0.78, 0.20], gp, lift)
                }
            }
            Some(srgb) => {
                let m = Vec3::from(srgb_to_linear(srgb)).clamp(Vec3::splat(0.02), Vec3::splat(0.80));
                let g = (m * 1.08 + Vec3::splat(0.008)).min(Vec3::splat(0.86));
                let mk = (m * 1.38 + Vec3::splat(0.025)).min(Vec3::splat(0.92));
                let luma = m.dot(Vec3::new(0.2126, 0.7152, 0.0722)).clamp(0.0, 1.0);
                let dark = 1.0 - (luma / 0.25).clamp(0.0, 1.0);
                let mp = [0.58 + 0.06 * dark, 0.35 + 0.03 * dark];
                let rp = [0.78 + 0.02 * dark, 0.20];
                let gp = [0.22 + 0.33 * dark, 0.44 + 0.02 * dark];
                (m, g, mk, mp, rp, gp, 1.04 + 0.11 * dark)
            }
            None => {
                let (m, g, mk) = finish(&c.name);
                let (mp, rp, gp) = match c.name.as_str() {
                    "black" => ([0.64, 0.38], [0.80, 0.20], [0.55, 0.46]),
                    "burgundy" => ([0.58, 0.37], [0.78, 0.22], [0.52, 0.46]),
                    "glacier" => ([0.56, 0.36], [0.78, 0.22], [0.32, 0.44]),
                    _ => ([0.58, 0.35], [0.78, 0.20], [0.22, 0.44]),
                };
                let lift = if matches!(c.name.as_str(), "black" | "burgundy") { 1.15 } else { 1.04 };
                (m, g, mk, mp, rp, gp, lift)
            }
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
        let (metal_k, glass_k, pill_k) = (metal / median(9), glass / median(7), pill / median(17));
        // Keep optical coordinates in the original millimetres before fitting the device.
        // The Pro Max shifts the whole camera group but keeps its spacing. The bounding
        // box of the three discarded cover discs gives us the origin in either file.
        let centre = |kind| {
            let mut lo = Vec2::splat(f32::INFINITY);
            let mut hi = -lo;
            for (v, &mi) in self.vertices.iter().zip(&self.vertex_materials) {
                if class(mi) == kind {
                    let xy = Vec2::new(v[0], v[1]);
                    lo = lo.min(xy);
                    hi = hi.max(xy);
                }
            }
            if lo.is_finite() { (lo + hi) * 0.5 } else { Vec2::ZERO }
        };
        let (cluster, lidar, flash) = (centre(13), centre(10), centre(14));
        let vertices = self
            .vertices
            .iter()
            .zip(&self.vertex_materials)
            .zip(&c.rgb)
            .map(|((v, &mi), rgb)| {
                let pos = f.place(Vec3::new(v[0], v[1], v[2])).into();
                let normal = f.turn(Vec3::new(v[3], v[4], v[5])).into();
                let xy = Vec2::new(v[0], v[1]);
                let mut uv = [0.0f32; 2];
                let depth = self.body_half.y + v[1];
                let bottom = depth < 8.0 && v[2].abs() < 2.0;
                let [metallic, roughness] = c.pbr[mi as usize];
                let (material, color, pbr) = match class(mi) {
                    // The connector and fasteners share the housing's class in the
                    // measured files. Use their source finishes and depth in mm so
                    // the same parts stay distinct on both sizes and custom colours.
                    8 if bottom && roughness < 0.2 => {
                        // The screw heads follow the slight slope of the bottom rail.
                        // Shade down the sides of the five lobes and into the recess.
                        let inset = depth + 0.005 * v[0] - 0.22;
                        uv[0] = (inset * 4.5).clamp(0.0, 0.94);
                        (MAT_PBR, metal * 0.65 + Vec3::splat(0.065), [0.88, 0.23])
                    }
                    8 if bottom && metallic > 0.95 => {
                        // Polished lip and inner shell. Light falls off rapidly inside.
                        let shell = v[0].abs() < 6.0;
                        uv[0] = if shell { ((depth - 0.24) * 0.5).clamp(0.0, 0.93) } else { 0.22 };
                        (MAT_PBR, metal * 0.62 + Vec3::splat(0.12), [0.92, 0.21])
                    }
                    8 if bottom && v[0].abs() < 6.0 => {
                        // Moulded connector tongue, socket floor and insulating gasket.
                        let tongue = depth > 1.0 && v[2].abs() < 0.64;
                        uv[0] = ((depth - 2.25) * 0.28).clamp(0.0, 0.95);
                        let tint = if tongue { metal * 0.17 + Vec3::splat(0.036) } else { Vec3::splat(0.008) };
                        (MAT_PBR, tint, [0.25, 0.48])
                    }
                    0 if bottom && metallic > 0.95 && v[0].abs() < 6.0 => {
                        // Plated contact strips on the two faces of the tongue.
                        uv[0] = (0.22 + (depth - 3.0) * 0.22).clamp(0.18, 0.94);
                        (MAT_PBR, Vec3::new(0.80, 0.59, 0.29), [0.86, 0.29])
                    }
                    0 if bottom && metallic > 0.95 && depth < 1.0 => {
                        // Acoustic mesh behind the drilled holes, in local millimetres.
                        uv = [v[0], v[2]];
                        (MAT_PBR + 0.2, Vec3::splat(0.014), [0.78, 0.58])
                    }
                    // The front's black glass: the shader's deep black (as the drawn phone's).
                    4 => (MAT_GLASS, Vec3::new(1.0, 0.0, 0.0), [0.0; 2]),
                    // Multi-element camera optics & stepped barrels seen through the sapphire cover
                    // pane (class 13 opaque cover discs are omitted from indices below so these
                    // real 3D optical elements are visible). Internal baffles and aperture blades
                    // use high-metalness near-black anodising (f0 ≈ albedo instead of dielectric
                    // 0.04) so they stay deep light-absorbing black rather than grey/slate under
                    // bright overhead studios, while the curved optical elements keep their AR sheen.
                    5 => {
                        let lens = self.lenses.iter().min_by(|a, b| xy.distance(**a).total_cmp(&xy.distance(**b)));
                        uv = lens.map_or(xy - cluster, |l| xy - *l + PRO_LENS).into();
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
                    // (Under the 17's and Air's glass it's a deeper tint of it, not a mirror.)
                    6 if logo && own => (MAT_PBR, mark, [0.30, 0.16]),
                    6 if logo => (MAT_PBR, mark, [0.85, 0.12]),
                    6 => (MAT_COATED, glass, glass_pbr),
                    // Frosted Ceramic Shield back glass window.
                    7 => {
                        uv[1] = 1.15;
                        (MAT_COATED, (lin(rgb) * glass_k).min(Vec3::splat(0.92)), glass_pbr)
                    }
                    // Bead-blasted anodised aluminium unibody, plateau, buttons and antenna bands.
                    17 => {
                        uv[1] = 1.15;
                        (MAT_COATED, (lin(rgb) * pill_k).min(Vec3::splat(0.92)), glass_pbr)
                    }
                    8 => {
                        uv[1] = 0.75;
                        (MAT_PBR, (lin(rgb) * metal_k).min(Vec3::splat(0.95)), metal_pbr)
                    }
                    9 if own => {
                        uv[1] = if d.model == DeviceSize::Air { 0.0 } else { 0.75 };
                        (MAT_PBR, (lin(rgb) * metal_k).min(Vec3::splat(0.95)), metal_pbr)
                    }
                    9 => {
                        uv = (xy - cluster).into();
                        (MAT_PBR + 0.1, (lin(rgb) * metal_k).min(Vec3::splat(0.95)), metal_pbr)
                    }
                    // LiDAR scanner: deep glossy infrared-black optical glass (softly rolled-off
                    // reflection so it never flashes into flat grey under overhead softboxes).
                    10 => {
                        uv = ((xy - lidar) / 3.35).into();
                        (MAT_GLASS + 0.1, Vec3::ZERO, [0.0; 2])
                    }
                    // Machined polished rings round the camera lenses.
                    12 => (MAT_PBR, (metal * ring_lift).min(Vec3::splat(0.95)), ring_pbr),
                    // Lens cover discs (class 13) are omitted from indices so class 5 optics show.
                    13 => (MAT_GLASS, Vec3::new(1.0, 0.0, 0.0), [0.0; 2]),
                    // True Tone flash Fresnel lens behind clear glass: warm pearl-cream tint
                    // lifted for `MAT_GLAZED`'s 0.54 interior transmission so the concentric rings
                    // read crisply.
                    14 => {
                        uv = ((xy - flash) / if own { 3.04 } else { 3.36 }).into();
                        let luma = lin(rgb).dot(Vec3::new(0.2126, 0.7152, 0.0722));
                        let tone = (0.55 + 0.55 * luma).min(1.0);
                        (MAT_GLAZED + 0.2, Vec3::new(1.0, 0.95, 0.86) * tone, [0.06, 0.34])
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
        // When `hide_notch` is enabled, also omit the Dynamic Island & front camera (classes 15 & 16).
        let mut indices = Vec::with_capacity(self.indices.len());
        for tri in self.indices.chunks_exact(3) {
            // The imported inner liner spans the USB-C mouth with two broad
            // inward-facing triangles. Keep the socket's own floor behind it.
            if tri.iter().all(|&i| {
                let v = self.vertices[i as usize];
                class(self.vertex_materials[i as usize]) == 0 && self.body_half.y + v[1] < 1.6
                    && v[4] > 0.99 && v[2].abs() > 2.5
            }) && tri.iter().any(|&i| self.vertices[i as usize][0] < -15.0)
                && tri.iter().any(|&i| self.vertices[i as usize][0] > 15.0)
            {
                continue;
            }
            if tri.iter().any(|&i| {
                let cl = class(self.vertex_materials[i as usize]);
                cl == 13 || (hide_notch && (cl == 15 || cl == 16))
            }) {
                continue;
            }
            indices.extend_from_slice(tri);
        }
        Mesh { vertices, indices }
    }

    /// Samsung's model: its parts in the drawn Galaxy's finishes.
    fn galaxy_body(&self, d: &PhoneDims, color: DeviceColor, logo: bool, custom_color: Option<[f32; 3]>, hide_notch: bool) -> Mesh {
        let f = self.fit_of(d);
        let finish = crate::hardware::galaxy_finish(color, custom_color);
        let given = &self.colours[0].pbr;
        let vertices = self
            .vertices
            .iter()
            .zip(&self.vertex_materials)
            .map(|(v, &mi)| {
                let (material, color, pbr, uv) = crate::galaxy_model::material(self.classes[mi as usize], &finish, [v[6], v[7]], given[mi as usize]);
                Vertex {
                    pos: f.place(Vec3::new(v[0], v[1], v[2])).into(),
                    normal: f.turn(Vec3::new(v[3], v[4], v[5])).into(),
                    uv,
                    material,
                    color: color.into(),
                    pbr,
                }
            })
            .collect();
        let shown = |t: &&[u32]| !crate::galaxy_model::hidden(self.classes[self.vertex_materials[t[0] as usize] as usize], logo, hide_notch);
        let indices = self.indices.chunks_exact(3).filter(shown).flatten().copied().collect();
        let mut mesh = Mesh { vertices, indices };
        crate::hardware::galaxy_details(&mut mesh, f.matrix(), &finish, self.half_depth);
        mesh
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

    fn bundled(name: &str) -> Option<PhoneModel> {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("../../../app/Resources/AppleModels/{name}.bclm"));
        let bytes = std::fs::read(path).ok()?;
        Some(PhoneModel::from_raw(crate::measured::parse(&bytes).expect("parses")).expect("a phone"))
    }

    #[test]
    fn usb_socket_exposes_the_tongue_and_the_gap_above_it() {
        for (name, size) in [("iphone-18-pro", DeviceSize::Pro), ("iphone-18-pro-max", DeviceSize::ProMax)] {
            let Some(m) = bundled(name) else { continue };
            let body = m.body(&m.dims(0.46, size), DeviceColor::Silver, true);
            // Shoot two rays into the socket along +y in the source millimetres.
            // The liner used to stop both rays about 1.2 mm inside the bottom rail.
            let depth = |z| {
                let ray = Vec2::new(-0.38, z);
                let mut nearest = f32::INFINITY;
                for t in body.indices.chunks_exact(3) {
                    let [a, b, c] = [t[0], t[1], t[2]].map(|i| m.vertices[i as usize]);
                    let [p, q, r] = [a, b, c].map(|v| Vec2::new(v[0], v[2]));
                    let area = (q - p).perp_dot(r - p);
                    if area.abs() < 1e-8 { continue; }
                    let u = (ray - p).perp_dot(r - p) / area;
                    let v = (q - p).perp_dot(ray - p) / area;
                    if u >= 0.0 && v >= 0.0 && u + v <= 1.0 {
                        nearest = nearest.min(a[1] + u * (b[1] - a[1]) + v * (c[1] - a[1]));
                    }
                }
                nearest + m.body_half.y
            };
            assert!((1.9..2.3).contains(&depth(0.02)), "{name} connector tongue");
            assert!((6.0..7.0).contains(&depth(1.0)), "{name} socket floor");
        }
    }

    #[test]
    fn optical_coordinates_follow_both_camera_arrays_when_rotated() {
        for (name, size) in [("iphone-18-pro", DeviceSize::Pro), ("iphone-18-pro-max", DeviceSize::ProMax)] {
            let Some(m) = bundled(name) else { continue };
            let render = |aspect| m.body(&m.dims(aspect, size), DeviceColor::Silver, true);
            let portrait = render(0.46);
            let landscape = render(1.0 / 0.46);
            let mut centres = [false; 3];
            let mut sensors = [false; 2];
            for (i, v) in portrait.vertices.iter().enumerate() {
                assert_eq!(v.uv, landscape.vertices[i].uv);
                let uv = Vec2::from(v.uv);
                assert!(uv.is_finite());
                match m.classes[m.vertex_materials[i] as usize] {
                    5 => {
                        // Must agree with barrel_offset in scene.wgsl, in millimetres.
                        for (index, xy) in [[-9.08, 0.09], [8.98, -9.62], [9.08, 9.62]].into_iter().enumerate() {
                            centres[index] |= uv.distance(Vec2::from(xy)) < 0.75;
                        }
                    }
                    kind @ (10 | 14) => {
                        assert!(uv.length() < 1.04);
                        sensors[(kind == 14) as usize] |= uv.length() > 0.95;
                    }
                    _ => {}
                }
            }
            assert_eq!(centres, [true; 3]);
            assert_eq!(sensors, [true; 2]);
        }
    }

    #[test]
    fn apples_phone_stands_as_the_drawn_one_and_takes_the_recording() {
        let Some(m) = bundled("iphone-18-pro") else { return };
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

    #[test]
    fn the_17_and_the_air_take_every_finish() {
        use DeviceColor::*;
        for (name, size, lenses, colours) in [
            ("iphone-17", DeviceSize::Iphone17, 2, vec![Lavender, Sage, MistBlue, White, Black]),
            ("iphone-air", DeviceSize::Air, 1, vec![SkyBlue, LightGold, CloudWhite, SpaceBlack]),
        ] {
            let Some(m) = bundled(name) else { continue };
            assert_eq!(m.lenses.len(), lenses, "{name}");
            let d = m.dims(0.46, size);
            // The middle of the back's glass and of the frame, per finish: the finish's own colour.
            let of = |body: &Mesh, class: u32| {
                let mut v: Vec<f32> = body.vertices.iter().zip(&m.vertex_materials).filter(|(_, &i)| m.classes[i as usize] == class).map(|(v, _)| v.color[0] + v.color[1] * 3.0 + v.color[2] * 7.0).collect();
                v.sort_by(f32::total_cmp);
                v[v.len() / 2]
            };
            let mut seen: Vec<f32> = Vec::new();
            for &c in &colours {
                let body = m.body(&d, c, true);
                assert!(body.vertices.iter().all(|v| v.color.iter().chain(&v.pos).chain(&v.uv).all(|x| x.is_finite())));
                let (metal, glass, _) = crate::hardware::phone_finish(size, c, None);
                let sum = |c: [f32; 3]| c[0] + c[1] * 3.0 + c[2] * 7.0;
                assert!((of(&body, 7) - sum(glass)).abs() < 0.35, "{name} {c:?} glass");
                assert!((of(&body, 9) - sum(metal)).abs() < 0.35, "{name} {c:?} metal");
                assert!(seen.iter().all(|s| (s - of(&body, 7)).abs() > 0.05), "{name} {c:?} looks like another");
                seen.push(of(&body, 7));
                // The lens optics sit round the shader's first lens (`barrel_offset`).
                for (v, &i) in body.vertices.iter().zip(&m.vertex_materials) {
                    if m.classes[i as usize] == 5 {
                        assert!(Vec2::from(v.uv).distance(PRO_LENS) < 9.5, "{name} optics off their lens");
                    }
                }
            }
            // A colour of the user's own reaches the glass.
            let red = m.body_with(&d, colours[0], true, Some([0.8, 0.1, 0.1]), false);
            let glass = red.vertices.iter().zip(&m.vertex_materials).find(|(_, &i)| m.classes[i as usize] == 7).unwrap().0.color;
            assert!(glass[0] > glass[1] * 5.0, "{name} {glass:?}");
        }
    }

    #[test]
    fn samsungs_galaxy_stands_in_for_the_drawn_one() {
        let Some(m) = bundled("galaxy-s26-ultra") else { return };
        let extent = |b: &Mesh| b.indices.iter().map(|&i| Vec3::from(b.vertices[i as usize].pos)).fold((Vec3::MAX, Vec3::MIN), |(lo, hi), p| (lo.min(p), hi.max(p)));
        for aspect in [1440.0 / 3120.0, 3120.0 / 1440.0] {
            let d = m.dims(aspect, DeviceSize::Galaxy);
            let drawn = PhoneDims::for_device(aspect, 0.134, false, DeviceSize::Galaxy);
            assert!((d.half_w - drawn.half_w).abs() < 0.03 && (d.half_h - drawn.half_h).abs() < 0.03, "the drawn one's size: {d:?} {drawn:?}");
            assert!((d.screen.x / d.screen.y - aspect).abs() < 1e-3, "the screen takes the recording's shape");
            let body = m.body(&d, DeviceColor::CobaltViolet, true);
            assert!(body.vertices.iter().all(|v| v.color.iter().chain(&v.pos).chain(&v.uv).chain(&v.normal).all(|x| x.is_finite())));
            let (lo, hi) = extent(&body);
            assert!(hi.z <= d.screen_z + 0.002 && lo.z < -d.half_depth - 0.03, "the cameras stand off the back, nothing off the screen");
            // Five cameras and a flash, each drawn by the shader across the whole of its glass.
            let reach = |kind: f32| body.vertices.iter().filter(|v| v.material == kind).map(|v| Vec2::from(v.uv).length()).fold(0.0, f32::max);
            assert!((reach(crate::hardware::STACK) - 1.0).abs() < 0.01 && (reach(crate::hardware::FLASH) - 1.0).abs() < 0.01);
            // Without its mark and its front camera there's less of it.
            assert!(m.body(&d, DeviceColor::Black, false).indices.len() < body.indices.len());
            assert!(m.body_with(&d, DeviceColor::Black, true, None, true).indices.len() < body.indices.len());
        }
        let d = m.dims(0.46, DeviceSize::Galaxy);
        let sum = |b: Mesh| b.vertices.iter().map(|v| v.color[0] + v.color[1] * 3.0 + v.color[2] * 7.0).sum::<f32>();
        use DeviceColor::*;
        let all: Vec<f32> = [Black, CobaltViolet, White, SkyBlue, SilverShadow, PinkGold].map(|c| sum(m.body(&d, c, true))).into();
        for i in 0..all.len() {
            assert!(all[..i].iter().all(|a| (a - all[i]).abs() > 1.0), "two finishes look the same");
        }
    }
}
