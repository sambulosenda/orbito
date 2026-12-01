//! Image layers composited with the scene: titles, intro/outro cards. The host draws each layer
//! (text with its fonts, strokes and backgrounds) into a picture; the engine places and animates
//! it as a pure function of time.
//!
//! A layer can be cut into pieces (letters, words or lines of its picture) so text animations can
//! stagger: each piece is drawn as its own quad from the same picture, with its own delay.

use crate::motion::spring;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Anim {
    None,
    // Whole text, moving as one.
    Fade,
    /// Fades in drifting up a touch; leaves drifting up.
    Rise,
    /// Fades in drifting down a touch.
    Descend,
    /// Springs in from smaller with a little overshoot.
    Pop,
    /// Glides in from the left and leaves to the right.
    Slide,
    /// Sharpens out of a blur.
    Focus,
    /// Settles from a little too big.
    Zoom,
    /// Settles from a little too small, without a bounce.
    Settle,
    /// Relaxes from a horizontal stretch.
    Squeeze,
    /// Fades in drifting slowly sideways.
    Drift,
    /// Swings in from a slight tilt.
    Swing,
    /// Streaks in sideways, sharpening as it slows.
    Streak,
    /// A soft wipe uncovers it left to right.
    Reveal,
    /// Glides in from the right and leaves to the left.
    SlideRight,
    /// Drops in from above and bounces to rest.
    Bounce,
    /// Hits hard from big, with a quick overshoot.
    Punch,
    /// Fades in, then breathes gently while it is on screen.
    Pulse,
    /// Fades in, then rocks gently while it is on screen.
    Wobble,
    /// Swings round into place on a curve, as if orbiting the centre.
    Orbit,
    /// Arcs in from low on one side, banking as it comes.
    Swoop,
    // Letters.
    /// Letters appear one at a time.
    Typewriter,
    /// Letters fade in left to right.
    Cascade,
    /// Letters sharpen out of a blur one after another.
    Dissolve,
    /// Letters rise into place one after another.
    Ascend,
    /// Letters bounce up into place in a ripple.
    Wave,
    /// Letters spread out from the centre.
    Tracking,
    /// Letters close in from wide spacing.
    Gather,
    /// Letters flip over their middle into place.
    Flip,
    /// Letters tumble in, turning as they fall into place.
    Tumble,
    /// Letters spin up from small.
    Twirl,
    /// Letters slide in from shuffled places along the line.
    Shuffle,
    /// Letters fly in from every direction.
    Scatter,
    /// Letters fall from above one after another.
    Rain,
    // Words.
    /// Words rise in one after another.
    Words,
    /// Words pop in one after another.
    PopWords,
    // Lines.
    /// Lines rise into place one after another.
    Stack,
    /// Lines fade in one after another.
    FadeLines,
    /// Lines glide in from the left one after another.
    SlideLines,
    /// Lines settle down into place one after another.
    DropLines,
    /// Lines slide in from alternating sides.
    Weave,
}

/// What an animation moves: the whole layer, or its pieces in turn.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Unit {
    Whole,
    Letter,
    Word,
    Line,
}

impl Anim {
    pub fn unit(self) -> Unit {
        use Anim::*;
        match self {
            Typewriter | Cascade | Dissolve | Ascend | Wave | Tracking | Gather | Flip | Tumble | Twirl | Shuffle
            | Scatter | Rain => Unit::Letter,
            Words | PopWords => Unit::Word,
            Stack | FadeLines | SlideLines | DropLines | Weave => Unit::Line,
            _ => Unit::Whole,
        }
    }

