//! Camera moves placed on the timeline, layered over the motion preset. Each is a pure function
//! of time: it eases in, does its move, and eases back to the resting view.

use crate::motion::spring;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum MoveKind {
    /// Frames a rectangle of the screen, holds, and returns.
    ZoomToArea,
    /// Swings round the device from one side to the other.
    Orbit,
    /// Moves in closer, holds, and returns.
    PushIn,
    /// Backs away, holds, and returns.
    PullBack,
    /// Looks down from above the device's top and travels to below its bottom.
    Sweep,
    /// The user's own move: camera keyframes with easing between them.
    Keyframes,
}

/// How a keyframe eases into the next one.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Ease {
    Linear,
    /// CSS `ease`.
    Ease,
    EaseIn,
    EaseOut,
    EaseInOut,
    /// Springs into the next keyframe with a little overshoot.
    Spring,
    /// A curve through the neighbouring keyframes, so speed carries smoothly across keyframes
    /// (Catmull-Rom; it starts and ends at rest at the first and last keyframe).
    Smooth,
    /// A cubic bezier like CSS `cubic-bezier(x1, y1, x2, y2)`.
    Bezier([f32; 4]),
}

/// A camera pose at a moment (output seconds).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CameraKey {
    pub t: f64,
    /// Orbit angles and roll, radians.
    pub yaw: f32,
    pub pitch: f32,
    pub roll: f32,
    /// 1 = resting distance; 2 = twice as close.
    pub zoom: f32,
    /// Where the camera looks, offset from the device's centre in device heights (x right, y down).
    pub pan: [f32; 2],
    /// Focal length in mm (50 = neutral). Changes perspective, not framing: a longer lens backs
    /// the camera away so the device stays the same size and looks flatter.
    pub lens: f32,
    /// Moves the lens-blur focus, in device heights (+ further away), on top of the style's.
    pub focus: f32,
    /// Adds lens blur (0..1) on top of the style's: pull focus or soften a shot during a move.
    pub blur: f32,
    /// Easing into the next keyframe.
    pub ease: Ease,
    /// Which values this keyframe sets, a bit each in `channels` order (yaw, pitch, roll, zoom,
    /// pan x, pan y, lens, focus, blur). A value it doesn't set passes through it, on its way
    /// between the keyframes either side that do set it: so one value can hold or travel on its
    /// own timing while the others move.
    pub mask: u16,
}

/// Every value keyed: a keyframe that is a whole pose.
pub const ALL_CHANNELS: u16 = 0x1FF;
const CHANNELS: usize = 9;

impl CameraKey {
    fn rest(t: f64) -> Self {
        CameraKey { t, yaw: 0.0, pitch: 0.0, roll: 0.0, zoom: 1.0, pan: [0.0, 0.0], lens: 50.0, focus: 0.0, blur: 0.0, ease: Ease::EaseInOut, mask: ALL_CHANNELS }
    }

    /// The values as they interpolate: zoom and lens in log space (1x -> 2x -> 4x feels even).
    fn channels(&self) -> [f32; CHANNELS] {
        [self.yaw, self.pitch, self.roll, self.zoom.max(0.05).ln(), self.pan[0], self.pan[1], self.lens.max(1.0).ln(), self.focus, self.blur]
    }

