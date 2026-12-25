//! A baked stage: a room built and lit offline, its lighting stored in texture atlases, which the
//! engine draws in place of the procedural desk. The pack comes from `stagebake/` (see `bake.py`):
//! `stage.bin` holds the mesh in stage space, one atlas layer per bake group.

use crate::envmap::{load_hdr_muted, EnvMap};
use crate::mesh::{Mesh, Vertex};
use crate::stage::CompanionStand;
use glam::{Mat3, Vec3};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::SystemTime;

/// Up to this many pixels tall, a picture gets a room's smallest atlases.
pub const SMALL: u32 = 540;

/// A baked room ready to hand to [`crate::Engine::set_baked_stage`].
#[derive(Clone)]
pub struct BakedStage {
    pub mesh: Mesh,
    /// Width and height of every atlas layer, in pixels.
    pub size: u32,
    /// The atlas layers, RGBA8 in sRGB, each `size` x `size`, in the order the mesh numbers them.
    pub layers: Vec<Vec<u8>>,
    /// The room as seen from where the device stands (`env.hdr`), which lights the device in
    /// place of the studio, so it takes the room's colours and shows the room in its metal and glass.
    pub env: Option<Arc<EnvMap>>,
    /// Set for a whole desk with no device baked on it; None for a close-up made round one phone.
    pub desk: Option<Desk>,
}

/// What a whole desk needs to have devices put on it: its mesh is in metres, and devices shade it
/// live. The atlases' alpha is how much of each spot's light is left without the key light.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Desk {
    /// Where the phone stand starts in the mesh's indices, its points in a phone's units round the
    /// phone's own middle.
    pub stand_from: usize,
    /// Where the keyboard and trackpad start (the last things in it; its end: there are none), in
    /// metres from the display they stand in front of.
    pub keys_from: usize,
    /// The way to the key light, and how wide it looks from the desk (radians): a sun's is narrow
    /// and its shadows sharp, a softbox's wide and its shadows soft.
    pub light: Vec3,
    pub light_size: f32,
}

impl Desk {
    /// The desk at `units` to a metre with a phone stand at each of `stands` and the keyboard
    /// before the display at `keys`, and those alone.
    pub(crate) fn laid(&self, mesh: &Mesh, units: f32, stands: &[CompanionStand], keys: Option<CompanionStand>) -> (Mesh, Mesh) {
        let (room, stand, keyboard) = (&mesh.indices[..self.stand_from], &mesh.indices[self.stand_from..self.keys_from], &mesh.indices[self.keys_from..]);
        let mut whole = Mesh { vertices: mesh.vertices.clone(), indices: room.to_vec() };
        for v in &mut whole.vertices {
            v.pos = v.pos.map(|c| c * units);
        }
        let mut alone = Mesh { vertices: Vec::new(), indices: Vec::new() };
        for (s, part) in stands.iter().map(|s| (s, stand)).chain(keys.iter().map(|k| (k, keyboard))) {
            let milli = |v: i32| v as f32 / 1000.0;
            let turn = Mat3::from_rotation_y((s.yaw_tenth_deg as f32 / 10.0).to_radians());
            let at = Vec3::new(milli(s.x_milli), 0.0, milli(s.z_milli));
            let mut moved = std::collections::HashMap::new();
            for &i in part {
                let to = *moved.entry(i).or_insert_with(|| {
                    let mut v = mesh.vertices[i as usize];
                    v.pos = (at + turn * Vec3::from(v.pos) * milli(s.scale_milli)).into();
                    v.normal = (turn * Vec3::from(v.normal)).into();
                    alone.vertices.push(v);
                    alone.vertices.len() as u32 - 1
                });
                alone.indices.push(to);
            }
        }
        let first = whole.vertices.len() as u32;
        whole.vertices.extend_from_slice(&alone.vertices);
        whole.indices.extend(alone.indices.iter().map(|i| i + first));
        (whole, alone)
    }
}

/// How much of the room's colour its light keeps on the devices.
const ROOM_COLOUR: f32 = 0.45;

