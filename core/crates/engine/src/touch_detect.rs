//! Finds touch indicators recorded into a screen recording (the Simulator's "Show Touches" dots,
//! Android's "Show taps") and turns them into touch tracks.
//!
//! Per frame: a circular Hough transform on the luminance gradient finds small circles, kept only
//! if the inside differs evenly from the outside (a translucent disc). Detections are linked
//! across frames into tracks; circles that sit still for the whole recording (UI icons, toggles)
//! are dropped.

use crate::touch::{TouchPoint, TouchTrack};

pub struct DetectedTouches {
    pub tracks: Vec<TouchTrack>,
    /// Indicator radius as a fraction of the frame height (0 if nothing was found).
    pub radius: f32,
}

#[derive(Clone, Copy, Debug)]
struct Circle {
    x: f32,
    y: f32,
    r: f32,
}

struct Track {
    points: Vec<TouchPoint>,
    r: f32,
    last_frame: usize,
    /// It appeared out of nothing: the inside changed while the surroundings stayed put.
    /// Circles that scroll or fade in with the content (icons, avatars) fail this.
    appeared: bool,
    /// The whole frame was busy (page transition, scrolling) when the track started.
    started_busy: bool,
}

impl Track {
    /// How far the track got from where it started, as reached by a quarter of its points (at
    /// least three). A UI circle (a decimal point, a tab icon) sits still for seconds, then, as
    /// the screen changes, the tracker follows a neighbouring circle for its last few frames:
    /// those few points are not travel. A drag spends much of its life away from where it began.
    fn travel(&self) -> f32 {
        let start = self.points[0];
        let mut d: Vec<f32> =
            self.points.iter().map(|p| ((p.x - start.x).powi(2) + (p.y - start.y).powi(2)).sqrt()).collect();
        d.sort_by(|a, b| b.total_cmp(a));
        d.get((d.len() / 4).max(2)).copied().unwrap_or(0.0)
    }
}

pub struct TouchDetector {
    w: usize,
    h: usize,
    frame: usize,
    first_t: f32,
    last_t: f32,
    active: Vec<Track>,
    done: Vec<Track>,
    prev_luma: Option<Vec<f32>>,
    prev_circles: Vec<Circle>,
    busy: bool,
}

impl TouchDetector {
    /// Frames will be `width x height`, 4 bytes per pixel (RGBA or BGRA).
    pub fn new(width: u32, height: u32) -> Self {
        TouchDetector {
            w: width as usize,
            h: height as usize,
            frame: 0,
            first_t: f32::NAN,
            last_t: 0.0,
            active: Vec::new(),
            done: Vec::new(),
            prev_luma: None,
            prev_circles: Vec::new(),
            busy: false,
        }
    }

    pub fn push_frame(&mut self, t: f32, pixels: &[u8]) {
        if pixels.len() < self.w * self.h * 4 {
            return;
        }
        if self.first_t.is_nan() {
            self.first_t = t;
        }
        self.last_t = t;
        let luma = luma_of(pixels, self.w, self.h);
        // Share of the frame that changed noticeably since the previous one.
        self.busy = self.prev_luma.as_ref().is_some_and(|prev| {
            let changed = prev.iter().zip(&luma).filter(|(a, b)| (*a - *b).abs() > 0.06).count();
            changed as f32 / luma.len() as f32 > 0.08
        });
        let circles: Vec<Circle> = find_circles(&luma, self.w, self.h)
            .into_iter()
            .filter(|c| is_grey(pixels, self.w, self.h, *c))
            .collect();
        self.link(t, &circles, &luma);
        self.prev_luma = Some(luma);
        self.prev_circles = circles;
        self.frame += 1;
    }

