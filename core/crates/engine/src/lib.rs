//! Offscreen wgpu renderer for device-mockup demo videos.
//!
//! The engine never decodes or encodes video. The host hands it an input texture (a video frame)
//! and an output texture, and a time `t`. Rendering is a pure function of `t` and the input frame.

pub mod camera;
pub mod duo;
pub mod envmap;
pub mod frames;
pub mod imac;
mod hardware;
mod keyfont;
pub mod laptop;
pub mod laptop_model;
pub mod measured;
pub mod phone_model;
pub mod monitor;
pub mod monitor_xdr;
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

use bytemuck::{Pod, Zeroable};
use glam::{Mat4, Vec3};
use wgpu::util::DeviceExt;

pub use motion::{Pose, Preset};
pub use palette::Rgb;
pub use plate::{PlateFrame, PlateScreen};
pub use camera::{CameraKey, CameraMove, Ease, MoveKind};
pub use duo::{DuoPose, FoldMarker};
pub use overlay::{Anim, Depth, OverlayLayer, Piece};
pub use stage::{Stage, StageMood};
pub use touch::{TouchPoint, TouchTrack};
pub use transition::{DeviceTransition, TransitionKind};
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
    /// A loaded device in place of the procedural phone (corner radius and Flat don't apply).
    pub device_model: Option<std::sync::Arc<model::DeviceModel>>,
}

/// Look controls that can change while rendering (see [`Engine::set_style`]).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Style {
    /// 0..1, from nearly square to very round corners.
    pub corner_radius: f32,
    /// Share of the frame height the resting phone fills (0.3..2.2; above 1 it's cropped by the
    /// frame, for framings that show part of it). Lower means more padding.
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
    /// The screen alone, with no device around it: a window or a page floating in the scene
    /// (Mac apps, websites). Overrides `flat`, the phone's size and colour, and a loaded model.
    pub screen_only: bool,
    /// How round the screen's corners are when it is shown alone, as a share of its shorter side
    /// (0 square .. 0.5).
    pub screen_corner: f32,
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
    /// How a touch is drawn: 0 a dot with a ring spreading from it, 1 a solid dot, 2 a ring.
    pub ripple_shape: u32,
    /// How strongly touches show, 0..1 (1 = as designed).
    pub ripple_opacity: f32,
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
    /// The colour of the procedural device (a loaded model keeps its own).
    pub device_color: mesh::DeviceColor,
    /// Which phone the procedural device is (a loaded model, a tablet and the flat look ignore it).
    pub device_size: mesh::DeviceSize,
    /// Foldable iPhone Duo posture (Open, Book, Closed, Tabletop, Tent).
    pub duo_pose: DuoPose,
    /// Foldable iPhone Duo hinge opening angle in degrees (0 = closed, 180 = flat open).
    pub duo_fold_deg: f32,
    /// A Realistic laptop opens its lid as it enters, from shut (see `laptop::lid_open_at`).
    pub lid_intro: bool,
    /// The maker's mark on the back of the procedural phone.
    pub device_logo: bool,
    /// The island the recording shows of its own (width, height, middle from the top, as shares
    /// of the screen; zeros: none): the phone's island grows to cover it.
    pub island: [f32; 3],
    /// The studio that lights the device and shows in its reflections (unless an HDR file is set
    /// with [`Engine::set_environment_hdr`]).
    pub studio: envmap::Studio,
    /// Environment light multiplier (1 = as designed).
    pub env_intensity: f32,
    /// Turns the studio around the vertical axis, degrees.
    pub env_yaw_deg: f32,
    /// Tilts the studio up or down, degrees (positive: its lights come from higher).
    pub env_pitch_deg: f32,
    /// The studio's contrast (1 = as designed): above 1 its darks go darker and its lights
    /// brighter, in what lights the device and in the background it shows.
    pub env_contrast: f32,
    /// The studio (or the HDR picture) is seen behind the device, as the camera sees it: turning
    /// the camera swings it round, in place of the background.
    pub env_background: bool,
    /// Shutter as a share of the frame time (0 off, 0.5 = a 180 degree film shutter, 1 = smear).
    /// Only [`Engine::render_blurred`] applies it.
    pub motion_blur: f32,
    /// Lens blur 0 (off) ..1: what is away from the focus distance goes soft, like a real lens.
    pub lens_blur: f32,
    /// Moves the focus from where the camera looks, in device heights (+ further away).
    pub focus_offset: f32,
    /// Glow around bright parts (screens, highlights) 0 (off) ..1.
    pub bloom: f32,
    /// Linear brightness above which things glow (0.5..1.5; 1 = white).
    pub bloom_threshold: f32,
    /// 0 tight .. 1 wide glow.
    pub bloom_spread: f32,
    /// How much the screen lights its surroundings, 0 (off) ..1.
    pub screen_light: f32,
    /// A pattern drawn over the background (not over images or video).
    pub pattern: Pattern,
    /// sRGB colour of the pattern.
    pub pattern_color: [f32; 3],
    /// 0..1.
    pub pattern_opacity: f32,
    /// Spacing between repeats, as a share of the frame height.
    pub pattern_size: f32,
    /// Width of lines and size of dots, as a share of the spacing (0..1).
    pub pattern_weight: f32,
    /// Degrees clockwise.
    pub pattern_rotation_deg: f32,
    /// Background video: softening 0..1 and darkening 0..0.9, so the device stays the subject.
    pub bg_video_blur: f32,
    pub bg_video_dim: f32,
    /// Background image: softening 0..1 and darkening 0..0.9.
    pub bg_image_blur: f32,
    pub bg_image_dim: f32,
    /// Gradient shape (linear, radial, mesh) and angle in degrees (0 = top to bottom).
    pub bg_gradient: GradientKind,
    pub bg_gradient_angle_deg: f32,
    /// Colour blend mode over media backgrounds (image, video, blurred video).
    pub bg_blend: BgBlend,
    /// sRGB tint colour for `bg_blend`, and its strength 0..1.
    pub bg_blend_color: [f32; 3],
    pub bg_blend_opacity: f32,
    /// The background alive: soft colour fields drifting, a light sweeping across, or orbs
    /// floating up (from the background's own colours), at `bg_motion_speed` (1: a cycle about
    /// every 10 s). It loops over `bg_loop` seconds (the host's: the whole video), so a looping
    /// video has no seam.
    pub bg_motion: BgMotion,
    pub bg_motion_speed: f32,
    pub bg_loop: f32,
    /// How strongly the motion shows, 0..2 (1: as designed).
    pub bg_motion_amount: f32,
    /// Fine moving grain, 0 (off) ..1: over the background, or with `grain_whole_frame` over
    /// the whole picture (device and titles too), as film has.
    pub bg_grain: f32,
    pub grain_whole_frame: bool,
    /// Darkening towards the frame's corners over the whole picture (under Front titles),
    /// 0 (off) ..1, and how gradually it sets in, 0 (a tight edge) ..1 (from near the middle).
    pub vignette: f32,
    pub vignette_softness: f32,
    /// How far the background answers the camera, 0 (a flat card) ..1: shifting as a distant
    /// backdrop does when the camera turns or pans, and a little larger as it pushes in.
    pub bg_parallax: f32,
    /// Clay: the whole body in one soft matte colour (the screen still shows the video).
    pub clay: bool,
    /// sRGB colour of the clay.
    pub clay_color: [f32; 3],
    /// Scroll a long screenshot inside the screen: the host's switch (it sets the rest).
    pub scroll_screen: bool,
    /// How far the screen's window travels down the picture, as a share of its height (0: none).
    pub scroll_travel: f32,
    /// When the scroll starts and how long it takes (output seconds).
    pub scroll_start: f32,
    pub scroll_duration: f32,
    /// The shadow falls on a floor under the device instead of a wall behind it.
    pub shadow_below: bool,
    /// How far behind (or under) the device the shadow falls, as a multiple of the usual (0.3..3).
    pub shadow_distance: f32,
    /// The shadow in a colour of its own (sRGB, `shadow_tint`) instead of a darkened background
    /// colour. A bright tint on a dark background reads as a glow.
    pub shadow_tinted: bool,
    pub shadow_tint: [f32; 3],
    /// A soft glow of light round the device, behind it (0 none .. 1 strong), in `glow_color`
    /// (sRGB): a halo hugging its outline wherever it is, apart from the light and the shadow.
    pub glow: f32,
    pub glow_color: [f32; 3],
    /// The scene's camera, on top of the motion and the timeline's camera moves: orbit around
    /// the device (degrees), look aside (device heights, x right, y down), distance (a multiple)
    /// and lens (a multiple of the usual focal length: longer flattens, shorter widens).
    pub camera_yaw_deg: f32,
    pub camera_pitch_deg: f32,
    pub camera_pan_x: f32,
    pub camera_pan_y: f32,
    pub camera_distance: f32,
    pub camera_lens: f32,
    /// Procedural 3D architectural desk stage surrounding the device (`Stage::None`: studio backdrop).
    pub stage: stage::Stage,
    /// Show studio accessories on the 3D desk (master switch; individual groups controlled by `stage_prop_mask`).
    pub stage_props: bool,
    /// Bitmask of individual studio prop groups (`stage::PROP_PERIPHERALS | PROP_LAMP | PROP_PLANT | PROP_WALL_ART`).
    pub stage_prop_mask: u32,
    /// Time-of-day / lighting mood override on any 3D desk (`Auto`, `Daylight`, `GoldenHour`, `Night`).
    pub stage_mood: stage::StageMood,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Pattern {
    None,
    Dots,
    Grid,
    Lines,
    Checks,
    Diagonal,
    Waves,
}

