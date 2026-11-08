//! Image layers composited with the scene: titles, intro/outro cards. The host draws each layer
//! (text with its fonts, strokes and backgrounds) into a picture; the engine places and animates
//! it as a pure function of time.

use crate::motion::spring;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Anim {
    None,
    Fade,
    /// Fades in drifting up a touch; leaves drifting up.
    Rise,
    /// Springs in from smaller with a little overshoot.
    Pop,
    /// Glides in from the left and leaves to the right.
    Slide,
    /// Sharpens out of a blur.
    Focus,
    /// A soft wipe uncovers it left to right.
    Reveal,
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
}

/// How a layer looks at one moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LayerState {
    pub opacity: f32,
    /// Offset in frame heights (x right, y down).
    pub dx: f32,
    pub dy: f32,
    pub scale: f32,
    /// Blur radius in pixels of the layer's picture.
    pub blur: f32,
    /// Visible share of the width, left to right (above 1: fully visible).
    pub reveal: f32,
}

fn ease_out(p: f64) -> f64 {
    1.0 - (1.0 - p).powi(3)
}

impl OverlayLayer {
    /// None when the layer is not on screen at `t`.
    pub fn state_at(&self, t: f64) -> Option<LayerState> {
        if t < self.start || t >= self.end {
            return None;
        }
        let mut s = LayerState { opacity: 1.0, dx: 0.0, dy: 0.0, scale: 1.0, blur: 0.0, reveal: 2.0 };
        let since = t - self.start;
        if self.anim_in != Anim::None && self.dur_in > 0.0 && since < self.dur_in * 1.6 {
            let p = (since / self.dur_in).clamp(0.0, 1.0);
            apply(&mut s, self.anim_in, p, since, true);
        }
        let left = self.end - t;
        if self.anim_out != Anim::None && self.dur_out > 0.0 && left < self.dur_out {
            let p = (left / self.dur_out).clamp(0.0, 1.0);
            apply(&mut s, self.anim_out, p, self.dur_out - left, false);
        }
        (s.opacity > 0.001).then_some(s)
    }
}

/// `p` runs 0 (hidden) to 1 (settled) on the way in, 1 to 0 on the way out.
fn apply(s: &mut LayerState, anim: Anim, p: f64, elapsed: f64, entering: bool) {
    let e = ease_out(p) as f32;
    match anim {
        Anim::None => {}
        Anim::Fade => s.opacity *= e,
        Anim::Rise => {
            s.opacity *= e;
            s.dy += if entering { (1.0 - e) * 0.035 } else { -(1.0 - e) * 0.035 };
        }
        Anim::Pop => {
            if entering {
                let k = spring(elapsed, 2.0 * PI * 2.4, 0.5) as f32;
                s.scale *= 0.6 + 0.4 * k;
                s.opacity *= (p as f32 * 3.0).min(1.0);
            } else {
                s.scale *= 0.85 + 0.15 * e;
                s.opacity *= e;
            }
        }
        Anim::Slide => {
            s.opacity *= e;
            s.dx += if entering { -(1.0 - e) * 0.08 } else { (1.0 - e) * 0.08 };
        }
        Anim::Focus => {
            s.opacity *= e;
            s.blur += (1.0 - e) * 14.0;
            s.scale *= 1.0 + (1.0 - e) * 0.04;
        }
        Anim::Reveal => {
            if entering {
                s.reveal = s.reveal.min(e * 1.08);
            } else {
                s.opacity *= e;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn layer(anim: Anim) -> OverlayLayer {
        OverlayLayer {
            rgba: vec![255; 4],
            width: 1,
            height: 1,
            x: 0.5,
            y: 0.5,
            size: 0.1,
            start: 1.0,
            end: 4.0,
            anim_in: anim,
            anim_out: anim,
            dur_in: 0.5,
            dur_out: 0.5,
            depth: Depth::Front,
        }
    }

    #[test]
    fn hidden_outside_its_span_and_settled_in_the_middle() {
        for a in [Anim::Fade, Anim::Rise, Anim::Pop, Anim::Slide, Anim::Focus, Anim::Reveal] {
            let l = layer(a);
            assert!(l.state_at(0.5).is_none());
            assert!(l.state_at(4.0).is_none());
            let mid = l.state_at(2.5).unwrap();
            assert!((mid.opacity - 1.0).abs() < 1e-3 && mid.dx.abs() < 1e-3 && mid.dy.abs() < 1e-3, "{a:?} {mid:?}");
            assert!((mid.scale - 1.0).abs() < 1e-2 && mid.blur < 1e-3 && mid.reveal >= 1.0, "{a:?} {mid:?}");
        }
    }

    #[test]
    fn rise_starts_low_and_faint() {
        let s = layer(Anim::Rise).state_at(1.05).unwrap();
        assert!(s.opacity < 0.5 && s.dy > 0.01);
    }
}
