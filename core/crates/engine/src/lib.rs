//! Offscreen wgpu renderer for device-mockup demo videos.
//!
//! The engine never decodes or encodes video. The host hands it an input texture (a video frame)
//! and an output texture, and a time `t`. Rendering is a pure function of `t` and the input frame.

pub mod camera;
pub mod duo;
pub mod envmap;
pub mod frames;
pub mod hand;
pub mod imac;
mod hardware;
mod keyfont;
pub mod laptop;
pub mod laptop_model;
pub mod lights;
mod lid_hand;
mod pad_hand;
pub mod type_hand;
pub mod measured;
pub mod phone_model;
mod galaxy_model;
pub mod monitor;
pub mod monitor_xdr;
pub mod baked;
pub mod stage;
pub mod watch;
mod logo;
pub mod mesh;
pub mod model;
pub mod motion;
pub mod overlay;
pub mod palette;
pub mod plate;
pub mod touch;
pub mod transition;
pub mod touch_detect;

mod post;
pub mod types;
#[cfg(test)]
mod tests;
use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

pub use motion::{Pose, Preset};
pub use palette::Rgb;
pub use plate::{PlateFrame, PlateScreen};
pub use camera::{CameraKey, CameraMove, Ease, MoveKind};
pub use duo::{DuoPose, FoldMarker};
pub use lights::{LightPattern, SceneLight, MAX_LIGHTS};
pub use overlay::{Anim, Depth, OverlayLayer, Piece};
pub use stage::{Stage, StageMood};
pub use touch::{TouchPoint, TouchTrack};
pub use transition::{DeviceTransition, TransitionKind};
pub use wgpu;

use post::{fullscreen_pipeline, Bloom, Dof, FadePass, MotionBlur, Occlusion, LINEAR};
pub use types::*;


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
    /// intensity, yaw (radians), roll from the light angle (radians), background tint share
    env: [f32; 4],
    inv_view_proj: [[f32; 4]; 4],
    inv_model: [[f32; 4]; 4],
    /// largest lens blur radius (px), focus distance, screen plane z (device space), unused
    dof: [f32; 4],
    /// amount, threshold, 1 for an even background, screen light
    bloom: [f32; 4],
    /// vignette amount, its softness, whole-frame grain, 1 when the output takes sRGB-encoded floats
    post: [f32; 4],
    /// kind, spacing (frame heights), weight (share of spacing), rotation (radians)
    pattern: [f32; 4],
    /// linear colour, opacity
    pattern_color: [f32; 4],
    /// background media: video blur, video dim, image blur, image dim
    bg_video: [f32; 4],
    /// clay: linear colour, 1 when on
    clay: [f32; 4],
    /// shadow: linear tint, 1 when tinted
    shadow_tint: [f32; 4],
    /// the glow round the device: linear colour, strength
    device_glow: [f32; 4],
    /// shadow: 1 on the floor (else a wall), floor y, unused x2
    shadow_geo: [f32; 4],
    /// the pointer drawn on a Mac recording: tip x, y (display coordinates), height (screen heights), alpha
    pointer: [f32; 4],
    /// a laptop's base, for its shadow: sin and cos of the lid's lean, its depth and thickness
    laptop: [f32; 4],
    /// and its hinge (y, z in the lid's space); 1 for a laptop
    laptop_hinge: [f32; 4],
    /// Controls picked out on the screen: x, y, width, height (displayed-video coordinates)
    highlight: [[f32; 4]; MAX_HIGHLIGHTS],
    /// opacity, how far the rest of the screen dims, extra room round the control (screen
    /// heights), corner radius (screen heights)
    highlight_fx: [[f32; 4]; MAX_HIGHLIGHTS],
    /// the outline's linear colour and width (screen heights)
    highlight_color: [[f32; 4]; MAX_HIGHLIGHTS],
    /// background motion: kind, place in its loop (0..1), whole cycles in the loop, grain
    bg_motion: [f32; 4],
    /// the background as the camera sees it: shift across and down (frame widths and heights),
    /// magnification, parallax amount
    bg_view: [f32; 4],
    /// a face cam: centre x, y (frame), diameter (frame heights), opacity
    face: [f32; 4],
    /// 1 for a rounded square, ring width (share of the diameter), unused x2
    face_style: [f32; 4],
    /// the ring's linear colour
    face_ring: [f32; 4],
    /// gradient kind (0 linear, 1 radial, 2 mesh), angle (rad), media blend kind (0..5), background motion amount
    bg_grad: [f32; 4],
    /// media blend colour (sRGB) and opacity (0..1)
    bg_blend_color: [f32; 4],
    /// a laptop's lid turning shut: cos, sin of the turn, pivot y, z (`LaptopBase::lid_uniform`)
    lid: [f32; 4],
    /// and how far it slides back as it does: y, z, unused x2
    lid_slide: [f32; 4],
    /// the studio as the background (1 = on), its tilt (rad), its contrast, unused
    env_bg: [f32; 4],
    /// 3D desk stage world transform (places stage-local `y = 0` flush under the device).
    stage_model: [[f32; 4]; 4],
    /// Stage kind, back wall z, lighting mood, unused.
    stage: [f32; 4],
    stage_lighting: stage::Lighting,
    /// Orthographic light-space view-projection matrix for the 2048x2048 3D PCF shadow map.
    light_vp: [[f32; 4]; 4],
    /// Colour grading (exposure EV, contrast, saturation) and Dip-to-Black factor (0..1).
    grade: [f32; 4],
    /// Screen chrome inner content viewport (`x, y, w, h` in 0..1 screen space; default `[0,0,1,1]`).
    chrome_rect: [f32; 4],
    /// Screen sharpening strength (0..1), screen chrome active (0/1), fade composite opacity (0..1), unused.
    screen_fx: [f32; 4],
    /// The shadows of the hands that hold it: four limbs each (forearm, palm, fingers, thumb), a
    /// line from x, y to x, y in the device's plane
    hand_limbs: [[f32; 4]; 8],
    /// and each limb's half width; all 0 with no hand
    hand_widths: [[f32; 4]; 2],
    /// The hands' finger bones, for the shadows they cast on each other and on the glass: each
    /// from `limb_a` xyz to `limb_b` xyz in the device's space, `limb_a` w thick;
    limb_a: [[f32; 4]; MAX_LIMBS],
    limb_b: [[f32; 4]; MAX_LIMBS],
    /// and how many (x).
    limb_n: [f32; 4],
    /// A hand's sizes: device units to a metre, metres to a unit of its UVs, how far the holding
    /// hand reaches past the device (for its shadow's quad), unused.
    hand_units: [f32; 4],
    /// A Duo in a hand: the device's space to each half's own, and half a half's size.
    half_a: [[f32; 4]; 4],
    half_b: [[f32; 4]; 4],
    half_box: [f32; 4],
    /// A laptop's keys that are down: across, along, half as wide, how far down;
    keys: [[f32; 4]; 4],
    /// and half of each from back to front.
    keys_deep: [f32; 4],
}

/// A hand to hold the main device (see `hand.rs`).
pub struct HandSetup<'a> {
    pub model: std::sync::Arc<hand::HandModel>,
    /// A hand holding the device, and whether it is the left: the right one mirrored, holding
    /// from the device's other side. Its thumb plays the touches it can reach.
    pub hold: Option<(hand::Grip, bool)>,
    /// How it holds a Duo that is open and turned a quarter; `hold` is by its right half, its
    /// fingers round the shut phone's hinge in the grip's `taps`.
    pub hold_tall: Option<hand::Grip>,
    /// A Duo that lies open is in two hands: the left one holds its left half as `hold` does the right.
    pub both: bool,
    /// Whether that hand's thumb plays the touches it reaches; if not they are the pointing
    /// hand's too.
    pub thumb: bool,
    /// A hand that reaches in to press the touches no thumb takes, and whether it is the left
    /// (as a rule the hand that is not holding).
    pub pointer: Option<(hand::Pointer, bool)>,
    /// A laptop's: the same hand on its trackpad, following the recording's pointer.
    pub trackpad: Option<hand::Pointer>,
    /// And on its keyboard, where both hands type (`Engine::set_typing`).
    pub keyboard: Option<hand::Pointer>,
    /// Or it touches the laptop's screen, for each of the touches: not the trackpad then.
    pub touch: Option<hand::Pointer>,
    /// The device's real height in metres: the pointing hand is sized to it.
    pub device_height: f32,
    /// The skin's colour: sRGB pixels, rows from the top, four bytes each.
    pub skin_rgba: &'a [u8],
    /// Its detail, the same size: height (0.5 flat, a millimetre either way), ambient occlusion,
    /// how thin the flesh is, fingernail.
    pub detail_rgba: &'a [u8],
    pub skin_width: u32,
    pub skin_height: u32,
}

/// Finds a baked room by name (`walnut-phone`) for a picture this many pixels tall, so a
/// thumbnail can be given smaller atlases; None when there is no such pack.
pub type BakedSource = std::sync::Arc<dyn Fn(&str, u32) -> Option<baked::BakedStage> + Send + Sync>;

/// A baked stage on the GPU: its mesh and its atlas layers.
struct GpuBaked {
    mesh: GpuMesh,
    group: wgpu::BindGroup,
    /// A whole desk with nothing baked on it: its mesh as it came, for the phone stands to be put
    /// where the phones are, and the scale and the stands it has now.
    desk: Option<(mesh::Mesh, baked::Desk)>,
    units: f32,
    stands: Vec<stage::CompanionStand>,
    /// The display the keyboard and trackpad are in front of, if there is one.
    keys: Option<stage::CompanionStand>,
    /// The stands and the keyboard alone, which cast a shadow with the devices.
    stand_mesh: Option<GpuMesh>,
}

struct GpuHand {
    model: std::sync::Arc<hand::HandModel>,
    /// Its triangles, of the right hand and of the left: the same in every pose.
    triangles: [(wgpu::Buffer, u32); 2],
    skin: wgpu::BindGroup,
    /// Device-space units to a metre of hand, and metres of skin to a unit of its UVs.
    units: [f32; 2],
    hold: Option<GpuHold>,
    /// The left hand on an open Duo's left half.
    second: Option<GpuHold>,
    pointer: Option<GpuPointer>,
}

struct GpuHold {
    grip: hand::Grip,
    tall: Option<hand::Grip>,
    left: bool,
    thumb: bool,
    /// The hand as last posed, and what it was posed as (rounded): it is skinned again only
    /// when it has moved. No mesh while it is out of the picture.
    mesh: std::sync::Mutex<(Option<([[i32; 4]; 5], [i32; 6])>, Option<GpuMesh>)>,
}

/// What a holding hand holds at one moment: with which grip, and the part it is on (the whole
/// device, or half of a Duo).
struct HoldOn<'a> {
    grip: &'a hand::Grip,
    left: bool,
    /// The part's frame in the device's space, half its height there, and its body.
    on: Mat4,
    half_h: f32,
    body: hand::Body,
    /// Where the part is (rounded), to tell whether it has moved.
    key: [i32; 6],
}

struct GpuPointer {
    left: bool,
    /// The hand in its own space (see `hand::HandModel::pointing`), and its fingers' limbs.
    own: Vec<mesh::Vertex>,
    limbs: Vec<hand::Limb>,
    pose: hand::Pointer,
    /// How it is on a laptop's trackpad.
    pad: Option<hand::Pointer>,
    /// And on its keyboard.
    keys: Option<hand::Pointer>,
    /// How it touches a laptop's screen, as `own` and `limbs`.
    touch: Option<(Vec<mesh::Vertex>, Vec<hand::Limb>)>,
    touch_pose: Option<hand::Pointer>,
    /// Where it was last drawn (rounded), and the mesh there; none while it is out of the picture.
    mesh: std::sync::Mutex<(Option<Vec<i32>>, Option<GpuMesh>)>,
    /// The same for the other hand, that types with it and touches the screen's far side.
    other: std::sync::Mutex<(Option<Vec<i32>>, Option<GpuMesh>)>,
}

impl GpuPointer {
    /// The file a laptop's hand has its first pose from.
    fn first(&self, o: &pad_hand::LaptopHand) -> &hand::Pointer {
        self.touch_pose.as_ref().filter(|_| o.screen.is_some()).unwrap_or(&self.pose)
    }
}

/// How far past the device a hand's shadow limbs go, in the device's units.
fn shadow_reach(limbs: &[[f32; 4]; 8], widths: &[[f32; 4]; 2]) -> f32 {
    limbs.iter().zip(widths.as_flattened()).fold(0.0f32, |m, (l, w)| m.max(l[0].abs().max(l[1].abs()).max(l[2].abs()).max(l[3].abs()) + w))
}

/// The most finger bones that cast shadows (see `Globals::limb_a`).
const MAX_LIMBS: usize = 48;

struct GpuMesh {
    vertices: wgpu::Buffer,
    indices: wgpu::Buffer,
    count: u32,
}


struct GpuExtraDevice {
    cfg: ExtraDeviceConfig,
    dims: mesh::PhoneDims,
    crop: [f32; 4],
    screen_aspect: f32,
    body: GpuMesh,
    screen: GpuMesh,
    globals: wgpu::Buffer,
    globals_bg: wgpu::BindGroup,
    picture: Option<GpuPicture>,
}

/// A device picture on the GPU: its texture bound with where it sits, once as drawn and once
/// mirrored for the floor reflection.
struct GpuPicture {
    group: wgpu::BindGroup,
    mirror_group: wgpu::BindGroup,
    /// Its outline (`model::Outline`), for its shadow.
    outline_group: wgpu::BindGroup,
}

struct DuoGpuMeshes {
    key: (duo::DuoState, mesh::DeviceColor, Option<[u16; 3]>, bool, bool),
    body: GpuMesh,
    inner_screen: GpuMesh,
    outer_screen: GpuMesh,
}

pub struct Engine {
    device: wgpu::Device,
    queue: wgpu::Queue,
    cfg: EngineConfig,
    dims: mesh::PhoneDims,
    /// The crop and its aspect as configured; `cfg.crop` / `cfg.screen_aspect` are these
    /// narrowed to a loaded model's screen shape.
    base_crop: [f32; 4],
    base_aspect: f32,
    globals: wgpu::Buffer,
    globals_bg: wgpu::BindGroup,
    outer_globals: wgpu::Buffer,
    outer_globals_bg: wgpu::BindGroup,
    outer_screen_aspect: f32,
    /// Whether the cover has a recording of its own (the touches are then not on it).
    outer_screen_set: bool,
    outer_input_quarter_turns: u32,
    fold_markers: Vec<FoldMarker>,
    duo_gpu: std::sync::Mutex<Option<DuoGpuMeshes>>,
    video_layout: wgpu::BindGroupLayout,
    sampler: wgpu::Sampler,
    bg_pipe: wgpu::RenderPipeline,
    shadow_pipe: wgpu::RenderPipeline,
    stage_pipe: wgpu::RenderPipeline,
    stage_depth_pipe: wgpu::RenderPipeline,
    shadow_device_pipe: wgpu::RenderPipeline,
    shadow_stage_pipe: wgpu::RenderPipeline,
    shadow_map_view: wgpu::TextureView,
    shadow_map_bg: wgpu::BindGroup,
    shadow_map_sampler: wgpu::Sampler,
    stage_mesh: GpuMesh,
    stage_lighting: stage::Lighting,
    stage_mesh_key: (bool, stage::PropLayout, u32, i32, Vec<stage::CompanionStand>),
    baked_pipe: wgpu::RenderPipeline,
    baked_layout: wgpu::BindGroupLayout,
    baked_sampler: wgpu::Sampler,
    /// A baked room drawn in place of the procedural desk (see `set_baked_stage`).
    baked: Option<GpuBaked>,
    /// Where baked rooms come from, by name, and the name last asked for (loaded or not).
    baked_source: Option<BakedSource>,
    baked_name: Option<&'static str>,
    /// The bound environment is the baked room's own, not the studio or the style's HDR.
    baked_env: bool,
    phone_pipe: wgpu::RenderPipeline,
    screen_pipe: wgpu::RenderPipeline,
    hand_layout: wgpu::BindGroupLayout,
    shadow_map_layout: wgpu::BindGroupLayout,
    /// Lights set up by hand and real shadows, made when a scene first has them.
    lights: std::sync::OnceLock<lights::Lights>,
    hand_sampler: wgpu::Sampler,
    hand_pipe: wgpu::RenderPipeline,
    /// The hand holding the main device, if one is.
    hand: Option<GpuHand>,
    /// The times the hands are in the picture for (see `set_hand_spans`).
    hand_spans: Vec<[f64; 2]>,
    reflect_body_pipe: wgpu::RenderPipeline,
    reflect_screen_pipe: wgpu::RenderPipeline,
    /// The resolved linear scene, the Front titles layer, and a 1x1 transparent placeholder.
    linear: wgpu::TextureView,
    front: wgpu::TextureView,
    black_view: wgpu::TextureView,
    /// Post effects and encode to the output format; Front titles into `front`.
    final_pipe: wgpu::RenderPipeline,
    front_pipe: wgpu::RenderPipeline,
    face_pipe: wgpu::RenderPipeline,
    dof: std::sync::OnceLock<Dof>,
    bloom: std::sync::OnceLock<Bloom>,
    /// Pipelines for pre-rendered scenes, made on the first such frame.
    plate: std::sync::OnceLock<plate::Plate>,
    touches: Vec<TouchTrack>,
    /// A Mac recording's pointer path (input-video seconds), drawn as a pointer, and its height in
    /// screen heights.
    pointer: Option<TouchTrack>,
    pointer_height: f32,
    /// What was scrolled in it, as far as the fingers have gone so far (`set_scroll`), and what a
    /// hand on a laptop's trackpad does for all that.
    scroll: Option<TouchTrack>,
    pad_plan: pad_hand::Plan,
    /// What the hands type on a laptop.
    typing: type_hand::Plan,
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
    /// Optional screen-space UI chrome texture (premultiplied sRGB RGBA8) and inner content rect.
    chrome_view: wgpu::TextureView,
    chrome_placeholder: wgpu::TextureView,
    chrome_active: bool,
    chrome_rect: [f32; 4],
    /// Lazily-created offscreen target for artifact-free 3D Fade transitions.
    fade: std::sync::OnceLock<FadePass>,
    /// Small blurred copy of the video: the blurred-video background and screen light.
    blur: (wgpu::TextureView, wgpu::RenderPipeline),
    /// The iPhone Duo's inner and cover pictures, each averaged into a small texture: what a
    /// screen going to sleep or waking is blurred from (see `screen_color`).
    duo_soft: (wgpu::TextureView, wgpu::TextureView),
    overlay_layout: wgpu::BindGroupLayout,
    overlay_flat_pipe: wgpu::RenderPipeline,
    overlay_scene_pipe: wgpu::RenderPipeline,
    /// A device picture (`model::Picture`) over its card, and its floor reflection.
    picture_pipe: wgpu::RenderPipeline,
    reflect_picture_pipe: wgpu::RenderPipeline,
    /// The shadow of a device picture: of its own outline.
    picture_shadow_pipe: wgpu::RenderPipeline,
    /// The devices shading themselves (`Occlusion`): their depth drawn alone, the light worked
    /// out from it, then smoothed.
    occlusion: Occlusion,
    unoccluded_bg: wgpu::BindGroup,
    depth_pipe: wgpu::RenderPipeline,
    occlusion_pipe: wgpu::RenderPipeline,
    occlusion_smooth_pipe: wgpu::RenderPipeline,
    picture_sampler: wgpu::Sampler,
    /// The main device's picture, when its model is one.
    picture: Option<GpuPicture>,
    overlays: Vec<GpuOverlay>,
    camera_moves: Vec<CameraMove>,
    transitions: Vec<DeviceTransition>,
    device_moves: Vec<CameraMove>,
    censors: Vec<Censor>,
    highlights: Vec<Highlight>,
    globals_layout: wgpu::BindGroupLayout,
    env_sampler: wgpu::Sampler,
    env_view: wgpu::TextureView,
    /// The studio in the bound environment texture (when no HDR file is set).
    env_studio: envmap::Studio,
    env_custom: Option<std::sync::Arc<envmap::EnvMap>>,
    shader: wgpu::ShaderModule,
    /// Sub-frame and accumulation targets, made on the first blurred frame.
    motion_blur: std::sync::OnceLock<MotionBlur>,
    /// Mid-clip rotation markers on the primary device.
    rotation_markers: Vec<RotationMarker>,
    /// World-space offset and scale of the primary device in multi-device scenes.
    primary_placement: PrimaryPlacement,
    /// Optional end time after which the primary device is hidden (for sequential device handoffs).
    primary_visible_end: Option<f64>,
    /// When the main device first shows (output seconds): an intro card on the scene's own
    /// background keeps it out of the frame until the card leaves.
    primary_visible_start: Option<f64>,
    /// Output-time ranges `[start, end)` where the main device is out of the frame: gaps left
    /// on its track by a deleted clip, where the background shows.
    primary_hidden: Vec<(f64, f64)>,
    /// Additional 3D devices composited in the same scene.
    extra_devices: Vec<GpuExtraDevice>,
}


struct GpuOverlay {
    layer: OverlayLayer,
    /// One quad per piece of the picture (one for a layer that isn't cut).
    pieces: Vec<GpuPiece>,
}

struct GpuPiece {
    piece: overlay::Piece,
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
    /// 1/width, 1/height of the picture, then cos and sin of the turn
    texel: [f32; 4],
    /// The piece's part of the picture: x, y, width, height (0..1)
    uv: [f32; 4],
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
/// The room a motion's sway leaves at the frame's top and bottom, as a share of its height.
const EDGE_ROOM: f32 = 0.025;
/// The furthest the camera stands back to make that room.
const MAX_HEADROOM: f32 = 1.12;
/// Blurred rectangles on screen at once. Keep in step with `censor` in scene.wgsl.
const MAX_CENSORS: usize = 32;

/// Gap between the resting device's bottom edge and the reflective floor.
const FLOOR_GAP: f32 = 0.05;
/// How much longer a laptop's lens is than a phone's (see `globals_at`).
const LAPTOP_LENS: f32 = 1.7;
/// How far behind a device standing on a floor the studio's wall is, for lights set up by hand.
const SWEEP_WALL: f32 = 2.6;
/// How much further off lamps stand from a laptop than from a phone (`lights::Surroundings::spread`).
const LAPTOP_LAMPS: f32 = 1.7;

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

