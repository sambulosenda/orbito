//! Devices built from measured models (their makers' own 3D models, converted by
//! `scripts/device-model`) in place of the drawn ones: a laptop (`laptop_model`) or a phone
//! (`phone_model`; Samsung's Galaxy, `galaxy_model`).
//!
//! The file (`BCLM` version 3, little-endian): the kind (0 a laptop, 1 a phone); a header of
//! measurements; a table of materials (class, colour, metallic, roughness, unused, lid); the
//! body's vertices (position, normal, uv, in millimetres), each vertex's material, and triangles;
//! the screen's outline as points across and up it, and triangles; then the colours the model
//! comes in, each a name, a metallic and roughness per material and an sRGB colour per vertex.
//!
//! Registered per size (`register`); while one is, that size is drawn from it.

use std::sync::{Arc, RwLock};

use glam::Vec2;

use crate::laptop_model::LaptopModel;
use crate::mesh::DeviceSize;
use crate::phone_model::PhoneModel;

pub(crate) struct Colour {
    pub name: String,
    pub pbr: Vec<[f32; 2]>,
    pub rgb: Vec<[u8; 3]>,
}

/// A file as read, before its kind makes sense of it.
pub(crate) struct Raw {
    pub kind: u32,
    pub header: Vec<f32>,
    pub materials: Vec<[f32; 8]>,
    /// Position, normal, uv.
    pub vertices: Vec<[f32; 8]>,
    pub vertex_materials: Vec<u32>,
    pub indices: Vec<u32>,
    pub screen_points: Vec<Vec2>,
    pub screen_indices: Vec<u32>,
    pub colours: Vec<Colour>,
}

enum Model {
    Laptop(Arc<LaptopModel>),
    Phone(Arc<PhoneModel>),
}

static MODELS: RwLock<Vec<(DeviceSize, Model)>> = RwLock::new(Vec::new());

/// Draws `size` from the model in `bytes` (a `BCLM` file).
pub fn register(size: DeviceSize, bytes: &[u8]) -> Result<(), String> {
    let raw = parse(bytes)?;
    let model = match raw.kind {
        0 if size.laptop() => Model::Laptop(Arc::new(LaptopModel::from_raw(raw)?)),
        1 if size.iphone() || size == DeviceSize::Galaxy => Model::Phone(Arc::new(PhoneModel::from_raw(raw)?)),
        _ => return Err(format!("device model: not a model of a {size:?}")),
    };
    let mut all = MODELS.write().map_err(|_| "device model: poisoned")?;
    all.retain(|(s, _)| *s != size);
    all.push((size, model));
    Ok(())
}

/// The model `size`'s laptop is drawn from, if one is registered.
pub fn laptop(size: DeviceSize) -> Option<Arc<LaptopModel>> {
    MODELS.read().ok()?.iter().find_map(|(s, m)| match m {
        Model::Laptop(m) if *s == size => Some(m.clone()),
        _ => None,
    })
}

/// The model `size`'s phone is drawn from, if one is registered.
pub fn phone(size: DeviceSize) -> Option<Arc<PhoneModel>> {
    MODELS.read().ok()?.iter().find_map(|(s, m)| match m {
        Model::Phone(m) if *s == size => Some(m.clone()),
        _ => None,
    })
}

struct Reader<'a>(&'a [u8]);

impl Reader<'_> {
    fn take(&mut self, n: usize) -> Result<&[u8], String> {
        if self.0.len() < n {
            return Err("device model: file ends early".into());
        }
        let (a, b) = self.0.split_at(n);
        self.0 = b;
        Ok(a)
    }
    fn u32(&mut self) -> Result<u32, String> {
        Ok(u32::from_le_bytes(self.take(4)?.try_into().unwrap()))
    }
    /// A count of things `each` bytes long, refused if the file can't hold them.
    fn count(&mut self, each: usize) -> Result<usize, String> {
        let n = self.u32()? as usize;
        if n.saturating_mul(each) > self.0.len() {
            return Err("device model: file ends early".into());
        }
        Ok(n)
    }
    fn f32s(&mut self, n: usize) -> Result<Vec<f32>, String> {
        Ok(self.take(n * 4)?.chunks_exact(4).map(|c| f32::from_le_bytes(c.try_into().unwrap())).collect())
    }
    fn u32s(&mut self, n: usize) -> Result<Vec<u32>, String> {
        Ok(self.take(n * 4)?.chunks_exact(4).map(|c| u32::from_le_bytes(c.try_into().unwrap())).collect())
    }
}

pub(crate) fn parse(bytes: &[u8]) -> Result<Raw, String> {
    let mut r = Reader(bytes);
    if r.take(4)? != b"BCLM" {
        return Err("device model: not a BCLM file".into());
    }
    if r.u32()? != 3 {
        return Err("device model: unknown version".into());
    }
    let kind = r.u32()?;
    let n = r.count(4)?;
    let header = r.f32s(n)?;
    let nm = r.count(32)?;
    let materials: Vec<[f32; 8]> = r.f32s(nm * 8)?.chunks_exact(8).map(|c| c.try_into().unwrap()).collect();
    let nv = r.count(36)?;
    let ni = r.count(4)?;
    let vertices: Vec<[f32; 8]> = r.f32s(nv * 8)?.chunks_exact(8).map(|c| c.try_into().unwrap()).collect();
    let vertex_materials = r.u32s(nv)?;
    let indices = r.u32s(ni)?;
    let sv = r.count(8)?;
    let si = r.count(4)?;
    let screen_points: Vec<Vec2> = r.f32s(sv * 2)?.chunks_exact(2).map(|c| Vec2::new(c[0], c[1])).collect();
    let screen_indices = r.u32s(si)?;
    let nc = r.count(16)?;
    let mut colours = Vec::with_capacity(nc);
    for _ in 0..nc {
        let name = String::from_utf8_lossy(r.take(16)?).trim_end_matches('\0').to_string();
        let pbr = r.f32s(nm * 2)?.chunks_exact(2).map(|c| [c[0], c[1]]).collect();
        let rgb = r.take(nv * 3)?.chunks_exact(3).map(|c| [c[0], c[1], c[2]]).collect();
        colours.push(Colour { name, pbr, rgb });
    }
    if indices.len() % 3 != 0
        || screen_indices.len() % 3 != 0
        || indices.iter().any(|&i| i as usize >= nv)
        || screen_indices.iter().any(|&i| i as usize >= sv)
        || vertex_materials.iter().any(|&m| m as usize >= nm)
    {
        return Err("device model: index out of range".into());
    }
    Ok(Raw { kind, header, materials, vertices, vertex_materials, indices, screen_points, screen_indices, colours })
}