    fn from_channels(t: f64, v: [f32; CHANNELS], ease: Ease) -> Self {
        CameraKey { t, yaw: v[0], pitch: v[1], roll: v[2], zoom: v[3].exp(), pan: [v[4], v[5]], lens: v[6].exp(), focus: v[7], blur: v[8], ease, mask: ALL_CHANNELS }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct CameraMove {
    pub kind: MoveKind,
    /// Output seconds.
    pub start: f64,
    pub end: f64,
    /// 0..1, how strong.
    pub amount: f32,
    /// ZoomToArea: the rectangle on the screen, 0..1 (x right, y down).
    pub rect: [f32; 4],
    /// Keyframes: the poses, in time order.
    pub keys: Vec<CameraKey>,
    /// Keyframes: stay on the last pose after the move (until the next keyframe move starts)
    /// instead of easing back to the resting view.
    pub hold: bool,
    /// Keyframes: seconds to blend from the resting view into the first keyframe (ending on it)
    /// and from the last keyframe back to rest (or out of a hold into the next move).
    pub blend: f64,
    /// Keyframes: seconds for the way back to rest after the last keyframe, when it differs from
    /// the way in (None: `blend` both ways).
    pub blend_out: Option<f64>,
}

/// The combined effect of the moves active at one moment.
#[derive(Clone, Copy, Debug, PartialEq, Default)]
pub struct CameraOffset {
    /// Zoom towards a screen rectangle: (weight 0..1, [x, y, w, h]).
    pub area: Option<(f32, [f32; 4])>,
    /// Multiplies the camera distance.
    pub dist_scale: f32,
    /// Orbit angles in radians.
    pub yaw: f32,
    pub pitch: f32,
    /// Camera roll, radians.
    pub roll: f32,
    /// Where the camera looks, in device heights from the device's centre (x right, y down).
    pub pan: [f32; 2],
    /// Lens relative to neutral (focal / 50): narrows the view and backs the camera away.
    pub lens: f32,
    /// Added to the style's focus offset (device heights) and lens blur.
    pub focus: f32,
    pub blur: f32,
}

const EASE: f64 = 0.6;

/// 0 before and after a move, 1 in its middle, springing in and easing out.
fn envelope(t: f64, start: f64, end: f64) -> f64 {
    let into = spring(t - start, 2.0 * PI * 0.9, 0.9);
    let out = spring(t - (end - EASE), 2.0 * PI * 1.1, 1.0);
    (into * (1.0 - out)).clamp(0.0, 1.0)
}

fn smooth(p: f64) -> f64 {
    let p = p.clamp(0.0, 1.0);
    p * p * (3.0 - 2.0 * p)
}

/// Default seconds a keyframe move takes to blend in from and back out to the resting view.
pub const DEFAULT_BLEND: f64 = 0.8;

/// 0..1 progress through an eased segment.
fn eased(ease: Ease, u: f64, seconds: f64) -> f64 {
    let u = u.clamp(0.0, 1.0);
    let bez = |c: [f32; 4]| cubic_bezier(c, u);
    match ease {
        Ease::Linear => u,
        Ease::Ease => bez([0.25, 0.1, 0.25, 1.0]),
        Ease::EaseIn => bez([0.42, 0.0, 1.0, 1.0]),
        Ease::EaseOut => bez([0.0, 0.0, 0.58, 1.0]),
        Ease::EaseInOut => bez([0.42, 0.0, 0.58, 1.0]),
        Ease::Bezier(c) => bez(c),
        // Smooth isn't a time remap: keyframe_pose handles it with the neighbouring keyframes.
        Ease::Smooth => u,
        Ease::Spring => {
            // Settles within the segment however long it is, overshooting a little.
            let omega = 2.0 * PI * (1.6 / seconds.max(0.2));
            if u >= 1.0 { 1.0 } else { spring(u * seconds, omega, 0.6) }
        }
    }
}

/// CSS-style cubic bezier from (0,0) to (1,1): y at x = `x`.
fn cubic_bezier(c: [f32; 4], x: f64) -> f64 {
    let (x1, y1, x2, y2) = (c[0] as f64, c[1] as f64, c[2] as f64, c[3] as f64);
    let bx = |s: f64| 3.0 * (1.0 - s) * (1.0 - s) * s * x1 + 3.0 * (1.0 - s) * s * s * x2 + s * s * s;
    let by = |s: f64| 3.0 * (1.0 - s) * (1.0 - s) * s * y1 + 3.0 * (1.0 - s) * s * s * y2 + s * s * s;
    // Bisection is plenty here: monotonic in s for x1, x2 in 0..1.
    let (mut lo, mut hi) = (0.0, 1.0);
    for _ in 0..40 {
        let mid = 0.5 * (lo + hi);
        if bx(mid) < x { lo = mid } else { hi = mid }
    }
    by(0.5 * (lo + hi))
}

fn lerp_key(a: &CameraKey, b: &CameraKey, e: f64) -> CameraKey {
    let l = |x: f32, y: f32| x + (y - x) * e as f32;
    CameraKey {
        t: a.t,
        yaw: l(a.yaw, b.yaw),
        pitch: l(a.pitch, b.pitch),
        roll: l(a.roll, b.roll),
        // Zoom feels even in log space (1x -> 2x -> 4x).
        zoom: (a.zoom.max(0.05).ln() + (b.zoom.max(0.05).ln() - a.zoom.max(0.05).ln()) * e as f32).exp(),
        pan: [l(a.pan[0], b.pan[0]), l(a.pan[1], b.pan[1])],
        lens: (a.lens.max(1.0).ln() + (b.lens.max(1.0).ln() - a.lens.max(1.0).ln()) * e as f32).exp(),
        focus: l(a.focus, b.focus),
        blur: l(a.blur, b.blur),
        ease: a.ease,
        mask: ALL_CHANNELS,
    }
}

/// A keyframe move's pose at `t`, or None where it rests. A holding move lets go at `until`,
/// blending out over `release` seconds while the next move blends in (offsets add, so the two
/// halves cross-fade into one blend).
fn keyframe_pose(m: &CameraMove, t: f64, until: f64, release: f64) -> Option<CameraKey> {
    let keys = &m.keys;
    let (first, last) = (keys.first()?, keys.last()?);
    // Keyframes that each set only some values: every value runs between its own keyframes.
    let partial = keys.iter().any(|k| k.mask & ALL_CHANNELS != ALL_CHANNELS);
    let (first_pose, last_pose);
    let (first, last) = if partial {
        first_pose = pose_by_channel(keys, first.t);
        last_pose = pose_by_channel(keys, last.t);
        (&first_pose, &last_pose)
    } else {
        (first, last)
    };
    let blend = m.blend.max(0.0);
    if t < first.t {
        if blend < 1e-3 || t < first.t - blend {
            return None;
        }
        let u = (t - (first.t - blend)) / blend;
        return Some(lerp_key(&CameraKey::rest(t), first, eased(Ease::EaseInOut, u, blend)));
    }
    if t >= last.t {
        if m.hold {
            if t >= until {
                return None;
            }
            let from = (until - release).max(last.t);
            if t < from || until - from < 1e-3 {
                return Some(*last);
            }
            let u = (t - from) / (until - from);
            return Some(lerp_key(last, &CameraKey::rest(t), eased(Ease::EaseInOut, u, until - from)));
        }
        let blend = m.blend_out.map_or(blend, |b| b.max(0.0));
        if blend < 1e-3 {
            return None;
        }
        let u = (t - last.t) / blend;
        if u >= 1.0 {
            return None;
        }
        return Some(lerp_key(last, &CameraKey::rest(t), eased(Ease::EaseInOut, u, blend)));
    }
    if partial {
        return Some(pose_by_channel(keys, t));
    }
    let i = keys.windows(2).position(|w| t >= w[0].t && t < w[1].t)?;
    let (a, b) = (&keys[i], &keys[i + 1]);
    let span = (b.t - a.t).max(1e-6);
    // A cut: the framing changes at `b.t` in one step. Played as a move, a frame landing inside it
    // shows a pose halfway between the two shots.
    if span <= CUT_SPAN {
        return Some(if a.ease == Ease::Smooth { smooth_between(keys, i, 0.0) } else { *a });
    }
    if a.ease == Ease::Smooth {
        return Some(smooth_between(keys, i, (t - a.t) / span));
    }
    Some(lerp_key(a, b, eased(a.ease, (t - a.t) / span, span)))
}

/// The pose at `t` (between the first and last keyframe) when keyframes set only some values:
/// each value is read from the keyframes that set it, eased by the one it leaves. A value no
/// keyframe sets stays at rest; before its first keyframe and after its last it holds theirs.
fn pose_by_channel(keys: &[CameraKey], t: f64) -> CameraKey {
    let rest = CameraKey::rest(t).channels();
    let mut v = rest;
    for (c, out) in v.iter_mut().enumerate() {
        let set: Vec<(f64, f32, Ease)> =
            keys.iter().filter(|k| k.mask & (1 << c) != 0).map(|k| (k.t, k.channels()[c], k.ease)).collect();
        *out = channel_at(&set, t).unwrap_or(rest[c]);
    }
    CameraKey::from_channels(t, v, Ease::Linear)
}

/// One value at `t` from its own keyframes (time, value, easing into the next), the way
/// `keyframe_pose` reads a whole pose: cuts, Smooth through the neighbours, or eased.
fn channel_at(set: &[(f64, f32, Ease)], t: f64) -> Option<f32> {
    let (first, last) = (set.first()?, set.last()?);
    if t <= first.0 {
        return Some(first.1);
    }
    if t >= last.0 {
        return Some(last.1);
    }
    let i = set.windows(2).position(|w| t >= w[0].0 && t < w[1].0)?;
    let (a, b) = (set[i], set[i + 1]);
    let span = (b.0 - a.0).max(1e-6);
    if span <= CUT_SPAN {
        return Some(a.1);
    }
    let u = (t - a.0) / span;
    if a.2 != Ease::Smooth {
        return Some(a.1 + (b.1 - a.1) * eased(a.2, u, span) as f32);
    }
    let slope = |j: usize| -> f32 {
        if j == 0 || j + 1 >= set.len() {
            return 0.0;
        }
        let (p, here, n) = (set[j - 1].1, set[j].1, set[j + 1].1);
        if (here - p).abs() < 1e-5 || (n - here).abs() < 1e-5 {
            return 0.0;
        }
        (n - p) / (set[j + 1].0 - set[j - 1].0).max(1e-6) as f32
    };
    let (span, u) = (span as f32, u as f32);
    let (u2, u3) = (u * u, u * u * u);
    Some((2.0 * u3 - 3.0 * u2 + 1.0) * a.1 + (u3 - 2.0 * u2 + u) * span * slope(i) + (-2.0 * u3 + 3.0 * u2) * b.1 + (u3 - u2) * span * slope(i + 1))
}

/// Cubic Hermite between keys `i` and `i + 1` with Catmull-Rom slopes from the neighbours
/// (zero at the first and last keyframe), so motion carries through keyframes without corners.
/// Where a value is the same at two keyframes in a row it holds still between them: its slope is
/// zero at both, or the curve would swing past and back (a hold before a move drifted the wrong
/// way first).
fn smooth_between(keys: &[CameraKey], i: usize, u: f64) -> CameraKey {
    let ch = |k: &CameraKey| k.channels();
    let slope = |j: usize| -> [f32; 9] {
        if j == 0 || j + 1 >= keys.len() {
            return [0.0; 9];
        }
        let (p, here, n) = (ch(&keys[j - 1]), ch(&keys[j]), ch(&keys[j + 1]));
        let dt = (keys[j + 1].t - keys[j - 1].t).max(1e-6) as f32;
        let held = |c: usize| (here[c] - p[c]).abs() < 1e-5 || (n[c] - here[c]).abs() < 1e-5;
        std::array::from_fn(|c| if held(c) { 0.0 } else { (n[c] - p[c]) / dt })
    };
    let (a, b) = (&keys[i], &keys[i + 1]);
    let span = (b.t - a.t).max(1e-6) as f32;
    let (pa, pb, ma, mb) = (ch(a), ch(b), slope(i), slope(i + 1));
    let u = u.clamp(0.0, 1.0) as f32;
    let (u2, u3) = (u * u, u * u * u);
    let (h00, h10, h01, h11) = (2.0 * u3 - 3.0 * u2 + 1.0, u3 - 2.0 * u2 + u, -2.0 * u3 + 3.0 * u2, u3 - u2);
    let v: [f32; 9] = std::array::from_fn(|c| h00 * pa[c] + h10 * span * ma[c] + h01 * pb[c] + h11 * span * mb[c]);
    CameraKey::from_channels(a.t, v, a.ease)
}

/// Keyframes this close together are a cut, not a move (a frame at 60 fps, with room to spare).
pub const CUT_SPAN: f64 = 1.5 / 60.0;

/// Whether a keyframe cut in `moves` happens in `(t0, t1]`: motion blur over that stretch would
/// average the two shots into a stack of ghost copies. Covers both tight keyframe pairs inside one
/// move and zero-blend adjacent editorial shots.
pub fn cut_between(moves: &[CameraMove], t0: f64, t1: f64) -> bool {
    moves.iter().filter(|m| m.kind == MoveKind::Keyframes).any(|m| {
        let inner = m.keys.windows(2).any(|w| w[1].t - w[0].t <= CUT_SPAN && w[1].t > t0 && w[1].t <= t1);
        let first_t = m.keys.first().map_or(m.start, |k| k.t);
        let edge_in = m.blend <= CUT_SPAN && first_t > t0 && first_t <= t1 && first_t > 1e-4;
        inner || edge_in
    })
}

pub fn offset_at(moves: &[CameraMove], t: f64) -> CameraOffset {
    let mut o = CameraOffset { dist_scale: 1.0, lens: 1.0, ..Default::default() };
    for m in moves.iter().filter(|m| m.kind == MoveKind::Keyframes) {
        let first = m.keys.first().map_or(m.start, |k| k.t);
        // A held pose lasts until the next keyframe move begins, and blends out as it blends in.
        let (until, release) = moves
            .iter()
            .filter(|n| n.kind == MoveKind::Keyframes)
            .filter_map(|n| n.keys.first().map(|k| (k.t, n.blend.max(0.0))))
            .filter(|&(s, _)| s > first + 1e-6)
            .fold((f64::INFINITY, 0.0), |a, b| if b.0 < a.0 { b } else { a });
        if let Some(p) = keyframe_pose(m, t, until, release) {
            o.yaw += p.yaw;
            o.pitch += p.pitch;
            o.roll += p.roll;
            o.dist_scale /= p.zoom.max(0.05);
            o.pan[0] += p.pan[0];
            o.pan[1] += p.pan[1];
            o.lens *= p.lens.max(1.0) / 50.0;
            o.focus += p.focus;
            o.blur += p.blur;
        }
    }
    // Close-ups in a row (each starting within `CHAIN_GAP` of the last one's end) are one move:
    // the camera stays in, travelling from area to area, rather than easing back out to wide
    // and in again between them. Further apart, it returns to wide in between, a breather.
    if let Some((k, rect)) = chained_area(moves, t) {
        o.area = Some((k, rect));
    }
    for m in moves.iter().filter(|m| m.kind != MoveKind::Keyframes && m.kind != MoveKind::ZoomToArea) {
        if t < m.start - 0.01 || t > m.end + 1.5 || m.end <= m.start {
            continue;
        }
        let k = envelope(t, m.start, m.end);
        if k <= 1e-4 {
            continue;
        }
        let a = m.amount.clamp(0.0, 1.0) as f64;
        let p = smooth((t - m.start) / (m.end - m.start));
        match m.kind {
            MoveKind::ZoomToArea => {
                if o.area.is_none_or(|(w, _)| (k as f32) > w) {
                    o.area = Some((k as f32, m.rect));
                }
            }
            MoveKind::Orbit => {
                let swing = (0.12 + 0.5 * a) * (p * 2.0 - 1.0);
                o.yaw += (swing * k) as f32;
            }
            MoveKind::PushIn => o.dist_scale *= (1.0 - (0.15 + 0.35 * a) * k) as f32,
            MoveKind::PullBack => o.dist_scale *= (1.0 + (0.1 + 0.35 * a) * k) as f32,
            MoveKind::Sweep => {
                let tilt = (0.15 + 0.35 * a) * (1.0 - 2.0 * p);
                o.pitch += (tilt * k) as f32;
                o.dist_scale *= (1.0 - 0.2 * a * k) as f32;
            }
            MoveKind::Keyframes => {}
        }
    }
    o
}

/// Seconds between one close-up's end and the next one's start within which they're one chain.
const CHAIN_GAP: f64 = 1.0;
/// How long the framing takes to travel from one close-up's area to the next in a chain.
const CHAIN_TRAVEL: f64 = 0.6;

/// The screen area the camera frames at `t` and how far it's in (0..1), from the zoom-to-area
/// moves: each chain of close-ups eases in at its first start and out at its last end, and in
/// between travels from area to area around each hand-over.
fn chained_area(moves: &[CameraMove], t: f64) -> Option<(f32, [f32; 4])> {
    let mut zooms: Vec<&CameraMove> = moves.iter().filter(|m| m.kind == MoveKind::ZoomToArea && m.end > m.start).collect();
    zooms.sort_by(|a, b| a.start.total_cmp(&b.start));
    let mut best: Option<(f32, [f32; 4])> = None;
    let mut i = 0;
    while i < zooms.len() {
        let mut j = i;
        while j + 1 < zooms.len() && zooms[j + 1].start <= zooms[j].end + CHAIN_GAP {
            j += 1;
        }
        let chain = &zooms[i..=j];
        let (start, end) = (chain[0].start, chain.iter().map(|z| z.end).fold(f64::MIN, f64::max));
        i = j + 1;
        if t < start - 0.01 || t > end + 1.5 {
            continue;
        }
        let k = envelope(t, start, end) as f32;
        if k <= 1e-4 {
            continue;
        }
        // The area: the current close-up's, moving to the next's over CHAIN_TRAVEL seconds
        // centred on the hand-over (midway between one's end and the next's start).
        let mut rect = chain[0].rect;
        for w in chain.windows(2) {
            let hand = (w[0].end.min(w[1].start) + w[1].start) / 2.0;
            let u = smooth((t - (hand - CHAIN_TRAVEL / 2.0)) / CHAIN_TRAVEL) as f32;
            if u <= 0.0 {
                break;
            }
            rect = std::array::from_fn(|c| rect[c] + (w[1].rect[c] - rect[c]) * u);
        }
        if best.is_none_or(|(w, _)| k > w) {
            best = Some((k, rect));
        }
    }
    best
}

/// A device pose sample for `fit_keys`: turn, tilt, roll (radians, as a device move reads them),
/// offset in device heights (x right, y down) and depth as a lens (50 * e^z).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PoseSample {
    pub t: f64,
    pub yaw: f32,
    pub pitch: f32,
    pub roll: f32,
    pub pan: [f32; 2],
    pub lens: f32,
}

/// Turns sampled poses into as few Smooth keyframes as keep the move within about a degree
/// (and 1% of a device height) of the samples: keys are added one at a time where the
/// keyframed move strays furthest, up to `max_keys`. The move holds its last pose.
pub fn fit_keys(samples: &[PoseSample], max_keys: usize) -> CameraMove {
    let key = |s: &PoseSample| CameraKey {
        t: s.t, yaw: s.yaw, pitch: s.pitch, roll: s.roll, zoom: 1.0, pan: s.pan, lens: s.lens,
        focus: 0.0, blur: 0.0, ease: Ease::Smooth, mask: ALL_CHANNELS,
    };
    let (start, end) = (samples.first().map_or(0.0, |s| s.t), samples.last().map_or(0.0, |s| s.t));
    let mut m = CameraMove {
        kind: MoveKind::Keyframes, start, end, amount: 0.5, rect: [0.0; 4],
        keys: vec![], hold: true, blend: 0.0, blend_out: None,
    };
    if samples.is_empty() {
        return m;
    }
    // Error in "degrees": angles as degrees, offsets and depth as if 1% of a device height were 1.
    let err = |s: &PoseSample, o: &CameraOffset| -> f32 {
        let deg = |a: f32, b: f32| (a - b).abs().to_degrees();
        let z = (s.lens / 50.0).max(1e-3).ln() - o.lens.max(1e-3).ln();
        deg(s.yaw, o.yaw)
            .max(deg(s.pitch, o.pitch))
            .max(deg(s.roll, o.roll))
            .max((s.pan[0] - o.pan[0]).abs() * 100.0)
            .max((s.pan[1] - o.pan[1]).abs() * 100.0)
            .max(z.abs() * 100.0)
    };
    let mut picked = vec![0, samples.len() - 1];
    picked.dedup();
    loop {
        m.keys = picked.iter().map(|&i| key(&samples[i])).collect();
        if picked.len() >= max_keys {
            break;
        }
        let one = std::slice::from_ref(&m);
        let (worst, e) = samples
            .iter()
            .enumerate()
            .map(|(i, s)| (i, err(s, &offset_at(one, s.t))))
            .fold((0, 0.0f32), |a, b| if b.1 > a.1 { b } else { a });
        if e < 1.0 || picked.contains(&worst) {
            break;
        }
        picked.push(worst);
        picked.sort_unstable();
    }
    m
}

/// A sample in `fit_keys`' error units, in the form keyframes blend linearly: angles in degrees,
/// offsets and depth with 1% of a device height as 1.
fn fit_units(s: &PoseSample) -> [f32; 6] {
    [
        s.yaw.to_degrees(), s.pitch.to_degrees(), s.roll.to_degrees(),
        s.pan[0] * 100.0, s.pan[1] * 100.0, (s.lens / 50.0).max(1e-3).ln() * 100.0,
    ]
}

/// Control-point x values tried for a fitted easing curve, and the progress points its shape is tabled at.
const CURVE_XS: usize = 9;
const CURVE_US: usize = 65;

/// For every pair of control-point x values and every tabled progress u: the bezier parameter
/// there. With it the curve's height is linear in the two y values, so they can be solved for.
fn curve_table() -> &'static Vec<[f32; CURVE_US]> {
    static TABLE: std::sync::OnceLock<Vec<[f32; CURVE_US]>> = std::sync::OnceLock::new();
    TABLE.get_or_init(|| {
        let mut rows = Vec::with_capacity(CURVE_XS * CURVE_XS);
        for a in 0..CURVE_XS {
            for b in 0..CURVE_XS {
                let (x1, x2) = (a as f64 / (CURVE_XS - 1) as f64, b as f64 / (CURVE_XS - 1) as f64);
                rows.push(std::array::from_fn(|n| {
                    let x = n as f64 / (CURVE_US - 1) as f64;
                    let bx = |s: f64| 3.0 * (1.0 - s) * (1.0 - s) * s * x1 + 3.0 * (1.0 - s) * s * s * x2 + s * s * s;
                    let (mut lo, mut hi) = (0.0, 1.0);
                    for _ in 0..30 {
                        let mid = 0.5 * (lo + hi);
                        if bx(mid) < x { lo = mid } else { hi = mid }
                    }
                    (0.5 * (lo + hi)) as f32
                }));
            }
        }
        rows
    })
}

