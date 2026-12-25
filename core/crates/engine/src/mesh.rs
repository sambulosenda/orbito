//! Procedural phone: a rounded-rectangle body with rounded front/back edges, a black glass
//! front, and a separate screen surface the video is textured onto. The hardware on the body
//! (cameras, buttons, ports) is in `hardware.rs`.

use bytemuck::{Pod, Zeroable};
use glam::{Vec2, Vec3};

pub const MAT_FRAME: f32 = 0.0;
pub const MAT_GLASS: f32 = 1.0;
pub const MAT_BACK: f32 = 2.0;
/// A loaded model's part: lit from the vertex's own `color` and `pbr`.
pub const MAT_PBR: f32 = 3.0;
/// A MAT_PBR part seen through a flat pane of glass (the inside of a camera): the pane's own
/// sharp reflection is laid over it.
pub const MAT_GLAZED: f32 = 4.0;
/// Recessed camera optics: UV is a unit disc; PBR stores pupil radius and optical depth.
pub const MAT_OPTIC: f32 = 5.0;
/// Dielectric substrate under a satin glass coating.
pub const MAT_COATED: f32 = 6.0;
/// Absorbing display cutout under anti-reflective glass (Dynamic Island).
pub const MAT_CUTOUT: f32 = 7.0;

/// The finish of the procedural device's metal and back glass.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum DeviceColor {
    #[default]
    Silver,
    Black,
    Blue,
    Orange,
    Burgundy,
    Glacier,
    /// Pixel 10 Pro's: a dark charcoal, a warm near-white, a blue-grey and a pale green.
    Obsidian,
    Porcelain,
    Moonstone,
    Jade,
    /// Galaxy S26 Ultra's (it comes in `Black`, `White` and `SkyBlue` too).
    CobaltViolet,
    SilverShadow,
    White,
    /// iPhone 17's (it comes in `White` and `Black` too).
    Lavender,
    Sage,
    MistBlue,
    /// iPhone Air's.
    SkyBlue,
    LightGold,
    CloudWhite,
    SpaceBlack,
    /// iMac 24's (it comes in `Silver`, `Blue` and `Orange` too).
    Green,
    Pink,
    Yellow,
    Purple,
    /// Galaxy S26 Ultra online exclusive.
    PinkGold,
    /// iPhone Duo's.
    NightSky,
    StarWhite,
    /// Apple Watch's (with `Silver`).
    JetBlack,
    SpaceGray,
    RoseGold,
    /// Apple Watch Ultra's.
    NaturalTitanium,
    BlackTitanium,
}

impl DeviceColor {
    /// The nearest of the finishes Apple's devices come in, for a device that doesn't come in
    /// this one (an Android phone's colours on a Pro iPhone).
    pub fn nearest_apple(self) -> DeviceColor {
        match self {
            DeviceColor::Obsidian
            | DeviceColor::SpaceBlack
            | DeviceColor::NightSky
            | DeviceColor::JetBlack
            | DeviceColor::SpaceGray
            | DeviceColor::BlackTitanium => DeviceColor::Black,
            DeviceColor::Porcelain
            | DeviceColor::SilverShadow
            | DeviceColor::White
            | DeviceColor::Lavender
            | DeviceColor::Sage
            | DeviceColor::CloudWhite
            | DeviceColor::LightGold
            | DeviceColor::Pink
            | DeviceColor::Yellow
            | DeviceColor::StarWhite
            | DeviceColor::NaturalTitanium => DeviceColor::Silver,
            DeviceColor::Moonstone
            | DeviceColor::Jade
            | DeviceColor::MistBlue
            | DeviceColor::SkyBlue
            | DeviceColor::Green => DeviceColor::Glacier,
            DeviceColor::CobaltViolet | DeviceColor::Purple => DeviceColor::Blue,
            DeviceColor::PinkGold | DeviceColor::RoseGold => DeviceColor::Burgundy,
            c => c,
        }
    }
}

