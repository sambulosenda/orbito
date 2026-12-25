//! Renders stills with a procedural screen image, for checking the look without the Swift host.
//! cargo run -p engine --release --example still -- out_dir [width height]
//! DEVICE_MODEL=<file.glb> renders a loaded device instead of the procedural phone.
//! YAW=180 shows the back; PITCH, SCALE and CLAY=1 also apply.
//! STUDIO=soft|strips|ring|rim|bright, BG=neutral and SCREEN_PATTERN=gradient
//! provide repeatable material-review lighting. FOLD_DEMO=1 renders a 24 fps pose sequence.

use engine::{Engine, EngineConfig};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = std::path::PathBuf::from(args.get(1).cloned().unwrap_or_else(|| ".".into()));
    let w: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1920);
    let h: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(1080);
    std::fs::create_dir_all(&out).unwrap();

    // Fake app screen: header bar, cards, checker in a corner so cropping/orientation is visible.
    // SCREEN=WxH: the recording's size, e.g. 2622x1206 for a landscape phone, 2048x2732 for a tablet.
    let (mut sw, mut sh) = std::env::var("SCREEN")
        .ok()
        .and_then(|v| v.split_once('x').and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?))))
        .unwrap_or((1206u32, 2622u32));
    // SCREEN_IMAGE=<file.png>: that picture on the screen (8-bit RGB or RGBA), at its own size.
    let picture = std::env::var("SCREEN_IMAGE").ok().map(|path| {
        let mut reader = png::Decoder::new(std::io::BufReader::new(std::fs::File::open(&path).expect("SCREEN_IMAGE"))).read_info().unwrap();
        let mut buf = vec![0u8; reader.output_buffer_size()];
        let info = reader.next_frame(&mut buf).unwrap();
        let n = match info.color_type { png::ColorType::Rgba => 4, png::ColorType::Rgb => 3, other => panic!("SCREEN_IMAGE is {other:?}: RGB or RGBA") };
        let rgba: Vec<u8> = buf[..info.buffer_size()].chunks(n).flat_map(|p| [p[0], p[1], p[2], 255]).collect();
        (info.width, info.height, rgba)
    });
    if let Some((w, h, _)) = &picture { (sw, sh) = (*w, *h); }
    let gradient = std::env::var("SCREEN_PATTERN").as_deref() == Ok("gradient");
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
            if gradient {
                let u = x as f32 / sw as f32;
                let v = y as f32 / sh as f32;
                let ribbon = (-(v - 0.52 - 0.20 * (u * 4.0).sin()).powi(2) / 0.035).exp();
                let glow = (-((u - 0.72).powi(2) + (v - 0.25).powi(2)) / 0.18).exp();
                c = [(12.0 + ribbon * 54.0 + glow * 35.0) as u8,
                     (18.0 + ribbon * 115.0 + glow * 38.0) as u8,
                     (35.0 + ribbon * 165.0 + glow * 46.0).min(255.0) as u8];
            }
            img[i..i + 4].copy_from_slice(&[c[0], c[1], c[2], 255]);
        }
    }

    if let Some((_, _, rgba)) = picture { img = rgba; }

    let mut cfg = EngineConfig::new(w, h, sw as f32 / sh as f32);
    // DEVICE_MODEL=<file.glb>: a loaded device in place of the procedural phone.
    if let Ok(path) = std::env::var("DEVICE_MODEL") {
        let m = engine::model::DeviceModel::load(std::path::Path::new(&path)).expect("device model");
        println!("{m:?}");
        cfg.device_model = Some(std::sync::Arc::new(m));
    }
    // BEZEL=<picture.png> BEZEL_HOLE=x,y,w,h,corner: a device picture with its screen cut out.
    if let Ok(path) = std::env::var("BEZEL") {
        let hole: Vec<f32> = std::env::var("BEZEL_HOLE").expect("BEZEL_HOLE=x,y,w,h,corner").split(',').map(|v| v.trim().parse().unwrap()).collect();
        let decoder = png::Decoder::new(std::fs::File::open(&path).expect("bezel png"));
        let mut reader = decoder.read_info().unwrap();
        let mut buf = vec![0; reader.output_buffer_size()];
        let info = reader.next_frame(&mut buf).unwrap();
        assert_eq!(info.bit_depth, png::BitDepth::Eight, "8-bit PNGs only");
        let px = (info.width * info.height) as usize;
        let mut rgba = Vec::with_capacity(px * 4);
        for i in 0..px {
            let (r, g, b, a) = match info.color_type {
                png::ColorType::Rgba => (buf[i * 4], buf[i * 4 + 1], buf[i * 4 + 2], buf[i * 4 + 3]),
                png::ColorType::Rgb => (buf[i * 3], buf[i * 3 + 1], buf[i * 3 + 2], 255),
                t => panic!("unsupported PNG colour type {t:?}"),
            };
            let pm = |c: u8| ((c as u32 * a as u32 + 127) / 255) as u8;
            rgba.extend_from_slice(&[pm(r), pm(g), pm(b), a]);
        }
        let m = engine::model::DeviceModel::from_bezel(info.width, info.height, rgba, [hole[0], hole[1], hole[2], hole[3]], hole[4]).expect("bezel");
        println!("{m:?}");
        cfg.device_model = Some(std::sync::Arc::new(m));
    }
    // PRESET=<name>: a motion preset by name (e.g. spin-reveal, showcase).
    if let Ok(name) = std::env::var("PRESET") {
        cfg.preset = engine::Preset::ALL.into_iter().find(|p| p.name() == name).expect("unknown preset");
    }
    // LENS_BLUR / BLOOM / SCREEN_LIGHT / FOCUS (0..1, focus in device heights) and BG=dark.
    let knob = |k: &str| std::env::var(k).ok().and_then(|v| v.parse::<f32>().ok());
    if let Some(v) = knob("LENS_BLUR") { cfg.style.lens_blur = v; }
    if let Some(v) = knob("FOCUS") { cfg.style.focus_offset = v; }
    if std::env::var("ENV_BG").as_deref() == Ok("1") { cfg.style.env_background = true; }
    if let Some(v) = knob("ENV_CONTRAST") { cfg.style.env_contrast = v; }
    if let Some(v) = knob("ENV_PITCH") { cfg.style.env_pitch_deg = v; }
    if let Some(v) = knob("ENV_INT") { cfg.style.env_intensity = v; }
    if let Some(v) = knob("ENV_YAW") { cfg.style.env_yaw_deg = v; }
    if let Some(v) = knob("REFLECTION") { cfg.style.reflection = v; }
    if let Some(v) = knob("BLOOM") { cfg.style.bloom = v; }
    if let Some(v) = knob("SCREEN_LIGHT") { cfg.style.screen_light = v; }
    if let Some(v) = knob("LIGHT_ANGLE") { cfg.style.light_angle_deg = v; }
    // YAW / PITCH (degrees): turn the device, e.g. YAW=180 for the back. CLAY=1 for the clay look.
    if let Some(v) = knob("YAW") { cfg.style.device_yaw_deg = v; }
    if let Some(v) = knob("PITCH") { cfg.style.device_pitch_deg = v; }
    if let Some(v) = knob("SCALE") { cfg.style.device_scale = v; }
    if std::env::var("CLAY").is_ok() { cfg.style.clay = true; }
    if std::env::var("LID").as_deref() == Ok("0") { cfg.style.lid_intro = false; }
    // KEY_LIGHT=0..1: the laptop's keys lit that brightly, not by how dark the scene is.
    if let Some(v) = knob("KEY_LIGHT") { (cfg.style.key_light, cfg.style.key_light_auto) = (v, false); }
    if std::env::var("SHADOW_BELOW").is_ok() { cfg.style.shadow_below = true; }
    if let Some(v) = knob("SHADOW_DISTANCE") { cfg.style.shadow_distance = v; }
    // DEVICE_X / DEVICE_Y: where the device sits in the frame (for a close-up of one part, with
    // a large SCALE); SHADOW_OPACITY=0 for a backdrop with no shadow on it.
    if let Some(v) = knob("DEVICE_X") { cfg.style.device_x = v; }
    if let Some(v) = knob("DEVICE_Y") { cfg.style.device_y = v; }
    if let Some(v) = knob("SHADOW_OPACITY") { cfg.style.shadow_opacity = v; }
    if let Ok(c) = std::env::var("SHADOW_TINT") {
        let p: Vec<f32> = c.split(',').filter_map(|v| v.parse().ok()).collect();
        if p.len() == 3 { cfg.style.shadow_tinted = true; cfg.style.shadow_tint = [p[0], p[1], p[2]]; }
    }
    if let Some(v) = knob("ROLL") { cfg.style.device_roll_deg = v; }
    // BG=white: a plain white backdrop (for comparing against renders made on one).
    if std::env::var("BG").as_deref() == Ok("white") {
        cfg.bg_top = [1.0; 3];
        cfg.bg_bottom = [1.0; 3];
    }
    if std::env::var("FLAT").is_ok() { cfg.style.flat = true; }
    if let Some(v) = knob("CAM_YAW") { cfg.style.camera_yaw_deg = v; }
    if let Some(v) = knob("CAM_PITCH") { cfg.style.camera_pitch_deg = v; }
    if let Some(v) = knob("CAM_PAN_X") { cfg.style.camera_pan_x = v; }
    if let Some(v) = knob("CAM_PAN_Y") { cfg.style.camera_pan_y = v; }
    if let Some(v) = knob("CAM_DIST") { cfg.style.camera_distance = v; }
    if let Some(v) = knob("CAM_LENS") { cfg.style.camera_lens = v; }
    // LOGO=0: no mark on the back.
    if std::env::var("LOGO").as_deref() == Ok("0") { cfg.style.device_logo = false; }
    // SIZE=max: the larger phone. SIZE=17: iPhone 17, SIZE=air: iPhone Air. SIZE=android: Pixel 10 Pro, SIZE=pixel-xl, SIZE=galaxy. SIZE=laptop: the laptop. SIZE=duo: iPhone Duo.
    if let Ok(band) = std::env::var("WATCH_BAND") {
        use engine::watch::WatchBand::*;
        cfg.style.watch_band = [Automatic, OceanGrey, OceanBlack, OceanKelp, AlpineDesert, AlpineOlive, AlpineBurgundy, TrailBurgundy, TrailUmber, TrailSand, MilaneseNatural, MilaneseBlack]
            .into_iter().find(|b| format!("{b:?}").eq_ignore_ascii_case(&band)).expect("unknown WATCH_BAND");
    }
    match std::env::var("SIZE").as_deref() {
        Ok("max") => cfg.style.device_size = engine::mesh::DeviceSize::ProMax,
        Ok("17") => cfg.style.device_size = engine::mesh::DeviceSize::Iphone17,
        Ok("air") => cfg.style.device_size = engine::mesh::DeviceSize::Air,
        Ok("android") => cfg.style.device_size = engine::mesh::DeviceSize::Android,
        Ok("pixel-xl") => cfg.style.device_size = engine::mesh::DeviceSize::PixelXl,
        Ok("galaxy") => cfg.style.device_size = engine::mesh::DeviceSize::Galaxy,
        Ok("laptop") => cfg.style.device_size = engine::mesh::DeviceSize::Laptop,
        Ok("laptop-16") => cfg.style.device_size = engine::mesh::DeviceSize::Laptop16,
        Ok("laptop-oled") => cfg.style.device_size = engine::mesh::DeviceSize::LaptopOled,
        Ok("laptop-16-oled") => cfg.style.device_size = engine::mesh::DeviceSize::Laptop16Oled,
        Ok("duo") => cfg.style.device_size = engine::mesh::DeviceSize::Duo,
        Ok("watch") => cfg.style.device_size = engine::mesh::DeviceSize::Watch,
        Ok("watch-ultra") => cfg.style.device_size = engine::mesh::DeviceSize::WatchUltra,
        Ok("watch-ultra-4") => cfg.style.device_size = engine::mesh::DeviceSize::WatchUltra4,
        Ok("monitor") => cfg.style.device_size = engine::mesh::DeviceSize::Monitor,
        Ok("monitor-xdr") => cfg.style.device_size = engine::mesh::DeviceSize::MonitorXdr,
        Ok("imac") => cfg.style.device_size = engine::mesh::DeviceSize::Imac,
        _ => {}
    }
    // MEASURED_MODEL=<file.bclm>: SIZE drawn from a measured model (Apple's own).
    if let Ok(path) = std::env::var("MEASURED_MODEL") {
        let bytes = std::fs::read(&path).expect("measured model");
        engine::measured::register(cfg.style.device_size, &bytes).expect("measured model");
    }
    match std::env::var("STAGE").as_deref() {
        Ok("concrete") => cfg.style.stage = engine::Stage::Concrete,
        Ok("walnut") => cfg.style.stage = engine::Stage::Walnut,
        Ok("oak") => cfg.style.stage = engine::Stage::Oak,
        Ok("obsidian") => cfg.style.stage = engine::Stage::Obsidian,
        Ok("loft") => cfg.style.stage = engine::Stage::Loft,
        Ok("midnight") => cfg.style.stage = engine::Stage::Midnight,
        _ => {}
    }
    if let Some(v) = knob("GRAIN") { cfg.style.bg_grain = v; }
    if let Some(v) = knob("BLOOM") { cfg.style.bloom = v; }
    if let Some(v) = knob("BLUR") { cfg.style.lens_blur = v; }
    if std::env::var("PROPS").as_deref() == Ok("0") { cfg.style.stage_props = false; }
    if let Ok(m) = std::env::var("PROP_MASK") {
        if let Ok(v) = m.parse::<u32>() { cfg.style.stage_prop_mask = v; }
    }
    match std::env::var("MOOD").as_deref() {
        Ok("daylight") => cfg.style.stage_mood = engine::StageMood::Daylight,
        Ok("golden") => cfg.style.stage_mood = engine::StageMood::GoldenHour,
        Ok("night") => cfg.style.stage_mood = engine::StageMood::Night,
        _ => {}
    }
    if let Ok(p) = std::env::var("POSE") {
        if let Some(pose) = engine::DuoPose::from_name(&p) {
            cfg.style.duo_pose = pose;
            cfg.style.duo_fold_deg = pose.default_fold_deg();
        }
    }
    if let Some(v) = knob("FOLD") { cfg.style.duo_fold_deg = v; }
    if std::env::var("HINGE_SHADE").as_deref() == Ok("1") { cfg.style.duo_hinge_shade = true; }
    // COLOR=silver|black|burgundy|glacier|blue|orange|green|pink|yellow|purple: the procedural phone's colour.
    if let Ok(c) = std::env::var("COLOR") {
        use engine::mesh::DeviceColor::*;
        cfg.style.device_color = match c.as_str() {
            "black" => Black,
            "burgundy" => Burgundy,
            "glacier" => Glacier,
            "blue" => Blue,
            "orange" => Orange,
            "lavender" => Lavender,
            "sage" => Sage,
            "mist-blue" => MistBlue,
            "white" => White,
            "sky-blue" => SkyBlue,
            "light-gold" => LightGold,
            "cloud-white" => CloudWhite,
            "space-black" => SpaceBlack,
            "green" => Green,
            "pink" => Pink,
            "yellow" => Yellow,
            "purple" => Purple,
            "pink-gold" => PinkGold,
            "obsidian" => Obsidian,
            "porcelain" => Porcelain,
            "moonstone" => Moonstone,
            "jade" => Jade,
            "cobalt-violet" => CobaltViolet,
            "silver-shadow" => SilverShadow,
            "night-sky" => NightSky,
            "star-white" => StarWhite,
            "jet-black" => JetBlack,
            "space-gray" => SpaceGray,
            "rose-gold" => RoseGold,
            "natural-titanium" => NaturalTitanium,
            "black-titanium" => BlackTitanium,
            _ => Silver,
        };
    }
    // BG_RGB=r,g,b (0..255): a plain backdrop of that colour, e.g. 232,232,234 to match a
    // reference render made on one.
    if let Ok(c) = std::env::var("BG_RGB") {
        let p: Vec<f32> = c.split(',').filter_map(|v| v.trim().parse::<f32>().ok()).map(|v| v / 255.0).collect();
        if p.len() == 3 { cfg.bg_top = [p[0], p[1], p[2]]; cfg.bg_bottom = [p[0], p[1], p[2]]; }
    }
    if std::env::var("BG").as_deref() == Ok("dark") {
        cfg.bg_top = [0.06, 0.06, 0.08];
        cfg.bg_bottom = [0.01, 0.01, 0.015];
        cfg.style.studio = engine::envmap::Studio::Rim;
    }
    if std::env::var("BG").as_deref() == Ok("neutral") {
        cfg.bg_top = [0.16, 0.17, 0.19];
        cfg.bg_bottom = [0.035, 0.04, 0.05];
    }
    if let Ok(studio) = std::env::var("STUDIO") {
        use engine::envmap::Studio;
        cfg.style.studio = match studio.as_str() {
            "soft" => Studio::Soft, "strips" => Studio::Strips, "ring" => Studio::Ring,
            "rim" => Studio::Rim, "bright" => Studio::Bright, "halo" => Studio::Halo, _ => panic!("unknown STUDIO"),
        };
    }
    // REAL_SHADOWS=1: shadows cast by the devices themselves.
    if std::env::var("REAL_SHADOWS").is_ok() { cfg.style.real_shadows = true; }
    if let Some(v) = knob("ROOM") { cfg.style.room_light = v; }
    // LIGHTS="yaw=-40 pitch=40 color=1,0.7,0.4 pattern=blinds;yaw=…": lights set up by hand, up to five.
    if let Ok(list) = std::env::var("LIGHTS") {
        use engine::LightPattern::*;
        for (l, text) in cfg.style.lights.iter_mut().zip(list.split(';')) {
            l.on = true;
            for (key, value) in text.split_whitespace().filter_map(|kv| kv.split_once('=')) {
                let n: Vec<f32> = value.split(',').filter_map(|v| v.parse().ok()).collect();
                match key {
                    "yaw" => l.yaw_deg = n[0],
                    "pitch" => l.pitch_deg = n[0],
                    "distance" => l.distance = n[0],
                    "size" => l.size = n[0],
                    "spread" => l.spread_deg = n[0],
                    "edge" => l.edge = n[0],
                    "intensity" => l.intensity = n[0],
                    "shadow" => l.shadow = n[0],
                    "color" => l.color = [n[0], n[1], n[2]],
                    "aim" => l.aim = [n[0], n[1]],
                    "pattern" => l.pattern = match value { "blinds" => Blinds, "window" => Window, "palm" => Palm, "branches" => Branches, "water" => Water, _ => None },
                    "scale" => l.pattern_size = n[0],
                    "turn" => l.pattern_angle_deg = n[0],
                    "soft" => l.pattern_soft = n[0],
                    "speed" => l.pattern_speed = n[0],
                    _ => panic!("unknown light setting {key}"),
                }
            }
        }
    }
    let mut engine = Engine::new(cfg).expect("engine");
    // TAP=t,x,y[;t,x,y…]: touches of 0.12 s at those times and places (across, down the screen).
    if let Ok(list) = std::env::var("TAP") {
        let tracks = list
            .split(';')
            .filter_map(|one| {
                let n: Vec<f32> = one.split(',').filter_map(|v| v.parse().ok()).collect();
                (n.len() == 3).then(|| engine::TouchTrack {
                    points: vec![engine::TouchPoint { t: n[0], x: n[1], y: n[2] }, engine::TouchPoint { t: n[0] + 0.12, x: n[1], y: n[2] }],
                })
            })
            .collect();
        engine.set_touches(tracks, 0.0, 0.03);
    }
    // CURSOR=t,x,y[;t,x,y…]: a Mac recording's pointer, at those places at those times.
    if let Ok(list) = std::env::var("CURSOR") {
        let points = list.split(';').filter_map(|one| {
            let n: Vec<f32> = one.split(',').filter_map(|v| v.parse().ok()).collect();
            (n.len() == 3).then(|| engine::TouchPoint { t: n[0], x: n[1], y: n[2] })
        }).collect();
        engine.set_pointer(Some(engine::TouchTrack { points }), 0.03);
    }
    // TYPE=<start>,<characters a second>,<text>: what the hands type (with KEYBOARD=keyboard.txt).
    if let Ok(typed) = std::env::var("TYPE") {
        let mut parts = typed.splitn(3, ',');
        let mut number = || parts.next().and_then(|v| v.parse::<f64>().ok()).expect("TYPE");
        let (start, rate) = (number(), number());
        let keys: Vec<_> = parts.next().unwrap_or("").chars().enumerate().map(|(i, key)| engine::type_hand::TypedKey { t: start + i as f64 / rate, key, held: 0 }).collect();
        engine.set_typing(&keys);
    }
    // SCROLL=t,x,y[;…]: how far the fingers have scrolled by those times, in screens.
    if let Ok(list) = std::env::var("SCROLL") {
        let points = list.split(';').filter_map(|one| {
            let n: Vec<f32> = one.split(',').filter_map(|v| v.parse().ok()).collect();
            (n.len() == 3).then(|| engine::TouchPoint { t: n[0], x: n[1], y: n[2] })
        }).collect();
        engine.set_scroll(Some(engine::TouchTrack { points }));
    }
    // HAND=<folder>: a hand round the device, from hand_r.glb, hand_light.png, hand_detail.png and GRIP=<file>
    // (default grip.txt) in that folder, as tools/hands writes them. HAND_LEFT=1 for the left hand.
    if let Ok(dir) = std::env::var("HAND") {
        let dir = std::path::PathBuf::from(dir);
        let model = engine::hand::HandModel::load(&dir.join("hand_r.glb")).expect("hand model");
        println!("{model:?}");
        let grip_file = std::env::var("GRIP").unwrap_or_else(|_| "grip.txt".into());
        let grip = engine::hand::Grip::parse(&std::fs::read_to_string(dir.join(grip_file)).expect("grip")).expect("grip");
        let skin = std::env::var("SKIN").unwrap_or_else(|_| "hand_light.png".into());
        let read = |name: &str| engine::hand::picture(&dir, name).expect(name);
        let (rgba, width, height_px) = read(&skin);
        let (detail, ..) = read("hand_detail.png");
        // POINTER=1: a second hand (pointer.txt) presses what the thumb can't reach; POINTER=only: no hand holds.
        let pointer = std::env::var("POINTER").ok();
        let left = std::env::var("HAND_LEFT").is_ok();
        let height = grip.device_height;
        engine.set_hand(Some(engine::HandSetup {
            model: std::sync::Arc::new(model),
            hold: (pointer.as_deref() != Some("only")).then_some((grip, left)),
            hold_tall: std::fs::read_to_string(dir.join("duo_tall.txt")).ok().map(|text| engine::hand::Grip::parse(&text).expect("duo_tall")),
            both: std::env::var("BOTH").is_ok(),
            thumb: std::env::var("THUMB").as_deref() != Ok("0"),
            pointer: pointer.map(|_| (engine::hand::Pointer::parse(&std::fs::read_to_string(dir.join(std::env::var("POINTER_FILE").unwrap_or_else(|_| "pointer.txt".into()))).expect("pointer")).expect("pointer"), !left)),
            // TRACKPAD=<file>: a laptop's hand works its trackpad too (trackpad.txt).
            trackpad: std::env::var("TRACKPAD").ok().map(|f| engine::hand::Pointer::parse(&std::fs::read_to_string(dir.join(f)).expect("trackpad")).expect("trackpad")),
            keyboard: std::env::var("KEYBOARD").ok().map(|f| engine::hand::Pointer::parse(&std::fs::read_to_string(dir.join(f)).expect("keyboard")).expect("keyboard")),
            // TOUCH=pointer.txt: it touches the laptop's screen (TAP) instead.
            touch: std::env::var("TOUCH").ok().map(|f| engine::hand::Pointer::parse(&std::fs::read_to_string(dir.join(f)).expect("touch")).expect("touch")),
            device_height: height,
            skin_rgba: &rgba,
            detail_rgba: &detail,
            skin_width: width,
            skin_height: height_px,
        }));
    }
    // HAND_SPANS="2,8;12,20": the times the hands are in the picture for.
    if let Ok(spans) = std::env::var("HAND_SPANS") {
        engine.set_hand_spans(spans.split(';').filter_map(|s| s.split_once(',')).map(|(a, b)| [a.trim().parse().expect("span"), b.trim().parse().expect("span")]).collect());
    }
    let ecosystem = std::env::var("ECOSYSTEM").as_deref() == Ok("1");
    if ecosystem {
        engine.set_primary_placement(engine::PrimaryPlacement { pos_x: -0.15, pos_y: 0.0, pos_z: 0.0, scale: 1.0 });
        let phone = engine::ExtraDeviceConfig {
            screen_aspect: 1206.0 / 2622.0,
            input_quarter_turns: 0,
            crop: [0.0, 0.0, 1.0, 1.0],
            start: 0.0,
            end: 10.0,
            pos_x: 0.80,
            pos_y: 0.264,
            pos_z: 0.14,
            scale: 0.56,
            yaw_deg: -18.0,
            pitch_deg: 0.0,
            roll_deg: 0.0,
            device_model: None,
            device_color: engine::mesh::DeviceColor::Burgundy,
            device_size: engine::mesh::DeviceSize::ProMax,
            watch_band: Default::default(),
            device_logo: true,
            flat: false,
            screen_only: false,
            screen_corner: 0.0,
            clay: false,
            clay_color: [0.9; 3],
            custom_finish: false,
            custom_finish_color: [0.54, 0.545, 0.56],
            hide_notch: false,
            corner_radius: 0.5,
            linked: true,
            preset: engine::Preset::Static,
            motion_speed: 1.0,
            motion_bounce: 1.0,
            enter: None,
            leave: None,
            rotation_markers: vec![],
            censors: vec![],
            touches: vec![],
            touch_offset: 0.0,
            indicator_radius: 0.0,
            ripple_size: 0.0,
            ripple_color: [1.0; 3],
            ripple_auto_color: false,
            hide_indicators: false,
            device_moves: vec![],
            face_cam: None,
            motion_start: None,
        };
        engine.set_extra_devices(vec![phone]);
    }
    // TRANSITION=slide|flip|tumble|drop|push: a 1 s transition at a cut at t = 2.
    let mut times = vec![0.0, 0.3, 0.5, 0.8, 1.5, 4.0];
    if let Ok(list) = std::env::var("TIMES") {
        times = list.split(',').filter_map(|v| v.parse().ok()).collect();
    }
    if let Ok(k) = std::env::var("TRANSITION") {
        use engine::TransitionKind::*;
        let kind = match k.as_str() { "flip" => Flip, "tumble" => Tumble, "drop" => Drop, "push" => Push, _ => Slide };
        engine.set_transitions(vec![engine::DeviceTransition { at: 2.0, kind, duration: 1.0 }]);
        times = vec![1.6, 1.8, 1.95, 2.05, 2.2, 2.45];
    }
    if std::env::var("FOLD_DEMO").is_ok() {
        use engine::{DuoPose, FoldMarker};
        let poses = [DuoPose::Book, DuoPose::Closed, DuoPose::Open, DuoPose::Tabletop, DuoPose::Tent, DuoPose::Open];
        engine.set_fold_markers(poses.into_iter().enumerate().map(|(i, pose)| FoldMarker {
            at: 0.5 + i as f64 * 1.5, pose, fold_deg: pose.default_fold_deg(), duration: 1.2, turned: false,
        }).collect());
        times = (0..240).map(|i| i as f64 / 24.0).collect();
    }
    // LID_KEYS=at:degrees:seconds,...: a laptop's lid keys (0 shut, 92 at rest).
    if let Ok(list) = std::env::var("LID_KEYS") {
        engine.set_fold_markers(list.split(',').filter_map(|k| {
            let v: Vec<f64> = k.split(':').filter_map(|n| n.parse().ok()).collect();
            (v.len() == 3).then(|| engine::FoldMarker { at: v[0], pose: engine::DuoPose::Open, fold_deg: v[1] as f32, duration: v[2], turned: false })
        }).collect());
    }
    // CUT_DEMO=1: a director-style cut (two keyframes a 60 fps frame apart) from wide to a close-up
    // at t = 2, with frames either side of it (use with MOTION_BLUR=1).
    if std::env::var("CUT_DEMO").is_ok() {
        use engine::camera::{CameraKey, CameraMove, Ease, MoveKind};
        let k = |t: f64, zoom: f32, yaw: f32| CameraKey { t, yaw, pitch: 0.0, roll: 0.0, zoom, pan: [0.0, 0.3 * (zoom - 1.0)], lens: 50.0, focus: 0.0, blur: 0.0, ease: Ease::Linear, mask: engine::camera::ALL_CHANNELS };
        engine.set_camera_moves(vec![CameraMove {
            kind: MoveKind::Keyframes, start: 0.0, end: 4.0, amount: 1.0, rect: [0.0; 4],
            keys: vec![k(0.0, 1.0, 0.2), k(2.0 - 1.0 / 60.0, 1.0, 0.2), k(2.0, 2.5, -0.3), k(4.0, 2.5, -0.3)],
            hold: true, blend: 0.0, blend_out: None,
        }]);
        times = vec![1.97, 1.983, 1.99, 2.0, 2.01, 2.017];
    }
    // BAKED=<pack folder>: a baked room (stagebake/) in place of the procedural desk.
    if let Ok(dir) = std::env::var("BAKED") {
        // NO_ROOM_LIGHT=1 keeps the studio's light on the device, to compare.
        let height = engine.config().height;
        let mut room = engine::baked::load(std::path::Path::new(&dir), height).unwrap();
        if std::env::var("NO_ROOM_LIGHT").is_ok() { room.env = None; }
        engine.set_baked_stage(Some(room));
    }
    let input = engine.texture_from_rgba(sw, sh, &img);
    let view = input.create_view(&Default::default());
    // BENCH=frames: how long that many frames take, a 60th of a second apart from the first of
    // TIMES, in place of writing any (MOTION_BLUR=1 as an export's; reading each back is counted).
    if let Some(n) = std::env::var("BENCH").ok().and_then(|v| v.parse::<u32>().ok()) {
        let blurred = std::env::var("MOTION_BLUR").is_ok();
        let frame = |i: u32| {
            let t = times[0] + i as f64 / 60.0;
            if blurred { engine.render_to_rgba_blurred(t, 1.0 / 60.0, 8, &view) } else { engine.render_to_rgba(t, &view) }
        };
        (0..5).for_each(|i| drop(frame(i)));
        let mut took: Vec<f64> = (0..n).map(|i| {
            let started = std::time::Instant::now();
            drop(frame(i));
            started.elapsed().as_secs_f64() * 1000.0
        }).collect();
        took.sort_by(f64::total_cmp);
        println!("{:.2} ms a frame (the middle one; the fastest {:.2})", took[took.len() / 2], took[0]);
        return;
    }
    for t in times {
        // MOTION_BLUR=1: 30 fps frames with the default 180 degree shutter.
        let px = if ecosystem {
            engine.render_to_rgba_multi(t, &view, &[Some(&view)])
        } else if std::env::var("MOTION_BLUR").is_ok() {
            engine.render_to_rgba_blurred(t, 1.0 / 30.0, std::env::var("MB_SAMPLES").ok().and_then(|v| v.parse().ok()).unwrap_or(32), &view)
        } else {
            engine.render_to_rgba(t, &view)
        };
        let path = out.join(format!("still_t{t:.2}.png"));
        let file = std::fs::File::create(&path).unwrap();
        let mut enc = png::Encoder::new(std::io::BufWriter::new(file), w, h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        enc.write_header().unwrap().write_image_data(&px).unwrap();
        println!("{}", path.display());
    }
}