    fn link(&mut self, t: f32, circles: &[Circle], luma: &[f32]) {
        let max_jump = 0.12 * self.w as f32;
        let mut used = vec![false; circles.len()];
        for tr in self.active.iter_mut() {
            let last = *tr.points.last().unwrap();
            let (lx, ly) = (last.x * self.w as f32, last.y * self.h as f32);
            let best = circles
                .iter()
                .enumerate()
                .filter(|(i, c)| !used[*i] && (c.r - tr.r).abs() <= 2.0)
                .map(|(i, c)| (i, ((c.x - lx).powi(2) + (c.y - ly).powi(2)).sqrt()))
                .filter(|(_, d)| *d <= max_jump)
                .min_by(|a, b| a.1.total_cmp(&b.1));
            if let Some((i, _)) = best {
                used[i] = true;
                let c = circles[i];
                tr.points.push(TouchPoint { t, x: c.x / self.w as f32, y: c.y / self.h as f32 });
                tr.r = tr.r * 0.8 + c.r * 0.2;
                tr.last_frame = self.frame;
            }
        }
        // Tracks unseen for a few frames have ended.
        let frame = self.frame;
        let (keep, ended): (Vec<Track>, Vec<Track>) = self.active.drain(..).partition(|tr| frame - tr.last_frame <= 3);
        self.active = keep;
        self.done.extend(ended);
        for (i, c) in circles.iter().enumerate() {
            if !used[i] {
                // A circle already nearby in the previous frame moved here (scrolling content).
                let was_near = self
                    .prev_circles
                    .iter()
                    .any(|p| (p.r - c.r).abs() <= 2.0 && ((p.x - c.x).powi(2) + (p.y - c.y).powi(2)).sqrt() < 3.0 * c.r);
                let appeared =
                    !was_near && self.prev_luma.as_ref().is_some_and(|prev| appeared(prev, luma, self.w, self.h, *c));
                self.active.push(Track {
                    points: vec![TouchPoint { t, x: c.x / self.w as f32, y: c.y / self.h as f32 }],
                    r: c.r,
                    last_frame: self.frame,
                    appeared,
                    started_busy: self.busy,
                });
            }
        }
    }

    pub fn finish(mut self) -> DetectedTouches {
        self.done.append(&mut self.active);
        let span = self.last_t - self.first_t;
        let mut kept: Vec<Track> = self
            .done
            .into_iter()
            .filter(|tr| {
                // Seen to appear from nothing, or a grey disc sliding smoothly for a while (a drag
                // whose start was hidden over busy content).
                !tr.started_busy && ((tr.appeared && tr.points.len() >= 2) || (tr.points.len() >= 6 && tr.travel() > 0.05))
            })
            .filter(|tr| {
                // A circle that is there for (nearly) the whole recording without moving is UI.
                let dur = tr.points.last().unwrap().t - tr.points[0].t;
                !(dur > 5.0 || (span > 1.0 && dur > 0.8 * span)) || tr.travel() > 0.05
            })
            .collect();
        // Indicators all share one size: keep tracks near the most common radius.
        let radius_px = if kept.is_empty() {
            0.0
        } else {
            let mut rs: Vec<f32> = kept.iter().map(|t| t.r).collect();
            rs.sort_by(|a, b| a.total_cmp(b));
            rs[rs.len() / 2]
        };
        kept.retain(|t| (t.r - radius_px).abs() <= 2.5);
        kept.sort_by(|a, b| a.points[0].t.total_cmp(&b.points[0].t));
        drop_bursts(&mut kept);
        DetectedTouches {
            tracks: kept.into_iter().map(|t| TouchTrack { points: t.points }).collect(),
            radius: radius_px / self.h as f32,
        }
    }
}

/// Drops every group of three or more tracks that start together (within two frames at 30 fps).
/// A person touches with one finger, or two in a pinch: a crowd of discs appearing at once is a
/// particle effect in the app (confetti on a solved puzzle), not touches. `tracks` is sorted by
/// start time.
fn drop_bursts(tracks: &mut Vec<Track>) {
    const TOGETHER: f32 = 2.5 / 30.0;
    let starts: Vec<f32> = tracks.iter().map(|t| t.points[0].t).collect();
    let mut keep = vec![true; tracks.len()];
    let mut i = 0;
    while i < starts.len() {
        let mut j = i + 1;
        while j < starts.len() && starts[j] - starts[j - 1] <= TOGETHER {
            j += 1;
        }
        if j - i >= 3 {
            keep[i..j].iter_mut().for_each(|k| *k = false);
        }
        i = j;
    }
    let mut n = 0;
    tracks.retain(|_| {
        n += 1;
        keep[n - 1]
    });
}

fn luma_of(px: &[u8], w: usize, h: usize) -> Vec<f32> {
    px[..w * h * 4]
        .chunks_exact(4)
        .map(|p| (p[0] as f32 * 0.3 + p[1] as f32 * 0.59 + p[2] as f32 * 0.11) / 255.0)
        .collect()
}