impl DeviceSize {
    /// `color` if this device comes in it, else the nearest finish it does: a light one for a light
    /// one, a dark one for a dark one. (An older project's plain Android phone, silver or black,
    /// is a Pixel 10 Pro in Porcelain or Obsidian.) Mirrors `DeviceSize.fitting` in the app.
    pub fn fit(self, color: DeviceColor) -> DeviceColor {
        use DeviceColor::*;
        let light = matches!(
            color,
            Silver
                | Porcelain
                | SilverShadow
                | White
                | Lavender
                | Sage
                | MistBlue
                | SkyBlue
                | LightGold
                | CloudWhite
                | PinkGold
                | StarWhite
                | RoseGold
                | NaturalTitanium
                | Pink
                | Yellow
                | Green
        );
        match self {
            DeviceSize::Android | DeviceSize::PixelXl => match color {
                Obsidian | Porcelain | Moonstone | Jade => color,
                Glacier | Blue | SkyBlue | MistBlue => Moonstone,
                Sage | Green => Jade,
                _ if light => Porcelain,
                _ => Obsidian,
            },
            DeviceSize::Galaxy => match color {
                Black | White | SkyBlue | CobaltViolet | SilverShadow | PinkGold => color,
                Blue | Glacier | MistBlue | Moonstone => SkyBlue,
                Burgundy | Orange | Pink | RoseGold | LightGold => PinkGold,
                Purple | Lavender => CobaltViolet,
                CloudWhite | Porcelain | StarWhite => White,
                _ if light => SilverShadow,
                _ => Black,
            },
            DeviceSize::Iphone17 => match color {
                Lavender | Sage | MistBlue | White | Black => color,
                Burgundy | Orange | CobaltViolet | Purple | Pink | PinkGold | RoseGold => Lavender,
                Glacier | Blue | Moonstone | SkyBlue => MistBlue,
                Jade | Green => Sage,
                _ if light => White,
                _ => Black,
            },
            DeviceSize::Air => match color {
                SkyBlue | LightGold | CloudWhite | SpaceBlack => color,
                Glacier | Blue | MistBlue | Moonstone | CobaltViolet | Purple => SkyBlue,
                Orange | Porcelain | Burgundy | Lavender | Yellow | Pink | PinkGold | RoseGold | NaturalTitanium => LightGold,
                _ if light => CloudWhite,
                _ => SpaceBlack,
            },
            DeviceSize::Duo => match color {
                NightSky | StarWhite => color,
                _ if light => StarWhite,
                _ => NightSky,
            },
            DeviceSize::Laptop | DeviceSize::Laptop16 | DeviceSize::LaptopOled | DeviceSize::Laptop16Oled => match color {
                Silver | SpaceBlack => color,
                _ if light => Silver,
                _ => SpaceBlack,
            },
            DeviceSize::Monitor | DeviceSize::MonitorXdr => Silver,
            DeviceSize::Watch => match color {
                JetBlack | Silver | SpaceGray | RoseGold => color,
                Burgundy | Orange | Pink | PinkGold | LightGold | Yellow => RoseGold,
                Moonstone | SilverShadow | Glacier | NightSky | Blue => SpaceGray,
                _ if light => Silver,
                _ => JetBlack,
            },
            DeviceSize::WatchUltra | DeviceSize::WatchUltra4 => match color {
                NaturalTitanium | BlackTitanium => color,
                Orange | LightGold => NaturalTitanium,
                _ if light => NaturalTitanium,
                _ => BlackTitanium,
            },
            DeviceSize::Imac => match color {
                Silver | Blue | Green | Pink | Yellow | Orange | Purple => color,
                Glacier | Moonstone | MistBlue | SkyBlue | NightSky => Blue,
                Jade | Sage => Green,
                CobaltViolet | Lavender => Purple,
                LightGold | NaturalTitanium => Yellow,
                Burgundy | PinkGold | RoseGold => Pink,
                _ => Silver,
            },
            _ => color.nearest_apple(),
        }
    }
}

/// Which phone the procedural device is. The screen always takes the recording's shape; this
/// sets how large the phone is around it, and so how its hardware sits on it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum DeviceSize {
    /// 150.0 mm tall.
    #[default]
    Pro,
    /// 163.4 mm tall: the same hardware on a larger body, so it all sits smaller on it.
    ProMax,
    /// iPhone 17, 149.6 × 71.5 × 7.95 mm: an aluminium frame round colour glass, two lenses in a
    /// pill at the top left of the back, the flash beside it.
    Iphone17,
    /// iPhone Air, 156.2 × 74.7 × 5.64 mm: a polished titanium frame, one lens, the mic and the
    /// flash on a bar across the top of the back.
    Air,
    /// Pixel 10 Pro, 152.8 × 72.0 × 8.6 mm: a camera bar across the back, both buttons on the
    /// right, a punch-hole front camera. (Kept under this name: projects from before there were
    /// other Android phones open as it.)
    Android,
    /// Pixel 10 Pro XL, 162.8 × 76.6 × 8.5 mm: the same hardware on a larger body.
    PixelXl,
    /// Galaxy S26 Ultra, 163.6 × 78.1 × 7.9 mm: flat sides, tighter corners, its lenses standing
    /// in a column at the top left of the back.
    Galaxy,
    /// A laptop (see `laptop.rs`): the screen in its lid, a base with a keyboard and trackpad.
    /// A 14-inch MacBook Pro.
    Laptop,
    /// Foldable iPhone Duo (see `duo.rs`): dual titanium halves, articulated hinge, curved inner
    /// 7.6" folding OLED display and 5.4" outer cover display.
    Duo,
    /// A watch (see `watch.rs`): the screen in a rounded case with a crown and a side button, on
    /// a band fastened in a loop behind it.
    Watch,
    /// The larger watch: titanium, flat-sided, its crown in a guard (see `watch.rs`).
    WatchUltra,
    /// A 3D Apple Studio Display on its L-shaped machined aluminium stand (see `monitor.rs`).
    Monitor,
    /// A 3D Studio Display XDR: a thinner panel on an arm and an upright plate (see
    /// `monitor_xdr.rs`).
    MonitorXdr,
    /// A 3D iMac 24: the screen in a thin coloured panel with a white border and a chin, on a
    /// bent plate (see `imac.rs`).
    Imac,
    /// A 16-inch MacBook Pro: the 14-inch's hardware, true to size, on a larger body.
    Laptop16,
    /// The OLED MacBook Pro, 14-inch and 16-inch: as `Laptop` and `Laptop16`, with a camera pill
    /// in the screen in place of the notch, and the screen's corners all round.
    LaptopOled,
    Laptop16Oled,
    /// Apple Watch Ultra 4, 49 mm, with an Ocean Band.
    WatchUltra4,
}

