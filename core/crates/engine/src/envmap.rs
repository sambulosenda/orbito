//! Image-based lighting: an equirectangular HDR environment with prefiltered mip levels, one per
//! roughness. Studios are generated procedurally (softboxes and strips on a dark sphere); a Radiance
//! `.hdr` file can be loaded too. Directions: +y up, +z toward the camera; the key light sits
//! straight up-front so `light_angle_deg` can turn the whole studio around the view axis.

use glam::Vec3;
use std::f32::consts::PI;
use std::sync::{Arc, Mutex, OnceLock};

pub const BASE_W: u32 = 512;
pub const BASE_H: u32 = 256;
pub const MIPS: u32 = 7;
/// Angular radius (radians) of the blur at each mip level; level 0 is the sharp map.
pub const LEVEL_THETA: [f32; MIPS as usize] = [0.0, 0.06, 0.12, 0.24, 0.48, 0.9, 1.5];

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Studio {
    /// One large soft key up front, a gentle fill and a floor bounce.
    Soft,
    /// A tall key and two vertical strip lights at the sides: crisp edge highlights.
    Strips,
    /// A ring of light around the camera: even, glossy, product-shot.
    Ring,
    /// Dark studio with two hard rim lights behind: moody edges on dark backgrounds.
    Rim,
    /// A bright overhead panel and a light floor: airy, daylight.
    Bright,
    /// Big round softboxes glowing in a dark room: seen as the background, a halo of light
    /// beside the device on black.
    Halo,
}

/// Prefiltered environment: RGBA16F texels per mip level, base `BASE_W x BASE_H`.
pub struct EnvMap {
    pub levels: Vec<Vec<u16>>,
}

struct Panel {
    /// Centre direction.
    dir: Vec3,
    /// Half extents in the tangent plane (tan of the half angle) along right and up.
    half: [f32; 2],
    /// Roll of the panel about its centre direction (radians).
    roll: f32,
    intensity: f32,
    /// Edge softness as a share of the half extent.
    soft: f32,
    /// An ellipse in place of a rectangle.
    round: bool,
}

fn panel(az_deg: f32, el_deg: f32, half: [f32; 2], intensity: f32) -> Panel {
    // Azimuth 0 = toward the camera (+z), positive to the right (+x); elevation up.
    let (az, el) = (az_deg.to_radians(), el_deg.to_radians());
    Panel { dir: Vec3::new(az.sin() * el.cos(), el.sin(), az.cos() * el.cos()), half, roll: 0.0, intensity, soft: 0.35, round: false }
}

