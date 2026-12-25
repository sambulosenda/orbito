//! Lights set up round the scene by hand, each with a real shadow (`Style::lights`), and the
//! same real shadow for the scene's own key light (`Style::real_shadows`).
//!
//! Every light that casts one draws the devices, the hands and the desk into its own layer of a
//! depth array; `lights.wgsl` reads it with a penumbra that widens with the light's size and with
//! how far the thing in the way is from what it shades. With no light set up and `real_shadows`
//! off nothing here runs: the scene is drawn by the pipelines it always was.
use crate::{DEPTH, LINEAR};
use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3};

/// How many lights can be set up.
pub const MAX_LIGHTS: usize = 5;
/// And the scene's own key light, which comes first.
const LAYERS: usize = MAX_LIGHTS + 1;
const MAP: u32 = 2048;
/// The radius of the curve from a studio's floor up into its wall, in half device heights.
const COVE: f32 = 1.3;

/// What a light shines through.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum LightPattern {
    #[default]
    None,
    Blinds,
    Window,
    Palm,
    Branches,
    Water,
}

/// One light, aimed at the main device.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SceneLight {
    pub on: bool,
    /// Round the device (degrees): 0 in front, 90 its right, 180 behind.
    pub yaw_deg: f32,
    /// Over it: 90 straight above, below 0 from underneath.
    pub pitch_deg: f32,
    /// From the device, in half device heights.
    pub distance: f32,
    /// The lamp's radius, the same: what makes its shadows soft.
    pub size: f32,
    /// The beam's full angle (degrees), and how soft its edge is (0..1).
    pub spread_deg: f32,
    pub edge: f32,
    /// sRGB.
    pub color: [f32; 3],
    /// Its light where it is aimed, whatever its distance; 1 is as bright as the scene itself.
    pub intensity: f32,
    /// How dark its shadow is (0..1; 0 casts none).
    pub shadow: f32,
    /// Where it is aimed, off the device's middle.
    pub aim: [f32; 2],
    pub pattern: LightPattern,
    pub pattern_size: f32,
    pub pattern_angle_deg: f32,
    /// How blurred the pattern is (0..1), and how fast it stirs (0 still).
    pub pattern_soft: f32,
    pub pattern_speed: f32,
}

impl Default for SceneLight {
    fn default() -> Self {
        Self {
            on: false,
            yaw_deg: -40.0,
            pitch_deg: 40.0,
            distance: 5.0,
            size: 0.35,
            spread_deg: 60.0,
            edge: 0.5,
            color: [1.0; 3],
            intensity: 1.0,
            shadow: 0.85,
            aim: [0.0; 2],
            pattern: LightPattern::None,
            pattern_size: 1.0,
            pattern_angle_deg: 0.0,
            pattern_soft: 0.3,
            pattern_speed: 0.0,
        }
    }
}

impl SceneLight {
    /// The way to it from what it is aimed at.
    pub fn toward(&self) -> Vec3 {
        let (y, p) = (self.yaw_deg.to_radians(), self.pitch_deg.clamp(-89.0, 89.0).to_radians());
        Vec3::new(y.sin() * p.cos(), p.sin(), y.cos() * p.cos())
    }
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct GpuLight {
    vp: [[f32; 4]; 4],
    /// xyz; the lamp's radius
    pos: [f32; 4],
    /// The beam's way; how far off its aim is
    dir: [f32; 4],
    right: [f32; 4],
    up: [f32; 4],
    /// linear, times the intensity; the shadow's strength
    color: [f32; 4],
    /// tangent of half the map's angle, cosines of the beam's inner and outer edge, 1 = the key light (a shadow alone)
    beam: [f32; 4],
    /// kind, size, turn (radians), softness
    pattern: [f32; 4],
    /// near, far, the pattern's place in time, unused
    range: [f32; 4],
}

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct GpuSet {
    /// how many; 2 a floor that curves up into a wall, 1 a floor, 0 a wall, -1 neither; the
    /// floor's y; the wall's z
    info: [f32; 4],
    /// how much of the shadows shows by where the camera is; the backdrop's lift; the
    /// room's own light left on; the radius of the curve between floor and wall
    more: [f32; 4],
    /// the backdrop's own colour, linear, for its light to ease off near white (`own_colour`)
    tone: [f32; 4],
    lights: [GpuLight; LAYERS],
}

/// Where the shadows fall, and the key light's own.
pub(crate) struct Surroundings {
    pub aim: Vec3,
    /// How much further off (and larger) lamps stand than their numbers say, for a device much
    /// wider than it is tall: a beam that covers a phone and its wall leaves a laptop's bare.
    pub spread: f32,
    /// The way to the key light, its shadow's strength and its softness (0..1), when it is real.
    pub key: Option<(Vec3, f32, f32)>,
    pub floor: Option<f32>,
    /// With a floor too, the floor curves up into it.
    pub wall: Option<f32>,
    pub seen: f32,
    /// How much of the device is there (0..1, as it fades in or out), and so of its shadow.
    pub there: f32,
    /// The scene's own light left on (`Style::room_light`).
    pub room: f32,
    /// The backdrop's own colours (sRGB).
    pub backdrop: [[f32; 3]; 2],
    pub time: f32,
}

/// The brighter of a backdrop's two colours in each channel, linear.
fn own_colour([a, b]: [[f32; 3]; 2]) -> [f32; 4] {
    let c = |i: usize| linear(finite(a[i], 0.0, 1.0, 0.0).max(finite(b[i], 0.0, 1.0, 0.0)));
    [c(0), c(1), c(2), 0.0]
}

fn linear(c: f32) -> f32 {
    if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) }
}

