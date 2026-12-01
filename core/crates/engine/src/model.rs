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
}

impl std::fmt::Debug for DeviceModel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("DeviceModel")
            .field("body_triangles", &(self.body.indices.len() / 3))
            .field("screen_triangles", &(self.screen.indices.len() / 3))
            .field("screen_aspect", &self.screen_aspect)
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
        };
        Ok(DeviceModel { body, screen, dims, screen_aspect: screen_half.x / screen_half.y })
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