fn studio_panels(s: Studio) -> (Vec<Panel>, [f32; 3], [f32; 3]) {
    // (panels, ceiling/horizon ambient, floor ambient), linear.
    match s {
        // A product shoot: a big key overhead, soft fills either side, and a tall narrow strip
        // out to each side and a little behind, which draws the crisp line down a rounded metal
        // edge. They're kept that far round so a screen facing the camera doesn't mirror them:
        // a streak across the app is a distraction, a line along the frame is the metal. The
        // room itself is dim, so a surface facing no light goes dark: metal's look is the
        // contrast between the lights and the room.
        Studio::Soft => (
            vec![
                Panel { soft: 0.3, ..panel(0.0, 38.0, [0.6, 0.45], 5.4) },
                Panel { soft: 0.7, ..panel(-78.0, 10.0, [0.8, 1.1], 1.3) },
                Panel { soft: 0.7, ..panel(98.0, 15.0, [0.6, 1.0], 0.7) },
                Panel { soft: 0.15, ..panel(-108.0, 6.0, [0.06, 0.95], 7.0) },
                Panel { soft: 0.15, ..panel(112.0, 10.0, [0.05, 0.9], 5.0) },
                Panel { soft: 0.8, ..panel(180.0, 30.0, [1.2, 0.8], 0.5) },
            ],
            [0.095, 0.098, 0.108],
            [0.135, 0.132, 0.128],
        ),
        Studio::Strips => (
            vec![
                Panel { soft: 0.2, ..panel(0.0, 30.0, [0.32, 0.5], 4.5) },
                Panel { soft: 0.15, ..panel(-55.0, 5.0, [0.07, 0.9], 6.0) },
                Panel { soft: 0.15, ..panel(55.0, 5.0, [0.07, 0.9], 6.0) },
                Panel { soft: 0.3, ..panel(180.0, 20.0, [0.6, 0.4], 0.6) },
            ],
            [0.07, 0.07, 0.08],
            [0.12, 0.12, 0.12],
        ),
        Studio::Ring => {
            let mut v: Vec<Panel> = (0..12)
                .map(|i| {
                    let a = i as f32 / 12.0 * 2.0 * PI;
                    let (el, az) = (a.sin() * 32.0, a.cos() * 32.0);
                    Panel { soft: 0.5, ..panel(az, el, [0.12, 0.12], 3.0) }
                })
                .collect();
            v.push(Panel { soft: 0.7, ..panel(0.0, 85.0, [0.8, 0.8], 0.7) });
            (v, [0.14, 0.14, 0.15], [0.18, 0.18, 0.18])
        }
        Studio::Rim => (
            vec![
                Panel { soft: 0.12, ..panel(-140.0, 15.0, [0.08, 0.8], 9.0) },
                Panel { soft: 0.12, ..panel(140.0, 15.0, [0.08, 0.8], 9.0) },
                Panel { soft: 0.5, ..panel(0.0, 45.0, [0.35, 0.25], 1.6) },
            ],
            [0.02, 0.02, 0.025],
            [0.035, 0.035, 0.035],
        ),
        Studio::Bright => (
            vec![
                Panel { soft: 0.5, ..panel(0.0, 70.0, [1.1, 0.9], 3.2) },
                Panel { soft: 0.6, ..panel(0.0, 20.0, [0.9, 0.3], 1.4) },
                Panel { soft: 0.6, ..panel(-120.0, 25.0, [0.8, 0.6], 1.0) },
            ],
            [0.35, 0.36, 0.38],
            [0.5, 0.49, 0.47],
        ),
        // A large round softbox behind the device to the right (the halo the camera sees past it
        // from the front), a second up front to the left that keys the screen side, a faint
        // overhead fill and thin strips for the metal's edges, in a near-black room.
        Studio::Halo => (
            vec![
                Panel { soft: 0.55, round: true, ..panel(150.0, 12.0, [0.85, 0.85], 5.0) },
                Panel { soft: 0.5, round: true, ..panel(-55.0, 22.0, [0.6, 0.6], 3.2) },
                Panel { soft: 0.7, ..panel(0.0, 75.0, [0.6, 0.6], 0.6) },
                Panel { soft: 0.15, ..panel(-115.0, 8.0, [0.05, 0.9], 4.0) },
                Panel { soft: 0.15, ..panel(105.0, 8.0, [0.05, 0.9], 3.0) },
            ],
            [0.004, 0.004, 0.005],
            [0.008, 0.008, 0.008],
        ),
    }
}