/// How a gradient background is shaped (see `Style::bg_gradient`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GradientKind {
    Linear,
    Radial,
    Mesh,
}

impl GradientKind {
    fn code(self) -> f32 {
        match self {
            GradientKind::Linear => 0.0,
            GradientKind::Radial => 1.0,
            GradientKind::Mesh => 2.0,
        }
    }
}

/// How a colour tint is blended over a media background (image, video or blurred video).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BgBlend {
    None,
    Multiply,
    Screen,
    Overlay,
    SoftLight,
    Color,
}

impl BgBlend {
    fn code(self) -> f32 {
        match self {
            BgBlend::None => 0.0,
            BgBlend::Multiply => 1.0,
            BgBlend::Screen => 2.0,
            BgBlend::Overlay => 3.0,
            BgBlend::SoftLight => 4.0,
            BgBlend::Color => 5.0,
        }
    }
}

/// How a background moves (see `Style::bg_motion`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BgMotion {
    None,
    /// Soft colour fields drifting and blending, like a slow aurora.
    Aurora,
    /// A soft band of light sweeping across, resting between passes.
    Sweep,
    /// Out-of-focus orbs floating up, nearer ones larger and faster.
    Orbs,
    /// Soft folds of satin rolling across, lit along their crests.
    Silk,
    /// Slow liquid marbling of the background's colours, folding into itself.
    Flow,
    /// Soft beams of light fanning down from above, slowly shifting.
    Rays,
    /// A glowing grid floor running to a horizon, gliding towards the camera.
    Horizon,
}

impl BgMotion {
    fn code(self) -> f32 {
        match self {
            BgMotion::None => 0.0,
            BgMotion::Aurora => 1.0,
            BgMotion::Sweep => 2.0,
            BgMotion::Orbs => 3.0,
            BgMotion::Silk => 4.0,
            BgMotion::Flow => 5.0,
            BgMotion::Rays => 6.0,
            BgMotion::Horizon => 7.0,
        }
    }
}

impl Pattern {
    fn code(self) -> f32 {
        match self {
            Pattern::None => 0.0,
            Pattern::Dots => 1.0,
            Pattern::Grid => 2.0,
            Pattern::Lines => 3.0,
            Pattern::Checks => 4.0,
            Pattern::Diagonal => 5.0,
            Pattern::Waves => 6.0,
        }
    }
}

impl Default for Style {
    fn default() -> Self {
        Style {
            corner_radius: 0.65,
            device_scale: 0.78,
            shadow_softness: 0.5,
            shadow_opacity: 0.75,
            light_angle_deg: -35.0,
            reflection: 0.0,
            flat: false,
            screen_only: false,
            screen_corner: 0.02,
            motion_speed: 1.0,
            motion_bounce: 0.5,
            ripple_size: 0.4,
            ripple_color: [1.0, 1.0, 1.0],
            ripple_auto_color: true,
            ripple_shape: 0,
            ripple_opacity: 1.0,
            hide_indicators: false,
            auto_zoom: 0.0,
            zoom_hold: 1.0,
            motion_delay: 0.0,
            device_x: 0.0,
            device_y: 0.0,
            device_yaw_deg: 0.0,
            device_pitch_deg: 0.0,
            device_roll_deg: 0.0,
            device_color: mesh::DeviceColor::Silver,
            device_size: mesh::DeviceSize::Pro,
            duo_pose: DuoPose::Open,
            duo_fold_deg: 180.0,
            lid_intro: true,
            device_logo: true,
            island: [0.0; 3],
            studio: envmap::Studio::Soft,
            env_intensity: 1.0,
            env_yaw_deg: 0.0,
            env_pitch_deg: 0.0,
            env_contrast: 1.0,
            env_background: false,
            motion_blur: 0.5,
            lens_blur: 0.0,
            focus_offset: 0.0,
            bloom: 0.0,
            bloom_threshold: 0.85,
            bloom_spread: 0.5,
            screen_light: 0.0,
            pattern: Pattern::None,
            pattern_color: [1.0, 1.0, 1.0],
            pattern_opacity: 0.12,
            pattern_size: 0.04,
            pattern_weight: 0.18,
            pattern_rotation_deg: 0.0,
            bg_video_blur: 0.25,
            bg_video_dim: 0.2,
            bg_image_blur: 0.0,
            bg_image_dim: 0.0,
            bg_gradient: GradientKind::Linear,
            bg_gradient_angle_deg: 10.0,
            bg_blend: BgBlend::None,
            bg_blend_color: [0.36, 0.42, 0.98],
            bg_blend_opacity: 0.45,
            bg_motion: BgMotion::None,
            bg_motion_speed: 1.0,
            bg_loop: 0.0,
            bg_motion_amount: 1.0,
            bg_grain: 0.0,
            grain_whole_frame: false,
            vignette: 0.0,
            vignette_softness: 0.5,
            bg_parallax: 0.0,
            clay: false,
            clay_color: [0.93, 0.93, 0.92],
            scroll_screen: true,
            scroll_travel: 0.0,
            scroll_start: 0.0,
            scroll_duration: 0.0,
            shadow_below: false,
            shadow_distance: 1.0,
            shadow_tinted: false,
            shadow_tint: [0.0, 0.0, 0.0],
            glow: 0.0,
            glow_color: [1.0, 0.62, 0.25],
            camera_yaw_deg: 0.0,
            camera_pitch_deg: 0.0,
            camera_pan_x: 0.0,
            camera_pan_y: 0.0,
            camera_distance: 1.0,
            camera_lens: 1.0,
            stage: stage::Stage::None,
            stage_props: true,
            stage_prop_mask: stage::PROP_ALL,
            stage_mood: stage::StageMood::Auto,
        }
    }
}