    pub fn with_device(device: wgpu::Device, queue: wgpu::Queue, mut cfg: EngineConfig) -> Self {
        let (base_crop, base_aspect) = (cfg.crop, cfg.screen_aspect);
        (cfg.crop, cfg.screen_aspect) = fit_crop(base_crop, base_aspect, cfg.device_model.as_deref());
        let dims = match &cfg.device_model {
            Some(m) => m.dims,
            None => cfg.style.dims(cfg.screen_aspect),
        };
        // Float outputs (10-bit export) render linear into a float target, then an encode pass
        // writes sRGB-encoded values; 8-bit sRGB outputs let the hardware encode.
        let scene_format = LINEAR;
        let shader = device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("scene"),
            source: wgpu::ShaderSource::Wgsl(concat!(include_str!("scene.wgsl"), include_str!("lights.wgsl")).into()),
        });

        let globals = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("globals"),
            size: std::mem::size_of::<Globals>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let outer_globals = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("outer globals"),
            size: std::mem::size_of::<Globals>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let globals_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("globals"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::VERTEX_FRAGMENT,
                    ty: wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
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
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering),
                    count: None,
                },
                // How much light reaches each pixel of a device (`Occlusion`).
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                // Optional screen-space UI chrome (premultiplied sRGB RGBA8).
                wgpu::BindGroupLayoutEntry {
                    binding: 4,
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
        let occlusion = Occlusion::new(&device, &globals_layout, cfg.width, cfg.height);
        let chrome_placeholder = unorm_rgba_texture(&device, &queue, 1, 1, &[0, 0, 0, 0]).create_view(&Default::default());
        let chrome_view = unorm_rgba_texture(&device, &queue, 1, 1, &[0, 0, 0, 0]).create_view(&Default::default());
        let env_sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("environment"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            address_mode_u: wgpu::AddressMode::Repeat,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            ..Default::default()
        });
        let env_view = env_texture(&device, &queue, &envmap::studio(cfg.style.studio));
        let globals_bg = globals_group(&device, &globals_layout, &globals, &env_view, &env_sampler, &occlusion.light, &chrome_view);
        let outer_globals_bg = globals_group(&device, &globals_layout, &outer_globals, &env_view, &env_sampler, &occlusion.light, &chrome_placeholder);
        // For the passes that make the occlusion: the same, with nothing occluded.
        let unoccluded_bg = globals_group(&device, &globals_layout, &globals, &env_view, &env_sampler, &occlusion.white, &chrome_placeholder);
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
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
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
            attributes: &wgpu::vertex_attr_array![0 => Float32x3, 1 => Float32x3, 2 => Float32x2, 3 => Float32, 4 => Float32x3, 5 => Float32x2],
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
        let shadow_map_view = device
            .create_texture(&wgpu::TextureDescriptor {
                label: Some("3d shadow map"),
                size: wgpu::Extent3d { width: 2048, height: 2048, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: DEPTH,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
            })
            .create_view(&Default::default());
        let shadow_map_sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("3d shadow comparison"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            address_mode_u: wgpu::AddressMode::ClampToEdge,
            address_mode_v: wgpu::AddressMode::ClampToEdge,
            compare: Some(wgpu::CompareFunction::LessEqual),
            ..Default::default()
        });
        let shadow_map_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("3d shadow map"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Depth,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 1,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Comparison),
                    count: None,
                },
            ],
        });
        let shadow_map_bg = device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("3d shadow map"),
            layout: &shadow_map_layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&shadow_map_view) },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&shadow_map_sampler) },
            ],
        });
        let layout_stage = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("stage + shadow map"),
            bind_group_layouts: &[Some(&globals_layout), Some(&video_layout), Some(&shadow_map_layout)],
            immediate_size: 0,
        });
        let stage_pipe = pipeline_with(
            "stage",
            &layout_stage,
            "vs_stage",
            "fs_stage",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::Less),
            Some(wgpu::Face::Back),
        );
        let baked_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("baked stage"),
            entries: &[
                wgpu::BindGroupLayoutEntry {
                    binding: 0,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2Array,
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
                // The devices' shadow map, for what they keep of the key light from the room.
                wgpu::BindGroupLayoutEntry {
                    binding: 2,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Depth,
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                    count: None,
                },
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
                    visibility: wgpu::ShaderStages::FRAGMENT,
                    ty: wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Comparison),
                    count: None,
                },
            ],
        });
        let layout_baked = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("baked stage"),
            bind_group_layouts: &[Some(&globals_layout), Some(&video_layout), Some(&baked_layout)],
            immediate_size: 0,
        });
        // Leaves are single sheets seen from both sides, so nothing is culled.
        let baked_pipe = pipeline_with(
            "baked stage",
            &layout_baked,
            "vs_stage",
            "fs_baked",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::Less),
            None,
        );
        let baked_sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("baked stage"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            anisotropy_clamp: 16,
            ..Default::default()
        });
        let stage_depth_pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("stage depth"),
            layout: Some(&layout0),
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("vs_stage"),
                compilation_options: Default::default(),
                buffers: &[Some(vertex_layout.clone())],
            },
            primitive: wgpu::PrimitiveState { cull_mode: Some(wgpu::Face::Back), ..Default::default() },
            depth_stencil: Some(depth_state(true, wgpu::CompareFunction::Less)),
            multisample: wgpu::MultisampleState::default(),
            fragment: None,
            multiview_mask: None,
            cache: None,
        });
        let shadow_depth = wgpu::DepthStencilState {
            format: DEPTH,
            depth_write_enabled: Some(true),
            depth_compare: Some(wgpu::CompareFunction::Less),
            stencil: Default::default(),
            bias: wgpu::DepthBiasState { constant: 2, slope_scale: 1.8, clamp: 0.0 },
        };
        let shadow_device_pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("shadow map device"),
            layout: Some(&layout0),
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("vs_shadow_device"),
                compilation_options: Default::default(),
                buffers: &[Some(vertex_layout.clone())],
            },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: Some(shadow_depth.clone()),
            multisample: wgpu::MultisampleState::default(),
            fragment: None,
            multiview_mask: None,
            cache: None,
        });
        let shadow_stage_pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("shadow map stage"),
            layout: Some(&layout0),
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("vs_shadow_stage"),
                compilation_options: Default::default(),
                buffers: &[Some(vertex_layout.clone())],
            },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: Some(shadow_depth),
            multisample: wgpu::MultisampleState::default(),
            fragment: None,
            multiview_mask: None,
            cache: None,
        });
        let init_props = Self::prop_layout_for(&cfg, &dims);
        let stage_mesh_key = (cfg.style.stage.has_mat(), init_props, cfg.style.stage_prop_mask, 0, Vec::new());
        let (stage_mesh, stage_lighting) = stage::build_lit(stage_mesh_key.0, init_props, stage_mesh_key.2, 0.0, &[]);
        let stage_mesh = upload_mesh(&device, &stage_mesh, "stage");
        // (With the video's group: a laptop's base is lit by its screen, `lid_spill`.)
        let phone_pipe = pipeline(
            "phone",
            &layout1,
            "vs_phone",
            "fs_phone",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::Less),
        );
        // The devices' depth alone, for `Occlusion`: one sample a pixel, nothing coloured.
        let depth_pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("device depth"),
            layout: Some(&layout0),
            vertex: wgpu::VertexState {
                module: &shader,
                entry_point: Some("vs_phone"),
                compilation_options: Default::default(),
                buffers: &[Some(vertex_layout.clone())],
            },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: Some(depth_state(true, wgpu::CompareFunction::Less)),
            multisample: wgpu::MultisampleState::default(),
            fragment: None,
            multiview_mask: None,
            cache: None,
        });
        let occlusion_pipe = occlusion.pipeline(&device, &shader, "fs_occlusion");
        let occlusion_smooth_pipe = occlusion.pipeline(&device, &shader, "fs_occlusion_smooth");
        let screen_pipe = pipeline(
            "screen",
            &layout1,
            "vs_phone",
            "fs_screen",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::LessEqual),
        );
        let hand_layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("hand"),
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
                wgpu::BindGroupLayoutEntry {
                    binding: 3,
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
        let hand_sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("hand"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            anisotropy_clamp: 8,
            ..Default::default()
        });
        let layout_hand = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("globals + hand"),
            bind_group_layouts: &[Some(&globals_layout), Some(&hand_layout)],
            immediate_size: 0,
        });
        let hand_pipe = pipeline(
            "hand",
            &layout_hand,
            "vs_hand",
            "fs_hand",
            &[Some(vertex_layout.clone())],
            None,
            depth_state(true, wgpu::CompareFunction::Less),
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
        // The picture writes depth where it's solid (its clear hole is discarded), so other
        // devices and scene titles pass behind it properly.
        let picture_pipe = pipeline_with(
            "device picture",
            &layout_overlay,
            "vs_picture",
            "fs_picture",
            &[],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(true, wgpu::CompareFunction::LessEqual),
            None,
        );
        let reflect_picture_pipe = pipeline_with(
            "device picture reflection",
            &layout_overlay,
            "vs_picture",
            "fs_picture",
            &[],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::Always),
            None,
        );
        let picture_shadow_pipe = pipeline_with(
            "device picture shadow",
            &layout_overlay,
            "vs_shadow",
            "fs_shadow_outline",
            &[],
            Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
            depth_state(false, wgpu::CompareFunction::Always),
            None,
        );
        let picture_sampler = device.create_sampler(&wgpu::SamplerDescriptor {
            label: Some("device picture"),
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            mipmap_filter: wgpu::MipmapFilterMode::Linear,
            anisotropy_clamp: 8,
            ..Default::default()
        });
        let picture = cfg.device_model.as_deref().and_then(|m| gpu_picture(&device, &queue, &overlay_layout, &picture_sampler, m));

        let (body, screen) = match &cfg.device_model {
            Some(m) => (upload_mesh(&device, &m.body, "body"), upload_mesh(&device, &m.screen, "screen")),
            None => (
                upload_mesh(&device, &mesh::phone_body_with(&dims, cfg.style.device_color, cfg.style.device_logo, cfg.style.body_options()), "body"),
                upload_mesh(&device, &mesh::phone_screen_with(&dims, cfg.style.hide_notch), "screen"),
            ),
        };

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
                // Lens blur reads it back: how far each pixel is from the camera.
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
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
        let blur = {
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
        };
        let soft = |label: &str| {
            device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some(label),
                    // (Coarse enough that the blur's samples, at their widest, are no further apart than its texels.)
                    size: wgpu::Extent3d { width: 128, height: 128, depth_or_array_layers: 1 },
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Rgba16Float,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                })
                .create_view(&Default::default())
        };
        let duo_soft = (soft("duo inner, soft"), soft("duo cover, soft"));

        let target = |label: &str, format: wgpu::TextureFormat| {
            device
                .create_texture(&wgpu::TextureDescriptor {
                    label: Some(label),
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                })
                .create_view(&Default::default())
        };
        let linear = target("linear scene", LINEAR);
        let front = target("front titles", LINEAR);
        let black_view = device
            .create_texture_with_data(
                &queue,
                &wgpu::TextureDescriptor {
                    label: Some("black"),
                    size: wgpu::Extent3d { width: 1, height: 1, depth_or_array_layers: 1 },
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: LINEAR,
                    usage: wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                },
                wgpu::util::TextureDataOrder::LayerMajor,
                &[0u8; 8],
            )
            .create_view(&Default::default());
        let final_pipe = fullscreen_pipeline(&device, &shader, &globals_layout, &video_layout, "final", "fs_final", cfg.output_format, None);
        let front_pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("front titles"),
            layout: Some(&layout_overlay),
            vertex: wgpu::VertexState { module: &shader, entry_point: Some("vs_overlay"), compilation_options: Default::default(), buffers: &[] },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(wgpu::FragmentState {
                module: &shader,
                entry_point: Some("fs_overlay"),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState {
                    format: LINEAR,
                    blend: Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });
        // Face cams: a track's video in a bubble, drawn with the front titles.
        let face_pipe = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("face cam"),
            layout: Some(&layout1),
            vertex: wgpu::VertexState { module: &shader, entry_point: Some("vs_face"), compilation_options: Default::default(), buffers: &[] },
            primitive: wgpu::PrimitiveState::default(),
            depth_stencil: None,
            multisample: wgpu::MultisampleState::default(),
            fragment: Some(wgpu::FragmentState {
                module: &shader,
                entry_point: Some("fs_face"),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState {
                    format: LINEAR,
                    blend: Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });

        let cfg_studio = cfg.style.studio;
        Engine {
            device,
            queue,
            cfg,
            reflect_body_pipe,
            reflect_screen_pipe,
            linear,
            front,
            black_view,
            final_pipe,
            front_pipe,
            face_pipe,
            dof: std::sync::OnceLock::new(),
            bloom: std::sync::OnceLock::new(),
            plate: std::sync::OnceLock::new(),
            touches: Vec::new(),
            pointer: None,
            pointer_height: 0.0,
            scroll: None,
            pad_plan: Default::default(),
            typing: Default::default(),
            touch_offset: 0.0,
            indicator_radius: 0.03,
            dims,
            base_crop,
            base_aspect,
            globals,
            globals_bg,
            outer_globals,
            outer_globals_bg,
            outer_screen_aspect: duo::OUTER_ASPECT,
            outer_screen_set: false,
            outer_input_quarter_turns: 0,
            fold_markers: Vec::new(),
            duo_gpu: std::sync::Mutex::new(None),
            video_layout,
            sampler,
            bg_pipe,
            shadow_pipe,
            stage_pipe,
            stage_depth_pipe,
            shadow_device_pipe,
            shadow_stage_pipe,
            shadow_map_view,
            shadow_map_bg,
            shadow_map_sampler,
            stage_mesh,
            stage_mesh_key,
            stage_lighting,
            baked_pipe,
            baked_layout,
            baked_sampler,
            baked: None,
            baked_source: None,
            baked_name: None,
            baked_env: false,
            phone_pipe,
            screen_pipe,
            hand_layout,
            shadow_map_layout,
            lights: std::sync::OnceLock::new(),
            hand_sampler,
            hand_pipe,
            hand: None,
            hand_spans: Vec::new(),
            body,
            screen,
            msaa_view,
            depth_view,
            bg_view,
            bg_aspect,
            chrome_view,
            chrome_placeholder,
            chrome_active: false,
            chrome_rect: [0.0, 0.0, 1.0, 1.0],
            fade: std::sync::OnceLock::new(),
            blur,
            duo_soft,
            overlay_layout,
            overlay_flat_pipe,
            overlay_scene_pipe,
            picture_pipe,
            reflect_picture_pipe,
            picture_shadow_pipe,
            occlusion,
            unoccluded_bg,
            depth_pipe,
            occlusion_pipe,
            occlusion_smooth_pipe,
            picture_sampler,
            picture,
            overlays: Vec::new(),
            camera_moves: Vec::new(),
            transitions: Vec::new(),
            device_moves: Vec::new(),
            censors: Vec::new(),
            highlights: Vec::new(),
            globals_layout,
            env_sampler,
            env_view,
            env_studio: cfg_studio,
            env_custom: None,
            shader,
            motion_blur: std::sync::OnceLock::new(),
            rotation_markers: Vec::new(),
            primary_placement: PrimaryPlacement::default(),
            primary_visible_end: None,
            primary_visible_start: None,
            primary_hidden: Vec::new(),
            extra_devices: Vec::new(),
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

    /// Changes the look without rebuilding pipelines; the phone mesh is rebuilt only when its
    /// shape or colour changes.
    pub fn set_style(&mut self, style: Style) {
        let changed = style.corner_r() != self.cfg.style.corner_r()
            || style.flat != self.cfg.style.flat
            || style.screen_only != self.cfg.style.screen_only
            || style.screen_corner != self.cfg.style.screen_corner
            || style.device_color != self.cfg.style.device_color
            || style.custom_finish != self.cfg.style.custom_finish
            || style.custom_finish_color != self.cfg.style.custom_finish_color
            || style.hide_notch != self.cfg.style.hide_notch
            || style.device_size != self.cfg.style.device_size
            || style.watch_band != self.cfg.style.watch_band
            || style.duo_pose != self.cfg.style.duo_pose
            || (style.duo_fold_deg - self.cfg.style.duo_fold_deg).abs() > 1e-3
            || style.device_logo != self.cfg.style.device_logo
            || style.island != self.cfg.style.island;
        let studio_changed = style.studio != self.env_studio;
        self.cfg.style = style;
        if changed && self.cfg.device_model.is_none() {
            self.dims = self.compute_duo_framing_dims();
            if !self.is_duo() {
                self.body = upload_mesh(&self.device, &mesh::phone_body_with(&self.dims, style.device_color, style.device_logo, style.body_options()), "body");
                self.screen = upload_mesh(&self.device, &mesh::phone_screen_with(&self.dims, style.hide_notch), "screen");
            }
            if let Ok(mut guard) = self.duo_gpu.lock() {
                *guard = None;
            }
        }
        if studio_changed && self.env_custom.is_none() && !self.baked_env {
            self.env_studio = style.studio;
            self.bind_env(&envmap::studio(style.studio));
        }
        self.sync_stage_mesh();
    }

    fn prop_layout_for(cfg: &EngineConfig, dims: &mesh::PhoneDims) -> stage::PropLayout {
        if !cfg.style.stage.is_active() || !cfg.style.stage_props {
            return stage::PropLayout::None;
        }
        if dims.model.monitor() && !cfg.style.screen_only && !cfg.style.flat {
            return match dims.model {
                mesh::DeviceSize::MonitorXdr => stage::PropLayout::DesktopXdr,
                mesh::DeviceSize::Imac => stage::PropLayout::DesktopImac,
                _ => stage::PropLayout::Desktop,
            };
        }
        if dims.base.is_some() {
            return match dims.model {
                mesh::DeviceSize::Laptop16 | mesh::DeviceSize::Laptop16Oled => stage::PropLayout::Laptop16,
                _ => stage::PropLayout::Laptop,
            };
        }
        let quarter = (cfg.style.device_roll_deg / 90.0).round() as i32;
        let upright = quarter.rem_euclid(2) == 0;
        let is_phone = !dims.flat
            && !cfg.style.screen_only
            && dims.model != mesh::DeviceSize::Duo
            && !dims.model.watch()
            && cfg.screen_aspect < 0.85
            && upright;
        if is_phone {
            return stage::PropLayout::PhoneStand;
        }
        stage::PropLayout::Decor
    }

    fn prop_layout(&self) -> stage::PropLayout {
        Self::prop_layout_for(&self.cfg, &self.dims)
    }

    /// Whether the desk has stands for the phones on it.
    fn has_stands(&self) -> bool {
        self.stage_active() && self.cfg.style.stage_props && self.cfg.style.stage_prop_mask & stage::PROP_PERIPHERALS != 0
    }

    /// Whether the first device is a phone on a desk stand.
    fn on_stand(&self) -> bool {
        self.has_stands() && self.prop_layout() == stage::PropLayout::PhoneStand
    }

    /// Whether another device is an upright phone, which a desk has a stand for.
    fn companion_on_stand(&self, dev: &GpuExtraDevice) -> bool {
        self.has_stands()
            && dev.cfg.face_cam.is_none()
            && !dev.dims.flat
            && !dev.cfg.screen_only
            && dev.dims.base.is_none()
            && !dev.dims.model.monitor()
            && dev.dims.model != mesh::DeviceSize::Duo
            && !dev.dims.model.watch()
            && dev.screen_aspect < 0.85
    }

    /// How a device is turned where it's put, besides any motion.
    fn own_turn(cfg: &ExtraDeviceConfig) -> glam::Mat3 {
        glam::Mat3::from_rotation_y(cfg.yaw_deg.to_radians())
            * glam::Mat3::from_rotation_x(-cfg.pitch_deg.to_radians())
            * glam::Mat3::from_rotation_z(-cfg.roll_deg.to_radians())
    }

    /// The stands of the phones that move with the first device, its own (which faces front) first.
    fn docks(&self) -> Vec<motion::Dock> {
        let st = &self.cfg.style;
        let turn = glam::Mat3::from_rotation_y(st.device_yaw_deg.to_radians())
            * glam::Mat3::from_rotation_x(-st.device_pitch_deg.to_radians())
            * glam::Mat3::from_rotation_z(-st.device_roll_deg.to_radians());
        // (Alone, a device is turned after its motion; in a group, before.)
        let first = if self.primary_placement.is_identity() {
            motion::Dock { before: turn, ..Default::default() }
        } else {
            motion::Dock { after: turn, ..Default::default() }
        };
        let linked = self.extra_devices.iter().filter(|d| d.cfg.linked && self.companion_on_stand(d));
        std::iter::once(first)
            .chain(linked.map(|d| motion::Dock { after: Self::own_turn(&d.cfg), stand_yaw: d.cfg.yaw_deg.to_radians(), ..Default::default() }))
            .collect()
    }

    fn stage_floor_y(&self) -> f32 {
        let floor_gap = 0.002 + if self.on_stand() { stage::MAGSAFE_LIFT } else { 0.0 };
        self.dims.base.map_or(self.fit_centre_y() - (self.fit_halves().1 + floor_gap), |b| b.front_bottom().x - 0.002)
    }

    fn stage_transform(&self, floor_y: f32) -> Mat4 {
        if let Some(b) = self.dims.base {
            // A laptop's local desk origin is under the middle of the base, not the lid.
            let origin = b.point(0.0, b.depth * 0.5, 1.0) - b.up() * 0.002;
            Mat4::from_translation(origin) * Mat4::from_rotation_x(b.lean)
        } else {
            Mat4::from_translation(Vec3::new(0.0, floor_y, 0.0))
        }
    }

    /// Where the other devices that are upright phones stand on the desk, first to last.
    fn companion_stands(&self) -> Vec<stage::CompanionStand> {
        let mut stands = Vec::new();
        if !self.has_stands() {
            return stands;
        }
        let dh = 2.0 * self.dims.half_h;
        let floor_y = self.stage_floor_y();
        for dev in &self.extra_devices {
            if self.companion_on_stand(dev) {
                let center = Vec3::new(dev.cfg.pos_x, -dev.cfg.pos_y, dev.cfg.pos_z) * dh;
                let p = self.stage_transform(floor_y).inverse().transform_point3(center);
                stands.push(stage::CompanionStand::new(p.x, p.z, p.y.max(0.35), dev.cfg.yaw_deg, dev.cfg.scale.clamp(0.35, 1.4)));
            }
        }
        stands
    }

    /// The baked room that stands in for the procedural desk as things are, if one was made for
    /// it: for a phone by itself a close-up with the phone's own shadow in it, for a laptop or for
    /// several devices the whole desk. Every prop is baked in, so anything else (a prop switched
    /// off, a lighting mood) keeps the procedural desk.
    fn wanted_baked(&self) -> Option<&'static str> {
        use stage::{PropLayout, Stage};
        let st = &self.cfg.style;
        if !self.stage_active() || !st.stage_room || !st.stage_props || st.stage_prop_mask & stage::PROP_ALL != stage::PROP_ALL || st.stage_mood != stage::StageMood::Auto {
            return None;
        }
        let alone = self.primary_placement.pos_x.abs() < 1e-3 && !self.extra_devices.iter().any(|d| d.cfg.face_cam.is_none());
        let desk = match self.prop_layout() {
            PropLayout::PhoneStand => !alone,
            PropLayout::Laptop | PropLayout::Laptop16 | PropLayout::Desktop | PropLayout::DesktopXdr | PropLayout::DesktopImac => true,
            _ => return None,
        };
        Some(match (st.stage, desk) {
            (Stage::Walnut, false) => "walnut-phone",
            (Stage::Oak, false) => "oak-phone",
            (Stage::Concrete, false) => "concrete-phone",
            (Stage::Obsidian, false) => "obsidian-phone",
            (Stage::Loft, false) => "loft-phone",
            (Stage::Midnight, false) => "midnight-phone",
            (Stage::Walnut, true) => "walnut-desk",
            (Stage::Oak, true) => "oak-desk",
            (Stage::Concrete, true) => "concrete-desk",
            (Stage::Obsidian, true) => "obsidian-desk",
            (Stage::Loft, true) => "loft-desk",
            (Stage::Midnight, true) => "midnight-desk",
            (Stage::None, _) => return None,
        })
    }

    /// Engine units to a metre: every device is 2 units tall, whatever its real height.
    fn units_per_metre(dims: &mesh::PhoneDims) -> f32 {
        let mm = match dims.model {
            _ if dims.base.is_some() => laptop::MM * dims.hardware_scale,
            mesh::DeviceSize::Monitor => monitor::MM,
            mesh::DeviceSize::MonitorXdr => monitor_xdr::MM,
            mesh::DeviceSize::Imac => imac::MM,
            _ => 1.0 / 75.0,
        };
        mm * 1000.0
    }

    /// The first display on the desk, which the keyboard and trackpad are in front of: its place,
    /// and its units to a metre.
    fn display_on_desk(&self) -> Option<stage::CompanionStand> {
        use stage::PropLayout::{Desktop, DesktopImac, DesktopXdr};
        let dh = 2.0 * self.dims.half_h;
        if matches!(self.prop_layout(), Desktop | DesktopXdr | DesktopImac) {
            return Some(stage::CompanionStand::new(self.primary_placement.pos_x * dh, 0.0, 0.0, 0.0, Self::units_per_metre(&self.dims)));
        }
        let shown = |d: &&GpuExtraDevice| d.cfg.face_cam.is_none() && d.dims.model.monitor() && !d.cfg.screen_only && !d.dims.flat;
        self.extra_devices.iter().find(shown).map(|d| {
            let p = self.stage_transform(self.stage_floor_y()).inverse().transform_point3(Vec3::new(d.cfg.pos_x, -d.cfg.pos_y, d.cfg.pos_z) * dh);
            stage::CompanionStand::new(p.x, p.z, 0.0, d.cfg.yaw_deg, Self::units_per_metre(&d.dims) * d.cfg.scale)
        })
    }

    /// Puts a baked desk's phone stand under each upright phone standing on it, and its keyboard
    /// in front of a display.
    fn sync_stands(&mut self) {
        if self.baked.as_ref().is_none_or(|b| b.desk.is_none()) {
            return;
        }
        let mut stands: Vec<stage::CompanionStand> = Vec::new();
        if self.prop_layout() == stage::PropLayout::PhoneStand {
            let x = self.primary_placement.pos_x * 2.0 * self.dims.half_h;
            stands.push(stage::CompanionStand::new(x, 0.0, 0.0, 0.0, 1.0));
        }
        stands.extend(self.companion_stands());
        let units = Self::units_per_metre(&self.dims);
        let keys = self.display_on_desk();
        let Some(baked) = &mut self.baked else { return };
        let Some((mesh, desk)) = &baked.desk else { return };
        if baked.units == units && baked.stands == stands && baked.keys == keys {
            return;
        }
        let (whole, alone) = desk.laid(mesh, units, &stands, keys);
        baked.mesh = upload_mesh(&self.device, &whole, "baked stage");
        baked.stand_mesh = (!alone.indices.is_empty()).then(|| upload_mesh(&self.device, &alone, "baked stands"));
        (baked.units, baked.stands, baked.keys) = (units, stands, keys);
    }

    /// Gives the engine somewhere to find baked rooms; it loads the one that fits whenever the
    /// stage, the device or the props change.
    pub fn set_baked_source(&mut self, source: Option<BakedSource>) {
        self.baked_source = source;
        self.baked_name = None;
        self.set_baked_stage(None); // (with its light)
        self.sync_baked();
    }

    /// The baked room the desk should be in, when the source hasn't got it: the drawn desk stands
    /// in for it.
    pub fn missing_room(&self) -> Option<&'static str> {
        self.wanted_baked().filter(|_| self.baked.is_none())
    }

    /// Asks the source again for a room it didn't have (it has been downloaded since).
    pub fn refresh_room(&mut self) {
        if self.missing_room().is_some() {
            self.baked_name = None;
            self.sync_stage_mesh();
        }
    }

    fn sync_baked(&mut self) {
        let Some(source) = self.baked_source.clone() else { return };
        let wanted = self.wanted_baked();
        if wanted != self.baked_name {
            self.baked_name = wanted;
            let height = self.cfg.height;
            self.set_baked_stage(wanted.and_then(|name| source(name, height)));
        }
    }

    fn sync_stage_mesh(&mut self) {
        self.sync_baked();
        self.sync_stands();
        let dh = 2.0 * self.dims.half_h;
        let primary_x = self.primary_placement.pos_x * dh;
        let primary_x_milli = (primary_x * 1000.0).round() as i32;
        let key = (self.cfg.style.stage.has_mat(), self.prop_layout(), self.cfg.style.stage_prop_mask, primary_x_milli, self.companion_stands());
        if key != self.stage_mesh_key {
            let (mesh, lighting) = stage::build_lit(key.0, key.1, key.2, primary_x, &key.4);
            self.stage_mesh = upload_mesh(&self.device, &mesh, "stage");
            self.stage_lighting = lighting;
            self.stage_mesh_key = key;
        }
    }

    fn is_duo(&self) -> bool {
        self.cfg.device_model.is_none() && !self.cfg.style.screen_only && self.cfg.style.device_size == mesh::DeviceSize::Duo
    }

    fn compute_duo_framing_dims(&self) -> mesh::PhoneDims {
        if !self.is_duo() {
            return self.cfg.style.dims(self.cfg.screen_aspect);
        }
        let mut d = duo::dims(&duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &[], 0.0), self.cfg.style.flat);
        // When fold animations are present, keep framing wide enough for the largest pose so the
        // camera stays rock-steady as the Duo opens and closes.
        for m in &self.fold_markers {
            let md = duo::dims(&duo::state_at(m.pose, m.fold_deg, &[], 0.0), self.cfg.style.flat);
            d.half_w = d.half_w.max(md.half_w);
            d.half_h = d.half_h.max(md.half_h);
            d.half_depth = d.half_depth.max(md.half_depth);
        }
        d
    }

    /// How far open the main laptop's lid is at `t` (0 shut, 1 at rest): its lid keys (the fold
    /// markers, on a laptop) over the opening as it enters.
    fn lid_open(&self, base: &laptop::LaptopBase, t: f64) -> f32 {
        let st = &self.cfg.style;
        let keyed = |at: &dyn Fn(f64) -> f32| match self.hand {
            Some(_) => laptop::lid_opened_by_hand(&self.fold_markers, base.rest_deg(), t, at),
            None => laptop::lid_open_with(&self.fold_markers, base.rest_deg(), t, at),
        };
        keyed(&|t| {
            if !st.lid_intro {
                return 1.0;
            }
            let t = (t - st.motion_delay.max(0.0) as f64).max(0.0) * st.motion_speed.clamp(0.25, 4.0) as f64;
            if self.hand.is_some() { laptop::lid_open_by_hand(t) } else { laptop::lid_open_at(t) }
        })
    }

    /// Sets timeline fold keyframes for an animated foldable iPhone Duo; on a laptop they are its
    /// lid's keys (`laptop::lid_open_with`).
    pub fn set_fold_markers(&mut self, markers: Vec<FoldMarker>) {
        self.fold_markers = markers;
        if self.is_duo() {
            self.dims = self.compute_duo_framing_dims();
        }
    }

    /// Sets the aspect ratio and display rotation of the optional paired outer cover video for iPhone Duo.
    /// The Duo's pose and how lit its screens are at `t`, with the hinge's shade where the style asks for it.
    fn duo_screens(&self, t: f64) -> (duo::DuoState, duo::DuoScreens, Option<duo::HingeShade>) {
        let style = &self.cfg.style;
        let (state, screens) = duo::sample_at(style.duo_pose, style.duo_fold_deg, &self.fold_markers, t);
        if !style.duo_hinge_shade { return (state, screens, None); }
        let (screens, shade) = duo::hinge_shade(&state, screens);
        (state, screens, Some(shade))
    }

    pub fn set_outer_screen_info(&mut self, screen_aspect: f32, input_quarter_turns: u32) {
        self.outer_screen_aspect = screen_aspect.max(0.1);
        self.outer_screen_set = true;
        self.outer_input_quarter_turns = input_quarter_turns % 4;
    }

    /// Rebuilds the cached Duo GPU meshes if the fold angle, pose orientation or look changed.
    fn sync_duo_meshes(&self, st: &duo::DuoState) {
        let custom_key = self.cfg.style.custom_finish.then(|| {
            self.cfg.style.custom_finish_color.map(|v| (v.clamp(0.0, 1.0) * 1000.0).round() as u16)
        });
        let key = (
            *st,
            self.cfg.style.device_color,
            custom_key,
            self.cfg.style.device_logo,
            self.cfg.style.flat,
        );
        let mut guard = self.duo_gpu.lock().unwrap_or_else(|e| e.into_inner());
        if guard.as_ref().is_some_and(|g| g.key == key) {
            return;
        }
        let custom_color = self.cfg.style.custom_finish.then_some(self.cfg.style.custom_finish_color);
        let body = upload_mesh(&self.device, &duo::body_with(st, self.cfg.style.device_color, self.cfg.style.device_logo, self.cfg.style.flat, custom_color), "duo body");
        let inner_screen = upload_mesh(&self.device, &duo::inner_screen(st), "duo inner screen");
        let outer_screen = upload_mesh(&self.device, &duo::outer_screen(st), "duo outer screen");
        *guard = Some(DuoGpuMeshes { key, body, inner_screen, outer_screen });
    }

    /// Draws a baked room in place of the procedural desk whenever a stage is on (None: back to the
    /// procedural one). The room has its lighting and the device's shadow in its atlases.
    pub fn set_baked_stage(&mut self, baked: Option<baked::BakedStage>) {
        match baked.as_ref().and_then(|b| b.env.clone()) {
            Some(env) => {
                self.bind_env(&env);
                self.baked_env = true;
            }
            None if self.baked_env => {
                self.baked_env = false;
                match self.env_custom.clone() {
                    Some(e) => self.bind_env(&e),
                    None => {
                        self.env_studio = self.cfg.style.studio;
                        self.bind_env(&envmap::studio(self.cfg.style.studio));
                    }
                }
            }
            None => {}
        }
        self.baked = baked.map(|b| {
            let chains: Vec<_> = b.layers.iter().map(|l| mip_chain(b.size, b.size, l, true)).collect();
            let levels = chains.first().map_or(1, |c| c.len());
            let texture = self.device.create_texture(&wgpu::TextureDescriptor {
                label: Some("baked stage"),
                size: wgpu::Extent3d { width: b.size, height: b.size, depth_or_array_layers: b.layers.len().max(1) as u32 },
                mip_level_count: levels as u32,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::Rgba8UnormSrgb,
                usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
                view_formats: &[],
            });
            for (layer, chain) in chains.iter().enumerate() {
                for (level, (w, h, data)) in chain.iter().enumerate() {
                    self.queue.write_texture(
                        wgpu::TexelCopyTextureInfo {
                            texture: &texture,
                            mip_level: level as u32,
                            origin: wgpu::Origin3d { x: 0, y: 0, z: layer as u32 },
                            aspect: wgpu::TextureAspect::All,
                        },
                        data,
                        wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(w * 4), rows_per_image: Some(*h) },
                        wgpu::Extent3d { width: *w, height: *h, depth_or_array_layers: 1 },
                    );
                }
            }
            let view = texture.create_view(&wgpu::TextureViewDescriptor { dimension: Some(wgpu::TextureViewDimension::D2Array), ..Default::default() });
            let group = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("baked stage"),
                layout: &self.baked_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&view) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.baked_sampler) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&self.shadow_map_view) },
                    wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::Sampler(&self.shadow_map_sampler) },
                ],
            });
            GpuBaked {
                mesh: upload_mesh(&self.device, &b.mesh, "baked stage"),
                group,
                desk: b.desk.map(|d| (b.mesh, d)),
                units: 0.0, // (not laid out yet)
                stands: Vec::new(),
                keys: None,
                stand_mesh: None,
            }
        });
        self.sync_stands();
    }

    /// Lights the scene with a loaded HDR environment instead of a studio (None: back to the
    /// style's studio).
    pub fn set_environment_hdr(&mut self, env: Option<std::sync::Arc<envmap::EnvMap>>) {
        if self.baked_env {
            // The room's own light stays bound; this one is used once the room goes.
            self.env_custom = env;
            return;
        }
        match &env {
            Some(e) => self.bind_env(e),
            None => {
                self.env_studio = self.cfg.style.studio;
                self.bind_env(&envmap::studio(self.cfg.style.studio));
            }
        }
        self.env_custom = env;
    }

    /// Sets a premultiplied sRGB RGBA8 screen-space chrome overlay (iOS status bar, macOS menu bar /
    /// dock / browser window) composited directly onto the primary screen inside `fs_screen`.
    /// `content_rect` (`[x, y, w, h]` in `0..1` screen space) frames where the recording sits.
    /// Passing empty `rgba` or zero dimensions clears the chrome overlay.
    pub fn set_screen_chrome(&mut self, width: u32, height: u32, rgba: &[u8], content_rect: [f32; 4]) {
        let valid = width > 0 && height > 0 && rgba.len() == (width as usize * height as usize * 4);
        if valid {
            self.chrome_view = unorm_rgba_texture(&self.device, &self.queue, width, height, rgba).create_view(&Default::default());
            self.chrome_active = true;
            self.chrome_rect = [
                content_rect[0].clamp(0.0, 0.99),
                content_rect[1].clamp(0.0, 0.99),
                content_rect[2].clamp(0.01, 1.0),
                content_rect[3].clamp(0.01, 1.0),
            ];
        } else {
            self.chrome_view = unorm_rgba_texture(&self.device, &self.queue, 1, 1, &[0, 0, 0, 0]).create_view(&Default::default());
            self.chrome_active = false;
            self.chrome_rect = [0.0, 0.0, 1.0, 1.0];
        }
        self.globals_bg = globals_group(&self.device, &self.globals_layout, &self.globals, &self.env_view, &self.env_sampler, &self.occlusion.light, &self.chrome_view);
    }

    fn bind_env(&mut self, env: &envmap::EnvMap) {
        let view = env_texture(&self.device, &self.queue, env);
        let light = &self.occlusion.light;
        self.globals_bg = globals_group(&self.device, &self.globals_layout, &self.globals, &view, &self.env_sampler, light, &self.chrome_view);
        self.outer_globals_bg = globals_group(&self.device, &self.globals_layout, &self.outer_globals, &view, &self.env_sampler, light, &self.chrome_placeholder);
        for dev in &mut self.extra_devices {
            dev.globals_bg = globals_group(&self.device, &self.globals_layout, &dev.globals, &view, &self.env_sampler, light, &self.chrome_placeholder);
        }
        self.env_view = view;
    }

    /// Swaps the device: a loaded model, or None for the procedural phone. The video is cropped
    /// to the model's screen shape (centred) so it isn't stretched.
    pub fn set_device_model(&mut self, model: Option<std::sync::Arc<model::DeviceModel>>) {
        let same = match (&model, &self.cfg.device_model) {
            (Some(a), Some(b)) => std::sync::Arc::ptr_eq(a, b),
            (None, None) => true,
            _ => false,
        };
        if same {
            return;
        }
        (self.cfg.crop, self.cfg.screen_aspect) = fit_crop(self.base_crop, self.base_aspect, model.as_deref());
        match &model {
            Some(m) => {
                self.dims = m.dims;
                self.body = upload_mesh(&self.device, &m.body, "body");
                self.screen = upload_mesh(&self.device, &m.screen, "screen");
            }
            None => {
                let style = self.cfg.style;
                self.dims = style.dims(self.cfg.screen_aspect);
                self.body = upload_mesh(&self.device, &mesh::phone_body_with(&self.dims, style.device_color, style.device_logo, style.body_options()), "body");
                self.screen = upload_mesh(&self.device, &mesh::phone_screen_with(&self.dims, style.hide_notch), "screen");
            }
        }
        self.picture = model.as_deref().and_then(|m| gpu_picture(&self.device, &self.queue, &self.overlay_layout, &self.picture_sampler, m));
        self.cfg.device_model = model;
        self.sync_stage_mesh();
    }

    /// Where the hands are at `t`: the holding hand and the pointing hand, each playing the
    /// touches that are its to make.
    fn hand_poses(&self, t: f64) -> (hand::Held, Option<hand::PointerPose>) {
        let Some(h) = &self.hand else { return (hand::Held::REST, None) };
        let (at, aspect) = (t + self.touch_offset, self.cfg.screen_aspect);
        if self.dims.base.is_some() {
            return (hand::Held { away: 1.0, ..hand::Held::REST }, None);        // (it opens the lid and works the trackpad: `laptop_hand`)
        }
        let hold = h.hold.as_ref();
        let spans = self.hand_times();
        if self.is_duo() {
            let st = &self.cfg.style;
            let shift = if duo::held_at(st.duo_pose, st.duo_fold_deg, &self.fold_markers, t) == duo::HeldBy::Half {
                duo::fingers_round(self.duo_screens(t).0.fold_deg)
            } else { 0.0 };
            let (_, mut points) = hand::dealt(&spans, &self.duo_touches(), None, false, aspect);
            if h.second.is_some() {
                // (no third hand presses what is in two)
                let two = self.second_times();
                points.retain(|tr| hand::clear_of(&two, tr));
            }
            let pointer = h.pointer.as_ref().and_then(|_| hand::pointer_playing(None, &points, at, aspect));
            let away = hand::away(&spans, at);
            return (hand::Held { shift, away, loose: hand::easing(&spans, &self.touches, at), ..hand::Held::REST }, pointer);
        }
        if spans.is_empty() && hold.is_none_or(|hold| hold.thumb) {
            let thumb = hold.map_or(hand::Held::REST, |hold| hold.grip.held(&h.model, &self.touches, at, self.touch_offset, aspect, hold.left));
            let pointer = h.pointer.as_ref().and_then(|_| hand::pointer_playing(hold.map(|hold| (&hold.grip, hold.left)), &self.touches, at, aspect));
            return (hand::Held { loose: hand::easing(&[], &self.touches, at), ..thumb }, pointer);
        }
        let (thumbs, points) = hand::dealt(&spans, &self.touches, hold.map(|hold| (&hold.grip, hold.left)), hold.is_some_and(|hold| hold.thumb), aspect);
        let thumb = hold.map_or(hand::Held::REST, |hold| hold.grip.held(&h.model, &thumbs, at, self.touch_offset, aspect, hold.left));
        let pointer = h.pointer.as_ref().and_then(|_| hand::pointer_playing(None, &points, at, aspect));
        (hand::Held { away: hand::away(&spans, at), loose: hand::easing(&spans, &self.touches, at), ..thumb }, pointer)
    }

    /// Where the left hand on an open Duo's left half is at `t`.
    fn second_pose(&self, t: f64) -> hand::Held {
        let (at, spans) = (t + self.touch_offset, self.second_times());
        hand::Held { shift: duo::fingers_round(self.duo_screens(t).0.fold_deg), away: hand::away(&spans, at), loose: hand::easing(&spans, &self.touches, at), ..hand::Held::REST }
    }

    /// The hands of a laptop at `t`, while they are in the picture: the one that opens the lid and
    /// works the trackpad, and the other, that only types with it.
    fn laptop_hands(&self, t: f64) -> [Option<pad_hand::LaptopHand>; 2] {
        let hand = |t: f64| self.laptop_hand(t);
        let Some((h, base)) = self.hand.as_ref().zip(self.dims.base) else { return [None; 2] };
        let Some(p) = h.pointer.as_ref().filter(|p| p.keys.is_some() && !self.typing.is_empty()) else { return [hand(t), None] };
        let from = self.cfg.style.motion_delay.max(0.0) as f64;
        let spans = type_hand::spans(&self.typing, self.touch_offset, from, |t| self.lid_open(&base, t) * base.rest_deg());
        let (touches, turns) = self.screen_turns(t);
        let there = |i: usize, c: &type_hand::Crossing| {
            let tr = &touches[i][c.touch];
            let at = tr.position(if c.to_keys { tr.end() } else { tr.begin() });
            self.at_screen(hand::PointerPose { at, lift: 1.0, away: 0.0, press: 0.0 }, p.left == (i == 0)).unwrap_or(Mat4::IDENTITY)
        };
        type_hand::Keyboard { dims: &self.dims, base: &base, unit: h.units[0] }.hands(&self.typing, &spans, self.touch_offset, t, p.left, hand, &turns, there)
    }

    /// A laptop's keys that its hands have down at `t` (`Globals::keys`).
    fn keys_down(&self, t: f64) -> ([[f32; 4]; 4], [f32; 4]) {
        let (mut keys, mut deep) = ([[0.0; 4]; 4], [0.0; 4]);
        if self.typing.is_empty() || !self.laptop_hands(t).iter().flatten().any(|h| h.typing > 0.0) { return (keys, deep) }
        let Some(h) = &self.hand else { return (keys, deep) };
        let down = self.typing.down(t + self.touch_offset).into_iter().filter_map(|(key, k)| Some((laptop::key_place(&self.dims, key)?, laptop::key_depth(&self.dims, key), k)));
        for (i, ((at, half), depth, k)) in down.take(4).enumerate() {
            keys[i] = [at.x, at.y, half, type_hand::TRAVEL * h.units[0] * k];
            deep[i] = depth;
        }
        (keys, deep)
    }

    /// The touches near `t` on a laptop's screen by the hand that plays them (the first and the
    /// other), and how each shares its time between those and the keys.
    fn screen_turns(&self, t: f64) -> ([Vec<TouchTrack>; 2], [type_hand::Turns; 2]) {
        let Some((h, base)) = self.hand.as_ref().zip(self.dims.base) else { return Default::default() };
        let Some(p) = h.pointer.as_ref().filter(|p| p.touch.is_some()) else { return Default::default() };
        let angle = |t: f64| self.lid_open(&base, t) * base.rest_deg();
        let enters = self.cfg.style.motion_delay.max(0.0) as f64;
        let typing = if p.keys.is_some() { type_hand::spans(&self.typing, self.touch_offset, enters, angle) } else { Vec::new() };
        // Not while one is on the lid, nor with the lid hardly open.
        let free = |from: f64, to: f64| (0..=8).map(|i| from + (to - from) * i as f64 / 8.0).all(|t| angle(t) >= pad_hand::CLEAR && self.laptop_hand(t).is_none());
        let mut touches = hand::by_side(&self.touches, p.left);
        let turns = std::array::from_fn(|i| {
            touches[i].retain(|tr| {
                let (from, to) = (tr.begin() - self.touch_offset, tr.end() - self.touch_offset);
                // (a look at those that could matter now is enough)
                let near = (from - t).abs().min((to - t).abs()) < 8.0 || (from < t && t < to)
                    // (a hand with no more keys in a span of typing stays at the screen for all of it)
                    || typing.iter().any(|s| {
                        let (a, b) = (s[0] - type_hand::COME, s[1] + type_hand::COME);
                        a <= t && t <= b && from - hand::POINT_IN < b && to + hand::POINT_OUT > a
                    });
                near && free(from - hand::POINT_IN, to + hand::POINT_OUT)
            });
            let times: Vec<[f64; 2]> = touches[i].iter().map(|tr| [tr.begin() - self.touch_offset, tr.end() - self.touch_offset]).collect();
            type_hand::Turns::new(&self.typing, p.left != (i == 0), &typing, self.touch_offset, &times)
        });
        (touches, turns)
    }

    /// A hand's own space to the device's, touching a laptop's screen.
    fn at_screen(&self, pose: hand::PointerPose, left: bool) -> Option<Mat4> {
        let (h, base) = self.hand.as_ref().zip(self.dims.base)?;
        let (own, _) = h.pointer.as_ref()?.touch.as_ref()?;
        Some(hand::laptop_placement(own, pose, self.dims.screen_half(), self.dims.screen_z, h.units[0], left, &base))
    }

    /// The hands that touch a laptop's screen at `t`, each from its own side: their pose, and
    /// their own space to the device's.
    fn screen_hands(&self, t: f64) -> [Option<(hand::PointerPose, Mat4)>; 2] {
        let Some(p) = self.hand.as_ref().and_then(|h| h.pointer.as_ref()).filter(|p| p.touch.is_some()) else { return [None; 2] };
        let (touches, turns) = self.screen_turns(t);
        let laptop = self.laptop_hands(t);
        std::array::from_fn(|i| {
            if laptop[i].is_some() { return None }
            let of = match turns[i].at(t) {
                type_hand::Turn::Screen(first, last) => first..last + 1,
                _ => 0..touches[i].len(),
            };
            let mine: Vec<TouchTrack> = of.filter(|n| turns[i].plays[*n]).map(|n| touches[i][n].clone()).collect();
            let pose = hand::pointer_playing(None, &mine, t + self.touch_offset, self.cfg.screen_aspect)?;
            Some((pose, self.at_screen(pose, p.left == (i == 0))?))
        })
    }

    /// What the first of them does when it isn't typing.
    fn laptop_hand(&self, t: f64) -> Option<pad_hand::LaptopHand> {
        let (h, base) = (self.hand.as_ref()?, self.dims.base?);
        let p = h.pointer.as_ref()?;
        let (st, unit) = (&self.cfg.style, h.units[0]);
        let angle = |t: f64| self.lid_open(&base, t) * base.rest_deg();
        let (enters, speed) = (st.motion_delay.max(0.0) as f64, st.motion_speed.clamp(0.25, 4.0) as f64);
        let mut starts: Vec<f64> = self.fold_markers.iter().map(|m| m.at).collect();
        let mut moves: Vec<[f64; 2]> = self.fold_markers.iter().map(|m| [m.at, m.at + m.duration.max(0.05)]).collect();
        if st.lid_intro {
            starts.push(enters + laptop::HAND_WAIT / speed);
            moves.push([enters, enters + 2.4 / speed]);
        }
        let opened = lid_hand::openings(&starts, angle);
        let spans = if p.pad.is_none() || self.pad_plan.is_empty() { Vec::new() } else {
            pad_hand::spans(&self.pad_plan, self.touch_offset, enters, &moves, angle, &opened)
        };
        let at_lid = |t: f64, stays: bool| lid_hand::placement(&self.dims, &base, unit, &opened, angle, t, stays);
        pad_hand::placement(&base, &laptop::trackpad(&self.dims), unit, &self.pad_plan, &spans, self.touch_offset, t, p.left, |t| at_lid(t, true)).or_else(|| {
            // (a hand that goes on to the pad doesn't start to leave)
            let stays = spans.iter().any(|s| s.lid.is_some_and(|l| t < l && l - t < 4.0));
            at_lid(t, stays).map(Into::into)
        })
    }

    /// Plans the hand's work on a laptop's trackpad, when what it follows has changed.
    fn plan_pad(&mut self) {
        self.pad_plan = pad_hand::Plan::new(self.pointer.as_ref(), self.scroll.as_ref(), &self.touches, self.cfg.screen_aspect);
    }

    /// The screen a pointing hand presses at `t`: half its width and height, and how far out it is.
    fn pointed_screen(&self, t: f64) -> (glam::Vec2, f32) {
        let st = &self.cfg.style;
        let still = |t: f64| duo::facing_screen(st.duo_pose, st.duo_fold_deg, &self.fold_markers, t).map(|s| (s.0, s.1));
        // (it comes in and leaves again around a touch, over a phone that may just have moved)
        let duo = self.is_duo().then(|| still(t).or_else(|| still(t + 0.7)).or_else(|| still(t - 0.6))).flatten();
        duo.unwrap_or((self.dims.screen_half(), self.dims.screen_z))
    }

    fn pointer_placement(&self, h: &GpuHand, p: &GpuPointer, pose: hand::PointerPose, t: f64) -> Mat4 {
        let (half, z) = self.pointed_screen(t);
        hand::pointer_placement(pose, half, z, h.units[0], p.left)
    }

    /// The fingers of both hands at `t` as limbs in the device's space, for the shadows they cast.
    fn hand_limbs(&self, t: f64) -> Vec<hand::Limb> {
        let Some(h) = &self.hand else { return Vec::new() };
        let (thumb, pointing) = self.hand_poses(t);
        let mut limbs = Vec::new();
        if let Some((p, base)) = h.pointer.as_ref().zip(self.dims.base) {
            for (o, (left, part)) in self.laptop_hands(t).into_iter().zip([(p.left, 0.0), (!p.left, 40.0)]) {
                let Some(o) = o else { continue };
                let place = o.place(&base, h.units[0], left);
                limbs.extend(h.model.pointing_limbs(&o.pose(p.first(&o), p.pad.as_ref(), p.keys.as_ref())).iter().map(|l| hand::Limb { part: l.part + part, ..l.transformed(&place, h.units[0]) }));
            }
            for (hand, part) in self.screen_hands(t).into_iter().zip([0.0, 40.0]) {
                let Some(((_, place), (_, own))) = hand.zip(p.touch.as_ref()) else { continue };
                limbs.extend(own.iter().map(|l| hand::Limb { part: l.part + part, ..l.transformed(&place, h.units[0]) }));
            }
        } else if let Some((p, m)) = h.pointer.as_ref().and_then(|p| Some((p, self.pointer_placement(h, p, pointing?, t)))) {
            // The pointing hand's fingers are not the holding hand's: their parts are numbered apart.
            limbs.extend(p.limbs.iter().map(|l| hand::Limb { part: l.part + 10.0, ..l.transformed(&m, h.units[0]) }));
        }
        if let Some(hold) = h.hold.as_ref().filter(|_| thumb.away < 1.0) {
            let on = self.holding(hold, t);
            limbs.extend(h.model.held_limbs(on.grip, thumb, on.half_h, on.left).iter().map(|l| l.transformed(&on.on, 1.0)));
        }
        if let Some((hold, held)) = h.second.as_ref().map(|hold| (hold, self.second_pose(t))).filter(|(_, held)| held.away < 1.0) {
            let on = self.holding(hold, t);
            limbs.extend(h.model.held_limbs(on.grip, held, on.half_h, on.left).iter().map(|l| hand::Limb { part: l.part + 10.0, ..l.transformed(&on.on, 1.0) }));
        }
        limbs.truncate(MAX_LIMBS);
        limbs
    }

    /// The device's body as the holding hand's skin meets it.
    fn hand_body(&self) -> hand::Body {
        let d = &self.dims;
        hand::Body { half: glam::Vec3::new(d.half_w, d.half_h, d.half_depth), corner: d.corner_r, centre_y: d.centre_y, centre_z: 0.0 }
    }

    /// Half the height of what the hands' grips are fitted to: the device, or a Duo's half.
    fn hand_half_h(&self) -> f32 {
        if self.is_duo() { duo::right_half_body(false).half.y } else { self.dims.half_h }
    }

    fn holding<'a>(&self, hold: &'a GpuHold, t: f64) -> HoldOn<'a> {
        if !self.is_duo() {
            return HoldOn { grip: &hold.grip, left: hold.left, on: Mat4::IDENTITY, half_h: self.dims.half_h, body: self.hand_body(), key: [0; 6] };
        }
        let st = &self.cfg.style;
        if let (duo::HeldBy::Tall, Some(tall)) = (duo::held_at(st.duo_pose, st.duo_fold_deg, &self.fold_markers, t), &hold.tall) {
            let body = duo::tall_body();
            return HoldOn { grip: tall, left: hold.left, on: Mat4::IDENTITY, half_h: body.half.y, body, key: [1; 6] };
        }
        let state = self.duo_screens(t).0;
        let body = duo::right_half_body(state.fold_deg < 1.0);
        let n = |v: f32| (v * 20000.0).round() as i32;
        let [x, y, z, w] = state.pose_rot.to_array().map(n);
        HoldOn { grip: &hold.grip, left: hold.left, on: duo::halves(&state)[hold.left as usize], half_h: body.half.y, body, key: [2, n(state.fold_deg * 0.05), x, y, z, w] }
    }

    /// The times the hands are in the picture for (see `set_hand_spans`), less those a Duo is
    /// not in a hand's hold. In the touches' seconds.
    fn hand_times(&self) -> std::borrow::Cow<'_, [[f64; 2]]> {
        if !self.is_duo() || self.hand.is_none() {
            return (&self.hand_spans[..]).into();
        }
        let st = &self.cfg.style;
        self.within_hand_spans(duo::held_spans(st.duo_pose, st.duo_fold_deg, &self.fold_markers))
    }

    /// The times the second hand is on an open Duo, as `hand_times`.
    fn second_times(&self) -> std::borrow::Cow<'_, [[f64; 2]]> {
        let st = &self.cfg.style;
        self.within_hand_spans(duo::held_open_spans(st.duo_pose, st.duo_fold_deg, &self.fold_markers))
    }

    /// The times the hands are in the picture for that a Duo can be `held` in (output seconds).
    fn within_hand_spans(&self, held: Vec<[f64; 2]>) -> std::borrow::Cow<'_, [[f64; 2]]> {
        let held: Vec<[f64; 2]> = held.iter().map(|s| s.map(|v| v + self.touch_offset)).collect();
        if held == [[f64::NEG_INFINITY, f64::INFINITY]] {
            return (&self.hand_spans[..]).into();
        }
        let mut out: Vec<[f64; 2]> = if self.hand_spans.is_empty() { held } else {
            self.hand_spans.iter().flat_map(|a| held.iter().map(|b| [a[0].max(b[0]), a[1].min(b[1])])).collect()
        };
        out.retain(|s| s[1] - s[0] > hand::REACH_IN + hand::REACH_OUT);
        if out.is_empty() {
            out.push([f64::NEG_INFINITY; 2]);        // never: none at all would be throughout
        }
        out.into()
    }

    /// The touches a hand can play on a Duo, where they are on the screen that faces the camera:
    /// those made while the phone lies still. Its screens show the middle of a recording of
    /// another shape than theirs.
    fn duo_touches(&self) -> Vec<touch::TouchTrack> {
        let (st, off) = (&self.cfg.style, self.touch_offset);
        let screen = |t: f64| duo::facing_screen(st.duo_pose, st.duo_fold_deg, &self.fold_markers, t - off);
        self.touches.iter().filter_map(|tr| {
            let (half, _, cover) = screen(tr.begin() - 0.7)?;
            if screen(tr.end() + 0.6).is_none_or(|s| s.0 != half) || (cover && self.outer_screen_set) {
                return None;
            }
            let uv = duo::cover_screen_uv(self.cfg.screen_aspect, half.x / half.y, self.cfg.crop, 0.0);
            let mut tr = tr.clone();
            for p in &mut tr.points {
                p.x = (p.x - 0.5 - uv[2]) / uv[0] + 0.5;
                p.y = (p.y - 0.5 - uv[3]) / uv[1] + 0.5;
            }
            let p = tr.position(tr.begin());
            p.iter().all(|v| (0.0..=1.0).contains(v)).then_some(tr)
        }).collect()
    }

    /// Poses the hands for `t` (see `hand_poses`).
    fn sync_hand(&self, t: f64) {
        let Some(h) = &self.hand else { return };
        let (thumb, pointing) = self.hand_poses(t);
        let second = h.second.as_ref().map(|hold| (hold, self.second_pose(t)));
        for (hold, thumb) in h.hold.as_ref().map(|hold| (hold, thumb)).into_iter().chain(second) {
            let on = self.holding(hold, t);
            let key = Some((thumb.key(), on.key));
            let mut guard = hold.mesh.lock().unwrap_or_else(|e| e.into_inner());
            if guard.0 != key {
                let mesh = (thumb.away < 1.0).then(|| {
                    let mut mesh = h.model.posed_vertices(on.grip, thumb, on.half_h, on.left, Some(on.body));
                    if on.on != Mat4::IDENTITY {
                        mesh = hand::moved_vertices(&mesh, &on.on, f32::NEG_INFINITY);
                    }
                    upload_vertices(&self.device, &mesh, &h.triangles[on.left as usize], "hand")
                });
                *guard = (key, mesh);
            }
        }
        if let Some(p) = &h.pointer {
            let (_, screen_z) = self.pointed_screen(t);
            let round = |v: f32| (v * 20000.0).round() as i32;
            let screens = self.screen_hands(t);
            let point = |pose: hand::PointerPose, screen: Option<(hand::PointerPose, Mat4)>| {
                let glass = screen_z + 0.0002 * h.units[0];
                let (own, place) = match (screen, &p.touch) {
                    (Some((_, place)), Some((own, _))) => (own, place),
                    _ => (&p.own, self.pointer_placement(h, p, pose, t)),
                };
                hand::pointing_vertices(own, h.model.tip(2), &place, glass, 0.001 * h.units[0])
            };
            let laptop = self.laptop_hands(t);
            for (mesh, o, screen, left) in [(&p.mesh, laptop[0], screens[0], p.left), (&p.other, laptop[1], screens[1], !p.left)] {
                let pointing = pointing.filter(|_| left == p.left).or(screen.map(|s| s.0));
                let key = o.map(|o| o.key()).or(pointing.map(|pose| [pose.at[0], pose.at[1], pose.lift, pose.away, pose.press].map(round).to_vec()).map(|mut key| { key.extend(screen.iter().flat_map(|s| s.1.to_cols_array()).map(round)); key }));
                let mut guard = mesh.lock().unwrap_or_else(|e| e.into_inner());
                if guard.0 != key || (key.is_some() && guard.1.is_none()) {
                    let mesh = o.zip(self.dims.base).map(|(o, base)| {
                        o.vertices(&h.model, &o.pose(p.first(&o), p.pad.as_ref(), p.keys.as_ref()), &base, h.units[0], left)
                    }).or_else(|| pointing.map(|pose| point(pose, screen)));
                    let mesh = mesh.map(|mesh| upload_vertices(&self.device, &mesh, &h.triangles[left as usize], "pointing hand"));
                    *guard = (key, mesh);
                }
            }
        }
    }

    /// Puts a hand round the main device, or takes it away. The hand is fitted to the device as
    /// it is now: set it again after changing the device.
    pub fn set_hand(&mut self, setup: Option<HandSetup>) {
        self.hand = setup.map(|s| {
            let colour = mip_texture(&self.device, &self.queue, s.skin_width, s.skin_height, s.skin_rgba, true).create_view(&Default::default());
            let detail = mip_texture(&self.device, &self.queue, s.skin_width, s.skin_height, s.detail_rgba, false).create_view(&Default::default());
            let skin = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("hand"),
                layout: &self.hand_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&colour) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.hand_sampler) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&detail) },
                    wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(&self.blur.0) },
                ],
            });
            let half_h = self.hand_half_h();
            let second = s.hold.as_ref().filter(|(_, left)| s.both && !left && self.is_duo()).map(|(grip, _)| {
                GpuHold { grip: grip.clone(), tall: None, left: true, thumb: false, mesh: std::sync::Mutex::new((None, None)) }
            });
            let hold = s.hold.map(|(grip, left)| {
                GpuHold { grip, tall: s.hold_tall, left, thumb: s.thumb, mesh: std::sync::Mutex::new((None, None)) }
            });
            let pointer = s.pointer.map(|(pointer, left)| {
                let (own, limbs) = s.model.pointing(&pointer);
                let touch = s.touch.as_ref().map(|touch| {
                    let (mut own, limbs) = s.model.pointing(touch);
                    lid_hand::lengthen(&mut own.vertices);
                    (own.vertices, limbs)
                });
                GpuPointer { left, own: own.vertices, limbs, pose: pointer, pad: s.trackpad.clone(), keys: s.keyboard.clone(), touch, touch_pose: s.touch.as_ref().map(|touch| s.model.with_wrist(touch)), mesh: Default::default(), other: Default::default() }
            });
            // (a laptop's lid is 212 mm tall, its size's own scale over that)
            let laptop = self.dims.base.map(|_| 0.212 / self.dims.hardware_scale);
            let height = laptop.unwrap_or_else(|| hold.as_ref().map_or(s.device_height, |h| h.grip.device_height)).max(1e-3);
            let triangles = [false, true].map(|left| {
                let indices = s.model.triangles(left);
                (self.device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
                    label: Some("hand triangles"),
                    contents: bytemuck::cast_slice(&indices),
                    usage: wgpu::BufferUsages::INDEX,
                }), indices.len() as u32)
            });
            GpuHand { triangles, units: [2.0 * half_h / height, s.model.uv_scale()], model: s.model, skin, hold, second, pointer }
        });
    }

    /// Sets the times the hands are in the picture for, each from, to in the touches' seconds: a
    /// hand reaches in at the start of one and leaves at its end. With none they are there
    /// throughout.
    pub fn set_hand_spans(&mut self, spans: Vec<[f64; 2]>) {
        self.hand_spans = spans;
    }

    /// Sets the touches to draw ripples for (and zoom towards). Track times are seconds of the
    /// input video; `offset` is the input time at output time 0 (the trim start).
    pub fn set_touches(&mut self, tracks: Vec<TouchTrack>, offset: f64, indicator_radius: f32) {
        self.touches = tracks.into_iter().filter(|t| !t.points.is_empty()).collect();
        self.touch_offset = offset;
        self.indicator_radius = indicator_radius;
        self.plan_pad();
    }

    /// Sets the pointer to draw along `path` (input-video seconds, normalized display coordinates
    /// of its tip), `height` screen heights tall; None or 0 draws none.
    pub fn set_pointer(&mut self, path: Option<TouchTrack>, height: f32) {
        self.pointer = path.filter(|p| !p.points.is_empty());
        self.pointer_height = height.max(0.0);
        self.plan_pad();
    }

    /// Sets what the hands type on a laptop (input-video seconds, with the touches' offset).
    pub fn set_typing(&mut self, keys: &[type_hand::TypedKey]) {
        self.typing = type_hand::Plan::new(keys);
    }

    /// Sets what a Mac recording scrolled, for a hand on a laptop's trackpad: at each time
    /// (input-video seconds) how far the fingers have gone so far, right and down, in the
    /// screen's widths and heights.
    pub fn set_scroll(&mut self, track: Option<TouchTrack>) {
        self.scroll = track;
        self.plan_pad();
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
        let z = self.dims.screen_z;
        if (b.z - a.z).abs() < 1e-6 {
            return None;
        }
        let s = (z - a.z) / (b.z - a.z);
        let p = a + (b - a) * s;
        let sh = self.dims.screen_half();
        let u = (p.x + sh.x) / (2.0 * sh.x);
        let v = 1.0 - (p.y + sh.y) / (2.0 * sh.y);
        let (cu, cv) = if self.chrome_active && !self.is_duo() {
            let [rx, ry, rw, rh] = self.chrome_rect;
            ((u - rx) / rw.max(1e-4), (v - ry) / rh.max(1e-4))
        } else {
            (u, v)
        };
        let [cx, cy, cw, ch] = self.cfg.crop;
        ((0.0..=1.0).contains(&cu) && (0.0..=1.0).contains(&cv)).then_some([cx + cu * cw, cy + cv * ch])
    }

    /// The inverse of `screen_point`: where a point of the device screen (normalized video
    /// coordinates, x right, y down) appears in the output at time `t`, as 0..1 of the output.
    /// None when the point is behind the camera.
    pub fn frame_point(&self, t: f64, x: f32, y: f32) -> Option<[f32; 2]> {
        self.project_screen_point(&self.globals_at(t), x, y)
    }

    /// `frame_point` with this frame's globals already worked out.
    fn project_screen_point(&self, g: &Globals, x: f32, y: f32) -> Option<[f32; 2]> {
        let [cx, cy, cw, ch] = self.cfg.crop;
        let (cu, cv) = ((x - cx) / cw.max(1e-3), (y - cy) / ch.max(1e-3));
        let (u, v) = if self.chrome_active && !self.is_duo() {
            let [rx, ry, rw, rh] = self.chrome_rect;
            (rx + cu * rw, ry + cv * rh)
        } else {
            (cu, cv)
        };
        let sh = self.dims.screen_half();
        let local = Vec3::new(u * 2.0 * sh.x - sh.x, (1.0 - v) * 2.0 * sh.y - sh.y, self.dims.screen_z);
        let world = Mat4::from_cols_array_2d(&g.model).transform_point3(local);
        let clip = Mat4::from_cols_array_2d(&g.view_proj) * world.extend(1.0);
        if clip.w <= 1e-6 {
            return None;
        }
        Some([(clip.x / clip.w + 1.0) / 2.0, (1.0 - clip.y / clip.w) / 2.0])
    }

    /// How much of the device's shadow shows, by where the camera is. On the wall behind it: all
    /// of it from the front, fading as the camera goes round (seen side on, the wall's shadow is a
    /// dark stripe across the background), none from the side or behind, nor with the studio as
    /// the background (there's no wall in it). On the floor (`floor_y`): from anywhere above it,
    /// none from underneath.
    fn shadow_seen(&self, cam: Vec3, target: Vec3, floor_y: f32) -> f32 {
        if self.cfg.style.shadow_below || self.dims.base.is_some() || self.stage_active() {
            return self.above_floor(cam.y, floor_y);
        }
        if self.cfg.style.env_background {
            return 0.0;
        }
        let c = (cam - target).normalize_or_zero().z;
        let k = ((c - 0.35) / (0.75 - 0.35)).clamp(0.0, 1.0);
        k * k * (3.0 - 2.0 * k)
    }

    /// 1 with the camera above the floor at `floor_y`, fading to 0 as it goes under it: what lies
    /// on the floor (a shadow, a reflection) can't be seen from below.
    fn above_floor(&self, cam_y: f32, floor_y: f32) -> f32 {
        let k = ((cam_y - floor_y) / (0.3 * self.dims.half_h)).clamp(0.0, 1.0);
        k * k * (3.0 - 2.0 * k)
    }

    /// How much of a callout pinned to the screen shows, by how squarely the screen faces the
    /// camera: all of it until the screen is turned about 70 degrees away, none once it's edge
    /// on or turned past (a label pinned to a control on a screen showing its back floated over
    /// the back of the phone).
    fn screen_facing(&self, g: &Globals) -> f32 {
        let model = Mat4::from_cols_array_2d(&g.model);
        let centre = model.transform_point3(Vec3::new(0.0, 0.0, self.dims.screen_z));
        let normal = model.transform_vector3(Vec3::Z).normalize_or_zero();
        let to_cam = (Vec3::new(g.cam_pos[0], g.cam_pos[1], g.cam_pos[2]) - centre).normalize_or_zero();
        let c = normal.dot(to_cam);
        ((c - 0.12) / (0.35 - 0.12)).clamp(0.0, 1.0)
    }

    /// The lens blur Focus (`Style::focus_offset`) that brings what is at output point `(x, y)`
    /// (0..1, x right, y down) at time `t` into focus: the nearest device there, front or back.
    /// None when no device is there.
    pub fn focus_at(&self, t: f64, x: f32, y: f32) -> Option<f32> {
        let (primary, group, view_proj, cam, target) = self.scene_state_at(t);
        let inv = Mat4::from_cols_array_2d(&primary.view_proj).inverse();
        let ndc = glam::Vec2::new(x * 2.0 - 1.0, 1.0 - y * 2.0);
        let near = inv.project_point3(Vec3::new(ndc.x, ndc.y, 0.0));
        let far = inv.project_point3(Vec3::new(ndc.x, ndc.y, 1.0));
        // The device's body as a box in its own space.
        let hit = |model: &[[f32; 4]; 4], dims: &mesh::PhoneDims| -> Option<f32> {
            let to_local = Mat4::from_cols_array_2d(model).inverse();
            let (a, b) = (to_local.transform_point3(near), to_local.transform_point3(far));
            let lo = Vec3::new(-dims.half_w, dims.centre_y - dims.half_h, -dims.half_depth);
            let hi = Vec3::new(dims.half_w, dims.centre_y + dims.half_h, dims.half_depth);
            let s = ray_box(a, b - a, lo, hi)?;
            let world = Mat4::from_cols_array_2d(model).transform_point3(a + (b - a) * s);
            Some(world.distance(cam))
        };
        let mut nearest = self.primary_visible(t).then(|| hit(&primary.model, &self.dims)).flatten();
        for dev in &self.extra_devices {
            if !dev.cfg.is_active(t) || dev.cfg.face_cam.is_some() {
                continue;
            }
            let g = self.extra_globals_at(dev, t, &primary, group, view_proj, cam, target);
            if let Some(d) = hit(&g.model, &dev.dims) {
                nearest = Some(nearest.map_or(d, |n: f32| n.min(d)));
            }
        }
        let d = nearest?;
        // As the lens blur's focus distance is worked out in `scene_state_for`.
        let cm = camera::offset_at(&self.camera_moves, t);
        Some((d - (cam - target).length()) / (2.0 * self.dims.half_h) - cm.focus)
    }

    /// Where the device sits in an output of `aspect` (width / height) at time `t`: its screen's
    /// four corners, then its body's (the outline around the screen), each going round from the
    /// top left, as 0..1 of the output (x right, y down). None while it isn't shown, or when a
    /// corner is behind the camera.
    pub fn device_outline(&self, t: f64, aspect: f32) -> Option<[[f32; 2]; 8]> {
        if !self.primary_visible(t) || aspect <= 0.0 {
            return None;
        }
        let g = self.scene_state_for(t, aspect).0;
        let (model, view_proj) = (Mat4::from_cols_array_2d(&g.model), Mat4::from_cols_array_2d(&g.view_proj));
        let sh = self.dims.screen_half();
        let (bw, bh) = (self.dims.half_w.max(sh.x), self.dims.half_h.max(sh.y));
        let z = self.dims.screen_z;
        let mut out = [[0.0f32; 2]; 8];
        let corners = [(-1.0, 1.0), (1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)];
        for (i, (hx, hy)) in [(sh.x, sh.y), (bw, bh)].into_iter().enumerate() {
            for (j, (sx, sy)) in corners.iter().enumerate() {
                // A laptop's body reaches down to its base's front edge.
                let p = match self.dims.base {
                    Some(b) if i == 1 && *sy < 0.0 => {
                        let f = b.front_bottom();
                        Vec3::new(sx * hx, f.x, f.y)
                    }
                    _ => Vec3::new(sx * hx, sy * hy + if i == 1 { self.dims.centre_y } else { 0.0 }, z),
                };
                let clip = view_proj * model.transform_point3(p).extend(1.0);
                if clip.w <= 1e-6 {
                    return None;
                }
                out[i * 4 + j] = [(clip.x / clip.w + 1.0) / 2.0, (1.0 - clip.y / clip.w) / 2.0];
            }
        }
        Some(out)
    }

    /// The device's half width and height as framed: swapped when the style turns it on its
    /// side (an orientation of 90 or 270 degrees), so a landscape phone fits the frame too.
    fn fit_halves(&self) -> (f32, f32) {
        let quarter = (self.cfg.style.device_roll_deg / 90.0).round() as i32;
        if quarter.rem_euclid(2) == 1 {
            (self.dims.half_h, self.dims.half_w)
        } else {
            (self.dims.half_w, self.dims.half_h)
        }
    }

    /// How far the middle of the device's outline sits above its screen's middle, as framed: 0
    /// when the style turns it on its side (the offset is then across, which framing ignores).
    fn fit_centre_y(&self) -> f32 {
        let quarter = (self.cfg.style.device_roll_deg / 90.0).round() as i32;
        if quarter.rem_euclid(2) == 1 { 0.0 } else { self.dims.centre_y }
    }

    /// Where the shadow falls: the wall's z behind the device, and the floor's y under it, both
    /// moved away by the style's shadow distance.
    /// Whether a 3D architectural desk stage is drawn (disabled on transparent exports).
    fn stage_active(&self) -> bool {
        self.cfg.style.stage.is_active() && self.cfg.background != Background::Transparent
    }

    /// A device at `offset` (a move and a size) in the group that `group` moves and turns. The
    /// group turns about its middle; on a desk each device turns about its own, so none of them
    /// swings off its stand.
    fn in_group(&self, group: Mat4, offset: Mat4) -> Mat4 {
        if !self.stage_active() {
            return group * offset;
        }
        let mut placed = group * offset;
        placed.w_axis = (group.w_axis.truncate() + offset.w_axis.truncate()).extend(1.0);
        placed
    }

    fn shadow_planes(&self) -> (f32, f32) {
        let k = self.cfg.style.shadow_distance.clamp(0.3, 3.0);
        // The floor goes under the device as it stands (on its side, its width is its height).
        let (_, fit_h) = self.fit_halves();
        if let Some(b) = self.dims.base {
            // A laptop stands on its base: the floor is at its lowest edge.
            return (SHADOW_PLANE_Z * k, self.group_floor().unwrap_or(b.front_bottom().x) - 0.002);
        }
        if self.stage_active() {
            // On a 3D desk stage the shadow lies directly on the tabletop (dropped by MAGSAFE_LIFT
            // when a portrait phone is cradled on the MagSafe desk stand).
            return (SHADOW_PLANE_Z * k, self.stage_floor_y());
        }
        // (A group's is under what it all stands on.)
        let foot = self.group_floor().unwrap_or(self.fit_centre_y() - fit_h);
        (SHADOW_PLANE_Z * k, foot - (FLOOR_GAP + 0.12) * k)
    }

    /// The lowest point of a group of devices (this one and those linked to it) as laid out: what
    /// they stand on. None with one device, or on a desk, which has its own top.
    fn group_floor(&self) -> Option<f32> {
        let pp = self.primary_placement;
        if self.stage_active() || pp.is_identity() {
            return None;
        }
        let dh = 2.0 * self.dims.half_h;
        let foot = |d: &mesh::PhoneDims| d.base.map_or(d.centre_y - d.half_h, |b| b.front_bottom().x);
        self.extra_devices
            .iter()
            .filter(|d| d.cfg.linked && d.cfg.face_cam.is_none())
            .map(|d| foot(&d.dims) * d.cfg.scale.clamp(0.2, 3.0) - d.cfg.pos_y * dh)
            .reduce(f32::min)
            .map(|lowest| lowest.min(foot(&self.dims) * pp.scale.clamp(0.2, 3.0) - pp.pos_y * dh))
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

    /// Replaces the controls picked out on the main device's screen (output seconds).
    pub fn set_highlights(&mut self, highlights: Vec<Highlight>) {
        self.highlights = highlights;
    }

    /// This frame's highlights for the shader: the first `MAX_HIGHLIGHTS` on screen at `t`.
    fn highlight_uniforms(&self, t: f64) -> ([[f32; 4]; MAX_HIGHLIGHTS], [[f32; 4]; MAX_HIGHLIGHTS], [[f32; 4]; MAX_HIGHLIGHTS]) {
        let mut rect = [[0.0f32; 4]; MAX_HIGHLIGHTS];
        let mut fx = [[0.0f32; 4]; MAX_HIGHLIGHTS];
        let mut color = [[0.0f32; 4]; MAX_HIGHLIGHTS];
        let on = self.highlights.iter().filter_map(|h| h.state_at(t).map(|s| (h, s)));
        for (i, (h, (opacity, settle))) in on.take(MAX_HIGHLIGHTS).enumerate() {
            rect[i] = h.rect;
            fx[i] = [opacity, h.dim.clamp(0.0, 0.95), h.pad.max(0.0) + settle, h.radius.max(0.0)];
            let c = lin4(h.color);
            color[i] = [c[0], c[1], c[2], h.width.clamp(0.0, 0.05)];
        }
        (rect, fx, color)
    }

    /// Replaces the device moves (output seconds): keyframed poses of the device itself, using
    /// the camera's keyframe type read as a device pose. yaw, pitch, roll: the device's turn
    /// (screen faces right), tilt (top tips back) and roll (clockwise); pan: moves the device in
    /// device heights (x right, y down); zoom: its scale; lens: depth, as 50 * e^z with z in
    /// device heights toward the camera. Only `MoveKind::Keyframes` moves are used.
    pub fn set_device_moves(&mut self, moves: Vec<CameraMove>) {
        self.device_moves = moves;
    }

    /// Replaces the transitions at cuts (output seconds).
    pub fn set_transitions(&mut self, transitions: Vec<DeviceTransition>) {
        self.transitions = transitions;
    }

    /// Replaces the camera moves on the timeline (output seconds).
    pub fn set_camera_moves(&mut self, moves: Vec<CameraMove>) {
        self.camera_moves = moves;
    }

    /// Replaces mid-clip rotation markers on the primary device.
    pub fn set_rotation_markers(&mut self, markers: Vec<RotationMarker>) {
        self.rotation_markers = markers;
    }

    /// Sets world-space offset and scale for the primary device in multi-device scenes.
    pub fn set_primary_placement(&mut self, placement: PrimaryPlacement) {
        self.primary_placement = placement;
        self.sync_stage_mesh();
    }

    /// Hides the primary device after `end` seconds (None: always visible).
    /// Keeps the main device (and its shadow and reflection) out of the frame until output time
    /// `start`; None shows it from the first frame.
    pub fn set_primary_visible_start(&mut self, start: Option<f64>) {
        self.primary_visible_start = start.filter(|s| s.is_finite());
    }

    pub fn set_primary_visible_end(&mut self, end: Option<f64>) {
        self.primary_visible_end = end;
    }

    /// Ranges of output time (`[start, end)`) where the main device is out of the frame.
    pub fn set_primary_hidden(&mut self, ranges: Vec<(f64, f64)>) {
        self.primary_hidden = ranges.into_iter().filter(|(a, b)| a.is_finite() && b.is_finite() && b > a).collect();
    }

    /// Replaces the additional 3D devices composited into the scene.
    pub fn set_extra_devices(&mut self, configs: Vec<ExtraDeviceConfig>) {
        self.extra_devices = configs
            .into_iter()
            .enumerate()
            .map(|(idx, cfg)| {
                let (crop, screen_aspect) = fit_crop(cfg.crop, cfg.screen_aspect.max(0.1), cfg.device_model.as_deref());
                let (dims, body, screen) = match &cfg.device_model {
                    Some(m) => (
                        m.dims,
                        upload_mesh(&self.device, &m.body, "extra body"),
                        upload_mesh(&self.device, &m.screen, "extra screen"),
                    ),
                    None => {
                        let d = cfg.dims(screen_aspect);
                        let b = upload_mesh(&self.device, &mesh::phone_body_with(&d, cfg.device_color, cfg.device_logo, cfg.body_options()), "extra body");
                        let s = upload_mesh(&self.device, &mesh::phone_screen_with(&d, cfg.hide_notch), "extra screen");
                        (d, b, s)
                    }
                };
                let globals = self.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some(&format!("extra globals {idx}")),
                    size: std::mem::size_of::<Globals>() as u64,
                    usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                });
                let globals_bg = globals_group(&self.device, &self.globals_layout, &globals, &self.env_view, &self.env_sampler, &self.occlusion.light, &self.chrome_placeholder);
                let picture = cfg.device_model.as_deref().and_then(|m| gpu_picture(&self.device, &self.queue, &self.overlay_layout, &self.picture_sampler, m));
                GpuExtraDevice { cfg, dims, crop, screen_aspect, body, screen, globals, globals_bg, picture }
            })
            .collect();
        self.sync_stage_mesh();
    }

    /// Hit-tests output point `(x, y)` (0..1) onto extra device `index`'s screen at time `t`.
    pub fn extra_screen_point(&self, index: usize, t: f64, x: f32, y: f32) -> Option<[f32; 2]> {
        let dev = self.extra_devices.get(index)?;
        // A face cam is flat over the frame, not a screen in the scene.
        if !dev.cfg.is_active(t) || dev.cfg.face_cam.is_some() {
            return None;
        }
        let (primary, group, view_proj, cam, target) = self.scene_state_at(t);
        let g = self.extra_globals_at(dev, t, &primary, group, view_proj, cam, target);
        let inv = Mat4::from_cols_array_2d(&g.view_proj).inverse();
        let ndc = glam::Vec2::new(x * 2.0 - 1.0, 1.0 - y * 2.0);
        let near = inv.project_point3(Vec3::new(ndc.x, ndc.y, 0.0));
        let far = inv.project_point3(Vec3::new(ndc.x, ndc.y, 1.0));
        let to_local = Mat4::from_cols_array_2d(&g.model).inverse();
        let (a, b) = (to_local.transform_point3(near), to_local.transform_point3(far));
        let z = dev.dims.screen_z;
        if (b.z - a.z).abs() < 1e-6 {
            return None;
        }
        let s = (z - a.z) / (b.z - a.z);
        let p = a + (b - a) * s;
        let sh = dev.dims.screen_half();
        let u = (p.x + sh.x) / (2.0 * sh.x);
        let v = 1.0 - (p.y + sh.y) / (2.0 * sh.y);
        let [cx, cy, cw, ch] = dev.crop;
        ((0.0..=1.0).contains(&u) && (0.0..=1.0).contains(&v)).then_some([cx + u * cw, cy + v * ch])
    }

    /// Projects a screen point `(x, y)` (0..1) on extra device `index` to output coords (0..1) at time `t`.
    pub fn extra_frame_point(&self, index: usize, t: f64, x: f32, y: f32) -> Option<[f32; 2]> {
        let dev = self.extra_devices.get(index)?;
        // A face cam is flat over the frame, not a screen in the scene.
        if !dev.cfg.is_active(t) || dev.cfg.face_cam.is_some() {
            return None;
        }
        let (primary, group, view_proj, cam, target) = self.scene_state_at(t);
        let g = self.extra_globals_at(dev, t, &primary, group, view_proj, cam, target);
        let [cx, cy, cw, ch] = dev.crop;
        let (u, v) = ((x - cx) / cw.max(1e-3), (y - cy) / ch.max(1e-3));
        let sh = dev.dims.screen_half();
        let local = Vec3::new(u * 2.0 * sh.x - sh.x, (1.0 - v) * 2.0 * sh.y - sh.y, dev.dims.screen_z);
        let world = Mat4::from_cols_array_2d(&g.model).transform_point3(local);
        let clip = Mat4::from_cols_array_2d(&g.view_proj) * world.extend(1.0);
        if clip.w <= 1e-6 {
            return None;
        }
        Some([(clip.x / clip.w + 1.0) / 2.0, (1.0 - clip.y / clip.w) / 2.0])
    }

    /// Replaces the overlay layers (titles, cards). Pictures are uploaded once here.
    pub fn set_overlays(&mut self, layers: Vec<OverlayLayer>) {
        self.overlays = layers
            .into_iter()
            .filter(|l| l.width > 0 && l.height > 0 && l.rgba.len() >= (l.width * l.height * 4) as usize)
            .map(|layer| {
                let view = rgba_texture(&self.device, &self.queue, layer.width, layer.height, &layer.rgba)
                    .create_view(&Default::default());
                let pieces = overlay::pieces_of(&layer)
                    .into_iter()
                    .map(|piece| {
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
                        GpuPiece { piece, params, group }
                    })
                    .collect();
                GpuOverlay { layer: OverlayLayer { rgba: Vec::new(), ..layer }, pieces }
            })
            .collect();
    }

    /// Resting camera distance and vertical lift (no zoom), shared by the scene and scene layers.
    fn rest_framing(&self) -> (f32, f32) {
        self.rest_framing_for(self.cfg.width as f32 / self.cfg.height as f32)
    }

    /// The same for an output of `aspect` (width / height). The resting phone fills
    /// `device_scale` of the height, or a bit less of the width on narrow outputs; a reflection
    /// needs room below the device, so it's a little smaller and the view looks lower. The camera
    /// then stands back as far as the motion's sway needs (`motion_headroom`).
    fn rest_framing_for(&self, aspect: f32) -> (f32, f32) {
        let (dist, lift) = self.size_framing_for(aspect);
        (dist * self.motion_headroom(dist, lift, (FOV_Y_DEG.to_radians() * 0.5).tan()), lift)
    }

    /// `rest_framing_for` from the device's size alone, before the motion's headroom.
    fn size_framing_for(&self, aspect: f32) -> (f32, f32) {
        let with_reflection = self.cfg.style.reflection.clamp(0.0, 1.0) > 0.0;
        let fill = self.cfg.style.device_scale.clamp(0.3, 2.2) * if with_reflection { 0.8 } else { 1.0 };
        let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
        let (fit_w, fit_h) = self.fit_halves();
        let lift = if with_reflection { 0.3 * self.dims.half_h } else { 0.0 };
        let dist_w = fit_w / (fill * 0.8) / (tan_half * aspect);
        if let Some(b) = self.dims.base {
            // A laptop: its lid's top and its base's front edge (nearer the camera, so lower in the
            // frame than its height says) as far from the frame's top and bottom, the camera
            // moved down (not tilted) to centre them.
            // (On its longer lens the camera stands further back, so the base's reach toward it
            // counts for less: its depth over the lens.)
            let (top, f) = (self.dims.half_h, b.front_bottom());
            let f = glam::Vec2::new(f.x, f.y / LAPTOP_LENS);
            // A little more room than a phone gets: the base's front swings with the motion's sway.
            let h = fill * 0.88 * tan_half;
            let dist = (((top - f.x) / h + f.y) / 2.0).max(dist_w);
            let down = -((dist - f.y) * top + f.x * dist) / (2.0 * dist - f.y);
            return (dist, lift + down);
        }
        let dist_h = fit_h / fill / tan_half;
        // A picture whose screen isn't in its middle: the camera centres the whole device.
        (dist_h.max(dist_w), lift - self.fit_centre_y())
    }

    /// How much further back the camera rests so the motion's steady sway (once it has come in)
    /// never takes the device's top or bottom closer than `EDGE_ROOM` of the frame to its edge:
    /// 1 when the sway stays clear, at most `MAX_HEADROOM`. A side the device already rests at or
    /// past the edge of (sized or placed to bleed off the frame) is left as it is, as is a motion
    /// that brings the device close on purpose (a push), and the moves added on the timeline
    /// (camera, device, transitions): they're the user's own.
    fn motion_headroom(&self, dist: f32, lift: f32, tan_half: f32) -> f32 {
        let st = &self.cfg.style;
        let style_rot = Mat4::from_rotation_y(st.device_yaw_deg.to_radians())
            * Mat4::from_rotation_x(-st.device_pitch_deg.to_radians())
            * Mat4::from_rotation_z(-st.device_roll_deg.to_radians());
        let (hw, hh, hd) = (self.dims.half_w, self.dims.half_h, self.dims.half_depth);
        // The device's top and bottom in the frame (1: the frame's top edge, -1 its bottom).
        // The lid's corners (a laptop's base, reaching out toward the camera, swings well past the
        // frame's bottom with the least sway: it's cropped there, as a close shot of a laptop is).
        let cy = self.dims.centre_y;
        let mut points = vec![(hw, cy + hh, hd), (-hw, cy + hh, hd), (hw, cy - hh, hd), (-hw, cy - hh, hd), (hw, cy + hh, -hd), (-hw, cy + hh, -hd), (hw, cy - hh, -hd), (-hw, cy - hh, -hd)];
        // A watch's band loops far behind its case: tipped, the back of the loop swings down or
        // up past where the case's own depth would reach.
        if self.dims.model.watch() {
            points.extend(watch::loop_reach(&self.dims).into_iter().map(|p| (p.x, p.y, p.z)));
        }
        // (A laptop is shot on a longer lens, from further back: what comes toward the camera
        // counts for that much less, as in `size_framing_for`.)
        let near_k = if self.dims.base.is_some() { 1.0 / LAPTOP_LENS } else { 1.0 };
        let reach = |model: Mat4| {
            let (mut top, mut bottom) = (f32::MIN, f32::MAX);
            for &(x, y, z) in points.iter() {
                let p = model.transform_point3(Vec3::new(x, y, z));
                let v = (p.y + lift) / ((dist - p.z * near_k).max(1e-3) * tan_half);
                top = top.max(v);
                bottom = bottom.min(v);
            }
            (top, bottom)
        };
        let (rest_top, rest_bottom) = reach(style_rot);
        let ref_dist = hh / 0.78 / tan_half;
        let (mut top, mut bottom) = (rest_top, rest_bottom);
        // The motion after its entrance, over a few of its slowest sways (its own seconds: a
        // slower motion takes longer to come in).
        let speed = (st.motion_speed as f64).clamp(0.25, 4.0);
        let poses: Vec<_> = (0..=120)
            .map(|i| self.cfg.preset.pose_on(st.device_size.laptop(), (3.0 + i as f64 * 0.1) / speed, st.motion_speed as f64, st.motion_bounce as f64))
            .collect();
        // A motion that brings the device toward the camera frames it close on purpose.
        if poses.iter().map(|p| p.z as f64).sum::<f64>() / poses.len() as f64 > 0.05 {
            return 1.0;
        }
        for pose in poses {
            let pose_z = if pose.z > 0.0 { pose.z * (dist / ref_dist).min(1.0) } else { pose.z };
            let model = Mat4::from_translation(Vec3::new(pose.x, pose.y, pose_z))
                * style_rot
                * Mat4::from_rotation_y(pose.yaw)
                * Mat4::from_rotation_x(pose.pitch)
                * Mat4::from_rotation_z(pose.roll);
            let (a, b) = reach(model);
            top = top.max(a);
            bottom = bottom.min(b);
        }
        let room = 1.0 - 2.0 * EDGE_ROOM;
        let need_top = if rest_top >= room { 1.0 } else { top / room };
        let need_bottom = if -rest_bottom >= room { 1.0 } else { -bottom / room };
        need_top.max(need_bottom).clamp(1.0, MAX_HEADROOM)
    }

    /// Writes this frame's placement for each visible overlay piece; returns which layers are
    /// visible. A piece is placed by the layer's whole-text animation (offset, scale and turn
    /// about the layer's centre) and then its own staggered one (about its own centre).
    fn update_overlays(&self, t: f64) -> Vec<bool> {
        let aspect = self.cfg.width as f32 / self.cfg.height as f32;
        let (dist, lift) = self.rest_framing();
        let half_h_world = dist * (FOV_Y_DEG.to_radians() * 0.5).tan();
        // Layers pinned to the screen follow where the device puts their point this frame.
        let scene = self.overlays.iter().any(|o| o.layer.anchor.is_some()).then(|| self.scene_state_at(t).0);
        let face = scene.as_ref().map_or(1.0, |g| self.screen_facing(g));
        let visible = self.primary_visible(t) && face > 0.0;
        // Where each layer is this frame: its state, its centre (fractions of the frame) and half
        // its size (fractions of the frame's width and height), lines left for the next pass.
        let mut placed: Vec<Option<(overlay::LayerState, [f32; 2], [f32; 2])>> = Vec::with_capacity(self.overlays.len());
        for o in &self.overlays {
            let l = &o.layer;
            let spot = match l.state_at(t) {
                Some(mut st) if l.line_to.is_none() => {
                    if l.anchor.is_some() {
                        st.opacity *= face;
                    }
                    let origin = match (l.anchor, &scene) {
                        (Some([x, y]), Some(g)) => self.project_screen_point(g, x, y).filter(|_| visible),
                        _ => Some([0.0, 0.0]),
                    };
                    origin.map(|origin| {
                        let half = [l.width as f32 / l.height as f32 * l.size * 0.5 / aspect, l.size * 0.5];
                        let mut c = [origin[0] + l.x + st.dx, origin[1] + l.y + st.dy];
                        if l.keep_in_frame {
                            let m = 0.03;
                            for k in 0..2 {
                                let (lo, hi) = (m * if k == 0 { 1.0 / aspect } else { 1.0 } + half[k], 1.0 - m * if k == 0 { 1.0 / aspect } else { 1.0 } - half[k]);
                                c[k] = if lo <= hi { c[k].clamp(lo, hi) } else { 0.5 };
                            }
                        }
                        (st, c, half)
                    })
                }
                _ => None,
            };
            placed.push(spot);
        }
        self.overlays
            .iter()
            .enumerate()
            .map(|(index, o)| {
                let l = &o.layer;
                let (mut st, (cx, cy), line) = if let Some(to) = l.line_to {
                    // A line from its point to the edge of the layer it leads to.
                    let Some(mut st) = l.state_at(t) else { return false };
                    if l.anchor.is_some() {
                        st.opacity *= face;
                    }
                    let Some(Some((_, target, half))) = placed.get(to).filter(|_| to < index) else { return false };
                    let from = match (l.anchor, &scene) {
                        (Some([x, y]), Some(g)) => match self.project_screen_point(g, x, y).filter(|_| visible) {
                            Some(p) => [p[0] + l.x, p[1] + l.y],
                            None => return false,
                        },
                        _ => [l.x, l.y],
                    };
                    // In frame heights, x right, y down.
                    let (fx, fy) = (from[0] * aspect, from[1]);
                    let (tx, ty) = (target[0] * aspect, target[1]);
                    let (hx, hy) = (half[0] * aspect, half[1]);
                    let (dx, dy) = (fx - tx, fy - ty);
                    // Leave the target where the line meets its edge, a hair outside it.
                    let k = 1.0 / (dx.abs() / hx.max(1e-5)).max(dy.abs() / hy.max(1e-5)).max(1e-5);
                    let gap = 0.006;
                    let len_d = dx.hypot(dy).max(1e-5);
                    let (ex, ey) = (tx + dx * k.min(1.0) + dx / len_d * gap, ty + dy * k.min(1.0) + dy / len_d * gap);
                    let (vx, vy) = (ex - fx, ey - fy);
                    let len = vx.hypot(vy);
                    if k >= 1.0 || len < 1e-4 {
                        return false;
                    }
                    st.rot = vy.atan2(vx);
                    st.dx = 0.0;
                    st.dy = 0.0;
                    st.scale = 1.0;
                    (st, ((fx + vx * 0.5) / aspect, fy + vy * 0.5), Some(len))
                } else {
                    let Some(Some((st, c, _))) = placed.get(index) else { return false };
                    (*st, (c[0], c[1]), None)
                };
                // The layer's own turn; its letters turn about its centre with it.
                st.rot += l.rotation_deg.to_radians();
                // A line's picture stretches along it: as wide (in frame heights) as it is long.
                let pic_aspect = line.map_or(l.width as f32 / l.height as f32, |len| len / l.size.max(1e-5));
                for gp in &o.pieces {
                    let ps = l.piece_state(t, &gp.piece);
                    let [px, py, pw, ph] = gp.piece.rect;
                    // The piece's centre relative to the layer's, in frame heights (x right, y down),
                    // scaled, stretched and turned with the layer.
                    let (mut ox, mut oy) = ((px + pw * 0.5 - 0.5) * pic_aspect * l.size, (py + ph * 0.5 - 0.5) * l.size);
                    ox *= st.scale * st.stretch;
                    oy *= st.scale;
                    let (sr, cr) = st.rot.sin_cos();
                    (ox, oy) = (ox * cr - oy * sr, ox * sr + oy * cr);
                    // Back to frame fractions, plus the piece's own offset.
                    let (pcx, pcy) = (cx + ox / aspect + ps.dx, cy + oy + ps.dy);
                    let scale = st.scale * ps.scale;
                    let (hw, hh) = (pw * pic_aspect * l.size * 0.5 * scale * st.stretch * ps.stretch, ph * l.size * 0.5 * scale * st.squash * ps.squash);
                    let rot = st.rot + ps.rot;
                    let fx = [st.opacity * ps.opacity, st.blur + ps.blur, st.reveal.min(ps.reveal), 0.0];
                    let texel = [1.0 / l.width as f32, 1.0 / l.height as f32, rot.cos(), rot.sin()];
                    let p = if l.depth == Depth::Scene {
                        OverlayParams {
                            center: [(pcx - 0.5) * 2.0 * half_h_world * aspect, (0.5 - pcy) * 2.0 * half_h_world - lift, 0.0, 1.0],
                            half: [hw * 2.0 * half_h_world, hh * 2.0 * half_h_world, 0.0, 0.0],
                            fx,
                            texel,
                            uv: gp.piece.rect,
                        }
                    } else {
                        OverlayParams {
                            center: [pcx * 2.0 - 1.0, 1.0 - pcy * 2.0, 0.0, 0.0],
                            // Half sizes in frame heights; the shader turns them into NDC.
                            half: [hw * 2.0, hh * 2.0, 0.0, 0.0],
                            fx,
                            texel,
                            uv: gp.piece.rect,
                        }
                    };
                    self.queue.write_buffer(&gp.params, 0, bytemuck::bytes_of(&p));
                }
                true
            })
            .collect()
    }

    /// How far a long screenshot has scrolled at `t` (share of the picture's height), easing in
    /// and out so it reads like a finger scroll.
    fn scroll_offset(&self, t: f64) -> f32 {
        let st = &self.cfg.style;
        if !st.scroll_screen || st.scroll_travel <= 0.0 || st.scroll_duration <= 0.0 {
            return 0.0;
        }
        let p = ((t as f32 - st.scroll_start) / st.scroll_duration).clamp(0.0, 1.0);
        let e = p * p * (3.0 - 2.0 * p);
        st.scroll_travel.clamp(0.0, 1.0) * e
    }

    /// Changes the motion preset (cheap: it only affects the per-frame uniforms).
    pub fn set_preset(&mut self, preset: Preset) {
        self.cfg.preset = preset;
    }

    /// The motion preset (with the style's delay, speed and bounce) as a device move of as few
    /// keyframes as look the same (Smooth, or eased by a fitted curve): it starts at output time 0 and lasts until the preset
    /// settles, or `length` seconds if it never does. With Static set in its place the device
    /// moves as before, and the keyframes can be edited.
    pub fn bake_motion(&self, length: f64) -> camera::CameraMove {
        if !self.on_stand() {
            return bake_preset(self.cfg.preset, &self.cfg.style, self.dims.half_h, length);
        }
        let rest_dist = self.rest_framing_for(self.cfg.width as f32 / self.cfg.height as f32).0;
        // Static, set in its place, keeps a turned phone in front of its stand itself.
        let still = self.stand_pose(Preset::Static, 0.0, rest_dist).z;
        let pose_at = |t: f64| {
            let mut pose = self.stand_pose(self.cfg.preset, t, rest_dist);
            pose.z -= still;
            pose
        };
        bake_poses(pose_at, &self.cfg.style, self.dims.half_h, length)
    }

    /// How much of a motion's way toward the camera there's room for, with the camera resting
    /// `rest_dist` away: at large device sizes it's near, and the device would clip into it.
    fn forward_room(&self, rest_dist: f32) -> f32 {
        let ref_dist = self.dims.half_h / 0.78 / (FOV_Y_DEG.to_radians() * 0.5).tan();
        (rest_dist / ref_dist).min(1.0)
    }

    /// Where `preset` has the first device, a phone on a stand, at output time `t`.
    fn stand_pose(&self, preset: Preset, t: f64, rest_dist: f32) -> motion::Pose {
        let st = &self.cfg.style;
        let t = (t - st.motion_delay.max(0.0) as f64).max(0.0);
        preset.pose_on_stand(t, st.motion_speed as f64, st.motion_bounce as f64, self.forward_room(rest_dist), rest_dist * STAND_NEAREST, &self.docks())
    }

    fn globals_at(&self, t: f64) -> Globals {
        self.scene_state_at(t).0
    }

    fn primary_visible(&self, t: f64) -> bool {
        self.primary_visible_start.map_or(true, |start| t >= start - 1e-4)
            && self.primary_visible_end.map_or(true, |end| t <= end + 1e-4)
            && !self.primary_hidden.iter().any(|&(a, b)| t >= a - 1e-4 && t < b - 1e-4)
    }

    /// Computes primary device globals, the shared group transform (for linked secondary devices),
    /// and the shared camera `(view_proj, cam_pos, target)` at output time `t`.
    fn scene_state_at(&self, t: f64) -> (Globals, Mat4, Mat4, Vec3, Vec3) {
        self.scene_state_for(t, self.cfg.width as f32 / self.cfg.height as f32)
    }

    /// As `scene_state_at`, framed for an output of `aspect` (width / height) in place of this
    /// renderer's own: where things land in another shape the video is exported in.
    fn scene_state_for(&self, t: f64, aspect: f32) -> (Globals, Mat4, Mat4, Vec3, Vec3) {
        // Where the camera rests, and how far a reflection lifts the view (see `rest_framing_for`).
        let reflection = self.cfg.style.reflection.clamp(0.0, 1.0);
        let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
        let (rest_dist, lift) = self.rest_framing_for(aspect);
        let st = &self.cfg.style;
        let pose = if self.on_stand() {
            self.stand_pose(self.cfg.preset, t, rest_dist)
        } else {
            let motion_t = (t - st.motion_delay.max(0.0) as f64).max(0.0);
            let mut pose = self.cfg.preset.pose_on(st.device_size.laptop(), motion_t, st.motion_speed as f64, st.motion_bounce as f64);
            if pose.z > 0.0 {
                pose.z *= self.forward_room(rest_dist);
            }
            pose
        };
        // Transitions at cuts move the device by frame sizes at the resting distance.
        let tp = transition::pose_at(&self.transitions, t);
        let (frame_h, frame_w) = (2.0 * rest_dist * tan_half, 2.0 * rest_dist * tan_half * aspect);
        // Device moves: the camera's keyframe maths, read as the device's own pose.
        let dm = camera::offset_at(&self.device_moves, t);
        let dh = 2.0 * self.dims.half_h;
        let (dm_x, dm_y, dm_z) = (dm.pan[0] * dh, -dm.pan[1] * dh, dm.lens.max(1e-3).ln() * dh);
        let dm_scale = (1.0 / dm.dist_scale.max(0.05)).clamp(0.05, 20.0);
        let (rot_z, rot_turns) = rotation_at(&self.rotation_markers, t);
        let style_rot = Mat4::from_rotation_y(st.device_yaw_deg.to_radians())
            * Mat4::from_rotation_x(-st.device_pitch_deg.to_radians())
            * Mat4::from_rotation_z(-st.device_roll_deg.to_radians());
        let pose_rot = Mat4::from_rotation_y(pose.yaw)
            * Mat4::from_rotation_x(pose.pitch)
            * Mat4::from_rotation_z(pose.roll);
        let group_outer = Mat4::from_translation(Vec3::new(
            pose.x + tp.x * frame_w + dm_x,
            pose.y + tp.y * frame_h + dm_y,
            pose.z + tp.z * rest_dist + dm_z,
        ))
            * Mat4::from_rotation_y(tp.yaw)
            * Mat4::from_rotation_x(-tp.pitch)
            * Mat4::from_rotation_y(dm.yaw)
            * Mat4::from_rotation_x(-dm.pitch)
            * Mat4::from_rotation_z(-dm.roll)
            * Mat4::from_scale(Vec3::splat(dm_scale));
        let group_mat = group_outer * pose_rot;
        let pp = self.primary_placement;
        let model = if pp.is_identity() {
            // Single-device path: exact original transform order + optional mid-clip rotation.
            group_outer * style_rot * pose_rot * Mat4::from_rotation_z(-rot_z)
        } else {
            // Multi-device path: primary sits at its world offset inside the shared group transform.
            let local_offset = Mat4::from_translation(Vec3::new(pp.pos_x * dh, -pp.pos_y * dh, pp.pos_z * dh))
                * Mat4::from_scale(Vec3::splat(pp.scale.clamp(0.2, 3.0)));
            self.in_group(group_mat, local_offset) * style_rot * Mat4::from_rotation_z(-rot_z)
        };
        let video_t = t + self.touch_offset;
        // Held in a hand, the device drifts with it, and gives a little under each touch.
        let spans = self.hand_times();
        let model = if self.hand.as_ref().is_some_and(|h| h.hold.is_some()) && hand::away(&spans, video_t) <= 0.0 {
            let half = self.dims.screen_half();
            model * hand::sway(&spans, video_t, half) * hand::nudge(&self.touches, video_t, half)
        } else {
            model
        };
        // Auto-zoom: glide the camera towards the tapped point and closer, then back.
        let mut target = Vec3::new(0.0, -lift, 0.0);
        let mut dist = rest_dist;
        // How far a zoom has taken over; the off-centre placement fades out so zooms stay centred.
        let mut focus_k = 0.0f32;
        let zoom = self.cfg.style.auto_zoom.clamp(0.0, 1.0);
        if zoom > 0.0 && !self.touches.is_empty() {
            let (k, [du, dv]) = touch::zoom_at(&self.touches, video_t, self.cfg.style.zoom_hold.max(0.0) as f64);
            let [u, v] = self.display_to_screen([du, dv]);
            if k > 0.0 {
                let sh = self.dims.screen_half();
                let focus = model.transform_point3(Vec3::new((u * 2.0 - 1.0) * sh.x, (1.0 - v * 2.0) * sh.y, self.dims.screen_z));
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
            let focus = model.transform_point3(Vec3::new((u * 2.0 - 1.0) * sh.x, (1.0 - v * 2.0) * sh.y, self.dims.screen_z));
            // Distance at which the rectangle fills 85% of the frame (whichever side is tighter).
            let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
            let need_h = rh.max(0.02) * sh.y / 0.85 / tan_half;
            let need_w = rw.max(0.02) * sh.x / 0.85 / (tan_half * aspect);
            let fit = need_h.max(need_w).clamp(dist * 0.15, dist);
            target = target.lerp(focus, k);
            dist = dist * (1.0 - k) + fit * k;
            focus_k = focus_k.max(k);
        }
        dist *= cm.dist_scale * st.camera_distance.clamp(0.2, 5.0);
        // Keyframed camera, and the scene camera: look at another part of the device.
        target += Vec3::new(cm.pan[0] + st.camera_pan_x, -(cm.pan[1] + st.camera_pan_y), 0.0) * (2.0 * self.dims.half_h);
        // Lens: a narrower view from further away keeps the framing and flattens perspective.
        // A laptop is shot on a longer lens: its base, reaching toward the camera, isn't
        // stretched wider than its lid.
        let lens = (cm.lens * st.camera_lens.clamp(0.3, 5.0) * if self.dims.base.is_some() { LAPTOP_LENS } else { 1.0 }).clamp(0.3, 6.0);
        let fov_y = 2.0 * ((FOV_Y_DEG.to_radians() * 0.5).tan() / lens).atan();
        dist *= lens;
        let far = (dist * 4.0).max(50.0);
        let orbit = Mat4::from_rotation_y(cm.yaw + st.camera_yaw_deg.to_radians())
            // Short of straight up or down, where the camera's up would be lost.
            * Mat4::from_rotation_x(-(cm.pitch + st.camera_pitch_deg.to_radians()).clamp(-1.55, 1.55));
        let cam = target + orbit.transform_vector3(Vec3::new(0.0, 0.0, dist));
        // Lens shift: moves the whole rendered scene in the frame without changing its perspective.
        let shift = 1.0 - focus_k;
        let (sx, sy) = (st.device_x.clamp(-1.0, 1.0) * 2.0 * shift, -st.device_y.clamp(-1.0, 1.0) * 2.0 * shift);
        let proj = Mat4::from_translation(Vec3::new(sx, sy, 0.0)) * Mat4::perspective_rh(fov_y, aspect, 0.1, far);
        let up = if cm.roll.abs() > 1e-6 { Mat4::from_axis_angle((target - cam).normalize(), -cm.roll).transform_vector3(Vec3::Y) } else { Vec3::Y };
        let view = Mat4::look_at_rh(cam, target, up);
        let view_proj = proj * view;
        let r0 = if self.cfg.style.ripple_size > 0.0 { 0.012 + 0.045 * self.cfg.style.ripple_size.min(1.0) } else { 0.0 };
        let mut touches = [[0.0f32; 4]; 2 * touch::MAX_VISIBLE];
        let visible = touch::ripple_uniforms(&self.touches, video_t, r0, self.cfg.style.hide_indicators, self.cfg.style.ripple_shape, self.cfg.style.ripple_opacity);
        for (i, pair) in visible.iter().enumerate() {
            touches[2 * i] = pair[0];
            touches[2 * i + 1] = pair[1];
        }
        let mut censor = [[0.0f32; 4]; MAX_CENSORS];
        let mut censor_count = 0;
        for c in self.censors.iter().filter(|c| video_t >= c.start && video_t < c.end) {
            if censor_count < MAX_CENSORS {
                censor[censor_count] = c.rect;
                censor_count += 1;
            } else {
                // More than there are slots: the last one grows to cover the rest, so too much
                // is blurred rather than something left readable.
                let [x, y, w, h] = censor[MAX_CENSORS - 1];
                let [cx, cy, cw, ch] = c.rect;
                let (x0, y0) = (x.min(cx), y.min(cy));
                censor[MAX_CENSORS - 1] = [x0, y0, (x + w).max(cx + cw) - x0, (y + h).max(cy + ch) - y0];
            }
        }
        let ripple_rgb = if self.cfg.style.ripple_auto_color {
            // The palette's accent as is: saturated enough to read on white and on dark screens.
            self.cfg.bg_top
        } else {
            self.cfg.style.ripple_color
        };
        // Fade the shadow out before the device passes behind the shadow plane so it never
        // projects forward toward the light.
        let device_z = model.w_axis.z;
        let (shadow_z, shadow_floor_y) = self.shadow_planes();
        // On the floor (and a laptop always is): fainter the further the device is lifted off it,
        // or sunk under it as it arrives from below the frame.
        let stage_on = self.stage_active();
        let floor_gap = if stage_on { 0.002 } else { FLOOR_GAP };
        let depth_shadow = if self.cfg.style.shadow_below || self.dims.base.is_some() || stage_on {
            // (In a group, from where it stands in it, and from the ground they all share.)
            let lifted = self.group_floor().map_or(model.w_axis.y, |floor| {
                let foot = self.dims.base.map_or(self.dims.centre_y - self.dims.half_h, |b| b.front_bottom().x);
                model.w_axis.y + foot * self.primary_placement.scale.clamp(0.2, 3.0) - floor
            });
            (1.0 - lifted.abs() / (0.6 * self.dims.half_h)).clamp(0.0, 1.0)
        } else {
            ((device_z - shadow_z) / 0.65).clamp(0.0, 1.0)
        };
        let duo_sample = self.is_duo().then(|| self.duo_screens(t));
        let floor_y = if let Some((pose, ..)) = duo_sample {
            pose.min_y - floor_gap
        } else if stage_on {
            self.stage_floor_y()
        } else {
            match (self.group_floor(), self.dims.base) {
                (Some(floor), base) => floor - if base.is_some() { 0.002 } else { floor_gap },
                (None, Some(b)) => b.front_bottom().x - 0.002,
                (None, None) => self.dims.centre_y - (self.dims.half_h + floor_gap),
            }
        };
        let stage_model = self.stage_transform(floor_y);
        let mut stage_lighting = self.stage_lighting;
        if stage_on && self.primary_visible(t) && !st.flat && !st.screen_only {
            stage_lighting.contacts[7] = stage::device_contact(&self.dims, stage_model.inverse() * model, tp.opacity);
        }
        let a = self.cfg.style.light_angle_deg.to_radians();
        let light = Vec3::new(a.sin() * 0.79, a.cos() * 0.79, 1.0).normalize();
        // Orthographic light-space view-projection for the 2048x2048 3D shadow map: aligns with
        // the active mood or raking architectural window sunbeam on Concrete/Oak/Loft.
        let shadow_light = match st.stage_mood {
            stage::StageMood::Daylight => Vec3::new(-0.55, 0.62, 0.56).normalize(),
            stage::StageMood::GoldenHour => Vec3::new(-0.66, 0.48, 0.58).normalize(),
            stage::StageMood::Night => Vec3::new(a.sin() * 0.68, 0.76, 0.58).normalize(),
            stage::StageMood::Auto => match st.stage {
                stage::Stage::Concrete | stage::Stage::Oak => Vec3::new(-0.55, 0.62, 0.56).normalize(),
                stage::Stage::Loft => Vec3::new(-0.66, 0.48, 0.58).normalize(),
                _ => Vec3::new(a.sin() * 0.68, 0.76, 0.58).normalize(),
            },
        };
        // A baked desk has its own key light.
        let desk_light = self.baked.as_ref().filter(|_| stage_on).and_then(|b| b.desk.as_ref()).map(|(_, d)| (d.light, d.light_size));
        let shadow_light = desk_light.map_or(shadow_light, |(way, _)| stage_model.transform_vector3(way).normalize());
        if desk_light.is_some() {
            // (Only the devices' own: the props' are in the picture.)
            stage_lighting.contacts[..7].fill(Default::default());
        }
        let shadow_center = Vec3::new(0.0, floor_y + 0.65, -0.45);
        let shadow_eye = shadow_center + shadow_light * 9.0;
        let shadow_up = if shadow_light.y.abs() > 0.95 { Vec3::Z } else { Vec3::Y };
        let light_vp = Mat4::orthographic_rh(-5.7, 5.7, -3.6, 6.3, 0.5, 20.0) * Mat4::look_at_rh(shadow_eye, shadow_center, shadow_up);
        let highlights = self.highlight_uniforms(t);
        // (Behind a playing video, or nothing, the colours are the recording's: they don't tell.)
        let seen = !matches!(self.cfg.background, Background::Video | Background::Transparent);
        let room = if self.dims.base.is_some() && seen { laptop::room_light(st, self.cfg.bg_top, self.cfg.bg_bottom) } else { 1.0 };
        let mut lid = self.dims.base.map_or(([1.0, 0.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]), |b| {
            b.lid_uniform(self.dims.half_h, self.dims.half_depth, self.lid_open(&b, t))
        });
        if self.dims.base.is_some() {
            lid.1[3] = laptop::key_light(st, self.cfg.bg_top, self.cfg.bg_bottom, lid.1[2]);
        }
        // The lens's focus goes with a laptop's lid: its middle, shut, lies on the deck well in
        // front of where it stands open, and left behind the shut laptop was a blur.
        let lid_focus = if self.dims.base.is_some() {
            let ([c, s, py, pz], [sy, sz, ..]) = lid;
            let mid = Vec3::new(0.0, 0.0, self.dims.screen_z);
            let (qy, qz) = (mid.y - py, mid.z - pz);
            let turned = Vec3::new(0.0, qy * c - qz * s + py + sy, qy * s + qz * c + pz + sz);
            (cam - model.transform_point3(turned)).length() - (cam - model.transform_point3(mid)).length()
        } else {
            0.0
        };
        // Shut, the laptop lies flat across far more depth than its screen standing up, and the
        // lens left only a stripe of the lid sharp: the blur comes in as the lid opens.
        let lid_sharp = if self.dims.base.is_some() {
            let o = ((lid.1[2] - 0.08) / 0.62).clamp(0.0, 1.0);
            0.12 + 0.88 * o * o * (3.0 - 2.0 * o)
        } else {
            1.0
        };
        let keys = self.keys_down(t);
        let (halves, half_box) = if self.is_duo() && self.hand.is_some() {
            let state = self.duo_screens(t).0;
            let half = duo::right_half_body(false).half;
            (duo::halves(&state).map(|m| m.inverse().to_cols_array_2d()), [half.x, half.y, half.z, 1.0])
        } else {
            ([Mat4::IDENTITY.to_cols_array_2d(); 2], [0.0; 4])
        };
        // The holding hands' shadows, where the hands are now (one shifts to type).
        let mut hand_shadow = ([[0.0; 4]; 8], [[0.0; 4]; 2]);
        if let Some(h) = &self.hand {
            let holds = [h.hold.as_ref().map(|hold| (hold, self.hand_poses(t).0)), h.second.as_ref().map(|hold| (hold, self.second_pose(t)))];
            for (i, (hold, held)) in holds.into_iter().enumerate().filter_map(|(i, h)| Some((i, h.filter(|(_, held)| held.away < 1.0)?))) {
                let on = self.holding(hold, t);
                let (limbs, widths) = h.model.shadow_limbs(on.grip, held, on.half_h, on.left, on.on);
                hand_shadow.0[4 * i..4 * i + 4].copy_from_slice(&limbs);
                hand_shadow.1[i] = widths;
            }
        }
        // The soft shadow is the scene's own light's: with that turned down there is less of it.
        let own_light = if lights::any(&st.lights) { st.room_light.clamp(0.0, 1.0) } else { 1.0 };
        let g = Globals {
            view_proj: view_proj.to_cols_array_2d(),
            model: model.to_cols_array_2d(),
            cam_pos: [cam.x, cam.y, cam.z, 1.0],
            light_dir: [light.x, light.y, light.z, 0.0],
            bg_top: lin4(self.cfg.bg_top),
            bg_bottom: lin4(self.cfg.bg_bottom),
            screen_uv: if let Some((st, ..)) = duo_sample {
                let dst = duo::rotated_aspect(duo::INNER_ASPECT, st.inner_rotation);
                duo::cover_screen_uv(self.cfg.screen_aspect, dst, self.cfg.crop, self.scroll_offset(t))
            } else {
                let [cx, cy, cw, ch] = self.cfg.crop;
                [cw, ch, cx + cw * 0.5 - 0.5, cy + ch * 0.5 - 0.5 + self.scroll_offset(t)]
            },
            phone: [self.dims.half_w, self.dims.half_h, self.dims.corner_r, shadow_z],
            shadow: [
                self.cfg.style.shadow_opacity.clamp(0.0, 1.0) * tp.shadow * depth_shadow * self.shadow_seen(cam, target, shadow_floor_y) * own_light,
                ((self.cfg.input_quarter_turns + rot_turns) % 4) as f32,
                t as f32,
                aspect,
            ],
            resolution: [
                self.cfg.width as f32,
                self.cfg.height as f32,
                1.0 / self.cfg.width as f32,
                1.0 / self.cfg.height as f32,
            ],
            // Inner OLED sleep difference between leaves. The mesh supplies
            // physical hinge distance independently of the video's orientation.
            bg_params: [self.cfg.background.mode(), self.bg_aspect, self.cfg.screen_aspect,
                duo_sample.map_or(0.0, |(_, screens, shade)| match shade {
                    // 2 and up: the hinge's shade, and how far in it comes.
                    Some(shade) => 2.0 + shade.inner,
                    None => screens.inner_lag - screens.inner_lead,
                })],
            style: if let Some((pose, screens, _)) = duo_sample {
                let bend = (0.5 * (180.0 - pose.fold_deg)).to_radians().sin();
                [0.35 + 1.25 * self.cfg.style.shadow_softness.clamp(0.0, 1.0), screens.inner_lead, 1.0, bend]
            } else {
                [0.35 + 1.25 * self.cfg.style.shadow_softness.clamp(0.0, 1.0), 0.0, 0.0, 0.0]
            },
            // Mirrored in the floor; a laptop in the plane its base stands on.
            mirror: match self.dims.base {
                Some(b) => model * b.floor_mirror(),
                None => Mat4::from_translation(Vec3::new(0.0, 2.0 * floor_y, 0.0)) * Mat4::from_scale(Vec3::new(1.0, -1.0, 1.0)) * model,
            }
            .to_cols_array_2d(),
            refl: [reflection * tp.opacity * self.above_floor(cam.y, floor_y), floor_y, if self.cfg.style.matte() && self.cfg.device_model.is_none() { 1.0 } else { 0.0 }, self.dims.centre_y],
            touches,
            censor,
            censor_params: [censor_count as f32, 0.025, 0.0, 0.0],
            touch_params: [r0, self.indicator_radius, visible.len() as f32, 0.0],
            ripple_color: lin4(ripple_rgb),
            // A baked room's light is fixed to the room: never turned with the light angle or
            // tinted by the background.
            env: if self.baked_env {
                [self.cfg.style.env_intensity.clamp(0.0, 8.0) * room, 0.0, 0.0, 0.0]
            } else {
                [
                    self.cfg.style.env_intensity.clamp(0.0, 8.0) * room,
                    self.cfg.style.env_yaw_deg.to_radians(),
                    a,
                    if self.env_custom.is_some() { 0.0 } else { 1.0 },
                ]
            },
            inv_view_proj: view_proj.inverse().to_cols_array_2d(),
            inv_model: model.inverse().to_cols_array_2d(),
            // Camera keyframes can pull focus and add blur during a move.
            dof: [
                0.016 * self.cfg.height as f32 * (st.lens_blur + cm.blur).clamp(0.0, 1.0) * lid_sharp,
                ((cam - target).length() + lid_focus + (st.focus_offset + cm.focus) * 2.0 * self.dims.half_h).max(0.05),
                self.dims.screen_z,
                0.0,
            ],
            bloom: [st.bloom.clamp(0.0, 1.0), st.bloom_threshold.clamp(0.3, 2.0), st.bg_even as u32 as f32, st.screen_light.clamp(0.0, 1.0)],
            post: [
                st.vignette.clamp(0.0, 1.0),
                st.vignette_softness.clamp(0.0, 1.0),
                if st.grain_whole_frame { st.bg_grain.clamp(0.0, 1.0) } else { 0.0 },
                if self.cfg.output_format == wgpu::TextureFormat::Rgba16Float { 1.0 } else { 0.0 },
            ],
            pattern: [
                st.pattern.code(),
                st.pattern_size.clamp(0.005, 0.5),
                st.pattern_weight.clamp(0.02, 0.95),
                st.pattern_rotation_deg.to_radians(),
            ],
            pattern_color: {
                let c = lin4(st.pattern_color);
                [c[0], c[1], c[2], st.pattern_opacity.clamp(0.0, 1.0)]
            },
            bg_video: [
                st.bg_video_blur.clamp(0.0, 1.0) * 0.03,
                st.bg_video_dim.clamp(0.0, 0.9),
                st.bg_image_blur.clamp(0.0, 1.0) * 0.055,
                st.bg_image_dim.clamp(0.0, 0.9),
            ],
            clay: {
                let c = lin4(st.clay_color);
                [c[0], c[1], c[2], if st.clay { 1.0 } else { 0.0 }]
            },
            shadow_tint: {
                let c = lin4(st.shadow_tint);
                [c[0], c[1], c[2], if st.shadow_tinted { 1.0 } else { 0.0 }]
            },
            // No glow round a device that's out of the frame (a gap, a card on the scene's
            // background): the background would draw its outline with nothing in it.
            device_glow: {
                let c = lin4(st.glow_color);
                let strength = if self.primary_visible(t) { st.glow.clamp(0.0, 1.0) * tp.opacity } else { 0.0 };
                [c[0], c[1], c[2], strength]
            },
            shadow_geo: [
                // A laptop or a 3D desk stage stands on the floor, its shadow under its base.
                if st.shadow_below || self.dims.base.is_some() || stage_on { 1.0 } else { 0.0 },
                shadow_floor_y,
                self.dims.half_w * 0.9 * st.shadow_distance.clamp(0.3, 3.0),
                // 1 when the device is on its side: its long side lies along the floor.
                if self.fit_halves().0 > self.dims.half_w + 1e-4 { 1.0 } else { 0.0 },
            ],
            pointer: self
                .pointer
                .as_ref()
                .map_or([0.0; 4], |p| touch::pointer_uniform(p, video_t, self.pointer_height, &self.touches)),
            laptop: self.dims.base.map_or([0.0; 4], |b| [b.lean.sin(), b.lean.cos(), b.depth, b.thickness]),
            laptop_hinge: device_flags(&self.dims),
            highlight: highlights.0,
            highlight_fx: highlights.1,
            highlight_color: highlights.2,
            bg_motion: {
                // Whole cycles in the loop, so it ends where it began; about one per 10 s at speed 1.
                let looped = if st.bg_loop > 0.5 { st.bg_loop } else { 20.0 };
                let cycles = (looped * st.bg_motion_speed.clamp(0.1, 4.0) / 10.0).round().max(1.0);
                // Grain over the whole frame is drawn in the final pass instead.
                let grain = if st.grain_whole_frame { 0.0 } else { st.bg_grain.clamp(0.0, 1.0) };
                [st.bg_motion.code(), (t as f32 / looped).rem_euclid(1.0), cycles, grain]
            },
            bg_view: {
                // A distant backdrop: turning the camera slides it across by the angle turned,
                // panning by a little (it's far), pushing in magnifies it a touch. Half of what a
                // real far plane does, so it reads as depth, not as the world swinging.
                let p = st.bg_parallax.clamp(0.0, 1.0);
                let yaw = cm.yaw + st.camera_yaw_deg.to_radians();
                let pitch = cm.pitch + st.camera_pitch_deg.to_radians();
                let fov_x = 2.0 * ((fov_y * 0.5).tan() * aspect).atan();
                let pan = target - Vec3::new(0.0, -lift, 0.0);
                let far = 4.0 * rest_dist;
                let across = -yaw / fov_x + pan.x / (2.0 * far * (fov_x * 0.5).tan());
                let down = -pitch / fov_y - pan.y / (2.0 * far * (fov_y * 0.5).tan());
                let mag = (rest_dist * lens / dist.max(1e-4)).clamp(0.2, 8.0);
                [across * 0.5 * p, down * 0.5 * p, 1.0 + (mag - 1.0) * 0.1 * p, p]
            },
            face: [0.0; 4],
            face_style: [0.0; 4],
            face_ring: [0.0; 4],
            bg_grad: [
                st.bg_gradient.code(),
                st.bg_gradient_angle_deg.to_radians(),
                st.bg_blend.code(),
                st.bg_motion_amount.clamp(0.0, 2.0),
            ],
            bg_blend_color: [
                st.bg_blend_color[0].clamp(0.0, 1.0),
                st.bg_blend_color[1].clamp(0.0, 1.0),
                st.bg_blend_color[2].clamp(0.0, 1.0),
                st.bg_blend_opacity.clamp(0.0, 1.0),
            ],
            lid: lid.0,
            lid_slide: lid.1,
            env_bg: if self.baked_env {
                [0.0, 0.0, 1.0, room]
            } else {
                [
                    if st.env_background { 1.0 } else { 0.0 },
                    st.env_pitch_deg.clamp(-90.0, 90.0).to_radians(),
                    st.env_contrast.clamp(0.25, 4.0),
                    room,
                ]
            },
            stage_model: stage_model.to_cols_array_2d(),
            stage: [
                if stage_on { st.stage.code() } else { 0.0 },
                stage::WALL_Z,
                st.stage_mood.code(),
                desk_light.map_or(0.0, |(_, size)| size),
            ],
            stage_lighting,
            light_vp: light_vp.to_cols_array_2d(),
            grade: [
                st.grade_exposure.clamp(-2.0, 2.0),
                st.grade_contrast.clamp(0.5, 1.5),
                st.grade_saturation.clamp(0.0, 2.0),
                tp.dip.clamp(0.0, 1.0),
            ],
            chrome_rect: self.chrome_rect,
            screen_fx: [
                st.screen_sharpen.clamp(0.0, 1.0),
                if self.chrome_active && !self.is_duo() { 1.0 } else { 0.0 },
                tp.opacity.clamp(0.0, 1.0),
                0.0,
            ],
            hand_limbs: hand_shadow.0,
            hand_widths: hand_shadow.1,
            limb_a: [[0.0; 4]; MAX_LIMBS],
            limb_b: [[0.0; 4]; MAX_LIMBS],
            limb_n: [0.0; 4],
            hand_units: [self.hand.as_ref().map_or(0.0, |h| h.units[0]), self.hand.as_ref().map_or(0.0, |h| h.units[1]), shadow_reach(&hand_shadow.0, &hand_shadow.1), 0.0],
            half_a: halves[0],
            half_b: halves[1],
            half_box,
            keys: keys.0,
            keys_deep: keys.1,
        };
        let mut g = g;
        for (i, l) in self.hand_limbs(t).iter().enumerate() {
            g.limb_a[i] = [l.a.x, l.a.y, l.a.z, l.r];
            g.limb_b[i] = [l.b.x, l.b.y, l.b.z, l.part];
            g.limb_n[0] = (i + 1) as f32;
        }
        (g, group_mat, view_proj, cam, target)
    }

    /// Computes per-device `Globals` for an extra device sharing the scene's camera & lighting.
    #[allow(clippy::too_many_arguments)]
    fn extra_globals_at(
        &self,
        dev: &GpuExtraDevice,
        t: f64,
        primary: &Globals,
        group_mat: Mat4,
        _view_proj: Mat4,
        cam: Vec3,
        target: Vec3,
    ) -> Globals {
        let aspect = self.cfg.width as f32 / self.cfg.height as f32;
        let dh = 2.0 * self.dims.half_h;
        let (rest_dist, _) = self.rest_framing();
        let tan_half = (FOV_Y_DEG.to_radians() * 0.5).tan();
        let (frame_h, frame_w) = (2.0 * rest_dist * tan_half, 2.0 * rest_dist * tan_half * aspect);
        let cfg = &dev.cfg;
        let (rot_z, rot_turns) = rotation_at(&cfg.rotation_markers, t);
        let local_offset = Mat4::from_translation(Vec3::new(cfg.pos_x * dh, -cfg.pos_y * dh, cfg.pos_z * dh))
            * Mat4::from_scale(Vec3::splat(cfg.scale.clamp(0.2, 3.0)));
        let local_rot = Mat4::from_rotation_y(cfg.yaw_deg.to_radians())
            * Mat4::from_rotation_x(-cfg.pitch_deg.to_radians())
            * Mat4::from_rotation_z(-cfg.roll_deg.to_radians())
            * Mat4::from_rotation_z(-rot_z);

        let (model, tp_shadow, tp_opacity) = if cfg.linked {
            // Rigidly linked to the primary device's motion, transitions, and device moves, plus
            // its own device moves on top: moved in the group's space, turned about its centre.
            let dm = camera::offset_at(&cfg.device_moves, t);
            let own_move = Mat4::from_translation(Vec3::new(dm.pan[0] * dh, -dm.pan[1] * dh, dm.lens.max(1e-3).ln() * dh));
            let own_turn = Mat4::from_rotation_y(dm.yaw)
                * Mat4::from_rotation_x(-dm.pitch)
                * Mat4::from_rotation_z(-dm.roll)
                * Mat4::from_scale(Vec3::splat((1.0 / dm.dist_scale.max(0.05)).clamp(0.05, 20.0)));
            let m = self.in_group(group_mat, own_move * local_offset) * own_turn * local_rot;
            let tp_p = transition::pose_at(&self.transitions, t);
            (m, tp_p.shadow, tp_p.opacity)
        } else {
            let local_t = (t - cfg.motion_start.unwrap_or(cfg.start)).max(0.0);
            let pose = if self.companion_on_stand(dev) {
                let dock = motion::Dock { before: Self::own_turn(cfg), stand_yaw: cfg.yaw_deg.to_radians(), ..Default::default() };
                cfg.preset.pose_on_stand(local_t, cfg.motion_speed as f64, cfg.motion_bounce as f64, self.forward_room(rest_dist), rest_dist * STAND_NEAREST, &[dock])
            } else {
                let mut pose = cfg.preset.pose_on(cfg.device_size.laptop(), local_t, cfg.motion_speed as f64, cfg.motion_bounce as f64);
                if pose.z > 0.0 {
                    pose.z *= self.forward_room(rest_dist);
                }
                pose
            };
            let tp = transition::pose_at(&cfg.transitions(), t);
            let dm = camera::offset_at(&cfg.device_moves, t);
            let (dm_x, dm_y, dm_z) = (dm.pan[0] * dh, -dm.pan[1] * dh, dm.lens.max(1e-3).ln() * dh);
            let dm_scale = (1.0 / dm.dist_scale.max(0.05)).clamp(0.05, 20.0);
            let own = Mat4::from_translation(Vec3::new(
                pose.x + tp.x * frame_w + dm_x,
                pose.y + tp.y * frame_h + dm_y,
                pose.z + tp.z * rest_dist + dm_z,
            ))
                * Mat4::from_rotation_y(tp.yaw)
                * Mat4::from_rotation_x(-tp.pitch)
                * Mat4::from_rotation_y(dm.yaw)
                * Mat4::from_rotation_x(-dm.pitch)
                * Mat4::from_rotation_z(-dm.roll)
                * Mat4::from_scale(Vec3::splat(dm_scale))
                * local_offset
                * local_rot
                * Mat4::from_rotation_y(pose.yaw)
                * Mat4::from_rotation_x(pose.pitch)
                * Mat4::from_rotation_z(pose.roll);
            (own, tp.shadow, tp.opacity)
        };

        let video_t = (t - cfg.start).max(0.0) + cfg.touch_offset;
        let r0 = if cfg.ripple_size > 0.0 { 0.012 + 0.045 * cfg.ripple_size.min(1.0) } else { 0.0 };
        let mut touches = [[0.0f32; 4]; 2 * touch::MAX_VISIBLE];
        let visible = touch::ripple_uniforms(&cfg.touches, video_t, r0, cfg.hide_indicators, self.cfg.style.ripple_shape, self.cfg.style.ripple_opacity);
        for (i, pair) in visible.iter().enumerate() {
            touches[2 * i] = pair[0];
            touches[2 * i + 1] = pair[1];
        }
        let mut censor = [[0.0f32; 4]; MAX_CENSORS];
        let mut censor_count = 0;
        for c in cfg.censors.iter().filter(|c| video_t >= c.start && video_t < c.end) {
            if censor_count < MAX_CENSORS {
                censor[censor_count] = c.rect;
                censor_count += 1;
            } else {
                let [x, y, w, h] = censor[MAX_CENSORS - 1];
                let [cx, cy, cw, ch] = c.rect;
                let (x0, y0) = (x.min(cx), y.min(cy));
                censor[MAX_CENSORS - 1] = [x0, y0, (x + w).max(cx + cw) - x0, (y + h).max(cy + ch) - y0];
            }
        }
        let ripple_rgb = if cfg.ripple_auto_color { self.cfg.bg_top } else { cfg.ripple_color };
        let device_z = model.w_axis.z;
        let (shadow_z, _) = self.shadow_planes();
        let depth_shadow = if self.cfg.style.shadow_below || self.stage_active() { 1.0 } else { ((device_z - shadow_z) / 0.65).clamp(0.0, 1.0) };
        // All devices share the primary desk plane, including a lifted phone or a folded Duo.
        let floor_y = primary.refl[1];
        let [cx, cy, cw, ch] = dev.crop;
        let mut g = *primary;
        // The hand holds the main device only.
        g.hand_widths = [[0.0; 4]; 2];
        g.limb_n = [0.0; 4];
        g.hand_units = [0.0; 4];
        (g.keys, g.keys_deep) = ([[0.0; 4]; 4], [0.0; 4]);
        g.model = model.to_cols_array_2d();
        g.inv_model = model.inverse().to_cols_array_2d();
        g.screen_uv = [cw, ch, cx + cw * 0.5 - 0.5, cy + ch * 0.5 - 0.5];
        g.phone = [dev.dims.half_w, dev.dims.half_h, dev.dims.corner_r, shadow_z];
        g.shadow = [
            self.cfg.style.shadow_opacity.clamp(0.0, 1.0) * tp_shadow * depth_shadow * self.shadow_seen(cam, target, self.shadow_planes().1),
            ((cfg.input_quarter_turns + rot_turns) % 4) as f32,
            t as f32,
            aspect,
        ];
        g.bg_params[2] = dev.screen_aspect;
        // A neighbouring screen never inherits the main Duo's sleep or bend.
        g.bg_params[3] = 0.0;
        g.style = [primary.style[0], 0.0, 0.0, 0.0];
        (g.face, g.face_style, g.face_ring) = match cfg.face_cam {
            Some(f) => {
                // Fades in and out over a third of a second at each end of its span.
                let fade = ((t - cfg.start) / 0.3).min((cfg.end - t) / 0.3).clamp(0.0, 1.0) as f32;
                let ring = lin4(f.ring);
                ([f.x, f.y, f.size.clamp(0.02, 1.0), fade * fade * (3.0 - 2.0 * fade)],
                 [if f.rounded { 1.0 } else { 0.0 }, f.ring_width.clamp(0.0, 0.2), 0.0, 0.0],
                 [ring[0], ring[1], ring[2], 1.0])
            }
            None => ([0.0; 4], [0.0; 4], [0.0; 4]),
        };
        g.mirror = (Mat4::from_translation(Vec3::new(0.0, 2.0 * floor_y, 0.0))
            * Mat4::from_scale(Vec3::new(1.0, -1.0, 1.0))
            * model)
            .to_cols_array_2d();
        g.refl = [
            self.cfg.style.reflection.clamp(0.0, 1.0) * tp_opacity * self.above_floor(cam.y, floor_y),
            floor_y,
            if (cfg.flat || cfg.screen_only) && cfg.device_model.is_none() { 1.0 } else { 0.0 },
            dev.dims.centre_y,
        ];
        g.touches = touches;
        // The pointer and the highlights belong to the main recording.
        g.pointer = [0.0; 4];
        g.highlight_fx = [[0.0; 4]; MAX_HIGHLIGHTS];
        g.laptop = dev.dims.base.map_or([0.0; 4], |b| [b.lean.sin(), b.lean.cos(), b.depth, b.thickness]);
        g.laptop_hinge = device_flags(&dev.dims);
        (g.lid, g.lid_slide) = dev.dims.base.map_or(([1.0, 0.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]), |b| {
            let st = &self.cfg.style;
            let motion_t = if cfg.linked {
                (t - st.motion_delay.max(0.0) as f64).max(0.0) * st.motion_speed.clamp(0.25, 4.0) as f64
            } else {
                (t - cfg.motion_start.unwrap_or(cfg.start)).max(0.0) * cfg.motion_speed.clamp(0.25, 4.0) as f64
            };
            b.lid_uniform(dev.dims.half_h, dev.dims.half_depth, if st.lid_intro { laptop::lid_open_at(motion_t) } else { 1.0 })
        });
        if dev.dims.base.is_some() {
            g.lid_slide[3] = laptop::key_light(&self.cfg.style, self.cfg.bg_top, self.cfg.bg_bottom, g.lid_slide[2]);
        }
        g.censor = censor;
        g.censor_params = [censor_count as f32, 0.025, 0.0, 0.0];
        g.touch_params = [r0, cfg.indicator_radius, visible.len() as f32, 0.0];
        g.ripple_color = lin4(ripple_rgb);
        g.clay = {
            let c = lin4(cfg.clay_color);
            [c[0], c[1], c[2], if cfg.clay { 1.0 } else { 0.0 }]
        };
        g.chrome_rect = [0.0, 0.0, 1.0, 1.0];
        g.screen_fx = [self.cfg.style.screen_sharpen.clamp(0.0, 1.0), 0.0, tp_opacity.clamp(0.0, 1.0), 0.0];
        g
    }

    /// Encodes and submits one frame. `output` must be `cfg.width x cfg.height` in
    /// `cfg.output_format` with RENDER_ATTACHMENT usage. Returns the submission to wait on.
    pub fn render(&self, t: f64, input: &wgpu::TextureView, output: &wgpu::TextureView) -> wgpu::SubmissionIndex {
        self.render_blurred(t, 0.0, 1, input, output)
    }

    /// Like [`render`](Self::render), with motion blur: sub-frames across the shutter
    /// (`frame_duration * style.motion_blur`, centred on `t`) are averaged. The sample count
    /// follows how far things move on screen during the shutter (up to `max_samples`), so still
    /// moments cost a single render.
    pub fn render_blurred(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input: &wgpu::TextureView,
        output: &wgpu::TextureView,
    ) -> wgpu::SubmissionIndex {
        self.render_with_background(t, frame_duration, max_samples, input, None, output)
    }

    /// [`render_blurred`](Self::render_blurred) with this frame of a background video
    /// (`Background::Video`); None shows the configured background.
    pub fn render_with_background(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input: &wgpu::TextureView,
        background: Option<&wgpu::TextureView>,
        output: &wgpu::TextureView,
    ) -> wgpu::SubmissionIndex {
        self.render_multi(t, frame_duration, max_samples, input, &[], background, output)
    }

    /// Renders the primary device plus any configured extra devices into one 3D scene with shared
    /// depth testing, studio lighting, shadows, reflections, motion blur and post-processing.
    #[allow(clippy::too_many_arguments)]
    pub fn render_multi(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input: &wgpu::TextureView,
        extras: &[Option<&wgpu::TextureView>],
        background: Option<&wgpu::TextureView>,
        output: &wgpu::TextureView,
    ) -> wgpu::SubmissionIndex {
        self.render_multi_duo(t, frame_duration, max_samples, input, None, extras, background, output)
    }

    /// As [`render_multi`](Self::render_multi), with an optional `outer_input` video texture for
    /// the iPhone Duo's 5.4" outer cover display (when None, the cover display shares `input`).
    #[allow(clippy::too_many_arguments)]
    pub fn render_multi_duo(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input: &wgpu::TextureView,
        outer_input: Option<&wgpu::TextureView>,
        extras: &[Option<&wgpu::TextureView>],
        background: Option<&wgpu::TextureView>,
        output: &wgpu::TextureView,
    ) -> wgpu::SubmissionIndex {
        let write_all_globals = |ti: f64| {
            let (mut primary, group, vp, cam, target) = self.scene_state_at(ti);
            if primary.stage[3] > 0.0 {
                // What the other devices keep from a baked desk right under them.
                let on_desk = Mat4::from_cols_array_2d(&primary.stage_model).inverse();
                let feet = self.extra_devices.iter().filter(|d| d.cfg.is_active(ti) && d.cfg.face_cam.is_none() && !d.cfg.screen_only && !d.dims.flat);
                for (slot, dev) in feet.take(4).enumerate() {
                    let g = self.extra_globals_at(dev, ti, &primary, group, vp, cam, target);
                    primary.stage_lighting.contacts[slot] = stage::device_contact(&dev.dims, on_desk * Mat4::from_cols_array_2d(&g.model), g.screen_fx[2]);
                }
                let stands = self.baked.as_ref().map_or(&[][..], |b| &b.stands);
                for (slot, s) in stands.iter().take(3).enumerate() {
                    primary.stage_lighting.contacts[4 + slot] = s.contact();
                }
            }
            self.queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&primary));
            self.sync_hand(ti);
            self.write_lights(&primary, cam, target, ti);
            if self.is_duo() {
                let (st, screens, shade) = self.duo_screens(ti);
                self.sync_duo_meshes(&st);
                let mut outer = primary;
                let (o_aspect, o_crop, o_turns) = if outer_input.is_some() {
                    (self.outer_screen_aspect, [0.0, 0.0, 1.0, 1.0], self.outer_input_quarter_turns)
                } else {
                    (self.cfg.screen_aspect, self.cfg.crop, self.cfg.input_quarter_turns)
                };
                let dst = duo::rotated_aspect(duo::OUTER_ASPECT, st.outer_rotation);
                outer.screen_uv = duo::cover_screen_uv(o_aspect, dst, o_crop, self.scroll_offset(ti));
                outer.shadow[1] = o_turns as f32;
                // Outer cover display uses glossy Ceramic Shield 2 (nano = 0, crease = 0), and
                // is off while the phone's open, as the phone's is.
                outer.style[1] = screens.cover;
                outer.bg_params[2] = o_aspect;
                outer.bg_params[3] = shade.map_or(0.0, |s| 2.0 + s.cover);
                // (-1: a foldable's cover, which darkens off its face as the inner display does.)
                outer.style[2] = -1.0;
                outer.style[3] = 0.0;
                if outer_input.is_some() {
                    outer.touch_params[2] = 0.0;
                    outer.censor_params[0] = 0.0;
                }
                self.queue.write_buffer(&self.outer_globals, 0, bytemuck::bytes_of(&outer));
            }
            for dev in &self.extra_devices {
                if dev.cfg.is_active(ti) {
                    let eg = self.extra_globals_at(dev, ti, &primary, group, vp, cam, target);
                    self.queue.write_buffer(&dev.globals, 0, bytemuck::bytes_of(&eg));
                }
            }
        };
        let shutter = frame_duration.max(0.0) * self.cfg.style.motion_blur.clamp(0.0, 1.0) as f64;
        let (n, shutter) = self.blur_samples(t, shutter, max_samples.max(1));
        if n <= 1 {
            write_all_globals(t);
            let visible = self.update_overlays(t);
            let mut enc = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("frame") });
            self.encode_scene(&mut enc, t, input, outer_input, extras, background, &self.linear, &visible);
            let front = if self.encode_front(&mut enc, &visible, t, extras) { &self.front } else { &self.black_view };
            self.encode_post(&mut enc, t, &self.linear, front, output);
            return self.queue.submit([enc.finish()]);
        }
        let mb = self.motion_blur.get_or_init(|| self.make_motion_blur());
        let w = 1.0 / n as f64;
        for i in 0..n {
            let ti = (t + ((i as f64 + 0.5) / n as f64 - 0.5) * shutter).max(0.0);
            write_all_globals(ti);
            let visible = self.update_overlays(ti);
            let mut enc = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("sub-frame") });
            self.encode_scene(&mut enc, ti, input, outer_input, extras, background, &self.linear, &visible);
            let front = if self.encode_front(&mut enc, &visible, ti, extras) { &self.front } else { &self.black_view };
            self.fullscreen(&mut enc, &mb.accum_pipe, [&self.linear, &self.black_view, &self.black_view], &mb.accum, Some((i == 0, w)));
            self.fullscreen(&mut enc, &mb.accum_pipe, [front, &self.black_view, &self.black_view], &mb.front_accum, Some((i == 0, w)));
            self.queue.submit([enc.finish()]);
        }
        // Lens blur and screen-space effects use the pose at the frame's own time.
        write_all_globals(t);
        let mut enc = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: Some("post") });
        self.encode_post(&mut enc, t, &mb.accum, &mb.front_accum, output);
        self.queue.submit([enc.finish()])
    }

    /// The lights' pipelines, when the scene has any (`lights`).
    fn lit(&self) -> Option<&lights::Lights> {
        lights::wanted(&self.cfg.style.lights, self.cfg.style.real_shadows).then(|| {
            self.lights.get_or_init(|| {
                lights::Lights::new(&self.device, lights::Layouts {
                    shader: &self.shader,
                    globals: &self.globals_layout,
                    video: &self.video_layout,
                    hand: &self.hand_layout,
                    shadow_map: &self.shadow_map_layout,
                    baked: &self.baked_layout,
                    msaa: self.cfg.msaa,
                })
            })
        })
    }

    fn write_lights(&self, g: &Globals, cam: Vec3, target: Vec3, t: f64) {
        let Some(lit) = self.lit() else { return };
        let st = &self.cfg.style;
        let model = Mat4::from_cols_array_2d(&g.model);
        // The desk is there to catch the light itself; so is nothing, before a studio's picture.
        let floor = if self.stage_active() {
            None
        } else if let Some(b) = self.dims.base {
            let p = b.front_bottom();
            Some(model.transform_point3(Vec3::new(0.0, p.x - 0.002, p.y)).y)
        } else {
            (g.shadow_geo[0] > 0.5).then_some(g.shadow_geo[1])
        };
        let wall = if self.stage_active() || st.env_background {
            None
        } else if floor.is_some() {
            // Behind the device whichever way it is turned.
            Some(model.w_axis.z - SWEEP_WALL * model.y_axis.truncate().length())
        } else {
            Some(g.phone[3])
        };
        // (With the first device gone, the shadows are the others'.)
        let there = if self.primary_visible(t) {
            let pose = transition::pose_at(&self.transitions, t);
            pose.shadow * pose.opacity
        } else {
            1.0
        };
        lit.write(&self.queue, &st.lights, &lights::Surroundings {
            aim: model.w_axis.truncate(),
            spread: if self.dims.base.is_some() { LAPTOP_LAMPS } else { 1.0 },
            key: st.real_shadows.then(|| {
                (Vec3::new(g.light_dir[0], g.light_dir[1], g.light_dir[2]), st.shadow_opacity.clamp(0.0, 1.0) * there, st.shadow_softness)
            }),
            seen: self.shadow_seen(cam, target, floor.unwrap_or(0.0)),
            there,
            room: st.room_light,
            backdrop: [self.cfg.bg_top, self.cfg.bg_bottom],
            floor,
            wall,
            time: t as f32,
        });
    }

    /// Records the background and scene (not Front titles) for the current uniforms into the
    /// linear `target`, resolving MSAA.
    #[allow(clippy::too_many_arguments)]
    fn encode_scene(
        &self,
        enc: &mut wgpu::CommandEncoder,
        t: f64,
        input: &wgpu::TextureView,
        outer_input: Option<&wgpu::TextureView>,
        extras: &[Option<&wgpu::TextureView>],
        background: Option<&wgpu::TextureView>,
        target: &wgpu::TextureView,
        visible: &[bool],
    ) {
        let video_group = |src: &wgpu::TextureView, bg: &wgpu::TextureView, small: &wgpu::TextureView| {
            self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("video"),
                layout: &self.video_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(src) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(bg) },
                    wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(small) },
                ],
            })
        };
        // The video averaged into a tiny texture: the blurred-video background, screen light, and 3D desk bounce.
        // The keyboard and the fingers also sample this, even when the screen's halo is off.
        if self.cfg.background == Background::BlurredVideo || self.cfg.style.screen_light > 0.0 || self.stage_active() || self.dims.base.is_some() || self.hand.is_some() {
            // Not the small texture itself: it's this pass's target.
            let downsample_group = video_group(input, &self.bg_view, &self.black_view);
            let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("downsample"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &self.blur.0,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
                })],
                depth_stencil_attachment: None,
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_pipeline(&self.blur.1);
            pass.set_bind_group(0, &self.globals_bg, &[]);
            pass.set_bind_group(1, &downsample_group, &[]);
            pass.draw(0..3, 0..1);
        }
        let bg_tex = background.unwrap_or(&self.bg_view);
        let video_bg = video_group(input, bg_tex, &self.blur.0);
        // A waking screen needs a soft copy. The inner glass also samples its
        // opposite half while folded, even if the phone is held still.
        let duo_screen_bgs = self.is_duo().then(|| {
            let outer = outer_input.unwrap_or(input);
            let (pose, screens, shade) = self.duo_screens(t);
            let part_way = |s: f32| s > 0.004 && s < 0.996;
            let inner = part_way(screens.inner_lead) || part_way(screens.inner_lag)
                || (screens.inner_lead - screens.inner_lag).abs() > 0.004
                || (pose.fold_deg < 180.0 && screens.inner_lead.min(screens.inner_lag) < 1.0);
            for (needed, src, globals, to) in [
                (inner, input, &self.globals_bg, &self.duo_soft.0),
                (part_way(screens.cover) || shade.is_some_and(|s| s.cover > 0.0 && screens.cover < 1.0), outer, &self.outer_globals_bg, &self.duo_soft.1),
            ] {
                if needed {
                    let group = video_group(src, &self.bg_view, &self.black_view);
                    let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                        label: Some("duo screen, soft"),
                        color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                            view: to,
                            depth_slice: None,
                            resolve_target: None,
                            ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
                        })],
                        depth_stencil_attachment: None,
                        timestamp_writes: None,
                        occlusion_query_set: None,
                        multiview_mask: None,
                    });
                    pass.set_pipeline(&self.blur.1);
                    pass.set_bind_group(0, globals, &[]);
                    pass.set_bind_group(1, &group, &[]);
                    pass.draw(0..3, 0..1);
                }
            }
            (video_group(input, bg_tex, &self.duo_soft.0), video_group(outer, bg_tex, &self.duo_soft.1))
        });
        let duo_guard = if self.is_duo() { Some(self.duo_gpu.lock().unwrap_or_else(|e| e.into_inner())) } else { None };
        let duo_meshes = duo_guard.as_ref().and_then(|g| g.as_ref());
        let hold_mesh = self.hand.as_ref().and_then(|h| h.hold.as_ref()).map(|h| h.mesh.lock().unwrap_or_else(|e| e.into_inner()));
        let second_mesh = self.hand.as_ref().and_then(|h| h.second.as_ref()).map(|h| h.mesh.lock().unwrap_or_else(|e| e.into_inner()));
        let pointer_mesh = self.hand.as_ref().and_then(|h| h.pointer.as_ref()).map(|p| p.mesh.lock().unwrap_or_else(|e| e.into_inner()));
        let other_mesh = self.hand.as_ref().and_then(|h| h.pointer.as_ref()).map(|p| p.other.lock().unwrap_or_else(|e| e.into_inner()));
        // Bind groups for active extra devices that have a live frame texture.
        let extra_video_bgs: Vec<Option<wgpu::BindGroup>> = self
            .extra_devices
            .iter()
            .enumerate()
            .map(|(i, dev)| {
                // A face cam isn't in the scene: it's drawn flat with the front titles.
                if !dev.cfg.is_active(t) || dev.cfg.face_cam.is_some() {
                    return None;
                }
                let tex = extras.get(i).and_then(|v| *v)?;
                Some(video_group(tex, bg_tex, &self.blur.0))
            })
            .collect();
        let primary_opacity = transition::pose_at(&self.transitions, t).opacity;
        let extra_opacities: Vec<f32> = self
            .extra_devices
            .iter()
            .map(|dev| {
                if dev.cfg.linked {
                    primary_opacity
                } else {
                    transition::pose_at(&dev.cfg.transitions(), t).opacity
                }
            })
            .collect();
        let draw_primary = self.primary_visible(t) && primary_opacity > 0.001;
        // 2048x2048 directional shadow map pass for 3D desk stages: renders all devices and desk
        // props from the light's perspective so every element casts physically accurate soft shadows.
        if self.stage_active() {
            let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("3d shadow map"),
                color_attachments: &[],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                    view: &self.shadow_map_view,
                    depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Store }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_pipeline(&self.shadow_stage_pipe);
            pass.set_bind_group(0, &self.globals_bg, &[]);
            // (Of a baked room, only what follows the devices: the rest has its shadows already.)
            let casting = match &self.baked {
                Some(b) => b.stand_mesh.as_ref(),
                None => Some(&self.stage_mesh),
            };
            if let Some(mesh) = casting {
                pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..mesh.count, 0, 0..1);
            }

            pass.set_pipeline(&self.shadow_device_pipe);
            let draw = |pass: &mut wgpu::RenderPass, globals: &wgpu::BindGroup, mesh: &GpuMesh| {
                pass.set_bind_group(0, globals, &[]);
                pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..mesh.count, 0, 0..1);
            };
            if draw_primary {
                match duo_meshes {
                    Some(d) => {
                        draw(&mut pass, &self.globals_bg, &d.body);
                        draw(&mut pass, &self.globals_bg, &d.inner_screen);
                        draw(&mut pass, &self.outer_globals_bg, &d.outer_screen);
                    }
                    None => {
                        draw(&mut pass, &self.globals_bg, &self.body);
                        draw(&mut pass, &self.globals_bg, &self.screen);
                    }
                }
            }
            for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                if vbg.is_some() {
                    draw(&mut pass, &dev.globals_bg, &dev.body);
                    draw(&mut pass, &dev.globals_bg, &dev.screen);
                }
            }
        }
        let lit = self.lit();
        if let Some(lit) = lit {
            lit.cast(enc, |pass| {
                let draw = |pass: &mut wgpu::RenderPass, globals: &wgpu::BindGroup, mesh: &GpuMesh| {
                    pass.set_bind_group(0, globals, &[]);
                    pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                    pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..mesh.count, 0, 0..1);
                };
                if self.stage_active() {
                    // (Of a baked room, only what follows the devices, as in its own shadow map.)
                    let casting = match &self.baked {
                        Some(b) => b.stand_mesh.as_ref(),
                        None => Some(&self.stage_mesh),
                    };
                    if let Some(mesh) = casting {
                        pass.set_pipeline(&lit.cast_stage);
                        draw(pass, &self.globals_bg, mesh);
                    }
                }
                pass.set_pipeline(&lit.cast_device);
                if draw_primary {
                    match duo_meshes {
                        Some(d) => {
                            draw(pass, &self.globals_bg, &d.body);
                            draw(pass, &self.globals_bg, &d.inner_screen);
                            draw(pass, &self.outer_globals_bg, &d.outer_screen);
                        }
                        None => {
                            draw(pass, &self.globals_bg, &self.body);
                            draw(pass, &self.globals_bg, &self.screen);
                        }
                    }
                }
                for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                    if vbg.is_some() {
                        draw(pass, &dev.globals_bg, &dev.body);
                        draw(pass, &dev.globals_bg, &dev.screen);
                    }
                }
                if draw_primary && primary_opacity >= 0.999 && self.hand.is_some() {
                    pass.set_pipeline(&lit.cast_hand);
                    for mesh in [hold_mesh.as_ref().and_then(|m| m.1.as_ref()), second_mesh.as_ref().and_then(|m| m.1.as_ref()), pointer_mesh.as_ref().and_then(|m| m.1.as_ref()), other_mesh.as_ref().and_then(|m| m.1.as_ref())].into_iter().flatten() {
                        draw(pass, &self.globals_bg, mesh);
                    }
                }
            });
        }
        let (phone_pipe, screen_pipe, hand_pipe, stage_pipe) = match lit {
            Some(l) => (&l.phone, &l.screen, &l.hand, &l.stage),
            None => (&self.phone_pipe, &self.screen_pipe, &self.hand_pipe, &self.stage_pipe),
        };
        // How the devices (and any 3D desk stage) shade themselves, before they're drawn.
        {
            let stage_on = self.stage_active();
            let occluding = !self.cfg.style.flat || !self.extra_devices.is_empty() || stage_on;
            if occluding {
                let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some("device depth"),
                    color_attachments: &[],
                    depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                        view: &self.occlusion.depth,
                        depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Store }),
                        stencil_ops: None,
                    }),
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
                if stage_on {
                    let mesh = self.baked.as_ref().map_or(&self.stage_mesh, |b| &b.mesh);
                    pass.set_pipeline(&self.stage_depth_pipe);
                    pass.set_bind_group(0, &self.globals_bg, &[]);
                    pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                    pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..mesh.count, 0, 0..1);
                }
                pass.set_pipeline(&self.depth_pipe);
                let draw = |pass: &mut wgpu::RenderPass, globals: &wgpu::BindGroup, mesh: &GpuMesh| {
                    pass.set_bind_group(0, globals, &[]);
                    pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                    pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..mesh.count, 0, 0..1);
                };
                if draw_primary {
                    match duo_meshes {
                        Some(d) => {
                            draw(&mut pass, &self.globals_bg, &d.body);
                            draw(&mut pass, &self.globals_bg, &d.inner_screen);
                            draw(&mut pass, &self.outer_globals_bg, &d.outer_screen);
                        }
                        None => {
                            draw(&mut pass, &self.globals_bg, &self.body);
                            draw(&mut pass, &self.globals_bg, &self.screen);
                        }
                    }
                }
                for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                    if vbg.is_some() {
                        draw(&mut pass, &dev.globals_bg, &dev.body);
                        draw(&mut pass, &dev.globals_bg, &dev.screen);
                    }
                }
            }
            let mut over = |label: &str, target: &wgpu::TextureView, draw: Option<(&wgpu::RenderPipeline, &wgpu::BindGroup)>| {
                let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some(label),
                    color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                        view: target,
                        depth_slice: None,
                        resolve_target: None,
                        ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::WHITE), store: wgpu::StoreOp::Store },
                    })],
                    depth_stencil_attachment: None,
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
                if let Some((pipe, group)) = draw {
                    pass.set_pipeline(pipe);
                    pass.set_bind_group(0, &self.unoccluded_bg, &[]);
                    pass.set_bind_group(1, group, &[]);
                    pass.draw(0..3, 0..1);
                }
            };
            if occluding {
                over("occlusion", &self.occlusion.raw, Some((&self.occlusion_pipe, &self.occlusion.raw_group)));
                over("occlusion smoothing", &self.occlusion.light, Some((&self.occlusion_smooth_pipe, &self.occlusion.smooth_group)));
            } else {
                over("no occlusion", &self.occlusion.light, None);
            }
        }
        {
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
                    depth_ops: Some(wgpu::Operations {
                        load: wgpu::LoadOp::Clear(1.0),
                        // Lens blur reads how far each pixel is.
                        store: if self.lens_blur_at(t) { wgpu::StoreOp::Store } else { wgpu::StoreOp::Discard },
                    }),
                    stencil_ops: None,
                }),
                timestamp_writes: None,
                occlusion_query_set: None,
                multiview_mask: None,
            });
            pass.set_bind_group(0, &self.globals_bg, &[]);
            pass.set_bind_group(1, &video_bg, &[]);
            if let Some(l) = lit { pass.set_bind_group(3, &l.group, &[]); }

            pass.set_pipeline(&self.bg_pipe);
            pass.draw(0..3, 0..1);

            if self.stage_active() {
                let (pipe, group, mesh) = match &self.baked {
                    Some(b) => (lit.map_or(&self.baked_pipe, |l| &l.baked), &b.group, &b.mesh),
                    None => (stage_pipe, &self.shadow_map_bg, &self.stage_mesh),
                };
                pass.set_pipeline(pipe);
                pass.set_bind_group(0, &self.globals_bg, &[]);
                pass.set_bind_group(1, &video_bg, &[]);
                pass.set_bind_group(2, group, &[]);
                pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..mesh.count, 0, 0..1);
            }

            let draw_overlays = |pass: &mut wgpu::RenderPass, depth: Depth| {
                for (o, on) in self.overlays.iter().zip(visible) {
                    if *on && o.layer.depth == depth {
                        pass.set_pipeline(if depth == Depth::Scene { &self.overlay_scene_pipe } else { &self.overlay_flat_pipe });
                        for gp in &o.pieces {
                            pass.set_bind_group(1, &gp.group, &[]);
                            pass.draw(0..6, 0..1);
                        }
                    }
                }
            };
            // Shadows for all active devices: a picture's is of its outline.
            let shadow = |pass: &mut wgpu::RenderPass, globals: &wgpu::BindGroup, picture: Option<&GpuPicture>| {
                pass.set_bind_group(0, globals, &[]);
                match picture {
                    Some(pic) => {
                        pass.set_pipeline(&self.picture_shadow_pipe);
                        pass.set_bind_group(1, &pic.outline_group, &[]);
                    }
                    None => pass.set_pipeline(&self.shadow_pipe),
                }
                pass.draw(0..6, 0..1);
            };
            // Shadows for all active devices (on a 3D desk stage, the real 2048x2048 PCF shadow
            // map + SSAO replace the flat 2D footprint shadow).
            // (With real shadows only a picture still has one: it has no body to cast any.)
            let real = self.cfg.style.real_shadows;
            if let Some(l) = lit.filter(|_| !self.stage_active()) {
                pass.set_bind_group(0, &self.globals_bg, &[]);
                pass.set_bind_group(1, &video_bg, &[]);
                pass.set_pipeline(if self.cfg.background == Background::Transparent { &l.catcher_clear } else { &l.catcher });
                pass.draw(0..3, 0..1);
            }
            if !self.stage_active() {
                if draw_primary && (!real || self.picture.is_some()) {
                    shadow(&mut pass, &self.globals_bg, self.picture.as_ref().filter(|_| duo_meshes.is_none()));
                }
                for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                    if vbg.is_some() && (!real || dev.picture.is_some()) {
                        shadow(&mut pass, &dev.globals_bg, dev.picture.as_ref());
                    }
                }
            }

            // Floor reflections for all active devices.
            if self.cfg.style.reflection > 0.0 {
                if draw_primary {
                    pass.set_bind_group(0, &self.globals_bg, &[]);
                    pass.set_bind_group(1, &video_bg, &[]);
                    let (pb, ps) = match duo_meshes {
                        Some(d) => (&d.body, &d.inner_screen),
                        None => (&self.body, &self.screen),
                    };
                    pass.set_pipeline(&self.reflect_body_pipe);
                    pass.set_vertex_buffer(0, pb.vertices.slice(..));
                    pass.set_index_buffer(pb.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..pb.count, 0, 0..1);
                    pass.set_pipeline(&self.reflect_screen_pipe);
                    if let Some((inner, _)) = &duo_screen_bgs {
                        pass.set_bind_group(1, inner, &[]);
                    }
                    pass.set_vertex_buffer(0, ps.vertices.slice(..));
                    pass.set_index_buffer(ps.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..ps.count, 0, 0..1);
                    if let (Some(pic), None) = (&self.picture, duo_meshes) {
                        pass.set_pipeline(&self.reflect_picture_pipe);
                        pass.set_bind_group(1, &pic.mirror_group, &[]);
                        pass.draw(0..6, 0..1);
                    }
                    if let Some(d) = duo_meshes {
                        pass.set_bind_group(0, &self.outer_globals_bg, &[]);
                        pass.set_bind_group(1, duo_screen_bgs.as_ref().map_or(&video_bg, |b| &b.1), &[]);
                        pass.set_vertex_buffer(0, d.outer_screen.vertices.slice(..));
                        pass.set_index_buffer(d.outer_screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..d.outer_screen.count, 0, 0..1);
                    }
                }
                for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                    if let Some(evbg) = vbg {
                        pass.set_bind_group(0, &dev.globals_bg, &[]);
                        pass.set_bind_group(1, evbg, &[]);
                        pass.set_pipeline(&self.reflect_body_pipe);
                        pass.set_vertex_buffer(0, dev.body.vertices.slice(..));
                        pass.set_index_buffer(dev.body.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..dev.body.count, 0, 0..1);
                        pass.set_pipeline(&self.reflect_screen_pipe);
                        pass.set_vertex_buffer(0, dev.screen.vertices.slice(..));
                        pass.set_index_buffer(dev.screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..dev.screen.count, 0, 0..1);
                        if let Some(pic) = &dev.picture {
                            pass.set_pipeline(&self.reflect_picture_pipe);
                            pass.set_bind_group(1, &pic.mirror_group, &[]);
                            pass.draw(0..6, 0..1);
                        }
                    }
                }
            }

            // Titles behind the device: over its shadow and reflection, which would otherwise
            // darken the words, and under the device itself.
            pass.set_bind_group(0, &self.globals_bg, &[]);
            draw_overlays(&mut pass, Depth::Back);

            // Opaque 3D bodies & screens (depth-tested across all devices!). Fading devices
            // (`opacity < 0.999`) are rendered in a separate depth-tested offscreen pass below so
            // they blend smoothly over the scene with zero 3D x-ray artifacts.
            if draw_primary && primary_opacity >= 0.999 {
                pass.set_bind_group(0, &self.globals_bg, &[]);
                pass.set_bind_group(1, &video_bg, &[]);
                let (pb, ps) = match duo_meshes {
                    Some(d) => (&d.body, &d.inner_screen),
                    None => (&self.body, &self.screen),
                };
                pass.set_pipeline(phone_pipe);
                pass.set_vertex_buffer(0, pb.vertices.slice(..));
                pass.set_index_buffer(pb.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..pb.count, 0, 0..1);
                pass.set_pipeline(screen_pipe);
                if let Some((inner, _)) = &duo_screen_bgs {
                    pass.set_bind_group(1, inner, &[]);
                }
                pass.set_vertex_buffer(0, ps.vertices.slice(..));
                pass.set_index_buffer(ps.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..ps.count, 0, 0..1);
                if let (Some(pic), None) = (&self.picture, duo_meshes) {
                    pass.set_pipeline(&self.picture_pipe);
                    pass.set_bind_group(1, &pic.group, &[]);
                    pass.draw(0..6, 0..1);
                }
                if let Some(d) = duo_meshes {
                    pass.set_bind_group(0, &self.outer_globals_bg, &[]);
                    pass.set_bind_group(1, duo_screen_bgs.as_ref().map_or(&video_bg, |b| &b.1), &[]);
                    pass.set_vertex_buffer(0, d.outer_screen.vertices.slice(..));
                    pass.set_index_buffer(d.outer_screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..d.outer_screen.count, 0, 0..1);
                }
                if let Some(h) = &self.hand {
                    pass.set_bind_group(0, &self.globals_bg, &[]);
                    pass.set_bind_group(1, &h.skin, &[]);
                    pass.set_pipeline(hand_pipe);
                    for mesh in [hold_mesh.as_ref().and_then(|m| m.1.as_ref()), second_mesh.as_ref().and_then(|m| m.1.as_ref()), pointer_mesh.as_ref().and_then(|m| m.1.as_ref()), other_mesh.as_ref().and_then(|m| m.1.as_ref())].into_iter().flatten() {
                        pass.set_vertex_buffer(0, mesh.vertices.slice(..));
                        pass.set_index_buffer(mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..mesh.count, 0, 0..1);
                    }
                }
            }
            for ((dev, vbg), &op) in self.extra_devices.iter().zip(&extra_video_bgs).zip(&extra_opacities) {
                if let Some(evbg) = vbg.as_ref().filter(|_| op >= 0.999) {
                    pass.set_bind_group(0, &dev.globals_bg, &[]);
                    pass.set_bind_group(1, evbg, &[]);
                    pass.set_pipeline(phone_pipe);
                    pass.set_vertex_buffer(0, dev.body.vertices.slice(..));
                    pass.set_index_buffer(dev.body.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..dev.body.count, 0, 0..1);
                    pass.set_pipeline(screen_pipe);
                    pass.set_vertex_buffer(0, dev.screen.vertices.slice(..));
                    pass.set_index_buffer(dev.screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..dev.screen.count, 0, 0..1);
                    if let Some(pic) = &dev.picture {
                        pass.set_pipeline(&self.picture_pipe);
                        pass.set_bind_group(1, &pic.group, &[]);
                        pass.draw(0..6, 0..1);
                    }
                }
            }

            pass.set_bind_group(0, &self.globals_bg, &[]);
            draw_overlays(&mut pass, Depth::Scene);
        }

        // Artifact-free Fade transitions: render each partially-transparent device opaquely into
        // an offscreen buffer and composite it over `target` at its `g.screen_fx.z` opacity.
        let primary_fading = draw_primary && primary_opacity < 0.999;
        let any_extra_fading = extra_video_bgs.iter().zip(&extra_opacities).any(|(v, &op)| v.is_some() && op > 0.001 && op < 0.999);
        if primary_fading || any_extra_fading {
            let fade = self.fade.get_or_init(|| self.make_fade());
            let comp_group = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
                label: Some("fade composite"),
                layout: &self.video_layout,
                entries: &[
                    wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&fade.color) },
                    wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                    wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&self.black_view) },
                    wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(&self.black_view) },
                ],
            });
            let (fview, fresolve) = match &fade.msaa {
                Some(m) => (m, Some(&fade.color)),
                None => (&fade.color, None),
            };
            let composite = |enc: &mut wgpu::CommandEncoder, globals_bg: &wgpu::BindGroup| {
                let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some("fade composite"),
                    color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                        view: target,
                        depth_slice: None,
                        resolve_target: None,
                        ops: wgpu::Operations { load: wgpu::LoadOp::Load, store: wgpu::StoreOp::Store },
                    })],
                    depth_stencil_attachment: None,
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
                pass.set_pipeline(&fade.comp_pipe);
                pass.set_bind_group(0, globals_bg, &[]);
                pass.set_bind_group(1, &comp_group, &[]);
                pass.draw(0..3, 0..1);
            };
            if primary_fading {
                {
                    let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                        label: Some("fade primary"),
                        color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                            view: fview,
                            depth_slice: None,
                            resolve_target: fresolve,
                            ops: wgpu::Operations {
                                load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                                store: if fresolve.is_some() { wgpu::StoreOp::Discard } else { wgpu::StoreOp::Store },
                            },
                        })],
                        depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                            view: &fade.depth,
                            depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Discard }),
                            stencil_ops: None,
                        }),
                        timestamp_writes: None,
                        occlusion_query_set: None,
                        multiview_mask: None,
                    });
                    if let Some(l) = lit { pass.set_bind_group(3, &l.group, &[]); }
                    pass.set_bind_group(0, &self.globals_bg, &[]);
                    pass.set_bind_group(1, &video_bg, &[]);
                    let (pb, ps) = match duo_meshes {
                        Some(d) => (&d.body, &d.inner_screen),
                        None => (&self.body, &self.screen),
                    };
                    pass.set_pipeline(phone_pipe);
                    pass.set_vertex_buffer(0, pb.vertices.slice(..));
                    pass.set_index_buffer(pb.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..pb.count, 0, 0..1);
                    pass.set_pipeline(screen_pipe);
                    if let Some((inner, _)) = &duo_screen_bgs {
                        pass.set_bind_group(1, inner, &[]);
                    }
                    pass.set_vertex_buffer(0, ps.vertices.slice(..));
                    pass.set_index_buffer(ps.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..ps.count, 0, 0..1);
                    if let (Some(pic), None) = (&self.picture, duo_meshes) {
                        pass.set_pipeline(&self.picture_pipe);
                        pass.set_bind_group(1, &pic.group, &[]);
                        pass.draw(0..6, 0..1);
                    }
                    if let Some(d) = duo_meshes {
                        pass.set_bind_group(0, &self.outer_globals_bg, &[]);
                        pass.set_bind_group(1, duo_screen_bgs.as_ref().map_or(&video_bg, |b| &b.1), &[]);
                        pass.set_vertex_buffer(0, d.outer_screen.vertices.slice(..));
                        pass.set_index_buffer(d.outer_screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..d.outer_screen.count, 0, 0..1);
                    }
                }
                composite(enc, &self.globals_bg);
            }
            for ((dev, vbg), &op) in self.extra_devices.iter().zip(&extra_video_bgs).zip(&extra_opacities) {
                if let Some(evbg) = vbg.as_ref().filter(|_| op > 0.001 && op < 0.999) {
                    {
                        let mut pass = enc.begin_render_pass(&wgpu::RenderPassDescriptor {
                            label: Some("fade extra"),
                            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                                view: fview,
                                depth_slice: None,
                                resolve_target: fresolve,
                                ops: wgpu::Operations {
                                    load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                                    store: if fresolve.is_some() { wgpu::StoreOp::Discard } else { wgpu::StoreOp::Store },
                                },
                            })],
                            depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment {
                                view: &fade.depth,
                                depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Discard }),
                                stencil_ops: None,
                            }),
                            timestamp_writes: None,
                            occlusion_query_set: None,
                            multiview_mask: None,
                        });
                        if let Some(l) = lit { pass.set_bind_group(3, &l.group, &[]); }
                        pass.set_bind_group(0, &dev.globals_bg, &[]);
                        pass.set_bind_group(1, evbg, &[]);
                        pass.set_pipeline(phone_pipe);
                        pass.set_vertex_buffer(0, dev.body.vertices.slice(..));
                        pass.set_index_buffer(dev.body.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..dev.body.count, 0, 0..1);
                        pass.set_pipeline(screen_pipe);
                        pass.set_vertex_buffer(0, dev.screen.vertices.slice(..));
                        pass.set_index_buffer(dev.screen.indices.slice(..), wgpu::IndexFormat::Uint32);
                        pass.draw_indexed(0..dev.screen.count, 0, 0..1);
                        if let Some(pic) = &dev.picture {
                            pass.set_pipeline(&self.picture_pipe);
                            pass.set_bind_group(1, &pic.group, &[]);
                            pass.draw(0..6, 0..1);
                        }
                    }
                    composite(enc, &dev.globals_bg);
                }
            }
        }
    }

    /// Blocks until the given submission has finished on the GPU.
    pub fn wait(&self, submission: wgpu::SubmissionIndex) {
        let _ = self.device.poll(wgpu::PollType::Wait { submission_index: Some(submission), timeout: None });
    }

    /// Renders one frame with optional extra device screen textures to RGBA8.
    pub fn render_to_rgba_multi(&self, t: f64, input: &wgpu::TextureView, extras: &[Option<&wgpu::TextureView>]) -> Vec<u8> {
        let (w, h) = (self.cfg.width, self.cfg.height);
        let target = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("still multi"),
            size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: self.cfg.output_format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let idx = self.render_multi_duo(t, 0.0, 1, input, None, extras, None, &target.create_view(&Default::default()));
        self.wait(idx);
        self.read_back(&target)
    }

    /// Renders one frame with an optional separate Duo outer screen texture to RGBA8.
    pub fn render_to_rgba_duo(&self, t: f64, input: &wgpu::TextureView, outer_input: Option<&wgpu::TextureView>) -> Vec<u8> {
        let (w, h) = (self.cfg.width, self.cfg.height);
        let target = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("still duo"),
            size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: self.cfg.output_format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
        });
        let idx = self.render_multi_duo(t, 0.0, 1, input, outer_input, &[], None, &target.create_view(&Default::default()));
        self.wait(idx);
        self.read_back(&target)
    }

    /// Renders one frame into an internal texture and returns tightly packed RGBA8 (sRGB) pixels.
    /// For stills, tests and thumbnails; the export path renders straight into host surfaces.
    pub fn render_to_rgba(&self, t: f64, input: &wgpu::TextureView) -> Vec<u8> {
        self.render_to_rgba_blurred(t, 0.0, 1, input)
    }

    /// [`render_to_rgba`](Self::render_to_rgba) with motion blur (see [`render_blurred`](Self::render_blurred)).
    pub fn render_to_rgba_blurred(&self, t: f64, frame_duration: f64, max_samples: u32, input: &wgpu::TextureView) -> Vec<u8> {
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
        self.render_blurred(t, frame_duration, max_samples, input, &target.create_view(&Default::default()));
        self.read_back(&target)
    }

    /// The pixels of an output-sized `target` (made with COPY_SRC), as RGBA8.
    pub fn read_back(&self, target: &wgpu::Texture) -> Vec<u8> {
        let (w, h) = (self.cfg.width, self.cfg.height);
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

/// What the shader needs to know of the device: a laptop's hinge (y, z) and 1; else 1 in the last
/// for a desktop display, -1 for a phone drawn from Apple's own model.
/// A negative third component marks a banded watch and carries the loop centre z.
fn device_flags(d: &mesh::PhoneDims) -> [f32; 4] {
    match d.base {
        Some(b) => [b.hinge.x, b.hinge.y, 1.0, 0.0],
        None if d.model == mesh::DeviceSize::WatchUltra4 && !d.flat => [0.0, 0.0, watch::loop_lug(d).1, 0.0],
        None if d.model.monitor() => [0.0, 0.0, 0.0, 1.0],
        // (Apple's phones, whose lighting was fitted to them; a Galaxy keeps the drawn one's.)
        None if d.measured_phone() && d.model.iphone() => [0.0, 0.0, 0.0, -1.0],
        None => [0.0; 4],
    }
}

/// The part of the video that goes on the screen: `crop` as is for the procedural phone (which
/// takes the video's shape), or narrowed about its centre to a loaded model's screen shape.
fn fit_crop(crop: [f32; 4], aspect: f32, model: Option<&model::DeviceModel>) -> ([f32; 4], f32) {
    let Some(m) = model else { return (crop, aspect) };
    let [x, y, w, h] = crop;
    let target = m.screen_aspect;
    if aspect > target {
        let f = target / aspect;
        ([x + w * (1.0 - f) * 0.5, y, w * f, h], target)
    } else {
        let f = aspect / target;
        ([x, y + h * (1.0 - f) * 0.5, w, h * f], target)
    }
}

fn globals_group(
    device: &wgpu::Device,
    layout: &wgpu::BindGroupLayout,
    globals: &wgpu::Buffer,
    env: &wgpu::TextureView,
    sampler: &wgpu::Sampler,
    occlusion: &wgpu::TextureView,
    chrome: &wgpu::TextureView,
) -> wgpu::BindGroup {
    device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("globals"),
        layout,
        entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: globals.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(env) },
            wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(sampler) },
            wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(occlusion) },
            wgpu::BindGroupEntry { binding: 4, resource: wgpu::BindingResource::TextureView(chrome) },
        ],
    })
}