/// Reads a room's folder for a picture `height` pixels tall: `stage.bin`, its `atlas_N` pictures,
/// a desk's `shade_N`, and `env.hdr`. Each renderer holds its own copy on the GPU (about 450 MB at
/// 4096, 110 MB at 2048), so only a picture taller than 1080p takes the full atlases; a smaller one
/// takes them at half size, and a thumbnail at a quarter.
pub fn load(room: &Path, height: u32) -> Result<BakedStage, String> {
    let bytes = std::fs::read(room.join("stage.bin")).map_err(|e| format!("stage.bin: {e}"))?;
    let (mesh, count, desk) = parse_mesh(&bytes)?;
    let largest = if height <= SMALL { 1024 } else if height <= 1200 { 2048 } else { u32::MAX };
    let layer = |i: u32| -> Result<(u32, Vec<u8>), String> {
        let name = format!("atlas_{i}");
        let (w, h, step, px) = picture(&picture_path(room, &name).ok_or_else(|| format!("no {name}"))?)?;
        if w != h || step < 3 {
            return Err(format!("{name}: atlases must be square and in colour"));
        }
        let (mut w, mut px) = (w, px);
        while w > largest && w % 2 == 0 {
            px = halved(&px, w as usize, step);
            w /= 2;
        }
        let h = w;
        let shade = match desk.and_then(|_| picture_path(room, &format!("shade_{i}"))) {
            Some(path) => Some(picture(&path)?),
            None => None,
        };
        // (Made at one size for every set of atlases: the nearest of its pixels will do.)
        let left = |k: usize| {
            shade.as_ref().map_or(255, |(sw, sh, step, px)| {
                let (x, y) = (k as u32 % w, k as u32 / w);
                px[((y * sh / h) * sw + x * sw / w) as usize * step]
            })
        };
        Ok((w, px.chunks_exact(step).enumerate().flat_map(|(k, p)| [p[0], p[1], p[2], left(k)]).collect()))
    };
    let (read, env): (Vec<_>, _) = std::thread::scope(|s| {
        let layer = &layer;
        let env = s.spawn(|| room_light(&room.join("env.hdr")));
        let jobs: Vec<_> = (0..count).map(|i| s.spawn(move || layer(i))).collect();
        let read = jobs.into_iter().map(|j| j.join().unwrap_or_else(|_| Err("reading an atlas failed".into()))).collect();
        (read, env.join().unwrap_or_else(|_| Err("reading env.hdr failed".into())))
    });
    let read = read.into_iter().collect::<Result<Vec<_>, _>>()?;
    let size = read.first().ok_or("no atlases")?.0;
    if read.iter().any(|(s, _)| *s != size) {
        return Err("atlases must be all one size".into());
    }
    Ok(BakedStage { mesh, size, layers: read.into_iter().map(|(_, px)| px).collect(), env: env?, desk })
}

/// The room's light on the devices, rendered from where they stand (one for every size of the
/// atlases). Small, and slow to make ready, so each is kept once read.
fn room_light(path: &Path) -> Result<Option<Arc<EnvMap>>, String> {
    static READ: Mutex<Vec<(PathBuf, SystemTime, Arc<EnvMap>)>> = Mutex::new(Vec::new());
    if !path.is_file() {
        return Ok(None);
    }
    let made = path.metadata().and_then(|m| m.modified()).map_err(|e| format!("env.hdr: {e}"))?;
    let read = || READ.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((_, _, env)) = read().iter().find(|(p, m, _)| p == path && *m == made) {
        return Ok(Some(env.clone()));
    }
    let env = Arc::new(load_hdr_muted(path, ROOM_COLOUR)?);
    let mut kept = read();
    kept.retain(|(p, _, _)| p != path);
    kept.push((path.to_path_buf(), made, env.clone()));
    Ok(Some(env))
}

/// A square picture at half its size, each pixel the mean of four (of their light, not their
/// sRGB codes, or fine bright detail would go dark).
fn halved(px: &[u8], size: usize, step: usize) -> Vec<u8> {
    let light: [f32; 256] = std::array::from_fn(|c| (c as f32 / 255.0).powf(2.2));
    let half = size / 2;
    let mut out = Vec::with_capacity(half * half * step);
    for y in 0..half {
        for x in 0..half {
            for c in 0..step {
                let at = |dx: usize, dy: usize| light[px[((2 * y + dy) * size + 2 * x + dx) * step + c] as usize];
                let mean = (at(0, 0) + at(1, 0) + at(0, 1) + at(1, 1)) * 0.25;
                out.push((mean.powf(1.0 / 2.2) * 255.0).round() as u8);
            }
        }
    }
    out
}

