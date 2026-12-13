//! Pre-rendered scenes: a room rendered offline (the "plate") whose dark screens get the
//! recordings put on them here, frame by frame.
//!
//! A scene pack (see `scenes/pack_shot.py`) gives, per frame: the plate in its finished colours,
//! a matte saying how much of each pixel is screen, the glow a white screen adds to the room, and
//! where each screen's corners are. The picture is then, in linear display light,
//! `plate + recording(uv) * matte * brightness + glow * mean(recording) * brightness`,
//! with `uv` from the homography through the screen's corners. Front titles, bloom, the vignette
//! and grain follow as for any frame.

use bytemuck::{Pod, Zeroable};

use crate::{Engine, LINEAR};

/// The most screens one scene can have.
pub const MAX_SCREENS: usize = 4;

/// One screen of a pre-rendered scene.
pub struct PlateScreen<'a> {
    /// The recording shown on it; `None` leaves the screen dark, as rendered.
    pub recording: Option<&'a wgpu::TextureView>,
    /// Where the picture's top-left, top-right, bottom-right and bottom-left corners sit in the
    /// frame, as fractions of it with the origin at the top left.
    pub corners: [[f32; 2]; 4],
    /// The screen's shape, width / height. The recording covers it, cropped about its middle.
    pub aspect: f32,
    /// The pack's gain for this screen's glow on the room.
    pub spill_gain: f32,
    /// Clockwise quarter turns that bring the stored recording upright.
    pub quarter_turns: u32,
    /// The part of the upright recording shown: x, y, width, height as fractions of it
    /// (`[0, 0, 1, 1]` is all of it).
    pub crop: [f32; 4],
}

/// One frame of a pre-rendered scene.
pub struct PlateFrame<'a> {
    /// The room with dark screens, display-encoded (sampled as linear).
    pub plate: &'a wgpu::TextureView,
    /// Each screen's coverage as a grey picture, stacked top to bottom in the screens' order.
    pub matte: &'a wgpu::TextureView,
    /// Each screen's glow on the room, side by side in the screens' order, square-root encoded.
    pub spill: Option<&'a wgpu::TextureView>,
    pub screens: &'a [PlateScreen<'a>],
    /// Screen brightness: at 1 the recording's white is the frame's white.
    pub brightness: f32,
    /// The part of the plate the output shows: x, y, width, height as fractions of the plate
    /// (`[0, 0, 1, 1]` is all of it). Narrow it to fit another shape, or to move in.
    pub view: [f32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct PlateParams {
    /// Rows of the matrix taking a frame position to the picture's uv.
    h: [[f32; 4]; 3],
    /// Index among the scene's screens, their count, the screen's shape, quarter turns.
    slot: [f32; 4],
    /// Brightness, glow gain, 1 when there is a glow picture, unused.
    light: [f32; 4],
    /// The part of the plate the output shows: x, y, width, height.
    view: [f32; 4],
    /// The part of the upright recording shown: x, y, width, height.
    crop: [f32; 4],
}

/// Pipelines and per-screen state for pre-rendered scenes, made on the first such frame.
pub(crate) struct Plate {
    base_pipe: wgpu::RenderPipeline,
    mean_pipe: wgpu::RenderPipeline,
    screen_pipe: wgpu::RenderPipeline,
    /// Per screen, then one more for the room itself: its parameters, its recording's average
    /// colour (one texel), and both bound.
    params: Vec<wgpu::Buffer>,
    means: Vec<wgpu::TextureView>,
    groups: Vec<wgpu::BindGroup>,
}

/// Adds the source to what is there, leaving its alpha.
const ADD: wgpu::BlendState = wgpu::BlendState {
    color: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::One, dst_factor: wgpu::BlendFactor::One, operation: wgpu::BlendOperation::Add },
    alpha: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::Zero, dst_factor: wgpu::BlendFactor::One, operation: wgpu::BlendOperation::Add },
};