impl Style {
    fn corner_r(&self) -> f32 {
        0.05 + 0.2 * self.corner_radius.clamp(0.0, 1.0)
    }

    /// The procedural device's shape for a screen of `screen_aspect`.
    fn dims(&self, screen_aspect: f32) -> mesh::PhoneDims {
        if self.screen_only {
            mesh::PhoneDims::bare(screen_aspect, self.screen_corner)
        } else if self.device_size == mesh::DeviceSize::Duo {
            let st = duo::state_at(self.duo_pose, self.duo_fold_deg, &[], 0.0);
            duo::dims(&st, self.flat)
        } else {
            mesh::PhoneDims::for_device(screen_aspect, self.corner_r(), self.flat, self.device_size)
        }
    }

    /// Matte shading for the body: the flat look, and the screen shown alone.
    fn matte(&self) -> bool {
        self.flat || self.screen_only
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
    /// Nothing: the output keeps alpha (device, shadow and titles over a clear background).
    Transparent,
    /// A video playing behind the scene: the host passes its frame with each render
    /// ([`Engine::render_with_background`]).
    Video,
}

impl Background {
    fn mode(&self) -> f32 {
        match self {
            Background::Solid => 0.0,
            Background::Gradient => 1.0,
            Background::Image { .. } => 2.0,
            Background::BlurredVideo => 3.0,
            Background::Transparent => 4.0,
            Background::Video => 5.0,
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
            device_model: None,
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
    /// intensity, yaw (radians), roll from the light angle (radians), background tint share
    env: [f32; 4],
    inv_view_proj: [[f32; 4]; 4],
    inv_model: [[f32; 4]; 4],
    /// largest lens blur radius (px), focus distance, screen plane z (device space), unused
    dof: [f32; 4],
    /// amount, threshold, unused, screen light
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
    /// 3D stage: kind (0 none, 1 concrete, 2 walnut, 3 oak, 4 obsidian), wall_z, has_mat, unused
    stage: [f32; 4],
    /// Orthographic light-space view-projection matrix for the 2048x2048 3D PCF shadow map.
    light_vp: [[f32; 4]; 4],
}

struct GpuMesh {
    vertices: wgpu::Buffer,
    indices: wgpu::Buffer,
    count: u32,
}

/// A mid-clip rotation of a device (e.g. portrait to landscape) at output time `at`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RotationMarker {
    /// Output seconds (from trim start) when the turn begins.
    pub at: f64,
    /// Target clockwise roll angle in degrees (typically 0, 90, -90, 180).
    pub angle_deg: f32,
    /// Length of the smooth transition in seconds.
    pub duration: f64,
    /// When true, also counter-rotates the screen texture's quarter turns once past the turn's
    /// midpoint (for recordings whose content stays upright while the frame turns).
    pub rotate_content: bool,
}

/// Evaluates rotation markers at time `t`, returning `(roll_radians, extra_quarter_turns)`.
pub fn rotation_at(markers: &[RotationMarker], t: f64) -> (f32, u32) {
    if markers.is_empty() {
        return (0.0, 0);
    }
    let mut sorted: Vec<RotationMarker> = markers.to_vec();
    sorted.sort_by(|a, b| a.at.total_cmp(&b.at));
    let mut prev_deg = 0.0f32;
    let mut turns: u32 = 0;
    let turns_for = |deg: f32| -> u32 { (-(deg / 90.0).round() as i32).rem_euclid(4) as u32 };
    for m in sorted {
        if t <= m.at {
            return (prev_deg.to_radians(), turns);
        }
        let dur = m.duration.max(0.05);
        if t < m.at + dur {
            let u = ((t - m.at) / dur).clamp(0.0, 1.0);
            // Smooth damped spring response normalized so f(0) = 0 and f(1) = 1.
            let raw = motion::spring(u * 1.15, 7.2, 0.86);
            let norm = motion::spring(1.15, 7.2, 0.86).max(1e-5);
            let k = (raw / norm) as f32;
            let deg = prev_deg + (m.angle_deg - prev_deg) * k;
            let active_turns = if u >= 0.5 {
                if m.rotate_content { turns_for(m.angle_deg) } else { 0 }
            } else {
                turns
            };
            return (deg.to_radians(), active_turns);
        }
        prev_deg = m.angle_deg;
        turns = if m.rotate_content { turns_for(m.angle_deg) } else { 0 };
    }
    (prev_deg.to_radians(), turns)
}

/// World-space offset and scale for the primary device in a multi-device scene.
/// At default `(0, 0, 0, 1)`, single-device framing behaves identically to before.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PrimaryPlacement {
    pub pos_x: f32,
    pub pos_y: f32,
    pub pos_z: f32,
    pub scale: f32,
}

impl Default for PrimaryPlacement {
    fn default() -> Self {
        Self { pos_x: 0.0, pos_y: 0.0, pos_z: 0.0, scale: 1.0 }
    }
}

impl PrimaryPlacement {
    fn is_identity(&self) -> bool {
        self.pos_x.abs() < 1e-5 && self.pos_y.abs() < 1e-5 && self.pos_z.abs() < 1e-5 && (self.scale - 1.0).abs() < 1e-5
    }
}

/// A face cam: an extra track's video drawn flat in a bubble over everything (the cards too),
/// pinned to the frame, unmoved by the camera, rather than on a device in the scene.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FaceCam {
    /// Its centre (fractions of the frame, y down) and diameter (a fraction of its height).
    pub x: f32,
    pub y: f32,
    pub size: f32,
    /// A rounded square rather than a circle.
    pub rounded: bool,
    /// The ring round it (sRGB) and its width (a fraction of the diameter; 0: none).
    pub ring: [f32; 3],
    pub ring_width: f32,
}

/// Configuration for an additional 3D device composited in the same scene.
#[derive(Clone, Debug)]
pub struct ExtraDeviceConfig {
    pub screen_aspect: f32,
    pub input_quarter_turns: u32,
    pub crop: [f32; 4],
    /// Active output time span `[start, end)` (seconds from trim start).
    pub start: f64,
    pub end: f64,
    /// Placement in device heights (x right, y down, z toward camera).
    pub pos_x: f32,
    pub pos_y: f32,
    pub pos_z: f32,
    pub scale: f32,
    pub yaw_deg: f32,
    pub pitch_deg: f32,
    pub roll_deg: f32,
    pub device_model: Option<std::sync::Arc<model::DeviceModel>>,
    pub device_color: mesh::DeviceColor,
    pub device_size: mesh::DeviceSize,
    pub device_logo: bool,
    pub flat: bool,
    /// The screen alone, with corners `screen_corner` (see [`Style::screen_only`]).
    pub screen_only: bool,
    pub screen_corner: f32,
    pub clay: bool,
    pub clay_color: [f32; 3],
    pub corner_radius: f32,
    /// When true, moves rigidly with the primary device's motion, transitions, and device moves.
    pub linked: bool,
    pub preset: Preset,
    pub motion_speed: f32,
    pub motion_bounce: f32,
    pub enter: Option<TransitionKind>,
    pub leave: Option<TransitionKind>,
    pub rotation_markers: Vec<RotationMarker>,
    pub censors: Vec<Censor>,
    pub touches: Vec<TouchTrack>,
    pub touch_offset: f64,
    pub indicator_radius: f32,
    pub ripple_size: f32,
    pub ripple_color: [f32; 3],
    pub ripple_auto_color: bool,
    pub hide_indicators: bool,
    pub device_moves: Vec<CameraMove>,
    /// Drawn as a face cam rather than a device (see `FaceCam`).
    pub face_cam: Option<FaceCam>,
    /// When its motion counts from (its start when None): a clip that follows another on the
    /// same device keeps the device's motion going rather than starting it again.
    pub motion_start: Option<f64>,
}