    /// Seconds between one piece and the next (before capping the whole spread).
    fn stagger(self) -> f64 {
        match self {
            Anim::Typewriter => 0.045,
            Anim::Tracking | Anim::Gather | Anim::Shuffle | Anim::Scatter => 0.0,
            Anim::Rain => 0.05,
            _ => match self.unit() {
                Unit::Letter => 0.03,
                Unit::Word => 0.08,
                Unit::Line => 0.14,
                Unit::Whole => 0.0,
            },
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Depth {
    /// Flat, over everything.
    Front,
    /// Flat, behind the device (over the background).
    Back,
    /// In the 3D scene beside the device: moves with the camera.
    Scene,
}

/// A part of a layer's picture that animates on its own.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Piece {
    /// x, y, width, height in the picture (0..1, y down). Pieces should tile the picture without
    /// overlapping, or overlaps are drawn twice.
    pub rect: [f32; 4],
    /// Which letter, word and line it belongs to (in reading order), so one cut serves every
    /// animation: a word animation moves all of a word's pieces together.
    pub letter: u32,
    pub word: u32,
    pub line: u32,
}

#[derive(Clone, Debug, PartialEq)]
pub struct OverlayLayer {
    /// Premultiplied RGBA8, sRGB.
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
    /// Centre, 0..1 of the frame (x right, y down).
    pub x: f32,
    pub y: f32,
    /// Height on screen as a fraction of the frame height.
    pub size: f32,
    /// Output seconds.
    pub start: f64,
    pub end: f64,
    pub anim_in: Anim,
    pub anim_out: Anim,
    pub dur_in: f64,
    pub dur_out: f64,
    pub depth: Depth,
    /// Letter pieces of the picture; empty: the picture is one piece.
    pub pieces: Vec<Piece>,
    /// A clockwise turn of the whole layer about its centre, degrees (its animations turn on top).
    pub rotation_deg: f32,
    /// A point of the main device's screen (normalized video coordinates, x right, y down) the
    /// layer is pinned to: `x` and `y` are then the layer's centre's offset from where that point
    /// is in the frame (fractions of its width and height), so it follows the device as the
    /// camera and the device move. The layer hides while the point is behind the camera.
    pub anchor: Option<[f32; 2]>,
    /// Kept wholly inside the frame (a callout's label a close-up would push out of it): slid
    /// back in, a margin from the edge.
    pub keep_in_frame: bool,
    /// A line: the layer's picture is stretched from its own point (its anchor, plus `x`, `y`)
    /// to the edge of the layer at this index (drawn before it), `size` thick; its picture's left
    /// is at its own point, so a reveal draws it on from there.
    pub line_to: Option<usize>,
}

/// How a layer (or one piece) looks at one moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LayerState {
    pub opacity: f32,
    /// Offset: x as a fraction of the frame width, y of its height (y down).
    pub dx: f32,
    pub dy: f32,
    pub scale: f32,
    /// Extra horizontal scale (1 = none).
    pub stretch: f32,
    /// Extra vertical scale (1 = none): a flip over the horizontal axis.
    pub squash: f32,
    /// Clockwise turn, radians.
    pub rot: f32,
    /// Blur radius in pixels of the layer's picture.
    pub blur: f32,
    /// Visible share of the width, left to right (above 1: fully visible).
    pub reveal: f32,
}

impl LayerState {
    pub const REST: LayerState =
        LayerState { opacity: 1.0, dx: 0.0, dy: 0.0, scale: 1.0, stretch: 1.0, squash: 1.0, rot: 0.0, blur: 0.0, reveal: 2.0 };
}

/// Where a piece sits, for animations that depend on it.
#[derive(Clone, Copy, Debug, Default)]
struct PieceInfo {
    /// The piece's centre minus the layer's, as a fraction of the frame width.
    offset_x: f32,
    /// Its index among the units the animation moves.
    index: u32,
}

fn ease_out(p: f64) -> f64 {
    1.0 - (1.0 - p).powi(3)
}

/// The full piece list: the layer's own, or one piece covering the picture.
pub fn pieces_of(layer: &OverlayLayer) -> Vec<Piece> {
    if layer.pieces.is_empty() {
        vec![Piece { rect: [0.0, 0.0, 1.0, 1.0], letter: 0, word: 0, line: 0 }]
    } else {
        layer.pieces.clone()
    }
}

fn unit_index(p: &Piece, unit: Unit) -> u32 {
    match unit {
        Unit::Letter => p.letter,
        Unit::Word => p.word,
        Unit::Line => p.line,
        Unit::Whole => 0,
    }
}

impl OverlayLayer {
    fn units(&self, unit: Unit) -> u32 {
        self.pieces.iter().map(|p| unit_index(p, unit)).max().map_or(1, |m| m + 1)
    }