fn smooth(e0: f32, e1: f32, x: f32) -> f32 {
    let t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn radiance(panels: &[Panel], sky: [f32; 3], floor: [f32; 3], d: Vec3) -> [f32; 3] {
    let k = smooth(-0.15, 0.1, d.y);
    let mut c = [floor[0] + (sky[0] - floor[0]) * k, floor[1] + (sky[1] - floor[1]) * k, floor[2] + (sky[2] - floor[2]) * k];
    for p in panels {
        let cosd = d.dot(p.dir);
        if cosd <= 0.05 {
            continue;
        }
        let right = Vec3::Y.cross(p.dir).try_normalize().unwrap_or(Vec3::X);
        let up = p.dir.cross(right);
        let (mut x, mut y) = (d.dot(right) / cosd, d.dot(up) / cosd);
        if p.roll != 0.0 {
            let (s, co) = p.roll.sin_cos();
            (x, y) = (x * co - y * s, x * s + y * co);
        }
        let v = if p.round {
            let r = ((x / p.half[0]).powi(2) + (y / p.half[1]).powi(2)).sqrt();
            p.intensity * (1.0 - smooth(1.0 - p.soft, 1.0, r))
        } else {
            let fx = 1.0 - smooth(1.0 - p.soft, 1.0, x.abs() / p.half[0]);
            let fy = 1.0 - smooth(1.0 - p.soft, 1.0, y.abs() / p.half[1]);
            p.intensity * fx * fy
        };
        for ch in &mut c {
            *ch += v;
        }
    }
    c
}

fn dir_of(u: f32, v: f32) -> Vec3 {
    // u: 0..1 around (0 = -z, behind the device, 0.5 = +z toward the camera), v: 0 top .. 1 bottom.
    let phi = (u - 0.5) * 2.0 * PI;
    let theta = v * PI;
    Vec3::new(theta.sin() * phi.sin(), theta.cos(), theta.sin() * phi.cos())
}

fn uv_of(d: Vec3) -> (f32, f32) {
    let phi = d.x.atan2(d.z);
    (phi / (2.0 * PI) + 0.5, d.y.clamp(-1.0, 1.0).acos() / PI)
}

struct Level {
    w: u32,
    h: u32,
    px: Vec<[f32; 3]>,
}

impl Level {
    fn sample(&self, d: Vec3) -> [f32; 3] {
        let (u, v) = uv_of(d);
        let x = u * self.w as f32 - 0.5;
        let y = (v * self.h as f32 - 0.5).clamp(0.0, self.h as f32 - 1.0);
        let (x0, y0) = (x.floor(), y.floor());
        let (fx, fy) = (x - x0, y - y0);
        let wrap = |i: i32| i.rem_euclid(self.w as i32) as u32;
        let (xa, xb) = (wrap(x0 as i32), wrap(x0 as i32 + 1));
        let (ya, yb) = (y0 as u32, (y0 as u32 + 1).min(self.h - 1));
        let at = |x: u32, y: u32| self.px[(y * self.w + x) as usize];
        let (a, b, c, e) = (at(xa, ya), at(xb, ya), at(xa, yb), at(xb, yb));
        let mut o = [0.0; 3];
        for i in 0..3 {
            o[i] = (a[i] * (1.0 - fx) + b[i] * fx) * (1.0 - fy) + (c[i] * (1.0 - fx) + e[i] * fx) * fy;
        }
        o
    }
}

/// Blurs `src` by an extra angular radius `sigma` into a `w x h` level (Gaussian-ish cone).
fn convolve(src: &Level, w: u32, h: u32, sigma: f32) -> Level {
    const N: u32 = 384;
    // Hammersley points, mapped to a Rayleigh-distributed angle around the texel direction.
    let pts: Vec<(f32, f32)> = (0..N)
        .map(|i| {
            let u = (i as f32 + 0.5) / N as f32;
            let v = (i.reverse_bits() as f64 / 4294967296.0) as f32;
            let ang = (sigma * (-2.0 * (1.0 - u).max(1e-6).ln()).sqrt()).min(PI * 0.5);
            (ang, v * 2.0 * PI)
        })
        .collect();
    let mut px = vec![[0.0f32; 3]; (w * h) as usize];
    for y in 0..h {
        for x in 0..w {
            let d = dir_of((x as f32 + 0.5) / w as f32, (y as f32 + 0.5) / h as f32);
            let t1 = if d.y.abs() < 0.99 { Vec3::Y.cross(d).normalize() } else { Vec3::X };
            let t2 = d.cross(t1);
            let mut acc = [0.0f32; 3];
            for &(ang, az) in &pts {
                let (s, c) = ang.sin_cos();
                let sd = d * c + (t1 * az.cos() + t2 * az.sin()) * s;
                let r = src.sample(sd);
                for i in 0..3 {
                    acc[i] += r[i];
                }
            }
            px[(y * w + x) as usize] = [acc[0] / N as f32, acc[1] / N as f32, acc[2] / N as f32];
        }
    }
    Level { w, h, px }
}

pub(crate) fn f16_bits(f: f32) -> u16 {
    let x = f.to_bits();
    let sign = ((x >> 16) & 0x8000) as u16;
    let v = f.abs().min(65000.0);
    if v < 6.1e-5 {
        return sign;
    }
    let b = v.to_bits();
    let exp = ((b >> 23) & 0xff) as i32 - 127 + 15;
    let mant = (b >> 13) & 0x3ff;
    sign | ((exp as u16) << 10) | mant as u16
}

fn build(base: Level) -> EnvMap {
    let mut levels_f = vec![base];
    for k in 1..MIPS as usize {
        let prev = &levels_f[k - 1];
        let (w, h) = ((BASE_W >> k).max(8), (BASE_H >> k).max(4));
        let sigma = (LEVEL_THETA[k].powi(2) - LEVEL_THETA[k - 1].powi(2)).sqrt();
        let next = convolve(prev, w, h, sigma);
        levels_f.push(next);
    }
    let levels = levels_f
        .iter()
        .map(|l| l.px.iter().flat_map(|c| [f16_bits(c[0]), f16_bits(c[1]), f16_bits(c[2]), f16_bits(1.0)]).collect())
        .collect();
    EnvMap { levels }
}

fn studio_base(s: Studio) -> Level {
    let (panels, sky, floor) = studio_panels(s);
    // Supersample 2x2 so panel edges in the sharp level aren't aliased.
    let mut px = vec![[0.0f32; 3]; (BASE_W * BASE_H) as usize];
    for y in 0..BASE_H {
        for x in 0..BASE_W {
            let mut acc = [0.0f32; 3];
            for (ox, oy) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
                let d = dir_of((x as f32 + ox) / BASE_W as f32, (y as f32 + oy) / BASE_H as f32);
                let r = radiance(&panels, sky, floor, d);
                for i in 0..3 {
                    acc[i] += r[i] * 0.25;
                }
            }
            px[(y * BASE_W + x) as usize] = acc;
        }
    }
    Level { w: BASE_W, h: BASE_H, px }
}