impl ExtraDeviceConfig {
    fn corner_r(&self) -> f32 {
        0.05 + 0.2 * self.corner_radius.clamp(0.0, 1.0)
    }

    fn dims(&self, screen_aspect: f32) -> mesh::PhoneDims {
        if self.screen_only {
            mesh::PhoneDims::bare(screen_aspect, self.screen_corner)
        } else if self.device_size == mesh::DeviceSize::Duo {
            let st = duo::state_at(DuoPose::Open, 180.0, &[], 0.0);
            duo::dims(&st, self.flat)
        } else {
            mesh::PhoneDims::for_device(screen_aspect, self.corner_r(), self.flat, self.device_size)
        }
    }

    fn is_active(&self, t: f64) -> bool {
        let end = self.end.max(self.start + 0.01);
        t >= self.start - 1e-4 && t <= end + 1e-4
    }

    fn transitions(&self) -> Vec<DeviceTransition> {
        let mut out = Vec::new();
        if let Some(kind) = self.enter {
            // An entrance is the arriving half of a transition centred at `start`.
            out.push(DeviceTransition { at: self.start, kind, duration: 1.2 });
        }
        if let Some(kind) = self.leave {
            out.push(DeviceTransition { at: self.end, kind, duration: 1.2 });
        }
        out
    }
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
    key: (i32, [i32; 4], i32, i32, mesh::DeviceColor, bool, bool),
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
    stage_mesh: GpuMesh,
    stage_mesh_key: (bool, stage::PropLayout, u32, i32, Option<stage::CompanionStand>),
    phone_pipe: wgpu::RenderPipeline,
    screen_pipe: wgpu::RenderPipeline,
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

struct MotionBlur {
    /// Running weighted sums of sub-frames: the scene and the Front layer (both linear).
    accum: wgpu::TextureView,
    front_accum: wgpu::TextureView,
    accum_pipe: wgpu::RenderPipeline,
}

struct Dof {
    /// Per pixel: blur radius (px) and distance from the camera.
    coc: wgpu::TextureView,
    out: wgpu::TextureView,
    coc_pipe: wgpu::RenderPipeline,
    /// The scene's depth buffer, as `coc_pipe` reads it.
    depth_group: wgpu::BindGroup,
    dof_pipe: wgpu::RenderPipeline,
}

struct Bloom {
    /// Half resolution and down; level 0 ends up holding the whole glow.
    levels: Vec<wgpu::TextureView>,
    prefilter_pipe: wgpu::RenderPipeline,
    down_pipe: wgpu::RenderPipeline,
    up_pipe: wgpu::RenderPipeline,
}

/// The scene renders linear, in float, so highlights above white survive for bloom.
const LINEAR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;

/// Adds the source scaled by the blend constant.
const ADD_WEIGHTED: wgpu::BlendState = wgpu::BlendState {
    color: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::Constant, dst_factor: wgpu::BlendFactor::One, operation: wgpu::BlendOperation::Add },
    alpha: wgpu::BlendComponent { src_factor: wgpu::BlendFactor::Constant, dst_factor: wgpu::BlendFactor::One, operation: wgpu::BlendOperation::Add },
};

#[allow(clippy::too_many_arguments)]
fn fullscreen_pipeline(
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

/// A rectangle of the video blurred out for a span of video time.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Censor {
    /// x, y, width, height in displayed-video coordinates (0..1, y down).
    pub rect: [f32; 4],
    /// Video seconds (the same clock as touches).
    pub start: f64,
    pub end: f64,
}

/// Highlights drawn on the screen at once. Keep in step with `highlight` in scene.wgsl.
pub const MAX_HIGHLIGHTS: usize = 2;

/// A control picked out on the main device's screen: an outline drawn round it on the screen
/// itself (so it's in perspective and moves with the device), and optionally the rest of the
/// screen dimmed, a spotlight. It settles onto the control from a little wider as it fades in.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Highlight {
    /// x, y, width, height in displayed-video coordinates (0..1, y down).
    pub rect: [f32; 4],
    /// Output seconds.
    pub start: f64,
    pub end: f64,
    /// The outline's colour (sRGB) and width, in screen heights (0: none).
    pub color: [f32; 3],
    pub width: f32,
    /// Room left round the control and the outline's corner radius, in screen heights.
    pub pad: f32,
    pub radius: f32,
    /// How far the rest of the screen dims (0: not at all, 1: to black).
    pub dim: f32,
}