    /// Seconds between units, so the whole spread stays under ~1.2 s (or the layer's length).
    fn stagger(&self, anim: Anim) -> f64 {
        let n = self.units(anim.unit());
        if n <= 1 {
            return 0.0;
        }
        let cap = (1.2f64).min((self.end - self.start) * 0.35);
        anim.stagger().min(cap / (n - 1) as f64)
    }

    /// The layer as a whole at `t` (whole-text animations only; staggered ones are per piece).
    /// None when it is not on screen.
    pub fn state_at(&self, t: f64) -> Option<LayerState> {
        if t < self.start || t >= self.end {
            return None;
        }
        let mut s = LayerState::REST;
        let since = t - self.start;
        if self.anim_in.unit() == Unit::Whole && self.anim_in != Anim::None && self.dur_in > 0.0 && since < self.dur_in * 1.6 {
            let p = (since / self.dur_in).clamp(0.0, 1.0);
            apply(&mut s, self.anim_in, p, since, true, PieceInfo::default());
        }
        // Emphasis: keeps moving gently for as long as the layer is up.
        match self.anim_in {
            Anim::Pulse => s.scale *= 1.0 + 0.035 * (0.5 - 0.5 * (2.0 * PI * since / 1.6).cos()) as f32,
            Anim::Wobble => s.rot += 0.035 * (2.0 * PI * since / 1.9).sin() as f32,
            _ => {}
        }
        let left = self.end - t;
        if self.anim_out.unit() == Unit::Whole && self.anim_out != Anim::None && self.dur_out > 0.0 && left < self.dur_out {
            let p = (left / self.dur_out).clamp(0.0, 1.0);
            apply(&mut s, self.anim_out, p, self.dur_out - left, false, PieceInfo::default());
        }
        (s.opacity > 0.001).then_some(s)
    }

    /// A piece's own animation at `t` (staggered animations), on top of the layer's.
    pub fn piece_state(&self, t: f64, piece: &Piece) -> LayerState {
        let mut s = LayerState::REST;
        let pic_aspect = self.width as f32 / self.height.max(1) as f32;
        let offset_x = (piece.rect[0] + piece.rect[2] * 0.5 - 0.5) * pic_aspect * self.size;
        let staggered = |a: Anim| a != Anim::None && a.unit() != Unit::Whole;
        if staggered(self.anim_in) && self.dur_in > 0.0 {
            let unit = self.anim_in.unit();
            let i = unit_index(piece, unit);
            let since = t - self.start - i as f64 * self.stagger(self.anim_in);
            if since < 0.0 {
                s.opacity = 0.0;
                return s;
            }
            if since < self.dur_in * 1.6 {
                let p = (since / self.dur_in).clamp(0.0, 1.0);
                apply(&mut s, self.anim_in, p, since, true, PieceInfo { offset_x, index: i });
            }
        }
        if staggered(self.anim_out) && self.dur_out > 0.0 {
            let unit = self.anim_out.unit();
            let i = unit_index(piece, unit);
            // The first piece leaves first.
            let n = self.units(unit);
            let leave = self.end - (n - 1 - i.min(n - 1)) as f64 * self.stagger(self.anim_out);
            let left = leave - t;
            if left <= 0.0 {
                s.opacity = 0.0;
                return s;
            }
            if left < self.dur_out {
                let p = (left / self.dur_out).clamp(0.0, 1.0);
                apply(&mut s, self.anim_out, p, self.dur_out - left, false, PieceInfo { offset_x, index: i });
            }
        }
        s
    }