impl DeviceSize {
    /// Any of the Android phones.
    pub fn android(self) -> bool {
        matches!(self, DeviceSize::Android | DeviceSize::PixelXl | DeviceSize::Galaxy)
    }

    pub fn watch(self) -> bool {
        matches!(self, DeviceSize::Watch | DeviceSize::WatchUltra | DeviceSize::WatchUltra4)
    }

    /// Either laptop: the 14-inch (`Laptop`) or the 16-inch.
    pub fn laptop(self) -> bool {
        matches!(self, DeviceSize::Laptop | DeviceSize::Laptop16 | DeviceSize::LaptopOled | DeviceSize::Laptop16Oled)
    }

    /// Either OLED laptop.
    pub fn laptop_oled(self) -> bool {
        matches!(self, DeviceSize::LaptopOled | DeviceSize::Laptop16Oled)
    }

    /// An iPhone: the Pro, the Pro Max, the 17 or the Air.
    pub fn iphone(self) -> bool {
        matches!(self, DeviceSize::Pro | DeviceSize::ProMax | DeviceSize::Iphone17 | DeviceSize::Air)
    }

    /// Any of the displays on a stand (the iMac being one).
    pub fn monitor(self) -> bool {
        matches!(self, DeviceSize::Monitor | DeviceSize::MonitorXdr | DeviceSize::Imac)
    }

    /// The size of the hardware against the body, the Pro being 1.
    fn hardware_scale(self) -> f32 {
        match self {
            DeviceSize::Pro => 1.0,
            DeviceSize::ProMax => 150.0 / 163.4,
            DeviceSize::Iphone17 => 150.0 / 149.6,
            DeviceSize::Air => 150.0 / 156.2,
            DeviceSize::Android => 150.0 / 152.8,
            DeviceSize::PixelXl => 150.0 / 162.8,
            DeviceSize::Galaxy => 150.0 / 163.6,
            DeviceSize::Laptop | DeviceSize::Laptop16 | DeviceSize::LaptopOled | DeviceSize::Laptop16Oled => 1.0,
            DeviceSize::Duo => 1.0,
            DeviceSize::Watch | DeviceSize::WatchUltra | DeviceSize::WatchUltra4 => 1.0,
            DeviceSize::Monitor | DeviceSize::MonitorXdr | DeviceSize::Imac => 1.0,
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Pod, Zeroable)]
pub struct Vertex {
    pub pos: [f32; 3],
    pub normal: [f32; 3],
    pub uv: [f32; 2],
    pub material: f32,
    /// Linear base colour (MAT_PBR only).
    pub color: [f32; 3],
    /// Metallic and roughness for MAT_PBR. On the Duo inner display,
    /// signed distance from the hinge in bend and panel half-widths.
    pub pbr: [f32; 2],
}

impl Vertex {
    /// A vertex of the procedural phone (its material picks the look).
    pub fn new(pos: [f32; 3], normal: [f32; 3], uv: [f32; 2], material: f32) -> Self {
        Vertex { pos, normal, uv, material, color: [0.0; 3], pbr: [0.0; 2] }
    }
}

#[derive(Clone)]
pub struct Mesh {
    pub vertices: Vec<Vertex>,
    pub indices: Vec<u32>,
}

/// Dimensions of the generated phone, in world units. The body is 2 units tall.
#[derive(Clone, Copy, Debug)]
pub struct PhoneDims {
    pub half_w: f32,
    pub half_h: f32,
    pub corner_r: f32,
    pub half_depth: f32,
    pub edge_r: f32,
    /// Distance from the body outline to the screen edge (frame + black bezel).
    pub screen_inset: f32,
    /// Half width and height of the screen, and the depth of its surface.
    pub screen: Vec2,
    pub screen_z: f32,
    /// The flat look: a thin slab with no hardware on it.
    pub flat: bool,
    /// The size of a phone's hardware against its body (1 on the Pro, smaller on a larger phone).
    pub hardware_scale: f32,
    /// Which phone this is (a tablet or the flat look is the same whichever).
    pub model: DeviceSize,
    /// A laptop's base, under and in front of its lid (the lid being the device).
    pub base: Option<crate::laptop::LaptopBase>,
    /// How far the middle of the outline (`half_w` × `half_h` round it) sits above the screen's
    /// middle: 0 but for a device picture whose screen isn't centred in it (a desktop's chin
    /// and stand below the screen make it negative).
    pub centre_y: f32,
}

impl PhoneDims {
    /// Sizes the device so its screen has exactly `screen_aspect` (width / height), so the video
    /// fills the screen without cropping. Screens near 4:3 get tablet proportions.
    pub fn for_screen_aspect(screen_aspect: f32, corner_r: f32, flat: bool) -> Self {
        Self::for_device(screen_aspect, corner_r, flat, DeviceSize::Pro)
    }