/// The easing curve that best carries samples `i..=j` from the first pose straight to the last,
/// and how far off the worst sample is (`fit_keys`' units). Heights stay within what the curve
/// editor shows (-0.5...1.5), so an overshoot fits but the result is still editable.
fn fit_stretch(units: &[[f32; 6]], times: &[f64], i: usize, j: usize) -> ([f32; 4], f32) {
    let linear = [0.0, 0.0, 1.0, 1.0];
    if j <= i + 1 {
        return (linear, 0.0);
    }
    let (a, b) = (units[i], units[j]);
    let d: [f32; 6] = std::array::from_fn(|c| b[c] - a[c]);
    let travel: f32 = d.iter().map(|v| v * v).sum();
    let off = |k: usize, e: f32| (0..6).map(|c| (a[c] + d[c] * e - units[k][c]).abs()).fold(0.0f32, f32::max);
    if travel < 1e-6 {
        return (linear, (i + 1..j).map(|k| off(k, 0.0)).fold(0.0, f32::max));
    }
    let span = (times[j] - times[i]).max(1e-9);
    // A spread of the samples between the ends: where each is, and the progress that suits it best.
    let step = ((j - i) / 32).max(1);
    let inner: Vec<(usize, f32, f32)> = (i + 1..j)
        .step_by(step)
        .map(|k| {
            let want: f32 = (0..6).map(|c| d[c] * (units[k][c] - a[c])).sum::<f32>() / travel;
            (k, ((times[k] - times[i]) / span) as f32, want)
        })
        .collect();
    let table = curve_table();
    let mut best = (linear, f32::INFINITY);
    for (n, row) in table.iter().enumerate() {
        let (x1, x2) = ((n / CURVE_XS) as f32 / (CURVE_XS - 1) as f32, (n % CURVE_XS) as f32 / (CURVE_XS - 1) as f32);
        let terms: Vec<(usize, f32, f32, f32, f32)> = inner
            .iter()
            .map(|&(k, x, want)| {
                let at = x * (CURVE_US - 1) as f32;
                let lo = (at.floor() as usize).min(CURVE_US - 2);
                let s = row[lo] + (row[lo + 1] - row[lo]) * (at - lo as f32);
                (k, 3.0 * (1.0 - s) * (1.0 - s) * s, 3.0 * (1.0 - s) * s * s, s * s * s, want)
            })
            .collect();
        // Least squares for the two heights.
        let (mut aa, mut ab, mut bb, mut ra, mut rb) = (0.0f32, 0.0f32, 0.0f32, 0.0f32, 0.0f32);
        for &(_, p, q, r, want) in &terms {
            aa += p * p;
            ab += p * q;
            bb += q * q;
            ra += p * (want - r);
            rb += q * (want - r);
        }
        let det = aa * bb - ab * ab;
        let (y1, y2) = if det.abs() < 1e-9 { (x1, x2) } else { ((ra * bb - rb * ab) / det, (rb * aa - ra * ab) / det) };
        let (y1, y2) = (y1.clamp(-0.5, 1.5), y2.clamp(-0.5, 1.5));
        let worst = terms.iter().map(|&(k, p, q, r, _)| off(k, p * y1 + q * y2 + r)).fold(0.0f32, f32::max);
        if worst < best.1 {
            best = ([x1, y1, x2, y2], worst);
        }
    }
    // Judge the winner on every sample, with the curve as the move will play it.
    let curve = best.0;
    let worst = (i + 1..j)
        .map(|k| off(k, cubic_bezier(curve, (times[k] - times[i]) / span) as f32))
        .fold(0.0f32, f32::max);
    (curve, worst)
}