/// The prefiltered map for a studio, generated once per process and shared.
pub fn studio(s: Studio) -> Arc<EnvMap> {
    static CACHE: OnceLock<Mutex<Vec<(Studio, Arc<EnvMap>)>>> = OnceLock::new();
    let cache = CACHE.get_or_init(Default::default);
    if let Some((_, m)) = cache.lock().unwrap_or_else(|e| e.into_inner()).iter().find(|(k, _)| *k == s) {
        return m.clone();
    }
    let m = Arc::new(build(studio_base(s)));
    cache.lock().unwrap_or_else(|e| e.into_inner()).push((s, m.clone()));
    m
}

/// Loads a Radiance `.hdr` (RGBE, new-style RLE or flat) equirectangular image as an environment.
/// The image's centre faces the camera.
pub fn load_hdr(path: &std::path::Path) -> Result<EnvMap, String> {
    load_hdr_muted(path, 1.0)
}

/// Like [`load_hdr`], with only `colour` (0..1) of the picture's colour kept. A camera set for a
/// warm room takes much of its colour out again; without that, silver metal in it looks gold.
pub fn load_hdr_muted(path: &std::path::Path, colour: f32) -> Result<EnvMap, String> {
    let data = std::fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let (w, h, rgbe) = decode_rgbe(&data).map_err(|e| format!("{}: {e}", path.display()))?;
    let src = Level {
        w,
        h,
        px: rgbe
            .chunks_exact(4)
            .map(|p| {
                if p[3] == 0 {
                    [0.0; 3]
                } else {
                    let f = 2f32.powi(p[3] as i32 - 136);
                    let c = [p[0] as f32 * f, p[1] as f32 * f, p[2] as f32 * f];
                    let grey = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
                    c.map(|v| grey + (v - grey) * colour)
                }
            })
            .collect(),
    };
    Ok(from_level(src))
}

/// An ordinary picture (sRGB, 8 bits a channel, RGBA) as an environment, read as an
/// equirectangular panorama with its centre facing the camera. A picture has no light brighter
/// than white, so its brightest parts are lifted to stand in for lamps and windows.
pub fn from_srgb8(w: u32, h: u32, rgba: &[u8]) -> Result<EnvMap, String> {
    if w == 0 || h == 0 || rgba.len() < (w as usize) * (h as usize) * 4 {
        return Err("the picture's size doesn't match its pixels".into());
    }
    let lin = |c: u8| {
        let c = c as f32 / 255.0;
        if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
    };
    let px = rgba
        .chunks_exact(4)
        .take((w * h) as usize)
        .map(|p| {
            let c = [lin(p[0]), lin(p[1]), lin(p[2])];
            let luma = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
            let lift = 1.0 + 5.0 * luma.powi(4);
            [c[0] * lift, c[1] * lift, c[2] * lift]
        })
        .collect();
    Ok(from_level(Level { w, h, px }))
}

