//! UniFFI surface for the Swift host. Only commands and settings cross the boundary; pixel data
//! stays on the GPU. The host passes IOSurface pointers (from IOSurface-backed CVPixelBuffers),
//! which are wrapped as Metal textures in place, without copying.

use std::sync::{Arc, Mutex};

use engine::wgpu;
use engine::{Background, Engine, EngineConfig, Preset};

/// Look controls that can change while rendering. All 0..1 except the angle.
#[derive(Clone, Debug, uniffi::Record)]
pub struct Style {
    pub corner_radius: f32,
    /// Share of the frame height the resting phone fills (0.3..0.95).
    pub device_scale: f32,
    pub shadow_softness: f32,
    pub shadow_opacity: f32,
    /// Where the light comes from, degrees clockwise from straight up.
    pub light_angle_deg: f32,
    /// Floor reflection, 0 (off) ..1.
    pub reflection: f32,
    /// Thin matte 2D-style bezel instead of the 3D phone.
    pub flat: bool,
    /// The screen alone, with no device around it (a window, a page), its corners rounded by
    /// `screen_corner` (a share of its shorter side). Overrides the device and any model.
    pub screen_only: bool,
    pub screen_corner: f32,
    /// Motion clock multiplier (1 = as designed).
    pub motion_speed: f32,
    /// Spring bounciness 0..1 (0.5 = as designed).
    pub motion_bounce: f32,
    /// Tap ripple size 0 (off) ..1.
    pub ripple_size: f32,
    pub ripple_color: Rgb,
    /// Tint ripples from the background palette instead of `ripple_color`.
    pub ripple_auto_color: bool,
    /// How a touch is drawn: 0 a dot with a ring spreading from it, 1 a solid dot, 2 a ring.
    pub ripple_shape: u32,
    /// How strongly touches show, 0..1.
    pub ripple_opacity: f32,
    /// Paint over touch indicators recorded in the video.
    pub hide_indicators: bool,
    /// Zoom towards taps, 0 (off) ..1.
    pub auto_zoom: f32,
    /// Seconds to stay zoomed after the last tap of a cluster.
    pub zoom_hold: f32,
    /// Seconds before the motion preset starts (an intro card covers the start).
    pub motion_delay: f32,
    /// Resting device placement: centre offset as fractions of the frame (x right, y down).
    pub device_x: f32,
    pub device_y: f32,
    /// Resting device turn in degrees, on top of the preset's motion.
    pub device_yaw_deg: f32,
    pub device_pitch_deg: f32,
    pub device_roll_deg: f32,
    /// A device model by id (`<file name>` without `.glb`, in the folder given to
    /// `set_device_model_folder`), or empty for the procedural phone.
    pub device_model: String,
    /// The colour of the procedural phone (a device model keeps its own).
    pub device_color: DeviceColor,
    /// Which phone the procedural phone is.
    pub device_size: DeviceSize,
    pub watch_band: WatchBand,
    /// Foldable iPhone Duo posture (Open, Book, Closed, Tabletop, Tent).
    pub duo_pose: DuoPose,
    /// Foldable iPhone Duo hinge opening angle in degrees (0 = closed, 180 = flat open).
    pub duo_fold_deg: f32,
    /// The foldable's screens blur and darken with the hinge's angle, moving or held.
    pub duo_hinge_shade: bool,
    /// A Realistic laptop opens its lid as it enters.
    pub lid_intro: bool,
    /// How bright a Realistic laptop's keys are lit from under, 0..1 (unused when automatic).
    pub key_light: f32,
    /// The keys light themselves by how dark the scene is, as a Mac's do.
    pub key_light_auto: bool,
    /// The maker's mark on the back of the procedural phone.
    pub device_logo: bool,
    /// The island the recording shows of its own, which the phone's grows to cover: its width,
    /// height and middle from the top, as shares of the screen (zeros: none).
    pub island_width: f32,
    pub island_height: f32,
    pub island_y: f32,
    /// The studio lighting the device and showing in its reflections.
    pub studio: Studio,
    /// Environment light multiplier (1 = as designed, 0..8).
    pub env_intensity: f32,
    /// Turns the studio around the vertical axis, degrees.
    pub env_yaw_deg: f32,
    /// Tilts the studio up or down, degrees.
    pub env_pitch_deg: f32,
    /// The studio's contrast (1 = as designed, 0.5..2).
    pub env_contrast: f32,
    /// The studio (or HDR picture) seen behind the device, turning as the camera does.
    pub env_background: bool,
    /// Shutter as a share of the frame time: 0 off, 0.5 = 180 degree film shutter, 1 = smear.
    /// Applies to `render_frame_blurred`.
    pub motion_blur: f32,
    /// Lens blur 0 (off) ..1; the focus is where the camera looks, moved by `focus_offset`
    /// device heights (+ further away).
    pub lens_blur: f32,
    pub focus_offset: f32,
    /// Glow around bright parts 0 (off) ..1, above `bloom_threshold` (linear, 1 = white),
    /// `bloom_spread` 0 tight .. 1 wide.
    pub bloom: f32,
    pub bloom_threshold: f32,
    pub bloom_spread: f32,
    /// How much the screen lights its surroundings, 0 (off) ..1.
    pub screen_light: f32,
    /// A pattern over solid and gradient backgrounds.
    pub pattern: BackgroundPattern,
    pub pattern_color: Rgb,
    pub pattern_opacity: f32,
    /// Spacing between repeats (share of the frame height), line/dot weight (share of the
    /// spacing), and rotation (degrees).
    pub pattern_size: f32,
    pub pattern_weight: f32,
    pub pattern_rotation_deg: f32,
    /// Background video: softening 0..1 and darkening 0..0.9.
    pub bg_video_blur: f32,
    pub bg_video_dim: f32,
    /// Background image: softening 0..1 and darkening 0..0.9.
    #[uniffi(default = 0.0)]
    pub bg_image_blur: f32,
    #[uniffi(default = 0.0)]
    pub bg_image_dim: f32,
    /// Gradient shape (linear, radial, mesh) and angle in degrees (0 = top to bottom).
    pub bg_gradient: GradientKind,
    #[uniffi(default = 10.0)]
    pub bg_gradient_angle_deg: f32,
    /// Colour blend mode over media backgrounds (image, video, blurred video).
    pub bg_blend: BackgroundBlend,
    pub bg_blend_color: Rgb,
    #[uniffi(default = 0.45)]
    pub bg_blend_opacity: f32,
    /// The background alive (see `BackgroundMotion`), at `bg_motion_speed` (1: a cycle about
    /// every 10 s), looping over `bg_loop` output seconds (the host sets it: the whole video).
    pub bg_motion: BackgroundMotion,
    #[uniffi(default = 1.0)]
    pub bg_motion_speed: f32,
    #[uniffi(default = 0.0)]
    pub bg_loop: f32,
    /// How strongly the background's motion shows, 0..2 (1: as designed).
    #[uniffi(default = 1.0)]
    pub bg_motion_amount: f32,
    /// Fine moving grain, 0..1: over the background, or with `grain_whole_frame` over the
    /// whole picture (device and titles too).
    #[uniffi(default = 0.0)]
    pub bg_grain: f32,
    #[uniffi(default = false)]
    pub grain_whole_frame: bool,
    /// The background is as bright at its edges as in the middle (pure white is white all over);
    /// if not its corners are a little darker.
    #[uniffi(default = false)]
    pub bg_even: bool,
    /// Darkening towards the frame's corners (under Front titles), 0 (off) ..1, and how
    /// gradually it sets in, 0 (a tight edge) ..1.
    #[uniffi(default = 0.0)]
    pub vignette: f32,
    #[uniffi(default = 0.5)]
    pub vignette_softness: f32,
    /// A hand holding the device, its thumb playing the touches it can reach (a 3D phone only;
    /// needs `set_hand_folder`): 0 none, 1 light, 2 medium, 3 dark skin.
    #[uniffi(default = 0)]
    pub hand: u32,
    /// It is the left hand.
    #[uniffi(default = false)]
    pub hand_left: bool,
    /// A second hand reaches in to press the touches the thumb can't reach.
    #[uniffi(default = true)]
    pub hand_pointer: bool,
    /// The holding hand's thumb presses the touches it can reach; if not they are the second
    /// hand's too.
    #[uniffi(default = true)]
    pub hand_thumb: bool,
    /// A hand holds the phone or iPad. If not the device floats and only a pointing hand reaches
    /// in, for each touch: the one `hand_left` says. (A Duo is always held.)
    #[uniffi(default = true)]
    pub hand_hold: bool,
    /// An iPhone Duo that lies open is in two hands, one on each half. (Shut it is in one.)
    #[uniffi(default = false)]
    pub hand_both: bool,
    /// A laptop's hand touches its screen, for each touch, in place of working the trackpad.
    #[uniffi(default = false)]
    pub hand_touch_screen: bool,
    /// How far the background answers the camera as a distant backdrop would, 0 (flat) ..1.
    #[uniffi(default = 0.0)]
    pub bg_parallax: f32,
    /// Clay: the body in one matte colour; the screen still shows the video.
    pub clay: bool,
    pub clay_color: Rgb,
    /// Scroll a long screenshot inside the screen (the switch); the host sets the travel (share
    /// of the picture's height) and the start and length in output seconds.
    pub scroll_screen: bool,
    pub scroll_travel: f32,
    pub scroll_start: f32,
    pub scroll_duration: f32,
    /// The shadow on a floor under the device (else a wall behind it), how far away (a
    /// multiple, 0.3..3), and a colour of its own when `shadow_tinted`.
    pub shadow_below: bool,
    pub shadow_distance: f32,
    pub shadow_tinted: bool,
    pub shadow_tint: Rgb,
    /// A soft glow of light round the device, behind it (0 none .. 1 strong), in `glow_color`.
    pub glow: f32,
    pub glow_color: Rgb,
    /// The scene camera: orbit (degrees), look aside (device heights), distance and lens
    /// (multiples of the usual).
    pub camera_yaw_deg: f32,
    pub camera_pitch_deg: f32,
    pub camera_pan_x: f32,
    pub camera_pan_y: f32,
    pub camera_distance: f32,
    pub camera_lens: f32,
    /// Procedural 3D architectural desk stage surrounding the device (`Stage::None`: studio backdrop).
    pub stage: Stage,
    /// Show studio accessories on the 3D desk (master switch).
    #[uniffi(default = true)]
    pub stage_props: bool,
    /// The desk is in its photoreal room, where there is one; off, it's the drawn desk.
    #[uniffi(default = true)]
    pub stage_room: bool,
    /// Bitmask of individual studio prop groups (`1=peripherals, 2=lamp, 4=plant, 8=wall_art`).
    #[uniffi(default = 15)]
    pub stage_prop_mask: u32,
    /// Time-of-day / lighting mood override on any 3D desk (`Auto`, `Daylight`, `GoldenHour`, `Night`).
    pub stage_mood: StageMood,
    /// Magnification-only Contrast-Adaptive Sharpening on screen close-ups (`0.0` off .. `1.0`).
    #[uniffi(default = 0.7)]
    pub screen_sharpen: f32,
    /// Custom brushed/anodised metallic device finish (`custom_finish_color` sRGB) instead of a
    /// fixed `device_color` preset.
    #[uniffi(default = false)]
    pub custom_finish: bool,
    pub custom_finish_color: Rgb,
    /// Omit Dynamic Island, Android punch-hole camera, or MacBook notch/camera pill.
    #[uniffi(default = false)]
    pub hide_notch: bool,
    /// Colour grading: exposure in stops (-2..2 EV), contrast (0.5..1.5, 1 neutral), saturation (0..2, 1 neutral).
    #[uniffi(default = 0.0)]
    pub grade_exposure: f32,
    #[uniffi(default = 1.0)]
    pub grade_contrast: f32,
    #[uniffi(default = 1.0)]
    pub grade_saturation: f32,
    /// Lights set up round the device by hand (the first five count), none by default; how much
    /// of the scene's own light stays on with them (0..1); and the scene's own shadow cast by
    /// the devices and hands themselves.
    #[uniffi(default = [])]
    pub lights: Vec<SceneLight>,
    #[uniffi(default = 1.0)]
    pub room_light: f32,
    #[uniffi(default = false)]
    pub real_shadows: bool,
}

/// What a light shines through.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum LightPattern {
    None,
    Blinds,
    Window,
    Palm,
    Branches,
    Water,
}

/// One light, aimed at the main device (see the engine's `SceneLight`). Angles in degrees,
/// lengths in half device heights.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct SceneLight {
    #[uniffi(default = true)]
    pub on: bool,
    /// Round the device: 0 in front, 90 its right; and over it: 90 straight above.
    #[uniffi(default = -40.0)]
    pub yaw_deg: f32,
    #[uniffi(default = 40.0)]
    pub pitch_deg: f32,
    #[uniffi(default = 5.0)]
    pub distance: f32,
    /// The lamp's radius: what makes its shadows soft.
    #[uniffi(default = 0.35)]
    pub size: f32,
    /// The beam's angle, and how soft its edge is.
    #[uniffi(default = 60.0)]
    pub spread_deg: f32,
    #[uniffi(default = 0.5)]
    pub edge: f32,
    pub color: Rgb,
    #[uniffi(default = 1.0)]
    pub intensity: f32,
    #[uniffi(default = 0.85)]
    pub shadow: f32,
    /// Where it is aimed, off the device's middle (up is positive).
    #[uniffi(default = 0.0)]
    pub aim_x: f32,
    #[uniffi(default = 0.0)]
    pub aim_y: f32,
    pub pattern: LightPattern,
    #[uniffi(default = 1.0)]
    pub pattern_size: f32,
    #[uniffi(default = 0.0)]
    pub pattern_angle_deg: f32,
    /// How blurred the pattern is, and how fast it stirs (0 still).
    #[uniffi(default = 0.3)]
    pub pattern_soft: f32,
    #[uniffi(default = 0.0)]
    pub pattern_speed: f32,
}

fn map_lights(from: &[SceneLight]) -> [engine::SceneLight; engine::MAX_LIGHTS] {
    let mut all = [engine::SceneLight::default(); engine::MAX_LIGHTS];
    for (to, l) in all.iter_mut().zip(from) {
        // (Numbers out of bounds are the engine's to hold.)
        *to = engine::SceneLight {
            on: l.on,
            yaw_deg: if l.yaw_deg.is_finite() { l.yaw_deg } else { 0.0 },
            pitch_deg: if l.pitch_deg.is_finite() { l.pitch_deg } else { 0.0 },
            distance: l.distance,
            size: l.size,
            spread_deg: l.spread_deg,
            edge: l.edge,
            color: [l.color.r, l.color.g, l.color.b],
            intensity: l.intensity,
            shadow: l.shadow,
            aim: [l.aim_x, l.aim_y],
            pattern: match l.pattern {
                LightPattern::None => engine::LightPattern::None,
                LightPattern::Blinds => engine::LightPattern::Blinds,
                LightPattern::Window => engine::LightPattern::Window,
                LightPattern::Palm => engine::LightPattern::Palm,
                LightPattern::Branches => engine::LightPattern::Branches,
                LightPattern::Water => engine::LightPattern::Water,
            },
            pattern_size: l.pattern_size,
            pattern_angle_deg: l.pattern_angle_deg,
            pattern_soft: l.pattern_soft,
            pattern_speed: l.pattern_speed,
        };
    }
    all
}