fn unorm_rgba_texture(device: &wgpu::Device, queue: &wgpu::Queue, width: u32, height: u32, rgba: &[u8]) -> wgpu::Texture {
    device.create_texture_with_data(
        queue,
        &wgpu::TextureDescriptor {
            label: Some("screen chrome"),
            size: wgpu::Extent3d { width: width.max(1), height: height.max(1), depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Rgba8Unorm,
            usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
            view_formats: &[],
        },
        wgpu::util::TextureDataOrder::LayerMajor,
        rgba,
    )
}


/// Uploads a prefiltered environment as an RGBA16F texture with one mip per roughness level.
fn env_texture(device: &wgpu::Device, queue: &wgpu::Queue, env: &envmap::EnvMap) -> wgpu::TextureView {
    let tex = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("environment"),
        size: wgpu::Extent3d { width: envmap::BASE_W, height: envmap::BASE_H, depth_or_array_layers: 1 },
        mip_level_count: envmap::MIPS,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba16Float,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    });
    for (k, level) in env.levels.iter().enumerate() {
        let (w, h) = ((envmap::BASE_W >> k).max(1), (envmap::BASE_H >> k).max(1));
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &tex, mip_level: k as u32, origin: wgpu::Origin3d::ZERO, aspect: wgpu::TextureAspect::All },
            bytemuck::cast_slice(level),
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(w * 8), rows_per_image: Some(h) },
            wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        );
    }
    tex.create_view(&Default::default())
}