    /// As `for_screen_aspect`, for a given phone. A tablet or the flat look is the same whichever.
    pub fn for_device(screen_aspect: f32, corner_r: f32, flat: bool, size: DeviceSize) -> Self {
        if size.laptop() {
            // The flat look: the lid alone, a plain slab.
            let mut d = match crate::measured::laptop(size) {
                Some(model) => model.dims(screen_aspect, size),
                None => crate::laptop::dims(screen_aspect, size),
            };
            if flat {
                d.flat = true;
                d.base = None;
            }
            return d;
        }
        if size == DeviceSize::Duo {
            let st = crate::duo::state_at(crate::duo::DuoPose::Open, 180.0, &[], 0.0);
            return crate::duo::dims(&st, flat);
        }
        if size.watch() {
            return if flat { crate::watch::flat_dims(screen_aspect, size) } else { crate::watch::dims(screen_aspect, size) };
        }
        if size.monitor() {
            let mut d = match size {
                DeviceSize::MonitorXdr => crate::monitor_xdr::dims(screen_aspect),
                DeviceSize::Imac => crate::imac::dims(screen_aspect),
                _ => crate::monitor::dims(screen_aspect),
            };
            if flat {
                d.flat = true;
                d.centre_y = 0.0;
            }
            return d;
        }
        let tablet = is_tablet(screen_aspect);
        if !tablet && !flat {
            if let Some(model) = crate::measured::phone(size) {
                return model.dims(screen_aspect, size);
            }
        }
        // The bezel, thickness and edge are the same in millimetres on every phone, so they are
        // smaller against a larger body.
        let k = if tablet || flat { 1.0 } else { size.hardware_scale() };
        let half_h = 1.0;
        // A tablet's bezel is about 8 mm to its 250 mm of height; iPhone 18 Pro is 71.9 × 150.0 mm.
        // Measured in millimetres, as the rest of a phone is (a unit being 75 mm on the Pro): an
        // Android phone's border round its screen, its corner, its thickness and the roundness
        // of its edge. A Pixel's border is 2.9 mm and its corner runs 11 mm; a Galaxy's border is
        // 2.5 mm and its corner a tighter 7.2 mm, its sides flat with barely rounded edges.
        let android = (!tablet && !flat && size.android()).then(|| match size {
            DeviceSize::Galaxy => (2.5, 5.75, 3.95, 0.6),
            DeviceSize::PixelXl => (2.9, 8.8, 4.25, 1.35),
            _ => (2.9, 8.8, 4.3, 1.35),
        }).map(|(border, corner, half_depth, edge): (f32, f32, f32, f32)| {
            // On its side its short edge is the 2 units, not its long one: it's that much larger.
            let border_up = border / 75.0 * k;
            let k = if screen_aspect > 1.0 { k / ((1.0 - border_up) / screen_aspect + border_up) } else { k };
            (border / 75.0 * k, corner / 75.0 * k, half_depth / 75.0 * k, edge / 75.0 * k)
        });
        // A tablet in millimetres: iPad Pro's 8.45 mm border and 11.9 mm corner, its edge rounded
        // over 0.875 mm, 5.3 mm thick (the 13" 5.1), `mm` being a millimetre in units of half its
        // height (whichever way round it's held). The 11" and 13" share all but thickness, so the
        // larger's border and corners are smaller against it.
        let tablet_mm = (tablet && !flat).then(|| {
            let (long, border) = (tablet_long_mm(screen_aspect), 8.45);
            let short = (long - 2.0 * border) * screen_aspect.min(1.0 / screen_aspect) + 2.0 * border;
            1.0 / (if screen_aspect > 1.0 { short } else { long } * 0.5)
        });
        let screen_inset = if let Some(mm) = tablet_mm { 8.45 * mm } else if tablet { 0.05 } else if flat { 0.042 } else if let Some(a) = android { a.0 } else { 0.0355 * k };
        let screen_half_h = half_h - screen_inset;
        let screen_half_w = screen_aspect * screen_half_h;
        // Real iPhones keep the same physical corner radius in mm across Pro and Pro Max, so on a
        // taller body it is `k` times smaller; tablets carry a tighter ratio against their 250 mm height.
        let corner_r = if let Some(mm) = tablet_mm { corner_r * 0.71 * 125.0 * mm } else if tablet { corner_r * 0.52 } else if let Some(a) = android { a.1 } else { corner_r * k };
        // iPhone 18 Pro / Pro Max is 8.75 mm thick to its 150 mm of height (the 17 7.95 mm, the
        // Air 5.64 mm), a tablet 5.3 mm to 250.
        let iphone_depth = match size { DeviceSize::Iphone17 => 7.95 / 150.0, DeviceSize::Air => 5.64 / 150.0, _ => 0.05833 };
        let half_depth = if flat { 0.008 } else if let Some(mm) = tablet_mm {
            if tablet_long_mm(screen_aspect) > 260.0 { 2.55 * mm } else { 2.65 * mm }
        } else if let Some(a) = android { a.2 } else { iphone_depth * k };
        PhoneDims {
            half_w: screen_half_w + screen_inset,
            half_h,
            corner_r: corner_r.max(screen_inset + 0.006),
            half_depth,
            edge_r: if flat { 0.004 } else if let Some(mm) = tablet_mm { 0.875 * mm } else if let Some(a) = android { a.3 } else { IPHONE_EDGE * k },
            screen_inset,
            screen: Vec2::new(screen_half_w, screen_half_h),
            // Just above the front glass, which on the detailed device stands proud of the frame.
            screen_z: half_depth + if flat { 0.0008 } else { crate::hardware::GLASS_PROUD + 0.0008 },
            flat,
            hardware_scale: k,
            model: size,
            base: None,
            centre_y: 0.0,
        }
    }

