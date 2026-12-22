//! A small stroke font for a laptop's key legends: capitals, lowercase, digits and the symbols a
//! keyboard prints, each as polylines on a grid where capitals stand 6 high (lowercase 4, with
//! descenders to -2), drawn as thin strokes on the key tops (see `laptop.rs`).

use lyon_tessellation::geom::point;
use lyon_tessellation::path::Path;
use lyon_tessellation::{BuffersBuilder, FillOptions, FillRule, FillTessellator, FillVertex, VertexBuffers};
use std::sync::OnceLock;

pub type Stroke = &'static [(f32, f32)];

/// A font file's bytes, which face of it to use, and the weight to set (a variable font).
struct Font {
    data: Vec<u8>,
    index: u32,
    weight: Option<f32>,
}

impl Font {
    fn face(&self) -> Option<ttf_parser::Face<'_>> {
        let mut face = ttf_parser::Face::parse(&self.data, self.index).ok()?;
        if let Some(w) = self.weight {
            face.set_variation(ttf_parser::Tag::from_bytes(b"wght"), w);
        }
        Some(face)
    }

    /// Whether its outlines can be read here (macOS 26's own SF Pro keeps them in a table this
    /// reader doesn't know, leaving its glyf table empty).
    fn draws(&self) -> bool {
        struct Count(usize);
        impl ttf_parser::OutlineBuilder for Count {
            fn move_to(&mut self, _: f32, _: f32) { self.0 += 1 }
            fn line_to(&mut self, _: f32, _: f32) { self.0 += 1 }
            fn quad_to(&mut self, _: f32, _: f32, _: f32, _: f32) { self.0 += 1 }
            fn curve_to(&mut self, _: f32, _: f32, _: f32, _: f32, _: f32, _: f32) { self.0 += 1 }
            fn close(&mut self) {}
        }
        let Some(face) = self.face() else { return false };
        let mut n = Count(0);
        face.glyph_index('A').and_then(|id| face.outline_glyph(id, &mut n)).is_some() && n.0 > 0
    }
}

/// Where Core Text can't give SF (see `system`): the face the keys are set in, then the one for
/// what it lacks (⌘ ⌥ ⌃), read once from font files: SF Pro where its outlines can be read, else
/// Helvetica Neue Medium; Apple Symbols after. Empty on a system with none, where the stroke font
/// stands in.
fn fonts() -> &'static [Font] {
    static FONTS: OnceLock<Vec<Font>> = OnceLock::new();
    FONTS.get_or_init(|| {
        let read = |p: &str| std::fs::read(p).ok();
        let home = std::env::var("HOME").unwrap_or_default();
        let mut text = [
            "/Library/Fonts/SF-Pro-Text-Medium.otf".to_string(),
            format!("{home}/Library/Fonts/SF-Pro-Text-Medium.otf"),
        ]
        .iter()
        .filter_map(|p| read(p).map(|data| Font { data, index: 0, weight: None }))
        .chain(read("/System/Library/Fonts/SFNS.ttf").map(|data| Font { data, index: 0, weight: Some(440.0) }))
        .find(Font::draws);
        if text.is_none() {
            if let Some(data) = read("/System/Library/Fonts/HelveticaNeue.ttc") {
                let n = ttf_parser::fonts_in_collection(&data).unwrap_or(1);
                let index = (0..n).find(|&i| {
                    ttf_parser::Face::parse(&data, i).ok().is_some_and(|f| {
                        f.names().into_iter().any(|nm| {
                            nm.name_id == ttf_parser::name_id::POST_SCRIPT_NAME
                                && String::from_utf8_lossy(nm.name).replace('\0', "") == "HelveticaNeue-Medium"
                        })
                    })
                });
                text = index.map(|index| Font { data, index, weight: None }).filter(Font::draws);
            }
        }
        text.into_iter()
            .chain(read("/System/Library/Fonts/Apple Symbols.ttf").map(|data| Font { data, index: 0, weight: None }))
            .collect()
    })
}

/// Collects a glyph's outline as a path, scaled and moved along the line.
struct Outline {
    b: lyon_tessellation::path::path::Builder,
    open: bool,
    scale: f32,
    x: f32,
}

impl Outline {
    fn at(&self, x: f32, y: f32) -> lyon_tessellation::math::Point {
        point(self.x + x * self.scale, y * self.scale)
    }
}

impl ttf_parser::OutlineBuilder for Outline {
    fn move_to(&mut self, x: f32, y: f32) {
        if self.open {
            self.b.end(true);
        }
        let p = self.at(x, y);
        self.b.begin(p);
        self.open = true;
    }
    fn line_to(&mut self, x: f32, y: f32) {
        let p = self.at(x, y);
        self.b.line_to(p);
    }
    fn quad_to(&mut self, x1: f32, y1: f32, x: f32, y: f32) {
        let (c, p) = (self.at(x1, y1), self.at(x, y));
        self.b.quadratic_bezier_to(c, p);
    }
    fn curve_to(&mut self, x1: f32, y1: f32, x2: f32, y2: f32, x: f32, y: f32) {
        let (c1, c2, p) = (self.at(x1, y1), self.at(x2, y2), self.at(x, y));
        self.b.cubic_bezier_to(c1, c2, p);
    }
    fn close(&mut self) {
        if self.open {
            self.b.end(true);
            self.open = false;
        }
    }
}