/// The matrix taking a frame position (fractions, origin top left) to the uv of a picture whose
/// top-left, top-right, bottom-right and bottom-left corners sit at `corners`. `None` when the
/// corners don't make a quadrilateral (three in a line, or two the same).
pub fn homography(corners: [[f32; 2]; 4]) -> Option<[[f32; 3]; 3]> {
    const UV: [[f64; 2]; 4] = [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]];
    let mut m = [[0.0f64; 9]; 8];
    for (i, (c, uv)) in corners.iter().zip(UV).enumerate() {
        let (x, y) = (c[0] as f64, c[1] as f64);
        m[i * 2] = [x, y, 1.0, 0.0, 0.0, 0.0, -uv[0] * x, -uv[0] * y, uv[0]];
        m[i * 2 + 1] = [0.0, 0.0, 0.0, x, y, 1.0, -uv[1] * x, -uv[1] * y, uv[1]];
    }
    // Gaussian elimination with partial pivoting.
    for col in 0..8 {
        let pivot = (col..8).max_by(|&a, &b| m[a][col].abs().total_cmp(&m[b][col].abs()))?;
        if m[pivot][col].abs() < 1e-10 {
            return None;
        }
        m.swap(col, pivot);
        for row in 0..8 {
            if row != col {
                let f = m[row][col] / m[col][col];
                for k in col..9 {
                    m[row][k] -= f * m[col][k];
                }
            }
        }
    }
    let h: Vec<f32> = (0..8).map(|i| (m[i][8] / m[i][i]) as f32).collect();
    Some([[h[0], h[1], h[2]], [h[3], h[4], h[5]], [h[6], h[7], 1.0]])
}