/// Compares the previous frame with this one around a new circle: true when the inside changed
/// clearly and the ring around it barely did.
fn appeared(prev: &[f32], cur: &[f32], w: usize, h: usize, c: Circle) -> bool {
    let (mut din, mut nin, mut dout, mut nout) = (0.0f32, 0, 0.0f32, 0);
    let reach = (c.r * 1.8).ceil() as i32;
    for dy in -reach..=reach {
        for dx in -reach..=reach {
            let (x, y) = (c.x as i32 + dx, c.y as i32 + dy);
            if x < 0 || y < 0 || x >= w as i32 || y >= h as i32 {
                continue;
            }
            let d = ((dx * dx + dy * dy) as f32).sqrt();
            let i = y as usize * w + x as usize;
            let delta = (cur[i] - prev[i]).abs();
            if d < c.r * 0.7 {
                din += delta;
                nin += 1;
            } else if d > c.r * 1.3 && d < c.r * 1.8 {
                dout += delta;
                nout += 1;
            }
        }
    }
    if nin == 0 || nout == 0 {
        return false;
    }
    let (din, dout) = (din / nin as f32, dout / nout as f32);
    din > 0.04 && dout < din * 0.35
}

fn find_circles(luma: &[f32], w: usize, h: usize) -> Vec<Circle> {
    let at = |x: usize, y: usize| luma[y * w + x];
    // Indicators are finger-sized: radius 2.5% to 7% of the width. Smaller circles are mostly
    // letters (o, e, 0) and small icons.
    let r_min = ((w as f32 * 0.025).round() as usize).max(3);
    let r_max = ((w as f32 * 0.07).round() as usize).max(r_min + 1);
    let n_r = r_max - r_min + 1;
    let mut acc = vec![0u16; n_r * w * h];
    for y in 1..h - 1 {
        for x in 1..w - 1 {
            let gx = (at(x + 1, y - 1) + 2.0 * at(x + 1, y) + at(x + 1, y + 1))
                - (at(x - 1, y - 1) + 2.0 * at(x - 1, y) + at(x - 1, y + 1));
            let gy = (at(x - 1, y + 1) + 2.0 * at(x, y + 1) + at(x + 1, y + 1))
                - (at(x - 1, y - 1) + 2.0 * at(x, y - 1) + at(x + 1, y - 1));
            let m = (gx * gx + gy * gy).sqrt();
            if m < 0.12 {
                continue;
            }
            let (dx, dy) = (gx / m, gy / m);
            for ri in 0..n_r {
                let r = (r_min + ri) as f32;
                for sign in [-1.0f32, 1.0] {
                    let cx = (x as f32 + sign * dx * r).round();
                    let cy = (y as f32 + sign * dy * r).round();
                    if cx >= 0.0 && cy >= 0.0 && (cx as usize) < w && (cy as usize) < h {
                        let i = ri * w * h + cy as usize * w + cx as usize;
                        acc[i] = acc[i].saturating_add(1);
                    }
                }
            }
        }
    }
    let mut found: Vec<(Circle, f32)> = Vec::new();
    // Rounding spreads a circle's votes over neighbouring centres and radii: score each cell by
    // the sum over its 3x3 neighbourhood and the radii either side.
    let score_at = |ri: usize, x: usize, y: usize| -> u32 {
        let mut s = 0u32;
        for r2 in ri.saturating_sub(1)..=(ri + 1).min(n_r - 1) {
            for y2 in y.saturating_sub(1)..=(y + 1).min(h - 1) {
                for x2 in x.saturating_sub(1)..=(x + 1).min(w - 1) {
                    s += acc[r2 * w * h + y2 * w + x2] as u32;
                }
            }
        }
        s
    };
    for ri in 0..n_r {
        let r = (r_min + ri) as f32;
        // Both sides of the disc's edge vote, so a full circle gives about 2 x 2 pi r.
        let need = (2.0 * std::f32::consts::PI * r * 1.1) as u32;
        let base = ri * w * h;
        for y in 0..h {
            for x in 0..w {
                if (acc[base + y * w + x] as u32) * 6 < need {
                    continue;
                }
                let v = score_at(ri, x, y);
                if v < need {
                    continue;
                }
                let c = Circle { x: x as f32, y: y as f32, r };
                if !is_disc(luma, w, h, c) || !ring_all_round(luma, w, h, c) {
                    continue;
                }
                found.push((c, v as f32 / (2.0 * std::f32::consts::PI * r)));
            }
        }
    }
    // Non-maximum suppression: keep the best circle per neighbourhood.
    found.sort_by(|a, b| b.1.total_cmp(&a.1));
    let mut out: Vec<Circle> = Vec::new();
    for (c, _) in found {
        if out.iter().all(|o| ((o.x - c.x).powi(2) + (o.y - c.y).powi(2)).sqrt() > o.r.max(c.r)) {
            out.push(c);
        }
        if out.len() >= 60 {
            break;
        }
    }
    out
}

