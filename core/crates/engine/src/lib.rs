//! Offscreen wgpu renderer for device-mockup demo videos.
//!
//! The engine never decodes or encodes video. The host hands it an input texture (a video frame)
//! and an output texture, and a time `t`. Rendering is a pure function of `t` and the input frame.

pub mod camera;
pub mod mesh;
pub mod motion;
pub mod overlay;
pub mod palette;
pub mod touch;
pub mod touch_detect;

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

pub use motion::{Pose, Preset};
pub use palette::Rgb;
pub use camera::{CameraKey, CameraMove, Ease, MoveKind};
pub use overlay::{Anim, Depth, OverlayLayer};
pub use touch::{TouchPoint, TouchTrack};
pub use wgpu;

#[derive(Debug, thiserror::Error)]
pub enum EngineError {
    #[error("no Metal GPU adapter: {0}")]
    NoAdapter(String),
    #[error("could not open GPU device: {0}")]
    Device(String),
}

#[derive(Clone, Debug)]
pub struct EngineConfig {
    pub width: u32,
    pub height: u32,
    /// Width / height of the video that goes on the screen.
    pub screen_aspect: f32,
    pub background: Background,
    pub style: Style,
    /// sRGB colours, 0..1. Gradient stops (Solid uses `bg_top`); for every background they also
    /// tint reflections and the shadow.
    pub bg_top: [f32; 3],
    pub bg_bottom: [f32; 3],
    pub preset: Preset,
    pub msaa: u32,
    /// Clockwise quarter turns to apply to the input frame for display (track preferredTransform).
    pub input_quarter_turns: u32,
    /// Part of the displayed video shown on the screen: x, y, width, height (0..1, y down).
    /// `screen_aspect` must be the aspect of this part.
    pub crop: [f32; 4],
    /// Must be an *_srgb format; the shaders output linear colour.
    pub output_format: wgpu::TextureFormat,
}

/// Look controls that can change while rendering (see [`Engine::set_style`]).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Style {
    /// 0..1, from nearly square to very round corners.
    pub corner_radius: f32,
    /// Share of the frame height the resting phone fills (0.3..0.95). Lower means more padding.
    pub device_scale: f32,
    /// 0..1, from a crisp contact shadow to a wide, diffuse one.
    pub shadow_softness: f32,
    /// 0..1.
    pub shadow_opacity: f32,
    /// Where the light comes from, in degrees clockwise from straight up (shadow falls opposite).
    pub light_angle_deg: f32,
    /// Floor reflection under the device, 0 (off) ..1.
    pub reflection: f32,
    /// Flat device: a thin, matte 2D-style bezel instead of the 3D metal-and-glass phone.
    pub flat: bool,
    /// Motion clock multiplier (1 = as designed).
    pub motion_speed: f32,
    /// Spring bounciness 0..1 (0.5 = as designed).
    pub motion_bounce: f32,
    /// Tap ripple size 0 (off) ..1.
    pub ripple_size: f32,
    /// sRGB ripple colour, used unless `ripple_auto_color`.
    pub ripple_color: [f32; 3],
    /// Tint ripples from the background palette.
    pub ripple_auto_color: bool,
    /// Paint over touch indicators that were recorded into the video.
    pub hide_indicators: bool,
    /// Auto-zoom towards taps, 0 (off) ..1.
    pub auto_zoom: f32,
    /// Seconds to stay zoomed in after the last tap of a cluster.
    pub zoom_hold: f32,
    /// Seconds before the motion preset starts (an intro card covers the start).
    pub motion_delay: f32,
    /// Where the resting device sits: its centre's offset from the frame centre, as fractions
    /// of the frame width (x, right) and height (y, down). A lens shift, so perspective is kept.
    pub device_x: f32,
    pub device_y: f32,
    /// Resting turn of the device on top of the preset's motion, degrees: yaw (screen faces
    /// right when positive), pitch (top tips back) and roll (clockwise).
    pub device_yaw_deg: f32,
    pub device_pitch_deg: f32,
    pub device_roll_deg: f32,
}

impl Default for Style {
    fn default() -> Self {
        Style {
            corner_radius: 0.42,
            device_scale: 0.78,
            shadow_softness: 0.5,
            shadow_opacity: 0.75,
            light_angle_deg: -35.0,
            reflection: 0.0,
            flat: false,
            motion_speed: 1.0,
            motion_bounce: 0.5,
            ripple_size: 0.4,
            ripple_color: [1.0, 1.0, 1.0],
            ripple_auto_color: true,
            hide_indicators: false,
            auto_zoom: 0.0,
            zoom_hold: 1.0,
            motion_delay: 0.0,
            device_x: 0.0,
            device_y: 0.0,
            device_yaw_deg: 0.0,
            device_pitch_deg: 0.0,
            device_roll_deg: 0.0,
        }
    }
}