/// `upload_mesh` for a mesh whose triangles are already uploaded.
fn upload_vertices(device: &wgpu::Device, vertices: &[mesh::Vertex], triangles: &(wgpu::Buffer, u32), label: &str) -> GpuMesh {
    GpuMesh {
        vertices: device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some(label),
            contents: bytemuck::cast_slice(vertices),
            usage: wgpu::BufferUsages::VERTEX,
        }),
        indices: triangles.0.clone(),
        count: triangles.1,
    }
}

fn upload_mesh(device: &wgpu::Device, m: &mesh::Mesh, label: &str) -> GpuMesh {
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

/// Uploads a device picture with its mip chain (it is often drawn far smaller than its pixels)
/// and binds it, as drawn and mirrored. None when the model has no picture.
fn gpu_picture(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    layout: &wgpu::BindGroupLayout,
    sampler: &wgpu::Sampler,
    m: &model::DeviceModel,
) -> Option<GpuPicture> {
    let pic = m.picture.as_ref()?;
    let levels = mip_chain(pic.width, pic.height, &pic.rgba, false);
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("device picture"),
        size: wgpu::Extent3d { width: pic.width, height: pic.height, depth_or_array_layers: 1 },
        mip_level_count: levels.len() as u32,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8UnormSrgb,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    });
    for (level, (w, h, data)) in levels.iter().enumerate() {
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: level as u32, origin: wgpu::Origin3d::ZERO, aspect: wgpu::TextureAspect::All },
            data,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(w * 4), rows_per_image: Some(*h) },
            wgpu::Extent3d { width: *w, height: *h, depth_or_array_layers: 1 },
        );
    }
    let view = texture.create_view(&Default::default());
    let group = |mirror: f32| {
        // Laid out as `OverlayParams`: the rectangle in `center`, depth and the mirror flag in `half`.
        let params = OverlayParams {
            center: pic.rect,
            half: [pic.z, mirror, 0.0, 0.0],
            fx: [0.0; 4],
            texel: [0.0; 4],
            uv: [0.0; 4],
        };
        let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
            label: Some("device picture params"),
            contents: bytemuck::bytes_of(&params),
            usage: wgpu::BufferUsages::UNIFORM,
        });
        device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("device picture"),
            layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&view) },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(sampler) },
                wgpu::BindGroupEntry { binding: 2, resource: buffer.as_entire_binding() },
            ],
        })
    };
    // The outline: its distances as a texture over its own rectangle.
    let o = &pic.outline;
    let outline = device.create_texture_with_data(
        queue,
        &wgpu::TextureDescriptor {
            label: Some("device picture outline"),
            size: wgpu::Extent3d { width: o.width, height: o.height, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::R16Float,
            usage: wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
        },
        wgpu::util::TextureDataOrder::LayerMajor,
        bytemuck::cast_slice(&o.sd.iter().map(|d| envmap::f16_bits(*d)).collect::<Vec<u16>>()),
    );
    let params = OverlayParams { center: o.rect, half: [0.0; 4], fx: [0.0; 4], texel: [0.0; 4], uv: [0.0; 4] };
    let buffer = device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("device picture outline params"),
        contents: bytemuck::bytes_of(&params),
        usage: wgpu::BufferUsages::UNIFORM,
    });
    let outline_group = device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("device picture outline"),
        layout,
        entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: wgpu::BindingResource::TextureView(&outline.create_view(&Default::default())) },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(sampler) },
            wgpu::BindGroupEntry { binding: 2, resource: buffer.as_entire_binding() },
        ],
    });
    Some(GpuPicture { group: group(0.0), mirror_group: group(1.0), outline_group })
}

