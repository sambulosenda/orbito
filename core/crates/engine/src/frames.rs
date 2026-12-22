//! Orbito's own device frames: each device drawn straight on, as a product picture of it is,
//! with its screen cut out. The Flat look shows a recording in one (`DeviceModel::from_bezel`),
//! so it has a true-looking device with nothing to install.
//!
//! Each device is drawn in the pixels of its own screen (an iPhone 18 Pro's is 1206 × 2622), from
//! shapes with exact edges: a signed distance says how far a pixel is from a shape's edge, which
//! gives both a clean antialiased edge and bands that follow it (a metal rim is shaded by how far
//! across it a pixel is, and which way that part of it faces).

/// A drawn frame: premultiplied RGBA8 (sRGB), with its screen hole (x, y, width, height in pixels
/// from the top left) and the hole's corner radius in pixels.
pub struct Frame {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
    pub hole: [f32; 4],
    pub corner: f32,
}

/// The devices there are frames of.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum FrameKind {
    Phone,
    PhoneMax,
    Iphone17,
    Air,
    DuoInner,
    DuoOuter,
    /// Pixel 10 Pro (the first Android phone Orbito drew, so it keeps that name).
    Android,
    PixelXl,
    Galaxy,
    Tablet11,
    Tablet13,
    Laptop,
    /// The OLED MacBook Pro 14: a camera pill in the screen, its corners all round.
    LaptopOled,
    Desktop,
    Monitor,
    MonitorXdr,
    Watch,
    WatchUltra,
    WatchUltra4,
}

impl FrameKind {
    pub const ALL: [FrameKind; 19] = [
        FrameKind::Phone,
        FrameKind::PhoneMax,
        FrameKind::Iphone17,
        FrameKind::Air,
        FrameKind::DuoInner,
        FrameKind::DuoOuter,
        FrameKind::Android,
        FrameKind::PixelXl,
        FrameKind::Galaxy,
        FrameKind::Tablet11,
        FrameKind::Tablet13,
        FrameKind::Laptop,
        FrameKind::LaptopOled,
        FrameKind::Desktop,
        FrameKind::Monitor,
        FrameKind::MonitorXdr,
        FrameKind::Watch,
        FrameKind::WatchUltra,
        FrameKind::WatchUltra4,
    ];

    /// What a project keeps (in `frame:<slug>/<colour>[/landscape]`).
    pub fn slug(self) -> &'static str {
        match self {
            FrameKind::Phone => "iphone-18-pro",
            FrameKind::PhoneMax => "iphone-18-pro-max",
            FrameKind::Iphone17 => "iphone-17",
            FrameKind::Air => "iphone-air",
            FrameKind::DuoInner => "iphone-duo-inner",
            FrameKind::DuoOuter => "iphone-duo-outer",
            FrameKind::Android => "pixel-10-pro",
            FrameKind::PixelXl => "pixel-10-pro-xl",
            FrameKind::Galaxy => "galaxy-s26-ultra",
            FrameKind::Tablet11 => "ipad-pro-11",
            FrameKind::Tablet13 => "ipad-pro-13",
            FrameKind::Laptop => "macbook-pro-14",
            FrameKind::LaptopOled => "macbook-pro-14-oled",
            FrameKind::Desktop => "imac-24",
            FrameKind::Monitor => "studio-display",
            FrameKind::MonitorXdr => "studio-display-xdr",
            FrameKind::Watch => "apple-watch",
            FrameKind::WatchUltra => "apple-watch-ultra",
            FrameKind::WatchUltra4 => "apple-watch-ultra-4",
        }
    }

    /// The device's name. The two Duo screens are named as Apple's own pictures of them are
    /// read, so both sets are one device in a picker.
    pub fn name(self) -> &'static str {
        match self {
            FrameKind::Phone => "iPhone 18 Pro",
            FrameKind::PhoneMax => "iPhone 18 Pro Max",
            FrameKind::Iphone17 => "iPhone 17",
            FrameKind::Air => "iPhone Air",
            FrameKind::DuoInner => "iPhone Duo (Inner Open)",
            FrameKind::DuoOuter => "iPhone Duo (Outer Closed)",
            FrameKind::Android => "Pixel 10 Pro",
            FrameKind::PixelXl => "Pixel 10 Pro XL",
            FrameKind::Galaxy => "Galaxy S26 Ultra",
            FrameKind::Tablet11 => "iPad Pro 11\"",
            FrameKind::Tablet13 => "iPad Pro 13\"",
            FrameKind::Laptop => "MacBook Pro 14\"",
            FrameKind::LaptopOled => "MacBook Pro 14\" OLED",
            FrameKind::Desktop => "iMac 24\"",
            FrameKind::Monitor => "Studio Display",
            FrameKind::MonitorXdr => "Studio Display XDR",
            FrameKind::Watch => "Apple Watch",
            FrameKind::WatchUltra => "Apple Watch Ultra",
            FrameKind::WatchUltra4 => "Apple Watch Ultra 4",
        }
    }

    /// "iPhone", "Android", "iPad", "Mac", "Watch" or "Other".
    pub fn category(self) -> &'static str {
        match self {
            FrameKind::Phone | FrameKind::PhoneMax | FrameKind::Iphone17 | FrameKind::Air | FrameKind::DuoInner | FrameKind::DuoOuter => "iPhone",
            FrameKind::Android | FrameKind::PixelXl | FrameKind::Galaxy => "Android",
            FrameKind::Tablet11 | FrameKind::Tablet13 => "iPad",
            FrameKind::Laptop | FrameKind::LaptopOled | FrameKind::Desktop | FrameKind::Monitor | FrameKind::MonitorXdr => "Mac",
            FrameKind::Watch | FrameKind::WatchUltra | FrameKind::WatchUltra4 => "Watch",
        }
    }

    /// The colours it comes in, the first the one it starts in.
    pub fn colors(self) -> &'static [&'static str] {
        match self {
            FrameKind::Phone | FrameKind::PhoneMax => &["Silver", "Black", "Blue", "Orange", "Burgundy", "Glacier"],
            FrameKind::Iphone17 => &["Lavender", "Sage", "Mist Blue", "White", "Black"],
            FrameKind::Air => &["Sky Blue", "Light Gold", "Cloud White", "Space Black"],
            FrameKind::DuoInner | FrameKind::DuoOuter => &["Night Sky", "Star White"],
            FrameKind::Android | FrameKind::PixelXl => &["Obsidian", "Porcelain", "Moonstone", "Jade"],
            FrameKind::Galaxy => &["Black", "White", "Sky Blue", "Cobalt Violet", "Silver Shadow", "Pink Gold"],
            FrameKind::Tablet11 | FrameKind::Tablet13 | FrameKind::Laptop | FrameKind::LaptopOled => &["Silver", "Space Black"],
            FrameKind::Desktop => &["Silver", "Blue", "Green", "Yellow", "Orange", "Pink", "Purple"],
            FrameKind::Monitor | FrameKind::MonitorXdr => &["Silver"],
            FrameKind::Watch => &["Jet Black", "Silver", "Space Gray", "Rose Gold"],
            FrameKind::WatchUltra | FrameKind::WatchUltra4 => &["Natural Titanium", "Black Titanium"],
        }
    }

    /// Whether it's also held on its side (a phone, a tablet).
    pub fn turns(self) -> bool {
        matches!(self, FrameKind::Phone | FrameKind::PhoneMax | FrameKind::Iphone17 | FrameKind::Air | FrameKind::DuoInner | FrameKind::DuoOuter
            | FrameKind::Android | FrameKind::PixelXl | FrameKind::Galaxy | FrameKind::Tablet11 | FrameKind::Tablet13)
    }

    fn layout(self) -> Layout {
        let round = |sw: f32, sh: f32, side: f32, top: f32, corner: f32| Layout { w: sw + side * 2.0, h: sh + top * 2.0, hole: [side, top, sw, sh], corner };
        match self {
            // The screen sits 72 in from the picture's sides and 69 from its top and bottom: a
            // rim, a black border and room for the buttons.
            FrameKind::Phone => round(1206.0, 2622.0, 72.0, 69.0, 188.0),
            FrameKind::PhoneMax => round(1320.0, 2868.0, 72.0, 69.0, 188.0),
            FrameKind::Iphone17 => round(1206.0, 2622.0, 72.0, 69.0, 188.0),
            FrameKind::Air => round(1260.0, 2736.0, 72.0, 69.0, 196.0),
            FrameKind::DuoInner => round(2007.0, 2853.0, 86.0, 86.0, 160.0),
            // The hinge is down its left side; its screen's left corners are nearly square.
            FrameKind::DuoOuter => Layout { w: 1574.0, h: 2162.0, hole: [100.0, 64.0, 1398.0, 2034.0], corner: 24.0 },
            // Each Android phone at its own screen's pixels, its border measured flat-on (Matte's
            // renders of them) and room beside it for the buttons.
            FrameKind::Android => round(1280.0, 2856.0, 80.0, 70.0, 126.0),
            FrameKind::PixelXl => round(1344.0, 2992.0, 79.0, 69.0, 123.0),
            FrameKind::Galaxy => round(1440.0, 3120.0, 73.0, 63.0, 71.0),
            FrameKind::Tablet11 => round(1668.0, 2420.0, 106.0, 106.0, 58.0),
            FrameKind::Tablet13 => round(2064.0, 2752.0, 106.0, 106.0, 58.0),
            // The base is wider than the lid, and below it.
            FrameKind::Laptop => Layout { w: 3860.0, h: 2330.0, hole: [418.0, 78.0, 3024.0, 1964.0], corner: 0.0 },
            // (At 10 to the millimetre: the screen's corners 6.8 mm round.)
            FrameKind::LaptopOled => Layout { w: 3860.0, h: 2330.0, hole: [418.0, 78.0, 3024.0, 1964.0], corner: 68.0 },
            // A chin and a stand under the screen.
            FrameKind::Desktop => Layout { w: 4760.0, h: 4040.0, hole: [140.0, 150.0, 4480.0, 2520.0], corner: 0.0 },
            FrameKind::Monitor => Layout { w: 5400.0, h: 4160.0, hole: [140.0, 140.0, 5120.0, 2880.0], corner: 0.0 },
            // At 8.585 to the millimetre (its screen 596 mm across): a 13.3 mm border, and under
            // the panel 169 mm of upright down to the foot's underside.
            FrameKind::MonitorXdr => Layout { w: 5388.0, h: 4600.0, hole: [134.0, 134.0, 5120.0, 2880.0], corner: 0.0 },
            // A band above and below the case, a crown at its right.
            FrameKind::Watch => Layout { w: 520.0, h: 800.0, hole: [73.0, 177.0, 374.0, 446.0], corner: 92.0 },
            FrameKind::WatchUltra | FrameKind::WatchUltra4 => Layout { w: 620.0, h: 940.0, hole: [99.0, 213.0, 422.0, 514.0], corner: 113.0 },
        }
    }
}

fn color_slug(name: &str) -> String {
    name.to_lowercase().replace(' ', "-")
}