impl Style {
    fn corner_r(&self) -> f32 {
        0.05 + 0.2 * self.corner_radius.clamp(0.0, 1.0)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Background {
    Solid,
    Gradient,
    /// RGBA8 sRGB pixels, cover-fitted to the frame.
    Image { width: u32, height: u32, rgba: Vec<u8> },
    /// The video itself, heavily blurred and dimmed, filling the frame.
    BlurredVideo,
}

impl Background {
    fn mode(&self) -> f32 {
        match self {
            Background::Solid => 0.0,
            Background::Gradient => 1.0,
            Background::Image { .. } => 2.0,
            Background::BlurredVideo => 3.0,
        }
    }
}

impl EngineConfig {
    pub fn new(width: u32, height: u32, screen_aspect: f32) -> Self {
        EngineConfig {
            width,
            height,
            screen_aspect,
            background: Background::Gradient,
            style: Style::default(),
            bg_top: [0.36, 0.42, 0.98],
            bg_bottom: [0.09, 0.07, 0.25],
            preset: Preset::TiltSlide,
            msaa: 4,
            input_quarter_turns: 0,
            crop: [0.0, 0.0, 1.0, 1.0],
            output_format: wgpu::TextureFormat::Bgra8UnormSrgb,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct Globals {
    view_proj: [[f32; 4]; 4],
    model: [[f32; 4]; 4],
    cam_pos: [f32; 4],
    light_dir: [f32; 4],
    bg_top: [f32; 4],
    bg_bottom: [f32; 4],
    screen_uv: [f32; 4],
    phone: [f32; 4],
    shadow: [f32; 4],
    resolution: [f32; 4],
    bg_params: [f32; 4],
    style: [f32; 4],
    mirror: [[f32; 4]; 4],
    refl: [f32; 4],
    touches: [[f32; 4]; 2 * touch::MAX_VISIBLE],
    censor: [[f32; 4]; MAX_CENSORS],
    /// count, blur radius (screen heights), unused x2
    censor_params: [f32; 4],
    /// ripple base radius, indicator radius, count, unused
    touch_params: [f32; 4],
    ripple_color: [f32; 4],
}

struct GpuMesh {
    vertices: wgpu::Buffer,
    indices: wgpu::Buffer,
    count: u32,
}

pub struct Engine {
    device: wgpu::Device,
    queue: wgpu::Queue,
    cfg: EngineConfig,
    dims: mesh::PhoneDims,
    globals: wgpu::Buffer,
    globals_bg: wgpu::BindGroup,
    video_layout: wgpu::BindGroupLayout,
    sampler: wgpu::Sampler,
    bg_pipe: wgpu::RenderPipeline,
    shadow_pipe: wgpu::RenderPipeline,
    phone_pipe: wgpu::RenderPipeline,
    screen_pipe: wgpu::RenderPipeline,
    reflect_body_pipe: wgpu::RenderPipeline,
    reflect_screen_pipe: wgpu::RenderPipeline,
    /// Linear float scene texture and encode pass, for float (10-bit) outputs.
    encode: Option<(wgpu::TextureView, wgpu::RenderPipeline)>,
    touches: Vec<TouchTrack>,
    /// Added to output time to get input-video time (the trim start).
    touch_offset: f64,
    /// Radius of recorded touch indicators, in screen heights (for hiding them).
    indicator_radius: f32,
    body: GpuMesh,
    screen: GpuMesh,
    msaa_view: Option<wgpu::TextureView>,
    depth_view: wgpu::TextureView,
    /// Background image, or a 1x1 placeholder when there is none.
    bg_view: wgpu::TextureView,
    bg_aspect: f32,
    /// Small blurred copy of the video, for `Background::BlurredVideo`.
    blur: Option<(wgpu::TextureView, wgpu::RenderPipeline)>,
    overlay_layout: wgpu::BindGroupLayout,
    overlay_flat_pipe: wgpu::RenderPipeline,
    overlay_scene_pipe: wgpu::RenderPipeline,
    overlays: Vec<GpuOverlay>,
    camera_moves: Vec<CameraMove>,
    censors: Vec<Censor>,
}

struct GpuOverlay {
    layer: OverlayLayer,
    params: wgpu::Buffer,
    group: wgpu::BindGroup,
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct OverlayParams {
    /// Flat: NDC centre; scene: world centre. w: 1 for scene layers.
    center: [f32; 4],
    /// Half size: NDC (flat) or world (scene).
    half: [f32; 4],
    /// opacity, blur (texels), reveal, unused
    fx: [f32; 4],
    /// 1/width, 1/height of the picture
    texel: [f32; 4],
}

fn srgb_to_linear(c: f32) -> f32 {
    if c <= 0.04045 {
        c / 12.92
    } else {
        ((c + 0.055) / 1.055).powf(2.4)
    }
}

fn lin4(c: [f32; 3]) -> [f32; 4] {
    [srgb_to_linear(c[0]), srgb_to_linear(c[1]), srgb_to_linear(c[2]), 1.0]
}

const DEPTH: wgpu::TextureFormat = wgpu::TextureFormat::Depth32Float;
const SHADOW_PLANE_Z: f32 = -0.75;
const FOV_Y_DEG: f32 = 30.0;
const MAX_CENSORS: usize = 8;

/// A rectangle of the video blurred out for a span of video time.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Censor {
    /// x, y, width, height in displayed-video coordinates (0..1, y down).
    pub rect: [f32; 4],
    /// Video seconds (the same clock as touches).
    pub start: f64,
    pub end: f64,
}
/// Gap between the resting device's bottom edge and the reflective floor.
const FLOOR_GAP: f32 = 0.05;

impl Engine {
    pub fn new(cfg: EngineConfig) -> Result<Self, EngineError> {
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor {
            backends: wgpu::Backends::METAL,
            ..wgpu::InstanceDescriptor::new_without_display_handle()
        });
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            ..Default::default()
        }))
        .map_err(|e| EngineError::NoAdapter(e.to_string()))?;
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            label: Some("demo-animator"),
            required_limits: wgpu::Limits {
                max_texture_dimension_2d: 8192,
                ..wgpu::Limits::default()
            },
            ..Default::default()
        }))
        .map_err(|e| EngineError::Device(e.to_string()))?;
        Ok(Self::with_device(device, queue, cfg))
    }

    pub fn with_device(device: wgpu::Device, queue: wgpu::Queue, cfg: EngineConfig) -> Self {
        let dims = mesh::PhoneDims::for_screen_aspect(cfg.screen_aspect, cfg.style.corner_r(), cfg.style.flat);
        // Float outputs (10-bit export) render linear into a float target, then an encode pass
        // writes sRGB-encoded values; 8-bit sRGB outputs let the hardware encode.
        let encoded_output = cfg.output_format == wgpu::TextureFormat::Rgba16Float;
        let scene_format = cfg.output_format;
        let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("scene"),
            source: wgpu::ShaderSource::Wgsl(include_str!("scene.wgsl").into()),
        });

        let globals = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("globals"),
            size: std::mem::size_of::<Globals>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let globals_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("globals"),
            entries: &[wgpu::BindGroupLayoutEntry {
                binding: 0,
                visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                ty: wgpu::BindingType::Buffer {
                    ty: wgpu::BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                },
                count: None,
            }],
        });
        let globals_bg = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("globals"),
            layout: &globals_layout,
            entries: &[wgpu::BindGroupEntry { binding: 0, resource: globals.as_entire_binding() }],
        });
        let video_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("video"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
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
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("video"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            address_mode_u: wgpu::AddressMode::ClampToEdge,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            ..Default::default()
        });

        let layout0 = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("globals only"),
            bind_group_layouts: &[Some(&globals_layout)],
            immediate_size: 0,
        });
        let layout1 = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("globals + video"),
            bind_group_layouts: &[Some(&globals_layout), Some(&video_layout)],
            immediate_size: 0,
        });

        let multisample = wgpu::MultisampleState { count: cfg.msaa, ..Default::default() };
        let vertex_layout = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<mesh::Vertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Float32],
        };
        let depth_state = |write: bool, compare: wgpu::CompareFunction| wgpu::DepthStencilState {
            format: DEPTH,
            depth_write_enabled: Some(write),
            depth_compare: Some(compare),
            stencil: Default::default(),
            bias: Default::default(),
        };
        let pipeline_with = |label: &str,
                             layout: &wgpu::PipelineLayout,
                             vs: &str,
                             fs: &str,
                             buffers: &[Option<wgpu::VertexBufferLayout>],
                             blend: Option<wgpu::BlendState>,
                             depth: wgpu::DepthStencilState,
                             cull: Option<wgpu::Face>| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(label),
                layout: Some(layout),
                vertex: wgpu::VertexState {
                    module: &shader,
                    entry_point: Some(vs),
                    compilation_options: Default::default(),
                    buffers,
                },
                primitive: wgpu::PrimitiveState { cull_mode: cull, ..Default::default() },
                depth_stencil: Some(depth),
                multisample,
                fragment: Some(wgpu::FragmentState {
                    module: &shader,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState {
                        format: scene_format,
                        blend,
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        let pipeline = |label: &str,
                        layout: &wgpu::PipelineLayout,
                        vs: &str,
                        fs: &str,
                        buffers: &[Option<wgpu::VertexBufferLayout>],
                        blend: Option<wgpu::BlendState>,
                        depth: wgpu::DepthStencilState| {
            pipeline_with(label, layout, vs, fs, buffers, blend, depth, None)
        };
        let bg_pipe = pipeline("bg", &layout1, "vs_bg", "fs_bg", &[], None, depth_state(false, wgpu::CompareFunction::Always));
        let shadow_pipe = pipeline(
            "shadow",
            &layout0,
            "vs_shadow",
            "fs_shadow",
            &[],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::Always),
        );
        let phone_pipe = pipeline(
            "phone",
            &layout0,
            "vs_phone",
            "fs_phone",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::Less),
        );
        let screen_pipe = pipeline(
            "screen",
            &layout1,
            "vs_phone",
            "fs_screen",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::LessEqual),
        );
        // Mirrored geometry flips winding, so culling front faces keeps the visible side.
        let reflect_body_pipe = pipeline_with(
            "reflection body",
            &layout1,
            "vs_reflect",
            "fs_reflect_phone",
            &[Some(vertex_layout.clone())],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::Always),
            Some(wgpu::Face::Front),
        );
        let reflect_screen_pipe = pipeline_with(
            "reflection screen",
            &layout1,
            "vs_reflect",
            "fs_reflect_screen",
            &[Some(vertex_layout)],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::Always),
            Some(wgpu::Face::Front),
        );

        let overlay_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("overlay"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::VERTEX | wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                    count: None,
                },
            ],
        });
        let layout_overlay = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("globals + overlay"),
            bind_group_layouts: &[Some(&globals_layout), Some(&overlay_layout)],
            immediate_size: 0,
        });
        let overlay_flat_pipe = pipeline_with(
            "overlay flat",
            &layout_overlay,
            "vs_overlay",
            "fs_overlay",
            &[],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::Always),
            None,
        );
        let overlay_scene_pipe = pipeline_with(
            "overlay scene",
            &layout_overlay,
            "vs_overlay",
            "fs_overlay",
            &[],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::LessEqual),
            None,
        );

        let body = upload_mesh(&device, mesh::phone_body(&dims), "body");
        let screen = upload_mesh(&device, mesh::phone_screen(&dims), "screen");

        let size = wgpu::Extent3d { width: cfg.width, height: cfg.height, depth_or_array_layers: 1 };
        let msaa_view = (cfg.msaa > 1).then(|| {
            device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some("msaa color"),
                    size,
                    mip_level_count: 1,
                    sample_count: cfg.msaa,
                    dimension: wgpu::TextureDimension::D2,
                    format: scene_format,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                    view_formats: &[],
                })
                .create_view(&Default::default())
        });
        let depth_view = device
            .create_texture(&wgpu::TextureDescriptor {
                label: Some("depth"),
                size,
                mip_level_count: 1,
                sample_count: cfg.msaa,
                dimension: wgpu::TextureDimension::D2,
                format: DEPTH,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
                view_formats: &[],
            })
            .create_view(&Default::default());

        let (bg_view, bg_aspect) = match &cfg.background {
            Background::Image { width, height, rgba } if rgba.len() == (*width * *height * 4) as usize => (
                rgba_texture(&device, &queue, *width, *height, rgba).create_view(&Default::default()),
                *width as f32 / *height as f32,
            ),
            _ => (rgba_texture(&device, &queue, 1, 1, &[255, 255, 255, 255]).create_view(&Default::default()), 1.0),
        };
        let blur = (cfg.background == Background::BlurredVideo).then(|| {
            let bh = ((20.0 / cfg.screen_aspect).round() as u32).clamp(1, 256);
            let view = device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some("blurred video"),
                    size: wgpu::Extent3d { width: 20, height: bh, depth_or_array_layers: 1 },
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Rgba16Float,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                })
                .create_view(&Default::default());
            let pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some("downsample"),
                layout: Some(&layout1),
                vertex: wgpu::VertexState {
                    module: &shader,
                    entry_point: Some("vs_bg"),
                    compilation_options: Default::default(),
                    buffers: &[],
                },
                primitive: wgpu::PrimitiveState::default(),
                depth_stencil: None,
                multisample: wgpu::MultisampleState::default(),
                fragment: Some(wgpu::FragmentState {
                    module: &shader,
                    entry_point: Some("fs_downsample"),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState {
                        format: wgpu::TextureFormat::Rgba16Float,
                        blend: None,
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                multiview_mask: None,
                cache: None,
            });
            (view, pipe)
        });

        let encode = encoded_output.then(|| {
            let view = device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some("linear scene"),
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Rgba16Float,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                })
                .create_view(&Default::default());
            let pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some("encode"),
                layout: Some(&layout1),
                vertex: wgpu::VertexState {
                    module: &shader,
                    entry_point: Some("vs_bg"),
                    compilation_options: Default::default(),
                    buffers: &[],
                },
                primitive: wgpu::PrimitiveState::default(),
                depth_stencil: None,
                multisample: wgpu::MultisampleState::default(),
                fragment: Some(wgpu::FragmentState {
                    module: &shader,
                    entry_point: Some("fs_encode"),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState {
                        format: wgpu::TextureFormat::Rgba16Float,
                        blend: None,
                        write_mask: wgpu::ColorWrites::ALL,
                    })],
                }),
                multiview_mask: None,
                cache: None,
            });
            (view, pipe)
        });

        Engine {
            device,
            queue,
            cfg,
            reflect_body_pipe,
            reflect_screen_pipe,
            encode,
            touches: Vec::new(),
            touch_offset: 0.0,
            indicator_radius: 0.03,
            dims,
            globals,
            globals_bg,
            video_layout,
            sampler,
            bg_pipe,
            shadow_pipe,
            phone_pipe,
            screen_pipe,
            body,
            screen,
            msaa_view,
            depth_view,
            bg_view,
            bg_aspect,
            blur,
            overlay_layout,
            overlay_flat_pipe,
            overlay_scene_pipe,
            overlays: Vec::new(),
            camera_moves: Vec::new(),
            censors: Vec::new(),
        }
    }

    pub fn device(&self) -> &wgpu::Device {
        &self.device
    }

    pub fn queue(&self) -> &wgpu::Queue {
        &self.queue
    }

    pub fn config(&self) -> &EngineConfig {
        &self.cfg
    }

    /// Changes the look without rebuilding pipelines; the phone mesh is rebuilt only when the
    /// corner radius changes.
    pub fn set_style(&mut self, style: Style) {
        if style.corner_r() != self.cfg.style.corner_r() || style.flat != self.cfg.style.flat {
            self.dims = mesh::PhoneDims::for_screen_aspect(self.cfg.screen_aspect, style.corner_r(), style.flat);
            self.body = upload_mesh(&self.device, mesh::phone_body(&self.dims), "body");
            self.screen = upload_mesh(&self.device, mesh::phone_screen(&self.dims), "screen");
        }
        self.cfg.style = style;
    }

    /// Sets the touches to draw ripples for (and zoom towards). Track times are seconds of the
    /// input video; `offset` is the input time at output time 0 (the trim start).
    pub fn set_touches(&mut self, tracks: Vec<TouchTrack>, offset: f64, indicator_radius: f32) {
        self.touches = tracks.into_iter().filter(|t| !t.points.is_empty()).collect();
        self.touch_offset = offset;
        self.indicator_radius = indicator_radius;
    }

    /// Where an output pixel lands on the device screen at time `t`: normalized video coordinates
    /// (x right, y down), or None if the point is off the screen. `x`, `y` are 0..1 of the output.
    pub fn screen_point(&self, t: f64, x: f32, y: f32) -> Option<[f32; 2]> {
        let g = self.globals_at(t);
        let inv = (Mat4::from_cols_array_2d(&g.view_proj)).inverse();
        let ndc = glam::Vec2::new(x * 2.0 - 1.0, 1.0 - y * 2.0);
        let near = inv.project_point3(Vec3::new(ndc.x, ndc.y, 0.0));
        let far = inv.project_point3(Vec3::new(ndc.x, ndc.y, 1.0));
        let to_local = Mat4::from_cols_array_2d(&g.model).inverse();
        let (a, b) = (to_local.transform_point3(near), to_local.transform_point3(far));
        let z = self.dims.half_depth + 0.0008;
        if (b.z - a.z).abs() < 1e-6 {
            return None;
        }
        let s = (z - a.z) / (b.z - a.z);
        let p = a + (b - a) * s;
        let sh = self.dims.screen_half();
        let u = (p.x + sh.x) / (2.0 * sh.x);
        let v = 1.0 - (p.y + sh.y) / (2.0 * sh.y);
        let [cx, cy, cw, ch] = self.cfg.crop;
        ((0.0..=1.0).contains(&u) && (0.0..=1.0).contains(&v)).then_some([cx + u * cw, cy + v * ch])
    }

    /// The inverse of `screen_point`: where a point of the device screen (normalized video
    /// coordinates, x right, y down) appears in the output at time `t`, as 0..1 of the output.
    /// None when the point is behind the camera.
    pub fn frame_point(&self, t: f64, x: f32, y: f32) -> Option<[f32; 2]> {
        let g = self.globals_at(t);
        let [cx, cy, cw, ch] = self.cfg.crop;
        let (u, v) = ((x - cx) / cw.max(1e-3), (y - cy) / ch.max(1e-3));
        let sh = self.dims.screen_half();
        let local = Vec3::new(u * 2.0 * sh.x - sh.x, (1.0 - v) * 2.0 * sh.y - sh.y, self.dims.half_depth + 0.0008);
        let world = Mat4::from_cols_array_2d(&g.model).transform_point3(local);
        let clip = Mat4::from_cols_array_2d(&g.view_proj) * world.extend(1.0);
        if clip.w <= 1e-6 {
            return None;
        }
        Some([(clip.x / clip.w + 1.0) / 2.0, (1.0 - clip.y / clip.w) / 2.0])
    }

    /// Displayed-video coordinates to screen coordinates (they differ when cropped).
    fn display_to_screen(&self, [x, y]: [f32; 2]) -> [f32; 2] {
        let [cx, cy, cw, ch] = self.cfg.crop;
        [(x - cx) / cw.max(1e-3), (y - cy) / ch.max(1e-3)]
    }

    /// Replaces the blurred-out regions (video seconds, like touches).
    pub fn set_censors(&mut self, censors: Vec<Censor>) {
        self.censors = censors;
    }

    /// Replaces the camera moves on the timeline (output seconds).
    pub fn set_camera_moves(&mut self, moves: Vec<CameraMove>) {
        self.camera_moves = moves;
    }

    /// Replaces the overlay layers (titles, cards). Pictures are uploaded once here.
    pub fn set_overlays(&mut self, layers: Vec<OverlayLayer>) {
        self.overlays = layers
            .into_iter()
            .filter(|l| l.width > 0 && l.height > 0 && l.rgba.len() >= (l.width * l.height * 4) as usize)
            .map(|layer| {
                let view = rgba_texture(&self.device, &self.queue, layer.width, layer.height, &layer.rgba)
                    .create_view(&Default::default());
                let params = self.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("overlay params"),
                    size: std::mem::size_of::<OverlayParams>() as u64,
                    usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                });
                let group = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                    label: Some("overlay"),
                    layout: &self.overlay_layout,
                    entries: &[
                        wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&view) },
                        wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                        wgpu::BindGroupEntry { binding: 2, resource: params.as_entire_binding() },
                    ],
                });
                GpuOverlay { layer: OverlayLayer { rgba: Vec::new(), ..layer }, params, group }
            })
            .collect();
    }

    /// Resting camera distance and vertical lift (no zoom), shared by the scene and scene layers.
    fn rest_framing(&self) -> (f32, f32) {
        let aspect = self.cfg.width as f32 / self.cfg.height as f32;
        let with_reflection = self.cfg.style.reflection.clamp(0.0, 1.0) > 0.0;
        let fill = self.cfg.style.device_scale.clamp(0.3, 0.95) * if with_reflection { 0.8 } else { 1.0 };
        let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
        let dist_h = self.dims.half_h / fill / tan_half;
        let dist_w = self.dims.half_w / (fill * 0.8) / (tan_half * aspect);
        let lift = if with_reflection { 0.3 * self.dims.half_h } else { 0.0 };
        (dist_h.max(dist_w), lift)
    }

    /// Writes this frame's placement for each visible overlay; returns which are visible.
    fn update_overlays(&self, t: f64) -> Vec<bool> {
        let aspect = self.cfg.width as f32 / self.cfg.height as f32;
        let (dist, lift) = self.rest_framing();
        let half_h_world = dist * (FOV_Y_DEG.to_radians() * 0.5).tan();
        self.overlays
            .iter()
            .map(|o| {
                let Some(st) = o.layer.state_at(t) else { return false };
                let l = &o.layer;
                let pic_aspect = l.width as f32 / l.height as f32;
                let (cx, cy) = (l.x + st.dx, l.y + st.dy);
                let hy = l.size * st.scale;
                let p = if l.depth == Depth::Scene {
                    OverlayParams {
                        center: [(cx - 0.5) * 2.0 * half_h_world * aspect, (0.5 - cy) * 2.0 * half_h_world - lift, 0.0, 1.0],
                        half: [hy * half_h_world * pic_aspect, hy * half_h_world, 0.0, 0.0],
                        fx: [st.opacity, st.blur, st.reveal, 0.0],
                        texel: [1.0 / l.width as f32, 1.0 / l.height as f32, 0.0, 0.0],
                    }
                } else {
                    OverlayParams {
                        center: [cx * 2.0 - 1.0, 1.0 - cy * 2.0, 0.0, 0.0],
                        half: [hy * pic_aspect / aspect, hy, 0.0, 0.0],
                        fx: [st.opacity, st.blur, st.reveal, 0.0],
                        texel: [1.0 / l.width as f32, 1.0 / l.height as f32, 0.0, 0.0],
                    }
                };
                self.queue.write_buffer(&o.params, 0, bytemuck::bytes_of(&p));
                true
            })
            .collect()
    }

    /// Changes the motion preset (cheap: it only affects the per-frame uniforms).
    pub fn set_preset(&mut self, preset: Preset) {
        self.cfg.preset = preset;
    }

    fn globals_at(&self, t: f64) -> Globals {
        let aspect = self.cfg.width as f32 / self.cfg.height as f32;
        // Frame the resting phone so it fills `device_scale` of the height, or a bit less of the
        // width on narrow outputs.
        // A reflection needs room below the device: shrink it a little and look lower.
        let reflection = self.cfg.style.reflection.clamp(0.0, 1.0);
        let with_reflection = reflection > 0.0;
        let fill = self.cfg.style.device_scale.clamp(0.3, 0.95) * if with_reflection { 0.8 } else { 1.0 };
        let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
        let dist_h = self.dims.half_h / fill / tan_half;
        let dist_w = self.dims.half_w / (fill * 0.8) / (tan_half * aspect);
        let lift = if with_reflection { 0.3 * self.dims.half_h } else { 0.0 };
        let pose = self.cfg.preset.pose_tuned(
            (t - self.cfg.style.motion_delay.max(0.0) as f64).max(0.0),
            self.cfg.style.motion_speed as f64,
            self.cfg.style.motion_bounce as f64,
        );
        let st = &self.cfg.style;
        let model = Mat4::from_translation(Vec3::new(pose.x, pose.y, pose.z))
            * Mat4::from_rotation_y(st.device_yaw_deg.to_radians())
            * Mat4::from_rotation_x(-st.device_pitch_deg.to_radians())
            * Mat4::from_rotation_z(-st.device_roll_deg.to_radians())
            * Mat4::from_rotation_y(pose.yaw)
            * Mat4::from_rotation_x(pose.pitch)
            * Mat4::from_rotation_z(pose.roll);
        let video_t = t + self.touch_offset;
        // Auto-zoom: glide the camera towards the tapped point and closer, then back.
        let mut target = Vec3::new(0.0, -lift, 0.0);
        let mut dist = dist_h.max(dist_w);
        // How far a zoom has taken over; the off-centre placement fades out so zooms stay centred.
        let mut focus_k = 0.0f32;
        let zoom = self.cfg.style.auto_zoom.clamp(0.0, 1.0);
        if zoom > 0.0 && !self.touches.is_empty() {
            let (k, [du, dv]) = touch::zoom_at(&self.touches, video_t, self.cfg.style.zoom_hold.max(0.0) as f64);
            let [u, v] = self.display_to_screen([du, dv]);
            if k > 0.0 {
                let sh = self.dims.screen_half();
                let focus = model.transform_point3(Vec3::new((u * 2.0 - 1.0) * sh.x, (1.0 - v * 2.0) * sh.y, self.dims.half_depth));
                target = target.lerp(focus, k);
                dist = dist * (1.0 - k) + dist / (1.0 + 1.8 * zoom) * k;
                focus_k = focus_k.max(k);
            }
        }
        // Timeline camera moves: frame a screen area, orbit, push in or out, sweep.
        let cm = camera::offset_at(&self.camera_moves, t);
        if let Some((k, [drx, dry, drw, drh])) = cm.area {
            let [rx, ry] = self.display_to_screen([drx, dry]);
            let (rw, rh) = (drw / self.cfg.crop[2].max(1e-3), drh / self.cfg.crop[3].max(1e-3));
            let sh = self.dims.screen_half();
            let (u, v) = (rx + rw * 0.5, ry + rh * 0.5);
            let focus = model.transform_point3(Vec3::new((u * 2.0 - 1.0) * sh.x, (1.0 - v * 2.0) * sh.y, self.dims.half_depth));
            // Distance at which the rectangle fills 85% of the frame (whichever side is tighter).
            let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
            let need_h = rh.max(0.02) * sh.y / 0.85 / tan_half;
            let need_w = rw.max(0.02) * sh.x / 0.85 / (tan_half * aspect);
            let fit = need_h.max(need_w).clamp(dist * 0.15, dist);
            target = target.lerp(focus, k);
            dist = dist * (1.0 - k) + fit * k;
            focus_k = focus_k.max(k);
        }
        dist *= cm.dist_scale;
        // Keyframed camera: look at another part of the device.
        target += Vec3::new(cm.pan[0], -cm.pan[1], 0.0) * (2.0 * self.dims.half_h);
        // Lens: a narrower view from further away keeps the framing and flattens perspective.
        let lens = cm.lens.clamp(0.3, 5.0);
        let fov_y = 2.0 * ((FOV_Y_DEG.to_radians() * 0.5).tan() / lens).atan();
        dist *= lens;
        let far = (dist * 4.0).max(50.0);
        let orbit = Mat4::from_rotation_y(cm.yaw) * Mat4::from_rotation_x(-cm.pitch);
        let cam = target + orbit.transform_vector3(Vec3::new(0.0, 0.0, dist));
        // Lens shift: moves the whole rendered scene in the frame without changing its perspective.
        let shift = 1.0 - focus_k;
        let (sx, sy) = (st.device_x.clamp(-0.5, 0.5) * 2.0 * shift, -st.device_y.clamp(-0.5, 0.5) * 2.0 * shift);
        let proj = Mat4::from_translation(Vec3::new(sx, sy, 0.0)) * Mat4::perspective_rh(fov_y, aspect, 0.1, far);
        let up = if cm.roll.abs() > 1e-6 { Mat4::from_axis_angle((target - cam).normalize(), -cm.roll).transform_vector3(Vec3::Y) } else { Vec3::Y };
        let view = Mat4::look_at_rh(cam, target, up);
        let r0 = if self.cfg.style.ripple_size > 0.0 { 0.012 + 0.045 * self.cfg.style.ripple_size.min(1.0) } else { 0.0 };
        let mut touches = [[0.0f32; 4]; 2 * touch::MAX_VISIBLE];
        let visible = touch::ripple_uniforms(&self.touches, video_t, r0, self.cfg.style.hide_indicators);
        for (i, pair) in visible.iter().enumerate() {
            touches[2 * i] = pair[0];
            touches[2 * i + 1] = pair[1];
        }
        let mut censor = [[0.0f32; 4]; MAX_CENSORS];
        let mut censor_count = 0;
        for c in self.censors.iter().filter(|c| video_t >= c.start && video_t < c.end).take(MAX_CENSORS) {
            censor[censor_count] = c.rect;
            censor_count += 1;
        }
        let ripple_rgb = if self.cfg.style.ripple_auto_color {
            // The palette's accent as is: saturated enough to read on white and on dark screens.
            self.cfg.bg_top
        } else {
            self.cfg.style.ripple_color
        };
        let floor_y = -(self.dims.half_h + FLOOR_GAP);
        let a = self.cfg.style.light_angle_deg.to_radians();
        let light = Vec3::new(a.sin() * 0.79, a.cos() * 0.79, 1.0).normalize();
        Globals {
            view_proj: (proj * view).to_cols_array_2d(),
            model: model.to_cols_array_2d(),
            cam_pos: [cam.x, cam.y, cam.z, 1.0],
            light_dir: [light.x, light.y, light.z, 0.0],
            bg_top: lin4(self.cfg.bg_top),
            bg_bottom: lin4(self.cfg.bg_bottom),
            screen_uv: {
                let [cx, cy, cw, ch] = self.cfg.crop;
                [cw, ch, cx + cw * 0.5 - 0.5, cy + ch * 0.5 - 0.5]
            },
            phone: [self.dims.half_w, self.dims.half_h, self.dims.corner_r, SHADOW_PLANE_Z],
            shadow: [self.cfg.style.shadow_opacity.clamp(0.0, 1.0), (self.cfg.input_quarter_turns % 4) as f32, t as f32, aspect],
            resolution: [
                self.cfg.width as f32,
                self.cfg.height as f32,
                1.0 / self.cfg.width as f32,
                1.0 / self.cfg.height as f32,
            ],
            bg_params: [self.cfg.background.mode(), self.bg_aspect, self.cfg.screen_aspect, 0.0],
            // Shadow blur scale: 0.35 (crisp) .. 1.6 (diffuse).
            style: [0.35 + 1.25 * self.cfg.style.shadow_softness.clamp(0.0, 1.0), 0.0, 0.0, 0.0],
            mirror: (Mat4::from_translation(Vec3::new(0.0, 2.0 * floor_y, 0.0))
                * Mat4::from_scale(Vec3::new(1.0, -1.0, 1.0))
                * model)
                .to_cols_array_2d(),
            refl: [reflection, floor_y, if self.cfg.style.flat { 1.0 } else { 0.0 }, 0.0],
            touches,
            censor,
            censor_params: [censor_count as f32, 0.025, 0.0, 0.0],
            touch_params: [r0, self.indicator_radius, visible.len() as f32, 0.0],
            ripple_color: lin4(ripple_rgb),
        }
    }

    /// Encodes and submits one frame. `output` must be `cfg.width x cfg.height` in
    /// `cfg.output_format` with RENDER_ATTACHMENT usage. Returns the submission to wait on.
    pub fn render(&self, t: f64, input: &wgpu::TextureView, output: &wgpu::TextureView) -> wgpu::SubmissionIndex {
        self.queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&self.globals_at(t)));
        let visible = self.update_overlays(t);
        let video_group = |bg: &wgpu::TextureView| {
            self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("video"),
                layout: &self.video_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(input) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(bg) },
                ],
            })
        };

        let video_group_for = |tex: &wgpu::TextureView| {
            self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("encode"),
                layout: &self.video_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(tex) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&self.bg_view) },
                ],
            })
        };
        let mut enc = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("frame") });
        let video_bg = if let Some((blur_view, blur_pipe)) = &self.blur {
            // Average the video into a tiny texture first; the background then upsamples it smoothly.
            let downsample_group = video_group(&self.bg_view);
            let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("downsample"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: blur_view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_pipeline(blur_pipe);
            pass.set_bind_group(0, &self.globals_bg, &[]);
            pass.set_bind_group(1, &downsample_group, &[]);
            pass.draw(0..3, 0..1);
            drop(pass);
            video_group(blur_view)
        } else {
            video_group(&self.bg_view)
        };
        {
            let target = self.encode.as_ref().map(|(v, _)| v).unwrap_or(output);
            let (view, resolve) = match &self.msaa_view {
                Some(m) => (m, Some(target)),
                None => (target, None),
            };
            let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("scene"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view,
                    depth_slice: None,
                    resolve_target: resolve,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: if resolve.is_some() { wgpu::StoreOp::Discard } else { wgpu::StoreOp::Store },
                    },
                })],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.depth_view,
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Discard }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_bind_group(0, &self.globals_bg, &[]);
            pass.set_bind_group(1, &video_bg, &[]);

            pass.set_pipeline(&self.bg_pipe);
            pass.draw(0..3, 0..1);

            let draw_overlays = |pass: &mut wgpu::RenderPass, depth: Depth| {
                for (o, on) in self.overlays.iter().zip(&visible) {
                    if *on && o.layer.depth == depth {
                        pass.set_pipeline(if depth == Depth::Scene { &self.overlay_scene_pipe } else { &self.overlay_flat_pipe });
                        pass.set_bind_group(1, &o.group, &[]);
                        pass.draw(0..6, 0..1);
                    }
                }
            };
            draw_overlays(&mut pass, Depth::Back);
            pass.set_bind_group(1, &video_bg, &[]);

            pass.set_pipeline(&self.shadow_pipe);
            pass.draw(0..6, 0..1);

            if self.cfg.style.reflection > 0.0 {
                pass.set_pipeline(&self.reflect_body_pipe);
                pass.set_vertex_buffer(0, self.body.vertices.slice(..));
                pass.set_index_buffer(self.body.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..self.body.count, 0, 0..1);
                pass.set_pipeline(&self.reflect_screen_pipe);
                pass.set_vertex_buffer(0, self.screen.vertices.slice(..));
                pass.set_index_buffer(self.screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..self.screen.count, 0, 0..1);
            }

            pass.set_pipeline(&self.phone_pipe);
            pass.set_vertex_buffer(0, self.body.vertices.slice(..));
            pass.set_index_buffer(self.body.indices.slice(..), wgpu::IndexFormat::Uint32);
            pass.draw_indexed(0..self.body.count, 0, 0..1);

            pass.set_pipeline(&self.screen_pipe);
            pass.set_vertex_buffer(0, self.screen.vertices.slice(..));
            pass.set_index_buffer(self.screen.indices.slice(..), wgpu::IndexFormat::Uint32);
            pass.draw_indexed(0..self.screen.count, 0, 0..1);

            draw_overlays(&mut pass, Depth::Scene);
            draw_overlays(&mut pass, Depth::Front);
        }
        if let Some((linear, pipe)) = &self.encode {
            let group = video_group_for(linear);
            let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("encode"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: output,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_pipeline(pipe);
            pass.set_bind_group(0, &self.globals_bg, &[]);
            pass.set_bind_group(1, &group, &[]);
            pass.draw(0..3, 0..1);
        }
        self.queue.submit([enc.finish()])
    }

    /// Blocks until the given submission has finished on the GPU.
    pub fn wait(&self, submission: wgpu::SubmissionIndex) {
        let _ = self.device.poll(wgpu::PollType::Wait { submission_index: Some(submission), timeout: None });
    }

    /// Renders one frame into an internal texture and returns tightly packed RGBA8 (sRGB) pixels.
    /// For stills, tests and thumbnails; the export path renders straight into host surfaces.
    pub fn render_to_rgba(&self, t: f64, input: &wgpu::TextureView) -> Vec<u8> {
        let (w, h) = (self.cfg.width, self.cfg.height);
        let target = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("still"),
            size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: self.cfg.output_format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        self.render(t, input, &target.create_view(&Default::default()));
        let row = (w * 4).div_ceil(256) * 256;
        let buf = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("readback"),
            size: (row * h) as u64,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });
        let mut enc = self.device.create_command_encoder(&Default::default());
        enc.copy_texture_to_buffer(
            target.as_image_copy(),
            wgpu::TexelCopyBufferInfo {
                buffer: &buf,
                layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(row), rows_per_image: Some(h) },
            },
            wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        );
        let idx = self.queue.submit([enc.finish()]);
        buf.slice(..).map_async(wgpu::MapMode::Read, |_| {});
        self.wait(idx);
        let data = buf.slice(..).get_mapped_range().expect("map readback");
        let bgra = matches!(self.cfg.output_format, wgpu::TextureFormat::Bgra8UnormSrgb | wgpu::TextureFormat::Bgra8Unorm);
        let mut out = Vec::with_capacity((w * h * 4) as usize);
        for y in 0..h {
            let line = &data[(y * row) as usize..(y * row + w * 4) as usize];
            for px in line.chunks_exact(4) {
                if bgra {
                    out.extend_from_slice(&[px[2], px[1], px[0], px[3]]);
                } else {
                    out.extend_from_slice(px);
                }
            }
        }
        out
    }

    /// Uploads RGBA8 sRGB pixels as a texture usable as `input` (stills and tests).
    pub fn texture_from_rgba(&self, width: u32, height: u32, rgba: &[u8]) -> wgpu::Texture {
        rgba_texture(&self.device, &self.queue, width, height, rgba)
    }
}

fn upload_mesh(device: &wgpu::Device, m: mesh::Mesh, label: &str) -> GpuMesh {
    GpuMesh {
        vertices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some(label),
            contents: bytemuck::cast_slice(&m.vertices),
            usage: wgpu::BufferUsages::VERTEX,
        }),
        indices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some(label),
            contents: bytemuck::cast_slice(&m.indices),
            usage: wgpu::BufferUsages::INDEX,
        }),
        count: m.indices.len() as u32,
    }
}

fn rgba_texture(device: &wgpu::Device, queue: &wgpu::Queue, width: u32, height: u32, rgba: &[u8]) -> wgpu::Texture {
    {
        device.create_texture_with_data(
            queue,
            &wgpu::TextureDescriptor {
                label: Some("still input"),
                size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::Rgba8UnormSrgb,
                usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
                view_formats: &[],
            },
            wgpu::util::TextureDataOrder::LayerMajor,
            rgba,
        )
    }
}