/// A line of text set in SF Pro, filled: its triangles' corners (capitals 1 tall, from x = 0 on
/// the baseline), their indices, and its width. None without the fonts, or for a character
/// neither has (the stroke font sets it then).
pub fn filled(text: &str) -> Option<(Vec<[f32; 2]>, Vec<u32>, f32)> {
    // On a Mac, SF itself, as the system draws it: every Mac has it, whatever form its outlines
    // are kept in, so the keys look the same on every Mac.
    #[cfg(target_os = "macos")]
    if let Some(sf) = system::font() {
        if let Some(outline) = sf.set(text) {
            return tessellate(outline);
        }
    }
    let faces: Vec<ttf_parser::Face> = fonts().iter().filter_map(Font::face).collect();
    let main = faces.first()?;
    let main_em = main.units_per_em() as f32;
    let cap = main.capital_height().map(|c| c as f32).filter(|c| *c > 0.0).unwrap_or(main_em * 0.7);
    let mut outline = Outline { b: Path::builder(), open: false, scale: 1.0, x: 0.0 };
    for c in text.chars() {
        let (face, id) = faces.iter().find_map(|f| f.glyph_index(c).map(|id| (f, id)))?;
        // Every face at the same em size, capitals 1 tall.
        outline.scale = main_em / face.units_per_em() as f32 / cap;
        face.outline_glyph(id, &mut outline);
        if outline.open {
            outline.b.end(true);
            outline.open = false;
        }
        outline.x += face.glyph_hor_advance(id).unwrap_or(0) as f32 * outline.scale;
    }
    tessellate(outline)
}

/// Fine lettering on the black desktop keyboard. Keep the regular fallback
/// for symbols outside SF and systems without Core Text.
pub fn filled_light(text: &str) -> Option<(Vec<[f32; 2]>, Vec<u32>, f32)> {
    #[cfg(target_os = "macos")]
    if let Some(outline) = system::light().and_then(|sf| sf.set(text)) {
        return tessellate(outline);
    }
    filled(text)
}

/// `text` set bold (a maker's wordmark), as `filled`; at the keys' weight where bold can't be had.
pub fn filled_bold(text: &str) -> Option<(Vec<[f32; 2]>, Vec<u32>, f32)> {
    #[cfg(target_os = "macos")]
    if let Some(sf) = system::bold() {
        if let Some(outline) = sf.set(text) {
            return tessellate(outline);
        }
    }
    filled(text)
}

/// The filled triangles of a line's outline, and its width.
fn tessellate(outline: Outline) -> Option<(Vec<[f32; 2]>, Vec<u32>, f32)> {
    let width = outline.x;
    let path = outline.b.build();
    let mut geom: VertexBuffers<[f32; 2], u32> = VertexBuffers::new();
    FillTessellator::new()
        .tessellate_path(&path, &FillOptions::tolerance(0.01).with_fill_rule(FillRule::NonZero),
                         &mut BuffersBuilder::new(&mut geom, |v: FillVertex| v.position().to_array()))
        .ok()?;
    Some((geom.vertices, geom.indices, width))
}

/// SF as the system has it, through Core Text: its Medium weight at a small size (where it takes
/// SF Pro Text's shapes, as printed keys do).
#[cfg(target_os = "macos")]
mod system {
    use super::Outline;
    use std::ffi::c_void;
    use std::sync::OnceLock;
    use ttf_parser::OutlineBuilder;

    type Ref = *const c_void;

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct CGPoint {
        x: f64,
        y: f64,
    }

    #[repr(C)]
    struct CGPathElement {
        kind: i32,
        points: *const CGPoint,
    }

    #[link(name = "CoreFoundation", kind = "framework")]
    unsafe extern "C" {
        static kCFTypeDictionaryKeyCallBacks: c_void;
        static kCFTypeDictionaryValueCallBacks: c_void;
        fn CFDictionaryCreate(alloc: Ref, keys: *const Ref, values: *const Ref, n: isize, kc: *const c_void, vc: *const c_void) -> Ref;
        fn CFNumberCreate(alloc: Ref, kind: isize, value: *const c_void) -> Ref;
        fn CFRelease(r: Ref);
    }

    #[link(name = "CoreGraphics", kind = "framework")]
    unsafe extern "C" {
        fn CGPathApply(path: Ref, info: *mut c_void, f: extern "C" fn(*mut c_void, *const CGPathElement));
    }

    #[link(name = "CoreText", kind = "framework")]
    unsafe extern "C" {
        static kCTFontVariationAttribute: Ref;
        fn CTFontCreateUIFontForLanguage(kind: u32, size: f64, language: Ref) -> Ref;
        fn CTFontDescriptorCreateWithAttributes(attributes: Ref) -> Ref;
        fn CTFontCreateCopyWithAttributes(font: Ref, size: f64, matrix: *const c_void, descriptor: Ref) -> Ref;
        fn CTFontGetGlyphsForCharacters(font: Ref, chars: *const u16, glyphs: *mut u16, n: isize) -> bool;
        fn CTFontCreatePathForGlyph(font: Ref, glyph: u16, matrix: *const c_void) -> Ref;
        fn CTFontGetAdvancesForGlyphs(font: Ref, orientation: u32, glyphs: *const u16, advances: *mut CGPoint, n: isize) -> f64;
        fn CTFontGetCapHeight(font: Ref) -> f64;
    }