    /// The screen alone, with no device around it (a window or a page): no bezel and no
    /// hardware, its corners rounded by `corner` (a share of its shorter side, 0..0.5). It sits
    /// on a paper-thin card, which gives it an edge when it turns and casts the shadow.
    pub fn bare(screen_aspect: f32, corner: f32) -> Self {
        let half_h = 1.0;
        let half_w = screen_aspect.max(0.05) * half_h;
        let corner_r = (corner.clamp(0.0, 0.5) * 2.0 * half_w.min(half_h)).max(0.002);
        let half_depth = 0.004;
        PhoneDims {
            half_w,
            half_h,
            corner_r,
            half_depth,
            edge_r: 0.0015_f32.min(corner_r),
            screen_inset: 0.0,
            screen: Vec2::new(half_w, half_h),
            screen_z: half_depth + 0.0008,
            flat: true,
            hardware_scale: 1.0,
            model: DeviceSize::Pro,
            base: None,
            centre_y: 0.0,
        }
    }

    /// How far the frame's rounding runs down the side, from the front face (and up it, from the
    /// back). `edge_r` is how far it runs in from the outline, which is all of the frame the
    /// front shows: on an iPhone that's a millimetre, round a black border wider than it, while
    /// the side is rounded over nearly two.
    pub fn edge_z(&self) -> f32 {
        let iphone = !self.flat && self.model.iphone() && !is_tablet(self.screen.x / self.screen.y);
        if iphone { self.edge_r * (IPHONE_EDGE_Z / IPHONE_EDGE) } else { self.edge_r }
    }

    pub fn screen_half(&self) -> Vec2 {
        self.screen
    }

    /// Whether this is a phone drawn from a measured model (see `phone_model`).
    pub fn measured_phone(&self) -> bool {
        !self.flat && !is_tablet(self.screen.x / self.screen.y) && crate::measured::phone(self.model).is_some()
    }