/// A picture and its halvings down to 1×1, each a box filter of the one before (premultiplied,
/// so clear pixels don't darken the edges).
fn mip_chain(width: u32, height: u32, rgba: &[u8], light: bool) -> Vec<(u32, u32, Vec<u8>)> {
    // `light`: the colours are averaged as light (as `baked::halved` does), so bright specks keep
    // their brightness far off.
    let linear: [u32; 256] = std::array::from_fn(|c| ((c as f32 / 255.0).powf(2.2) * 4095.0).round() as u32);
    let code: Vec<u8> = if light { (0..=4095).map(|v| ((v as f32 / 4095.0).powf(1.0 / 2.2) * 255.0).round() as u8).collect() } else { Vec::new() };
    let mut levels = vec![(width, height, rgba.to_vec())];
    while let Some((w, h, prev)) = levels.last() {
        if *w == 1 && *h == 1 {
            break;
        }
        let (nw, nh) = ((w / 2).max(1), (h / 2).max(1));
        let mut next = vec![0u8; (nw * nh * 4) as usize];
        for y in 0..nh {
            for x in 0..nw {
                for c in 0..4 {
                    let mut sum = 0u32;
                    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                        let (sx, sy) = ((x * 2 + dx).min(w - 1), (y * 2 + dy).min(h - 1));
                        let v = prev[((sy * w + sx) * 4 + c) as usize];
                        sum += if light && c < 3 { linear[v as usize] } else { v as u32 };
                    }
                    let mean = (sum + 2) / 4;
                    next[((y * nw + x) * 4 + c) as usize] = if light && c < 3 { code[mean as usize] } else { mean as u8 };
                }
            }
        }
        levels.push((nw, nh, next));
    }
    levels
}