    /// Seconds of the layer's span its exit occupies (staggered exits start earlier).
    pub fn exit_span(&self) -> f64 {
        let n = self.units(self.anim_out.unit());
        self.dur_out + self.stagger(self.anim_out) * n.saturating_sub(1) as f64
    }
}

/// `p` runs 0 (hidden) to 1 (settled) on the way in, 1 to 0 on the way out.
fn apply(s: &mut LayerState, anim: Anim, p: f64, elapsed: f64, entering: bool, piece: PieceInfo) {
    let e = ease_out(p) as f32;
    let away = 1.0 - e;
    // Entering comes from one side; leaving carries on the same way.
    let dir = if entering { 1.0 } else { -1.0 };
    use Anim::*;
    match anim {
        None => {}
        Fade | Cascade | FadeLines => s.opacity *= e,
        Rise | Words | Stack => {
            s.opacity *= e;
            s.dy += dir * away * 0.035;
        }
        Ascend => {
            s.opacity *= e;
            s.dy += dir * away * 0.05;
        }
        Descend | DropLines => {
            s.opacity *= e;
            s.dy -= dir * away * 0.035;
        }
        Pop | PopWords => {
            if entering {
                let k = spring(elapsed, 2.0 * PI * 2.4, 0.5) as f32;
                s.scale *= 0.6 + 0.4 * k;
                s.opacity *= (p as f32 * 3.0).min(1.0);
            } else {
                s.scale *= 0.85 + 0.15 * e;
                s.opacity *= e;
            }
        }
        Slide | SlideLines => {
            s.opacity *= e;
            s.dx -= dir * away * 0.08;
        }
        Weave => {
            let side = if piece.index % 2 == 0 { 1.0 } else { -1.0 };
            s.opacity *= e;
            s.dx -= side * away * 0.1;
        }
        Focus | Dissolve => {
            s.opacity *= e;
            s.blur += away * 14.0;
            s.scale *= 1.0 + away * 0.04;
        }
        Zoom => {
            s.opacity *= e;
            s.scale *= 1.0 + away * 0.25;
        }
        Settle => {
            s.opacity *= e;
            s.scale *= 1.0 - away * 0.15;
        }
        Squeeze => {
            s.opacity *= e;
            s.stretch *= 1.0 + away * 0.6;
        }
        Drift => {
            // Slow: never quite settles until the move is done.
            let q = p as f32;
            s.opacity *= e;
            s.dx -= dir * (1.0 - q) * 0.05;
        }
        Swing => {
            s.opacity *= e;
            s.rot += dir * away * 0.18;
            s.dy += dir * away * 0.015;
        }
        Streak => {
            s.opacity *= (p as f32 * 2.5).min(1.0);
            s.dx -= dir * away * 0.18;
            s.blur += away * 24.0;
            s.stretch *= 1.0 + away * 0.3;
        }
        Reveal => {
            if entering {
                s.reveal = s.reveal.min(e * 1.08);
            } else {
                s.opacity *= e;
            }
        }
        Typewriter => {
            if p <= 0.0 && entering {
                s.opacity = 0.0;
            } else if !entering {
                s.opacity *= if p > 0.02 { 1.0 } else { 0.0 };
            }
        }
        Wave => {
            if entering {
                let k = spring(elapsed, 2.0 * PI * 2.2, 0.45) as f32;
                s.dy += (1.0 - k) * 0.045;
                s.opacity *= (p as f32 * 4.0).min(1.0);
            } else {
                s.opacity *= e;
                s.dy -= away * 0.03;
            }
        }
        Tracking => {
            // From the centre outwards: start pulled in toward the middle.
            s.opacity *= e;
            s.dx -= away * piece.offset_x * 0.85;
        }
        Gather => {
            s.opacity *= e;
            s.dx += away * piece.offset_x * 1.2;
        }
        SlideRight => {
            s.opacity *= e;
            s.dx += dir * away * 0.08;
        }
        Bounce => {
            if entering {
                let k = spring(elapsed, 2.0 * PI * 1.8, 0.32) as f32;
                s.dy -= (1.0 - k) * 0.12;
                s.opacity *= (p as f32 * 4.0).min(1.0);
            } else {
                s.opacity *= e;
                s.dy += away * 0.04;
            }
        }
        Punch => {
            if entering {
                let k = spring(elapsed, 2.0 * PI * 3.2, 0.42) as f32;
                s.scale *= 1.0 + (1.0 - k) * 0.9;
                s.opacity *= (p as f32 * 5.0).min(1.0);
            } else {
                s.scale *= 1.0 + away * 0.3;
                s.opacity *= e;
            }
        }
        Pulse | Wobble => s.opacity *= e,
        Orbit => {
            // Round a circle about a point below and behind: across, up, then into place.
            let a = away * 1.6;
            s.opacity *= e;
            s.dx -= dir * a.sin() * 0.12;
            s.dy += (1.0 - a.cos()) * 0.08;
            s.scale *= 1.0 - away * 0.35;
            s.rot -= dir * away * 0.35;
        }
        Swoop => {
            s.opacity *= (p as f32 * 2.5).min(1.0);
            s.dx += dir * away * 0.3;
            s.dy += away * away * 0.18;
            s.rot += dir * away * 0.3;
            s.scale *= 1.0 + away * 0.2;
        }
        Flip => {
            // Edge-on (zero height) at the start, opening to face you.
            s.opacity *= (p as f32 * 3.0).min(1.0);
            s.squash *= (e * std::f32::consts::FRAC_PI_2).sin().max(0.02);
            s.dy -= dir * away * 0.01;
        }
        Tumble => {
            s.opacity *= e;
            s.rot += dir * away * 1.4;
            s.dy -= dir * away * 0.05;
        }
        Twirl => {
            s.opacity *= e;
            s.rot -= dir * away * 3.0;
            s.scale *= 0.2 + 0.8 * e;
        }
        Shuffle => {
            // Each letter starts at another letter's place along the line.
            let h = hash(piece.index) - 0.5;
            s.opacity *= e;
            s.dx += away * h * 0.5;
        }
        Scatter => {
            let a = hash(piece.index) * std::f32::consts::TAU;
            s.opacity *= e;
            s.dx += away * a.cos() * 0.25;
            s.dy += away * a.sin() * 0.25;
            s.rot += away * (hash(piece.index + 97) - 0.5) * 2.0;
        }
        Rain => {
            if entering {
                let k = spring(elapsed, 2.0 * PI * 2.0, 0.55) as f32;
                s.dy -= (1.0 - k) * 0.2;
                s.opacity *= (p as f32 * 3.0).min(1.0);
            } else {
                s.opacity *= e;
                s.dy += away * 0.1;
            }
        }
    }
}

/// A steady 0..1 value per index (so shuffled letters land the same way every frame).
fn hash(i: u32) -> f32 {
    let mut x = i.wrapping_mul(0x9E37_79B9) ^ 0x85EB_CA6B;
    x ^= x >> 15;
    x = x.wrapping_mul(0x2C1B_3C6D);
    x ^= x >> 12;
    (x & 0xFFFF) as f32 / 65535.0
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [Anim; 40] = [
        Anim::Orbit, Anim::Swoop,
        Anim::SlideRight, Anim::Bounce, Anim::Punch, Anim::Flip, Anim::Tumble, Anim::Twirl, Anim::Shuffle,
        Anim::Scatter, Anim::Rain, Anim::Pulse, Anim::Wobble,
        Anim::Fade, Anim::Rise, Anim::Descend, Anim::Pop, Anim::Slide, Anim::Focus, Anim::Zoom, Anim::Settle,
        Anim::Squeeze, Anim::Drift, Anim::Swing, Anim::Streak, Anim::Reveal, Anim::Typewriter, Anim::Cascade,
        Anim::Dissolve, Anim::Ascend, Anim::Wave, Anim::Tracking, Anim::Gather, Anim::Words, Anim::PopWords,
        Anim::Stack, Anim::FadeLines, Anim::SlideLines, Anim::DropLines, Anim::Weave,
    ];

    fn layer(anim: Anim) -> OverlayLayer {
        // Two lines of two words of three letters each.
        let mut pieces = Vec::new();
        for line in 0..2u32 {
            for k in 0..6u32 {
                let letter = line * 6 + k;
                pieces.push(Piece {
                    rect: [k as f32 / 6.0, line as f32 * 0.5, 1.0 / 6.0, 0.5],
                    letter,
                    word: line * 2 + k / 3,
                    line,
                });
            }
        }
        OverlayLayer {
            rgba: vec![255; 4],
            width: 1,
            height: 1,
            x: 0.5,
            y: 0.5,
            size: 0.1,
            start: 1.0,
            end: 5.0,
            anim_in: anim,
            anim_out: anim,
            dur_in: 0.5,
            dur_out: 0.5,
            depth: Depth::Front,
            pieces,
            rotation_deg: 0.0,
            anchor: None,
            keep_in_frame: false,
            line_to: None,
        }
    }

    fn settled(s: LayerState) -> bool {
        (s.opacity - 1.0).abs() < 1e-3
            && s.dx.abs() < 1e-3
            && s.dy.abs() < 1e-3
            && (s.scale - 1.0).abs() < 1e-2
            && (s.stretch - 1.0).abs() < 1e-3
            && (s.squash - 1.0).abs() < 1e-3
            && s.rot.abs() < 1e-3
            && s.blur < 1e-3
            && s.reveal >= 1.0
    }

    #[test]
    fn hidden_outside_its_span_and_settled_in_the_middle() {
        for a in ALL {
            let l = layer(a);
            assert!(l.state_at(0.5).is_none());
            assert!(l.state_at(5.0).is_none());
            let mid = l.state_at(3.0).unwrap();
            if matches!(a, Anim::Pulse | Anim::Wobble) {
                // Emphasis keeps moving, but gently and fully visible.
                assert!((mid.opacity - 1.0).abs() < 1e-3 && (mid.scale - 1.0).abs() < 0.05 && mid.rot.abs() < 0.05, "{a:?} {mid:?}");
            } else {
                assert!(settled(mid), "{a:?} layer");
            }
            for p in &l.pieces {
                assert!(settled(l.piece_state(3.0, p)), "{a:?} piece {p:?} {:?}", l.piece_state(3.0, p));
            }
        }
    }

    #[test]
    fn staggered_pieces_arrive_in_reading_order() {
        for a in [Anim::Cascade, Anim::Ascend, Anim::Words, Anim::Stack, Anim::Typewriter] {
            let l = layer(a);
            let (first, last) = (&l.pieces[0], &l.pieces[11]);
            let t = 1.05;
            assert!(l.piece_state(t, first).opacity > l.piece_state(t, last).opacity, "{a:?}");
        }
    }

    #[test]
    fn a_word_moves_together() {
        let l = layer(Anim::Words);
        let (a, b) = (l.piece_state(1.1, &l.pieces[0]), l.piece_state(1.1, &l.pieces[2]));
        assert_eq!(a, b);
    }

    #[test]
    fn rise_starts_low_and_faint() {
        let s = layer(Anim::Rise).state_at(1.05).unwrap();
        assert!(s.opacity < 0.5 && s.dy > 0.01);
    }
}
