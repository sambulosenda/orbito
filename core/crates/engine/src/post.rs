//! Post-processing passes (motion blur accumulation, depth of field, bloom, front overlays)
//! and screen-space occlusion.

use crate::{
    camera, duo, BgMotion, Depth, Engine, Globals, GpuExtraDevice, DEPTH,
};
use glam::{Mat4, Vec3};

pub(crate) struct MotionBlur {
    /// Running weighted sums of sub-frames: the scene and the Front layer (both linear).
    pub(crate) accum: wgpu::TextureView,
    pub(crate) front_accum: wgpu::TextureView,
    pub(crate) accum_pipe: wgpu::RenderPipeline,
}

/// Offscreen target for Fade transitions: draws the fading device opaquely with its own depth
/// buffer (preventing 3D x-ray artifacts) and composites it over the scene at its opacity.
pub(crate) struct FadePass {
    pub(crate) color: wgpu::TextureView,
    pub(crate) msaa: Option<wgpu::TextureView>,
    pub(crate) depth: wgpu::TextureView,
    pub(crate) comp_pipe: wgpu::RenderPipeline,
}

pub(crate) struct Dof {
    /// Per pixel: blur radius (px) and distance from the camera.
    coc: wgpu::TextureView,
    out: wgpu::TextureView,
    coc_pipe: wgpu::RenderPipeline,
    /// The scene's depth buffer, as `coc_pipe` reads it.
    depth_group: wgpu::BindGroup,
    dof_pipe: wgpu::RenderPipeline,
}

pub(crate) struct Bloom {
    /// Half resolution and down; level 0 ends up holding the whole glow.
    levels: Vec<wgpu::TextureView>,
    prefilter_pipe: wgpu::RenderPipeline,
    down_pipe: wgpu::RenderPipeline,
    up_pipe: wgpu::RenderPipeline,
}

/// The scene renders linear, in float, so highlights above white survive for bloom.
pub(crate) const LINEAR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;

/// Adds the source scaled by the blend constant.
pub(crate) const ADD_WEIGHTED: wgpu::BlendState = wgpu::BlendState {
    color: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::Constant, dst_factor: wgpu::BlendFactor::One, operation: wgpu::BlendOperation::Add },
    alpha: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::Constant, dst_factor: wgpu::BlendFactor::One, operation: wgpu::BlendOperation::Add },
};

#[allow(clippy::too_many_arguments)]
pub(crate) fn fullscreen_pipeline(
    device: &wgpu::Device,
    shader: &wgpu::ShaderModule,
    globals_layout: &wgpu::BindGroupLayout,
    video_layout: &wgpu::BindGroupLayout,
    label: &str,
    fs: &str,
    format: wgpu::TextureFormat,
    blend: Option<wgpu::BlendState>,
) -> wgpu::RenderPipeline {
    let layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
        label: Some(label),
        bind_group_layouts: &[Some(globals_layout), Some(video_layout)],
        immediate_size: 0,
    });
    device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
        label: Some(label),
        layout: Some(&layout),
        vertex: wgpu::VertexState { module: shader, entry_point: Some("vs_bg"), compilation_options: Default::default(), buffers: &[] },
        primitive: wgpu::PrimitiveState::default(),
        depth_stencil: None,
        multisample: wgpu::MultisampleState::default(),
        fragment: Some(wgpu::FragmentState {
            module: shader,
            entry_point: Some(fs),
            compilation_options: Default::default(),
            targets: &[Some(wgpu::ColorTargetState { format, blend, write_mask: wgpu::ColorWrites::ALL })],
        }),
        multiview_mask: None,
        cache: None,
    })
}

impl Engine {
    /// Lens blur, bloom, Front titles and the encode to `output`, from the linear scene `src`
    /// and the premultiplied Front layer `front`, at output time `t`.
    pub(crate) fn encode_post(&self, enc: &mut wgpu::CommandEncoder, t: f64, src: &wgpu::TextureView, front: &wgpu::TextureView, output: &wgpu::TextureView) {
        self.encode_post_lens(enc, t, src, front, output, true)
    }