/// Resamples a panorama to the base size and prefilters it.
fn from_level(src: Level) -> EnvMap {
    // Resample to the base size (box-ish via supersampled bilinear lookups).
    let mut px = vec![[0.0f32; 3]; (BASE_W * BASE_H) as usize];
    for y in 0..BASE_H {
        for x in 0..BASE_W {
            let mut acc = [0.0f32; 3];
            for (ox, oy) in [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)] {
                // Source images put their centre at u 0.5, which we treat as facing the camera.
                let r = src.sample(dir_of((x as f32 + ox) / BASE_W as f32, (y as f32 + oy) / BASE_H as f32));
                for i in 0..3 {
                    acc[i] += r[i] * 0.25;
                }
            }
            px[(y * BASE_W + x) as usize] = acc;
        }
    }
    build(Level { w: BASE_W, h: BASE_H, px })
}

fn decode_rgbe(data: &[u8]) -> Result<(u32, u32, Vec<u8>), String> {
    // Header lines until an empty line, then "-Y h +X w".
    let mut pos = 0;
    let mut line = || -> Option<String> {
        let start = pos;
        while pos < data.len() && data[pos] != b'\n' {
            pos += 1;
        }
        let s = String::from_utf8_lossy(&data[start..pos]).into_owned();
        pos += 1;
        (start < data.len()).then_some(s)
    };
    let first = line().ok_or("empty file")?;
    if !first.starts_with("#?") {
        return Err("not a Radiance HDR file".into());
    }
    loop {
        let l = line().ok_or("truncated header")?;
        if l.trim().is_empty() {
            break;
        }
        if l.starts_with("FORMAT=") && !l.contains("32-bit_rle_rgbe") {
            return Err("only RGBE HDR files are supported".into());
        }
    }
    let res = line().ok_or("missing resolution")?;
    let parts: Vec<&str> = res.split_whitespace().collect();
    if parts.len() != 4 || parts[0] != "-Y" || parts[2] != "+X" {
        return Err(format!("unsupported orientation {res:?}"));
    }
    let h: u32 = parts[1].parse().map_err(|_| "bad height")?;
    let w: u32 = parts[3].parse().map_err(|_| "bad width")?;
    let mut out = vec![0u8; (w * h * 4) as usize];
    let mut p = pos;
    for y in 0..h as usize {
        let row = &mut out[y * w as usize * 4..(y + 1) * w as usize * 4];
        if w >= 8 && w < 32768 && p + 4 <= data.len() && data[p] == 2 && data[p + 1] == 2 && data[p + 2] & 0x80 == 0 {
            p += 4;
            for ch in 0..4 {
                let mut x = 0usize;
                while x < w as usize {
                    let n = *data.get(p).ok_or("truncated pixels")? as usize;
                    p += 1;
                    if n > 128 {
                        let v = *data.get(p).ok_or("truncated pixels")?;
                        p += 1;
                        for _ in 0..n - 128 {
                            if x < w as usize {
                                row[x * 4 + ch] = v;
                            }
                            x += 1;
                        }
                    } else {
                        for _ in 0..n {
                            let v = *data.get(p).ok_or("truncated pixels")?;
                            p += 1;
                            if x < w as usize {
                                row[x * 4 + ch] = v;
                            }
                            x += 1;
                        }
                    }
                }
            }
        } else {
            let n = w as usize * 4;
            row.copy_from_slice(data.get(p..p + n).ok_or("truncated pixels")?);
            p += n;
        }
    }
    Ok((w, h, out))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uv_round_trips() {
        for (u, v) in [(0.1, 0.2), (0.5, 0.5), (0.9, 0.7)] {
            let (a, b) = uv_of(dir_of(u, v));
            assert!((a - u).abs() < 1e-4 && (b - v).abs() < 1e-4, "{u},{v} -> {a},{b}");
        }
    }

    #[test]
    fn half_floats() {
        assert_eq!(f16_bits(1.0), 0x3c00);
        assert_eq!(f16_bits(0.5), 0x3800);
        assert_eq!(f16_bits(0.0), 0);
    }

    #[test]
    fn key_light_faces_the_camera_from_above() {
        let (panels, sky, floor) = studio_panels(Studio::Soft);
        let key = radiance(&panels, sky, floor, Vec3::new(0.0, 0.6, 0.8).normalize());
        let behind = radiance(&panels, sky, floor, Vec3::new(0.0, 0.0, -1.0));
        assert!(key[0] > 3.0 && behind[0] < 0.5);
    }
}
