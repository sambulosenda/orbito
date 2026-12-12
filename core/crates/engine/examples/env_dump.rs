//! Writes each studio's sharp and blurred levels as tonemapped PNGs, for checking the lighting.
//! cargo run -p engine --release --example env_dump -- out_dir
use engine::envmap::{self, Studio};

fn half(b: u16) -> f32 {
    let e = ((b >> 10) & 0x1f) as i32;
    let m = (b & 0x3ff) as f32;
    if e == 0 { return 0.0; }
    (1.0 + m / 1024.0) * 2f32.powi(e - 15)
}

fn main() {
    let out = std::path::PathBuf::from(std::env::args().nth(1).unwrap_or_else(|| ".".into()));
    std::fs::create_dir_all(&out).unwrap();
    for s in [Studio::Soft, Studio::Strips, Studio::Ring, Studio::Rim, Studio::Bright, Studio::Halo] {
        let m = envmap::studio(s);
        for k in [0usize, 3, 6] {
            let (w, h) = (envmap::BASE_W >> k, envmap::BASE_H >> k);
            let px: Vec<u8> = m.levels[k]
                .chunks_exact(4)
                .flat_map(|p| {
                    let t = |v: u16| { let x = half(v); ((x / (1.0 + x)).powf(1.0 / 2.2) * 255.0) as u8 };
                    [t(p[0]), t(p[1]), t(p[2]), 255]
                })
                .collect();
            let path = out.join(format!("{s:?}_{k}.png"));
            let mut enc = png::Encoder::new(std::io::BufWriter::new(std::fs::File::create(&path).unwrap()), w, h);
            enc.set_color(png::ColorType::Rgba);
            enc.write_header().unwrap().write_image_data(&px).unwrap();
        }
    }
}