    /// [`encode_post`](Self::encode_post), with the lens blur left out when `lens` is false: for
    /// a picture that has no depth of its own (a pre-rendered scene).
    pub(crate) fn encode_post_lens(
        &self,
        enc: &mut wgpu::CommandEncoder,
        t: f64,
        src: &wgpu::TextureView,
        front: &wgpu::TextureView,
        output: &wgpu::TextureView,
        lens: bool,
    ) {
        let st = &self.cfg.style;
        let black = &self.black_view;
        let mut color = src;
        if lens && self.lens_blur_at(t) {
            let d = self.dof.get_or_init(|| self.make_dof());
            self.fullscreen_with(enc, &d.coc_pipe, [black, black, black], &d.coc, None, Some(&d.depth_group));
            self.fullscreen(enc, &d.dof_pipe, [src, &d.coc, black], &d.out, None);
            color = &d.out;
        }
        let bloom = if st.bloom > 0.0 {
            let b = self.bloom.get_or_init(|| self.make_bloom());
            self.fullscreen(enc, &b.prefilter_pipe, [color, black, black], &b.levels[0], None);
            for i in 1..b.levels.len() {
                self.fullscreen(enc, &b.down_pipe, [&b.levels[i - 1], black, black], &b.levels[i], None);
            }
            let spread = 0.35 + 0.6 * st.bloom_spread.clamp(0.0, 1.0) as f64;
            for i in (0..b.levels.len() - 1).rev() {
                self.fullscreen(enc, &b.up_pipe, [&b.levels[i + 1], black, black], &b.levels[i], Some((false, spread)));
            }
            &b.levels[0]
        } else {
            black
        };
        self.fullscreen(enc, &self.final_pipe, [color, bloom, front], output, None);
    }