fn finite(v: f32, lo: f32, hi: f32, or: f32) -> f32 {
    if v.is_finite() { v.clamp(lo, hi) } else { or }
}

/// A light's camera: what it sees is what it lights.
fn aimed(pos: Vec3, aim: Vec3, half: f32, near: f32, far: f32) -> (Mat4, Vec3, Vec3, Vec3) {
    let dir = (aim - pos).normalize_or(Vec3::NEG_Z);
    let hint = if dir.y.abs() > 0.97 { Vec3::NEG_Z } else { Vec3::Y };
    let right = dir.cross(hint).normalize();
    let up = right.cross(dir);
    let vp = Mat4::perspective_rh(half * 2.0, 1.0, near, far) * Mat4::look_to_rh(pos, dir, up);
    (vp, dir, right, up)
}

fn gpu_light(l: &SceneLight, s: &Surroundings) -> GpuLight {
    let d = SceneLight::default();
    let distance = finite(l.distance, 1.2, 14.0, d.distance) * s.spread;
    let aim = s.aim + Vec3::new(finite(l.aim[0], -4.0, 4.0, 0.0), finite(l.aim[1], -4.0, 4.0, 0.0), 0.0);
    let pos = aim + l.toward() * distance;
    let outer = (finite(l.spread_deg, 8.0, 130.0, d.spread_deg) * 0.5).to_radians();
    let inner = outer * (1.0 - 0.85 * finite(l.edge, 0.0, 1.0, d.edge)).max(0.1);
    let (near, far) = (0.12, distance + 16.0);
    let half = (outer * 1.04).min(1.2);
    let (vp, dir, right, up) = aimed(pos, aim, half, near, far);
    let k = finite(l.intensity, 0.0, 10.0, d.intensity);
    let c = l.color.map(|v| linear(finite(v, 0.0, 1.0, 1.0)) * k);
    GpuLight {
        vp: vp.to_cols_array_2d(),
        pos: pos.extend(finite(l.size, 0.0, 3.0, d.size) * s.spread).into(),
        dir: dir.extend(distance).into(),
        right: right.extend(0.0).into(),
        up: up.extend(0.0).into(),
        color: [c[0], c[1], c[2], finite(l.shadow, 0.0, 1.0, d.shadow) * s.there.clamp(0.0, 1.0)],
        beam: [half.tan(), inner.cos(), outer.cos(), 0.0],
        pattern: [
            l.pattern as u32 as f32,
            finite(l.pattern_size, 0.2, 4.0, 1.0),
            finite(l.pattern_angle_deg, -360.0, 360.0, 0.0).to_radians(),
            finite(l.pattern_soft, 0.0, 1.0, d.pattern_soft),
        ],
        range: [near, far, s.time * finite(l.pattern_speed, 0.0, 3.0, 0.0), 0.0],
    }
}