impl Highlight {
    /// Its opacity and the extra room it settles in from at output time `t`; None while it's off.
    pub fn state_at(&self, t: f64) -> Option<(f32, f32)> {
        if !(t >= self.start && t < self.end) {
            return None;
        }
        let ease = |p: f64| 1.0 - (1.0 - p.clamp(0.0, 1.0)).powi(3);
        let arrive = ease((t - self.start) / 0.35);
        let leave = ease((self.end - t) / 0.3);
        let opacity = arrive.min(leave) as f32;
        (opacity > 0.001).then_some((opacity, (1.0 - arrive as f32) * 0.03))
    }
}
/// Gap between the resting device's bottom edge and the reflective floor.
const FLOOR_GAP: f32 = 0.05;
/// How much longer a laptop's lens is than a phone's (see `globals_at`).
const LAPTOP_LENS: f32 = 1.7;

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
            source: wgpu::ShaderSource::Wgsl(include_str!("scene.wgsl").into()),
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
            ],
        });
        let occlusion = Occlusion::new(&device, &globals_layout, cfg.width, cfg.height);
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
        let globals_bg = globals_group(&device, &globals_layout, &globals, &env_view, &env_sampler, &occlusion.light);
        let outer_globals_bg = globals_group(&device, &globals_layout, &outer_globals, &env_view, &env_sampler, &occlusion.light);
        // For the passes that make the occlusion: the same, with nothing occluded.
        let unoccluded_bg = globals_group(&device, &globals_layout, &globals, &env_view, &env_sampler, &occlusion.white);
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
        let stage_mesh_key = (cfg.style.stage.has_mat(), init_props, cfg.style.stage_prop_mask, 0, None);
        let stage_mesh = upload_mesh(&device, &stage::build(stage_mesh_key.0, stage_mesh_key.1, stage_mesh_key.2, 0.0, None), "stage");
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
                upload_mesh(&device, &mesh::phone_body_island(&dims, cfg.style.device_color, cfg.style.device_logo, cfg.style.island), "body"),
                upload_mesh(&device, &mesh::phone_screen(&dims), "screen"),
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
            stage_mesh,
            stage_mesh_key,
            phone_pipe,
            screen_pipe,
            body,
            screen,
            msaa_view,
            depth_view,
            bg_view,
            bg_aspect,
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
            || style.device_size != self.cfg.style.device_size
            || style.duo_pose != self.cfg.style.duo_pose
            || (style.duo_fold_deg - self.cfg.style.duo_fold_deg).abs() > 1e-3
            || style.device_logo != self.cfg.style.device_logo
            || style.island != self.cfg.style.island;
        let studio_changed = style.studio != self.env_studio;
        self.cfg.style = style;
        if changed && self.cfg.device_model.is_none() {
            self.dims = self.compute_duo_framing_dims();
            if !self.is_duo() {
                self.body = upload_mesh(&self.device, &mesh::phone_body_island(&self.dims, style.device_color, style.device_logo, style.island), "body");
                self.screen = upload_mesh(&self.device, &mesh::phone_screen(&self.dims), "screen");
            }
            if let Ok(mut guard) = self.duo_gpu.lock() {
                *guard = None;
            }
        }
        if studio_changed && self.env_custom.is_none() {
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
            return stage::PropLayout::Laptop;
        }
        let quarter = (cfg.style.device_roll_deg / 90.0).round() as i32;
        let upright = quarter.rem_euclid(2) == 0;
        let is_phone = !dims.flat
            && !cfg.style.screen_only
            && !matches!(dims.model, mesh::DeviceSize::Duo | mesh::DeviceSize::Watch | mesh::DeviceSize::WatchUltra)
            && cfg.screen_aspect < 0.85
            && upright;
        if is_phone {
            return stage::PropLayout::PhoneStand;
        }
        stage::PropLayout::None
    }

    fn prop_layout(&self) -> stage::PropLayout {
        Self::prop_layout_for(&self.cfg, &self.dims)
    }

    fn stage_floor_y(&self) -> f32 {
        let phone_stand = self.stage_active()
            && self.prop_layout() == stage::PropLayout::PhoneStand
            && (self.cfg.style.stage_prop_mask & stage::PROP_PERIPHERALS) != 0;
        let floor_gap = 0.002 + if phone_stand { stage::MAGSAFE_LIFT } else { 0.0 };
        self.dims.base.map_or(self.dims.centre_y - (self.dims.half_h + floor_gap), |b| b.front_bottom().x - 0.002)
    }

    fn companion_stand(&self) -> Option<stage::CompanionStand> {
        if !self.stage_active() || !self.cfg.style.stage_props || (self.cfg.style.stage_prop_mask & stage::PROP_PERIPHERALS) == 0 {
            return None;
        }
        let dh = 2.0 * self.dims.half_h;
        let floor_y = self.stage_floor_y();
        for dev in &self.extra_devices {
            if dev.cfg.face_cam.is_some() {
                continue;
            }
            let is_portrait_phone = !dev.dims.flat
                && !dev.cfg.screen_only
                && dev.dims.base.is_none()
                && !dev.dims.model.monitor()
                && !matches!(dev.dims.model, mesh::DeviceSize::Duo | mesh::DeviceSize::Watch | mesh::DeviceSize::WatchUltra)
                && dev.screen_aspect < 0.85;
            if is_portrait_phone {
                let x = dev.cfg.pos_x * dh;
                let z = dev.cfg.pos_z * dh;
                let world_y = -dev.cfg.pos_y * dh;
                let puck_y = (world_y - floor_y).max(0.35);
                return Some(stage::CompanionStand::new(x, z, puck_y, dev.cfg.yaw_deg, dev.cfg.scale.clamp(0.35, 1.4)));
            }
        }
        None
    }

    fn sync_stage_mesh(&mut self) {
        let dh = 2.0 * self.dims.half_h;
        let primary_x = self.primary_placement.pos_x * dh;
        let primary_x_milli = (primary_x * 1000.0).round() as i32;
        let companion = self.companion_stand();
        let key = (self.cfg.style.stage.has_mat(), self.prop_layout(), self.cfg.style.stage_prop_mask, primary_x_milli, companion);
        if key != self.stage_mesh_key {
            self.stage_mesh = upload_mesh(&self.device, &stage::build(key.0, key.1, key.2, primary_x, key.4), "stage");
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
        laptop::lid_open_with(&self.fold_markers, base.rest_deg(), t, |t| {
            if !st.lid_intro {
                return 1.0;
            }
            laptop::lid_open_at((t - st.motion_delay.max(0.0) as f64).max(0.0) * st.motion_speed.clamp(0.25, 4.0) as f64)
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
    pub fn set_outer_screen_info(&mut self, screen_aspect: f32, input_quarter_turns: u32) {
        self.outer_screen_aspect = screen_aspect.max(0.1);
        self.outer_input_quarter_turns = input_quarter_turns % 4;
    }

    /// Rebuilds the cached Duo GPU meshes if the fold angle, pose orientation or look changed.
    fn sync_duo_meshes(&self, t: f64) {
        if !self.is_duo() {
            return;
        }
        let st = duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
        let q = st.pose_rot;
        let key = (
            (st.fold_deg * 20.0).round() as i32,
            [(q.x * 1000.0).round() as i32, (q.y * 1000.0).round() as i32, (q.z * 1000.0).round() as i32, (q.w * 1000.0).round() as i32],
            (st.inner_rotation * 10000.0).round() as i32,
            (st.outer_rotation * 10000.0).round() as i32,
            self.cfg.style.device_color,
            self.cfg.style.device_logo,
            self.cfg.style.flat,
        );
        let mut guard = self.duo_gpu.lock().unwrap_or_else(|e| e.into_inner());
        if guard.as_ref().is_some_and(|g| g.key == key) {
            return;
        }
        let body = upload_mesh(&self.device, &duo::body(&st, self.cfg.style.device_color, self.cfg.style.device_logo, self.cfg.style.flat), "duo body");
        let inner_screen = upload_mesh(&self.device, &duo::inner_screen(&st), "duo inner screen");
        let outer_screen = upload_mesh(&self.device, &duo::outer_screen(&st), "duo outer screen");
        *guard = Some(DuoGpuMeshes { key, body, inner_screen, outer_screen });
    }

    /// Lights the scene with a loaded HDR environment instead of a studio (None: back to the
    /// style's studio).
    pub fn set_environment_hdr(&mut self, env: Option<std::sync::Arc<envmap::EnvMap>>) {
        match &env {
            Some(e) => self.bind_env(e),
            None => {
                self.env_studio = self.cfg.style.studio;
                self.bind_env(&envmap::studio(self.cfg.style.studio));
            }
        }
        self.env_custom = env;
    }

    fn bind_env(&mut self, env: &envmap::EnvMap) {
        let view = env_texture(&self.device, &self.queue, env);
        let light = &self.occlusion.light;
        self.globals_bg = globals_group(&self.device, &self.globals_layout, &self.globals, &view, &self.env_sampler, light);
        self.outer_globals_bg = globals_group(&self.device, &self.globals_layout, &self.outer_globals, &view, &self.env_sampler, light);
        for dev in &mut self.extra_devices {
            dev.globals_bg = globals_group(&self.device, &self.globals_layout, &dev.globals, &view, &self.env_sampler, light);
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
                self.body = upload_mesh(&self.device, &mesh::phone_body_island(&self.dims, style.device_color, style.device_logo, style.island), "body");
                self.screen = upload_mesh(&self.device, &mesh::phone_screen(&self.dims), "screen");
            }
        }
        self.picture = model.as_deref().and_then(|m| gpu_picture(&self.device, &self.queue, &self.overlay_layout, &self.picture_sampler, m));
        self.cfg.device_model = model;
        self.sync_stage_mesh();
    }

    /// Sets the touches to draw ripples for (and zoom towards). Track times are seconds of the
    /// input video; `offset` is the input time at output time 0 (the trim start).
    pub fn set_touches(&mut self, tracks: Vec<TouchTrack>, offset: f64, indicator_radius: f32) {
        self.touches = tracks.into_iter().filter(|t| !t.points.is_empty()).collect();
        self.touch_offset = offset;
        self.indicator_radius = indicator_radius;
    }

    /// Sets the pointer to draw along `path` (input-video seconds, normalized display coordinates
    /// of its tip), `height` screen heights tall; None or 0 draws none.
    pub fn set_pointer(&mut self, path: Option<TouchTrack>, height: f32) {
        self.pointer = path.filter(|p| !p.points.is_empty());
        self.pointer_height = height.max(0.0);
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
        let [cx, cy, cw, ch] = self.cfg.crop;
        ((0.0..=1.0).contains(&u) && (0.0..=1.0).contains(&v)).then_some([cx + u * cw, cy + v * ch])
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
        let (u, v) = ((x - cx) / cw.max(1e-3), (y - cy) / ch.max(1e-3));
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

    fn shadow_planes(&self) -> (f32, f32) {
        let k = self.cfg.style.shadow_distance.clamp(0.3, 3.0);
        // The floor goes under the device as it stands (on its side, its width is its height).
        let (_, fit_h) = self.fit_halves();
        if let Some(b) = self.dims.base {
            // A laptop stands on its base: the floor is at its lowest edge.
            return (SHADOW_PLANE_Z * k, b.front_bottom().x - 0.002);
        }
        if self.stage_active() {
            // On a 3D desk stage the shadow lies directly on the tabletop (dropped by MAGSAFE_LIFT
            // when a portrait phone is cradled on the MagSafe desk stand).
            let lift = if self.prop_layout() == stage::PropLayout::PhoneStand { stage::MAGSAFE_LIFT } else { 0.0 };
            return (SHADOW_PLANE_Z * k, self.fit_centre_y() - fit_h - lift - 0.001);
        }
        (SHADOW_PLANE_Z * k, self.fit_centre_y() - (fit_h + (FLOOR_GAP + 0.12) * k))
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
                        let b = upload_mesh(&self.device, &mesh::phone_body(&d, cfg.device_color, cfg.device_logo), "extra body");
                        let s = upload_mesh(&self.device, &mesh::phone_screen(&d), "extra screen");
                        (d, b, s)
                    }
                };
                let globals = self.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some(&format!("extra globals {idx}")),
                    size: std::mem::size_of::<Globals>() as u64,
                    usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
                    mapped_at_creation: false,
                });
                let globals_bg = globals_group(&self.device, &self.globals_layout, &globals, &self.env_view, &self.env_sampler, &self.occlusion.light);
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
        if matches!(self.dims.model, mesh::DeviceSize::Watch | mesh::DeviceSize::WatchUltra) {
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
        bake_preset(self.cfg.preset, &self.cfg.style, self.dims.half_h, length)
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
        let pose = self.cfg.preset.pose_on(
            self.cfg.style.device_size.laptop(),
            (t - self.cfg.style.motion_delay.max(0.0) as f64).max(0.0),
            self.cfg.style.motion_speed as f64,
            self.cfg.style.motion_bounce as f64,
        );
        let st = &self.cfg.style;
        // Transitions at cuts move the device by frame sizes at the resting distance.
        let tp = transition::pose_at(&self.transitions, t);
        let (frame_h, frame_w) = (2.0 * rest_dist * tan_half, 2.0 * rest_dist * tan_half * aspect);
        // Device moves: the camera's keyframe maths, read as the device's own pose.
        let dm = camera::offset_at(&self.device_moves, t);
        let dh = 2.0 * self.dims.half_h;
        let (dm_x, dm_y, dm_z) = (dm.pan[0] * dh, -dm.pan[1] * dh, dm.lens.max(1e-3).ln() * dh);
        let dm_scale = (1.0 / dm.dist_scale.max(0.05)).clamp(0.05, 20.0);
        // Keep forward preset pushes from clipping into the camera at large device scales.
        let pose_z = if pose.z > 0.0 {
            let ref_dist = self.dims.half_h / 0.78 / tan_half;
            pose.z * (rest_dist / ref_dist).min(1.0)
        } else {
            pose.z
        };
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
            pose_z + tp.z * rest_dist + dm_z,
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
            group_mat * local_offset * style_rot * Mat4::from_rotation_z(-rot_z)
        };
        let video_t = t + self.touch_offset;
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
        let phone_stand = stage_on
            && self.prop_layout() == stage::PropLayout::PhoneStand
            && (st.stage_prop_mask & stage::PROP_PERIPHERALS) != 0;
        let floor_gap = if stage_on { 0.002 + if phone_stand { stage::MAGSAFE_LIFT } else { 0.0 } } else { FLOOR_GAP };
        let depth_shadow = if self.cfg.style.shadow_below || self.dims.base.is_some() || stage_on {
            (1.0 - model.w_axis.y.abs() / (0.6 * self.dims.half_h)).clamp(0.0, 1.0)
        } else {
            ((device_z - shadow_z) / 0.65).clamp(0.0, 1.0)
        };
        let floor_y = if self.is_duo() {
            duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t).min_y - floor_gap
        } else {
            self.dims.base.map_or(self.dims.centre_y - (self.dims.half_h + floor_gap), |b| b.front_bottom().x - 0.002)
        };
        let stage_model = if let Some(b) = self.dims.base {
            // Seat the desk flush against the laptop's resting base plane.
            let origin = b.point(0.0, b.depth * 0.5, 1.0) - b.up() * 0.002;
            Mat4::from_translation(origin) * Mat4::from_rotation_x(b.lean)
        } else {
            Mat4::from_translation(Vec3::new(0.0, floor_y, 0.0))
        };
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
        let shadow_center = Vec3::new(0.0, floor_y + 0.65, -0.45);
        let shadow_eye = shadow_center + shadow_light * 9.0;
        let shadow_up = if shadow_light.y.abs() > 0.95 { Vec3::Z } else { Vec3::Y };
        let light_vp = Mat4::orthographic_rh(-5.2, 5.2, -3.6, 4.2, 0.5, 20.0) * Mat4::look_at_rh(shadow_eye, shadow_center, shadow_up);
        let highlights = self.highlight_uniforms(t);
        let lid = self.dims.base.map_or(([1.0, 0.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]), |b| {
            b.lid_uniform(self.dims.half_h, self.dims.half_depth, self.lid_open(&b, t))
        });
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
        let g = Globals {
            view_proj: view_proj.to_cols_array_2d(),
            model: model.to_cols_array_2d(),
            cam_pos: [cam.x, cam.y, cam.z, 1.0],
            light_dir: [light.x, light.y, light.z, 0.0],
            bg_top: lin4(self.cfg.bg_top),
            bg_bottom: lin4(self.cfg.bg_bottom),
            screen_uv: if self.is_duo() {
                let st = duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
                let dst = duo::rotated_aspect(duo::INNER_ASPECT, st.inner_rotation);
                duo::cover_screen_uv(self.cfg.screen_aspect, dst, self.cfg.crop, self.scroll_offset(t))
            } else {
                let [cx, cy, cw, ch] = self.cfg.crop;
                [cw, ch, cx + cw * 0.5 - 0.5, cy + ch * 0.5 - 0.5 + self.scroll_offset(t)]
            },
            phone: [self.dims.half_w, self.dims.half_h, self.dims.corner_r, shadow_z],
            shadow: [
                self.cfg.style.shadow_opacity.clamp(0.0, 1.0) * tp.shadow * depth_shadow * self.shadow_seen(cam, target, shadow_floor_y),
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
            // (Last: how much further asleep the iPhone Duo's inner display is on its second
            // half than `style`'s sleep says of the first, plus 4 when the hinge lies across the
            // picture. See `duo::screens_at`.)
            bg_params: [self.cfg.background.mode(), self.bg_aspect, self.cfg.screen_aspect, if self.is_duo() {
                let dst = duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
                let screens = duo::screens_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
                screens.inner_lag - screens.inner_lead + if dst.inner_rotation > 0.5 { 4.0 } else { 0.0 }
            } else {
                0.0
            }],
            // Shadow blur scale: 0.35 (crisp) .. 1.6 (diffuse), plus iPhone Duo inner screen
            // physics: Hall-effect sleep (0 awake..1 off), nano-texture matte (1.0), fold crease
            // (negative when hinge is horizontal in Tabletop pose).
            style: if self.is_duo() {
                let dst = duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
                let screens = duo::screens_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
                let crease_mag = ((180.0 - dst.fold_deg) / 100.0).clamp(0.0, 1.0) * (1.0 - screens.inner_lead.min(screens.inner_lag));
                let crease = crease_mag * (1.0 - 2.0 * dst.inner_rotation);
                [0.35 + 1.25 * self.cfg.style.shadow_softness.clamp(0.0, 1.0), screens.inner_lead, 1.0, crease]
            } else {
                [0.35 + 1.25 * self.cfg.style.shadow_softness.clamp(0.0, 1.0), 0.0, 0.0, 0.0]
            },
            // Mirrored in the floor; a laptop in the plane its base stands on.
            mirror: match self.dims.base {
                Some(b) => model * b.floor_mirror(),
                None => Mat4::from_translation(Vec3::new(0.0, 2.0 * floor_y, 0.0)) * Mat4::from_scale(Vec3::new(1.0, -1.0, 1.0)) * model,
            }
            .to_cols_array_2d(),
            refl: [reflection * self.above_floor(cam.y, floor_y), floor_y, if self.cfg.style.matte() && self.cfg.device_model.is_none() { 1.0 } else { 0.0 }, self.dims.centre_y],
            touches,
            censor,
            censor_params: [censor_count as f32, 0.025, 0.0, 0.0],
            touch_params: [r0, self.indicator_radius, visible.len() as f32, 0.0],
            ripple_color: lin4(ripple_rgb),
            env: [
                self.cfg.style.env_intensity.clamp(0.0, 8.0),
                self.cfg.style.env_yaw_deg.to_radians(),
                a,
                if self.env_custom.is_some() { 0.0 } else { 1.0 },
            ],
            inv_view_proj: view_proj.inverse().to_cols_array_2d(),
            inv_model: model.inverse().to_cols_array_2d(),
            // Camera keyframes can pull focus and add blur during a move.
            dof: [
                0.016 * self.cfg.height as f32 * (st.lens_blur + cm.blur).clamp(0.0, 1.0) * lid_sharp,
                ((cam - target).length() + lid_focus + (st.focus_offset + cm.focus) * 2.0 * self.dims.half_h).max(0.05),
                self.dims.screen_z,
                0.0,
            ],
            bloom: [st.bloom.clamp(0.0, 1.0), st.bloom_threshold.clamp(0.3, 2.0), 0.0, st.screen_light.clamp(0.0, 1.0)],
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
                let strength = if self.primary_visible(t) { st.glow.clamp(0.0, 1.0) } else { 0.0 };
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
            env_bg: [
                if st.env_background { 1.0 } else { 0.0 },
                st.env_pitch_deg.clamp(-90.0, 90.0).to_radians(),
                st.env_contrast.clamp(0.25, 4.0),
                0.0,
            ],
            stage_model: stage_model.to_cols_array_2d(),
            stage: [
                if stage_on { st.stage.code() } else { 0.0 },
                stage::WALL_Z,
                st.stage_mood.code(),
                if stage_on && self.prop_layout() != stage::PropLayout::None && (st.stage_prop_mask & stage::PROP_LAMP) != 0 {
                    1.0
                } else {
                    0.0
                },
            ],
            light_vp: light_vp.to_cols_array_2d(),
        };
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

        let (model, tp_shadow) = if cfg.linked {
            // Rigidly linked to the primary device's motion, transitions, and device moves, plus
            // its own device moves on top: moved in the group's space, turned about its centre.
            let dm = camera::offset_at(&cfg.device_moves, t);
            let own_move = Mat4::from_translation(Vec3::new(dm.pan[0] * dh, -dm.pan[1] * dh, dm.lens.max(1e-3).ln() * dh));
            let own_turn = Mat4::from_rotation_y(dm.yaw)
                * Mat4::from_rotation_x(-dm.pitch)
                * Mat4::from_rotation_z(-dm.roll)
                * Mat4::from_scale(Vec3::splat((1.0 / dm.dist_scale.max(0.05)).clamp(0.05, 20.0)));
            let m = group_mat * own_move * local_offset * own_turn * local_rot;
            let tp_s = transition::pose_at(&self.transitions, t).shadow;
            (m, tp_s)
        } else {
            let local_t = (t - cfg.motion_start.unwrap_or(cfg.start)).max(0.0);
            let pose = cfg.preset.pose_on(cfg.device_size.laptop(), local_t, cfg.motion_speed as f64, cfg.motion_bounce as f64);
            let tp = transition::pose_at(&cfg.transitions(), t);
            let dm = camera::offset_at(&cfg.device_moves, t);
            let (dm_x, dm_y, dm_z) = (dm.pan[0] * dh, -dm.pan[1] * dh, dm.lens.max(1e-3).ln() * dh);
            let dm_scale = (1.0 / dm.dist_scale.max(0.05)).clamp(0.05, 20.0);
            let pose_z = if pose.z > 0.0 {
                let ref_dist = self.dims.half_h / 0.78 / tan_half;
                pose.z * (rest_dist / ref_dist).min(1.0)
            } else {
                pose.z
            };
            let own = Mat4::from_translation(Vec3::new(
                pose.x + tp.x * frame_w + dm_x,
                pose.y + tp.y * frame_h + dm_y,
                pose_z + tp.z * rest_dist + dm_z,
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
            (own, tp.shadow)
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
        let floor_y = if self.is_duo() {
            duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t).min_y - FLOOR_GAP
        } else {
            let gap = if self.stage_active() { 0.002 } else { FLOOR_GAP };
            self.dims.base.map_or(self.dims.centre_y - (self.dims.half_h + gap), |b| b.front_bottom().x - 0.002)
        };
        let [cx, cy, cw, ch] = dev.crop;
        let mut g = *primary;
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
            self.cfg.style.reflection.clamp(0.0, 1.0) * self.above_floor(cam.y, floor_y),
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
        g.censor = censor;
        g.censor_params = [censor_count as f32, 0.025, 0.0, 0.0];
        g.touch_params = [r0, cfg.indicator_radius, visible.len() as f32, 0.0];
        g.ripple_color = lin4(ripple_rgb);
        g.clay = {
            let c = lin4(cfg.clay_color);
            [c[0], c[1], c[2], if cfg.clay { 1.0 } else { 0.0 }]
        };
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
            let (primary, group, vp, cam, target) = self.scene_state_at(ti);
            self.queue.write_buffer(&self.globals, 0, bytemuck::bytes_of(&primary));
            if self.is_duo() {
                self.sync_duo_meshes(ti);
                let st = duo::state_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, ti);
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
                outer.style[1] = duo::screens_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, ti).cover;
                outer.bg_params[3] = 0.0;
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

    /// Lens blur, bloom, Front titles and the encode to `output`, from the linear scene `src`
    /// and the premultiplied Front layer `front`, at output time `t`.
    fn encode_post(&self, enc: &mut wgpu::CommandEncoder, t: f64, src: &wgpu::TextureView, front: &wgpu::TextureView, output: &wgpu::TextureView) {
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
    fn encode_front(&self, enc: &mut wgpu::CommandEncoder, visible: &[bool], t: f64, extras: &[Option<&wgpu::TextureView>]) -> bool {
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
    fn blur_samples(&self, t: f64, shutter: f64, max_samples: u32) -> (u32, f64) {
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

    fn target(&self, label: &str, width: u32, height: u32, format: wgpu::TextureFormat) -> wgpu::TextureView {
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

    fn post_pipe(&self, label: &str, fs: &str, format: wgpu::TextureFormat, blend: Option<wgpu::BlendState>) -> wgpu::RenderPipeline {
        fullscreen_pipeline(&self.device, &self.shader, &self.globals_layout, &self.video_layout, label, fs, format, blend)
    }

    fn make_motion_blur(&self) -> MotionBlur {
        let (w, h) = (self.cfg.width, self.cfg.height);
        MotionBlur {
            accum: self.target("accumulation", w, h, LINEAR),
            front_accum: self.target("front accumulation", w, h, LINEAR),
            accum_pipe: self.post_pipe("accumulate", "fs_load", LINEAR, Some(ADD_WEIGHTED)),
        }
    }

    /// Whether lens blur is on at output time `t`: the style's blur plus a camera keyframe's, as
    /// in `globals_at`.
    fn lens_blur_at(&self, t: f64) -> bool {
        self.cfg.style.lens_blur + camera::offset_at(&self.camera_moves, t).blur > 0.0
    }

    fn make_dof(&self) -> Dof {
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

    fn make_bloom(&self) -> Bloom {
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
    fn fullscreen(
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
    fn fullscreen_with(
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
        // (And a laptop's screen lighting its own keyboard, `lid_spill`.)
        if self.cfg.background == Background::BlurredVideo || self.cfg.style.screen_light > 0.0 || self.stage_active() || self.dims.base.is_some() {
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
        // The iPhone Duo's screens read their own soft copies where others read the tiny one,
        // which are made only while a screen is part-way to sleep: nothing reads them otherwise.
        let duo_screen_bgs = self.is_duo().then(|| {
            let outer = outer_input.unwrap_or(input);
            let screens = duo::screens_at(self.cfg.style.duo_pose, self.cfg.style.duo_fold_deg, &self.fold_markers, t);
            let part_way = |s: f32| s > 0.004 && s < 0.996;
            if part_way(screens.inner_lead) || part_way(screens.inner_lag) || part_way(screens.cover) {
                for (src, globals, to) in [(input, &self.globals_bg, &self.duo_soft.0), (outer, &self.outer_globals_bg, &self.duo_soft.1)] {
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
        let draw_primary = self.primary_visible(t);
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
            pass.set_vertex_buffer(0, self.stage_mesh.vertices.slice(..));
            pass.set_index_buffer(self.stage_mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
            pass.draw_indexed(0..self.stage_mesh.count, 0, 0..1);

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
                    pass.set_pipeline(&self.stage_depth_pipe);
                    pass.set_bind_group(0, &self.globals_bg, &[]);
                    pass.set_vertex_buffer(0, self.stage_mesh.vertices.slice(..));
                    pass.set_index_buffer(self.stage_mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..self.stage_mesh.count, 0, 0..1);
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

            pass.set_pipeline(&self.bg_pipe);
            pass.draw(0..3, 0..1);

            if self.stage_active() {
                pass.set_pipeline(&self.stage_pipe);
                pass.set_bind_group(0, &self.globals_bg, &[]);
                pass.set_bind_group(1, &video_bg, &[]);
                pass.set_bind_group(2, &self.shadow_map_bg, &[]);
                pass.set_vertex_buffer(0, self.stage_mesh.vertices.slice(..));
                pass.set_index_buffer(self.stage_mesh.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..self.stage_mesh.count, 0, 0..1);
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
            if !self.stage_active() {
                if draw_primary {
                    shadow(&mut pass, &self.globals_bg, self.picture.as_ref().filter(|_| duo_meshes.is_none()));
                }
                for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                    if vbg.is_some() {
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

            // Opaque 3D bodies & screens (depth-tested across all devices!).
            if draw_primary {
                pass.set_bind_group(0, &self.globals_bg, &[]);
                pass.set_bind_group(1, &video_bg, &[]);
                let (pb, ps) = match duo_meshes {
                    Some(d) => (&d.body, &d.inner_screen),
                    None => (&self.body, &self.screen),
                };
                pass.set_pipeline(&self.phone_pipe);
                pass.set_vertex_buffer(0, pb.vertices.slice(..));
                pass.set_index_buffer(pb.indices.slice(..), wgpu::IndexFormat::Uint32);
                pass.draw_indexed(0..pb.count, 0, 0..1);
                pass.set_pipeline(&self.screen_pipe);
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
            for (dev, vbg) in self.extra_devices.iter().zip(&extra_video_bgs) {
                if let Some(evbg) = vbg {
                    pass.set_bind_group(0, &dev.globals_bg, &[]);
                    pass.set_bind_group(1, evbg, &[]);
                    pass.set_pipeline(&self.phone_pipe);
                    pass.set_vertex_buffer(0, dev.body.vertices.slice(..));
                    pass.set_index_buffer(dev.body.indices.slice(..), wgpu::IndexFormat::Uint32);
                    pass.draw_indexed(0..dev.body.count, 0, 0..1);
                    pass.set_pipeline(&self.screen_pipe);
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
fn device_flags(d: &mesh::PhoneDims) -> [f32; 4] {
    match d.base {
        Some(b) => [b.hinge.x, b.hinge.y, 1.0, 0.0],
        None if d.model.monitor() => [0.0, 0.0, 0.0, 1.0],
        None if d.measured_phone() => [0.0, 0.0, 0.0, -1.0],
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
) -> wgpu::BindGroup {
    device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("globals"),
        layout,
        entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: globals.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(env) },
            wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(sampler) },
            wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(occlusion) },
        ],
    })
}

/// How much light reaches each pixel of a 3D device: less in its creases (between a laptop's
/// keys, under its lid) and where a part of it stands between the pixel and the key light (a
/// button's shadow on the frame). Made each frame from a depth-only drawing of the devices, then
/// read by their shading, so they shade themselves; without it every part is lit as if alone.
struct Occlusion {
    /// The devices' depth, drawn alone at one sample a pixel.
    depth: wgpu::TextureView,
    /// The light as first worked out (noisy), and smoothed: the one shading reads.
    raw: wgpu::TextureView,
    light: wgpu::TextureView,
    /// One white pixel: everything lit.
    white: wgpu::TextureView,
    /// Bound in turn to work it out and to smooth it.
    raw_group: wgpu::BindGroup,
    smooth_group: wgpu::BindGroup,
    layout: wgpu::PipelineLayout,
}

impl Occlusion {
    const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::R8Unorm;

    fn new(device: &wgpu::Device, globals_layout: &wgpu::BindGroupLayout, width: u32, height: u32) -> Occlusion {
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
    fn pipeline(&self, device: &wgpu::Device, shader: &wgpu::ShaderModule, fs: &str) -> wgpu::RenderPipeline {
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
    let levels = mip_chain(pic.width, pic.height, &pic.rgba);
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
fn mip_chain(width: u32, height: u32, rgba: &[u8]) -> Vec<(u32, u32, Vec<u8>)> {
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
                        sum += prev[((sy * w + sx) * 4 + c) as usize] as u32;
                    }
                    next[((y * nw + x) * 4 + c) as usize] = ((sum + 2) / 4) as u8;
                }
            }
        }
        levels.push((nw, nh, next));
    }
    levels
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

/// See `Engine::bake_motion`. `half_h` is half the device's height in world units.
pub fn bake_preset(preset: Preset, st: &Style, half_h: f32, length: f64) -> camera::CameraMove {
    let dh = 2.0 * half_h;
    let pose_at = |t: f64| {
        preset.pose_on(
            st.device_size.laptop(),
            (t - st.motion_delay.max(0.0) as f64).max(0.0),
            st.motion_speed as f64,
            st.motion_bounce as f64,
        )
    };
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

#[cfg(test)]
mod fit_crop_tests {
    use super::*;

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
    use super::*;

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
    use super::*;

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
            device_size: mesh::DeviceSize::Pro,
            device_logo: false,
            flat: false,
            screen_only: false,
            screen_corner: 0.02,
            clay: false,
            clay_color: [0.9, 0.9, 0.9],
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
            device_model: None, device_color: mesh::DeviceColor::Black, device_size: mesh::DeviceSize::Pro,
            device_logo: false, flat: true, screen_only: true, screen_corner: 0.02, clay: false, clay_color: [0.9; 3],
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
    use super::*;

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
}