/// Time-of-day lighting mood override for 3D desk stages.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum StageMood {
    Auto,
    Daylight,
    GoldenHour,
    Night,
}

/// Procedural 3D desk stage surrounding the device.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum Stage {
    None,
    Concrete,
    Walnut,
    Oak,
    Obsidian,
    Loft,
    Midnight,
}

/// How a gradient background is shaped.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum GradientKind {
    Linear,
    Radial,
    Mesh,
}

/// How a colour tint is blended over a media background (image, video or blurred video).
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum BackgroundBlend {
    None,
    Multiply,
    Screen,
    Overlay,
    SoftLight,
    Color,
}

/// How a background moves: soft colour fields drifting, a light sweeping across, orbs floating up.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum BackgroundMotion {
    None,
    Aurora,
    Sweep,
    Orbs,
    Silk,
    Flow,
    Rays,
    Horizon,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum BackgroundPattern {
    None,
    Dots,
    Grid,
    Lines,
    Checks,
    Diagonal,
    Waves,
}

/// How the device leaves and the next shot's device arrives at a cut.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum TransitionKind {
    Slide,
    Flip,
    Tumble,
    Drop,
    Push,
    Fade,
    DipToBlack,
}

/// A transition centred on the cut at `at` (output seconds).
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct Transition {
    pub at: f64,
    pub kind: TransitionKind,
    pub duration: f64,
}

fn map_transition(kind: TransitionKind) -> engine::TransitionKind {
    match kind {
        TransitionKind::Slide => engine::TransitionKind::Slide,
        TransitionKind::Flip => engine::TransitionKind::Flip,
        TransitionKind::Tumble => engine::TransitionKind::Tumble,
        TransitionKind::Drop => engine::TransitionKind::Drop,
        TransitionKind::Push => engine::TransitionKind::Push,
        TransitionKind::Fade => engine::TransitionKind::Fade,
        TransitionKind::DipToBlack => engine::TransitionKind::DipToBlack,
    }
}

/// A mid-clip rotation of a device (e.g. portrait to landscape) at output time `at`.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct RotationMarker {
    pub at: f64,
    pub angle_deg: f32,
    pub duration: f64,
    pub rotate_content: bool,
}

fn map_rotation(r: RotationMarker) -> engine::RotationMarker {
    engine::RotationMarker {
        at: r.at,
        angle_deg: r.angle_deg,
        duration: r.duration,
        rotate_content: r.rotate_content,
    }
}

/// Configuration for an additional 3D device composited into the same scene.
#[derive(Clone, Debug, uniffi::Record)]
pub struct DeviceLayerConfig {
    pub screen_aspect: f32,
    pub input_quarter_turns: u32,
    pub crop_x: f32,
    pub crop_y: f32,
    pub crop_w: f32,
    pub crop_h: f32,
    pub start: f64,
    pub end: f64,
    pub pos_x: f32,
    pub pos_y: f32,
    pub pos_z: f32,
    pub scale: f32,
    pub yaw_deg: f32,
    pub pitch_deg: f32,
    pub roll_deg: f32,
    pub device_model: String,
    pub device_color: DeviceColor,
    pub device_size: DeviceSize,
    pub watch_band: WatchBand,
    pub device_logo: bool,
    pub flat: bool,
    pub screen_only: bool,
    pub screen_corner: f32,
    pub clay: bool,
    pub clay_color: Rgb,
    #[uniffi(default = false)]
    pub custom_finish: bool,
    pub custom_finish_color: Rgb,
    #[uniffi(default = false)]
    pub hide_notch: bool,
    pub corner_radius: f32,
    pub linked: bool,
    pub preset: MotionPreset,
    pub motion_speed: f32,
    pub motion_bounce: f32,
    pub enter: Option<TransitionKind>,
    pub leave: Option<TransitionKind>,
    pub rotation_markers: Vec<RotationMarker>,
    pub censors: Vec<CensorRegion>,
    pub touches: Vec<TouchTrack>,
    pub touch_offset: f64,
    pub indicator_radius: f32,
    pub ripple_size: f32,
    pub ripple_color: Rgb,
    pub ripple_auto_color: bool,
    pub hide_indicators: bool,
    pub device_moves: Vec<CameraMove>,
    /// Drawn as a face cam (a bubble of its video pinned to the frame, over everything) rather
    /// than on a device in the scene.
    #[uniffi(default = None)]
    pub face_cam: Option<FaceCamLayout>,
    /// When the device's motion counts from (its start when None): a clip following another on
    /// the same device keeps the motion going.
    #[uniffi(default = None)]
    pub motion_start: Option<f64>,
}