/// Like `fit_keys`, to the same closeness, but every stretch between two keyframes gets an
/// easing curve of its own (a Custom ease), and each stretch runs as far as one curve can carry
/// it. An ease-out slide is then two keyframes, not a row of Smooth ones. None if it would
/// take more than `max_keys`.
pub fn fit_keys_curved(samples: &[PoseSample], max_keys: usize) -> Option<CameraMove> {
    let (first, last) = (samples.first()?, samples.last()?);
    let units: Vec<[f32; 6]> = samples.iter().map(fit_units).collect();
    let times: Vec<f64> = samples.iter().map(|s| s.t).collect();
    let key = |s: &PoseSample, ease: Ease| CameraKey {
        t: s.t, yaw: s.yaw, pitch: s.pitch, roll: s.roll, zoom: 1.0, pan: s.pan, lens: s.lens,
        focus: 0.0, blur: 0.0, ease, mask: ALL_CHANNELS,
    };
    let fits = |i: usize, j: usize| -> Option<[f32; 4]> {
        let (curve, worst) = fit_stretch(&units, &times, i, j);
        (worst < 1.0).then_some(curve)
    };
    let end = samples.len() - 1;
    let mut keys = Vec::new();
    let mut i = 0;
    while i < end {
        // The furthest sample one curve reaches from here: stride out, then close in.
        let (mut reach, mut curve) = (i + 1, [0.0, 0.0, 1.0, 1.0]);
        let (mut stride, mut limit) = (1, None);
        while reach < end {
            let j = (reach + stride).min(end);
            match fits(i, j) {
                Some(c) => {
                    (reach, curve) = (j, c);
                    stride *= 2;
                }
                None => {
                    limit = Some(j);
                    break;
                }
            }
        }
        if let Some(mut limit) = limit {
            while limit - reach > 1 {
                let mid = (reach + limit) / 2;
                match fits(i, mid) {
                    Some(c) => (reach, curve) = (mid, c),
                    None => limit = mid,
                }
            }
        }
        keys.push(key(&samples[i], Ease::Bezier(curve)));
        if keys.len() >= max_keys {
            return None;
        }
        i = reach;
    }
    keys.push(key(last, Ease::Smooth));
    Some(CameraMove {
        kind: MoveKind::Keyframes, start: first.t, end: last.t, amount: 0.5, rect: [0.0; 4],
        keys, hold: true, blend: 0.0, blend_out: None,
    })
}

