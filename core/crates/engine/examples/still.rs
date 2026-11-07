//! Renders stills with a procedural screen image, for checking the look without the Swift host.
//! cargo run -p engine --release --example still -- out_dir [width height]

use engine::{Engine, EngineConfig};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = std::path::PathBuf::from(args.get(1).cloned().unwrap_or_else(|| ".".into()));
    let w: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1920);
    let h: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(1080);
    std::fs::create_dir_all(&out).unwrap();

    // Fake app screen: header bar, cards, checker in a corner so cropping/orientation is visible.
    let (sw, sh) = (1206u32, 2622u32);
    let mut img = vec![0u8; (sw * sh * 4) as usize];
    for y in 0..sh {
        for x in 0..sw {
            let i = ((y * sw + x) * 4) as usize;
            let mut c = [246u8, 246, 250];
            if y < 300 {
                c = [30, 110, 245];
            } else if (y - 300) % 420 > 60 && x > 60 && x < sw - 60 {
                c = [255, 255, 255];
                if (y - 300) % 420 < 140 && x < 500 {
                    c = [40, 40, 50];
                }
            }
            if x < 200 && y < 200 && ((x / 40 + y / 40) % 2 == 0) {
                c = [255, 60, 60];
            }
            img[i..i + 4].copy_from_slice(&[c[0], c[1], c[2], 255]);
        }
    }

    let engine = Engine::new(EngineConfig::new(w, h, sw as f32 / sh as f32)).expect("engine");
    let input = engine.texture_from_rgba(sw, sh, &img);
    let view = input.create_view(&Default::default());
    for t in [0.0, 0.3, 0.5, 0.8, 1.5, 4.0] {
        let px = engine.render_to_rgba(t, &view);
        let path = out.join(format!("still_t{t:.1}.png"));
        let file = std::fs::File::create(&path).unwrap();
        let mut enc = png::Encoder::new(std::io::BufWriter::new(file), w, h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        enc.write_header().unwrap().write_image_data(&px).unwrap();
        println!("{}", path.display());
    }
}