    pub fn screen_corner_r(&self) -> f32 {
        if self.model.laptop() && !self.flat {
            if let Some(model) = crate::measured::laptop(self.model) {
                return model.screen_corner_r(self);
            }
        }
        if self.measured_phone() {
            if let Some(model) = crate::measured::phone(self.model) {
                return model.screen_corner_r(self);
            }
        }
        if self.model.laptop_oled() && !self.flat {
            return crate::laptop::OLED_SCREEN_CORNER * self.hardware_scale;
        }
        (self.corner_r - self.screen_inset).max(0.002)
    }
}

/// Tablet screens are close to 4:3 (either orientation); phones are 19.5:9 or so.
/// An iPhone's frame as the front shows it (1.05 mm of its 150), and the rounding down its side.
const IPHONE_EDGE: f32 = 0.014;
const IPHONE_EDGE_Z: f32 = 0.025;

pub fn is_tablet(screen_aspect: f32) -> bool {
    screen_aspect.max(1.0 / screen_aspect) < 1.7
}

/// The long side of the iPad Pro a tablet screen is, in millimetres: the 13" (2064 × 2752, 3:4)
/// for a screen as square as 0.73 or more, the 11" (1668 × 2420) for a narrower one.
pub fn tablet_long_mm(screen_aspect: f32) -> f32 {
    if screen_aspect.min(1.0 / screen_aspect) >= 0.73 { 281.6 } else { 249.7 }
}

/// Continuous-corner exponent (superellipse) matching modern iPhone / iPad squircle corners:
/// curvature ramps smoothly from zero at the straight edges (G2 continuity, no circular-arc kink).
const SQUIRCLE_P: f32 = 2.6;
/// Tangent distance along each straight edge as a multiple of the equivalent circular radius `r`,
/// chosen so the 45° corner diagonal matches a circle of radius `r`: (1 - 2^-0.5) / (1 - 2^(-1/p)).
const SQUIRCLE_EXT: f32 = 1.2515;

/// Distance from a corner along each straight edge where the continuous corner starts curving.
pub(crate) fn squircle_span(half_w: f32, half_h: f32, r: f32) -> f32 {
    (r * SQUIRCLE_EXT).min(half_w * 0.99).min(half_h * 0.99)
}

/// Counter-clockwise continuous rounded-rectangle (squircle) outline: (point, outward normal).
/// Sampled uniformly by arc length along each corner quadrant so chords never stretch near the
/// straight-edge tangent transitions.
pub(crate) fn squircle_outline(half_w: f32, half_h: f32, r: f32, segs: usize) -> Vec<(Vec2, Vec2)> {
    let span = squircle_span(half_w, half_h, r);
    let alpha = 2.0 / SQUIRCLE_P;
    let beta = 2.0 - alpha;
    // Build a fine cumulative arc-length table on the unit superellipse quadrant once per call
    // and resample at uniform arc length. Because the shape is scale-invariant, concentric rings
    // (body, front glass, screen) share identical corner angles and normals at every index.
    const TABLE: usize = 256;
    let mut table_a = [0.0f32; TABLE + 1];
    let mut table_s = [0.0f32; TABLE + 1];
    let mut prev = Vec2::new(1.0, 0.0);
    for k in 1..=TABLE {
        let a = k as f32 / TABLE as f32 * std::f32::consts::FRAC_PI_2;
        let (ca, sa) = (a.cos().max(0.0), a.sin().max(0.0));
        let p = Vec2::new(ca.powf(alpha), sa.powf(alpha));
        table_a[k] = a;
        table_s[k] = table_s[k - 1] + (p - prev).length();
        prev = p;
    }
    let total_s = table_s[TABLE];
    let mut angles = Vec::with_capacity(segs + 1);
    let mut j = 0usize;
    for s in 0..=segs {
        if s == 0 {
            angles.push(0.0);
        } else if s == segs {
            angles.push(std::f32::consts::FRAC_PI_2);
        } else {
            let target = total_s * (s as f32 / segs as f32);
            while j + 1 < TABLE && table_s[j + 1] < target {
                j += 1;
            }
            let ds = (table_s[j + 1] - table_s[j]).max(1e-7);
            let t = ((target - table_s[j]) / ds).clamp(0.0, 1.0);
            angles.push(table_a[j] + (table_a[j + 1] - table_a[j]) * t);
        }
    }

    let anchors = [
        Vec2::new(half_w - span, half_h - span),
        Vec2::new(-(half_w - span), half_h - span),
        Vec2::new(-(half_w - span), -(half_h - span)),
        Vec2::new(half_w - span, -(half_h - span)),
    ];
    let rot = |i: usize, v: Vec2| match i {
        0 => v,
        1 => Vec2::new(-v.y, v.x),
        2 => Vec2::new(-v.x, -v.y),
        _ => Vec2::new(v.y, -v.x),
    };
    let mut out = Vec::with_capacity(4 * (segs + 1));
    for (i, c) in anchors.iter().enumerate() {
        for &a in &angles {
            let (ca, sa) = (a.cos().max(0.0), a.sin().max(0.0));
            let p = *c + rot(i, Vec2::new(ca.powf(alpha), sa.powf(alpha))) * span;
            let n = rot(i, Vec2::new(ca.powf(beta), sa.powf(beta))).normalize();
            out.push((p, n));
        }
    }
    out
}

/// Counter-clockwise rounded-rectangle outline: (point, outward normal).
pub(crate) fn outline(half_w: f32, half_h: f32, r: f32, segs: usize) -> Vec<(Vec2, Vec2)> {
    let centers = [
        Vec2::new(half_w - r, half_h - r),
        Vec2::new(-(half_w - r), half_h - r),
        Vec2::new(-(half_w - r), -(half_h - r)),
        Vec2::new(half_w - r, -(half_h - r)),
    ];
    let mut out = Vec::with_capacity(4 * (segs + 1));
    for (i, c) in centers.iter().enumerate() {
        let a0 = i as f32 * std::f32::consts::FRAC_PI_2;
        for s in 0..=segs {
            let a = a0 + s as f32 / segs as f32 * std::f32::consts::FRAC_PI_2;
            let n = Vec2::new(a.cos(), a.sin());
            out.push((*c + n * r, n));
        }
    }
    out
}

fn push_fan(mesh: &mut Mesh, ring: &[Vec2], z: f32, normal: Vec3, material: f32, uv_of: impl Fn(Vec2) -> [f32; 2], flip: bool) {
    let base = mesh.vertices.len() as u32;
    mesh.vertices.push(Vertex::new([0.0, 0.0, z], normal.into(), uv_of(Vec2::ZERO), material));
    for p in ring {
        mesh.vertices.push(Vertex::new([p.x, p.y, z], normal.into(), uv_of(*p), material));
    }
    let n = ring.len() as u32;
    for i in 0..n {
        let a = base + 1 + i;
        let b = base + 1 + (i + 1) % n;
        if flip {
            mesh.indices.extend_from_slice(&[base, b, a]);
        } else {
            mesh.indices.extend_from_slice(&[base, a, b]);
        }
    }
}

/// Extra options when constructing a procedural or measured 3D device mesh.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct BodyOptions {
    pub watch_band: crate::watch::WatchBand,
    /// Custom sRGB metallic finish colour (`None` uses the preset `DeviceColor`).
    pub custom_color: Option<[f32; 3]>,
    /// Omit Dynamic Island, Android punch-hole camera, or MacBook notch/camera pill.
    pub hide_notch: bool,
    /// Recorded island overlay `[width, height, y]`, ignored when `hide_notch` is true.
    pub island: [f32; 3],
}