    /// The system font at its Medium weight (a Core Text font, immutable and safe to share).
    pub struct SystemFont(Ref);
    unsafe impl Send for SystemFont {}
    unsafe impl Sync for SystemFont {}

    /// Made once; None where Core Text has no system font.
    pub fn font() -> Option<&'static SystemFont> {
        static FONT: OnceLock<Option<SystemFont>> = OnceLock::new();
        // Its weight axis at 440, between Regular and Medium, as keys are printed.
        FONT.get_or_init(|| make(440)).as_ref()
    }

    pub fn light() -> Option<&'static SystemFont> {
        static FONT: OnceLock<Option<SystemFont>> = OnceLock::new();
        FONT.get_or_init(|| make(320)).as_ref()
    }

    /// The same, bold (a maker's wordmark).
    pub fn bold() -> Option<&'static SystemFont> {
        static FONT: OnceLock<Option<SystemFont>> = OnceLock::new();
        FONT.get_or_init(|| make(720)).as_ref()
    }

    /// The system font at `weight` on its weight axis.
    fn make(weight: i32) -> Option<SystemFont> {
        unsafe {
            const SYSTEM: u32 = 2; // kCTFontUIFontSystem
            const SINT32: isize = 3; // kCFNumberSInt32Type
            let base = CTFontCreateUIFontForLanguage(SYSTEM, 12.0, std::ptr::null());
            if base.is_null() {
                return None;
            }
            let tag = i32::from_be_bytes(*b"wght");
            let key = CFNumberCreate(std::ptr::null(), SINT32, &tag as *const i32 as *const c_void);
            let value = CFNumberCreate(std::ptr::null(), SINT32, &weight as *const i32 as *const c_void);
            let axes = CFDictionaryCreate(std::ptr::null(), &key, &value, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            let attribute = kCTFontVariationAttribute;
            let attributes = CFDictionaryCreate(std::ptr::null(), &attribute, &axes, 1, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            let descriptor = CTFontDescriptorCreateWithAttributes(attributes);
            let font = CTFontCreateCopyWithAttributes(base, 12.0, std::ptr::null(), descriptor);
            for r in [key, value, axes, attributes, descriptor, base] {
                if !r.is_null() {
                    CFRelease(r);
                }
            }
            (!font.is_null() && CTFontGetCapHeight(font) > 0.0).then_some(SystemFont(font))
        }
    }

    extern "C" fn element(info: *mut c_void, e: *const CGPathElement) {
        let (o, e) = unsafe { (&mut *(info as *mut Outline), &*e) };
        let p = |i: usize| unsafe { *e.points.add(i) };
        match e.kind {
            0 => { let a = p(0); o.move_to(a.x as f32, a.y as f32) }
            1 => { let a = p(0); o.line_to(a.x as f32, a.y as f32) }
            2 => { let (c, a) = (p(0), p(1)); o.quad_to(c.x as f32, c.y as f32, a.x as f32, a.y as f32) }
            3 => {
                let (c1, c2, a) = (p(0), p(1), p(2));
                o.curve_to(c1.x as f32, c1.y as f32, c2.x as f32, c2.y as f32, a.x as f32, a.y as f32)
            }
            _ => o.close(),
        }
    }

    impl SystemFont {
        /// `text`'s outline, capitals 1 tall, from x = 0 on the baseline; None if a character
        /// isn't in it.
        pub fn set(&self, text: &str) -> Option<Outline> {
            let scale = unsafe { 1.0 / CTFontGetCapHeight(self.0) } as f32;
            let mut outline = Outline { b: lyon_tessellation::path::Path::builder(), open: false, scale, x: 0.0 };
            for c in text.chars() {
                let mut units = [0u16; 2];
                let units = c.encode_utf16(&mut units);
                let mut glyphs = [0u16; 2];
                let glyph = unsafe {
                    CTFontGetGlyphsForCharacters(self.0, units.as_ptr(), glyphs.as_mut_ptr(), units.len() as isize).then_some(glyphs[0])
                }?;
                let mut advance = CGPoint::default();
                unsafe {
                    CTFontGetAdvancesForGlyphs(self.0, 1, &glyph, &mut advance, 1);
                    // A space has no outline.
                    let path = CTFontCreatePathForGlyph(self.0, glyph, std::ptr::null());
                    if !path.is_null() {
                        CGPathApply(path, &mut outline as *mut Outline as *mut c_void, element);
                        CFRelease(path);
                    }
                }
                outline.close();
                outline.x += advance.x as f32 * scale;
            }
            Some(outline)
        }
    }
}

/// The strokes of `c` and its width on the grid (0 for one this font doesn't have).
pub fn glyph(c: char) -> (&'static [Stroke], f32) {
    const O: Stroke = &[(1., 0.), (0., 1.), (0., 5.), (1., 6.), (3., 6.), (4., 5.), (4., 1.), (3., 0.), (1., 0.)];
    const P: Stroke = &[(0., 0.), (0., 6.), (3., 6.), (4., 5.), (4., 4.), (3., 3.), (0., 3.)];
    const BOWL: Stroke = &[(3., 3.), (2., 4.), (1., 4.), (0., 3.), (0., 1.), (1., 0.), (2., 0.), (3., 1.)];
    const LO: Stroke = &[(1., 0.), (0., 1.), (0., 3.), (1., 4.), (2., 4.), (3., 3.), (3., 1.), (2., 0.), (1., 0.)];
    const S: Stroke = &[(4., 5.), (3., 6.), (1., 6.), (0., 5.), (0., 4.), (1., 3.), (3., 3.), (4., 2.), (4., 1.), (3., 0.), (1., 0.), (0., 1.)];
    match c {
        'A' => (&[&[(0., 0.), (2., 6.), (4., 0.)], &[(1., 3.), (3., 3.)]], 4.),
        'B' => (&[&[(0., 0.), (0., 6.), (3., 6.), (4., 5.), (4., 4.), (3., 3.), (0., 3.)], &[(3., 3.), (4., 2.), (4., 1.), (3., 0.), (0., 0.)]], 4.),
        'C' => (&[&[(4., 5.), (3., 6.), (1., 6.), (0., 5.), (0., 1.), (1., 0.), (3., 0.), (4., 1.)]], 4.),
        'D' => (&[&[(0., 0.), (0., 6.), (2., 6.), (4., 4.), (4., 2.), (2., 0.), (0., 0.)]], 4.),
        'E' => (&[&[(4., 6.), (0., 6.), (0., 0.), (4., 0.)], &[(0., 3.), (3., 3.)]], 4.),
        'F' => (&[&[(4., 6.), (0., 6.), (0., 0.)], &[(0., 3.), (3., 3.)]], 4.),
        'G' => (&[&[(4., 5.), (3., 6.), (1., 6.), (0., 5.), (0., 1.), (1., 0.), (3., 0.), (4., 1.), (4., 3.), (2., 3.)]], 4.),
        'H' => (&[&[(0., 0.), (0., 6.)], &[(4., 0.), (4., 6.)], &[(0., 3.), (4., 3.)]], 4.),
        'I' => (&[&[(1., 6.), (3., 6.)], &[(2., 6.), (2., 0.)], &[(1., 0.), (3., 0.)]], 4.),
        'J' => (&[&[(4., 6.), (4., 1.), (3., 0.), (1., 0.), (0., 1.)]], 4.),
        'K' => (&[&[(0., 0.), (0., 6.)], &[(4., 6.), (0., 2.)], &[(1., 3.), (4., 0.)]], 4.),
        'L' => (&[&[(0., 6.), (0., 0.), (4., 0.)]], 4.),
        'M' => (&[&[(0., 0.), (0., 6.), (2., 3.), (4., 6.), (4., 0.)]], 4.),
        'N' => (&[&[(0., 0.), (0., 6.), (4., 0.), (4., 6.)]], 4.),
        'O' | '0' => (&[O], 4.),
        'P' => (&[P], 4.),
        'Q' => (&[O, &[(2., 2.), (4., 0.)]], 4.),
        'R' => (&[P, &[(2., 3.), (4., 0.)]], 4.),
        'S' => (&[S], 4.),
        'T' => (&[&[(0., 6.), (4., 6.)], &[(2., 6.), (2., 0.)]], 4.),
        'U' => (&[&[(0., 6.), (0., 1.), (1., 0.), (3., 0.), (4., 1.), (4., 6.)]], 4.),
        'V' => (&[&[(0., 6.), (2., 0.), (4., 6.)]], 4.),
        'W' => (&[&[(0., 6.), (1., 0.), (2., 3.), (3., 0.), (4., 6.)]], 4.),
        'X' => (&[&[(0., 0.), (4., 6.)], &[(0., 6.), (4., 0.)]], 4.),
        'Y' => (&[&[(0., 6.), (2., 3.), (4., 6.)], &[(2., 3.), (2., 0.)]], 4.),
        'Z' => (&[&[(0., 6.), (4., 6.), (0., 0.), (4., 0.)]], 4.),
        '1' => (&[&[(1., 5.), (2., 6.), (2., 0.)], &[(1., 0.), (3., 0.)]], 4.),
        '2' => (&[&[(0., 5.), (1., 6.), (3., 6.), (4., 5.), (4., 4.), (0., 0.), (4., 0.)]], 4.),
        '3' => (&[&[(0., 5.), (1., 6.), (3., 6.), (4., 5.), (4., 4.), (3., 3.), (2., 3.)], &[(3., 3.), (4., 2.), (4., 1.), (3., 0.), (1., 0.), (0., 1.)]], 4.),
        '4' => (&[&[(3., 0.), (3., 6.), (0., 2.), (4., 2.)]], 4.),
        '5' => (&[&[(4., 6.), (0., 6.), (0., 3.), (3., 3.), (4., 2.), (4., 1.), (3., 0.), (1., 0.), (0., 1.)]], 4.),
        '6' => (&[&[(3., 6.), (1., 6.), (0., 5.), (0., 1.), (1., 0.), (3., 0.), (4., 1.), (4., 2.), (3., 3.), (0., 3.)]], 4.),
        '7' => (&[&[(0., 6.), (4., 6.), (1., 0.)]], 4.),
        '8' => (&[&[(1., 3.), (0., 4.), (0., 5.), (1., 6.), (3., 6.), (4., 5.), (4., 4.), (3., 3.), (1., 3.), (0., 2.), (0., 1.), (1., 0.), (3., 0.), (4., 1.), (4., 2.), (3., 3.)]], 4.),
        '9' => (&[&[(4., 3.), (1., 3.), (0., 4.), (0., 5.), (1., 6.), (3., 6.), (4., 5.), (4., 1.), (3., 0.), (1., 0.)]], 4.),
        // Lowercase: 4 high, 3 wide.
        'a' => (&[&[(3., 4.), (3., 0.)], BOWL], 3.),
        'b' => (&[&[(0., 6.), (0., 0.)], &[(0., 3.), (1., 4.), (2., 4.), (3., 3.), (3., 1.), (2., 0.), (1., 0.), (0., 1.)]], 3.),
        'c' => (&[BOWL], 3.),
        'd' => (&[&[(3., 6.), (3., 0.)], BOWL], 3.),
        'e' => (&[&[(0., 2.), (3., 2.), (3., 3.), (2., 4.), (1., 4.), (0., 3.), (0., 1.), (1., 0.), (2., 0.), (3., 0.6)]], 3.),
        'f' => (&[&[(2.5, 6.), (1.6, 6.), (1., 5.3), (1., 0.)], &[(0., 4.), (2.2, 4.)]], 2.5),
        'g' => (&[&[(3., 4.), (3., -1.), (2., -2.), (1., -2.), (0., -1.2)], BOWL], 3.),
        'h' => (&[&[(0., 6.), (0., 0.)], &[(0., 3.), (1., 4.), (2., 4.), (3., 3.), (3., 0.)]], 3.),
        'i' => (&[&[(0.5, 4.), (0.5, 0.)], &[(0.5, 5.5), (0.5, 5.8)]], 1.),
        'j' => (&[&[(1., 4.), (1., -1.), (0., -2.)], &[(1., 5.5), (1., 5.8)]], 1.5),
        'k' => (&[&[(0., 6.), (0., 0.)], &[(3., 4.), (0., 1.4)], &[(1., 2.2), (3., 0.)]], 3.),
        'l' => (&[&[(0.5, 6.), (0.5, 0.)]], 1.),
        'm' => (&[&[(0., 4.), (0., 0.)], &[(0., 3.), (0.8, 4.), (1.5, 3.2), (1.5, 0.)], &[(1.5, 3.2), (2.2, 4.), (3., 3.), (3., 0.)]], 3.),
        'n' => (&[&[(0., 4.), (0., 0.)], &[(0., 3.), (1., 4.), (2., 4.), (3., 3.), (3., 0.)]], 3.),
        'o' => (&[LO], 3.),
        'p' => (&[&[(0., 4.), (0., -2.)], &[(0., 3.), (1., 4.), (2., 4.), (3., 3.), (3., 1.), (2., 0.), (1., 0.), (0., 1.)]], 3.),
        'q' => (&[&[(3., 4.), (3., -2.)], BOWL], 3.),
        'r' => (&[&[(0., 4.), (0., 0.)], &[(0., 2.6), (1.2, 4.), (2.4, 4.)]], 2.4),
        's' => (&[&[(3., 3.4), (2., 4.), (1., 4.), (0., 3.2), (1., 2.1), (2., 1.9), (3., 0.8), (2., 0.), (1., 0.), (0., 0.6)]], 3.),
        't' => (&[&[(1., 5.5), (1., 1.), (1.8, 0.), (2.5, 0.3)], &[(0., 4.), (2.3, 4.)]], 2.5),
        'u' => (&[&[(0., 4.), (0., 1.), (1., 0.), (2., 0.), (3., 1.)], &[(3., 4.), (3., 0.)]], 3.),
        'v' => (&[&[(0., 4.), (1.5, 0.), (3., 4.)]], 3.),
        'w' => (&[&[(0., 4.), (0.8, 0.), (1.5, 3.), (2.2, 0.), (3., 4.)]], 3.),
        'x' => (&[&[(0., 4.), (3., 0.)], &[(0., 0.), (3., 4.)]], 3.),
        'y' => (&[&[(0., 4.), (1.5, 0.)], &[(3., 4.), (1., -2.)]], 3.),
        'z' => (&[&[(0., 4.), (3., 4.), (0., 0.), (3., 0.)]], 3.),
        // Symbols.
        '`' => (&[&[(0., 6.), (1., 5.)]], 1.),
        '~' => (&[&[(0., 4.6), (0.8, 5.2), (1.7, 4.6), (2.5, 5.2)]], 2.5),
        '!' => (&[&[(0.5, 6.), (0.5, 2.)], &[(0.5, 0.3), (0.5, 0.)]], 1.),
        '@' => (&[&[(3., 1.6), (2.4, 2.2), (2.4, 3.8), (1.4, 3.8), (1., 3.), (1.4, 2.2), (2.4, 2.2)], &[(3., 1.6), (4., 2.2), (4., 5.), (3., 6.), (1., 6.), (0., 5.), (0., 1.), (1., 0.), (3.4, 0.)]], 4.),
        '#' => (&[&[(1., 0.), (1.6, 6.)], &[(2.4, 0.), (3., 6.)], &[(0., 2.), (4., 2.)], &[(0., 4.), (4., 4.)]], 4.),
        '$' => (&[S, &[(2., 6.8), (2., -0.8)]], 4.),
        '%' => (&[&[(0., 0.), (4., 6.)], &[(0.4, 5.), (1., 5.6), (1.6, 5.), (1., 4.4), (0.4, 5.)], &[(2.4, 1.), (3., 1.6), (3.6, 1.), (3., 0.4), (2.4, 1.)]], 4.),
        '^' => (&[&[(0., 4.), (1.2, 6.), (2.4, 4.)]], 2.4),
        '&' => (&[&[(4., 0.), (1., 4.), (1., 5.), (2., 6.), (3., 5.), (3., 4.), (0., 2.), (0., 1.), (1., 0.), (2., 0.), (4., 2.)]], 4.),
        '*' => (&[&[(1.5, 5.6), (1.5, 2.6)], &[(0., 4.9), (3., 3.3)], &[(0., 3.3), (3., 4.9)]], 3.),
        '(' => (&[&[(1.2, 6.6), (0., 4.8), (0., 1.2), (1.2, -0.6)]], 1.2),
        ')' => (&[&[(0., 6.6), (1.2, 4.8), (1.2, 1.2), (0., -0.6)]], 1.2),
        '_' => (&[&[(0., -0.6), (3.5, -0.6)]], 3.5),
        '-' => (&[&[(0., 3.), (2.5, 3.)]], 2.5),
        '+' => (&[&[(0., 3.), (3., 3.)], &[(1.5, 1.5), (1.5, 4.5)]], 3.),
        '=' => (&[&[(0., 2.2), (3., 2.2)], &[(0., 3.8), (3., 3.8)]], 3.),
        '{' => (&[&[(2., 6.6), (1., 6.), (1., 3.6), (0., 3.), (1., 2.4), (1., 0.), (2., -0.6)]], 2.),
        '}' => (&[&[(0., 6.6), (1., 6.), (1., 3.6), (2., 3.), (1., 2.4), (1., 0.), (0., -0.6)]], 2.),
        '[' => (&[&[(1.6, 6.6), (0., 6.6), (0., -0.6), (1.6, -0.6)]], 1.6),
        ']' => (&[&[(0., 6.6), (1.6, 6.6), (1.6, -0.6), (0., -0.6)]], 1.6),
        '|' => (&[&[(0.5, 6.6), (0.5, -0.6)]], 1.),
        '\\' => (&[&[(0., 6.), (3., 0.)]], 3.),
        ':' => (&[&[(0.5, 4.), (0.5, 3.7)], &[(0.5, 0.3), (0.5, 0.)]], 1.),
        ';' => (&[&[(0.8, 4.), (0.8, 3.7)], &[(0.8, 0.3), (0., -1.2)]], 1.),
        '"' => (&[&[(0., 6.), (0., 4.6)], &[(1.2, 6.), (1.2, 4.6)]], 1.2),
        '\'' => (&[&[(0.5, 6.), (0.5, 4.6)]], 1.),
        '<' => (&[&[(3., 5.), (0., 3.), (3., 1.)]], 3.),
        '>' => (&[&[(0., 5.), (3., 3.), (0., 1.)]], 3.),
        ',' => (&[&[(0.8, 0.3), (0., -1.2)]], 1.),
        '.' => (&[&[(0.5, 0.3), (0.5, 0.)]], 1.),
        '?' => (&[&[(0., 5.), (1., 6.), (2.4, 6.), (3.4, 5.), (3.4, 4.), (1.8, 2.8), (1.8, 1.8)], &[(1.8, 0.3), (1.8, 0.)]], 3.4),
        '/' => (&[&[(3., 6.), (0., 0.)]], 3.),
        ' ' => (&[], 2.2),
        // Arrows (outlined triangles) and the Touch ID key's ring.
        '▲' => (&[&[(1.5, 4.), (0., 1.5), (3., 1.5), (1.5, 4.)]], 3.),
        '▼' => (&[&[(1.5, 1.5), (0., 4.), (3., 4.), (1.5, 1.5)]], 3.),
        '◀' => (&[&[(0., 2.75), (2.5, 4.25), (2.5, 1.25), (0., 2.75)]], 2.5),
        '▶' => (&[&[(2.5, 2.75), (0., 4.25), (0., 1.25), (2.5, 2.75)]], 2.5),
        '○' => (&[&[(2., 6.), (3.2, 5.6), (4., 4.6), (4., 3.4), (3.2, 2.4), (2., 2.), (0.8, 2.4), (0., 3.4), (0., 4.6), (0.8, 5.6), (2., 6.)]], 4.),
        // The function row's icons and the fn key's globe (private-use code points).
        '\u{E001}' => (&[&[(2.80, 3.00), (2.69, 3.40), (2.40, 3.69), (2.00, 3.80), (1.60, 3.69), (1.31, 3.40), (1.20, 3.00), (1.31, 2.60), (1.60, 2.31), (2.00, 2.20), (2.40, 2.31), (2.69, 2.60), (2.80, 3.00)], &[(3.25, 3.00), (3.75, 3.00)], &[(2.88, 3.88), (3.24, 4.24)], &[(2.00, 4.25), (2.00, 4.75)], &[(1.12, 3.88), (0.76, 4.24)], &[(0.75, 3.00), (0.25, 3.00)], &[(1.12, 2.12), (0.76, 1.76)], &[(2.00, 1.75), (2.00, 1.25)], &[(2.88, 2.12), (3.24, 1.76)]], 4.0),
        '\u{E002}' => (&[&[(3.00, 3.00), (2.87, 3.50), (2.50, 3.87), (2.00, 4.00), (1.50, 3.87), (1.13, 3.50), (1.00, 3.00), (1.13, 2.50), (1.50, 2.13), (2.00, 2.00), (2.50, 2.13), (2.87, 2.50), (3.00, 3.00)], &[(3.50, 3.00), (4.40, 3.00)], &[(3.06, 4.06), (3.70, 4.70)], &[(2.00, 4.50), (2.00, 5.40)], &[(0.94, 4.06), (0.30, 4.70)], &[(0.50, 3.00), (-0.40, 3.00)], &[(0.94, 1.94), (0.30, 1.30)], &[(2.00, 1.50), (2.00, 0.60)], &[(3.06, 1.94), (3.70, 1.30)]], 4.0),
        '\u{E003}' => (&[&[(0.00, 3.40), (1.70, 3.40), (1.70, 5.00), (0.00, 5.00), (0.00, 3.40)], &[(2.30, 3.40), (4.00, 3.40), (4.00, 5.00), (2.30, 5.00), (2.30, 3.40)], &[(0.60, 1.00), (3.40, 1.00), (3.40, 2.80), (0.60, 2.80), (0.60, 1.00)]], 4.0),
        '\u{E004}' => (&[&[(3.10, 3.70), (2.96, 4.31), (2.57, 4.79), (2.01, 5.06), (1.39, 5.06), (0.83, 4.79), (0.44, 4.31), (0.30, 3.70), (0.44, 3.09), (0.83, 2.61), (1.39, 2.34), (2.01, 2.34), (2.57, 2.61), (2.96, 3.09), (3.10, 3.70)], &[(2.70, 2.70), (4.00, 1.20)]], 4.0),
        '\u{E005}' => (&[&[(1.40, 5.00), (1.40, 3.20)], &[(1.40, 3.20), (1.48, 2.90), (1.70, 2.68), (2.00, 2.60), (2.30, 2.68), (2.52, 2.90), (2.60, 3.20)], &[(2.60, 3.20), (2.60, 5.00)], &[(2.60, 5.00), (2.52, 5.30), (2.30, 5.52), (2.00, 5.60), (1.70, 5.52), (1.48, 5.30), (1.40, 5.00)], &[(0.70, 3.30), (0.80, 2.80), (1.08, 2.38), (1.50, 2.10), (2.00, 2.00), (2.50, 2.10), (2.92, 2.38), (3.20, 2.80), (3.30, 3.30)], &[(2.00, 2.00), (2.00, 1.00)], &[(1.20, 1.00), (2.80, 1.00)]], 4.0),
        '\u{E006}' => (&[&[(2.90, 4.56), (2.40, 4.75), (1.87, 4.79), (1.34, 4.68), (0.88, 4.41), (0.51, 4.01), (0.28, 3.53), (0.20, 3.00), (0.28, 2.47), (0.51, 1.99), (0.88, 1.59), (1.34, 1.32), (1.87, 1.21), (2.40, 1.25), (2.90, 1.44), (2.79, 1.70), (2.41, 1.79), (2.08, 1.99), (1.82, 2.27), (1.66, 2.62), (1.60, 3.00), (1.66, 3.38), (1.82, 3.73), (2.08, 4.01), (2.41, 4.21), (2.79, 4.30), (2.90, 4.56)]], 4.0),
        '\u{E007}' => (&[&[(2.00, 4.50), (0.00, 3.00), (2.00, 1.50), (2.00, 4.50)], &[(4.00, 4.50), (2.00, 3.00), (4.00, 1.50), (4.00, 4.50)]], 4.0),
        '\u{E008}' => (&[&[(0.00, 4.50), (1.80, 3.00), (0.00, 1.50), (0.00, 4.50)], &[(2.60, 4.50), (2.60, 1.50)], &[(3.60, 4.50), (3.60, 1.50)]], 3.6),
        '\u{E009}' => (&[&[(0.00, 4.50), (2.00, 3.00), (0.00, 1.50), (0.00, 4.50)], &[(2.00, 4.50), (4.00, 3.00), (2.00, 1.50), (2.00, 4.50)]], 4.0),
        '\u{E00A}' => (&[&[(0.00, 2.30), (0.90, 2.30), (2.00, 1.30), (2.00, 4.70), (0.90, 3.70), (0.00, 3.70), (0.00, 2.30)], &[(2.80, 2.30), (4.00, 3.70)], &[(2.80, 3.70), (4.00, 2.30)]], 4.0),
        '\u{E00B}' => (&[&[(0.00, 2.30), (0.90, 2.30), (2.00, 1.30), (2.00, 4.70), (0.90, 3.70), (0.00, 3.70), (0.00, 2.30)], &[(2.77, 2.36), (2.89, 2.55), (2.97, 2.77), (3.00, 3.00), (2.97, 3.23), (2.89, 3.45), (2.77, 3.64)]], 3.2),
        '\u{E00C}' => (&[&[(0.00, 2.30), (0.90, 2.30), (2.00, 1.30), (2.00, 4.70), (0.90, 3.70), (0.00, 3.70), (0.00, 2.30)], &[(2.77, 2.36), (2.89, 2.55), (2.97, 2.77), (3.00, 3.00), (2.97, 3.23), (2.89, 3.45), (2.77, 3.64)], &[(3.27, 1.73), (3.50, 2.00), (3.66, 2.31), (3.77, 2.65), (3.80, 3.00), (3.77, 3.35), (3.66, 3.69), (3.50, 4.00), (3.27, 4.27)]], 4.0),
        '\u{E00D}' => (&[&[(4.00, 3.00), (3.85, 3.77), (3.41, 4.41), (2.77, 4.85), (2.00, 5.00), (1.23, 4.85), (0.59, 4.41), (0.15, 3.77), (0.00, 3.00), (0.15, 2.23), (0.59, 1.59), (1.23, 1.15), (2.00, 1.00), (2.77, 1.15), (3.41, 1.59), (3.85, 2.23), (4.00, 3.00)], &[(0.00, 3.00), (4.00, 3.00)], &[(2.00, 5.00), (1.20, 4.60), (1.00, 3.00), (1.20, 1.40), (2.00, 1.00)], &[(2.00, 5.00), (2.80, 4.60), (3.00, 3.00), (2.80, 1.40), (2.00, 1.00)]], 4.0),
        '\u{E00E}' => (&[&[(0.85, 5.30), (0.68, 5.60), (0.33, 5.60), (0.15, 5.30), (0.32, 5.00), (0.68, 5.00), (0.85, 5.30)]], 1.0),
        _ => (&[], 0.),
    }
}

/// Space between characters, on the grid.
pub const SPACING: f32 = 1.3;

/// The polylines of `text` set in a line from x = 0 on the baseline (grid units), and its width.
pub fn line(text: &str) -> (Vec<Vec<(f32, f32)>>, f32) {
    let mut out = Vec::new();
    let mut x = 0.0;
    for (i, c) in text.chars().enumerate() {
        let (strokes, w) = glyph(c);
        if i > 0 {
            x += SPACING;
        }
        for s in strokes {
            out.push(s.iter().map(|&(px, py)| (px + x, py)).collect());
        }
        x += w;
    }
    (out, x)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_legend_a_keyboard_prints_has_strokes() {
        for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuvwxyz`~!@#$%^&*()_-+={}[]|\\:;\"'<>,.?/▲▼◀▶○".chars() {
            let (strokes, w) = glyph(c);
            assert!(!strokes.is_empty() && w > 0.0, "{c}");
        }
        let (strokes, w) = line("caps lock");
        assert!(!strokes.is_empty() && w > 20.0, "{w}");
    }

    /// Core Text gives SF (and its ⌘ ⌥ ⌃ ⇧) on every Mac, capitals one tall.
    #[cfg(target_os = "macos")]
    #[test]
    fn sf_comes_from_the_system_on_a_mac() {
        let sf = system::font().expect("the system font");
        for text in ["H", "⌘", "⌥", "⌃", "⇧", "caps lock", "esc"] {
            assert!(sf.set(text).is_some(), "{text}");
        }
        let (corners, _, width) = filled("H").expect("set");
        let top = corners.iter().map(|c| c[1]).fold(f32::MIN, f32::max);
        let bottom = corners.iter().map(|c| c[1]).fold(f32::MAX, f32::min);
        assert!((top - 1.0).abs() < 0.02 && bottom.abs() < 0.02, "an H from the baseline to 1: {bottom}..{top}");
        assert!(width > 0.6 && width < 1.2, "{width}");
    }

    #[test]
    fn a_font_found_sets_letters_filled() {
        // On a Mac (Helvetica Neue at least is always there), letters come out as triangles.
        if fonts().is_empty() {
            return;
        }
        let (corners, indices, width) = filled("Q caps lock").expect("set");
        assert!(corners.len() > 20 && indices.len() > 30 && width > 3.0, "{} {} {width}", corners.len(), indices.len());
    }
}