/// Where a face cam sits and how it looks: its centre (fractions of the frame, y down), its
/// diameter (a fraction of the frame's height), a rounded square or a circle, and its ring.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct FaceCamLayout {
    pub x: f32,
    pub y: f32,
    pub size: f32,
    pub rounded: bool,
    pub ring: Rgb,
    pub ring_width: f32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Studio {
    Soft,
    Strips,
    Ring,
    Rim,
    Bright,
    Halo,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum DeviceColor {
    Silver,
    Black,
    Blue,
    Orange,
    Burgundy,
    Glacier,
    /// Pixel 10 Pro's colours.
    Obsidian,
    Porcelain,
    Moonstone,
    Jade,
    /// Galaxy S26 Ultra's (with Black).
    CobaltViolet,
    SilverShadow,
    White,
    /// iPhone 17's (with White and Black).
    Lavender,
    Sage,
    MistBlue,
    /// iPhone Air's.
    SkyBlue,
    LightGold,
    CloudWhite,
    SpaceBlack,
    /// iMac 24's (with Silver, Blue and Orange).
    Green,
    Pink,
    Yellow,
    Purple,
    /// Galaxy S26 Ultra online exclusive.
    PinkGold,
    /// iPhone Duo's.
    NightSky,
    StarWhite,
    /// Apple Watch's (with Silver).
    JetBlack,
    SpaceGray,
    RoseGold,
    /// Apple Watch Ultra's.
    NaturalTitanium,
    BlackTitanium,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum WatchBand {
    Automatic,
    OceanGrey,
    OceanBlack,
    OceanKelp,
    AlpineDesert,
    AlpineOlive,
    AlpineBurgundy,
    TrailBurgundy,
    TrailUmber,
    TrailSand,
    MilaneseNatural,
    MilaneseBlack,
}

impl From<WatchBand> for engine::watch::WatchBand {
    fn from(band: WatchBand) -> Self {
        match band {
            WatchBand::Automatic => Self::Automatic,
            WatchBand::OceanGrey => Self::OceanGrey,
            WatchBand::OceanBlack => Self::OceanBlack,
            WatchBand::OceanKelp => Self::OceanKelp,
            WatchBand::AlpineDesert => Self::AlpineDesert,
            WatchBand::AlpineOlive => Self::AlpineOlive,
            WatchBand::AlpineBurgundy => Self::AlpineBurgundy,
            WatchBand::TrailBurgundy => Self::TrailBurgundy,
            WatchBand::TrailUmber => Self::TrailUmber,
            WatchBand::TrailSand => Self::TrailSand,
            WatchBand::MilaneseNatural => Self::MilaneseNatural,
            WatchBand::MilaneseBlack => Self::MilaneseBlack,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum DeviceSize {
    Pro,
    ProMax,
    /// iPhone 17.
    Iphone17,
    /// iPhone Air.
    Air,
    /// Pixel 10 Pro (projects from before there were other Android phones open as it).
    Android,
    /// Pixel 10 Pro XL.
    PixelXl,
    /// Galaxy S26 Ultra.
    Galaxy,
    /// A laptop: the screen in its lid, a base with a keyboard and trackpad.
    Laptop,
    /// Foldable iPhone Duo: dual titanium halves, articulated hinge, inner + outer displays.
    Duo,
    /// A watch: the screen in a rounded case with a crown, on a band fastened in a loop.
    Watch,
    /// The larger watch: titanium, flat-sided, its crown in a guard.
    WatchUltra,
    /// A 3D Apple Studio Display on its machined aluminium stand.
    Monitor,
    /// A 3D Studio Display XDR on its arm and upright stand.
    MonitorXdr,
    /// A 3D iMac 24 on its bent-plate stand.
    Imac,
    /// A 16-inch laptop.
    Laptop16,
    /// The OLED MacBook Pro, 14-inch and 16-inch.
    LaptopOled,
    Laptop16Oled,
    /// Apple Watch Ultra 4, 49 mm, with an Ocean Band.
    WatchUltra4,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum DuoPose {
    Open,
    Book,
    Closed,
    Tabletop,
    Tent,
    OpenPortrait,
    Handheld,
}

/// A timeline keyframe that smoothly folds and re-poses an iPhone Duo at `at` seconds.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct FoldMarker {
    pub at: f64,
    pub pose: DuoPose,
    pub fold_deg: f32,
    pub duration: f64,
    /// The recording was turned with the phone: see the engine's `FoldMarker::turned`.
    pub turned: bool,
}

fn map_duo_pose(p: DuoPose) -> engine::DuoPose {
    match p {
        DuoPose::Open => engine::DuoPose::Open,
        DuoPose::Book => engine::DuoPose::Book,
        DuoPose::Closed => engine::DuoPose::Closed,
        DuoPose::Tabletop => engine::DuoPose::Tabletop,
        DuoPose::Tent => engine::DuoPose::Tent,
        DuoPose::OpenPortrait => engine::DuoPose::OpenPortrait,
        DuoPose::Handheld => engine::DuoPose::Handheld,
    }
}

fn map_fold(f: FoldMarker) -> engine::FoldMarker {
    engine::FoldMarker {
        at: f.at,
        pose: map_duo_pose(f.pose),
        fold_deg: f.fold_deg,
        duration: f.duration,
        turned: f.turned,
    }
}

fn map_device_size(s: DeviceSize) -> engine::mesh::DeviceSize {
    match s {
        DeviceSize::Pro => engine::mesh::DeviceSize::Pro,
        DeviceSize::ProMax => engine::mesh::DeviceSize::ProMax,
        DeviceSize::Iphone17 => engine::mesh::DeviceSize::Iphone17,
        DeviceSize::Air => engine::mesh::DeviceSize::Air,
        DeviceSize::Android => engine::mesh::DeviceSize::Android,
        DeviceSize::PixelXl => engine::mesh::DeviceSize::PixelXl,
        DeviceSize::Galaxy => engine::mesh::DeviceSize::Galaxy,
        DeviceSize::Laptop => engine::mesh::DeviceSize::Laptop,
        DeviceSize::Laptop16 => engine::mesh::DeviceSize::Laptop16,
        DeviceSize::LaptopOled => engine::mesh::DeviceSize::LaptopOled,
        DeviceSize::Laptop16Oled => engine::mesh::DeviceSize::Laptop16Oled,
        DeviceSize::Duo => engine::mesh::DeviceSize::Duo,
        DeviceSize::Watch => engine::mesh::DeviceSize::Watch,
        DeviceSize::WatchUltra => engine::mesh::DeviceSize::WatchUltra,
        DeviceSize::WatchUltra4 => engine::mesh::DeviceSize::WatchUltra4,
        DeviceSize::Monitor => engine::mesh::DeviceSize::Monitor,
        DeviceSize::MonitorXdr => engine::mesh::DeviceSize::MonitorXdr,
        DeviceSize::Imac => engine::mesh::DeviceSize::Imac,
    }
}

fn map_stage(s: Stage) -> engine::Stage {
    match s {
        Stage::None => engine::Stage::None,
        Stage::Concrete => engine::Stage::Concrete,
        Stage::Walnut => engine::Stage::Walnut,
        Stage::Oak => engine::Stage::Oak,
        Stage::Obsidian => engine::Stage::Obsidian,
        Stage::Loft => engine::Stage::Loft,
        Stage::Midnight => engine::Stage::Midnight,
    }
}

fn unmap_stage(s: engine::Stage) -> Stage {
    match s {
        engine::Stage::None => Stage::None,
        engine::Stage::Concrete => Stage::Concrete,
        engine::Stage::Walnut => Stage::Walnut,
        engine::Stage::Oak => Stage::Oak,
        engine::Stage::Obsidian => Stage::Obsidian,
        engine::Stage::Loft => Stage::Loft,
        engine::Stage::Midnight => Stage::Midnight,
    }
}

fn map_stage_mood(m: StageMood) -> engine::StageMood {
    match m {
        StageMood::Auto => engine::StageMood::Auto,
        StageMood::Daylight => engine::StageMood::Daylight,
        StageMood::GoldenHour => engine::StageMood::GoldenHour,
        StageMood::Night => engine::StageMood::Night,
    }
}

fn unmap_stage_mood(m: engine::StageMood) -> StageMood {
    match m {
        engine::StageMood::Auto => StageMood::Auto,
        engine::StageMood::Daylight => StageMood::Daylight,
        engine::StageMood::GoldenHour => StageMood::GoldenHour,
        engine::StageMood::Night => StageMood::Night,
    }
}

fn map_device_color(c: DeviceColor) -> engine::mesh::DeviceColor {
    match c {
        DeviceColor::Silver => engine::mesh::DeviceColor::Silver,
        DeviceColor::Black => engine::mesh::DeviceColor::Black,
        DeviceColor::Blue => engine::mesh::DeviceColor::Blue,
        DeviceColor::Orange => engine::mesh::DeviceColor::Orange,
        DeviceColor::Burgundy => engine::mesh::DeviceColor::Burgundy,
        DeviceColor::Glacier => engine::mesh::DeviceColor::Glacier,
        DeviceColor::Obsidian => engine::mesh::DeviceColor::Obsidian,
        DeviceColor::Porcelain => engine::mesh::DeviceColor::Porcelain,
        DeviceColor::Moonstone => engine::mesh::DeviceColor::Moonstone,
        DeviceColor::Jade => engine::mesh::DeviceColor::Jade,
        DeviceColor::CobaltViolet => engine::mesh::DeviceColor::CobaltViolet,
        DeviceColor::SilverShadow => engine::mesh::DeviceColor::SilverShadow,
        DeviceColor::White => engine::mesh::DeviceColor::White,
        DeviceColor::Lavender => engine::mesh::DeviceColor::Lavender,
        DeviceColor::Sage => engine::mesh::DeviceColor::Sage,
        DeviceColor::MistBlue => engine::mesh::DeviceColor::MistBlue,
        DeviceColor::SkyBlue => engine::mesh::DeviceColor::SkyBlue,
        DeviceColor::LightGold => engine::mesh::DeviceColor::LightGold,
        DeviceColor::CloudWhite => engine::mesh::DeviceColor::CloudWhite,
        DeviceColor::SpaceBlack => engine::mesh::DeviceColor::SpaceBlack,
        DeviceColor::Green => engine::mesh::DeviceColor::Green,
        DeviceColor::Pink => engine::mesh::DeviceColor::Pink,
        DeviceColor::Yellow => engine::mesh::DeviceColor::Yellow,
        DeviceColor::Purple => engine::mesh::DeviceColor::Purple,
        DeviceColor::PinkGold => engine::mesh::DeviceColor::PinkGold,
        DeviceColor::NightSky => engine::mesh::DeviceColor::NightSky,
        DeviceColor::StarWhite => engine::mesh::DeviceColor::StarWhite,
        DeviceColor::JetBlack => engine::mesh::DeviceColor::JetBlack,
        DeviceColor::SpaceGray => engine::mesh::DeviceColor::SpaceGray,
        DeviceColor::RoseGold => engine::mesh::DeviceColor::RoseGold,
        DeviceColor::NaturalTitanium => engine::mesh::DeviceColor::NaturalTitanium,
        DeviceColor::BlackTitanium => engine::mesh::DeviceColor::BlackTitanium,
    }
}

fn map_studio(s: Studio) -> engine::envmap::Studio {
    match s {
        Studio::Soft => engine::envmap::Studio::Soft,
        Studio::Strips => engine::envmap::Studio::Strips,
        Studio::Ring => engine::envmap::Studio::Ring,
        Studio::Rim => engine::envmap::Studio::Rim,
        Studio::Bright => engine::envmap::Studio::Bright,
        Studio::Halo => engine::envmap::Studio::Halo,
    }
}

/// A control picked out on the main device's screen between two output times: an outline round
/// it, on the screen itself, and the rest of the screen dimmed by `dim` (a spotlight).
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct ScreenHighlight {
    /// x, y, width, height in displayed-video coordinates (0..1, y down).
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    pub start: f64,
    pub end: f64,
    /// The outline's colour (sRGB 0..1) and width in screen heights (0: no outline).
    pub r: f32,
    pub g: f32,
    pub b: f32,
    pub width: f32,
    /// Room round the control and the outline's corner radius, in screen heights.
    pub pad: f32,
    pub radius: f32,
    pub dim: f32,
}

/// A time the hands are in the picture for (the same clock as touches): a hand reaches in at its
/// start and leaves at its end.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct HandSpan {
    pub start: f64,
    pub end: f64,
}

/// A key the hands press on a laptop's keyboard (the same clock as touches).
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct TypedKey {
    pub t: f64,
    /// What it types: one character ("\n" return, "\t" tab, "\u{8}" delete, "\u{1b}" esc, and
    /// ← → ↑ ↓). One that no key types is left out.
    pub key: String,
    /// What is held with it: 1 command, 2 control, 4 option, 8 shift, added up.
    #[uniffi(default = 0)]
    pub held: u8,
}

/// A rectangle blurred out between two video times (the same clock as touches).
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct CensorRegion {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    pub start: f64,
    pub end: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum CameraMoveKind {
    ZoomToArea,
    Orbit,
    PushIn,
    PullBack,
    Sweep,
    /// Your own move: keyframes with easing.
    Keyframes,
}

/// How a camera keyframe eases into the next one.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum CameraEase {
    Linear,
    Ease,
    EaseIn,
    EaseOut,
    EaseInOut,
    Spring,
    /// A curve through the neighbouring keyframes (speed carries across keyframes).
    Smooth,
    /// Uses the key's bezier control points (like CSS cubic-bezier).
    Custom,
}

/// A camera pose at a moment (output seconds).
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct CameraKey {
    pub t: f64,
    pub yaw_deg: f32,
    pub pitch_deg: f32,
    pub roll_deg: f32,
    /// 1 = resting distance; 2 = twice as close.
    pub zoom: f32,
    /// Where the camera looks, in device heights from its centre (x right, y down).
    pub pan_x: f32,
    pub pan_y: f32,
    /// Focal length in mm (50 = neutral; longer is flatter, framing kept).
    pub lens_mm: f32,
    /// Moves the lens-blur focus (device heights, + further) and adds lens blur (0..1).
    pub focus: f32,
    pub blur: f32,
    pub ease: CameraEase,
    /// Bezier control points for `Custom`.
    pub x1: f32,
    pub y1: f32,
    pub x2: f32,
    pub y2: f32,
    /// Which values this keyframe sets, a bit each: yaw, pitch, roll, zoom, pan x, pan y, lens,
    /// focus, blur (0x1FF = all). A value it doesn't set passes through, between the keyframes
    /// either side that set it.
    pub mask: u16,
}

/// A camera move on the timeline (output seconds), layered over the motion preset.
#[derive(Clone, Debug, uniffi::Record)]
pub struct CameraMove {
    pub kind: CameraMoveKind,
    pub start: f64,
    pub end: f64,
    /// 0..1
    pub amount: f32,
    /// ZoomToArea: x, y, width, height on the screen, 0..1 (y down).
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    /// Keyframes: the poses in time order.
    pub keys: Vec<CameraKey>,
    /// Keyframes: keep the last pose until the next keyframe move instead of easing back.
    pub hold: bool,    /// Keyframes: seconds to blend in from rest before the first keyframe and out after the last.
    pub blend: f64,
    /// Keyframes: seconds for the way back out after the last keyframe, when it differs from `blend`.
    pub blend_out: Option<f64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum TextAnim {
    None,
    Fade,
    Rise,
    Descend,
    Pop,
    Slide,
    Focus,
    Zoom,
    Settle,
    Squeeze,
    Drift,
    Swing,
    Streak,
    Reveal,
    Typewriter,
    Cascade,
    Dissolve,
    Ascend,
    Wave,
    Tracking,
    Gather,
    Words,
    PopWords,
    Stack,
    FadeLines,
    SlideLines,
    DropLines,
    Weave,
    SlideRight,
    Bounce,
    Punch,
    Pulse,
    Wobble,
    Flip,
    Tumble,
    Twirl,
    Shuffle,
    Scatter,
    Rain,
    Orbit,
    Swoop,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum LayerDepth {
    Front,
    Back,
    Scene,
}

/// A picture placed over (or in) the scene for a span of output time, with entry/exit animations.
#[derive(Clone, Debug, uniffi::Record)]
pub struct OverlayLayer {
    /// Premultiplied RGBA8 (sRGB), width x height.
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
    /// Centre, 0..1 of the frame.
    pub x: f32,
    pub y: f32,
    /// On-screen height as a fraction of the frame height.
    pub size: f32,
    pub start: f64,
    pub end: f64,
    pub anim_in: TextAnim,
    pub anim_out: TextAnim,
    pub dur_in: f64,
    pub dur_out: f64,
    pub depth: LayerDepth,
    /// The picture cut into letters for staggered text animations (empty: one piece).
    pub pieces: Vec<OverlayPiece>,
    /// A clockwise turn of the whole layer about its centre, degrees.
    pub rotation_deg: f32,
    /// A point of the main device's screen (normalized video coordinates, x right, y down) the
    /// layer is pinned to: `x` and `y` are then its centre's offset from where that point is in
    /// the frame, so it follows the device. Two numbers, or none.
    #[uniffi(default = None)]
    pub anchor: Option<Vec<f32>>,
    /// Kept wholly inside the frame, slid back in from an edge (a callout's label).
    #[uniffi(default = false)]
    pub keep_in_frame: bool,
    /// A line from the layer's point to the edge of the layer at this index (earlier in the
    /// list): its picture is stretched along it, `size` thick, its left at the layer's point.
    #[uniffi(default = None)]
    pub line_to: Option<u32>,
}

/// A part of an overlay's picture: x, y, w, h (0..1, y down) and the letter, word and line it
/// belongs to (reading order). Pieces should tile the picture without overlapping.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct OverlayPiece {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    pub letter: u32,
    pub word: u32,
    pub line: u32,
}

fn map_anim(a: TextAnim) -> engine::Anim {
    match a {
        TextAnim::None => engine::Anim::None,
        TextAnim::Fade => engine::Anim::Fade,
        TextAnim::Rise => engine::Anim::Rise,
        TextAnim::Descend => engine::Anim::Descend,
        TextAnim::Pop => engine::Anim::Pop,
        TextAnim::Slide => engine::Anim::Slide,
        TextAnim::Focus => engine::Anim::Focus,
        TextAnim::Zoom => engine::Anim::Zoom,
        TextAnim::Settle => engine::Anim::Settle,
        TextAnim::Squeeze => engine::Anim::Squeeze,
        TextAnim::Drift => engine::Anim::Drift,
        TextAnim::Swing => engine::Anim::Swing,
        TextAnim::Streak => engine::Anim::Streak,
        TextAnim::Reveal => engine::Anim::Reveal,
        TextAnim::Typewriter => engine::Anim::Typewriter,
        TextAnim::Cascade => engine::Anim::Cascade,
        TextAnim::Dissolve => engine::Anim::Dissolve,
        TextAnim::Ascend => engine::Anim::Ascend,
        TextAnim::Wave => engine::Anim::Wave,
        TextAnim::Tracking => engine::Anim::Tracking,
        TextAnim::Gather => engine::Anim::Gather,
        TextAnim::Words => engine::Anim::Words,
        TextAnim::PopWords => engine::Anim::PopWords,
        TextAnim::Stack => engine::Anim::Stack,
        TextAnim::FadeLines => engine::Anim::FadeLines,
        TextAnim::SlideLines => engine::Anim::SlideLines,
        TextAnim::DropLines => engine::Anim::DropLines,
        TextAnim::Weave => engine::Anim::Weave,
        TextAnim::SlideRight => engine::Anim::SlideRight,
        TextAnim::Bounce => engine::Anim::Bounce,
        TextAnim::Punch => engine::Anim::Punch,
        TextAnim::Pulse => engine::Anim::Pulse,
        TextAnim::Wobble => engine::Anim::Wobble,
        TextAnim::Flip => engine::Anim::Flip,
        TextAnim::Tumble => engine::Anim::Tumble,
        TextAnim::Twirl => engine::Anim::Twirl,
        TextAnim::Shuffle => engine::Anim::Shuffle,
        TextAnim::Scatter => engine::Anim::Scatter,
        TextAnim::Rain => engine::Anim::Rain,
        TextAnim::Orbit => engine::Anim::Orbit,
        TextAnim::Swoop => engine::Anim::Swoop,
    }
}

/// One finger position. `t` is seconds of the input video; x, y are 0..1 of the displayed video
/// (x right, y down).
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct TouchPoint {
    pub t: f32,
    pub x: f32,
    pub y: f32,
}

/// One finger down..up: a tap (one or two points) or a drag.
#[derive(Clone, Debug, uniffi::Record)]
pub struct TouchTrack {
    pub points: Vec<TouchPoint>,
}

fn to_engine_tracks(tracks: Vec<TouchTrack>) -> Vec<engine::TouchTrack> {
    tracks
        .into_iter()
        .map(|t| engine::TouchTrack {
            points: t.points.into_iter().map(|p| engine::TouchPoint { t: p.t, x: p.x, y: p.y }).collect(),
        })
        .collect()
}

#[derive(Clone, Debug, uniffi::Record)]
pub struct DetectedTouches {
    pub tracks: Vec<TouchTrack>,
    /// Indicator radius as a fraction of the frame height.
    pub radius: f32,
}

/// Finds recorded touch indicators frame by frame. Feed small frames (about 200-300 px wide).
#[derive(uniffi::Object)]
pub struct TouchDetector {
    inner: Mutex<Option<engine::touch_detect::TouchDetector>>,
}

#[uniffi::export]
impl TouchDetector {
    #[uniffi::constructor]
    pub fn new(width: u32, height: u32) -> Arc<Self> {
        Arc::new(TouchDetector { inner: Mutex::new(Some(engine::touch_detect::TouchDetector::new(width, height))) })
    }

    /// `pixels`: width x height x 4 bytes (RGBA or BGRA). `t`: seconds of the input video.
    pub fn push_frame(&self, t: f32, pixels: Vec<u8>) {
        if let Some(d) = self.inner.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
            d.push_frame(t, &pixels);
        }
    }

    /// Ends detection and returns the tracks. Later calls return nothing.
    pub fn finish(&self) -> DetectedTouches {
        match self.inner.lock().unwrap_or_else(|e| e.into_inner()).take() {
            Some(d) => {
                let r = d.finish();
                DetectedTouches {
                    tracks: r
                        .tracks
                        .into_iter()
                        .map(|t| TouchTrack { points: t.points.into_iter().map(|p| TouchPoint { t: p.t, x: p.x, y: p.y }).collect() })
                        .collect(),
                    radius: r.radius,
                }
            }
            None => DetectedTouches { tracks: Vec::new(), radius: 0.0 },
        }
    }
}

impl From<Style> for engine::Style {
    fn from(s: Style) -> Self {
        engine::Style {
            corner_radius: s.corner_radius,
            device_scale: s.device_scale,
            shadow_softness: s.shadow_softness,
            shadow_opacity: s.shadow_opacity,
            light_angle_deg: s.light_angle_deg,
            reflection: s.reflection,
            flat: s.flat,
            screen_only: s.screen_only,
            screen_corner: s.screen_corner,
            motion_speed: s.motion_speed,
            motion_bounce: s.motion_bounce,
            ripple_size: s.ripple_size,
            ripple_color: [s.ripple_color.r, s.ripple_color.g, s.ripple_color.b],
            ripple_auto_color: s.ripple_auto_color,
            ripple_shape: s.ripple_shape.min(2),
            ripple_opacity: if s.ripple_opacity.is_finite() { s.ripple_opacity.clamp(0.0, 1.0) } else { 1.0 },
            hide_indicators: s.hide_indicators,
            auto_zoom: s.auto_zoom,
            zoom_hold: s.zoom_hold,
            motion_delay: s.motion_delay,
            device_x: s.device_x,
            device_y: s.device_y,
            device_yaw_deg: s.device_yaw_deg,
            device_pitch_deg: s.device_pitch_deg,
            device_roll_deg: s.device_roll_deg,
            device_color: map_device_color(s.device_color),
            device_size: map_device_size(s.device_size),
            watch_band: s.watch_band.into(),
            duo_pose: map_duo_pose(s.duo_pose),
            duo_fold_deg: s.duo_fold_deg,
            duo_hinge_shade: s.duo_hinge_shade,
            lid_intro: s.lid_intro,
            key_light: s.key_light,
            key_light_auto: s.key_light_auto,
            device_logo: s.device_logo,
            island: if [s.island_width, s.island_height, s.island_y].iter().all(|v| v.is_finite() && *v > 0.0 && *v < 0.6) {
                [s.island_width, s.island_height, s.island_y]
            } else {
                [0.0; 3]
            },
            studio: map_studio(s.studio),
            env_intensity: s.env_intensity,
            env_yaw_deg: s.env_yaw_deg,
            env_pitch_deg: s.env_pitch_deg,
            env_contrast: s.env_contrast,
            env_background: s.env_background,
            motion_blur: s.motion_blur,
            lens_blur: s.lens_blur,
            focus_offset: s.focus_offset,
            bloom: s.bloom,
            bloom_threshold: s.bloom_threshold,
            bloom_spread: s.bloom_spread,
            screen_light: s.screen_light,
            pattern: match s.pattern {
                BackgroundPattern::None => engine::Pattern::None,
                BackgroundPattern::Dots => engine::Pattern::Dots,
                BackgroundPattern::Grid => engine::Pattern::Grid,
                BackgroundPattern::Lines => engine::Pattern::Lines,
                BackgroundPattern::Checks => engine::Pattern::Checks,
                BackgroundPattern::Diagonal => engine::Pattern::Diagonal,
                BackgroundPattern::Waves => engine::Pattern::Waves,
            },
            pattern_color: [s.pattern_color.r, s.pattern_color.g, s.pattern_color.b],
            pattern_opacity: s.pattern_opacity,
            pattern_size: s.pattern_size,
            pattern_weight: s.pattern_weight,
            pattern_rotation_deg: s.pattern_rotation_deg,
            bg_video_blur: s.bg_video_blur,
            bg_video_dim: s.bg_video_dim,
            bg_image_blur: if s.bg_image_blur.is_finite() { s.bg_image_blur } else { 0.0 },
            bg_image_dim: if s.bg_image_dim.is_finite() { s.bg_image_dim } else { 0.0 },
            bg_gradient: match s.bg_gradient {
                GradientKind::Linear => engine::GradientKind::Linear,
                GradientKind::Radial => engine::GradientKind::Radial,
                GradientKind::Mesh => engine::GradientKind::Mesh,
            },
            bg_gradient_angle_deg: if s.bg_gradient_angle_deg.is_finite() { s.bg_gradient_angle_deg } else { 10.0 },
            bg_blend: match s.bg_blend {
                BackgroundBlend::None => engine::BgBlend::None,
                BackgroundBlend::Multiply => engine::BgBlend::Multiply,
                BackgroundBlend::Screen => engine::BgBlend::Screen,
                BackgroundBlend::Overlay => engine::BgBlend::Overlay,
                BackgroundBlend::SoftLight => engine::BgBlend::SoftLight,
                BackgroundBlend::Color => engine::BgBlend::Color,
            },
            bg_blend_color: [s.bg_blend_color.r, s.bg_blend_color.g, s.bg_blend_color.b],
            bg_blend_opacity: if s.bg_blend_opacity.is_finite() { s.bg_blend_opacity } else { 0.0 },
            bg_motion: match s.bg_motion {
                BackgroundMotion::None => engine::BgMotion::None,
                BackgroundMotion::Aurora => engine::BgMotion::Aurora,
                BackgroundMotion::Sweep => engine::BgMotion::Sweep,
                BackgroundMotion::Orbs => engine::BgMotion::Orbs,
                BackgroundMotion::Silk => engine::BgMotion::Silk,
                BackgroundMotion::Flow => engine::BgMotion::Flow,
                BackgroundMotion::Rays => engine::BgMotion::Rays,
                BackgroundMotion::Horizon => engine::BgMotion::Horizon,
            },
            bg_motion_speed: if s.bg_motion_speed.is_finite() { s.bg_motion_speed } else { 1.0 },
            bg_loop: if s.bg_loop.is_finite() { s.bg_loop } else { 0.0 },
            bg_motion_amount: if s.bg_motion_amount.is_finite() { s.bg_motion_amount } else { 1.0 },
            bg_grain: if s.bg_grain.is_finite() { s.bg_grain } else { 0.0 },
            grain_whole_frame: s.grain_whole_frame,
            bg_even: s.bg_even,
            vignette: if s.vignette.is_finite() { s.vignette } else { 0.0 },
            vignette_softness: if s.vignette_softness.is_finite() { s.vignette_softness } else { 0.5 },
            bg_parallax: if s.bg_parallax.is_finite() { s.bg_parallax } else { 0.0 },
            clay: s.clay,
            clay_color: [s.clay_color.r, s.clay_color.g, s.clay_color.b],
            scroll_screen: s.scroll_screen,
            scroll_travel: s.scroll_travel,
            scroll_start: s.scroll_start,
            scroll_duration: s.scroll_duration,
            shadow_below: s.shadow_below,
            shadow_distance: s.shadow_distance,
            shadow_tinted: s.shadow_tinted,
            shadow_tint: [s.shadow_tint.r, s.shadow_tint.g, s.shadow_tint.b],
            glow: if s.glow.is_finite() { s.glow } else { 0.0 },
            glow_color: [s.glow_color.r, s.glow_color.g, s.glow_color.b],
            camera_yaw_deg: s.camera_yaw_deg,
            camera_pitch_deg: s.camera_pitch_deg,
            camera_pan_x: s.camera_pan_x,
            camera_pan_y: s.camera_pan_y,
            camera_distance: s.camera_distance,
            camera_lens: s.camera_lens,
            stage: map_stage(s.stage),
            stage_props: s.stage_props,
            stage_room: s.stage_room,
            stage_prop_mask: s.stage_prop_mask,
            stage_mood: map_stage_mood(s.stage_mood),
            screen_sharpen: if s.screen_sharpen.is_finite() { s.screen_sharpen.clamp(0.0, 1.0) } else { 0.7 },
            custom_finish: s.custom_finish,
            custom_finish_color: [s.custom_finish_color.r, s.custom_finish_color.g, s.custom_finish_color.b],
            hide_notch: s.hide_notch,
            grade_exposure: if s.grade_exposure.is_finite() { s.grade_exposure.clamp(-2.0, 2.0) } else { 0.0 },
            grade_contrast: if s.grade_contrast.is_finite() { s.grade_contrast.clamp(0.5, 1.5) } else { 1.0 },
            grade_saturation: if s.grade_saturation.is_finite() { s.grade_saturation.clamp(0.0, 2.0) } else { 1.0 },
            lights: map_lights(&s.lights),
            room_light: if s.room_light.is_finite() { s.room_light.clamp(0.0, 1.0) } else { 1.0 },
            real_shadows: s.real_shadows,
        }
    }
}

fn map_preset(p: MotionPreset) -> Preset {
    match p {
        MotionPreset::TiltSlide => Preset::TiltSlide,
        MotionPreset::Float => Preset::Float,
        MotionPreset::ParallaxTilt => Preset::ParallaxTilt,
        MotionPreset::ZoomToArea => Preset::ZoomToArea,
        MotionPreset::SpinReveal => Preset::SpinReveal,
        MotionPreset::SlideIn => Preset::SlideIn,
        MotionPreset::Static => Preset::Static,
        MotionPreset::OrbitGlide => Preset::OrbitGlide,
        MotionPreset::OrbitHigh => Preset::OrbitHigh,
        MotionPreset::OrbitLow => Preset::OrbitLow,
        MotionPreset::RiseUp => Preset::RiseUp,
        MotionPreset::FlipForward => Preset::FlipForward,
        MotionPreset::FlipBack => Preset::FlipBack,
        MotionPreset::TurnAround => Preset::TurnAround,
        MotionPreset::TurnFromSide => Preset::TurnFromSide,
        MotionPreset::DropIn => Preset::DropIn,
        MotionPreset::LiftUp => Preset::LiftUp,
        MotionPreset::PushTop => Preset::PushTop,
        MotionPreset::PushCenter => Preset::PushCenter,
        MotionPreset::PushBottom => Preset::PushBottom,
        MotionPreset::DriftAcross => Preset::DriftAcross,
        MotionPreset::HoverIn => Preset::HoverIn,
        MotionPreset::SweepUp => Preset::SweepUp,
        MotionPreset::TwistIn => Preset::TwistIn,
        MotionPreset::TiltPop => Preset::TiltPop,
        MotionPreset::Showcase => Preset::Showcase,
        MotionPreset::FlatGlide => Preset::FlatGlide,
        MotionPreset::LeanIn => Preset::LeanIn,
        MotionPreset::Dangle => Preset::Dangle,
        MotionPreset::HoistDown => Preset::HoistDown,
        MotionPreset::EdgeReveal => Preset::EdgeReveal,
        MotionPreset::RollUp => Preset::RollUp,
        MotionPreset::RiseFromAfar => Preset::RiseFromAfar,
        MotionPreset::TipUp => Preset::TipUp,
        MotionPreset::TurnAndSink => Preset::TurnAndSink,
        MotionPreset::GrandEntrance => Preset::GrandEntrance,
        MotionPreset::RiseAndGrow => Preset::RiseAndGrow,
        MotionPreset::DoubleFlip => Preset::DoubleFlip,
        MotionPreset::ZoomLookAround => Preset::ZoomLookAround,
        MotionPreset::FrontOn => Preset::FrontOn,
    }
}

uniffi::setup_scaffolding!();

fn to_engine_move(m: &CameraMove) -> engine::CameraMove {
    engine::CameraMove {
        kind: match m.kind {
            CameraMoveKind::ZoomToArea => engine::MoveKind::ZoomToArea,
            CameraMoveKind::Orbit => engine::MoveKind::Orbit,
            CameraMoveKind::PushIn => engine::MoveKind::PushIn,
            CameraMoveKind::PullBack => engine::MoveKind::PullBack,
            CameraMoveKind::Sweep => engine::MoveKind::Sweep,
            CameraMoveKind::Keyframes => engine::MoveKind::Keyframes,
        },
        start: m.start,
        end: m.end,
        amount: m.amount,
        rect: [m.x, m.y, m.w, m.h],
        keys: m
            .keys
            .iter()
            .map(|k| engine::CameraKey {
                t: k.t,
                yaw: k.yaw_deg.to_radians(),
                pitch: k.pitch_deg.to_radians(),
                roll: k.roll_deg.to_radians(),
                zoom: k.zoom,
                pan: [k.pan_x, k.pan_y],
                lens: k.lens_mm,
                focus: k.focus,
                blur: k.blur,
                ease: match k.ease {
                    CameraEase::Linear => engine::Ease::Linear,
                    CameraEase::Ease => engine::Ease::Ease,
                    CameraEase::EaseIn => engine::Ease::EaseIn,
                    CameraEase::EaseOut => engine::Ease::EaseOut,
                    CameraEase::EaseInOut => engine::Ease::EaseInOut,
                    CameraEase::Spring => engine::Ease::Spring,
                    CameraEase::Smooth => engine::Ease::Smooth,
                    CameraEase::Custom => engine::Ease::Bezier([k.x1, k.y1, k.x2, k.y2]),
                },
                mask: k.mask,
            })
            .collect(),
        hold: m.hold,
        blend: m.blend,
        blend_out: m.blend_out,
    }
}

/// A camera move's effect at output time `t`: [yaw degrees, pitch degrees, zoom (1 = resting),
/// pan x, pan y (device heights), focal length mm (50 = resting), roll degrees, focus, blur]. Used to turn a preset move into
/// editable keyframes with the same shape, and to show the keyframed camera at the playhead.
#[uniffi::export]
pub fn sample_camera_move(mv: CameraMove, t: f64) -> Vec<f32> {
    let o = engine::camera::offset_at(&[to_engine_move(&mv)], t);
    vec![
        o.yaw.to_degrees(),
        o.pitch.to_degrees(),
        1.0 / o.dist_scale.max(0.05),
        o.pan[0],
        o.pan[1],
        o.lens * 50.0,
        o.roll.to_degrees(),
        o.focus,
        o.blur,
    ]
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum RenderError {
    #[error("GPU error: {message}")]
    Gpu { message: String },
    #[error("invalid surface: {message}")]
    InvalidSurface { message: String },
    #[error("{message}")]
    InvalidInput { message: String },
}

#[derive(Clone, Copy, Debug, uniffi::Enum)]
pub enum MotionPreset {
    TiltSlide,
    Float,
    ParallaxTilt,
    ZoomToArea,
    SpinReveal,
    SlideIn,
    Static,
    OrbitGlide,
    OrbitHigh,
    OrbitLow,
    RiseUp,
    FlipForward,
    FlipBack,
    TurnAround,
    TurnFromSide,
    DropIn,
    LiftUp,
    PushTop,
    PushCenter,
    PushBottom,
    DriftAcross,
    HoverIn,
    SweepUp,
    TwistIn,
    TiltPop,
    Showcase,
    FlatGlide,
    LeanIn,
    Dangle,
    HoistDown,
    EdgeReveal,
    RollUp,
    RiseFromAfar,
    TipUp,
    TurnAndSink,
    GrandEntrance,
    RiseAndGrow,
    DoubleFlip,
    ZoomLookAround,
    FrontOn,
}

#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct Rgb {
    pub r: f32,
    pub g: f32,
    pub b: f32,
}

#[derive(Clone, Debug, uniffi::Enum)]
pub enum BackgroundKind {
    /// Fills with `bg_top`.
    Solid,
    /// `bg_top` to `bg_bottom`.
    Gradient,
    /// RGBA8 sRGB pixels, cover-fitted.
    Image { rgba: Vec<u8>, width: u32, height: u32 },
    /// The video itself, blurred and dimmed.
    BlurredVideo,
    /// Nothing behind the scene: output keeps alpha (PNG, ProRes 4444).
    Transparent,
    /// A video behind the scene; pass its frame to `render_frame_with_background`.
    Video,
}

/// Gradient colours [top, bottom] picked from a small RGBA8 thumbnail of the video (k-means).
#[uniffi::export]
pub fn auto_background_colors(rgba: Vec<u8>) -> Vec<Rgb> {
    let (top, bottom) = engine::palette::auto_gradient(&rgba);
    [top, bottom].into_iter().map(|c| Rgb { r: c[0], g: c[1], b: c[2] }).collect()
}

#[derive(Clone, Debug, uniffi::Record)]
pub struct RenderSettings {
    pub width: u32,
    pub height: u32,
    /// Width / height of the input video as displayed.
    pub screen_aspect: f32,
    pub msaa: u32,
    pub preset: MotionPreset,
    pub background: BackgroundKind,
    pub style: Style,
    /// Part of the displayed video shown on the screen: x, y, width, height (0..1, y down).
    /// `screen_aspect` must be this part's aspect.
    pub crop_x: f32,
    pub crop_y: f32,
    pub crop_w: f32,
    pub crop_h: f32,
    /// Output surfaces are 64RGBAHalf ('RGhA') holding sRGB-encoded values, for 10-bit encodes.
    /// Otherwise they are 32BGRA.
    pub ten_bit: bool,
    /// sRGB, 0..1. Gradient stops (Solid uses bg_top); also tint reflections and shadow.
    pub bg_top: Rgb,
    pub bg_bottom: Rgb,
    /// Clockwise quarter turns from the video track's preferredTransform (0..3).
    pub input_quarter_turns: u32,
}

#[uniffi::export]
pub fn default_render_settings(width: u32, height: u32, screen_aspect: f32) -> RenderSettings {
    let c = EngineConfig::new(width, height, screen_aspect);
    RenderSettings {
        width,
        height,
        screen_aspect,
        msaa: c.msaa,
        preset: MotionPreset::TiltSlide,
        background: BackgroundKind::Gradient,
        ten_bit: false,
        crop_x: 0.0,
        crop_y: 0.0,
        crop_w: 1.0,
        crop_h: 1.0,
        style: {
            let d = engine::Style::default();
            Style {
                corner_radius: d.corner_radius,
                device_scale: d.device_scale,
                shadow_softness: d.shadow_softness,
                shadow_opacity: d.shadow_opacity,
                light_angle_deg: d.light_angle_deg,
                reflection: d.reflection,
                flat: d.flat,
                screen_only: d.screen_only,
                screen_corner: d.screen_corner,
                motion_speed: d.motion_speed,
                motion_bounce: d.motion_bounce,
                ripple_size: d.ripple_size,
                ripple_color: Rgb { r: d.ripple_color[0], g: d.ripple_color[1], b: d.ripple_color[2] },
                ripple_auto_color: d.ripple_auto_color,
                ripple_shape: d.ripple_shape,
                ripple_opacity: d.ripple_opacity,
                hide_indicators: d.hide_indicators,
                auto_zoom: d.auto_zoom,
                zoom_hold: d.zoom_hold,
                motion_delay: d.motion_delay,
                device_x: d.device_x,
                device_y: d.device_y,
                device_yaw_deg: d.device_yaw_deg,
                device_pitch_deg: d.device_pitch_deg,
                device_roll_deg: d.device_roll_deg,
                device_model: String::new(),
                device_color: DeviceColor::Silver,
                device_size: DeviceSize::Pro,
                watch_band: WatchBand::Automatic,
                duo_pose: DuoPose::Open,
                duo_fold_deg: 180.0,
                duo_hinge_shade: d.duo_hinge_shade,
                lid_intro: d.lid_intro,
                key_light: d.key_light,
                key_light_auto: d.key_light_auto,
                device_logo: d.device_logo,
                island_width: 0.0,
                island_height: 0.0,
                island_y: 0.0,
                studio: Studio::Soft,
                env_intensity: d.env_intensity,
                env_yaw_deg: d.env_yaw_deg,
                env_pitch_deg: d.env_pitch_deg,
                env_contrast: d.env_contrast,
                env_background: d.env_background,
                motion_blur: d.motion_blur,
                lens_blur: d.lens_blur,
                focus_offset: d.focus_offset,
                bloom: d.bloom,
                bloom_threshold: d.bloom_threshold,
                bloom_spread: d.bloom_spread,
                screen_light: d.screen_light,
                pattern: BackgroundPattern::None,
                pattern_color: Rgb { r: d.pattern_color[0], g: d.pattern_color[1], b: d.pattern_color[2] },
                pattern_opacity: d.pattern_opacity,
                pattern_size: d.pattern_size,
                pattern_weight: d.pattern_weight,
                pattern_rotation_deg: d.pattern_rotation_deg,
                bg_video_blur: d.bg_video_blur,
                bg_video_dim: d.bg_video_dim,
                bg_image_blur: d.bg_image_blur,
                bg_image_dim: d.bg_image_dim,
                bg_gradient: GradientKind::Linear,
                bg_gradient_angle_deg: d.bg_gradient_angle_deg,
                bg_blend: BackgroundBlend::None,
                bg_blend_color: Rgb { r: d.bg_blend_color[0], g: d.bg_blend_color[1], b: d.bg_blend_color[2] },
                bg_blend_opacity: d.bg_blend_opacity,
                bg_motion: BackgroundMotion::None,
                bg_motion_speed: d.bg_motion_speed,
                bg_loop: d.bg_loop,
                bg_motion_amount: d.bg_motion_amount,
                bg_grain: d.bg_grain,
                grain_whole_frame: d.grain_whole_frame,
                bg_even: d.bg_even,
                vignette: d.vignette,
                vignette_softness: d.vignette_softness,
                hand: 0,
                hand_left: false,
                hand_pointer: true,
                hand_thumb: true,
                hand_hold: true,
                hand_both: false,
                hand_touch_screen: false,
                bg_parallax: d.bg_parallax,
                clay: d.clay,
                clay_color: Rgb { r: d.clay_color[0], g: d.clay_color[1], b: d.clay_color[2] },
                scroll_screen: d.scroll_screen,
                scroll_travel: d.scroll_travel,
                scroll_start: d.scroll_start,
                scroll_duration: d.scroll_duration,
                shadow_below: d.shadow_below,
                shadow_distance: d.shadow_distance,
                shadow_tinted: d.shadow_tinted,
                shadow_tint: Rgb { r: d.shadow_tint[0], g: d.shadow_tint[1], b: d.shadow_tint[2] },
                glow: d.glow,
                glow_color: Rgb { r: d.glow_color[0], g: d.glow_color[1], b: d.glow_color[2] },
                camera_yaw_deg: d.camera_yaw_deg,
                camera_pitch_deg: d.camera_pitch_deg,
                camera_pan_x: d.camera_pan_x,
                camera_pan_y: d.camera_pan_y,
                camera_distance: d.camera_distance,
                camera_lens: d.camera_lens,
                stage: unmap_stage(d.stage),
                stage_props: d.stage_props,
                stage_room: d.stage_room,
                stage_prop_mask: d.stage_prop_mask,
                stage_mood: unmap_stage_mood(d.stage_mood),
                screen_sharpen: d.screen_sharpen,
                custom_finish: d.custom_finish,
                custom_finish_color: Rgb { r: d.custom_finish_color[0], g: d.custom_finish_color[1], b: d.custom_finish_color[2] },
                hide_notch: d.hide_notch,
                grade_exposure: d.grade_exposure,
                grade_contrast: d.grade_contrast,
                grade_saturation: d.grade_saturation,
                lights: Vec::new(),
                room_light: d.room_light,
                real_shadows: d.real_shadows,
            }
        },
        bg_top: Rgb { r: c.bg_top[0], g: c.bg_top[1], b: c.bg_top[2] },
        bg_bottom: Rgb { r: c.bg_bottom[0], g: c.bg_bottom[1], b: c.bg_bottom[2] },
        input_quarter_turns: 0,
    }
}

/// One screen of a pre-rendered scene, for [`FrameRenderer::render_frame_scene`].
#[derive(Clone, Debug, uniffi::Record)]
pub struct SceneScreen {
    /// The recording's IOSurface; 0 leaves the screen dark, as rendered.
    pub surface: u64,
    /// Where the picture's top-left, top-right, bottom-right and bottom-left corners sit in the
    /// frame: eight numbers, x then y each, as fractions of the frame from its top left.
    pub corners: Vec<f32>,
    /// The screen's shape, width / height. The recording covers it, cropped about its middle.
    pub aspect: f32,
    /// The scene pack's gain for this screen's glow on the room.
    pub spill_gain: f32,
    /// Clockwise quarter turns that bring the stored recording upright.
    pub quarter_turns: u32,
    /// The part of the upright recording shown: x, y, width, height as fractions of it
    /// (0, 0, 1, 1 for all of it).
    pub crop: Vec<f32>,
}

#[derive(uniffi::Object)]
pub struct FrameRenderer {
    // Serialises frames: the engine has one uniform buffer and one MSAA target.
    engine: Mutex<Engine>,
    /// The hand the engine has now (what the style last asked for).
    hand: Mutex<Option<HandConfig>>,
}

impl FrameRenderer {
    /// Gives the engine the hand `style` asks for, if it isn't the one it has. A hand that
    /// can't be read is left out (and said so once per change).
    fn sync_hand(&self, engine: &mut Engine, want: Option<HandConfig>) {
        let mut have = self.hand.lock().unwrap_or_else(|e| e.into_inner());
        if *have == want {
            return;
        }
        if let Err(message) = apply_hand(engine, want.as_ref()) {
            eprintln!("hand: {message}");
            engine.set_hand(None);
        }
        *have = want;
    }
}

#[uniffi::export]
impl FrameRenderer {
    #[uniffi::constructor]
    pub fn new(settings: RenderSettings) -> Result<Arc<Self>, RenderError> {
        let mut cfg = EngineConfig::new(settings.width, settings.height, settings.screen_aspect);
        cfg.msaa = settings.msaa;
        cfg.device_model = if settings.style.screen_only { None } else { device_model(&settings.style.device_model, settings.style.watch_band) };
        cfg.preset = map_preset(settings.preset);
        let hand = hand_for(&settings.style, settings.screen_aspect);
        cfg.style = settings.style.into();
        cfg.background = match settings.background {
            BackgroundKind::Solid => Background::Solid,
            BackgroundKind::Gradient => Background::Gradient,
            BackgroundKind::Image { rgba, width, height } => {
                if rgba.len() != (width as usize) * (height as usize) * 4 {
                    return Err(RenderError::InvalidSurface { message: "background image size mismatch".into() });
                }
                Background::Image { width, height, rgba }
            }
            BackgroundKind::BlurredVideo => Background::BlurredVideo,
            BackgroundKind::Transparent => Background::Transparent,
            BackgroundKind::Video => Background::Video,
        };
        cfg.bg_top = [settings.bg_top.r, settings.bg_top.g, settings.bg_top.b];
        cfg.bg_bottom = [settings.bg_bottom.r, settings.bg_bottom.g, settings.bg_bottom.b];
        cfg.output_format =
            if settings.ten_bit { wgpu::TextureFormat::Rgba16Float } else { wgpu::TextureFormat::Bgra8UnormSrgb };
        cfg.input_quarter_turns = settings.input_quarter_turns % 4;
        let (cw, ch) = (settings.crop_w.clamp(0.05, 1.0), settings.crop_h.clamp(0.05, 1.0));
        cfg.crop = [settings.crop_x.clamp(0.0, 1.0 - cw), settings.crop_y.clamp(0.0, 1.0 - ch), cw, ch];
        let mut engine = Engine::new(cfg).map_err(|e| RenderError::Gpu { message: e.to_string() })?;
        engine.set_baked_source(Some(Arc::new(baked_stage)));
        let renderer = FrameRenderer { engine: Mutex::new(engine), hand: Mutex::new(None) };
        renderer.sync_hand(&mut renderer.engine.lock().unwrap_or_else(|e| e.into_inner()), hand);
        Ok(Arc::new(renderer))
    }

    /// Changes the look for subsequent frames without recreating the renderer.
    pub fn set_style(&self, style: Style) {
        let model = if style.screen_only { None } else { device_model(&style.device_model, style.watch_band) };
        let mut engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        engine.set_device_model(model);
        let hand = hand_for(&style, engine.config().screen_aspect);
        engine.set_style(style.into());
        self.sync_hand(&mut engine, hand);
    }

    /// The photoreal room the desk should be in, when it isn't in the stage folder (the drawn desk
    /// stands in for it).
    pub fn missing_room(&self) -> Option<String> {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).missing_room().map(Into::into)
    }

    /// Looks again for a missing room, once it's in the stage folder.
    pub fn refresh_room(&self) {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).refresh_room();
    }

    /// Sets touches for ripples and auto-zoom. Track times are seconds of the input video;
    /// `offset` is the input time at output time 0 (the trim start). `indicator_radius` is the
    /// radius of recorded indicators in screen heights (from `TouchDetector`), used to hide them.
    pub fn set_touches(&self, tracks: Vec<TouchTrack>, offset: f64, indicator_radius: f32) {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_touches(to_engine_tracks(tracks), offset, indicator_radius);
    }

    /// Draws a pointer along a Mac recording's pointer path (seconds of the input video, the tip
    /// in normalized display coordinates), `height` screen heights tall; nil or 0 draws none.
    /// Uses the touches' offset (`set_touches`).
    pub fn set_pointer(&self, path: Option<TouchTrack>, height: f32) {
        let path = path.and_then(|t| to_engine_tracks(vec![t]).into_iter().next());
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_pointer(path, height);
    }

    /// What a Mac recording scrolled, for a hand on a laptop's trackpad: at each time (seconds of
    /// the input video) how far the fingers have gone so far, right and down, in screens.
    pub fn set_scroll(&self, track: Option<TouchTrack>) {
        let track = track.and_then(|t| to_engine_tracks(vec![t]).into_iter().next());
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_scroll(track);
    }

    /// The point on the device screen under output position (x, y) (0..1) at time `t`, as
    /// normalized video coordinates, or nil when the screen is not there.
    pub fn screen_point(&self, t: f64, x: f32, y: f32) -> Option<Vec<f32>> {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).screen_point(t, x, y).map(|p| p.to_vec())
    }

    /// Where a point of the device screen (normalized video coordinates) appears in the output
    /// at time `t`, as 0..1 of the output; nil when it's behind the camera.
    pub fn frame_point(&self, t: f64, x: f32, y: f32) -> Option<Vec<f32>> {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).frame_point(t, x, y).map(|p| p.to_vec())
    }

    /// The lens blur Focus that makes what is at output point `(x, y)` (0..1, y down) sharp at
    /// time `t`: the nearest device there. Nil when no device is there.
    pub fn focus_at(&self, t: f64, x: f32, y: f32) -> Option<f32> {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).focus_at(t, x, y)
    }

    /// Where the device sits at each of `times` in an output of `aspect` (width / height), which
    /// needn't be this renderer's: 16 numbers a time, the screen's four corners then the body's
    /// as x, y pairs (0..1 of the output, y down, round from the top left); NaN while it isn't shown.
    pub fn device_outlines(&self, times: Vec<f64>, aspect: f32) -> Vec<f32> {
        let engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        times
            .iter()
            .flat_map(|&t| match engine.device_outline(t, aspect) {
                Some(corners) => corners.iter().flatten().copied().collect::<Vec<f32>>(),
                None => vec![f32::NAN; 16],
            })
            .collect()
    }

    /// Replaces the times the hands are in the picture for; with none they are there throughout.
    pub fn set_hand_spans(&self, spans: Vec<HandSpan>) {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_hand_spans(spans.into_iter().map(|s| [s.start, s.end]).collect());
    }

    /// Replaces what the hands type on a laptop's keyboard, with the style's hand.
    pub fn set_typing(&self, keys: Vec<TypedKey>) {
        let keys: Vec<_> = keys.iter().filter_map(|k| Some(engine::type_hand::TypedKey { t: k.t, key: k.key.chars().next()?, held: k.held })).collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_typing(&keys);
    }

    /// Replaces the blurred-out regions.
    pub fn set_censors(&self, regions: Vec<CensorRegion>) {
        let censors = regions
            .into_iter()
            .map(|r| engine::Censor { rect: [r.x, r.y, r.w, r.h], start: r.start, end: r.end })
            .collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_censors(censors);
    }

    /// Replaces the device moves: custom (keyframe) moves whose keys are the device's pose:
    /// yaw/pitch/roll its turn, tilt and roll; pan_x/pan_y its offset in device heights (y down);
    /// zoom its scale; lens_mm its depth as 50 * e^z (z in device heights, + toward the camera).
    pub fn set_device_moves(&self, moves: Vec<CameraMove>) {
        let moves = moves.iter().map(to_engine_move).collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_device_moves(moves);
    }

    /// The motion preset (with the style's delay, speed and bounce) as a device move of
    /// keyframes (Smooth, or Custom with a fitted curve) that looks the same, from output time 0 until it settles (at most `length`
    /// seconds). Set the Static preset in its place.
    pub fn bake_motion(&self, length: f64) -> CameraMove {
        let m = self.engine.lock().unwrap_or_else(|e| e.into_inner()).bake_motion(length);
        CameraMove {
            kind: CameraMoveKind::Keyframes,
            start: m.start,
            end: m.end,
            amount: m.amount,
            x: 0.0,
            y: 0.0,
            w: 0.0,
            h: 0.0,
            keys: m
                .keys
                .iter()
                .map(|k| {
                    let (ease, c) = match k.ease {
                        engine::Ease::Bezier(c) => (CameraEase::Custom, c),
                        _ => (CameraEase::Smooth, [0.42, 0.0, 0.58, 1.0]),
                    };
                    CameraKey {
                        t: k.t,
                        yaw_deg: k.yaw.to_degrees(),
                        pitch_deg: k.pitch.to_degrees(),
                        roll_deg: k.roll.to_degrees(),
                        zoom: k.zoom,
                        pan_x: k.pan[0],
                        pan_y: k.pan[1],
                        lens_mm: k.lens,
                        focus: k.focus,
                        blur: k.blur,
                        ease,
                        x1: c[0],
                        y1: c[1],
                        x2: c[2],
                        y2: c[3],
                        mask: k.mask,
                    }
                })
                .collect(),
            hold: m.hold,
            blend: m.blend,
            blend_out: m.blend_out,
        }
    }

    /// Replaces the device transitions at cuts (output seconds).
    pub fn set_transitions(&self, transitions: Vec<Transition>) {
        let list = transitions
            .into_iter()
            .map(|t| engine::DeviceTransition {
                at: t.at,
                duration: t.duration.max(0.1),
                kind: map_transition(t.kind),
            })
            .collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_transitions(list);
    }

    /// Sets a premultiplied sRGB RGBA8 screen-space UI chrome overlay composited onto the primary
    /// device screen. `content_rect` (`[x, y, w, h]` in `0..1` screen space) insets the recording.
    /// Empty `rgba` clears the overlay.
    pub fn set_screen_chrome(&self, width: u32, height: u32, rgba: Vec<u8>, content_rect: Vec<f32>) {
        let rect = if content_rect.len() >= 4 && content_rect[..4].iter().all(|v| v.is_finite()) {
            [content_rect[0], content_rect[1], content_rect[2], content_rect[3]]
        } else {
            [0.0, 0.0, 1.0, 1.0]
        };
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_screen_chrome(width, height, &rgba, rect);
    }

    /// Replaces the camera moves on the timeline.
    pub fn set_camera_moves(&self, moves: Vec<CameraMove>) {
        let moves = moves
            .into_iter()
            .map(|m| to_engine_move(&m))
            .collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_camera_moves(moves);
    }

    /// Replaces mid-clip rotation markers on the primary device.
    pub fn set_rotation_markers(&self, markers: Vec<RotationMarker>) {
        let list = markers.into_iter().map(map_rotation).collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_rotation_markers(list);
    }

    /// Replaces timeline fold keyframes on a foldable iPhone Duo primary device.
    pub fn set_fold_markers(&self, markers: Vec<FoldMarker>) {
        let list = markers.into_iter().map(map_fold).collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_fold_markers(list);
    }

    /// Sets the aspect ratio and display rotation of the paired outer cover video for iPhone Duo.
    pub fn set_outer_screen_info(&self, screen_aspect: f32, input_quarter_turns: u32) {
        self.engine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .set_outer_screen_info(screen_aspect, input_quarter_turns);
    }

    /// Sets world-space offset and scale for the primary device in multi-device scenes.
    pub fn set_primary_placement(&self, pos_x: f32, pos_y: f32, pos_z: f32, scale: f32) {
        self.engine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .set_primary_placement(engine::PrimaryPlacement { pos_x, pos_y, pos_z, scale });
    }

    /// Hides the primary device after `end` seconds (None: always visible).
    pub fn set_primary_visible_end(&self, end: Option<f64>) {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_primary_visible_end(end);
    }

    /// Takes the main device out of the frame over each `[starts[i], ends[i])` of output time
    /// (gaps on its track); empty shows it throughout.
    pub fn set_primary_hidden(&self, starts: Vec<f64>, ends: Vec<f64>) {
        let ranges = starts.into_iter().zip(ends).collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_primary_hidden(ranges);
    }

    /// Keeps the main device out of the frame until output time `start` (an intro card on the
    /// scene's own background); None shows it from the first frame.
    pub fn set_primary_visible_start(&self, start: Option<f64>) {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_primary_visible_start(start);
    }

    /// Replaces the additional 3D devices composited into the scene.
    pub fn set_extra_devices(&self, devices: Vec<DeviceLayerConfig>) {
        let configs = devices
            .into_iter()
            .map(|d| {
                let (cw, ch) = (d.crop_w.clamp(0.05, 1.0), d.crop_h.clamp(0.05, 1.0));
                engine::ExtraDeviceConfig {
                    screen_aspect: d.screen_aspect,
                    input_quarter_turns: d.input_quarter_turns % 4,
                    crop: [d.crop_x.clamp(0.0, 1.0 - cw), d.crop_y.clamp(0.0, 1.0 - ch), cw, ch],
                    start: d.start,
                    end: d.end,
                    pos_x: d.pos_x,
                    pos_y: d.pos_y,
                    pos_z: d.pos_z,
                    scale: d.scale,
                    yaw_deg: d.yaw_deg,
                    pitch_deg: d.pitch_deg,
                    roll_deg: d.roll_deg,
                    device_model: if d.screen_only { None } else { device_model(&d.device_model, d.watch_band) },
                    device_color: map_device_color(d.device_color),
                    device_size: map_device_size(d.device_size),
                    watch_band: d.watch_band.into(),
                    device_logo: d.device_logo,
                    flat: d.flat,
                    screen_only: d.screen_only,
                    screen_corner: d.screen_corner,
                    clay: d.clay,
                    clay_color: [d.clay_color.r, d.clay_color.g, d.clay_color.b],
                    custom_finish: d.custom_finish,
                    custom_finish_color: [d.custom_finish_color.r, d.custom_finish_color.g, d.custom_finish_color.b],
                    hide_notch: d.hide_notch,
                    corner_radius: d.corner_radius,
                    linked: d.linked,
                    preset: map_preset(d.preset),
                    motion_speed: d.motion_speed,
                    motion_bounce: d.motion_bounce,
                    enter: d.enter.map(map_transition),
                    leave: d.leave.map(map_transition),
                    rotation_markers: d.rotation_markers.into_iter().map(map_rotation).collect(),
                    censors: d.censors.into_iter().map(|r| engine::Censor { rect: [r.x, r.y, r.w, r.h], start: r.start, end: r.end }).collect(),
                    touches: to_engine_tracks(d.touches),
                    touch_offset: d.touch_offset,
                    indicator_radius: d.indicator_radius,
                    ripple_size: d.ripple_size,
                    ripple_color: [d.ripple_color.r, d.ripple_color.g, d.ripple_color.b],
                    ripple_auto_color: d.ripple_auto_color,
                    hide_indicators: d.hide_indicators,
                    device_moves: d.device_moves.iter().map(to_engine_move).collect(),
                    face_cam: d.face_cam.filter(|f| f.x.is_finite() && f.y.is_finite() && f.size.is_finite()).map(|f| engine::FaceCam {
                        x: f.x,
                        y: f.y,
                        size: f.size,
                        rounded: f.rounded,
                        ring: [f.ring.r, f.ring.g, f.ring.b],
                        ring_width: if f.ring_width.is_finite() { f.ring_width } else { 0.0 },
                    }),
                    motion_start: d.motion_start.filter(|v| v.is_finite()),
                }
            })
            .collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_extra_devices(configs);
    }

    /// Hit-tests output position `(x, y)` (0..1) onto extra device `device_index`'s screen at time `t`.
    pub fn extra_screen_point(&self, device_index: u32, t: f64, x: f32, y: f32) -> Option<Vec<f32>> {
        self.engine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .extra_screen_point(device_index as usize, t, x, y)
            .map(|p| p.to_vec())
    }

    /// Projects a point of extra device `device_index`'s screen (0..1) into output coords (0..1) at time `t`.
    pub fn extra_frame_point(&self, device_index: u32, t: f64, x: f32, y: f32) -> Option<Vec<f32>> {
        self.engine
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .extra_frame_point(device_index as usize, t, x, y)
            .map(|p| p.to_vec())
    }

    /// Renders the primary device plus any extra devices in one 3D scene pass.
    /// `extra_surfaces` entries correspond to `set_extra_devices` order (0 = inactive/skip).
    #[allow(clippy::too_many_arguments)]
    pub fn render_frame_multi(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input_surface: u64,
        extra_surfaces: Vec<u64>,
        background_surface: u64,
        output_surface: u64,
    ) -> Result<(), RenderError> {
        self.render_frame_multi_duo(t, frame_duration, max_samples, input_surface, 0, extra_surfaces, background_surface, output_surface)
    }

    /// Renders the primary device (with optional separate `outer_surface` for iPhone Duo's outer
    /// cover screen, 0 = share `input_surface`) plus any extra devices in one 3D scene pass.
    #[allow(clippy::too_many_arguments)]
    pub fn render_frame_multi_duo(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input_surface: u64,
        outer_surface: u64,
        extra_surfaces: Vec<u64>,
        background_surface: u64,
        output_surface: u64,
    ) -> Result<(), RenderError> {
        let engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        let input = unsafe { apple::wrap_surface(&engine, input_surface, false)? };
        let outer = if outer_surface == 0 {
            None
        } else {
            Some(unsafe { apple::wrap_surface(&engine, outer_surface, false)? })
        };
        let mut extra_textures: Vec<Option<wgpu::Texture>> = Vec::with_capacity(extra_surfaces.len());
        for ptr in extra_surfaces {
            if ptr == 0 {
                extra_textures.push(None);
            } else {
                extra_textures.push(Some(unsafe { apple::wrap_surface(&engine, ptr, false)? }));
            }
        }
        let background = if background_surface == 0 {
            None
        } else {
            Some(unsafe { apple::wrap_surface(&engine, background_surface, false)? })
        };
        let output = unsafe { apple::wrap_surface(&engine, output_surface, true)? };
        let cfg = engine.config();
        if output.width() != cfg.width || output.height() != cfg.height {
            return Err(RenderError::InvalidSurface {
                message: format!("output is {}x{}, expected {}x{}", output.width(), output.height(), cfg.width, cfg.height),
            });
        }
        let extra_views: Vec<Option<wgpu::TextureView>> = extra_textures
            .iter()
            .map(|opt| opt.as_ref().map(|tex| tex.create_view(&Default::default())))
            .collect();
        let extra_refs: Vec<Option<&wgpu::TextureView>> = extra_views.iter().map(|v| v.as_ref()).collect();
        let outer_view = outer.as_ref().map(|o| o.create_view(&Default::default()));
        let bg_view = background.as_ref().map(|b| b.create_view(&Default::default()));
        let idx = engine.render_multi_duo(
            t,
            frame_duration,
            max_samples,
            &input.create_view(&Default::default()),
            outer_view.as_ref(),
            &extra_refs,
            bg_view.as_ref(),
            &output.create_view(&Default::default()),
        );
        engine.wait(idx);
        Ok(())
    }

    /// Renders one frame of a pre-rendered scene: `plate_surface` is the room with dark screens,
    /// `matte_surface` each screen's coverage (grey, stacked top to bottom in `screens` order) and
    /// `spill_surface` each screen's glow on the room (side by side, square-root encoded; 0 for
    /// none). Each screen's recording is put on it through its corners. `brightness` 1 shows a
    /// recording's white as the frame's white. `view` is the part of the plate the output shows:
    /// x, y, width, height as fractions of it (0, 0, 1, 1 for all of it).
    #[allow(clippy::too_many_arguments)]
    pub fn render_frame_scene(
        &self,
        t: f64,
        plate_surface: u64,
        matte_surface: u64,
        spill_surface: u64,
        screens: Vec<SceneScreen>,
        brightness: f32,
        view: Vec<f32>,
        output_surface: u64,
    ) -> Result<(), RenderError> {
        let view: [f32; 4] = view.as_slice().try_into().map_err(|_| RenderError::InvalidInput {
            message: format!("the view has {} numbers, expected 4 (x, y, width, height)", view.len()),
        })?;
        let engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        let wrap = |ptr: u64| -> Result<wgpu::TextureView, RenderError> {
            Ok(unsafe { apple::wrap_surface(&engine, ptr, false)? }.create_view(&Default::default()))
        };
        let plate = wrap(plate_surface)?;
        let matte = wrap(matte_surface)?;
        let spill = if spill_surface == 0 { None } else { Some(wrap(spill_surface)?) };
        let mut recordings: Vec<Option<wgpu::TextureView>> = Vec::with_capacity(screens.len());
        for s in &screens {
            if s.corners.len() != 8 {
                return Err(RenderError::InvalidInput { message: format!("a screen has {} corner numbers, expected 8", s.corners.len()) });
            }
            if s.crop.len() != 4 || s.crop[2] <= 0.0 || s.crop[3] <= 0.0 {
                return Err(RenderError::InvalidInput { message: format!("a screen's crop is {:?}, expected x, y, width, height", s.crop) });
            }
            recordings.push(if s.surface == 0 { None } else { Some(wrap(s.surface)?) });
        }
        let output = unsafe { apple::wrap_surface(&engine, output_surface, true)? };
        let cfg = engine.config();
        if output.width() != cfg.width || output.height() != cfg.height {
            return Err(RenderError::InvalidSurface {
                message: format!("output is {}x{}, expected {}x{}", output.width(), output.height(), cfg.width, cfg.height),
            });
        }
        let plate_screens: Vec<engine::PlateScreen> = screens
            .iter()
            .zip(&recordings)
            .map(|(s, recording)| {
                let c = &s.corners;
                engine::PlateScreen {
                    recording: recording.as_ref(),
                    corners: [[c[0], c[1]], [c[2], c[3]], [c[4], c[5]], [c[6], c[7]]],
                    aspect: s.aspect,
                    spill_gain: s.spill_gain,
                    quarter_turns: s.quarter_turns,
                    crop: [s.crop[0], s.crop[1], s.crop[2], s.crop[3]],
                }
            })
            .collect();
        let frame = engine::PlateFrame { plate: &plate, matte: &matte, spill: spill.as_ref(), screens: &plate_screens, brightness, view };
        let idx = engine.render_plate(t, &frame, &output.create_view(&Default::default()));
        engine.wait(idx);
        Ok(())
    }

    /// Replaces the title and card layers.
    pub fn set_overlays(&self, layers: Vec<OverlayLayer>) {
        let layers = layers
            .into_iter()
            .map(|l| engine::OverlayLayer {
                rgba: l.rgba,
                width: l.width,
                height: l.height,
                x: l.x,
                y: l.y,
                size: l.size,
                start: l.start,
                end: l.end,
                anim_in: map_anim(l.anim_in),
                anim_out: map_anim(l.anim_out),
                dur_in: l.dur_in,
                dur_out: l.dur_out,
                depth: match l.depth {
                    LayerDepth::Front => engine::Depth::Front,
                    LayerDepth::Back => engine::Depth::Back,
                    LayerDepth::Scene => engine::Depth::Scene,
                },
                pieces: l
                    .pieces
                    .iter()
                    .map(|p| engine::Piece { rect: [p.x, p.y, p.w, p.h], letter: p.letter, word: p.word, line: p.line })
                    .collect(),
                rotation_deg: if l.rotation_deg.is_finite() { l.rotation_deg } else { 0.0 },
                anchor: l.anchor.as_deref().and_then(|a| match a {
                    [x, y] if x.is_finite() && y.is_finite() => Some([*x, *y]),
                    _ => None,
                }),
                keep_in_frame: l.keep_in_frame,
                line_to: l.line_to.map(|i| i as usize),
            })
            .collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_overlays(layers);
    }

    /// Replaces the controls picked out on the main device's screen.
    pub fn set_highlights(&self, highlights: Vec<ScreenHighlight>) {
        let highlights = highlights
            .into_iter()
            .filter(|h| [h.x, h.y, h.w, h.h].iter().all(|v| v.is_finite()) && h.end > h.start)
            .map(|h| engine::Highlight {
                rect: [h.x, h.y, h.w, h.h],
                start: h.start,
                end: h.end,
                color: [h.r, h.g, h.b],
                width: if h.width.is_finite() { h.width } else { 0.0 },
                pad: if h.pad.is_finite() { h.pad } else { 0.0 },
                radius: if h.radius.is_finite() { h.radius } else { 0.0 },
                dim: if h.dim.is_finite() { h.dim } else { 0.0 },
            })
            .collect();
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_highlights(highlights);
    }

    /// Changes the motion preset for subsequent frames.
    pub fn set_preset(&self, preset: MotionPreset) {
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_preset(map_preset(preset));
    }

    /// Lights the device with a Radiance `.hdr` image instead of the style's studio; an empty
    /// path goes back to the studio. Loaded files are cached for the process.
    pub fn set_environment_hdr(&self, path: String) -> Result<(), RenderError> {
        let env = if path.is_empty() { None } else { Some(environment_hdr(&path)?) };
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_environment_hdr(env);
        Ok(())
    }

    /// Lights the device with a picture (sRGB RGBA8, an equirectangular panorama ideally)
    /// instead of the style's studio. Empty pixels go back to the studio.
    pub fn set_environment_image(&self, width: u32, height: u32, rgba: Vec<u8>) -> Result<(), RenderError> {
        let env = if rgba.is_empty() {
            None
        } else {
            let map = engine::envmap::from_srgb8(width, height, &rgba).map_err(|message| RenderError::InvalidSurface { message })?;
            Some(std::sync::Arc::new(map))
        };
        self.engine.lock().unwrap_or_else(|e| e.into_inner()).set_environment_hdr(env);
        Ok(())
    }

    /// `render_frame_blurred` with this frame of the background video (`BackgroundKind::Video`):
    /// `background_surface` is an IOSurfaceRef (32BGRA), or 0 to show none.
    pub fn render_frame_with_background(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input_surface: u64,
        background_surface: u64,
        output_surface: u64,
    ) -> Result<(), RenderError> {
        let engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        let input = unsafe { apple::wrap_surface(&engine, input_surface, false)? };
        let background = if background_surface == 0 {
            None
        } else {
            Some(unsafe { apple::wrap_surface(&engine, background_surface, false)? })
        };
        let output = unsafe { apple::wrap_surface(&engine, output_surface, true)? };
        let cfg = engine.config();
        if output.width() != cfg.width || output.height() != cfg.height {
            return Err(RenderError::InvalidSurface {
                message: format!("output is {}x{}, expected {}x{}", output.width(), output.height(), cfg.width, cfg.height),
            });
        }
        let bg_view = background.as_ref().map(|b| b.create_view(&Default::default()));
        let idx = engine.render_with_background(
            t,
            frame_duration,
            max_samples,
            &input.create_view(&Default::default()),
            bg_view.as_ref(),
            &output.create_view(&Default::default()),
        );
        engine.wait(idx);
        Ok(())
    }

    /// `render_frame` with motion blur: sub-frames across the style's shutter share of
    /// `frame_duration` (seconds) are averaged, up to `max_samples` (more only where things move).
    pub fn render_frame_blurred(
        &self,
        t: f64,
        frame_duration: f64,
        max_samples: u32,
        input_surface: u64,
        output_surface: u64,
    ) -> Result<(), RenderError> {
        let engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        let input = unsafe { apple::wrap_surface(&engine, input_surface, false)? };
        let output = unsafe { apple::wrap_surface(&engine, output_surface, true)? };
        let cfg = engine.config();
        if output.width() != cfg.width || output.height() != cfg.height {
            return Err(RenderError::InvalidSurface {
                message: format!("output is {}x{}, expected {}x{}", output.width(), output.height(), cfg.width, cfg.height),
            });
        }
        let idx = engine.render_blurred(
            t,
            frame_duration,
            max_samples,
            &input.create_view(&Default::default()),
            &output.create_view(&Default::default()),
        );
        engine.wait(idx);
        Ok(())
    }

    /// Renders the frame at time `t` (seconds) and blocks until the GPU has finished writing it.
    ///
    /// `input_surface` and `output_surface` are `IOSurfaceRef` pointers (not retained by the
    /// caller for us; they must stay alive for the duration of the call). Both must be 32BGRA;
    /// the output must be `width x height`.
    pub fn render_frame(&self, t: f64, input_surface: u64, output_surface: u64) -> Result<(), RenderError> {
        let engine = self.engine.lock().unwrap_or_else(|e| e.into_inner());
        let input = unsafe { apple::wrap_surface(&engine, input_surface, false)? };
        let output = unsafe { apple::wrap_surface(&engine, output_surface, true)? };
        let cfg = engine.config();
        if output.width() != cfg.width || output.height() != cfg.height {
            return Err(RenderError::InvalidSurface {
                message: format!("output is {}x{}, expected {}x{}", output.width(), output.height(), cfg.width, cfg.height),
            });
        }
        let idx = engine.render(
            t,
            &input.create_view(&Default::default()),
            &output.create_view(&Default::default()),
        );
        engine.wait(idx);
        Ok(())
    }
}