/// Sampled poses as the fewest keyframes: `fit_keys_curved` when it needs fewer than the
/// Smooth keyframes of `fit_keys`.
pub fn fit_keys_fewest(samples: &[PoseSample], max_keys: usize) -> CameraMove {
    let smooth = fit_keys(samples, max_keys);
    match fit_keys_curved(samples, max_keys) {
        Some(curved) if curved.keys.len() >= 2 && curved.keys.len() < smooth.keys.len() => curved,
        _ => smooth,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mv(kind: MoveKind) -> CameraMove {
        CameraMove { kind, start: 2.0, end: 6.0, amount: 0.5, rect: [0.1, 0.1, 0.4, 0.3], keys: vec![], hold: false, blend: DEFAULT_BLEND, blend_out: None }
    }

    fn key(t: f64, yaw: f32, zoom: f32, ease: Ease) -> CameraKey {
        CameraKey { t, yaw, pitch: 0.0, roll: 0.0, zoom, pan: [0.0, 0.0], lens: 50.0, focus: 0.0, blur: 0.0, ease, mask: ALL_CHANNELS }
    }

    #[test]
    fn the_way_out_can_take_longer_than_the_way_in() {
        let mut m = mv(MoveKind::Keyframes);
        m.keys = vec![key(2.0, 0.4, 1.0, Ease::Linear), key(4.0, 0.4, 1.0, Ease::Linear)];
        m.blend = 0.5;
        m.blend_out = Some(2.0);
        let at = |t| offset_at(std::slice::from_ref(&m), t).yaw;
        assert_eq!(at(1.4), 0.0);
        assert!((at(5.0) - 0.2).abs() < 1e-3, "half way out after a second: {}", at(5.0));
        assert_eq!(at(6.1), 0.0);
    }

    #[test]
    fn a_value_passes_through_keyframes_that_dont_set_it() {
        // Yaw is keyed at 2 and 6 only; zoom at 2, 4 and 6. The keyframe at 4 leaves yaw alone.
        let mut m = mv(MoveKind::Keyframes);
        let mut mid = key(4.0, 9.0, 3.0, Ease::Linear);
        mid.mask = 1 << 3;
        m.keys = vec![key(2.0, 0.0, 1.0, Ease::Linear), mid, key(6.0, 0.4, 1.0, Ease::Linear)];
        let at = |t| offset_at(std::slice::from_ref(&m), t);
        assert!((at(4.0).yaw - 0.2).abs() < 1e-4, "yaw {}", at(4.0).yaw);
        assert!((at(3.0).yaw - 0.1).abs() < 1e-4);
        assert!((at(4.0).dist_scale - 1.0 / 3.0).abs() < 1e-4);
        // With every keyframe whole, nothing changes.
        m.keys[1].mask = ALL_CHANNELS;
        assert!((offset_at(std::slice::from_ref(&m), 4.0).yaw - 9.0).abs() < 1e-4);
    }

    #[test]
    fn a_value_first_set_later_holds_that_from_the_start() {
        let mut m = mv(MoveKind::Keyframes);
        let mut a = key(2.0, 0.0, 1.0, Ease::Smooth);
        a.mask = ALL_CHANNELS & !1;
        let b = key(4.0, 0.3, 2.0, Ease::Smooth);
        m.keys = vec![a, b];
        m.blend = 0.0;
        let at = |t| offset_at(std::slice::from_ref(&m), t);
        assert!((at(2.0).yaw - 0.3).abs() < 1e-4 && (at(3.0).yaw - 0.3).abs() < 1e-4);
        assert!((at(2.0).dist_scale - 1.0).abs() < 1e-4);
    }

    #[test]
    fn an_eased_slide_bakes_to_two_keyframes() {
        // Two seconds of ease-out across and down: Smooth keyframes need a row of them, one curve doesn't.
        let samples: Vec<PoseSample> = (0..=120)
            .map(|i| {
                let e = cubic_bezier([0.0, 0.0, 0.58, 1.0], i as f64 / 120.0) as f32;
                PoseSample { t: i as f64 / 60.0, yaw: 0.6 * e, pitch: 0.0, roll: 0.0, pan: [0.5 * e, -0.2 * e], lens: 50.0 }
            })
            .collect();
        let smooth = fit_keys(&samples, 30);
        let fewest = fit_keys_fewest(&samples, 30);
        assert!(smooth.keys.len() > 2, "smooth: {} keys", smooth.keys.len());
        assert_eq!(fewest.keys.len(), 2);
        assert!(matches!(fewest.keys[0].ease, Ease::Bezier(_)));
        for s in &samples {
            let o = offset_at(std::slice::from_ref(&fewest), s.t);
            assert!((o.yaw - s.yaw).abs().to_degrees() < 1.0 && (o.pan[0] - s.pan[0]).abs() < 0.01, "at {}", s.t);
        }
    }

    #[test]
    fn keyframes_interpolate_ease_back_and_hold() {
        let mut m = mv(MoveKind::Keyframes);
        m.keys = vec![key(2.0, 0.0, 1.0, Ease::Linear), key(4.0, 0.4, 2.0, Ease::Linear)];
        let at = |m: &CameraMove, t| offset_at(std::slice::from_ref(m), t);
        assert_eq!(at(&m, 1.0).yaw, 0.0);
        assert!((at(&m, 3.0).yaw - 0.2).abs() < 1e-4, "linear halfway");
        assert!((at(&m, 3.0).dist_scale - 1.0 / 2f32.sqrt()).abs() < 1e-3, "zoom halfway in log space");
        assert!((at(&m, 4.0).yaw - 0.4).abs() < 1e-4);
        assert!(at(&m, 4.4).yaw > 0.0 && at(&m, 4.4).yaw < 0.4, "easing back");
        assert_eq!(at(&m, 5.0).yaw, 0.0, "back at rest");
        m.hold = true;
        assert!((at(&m, 9.0).yaw - 0.4).abs() < 1e-4, "held");
        let mut next = mv(MoveKind::Keyframes);
        next.keys = vec![key(10.0, 0.0, 1.0, Ease::Linear), key(11.0, -0.2, 1.0, Ease::Linear)];
        let both = [m.clone(), next];
        assert!((offset_at(&both, 9.1).yaw - 0.4).abs() < 1e-4, "held until the next move blends in");
        assert!(offset_at(&both, 10.5).yaw < 0.0, "the next move takes over");
        // The hold hands over smoothly: halfway through the next move's blend-in, halfway there.
        assert!((offset_at(&both, 9.6).yaw - 0.2).abs() < 1e-3, "{}", offset_at(&both, 9.6).yaw);
    }

    #[test]
    fn blends_into_a_first_keyframe_away_from_rest_and_lens_keeps_rest() {
        let mut m = mv(MoveKind::Keyframes);
        m.keys = vec![key(2.0, 0.4, 1.0, Ease::Linear), key(4.0, 0.4, 1.0, Ease::Linear)];
        m.keys[1].lens = 100.0;
        let at = |m: &CameraMove, t| offset_at(std::slice::from_ref(m), t);
        assert_eq!(at(&m, 1.1).yaw, 0.0, "before the blend");
        assert!((at(&m, 1.6).yaw - 0.2).abs() < 1e-3, "halfway through the blend");
        assert!((at(&m, 2.0).yaw - 0.4).abs() < 1e-4, "on the first keyframe");
        assert!((at(&m, 4.0).lens - 2.0).abs() < 1e-4 && (at(&m, 3.0).lens - 2f32.sqrt()).abs() < 1e-3);
        assert_eq!(at(&m, 9.0).lens, 1.0);
        m.blend = 0.0;
        assert_eq!(at(&m, 1.9).yaw, 0.0, "no blend: cuts in");
    }

    #[test]
    fn a_cut_changes_framing_in_one_step() {
        let mut m = mv(MoveKind::Keyframes);
        let c = 3.0 + 1.0 / 60.0;
        m.keys = vec![key(2.0, 0.0, 1.0, Ease::Linear), key(3.0, 0.0, 1.0, Ease::Linear), key(c, 0.4, 2.0, Ease::Linear), key(5.0, 0.4, 2.0, Ease::Linear)];
        let at = |t| offset_at(std::slice::from_ref(&m), t);
        assert_eq!(at(3.008).yaw, 0.0, "no halfway pose inside the cut");
        assert!((at(c).yaw - 0.4).abs() < 1e-5, "the new shot on the cut");
        assert!(cut_between(std::slice::from_ref(&m), 3.0, 3.02), "a shutter across the cut");
        assert!(!cut_between(std::slice::from_ref(&m), 3.02, 3.04) && !cut_between(std::slice::from_ref(&m), 2.0, 2.99));
    }

    #[test]
    fn bezier_matches_endpoints_and_eases() {
        for c in [[0.42, 0.0, 0.58, 1.0], [0.0, 0.0, 1.0, 1.0], [0.2, 0.9, 0.3, 1.0]] {
            assert!(cubic_bezier(c, 0.0).abs() < 1e-6 && (cubic_bezier(c, 1.0) - 1.0).abs() < 1e-6);
        }
        assert!(cubic_bezier([0.42, 0.0, 0.58, 1.0], 0.25) < 0.25, "ease-in-out starts slow");
        assert!((cubic_bezier([0.0, 0.0, 1.0, 1.0], 0.5) - 0.5).abs() < 1e-3);
        assert!(eased(Ease::Spring, 0.6, 1.0) > 0.9);
    }

    #[test]
    fn smooth_passes_through_keys_without_corners() {
        let mut m = mv(MoveKind::Keyframes);
        m.keys = vec![key(2.0, 0.0, 1.0, Ease::Smooth), key(3.0, 0.3, 1.0, Ease::Smooth), key(4.0, 0.5, 1.0, Ease::Smooth)];
        let yaw = |t: f64| offset_at(std::slice::from_ref(&m), t).yaw;
        assert!((yaw(3.0) - 0.3).abs() < 1e-4, "passes through the middle key");
        // Speed just before and after the middle key matches (no corner).
        let (before, after) = ((yaw(3.0) - yaw(2.99)) / 0.01, (yaw(3.01) - yaw(3.0)) / 0.01);
        assert!((before - after).abs() < 0.02, "{before} vs {after}");
    }

    #[test]
    fn smooth_holds_still_between_equal_keys() {
        // A hold, then a move: the camera stays put until the hold ends, not easing back first.
        let mut m = mv(MoveKind::Keyframes);
        m.keys = vec![key(2.0, -0.5, 1.0, Ease::Smooth), key(3.0, -0.5, 1.0, Ease::Smooth), key(4.5, 0.5, 2.0, Ease::Smooth)];
        for i in 0..=100 {
            let t = 2.0 + i as f64 / 100.0;
            let o = offset_at(std::slice::from_ref(&m), t);
            assert!((o.yaw + 0.5).abs() < 1e-5, "yaw at {t}: {}", o.yaw);
            assert!((o.dist_scale - 1.0).abs() < 1e-5, "distance at {t}: {}", o.dist_scale);
        }
        // And after it, the move still leaves the held keyframe smoothly and reaches the next.
        let yaw = |t: f64| offset_at(std::slice::from_ref(&m), t).yaw;
        assert!((yaw(4.5) - 0.5).abs() < 1e-4);
        assert!(yaw(3.75) > -0.5 && yaw(3.75) < 0.5);
    }

    #[test]
    fn moves_rest_outside_their_span() {
        for k in [MoveKind::ZoomToArea, MoveKind::Orbit, MoveKind::PushIn, MoveKind::PullBack, MoveKind::Sweep] {
            let m = [mv(k)];
            for t in [0.0, 1.9, 9.0] {
                let o = offset_at(&m, t);
                assert!(o.area.is_none_or(|(w, _)| w < 0.01), "{k:?} at {t}");
                assert!((o.dist_scale - 1.0).abs() < 0.01 && o.yaw.abs() < 0.01 && o.pitch.abs() < 0.01, "{k:?} at {t}: {o:?}");
            }
        }
    }

    #[test]
    fn push_in_moves_closer_mid_move_and_orbit_swings_both_ways() {
        assert!(offset_at(&[mv(MoveKind::PushIn)], 4.0).dist_scale < 0.8);
        let early = offset_at(&[mv(MoveKind::Orbit)], 2.8).yaw;
        let late = offset_at(&[mv(MoveKind::Orbit)], 5.2).yaw;
        assert!(early < 0.0 && late > 0.0, "{early} {late}");
        let (w, r) = offset_at(&[mv(MoveKind::ZoomToArea)], 4.0).area.unwrap();
        assert!(w > 0.9 && r == [0.1, 0.1, 0.4, 0.3]);
    }

    /// Close-ups in a row stay in, travelling from one area to the next; far apart, the camera
    /// goes back to wide between them.
    #[test]
    fn close_ups_in_a_row_travel_rather_than_pulling_back() {
        let zoom = |start: f64, end: f64, rect: [f32; 4]| CameraMove { start, end, rect, ..mv(MoveKind::ZoomToArea) };
        let (a, b) = ([0.1, 0.1, 0.3, 0.2], [0.6, 0.6, 0.3, 0.2]);
        let row = [zoom(2.0, 4.0, a), zoom(4.4, 6.5, b)];
        for t in [4.0, 4.1, 4.2, 4.3, 4.45] {
            let k = offset_at(&row, t).area.map_or(0.0, |(k, _)| k);
            assert!(k > 0.98, "still in at {t}: {k}");
        }
        let at = |t: f64| offset_at(&row, t).area.expect("framing").1;
        assert!((at(3.5)[0] - a[0]).abs() < 1e-3, "on the first area");
        assert!((at(5.5)[0] - b[0]).abs() < 1e-3, "on the second area");
        let mid = at(4.2)[0];
        assert!(mid > a[0] + 0.05 && mid < b[0] - 0.05, "travelling between them: {mid}");

        let apart = [zoom(2.0, 4.0, a), zoom(7.0, 9.0, b)];
        let k = offset_at(&apart, 5.6).area.map_or(0.0, |(k, _)| k);
        assert!(k < 0.05, "back to wide between far-apart close-ups: {k}");
    }
}