/// A real circle has its edge all the way round, with the inside on the same side (darker or
/// lighter) everywhere. Text, row edges and rounded rectangles fail at some angles.
fn ring_all_round(luma: &[f32], w: usize, h: usize, c: Circle) -> bool {
    let sample = |x: f32, y: f32| -> Option<f32> {
        let (xi, yi) = (x.round() as i32, y.round() as i32);
        (xi >= 0 && yi >= 0 && (xi as usize) < w && (yi as usize) < h).then(|| luma[yi as usize * w + xi as usize])
    };
    let (mut darker, mut lighter) = (0, 0);
    const N: usize = 24;
    for k in 0..N {
        let a = k as f32 / N as f32 * std::f32::consts::TAU;
        let (dx, dy) = (a.cos(), a.sin());
        let (Some(i), Some(o)) = (
            sample(c.x + dx * (c.r - 2.0), c.y + dy * (c.r - 2.0)),
            sample(c.x + dx * (c.r + 2.0), c.y + dy * (c.r + 2.0)),
        ) else {
            return false;
        };
        if i < o - 0.035 {
            darker += 1;
        } else if i > o + 0.035 {
            lighter += 1;
        }
    }
    darker.max(lighter) >= N - 5
}

/// Touch indicators are grey, so the inside of one is no more colourful than a grey wash allows.
fn is_grey(px: &[u8], w: usize, h: usize, c: Circle) -> bool {
    let (mut sat, mut n) = (0.0f32, 0);
    let reach = (c.r * 0.7) as i32;
    for dy in -reach..=reach {
        for dx in -reach..=reach {
            let (x, y) = (c.x as i32 + dx, c.y as i32 + dy);
            if x < 0 || y < 0 || x >= w as i32 || y >= h as i32 || dx * dx + dy * dy > reach * reach {
                continue;
            }
            let i = (y as usize * w + x as usize) * 4;
            let (a, b, d) = (px[i] as f32, px[i + 1] as f32, px[i + 2] as f32);
            sat += (a.max(b).max(d) - a.min(b).min(d)) / 255.0;
            n += 1;
        }
    }
    n > 0 && sat / (n as f32) < 0.12
}