#[cfg(target_vendor = "apple")]
mod apple {
    use super::RenderError;
    use engine::wgpu;
    use engine::Engine;
    use objc2_io_surface::IOSurfaceRef;
    use objc2_metal::{MTLDevice, MTLPixelFormat, MTLStorageMode, MTLTextureDescriptor, MTLTextureType, MTLTextureUsage};

    const BGRA: u32 = u32::from_be_bytes(*b"BGRA");
    const RGBA_HALF: u32 = u32::from_be_bytes(*b"RGhA");

    /// Wraps an IOSurface as a wgpu texture sharing its memory.
    ///
    /// # Safety
    /// `ptr` must be a live `IOSurfaceRef`.
    pub unsafe fn wrap_surface(engine: &Engine, ptr: u64, render_target: bool) -> Result<wgpu::Texture, RenderError> {
        let invalid = |m: &str| RenderError::InvalidSurface { message: m.to_string() };
        if ptr == 0 {
            return Err(invalid("null IOSurface"));
        }
        let surface: &IOSurfaceRef = unsafe { &*(ptr as usize as *const IOSurfaceRef) };
        let (mtl_format, wgpu_format) = match surface.pixel_format() {
            BGRA => (MTLPixelFormat::BGRA8Unorm_sRGB, wgpu::TextureFormat::Bgra8UnormSrgb),
            RGBA_HALF if render_target => (MTLPixelFormat::RGBA16Float, wgpu::TextureFormat::Rgba16Float),
            other => return Err(invalid(&format!("pixel format {other:#x}, expected BGRA (or RGhA output)"))),
        };
        if render_target && wgpu_format != engine.config().output_format {
            return Err(invalid("output surface format does not match the renderer's ten_bit setting"));
        }
        let (w, h) = (surface.width(), surface.height());

        let hal_device = unsafe { engine.device().as_hal::<wgpu::hal::api::Metal>() }
            .ok_or_else(|| RenderError::Gpu { message: "not a Metal device".into() })?;
        let desc = unsafe {
            MTLTextureDescriptor::texture2DDescriptorWithPixelFormat_width_height_mipmapped(
                mtl_format,
                w,
                h,
                false,
            )
        };
        desc.setStorageMode(MTLStorageMode::Shared);
        desc.setUsage(if render_target {
            MTLTextureUsage::RenderTarget | MTLTextureUsage::ShaderRead
        } else {
            MTLTextureUsage::ShaderRead
        });
        let raw = hal_device
            .raw_device()
            .newTextureWithDescriptor_iosurface_plane(&desc, surface, 0)
            .ok_or_else(|| invalid("Metal could not create a texture for this IOSurface"))?;
        drop(hal_device);

        let size = wgpu::Extent3d { width: w as u32, height: h as u32, depth_or_array_layers: 1 };
        let hal_texture = unsafe {
            wgpu::hal::metal::Device::texture_from_raw(
                raw,
                wgpu_format,
                MTLTextureType::Type2D,
                1,
                1,
                wgpu::hal::CopyExtent { width: size.width, height: size.height, depth: 1 },
                None,
            )
        };
        let usage = if render_target {
            wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING
        } else {
            wgpu::TextureUsages::TEXTURE_BINDING
        };
        Ok(unsafe {
            engine.device().create_texture_from_hal::<wgpu::hal::api::Metal>(
                hal_texture,
                &wgpu::TextureDescriptor {
                    label: Some("iosurface"),
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu_format,
                    usage,
                    view_formats: &[],
                },
                if render_target { wgpu::TextureUses::UNINITIALIZED } else { wgpu::TextureUses::RESOURCE },
            )
        })
    }
}