    /// Draws visible Front titles into `self.front` (premultiplied, cleared first). False when
    /// there are none (nothing is drawn).
    pub(crate) fn encode_front(&self, enc: &mut wgpu::CommandEncoder, visible: &[bool], t: f64, extras: &[Option<&wgpu::TextureView>]) -> bool {
        // Face cams on now, with their frames.
        let faces: Vec<(&GpuExtraDevice, wgpu::BindGroup)> = self
            .extra_devices
            .iter()
            .enumerate()
            .filter(|(_, dev)| dev.cfg.face_cam.is_some() && dev.cfg.is_active(t))
            .filter_map(|(i, dev)| {
                let tex = extras.get(i).and_then(|v| *v)?;
                Some((dev, self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                    label: Some("face cam video"),
                    layout: &self.video_layout,
                    entries: &[
                        wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(tex) },
                        wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                        wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&self.bg_view) },
                        wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(&self.blur.0) },
                    ],
                })))
            })
            .collect();
        let any = self.overlays.iter().zip(visible).any(|(o, on)| *on && o.layer.depth == Depth::Front);
        if !any && faces.is_empty() {
            return false;
        }
        let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("front titles"),
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: &self.front,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT), store: wgpu::StoreOp::Store },
            })],
            depth_stencil_attachment: None,
            timestamp_writes: None,
            occlusion_query_set: None,
            multiview_mask: None,
        });
        pass.set_bind_group(0, &self.globals_bg, &[]);
        pass.set_pipeline(&self.front_pipe);
        for (o, on) in self.overlays.iter().zip(visible) {
            if *on && o.layer.depth == Depth::Front {
                for gp in &o.pieces {
                    pass.set_bind_group(1, &gp.group, &[]);
                    pass.draw(0..6, 0..1);
                }
            }
        }
        // Over everything, the cards too: a face cam is the presenter.
        pass.set_pipeline(&self.face_pipe);
        for (dev, group) in &faces {
            pass.set_bind_group(0, &dev.globals_bg, &[]);
            pass.set_bind_group(1, group, &[]);
            pass.draw(0..6, 0..1);
        }
        true
    }

    /// How many sub-frames the shutter needs (about one per 1.5 px the device corners or a title
    /// travel during it), and the shutter to spread them over. A move too fast for `max_samples`
    /// gets a shorter shutter, so the sub-frames stay close enough to read as one blur: spread
    /// over the whole shutter they show as separate ghost copies of every edge and letter.
    pub(crate) fn blur_samples(&self, t: f64, shutter: f64, max_samples: u32) -> (u32, f64) {
        if shutter <= 1e-5 || max_samples <= 1 {
            return (1, shutter);
        }
        let (t0, t1) = ((t - shutter * 0.5).max(0.0), t + shutter * 0.5);
        // A cut inside the shutter: a real camera's frame shows one shot or the other, never a blend.
        if camera::cut_between(&self.camera_moves, t0, t1)
            || camera::cut_between(&self.device_moves, t0, t1)
            || self.extra_devices.iter().any(|d| camera::cut_between(&d.cfg.device_moves, t0, t1))
        {
            return (1, shutter);
        }
        let (g0, g1) = (self.globals_at(t0), self.globals_at(t1));
        let sh = self.dims.screen_half();
        let (w, h) = (self.cfg.width as f32, self.cfg.height as f32);
        let px = |g: &Globals, p: Vec3| -> Option<glam::Vec2> {
            // A laptop's screen turns with its lid (as `turn_lid` in the shader), which is motion
            // too: a lid swung open or shut blurs.
            let p = if self.dims.base.is_some() {
                let ([c, s, py, pz], [sy, sz, ..]) = (g.lid, g.lid_slide);
                let (qy, qz) = (p.y - py, p.z - pz);
                Vec3::new(p.x, qy * c - qz * s + py + sy, qy * s + qz * c + pz + sz)
            } else {
                p
            };
            let world = Mat4::from_cols_array_2d(&g.model).transform_point3(p);
            let c = Mat4::from_cols_array_2d(&g.view_proj) * world.extend(1.0);
            (c.w > 1e-4).then(|| glam::Vec2::new((c.x / c.w + 1.0) * 0.5 * w, (1.0 - c.y / c.w) * 0.5 * h))
        };
        let z = self.dims.screen_z;
        let mut travel = 0.0f32;
        for p in [
            Vec3::new(-sh.x, -sh.y, z),
            Vec3::new(sh.x, -sh.y, z),
            Vec3::new(-sh.x, sh.y, z),
            Vec3::new(sh.x, sh.y, z),
            Vec3::new(0.0, 0.0, z),
        ] {
            match (px(&g0, p), px(&g1, p)) {
                (Some(a), Some(b)) => travel = travel.max(a.distance(b)),
                _ => return (max_samples, shutter),
            }
        }
        // An iPhone Duo's leaves swing about its hinge, which the flat screen's corners above
        // don't see: measure the leaves themselves, posed at each end of the shutter.
        if self.is_duo() {
            let state = |t| duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
            let (a, b) = (duo::leaf_points(&state(t0)), duo::leaf_points(&state(t1)));
            let world = |g: &Globals, p: Vec3| {
                let c = Mat4::from_cols_array_2d(&g.view_proj) * Mat4::from_cols_array_2d(&g.model).transform_point3(p).extend(1.0);
                (c.w > 1e-4).then(|| glam::Vec2::new((c.x / c.w + 1.0) * 0.5 * w, (1.0 - c.y / c.w) * 0.5 * h))
            };
            for (&pa, &pb) in a.iter().zip(&b) {
                match (world(&g0, pa), world(&g1, pb)) {
                    (Some(a), Some(b)) => travel = travel.max(a.distance(b)),
                    _ => return (max_samples, shutter),
                }
            }
        }
        for o in &self.overlays {
            let (Some(a), Some(b)) = (o.layer.state_at(t0), o.layer.state_at(t1)) else { continue };
            let d = ((a.dx - b.dx) * w).hypot((a.dy - b.dy) * h) + (a.scale - b.scale).abs() * o.layer.size * h;
            travel = travel.max(d);
        }
        // Orbs floating up: the fastest of them goes 1.3 frame heights per cycle, at twice the
        // cycle rate (see bg_orbs); a crisp disc needs a sample every pixel and a half of that.
        // Nearer orbs also slide with the camera by up to 2.6 times the background's shift.
        if g0.bg_motion[0] == BgMotion::Orbs.code() {
            let looped = if self.cfg.style.bg_loop > 0.5 { self.cfg.style.bg_loop } else { 20.0 };
            let per_second = 2.0 * g0.bg_motion[2] / looped * 1.3 * h;
            let slide = ((g1.bg_view[0] - g0.bg_view[0]) * w).hypot((g1.bg_view[1] - g0.bg_view[1]) * h) * 2.6;
            travel = travel.max(per_second * (t1 - t0) as f32 + slide);
        }
        let n = ((travel / 1.5).ceil() as u32).clamp(1, max_samples);
        // The widest gap between sub-frames that still blends, in pixels of a 1080 px frame.
        // (A smaller frame's gap shrinks with it, down to a pixel: the 720 px preview kept the
        // whole two, and stretched to the stage a moving rail showed as a row of copies.)
        let reach = n as f32 * (Self::BLUR_GAP * w.min(h) / 1080.0).max(1.0);
        (n, if travel > reach { shutter * (reach / travel) as f64 } else { shutter })
    }

    const BLUR_GAP: f32 = 2.0;

    pub(crate) fn target(&self, label: &str, width: u32, height: u32, format: wgpu::TextureFormat) -> wgpu::TextureView {
        self.device
            .create_texture(&wgpu::TextureDescriptor {
                label: Some(label),
                size: wgpu::Extent3d { width: width.max(1), height: height.max(1), depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
            })
            .create_view(&Default::default())
    }

    pub(crate) fn post_pipe(&self, label: &str, fs: &str, format: wgpu::TextureFormat, blend: Option<wgpu::BlendState>) -> wgpu::RenderPipeline {
        fullscreen_pipeline(&self.device, &self.shader, &self.globals_layout, &self.video_layout, label, fs, format, blend)
    }

    pub(crate) fn make_fade(&self) -> FadePass {
        let (w, h) = (self.cfg.width.max(1), self.cfg.height.max(1));
        let size = wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 };
        let msaa = (self.cfg.msaa > 1).then(|| {
            self.device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some("fade msaa"),
                    size,
                    mip_level_count: 1,
                    sample_count: self.cfg.msaa,
                    dimension: wgpu::TextureDimension::D2,
                    format: LINEAR,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                    view_formats: &[],
                })
                .create_view(&Default::default())
        });
        let depth = self
            .device
            .create_texture(&wgpu::TextureDescriptor {
                label: Some("fade depth"),
                size,
                mip_level_count: 1,
                sample_count: self.cfg.msaa,
                dimension: wgpu::TextureDimension::D2,
                format: DEPTH,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                view_formats: &[],
            })
            .create_view(&Default::default());
        FadePass {
            color: self.target("fade color", w, h, LINEAR),
            msaa,
            depth,
            comp_pipe: self.post_pipe("fade composite", "fs_fade_comp", LINEAR, Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING)),
        }
    }

    pub(crate) fn make_motion_blur(&self) -> MotionBlur {
        let (w, h) = (self.cfg.width, self.cfg.height);
        MotionBlur {
            accum: self.target("accumulation", w, h, LINEAR),
            front_accum: self.target("front accumulation", w, h, LINEAR),
            accum_pipe: self.post_pipe("accumulate", "fs_load", LINEAR, Some(ADD_WEIGHTED)),
        }
    }

    /// Whether lens blur is on at output time `t`: the style's blur plus a camera keyframe's, as
    /// in `globals_at`.
    pub(crate) fn lens_blur_at(&self, t: f64) -> bool {
        self.cfg.style.lens_blur + camera::offset_at(&self.camera_moves, t).blur > 0.0
    }

    pub(crate) fn make_dof(&self) -> Dof {
        let (w, h) = (self.cfg.width, self.cfg.height);
        // The circle of confusion comes from the scene's depth (group 2), multisampled or not.
        let ms = self.cfg.msaa > 1;
        let depth_layout = self.device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("scene depth"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: if ms { 0 } else { 1 },
                visibility: wgpu::ShaderStages::FRAGMENT,
                ty: wgpu::BindingType::Texture {
                    sample_type: wgpu::TextureSampleType::Depth,
                    view_dimension: wgpu::TextureViewDimension::D2,
                    multisampled: ms,
                },
                count: None,
            }],
        });
        let depth_group = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("scene depth"),
            layout: &depth_layout,
            entries: &[wgpu::BindGroupEntry {
                binding: if ms { 0 } else { 1 },
                resource: wgpu::BindingResource::TextureView(&self.depth_view),
            }],
        });
        let layout = self.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("coc"),
            bind_group_layouts: &[Some(&self.globals_layout), Some(&self.video_layout), Some(&depth_layout)],
            immediate_size: 0,
        });
        let coc_pipe = self.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("coc"),
            layout: Some(&layout),
            vertex: wgpu::VertexState { module: &self.shader, entry_point: Some("vs_bg"), compilation_options: Default::default(), buffers: &[] },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(wgpu::FragmentState {
                module: &self.shader,
                entry_point: Some(if ms { "fs_coc_ms" } else { "fs_coc" }),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState { format: wgpu::TextureFormat::Rg16Float, blend: None, write_mask: wgpu::ColorWrites::ALL })],
            }),
            multiview_mask: None,
            cache: None,
        });
        Dof {
            coc: self.target("circle of confusion", w, h, wgpu::TextureFormat::Rg16Float),
            out: self.target("lens blur", w, h, LINEAR),
            coc_pipe,
            depth_group,
            dof_pipe: self.post_pipe("lens blur", "fs_dof", LINEAR, None),
        }
    }

    pub(crate) fn make_bloom(&self) -> Bloom {
        let (mut w, mut h) = (self.cfg.width / 2, self.cfg.height / 2);
        let mut levels = Vec::new();
        while levels.len() < 7 && w >= 4 && h >= 4 {
            levels.push(self.target("bloom", w, h, LINEAR));
            (w, h) = (w / 2, h / 2);
        }
        Bloom {
            levels,
            prefilter_pipe: self.post_pipe("bloom prefilter", "fs_bloom_prefilter", LINEAR, None),
            down_pipe: self.post_pipe("bloom down", "fs_bloom_down", LINEAR, None),
            up_pipe: self.post_pipe("bloom up", "fs_bloom_up", LINEAR, Some(ADD_WEIGHTED)),
        }
    }

    /// Draws `pipe` over all of `target`, reading `sources` (group 1 bindings 0, 2 and 3).
    /// `accumulate`: (clear first, weight) adds the result scaled by the weight.
    pub(crate) fn fullscreen(
        &self,
        enc: &mut wgpu::CommandEncoder,
        pipe: &wgpu::RenderPipeline,
        sources: [&wgpu::TextureView; 3],
        target: &wgpu::TextureView,
        accumulate: Option<(bool, f64)>,
    ) {
        self.fullscreen_with(enc, pipe, sources, target, accumulate, None)
    }

    /// `fullscreen`, with `extra` bound as group 2.
    pub(crate) fn fullscreen_with(
        &self,
        enc: &mut wgpu::CommandEncoder,
        pipe: &wgpu::RenderPipeline,
        sources: [&wgpu::TextureView; 3],
        target: &wgpu::TextureView,
        accumulate: Option<(bool, f64)>,
        extra: Option<&wgpu::BindGroup>,
    ) {
        let group = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("post"),
            layout: &self.video_layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(sources[0]) },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(sources[1]) },
                wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(sources[2]) },
            ],
        });
        let load = match accumulate {
            Some((false, _)) => wgpu::LoadOp::Load,
            _ => wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
        };
        let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("post"),
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: target,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load, store: wgpu::StoreOp::Store },
            })],
            depth_stencil_attachment: None,
            timestamp_writes: None,
            occlusion_query_set: None,
            multiview_mask: None,
        });
        pass.set_pipeline(pipe);
        if let Some((_, w)) = accumulate {
            pass.set_blend_constant(wgpu::Color { r: w, g: w, b: w, a: w });
        }
        pass.set_bind_group(0, &self.globals_bg, &[]);
        pass.set_bind_group(1, &group, &[]);
        if let Some(e) = extra {
            pass.set_bind_group(2, e, &[]);
        }
        pass.draw(0..3, 0..1);
    }

}