/// Converts an sRGB colour (`0..1`) to linear RGB.
pub(crate) fn srgb_to_linear(c: [f32; 3]) -> [f32; 3] {
    c.map(|v| {
        let v = v.clamp(0.0, 1.0);
        if v <= 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
    })
}

/// Body: frame, front glass and back, and on a phone the hardware (camera plateau and lenses,
/// buttons, antenna lines, port and speaker holes, the front camera pill). Drawn with the lit
/// phone pipeline. The flat look stays a plain slab.
pub fn phone_body(d: &PhoneDims, color: DeviceColor, logo: bool) -> Mesh {
    phone_body_with(d, color, logo, BodyOptions::default())
}

/// `phone_body` with the island its recording shows (see `hardware::detailed_body_island`).
pub fn phone_body_island(d: &PhoneDims, color: DeviceColor, logo: bool, island: [f32; 3]) -> Mesh {
    phone_body_with(d, color, logo, BodyOptions { island, ..Default::default() })
}

/// `phone_body` with custom metallic finish and notch/island options.
pub fn phone_body_with(d: &PhoneDims, color: DeviceColor, logo: bool, opts: BodyOptions) -> Mesh {
    if d.model == DeviceSize::Duo {
        let st = crate::duo::state_at(crate::duo::DuoPose::Open, 180.0, &[], 0.0);
        return crate::duo::body_with(&st, color, logo, d.flat, opts.custom_color);
    }
    if d.flat {
        return flat_body(d);
    }
    if d.model.laptop() {
        if let Some(model) = crate::measured::laptop(d.model) {
            return model.body_with(d, color, logo, opts.custom_color, opts.hide_notch);
        }
        return crate::laptop::body_with(d, color, logo, opts.custom_color, opts.hide_notch);
    }
    if !is_tablet(d.screen.x / d.screen.y) {
        if let Some(model) = crate::measured::phone(d.model) {
            return model.body_with(d, color, logo, opts.custom_color, opts.hide_notch);
        }
    }
    if d.model.watch() {
        return crate::watch::body_with_band(d, color, opts.watch_band);
    }
    if d.model == DeviceSize::Monitor {
        return crate::monitor::body(d, color, logo);
    }
    if d.model == DeviceSize::MonitorXdr {
        return crate::monitor_xdr::body(d, color, logo);
    }
    if d.model == DeviceSize::Imac {
        return crate::imac::body(d, color, logo);
    }
    crate::hardware::detailed_body_with(d, color, logo, opts)
}

/// The flat look: a thin matte slab with no hardware on it, like a 2D mockup.
fn flat_body(d: &PhoneDims) -> Mesh {
    let segs = 48;
    let ring = squircle_outline(d.half_w, d.half_h, d.corner_r, segs);
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };

    // Edge profile from back to front: back quarter-arc, flat side, front quarter-arc.
    let arc_steps = 12;
    let e = d.edge_r;
    let mut profile: Vec<(f32, f32, f32, f32)> = Vec::new(); // (inset, z, n_xy, n_z)
    for k in 0..=arc_steps {
        let phi = -std::f32::consts::FRAC_PI_2 + k as f32 / arc_steps as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((e - e * phi.cos(), -d.half_depth + e + e * phi.sin(), phi.cos(), phi.sin()));
    }
    for k in 0..=arc_steps {
        let phi = k as f32 / arc_steps as f32 * std::f32::consts::FRAC_PI_2;
        profile.push((e - e * phi.cos(), d.half_depth - e + e * phi.sin(), phi.cos(), phi.sin()));
    }

    let ring_len = ring.len() as u32;
    for (inset, z, nxy, nz) in &profile {
        for (p, n) in &ring {
            let pos = *p - *n * *inset;
            let normal = Vec3::new(n.x * nxy, n.y * nxy, *nz).normalize();
            mesh.vertices.push(Vertex::new([pos.x, pos.y, *z], normal.into(), [0.0, 0.0], MAT_FRAME));
        }
    }
    for j in 0..profile.len() as u32 - 1 {
        for i in 0..ring_len {
            let a = j * ring_len + i;
            let b = j * ring_len + (i + 1) % ring_len;
            let c = a + ring_len;
            let dd = b + ring_len;
            mesh.indices.extend_from_slice(&[a, b, dd, a, dd, c]);
        }
    }

    let cap: Vec<Vec2> = ring.iter().map(|(p, n)| *p - *n * e).collect();
    push_fan(&mut mesh, &cap, d.half_depth, Vec3::Z, MAT_GLASS, |_| [0.0, 0.0], false);
    push_fan(&mut mesh, &cap, -d.half_depth, -Vec3::Z, MAT_BACK, |_| [0.0, 0.0], true);
    mesh
}

