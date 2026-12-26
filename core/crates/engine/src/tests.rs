#[test]
fn duo_glass_reflects_the_other_panel_only_while_folded_and_uncensored() {
    use crate::*;

    let mut cfg = EngineConfig::new(400, 300, duo::INNER_ASPECT);
    cfg.preset = Preset::Static;
    cfg.msaa = 1;
    cfg.style.device_size = mesh::DeviceSize::Duo;
    cfg.style.duo_pose = DuoPose::Book;
    cfg.style.duo_fold_deg = 90.0;
    cfg.style.device_yaw_deg = 14.0;
    let Ok(mut engine) = Engine::new(cfg) else { return };
    engine.set_censors(vec![Censor { rect: [0.5, 0.0, 0.5, 1.0], start: 2.0, end: 3.0 }]);
    // Keep the left OLED black. Only light reflected from the right can
    // turn it red. Swap frames at the same time to catch stale soft copies.
    let black = [0, 0, 0, 255].repeat(256 * 180);
    let mut split = black.clone();
    for row in split.chunks_exact_mut(256 * 4) {
        for pixel in row[128 * 4..].chunks_exact_mut(4) { pixel[0] = 255; }
    }
    let input = |pixels: &[u8]| engine.texture_from_rgba(256, 180, pixels).create_view(&Default::default());
    let (dark, bright) = (input(&black), input(&split));
    let reflected = |engine: &Engine, t| {
        let a = engine.render_to_rgba(t, &dark);
        let b = engine.render_to_rgba(t, &bright);
        a.chunks_exact(4).zip(b.chunks_exact(4)).enumerate()
            .filter(|(i, (a, b))| i % 400 < 150 && b[0].saturating_sub(a[0]) > 30)
            .count()
    };
    assert!(reflected(&engine, 1.0) > 250);
    assert_eq!(reflected(&engine, 2.5), 0);
    let mut style = engine.cfg.style.clone();
    style.duo_fold_deg = 180.0;
    engine.set_style(style);
    assert_eq!(reflected(&engine, 1.0), 0);
}

#[cfg(test)]
mod fit_crop_tests {
    use crate::*;

    fn model(screen_aspect: f32) -> model::DeviceModel {
        let empty = || mesh::Mesh { vertices: Vec::new(), indices: Vec::new() };
        model::DeviceModel {
            body: empty(),
            screen: empty(),
            dims: mesh::PhoneDims::for_screen_aspect(screen_aspect, 0.4, false),
            screen_aspect,
            picture: None,
        }
    }

    #[test]
    fn wider_video_is_cropped_at_the_sides() {
        // 9:16 video on a 1:2 screen: keep the middle 8/9 of the width.
        let (c, a) = fit_crop([0.0, 0.0, 1.0, 1.0], 0.5625, Some(&model(0.5)));
        assert!((a - 0.5).abs() < 1e-6);
        assert!((c[2] - 0.5 / 0.5625).abs() < 1e-5 && (c[0] - (1.0 - c[2]) / 2.0).abs() < 1e-5);
        assert_eq!((c[1], c[3]), (0.0, 1.0));
    }

    #[test]
    fn taller_video_is_cropped_top_and_bottom_within_the_users_crop() {
        // An existing crop (status bar off) is narrowed about its own centre.
        let (c, a) = fit_crop([0.0, 0.1, 1.0, 0.9], 0.4, Some(&model(0.5)));
        assert!((a - 0.5).abs() < 1e-6);
        assert!((c[3] - 0.9 * 0.8).abs() < 1e-5);
        assert!((c[1] - (0.1 + 0.9 * 0.1)).abs() < 1e-5);
    }

    #[test]
    fn procedural_phone_keeps_the_crop() {
        assert_eq!(fit_crop([0.1, 0.2, 0.5, 0.6], 0.7, None), ([0.1, 0.2, 0.5, 0.6], 0.7));
    }
}

#[cfg(test)]
mod bake_tests {
    use crate::*;

    /// The device's placement as `globals_at` builds it from the preset pose and a device move.
    fn placement(p: motion::Pose, dm: &camera::CameraOffset, st: &Style, dh: f32) -> Mat4 {
        Mat4::from_translation(Vec3::new(p.x + dm.pan[0] * dh, p.y - dm.pan[1] * dh, p.z + dm.lens.max(1e-3).ln() * dh))
            * Mat4::from_rotation_y(dm.yaw)
            * Mat4::from_rotation_x(-dm.pitch)
            * Mat4::from_rotation_z(-dm.roll)
            * Mat4::from_rotation_y(st.device_yaw_deg.to_radians())
            * Mat4::from_rotation_x(-st.device_pitch_deg.to_radians())
            * Mat4::from_rotation_z(-st.device_roll_deg.to_radians())
            * Mat4::from_rotation_y(p.yaw)
            * Mat4::from_rotation_x(p.pitch)
            * Mat4::from_rotation_z(p.roll)
    }

    #[test]
    fn baked_motion_matches_every_preset() {
        let rest = motion::Pose { x: 0.0, y: 0.0, z: 0.0, pitch: 0.0, yaw: 0.0, roll: 0.0 };
        let none = camera::CameraOffset { dist_scale: 1.0, lens: 1.0, ..Default::default() };
        let mut tilted = Style::default();
        tilted.device_yaw_deg = 20.0;
        tilted.device_pitch_deg = -8.0;
        tilted.motion_speed = 1.3;
        tilted.motion_delay = 0.4;
        for st in [Style::default(), tilted] {
            for preset in Preset::ALL {
                let (half_h, length) = (1.0, 8.0);
                let mv = bake_preset(preset, &st, half_h, length);
                assert!(mv.keys.len() <= 30, "{}: {} keys", preset.name(), mv.keys.len());
                let mut worst = 0.0f32;
                for i in 0..=(length * 30.0) as usize {
                    let t = i as f64 / 30.0;
                    let p = preset.pose_tuned((t - st.motion_delay as f64).max(0.0), st.motion_speed as f64, st.motion_bounce as f64);
                    let a = placement(p, &none, &st, 2.0 * half_h);
                    let b = placement(rest, &camera::offset_at(std::slice::from_ref(&mv), t), &st, 2.0 * half_h);
                    // Compare where the device's corners and centre land (world units; the device is 2 tall).
                    for c in [Vec3::ZERO, Vec3::new(0.5, 1.0, 0.0), Vec3::new(-0.5, -1.0, 0.0), Vec3::new(0.5, -1.0, 0.0)] {
                        worst = worst.max((a.transform_point3(c) - b.transform_point3(c)).length());
                    }
                }
                // Idle presets keep drifting after `length`; the baked move holds, so only compare up to it.
                assert!(worst < 0.04, "{} (style yaw {}): off by {worst}", preset.name(), st.device_yaw_deg);
            }
        }
    }
}

#[cfg(test)]
mod multi_device_tests {
    use crate::*;

    #[test]
    fn rotation_markers_smoothly_interpolate_and_hold() {
        let markers = vec![
            RotationMarker { at: 2.0, angle_deg: 90.0, duration: 1.0, rotate_content: true },
            RotationMarker { at: 5.0, angle_deg: 0.0, duration: 0.5, rotate_content: false },
        ];
        assert_eq!(rotation_at(&markers, 1.0), (0.0, 0));
        let (mid_rad, mid_turns) = rotation_at(&markers, 2.5);
        assert!(mid_rad.to_degrees() > 20.0 && mid_rad.to_degrees() < 95.0);
        assert_eq!(mid_turns, 3); // -90 deg mod 360 = 270 deg = 3 quarter turns
        let (held_rad, held_turns) = rotation_at(&markers, 4.0);
        assert!((held_rad.to_degrees() - 90.0).abs() < 1e-4);
        assert_eq!(held_turns, 3);
        let (back_rad, back_turns) = rotation_at(&markers, 6.0);
        assert!(back_rad.abs() < 1e-4);
        assert_eq!(back_turns, 0);
    }