/// How a style names one of these frames as its device model: `frame:<slug>/<colour>`, with
/// `/landscape` for one turned on its side.
pub const MODEL_PREFIX: &str = "frame:";

pub fn model_id(kind: FrameKind, color: &str, landscape: bool) -> String {
    format!("{MODEL_PREFIX}{}/{}{}", kind.slug(), color_slug(color), if landscape && kind.turns() { "/landscape" } else { "" })
}

/// The frame a device model id names, if it names one: its device, colour and whether it's turned.
pub fn parse_model_id(id: &str) -> Option<(FrameKind, &'static str, bool)> {
    let mut parts = id.strip_prefix(MODEL_PREFIX)?.split('/');
    let slug = parts.next()?;
    // The plain Android phone, before there were real ones: a Pixel 10 Pro now.
    let legacy = slug == "android-phone";
    let kind = if legacy { FrameKind::Android } else { FrameKind::ALL.into_iter().find(|k| k.slug() == slug)? };
    let wanted = match (kind, parts.next()?) {
        (_, "black") if legacy => "obsidian",
        (_, "silver") if legacy => "porcelain",
        (FrameKind::MonitorXdr, "black") => "silver",
        (FrameKind::WatchUltra, "natural") => "natural-titanium",
        (FrameKind::WatchUltra, "black") => "black-titanium",
        (_, w) => w,
    };
    let color = *kind.colors().iter().find(|c| color_slug(c) == wanted)?;
    let landscape = match parts.next() {
        None => false,
        Some("landscape") if kind.turns() => true,
        Some(_) => return None,
    };
    parts.next().is_none().then_some((kind, color, landscape))
}

/// The longest side a frame is drawn at: plenty for a device filling a 4K picture.
pub const MAX_SIDE: f32 = 3072.0;

/// Draws a device's frame in one of its `colors()` (its first for a name that isn't one).
/// `landscape` turns one that `turns()` a quarter turn anticlockwise (a phone's top to the left);
/// it's ignored for the others.
pub fn draw(kind: FrameKind, color: &str, landscape: bool) -> Frame {
    draw_at_density(kind, color, landscape, 1, Default::default())
}

/// The catalogue keeps native screen pixels. Rasterise the small Ultra 4
/// artwork at 3x for the texture, including the aperture and its corner radius.
pub fn draw_for_render(kind: FrameKind, color: &str, landscape: bool) -> Frame {
    draw_with_band(kind, color, landscape, Default::default())
}

pub fn draw_with_band(kind: FrameKind, color: &str, landscape: bool, band: crate::watch::WatchBand) -> Frame {
    draw_at_density(kind, color, landscape, if kind == FrameKind::WatchUltra4 { 3 } else { 1 }, band)
}

fn draw_at_density(kind: FrameKind, color: &str, landscape: bool, density: u32, band: crate::watch::WatchBand) -> Frame {
    let color = kind.colors().iter().copied().find(|c| *c == color).unwrap_or(kind.colors()[0]);
    let l = kind.layout();
    let mut c = Canvas::new(&l, density);
    match kind {
        FrameKind::Phone | FrameKind::PhoneMax | FrameKind::Iphone17 | FrameKind::Air => phone(&mut c, &l, kind, color),
        FrameKind::DuoInner => duo_inner(&mut c, &l, color),
        FrameKind::DuoOuter => duo_outer(&mut c, &l, color),
        FrameKind::Android | FrameKind::PixelXl | FrameKind::Galaxy => android(&mut c, &l, kind, color),
        FrameKind::Tablet11 | FrameKind::Tablet13 => tablet(&mut c, &l, color),
        FrameKind::Laptop => laptop(&mut c, &l, color, false),
        FrameKind::LaptopOled => laptop(&mut c, &l, color, true),
        FrameKind::Desktop => desktop(&mut c, &l, color),
        FrameKind::Monitor => monitor(&mut c, &l),
        FrameKind::MonitorXdr => monitor_xdr(&mut c, &l),
        FrameKind::Watch => watch(&mut c, &l, color),
        FrameKind::WatchUltra | FrameKind::WatchUltra4 => watch_ultra(&mut c, &l, color, kind == FrameKind::WatchUltra4, band),
    }
    let upright = c.finish(&l);
    if landscape && kind.turns() { turned(upright) } else { upright }
}

/// The size of the picture `draw` makes and its screen hole, without drawing it.
pub fn layout(kind: FrameKind, landscape: bool) -> (u32, u32, [f32; 4], f32) {
    let l = kind.layout();
    let s = l.scale();
    let (w, h) = l.pixels();
    let hole = [l.hole[0] * s, l.hole[1] * s, l.hole[2] * s, l.hole[3] * s];
    if landscape && kind.turns() {
        (h, w, [hole[1], w as f32 - hole[0] - hole[2], hole[3], hole[2]], l.corner * s)
    } else {
        (w, h, hole, l.corner * s)
    }
}

/// A quarter turn anticlockwise.
fn turned(f: Frame) -> Frame {
    let (w, h) = (f.width as usize, f.height as usize);
    let mut rgba = vec![0u8; w * h * 4];
    // The new picture is h wide and w tall: its (x, y) is the old (w - 1 - y, x).
    for y in 0..w {
        for x in 0..h {
            let from = (x * w + (w - 1 - y)) * 4;
            let to = (y * h + x) * 4;
            rgba[to..to + 4].copy_from_slice(&f.rgba[from..from + 4]);
        }
    }
    let [hx, hy, hw, hh] = f.hole;
    Frame { width: f.height, height: f.width, rgba, hole: [hy, f.width as f32 - hx - hw, hh, hw], corner: f.corner }
}

// MARK: Drawing

/// A picture's size and screen hole in the device's own units (its screen's pixels).
struct Layout {
    w: f32,
    h: f32,
    hole: [f32; 4],
    corner: f32,
}

impl Layout {
    /// Pixels per unit: 1 unless the picture would be longer than `MAX_SIDE`.
    fn scale(&self) -> f32 {
        (MAX_SIDE / self.w.max(self.h)).min(1.0)
    }

    fn pixels(&self) -> (u32, u32) {
        let s = self.scale();
        ((self.w * s).round() as u32, (self.h * s).round() as u32)
    }
}

/// A rectangle with round corners (radii: top left, top right, bottom right, bottom left), y down.
#[derive(Clone, Copy)]
struct RRect {
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    r: [f32; 4],
}

impl RRect {
    fn new(x0: f32, y0: f32, x1: f32, y1: f32, r: f32) -> Self {
        RRect { x0, y0, x1, y1, r: [r; 4] }
    }

    fn radius_at(&self, px: f32, py: f32) -> f32 {
        match (px < 0.0, py < 0.0) {
            (true, true) => self.r[0],
            (false, true) => self.r[1],
            (false, false) => self.r[2],
            (true, false) => self.r[3],
        }
    }

    /// Distance from the edge (negative inside) and the way the nearest edge faces.
    fn sd_normal(&self, x: f32, y: f32) -> (f32, [f32; 2]) {
        let (px, py) = (x - (self.x0 + self.x1) * 0.5, y - (self.y0 + self.y1) * 0.5);
        let (bx, by) = ((self.x1 - self.x0) * 0.5, (self.y1 - self.y0) * 0.5);
        let r = self.radius_at(px, py).min(bx).min(by);
        let (qx, qy) = (px.abs() - bx + r, py.abs() - by + r);
        let (sx, sy) = (px.signum(), py.signum());
        if qx > 0.0 && qy > 0.0 {
            let len = (qx * qx + qy * qy).sqrt();
            (len - r, [sx * qx / len, sy * qy / len])
        } else if qx > qy {
            (qx - r, [sx, 0.0])
        } else {
            (qy - r, [0.0, sy])
        }
    }

    fn sd(&self, x: f32, y: f32) -> f32 {
        self.sd_normal(x, y).0
    }

    /// The same shape `t` smaller all round (larger when negative), its corners following.
    fn inset(&self, t: f32) -> RRect {
        RRect { x0: self.x0 + t, y0: self.y0 + t, x1: self.x1 - t, y1: self.y1 - t, r: self.r.map(|r| (r - t).max(0.0)) }
    }

    fn bounds(&self) -> [f32; 4] {
        [self.x0, self.y0, self.x1, self.y1]
    }
}

/// The picture being drawn: premultiplied colour (sRGB values, as a picture editor layers them).
struct Canvas {
    w: usize,
    h: usize,
    /// Pixels per unit.
    s: f32,
    px: Vec<[f32; 4]>,
}

impl Canvas {
    fn new(l: &Layout, density: u32) -> Self {
        let (w, h) = l.pixels();
        let (w, h) = (w * density, h * density);
        Canvas { w: w as usize, h: h as usize, s: l.scale() * density as f32, px: vec![[0.0; 4]; (w * h) as usize] }
    }

    /// How much of a pixel a shape covers, from its distance to the shape's edge in units.
    fn cover(&self, d: f32) -> f32 {
        (0.5 - d * self.s).clamp(0.0, 1.0)
    }

    /// The pixels in `bounds` (units, grown a little for edges) with their centres in units.
    fn each(&mut self, bounds: [f32; 4], mut f: impl FnMut(&Canvas, f32, f32, &mut [f32; 4])) {
        let s = self.s;
        let x0 = ((bounds[0] * s).floor() as isize - 2).clamp(0, self.w as isize) as usize;
        let y0 = ((bounds[1] * s).floor() as isize - 2).clamp(0, self.h as isize) as usize;
        let x1 = ((bounds[2] * s).ceil() as isize + 2).clamp(0, self.w as isize) as usize;
        let y1 = ((bounds[3] * s).ceil() as isize + 2).clamp(0, self.h as isize) as usize;
        for y in y0..y1 {
            for x in x0..x1 {
                let mut p = self.px[y * self.w + x];
                f(self, (x as f32 + 0.5) / s, (y as f32 + 0.5) / s, &mut p);
                self.px[y * self.w + x] = p;
            }
        }
    }

    /// Paints over what's there: `f` gives a point's colour and how much of it there is (0..1).
    fn paint(&mut self, bounds: [f32; 4], f: impl Fn(&Canvas, f32, f32) -> ([f32; 3], f32)) {
        self.each(bounds, |c, x, y, p| {
            let (rgb, a) = f(c, x, y);
            if a <= 0.0 { return; }
            let a = a.min(1.0);
            for i in 0..3 {
                p[i] = rgb[i] * a + p[i] * (1.0 - a);
            }
            p[3] = a + p[3] * (1.0 - a);
        });
    }

    /// One colour inside a shape.
    fn fill(&mut self, shape: RRect, rgb: [f32; 3]) {
        self.paint(shape.bounds(), |c, x, y| (rgb, c.cover(shape.sd(x, y))));
    }

    /// Clears what's there inside a shape: the screen's hole.
    fn cut(&mut self, shape: RRect) {
        self.each(shape.bounds(), |c, x, y, p| {
            let keep = 1.0 - c.cover(shape.sd(x, y));
            *p = p.map(|v| v * keep);
        });
    }