/// A texture with its whole chain of smaller copies, each the average of the one above (in
/// linear light when the pixels are sRGB), so fine detail fades out with distance instead of
/// sparkling.
fn mip_texture(device: &wgpu::Device, queue: &wgpu::Queue, width: u32, height: u32, rgba: &[u8], srgb: bool) -> wgpu::Texture {
    let levels = 32 - width.max(height).max(1).leading_zeros();
    let texture = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("hand"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: levels,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: if srgb { wgpu::TextureFormat::Rgba8UnormSrgb } else { wgpu::TextureFormat::Rgba8Unorm },
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    });
    let decode = |v: u8| if srgb { srgb_to_linear(v as f32 / 255.0) } else { v as f32 / 255.0 };
    let encode = |v: f32| {
        let v = if srgb { if v <= 0.0031308 { v * 12.92 } else { 1.055 * v.powf(1.0 / 2.4) - 0.055 } } else { v };
        (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8
    };
    let (mut w, mut h) = (width as usize, height as usize);
    let mut level: Vec<f32> = rgba.chunks_exact(4).flat_map(|p| [decode(p[0]), decode(p[1]), decode(p[2]), p[3] as f32 / 255.0]).collect();
    for mip in 0..levels {
        let bytes: Vec<u8> = level.chunks_exact(4).flat_map(|p| [encode(p[0]), encode(p[1]), encode(p[2]), (p[3].clamp(0.0, 1.0) * 255.0 + 0.5) as u8]).collect();
        queue.write_texture(
            wgpu::TexelCopyTextureInfo { texture: &texture, mip_level: mip, origin: wgpu::Origin3d::ZERO, aspect: wgpu::TextureAspect::All },
            &bytes,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(4 * w as u32), rows_per_image: Some(h as u32) },
            wgpu::Extent3d { width: w as u32, height: h as u32, depth_or_array_layers: 1 },
        );
        let (nw, nh) = ((w / 2).max(1), (h / 2).max(1));
        let mut next = vec![0.0f32; nw * nh * 4];
        for y in 0..nh {
            for x in 0..nw {
                for c in 0..4 {
                    let at = |x: usize, y: usize| level[(y.min(h - 1) * w + x.min(w - 1)) * 4 + c];
                    next[(y * nw + x) * 4 + c] = (at(2 * x, 2 * y) + at(2 * x + 1, 2 * y) + at(2 * x, 2 * y + 1) + at(2 * x + 1, 2 * y + 1)) / 4.0;
                }
            }
        }
        level = next;
        (w, h) = (nw, nh);
    }
    texture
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