    /// Floating at 90% in 16:9 (with a reflection or without), the device's top stays
    /// `EDGE_ROOM` clear of the frame's; a still device and a push are framed as they were.
    #[test]
    fn a_swaying_device_keeps_clear_of_the_frames_top() {
        for &reflection in &[0.0f32, 0.7] {
            let mut cfg = EngineConfig::new(1920, 1080, 0.46);
            cfg.msaa = 1;
            cfg.preset = Preset::Float;
            let Ok(mut engine) = Engine::new(cfg) else { return };
            let mut style = engine.cfg.style.clone();
            style.device_scale = 0.9;
            style.reflection = reflection;
            engine.set_style(style);
            let top = (60..300)
                .filter_map(|i| engine.device_outline(i as f64 * 0.05, 16.0 / 9.0))
                .map(|o| o.iter().map(|p| p[1]).fold(f32::MAX, f32::min))
                .fold(f32::MAX, f32::min);
            assert!(top >= EDGE_ROOM - 0.004, "reflection {reflection}: the top reaches {top}");
            let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
            for preset in [Preset::Static, Preset::PushCenter] {
                engine.cfg.preset = preset;
                let (dist, lift) = engine.size_framing_for(16.0 / 9.0);
                assert_eq!(engine.motion_headroom(dist, lift, tan_half), 1.0, "{}", preset.name());
            }
        }
    }

    /// How far each motion's sway makes the camera stand back (a diagnostic: run with
    /// `--ignored --nocapture`).
    #[test]
    #[ignore]
    fn motion_headroom_by_preset() {
        for &(w, h) in &[(1920u32, 1080u32), (1080, 1920)] {
            for &reflection in &[0.0f32, 0.7] {
                let mut cfg = EngineConfig::new(w, h, 0.46);
                cfg.msaa = 1;
                let Ok(mut engine) = Engine::new(cfg) else { return };
                let mut style = engine.cfg.style.clone();
                style.device_scale = 0.9;
                style.reflection = reflection;
                engine.set_style(style);
                let aspect = w as f32 / h as f32;
                let mut line = format!("{w}x{h} reflection {reflection}:");
                for preset in Preset::ALL {
                    engine.cfg.preset = preset;
                    let (dist, lift) = engine.size_framing_for(aspect);
                    let k = engine.motion_headroom(dist, lift, (FOV_Y_DEG.to_radians() * 0.5).tan());
                    let z = (0..=120).map(|i| preset.pose_tuned(3.0 + i as f64 * 0.1, 1.0, 0.5).z as f64).sum::<f64>() / 121.0;
                    line += &format!(" {}={k:.3}(z{z:.2})", preset.name());
                }
                println!("{line}");
            }
        }
    }