/// Screen surface, just above the glass. UV (0,0) is the top-left of the video frame.
pub fn phone_screen(d: &PhoneDims) -> Mesh {
    phone_screen_with(d, false)
}

/// Screen surface; when `hide_notch` is true on a measured Apple model whose screen mesh has a
/// cutout hole for the Dynamic Island or camera pill, generates a clean uninterrupted screen.
pub fn phone_screen_with(d: &PhoneDims, hide_notch: bool) -> Mesh {
    if d.model == DeviceSize::Duo {
        let st = crate::duo::state_at(crate::duo::DuoPose::Open, 180.0, &[], 0.0);
        return crate::duo::inner_screen(&st);
    }
    if d.model.watch() && !d.flat {
        return crate::watch::screen(d);
    }
    if !hide_notch && d.model.laptop() && !d.flat {
        if let Some(model) = crate::measured::laptop(d.model) {
            return model.screen(d);
        }
    }
    if !hide_notch && !d.flat && !is_tablet(d.screen.x / d.screen.y) {
        if let Some(model) = crate::measured::phone(d.model) {
            return model.screen(d);
        }
    }
    let sh = d.screen_half();
    let r = d.screen_corner_r();
    let mut ring: Vec<Vec2> = if d.model.monitor() {
        vec![Vec2::new(sh.x, sh.y), Vec2::new(-sh.x, sh.y), Vec2::new(-sh.x, -sh.y), Vec2::new(sh.x, -sh.y)]
    } else if d.model.laptop() {
        outline(sh.x, sh.y, r, 32).into_iter().map(|(p, _)| p).collect()
    } else {
        squircle_outline(sh.x, sh.y, r, 64).into_iter().map(|(p, _)| p).collect()
    };
    if d.model.laptop() && !d.model.laptop_oled() {
        // A MacBook's display is rounded at the top only: its bottom corners run square into
        // the chin. (The OLED model's are round.)
        for p in &mut ring {
            if p.y <= -(sh.y - r) + 1e-6 {
                *p = Vec2::new(sh.x.copysign(p.x), -sh.y);
            }
        }
    }
    let mut mesh = Mesh { vertices: Vec::new(), indices: Vec::new() };
    push_fan(
        &mut mesh,
        &ring,
        d.screen_z,
        Vec3::Z,
        MAT_GLASS,
        |p| [(p.x + sh.x) / (2.0 * sh.x), 1.0 - (p.y + sh.y) / (2.0 * sh.y)],
        false,
    );
    if d.base.is_some() {
        // A laptop's screen turns with its lid.
        for v in &mut mesh.vertices {
            v.material += crate::laptop::LID;
        }
    }
    mesh
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bare_screen_is_the_whole_device() {
        let d = PhoneDims::bare(1.6, 0.02);
        assert_eq!(d.screen_inset, 0.0);
        assert!((d.half_w - 1.6).abs() < 1e-6 && (d.screen.x - d.half_w).abs() < 1e-6);
        // 0.02 of the shorter side, which is 2 units tall.
        assert!((d.screen_corner_r() - 0.04).abs() < 1e-6);
        assert!(d.flat, "no hardware is built on it");
        assert!(!phone_body(&d, DeviceColor::Silver, true).indices.is_empty());
        // Square corners still make a valid outline.
        assert!(PhoneDims::bare(1.0, 0.0).corner_r > 0.0);
    }

    #[test]
    fn squircle_outline_meets_straight_edges_and_keeps_uniform_bezel() {
        let d = PhoneDims::for_device(1206.0 / 2622.0, 0.18, false, DeviceSize::Pro);
        let body = squircle_outline(d.half_w, d.half_h, d.corner_r, 24);
        let scr = squircle_outline(d.screen.x, d.screen.y, d.screen_corner_r(), 24);
        // Endpoints align with the straight edges and outward axis normals.
        assert!((body[0].0.x - d.half_w).abs() < 1e-6);
        assert!((body[0].1 - Vec2::X).length() < 1e-6);
        assert!((body[24].0.y - d.half_h).abs() < 1e-6);
        assert!((body[24].1 - Vec2::Y).length() < 1e-6);
        // Bezel gap stays uniform around the entire continuous corner.
        for ((pb, nb), (ps, _)) in body.iter().zip(&scr) {
            let gap = (*pb - *ps).dot(*nb);
            assert!((gap - d.screen_inset).abs() < 0.002, "gap {gap} vs inset {}", d.screen_inset);
        }
    }
}