    fn finish(self, l: &Layout) -> Frame {
        let s = self.s;
        let mut rgba = Vec::with_capacity(self.px.len() * 4);
        for p in &self.px {
            rgba.extend(p.map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8));
        }
        Frame {
            width: self.w as u32,
            height: self.h as u32,
            rgba,
            hole: [l.hole[0] * s, l.hole[1] * s, l.hole[2] * s, l.hole[3] * s],
            corner: l.corner * s,
        }
    }
}

fn mix(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn smoothstep(a: f32, b: f32, x: f32) -> f32 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// A value between the stops `(at, value)` nearest `x` (stops in rising order of `at`).
fn ramp(stops: &[(f32, f32)], x: f32) -> f32 {
    if x <= stops[0].0 {
        return stops[0].1;
    }
    for pair in stops.windows(2) {
        let ((a, va), (b, vb)) = (pair[0], pair[1]);
        if x <= b {
            return mix(va, vb, (x - a) / (b - a).max(1e-6));
        }
    }
    stops[stops.len() - 1].1
}

/// Fine grain, the same at a point whatever the picture's size: -1..1.
fn grain(x: f32, y: f32) -> f32 {
    let (xi, yi) = (x.floor() as i32 as u32, y.floor() as i32 as u32);
    let mut h = xi.wrapping_mul(0x9E37_79B1) ^ yi.wrapping_mul(0x85EB_CA77);
    h ^= h >> 15;
    h = h.wrapping_mul(0x2C1B_3C6D);
    h ^= h >> 12;
    (h & 0xFFFF) as f32 / 32767.5 - 1.0
}

/// Where the light is, as a product picture is lit: above, a little to the left (y down).
const LIGHT: [f32; 2] = [-0.24, -0.97];

/// How much a part of an edge facing `n` is turned to the light: -1..1.
fn facing(n: [f32; 2]) -> f32 {
    n[0] * LIGHT[0] + n[1] * LIGHT[1]
}

/// A metal finish: its colour at its brightest, how dark its shaded parts get (0 = black), and
/// how grainy it is (bead-blasted metal has a fine sparkle, more visible the darker it is).
#[derive(Clone, Copy)]
struct Metal {
    peak: [f32; 3],
    floor: f32,
    grain: f32,
}

/// Across a phone's rounded rim (0 its outer edge, 1 its inner), measured on a real one: it
/// brightens to a highlight three quarters across, then falls away quickly into the gap before
/// the glass.
const ROUND_RIM: &[(f32, f32)] = &[(0.0, 0.47), (0.3, 0.66), (0.55, 0.85), (0.74, 1.0), (0.82, 0.93), (0.9, 0.62), (1.0, 0.16)];
/// Across a flat-sided edge with a bevel (a tablet's, a laptop lid's): the bevel catches the
/// light just inside the outer edge, the rest is in half shade.
const FLAT_RIM: &[(f32, f32)] = &[(0.0, 0.5), (0.12, 0.78), (0.26, 0.9), (0.45, 0.72), (0.6, 0.58), (0.9, 0.54), (1.0, 0.2)];

impl Metal {
    const fn new(peak: [f32; 3], floor: f32, grain: f32) -> Metal {
        Metal { peak, floor, grain }
    }

    /// The metal at brightness `v` (1 its brightest) at a point, with its grain.
    fn at(&self, v: f32, x: f32, y: f32) -> [f32; 3] {
        let v = mix(self.floor, 1.0, v) * (1.0 + self.grain * grain(x, y));
        self.peak.map(|c| (c * v).clamp(0.0, 1.0))
    }

    /// The colour of a band of it `u` of the way across (0 the outer edge, 1 the inner), where
    /// the band faces `n`, shaded across by `profile`.
    fn band(&self, profile: &[(f32, f32)], u: f32, n: [f32; 2], x: f32, y: f32) -> [f32; 3] {
        // The top catches the light, the bottom is in the device's own shade, most at its very edge.
        let f = facing(n);
        let lit = mix(0.84, 1.0, f * 0.5 + 0.5) * mix(1.0, mix(0.72, 1.0, smoothstep(0.0, 0.5, u)), (-f).max(0.0));
        let v = mix(self.floor, 1.0, ramp(profile, u)) * lit * (1.0 + self.grain * grain(x, y) * (1.0 - u * 0.5));
        self.peak.map(|c| (c * v).clamp(0.0, 1.0))
    }
}

/// A metal rim `t` wide just inside `outer`, shaded across by `profile`; with `glass` more than
/// 0, the dark gap and the glass's bright edge inside it, as far in as `t + glass`.
fn rim(c: &mut Canvas, outer: RRect, t: f32, glass: f32, metal: Metal, profile: &[(f32, f32)]) {
    c.paint(outer.bounds(), |c, x, y| {
        let (d, n) = outer.sd_normal(x, y);
        let a = c.cover(d);
        let depth = -d;
        if a <= 0.0 || depth > t + glass + 1.0 {
            return ([0.0; 3], 0.0);
        }
        if depth <= t {
            // Blend into what's inside over the last pixel, so the rim's inner edge is clean.
            return (metal.band(profile, (depth / t).clamp(0.0, 1.0), n, x, y), a * if glass > 0.0 { 1.0 } else { c.cover(depth - t) });
        }
        if glass <= 0.0 {
            return ([0.0; 3], 0.0);
        }
        // Past the metal: the glass's polished edge shows as a thin line, set in a little where
        // it faces the light, fading into the black border.
        let f = facing(n).max(0.0);
        let at = depth - t - 1.5 - 5.0 * f;
        let line = if at < 0.0 { smoothstep(-1.5, 0.0, at) } else { (-at / 3.2).exp() };
        let v = 0.34 * line * mix(0.8, 1.0, f);
        (metal.peak.map(|p| v * mix(1.0, p, 0.25)), a)
    });
}

/// A button standing `out` proud of the body's side: `side` -1 on the left, 1 on the right,
/// from `y0` to `y1`, the body's edge at `edge`.
fn side_button(c: &mut Canvas, edge: f32, side: f32, y0: f32, y1: f32, out: f32, metal: Metal) {
    // It reaches under the body's edge, which is drawn over it.
    let (xa, xb) = if side < 0.0 { (edge - out, edge + 6.0) } else { (edge - 6.0, edge + out) };
    let shape = RRect::new(xa, y0, xb, y1, 5.0);
    c.paint(shape.bounds(), |c, x, y| {
        let (d, _) = shape.sd_normal(x, y);
        // A polished face: bright down its middle, a dark line where it meets the body and round
        // its edge, its top end in shade and its bottom end catching the light.
        let across = ((x - edge) * side / out).clamp(0.0, 1.0);
        let face = smoothstep(0.0, 0.3, across) * mix(1.0, 0.8, smoothstep(0.6, 1.0, across));
        let top = 1.0 - 0.45 * (1.0 - smoothstep(0.0, 10.0, y - y0));
        let bottom = 0.22 * (1.0 - smoothstep(4.0, 16.0, y1 - y)) * smoothstep(0.0, 4.0, y1 - y);
        let outline = smoothstep(0.0, 2.0, -d);
        let v = (mix(0.42, 1.0, face) * top + bottom) * mix(0.5, 1.0, outline) * (1.0 + metal.grain * 0.5 * grain(x, y));
        (metal.peak.map(|p| (p * mix(metal.floor, 1.0, v)).clamp(0.0, 1.0)), c.cover(d))
    });
}

/// The same on the top edge, from `x0` to `x1`.
fn top_button(c: &mut Canvas, edge: f32, x0: f32, x1: f32, out: f32, metal: Metal) {
    let shape = RRect::new(x0, edge - out, x1, edge + 6.0, 5.0);
    c.paint(shape.bounds(), |c, x, y| {
        let (d, _) = shape.sd_normal(x, y);
        let across = ((edge - y) / out).clamp(0.0, 1.0);
        let face = smoothstep(0.0, 0.3, across) * mix(1.0, 0.85, smoothstep(0.6, 1.0, across));
        let ends = smoothstep(0.0, 8.0, (x - x0).min(x1 - x)).max(0.5);
        let v = mix(0.45, 1.0, face) * ends * mix(0.5, 1.0, smoothstep(0.0, 2.0, -d)) * (1.0 + metal.grain * 0.5 * grain(x, y));
        (metal.peak.map(|p| (p * mix(metal.floor, 1.0, v)).clamp(0.0, 1.0)), c.cover(d))
    });
}

const BLACK: [f32; 3] = [0.0, 0.0, 0.0];

fn grey(v: f32) -> [f32; 3] {
    [v, v, v]
}

fn scaled(c: [f32; 3], k: f32) -> [f32; 3] {
    c.map(|v| (v * k).clamp(0.0, 1.0))
}

fn hole_rect(l: &Layout) -> RRect {
    let [hx, hy, hw, hh] = l.hole;
    RRect::new(hx, hy, hx + hw, hy + hh, l.corner)
}

/// A round shape.
fn circle(cx: f32, cy: f32, r: f32) -> RRect {
    RRect::new(cx - r, cy - r, cx + r, cy + r, r)
}

// MARK: Phones

fn phone(c: &mut Canvas, l: &Layout, kind: FrameKind, color: &str) {
    // Titanium (the 17's aluminium). The darker the finish, the more its grain shows.
    let metal = match (kind, color) {
        (FrameKind::Iphone17, "Lavender") => Metal::new([0.86, 0.80, 0.93], 0.0, 0.04),
        (FrameKind::Iphone17, "Sage") => Metal::new([0.68, 0.76, 0.64], 0.05, 0.05),
        (FrameKind::Iphone17, "Mist Blue") => Metal::new([0.70, 0.80, 0.92], 0.0, 0.04),
        (FrameKind::Iphone17, "White") => Metal::new([0.93, 0.93, 0.94], 0.0, 0.035),
        (FrameKind::Iphone17, _) => Metal::new([0.28, 0.28, 0.29], 0.3, 0.14),
        (FrameKind::Air, "Sky Blue") => Metal::new([0.80, 0.86, 0.93], 0.0, 0.035),
        (FrameKind::Air, "Light Gold") => Metal::new([0.94, 0.89, 0.79], 0.0, 0.035),
        (FrameKind::Air, "Cloud White") => Metal::new([0.95, 0.95, 0.94], 0.0, 0.035),
        (FrameKind::Air, _) => Metal::new([0.25, 0.25, 0.26], 0.3, 0.16),
        (_, "Black") => Metal::new([0.31, 0.31, 0.32], 0.3, 0.16),
        (_, "Blue") => Metal::new([0.30, 0.37, 0.52], 0.15, 0.10),
        (_, "Orange") => Metal::new([0.96, 0.58, 0.34], 0.0, 0.045),
        (_, "Burgundy") => Metal::new([0.58, 0.31, 0.35], 0.12, 0.09),
        (_, "Glacier") => Metal::new([0.80, 0.87, 0.97], 0.0, 0.035),
        _ => Metal::new([0.95, 0.95, 0.955], 0.0, 0.035),
    };
    let screen = hole_rect(l);
    let [hx, hy, hw, _] = l.hole;
    // The body: 48 round the screen, of which the rim is 21.
    let body = screen.inset(-48.0);
    let (rim_w, glass) = (21.0, 14.0);

    // Buttons first, so the body's edge covers where they meet it. Where they sit is measured
    // down a Pro; a Pro Max's sit the same distance from its top. The 17's and the Air's are
    // measured in millimetres from the top (their middles and lengths), Camera Control the lower
    // one on the right, nearly flush.
    let own: Option<(f32, [(f32, f32); 3], [(f32, f32); 2])> = match kind {
        FrameKind::Iphone17 => Some((149.6, [(33.25, 7.1), (48.7, 11.8), (64.1, 11.8)], [(56.2, 18.8), (102.7, 18.6)])),
        FrameKind::Air => Some((156.2, [(31.9, 6.6), (46.65, 11.1), (61.55, 11.1)], [(54.15, 17.9), (105.95, 17.1)])),
        _ => None,
    };
    if let Some((height, left, right)) = own {
        let mm = (body.y1 - body.y0) / height;
        let at = |(mid, len): (f32, f32)| (body.y0 + (mid - len * 0.5) * mm, body.y0 + (mid + len * 0.5) * mm);
        for b in left {
            let (y0, y1) = at(b);
            side_button(c, body.x0, -1.0, y0, y1, 8.0, metal);
        }
        for (i, b) in right.into_iter().enumerate() {
            let (y0, y1) = at(b);
            side_button(c, body.x1, 1.0, y0, y1, if i == 0 { 8.0 } else { 4.0 }, metal);
        }
    } else {
        for (y0, y1) in [(580.0, 705.0), (797.0, 1000.0), (1054.0, 1257.0)] {
            side_button(c, body.x0, -1.0, y0, y1, 8.0, metal);
        }
        side_button(c, body.x1, 1.0, 867.0, 1187.0, 8.0, metal);
    }

    c.fill(body, BLACK);
    rim(c, body, rim_w, glass, metal, ROUND_RIM);

    // Antenna lines: bands of plastic across the rim, a little greyer than the metal.
    let mean = (metal.peak[0] + metal.peak[1] + metal.peak[2]) / 3.0;
    let line = |c: &mut Canvas, bx: [f32; 4]| {
        c.paint(bx, |c, x, y| {
            let (d, _) = body.sd_normal(x, y);
            let inside = c.cover(d) * c.cover(-d - rim_w * 0.86);
            let within = c.cover((bx[0] - x).max(x - bx[2]).max(bx[1] - y).max(y - bx[3]));
            (metal.peak.map(|p| mix(p, mean, 0.5) * 0.62), inside * within * 0.55)
        });
    };
    let (band, from_end) = (27.0, 312.0);
    for y in [body.y0 + from_end - 21.0, body.y1 - from_end + 21.0] {
        line(c, [body.x0 - 1.0, y - band * 0.5, body.x0 + rim_w, y + band * 0.5]);
        line(c, [body.x1 - rim_w, y - band * 0.5, body.x1 + 1.0, y + band * 0.5]);
    }
    let across = body.x1 - from_end;
    line(c, [across - band * 0.5, body.y0 - 1.0, across + band * 0.5, body.y0 + rim_w]);
    let across = body.x0 + from_end;
    line(c, [across - band * 0.5, body.y1 - rim_w, across + band * 0.5, body.y1 + 1.0]);

    c.cut(screen);

    // The island: a black pill, 42 below the screen's top, its camera at its right end.
    let mid = hx + hw * 0.5;
    c.fill(RRect::new(mid - 141.0, hy + 42.0, mid + 141.0, hy + 152.0, 55.0), BLACK);
    lens(c, mid + 86.0, hy + 97.0, 12.0);
}

fn duo_metal(color: &str) -> Metal {
    match color {
        "Star White" => Metal::new([0.95, 0.94, 0.91], 0.0, 0.03),
        _ => Metal::new([0.27, 0.32, 0.47], 0.15, 0.10),
    }
}

/// The Duo open, its inner screen: a thin even border, its buttons on the left and the top.
fn duo_inner(c: &mut Canvas, l: &Layout, color: &str) {
    let metal = duo_metal(color);
    let screen = hole_rect(l);
    let body = screen.inset(-66.0);
    for (y0, y1) in [(560.0, 730.0), (800.0, 1040.0)] {
        side_button(c, body.x0, -1.0, y0, y1, 7.0, metal);
    }
    top_button(c, body.y0, body.x0 + 980.0, body.x0 + 1230.0, 7.0, metal);
    c.fill(body, BLACK);
    rim(c, body, 13.0, 12.0, metal, ROUND_RIM);
    c.cut(screen);
}

/// The Duo closed, its cover screen: the hinge down its left side, the corners away from it
/// round, a camera in the screen's top right corner.
fn duo_outer(c: &mut Canvas, l: &Layout, color: &str) {
    let metal = duo_metal(color);
    let [hx, hy, hw, hh] = l.hole;
    let body = RRect { x0: 44.0, y0: 14.0, x1: hx + hw + 54.0, y1: l.h - 14.0, r: [34.0, 158.0, 158.0, 34.0] };
    // The hinge: a barrel seen from its side, lit along its length.
    let hinge = RRect::new(12.0, 22.0, 66.0, l.h - 22.0, 18.0);
    c.paint(hinge.bounds(), |c, x, y| {
        let u = ((x - hinge.x0) / 40.0).clamp(0.0, 1.0);
        let v = ramp(&[(0.0, 0.45), (0.3, 1.0), (0.5, 0.8), (1.0, 0.5)], u);
        (metal.at(v, x, y), c.cover(hinge.sd(x, y)))
    });
    for (x0, x1) in [(body.x1 - 620.0, body.x1 - 470.0), (body.x1 - 420.0, body.x1 - 250.0)] {
        top_button(c, body.y0, x0, x1, 7.0, metal);
    }
    c.fill(body, BLACK);
    rim(c, body, 13.0, 12.0, metal, ROUND_RIM);
    // The glass shows the screen out to its own round corners; the recording's card behind it
    // is a plain rectangle.
    c.cut(RRect { x0: hx, y0: hy, x1: hx + hw, y1: hy + hh, r: [l.corner, 108.0, 108.0, l.corner] });
    let (cx, cy) = (hx + hw - 112.0, hy + 112.0);
    c.fill(circle(cx, cy, 44.0), BLACK);
    lens(c, cx, cy, 17.0);
}

/// An Android phone, as measured flat-on (Matte's renders of each): an even border round the
/// screen, a camera through it, both buttons on the right. A Pixel's frame is polished
/// aluminium, round-edged; a Galaxy's is satin titanium, flat with a bevel.
fn android(c: &mut Canvas, l: &Layout, kind: FrameKind, color: &str) {
    let galaxy = kind == FrameKind::Galaxy;
    let metal = match color {
        "Obsidian" => Metal::new([0.78, 0.80, 0.80], 0.2, 0.02),
        "Porcelain" => Metal::new([0.95, 0.92, 0.86], 0.0, 0.02),
        "Moonstone" => Metal::new([0.66, 0.72, 0.80], 0.1, 0.02),
        "Jade" => Metal::new([0.84, 0.91, 0.84], 0.0, 0.02),
        "Sky Blue" => Metal::new([0.74, 0.84, 0.93], 0.0, 0.045),
        "Cobalt Violet" => Metal::new([0.44, 0.40, 0.64], 0.15, 0.08),
        "Silver Shadow" => Metal::new([0.80, 0.81, 0.83], 0.0, 0.05),
        "White" => Metal::new([0.93, 0.93, 0.92], 0.0, 0.04),
        "Pink Gold" => Metal::new([0.92, 0.80, 0.76], 0.0, 0.045),
        _ => Metal::new([0.34, 0.34, 0.35], 0.3, 0.12),
    };
    let screen = hole_rect(l);
    let [hx, _, hw, _] = l.hole;
    // Pixels a millimetre: the screen's width over the phone's less its border.
    let (width, border) = match kind {
        FrameKind::PixelXl => (76.6, 2.9),
        FrameKind::Galaxy => (78.1, 2.5),
        _ => (72.0, 2.9),
    };
    let mm = hw / (width - 2.0 * border);
    let body = screen.inset(-border * mm);
    let tall = body.y1 - body.y0;
    // Buttons by where their middles are down the phone and half their length, both as shares
    // of its height: a Pixel's power key above its long volume key, a Galaxy's below.
    let keys = if galaxy { [(0.247, 0.0615), (0.407, 0.04)] } else { [(0.316, 0.04), (0.471, 0.067)] };
    for (at, half) in keys {
        side_button(c, body.x1, 1.0, body.y0 + (at - half) * tall, body.y0 + (at + half) * tall, 7.0, metal);
    }
    c.fill(body, BLACK);
    if galaxy {
        rim(c, body, 1.07 * mm, 8.0, metal, FLAT_RIM);
    } else {
        rim(c, body, 1.3 * mm, 10.0, metal, ROUND_RIM);
    }
    c.cut(screen);
    // The camera through the screen, its middle 8.1 mm below a Pixel's top and 6.1 below a Galaxy's.
    let (r, below) = if galaxy { (1.6, 6.1) } else { (2.2, 8.1) };
    let (cx, cy) = (hx + hw * 0.5, body.y0 + below * mm);
    c.fill(circle(cx, cy, r * mm), BLACK);
    lens(c, cx, cy, r * mm * 0.42);
}

// MARK: Tablet

fn tablet(c: &mut Canvas, l: &Layout, color: &str) {
    let metal = match color {
        "Space Black" => Metal::new([0.30, 0.30, 0.31], 0.3, 0.14),
        _ => Metal::new([0.92, 0.92, 0.93], 0.0, 0.03),
    };
    let screen = hole_rect(l);
    let body = screen.inset(-91.0);
    // The top button near its right end, the volume buttons at the top of its right side.
    top_button(c, body.y0, body.x1 - 330.0, body.x1 - 200.0, 5.0, metal);
    side_button(c, body.x1, 1.0, body.y0 + 210.0, body.y0 + 340.0, 5.0, metal);
    side_button(c, body.x1, 1.0, body.y0 + 380.0, body.y0 + 510.0, 5.0, metal);
    c.fill(body, BLACK);
    rim(c, body, 10.0, 0.0, metal, FLAT_RIM);
    // A hair of the glass's edge inside the metal.
    let glass = body.inset(10.0);
    c.paint(glass.bounds(), |c, x, y| {
        let depth = -glass.sd(x, y);
        (grey(0.22), c.cover(-depth) * (1.0 - smoothstep(0.5, 3.5, depth)))
    });
    c.cut(screen);
    // The camera in the long right border (the top, held on its side), a sensor either side.
    let (cx, cy) = (body.x1 - 10.0 - 40.5, (body.y0 + body.y1) * 0.5);
    lens(c, cx, cy, 6.5);
    for dy in [-62.0, 66.0] {
        c.fill(circle(cx, cy + dy, 4.0), [0.035, 0.035, 0.05]);
    }
}

// MARK: Computers

/// Brushed aluminium down a face: `v` its brightness there.
fn aluminium(metal: Metal, v: f32, x: f32, y: f32) -> [f32; 3] {
    metal.at(v, x, y)
}

/// A laptop seen from its front: the lid standing, the base's front edge under it.
fn laptop(c: &mut Canvas, l: &Layout, color: &str, oled: bool) {
    let metal = match color {
        "Space Black" => Metal::new([0.33, 0.33, 0.345], 0.25, 0.10),
        _ => Metal::new([0.95, 0.95, 0.955], 0.0, 0.028),
    };
    let dark = color == "Space Black";
    let screen = hole_rect(l);
    let [hx, hy, hw, hh] = l.hole;
    let (mid, top) = (hx + hw * 0.5, hy - 55.0);
    let base_top = hy + hh + 121.0;
    let base = RRect { x0: 28.0, y0: base_top, x1: l.w - 28.0, y1: base_top + 137.0, r: [10.0, 10.0, 64.0, 64.0] };

    // The feet, under the base.
    for x0 in [263.0, l.w - 505.0] {
        let foot = RRect { x0, y0: base.y1 - 12.0, x1: x0 + 242.0, y1: base.y1 + 18.0, r: [0.0, 0.0, 12.0, 12.0] };
        c.paint(foot.bounds(), |c, x, y| (grey(mix(0.42, 0.22, smoothstep(base.y1, base.y1 + 16.0, y))), c.cover(foot.sd(x, y))));
    }

    // The lid: a thin metal edge, a dark gasket, then black glass to the screen. It goes on
    // down behind the base.
    let lid = RRect { x0: hx - 55.0, y0: top, x1: hx + hw + 55.0, y1: base_top + 20.0, r: [58.0, 58.0, 26.0, 26.0] };
    c.fill(lid, BLACK);
    c.paint(lid.bounds(), |c, x, y| {
        let (d, n) = lid.sd_normal(x, y);
        let depth = -d;
        if depth > 19.0 { return ([0.0; 3], 0.0); }
        if depth <= 8.0 {
            let v = ramp(&[(0.0, 1.0), (0.2, 0.84), (0.4, 0.6), (1.0, 0.52)], depth / 8.0) * mix(0.9, 1.0, facing(n) * 0.5 + 0.5);
            return (metal.at(v, x, y), c.cover(d));
        }
        (grey(if dark { 0.09 } else { 0.12 }), c.cover(depth - 18.0))
    });
    // Under the screen: the strip the maker's name is on, a little lighter than the glass.
    // (Not on the OLED model: black glass all the way down.)
    if !oled {
        let strip = RRect::new(lid.x0 + 18.0, hy + hh + 36.0, lid.x1 - 18.0, hy + hh + 61.0, 0.0);
        c.fill(strip, grey(0.075));
    }
    c.cut(screen);

    if oled {
        // The OLED model's camera: a pill in the screen 18 under its top, the lens to its right.
        let (pw, ph) = (116.0, 61.0);
        let cy = hy + 18.0 + ph * 0.5;
        c.fill(RRect::new(mid - pw * 0.5, cy - ph * 0.5, mid + pw * 0.5, cy + ph * 0.5, ph * 0.5), BLACK);
        c.fill(circle(mid + 26.0, cy, 13.0), grey(0.045));
        lens(c, mid + 26.0, cy, 5.0);
    } else {
        // The notch: down from the top border into the screen, its camera in it.
        let notch = RRect { x0: mid - 184.0, y0: hy - 30.0, x1: mid + 184.0, y1: hy + 63.0, r: [0.0, 0.0, 18.0, 18.0] };
        c.fill(notch, BLACK);
        c.fill(circle(mid, hy + 17.0, 13.0), grey(0.045));
        lens(c, mid, hy + 17.0, 5.0);
    }

    // The base's front edge: its top face lit, a shaded band where it turns under, a bright
    // lip along the bottom; darker round its two ends.
    c.paint(base.bounds(), |c, x, y| {
        let u = (y - base.y0) / (base.y1 - base.y0);
        let v = ramp(&[(0.0, 0.9), (0.45, 0.98), (0.55, 0.9), (0.64, 0.58), (0.8, 0.54), (0.87, 0.8), (0.93, 0.92), (0.97, 0.8), (1.0, 0.5)], u);
        let end = smoothstep(0.0, 110.0, (x - base.x0).min(base.x1 - x));
        let lit = mix(0.62, 1.0, end) * if dark { mix(0.55, 1.0, ramp(&[(0.0, 0.5), (0.5, 0.75), (0.64, 0.2), (0.85, 0.5), (0.93, 1.0), (1.0, 0.4)], u)) } else { 1.0 };
        (aluminium(metal, v * lit, x, y), c.cover(base.sd(x, y)))
    });
    // The scoop a thumb opens the lid by: cut into the base's top, lit inside.
    let scoop = RRect { x0: mid - 331.0, y0: base.y0 - 20.0, x1: mid + 331.0, y1: base.y0 + 45.0, r: [0.0, 0.0, 34.0, 34.0] };
    c.paint(scoop.bounds(), |c, x, y| {
        if y < base.y0 - 0.5 { return ([0.0; 3], 0.0); }
        let d = scoop.sd(x, y);
        let ends = smoothstep(0.0, 60.0, (x - scoop.x0).min(scoop.x1 - x));
        let v = mix(0.72, 1.06, ends) * mix(1.0, 0.9, smoothstep(0.0, 45.0, y - base.y0));
        let edge = smoothstep(0.0, 3.0, -d);
        (scaled(metal.at(v, x, y), mix(0.6, 1.0, edge)), c.cover(d))
    });
}

/// A desktop with its computer in its chin: a pale border round the screen, the chin and the
/// stand in the colour.
fn desktop(c: &mut Canvas, l: &Layout, color: &str) {
    // The chin, and the stand (a little deeper: it's in the chin's shade).
    let (chin, stand): ([f32; 3], [f32; 3]) = match color {
        "Blue" => ([0.75, 0.81, 0.905], [0.72, 0.77, 0.875]),
        "Green" => ([0.755, 0.85, 0.785], [0.73, 0.81, 0.75]),
        "Yellow" => ([0.98, 0.935, 0.745], [0.93, 0.87, 0.67]),
        "Orange" => ([0.97, 0.805, 0.70], [0.94, 0.79, 0.72]),
        "Pink" => ([0.97, 0.82, 0.855], [0.93, 0.74, 0.78]),
        "Purple" => ([0.785, 0.775, 0.89], [0.75, 0.73, 0.85]),
        _ => ([0.845, 0.85, 0.855], [0.83, 0.83, 0.84]),
    };
    let screen = hole_rect(l);
    let [hx, hy, hw, hh] = l.hole;
    let mid = hx + hw * 0.5;
    let body = RRect::new(21.0, 32.0, l.w - 21.0, hy + hh + 592.0, 80.0);
    let chin_top = hy + hh + 116.0;

    // The stand: a plate leaning back from its foot, darker under the chin and where it bends.
    let plate = RRect::new(mid - 561.0, body.y1 - 30.0, mid + 561.0, body.y1 + 690.0, 0.0);
    let metal = Metal::new(stand, 0.0, 0.012);
    c.paint(plate.bounds(), |c, x, y| {
        let u = (y - body.y1) / 690.0;
        let v = ramp(&[(0.0, 0.88), (0.1, 0.93), (0.45, 1.0), (0.8, 0.985), (0.93, 0.93), (0.985, 0.86), (1.0, 0.7)], u);
        let side = mix(0.94, 1.0, smoothstep(0.0, 14.0, (x - plate.x0).min(plate.x1 - x)));
        (metal.at(v * side, x, y), c.cover(plate.sd(x, y)))
    });
    // Its foot: the plate's front edge lying on the desk, bright along its top, two pads under it.
    let foot = RRect { x0: plate.x0, y0: plate.y1, x1: plate.x1, y1: plate.y1 + 50.0, r: [0.0, 0.0, 12.0, 12.0] };
    c.paint(foot.bounds(), |c, x, y| {
        let u = (y - foot.y0) / 50.0;
        let v = ramp(&[(0.0, 0.72), (0.12, 1.06), (0.5, 1.02), (0.85, 0.95), (1.0, 0.8)], u);
        let end = smoothstep(0.0, 40.0, (x - foot.x0).min(foot.x1 - x));
        (metal.at(v * mix(1.08, 1.0, end), x, y), c.cover(foot.sd(x, y)))
    });
    for x0 in [foot.x0 + 16.0, foot.x1 - 166.0] {
        c.fill(RRect::new(x0, foot.y1 - 2.0, x0 + 150.0, foot.y1 + 7.0, 3.0), scaled(stand, 0.55));
    }

    // The front: pale round the screen, the colour below it.
    c.paint(body.bounds(), |c, x, y| {
        let (d, n) = body.sd_normal(x, y);
        let edge = mix(0.955, 1.0, smoothstep(0.0, 4.0, -d)) * mix(0.985, 1.0, facing(n) * 0.5 + 0.5);
        let rgb = if y < chin_top {
            scaled([0.932, 0.936, 0.942], edge * mix(1.004, 0.996, y / chin_top))
        } else {
            scaled(chin, edge * mix(0.995, 1.01, (y - chin_top) / (body.y1 - chin_top)) * (1.0 + 0.006 * grain(x, y)))
        };
        (rgb, c.cover(d))
    });
    // A dark line round the screen: the glass's edge.
    c.fill(screen.inset(-6.0), grey(0.19));
    c.cut(screen);
    // The camera, in the border over the screen.
    let cy = hy - 72.0;
    c.fill(circle(mid, cy, 21.0), grey(0.075));
    lens(c, mid, cy, 6.0);
}

/// A display on a stand: a black border, a silver stand with a round opening for cables.
fn monitor(c: &mut Canvas, l: &Layout) {
    let metal = Metal::new([0.90, 0.90, 0.905], 0.0, 0.014);
    let screen = hole_rect(l);
    let [hx, hy, hw, hh] = l.hole;
    let mid = hx + hw * 0.5;
    let body = RRect::new(21.0, 22.0, l.w - 21.0, hy + hh + 118.0, 44.0);

    let plate = RRect::new(mid - 654.0, body.y1 - 30.0, mid + 654.0, body.y1 + 952.0, 0.0);
    let opening = circle(mid, body.y1 + 6.0, 176.0);
    c.paint(plate.bounds(), |c, x, y| {
        let u = (y - body.y1) / 952.0;
        let v = ramp(&[(0.0, 0.84), (0.12, 0.9), (0.5, 0.965), (0.85, 0.95), (0.96, 0.9), (0.99, 0.84), (1.0, 0.7)], u);
        let side = mix(0.95, 1.0, smoothstep(0.0, 14.0, (x - plate.x0).min(plate.x1 - x)));
        // Round the opening, its bevel: bright below, where it faces up to the light.
        let (od, on) = opening.sd_normal(x, y);
        let bevel = (1.0 - smoothstep(0.0, 26.0, od)) * mix(0.9, 1.12, (on[1] * 0.5 + 0.5).clamp(0.0, 1.0));
        (metal.at(mix(v * side, bevel, 1.0 - smoothstep(0.0, 26.0, od)), x, y), c.cover(plate.sd(x, y)) * c.cover(-od))
    });
    let foot = RRect { x0: plate.x0, y0: plate.y1, x1: plate.x1, y1: plate.y1 + 46.0, r: [0.0, 0.0, 12.0, 12.0] };
    c.paint(foot.bounds(), |c, x, y| {
        let u = (y - foot.y0) / 46.0;
        let v = ramp(&[(0.0, 0.66), (0.12, 1.05), (0.5, 1.02), (0.85, 0.95), (1.0, 0.8)], u);
        (metal.at(v, x, y), c.cover(foot.sd(x, y)))
    });
    for x0 in [foot.x0 + 30.0, foot.x1 - 180.0] {
        c.fill(RRect::new(x0, foot.y1 - 2.0, x0 + 150.0, foot.y1 + 8.0, 3.0), grey(0.3));
    }

    // The front: black glass to its edge, a thin line of the metal round it.
    c.paint(body.bounds(), |c, x, y| {
        let (d, n) = body.sd_normal(x, y);
        let line = (1.0 - smoothstep(0.5, 3.0, -d)) * mix(0.14, 0.3, facing(n) * 0.5 + 0.5);
        (grey(0.062 + line), c.cover(d))
    });
    c.fill(screen.inset(-6.0), grey(0.12));
    c.cut(screen);
    lens(c, mid, hy - 71.0, 7.0);
}

/// The Studio Display XDR from the front: black glass to the panel's edge, and under it the
/// upright plate (the bottom of its cable opening showing) sweeping forward into the foot, whose
/// front edge is all that shows of it. Sizes as the 3D one's (`monitor_xdr.rs`).
fn monitor_xdr(c: &mut Canvas, l: &Layout) {
    let metal = Metal::new([0.90, 0.90, 0.905], 0.0, 0.014);
    let screen = hole_rect(l);
    let [hx, hy, hw, hh] = l.hole;
    let mid = hx + hw * 0.5;
    let body = RRect::new(20.0, 20.0, l.w - 20.0, hy + hh + 114.0, 30.0);

    // The upright, 150 mm wide, down to the foot's top; the opening 47 mm wide, round ended,
    // its middle 168 mm under the panel's.
    let foot_top = l.h - 21.0 - 8.0 - 64.0;
    let plate = RRect::new(mid - 644.0, body.y1 - 30.0, mid + 644.0, foot_top + 2.0, 0.0);
    let centre = (body.y0 + body.y1) * 0.5 + 168.0 * 8.585;
    let opening = RRect::new(mid - 202.0, centre - 395.0, mid + 202.0, centre + 395.0, 202.0);
    let sweep = 120.0;
    c.paint(plate.bounds(), |c, x, y| {
        // In the panel's shade at its top; at its bottom the sweep forward turns up to the light.
        let u = (y - body.y1) / (foot_top - body.y1);
        let v = ramp(&[(0.0, 0.8), (0.1, 0.9), (0.5, 0.95), (1.0, 0.93)], u);
        let turn = smoothstep(foot_top - sweep, foot_top, y);
        let v = v * mix(1.0, 0.86, turn * (1.0 - turn) * 4.0) + 0.1 * turn * turn;
        let side = mix(0.94, 1.0, smoothstep(0.0, 14.0, (x - plate.x0).min(plate.x1 - x)));
        // Round the opening, its polished cut: bright below, where it faces up to the light.
        let (od, on) = opening.sd_normal(x, y);
        let cut = 1.0 - smoothstep(0.0, 22.0, od);
        let bevel = mix(0.86, 1.14, (on[1] * 0.5 + 0.5).clamp(0.0, 1.0));
        (metal.at(mix(v * side, bevel, cut), x, y), c.cover(plate.sd(x, y)) * c.cover(-od))
    });
    // The foot's front edge, its corners rounding away at each end, on two dark pads.
    let foot = RRect { x0: plate.x0, y0: foot_top, x1: plate.x1, y1: foot_top + 64.0, r: [0.0, 0.0, 14.0, 14.0] };
    c.paint(foot.bounds(), |c, x, y| {
        let u = (y - foot.y0) / 64.0;
        let v = ramp(&[(0.0, 1.06), (0.1, 1.02), (0.5, 0.97), (0.85, 0.9), (1.0, 0.74)], u);
        let end = mix(0.72, 1.0, smoothstep(0.0, 110.0, (x - foot.x0).min(foot.x1 - x)));
        (metal.at(v * end, x, y), c.cover(foot.sd(x, y)))
    });
    for x0 in [foot.x0 + 60.0, foot.x1 - 200.0] {
        c.fill(RRect::new(x0, foot.y1 - 2.0, x0 + 140.0, foot.y1 + 8.0, 3.0), grey(0.2));
    }

    // The front: black glass to its edge, a hair of the metal round it.
    c.paint(body.bounds(), |c, x, y| {
        let (d, n) = body.sd_normal(x, y);
        let line = (1.0 - smoothstep(0.5, 2.5, -d)) * mix(0.1, 0.24, facing(n) * 0.5 + 0.5);
        (grey(0.05 + line), c.cover(d))
    });
    c.fill(screen.inset(-5.0), grey(0.1));
    c.cut(screen);
    lens(c, mid, hy - 57.0, 6.0);
}

// MARK: Watches

/// A band behind the case, from `y0` down to `y1`: `half` its half width at a height, its ends
/// rounded by `r0` and `r1`, `rgb` its colour at a point.
fn band(c: &mut Canvas, mid: f32, y0: f32, y1: f32, r0: f32, r1: f32, half: impl Fn(f32) -> f32, rgb: impl Fn(f32, f32) -> [f32; 3]) {
    c.paint([mid - 400.0, y0, mid + 400.0, y1], |c, x, y| {
        // Round ends: the corner's centre is its radius in from the end and the side.
        let (r, dy) = if y < (y0 + y1) * 0.5 { (r0, y0 + r0 - y) } else { (r1, y - (y1 - r1)) };
        let dx = (x - mid).abs() - (half(y) - r);
        let d = if dx > 0.0 && dy > 0.0 { (dx * dx + dy * dy).sqrt() - r } else { (dx - r).max(dy - r) };
        (rgb(x, y), c.cover(d))
    });
}

/// A crown: a knurled barrel on the case's right side, its ridges `period` apart, the metal
/// between `low` and `high`.
fn crown(c: &mut Canvas, shape: RRect, metal: Metal, period: f32, low: f32, high: f32) {
    c.paint(shape.bounds(), |c, x, y| {
        let d = shape.sd(x, y);
        let across = ((x - shape.x0) / (shape.x1 - shape.x0)).clamp(0.0, 1.0);
        // Ridges round it, seen from the side: bright bands with a dark groove between, lit
        // from the top, the barrel falling into shade toward its outer edge.
        let ridge = 0.5 + 0.5 * ((y - shape.y0) * std::f32::consts::TAU / period).sin();
        let v = mix(low, high, smoothstep(0.15, 0.75, ridge))
            * ramp(&[(0.0, 0.55), (0.25, 1.0), (0.6, 0.9), (0.9, 0.62), (1.0, 0.45)], across)
            * mix(1.0, 0.72, (y - shape.y0) / (shape.y1 - shape.y0))
            * mix(0.55, 1.0, smoothstep(0.0, 2.5, -d));
        (metal.at(v, x, y), c.cover(d))
    });
}

fn watch(c: &mut Canvas, l: &Layout, color: &str) {
    let jet = color == "Jet Black";
    let (metal, strap): (Metal, [f32; 3]) = match color {
        "Jet Black" => (Metal::new([0.20, 0.20, 0.21], 0.1, 0.0), [0.215, 0.215, 0.22]),
        "Space Gray" => (Metal::new([0.48, 0.49, 0.52], 0.12, 0.04), [0.34, 0.35, 0.38]),
        "Rose Gold" => (Metal::new([0.92, 0.76, 0.70], 0.0, 0.035), [0.76, 0.67, 0.66]),
        _ => (Metal::new([0.90, 0.90, 0.905], 0.0, 0.03), [0.80, 0.83, 0.87]),
    };
    let screen = hole_rect(l);
    let case = screen.inset(-36.0);
    let mid = (case.x0 + case.x1) * 0.5;
    let (top, bottom) = (18.0, l.h - 18.0);
    // How far along the band a height is, from its end (0) to the case (1).
    let along = |y: f32| if y < l.h * 0.5 { (y - top) / (case.y0 - top) } else { (bottom - y) / (bottom - case.y1) }.clamp(0.0, 1.0);

    // The band: straight from its round end, flaring into the case; its end catches the light
    // (the top one more), the rest is in the case's shade.
    band(c, mid, top, bottom, 64.0, 64.0, |y| 119.0 + 20.0 * along(y).powi(3), |x, y| {
        let u = along(y);
        let v = if y < l.h * 0.5 {
            ramp(&[(0.0, 2.5), (0.1, 1.75), (0.28, 1.3), (0.65, 0.95), (1.0, 0.88)], u)
        } else {
            ramp(&[(0.0, 1.75), (0.08, 1.3), (0.3, 0.95), (1.0, 0.88)], u)
        };
        let half = 119.0 + 20.0 * u.powi(3);
        let side = mix(0.78, 1.0, smoothstep(0.0, 22.0, half - (x - mid).abs()));
        let shade = if jet { v } else if color == "Space Gray" { mix(1.0, v, 0.5) } else { mix(1.0, v, 0.25) };
        scaled(strap, shade * side)
    });

    // The crown: high on the right side.
    let barrel = RRect::new(case.x1 - 12.0, 264.0, case.x1 + 22.0, 344.0, 16.0);
    if jet {
        // Polished black: only its outer edge and its ridges catch any light.
        c.paint(barrel.bounds(), |c, x, y| {
            let d = barrel.sd(x, y);
            let across = ((x - case.x1) / 22.0).clamp(0.0, 1.0);
            let ridge = 0.5 + 0.5 * ((y - barrel.y0) * std::f32::consts::TAU / 7.0).sin();
            let v = ramp(&[(0.0, 0.02), (0.45, 0.05), (0.8, 0.36), (1.0, 0.2)], across) * mix(0.75, 1.0, ridge)
                + 0.12 * (1.0 - smoothstep(0.0, 2.0, -d));
            (grey(v), c.cover(d))
        });
    } else {
        crown(c, barrel, metal, 7.0, 0.4, 0.95);
    }

    c.fill(case, BLACK);
    c.paint(case.bounds(), |c, x, y| {
        let (d, n) = case.sd_normal(x, y);
        let depth = -d;
        if depth > 37.0 { return ([0.0; 3], 0.0); }
        let rgb = if jet {
            // Polished black glass over a black case, measured down a real one: along the top a
            // thick highlight and the room's glow fading down to the screen; down the sides a
            // thin highlight and a fainter line inside it; along the bottom a dimmer copy of
            // the top.
            // Reflections: strong along the straight runs, gone round the corners.
            let (up, down, side) = ((-n[1]).max(0.0).powi(8), n[1].max(0.0).powi(8), n[0].powi(8));
            let glow = 1.0 - smoothstep(60.0, 190.0, (x - mid).abs());
            let t = ramp(&[(0.0, 0.08), (1.5, 0.3), (4.0, 0.81), (7.0, 0.6), (9.0, 0.5), (10.5, 0.1), (13.0, 0.1 + 0.3 * glow), (33.0, 0.04 + 0.16 * glow), (35.5, 0.0)], depth);
            let s = ramp(&[(0.0, 0.1), (2.5, 0.04), (4.0, 0.68), (6.0, 0.43), (8.0, 0.3), (10.0, 0.2), (12.0, 0.02), (14.0, 0.15), (16.0, 0.01), (36.0, 0.0)], depth);
            let b = ramp(&[(0.0, 0.02), (1.5, 0.02), (3.0, 0.43), (5.0, 0.32), (7.0, 0.22), (9.0, 0.0), (11.0, 0.06 + 0.2 * glow), (23.0, 0.03 + 0.12 * glow), (29.0, 0.03), (36.0, 0.0)], depth);
            // Round the corners only the thin line at the very edge carries on.
            let corner = ramp(&[(0.0, 0.06), (3.0, 0.02), (4.5, 0.3), (6.5, 0.1), (9.0, 0.0)], depth) * (1.0 - up - down - side).max(0.0);
            grey(t * up + s * side * if n[0] > 0.0 { 0.7 } else { 1.0 } + b * down + corner)
        } else if depth <= 13.0 {
            metal.band(ROUND_RIM, depth / 13.0, n, x, y)
        } else {
            let f = facing(n);
            grey(0.3 * (-(depth - 14.5).max(0.0) / 3.0).exp() * mix(0.6, 1.0, f.max(0.0)))
        };
        (rgb, c.cover(d))
    });
    c.cut(screen);
}

fn watch_ultra(c: &mut Canvas, l: &Layout, color: &str, ultra4: bool, choice: crate::watch::WatchBand) {
    let black = color == "Black Titanium";
    use crate::watch::bands::Family;
    let choice = choice.resolved(black);
    let family = choice.family();
    let (body_color, binding) = choice.palette();
    let woven = ultra4 && family != Family::Ocean;
    // Titanium: warm in its natural finish.
    let metal = if black { Metal::new([0.40, 0.40, 0.41], 0.12, 0.07) } else { Metal::new([0.98, 0.935, 0.885], 0.0, 0.03) };
    // The band's weave, the stripe down each edge and the stitched stripe inside it.
    let (strap, edge, stitch): ([f32; 3], [f32; 3], [f32; 3]) = if black {
        ([0.19, 0.19, 0.195], [0.12, 0.12, 0.125], [0.27, 0.27, 0.28])
    } else {
        ([0.62, 0.52, 0.41], [0.83, 0.46, 0.13], [0.56, 0.55, 0.52])
    };
    let accent = [0.86, 0.42, 0.08];
    let screen = hole_rect(l);
    // The case, its glass (20 round the screen) and the flat face round the glass; between the
    // face and the case's edge its side slopes away, more of it seen at the top and bottom.
    let body = if ultra4 { RRect::new(47.0, 155.5, 573.0, 784.5, 160.0) } else { RRect::new(52.0, 160.0, 568.0, 781.0, 150.0) };
    let glass = screen.inset(-20.0);
    let face = glass.inset(if ultra4 { -18.0 } else { -14.0 });
    let mid = (body.x0 + body.x1) * 0.5;
    let band_half = 161.0;

    // The lugs: the case's ends, standing past it either side of the band.
    for (y0, y1) in [(122.0, 320.0), (621.0, 819.0)] {
        if ultra4 && !woven { continue; }
        let lug = RRect::new(115.0, y0, 505.0, y1, 40.0);
        c.paint(lug.bounds(), |c, x, y| {
            let d = lug.sd(x, y);
            let v = 0.54 * mix(0.8, 1.0, smoothstep(0.0, 3.0, -d)) * mix(1.04, 0.92, ((y - y0) / 60.0).clamp(0.0, 1.0));
            (metal.at(v, x, y), c.cover(d))
        });
    }

    // The band, between the lugs: its end lit, in the case's shade nearer it.
    let (top, bottom) = (9.0, l.h - 9.0);
    // Project the Ocean Band over the wrist. Distance around the loop grows
    // fastest at its silhouette. Let the last rib flatten into the solid lug.
    let ocean = |y: f32| {
        let end = (y - top).min(bottom - y).max(0.0);
        let phase = (end * (end + 210.0)).sqrt() * std::f32::consts::TAU / 65.0;
        let lug = smoothstep(98.0, 176.0, end);
        let relief = smoothstep(0.0, 12.0, end) * (1.0 - lug);
        (phase, relief, lug)
    };
    let width = |y: f32| {
        if woven { return if family == Family::Milanese { 141.0 } else { 152.0 }; }
        if !ultra4 { return band_half; }
        let (phase, relief, lug) = ocean(y);
        152.0 + 39.0 * lug + 1.6 * relief * phase.cos()
    };
    band(c, mid, top, bottom, 8.0, if ultra4 { 8.0 } else { 42.0 }, width, |x, y| {
        let at = width(y) - (x - mid).abs();
        let lit = if y < l.h * 0.5 {
            ramp(&[(0.0, 1.3), (0.08, 1.12), (0.35, 1.0), (0.6, 0.9), (0.85, 0.72), (1.0, 0.46)], (y - top) / (body.y0 - top))
        } else {
            ramp(&[(0.0, 0.5), (0.18, 0.86), (1.0, 0.8)], (y - body.y1) / (bottom - body.y1))
        };
        // A dark line where it passes the lug.
        let gap = if !ultra4 && (y < 162.0 || y > 779.0) && (y > 122.0 && y < 819.0) { mix(0.25, 1.0, smoothstep(0.0, 4.0, at)) } else { 1.0 };
        let rgb = if woven {
            let end = (y - top).min(bottom - y).max(0.0);
            let along = (end * (end + 210.0)).sqrt();
            let roll = mix(0.56, 1.0, smoothstep(0.0, 7.0, at));
            let yarn = 1.0 + 0.19 * (x * 0.94 + 0.75 * (along * 1.25).sin()).sin() * (along * 1.25).cos()
                + 0.08 * grain(x, y);
            match family {
                Family::Alpine => {
                    let t = (along / 82.0).fract();
                    let rib = ramp(&[(0.0, 0.48), (0.09, 0.78), (0.26, 1.17), (0.62, 1.0), (0.94, 0.64), (1.0, 0.48)], t);
                    if at < 11.0 { scaled(binding, yarn * roll) } else { scaled(body_color, yarn * rib) }
                }
                Family::Trail => {
                    let stitch = (at - 17.6).abs().min((at - 25.0).abs()) < 1.7 && (along * 0.52).cos() > -0.38;
                    let thread = if stitch { [0.85, 0.83, 0.77] } else if at < 14.5 { binding } else { body_color };
                    scaled(thread, yarn * roll)
                }
                Family::Milanese => {
                    let q = x * 0.50;
                    let wave = along * 0.66 + 1.65 * q.sin();
                    let glint = (0.5 + 0.5 * (wave + q).sin()).powi(5);
                    scaled(body_color, (0.65 + 0.29 * wave.cos() + 0.54 * glint) * roll)
                }
                Family::Ocean => unreachable!(),
            }
        } else if ultra4 {
            let (phase, relief, _) = ocean(y);
            let (s, crest) = phase.sin_cos();
            let slope = s * (l.h * 0.5 - y).signum();
            let valley = 0.5 - 0.5 * crest;
            let light = 0.90 + relief * (0.13 * slope - 0.21 * valley * valley);
            // The rolled edge picks up a fine highlight before turning away
            // from the light. A diffuse reflection runs across each crest.
            let roll = smoothstep(0.0, 11.0, at);
            let glint = (1.0 - smoothstep(0.0, 5.0, (at - 5.0).abs())) * 0.12;
            let across = (x - mid) / 152.0;
            let sheen = (1.0 - smoothstep(0.0, 1.2, (across + 0.36).abs())) * 0.14;
            let key = (0.5 + 0.5 * (0.8 * crest + 0.6 * slope)).powi(5);
            let highlight = glint + sheen * (0.25 + relief * key);
            let rubber = body_color;
            let body = light * mix(0.63, 1.0, roll) * (1.0 + 0.013 * grain(x, y));
            rubber.map(|v| v * body + highlight * if choice == crate::watch::WatchBand::OceanBlack { 0.52 } else { 0.82 })
        } else if at < 15.0 {
            // The edge: brightest along its outside.
            scaled(edge, mix(1.05, 0.82, at / 15.0))
        } else if at < 38.0 {
            // Stitches: dashes down the stripe, two rows of them out of step.
            let row = if at < 26.5 { 0.0 } else { 4.5 };
            let dash = smoothstep(-0.2, 0.2, ((y + row) * std::f32::consts::TAU / 9.0).sin());
            scaled(stitch, mix(0.84, 1.12, dash * smoothstep(0.5, 2.5, (at - 26.5).abs()) * smoothstep(0.0, 2.0, (at - 15.0).min(38.0 - at))))
        } else {
            // The weave: a fine diagonal grid.
            let w = ((x + y) * 0.62).sin() * ((x - y) * 0.62).sin();
            scaled(strap, 1.0 + 0.11 * w)
        };
        scaled(rgb, lit * gap)
    });

    // What stands out of the case's left side: the speaker's housing over the action button.
    let housing = RRect::new(body.x0 - 7.0, 296.0, body.x0 + 10.0, 600.0, 6.0);
    c.paint(housing.bounds(), |c, x, y| {
        let across = smoothstep(body.x0 - 7.0, body.x0 - 1.0, x);
        let rgb = if y > 456.0 {
            scaled(accent, mix(0.55, 1.0, across) * mix(0.8, 1.0, smoothstep(456.0, 462.0, y)))
        } else {
            // Three slots in it.
            let slot = [336.0f32, 356.0, 376.0].iter().any(|s| (y - s).abs() < 3.0);
            metal.at(if slot { 0.16 } else { mix(0.34, 0.46, across) }, x, y)
        };
        (rgb, c.cover(housing.sd(x, y)))
    });
    // On its right: the guard, the crown set in a hollow of it and the side button below.
    let guard = RRect::new(body.x1 - 14.0, 290.0, body.x1 + 34.0, 645.0, 15.0);
    c.paint(guard.bounds(), |c, x, y| {
        let d = guard.sd(x, y);
        let across = ((x - (body.x1 - 11.0)) / 45.0).clamp(0.0, 1.0);
        let v = ramp(&[(0.0, 0.3), (0.15, 0.5), (0.4, 0.68), (0.85, 0.7), (1.0, 0.45)], across) * mix(0.6, 1.0, smoothstep(0.0, 3.0, -d));
        // The hollow the crown turns in.
        let hollow = RRect::new(body.x1 - 14.0, 322.0, body.x1 + 40.0, 451.0, 10.0).sd(x, y);
        (metal.at(mix(0.2, v, smoothstep(-3.0, 1.0, hollow)), x, y), c.cover(d))
    });
    let wheel = RRect::new(body.x1 + 4.0, 328.0, body.x1 + 37.0, 445.0, 13.0);
    if ultra4 {
        // Project the twenty rounded flutes around the barrel. Their pitch
        // compresses towards the two ends of the visible semicircle.
        c.paint(wheel.bounds(), |c, x, y| {
            let t = ((y - 386.5) / 58.5).clamp(-1.0, 1.0);
            let a = t.asin() * 20.0;
            let u = ((x - wheel.x0) / (wheel.x1 - wheel.x0)).clamp(0.0, 1.0);
            let groove = smoothstep(-0.66, 0.66, a.cos()) * (1.0 - smoothstep(0.60, 0.94, u));
            let glow = (0.72 - 0.17 * t + 0.12 * a.sin() - 0.32 * groove)
                * ramp(&[(0.0, 0.31), (0.27, 1.0), (0.66, 0.84), (0.93, 0.58), (1.0, 0.92)], u);
            (metal.at(glow, x, y), c.cover(wheel.sd(x, y)))
        });
    } else {
        crown(c, wheel, metal, 18.5, 0.36, 0.76);
    }
    let button = RRect::new(body.x1 + 22.0, 500.0, body.x1 + if ultra4 { 38.0 } else { 34.0 }, 626.0, 6.0);
    c.paint(button.bounds(), |c, x, y| {
        let d = button.sd(x, y);
        (metal.at(mix(0.4, 0.74, smoothstep(0.0, 2.5, -d)), x, y), c.cover(d))
    });

    c.paint(body.bounds(), |c, x, y| {
        let (d, n) = body.sd_normal(x, y);
        let inside = face.sd(x, y);
        let up = facing(n) * 0.5 + 0.5;
        let v = if inside > 0.0 {
            // The side: shaded at its edge, dipping again before the face.
            let u = (-d / (inside - d)).clamp(0.0, 1.0);
            ramp(&[(0.0, 0.4), (0.2, 0.58), (0.45, 0.74), (0.7, 0.68), (0.9, 0.6), (1.0, 0.6)], u) * mix(0.78, 1.0, up)
        } else {
            // The face: flat, a bright chamfer round its outside, falling away at the glass.
            let line = 1.0 - smoothstep(1.2, 3.2, -inside);
            mix(mix(0.69, 0.74, up), mix(0.76, 0.98, up), line) * mix(0.4, 1.0, smoothstep(0.0, 2.0, glass.sd(x, y)))
        };
        (metal.at(v, x, y), c.cover(d))
    });
    c.fill(glass, BLACK);
    c.cut(screen);
}

/// A front camera's lens: a dark blue glass with a ring of faint reflections round it.
fn lens(c: &mut Canvas, cx: f32, cy: f32, r: f32) {
    c.paint([cx - r * 2.4, cy - r * 2.4, cx + r * 2.4, cy + r * 2.4], |c, x, y| {
        let (dx, dy) = (x - cx, y - cy);
        let d = (dx * dx + dy * dy).sqrt();
        // A faint halo: the lens's barrel under the glass.
        let halo = 1.0 - smoothstep(r * 1.2, r * 2.6, d);
        let mut rgb = [0.030, 0.036, 0.046];
        let mut a = halo * 0.9;
        if d < r + 1.0 {
            // The glass: deep blue to violet, brighter in a crescent at the top, with a rim.
            let k = d / r;
            let top = (0.5 - dy / r * 0.5).clamp(0.0, 1.0);
            let ring = smoothstep(0.72, 0.9, k) * (1.0 - smoothstep(0.9, 1.0, k));
            // Teal where it faces up, violet below.
            let glass = [mix(0.13, 0.02, top) * (1.0 - k * 0.4), mix(0.02, 0.10, top) * (1.0 - k * 0.4), mix(0.26, 0.20, top) * (1.0 - k * 0.3)];
            let glint = (-(dx * dx + (dy + r * 0.5).powi(2)) / (r * r * 0.06)).exp() * 0.22;
            let inner = [glass[0] + ring * 0.03 + glint * 0.2, glass[1] + ring * 0.10 + glint * 0.8, glass[2] + ring * 0.12 + glint];
            let m = c.cover(d - r);
            rgb = [mix(rgb[0], inner[0], m), mix(rgb[1], inner[1], m), mix(rgb[2], inner[2], m)];
            a = mix(a, 1.0, m);
        }
        (rgb, a)
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    fn alpha(f: &Frame, x: f32, y: f32) -> u8 {
        f.rgba[((y as u32 * f.width + x as u32) * 4 + 3) as usize]
    }

    /// Every frame is clear where its screen is and solid just outside it, fits the size it's
    /// drawn at, and `layout` says the same as `draw` without drawing.
    #[test]
    fn frames_have_a_clear_screen_in_a_solid_border() {
        for kind in FrameKind::ALL {
            for landscape in [false, true] {
                if landscape && !kind.turns() { continue; }
                let f = draw(kind, kind.colors()[0], landscape);
                assert_eq!(f.rgba.len(), (f.width * f.height * 4) as usize);
                assert!(f.width.max(f.height) as f32 <= MAX_SIDE, "{kind:?}");
                let (w, h, hole, corner) = layout(kind, landscape);
                assert_eq!((w, h), (f.width, f.height), "{kind:?}");
                assert_eq!(hole, f.hole, "{kind:?}");
                assert_eq!(corner, f.corner);
                let [hx, hy, hw, hh] = f.hole;
                assert_eq!(alpha(&f, hx + hw * 0.5, hy + hh * 0.75), 0, "{kind:?} screen middle");
                assert_eq!(alpha(&f, hx + 3.0, hy + hh * 0.6), 0, "{kind:?} screen's left edge");
                assert_eq!(alpha(&f, hx + hw * 0.4, hy + hh - 3.0), 0, "{kind:?} screen's bottom edge");
                assert_eq!(alpha(&f, hx - 6.0, hy + hh * 0.6), 255, "{kind:?} left border");
                assert_eq!(alpha(&f, hx + hw + 6.0, hy + hh * 0.6), 255, "{kind:?} right border");
                assert_eq!(alpha(&f, hx + hw * 0.4, hy + hh + 6.0), 255, "{kind:?} bottom border");
                assert_eq!(alpha(&f, hx + hw * 0.4, hy - 6.0), 255, "{kind:?} top border");
                assert_eq!(alpha(&f, 0.0, 0.0), 0, "{kind:?} outside its corner");
            }
        }
    }

    /// A device's colours are different pictures.
    #[test]
    fn colours_differ() {
        for kind in [FrameKind::Phone, FrameKind::Iphone17, FrameKind::Air, FrameKind::DuoInner, FrameKind::Galaxy, FrameKind::Desktop, FrameKind::Watch, FrameKind::WatchUltra, FrameKind::WatchUltra4] {
            let colors = kind.colors();
            assert!(draw(kind, colors[0], false).rgba != draw(kind, colors[1], false).rgba, "{kind:?}");
            // A name that isn't one of its colours is its first.
            assert!(draw(kind, "Mauve", false).rgba == draw(kind, colors[0], false).rgba, "{kind:?}");
        }
    }

    #[test]
    fn model_ids_name_every_frame_and_nothing_else() {
        for kind in FrameKind::ALL {
            for &color in kind.colors() {
                for landscape in [false, true] {
                    if landscape && !kind.turns() { continue; }
                    assert_eq!(parse_model_id(&model_id(kind, color, landscape)), Some((kind, color, landscape)));
                }
            }
        }
        assert_eq!(model_id(FrameKind::Phone, "Silver", true), "frame:iphone-18-pro/silver/landscape");
        assert_eq!(model_id(FrameKind::Laptop, "Space Black", true), "frame:macbook-pro-14/space-black");
        // The plain Android phone of older projects is a Pixel 10 Pro in the nearest finish.
        assert_eq!(parse_model_id("frame:android-phone/black"), Some((FrameKind::Android, "Obsidian", false)));
        assert_eq!(parse_model_id("frame:android-phone/silver/landscape"), Some((FrameKind::Android, "Porcelain", true)));
        // Legacy flat bezel IDs from older projects still map cleanly.
        assert_eq!(parse_model_id("frame:studio-display-xdr/black"), Some((FrameKind::MonitorXdr, "Silver", false)));
        assert_eq!(parse_model_id("frame:apple-watch-ultra/natural"), Some((FrameKind::WatchUltra, "Natural Titanium", false)));
        assert_eq!(parse_model_id("frame:apple-watch-ultra/black"), Some((FrameKind::WatchUltra, "Black Titanium", false)));
        assert_eq!(model_id(FrameKind::Galaxy, "Cobalt Violet", false), "frame:galaxy-s26-ultra/cobalt-violet");
        assert_eq!(model_id(FrameKind::Galaxy, "Pink Gold", false), "frame:galaxy-s26-ultra/pink-gold");
        for bad in ["", "frame:", "frame:iphone-18-pro", "frame:iphone-18-pro/mauve", "frame:nokia/silver",
                    "frame:iphone-18-pro/silver/sideways", "frame:iphone-18-pro/silver/landscape/x",
                    "frame:imac-24/silver/landscape", "bezel:iphone-18-pro/silver"] {
            assert_eq!(parse_model_id(bad), None, "{bad}");
        }
    }

    #[test]
    fn ultra4_render_texture_preserves_the_native_aperture() {
        let kind = FrameKind::WatchUltra4;
        let f = draw_for_render(kind, "Natural Titanium", false);
        let (w, h, hole, corner) = layout(kind, false);
        assert_eq!((f.width, f.height), (3 * w, 3 * h));
        assert_eq!(f.hole, hole.map(|v| v * 3.0));
        assert_eq!(f.corner, 3.0 * corner);
        assert_eq!(alpha(&f, f.hole[0] + 2.0, f.height as f32 * 0.5), 0);
        assert_eq!(alpha(&f, f.hole[0] - 2.0, f.height as f32 * 0.5), 255);
    }

    #[test]
    fn a_phone_turned_has_its_screen_turned() {
        let (w, h, hole, _) = layout(FrameKind::Phone, false);
        let (lw, lh, lhole, _) = layout(FrameKind::Phone, true);
        assert_eq!((lw, lh), (h, w));
        assert_eq!((lhole[2], lhole[3]), (hole[3], hole[2]));
    }
}