fn picture_path(dir: &Path, name: &str) -> Option<PathBuf> {
    ["jpg", "png"].map(|e| dir.join(format!("{name}.{e}"))).into_iter().find(|p| p.is_file())
}

/// An 8-bit picture: its width, height, bytes to a pixel, and pixels.
fn picture(path: &Path) -> Result<(u32, u32, usize, Vec<u8>), String> {
    let why = |e: &dyn std::fmt::Display| format!("{}: {e}", path.display());
    let bytes = std::fs::read(path).map_err(|e| why(&e))?;
    if path.extension().is_some_and(|e| e == "jpg") {
        let mut decoder = zune_jpeg::JpegDecoder::new(std::io::Cursor::new(&bytes));
        let px = decoder.decode().map_err(|e| why(&e))?;
        let (w, h) = decoder.dimensions().ok_or_else(|| why(&"no size"))?;
        let step = px.len() / (w * h).max(1);
        return Ok((w as u32, h as u32, step, px));
    }
    let mut reader = png::Decoder::new(bytes.as_slice()).read_info().map_err(|e| why(&e))?;
    let mut px = vec![0; reader.output_buffer_size()];
    let info = reader.next_frame(&mut px).map_err(|e| why(&e))?;
    if info.bit_depth != png::BitDepth::Eight {
        return Err(why(&"must be 8-bit"));
    }
    px.truncate(info.buffer_size());
    Ok((info.width, info.height, info.color_type.samples(), px))
}

