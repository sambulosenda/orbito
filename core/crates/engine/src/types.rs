//! Public configuration, style, background, and multi-device types for the engine.

use crate::{
    camera::CameraMove,
    duo::{self, DuoPose},
    envmap, mesh, model, motion,
    motion::Preset,
    stage,
    touch::TouchTrack,
    transition::{DeviceTransition, TransitionKind},
};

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
    pub watch_band: crate::watch::WatchBand,
    /// Foldable iPhone Duo posture (Open, Book, Closed, Tabletop, Tent).
    pub duo_pose: DuoPose,
    /// Foldable iPhone Duo hinge opening angle in degrees (0 = closed, 180 = flat open).
    pub duo_fold_deg: f32,
    /// The foldable's screens follow its hinge: the turning half, and the cover, blur and fall to
    /// black towards their free edge by how far the hinge is from flat (or shut), moving or held.
    /// Off, they soften only while a fold is under way.
    pub duo_hinge_shade: bool,
    /// A Realistic laptop opens its lid as it enters, from shut (see `laptop::lid_open_at`).
    pub lid_intro: bool,
    /// How bright a Realistic laptop's keys are lit from under (0..1; see `laptop::key_light`).
    pub key_light: f32,
    /// The keys light themselves by how dark the scene is, as a Mac's do: `key_light` is then unused.
    pub key_light_auto: bool,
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
    /// The background keeps its colour to the edges: without it the corners are a little darker,
    /// so pure white is only white in the middle.
    pub bg_even: bool,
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
    /// The desk is in its photoreal baked room, where there is one. Off: the drawn desk, as every
    /// project made before the rooms has it.
    pub stage_room: bool,
    /// Bitmask of individual studio prop groups (`stage::PROP_PERIPHERALS | PROP_LAMP | PROP_PLANT | PROP_WALL_ART`).
    pub stage_prop_mask: u32,
    /// Time-of-day / lighting mood override on any 3D desk (`Auto`, `Daylight`, `GoldenHour`, `Night`).
    pub stage_mood: stage::StageMood,
    /// Magnification-only Contrast-Adaptive Sharpening on screen close-ups (`0.0` off .. `1.0`).
    pub screen_sharpen: f32,
    /// Custom brushed/anodised metallic device finish (`custom_finish_color` in sRGB) instead of
    /// a fixed `device_color` preset. Distinct from matte `clay`.
    pub custom_finish: bool,
    pub custom_finish_color: [f32; 3],
    /// Hide the Dynamic Island, Android punch-hole camera, or MacBook notch/camera pill.
    pub hide_notch: bool,
    /// Colour grading: exposure in stops (-2..2 EV), contrast (0.5..1.5, 1 neutral), saturation (0..2, 1 neutral).
    pub grade_exposure: f32,
    pub grade_contrast: f32,
    pub grade_saturation: f32,
    /// Lights set up round the scene by hand (see `lights`); none on by default.
    pub lights: [crate::lights::SceneLight; crate::lights::MAX_LIGHTS],
    /// How much of the scene's own light is left on while any of them is (0..1): the backdrop and
    /// the devices, not their screens.
    pub room_light: f32,
    /// The key light's shadow is cast by the devices and hands themselves, on each other and on
    /// what is behind, in place of a soft outline of the device.
    pub real_shadows: bool,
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
    pub(crate) fn code(self) -> f32 {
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
    pub(crate) fn code(self) -> f32 {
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
    pub(crate) fn code(self) -> f32 {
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
    pub(crate) fn code(self) -> f32 {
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
            watch_band: Default::default(),
            duo_pose: DuoPose::Open,
            duo_fold_deg: 180.0,
            duo_hinge_shade: false,
            lid_intro: true,
            key_light: 0.0,
            key_light_auto: true,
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
            bg_even: false,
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
            stage_room: true,
            stage_prop_mask: stage::PROP_ALL,
            stage_mood: stage::StageMood::Auto,
            screen_sharpen: 0.7,
            custom_finish: false,
            custom_finish_color: [0.54, 0.545, 0.56],
            hide_notch: false,
            grade_exposure: 0.0,
            grade_contrast: 1.0,
            grade_saturation: 1.0,
            lights: [Default::default(); crate::lights::MAX_LIGHTS],
            room_light: 1.0,
            real_shadows: false,
        }
    }
}

impl Style {
    pub(crate) fn body_options(&self) -> mesh::BodyOptions {
        mesh::BodyOptions {
            watch_band: self.watch_band,
            custom_color: self.custom_finish.then_some(self.custom_finish_color),
            hide_notch: self.hide_notch,
            island: self.island,
        }
    }
    pub(crate) fn corner_r(&self) -> f32 {
        0.05 + 0.2 * self.corner_radius.clamp(0.0, 1.0)
    }

    /// The procedural device's shape for a screen of `screen_aspect`.
    pub(crate) fn dims(&self, screen_aspect: f32) -> mesh::PhoneDims {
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
    pub(crate) fn matte(&self) -> bool {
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
    pub(crate) fn mode(&self) -> f32 {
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
    pub(crate) fn is_identity(&self) -> bool {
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
    pub watch_band: crate::watch::WatchBand,
    pub device_logo: bool,
    pub flat: bool,
    /// The screen alone, with corners `screen_corner` (see [`Style::screen_only`]).
    pub screen_only: bool,
    pub screen_corner: f32,
    pub clay: bool,
    pub clay_color: [f32; 3],
    pub custom_finish: bool,
    pub custom_finish_color: [f32; 3],
    pub hide_notch: bool,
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
    pub(crate) fn body_options(&self) -> mesh::BodyOptions {
        mesh::BodyOptions {
            watch_band: self.watch_band,
            custom_color: self.custom_finish.then_some(self.custom_finish_color),
            hide_notch: self.hide_notch,
            island: [0.0; 3],
        }
    }

    pub(crate) fn corner_r(&self) -> f32 {
        0.05 + 0.2 * self.corner_radius.clamp(0.0, 1.0)
    }

    pub(crate) fn dims(&self, screen_aspect: f32) -> mesh::PhoneDims {
        if self.screen_only {
            mesh::PhoneDims::bare(screen_aspect, self.screen_corner)
        } else if self.device_size == mesh::DeviceSize::Duo {
            let st = duo::state_at(DuoPose::Open, 180.0, &[], 0.0);
            duo::dims(&st, self.flat)
        } else {
            mesh::PhoneDims::for_device(screen_aspect, self.corner_r(), self.flat, self.device_size)
        }
    }

    pub(crate) fn is_active(&self, t: f64) -> bool {
        let end = self.end.max(self.start + 0.01);
        t >= self.start - 1e-4 && t <= end + 1e-4
    }

    pub(crate) fn transitions(&self) -> Vec<DeviceTransition> {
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