    /// The outline in the renderer's own shape is where its points land; in another shape the
    /// device is framed for that shape (a tall frame shows it larger, as a share of the width).
    #[test]
    fn device_outline_frames_the_device_in_any_shape() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(engine) = Engine::new(cfg) else { return };
        let own = engine.device_outline(1.0, 320.0 / 180.0).expect("outline");
        let top_left = engine.frame_point(1.0, 0.0, 0.0).expect("corner");
        assert!((own[0][0] - top_left[0]).abs() < 1e-4 && (own[0][1] - top_left[1]).abs() < 1e-4, "{own:?} vs {top_left:?}");
        // The body is round the screen.
        assert!(own[4][0] < own[0][0] && own[4][1] < own[0][1] && own[6][0] > own[2][0] && own[6][1] > own[2][1], "{own:?}");
        let tall = engine.device_outline(1.0, 9.0 / 16.0).expect("tall outline");
        let width = |o: &[[f32; 2]; 8]| o[5][0] - o[4][0];
        assert!(width(&tall) > 2.0 * width(&own), "wide {} tall {}", width(&own), width(&tall));
        assert!(engine.device_outline(1.0, 0.0).is_none());
    }

    /// A gap on the main track takes the device out of the frame for its time only.
    #[test]
    fn primary_hidden_ranges_take_the_device_out() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        engine.set_primary_hidden(vec![(2.0, 3.0), (f64::NAN, 4.0), (5.0, 5.0)]);
        assert!(engine.primary_visible(1.99));
        assert!(!engine.primary_visible(2.0) && !engine.primary_visible(2.9));
        assert!(engine.primary_visible(3.0));
        assert!(engine.primary_visible(5.0), "empty and broken ranges are dropped");
        assert!(engine.device_outline(2.5, 320.0 / 180.0).is_none());
        engine.set_primary_hidden(Vec::new());
        assert!(engine.primary_visible(2.5));
    }

    /// A device out of the frame takes its glow with it: no outline of light left where it was.
    #[test]
    fn a_hidden_device_has_no_glow() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        cfg.style.glow = 0.8;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        engine.set_primary_hidden(vec![(2.0, 3.0)]);
        assert!((engine.globals_at(1.0).device_glow[3] - 0.8).abs() < 1e-6);
        assert_eq!(engine.globals_at(2.5).device_glow[3], 0.0);
        assert!((engine.globals_at(3.5).device_glow[3] - 0.8).abs() < 1e-6);
    }

    #[test]
    fn multi_device_renders_both_devices_and_projects_points() {
        let mut cfg = EngineConfig::new(320, 180, 0.5);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        engine.set_primary_placement(PrimaryPlacement { pos_x: -0.6, pos_y: 0.0, pos_z: 0.0, scale: 0.9 });
        engine.set_extra_devices(vec![ExtraDeviceConfig {
            screen_aspect: 0.75, // tablet alongside phone
            input_quarter_turns: 0,
            crop: [0.0, 0.0, 1.0, 1.0],
            start: 0.0,
            end: 5.0,
            pos_x: 0.65,
            pos_y: 0.0,
            pos_z: -0.1,
            scale: 0.9,
            yaw_deg: -15.0,
            pitch_deg: 0.0,
            roll_deg: 0.0,
            device_model: None,
            device_color: mesh::DeviceColor::Black,
            device_size: mesh::DeviceSize::Pro, watch_band: Default::default(),
            device_logo: false,
            flat: false,
            screen_only: false,
            screen_corner: 0.02,
            clay: false,
            clay_color: [0.9, 0.9, 0.9],
            custom_finish: false,
            custom_finish_color: [0.54, 0.545, 0.56],
            hide_notch: false,
            corner_radius: 0.65,
            linked: true,
            preset: Preset::Static,
            motion_speed: 1.0,
            motion_bounce: 0.5,
            enter: None,
            leave: None,
            rotation_markers: Vec::new(),
            censors: Vec::new(),
            touches: Vec::new(),
            touch_offset: 0.0,
            indicator_radius: 0.03,
            ripple_size: 0.0,
            ripple_color: [1.0, 1.0, 1.0],
            ripple_auto_color: true,
            hide_indicators: false,
            device_moves: Vec::new(),
            face_cam: None,
            motion_start: None,
        }]);
        // The shadow on the floor is under what the two of them stand on.
        let floor = engine.group_floor().expect("a pair has a floor of its own");
        assert!((engine.shadow_planes().1 - (floor - FLOOR_GAP - 0.12)).abs() < 1e-5);
        let p0 = engine.frame_point(1.0, 0.5, 0.5).expect("primary center");
        let p1 = engine.extra_frame_point(0, 1.0, 0.5, 0.5).expect("extra center");
        assert!(p0[0] < 0.45 && p1[0] > 0.55, "expected side-by-side centers, got {p0:?} and {p1:?}");
        // Hit-testing back on the extra device's center lands near (0.5, 0.5).
        let hit = engine.extra_screen_point(0, 1.0, p1[0], p1[1]).expect("hit extra");
        assert!((hit[0] - 0.5).abs() < 0.05 && (hit[1] - 0.5).abs() < 0.05, "hit {hit:?}");
        // Rendering with two solid textures completes without GPU errors.
        let red = engine.texture_from_rgba(16, 32, &[220, 40, 40, 255].repeat(16 * 32));
        let blue = engine.texture_from_rgba(24, 32, &[40, 100, 240, 255].repeat(24 * 32));
        let out = engine.device().create_texture(&wgpu::TextureDescriptor {
            label: Some("multi out"),
            size: wgpu::Extent3d { width: 320, height: 180, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Bgra8UnormSrgb,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
            view_formats: &[],
        });
        let rv = red.create_view(&Default::default());
        let bv = blue.create_view(&Default::default());
        let ov = out.create_view(&Default::default());
        let idx = engine.render_multi(1.0, 0.0, 1, &rv, &[Some(&bv)], None, &ov);
        engine.wait(idx);
    }

    #[test]
    fn a_highlight_fades_in_settling_onto_its_control_and_out() {
        let h = Highlight { rect: [0.2, 0.3, 0.4, 0.1], start: 1.0, end: 3.0, color: [1.0, 0.5, 0.0], width: 0.01, pad: 0.01, radius: 0.01, dim: 0.5 };
        assert!(h.state_at(0.9).is_none() && h.state_at(3.0).is_none());
        let (o0, room0) = h.state_at(1.05).expect("arriving");
        let (o1, room1) = h.state_at(2.0).expect("on");
        let (o2, _) = h.state_at(2.95).expect("leaving");
        assert!(o0 < 0.6 && room0 > 0.01, "{o0} {room0}");
        assert!((o1 - 1.0).abs() < 1e-4 && room1 < 1e-4, "{o1} {room1}");
        assert!(o2 < 0.6, "{o2}");
    }

    /// A highlight outlines its control on the screen and dims the rest; a layer pinned to a
    /// screen point is drawn where the device puts that point.
    #[test]
    fn highlights_and_pinned_layers_follow_the_screen() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let grey = engine.texture_from_rgba(46, 100, &[128, 128, 128, 255].repeat(46 * 100));
        let input = grey.create_view(&Default::default());
        let pixel = |rgba: &[u8], p: [f32; 2]| {
            let (x, y) = ((p[0] * 320.0) as usize, (p[1] * 180.0) as usize);
            let i = (y * 320 + x) * 4;
            [rgba[i] as i32, rgba[i + 1] as i32, rgba[i + 2] as i32]
        };
        let plain = engine.render_to_rgba(2.0, &input);
        engine.set_highlights(vec![Highlight {
            rect: [0.25, 0.4, 0.5, 0.2],
            start: 0.0,
            end: 10.0,
            color: [1.0, 0.0, 0.0],
            width: 0.02,
            pad: 0.0,
            radius: 0.0,
            dim: 0.6,
        }]);
        let lit = engine.render_to_rgba(2.0, &input);
        // Outside the control, the screen is dimmed; inside it, not.
        let away = engine.frame_point(2.0, 0.5, 0.12).expect("away");
        let inside = engine.frame_point(2.0, 0.5, 0.5).expect("inside");
        assert!(pixel(&lit, away)[1] < pixel(&plain, away)[1] - 20, "{:?} vs {:?}", pixel(&lit, away), pixel(&plain, away));
        assert!((pixel(&lit, inside)[1] - pixel(&plain, inside)[1]).abs() < 6, "{:?} vs {:?}", pixel(&lit, inside), pixel(&plain, inside));
        // On its edge, the outline: red.
        let edge = engine.frame_point(2.0, 0.5, 0.4 - 0.01).expect("edge");
        let e = pixel(&lit, edge);
        assert!(e[0] > e[1] + 60, "{e:?}");

        engine.set_highlights(Vec::new());
        engine.set_overlays(vec![overlay::OverlayLayer {
            rgba: [255u8, 255, 255, 255].repeat(4 * 4),
            width: 4,
            height: 4,
            x: 0.0,
            y: 0.0,
            size: 0.06,
            start: 0.0,
            end: 10.0,
            anim_in: overlay::Anim::None,
            anim_out: overlay::Anim::None,
            dur_in: 0.0,
            dur_out: 0.0,
            depth: overlay::Depth::Front,
            pieces: Vec::new(),
            rotation_deg: 0.0,
            anchor: Some([0.5, 0.75]),
            keep_in_frame: false,
            line_to: None,
        }]);
        let pinned = engine.render_to_rgba(2.0, &input);
        let at = engine.frame_point(2.0, 0.5, 0.75).expect("anchor");
        assert!(pixel(&pinned, at).iter().all(|&c| c > 240), "{:?}", pixel(&pinned, at));
        assert!(pixel(&plain, at).iter().all(|&c| c < 200), "{:?}", pixel(&plain, at));

        // Turned to show its back, the screen's callouts go with it: nothing pinned to the
        // screen floats over the back of the phone.
        let mut style = engine.cfg.style.clone();
        style.device_yaw_deg = 180.0;
        engine.set_style(style);
        let back = engine.render_to_rgba(2.0, &input);
        let at = engine.frame_point(2.0, 0.5, 0.75).expect("anchor");
        assert!(pixel(&back, at).iter().any(|&c| c < 230), "{:?}", pixel(&back, at));
    }

    /// A callout's label pinned to a point well off the frame is slid back into it, and a line
    /// runs from the control to the label's edge.
    #[test]
    fn a_line_runs_from_the_control_to_a_label_kept_in_frame() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let grey = engine.texture_from_rgba(46, 100, &[128, 128, 128, 255].repeat(46 * 100));
        let input = grey.create_view(&Default::default());
        let pixel = |rgba: &[u8], p: [f32; 2]| {
            let (x, y) = ((p[0] * 320.0).clamp(0.0, 319.0) as usize, (p[1] * 180.0).clamp(0.0, 179.0) as usize);
            let i = (y * 320 + x) * 4;
            [rgba[i] as i32, rgba[i + 1] as i32, rgba[i + 2] as i32]
        };
        let solid = |rgb: [u8; 3], w: u32, h: u32| [rgb[0], rgb[1], rgb[2], 255].repeat((w * h) as usize);
        let layer = |rgba: Vec<u8>, w: u32, h: u32, size: f32, anchor: [f32; 2], keep: bool, line_to: Option<usize>| overlay::OverlayLayer {
            rgba, width: w, height: h, x: 0.0, y: 0.0, size, start: 0.0, end: 10.0,
            anim_in: overlay::Anim::None, anim_out: overlay::Anim::None, dur_in: 0.0, dur_out: 0.0,
            depth: overlay::Depth::Front, pieces: Vec::new(), rotation_deg: 0.0,
            anchor: Some(anchor), keep_in_frame: keep, line_to,
        };
        // The label: pinned far to the right of the screen, out of the frame.
        engine.set_overlays(vec![
            layer(solid([0, 200, 0], 8, 4), 8, 4, 0.1, [6.0, 0.5], true, None),
            layer(solid([255, 0, 0], 4, 1), 4, 1, 0.02, [0.9, 0.5], false, Some(0)),
        ]);
        let out = engine.render_to_rgba(2.0, &input);
        // The label sits at the frame's right edge, in it.
        let from = engine.frame_point(2.0, 0.9, 0.5).unwrap();
        let green = |x: usize| {
            let p = pixel(&out, [x as f32 / 320.0, from[1]]);
            p[1] > 150 && p[0] < 80
        };
        let right = (0..320).rev().find(|&x| green(x)).expect("the label is in the frame") as f32 / 320.0;
        assert!(right > 0.9 && right < 0.99, "{right}");
        // Between the control and the label, the line: red.
        let mid = [(from[0] + right - 0.15) / 2.0, from[1]];
        let m = pixel(&out, mid);
        assert!(m[0] > 200 && m[1] < 80, "{m:?} at {mid:?}");
    }

    /// An aurora background drifts, and is back where it began at the end of its loop (a looping
    /// video has no seam); without motion it holds still.
    #[test]
    fn a_moving_background_drifts_and_loops_without_a_seam() {
        let mut cfg = EngineConfig::new(160, 90, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        cfg.style.bg_motion = BgMotion::Aurora;
        cfg.style.bg_loop = 10.0;
        let Ok(engine) = Engine::new(cfg) else { return };
        let grey = engine.texture_from_rgba(46, 100, &[128, 128, 128, 255].repeat(46 * 100));
        let input = grey.create_view(&Default::default());
        // The left eighth of the frame: background only.
        let strip = |rgba: &[u8]| -> Vec<i32> {
            (0..90).flat_map(|y| (0..20).map(move |x| (y * 160 + x) * 4)).flat_map(|i| [rgba[i] as i32, rgba[i + 1] as i32, rgba[i + 2] as i32]).collect()
        };
        let diff = |a: &[i32], b: &[i32]| a.iter().zip(b).map(|(x, y)| (x - y).abs()).max().unwrap_or(0);
        let start = strip(&engine.render_to_rgba(0.0, &input));
        let later = strip(&engine.render_to_rgba(2.5, &input));
        let end = strip(&engine.render_to_rgba(10.0, &input));
        assert!(diff(&start, &later) > 6, "it moves: {}", diff(&start, &later));
        assert!(diff(&start, &end) <= 2, "it loops: {}", diff(&start, &end));
    }

    /// A small still scene for the background and finishing tests: a grey screen on the
    /// device, `edit` applied to the config, rendered at `t`.
    fn render_scene(t: f64, edit: impl Fn(&mut EngineConfig)) -> Vec<u8> {
        let mut cfg = EngineConfig::new(160, 90, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        cfg.bg_top = [0.30, 0.42, 0.85];
        cfg.bg_bottom = [0.10, 0.08, 0.30];
        cfg.background = Background::Gradient;
        cfg.style.bg_loop = 10.0;
        edit(&mut cfg);
        let engine = Engine::new(cfg).expect("the engine starts (its shaders compile)");
        let grey = engine.texture_from_rgba(46, 100, &[128, 128, 128, 255].repeat(46 * 100));
        engine.render_to_rgba(t, &grey.create_view(&Default::default()))
    }

    fn largest_difference(a: &[u8], b: &[u8]) -> i32 {
        a.iter().zip(b).map(|(x, y)| (*x as i32 - *y as i32).abs()).max().unwrap_or(0)
    }

    /// Every background motion moves, and is back where it began at the end of its loop.
    #[test]
    fn every_background_motion_moves_and_loops() {
        if Engine::new(EngineConfig::new(16, 16, 0.46)).is_err() {
            return; // no GPU
        }
        for motion in [BgMotion::Aurora, BgMotion::Sweep, BgMotion::Orbs, BgMotion::Silk, BgMotion::Flow, BgMotion::Rays, BgMotion::Horizon] {
            let at = |t: f64| render_scene(t, |c| c.style.bg_motion = motion);
            let (start, later, end) = (at(0.0), at(2.5), at(10.0));
            assert!(largest_difference(&start, &later) > 6, "{motion:?} moves: {}", largest_difference(&start, &later));
            assert!(largest_difference(&start, &end) <= 2, "{motion:?} loops: {}", largest_difference(&start, &end));
        }
    }

    /// At no amount, a motion leaves the background as it is; more amount, more change.
    #[test]
    fn the_motion_amount_scales_it() {
        if Engine::new(EngineConfig::new(16, 16, 0.46)).is_err() {
            return;
        }
        let plain = render_scene(2.5, |_| {});
        for motion in [BgMotion::Aurora, BgMotion::Silk, BgMotion::Flow, BgMotion::Rays, BgMotion::Horizon] {
            let with = |amount: f32| {
                render_scene(2.5, |c| {
                    c.style.bg_motion = motion;
                    c.style.bg_motion_amount = amount;
                })
            };
            assert!(largest_difference(&plain, &with(0.0)) <= 1, "{motion:?} at 0");
            let (half, full) = (largest_difference(&plain, &with(0.5)), largest_difference(&plain, &with(1.0)));
            assert!(full > half && half > 2, "{motion:?}: {half} then {full}");
        }
    }

    /// The vignette darkens the corners and leaves the middle; on a transparent output it does
    /// nothing.
    #[test]
    fn the_vignette_darkens_the_corners() {
        if Engine::new(EngineConfig::new(16, 16, 0.46)).is_err() {
            return;
        }
        let at = |rgba: &[u8], x: usize, y: usize| -> i32 { (0..3).map(|k| rgba[(y * 160 + x) * 4 + k] as i32).sum() };
        let off = render_scene(1.0, |_| {});
        let on = render_scene(1.0, |c| c.style.vignette = 0.8);
        assert!(at(&on, 1, 1) < at(&off, 1, 1) * 2 / 3, "corner: {} vs {}", at(&on, 1, 1), at(&off, 1, 1));
        assert!((at(&on, 80, 45) - at(&off, 80, 45)).abs() <= 3, "middle: {} vs {}", at(&on, 80, 45), at(&off, 80, 45));
        let clear = |v: f32| {
            render_scene(1.0, |c| {
                c.background = Background::Transparent;
                c.style.vignette = v;
            })
        };
        assert_eq!(largest_difference(&clear(0.0), &clear(0.8)), 0, "transparent: untouched");
    }

    /// Grain over the background leaves the device's screen alone; over the whole frame it
    /// reaches the screen too.
    #[test]
    fn whole_frame_grain_reaches_the_device() {
        if Engine::new(EngineConfig::new(16, 16, 0.46)).is_err() {
            return;
        }
        let block = |rgba: &[u8]| -> Vec<u8> {
            (40..50).flat_map(|y| (75..85).map(move |x| (y * 160 + x) * 4)).flat_map(|i| rgba[i..i + 3].to_vec()).collect()
        };
        let none = block(&render_scene(1.0, |_| {}));
        let background = block(&render_scene(1.0, |c| c.style.bg_grain = 1.0));
        let whole = block(&render_scene(1.0, |c| {
            c.style.bg_grain = 1.0;
            c.style.grain_whole_frame = true;
        }));
        assert_eq!(largest_difference(&none, &background), 0, "background grain stays off the screen");
        assert!(largest_difference(&none, &whole) > 3, "whole-frame grain is on it: {}", largest_difference(&none, &whole));
    }

    /// The glow lights the background just outside the device's edge in its colour, and fades
    /// before the frame's edge.
    #[test]
    fn the_glow_hugs_the_device() {
        let render = |glow: f32| {
            let mut cfg = EngineConfig::new(320, 180, 0.46);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.bg_top = [0.05, 0.05, 0.06];
            cfg.bg_bottom = [0.02, 0.02, 0.03];
            cfg.style.shadow_opacity = 0.0;
            cfg.style.glow = glow;
            cfg.style.glow_color = [1.0, 0.5, 0.1];
            let engine = Engine::new(cfg).ok()?;
            let grey = engine.texture_from_rgba(46, 100, &[128, 128, 128, 255].repeat(46 * 100));
            Some(engine.render_to_rgba(4.0, &grey.create_view(&Default::default())))
        };
        let (Some(off), Some(on)) = (render(0.0), render(1.0)) else { return };
        let red = |rgba: &[u8], x: usize, y: usize| rgba[(y * 320 + x) * 4] as i32;
        // The phone stands in the middle, about a quarter of the frame wide: just right of it,
        // and far off at the frame's left edge.
        let near = (0..320).rev().find(|&x| (red(&off, x, 90) - red(&off, 319, 90)).abs() > 25).map_or(200, |x| x + 4);
        assert!(red(&on, near, 90) > red(&off, near, 90) + 20, "lit beside the device: {} vs {}", red(&on, near, 90), red(&off, near, 90));
        assert!((red(&on, 2, 90) - red(&off, 2, 90)).abs() <= 3, "not at the frame's edge");
    }

    /// With parallax, turning the camera slides the background; without, it doesn't.
    #[test]
    fn parallax_slides_the_background_as_the_camera_turns() {
        let view = |parallax: f32| {
            let mut cfg = EngineConfig::new(160, 90, 0.46);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.style.bg_parallax = parallax;
            cfg.style.camera_yaw_deg = 20.0;
            let engine = Engine::new(cfg).ok()?;
            Some(engine.globals_at(1.0).bg_view)
        };
        let (Some(flat), Some(deep)) = (view(0.0), view(1.0)) else { return };
        assert_eq!(flat[0], 0.0);
        assert!(deep[0].abs() > 0.05, "{deep:?}");
        assert!((deep[2] - 1.0).abs() < 1e-4, "no push-in, no magnification: {deep:?}");
    }

    /// A face cam is drawn flat in its bubble where it's placed, over the scene; outside it, the
    /// scene shows.
    #[test]
    fn a_face_cam_is_a_bubble_of_its_video_over_the_scene() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let mut face = ExtraDeviceConfig {
            screen_aspect: 16.0 / 9.0, input_quarter_turns: 0, crop: [0.0, 0.0, 1.0, 1.0], start: 0.0, end: 10.0,
            pos_x: 0.0, pos_y: 0.0, pos_z: 0.0, scale: 1.0, yaw_deg: 0.0, pitch_deg: 0.0, roll_deg: 0.0,
            device_model: None, device_color: mesh::DeviceColor::Black, device_size: mesh::DeviceSize::Pro, watch_band: Default::default(),
            device_logo: false, flat: true, screen_only: true, screen_corner: 0.02, clay: false, clay_color: [0.9; 3],
            custom_finish: false, custom_finish_color: [0.54, 0.545, 0.56], hide_notch: false,
            corner_radius: 0.65, linked: false, preset: Preset::Static, motion_speed: 1.0, motion_bounce: 0.5,
            enter: None, leave: None, rotation_markers: Vec::new(), censors: Vec::new(), touches: Vec::new(),
            touch_offset: 0.0, indicator_radius: 0.03, ripple_size: 0.0, ripple_color: [1.0; 3], ripple_auto_color: true,
            hide_indicators: false, device_moves: Vec::new(),
            face_cam: Some(FaceCam { x: 0.85, y: 0.75, size: 0.3, rounded: false, ring: [1.0; 3], ring_width: 0.03 }),
            motion_start: None,
        };
        face.end = 10.0;
        engine.set_extra_devices(vec![face]);
        let grey = engine.texture_from_rgba(46, 100, &[128, 128, 128, 255].repeat(46 * 100));
        let red = engine.texture_from_rgba(32, 18, &[230, 20, 20, 255].repeat(32 * 18));
        let (gv, rv) = (grey.create_view(&Default::default()), red.create_view(&Default::default()));
        let out = engine.device().create_texture(&wgpu::TextureDescriptor {
            label: Some("face out"), size: wgpu::Extent3d { width: 320, height: 180, depth_or_array_layers: 1 },
            mip_level_count: 1, sample_count: 1, dimension: wgpu::TextureDimension::D2,
            format: engine.cfg.output_format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC, view_formats: &[],
        });
        let ov = out.create_view(&Default::default());
        let idx = engine.render_multi(2.0, 0.0, 1, &gv, &[Some(&rv)], None, &ov);
        engine.wait(idx);
        let rgba = engine.read_back(&out);
        let px = |x: usize, y: usize| { let i = (y * 320 + x) * 4; [rgba[i] as i32, rgba[i + 1] as i32, rgba[i + 2] as i32] };
        let centre = px((0.85 * 320.0) as usize, (0.75 * 180.0) as usize);
        assert!(centre[0] > 180 && centre[1] < 80, "the video in the bubble: {centre:?}");
        let away = px((0.85 * 320.0) as usize, (0.2 * 180.0) as usize);
        assert!(!(away[0] > 180 && away[1] < 80), "the scene outside it: {away:?}");
    }

    /// Linear angle turns the gradient; radial glows from the centre; mesh produces a distinct
    /// four-lobe field.
    #[test]
    fn gradient_styles_and_angle_shape_the_backdrop() {
        let render = |kind: GradientKind, angle: f32| {
            let mut cfg = EngineConfig::new(160, 90, 0.46);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.bg_top = [0.95, 0.15, 0.15];
            cfg.bg_bottom = [0.1, 0.15, 0.9];
            cfg.style.device_scale = 0.01; // tiny phone in middle so background fills corners/edges
            cfg.style.shadow_opacity = 0.0;
            cfg.style.bg_gradient = kind;
            cfg.style.bg_gradient_angle_deg = angle;
            let engine = Engine::new(cfg).ok()?;
            let grey = engine.texture_from_rgba(16, 32, &[128, 128, 128, 255].repeat(16 * 32));
            Some(engine.render_to_rgba(1.0, &grey.create_view(&Default::default())))
        };
        let px = |rgba: &[u8], x: usize, y: usize| {
            let i = (y * 160 + x) * 4;
            [rgba[i] as i32, rgba[i + 1] as i32, rgba[i + 2] as i32]
        };
        let (Some(lin0), Some(lin90), Some(rad), Some(mesh)) = (
            render(GradientKind::Linear, 0.0),
            render(GradientKind::Linear, 90.0),
            render(GradientKind::Radial, 0.0),
            render(GradientKind::Mesh, 0.0),
        ) else {
            return;
        };
        // At 0 deg (top to bottom): top-left is red, bottom-left is blue.
        assert!(px(&lin0, 8, 4)[0] > px(&lin0, 8, 4)[2] + 60, "top red: {:?}", px(&lin0, 8, 4));
        assert!(px(&lin0, 8, 85)[2] > px(&lin0, 8, 85)[0] + 60, "bottom blue: {:?}", px(&lin0, 8, 85));
        // At 90 deg (left to right): left is red, right is blue.
        assert!(px(&lin90, 4, 45)[0] > px(&lin90, 4, 45)[2] + 60, "left red: {:?}", px(&lin90, 4, 45));
        assert!(px(&lin90, 155, 45)[2] > px(&lin90, 155, 45)[0] + 60, "right blue: {:?}", px(&lin90, 155, 45));
        // Radial: near-centre is redder than the four corners.
        let near_center = px(&rad, 70, 45);
        let corner = px(&rad, 2, 2);
        assert!(near_center[0] > corner[0] + 40, "radial centre vs corner: {near_center:?} vs {corner:?}");
        // Mesh differs meaningfully from linear across the left strip.
        let diff: i32 = (0..90)
            .map(|y| {
                let a = px(&lin0, 10, y);
                let b = px(&mesh, 10, y);
                (a[0] - b[0]).abs() + (a[1] - b[1]).abs() + (a[2] - b[2]).abs()
            })
            .max()
            .unwrap_or(0);
        assert!(diff > 30, "mesh differs from linear: {diff}");
    }

    /// Background image softening blurs sharp edges, darkening dims it, and Multiply tints it.
    #[test]
    fn background_image_blur_dim_and_blend_work() {
        // High-contrast vertical stripes (black and white) as the background image.
        let (w, h) = (64usize, 36usize);
        let mut img = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let v = if (x / 2) % 2 == 0 { 240 } else { 20 };
                let i = (y * w + x) * 4;
                img[i] = v;
                img[i + 1] = v;
                img[i + 2] = v;
                img[i + 3] = 255;
            }
        }
        let render = |blur: f32, dim: f32, blend: BgBlend| {
            let mut cfg = EngineConfig::new(160, 90, 0.46);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.background = Background::Image { rgba: img.clone(), width: w as u32, height: h as u32 };
            cfg.style.device_scale = 0.01;
            cfg.style.shadow_opacity = 0.0;
            cfg.style.bg_image_blur = blur;
            cfg.style.bg_image_dim = dim;
            cfg.style.bg_blend = blend;
            cfg.style.bg_blend_color = [1.0, 0.0, 0.0];
            cfg.style.bg_blend_opacity = 1.0;
            let engine = Engine::new(cfg).ok()?;
            let grey = engine.texture_from_rgba(16, 32, &[128, 128, 128, 255].repeat(16 * 32));
            Some(engine.render_to_rgba(1.0, &grey.create_view(&Default::default())))
        };
        let (Some(crisp), Some(soft), Some(dimmed), Some(tinted)) = (
            render(0.0, 0.0, BgBlend::None),
            render(0.8, 0.0, BgBlend::None),
            render(0.0, 0.6, BgBlend::None),
            render(0.8, 0.0, BgBlend::Multiply),
        ) else {
            return;
        };
        let row_range = |rgba: &[u8]| {
            let vals: Vec<i32> = (4..40).map(|x| rgba[(45 * 160 + x) * 4] as i32).collect();
            vals.iter().max().unwrap() - vals.iter().min().unwrap()
        };
        let row_avg = |rgba: &[u8], ch: usize| {
            (4..40).map(|x| rgba[(45 * 160 + x) * 4 + ch] as i32).sum::<i32>() / 36
        };
        assert!(row_range(&crisp) > 100, "crisp stripes: {}", row_range(&crisp));
        // (Softer by a third or more: the blur at 0.8 reaches 1.6 of this small picture's pixels
        // across, and its stripes are 2 wide, so it takes 44% off them. Half was never met.)
        assert!(row_range(&soft) * 3 < row_range(&crisp) * 2, "blurred stripes: {} vs {}", row_range(&soft), row_range(&crisp));
        assert!(row_avg(&dimmed, 0) < row_avg(&crisp, 0) - 30, "dimmed: {} vs {}", row_avg(&dimmed, 0), row_avg(&crisp, 0));
        assert!(row_avg(&tinted, 0) > 100 && row_avg(&tinted, 1) < 15, "multiply red: r={} g={}", row_avg(&tinted, 0), row_avg(&tinted, 1));
    }
}