static STAGE_FOLDER: Mutex<Option<std::path::PathBuf>> = Mutex::new(None);

/// Where baked rooms (`<name>/stage.bin` with its `atlas_N.png`) are found. Set once at launch,
/// before renderers are made. Without it, or without a room's folder, the desk is the procedural one.
#[uniffi::export]
pub fn set_stage_pack_folder(path: String) {
    *STAGE_FOLDER.lock().unwrap_or_else(|e| e.into_inner()) = Some(path.into());
}

/// The rooms read for small pictures (thumbnails, drawn a stage after another whenever a project
/// opens), newest last: about 25 MB each, as many as there are stages.
static SMALL_ROOMS: Mutex<Vec<(std::path::PathBuf, engine::baked::BakedStage)>> = Mutex::new(Vec::new());
const SMALL_ROOMS_KEPT: usize = 6;

/// Reads a baked room from the stage folder. Each renderer keeps its own copy on the GPU, so
/// only the small ones are held here.
fn baked_stage(name: &str, height: u32) -> Option<engine::baked::BakedStage> {
    let room = STAGE_FOLDER.lock().unwrap_or_else(|e| e.into_inner()).clone()?.join(name);
    if !room.join("stage.bin").is_file() {
        return None;
    }
    let small = height <= engine::baked::SMALL;
    let kept = || SMALL_ROOMS.lock().unwrap_or_else(|e| e.into_inner());
    if small {
        let mut kept = kept();
        if let Some(i) = kept.iter().position(|(p, _)| *p == room) {
            let hit = kept.remove(i);
            kept.push(hit.clone());
            return Some(hit.1);
        }
    }
    let read = engine::baked::load(&room, height).map_err(|e| eprintln!("[baked-stage] {name}: {e}")).ok()?;
    if small {
        let mut kept = kept();
        kept.retain(|(p, _)| *p != room);
        kept.push((room, read.clone()));
        let over = kept.len().saturating_sub(SMALL_ROOMS_KEPT);
        kept.drain(..over);
    }
    Some(read)
}