/// How far toward the camera a phone may come to stay in front of its stand, of the way there.
const STAND_NEAREST: f32 = 0.7;

/// See `Engine::bake_motion`. `half_h` is half the device's height in world units.
pub fn bake_preset(preset: Preset, st: &Style, half_h: f32, length: f64) -> camera::CameraMove {
    let pose_at = |t: f64| {
        preset.pose_on(
            st.device_size.laptop(),
            (t - st.motion_delay.max(0.0) as f64).max(0.0),
            st.motion_speed as f64,
            st.motion_bounce as f64,
        )
    };
    bake_poses(pose_at, st, half_h, length)
}

/// `bake_preset` for any motion: the pose at each output time.
fn bake_poses(pose_at: impl Fn(f64) -> motion::Pose, st: &Style, half_h: f32, length: f64) -> camera::CameraMove {
    let dh = 2.0 * half_h;
    // A device move turns the device outside the style's own rotation and the preset inside
    // it, so the same turn is the preset's rotation seen through the style's.
    let style_rot = glam::Quat::from_rotation_y(st.device_yaw_deg.to_radians())
        * glam::Quat::from_rotation_x(-st.device_pitch_deg.to_radians())
        * glam::Quat::from_rotation_z(-st.device_roll_deg.to_radians());
    let tilted = !style_rot.abs_diff_eq(glam::Quat::IDENTITY, 1e-5);
    let fps = 60.0;
    let n = (length.max(0.1) * fps).ceil() as usize;
    let mut samples: Vec<camera::PoseSample> = Vec::with_capacity(n + 1);
    for i in 0..=n {
        let t = i as f64 / fps;
        let p = pose_at(t);
        let (mut yaw, mut pitch, mut roll) = (p.yaw, -p.pitch, -p.roll);
        if tilted {
            let r = glam::Quat::from_rotation_y(p.yaw) * glam::Quat::from_rotation_x(p.pitch) * glam::Quat::from_rotation_z(p.roll);
            let (a, b, c) = (style_rot * r * style_rot.inverse()).to_euler(glam::EulerRot::YXZ);
            (yaw, pitch, roll) = (a, -b, -c);
            // Keep angles continuous across the ±180° wrap.
            if let Some(prev) = samples.last() {
                let near = |v: f32, to: f32| v + (((to - v) / std::f32::consts::TAU).round() * std::f32::consts::TAU);
                (yaw, pitch, roll) = (near(yaw, prev.yaw), near(pitch, prev.pitch), near(roll, prev.roll));
            }
        }
        samples.push(camera::PoseSample {
            t, yaw, pitch, roll,
            pan: [p.x / dh, -p.y / dh],
            lens: 50.0 * (p.z / dh).exp(),
        });
    }
    // Stop once it has settled (nothing moves more than a tenth of a degree from then on).
    if let Some(last) = samples.last().copied() {
        let moved = |s: &camera::PoseSample| {
            let d = (s.yaw - last.yaw).abs().max((s.pitch - last.pitch).abs()).max((s.roll - last.roll).abs());
            let o = (s.pan[0] - last.pan[0]).abs().max((s.pan[1] - last.pan[1]).abs()).max(((s.lens / last.lens).ln()).abs());
            d.to_degrees() > 0.1 || o > 0.001
        };
        let settled = samples.iter().rposition(moved).map_or(1, |i| i + 1);
        samples.truncate((settled + 6).min(samples.len()).max(2));
    }
    camera::fit_keys_fewest(&samples, 30)
}

/// Where a ray from `o` along `d` first enters the box `lo..hi`, as a multiple of `d` (0..1 for
/// a segment); None when it misses or the box is behind.
fn ray_box(o: Vec3, d: Vec3, lo: Vec3, hi: Vec3) -> Option<f32> {
    let (mut t0, mut t1) = (0.0f32, f32::MAX);
    for k in 0..3 {
        if d[k].abs() < 1e-9 {
            if o[k] < lo[k] || o[k] > hi[k] {
                return None;
            }
            continue;
        }
        let (a, b) = ((lo[k] - o[k]) / d[k], (hi[k] - o[k]) / d[k]);
        t0 = t0.max(a.min(b));
        t1 = t1.min(a.max(b));
        if t0 > t1 {
            return None;
        }
    }
    Some(t0)
}