/// How much light reaches each pixel of a 3D device: less in its creases (between a laptop's
/// keys, under its lid) and where a part of it stands between the pixel and the key light (a
/// button's shadow on the frame). Made each frame from a depth-only drawing of the devices, then
/// read by their shading, so they shade themselves; without it every part is lit as if alone.
pub(crate) struct Occlusion {
    /// The devices' depth, drawn alone at one sample a pixel.
    pub(crate) depth: wgpu::TextureView,
    /// The light as first worked out (noisy), and smoothed: the one shading reads.
    pub(crate) raw: wgpu::TextureView,
    pub(crate) light: wgpu::TextureView,
    /// One white pixel: everything lit.
    pub(crate) white: wgpu::TextureView,
    /// Bound in turn to work it out and to smooth it.
    pub(crate) raw_group: wgpu::BindGroup,
    pub(crate) smooth_group: wgpu::BindGroup,
    pub(crate) layout: wgpu::PipelineLayout,
}

impl Occlusion {
    pub(crate) const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::R8Unorm;

    pub(crate) fn new(device: &wgpu::Device, globals_layout: &wgpu::BindGroupLayout, width: u32, height: u32) -> Occlusion {
        let texture = |label: &str, w: u32, h: u32, format: wgpu::TextureFormat| {
            device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some(label),
                    size: wgpu::Extent3d { width: w.max(1), height: h.max(1), depth_or_array_layers: 1 },
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                })
                .create_view(&Default::default())
        };
        let depth = texture("occlusion depth", width, height, DEPTH);
        let raw = texture("occlusion raw", width, height, Self::FORMAT);
        let light = texture("occlusion", width, height, Self::FORMAT);
        let white = texture("unoccluded", 1, 1, Self::FORMAT);
        let inputs = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("occlusion inputs"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 4,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Depth,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 5,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
            ],
        });
        let group = |label: &str, source: &wgpu::TextureView| {
            device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some(label),
                layout: &inputs,
                entries: &[
                    wgpu::BindGroupEntry { binding: 4, resource: wgpu::BindingResource::TextureView(&depth) },
                    wgpu::BindGroupEntry { binding: 5, resource: wgpu::BindingResource::TextureView(source) },
                ],
            })
        };
        let raw_group = group("occlusion", &white);
        let smooth_group = group("occlusion smoothing", &raw);
        let layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("occlusion"),
            bind_group_layouts: &[Some(globals_layout), Some(&inputs)],
            immediate_size: 0,
        });
        Occlusion { depth, raw, light, white, raw_group, smooth_group, layout }
    }

    /// A pass over the whole of an occlusion target with fragment shader `fs`.
    pub(crate) fn pipeline(&self, device: &wgpu::Device, shader: &wgpu::ShaderModule, fs: &str) -> wgpu::RenderPipeline {
        device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some(fs),
            layout: Some(&self.layout),
            vertex: wgpu::VertexState { module: shader, entry_point: Some("vs_bg"), compilation_options: Default::default(), buffers: &[] },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(wgpu::FragmentState {
                module: shader,
                entry_point: Some(fs),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState { format: Self::FORMAT, blend: None, write_mask: wgpu::ColorWrites::ALL })],
            }),
            multiview_mask: None,
            cache: None,
        })
    }
}