fn gpu_key((toward, strength, softness): (Vec3, f32, f32), s: &Surroundings) -> GpuLight {
    // Far enough off for its rays to be all but side by side.
    let distance = 16.0;
    let pos = s.aim + toward.normalize_or(Vec3::Z) * distance;
    let half = 0.36f32;
    let (near, far) = (6.0, 34.0);
    let (vp, dir, right, up) = aimed(pos, s.aim, half, near, far);
    GpuLight {
        vp: vp.to_cols_array_2d(),
        pos: pos.extend(0.5 + 3.4 * softness.clamp(0.0, 1.0)).into(),
        dir: dir.extend(distance).into(),
        right: right.extend(0.0).into(),
        up: up.extend(0.0).into(),
        color: [0.0, 0.0, 0.0, strength.clamp(0.0, 1.0)],
        beam: [half.tan(), -1.0, -1.0, 1.0],
        pattern: [0.0; 4],
        range: [near, far, 0.0, 0.0],
    }
}

fn gpu_set(lights: &[SceneLight; MAX_LIGHTS], s: &Surroundings) -> GpuSet {
    let mut set = GpuSet::zeroed();
    let mut n = 0;
    if let Some(key) = s.key {
        set.lights[n] = gpu_key(key, s);
        n += 1;
    }
    for l in lights.iter().filter(|l| l.on && l.intensity > 0.0) {
        set.lights[n] = gpu_light(l, s);
        n += 1;
    }
    let (kind, floor, wall) = match (s.floor, s.wall) {
        // (The key light's own shadow, with no other light, is the floor's as it always was.)
        (Some(y), Some(z)) if n > s.key.is_some() as usize => (2.0, y, z),
        (Some(y), _) => (1.0, y, 0.0),
        (None, Some(z)) => (0.0, 0.0, z),
        _ => (-1.0, 0.0, 0.0),
    };
    set.info = [n as f32, kind, floor, wall];
    // (With only the key light's shadow made real, the scene's light is as it was.)
    let room = if n > s.key.is_some() as usize { finite(s.room, 0.0, 1.0, 1.0) } else { 1.0 };
    set.more = [s.seen, 0.02, room, COVE];
    // (Shadows alone leave the light as it was.)
    set.tone = if n > s.key.is_some() as usize { own_colour(s.backdrop) } else { [0.0; 4] };
    set
}

/// Whether a light set up by hand is on.
pub(crate) fn any(lights: &[SceneLight; MAX_LIGHTS]) -> bool {
    lights.iter().any(|l| l.on && l.intensity > 0.0)
}

/// Whether anything here has work to do.
pub(crate) fn wanted(lights: &[SceneLight; MAX_LIGHTS], real_shadows: bool) -> bool {
    real_shadows || any(lights)
}

/// The lit forms of the scene's pipelines, and the shadow maps. Made when first wanted.
pub(crate) struct Lights {
    set: wgpu::Buffer,
    each: Vec<(wgpu::Buffer, wgpu::BindGroup)>,
    layers: Vec<wgpu::TextureView>,
    pub group: wgpu::BindGroup,
    count: std::sync::atomic::AtomicUsize,
    pub cast_device: wgpu::RenderPipeline,
    pub cast_hand: wgpu::RenderPipeline,
    pub cast_stage: wgpu::RenderPipeline,
    pub catcher: wgpu::RenderPipeline,
    /// On a transparent picture there is no backdrop to light: the shadow alone.
    pub catcher_clear: wgpu::RenderPipeline,
    pub phone: wgpu::RenderPipeline,
    pub screen: wgpu::RenderPipeline,
    pub hand: wgpu::RenderPipeline,
    pub stage: wgpu::RenderPipeline,
    /// A baked room, in place of the drawn desk.
    pub baked: wgpu::RenderPipeline,
}

pub(crate) struct Layouts<'a> {
    pub shader: &'a wgpu::ShaderModule,
    pub globals: &'a wgpu::BindGroupLayout,
    pub video: &'a wgpu::BindGroupLayout,
    pub hand: &'a wgpu::BindGroupLayout,
    pub shadow_map: &'a wgpu::BindGroupLayout,
    pub baked: &'a wgpu::BindGroupLayout,
    pub msaa: u32,
}