impl Engine {
    fn make_plate(&self) -> Plate {
        let layout = self.device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("plate screen"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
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
        let pipe_layout = self.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("plate screen"),
            bind_group_layouts: &[Some(&self.globals_layout), Some(&self.video_layout), Some(&layout)],
            immediate_size: 0,
        });
        let pipe = |label: &str, fs: &str, blend: Option<wgpu::BlendState>| {
            self.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(&pipe_layout),
                vertex: wgpu::VertexState { module: &self.shader, entry_point: Some("vs_bg"), compilation_options: Default::default(), buffers: &[] },
                primitive: wgpu::PrimitiveState::default(),
                depth_stencil: None,
                multisample: wgpu::MultisampleState::default(),
                fragment: Some(wgpu::FragmentState {
                    module: &self.shader,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState { format: LINEAR, blend, write_mask: wgpu::ColorWrites::ALL })],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        let params: Vec<wgpu::Buffer> = (0..=MAX_SCREENS)
            .map(|_| {
                self.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("plate screen"),
                    size: std::mem::size_of::<PlateParams>() as u64,
                    usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                })
            })
            .collect();
        let means: Vec<wgpu::TextureView> = (0..=MAX_SCREENS).map(|_| self.target("recording average", 1, 1, LINEAR)).collect();
        let groups = params
            .iter()
            .zip(&means)
            .map(|(buffer, mean)| {
                self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                    label: Some("plate screen"),
                    layout: &layout,
                    entries: &[
                        wgpu::BindGroupEntry { binding: 0, resource: buffer.as_entire_binding() },
                        wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(mean) },
                    ],
                })
            })
            .collect();
        Plate {
            base_pipe: pipe("plate", "fs_plate_base", None),
            mean_pipe: self.post_pipe("recording average", "fs_plate_mean", LINEAR, None),
            screen_pipe: pipe("plate screen", "fs_plate_screen", Some(ADD)),
            params,
            means,
            groups,
        }
    }

    /// Renders one frame of a pre-rendered scene at output time `t`: the plate, the recordings on
    /// its screens and their glow on the room, then Front titles and the post effects as for any
    /// frame. Lens blur doesn't apply (there is no depth); leave it off.
    pub fn render_plate(&self, t: f64, frame: &PlateFrame, output: &wgpu::TextureView) -> wgpu::SubmissionIndex {
        let (primary, ..) = self.scene_state_at(t);
        self.queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&primary));
        let visible = self.update_overlays(t);
        let p = self.plate.get_or_init(|| self.make_plate());
        let black = &self.black_view;
        let count = frame.screens.len().min(MAX_SCREENS);
        let mut enc = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("plate frame") });
        let room = PlateParams { view: frame.view, ..PlateParams::zeroed() };
        self.queue.write_buffer(&p.params[MAX_SCREENS], 0, bytemuck::bytes_of(&room));
        self.fullscreen_with(&mut enc, &p.base_pipe, [frame.plate, black, black], &self.linear, None, Some(&p.groups[MAX_SCREENS]));
        for (i, screen) in frame.screens.iter().take(count).enumerate() {
            let (Some(recording), Some(h)) = (screen.recording, homography(screen.corners)) else { continue };
            let params = PlateParams {
                h: [[h[0][0], h[0][1], h[0][2], 0.0], [h[1][0], h[1][1], h[1][2], 0.0], [h[2][0], h[2][1], h[2][2], 0.0]],
                slot: [i as f32, count as f32, screen.aspect.max(1e-3), (screen.quarter_turns % 4) as f32],
                light: [frame.brightness.max(0.0), screen.spill_gain.max(0.0), if frame.spill.is_some() { 1.0 } else { 0.0 }, 0.0],
                view: frame.view,
                crop: screen.crop,
            };
            self.queue.write_buffer(&p.params[i], 0, bytemuck::bytes_of(&params));
            self.fullscreen(&mut enc, &p.mean_pipe, [recording, black, black], &p.means[i], None);
            let sources = [recording, frame.matte, frame.spill.unwrap_or(black)];
            self.fullscreen_with(&mut enc, &p.screen_pipe, sources, &self.linear, Some((false, 1.0)), Some(&p.groups[i]));
        }
        let front = if self.encode_front(&mut enc, &visible, t, &[]) { &self.front } else { &self.black_view };
        // No lens blur, whatever the style or a camera move asks: the scene has no depth here.
        self.encode_post_lens(&mut enc, t, &self.linear, front, output, false);
        self.queue.submit([enc.finish()])
    }

    /// [`render_plate`](Self::render_plate) into an internal texture, as tightly packed RGBA8
    /// (sRGB) pixels. For stills and tests.
    pub fn render_plate_to_rgba(&self, t: f64, frame: &PlateFrame) -> Vec<u8> {
        let target = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("plate still"),
            size: wgpu::Extent3d { width: self.cfg.width, height: self.cfg.height, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: self.cfg.output_format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let idx = self.render_plate(t, frame, &target.create_view(&Default::default()));
        self.wait(idx);
        self.read_back(&target)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::EngineConfig;

    #[test]
    fn homography_takes_the_corners_to_the_pictures_corners() {
        let corners = [[0.22, 0.13], [0.62, 0.12], [0.61, 0.51], [0.23, 0.52]];
        let h = homography(corners).unwrap();
        let map = |p: [f32; 2]| {
            let w = h[2][0] * p[0] + h[2][1] * p[1] + h[2][2];
            [(h[0][0] * p[0] + h[0][1] * p[1] + h[0][2]) / w, (h[1][0] * p[0] + h[1][1] * p[1] + h[1][2]) / w]
        };
        for (c, uv) in corners.iter().zip([[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]]) {
            let got = map(*c);
            assert!((got[0] - uv[0]).abs() < 1e-4 && (got[1] - uv[1]).abs() < 1e-4, "{c:?} -> {got:?}");
        }
        assert!(homography([[0.1, 0.1], [0.2, 0.2], [0.3, 0.3], [0.4, 0.4]]).is_none());
    }

    fn solid(engine: &Engine, w: u32, h: u32, f: impl Fn(u32, u32) -> [u8; 4]) -> wgpu::TextureView {
        let mut px = Vec::with_capacity((w * h * 4) as usize);
        for y in 0..h {
            for x in 0..w {
                px.extend_from_slice(&f(x, y));
            }
        }
        engine.texture_from_rgba(w, h, &px).create_view(&Default::default())
    }

    /// A grey room with one screen over the frame's left half: the recording's picture lands
    /// there the right way up, the room is untouched elsewhere, and the glow adds the
    /// recording's average colour where the glow picture says.
    #[test]
    fn a_recording_lands_on_its_screen_and_glows_on_the_room() {
        let (w, h) = (64u32, 32u32);
        let mut cfg = EngineConfig::new(w, h, 1.0);
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let mut style = engine.cfg.style.clone();
        style.vignette = 0.0;
        style.grain_whole_frame = false;
        style.bloom = 0.0;
        // Left on: a scene is never blurred by the lens (it has no depth to blur by).
        style.lens_blur = 0.6;
        engine.set_style(style);
        let plate = solid(&engine, w, h, |_, _| [64, 64, 64, 255]);
        // Two screens' mattes stacked: the first covers the left half, the second nothing.
        let matte = solid(&engine, w, h * 2, |x, y| if y < h && x < w / 2 { [255; 4] } else { [0, 0, 0, 255] });
        // Glow, two side by side: the first lights the frame's right quarter at code 128.
        let spill = solid(&engine, 32, 8, |x, _| if (12..16).contains(&x) { [128, 128, 128, 255] } else { [0, 0, 0, 255] });
        // The recording: red on its left half, blue on its right.
        let rec = solid(&engine, 16, 16, |x, _| if x < 8 { [255, 0, 0, 255] } else { [0, 0, 255, 255] });
        let screens = [
            PlateScreen { recording: Some(&rec), corners: [[0.0, 0.0], [0.5, 0.0], [0.5, 1.0], [0.0, 1.0]], aspect: 1.0, spill_gain: 0.5, quarter_turns: 0, crop: [0.0, 0.0, 1.0, 1.0] },
            PlateScreen { recording: None, corners: [[0.6, 0.2], [0.8, 0.2], [0.8, 0.8], [0.6, 0.8]], aspect: 0.5, spill_gain: 0.2, quarter_turns: 0, crop: [0.0, 0.0, 1.0, 1.0] },
        ];
        let frame = PlateFrame { plate: &plate, matte: &matte, spill: Some(&spill), screens: &screens, brightness: 1.0, view: [0.0, 0.0, 1.0, 1.0] };
        let px = engine.render_plate_to_rgba(0.0, &frame);
        let at = |x: u32, y: u32| {
            let i = ((y * w + x) * 4) as usize;
            [px[i] as i32, px[i + 1] as i32, px[i + 2] as i32]
        };
        let near = |a: [i32; 3], b: [i32; 3]| a.iter().zip(b).all(|(p, q)| (p - q).abs() <= 3);
        // On the screen: the recording added to the room's grey, red then blue left to right.
        assert!(near(at(6, 16), [255, 64, 64]), "left of the screen {:?}", at(6, 16));
        assert!(near(at(26, 16), [64, 64, 255]), "right of the screen {:?}", at(26, 16));
        // Off the screen and out of the glow: the room as it was.
        assert!(near(at(40, 16), [64, 64, 64]), "the room {:?}", at(40, 16));
        // In the glow: grey plus (128/255)^2 * gain 0.5 * the recording's mean (half red, half blue).
        let lin = |c: f32| if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) };
        let enc = |c: f32| if c <= 0.0031308 { c * 12.92 } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 };
        let add = (128.0f32 / 255.0).powi(2) * 0.5 * 0.5;
        let lit = (enc(lin(64.0 / 255.0) + add) * 255.0).round() as i32;
        assert!(near(at(56, 16), [lit, 64, lit]), "the glow {:?}, expected {lit}", at(56, 16));
    }

    /// A recording cropped to its right half shows only that half, over the whole screen.
    #[test]
    fn a_cropped_recording_shows_only_its_kept_part() {
        let (w, h) = (64u32, 32u32);
        let mut cfg = EngineConfig::new(w, h, 1.0);
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let mut style = engine.cfg.style.clone();
        style.vignette = 0.0;
        style.grain_whole_frame = false;
        style.bloom = 0.0;
        engine.set_style(style);
        let plate = solid(&engine, w, h, |_, _| [0, 0, 0, 255]);
        let matte = solid(&engine, w, h, |_, _| [255; 4]);
        let rec = solid(&engine, 32, 16, |x, _| if x < 16 { [255, 0, 0, 255] } else if x < 24 { [0, 255, 0, 255] } else { [0, 0, 255, 255] });
        let screens = [PlateScreen {
            recording: Some(&rec),
            corners: [[0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0]],
            aspect: 1.0,
            spill_gain: 0.0,
            quarter_turns: 0,
            crop: [0.5, 0.0, 0.5, 1.0],
        }];
        let frame = PlateFrame { plate: &plate, matte: &matte, spill: None, screens: &screens, brightness: 1.0, view: [0.0, 0.0, 1.0, 1.0] };
        let px = engine.render_plate_to_rgba(0.0, &frame);
        let at = |x: u32, y: u32| {
            let i = ((y * w + x) * 4) as usize;
            [px[i] as i32, px[i + 1] as i32, px[i + 2] as i32]
        };
        let near = |a: [i32; 3], b: [i32; 3]| a.iter().zip(b).all(|(p, q)| (p - q).abs() <= 3);
        assert!(near(at(12, 16), [0, 255, 0]), "left {:?}", at(12, 16));
        assert!(near(at(52, 16), [0, 0, 255]), "right {:?}", at(52, 16));
    }

    /// Showing the plate's left half only: the screen (which covers that half) fills the frame.
    #[test]
    fn a_narrowed_view_moves_in_on_the_plate() {
        let (w, h) = (64u32, 32u32);
        let mut cfg = EngineConfig::new(w, h, 1.0);
        cfg.msaa = 1;
        let Ok(mut engine) = Engine::new(cfg) else { return };
        let mut style = engine.cfg.style.clone();
        style.vignette = 0.0;
        style.grain_whole_frame = false;
        style.bloom = 0.0;
        engine.set_style(style);
        let plate = solid(&engine, w, h, |x, _| if x < w / 2 { [64, 64, 64, 255] } else { [200, 200, 200, 255] });
        let matte = solid(&engine, w, h, |x, _| if x < w / 2 { [255; 4] } else { [0, 0, 0, 255] });
        let rec = solid(&engine, 16, 16, |x, _| if x < 8 { [255, 0, 0, 255] } else { [0, 0, 255, 255] });
        let screens = [PlateScreen { recording: Some(&rec), corners: [[0.0, 0.0], [0.5, 0.0], [0.5, 1.0], [0.0, 1.0]], aspect: 1.0, spill_gain: 0.0, quarter_turns: 0, crop: [0.0, 0.0, 1.0, 1.0] }];
        let frame = PlateFrame { plate: &plate, matte: &matte, spill: None, screens: &screens, brightness: 1.0, view: [0.0, 0.0, 0.5, 1.0] };
        let px = engine.render_plate_to_rgba(0.0, &frame);
        let at = |x: u32, y: u32| {
            let i = ((y * w + x) * 4) as usize;
            [px[i] as i32, px[i + 1] as i32, px[i + 2] as i32]
        };
        let near = |a: [i32; 3], b: [i32; 3]| a.iter().zip(b).all(|(p, q)| (p - q).abs() <= 3);
        assert!(near(at(12, 16), [255, 64, 64]), "left quarter {:?}", at(12, 16));
        assert!(near(at(52, 16), [64, 64, 255]), "right quarter {:?}", at(52, 16));
    }
}