static DEVICE_FOLDER: Mutex<Option<std::path::PathBuf>> = Mutex::new(None);
type ModelCache = std::collections::HashMap<String, Option<Arc<engine::model::DeviceModel>>>;
static DEVICE_MODELS: Mutex<Option<ModelCache>> = Mutex::new(None);

/// Where device models (`<id>.glb`) are found. Set once at launch, before renderers are made.
#[uniffi::export]
pub fn set_device_model_folder(path: String) {
    *DEVICE_FOLDER.lock().unwrap_or_else(|e| e.into_inner()) = Some(path.into());
    // Forget the models read from the old folder; keep the registered pictures.
    if let Some(cache) = DEVICE_MODELS.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
        cache.retain(|id, _| id.starts_with(BEZEL_PREFIX) || id.starts_with(engine::frames::MODEL_PREFIX));
    }
}

/// Makes a device picture (a product bezel) available as the device model `bezel:<id>`:
/// `rgba` is `width` × `height` premultiplied RGBA8 (sRGB, rows from the top), `hole` its clear
/// screen (x, y, width, height in pixels from the top left) with corners of `corner` pixels.
/// Registering the same id again replaces it; renderers made after pick it up.
#[uniffi::export]
pub fn register_bezel(id: String, width: u32, height: u32, rgba: Vec<u8>, hole: Vec<f32>, corner: f32) -> Result<(), RenderError> {
    if hole.len() != 4 {
        return Err(RenderError::InvalidInput { message: format!("bezel {id}: hole needs 4 numbers, got {}", hole.len()) });
    }
    let model = engine::model::DeviceModel::from_bezel(width, height, rgba, [hole[0], hole[1], hole[2], hole[3]], corner)
        .map_err(|message| RenderError::InvalidInput { message })?;
    let mut cache = DEVICE_MODELS.lock().unwrap_or_else(|e| e.into_inner());
    cache.get_or_insert_with(Default::default).insert(format!("{BEZEL_PREFIX}{id}"), Some(Arc::new(model)));
    Ok(())
}

