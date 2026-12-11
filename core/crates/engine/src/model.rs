//! A device model loaded from a glTF binary (.glb) in place of the procedural phone.
//!
//! The screen is the parts whose mesh or material name contains "screen", with UVs covering
//! 0..1 (0,0 at the top-left of the video), facing +Z with +Y up (glTF's convention, which is
//! what Blender exports). Parts named "logo" keep their shape (they often fill a hole in the back
//! panel) but take the back panel's material, so no brand mark shows on our devices. Everything else becomes the body, lit from each material's base colour,
//! metalness and roughness (textures are ignored for now).

use glam::{Mat3, Mat4, Vec2, Vec3};

use crate::mesh::{Mesh, PhoneDims, Vertex, MAT_GLASS, MAT_PBR};

pub struct DeviceModel {
    pub body: Mesh,
    pub screen: Mesh,
    pub dims: PhoneDims,
    /// Width / height of the model's screen. A video of another shape is stretched to fit.
    pub screen_aspect: f32,
    /// A picture of the device drawn over a thin card (`from_bezel`), or None for a 3D model.
    pub picture: Option<Picture>,
}

/// A picture of a device with its screen cut out (a product bezel), and where it sits.
pub struct Picture {
    pub width: u32,
    pub height: u32,
    /// Premultiplied RGBA8, sRGB, rows from the top.
    pub rgba: Vec<u8>,
    /// The picture's rectangle in the model's space: left, bottom, right, top.
    pub rect: [f32; 4],
    /// Its depth: just in front of the screen.
    pub z: f32,
    /// The device's outline, for a shadow of its own shape.
    pub outline: Outline,
}

/// How far each point round a device picture is from the device's outline: a grid of signed
/// distances in the model's units (negative inside), rows from the top, over `rect` (left,
/// bottom, right, top), which is the picture's rectangle with `OUTLINE_MARGIN` round it. A shadow
/// is drawn from it, so a desktop's is of its screen and its stand, not of a box round both.
pub struct Outline {
    pub width: u32,
    pub height: u32,
    pub sd: Vec<f32>,
    pub rect: [f32; 4],
}

/// How far round a picture its outline's distances are kept: as far as the widest shadow reaches.
pub const OUTLINE_MARGIN: f32 = 1.5;
/// Cells of an `Outline` per unit (a device is 2 units tall).
const OUTLINE_PER_UNIT: f32 = 96.0;

impl Outline {
    /// Of a picture `width` × `height` (RGBA8) sitting at `rect`, solid where it's opaque and in
    /// its screen `hole` (the card behind it).
    fn of(width: u32, height: u32, rgba: &[u8], hole: [f32; 4], rect: [f32; 4]) -> Outline {
        let cell = 1.0 / OUTLINE_PER_UNIT;
        let gw = ((rect[2] - rect[0] + OUTLINE_MARGIN * 2.0) * OUTLINE_PER_UNIT).ceil() as usize;
        let gh = ((rect[3] - rect[1] + OUTLINE_MARGIN * 2.0) * OUTLINE_PER_UNIT).ceil() as usize;
        let (left, top) = (rect[0] - OUTLINE_MARGIN, rect[3] + OUTLINE_MARGIN);
        // Picture pixels per unit.
        let k = height as f32 / (rect[3] - rect[1]);
        let [hx, hy, hw, hh] = hole;
        // A cell is solid when most of it is: 4 × 4 samples of the picture across it.
        let solid: Vec<bool> = (0..gw * gh)
            .map(|i| {
                let (gx, gy) = (i % gw, i / gw);
                let mut sum = 0.0;
                for s in 0..16 {
                    let (fx, fy) = (((s % 4) as f32 + 0.5) / 4.0, ((s / 4) as f32 + 0.5) / 4.0);
                    let px = (left + (gx as f32 + fx) * cell - rect[0]) * k;
                    let py = (rect[3] - (top - (gy as f32 + fy) * cell)) * k;
                    if px < 0.0 || py < 0.0 || px >= width as f32 || py >= height as f32 {
                        continue;
                    }
                    sum += if px >= hx && px < hx + hw && py >= hy && py < hy + hh {
                        1.0
                    } else {
                        rgba[((py as u32 * width + px as u32) * 4 + 3) as usize] as f32 / 255.0
                    };
                }
                sum >= 8.0
            })
            .collect();
        // To the nearest solid cell from outside, to the nearest clear one from inside; the edge
        // is half a cell from either.
        let outside = distances(&solid, gw, gh, true);
        let inside = distances(&solid, gw, gh, false);
        let sd = (0..gw * gh).map(|i| if solid[i] { -(inside[i] - 0.5) * cell } else { (outside[i] - 0.5) * cell }).collect();
        Outline { width: gw as u32, height: gh as u32, sd, rect: [left, top - gh as f32 * cell, left + gw as f32 * cell, top] }
    }
}

