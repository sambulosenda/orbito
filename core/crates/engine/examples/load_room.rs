//! How long a baked room takes to load, and a desk frame to draw: `load_room <pack folder>`.
use std::time::Instant;

fn main() {
    let dir = std::path::PathBuf::from(std::env::args().nth(1).expect("a pack folder"));
    for height in [360, 720, 2160] {
        let t = Instant::now();
        let room = engine::baked::load(&dir, height).unwrap();
        println!("load for {height} px: {:.0} ms ({} px atlases)", t.elapsed().as_secs_f64() * 1e3, room.size);
    }
    let t = Instant::now();
    engine::envmap::load_hdr(&dir.join("env.hdr")).unwrap();
    println!("of which the room's light: {:.0} ms", t.elapsed().as_secs_f64() * 1e3);
    for baked in [false, true] {
        let mut cfg = engine::EngineConfig::new(1280, 720, 1.6);
        cfg.style.stage = engine::stage::Stage::Oak;
        cfg.style.stage_props = true;
        cfg.style.device_size = engine::mesh::DeviceSize::Laptop;
        let mut engine = engine::Engine::new(cfg).unwrap();
        if baked {
            engine.set_baked_stage(Some(engine::baked::load(&dir, 720).unwrap()));
        }
        let input = engine.texture_from_rgba(16, 10, &[180; 16 * 10 * 4]).create_view(&Default::default());
        engine.render_to_rgba(0.5, &input);
        let t = Instant::now();
        for i in 0..20 {
            engine.render_to_rgba(1.0 + i as f64 * 0.05, &input);
        }
        println!("frame at 720p, {}: {:.1} ms", if baked { "baked desk" } else { "drawn desk" }, t.elapsed().as_secs_f64() * 50.0);
    }
}