/// Draws `size` from a measured model (a `BCLM` file's bytes, see `engine::measured`) in place
/// of the drawn one. Renderers made after pick it up.
#[uniffi::export]
pub fn register_device_model(size: DeviceSize, bytes: Vec<u8>) -> Result<(), RenderError> {
    engine::measured::register(map_device_size(size), &bytes).map_err(|message| RenderError::InvalidInput { message })
}

/// Whether a device picture is registered as `bezel:<id>`.
#[uniffi::export]
pub fn bezel_registered(id: String) -> bool {
    let cache = DEVICE_MODELS.lock().unwrap_or_else(|e| e.into_inner());
    cache.as_ref().is_some_and(|c| matches!(c.get(&format!("{BEZEL_PREFIX}{id}")), Some(Some(_))))
}

const BEZEL_PREFIX: &str = "bezel:";

/// One of Orbito's own device frames (see `engine::frames`), as a picker lists it.
#[derive(uniffi::Record, Clone, Debug)]
pub struct BuiltinFrame {
    /// The device model id that draws it: `frame:<device>/<colour>[/landscape]`.
    pub model_id: String,
    pub device: String,
    pub color: String,
    /// "iPhone", "iPad", "Mac", "Watch", "Android" or "Other".
    pub category: String,
    /// Whether the device is also held the other way round (a phone, not a desktop).
    pub turns: bool,
    pub landscape: bool,
    /// The picture's size in pixels.
    pub width: u32,
    pub height: u32,
    /// The screen hole in pixels from the top left: x, y, width, height.
    pub screen: Vec<f32>,
    pub screen_corner: f32,
}