/// Each cell's distance, in cells, to the nearest cell that is `target` (an exact Euclidean
/// distance transform: Felzenszwalb and Huttenlocher's, down the columns and then along the rows).
fn distances(mask: &[bool], w: usize, h: usize, target: bool) -> Vec<f32> {
    const FAR: f64 = 1e12;
    // One line of it: under the lowest of the parabolas rooted at each cell.
    fn line(f: &[f64], out: &mut [f64], v: &mut [usize], z: &mut [f64]) {
        let n = f.len();
        let meet = |p: usize, q: usize| ((f[q] + (q * q) as f64) - (f[p] + (p * p) as f64)) / (2.0 * (q as f64 - p as f64));
        let mut k = 0;
        v[0] = 0;
        z[0] = -f64::INFINITY;
        z[1] = f64::INFINITY;
        for q in 1..n {
            let mut s = meet(v[k], q);
            while s <= z[k] {
                k -= 1;
                s = meet(v[k], q);
            }
            k += 1;
            v[k] = q;
            z[k] = s;
            z[k + 1] = f64::INFINITY;
        }
        k = 0;
        for (q, o) in out.iter_mut().enumerate() {
            while z[k + 1] < q as f64 {
                k += 1;
            }
            let d = q as f64 - v[k] as f64;
            *o = d * d + f[v[k]];
        }
    }
    let n = w.max(h);
    let (mut f, mut out, mut v, mut z) = (vec![0.0; n], vec![0.0; n], vec![0usize; n], vec![0.0; n + 1]);
    let mut grid: Vec<f64> = mask.iter().map(|&m| if m == target { 0.0 } else { FAR }).collect();
    for x in 0..w {
        for y in 0..h {
            f[y] = grid[y * w + x];
        }
        line(&f[..h], &mut out[..h], &mut v, &mut z);
        for y in 0..h {
            grid[y * w + x] = out[y];
        }
    }
    for y in 0..h {
        f[..w].copy_from_slice(&grid[y * w..(y + 1) * w]);
        line(&f[..w], &mut out[..w], &mut v, &mut z);
        grid[y * w..(y + 1) * w].copy_from_slice(&out[..w]);
    }
    grid.into_iter().map(|d| d.sqrt() as f32).collect()
}

impl std::fmt::Debug for DeviceModel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("DeviceModel")
            .field("body_triangles", &(self.body.indices.len() / 3))
            .field("screen_triangles", &(self.screen.indices.len() / 3))
            .field("screen_aspect", &self.screen_aspect)
            .field("picture", &self.picture.as_ref().map(|p| (p.width, p.height, p.rect)))
            .field("dims", &self.dims)
            .finish()
    }
}

impl DeviceModel {
    pub fn load(path: &std::path::Path) -> Result<Self, String> {
        let bytes = std::fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
        Self::from_glb(&bytes)
    }

