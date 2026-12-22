//! Stills of the foldable at chosen hinge angles, with a picture on each screen, for checking how
//! the screens look part-folded.
//! cargo run -p engine --release --example duo_fold -- <inner.png> <cover.png> <out_dir> fold,yaw,pitch,roll,zoom ...
//! SHADE=0 for the screens without the hinge's shade; SIZE_PX=1280x720; POSE=book; BG=0.02 for a grey.

use engine::camera::{CameraKey, CameraMove, Ease, MoveKind};
use engine::{DuoPose, Engine, EngineConfig, FoldMarker};

fn picture(path: &str) -> (u32, u32, Vec<u8>) {
    let mut reader = png::Decoder::new(std::io::BufReader::new(std::fs::File::open(path).expect(path))).read_info().unwrap();
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).unwrap();
    let n = if info.color_type == png::ColorType::Rgba { 4 } else { 3 };
    (info.width, info.height, buf[..info.buffer_size()].chunks(n).flat_map(|p| [p[0], p[1], p[2], 255]).collect())
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let (iw, ih, inner) = picture(&args[1]);
    let (cw, ch, cover) = picture(&args[2]);
    let views: Vec<[f32; 5]> = args[4..].iter().map(|a| {
        let v: Vec<f32> = a.split(',').map(|n| n.parse().unwrap()).collect();
        [v[0], v[1], v[2], v[3], v[4]]
    }).collect();
    let (w, h) = std::env::var("SIZE_PX").ok().and_then(|s| s.split_once('x').map(|(w, h)| (w.parse().unwrap(), h.parse().unwrap()))).unwrap_or((1280, 720));
    let pose = std::env::var("POSE").ok().and_then(|p| DuoPose::from_name(&p)).unwrap_or(DuoPose::Book);

    let mut cfg = EngineConfig::new(w, h, iw as f32 / ih as f32);
    let bg = std::env::var("BG").ok().and_then(|v| v.parse().ok()).unwrap_or(1.0);
    (cfg.bg_top, cfg.bg_bottom) = ([bg; 3], [bg; 3]);
    // SOLID=1: as the app sends a solid backdrop, its lower colour darkened.
    if std::env::var("SOLID").is_ok() { (cfg.background, cfg.bg_bottom) = (engine::Background::Solid, [bg * 0.3; 3]); }
    cfg.preset = engine::Preset::Static;
    cfg.style.device_size = engine::mesh::DeviceSize::Duo;
    cfg.style.device_color = engine::mesh::DeviceColor::StarWhite;
    cfg.style.studio = engine::envmap::Studio::Strips;
    cfg.style.device_scale = 0.72;
    cfg.style.shadow_opacity = 0.0;
    cfg.style.duo_hinge_shade = std::env::var("SHADE").as_deref() != Ok("0");
    let mut engine = Engine::new(cfg).expect("engine");
    engine.set_outer_screen_info(cw as f32 / ch as f32, 0);
    engine.set_fold_markers(views.iter().enumerate().map(|(i, v)| FoldMarker { at: i as f64 * 2.0, pose, fold_deg: v[0], duration: 0.1, turned: false }).collect());
    engine.set_camera_moves(vec![CameraMove {
        kind: MoveKind::Keyframes, start: 0.0, end: views.len() as f64 * 2.0 + 2.0, amount: 1.0, rect: [0.0; 4],
        keys: views.iter().enumerate().map(|(i, v)| CameraKey {
            t: i as f64 * 2.0 + 1.0, yaw: v[1].to_radians(), pitch: v[2].to_radians(), roll: v[3].to_radians(), zoom: v[4],
            pan: [0.0; 2], lens: 50.0, focus: 0.0, blur: 0.0, ease: Ease::Linear, mask: engine::camera::ALL_CHANNELS,
        }).collect(),
        hold: true, blend: 0.0, blend_out: None,
    }]);
    let inner = engine.texture_from_rgba(iw, ih, &inner);
    let cover = engine.texture_from_rgba(cw, ch, &cover);
    let (inner, cover) = (inner.create_view(&Default::default()), cover.create_view(&Default::default()));
    std::fs::create_dir_all(&args[3]).unwrap();
    for i in 0..views.len() {
        let px = engine.render_to_rgba_duo(i as f64 * 2.0 + 1.0, &inner, Some(&cover));
        let file = std::fs::File::create(format!("{}/fold_{i:02}.png", args[3])).unwrap();
        let mut enc = png::Encoder::new(std::io::BufWriter::new(file), w, h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        enc.write_header().unwrap().write_image_data(&px).unwrap();
    }
}