/// Every frame Orbito draws itself: each device in each of its colours, both ways round where
/// it turns. Nothing is drawn to list them.
#[uniffi::export]
pub fn builtin_frames() -> Vec<BuiltinFrame> {
    use engine::frames::{layout, model_id, FrameKind};
    let mut out = Vec::new();
    for kind in FrameKind::ALL {
        for &color in kind.colors() {
            for landscape in [false, true] {
                if landscape && !kind.turns() {
                    continue;
                }
                let (width, height, hole, screen_corner) = layout(kind, landscape);
                out.push(BuiltinFrame {
                    model_id: model_id(kind, color, landscape),
                    device: kind.name().to_string(),
                    color: color.to_string(),
                    category: kind.category().to_string(),
                    turns: kind.turns(),
                    landscape,
                    width,
                    height,
                    screen: hole.to_vec(),
                    screen_corner,
                });
            }
        }
    }
    out
}

/// The model with this id, loaded once and shared by every renderer. None for an empty id, or
/// when it can't be loaded (logged once); the procedural phone is drawn then.
fn device_model(id: &str, band: WatchBand) -> Option<Arc<engine::model::DeviceModel>> {
    if id.is_empty() {
        return None;
    }
    let mut cache = DEVICE_MODELS.lock().unwrap_or_else(|e| e.into_inner());
    let cache = cache.get_or_insert_with(Default::default);
    // The catalogue ID still denotes the case. Cache only the most recent
    // strap texture per case so browsing bands cannot retain 22 full 3x frames.
    let band_key = id.starts_with("frame:apple-watch-ultra-4/").then(|| format!("{id}#{band:?}"));
    let key = band_key.as_deref().unwrap_or(id);
    if let Some(m) = cache.get(key) {
        return m.clone();
    }
    // A picture is registered by the host (`register_bezel`), never read from the folder.
    if id.starts_with(BEZEL_PREFIX) {
        eprintln!("[device-model] {id} isn't registered");
        return None;
    }
    // One of Orbito's own frames is drawn the first time it's asked for.
    if id.starts_with(engine::frames::MODEL_PREFIX) {
        let drawn = engine::frames::parse_model_id(id).and_then(|(kind, color, landscape)| {
            let f = engine::frames::draw_with_band(kind, color, landscape, band.into());
            engine::model::DeviceModel::from_bezel(f.width, f.height, f.rgba, f.hole, f.corner).ok().map(Arc::new)
        });
        if drawn.is_none() {
            eprintln!("[device-model] no frame {id}");
        }
        if band_key.is_some() {
            cache.retain(|k, _| !k.starts_with(id));
        }
        cache.insert(key.to_string(), drawn.clone());
        return drawn;
    }
    let folder = DEVICE_FOLDER.lock().unwrap_or_else(|e| e.into_inner()).clone();
    let loaded = match folder {
        None => {
            eprintln!("[device-model] no folder set; can't load {id}");
            None
        }
        // (an id is a name in that folder: a project or template from elsewhere can't lead out of it)
        Some(_) if id.contains('/') || id.contains("..") => {
            eprintln!("[device-model] not a model's name: {id}");
            None
        }
        Some(dir) => {
            let path = dir.join(format!("{id}.glb"));
            match engine::model::DeviceModel::load(&path) {
                Ok(m) => Some(Arc::new(m)),
                Err(e) => {
                    eprintln!("[device-model] {e}");
                    None
                }
            }
        }
    };
    cache.insert(id.to_string(), loaded.clone());
    loaded
}

static HAND_FOLDER: Mutex<Option<String>> = Mutex::new(None);

/// Where the hand's files are (`tools/hands` writes them): `hand_r.glb`, `hand_detail.png`,
/// `hand_<skin>.png` for each skin (any of the pictures may be a JPEG), `grip.txt` and one more
/// `grip_<phone>.txt` for each other phone, `side*.txt` for those on their sides, `tablet_*.txt`,
/// `duo*.txt`, `lid.txt`, `trackpad.txt`, `keyboard.txt` and `pointer.txt`. Set once at launch; without it no style shows a hand.
#[uniffi::export]
pub fn set_hand_folder(path: String) {
    *HAND_FOLDER.lock().unwrap_or_else(|e| e.into_inner()) = if path.is_empty() { None } else { Some(path) };
}

/// A hand round the main device.
#[derive(Clone, Debug, PartialEq)]
struct HandConfig {
    folder: String,
    /// The skin's file in the folder.
    skin: &'static str,
    /// The grip's file: the hand that holds the device.
    grip: &'static str,
    /// The device: laptops share a file, and the hand is scaled to each.
    size: DeviceSize,
    /// The holding hand is the left (the pointing one is then the right).
    left: bool,
    /// A second hand reaches in to press the touches the thumb can't reach.
    pointer: bool,
    /// The holding hand's thumb presses the touches it can reach.
    thumb: bool,
    /// No hand holds the device: the pointing one (then the left if `left`) presses every touch.
    /// A laptop's touches the screen.
    points: bool,
    /// Two hands hold an open Duo.
    both: bool,
}

/// The file of the hand that opens a laptop's lid: a `Pointer`, not a grip.
const LID: &str = "lid.txt";
/// And of the same hand on its trackpad.
const TRACKPAD: &str = "trackpad.txt";
/// And of either hand on its keyboard.
const KEYBOARD: &str = "keyboard.txt";

/// The hand a style asks for: only round a 3D phone or tablet, or to open a laptop and use it. `aspect` is the screen's: a phone
/// turned on its side and a tablet are held by their side edge.
fn hand_for(style: &Style, aspect: f32) -> Option<HandConfig> {
    let skin = match style.hand {
        1 => "hand_light.png",
        2 => "hand_medium.png",
        3 => "hand_dark.png",
        4 => "hand_fair.png",
        5 => "hand_brown.png",
        6 => "hand_deep.png",
        _ => return None,
    };
    if style.flat || style.screen_only || style.device_model.starts_with(BEZEL_PREFIX) || style.device_model.starts_with(engine::frames::MODEL_PREFIX) {
        return None;
    }
    let folder = HAND_FOLDER.lock().unwrap_or_else(|e| e.into_inner()).clone()?;
    if style.device_size == DeviceSize::Duo {
        // By its right half, with the right hand: the left one would have to let go as it opens.
        return Some(HandConfig { folder, skin, size: style.device_size, grip: "duo.txt", left: false, pointer: style.hand_pointer, thumb: false, points: false, both: style.hand_both });
    }
    if matches!(style.device_size, DeviceSize::Laptop | DeviceSize::Laptop16 | DeviceSize::LaptopOled | DeviceSize::Laptop16Oled) {
        // Nothing to hold: the hand opens the lid, and is on the trackpad while the pointer moves.
        return Some(HandConfig { folder, skin, size: style.device_size, grip: LID, left: style.hand_left, pointer: style.hand_pointer && !style.hand_touch_screen, thumb: false, points: style.hand_touch_screen, both: false });
    }
    let (upright, sideways) = match style.device_size {
        DeviceSize::Pro => ("grip.txt", "side.txt"),
        DeviceSize::Iphone17 => ("grip_17.txt", "side_17.txt"),
        DeviceSize::Air => ("grip_air.txt", "side_air.txt"),
        DeviceSize::Android => ("grip_pixel.txt", "side_pixel.txt"),
        DeviceSize::ProMax => ("grip_max.txt", "side_max.txt"),
        DeviceSize::PixelXl => ("grip_pixel_xl.txt", "side_pixel_xl.txt"),
        DeviceSize::Galaxy => ("grip_galaxy.txt", "side_galaxy.txt"),
        _ => return None,
    };
    // Any phone with a tablet's screen is drawn as an iPad.
    let grip = match (engine::mesh::is_tablet(aspect), aspect > 1.0) {
        (false, false) => upright,
        (false, true) => sideways,
        (true, wide) => match (engine::mesh::tablet_long_mm(aspect) > 260.0, wide) {
            (true, false) => "tablet_13.txt",
            (true, true) => "tablet_13_wide.txt",
            (false, false) => "tablet_11.txt",
            (false, true) => "tablet_11_wide.txt",
        },
    };
    let points = !style.hand_hold;
    Some(HandConfig { folder, skin, size: style.device_size, grip, left: style.hand_left, pointer: style.hand_pointer || points, thumb: style.hand_thumb && !points, points, both: false })
}

fn apply_hand(engine: &mut Engine, hand: Option<&HandConfig>) -> Result<(), String> {
    let Some(c) = hand else {
        engine.set_hand(None);
        return Ok(());
    };
    let assets = hand_assets(&c.folder)?;
    let skin = hand_picture(&c.folder, c.skin)?;
    if (skin.1, skin.2) != (assets.detail.1, assets.detail.2) {
        return Err(format!("{}: not the size of the hand's detail map", c.skin));
    }
    if c.grip == LID {
        let read = |name: &str| {
            let text = std::fs::read_to_string(std::path::Path::new(&c.folder).join(name)).map_err(|e| format!("{name}: {e}"))?;
            engine::hand::Pointer::parse(&text).map_err(|e| format!("{name}: {e}"))
        };
        engine.set_hand(Some(engine::HandSetup {
            model: assets.model.clone(),
            hold: None,
            hold_tall: None,
            both: false,
            thumb: false,
            pointer: Some((read(LID)?, c.left)),
            trackpad: if c.pointer { Some(read(TRACKPAD)?) } else { None },
            // (a folder of before there was typing has none)
            keyboard: read(KEYBOARD).ok(),
            touch: if c.points { Some(read("pointer.txt")?) } else { None },
            device_height: 0.212,
            skin_rgba: &skin.0,
            detail_rgba: &assets.detail.0,
            skin_width: skin.1,
            skin_height: skin.2,
        }));
        return Ok(());
    }
    // The phone's own grip, or the usual one where the folder has none.
    let grip = hand_grip(&c.folder, c.grip).or_else(|e| if c.grip.starts_with("grip_") { hand_grip(&c.folder, "grip.txt") } else { Err(e) })?;
    let pointer = if c.pointer { assets.pointer.clone().map(|p| (p, c.left == c.points)) } else { None };
    let device_height = grip.device_height;
    engine.set_hand(Some(engine::HandSetup {
        model: assets.model.clone(),
        hold: (!c.points).then_some((grip, c.left)),
        hold_tall: if c.grip == "duo.txt" { Some(hand_grip(&c.folder, "duo_tall.txt")?) } else { None },
        both: c.both,
        thumb: c.thumb,
        pointer,
        trackpad: None,
        keyboard: None,
        touch: None,
        device_height,
        skin_rgba: &skin.0,
        detail_rgba: &assets.detail.0,
        skin_width: skin.1,
        skin_height: skin.2,
    }));
    Ok(())
}

struct HandAssets {
    model: Arc<engine::hand::HandModel>,
    detail: Arc<(Vec<u8>, u32, u32)>,
    pointer: Option<engine::hand::Pointer>,
}

static HAND_CACHE: Mutex<Option<std::collections::HashMap<String, Arc<HandAssets>>>> = Mutex::new(None);
static HAND_PICTURES: Mutex<Option<std::collections::HashMap<String, Arc<(Vec<u8>, u32, u32)>>>> = Mutex::new(None);

fn hand_assets(folder: &str) -> Result<Arc<HandAssets>, String> {
    if let Some(a) = HAND_CACHE.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_with(Default::default).get(folder) {
        return Ok(a.clone());
    }
    let dir = std::path::Path::new(folder);
    let model = Arc::new(engine::hand::HandModel::load(&dir.join("hand_r.glb"))?);
    let detail = hand_picture(folder, "hand_detail.png")?;
    let pointer = match std::fs::read_to_string(dir.join("pointer.txt")) {
        Ok(text) => Some(engine::hand::Pointer::parse(&text)?),
        Err(_) => None,
    };
    let a = Arc::new(HandAssets { model, detail, pointer });
    HAND_CACHE.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_with(Default::default).insert(folder.to_string(), a.clone());
    Ok(a)
}

fn hand_grip(folder: &str, name: &str) -> Result<engine::hand::Grip, String> {
    let path = std::path::Path::new(folder).join(name);
    engine::hand::Grip::parse(&std::fs::read_to_string(&path).map_err(|e| format!("{}: {e}", path.display()))?)
}

/// A picture in the hand's folder as sRGB RGBA8, rows from the top (`engine::hand::picture`), kept.
fn hand_picture(folder: &str, name: &str) -> Result<Arc<(Vec<u8>, u32, u32)>, String> {
    let key = std::path::Path::new(folder).join(name).to_string_lossy().into_owned();
    if let Some(p) = HAND_PICTURES.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_with(Default::default).get(&key) {
        return Ok(p.clone());
    }
    let p = Arc::new(engine::hand::picture(std::path::Path::new(folder), name)?);
    HAND_PICTURES.lock().unwrap_or_else(|e| e.into_inner()).get_or_insert_with(Default::default).insert(key, p.clone());
    Ok(p)
}

static HDR_CACHE: Mutex<Option<std::collections::HashMap<String, Arc<engine::envmap::EnvMap>>>> = Mutex::new(None);

fn environment_hdr(path: &str) -> Result<Arc<engine::envmap::EnvMap>, RenderError> {
    let mut cache = HDR_CACHE.lock().unwrap_or_else(|e| e.into_inner());
    let cache = cache.get_or_insert_with(Default::default);
    if let Some(m) = cache.get(path) {
        return Ok(m.clone());
    }
    let m = Arc::new(
        engine::envmap::load_hdr(std::path::Path::new(path)).map_err(|message| RenderError::InvalidSurface { message })?,
    );
    cache.insert(path.to_string(), m.clone());
    Ok(m)
}