    /// Reads a .glb, puts it in the engine's frame: the screen centred on the origin and facing
    /// +Z, the body 2 units tall.
    pub fn from_glb(bytes: &[u8]) -> Result<Self, String> {
        let gltf = gltf::Gltf::from_slice(bytes).map_err(|e| format!("not a readable glTF: {e}"))?;
        let blob = gltf.blob.as_deref();
        let scene = gltf
            .document
            .default_scene()
            .or_else(|| gltf.document.scenes().next())
            .ok_or("the file has no scene")?;

        let mut body = Mesh { vertices: Vec::new(), indices: Vec::new() };
        // Body vertex ranges that belong to logo parts (recoloured once the back is known).
        let mut logo_ranges: Vec<(usize, usize)> = Vec::new();
        let mut screen = Mesh { vertices: Vec::new(), indices: Vec::new() };
        let mut stack: Vec<(gltf::Node, Mat4)> = scene.nodes().map(|n| (n, Mat4::IDENTITY)).collect();
        while let Some((node, parent)) = stack.pop() {
            let world = parent * Mat4::from_cols_array_2d(&node.transform().matrix());
            for child in node.children() {
                stack.push((child, world));
            }
            let Some(mesh) = node.mesh() else { continue };
            let named = |n: Option<&str>, word: &str| n.is_some_and(|n| n.to_ascii_lowercase().contains(word));
            let is_logo = named(mesh.name(), "logo") || named(node.name(), "logo");
            let normal_m = Mat3::from_mat4(world).inverse().transpose();
            for prim in mesh.primitives() {
                if prim.mode() != gltf::mesh::Mode::Triangles {
                    continue;
                }
                let reader = prim.reader(|b| match b.source() {
                    gltf::buffer::Source::Bin => blob,
                    gltf::buffer::Source::Uri(_) => None,
                });
                let Some(positions) = reader.read_positions() else { continue };
                let positions: Vec<[f32; 3]> = positions.collect();
                let normals: Vec<[f32; 3]> = match reader.read_normals() {
                    Some(n) => n.collect(),
                    None => return Err(format!("mesh {:?} has no normals", mesh.name())),
                };
                let uvs: Vec<[f32; 2]> = reader
                    .read_tex_coords(0)
                    .map(|t| t.into_f32().collect())
                    .unwrap_or_else(|| vec![[0.0, 0.0]; positions.len()]);
                let indices: Vec<u32> = reader
                    .read_indices()
                    .map(|i| i.into_u32().collect())
                    .unwrap_or_else(|| (0..positions.len() as u32).collect());
                // A file whose attributes disagree would index past them below (or on the GPU).
                if normals.len() != positions.len() || uvs.len() < positions.len() {
                    return Err(format!("mesh {:?} has {} positions but {} normals and {} texture coordinates", mesh.name(), positions.len(), normals.len(), uvs.len()));
                }
                if indices.iter().any(|&i| i as usize >= positions.len()) {
                    return Err(format!("mesh {:?} has an index past its {} vertices", mesh.name(), positions.len()));
                }

                let mat = prim.material();
                let is_screen = named(mat.name(), "screen") || named(mesh.name(), "screen");
                let pbr = mat.pbr_metallic_roughness();
                let [r, g, b, _] = pbr.base_color_factor();
                let target = if is_screen { &mut screen } else { &mut body };
                let base = target.vertices.len() as u32;
                if is_logo && !is_screen {
                    logo_ranges.push((base as usize, base as usize + positions.len()));
                }
                for i in 0..positions.len() {
                    let p = world.transform_point3(Vec3::from(positions[i]));
                    let n = (normal_m * Vec3::from(normals[i])).normalize_or_zero();
                    target.vertices.push(Vertex {
                        pos: p.into(),
                        normal: n.into(),
                        // The body's UV carries occlusion (none for a loaded model); only the
                        // screen uses it as a texture coordinate.
                        uv: if is_screen { uvs[i] } else { [0.0, 0.0] },
                        material: if is_screen { MAT_GLASS } else { MAT_PBR },
                        color: [r, g, b],
                        pbr: [pbr.metallic_factor(), pbr.roughness_factor()],
                    });
                }
                target.indices.extend(indices.iter().map(|i| base + i));
            }
        }
        if !logo_ranges.is_empty() {
            blend_logos_into_back(&mut body, &logo_ranges);
        }
        if screen.vertices.is_empty() {
            return Err("no screen: name the screen's mesh or material \"Screen\"".into());
        }
        if body.vertices.is_empty() {
            return Err("the file has a screen but no body".into());
        }

        let (s_min, s_max) = bounds(&screen);
        let (b_min, b_max) = bounds(&body);
        let s_size = s_max - s_min;
        if s_size.x <= 0.0 || s_size.y <= 0.0 {
            return Err("the screen is not facing the front (+Z)".into());
        }
        // Centre on the screen, scale the body to 2 units tall.
        let centre = Vec3::new((s_min.x + s_max.x) * 0.5, (s_min.y + s_max.y) * 0.5, (b_min.z + b_max.z) * 0.5);
        let scale = 2.0 / (b_max.y - b_min.y);
        for m in [&mut body, &mut screen] {
            for v in &mut m.vertices {
                v.pos = ((Vec3::from(v.pos) - centre) * scale).into();
            }
        }
        // Models often put the screen exactly on the front glass: lift it a hair so it always
        // draws over the glass instead of fighting it.
        for v in &mut screen.vertices {
            v.pos[2] += 0.002;
        }
        let (b_min, b_max) = bounds(&body);
        let (s_min, s_max) = bounds(&screen);
        let half_w = b_max.x.max(-b_min.x);
        let half_h = b_max.y.max(-b_min.y);
        let screen_half = Vec2::new((s_max.x - s_min.x) * 0.5, (s_max.y - s_min.y) * 0.5);
        let dims = PhoneDims {
            half_w,
            half_h,
            // Only the contact shadow uses these; a phone's corners are about a fifth of its width.
            corner_r: half_w * 0.4,
            half_depth: b_max.z.max(-b_min.z),
            edge_r: 0.0,
            screen_inset: half_h - screen_half.y,
            screen: screen_half,
            screen_z: s_max.z,
            flat: false,
            hardware_scale: 1.0,
            model: crate::mesh::DeviceSize::Pro,
            base: None,
            centre_y: 0.0,
        };
        Ok(DeviceModel { body, screen, dims, screen_aspect: screen_half.x / screen_half.y, picture: None })
    }