/// A touch indicator is a translucent disc: inside is evenly shifted from what's just outside.
fn is_disc(luma: &[f32], w: usize, h: usize, c: Circle) -> bool {
    let (mut sin, mut nin, mut sout, mut nout) = (0.0f32, 0, 0.0f32, 0);
    let mut sq_in = 0.0f32;
    let r = c.r;
    let reach = (r * 1.5).ceil() as i32;
    for dy in -reach..=reach {
        for dx in -reach..=reach {
            let (x, y) = (c.x as i32 + dx, c.y as i32 + dy);
            if x < 0 || y < 0 || x >= w as i32 || y >= h as i32 {
                return false;
            }
            let d = ((dx * dx + dy * dy) as f32).sqrt();
            let l = luma[y as usize * w + x as usize];
            if d < r * 0.7 {
                sin += l;
                sq_in += l * l;
                nin += 1;
            } else if d > r * 1.2 && d < r * 1.5 {
                sout += l;
                nout += 1;
            }
        }
    }
    if nin == 0 || nout == 0 {
        return false;
    }
    let mean_in = sin / nin as f32;
    let var_in = sq_in / nin as f32 - mean_in * mean_in;
    (mean_in - sout / nout as f32).abs() > 0.05 && var_in < 0.05
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A white UI frame with a grey translucent dot at (cx, cy).
    fn frame(w: usize, h: usize, dot: Option<(f32, f32, f32)>) -> Vec<u8> {
        frame_dots(w, h, dot.as_slice())
    }

    /// A white UI frame with grey translucent dots at each (cx, cy, r).
    fn frame_dots(w: usize, h: usize, dots: &[(f32, f32, f32)]) -> Vec<u8> {
        let mut px = vec![245u8; w * h * 4];
        // Some UI lines, which should not be detected.
        for y in (20..h).step_by(37) {
            for x in 10..w - 10 {
                let i = (y * w + x) * 4;
                px[i..i + 3].copy_from_slice(&[60, 60, 60]);
            }
        }
        for &(cx, cy, r) in dots {
            for y in 0..h {
                for x in 0..w {
                    if ((x as f32 - cx).powi(2) + (y as f32 - cy).powi(2)).sqrt() <= r {
                        let i = (y * w + x) * 4;
                        for k in 0..3 {
                            px[i + k] = (px[i + k] as f32 * 0.5 + 128.0 * 0.5) as u8;
                        }
                    }
                }
            }
        }
        px
    }

    #[test]
    fn finds_a_tap_and_a_drag() {
        let (w, h) = (200usize, 430usize);
        let mut det = TouchDetector::new(w as u32, h as u32);
        for i in 0..60 {
            let t = i as f32 / 30.0;
            let dot = match i {
                5..=9 => Some((60.0, 100.0, 8.0)),               // tap
                30..=45 => Some((50.0 + (i - 30) as f32 * 6.0, 300.0, 8.0)), // drag right
                _ => None,
            };
            det.push_frame(t, &frame(w, h, dot));
        }
        let found = det.finish();
        assert_eq!(found.tracks.len(), 2, "{:?}", found.tracks.iter().map(|t| t.points.len()).collect::<Vec<_>>());
        let tap = &found.tracks[0];
        assert!((tap.points[0].x - 0.3).abs() < 0.02 && (tap.points[0].y - 100.0 / 430.0).abs() < 0.02);
        let drag = &found.tracks[1];
        assert!(drag.points.last().unwrap().x > drag.points[0].x + 0.3);
        assert!((found.radius * h as f32 - 8.0).abs() < 1.5);
    }

    #[test]
    fn ignores_a_circle_that_sits_still_then_slides_off_with_the_page() {
        // A UI dot on screen from the start (so never seen to appear) that the tracker follows for
        // a few frames as the page slides away. Found in the bundled sample: a decimal point, a tab
        // icon and a unit label came out as drags and were painted over.
        let (w, h) = (200usize, 430usize);
        let mut det = TouchDetector::new(w as u32, h as u32);
        for i in 0..240 {
            let dot = match i {
                0..=90 => Some((100.0, 200.0, 8.0)),
                91..=93 => Some((100.0 + (i - 90) as f32 * 16.0, 200.0, 8.0)),
                _ => None,
            };
            det.push_frame(i as f32 / 30.0, &frame(w, h, dot));
        }
        assert!(det.finish().tracks.is_empty());
    }

    #[test]
    fn ignores_a_burst_of_discs_but_keeps_a_pinch() {
        // Found 2026-12-18 on a Simulator take: confetti on a solved puzzle came out as nine taps
        // in one instant. Two fingers at once (a pinch) are still touches.
        let (w, h) = (200usize, 430usize);
        let mut det = TouchDetector::new(w as u32, h as u32);
        for i in 0..90 {
            let dots: Vec<(f32, f32, f32)> = match i {
                10..=12 => vec![(40.0, 80.0, 8.0), (100.0, 60.0, 8.0), (160.0, 90.0, 8.0), (70.0, 150.0, 8.0)],
                50..=58 => vec![(70.0, 300.0, 8.0), (130.0, 300.0, 8.0)],
                _ => vec![],
            };
            det.push_frame(i as f32 / 30.0, &frame_dots(w, h, &dots));
        }
        let found = det.finish();
        assert_eq!(found.tracks.len(), 2, "{:?}", found.tracks.iter().map(|t| t.points[0].t).collect::<Vec<_>>());
        assert!(found.tracks.iter().all(|t| t.points[0].t > 1.5));
    }

    #[test]
    fn ignores_a_circle_that_never_moves_or_leaves() {
        let (w, h) = (200usize, 430usize);
        let mut det = TouchDetector::new(w as u32, h as u32);
        for i in 0..240 {
            det.push_frame(i as f32 / 30.0, &frame(w, h, Some((100.0, 200.0, 8.0))));
        }
        assert!(det.finish().tracks.is_empty());
    }
}