/// Reads `stage.bin`. Returns the mesh, how many atlas layers it refers to, and what makes it a
/// whole desk if it is one.
pub fn parse_mesh(bytes: &[u8]) -> Result<(Mesh, u32, Option<Desk>), String> {
    let word = |at: usize| -> Result<u32, String> {
        bytes.get(at..at + 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]])).ok_or_else(|| "stage.bin is cut short".to_string())
    };
    if bytes.get(..4) != Some(b"OSTG") {
        return Err("not a baked stage".into());
    }
    let version = word(4)?;
    if !(1..=3).contains(&version) {
        return Err(format!("baked stage version {version} is not supported"));
    }
    let (vertex_count, index_count, layers) = (word(8)? as usize, word(12)? as usize, word(16)?);
    let desk = if version >= 2 {
        let number = |at: usize| word(at).map(f32::from_bits);
        let light = Vec3::new(number(24)?, number(28)?, number(32)?);
        let light_size = number(36)?;
        let stand_from = word(20)? as usize;
        let keys_from = if version >= 3 { word(40)? as usize } else { index_count };
        if stand_from > keys_from || keys_from > index_count || !(light.length() > 0.5 && light.length() < 2.0) || !(0.0..3.2).contains(&light_size) {
            return Err("stage.bin's desk makes no sense".into());
        }
        Some(Desk { stand_from, keys_from, light: light.normalize(), light_size })
    } else {
        None
    };
    let vertices_at = [20, 40, 44][version as usize - 1];
    let indices_at = vertices_at + vertex_count * 36;
    if bytes.len() < indices_at + index_count * 4 {
        return Err("stage.bin is cut short".into());
    }
    let float = |at: usize| f32::from_le_bytes([bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3]]);
    let vertices: Vec<Vertex> = (0..vertex_count)
        .map(|i| {
            let f: [f32; 9] = std::array::from_fn(|k| float(vertices_at + i * 36 + k * 4));
            Vertex { pos: [f[0], f[1], f[2]], normal: [f[3], f[4], f[5]], uv: [f[6], f[7]], material: f[8], color: [0.0; 3], pbr: [0.0; 2] }
        })
        .collect();
    let indices: Vec<u32> = (0..index_count).map(|i| u32::from_le_bytes([bytes[indices_at + i * 4], bytes[indices_at + i * 4 + 1], bytes[indices_at + i * 4 + 2], bytes[indices_at + i * 4 + 3]])).collect();
    if indices.iter().any(|&i| i as usize >= vertex_count) {
        return Err("stage.bin refers to a vertex it does not have".into());
    }
    if vertices.iter().any(|v| !(v.material >= 0.0 && v.material < layers as f32)) {
        return Err("stage.bin refers to an atlas it does not have".into());
    }
    Ok((Mesh { vertices, indices }, layers, desk))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// One triangle on atlas `layer`, as `bake.py` writes it.
    fn pack(layer: f32, layers: u32, indices: [u32; 3]) -> Vec<u8> {
        let mut b = b"OSTG".to_vec();
        for w in [1u32, 3, 3, layers] {
            b.extend(w.to_le_bytes());
        }
        for i in 0..3 {
            for f in [i as f32, 0.0, -1.0, 0.0, 1.0, 0.0, 0.25, 0.75, layer] {
                b.extend(f.to_le_bytes());
            }
        }
        for i in indices {
            b.extend(i.to_le_bytes());
        }
        b
    }

    #[test]
    fn reads_a_pack() {
        let (mesh, layers, desk) = parse_mesh(&pack(1.0, 2, [0, 1, 2])).unwrap();
        assert_eq!((mesh.vertices.len(), mesh.indices.len(), layers, desk), (3, 3, 2, None));
        let v = &mesh.vertices[2];
        assert_eq!((v.pos, v.normal, v.uv, v.material), ([2.0, 0.0, -1.0], [0.0, 1.0, 0.0], [0.25, 0.75], 1.0));
    }

    #[test]
    fn refuses_a_broken_pack() {
        let good = pack(0.0, 1, [0, 1, 2]);
        assert!(parse_mesh(&good[..good.len() - 1]).is_err(), "cut short");
        assert!(parse_mesh(&good[..10]).is_err(), "header cut short");
        assert!(parse_mesh(b"nope").is_err(), "another file");
        assert!(parse_mesh(&pack(0.0, 1, [0, 1, 3])).is_err(), "index past the vertices");
        assert!(parse_mesh(&pack(1.0, 1, [0, 1, 2])).is_err(), "atlas past the layers");
        let mut newer = good.clone();
        newer[4] = 4;
        assert!(parse_mesh(&newer).is_err(), "a later version");
    }

    #[test]
    fn a_desk_takes_a_stand_for_each_phone() {
        // A room's triangle in metres, the stand's in a phone's units, and the keyboard's.
        let mut b = b"OSTG".to_vec();
        for w in [3u32, 9, 9, 1, 3] {
            b.extend(w.to_le_bytes());
        }
        for f in [0.0f32, 1.0, 0.0, 0.2] {
            b.extend(f.to_le_bytes());
        }
        b.extend(6u32.to_le_bytes());
        for i in 0..9 {
            for f in [i as f32, 0.5, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0] {
                b.extend((f as f32).to_le_bytes());
            }
        }
        for i in 0..9u32 {
            b.extend(i.to_le_bytes());
        }
        let (mesh, _, desk) = parse_mesh(&b).unwrap();
        let desk = desk.unwrap();
        assert_eq!((desk.stand_from, desk.keys_from, desk.light, desk.light_size), (3, 6, Vec3::Y, 0.2));
        let stands = [CompanionStand::new(2.0, 0.5, 0.0, 0.0, 0.5), CompanionStand::new(-1.0, 0.0, 0.0, 90.0, 1.0)];
        let (whole, alone) = desk.laid(&mesh, 10.0, &stands, None);
        assert_eq!((whole.indices.len(), alone.indices.len()), (9, 6));
        assert_eq!(whole.vertices[whole.indices[1] as usize].pos, [10.0, 5.0, 0.0], "the room, in units");
        assert_eq!(alone.vertices[0].pos, [2.0 + 3.0 * 0.5, 0.25, 0.5], "a stand at its phone's size");
        let turned = Vec3::from(alone.vertices[3].normal);
        assert!((turned - Vec3::X).length() < 1e-5, "turned with its phone: {turned}");
        assert_eq!(whole.vertices[whole.indices[8] as usize].pos, alone.vertices[5].pos);
        assert!(desk.laid(&mesh, 10.0, &[], None).1.indices.is_empty());
        let (whole, alone) = desk.laid(&mesh, 10.0, &stands, Some(CompanionStand::new(1.0, 0.0, 0.0, 0.0, 4.0)));
        assert_eq!((whole.indices.len(), alone.indices.len()), (12, 9));
        assert_eq!(alone.vertices[6].pos, [1.0 + 6.0 * 4.0, 2.0, 0.0], "the keyboard, at its display's size");
    }

    #[test]
    fn halving_keeps_the_light() {
        // Two whites and two blacks: half the light, which is far lighter than code 128.
        assert_eq!(halved(&[255, 0, 0, 255], 2, 1), [186]);
        assert_eq!(halved(&[9; 48], 4, 3), [9; 12]);
    }
}