impl Lights {
    pub fn new(device: &wgpu::Device, l: Layouts) -> Self {
        let uniform = |binding, visibility| wgpu::BindGroupLayoutEntry {
            binding,
            visibility,
            ty: wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None },
            count: None,
        };
        let set_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("lights"),
            entries: &[
                uniform(0, wgpu::ShaderStages::FRAGMENT),
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Depth,
                        view_dimension: wgpu::TextureViewDimension::D2Array,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Comparison),
                    count: None,
                },
            ],
        });
        let one_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("one light"),
            entries: &[uniform(0, wgpu::ShaderStages::VERTEX)],
        });
        let buffer = |label, size: usize| {
            device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size: size as u64,
                usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        };
        let set = buffer("lights", std::mem::size_of::<GpuSet>());
        let each = (0..LAYERS)
            .map(|_| {
                let b = buffer("one light", 64);
                let g = device.create_bind_group(&wgpu::BindGroupDescriptor {
                    label: Some("one light"),
                    layout: &one_layout,
                    entries: &[wgpu::BindGroupEntry { binding: 0, resource: b.as_entire_binding() }],
                });
                (b, g)
            })
            .collect();
        let maps = device.create_texture(&wgpu::TextureDescriptor {
            label: Some("light shadows"),
            size: wgpu::Extent3d { width: MAP, height: MAP, depth_or_array_layers: LAYERS as u32 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: DEPTH,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
        });
        let layers = (0..LAYERS as u32)
            .map(|i| {
                maps.create_view(&wgpu::TextureViewDescriptor {
                    dimension: Some(wgpu::TextureViewDimension::D2),
                    base_array_layer: i,
                    array_layer_count: Some(1),
                    ..Default::default()
                })
            })
            .collect();
        let all = maps.create_view(&wgpu::TextureViewDescriptor { dimension: Some(wgpu::TextureViewDimension::D2Array), ..Default::default() });
        let sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("light shadows"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            compare: Some(wgpu::CompareFunction::LessEqual),
            ..Default::default()
        });
        let group = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("lights"),
            layout: &set_layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: set.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(&all) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(&sampler) },
            ],
        });
        let layout = |groups: &[Option<&wgpu::BindGroupLayout>]| {
            device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: Some("lit"), bind_group_layouts: groups, immediate_size: 0 })
        };
        let vertices = wgpu::VertexBufferLayout {
            array_stride: std::mem::size_of::<crate::mesh::Vertex>() as u64,
            step_mode: wgpu::VertexStepMode::Vertex,
            attributes: &wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Float32, 4 => Float32x3, 5 => Float32x2],
        };
        let cast_layout = layout(&[Some(l.globals), Some(&one_layout)]);
        let cast = |vs| {
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(vs),
                layout: Some(&cast_layout),
                vertex: wgpu::VertexState { module: l.shader, entry_point: Some(vs), compilation_options: Default::default(), buffers: &[Some(vertices.clone())] },
                primitive: wgpu::PrimitiveState::default(),
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: DEPTH,
                    depth_write_enabled: Some(true),
                    depth_compare: Some(wgpu::CompareFunction::Less),
                    stencil: Default::default(),
                    bias: wgpu::DepthBiasState { constant: 2, slope_scale: 1.5, clamp: 0.0 },
                }),
                multisample: wgpu::MultisampleState::default(),
                fragment: None,
                multiview_mask: None,
                cache: None,
            })
        };
        let draw = |layout: &wgpu::PipelineLayout, vs, fs, mesh: bool, blend, write, compare, cull| {
            let buffers = [Some(vertices.clone())];
            device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(fs),
                layout: Some(layout),
                vertex: wgpu::VertexState { module: l.shader, entry_point: Some(vs), compilation_options: Default::default(), buffers: if mesh { &buffers } else { &[] } },
                primitive: wgpu::PrimitiveState { cull_mode: cull, ..Default::default() },
                depth_stencil: Some(wgpu::DepthStencilState {
                    format: DEPTH,
                    depth_write_enabled: Some(write),
                    depth_compare: Some(compare),
                    stencil: Default::default(),
                    bias: Default::default(),
                }),
                multisample: wgpu::MultisampleState { count: l.msaa, ..Default::default() },
                fragment: Some(wgpu::FragmentState {
                    module: l.shader,
                    entry_point: Some(fs),
                    compilation_options: Default::default(),
                    targets: &[Some(wgpu::ColorTargetState { format: LINEAR, blend, write_mask: wgpu::ColorWrites::ALL })],
                }),
                multiview_mask: None,
                cache: None,
            })
        };
        use wgpu::{BlendComponent, BlendFactor, BlendOperation, BlendState, CompareFunction::*};
        // The backdrop times the light on it, and a little of the light itself, so that it shows
        // on black too (`more.y`, in the shader's alpha).
        let times = BlendState {
            color: BlendComponent { src_factor: BlendFactor::SrcAlpha, dst_factor: BlendFactor::Src, operation: BlendOperation::Add },
            alpha: BlendComponent { src_factor: BlendFactor::Zero, dst_factor: BlendFactor::One, operation: BlendOperation::Add },
        };
        let over = Some(BlendState::PREMULTIPLIED_ALPHA_BLENDING);
        let scene = layout(&[Some(l.globals), Some(l.video), None, Some(&set_layout)]);
        let skin = layout(&[Some(l.globals), Some(l.hand), None, Some(&set_layout)]);
        let desk = layout(&[Some(l.globals), Some(l.video), Some(l.shadow_map), Some(&set_layout)]);
        let room = layout(&[Some(l.globals), Some(l.video), Some(l.baked), Some(&set_layout)]);
        Self {
            cast_device: cast("vs_cast_device"),
            cast_hand: cast("vs_cast_hand"),
            cast_stage: cast("vs_cast_stage"),
            catcher: draw(&scene, "vs_bg", "fs_catcher", false, Some(times), false, Always, None),
            catcher_clear: draw(&scene, "vs_bg", "fs_catcher_clear", false, over, false, Always, None),
            phone: draw(&scene, "vs_phone", "fs_phone_lit", true, None, true, Less, None),
            screen: draw(&scene, "vs_phone", "fs_screen_lit", true, None, true, LessEqual, None),
            hand: draw(&skin, "vs_hand", "fs_hand_lit", true, None, true, Less, None),
            stage: draw(&desk, "vs_stage", "fs_stage_lit", true, None, true, Less, Some(wgpu::Face::Back)),
            baked: draw(&room, "vs_stage", "fs_baked_lit", true, None, true, Less, None),
            set,
            each,
            layers,
            group,
            count: Default::default(),
        }
    }

    pub fn write(&self, queue: &wgpu::Queue, lights: &[SceneLight; MAX_LIGHTS], s: &Surroundings) {
        let set = gpu_set(lights, s);
        queue.write_buffer(&self.set, 0, bytemuck::bytes_of(&set));
        let n = set.info[0] as usize;
        for (l, (buffer, _)) in set.lights[..n].iter().zip(&self.each) {
            queue.write_buffer(buffer, 0, bytemuck::bytes_of(&l.vp));
        }
        self.count.store(n, std::sync::atomic::Ordering::Relaxed);
    }

    /// Draws what casts shadows (`draw`) as each light sees it.
    pub fn cast(&self, enc: &mut wgpu::CommandEncoder, draw: impl Fn(&mut wgpu::RenderPass)) {
        let n = self.count.load(std::sync::atomic::Ordering::Relaxed);
        for (view, (_, one)) in self.layers.iter().zip(&self.each).take(n) {
            let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("light shadow"),
                color_attachments: &[],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view,
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Store }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_bind_group(1, one, &[]);
            draw(&mut pass);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn around() -> Surroundings {
        Surroundings { aim: Vec3::ZERO, spread: 1.0, key: None, floor: None, wall: Some(-0.8), seen: 1.0, there: 1.0, room: 0.5, backdrop: [[0.5; 3]; 2], time: 0.0 }
    }

    #[test]
    fn a_pale_backdrop_is_not_lit_past_white() {
        assert_eq!(own_colour([[0.0, 1.0, 0.0], [1.0, f32::NAN, 0.0]]), [1.0, 1.0, 0.0, 0.0]);
        // Two strong coloured lamps on a pale wall keep a colour.
        let lamp = |yaw_deg: f32, color: [f32; 3]| SceneLight { on: true, yaw_deg, pitch_deg: 20.0, intensity: 3.0, spread_deg: 70.0, shadow: 0.0, color, ..Default::default() };
        let Some(px) = colours(move |c| {
            (c.bg_top, c.bg_bottom) = ([0.86, 0.78, 0.7], [0.86, 0.78, 0.7]);
            (c.style.lights[0], c.style.lights[1]) = (lamp(-60.0, [1.0, 0.24, 0.5]), lamp(60.0, [0.24, 0.48, 1.0]));
        }) else { return };
        let i = (90 * 320 + 20) * 4;
        let (lo, hi) = (px[i..i + 3].iter().min().unwrap(), px[i..i + 3].iter().max().unwrap());
        assert!(hi - lo > 60, "washed out: {:?}", &px[i..i + 3]);
    }

    #[test]
    fn a_light_stands_where_it_is_put() {
        let l = SceneLight { yaw_deg: 90.0, pitch_deg: 0.0, ..Default::default() };
        assert!((l.toward() - Vec3::X).length() < 1e-5);
        let l = SceneLight { yaw_deg: 0.0, pitch_deg: 0.0, ..Default::default() };
        assert!((l.toward() - Vec3::Z).length() < 1e-5);
    }

    #[test]
    fn a_lamps_shadow_fades_with_the_device() {
        let l = SceneLight { on: true, shadow: 0.8, ..Default::default() };
        let dark = |there| gpu_light(&l, &Surroundings { there, ..around() }).color[3];
        assert!((dark(1.0) - 0.8).abs() < 1e-6 && (dark(0.25) - 0.2).abs() < 1e-6 && dark(0.0) == 0.0);
    }

    #[test]
    fn what_it_is_aimed_at_is_the_middle_of_what_it_sees() {
        for (yaw, pitch) in [(0.0, 0.0), (-130.0, 60.0), (20.0, 89.0), (75.0, -30.0)] {
            let l = SceneLight { on: true, yaw_deg: yaw, pitch_deg: pitch, aim: [0.4, -0.2], ..Default::default() };
            let g = gpu_light(&l, &around());
            let p = Mat4::from_cols_array_2d(&g.vp).project_point3(Vec3::new(0.4, -0.2, 0.0));
            assert!(p.x.abs() < 1e-4 && p.y.abs() < 1e-4 && p.z > 0.0 && p.z < 1.0, "{yaw} {pitch}: {p:?}");
        }
    }

    #[test]
    fn only_lights_that_are_on_count_and_the_key_comes_first() {
        let mut lights = [SceneLight::default(); MAX_LIGHTS];
        assert!(!wanted(&lights, false) && wanted(&lights, true));
        lights[1].on = true;
        lights[3] = SceneLight { on: true, intensity: 0.0, ..Default::default() };
        assert!(wanted(&lights, false));
        assert_eq!(gpu_set(&lights, &around()).info[0], 1.0);
        let set = gpu_set(&lights, &Surroundings { key: Some((Vec3::Z, 0.8, 0.5)), ..around() });
        assert_eq!((set.info[0], set.lights[0].beam[3], set.lights[1].beam[3]), (2.0, 1.0, 0.0));
    }

    #[test]
    fn a_floor_with_a_wall_behind_is_a_sweep_only_for_lights_set_up_by_hand() {
        let mut lights = [SceneLight::default(); MAX_LIGHTS];
        let both = |key| Surroundings { key, floor: Some(-1.0), wall: Some(-2.6), ..around() };
        // The scene's own shadow, made real, falls where it always did.
        assert_eq!(gpu_set(&lights, &both(Some((Vec3::Y, 0.8, 0.5)))).info[1], 1.0);
        lights[0].on = true;
        let set = gpu_set(&lights, &both(Some((Vec3::Y, 0.8, 0.5))));
        assert_eq!((set.info[1], set.info[2], set.info[3], set.more[3]), (2.0, -1.0, -2.6, COVE));
    }

    #[test]
    fn a_laptop_has_light_on_the_wall_and_the_desk() {
        let shot = |intensity: f32| scene(move |c| {
            c.style.device_size = crate::mesh::DeviceSize::Laptop;
            c.style.shadow_opacity = 0.0;
            c.style.room_light = 0.4;
            c.style.lights[0] = SceneLight { on: true, yaw_deg: -40.0, pitch_deg: 35.0, spread_deg: 75.0, intensity, ..Default::default() };
        });
        let (Some(dim), Some(lit)) = (shot(0.001), shot(1.0)) else { return };
        // Over the lid and beside it on the wall; before the deck on the desk.
        for (x, y) in [(160, 8), (30, 60), (290, 60), (60, 150)] {
            let i = y * 320 + x;
            assert!(lit[i] > dim[i] + 15, "at {x}, {y}: {} from {}", lit[i], dim[i]);
        }
    }

    #[test]
    fn numbers_that_are_not_numbers_do_no_harm() {
        let l = SceneLight { on: true, distance: f32::NAN, size: f32::INFINITY, spread_deg: 900.0, intensity: f32::NAN, aim: [f32::NAN; 2], ..Default::default() };
        let g = gpu_light(&l, &around());
        assert!(bytemuck::cast_slice::<_, f32>(&[g]).iter().all(|v| v.is_finite()));
    }

    /// The mean brightness of each pixel of a small phone scene on a light wall; none without a GPU.
    fn scene(edit: impl Fn(&mut crate::EngineConfig)) -> Option<Vec<i32>> {
        Some(colours(edit)?.chunks(4).map(|p| (p[0] as i32 + p[1] as i32 + p[2] as i32) / 3).collect())
    }

    /// The same as RGBA8.
    fn colours(edit: impl Fn(&mut crate::EngineConfig)) -> Option<Vec<u8>> {
        let mut cfg = crate::EngineConfig::new(320, 180, 0.46);
        cfg.preset = crate::Preset::Static;
        cfg.msaa = 1;
        cfg.background = crate::Background::Solid;
        cfg.bg_top = [0.8, 0.8, 0.8];
        cfg.bg_bottom = cfg.bg_top;
        edit(&mut cfg);
        let engine = crate::Engine::new(cfg).ok()?;
        let tex = engine.texture_from_rgba(16, 32, &[40, 40, 40, 255].repeat(16 * 32));
        Some(engine.render_to_rgba(4.0, &tex.create_view(&Default::default())))
    }

    #[test]
    fn a_light_brightens_the_wall_and_the_device_shades_it() {
        let lamp = |yaw: f32, shadow: f32| SceneLight { on: true, yaw_deg: yaw, pitch_deg: 0.0, shadow, spread_deg: 90.0, size: 0.1, ..Default::default() };
        let lit = |yaw, shadow| scene(move |c| { c.style.room_light = 0.4; c.style.shadow_opacity = 0.0; c.style.lights[0] = lamp(yaw, shadow) });
        let (Some(dim), Some(left), Some(right), Some(none)) = (
            scene(|c| { c.style.shadow_opacity = 0.0; c.style.lights[0] = lamp(-60.0, 0.0); c.style.lights[0].intensity = 0.001; c.style.room_light = 0.4 }),
            lit(-60.0, 1.0), lit(60.0, 1.0), lit(-60.0, 0.0),
        ) else { return };
        let at = |v: &[i32], x: usize| v[90 * 320 + x];
        assert!(at(&left, 60) > at(&dim, 60) + 30, "lit wall {} from {}", at(&left, 60), at(&dim, 60));
        // Its shadow lies on the side away from it, and only when it casts one.
        let darkest = |v: &[i32], r: std::ops::Range<usize>| r.map(|x| at(v, x) - at(&none, x)).min().unwrap();
        assert!(darkest(&left, 200..310) < -25 && darkest(&left, 10..110) > -6, "{} {}", darkest(&left, 200..310), darkest(&left, 10..110));
        assert!(darkest(&right, 10..110) < -25);
    }

    #[test]
    fn a_soft_real_shadow_has_no_holes() {
        let small = |real| scene(move |c| { c.style.device_scale = 0.4; c.style.shadow_softness = 0.6; if real { c.style.real_shadows = true } else { c.style.shadow_opacity = 0.0 } });
        let (Some(px), Some(bare)) = (small(true), small(false)) else { return };
        // On the wall, no pixel stands far out from those round it.
        let wall = |i: usize| (bare[i] - bare[90 * 320 + 40]).abs() < 12;
        let (mut worst, mut shaded) = (0, 0);
        for i in (30..170).flat_map(|y| (40..280).map(move |x| y * 320 + x)) {
            let round = [i - 1, i + 1, i - 320, i + 320];
            if !wall(i) || round.iter().any(|&j| !wall(j)) { continue }
            shaded += (px[i] < bare[i] - 20) as i32;
            worst = worst.max(px[i] - round.iter().map(|&j| px[j]).sum::<i32>() / 4);
        }
        assert!(shaded > 100, "only {shaded} shaded pixels");
        assert!(worst < 14, "a pixel {worst} brighter than those round it");
    }
}
