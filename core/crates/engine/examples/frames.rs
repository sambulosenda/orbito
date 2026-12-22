//! Writes Orbito's own device frames (see `engine::frames`) as PNGs, to look at them.
//! cargo run -p engine --release --example frames -- out_dir
//! ONLY=<part of a name> writes the frames whose name contains it; LANDSCAPE=1 the turned ones.

use engine::frames::{draw_for_render, FrameKind};

fn main() {
    let out = std::path::PathBuf::from(std::env::args().nth(1).unwrap_or_else(|| ".".into()));
    std::fs::create_dir_all(&out).unwrap();
    let only = std::env::var("ONLY").ok();
    let landscape = std::env::var("LANDSCAPE").is_ok();
    for kind in FrameKind::ALL {
        for &color in kind.colors() {
            let name = format!("{} - {}", kind.name().replace('"', ""), color);
            if only.as_ref().is_some_and(|o| !name.contains(o.as_str())) { continue; }
            let started = std::time::Instant::now();
            let f = draw_for_render(kind, color, landscape);
            let took = started.elapsed();
            // PNG keeps colour apart from alpha.
            let mut px = f.rgba.clone();
            for p in px.chunks_exact_mut(4) {
                if p[3] > 0 && p[3] < 255 {
                    for c in 0..3 { p[c] = ((p[c] as u32 * 255 + p[3] as u32 / 2) / p[3] as u32).min(255) as u8; }
                }
            }
            let path = out.join(format!("{name}.png"));
            let mut enc = png::Encoder::new(std::io::BufWriter::new(std::fs::File::create(&path).unwrap()), f.width, f.height);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            enc.write_header().unwrap().write_image_data(&px).unwrap();
            println!("{} {}x{} hole {:?} corner {} ({took:.0?})", path.display(), f.width, f.height, f.hole, f.corner);
        }
    }
}