    /// A device from a picture of it (`width` × `height` premultiplied RGBA8) whose screen is the
    /// clear hole `hole` (x, y, width, height in pixels from the top left) with corners of radius
    /// `corner` pixels. The recording is drawn on a paper-thin card the size of the hole, the
    /// picture just in front of it. Like a loaded model: centred on the screen and 2 units tall;
    /// where the screen isn't in the picture's middle (a desktop's chin and stand), `centre_y`
    /// says how far the picture's middle is from it.
    pub fn from_bezel(width: u32, height: u32, rgba: Vec<u8>, hole: [f32; 4], corner: f32) -> Result<Self, String> {
        let (w, h) = (width as f32, height as f32);
        if width == 0 || height == 0 || rgba.len() != (width * height * 4) as usize {
            return Err(format!("bezel picture: {width}×{height} with {} bytes", rgba.len()));
        }
        let [hx, hy, hw, hh] = hole;
        if hw < 2.0 || hh < 2.0 || hx < 0.0 || hy < 0.0 || hx + hw > w || hy + hh > h {
            return Err(format!("bezel hole {hole:?} doesn't fit a {width}×{height} picture"));
        }
        // Pixels to units, the hole's centre the origin, y up.
        let (cx, cy) = (hx + hw * 0.5, hy + hh * 0.5);
        let k = 2.0 / h;
        let rect = [-cx * k, (cy - h) * k, (w - cx) * k, cy * k];
        let screen_half = Vec2::new(hw * 0.5 * k, hh * 0.5 * k);
        let aspect = hw / hh;

        // The card: a bare screen 1 unit tall, scaled down to the hole. A hair under the hole's
        // own corner, so no corner of the recording peeks past the picture's.
        let card = PhoneDims::bare(aspect, (corner * 0.95 / hw.min(hh)).clamp(0.0, 0.5));
        let s = screen_half.y / card.half_h;
        let scale = |mut m: Mesh| {
            for v in &mut m.vertices {
                v.pos = (Vec3::from(v.pos) * s).into();
            }
            m
        };
        let body = scale(crate::mesh::phone_body(&card, crate::mesh::DeviceColor::Black, false));
        let screen = scale(crate::mesh::phone_screen(&card));
        let screen_z = card.screen_z * s;
        // Across, the outline is kept centred on the screen (pictures are near enough symmetric);
        // up and down it's the picture's own, its middle `centre_y` from the screen's.
        let half_w = rect[2].max(-rect[0]);
        let half_h = (rect[3] - rect[1]) * 0.5;
        let centre_y = (rect[3] + rect[1]) * 0.5;
        let dims = PhoneDims {
            half_w,
            half_h,
            // The corners of its box, for a shadow on the floor and a glow (a shadow on the wall
            // is of its `outline`): a device's are about a tenth of its size.
            corner_r: half_w.min(half_h) * 0.2,
            half_depth: card.half_depth * s,
            edge_r: 0.0,
            screen_inset: half_h - screen_half.y,
            screen: screen_half,
            screen_z,
            flat: true,
            hardware_scale: 1.0,
            model: crate::mesh::DeviceSize::Pro,
            base: None,
            centre_y,
        };
        let outline = Outline::of(width, height, &rgba, hole, rect);
        let picture = Picture { width, height, rgba, rect, z: screen_z + 0.0015, outline };
        Ok(DeviceModel { body, screen, dims, screen_aspect: aspect, picture: Some(picture) })
    }
}