#[cfg(test)]
mod focus_tests {
    use crate::*;

    /// Clicking to focus: the screen's middle is about where the camera already focuses, the far
    /// side of a device turned away is further, and the empty background is nothing.
    #[test]
    fn focus_at_finds_the_device_under_the_point() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let mid = engine.focus_at(1.0, 0.5, 0.5).expect("the device");
        assert!(mid.abs() < 0.1, "{mid}");
        assert!(engine.focus_at(1.0, 0.03, 0.5).is_none());
        let mut style = engine.cfg.style.clone();
        style.camera_yaw_deg = 60.0;
        engine.set_style(style);
        let outline = engine.device_outline(1.0, 320.0 / 180.0).expect("outline");
        let xs: Vec<f32> = outline[..4].iter().map(|p| p[0]).collect();
        let (lo, hi) = (xs.iter().cloned().fold(1.0, f32::min), xs.iter().cloned().fold(0.0, f32::max));
        let a = engine.focus_at(1.0, lo + 0.1 * (hi - lo), 0.5).expect("one side");
        let b = engine.focus_at(1.0, hi - 0.1 * (hi - lo), 0.5).expect("the other");
        assert!((a - b).abs() > 0.05, "{a} {b}");
    }

    #[test]
    fn closeup_cas_sharpens_magnified_edges_without_overshoot() {
        // Low-res 24x48 stripe pattern magnified into a 320x180 close-up.
        let mut pixels = Vec::with_capacity(24 * 48 * 4);
        for _y in 0..48 {
            for x in 0..24 {
                let v = if x % 2 == 0 { 40u8 } else { 215u8 };
                pixels.extend_from_slice(&[v, v, v, 255]);
            }
        }
        let render = |sharpen: f32| -> Option<Vec<u8>> {
            let mut cfg = EngineConfig::new(320, 180, 0.5);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.style.flat = true;
            cfg.style.device_scale = 1.6;
            cfg.style.camera_distance = 0.45;
            cfg.style.screen_sharpen = sharpen;
            let Ok(engine) = Engine::new(cfg) else { return None };
            let tex = engine.texture_from_rgba(24, 48, &pixels);
            Some(engine.render_to_rgba(0.5, &tex.create_view(&Default::default())))
        };
        let (Some(off), Some(on)) = (render(0.0), render(0.85)) else { return };
        // Measure edge steepness (L2 horizontal gradient energy & peak single-pixel step) across
        // the centre row inside the screen — total variation (L1) is invariant for monotonic ramps,
        // while L2 energy and peak slope directly measure how crisp magnified edges are.
        let sharpness = |rgba: &[u8]| -> (i64, i32) {
            let mut l2 = 0i64;
            let mut peak = 0i32;
            for x in 110..210 {
                let a = rgba[(90 * 320 + x) * 4] as i32;
                let b = rgba[(90 * 320 + x + 1) * 4] as i32;
                let d = (a - b).abs();
                l2 += (d as i64) * (d as i64);
                peak = peak.max(d);
            }
            (l2, peak)
        };
        let (l2_off, peak_off) = sharpness(&off);
        let (l2_on, peak_on) = sharpness(&on);
        assert!(
            l2_on > l2_off * 14 / 10 && peak_on > peak_off + 15,
            "magnification upscaler should steepen edges: on=({l2_on}, peak {peak_on}) vs off=({l2_off}, peak {peak_off})"
        );
        // Clamping to local neighbourhood prevents white/black halo clipping beyond source range.
        for x in 115..205 {
            let v = on[(90 * 320 + x) * 4];
            assert!(v >= 35 && v <= 220, "unexpected halo value {v} at x={x}");
        }
    }

    #[test]
    fn colour_grading_adjusts_exposure_contrast_and_saturation() {
        let render = |exp: f32, con: f32, sat: f32| -> Option<[i32; 3]> {
            let mut cfg = EngineConfig::new(160, 90, 0.5);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.background = Background::Solid;
            cfg.bg_top = [0.6, 0.25, 0.15];
            cfg.style.grade_exposure = exp;
            cfg.style.grade_contrast = con;
            cfg.style.grade_saturation = sat;
            let Ok(engine) = Engine::new(cfg) else { return None };
            let tex = engine.texture_from_rgba(16, 32, &[120, 120, 120, 255].repeat(16 * 32));
            let rgba = engine.render_to_rgba(0.5, &tex.create_view(&Default::default()));
            let i = (45 * 160 + 10) * 4;
            Some([rgba[i] as i32, rgba[i + 1] as i32, rgba[i + 2] as i32])
        };
        let (Some(neutral), Some(bright), Some(dark), Some(grey)) = (
            render(0.0, 1.0, 1.0),
            render(0.8, 1.0, 1.0),
            render(-0.8, 1.0, 1.0),
            render(0.0, 1.0, 0.0),
        ) else {
            return;
        };
        assert!(bright[0] > neutral[0] + 25, "bright={bright:?} neutral={neutral:?}");
        assert!(dark[0] < neutral[0] - 25, "dark={dark:?} neutral={neutral:?}");
        assert!((grey[0] - grey[1]).abs() <= 2 && (grey[1] - grey[2]).abs() <= 2, "desaturated should be grey: {grey:?}");
    }

    #[test]
    fn fade_and_dip_to_black_transitions_render_cleanly() {
        let render_at = |kind: TransitionKind, t: f64| -> Option<([i32; 3], [i32; 3])> {
            let mut cfg = EngineConfig::new(160, 90, 0.5);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.background = Background::Solid;
            cfg.bg_top = [0.1, 0.5, 0.9];
            cfg.style.flat = true;
            let Ok(mut engine) = Engine::new(cfg) else { return None };
            engine.set_transitions(vec![DeviceTransition { at: 2.0, kind, duration: 1.0 }]);
            let tex = engine.texture_from_rgba(16, 32, &[240, 20, 20, 255].repeat(16 * 32));
            let rgba = engine.render_to_rgba(t, &tex.create_view(&Default::default()));
            let center = (45 * 160 + 80) * 4;
            let corner = (10 * 160 + 10) * 4;
            Some((
                [rgba[center] as i32, rgba[center + 1] as i32, rgba[center + 2] as i32],
                [rgba[corner] as i32, rgba[corner + 1] as i32, rgba[corner + 2] as i32],
            ))
        };
        // Dip to Black: pure black across the whole frame at cut t = 2.0.
        let Some((dip_c, dip_bg)) = render_at(TransitionKind::DipToBlack, 2.0) else { return };
        assert!(dip_c.iter().all(|&v| v <= 2) && dip_bg.iter().all(|&v| v <= 2), "dip at cut: {dip_c:?} {dip_bg:?}");
        // Fade: background stays bright blue while red device dissolves smoothly through it.
        let (Some((fade_full, _)), Some((fade_mid, bg_mid)), Some((fade_cut, bg_cut))) = (
            render_at(TransitionKind::Fade, 0.5),
            render_at(TransitionKind::Fade, 1.75),
            render_at(TransitionKind::Fade, 2.0),
        ) else {
            return;
        };
        assert!(fade_full[0] > 180, "full red device: {fade_full:?}");
        assert!(bg_mid[2] > 150 && bg_cut[2] > 150, "background remains solid during Fade: {bg_mid:?} {bg_cut:?}");
        assert!(fade_cut[2] > 150 && fade_cut[0] < 60, "device gone at Fade cut: {fade_cut:?}");
        assert!(fade_mid[0] > fade_cut[0] + 20 && fade_mid[0] < fade_full[0] - 10, "mid Fade blends cleanly: {fade_mid:?}");
    }

    #[test]
    fn custom_metallic_finish_and_hide_notch_rebuild_body_cleanly() {
        let d = mesh::PhoneDims::for_device(1206.0 / 2622.0, 0.18, false, mesh::DeviceSize::Pro);
        let with_notch = mesh::phone_body_with(&d, mesh::DeviceColor::Silver, true, mesh::BodyOptions::default());
        let no_notch = mesh::phone_body_with(&d, mesh::DeviceColor::Silver, true, mesh::BodyOptions { hide_notch: true, ..Default::default() });
        assert!(no_notch.indices.len() < with_notch.indices.len(), "hiding Dynamic Island removes cutout geometry");
        let custom_green = mesh::phone_body_with(
            &d,
            mesh::DeviceColor::Silver,
            true,
            mesh::BodyOptions { custom_color: Some([0.1, 0.75, 0.2]), ..Default::default() },
        );
        let sum_g: f32 = custom_green.vertices.iter().map(|v| v.color[1]).sum();
        let sum_r: f32 = custom_green.vertices.iter().map(|v| v.color[0]).sum();
        assert!(sum_g > sum_r * 2.0, "custom green finish should dominate green channel: g={sum_g} r={sum_r}");
    }

    #[test]
    fn screen_chrome_composites_over_screen_and_insets_content() {
        let mut cfg = EngineConfig::new(200, 120, 16.0 / 9.0);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        cfg.style.screen_only = true;
        cfg.style.device_scale = 0.9;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        // Top half solid green chrome bar, bottom half transparent (content sits in y = 0.5..1.0).
        let mut chrome = vec![0u8; 64 * 64 * 4];
        for y in 0..32 {
            for x in 0..64 {
                let i = (y * 64 + x) * 4;
                chrome[i] = 20;
                chrome[i + 1] = 220;
                chrome[i + 2] = 40;
                chrome[i + 3] = 255;
            }
        }
        engine.set_screen_chrome(64, 64, &chrome, [0.0, 0.5, 1.0, 0.5]);
        let red = engine.texture_from_rgba(32, 18, &[230, 30, 30, 255].repeat(32 * 18));
        let rgba = engine.render_to_rgba(0.5, &red.create_view(&Default::default()));
        let top = (40 * 200 + 100) * 4;
        let bot = (80 * 200 + 100) * 4;
        assert!(rgba[top + 1] > 170 && rgba[top] < 60, "top shows green chrome bar: {:?}", &rgba[top..top + 4]);
        assert!(rgba[bot] > 170 && rgba[bot + 1] < 60, "bottom shows inset red video: {:?}", &rgba[bot..bot + 4]);
    }

    #[test]
    fn a_rooms_far_off_copies_keep_its_light() {
        let checks: Vec<u8> = (0..16).flat_map(|i| if (i + i / 4) % 2 == 0 { [255, 255, 255, 0] } else { [0, 0, 0, 200] }).collect();
        let last = |light| mip_chain(4, 4, &checks, light).pop().unwrap().2;
        // Half as much light is 186 of 255, not 128; how much is in shadow is a plain average.
        assert!(last(true)[0].abs_diff(186) <= 1 && last(true)[3] == 100, "{:?}", last(true));
        assert_eq!(last(false), [128, 128, 128, 100]);
        for c in [0u8, 1, 7, 40, 128, 200, 255] {
            assert!(mip_chain(4, 4, &[c; 64], true).pop().unwrap().2[0].abs_diff(c) <= 1 || c < 8, "{c}");
        }
    }

    #[test]
    fn a_baked_room_is_seen_through_its_walls_from_outside() {
        // One wall, six metres wide, `z` metres from the laptop, facing it or the camera.
        let shot = |layer: f32, z: f32, facing: f32, real: bool| {
            let point = |x: f32, y: f32| mesh::Vertex { pos: [x, y, z], normal: [0.0, 0.0, facing], material: layer, ..bytemuck::Zeroable::zeroed() };
            let room = baked::BakedStage {
                mesh: mesh::Mesh { vertices: vec![point(-3.0, -3.0), point(3.0, -3.0), point(3.0, 3.0), point(-3.0, 3.0)], indices: if facing > 0.0 { vec![0, 1, 2, 0, 2, 3] } else { vec![0, 2, 1, 0, 3, 2] } },
                size: 4,
                layers: vec![[250, 240, 230, 255].repeat(16); 5],
                env: None,
                desk: Some(baked::Desk { stand_from: 6, keys_from: 6, light: glam::Vec3::Y, light_size: 0.1 }),
            };
            let mut cfg = EngineConfig::new(320, 180, 1.6);
            cfg.preset = Preset::Static;
            cfg.msaa = 1;
            cfg.background = Background::Solid;
            (cfg.bg_top, cfg.bg_bottom) = ([0.0; 3], [0.0; 3]);
            cfg.style.stage = stage::Stage::Walnut;
            cfg.style.device_size = mesh::DeviceSize::Laptop;
            cfg.style.device_scale = 0.4;
            cfg.style.real_shadows = real;
            let mut engine = Engine::new(cfg).ok()?;
            engine.set_baked_stage(Some(room));
            let black = engine.texture_from_rgba(8, 5, &[0, 0, 0, 255].repeat(8 * 5)).create_view(&Default::default());
            let px = engine.render_to_rgba(1.0, &black);
            Some([(90 * 320 + 160) * 4, (12 * 320 + 12) * 4].map(|i| [px[i], px[i + 1], px[i + 2]]))
        };
        // Between the two, seen from behind: a wall is not there, a leaf is.
        let Some(wall) = shot(4.0, 0.5, -1.0, false) else { return };
        let leaf = shot(3.0, 0.5, -1.0, false).unwrap();
        assert!(leaf[0][0] > 150, "the sheet is between the camera and the laptop: {leaf:?}");
        assert!(wall[0][0] < 90 && wall[1][0] < 90, "{wall:?}");
        assert!(shot(4.0, 0.5, -1.0, true).unwrap()[1][0] < 90);
        // Behind the laptop it shows, and real shadows alone change nothing of it.
        let (plain, real) = (shot(2.0, -0.4, 1.0, false).unwrap(), shot(2.0, -0.4, 1.0, true).unwrap());
        assert!(plain[1][0] > 200, "{plain:?}");
        assert!(plain[1].iter().zip(real[1]).all(|(a, b)| a.abs_diff(b) <= 1), "{plain:?} {real:?}");
    }

    #[test]
    fn a_room_that_comes_late_takes_the_drawn_desks_place() {
        use std::sync::atomic::{AtomicBool, Ordering};
        let point = |x: f32| mesh::Vertex { pos: [x, 0.0, 0.0], normal: [0.0, 1.0, 0.0], ..bytemuck::Zeroable::zeroed() };
        let room = move || baked::BakedStage {
            mesh: mesh::Mesh { vertices: vec![point(0.0), point(0.5), point(1.0)], indices: vec![0, 1, 2] },
            size: 4,
            layers: vec![vec![200; 4 * 4 * 4]],
            env: Some(envmap::studio(envmap::Studio::Soft)),
            desk: None,
        };
        let mut cfg = EngineConfig::new(64, 64, 0.46);
        cfg.msaa = 1;
        cfg.style.stage = stage::Stage::Oak;
        cfg.style.stage_prop_mask = stage::PROP_ALL;
        cfg.style.device_size = mesh::DeviceSize::Pro;
        let Ok(mut engine) = Engine::new(cfg.clone()) else { return };
        let here = std::sync::Arc::new(AtomicBool::new(false));
        let look = here.clone();
        engine.set_baked_source(Some(std::sync::Arc::new(move |_: &str, _| look.load(Ordering::Relaxed).then(&room))));
        assert_eq!(engine.missing_room(), Some("oak-phone"));
        engine.refresh_room();
        assert!(engine.baked.is_none());
        here.store(true, Ordering::Relaxed);
        engine.refresh_room();
        assert!(engine.baked.is_some() && engine.missing_room().is_none());
        // A project that keeps the drawn desk has no room and misses none.
        cfg.style.stage_room = false;
        engine.set_style(cfg.style.clone());
        assert!(engine.baked.is_none() && engine.missing_room().is_none());
        // One that brought its own light takes it away with it, whichever way it goes.
        cfg.style.stage_room = true;
        engine.set_style(cfg.style);
        assert!(engine.baked.is_some() && engine.baked_env);
        engine.set_baked_source(None);
        assert!(engine.baked.is_none() && !engine.baked_env);
    }

    /// A phone linked to the first device, `x` device heights to its side.
    fn phone_on_desk(x: f32) -> ExtraDeviceConfig {
        ExtraDeviceConfig {
            screen_aspect: 0.46,
            input_quarter_turns: 0,
            crop: [0.0, 0.0, 1.0, 1.0],
            start: 0.0,
            end: 5.0,
            pos_x: x,
            pos_y: 0.0,
            pos_z: -0.1,
            scale: 0.9,
            yaw_deg: -15.0,
            pitch_deg: 0.0,
            roll_deg: 0.0,
            device_model: None,
            device_color: mesh::DeviceColor::Black,
            device_size: mesh::DeviceSize::Pro, watch_band: Default::default(),
            device_logo: false,
            flat: false,
            screen_only: false,
            screen_corner: 0.02,
            clay: false,
            clay_color: [0.9, 0.9, 0.9],
            custom_finish: false,
            custom_finish_color: [0.54, 0.545, 0.56],
            hide_notch: false,
            corner_radius: 0.65,
            linked: true,
            preset: Preset::Static,
            motion_speed: 1.0,
            motion_bounce: 0.5,
            enter: None,
            leave: None,
            rotation_markers: Vec::new(),
            censors: Vec::new(),
            touches: Vec::new(),
            touch_offset: 0.0,
            indicator_radius: 0.03,
            ripple_size: 0.0,
            ripple_color: [1.0, 1.0, 1.0],
            ripple_auto_color: true,
            hide_indicators: false,
            device_moves: Vec::new(),
            face_cam: None,
            motion_start: None,
        }
    }

    #[test]
    fn a_moving_group_stays_on_its_stands_on_a_desk() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.preset = Preset::TiltSlide;
        cfg.msaa = 1;
        cfg.style.stage_props = true;
        cfg.style.stage_prop_mask = stage::PROP_ALL;
        let Ok(mut engine) = Engine::new(cfg.clone()) else { return };
        engine.set_extra_devices(vec![phone_on_desk(0.6), phone_on_desk(1.2)]);
        engine.set_primary_placement(PrimaryPlacement { pos_x: -0.6, pos_y: 0.0, pos_z: 0.0, scale: 1.0 });
        // How far from its place (across and in depth) each device gets, once the entrance is over.
        let strays = |e: &Engine| {
            let dh = 2.0 * e.dims.half_h;
            (30..100).map(|i| i as f64 * 0.1).fold([0.0f32; 3], |mut far, t| {
                let (primary, group, vp, cam, target) = e.scene_state_at(t);
                let mut at = vec![(primary.model, -0.6, 0.0)];
                at.extend(e.extra_devices.iter().map(|d| (e.extra_globals_at(d, t, &primary, group, vp, cam, target).model, d.cfg.pos_x, d.cfg.pos_z)));
                for (f, (m, x, z)) in far.iter_mut().zip(at) {
                    *f = f.max((m[3][0] - x * dh).hypot(m[3][2] - z * dh));
                }
                far
            })
        };
        assert!(strays(&engine)[2] > 0.1, "off a desk the group turns as one: {:?}", strays(&engine));
        cfg.style.stage = stage::Stage::Oak;
        engine.set_style(cfg.style);
        assert!(strays(&engine).iter().all(|&d| d < 0.03), "on a desk each keeps to its stand: {:?}", strays(&engine));
    }

    #[test]
    fn a_large_phone_keeps_clear_of_its_stand_also_as_keyframes() {
        let mut cfg = EngineConfig::new(320, 180, 0.46);
        cfg.msaa = 1;
        cfg.style.stage = stage::Stage::Oak;
        cfg.style.stage_props = true;
        cfg.style.stage_prop_mask = stage::PROP_ALL;
        // So near the camera that a motion's own way toward it is cut short.
        cfg.style.device_scale = 1.6;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        for (preset, yaw) in [(Preset::TiltSlide, 0.0), (Preset::TiltSlide, 45.0), (Preset::SpinReveal, 0.0), (Preset::LiftUp, 0.0)] {
            let mut style = engine.cfg.style.clone();
            style.device_yaw_deg = yaw;
            engine.set_style(style);
            engine.set_preset(preset);
            engine.set_device_moves(vec![]);
            let models = |e: &Engine| (0..=180).map(|i| Mat4::from_cols_array_2d(&e.scene_state_at(i as f64 / 60.0).0.model)).collect::<Vec<_>>();
            let moved = models(&engine);
            let mut through = false;
            for (i, m) in moved.iter().enumerate() {
                let (yaw, pitch, roll) = glam::Quat::from_mat4(m).to_euler(glam::EulerRot::YXZ);
                let at = m.w_axis;
                let most = motion::behind(&motion::Pose { x: at.x, y: at.y, z: at.z, yaw, pitch, roll }, &Default::default());
                assert!(!(through && most > 0.03), "{preset:?} at {i}: the stand is {most} through the phone");
                through = most > 0.03;
            }
            let keys = engine.bake_motion(6.0);
            engine.set_preset(Preset::Static);
            engine.set_device_moves(vec![keys]);
            for (i, (a, b)) in moved.iter().zip(models(&engine)).enumerate() {
                let off = [(-0.48, -1.0), (0.48, -1.0), (0.48, 1.0)].map(|(x, y)| Vec3::new(x, y, 0.0)).map(|c| (a.transform_point3(c) - b.transform_point3(c)).length()).into_iter().fold(0.0, f32::max);
                assert!(off < 0.06, "{preset:?} turned {yaw} at {i}: as keyframes it's {off} off");
            }
        }
        // Those that turn the most would need to come right up to the camera: they stop short of it.
        engine.set_device_moves(vec![]);
        for preset in [Preset::GrandEntrance, Preset::HoverIn, Preset::FlipForward] {
            engine.set_preset(preset);
            for i in 0..=180 {
                let (g, _, _, cam, _) = engine.scene_state_at(i as f64 / 60.0);
                let m = Mat4::from_cols_array_2d(&g.model);
                let front = [(-0.48, -1.0), (0.48, -1.0), (0.48, 1.0), (-0.48, 1.0)].map(|(x, y)| m.transform_point3(Vec3::new(x, y, 0.0)).z).into_iter().fold(f32::MIN, f32::max);
                assert!(cam.z - front > 0.5, "{preset:?} at {i}: {} from the camera", cam.z - front);
            }
        }
    }

    #[test]
    fn a_baked_desk_follows_the_devices_on_it() {
        // A room of one triangle, a metre wide, a stand of one and a keyboard of one.
        let point = |x: f32| mesh::Vertex { pos: [x, 0.0, 0.0], normal: [0.0, 1.0, 0.0], ..bytemuck::Zeroable::zeroed() };
        let room = move || baked::BakedStage {
            mesh: mesh::Mesh { vertices: vec![point(0.0), point(0.5), point(1.0), point(0.0), point(0.1), point(0.2)], indices: vec![0, 1, 2, 3, 4, 5, 3, 4, 5] },
            size: 4,
            layers: vec![vec![200; 4 * 4 * 4]],
            env: None,
            desk: Some(baked::Desk { stand_from: 3, keys_from: 6, light: glam::Vec3::Y, light_size: 0.1 }),
        };
        let mut cfg = EngineConfig::new(320, 180, 1.6);
        cfg.preset = Preset::Static;
        cfg.msaa = 1;
        cfg.style.stage = stage::Stage::Walnut;
        cfg.style.stage_props = true;
        cfg.style.stage_prop_mask = stage::PROP_ALL;
        cfg.style.device_size = mesh::DeviceSize::Laptop;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        engine.set_baked_source(Some(std::sync::Arc::new(move |name: &str, _| (name == "walnut-desk").then(&room))));
        let laid = |e: &Engine| e.baked.as_ref().map(|b| (b.units, b.stands.len(), b.mesh.count, b.stand_mesh.is_some()));
        let laptop = laid(&engine).expect("a laptop takes the whole desk");
        assert!((laptop.0 - 9.43).abs() < 0.2, "a 212 mm lid is 2 units: {}", laptop.0);
        assert_eq!((laptop.1, laptop.2, laptop.3), (0, 3, false));

        // Every phone beside it gets a stand, not only the first.
        let phone = phone_on_desk;
        engine.set_extra_devices(vec![phone(0.9), phone(1.3)]);
        assert_eq!(laid(&engine).map(|l| (l.1, l.2, l.3)), Some((2, 9, true)));

        // Another device on the same desk: the room keeps its real size beside it.
        let mut style = engine.cfg.style.clone();
        style.device_size = mesh::DeviceSize::Monitor;
        engine.set_style(style.clone());
        let monitor = laid(&engine).expect("so does a display");
        assert!((monitor.0 - 2000.0 / 478.0).abs() < 1e-3, "{}", monitor.0);
        assert_eq!((monitor.1, monitor.2), (2, 12), "with its keyboard in front of it");

        // It draws, and a prop switched off goes back to the drawn desk.
        let grey = engine.texture_from_rgba(8, 5, &[128; 8 * 5 * 4]).create_view(&Default::default());
        engine.render_to_rgba(1.0, &grey);
        style.stage_prop_mask &= !stage::PROP_PERIPHERALS;
        engine.set_style(style);
        assert!(laid(&engine).is_none());
    }
}