fn bounds(m: &Mesh) -> (Vec3, Vec3) {
    m.vertices.iter().fold((Vec3::splat(f32::MAX), Vec3::splat(f32::MIN)), |(lo, hi), v| {
        let p = Vec3::from(v.pos);
        (lo.min(p), hi.max(p))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A picture's outline is of what's solid in it: a screen on a narrow stand (a desktop) is
    /// clear either side of the stand, though that's inside the picture's box.
    #[test]
    fn a_pictures_outline_follows_its_shape() {
        let (w, h) = (200u32, 200u32);
        let mut rgba = vec![0u8; (w * h * 4) as usize];
        // A screen across the top half, a stand 40 wide under its middle.
        for y in 0..h {
            for x in 0..w {
                if y < 100 || (80..120).contains(&x) {
                    rgba[((y * w + x) * 4 + 3) as usize] = 255;
                }
            }
        }
        let m = DeviceModel::from_bezel(w, h, rgba, [10.0, 10.0, 180.0, 80.0], 0.0).unwrap();
        let pic = m.picture.unwrap();
        let o = &pic.outline;
        // The distance at a point of the picture, in its pixels (a pixel is 0.01 units).
        let at = |px: f32, py: f32| {
            let (x, y) = (pic.rect[0] + px * 0.01, pic.rect[3] - py * 0.01);
            let gx = ((x - o.rect[0]) / (o.rect[2] - o.rect[0]) * o.width as f32) as usize;
            let gy = ((o.rect[3] - y) / (o.rect[3] - o.rect[1]) * o.height as f32) as usize;
            o.sd[gy * o.width as usize + gx]
        };
        let near = |a: f32, b: f32| (a - b).abs() < 0.02;
        assert!(near(at(100.0, 50.0), -0.5), "the screen's middle is 50 from its top: {}", at(100.0, 50.0));
        assert!(near(at(100.0, 150.0), -0.2), "the stand's middle is 20 from its sides: {}", at(100.0, 150.0));
        assert!(near(at(30.0, 150.0), 0.5), "beside the stand, 50 from it and from the screen: {}", at(30.0, 150.0));
        assert!(near(at(100.0, -40.0), 0.4), "above the picture: {}", at(100.0, -40.0));
        assert!(at(-140.0, 100.0) > 1.3, "far to the left: {}", at(-140.0, 100.0));
        assert!((o.rect[0] - (pic.rect[0] - OUTLINE_MARGIN)).abs() < 1e-5 && (o.rect[3] - (pic.rect[3] + OUTLINE_MARGIN)).abs() < 1e-5);
    }

    /// A picture 100 × 200 with its hole high up (as a desktop's, over its chin): the device is
    /// 2 units tall, centred on the hole, its outline's middle below it.
    #[test]
    fn bezel_centres_on_the_hole() {
        let (w, h) = (100u32, 200u32);
        let m = DeviceModel::from_bezel(w, h, vec![255; (w * h * 4) as usize], [10.0, 10.0, 80.0, 100.0], 8.0).unwrap();
        assert!((m.screen_aspect - 0.8).abs() < 1e-6);
        let d = m.dims;
        assert!((d.half_h - 1.0).abs() < 1e-6, "{d:?}");
        // The hole's middle is 60 px from the top, 140 from the bottom: 0.4 units below the top...
        let p = m.picture.as_ref().unwrap();
        assert!((p.rect[3] - 0.6).abs() < 1e-5 && (p.rect[1] + 1.4).abs() < 1e-5, "{:?}", p.rect);
        // ...so the outline's middle is 0.4 below the screen's.
        assert!((d.centre_y + 0.4).abs() < 1e-5, "{}", d.centre_y);
        assert!((d.screen.y - 0.5).abs() < 1e-5 && (d.screen.x - 0.4).abs() < 1e-5, "{:?}", d.screen);
        assert!(p.z > d.screen_z, "picture behind the screen");
        // The screen's card is the hole's size and no bigger.
        let (lo, hi) = bounds(&m.screen);
        assert!(hi.x <= d.screen.x + 1e-4 && hi.y <= d.screen.y + 1e-4 && lo.y >= -d.screen.y - 1e-4);
        assert!(DeviceModel::from_bezel(w, h, vec![0; 10], [0.0; 4], 0.0).is_err());
        assert!(DeviceModel::from_bezel(w, h, vec![255; (w * h * 4) as usize], [50.0, 10.0, 80.0, 100.0], 0.0).is_err());
    }

    /// Loads a real model when DEVICE_MODEL points at one (models aren't in the repo).
    #[test]
    fn loads_model_from_env() {
        let Ok(path) = std::env::var("DEVICE_MODEL") else { return };
        let m = DeviceModel::load(std::path::Path::new(&path)).expect("load");
        println!("{m:?}");
        assert!((m.dims.half_h - 1.0).abs() < 0.05, "body not 2 units tall: {:?}", m.dims);
        assert!(m.screen_aspect > 0.3 && m.screen_aspect < 0.8, "odd phone screen: {}", m.screen_aspect);
        assert!(m.dims.screen_z > 0.0, "screen behind the centre");
    }
}

/// Gives logo vertices the material of the rear-facing surface around them (the back panel the
/// logo sits in), so a logo filling a hole in the back reads as plain back glass.
fn blend_logos_into_back(body: &mut Mesh, logos: &[(usize, usize)]) {
    let in_logo = |i: usize| logos.iter().any(|&(a, b)| i >= a && i < b);
    for &(a, b) in logos {
        if b <= a {
            continue;
        }
        let centre = body.vertices[a..b].iter().map(|v| Vec3::from(v.pos)).sum::<Vec3>() / (b - a) as f32;
        // The nearest (in the back's plane) rear-facing triangle that isn't part of a logo.
        let mut best: Option<(f32, [f32; 3], [f32; 2], [f32; 3])> = None;
        for tri in body.indices.chunks_exact(3) {
            let [i, j, k] = [tri[0] as usize, tri[1] as usize, tri[2] as usize];
            if in_logo(i) {
                continue;
            }
            let (vi, vj, vk) = (&body.vertices[i], &body.vertices[j], &body.vertices[k]);
            // Facing from the stored normals (files differ in winding).
            let normal = Vec3::from(vi.normal) + Vec3::from(vj.normal) + Vec3::from(vk.normal);
            if normal.z >= -0.7 * normal.length() {
                continue;
            }
            let mid = (Vec3::from(vi.pos) + Vec3::from(vj.pos) + Vec3::from(vk.pos)) / 3.0;
            let d = (mid.x - centre.x).hypot(mid.y - centre.y) + (mid.z - centre.z).abs();
            if best.is_none_or(|(bd, _, _, _)| d < bd) {
                best = Some((d, vi.color, vi.pbr, normal.normalize_or_zero().into()));
            }
        }
        if let Some((_, color, pbr, normal)) = best {
            if std::env::var("MODEL_DEBUG").is_ok() {
                eprintln!("[model] logo {a}..{b} takes colour {color:?} pbr {pbr:?}");
            }
            // Colour and finish only: the logo keeps its own normals (copying the panel's made it
            // read darker in testing).
            let _ = normal;
            for v in &mut body.vertices[a..b] {
                v.color = color;
                v.pbr = pbr;
            }
        }
    }
}
