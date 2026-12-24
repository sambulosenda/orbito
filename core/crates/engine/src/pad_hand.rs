//! A hand that works a laptop's trackpad: its index finger strokes the pad as the recording's
//! pointer goes over the screen, lifts and presses at the clicks, holds through a drag, and two
//! fingers push what is scrolled.
//!
//! What it does is planned from the whole recording (`Plan`), so any moment can be asked for by
//! itself, in a preview as in an export. While the pointer moves the finger is on the glass and
//! moves with it, exactly; where the pointer stands still the finger may lift and go back for its
//! next stroke, as a real one has to. It is the hand that opens the lid (`lid_hand`): when there
//! is work for it, it goes on from the lid down to the pad.
use crate::hand::{wander, HandModel, Pointer, Pointing};
use crate::laptop::{LaptopBase, Trackpad};
use crate::type_hand;
use crate::lid_hand::{self, Arm, Opener, Opening};
use crate::touch::TouchTrack;
use glam::{Mat4, Vec2, Vec3};

/// How long the hand takes to come, to leave, and to go from the lid to the pad.
pub const COME: f64 = 0.85;
pub const LEAVE: f64 = 0.80;
pub const TURN: f64 = 1.25;
/// It stays through a lull this long, and this much longer than there is work for it.
const LULL: f64 = 4.5;
const BEFORE: f64 = 0.15;
const AFTER: f64 = 0.9;
/// A time on the pad shorter than this is not worth coming for.
const SHORTEST: f64 = 0.6;
/// The lid is out of its way from this many degrees on, and a hand that opened it and left this long after.
pub const CLEAR: f32 = 75.0;
const CLEARED: f64 = 0.90;

/// The forearm's and the palm's tilt (degrees), and how high the finger is raised before a click
/// (metres): as `tools/hands/trackpad.py` fitted the poses.
const SLOPE: f32 = 0.0;
const ROLL: f32 = 4.0;
const RAISE: f32 = 0.013;
/// The middle of the fingertip's ball over the glass it rests on.
const BALL: f32 = 0.0059;
/// How far a click presses it in: its pad gives. And how much the knuckles sink over it, as a
/// share of `RAISE`: the push comes from the hand.
const DEEP: f32 = 0.0013;
const SINK: f32 = 0.42;
/// The way the arm comes in from the side, and how far off its elbow is.
const YAW: f32 = 62.0;
const ARM: f32 = 0.385;

/// Where on the pad the fingertip goes, in halves of its depth from its middle: across, and
/// ahead. (The longer fingers go ahead of the index, and would be over the keys.)
const FROM: Vec2 = Vec2::new(-1.05, -0.68);
const TO: Vec2 = Vec2::new(1.05, 0.30);
/// How far the finger goes for a pointer that crosses the screen's height, and for a screen's
/// height scrolled, in the same measure.
const STROKE: f32 = 1.25;
const SCROLL: f32 = 0.85;
/// The finger lifts to start again in a stop this long or longer (seconds), and is this long about it.
const STOP: f64 = 0.22;
const BACK: f64 = 0.32;

fn ease(x: f64) -> f32 {
    let x = x.clamp(0.0, 1.0) as f32;
    x * x * (3.0 - 2.0 * x)
}

/// A stretch of time the fingers are on the glass without a lift.
#[derive(Clone, Copy, Debug)]
struct Run {
    from: f64,
    to: f64,
    scroll: bool,
    /// Where on the pad it starts, and how far the finger goes to a screen's height.
    start: Vec2,
    scale: f32,
}

/// All a recording asks of the hand, in the recording's seconds.
#[derive(Clone, Debug, Default)]
pub struct Plan {
    path: Option<TouchTrack>,
    scroll: Option<TouchTrack>,
    clicks: Vec<TouchTrack>,
    aspect: f32,
    runs: Vec<Run>,
    /// The times there is work, lulls bridged.
    busy: Vec<[f64; 2]>,
}

/// The pointer's way from click to click, for a recording that has none: in time for each.
fn way_between(clicks: &[TouchTrack]) -> Option<TouchTrack> {
    let first = clicks.first()?;
    let mut points = Vec::new();
    let (mut at, mut since) = ([0.5, 0.5], first.begin() - 0.75);
    for c in clicks {
        let to = c.position(c.begin());
        let far = (to[0] - at[0]).hypot(to[1] - at[1]) as f64;
        let there = (c.begin() - 0.36).max(since);
        let takes = (0.30 + 0.5 * far).min(there - since);
        let steps = (takes * 60.0).ceil() as usize;
        for i in 0..=steps {
            let k = if steps == 0 { 1.0 } else { ease(i as f64 / steps as f64) };
            points.push(crate::touch::TouchPoint { t: (there - takes + takes * i as f64 / steps.max(1) as f64) as f32, x: at[0] + (to[0] - at[0]) * k, y: at[1] + (to[1] - at[1]) * k });
        }
        points.extend(c.points.iter().copied().filter(|p| p.t as f64 >= there));
        (at, since) = (c.position(c.end()), c.end());
    }
    Some(TouchTrack { points })
}

/// The times a track moves.
fn moves(track: &TouchTrack) -> Vec<[f64; 2]> {
    let mut out: Vec<[f64; 2]> = Vec::new();
    // From where it last was a tenth of a second ago, not from the point before: a slow move is
    // less than this from one frame to the next.
    let Some(mut since) = track.points.first() else { return out };
    for p in &track.points[1..] {
        if (p.x - since.x).abs() + (p.y - since.y).abs() > 0.0012 {
            // (a path has few points while it is still: the move is the last of the gap)
            let (from, to) = ((since.t as f64).max(p.t as f64 - 0.1), p.t as f64);
            match out.last_mut() {
                Some(l) if from - l[1] < STOP => l[1] = to,
                _ => out.push([from, to]),
            }
            since = p;
        } else if p.t - since.t > 0.1 {
            since = p;
        }
    }
    out
}

impl Plan {
    /// From the pointer's path, what was scrolled (how far the fingers have gone so far, in the
    /// screen's widths and heights) and the clicks; `aspect` is the screen's.
    pub fn new(path: Option<&TouchTrack>, scroll: Option<&TouchTrack>, clicks: &[TouchTrack], aspect: f32) -> Plan {
        let mut clicks: Vec<TouchTrack> = clicks.iter().filter(|c| !c.points.is_empty()).cloned().collect();
        clicks.sort_by(|a, b| a.begin().total_cmp(&b.begin()));
        // (kept on the screen: a pointer goes off a window's edge, a finger not off the pad's)
        let on_screen = |t: TouchTrack| TouchTrack { points: t.points.into_iter().map(|p| crate::touch::TouchPoint { x: p.x.clamp(0.0, 1.0), y: p.y.clamp(0.0, 1.0), ..p }).collect() };
        let path = path.filter(|p| !p.points.is_empty()).cloned().or_else(|| way_between(&clicks)).map(on_screen);
        let mut plan = Plan { path, scroll: scroll.filter(|s| s.points.len() > 1).cloned(), clicks, aspect, runs: Vec::new(), busy: Vec::new() };

        let mut spans: Vec<([f64; 2], bool)> = plan.path.iter().flat_map(moves).map(|m| (m, false)).collect();
        spans.extend(plan.clicks.iter().map(|c| ([c.begin() - 0.36, c.end() + 0.10], false)));
        spans.extend(plan.scroll.iter().flat_map(moves).map(|m| (m, true)));
        spans.sort_by(|a, b| a.0[0].total_cmp(&b.0[0]));
        let mut runs: Vec<([f64; 2], bool)> = Vec::new();
        for (mut s, scroll) in spans {
            // What is left of the pointer's move after a scroll in the middle of it.
            let mut rest = None;
            if let Some((last, was)) = runs.last_mut() {
                if *was == scroll && s[0] - last[1] < STOP {
                    last[1] = last[1].max(s[1]);
                    continue;
                }
                if s[0] < last[1] {
                    // One thing at a time: a scroll takes over from the pointer, not the pointer from it.
                    if scroll {
                        rest = Some([s[1], last[1]]);
                        last[1] = s[0];
                    } else {
                        s[0] = last[1];
                    }
                }
            }
            if s[1] - s[0] > 0.02 {
                runs.push((s, scroll));
            }
            if let Some(r) = rest.filter(|r| r[1] - r[0] > 0.02) {
                runs.push((r, false));
            }
        }
        for ([from, to], scroll) in runs {
            let last = plan.runs.last().map(|r| (r.to, plan.on_run(r, r.to), r.scroll));
            // How far the finger would go, either way, from where it starts.
            let (mut lo, mut hi) = (Vec2::ZERO, Vec2::ZERO);
            let steps = ((to - from) * 60.0).ceil().max(1.0) as usize;
            for i in 0..=steps {
                let p = plan.gone(scroll, from, from + (to - from) * i as f64 / steps as f64);
                (lo, hi) = (lo.min(p), hi.max(p));
            }
            let most = if scroll { SCROLL } else { STROKE };
            let fit = |room: Vec2, need: Vec2| (room / need.max(Vec2::splat(1e-4))).min_element();
            let run = match last {
                // No time to lift: on from where it is, as far as there is room.
                Some((was, at, _)) if from - was < STOP * 0.7 => {
                    let scale = most.min(fit(TO - at, hi)).min(fit(at - FROM, -lo));
                    Run { from, to, scroll, start: at, scale }
                }
                _ => {
                    let scale = most.min(fit(TO - FROM, hi - lo));
                    let (a, b) = (FROM - lo * scale, TO - hi * scale);
                    let (a, b) = (a.min(b), a.max(b));
                    let middle = (a + b) / 2.0;
                    let start = match last {
                        // On from where it is when there is room; else back, and with some to spare.
                        Some((_, at, was)) if !(scroll && was) => {
                            let near = at.clamp(a, b);
                            if near.distance(at) < 1e-3 { at } else { near.lerp(middle, 0.5) }
                        }
                        _ => middle,
                    };
                    Run { from, to, scroll, start, scale }
                }
            };
            plan.runs.push(run);
        }
        for r in &plan.runs {
            match plan.busy.last_mut() {
                Some(l) if r.from - l[1] < LULL => l[1] = l[1].max(r.to),
                _ => plan.busy.push([r.from, r.to]),
            }
        }
        plan
    }

    /// How far the pointer (or what is scrolled) has gone from one time to another: across and up
    /// the screen, in its heights.
    fn gone(&self, scroll: bool, from: f64, to: f64) -> Vec2 {
        let Some(track) = (if scroll { &self.scroll } else { &self.path }) else { return Vec2::ZERO };
        let d = Vec2::from(track.smoothed(to)) - Vec2::from(track.smoothed(from));
        Vec2::new(d.x * self.aspect, -d.y)
    }

    fn on_run(&self, r: &Run, t: f64) -> Vec2 {
        (r.start + self.gone(r.scroll, r.from, t.clamp(r.from, r.to)) * r.scale).clamp(FROM, TO)
    }

    /// Where the finger is on the pad (as `FROM` and `TO`), and how far lifted on its way back.
    fn finger(&self, t: f64) -> (Vec2, f32) {
        let next = self.runs.partition_point(|r| r.from <= t);
        let after = self.runs.get(next);
        let Some(run) = next.checked_sub(1).map(|i| &self.runs[i]) else {
            return (after.map_or(Vec2::ZERO, |r| r.start), 0.0);
        };
        let at = self.on_run(run, t);
        let Some(after) = after.filter(|_| t > run.to) else { return (at, 0.0) };
        let takes = BACK.min(after.from - run.to);
        let u = ((t - after.from + takes) / takes.max(1e-3)).clamp(0.0, 1.0);
        let far = at.distance(after.start);
        (at.lerp(after.start, ease(u)), (std::f64::consts::PI * u).sin() as f32 * ease(far as f64 / 0.35))
    }

    /// How much two fingers are down, to scroll.
    fn two(&self, t: f64) -> f32 {
        self.runs.iter().filter(|r| r.scroll).map(|r| ease((t - r.from + 0.24) / 0.2) * (1.0 - ease((t - r.to - 0.3) / 0.22))).fold(0.0, f32::max)
    }

    /// What the index finger does for the clicks: how far it is raised, and how hard it presses.
    fn clicking(&self, t: f64) -> (f32, f32) {
        let (mut raised, mut press) = (0.0f32, 0.0f32);
        for (i, c) in self.clicks.iter().enumerate().filter(|(_, c)| t > c.begin() - 0.4 && t < c.end() + 0.5) {
            let (down, up) = (c.begin(), c.end());
            press = press.max(ease((t - down + 0.02) / 0.05) * (1.0 - ease((t - up) / 0.10)));
            // It comes up off the glass and down on the click: not from right after the last one, nor
            // while the pointer is still on its way, which only a finger on the glass can move.
            let free = i.checked_sub(1).map_or(1.0, |i| down - self.clicks[i].end());
            let moving = self.gone(false, down - 0.24, down - 0.03).length();
            let most = ease((free - 0.08) / 0.25) * (1.0 - ease((moving as f64 - 0.006) / 0.04));
            raised = raised.max(most * ease((t - down + 0.32) / 0.19) * (1.0 - ease((t - down + 0.085) / 0.085)));
            // And after it the finger springs a little off.
            raised = raised.max(0.32 * ease((t - up - 0.02) / 0.10) * (1.0 - ease((t - up - 0.14) / 0.24)));
        }
        (raised, press)
    }

    pub fn is_empty(&self) -> bool {
        self.runs.is_empty()
    }
}

/// A time the hand is on the pad, in the video's seconds. It comes before and leaves after; one
/// that opened the lid (and let go of it at `lid`) goes on to it from there.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Span {
    pub from: f64,
    pub to: f64,
    pub lid: Option<f64>,
}

/// The times the hand is on the pad. `offset` is the recording's time at 0. Not before `from`, nor
/// while the lid is down over the pad: `moves` are the times the lid may move ([from, to]), `angle`
/// how far open it is (degrees), `opened` the openings the hand makes.
pub fn spans(plan: &Plan, offset: f64, from: f64, moves: &[[f64; 2]], angle: impl Fn(f64) -> f32, opened: &[Opening]) -> Vec<Span> {
    let mut free: Vec<(f64, f64, Option<f64>)> = Vec::new();
    let mut open_from = (angle(f64::MIN / 2.0) >= CLEAR).then_some((f64::NEG_INFINITY, None));
    let mut at: Vec<f64> = moves.iter().flat_map(|m| (0..=((m[1] - m[0]) / 0.05).ceil() as usize).map(|i| m[0] + i as f64 * 0.05)).collect();
    at.sort_by(f64::total_cmp);
    for t in at {
        match (open_from, angle(t) >= CLEAR) {
            (None, true) => {
                let by_hand = opened.iter().find(|o| t > o.from && t < o.to + 0.2).map(|o| lid_hand::lets_go(o, &angle));
                open_from = Some((t + CLEARED, by_hand));
            }
            (Some((s, lid)), false) => {
                free.push((s, t - LEAVE - 0.1, lid));
                open_from = None;
            }
            _ => {}
        }
    }
    free.extend(open_from.map(|(s, lid)| (s, f64::INFINITY, lid)));
    let mut out: Vec<Span> = Vec::new();
    for w in &plan.busy {
        let (a, b) = (w[0] - offset - BEFORE, w[1] - offset + AFTER);
        for &(open, shut, lid) in &free {
            let to = b.min(shut);
            let turned = lid.map(|l| l + TURN).filter(|l| a - l < LULL && to - l > SHORTEST);
            let first = !out.iter().any(|s| s.lid.is_some() && s.lid == lid);
            let span = match turned.filter(|_| first) {
                Some(down) => Span { from: down, to, lid },
                None => Span { from: a.max(open + COME).max(from + COME), to, lid: None },
            };
            if span.to - span.from > SHORTEST {
                out.push(span);
            }
        }
    }
    out
}

/// The hand of a laptop at one moment: on the lid, on the pad or on its way from one to the other.
#[derive(Clone, Copy, Debug)]
pub struct LaptopHand {
    pub arm: Arm,
    /// How far it is to the other poses of `lid.txt` and of `trackpad.txt`, and from the one hand
    /// to the other.
    lid: [[f32; 6]; lid_hand::POSES],
    pad: [[f32; 6]; 5],
    over: f32,
    /// The same for `keyboard.txt`, and how far it is to that hand from the one above (`type_hand`).
    pub(crate) keys: [[f32; 6]; type_hand::POSES],
    pub(crate) typing: f32,
    /// The pad's face (a point of it), on which the fingertip is squashed.
    glass: Option<Vec3>,
    /// Where it was at the laptop's screen, when it is on its way between that and the keys
    /// (`typing` of it): its own space to the device's. Its first pose is then `screen.txt`'s.
    pub(crate) screen: Option<Mat4>,
}

impl From<Opener> for LaptopHand {
    fn from(o: Opener) -> Self {
        LaptopHand { arm: o.arm, lid: o.to, pad: [[0.0; 6]; 5], over: 0.0, keys: [[0.0; 6]; type_hand::POSES], typing: 0.0, glass: None, screen: None }
    }
}

impl LaptopHand {
    /// A hand on the keys and nowhere else.
    pub(crate) fn on_keys(arm: Arm, keys: [[f32; 6]; type_hand::POSES]) -> Self {
        LaptopHand { arm, lid: [[0.0; 6]; lid_hand::POSES], pad: [[0.0; 6]; 5], over: 0.0, keys, typing: 1.0, glass: None, screen: None }
    }

    /// This hand on its way to `keys`, `k` of it, through the air.
    pub(crate) fn toward(self, keys: LaptopHand, k: f32, up: Vec3, unit: f32) -> LaptopHand {
        let mix = |a: f32, b: f32| a + (b - a) * k;
        let arm = Arm {
            ball: self.arm.ball.lerp(keys.arm.ball, k) + up * 0.040 * unit * (std::f32::consts::PI * k).sin(),
            yaw: mix(self.arm.yaw, keys.arm.yaw),
            slope: mix(self.arm.slope, keys.arm.slope),
            roll: mix(self.arm.roll, keys.arm.roll),
        };
        LaptopHand { arm, keys: keys.keys, typing: k.clamp(0.0, 0.9999), glass: self.glass.filter(|_| k <= 0.0), ..self }
    }

    /// A hand going between the screen, where it stood at `there`, and its place on the keys
    /// (this one), `k` of the way.
    pub(crate) fn from_screen(self, there: Mat4, k: f32) -> LaptopHand {
        LaptopHand { typing: k.clamp(0.0, 0.9999), screen: Some(there), ..self }
    }

    /// Its own space (metres) to the device's; a left hand is the mirror image.
    pub fn place(&self, base: &LaptopBase, unit: f32, left: bool) -> Mat4 {
        let keys = self.arm.place(base, unit, left);
        let Some(there) = self.screen else { return keys };
        // (turned as right hands, which a mirror image isn't)
        let mirror = Mat4::from_scale(Vec3::new(if left { -1.0 } else { 1.0 }, 1.0, 1.0));
        let (_, qa, a) = (mirror * there).to_scale_rotation_translation();
        let (scale, qb, b) = (mirror * keys).to_scale_rotation_translation();
        let k = self.typing;
        // Off the glass before it goes down, and over the edge of the deck.
        let arc = (base.dir() * 0.045 + base.up() * 0.030) * unit * (std::f32::consts::PI * k).sin();
        mirror * Mat4::from_scale_rotation_translation(scale, qa.slerp(qb, k), a.lerp(b, k) + arc)
    }

    /// The hand's joints, from the files (`lid` is `screen.txt` for one that has a `screen`).
    pub fn pose<'a>(&'a self, lid: &'a Pointer, pad: Option<&'a Pointer>, keys: Option<&'a Pointer>) -> Pointing<'a> {
        if let Some(keys) = keys.filter(|_| self.typing > 0.0) {
            let (of, to): (_, &[[f32; 6]]) = match pad {
                _ if self.typing >= 1.0 => return Pointing { of: keys, to: &self.keys, turning: None },
                Some(pad) if self.over > 0.5 => (pad, &self.pad),
                _ => (lid, &self.lid),
            };
            return Pointing { of, to, turning: Some((keys, &self.keys, self.typing)) };
        }
        match pad {
            Some(pad) if self.over >= 1.0 => Pointing { of: pad, to: &self.pad, turning: None },
            Some(pad) if self.over > 0.0 => Pointing { of: lid, to: &self.lid, turning: Some((pad, &self.pad, self.over)) },
            _ => Pointing { of: lid, to: &self.lid, turning: None },
        }
    }

    /// What tells it from the hand a moment before, rounded.
    pub fn key(&self) -> Vec<i32> {
        let round = |v: f32| (v * 20000.0).round() as i32;
        let small = |v: &f32| round(v * 0.05);
        let mut out: Vec<i32> = self.arm.ball.to_array().iter().chain(&[self.arm.yaw, self.arm.slope, self.arm.roll]).map(|v| round(*v)).collect();
        out.extend(self.lid.iter().chain(&self.pad).chain(&self.keys).flatten().map(small));
        out.extend([round(self.over), round(self.typing)]);
        out.extend(self.screen.iter().flat_map(|m| m.to_cols_array()).map(round));
        out
    }

    /// Its skin, in the device's space.
    pub fn vertices(&self, model: &HandModel, pose: &Pointing, base: &LaptopBase, unit: f32, left: bool) -> Vec<crate::mesh::Vertex> {
        let mut own = model.pointing_as(pose);
        lid_hand::lengthen(&mut own);
        let place = self.place(base, unit, left);
        let Some(glass) = self.glass else { return crate::hand::moved_vertices(&own, &place, f32::NEG_INFINITY) };
        // (a press is worked out on glass that faces +z)
        let turn = Mat4::from_quat(glam::Quat::from_rotation_arc(base.up(), Vec3::Z));
        let flat = crate::hand::pointing_vertices(&own, model.tip(2), &(turn * place), turn.transform_point3(glass).z, 0.001 * unit);
        crate::hand::moved_vertices(&flat, &turn.inverse(), f32::NEG_INFINITY)
    }
}

/// The hand on the pad (or on its way there through the air, `off`: 0 on it, 1 out of the
/// picture) at `t`, the recording's seconds. A left hand's place is its mirror image's.
fn on_pad(base: &LaptopBase, pad: &Trackpad, unit: f32, plan: &Plan, t: f64, off: f64, leaving: bool, left: bool) -> LaptopHand {
    let (up, front) = (base.up(), base.dir());
    let (at, lift) = plan.finger(t);
    let (raised, press) = plan.clicking(t);
    let two = plan.two(t);
    let across = at.x * pad.half.y * if left { -1.0 } else { 1.0 };
    let ahead = at.y * pad.half.y;
    // Near and far the finger reaches some of the way itself; the rest the arm does, and across it
    // turns about its elbow.
    let reach = ((at.y - (FROM.y + TO.y) / 2.0) / ((TO.y - FROM.y) / 2.0)).clamp(-1.0, 1.0) * 0.9;
    let yaw = YAW.to_radians() - (across / (ARM * unit)).clamp(-0.5, 0.5).asin();

    // Coming, it is over the pad before it is down on it, the fingers loose until they land, the
    // little finger first; leaving, it is up before it is off.
    let (gone, high) = if leaving {
        let x = off as f32;
        (x * x * (0.35 + 0.65 * x), ease(off / 0.45))
    } else {
        let x = ((off - 0.16) / 0.84).max(0.0) as f32;
        (x * x * (0.35 + 0.65 * x), ease(off / 0.62))
    };
    const LAG: [f64; 6] = [0.0, 0.04, 0.0, 0.03, 0.07, 0.10];
    let loose = LAG.map(|lag| if leaving { ease((off - lag) / 0.5) } else { ease((off - 0.12 + lag) / 0.5) });
    let hold = 1.0 - loose[2];
    let still = |seed: f64, most: f32| most * (0.5 + 0.5 * wander(t, seed));
    let (out, near) = (reach.max(0.0), (-reach).max(0.0));
    // (for a click the finger lifts and the hand is still; as it presses the knuckles sink over it)
    let up_by = raised.max(lift * 0.45 * (1.0 - two)) * hold;
    let bent = (up_by + SINK * press * hold).min(1.0);
    let to = [
        [0.0, 0.0, out, out, out, out],
        // (the fingers at rest are never quite still)
        [0.0, 0.0, near, near.max(still(1.0, 0.10)), near.max(still(2.2, 0.20)), near.max(still(3.7, 0.28))],
        [0.0, 0.0, bent, up_by * 0.6 * (1.0 - two), 0.0, 0.0],
        loose,
        [0.0, 0.0, 0.0, two * hold, 0.0, 0.0],
    ];
    let glass = base.point(0.0, pad.along, 0.0) + up * 0.0001 * unit;
    let height = BALL + RAISE * up_by - DEEP * press * hold + (0.003 + 0.006 * two) * lift * hold + 0.050 * high;
    let mut arm = Arm { ball: Vec3::ZERO, yaw, slope: SLOPE.to_radians(), roll: (ROLL - 180.0).to_radians() };
    arm.ball = glass + Vec3::X * across - front * ahead + up * height * unit + (-arm.level(base) * 0.42 + up * 0.03) * gone * unit;
    LaptopHand { arm, lid: [[0.0; 6]; lid_hand::POSES], pad: to, over: 1.0, keys: [[0.0; 6]; type_hand::POSES], typing: 0.0, glass: Some(glass), screen: None }
}

/// The hand on the pad at `t` (the video's seconds), or on its way there or off, or None while it
/// is out of the picture (`spans`). `lid` is the hand at the lid, had it stayed there.
#[allow(clippy::too_many_arguments)]
pub fn placement(base: &LaptopBase, pad: &Trackpad, unit: f32, plan: &Plan, spans: &[Span], offset: f64, t: f64, left: bool, lid: impl Fn(f64) -> Option<Opener>) -> Option<LaptopHand> {
    let s = spans.iter().find(|s| t >= s.lid.unwrap_or(s.from - COME) && t < s.to + LEAVE)?;
    let at = t + offset;
    if t >= s.from {
        return Some(on_pad(base, pad, unit, plan, at, ((t - s.to) / LEAVE).max(0.0), true, left));
    }
    let Some(let_go) = s.lid else {
        return Some(on_pad(base, pad, unit, plan, at, (s.from - t) / COME, false, left));
    };
    // From the lid: it draws back off it, turns flat while it is high,
    // and comes down with its fingers loose.
    let (Some(from), u) = (lid(t), (t - let_go) / TURN) else { return None };
    let mut to = on_pad(base, pad, unit, plan, at, (1.0 - u).max(0.0) * 0.8, false, left);
    let target = on_pad(base, pad, unit, plan, at, 0.0, false, left).arm;
    let mix = |a: f32, b: f32, k: f32| a + (b - a) * k;
    let up = base.up();
    let (a, b) = (from.arm.ball, target.ball);
    let across = a.lerp(b, ease(u / 0.94));
    let high = mix(a.dot(up), b.dot(up), ease((u - 0.10) / 0.90));
    let bow = (std::f64::consts::PI * u.clamp(0.0, 1.0)).sin() as f32;
    to.arm = Arm {
        ball: across + up * (high - across.dot(up)) + (base.dir() * 0.045 + up * 0.012) * bow * unit,
        yaw: mix(from.arm.yaw, target.yaw, ease(u)),
        slope: mix(from.arm.slope, target.slope, ease(u)),
        roll: mix(from.arm.roll, target.roll, ease((u - 0.03) / 0.74)),
    };
    to.lid = from.to;
    to.over = ease(u / 0.85).clamp(0.0, 0.9999);
    Some(to)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::laptop;
    use crate::mesh::{DeviceSize, PhoneDims};
    use crate::touch::TouchPoint;

    const ASPECT: f32 = 3024.0 / 1964.0;

    fn hand() -> (HandModel, Pointer, Pointer) {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let pose = |name: &str| Pointer::parse(&std::fs::read_to_string(dir.join(name)).unwrap()).unwrap();
        (HandModel::load(&dir.join("hand_r.glb")).unwrap(), pose("lid.txt"), pose("trackpad.txt"))
    }

    fn track(points: &[(f32, f32, f32)]) -> TouchTrack {
        TouchTrack { points: points.iter().map(|&(t, x, y)| TouchPoint { t, x, y }).collect() }
    }

    fn sampled(stops: &[(f32, f32, f32)]) -> TouchTrack {
        let ends = track(stops);
        let (a, b) = (stops[0].0, stops[stops.len() - 1].0);
        track(&(0..=((b - a) * 60.0) as usize).map(|i| a + i as f32 / 60.0).map(|t| { let [x, y] = ends.position(t as f64); (t, x, y) }).collect::<Vec<_>>())
    }

    /// A pointer that goes to every corner of the screen and past it, 60 points a second.
    fn path() -> TouchTrack {
        sampled(&[(2.0, 0.5, 0.5), (2.6, 0.0, 0.0), (3.2, 0.0, 0.0), (4.0, 1.2, 1.0), (4.6, 1.0, 1.0), (5.2, 0.0, 1.1), (6.0, 1.0, 0.0), (6.6, 0.5, 0.5)])
    }

    fn clicks() -> Vec<TouchTrack> {
        vec![track(&[(3.0, 0.0, 0.0), (3.1, 0.0, 0.0)]), track(&[(4.4, 1.0, 1.0), (4.5, 1.0, 1.0)])]
    }

    fn scroll() -> TouchTrack {
        sampled(&[(7.2, 0.0, 0.0), (7.6, 0.0, -0.8), (8.0, 0.0, -0.8), (8.4, 0.0, -1.6)])
    }

    struct Rig { d: PhoneDims, base: LaptopBase, pad: Trackpad, unit: f32 }

    fn rig(size: DeviceSize) -> Rig {
        let d = laptop::dims(ASPECT, size);
        Rig { base: d.base.unwrap(), pad: laptop::trackpad(&d), unit: 2.0 * d.half_h * d.hardware_scale / 0.212, d }
    }

    impl Rig {
        fn at(&self, plan: &Plan, on: &[Span], t: f64, left: bool) -> Option<LaptopHand> {
            placement(&self.base, &self.pad, self.unit, plan, on, 0.0, t, left, |_| None)
        }
        fn height(&self, p: Vec3) -> f32 {
            (p - self.base.point(0.0, 0.0, 0.0)).dot(self.base.up()) / self.unit * 1000.0
        }
        fn along(&self, p: Vec3) -> f32 {
            (p - self.base.point(0.0, 0.0, 0.0)).dot(self.base.dir())
        }
        /// What of the hand is in the laptop, the desk or the screen, if anything.
        fn hits(&self, skin: &[crate::mesh::Vertex], own: &[crate::mesh::Vertex]) -> Option<String> {
            let (mut deck, mut desk, mut screen) = (f32::MAX, f32::MAX, f32::MAX);
            for (v, own) in skin.iter().zip(own).step_by(5) {
                // (past the elbow the arm is drawn out, and out of the picture)
                if own.pos[0] < -0.42 { continue }
                let p = Vec3::from(v.pos);
                let along = self.along(p);
                if p.x.abs() < self.d.half_w && along > 0.0 && along < self.base.depth { deck = deck.min(self.height(p)) }
                desk = desk.min(self.height(p) + self.base.thickness / self.unit * 1000.0);
                screen = screen.min((p.z - self.d.screen_z) / self.unit * 1000.0);
            }
            (deck < -1.0 || desk < 0.0 || screen < 8.0).then(|| format!("{deck:.1} mm over the deck, {desk:.1} over the desk, {screen:.0} from the screen"))
        }
    }

    fn always(plan: &Plan) -> Vec<Span> {
        spans(plan, 0.0, 0.0, &[], |_| 92.0, &[])
    }

    #[test]
    fn it_keeps_out_of_the_laptop_and_the_desk_and_its_finger_is_on_the_glass() {
        let (model, lid, pose) = hand();
        assert_eq!(pose.poses.len(), 5);
        let plan = Plan::new(Some(&path()), Some(&scroll()), &clicks(), ASPECT);
        let mut bad = Vec::new();
        for (size, left) in [(DeviceSize::Laptop, false), (DeviceSize::Laptop, true), (DeviceSize::Laptop16, false)] {
            let r = rig(size);
            let on = always(&plan);
            assert_eq!(on.len(), 1, "{on:?}");
            for i in 0..42 {
                let t = 1.05 + i as f64 * 0.21;
                let Some(at) = r.at(&plan, &on, t, left) else { continue };
                let joints = at.pose(&lid, Some(&pose), None);
                let skin = at.vertices(&model, &joints, &r.base, r.unit, left);
                if let Some(what) = r.hits(&skin, &model.pointing_as(&joints)) {
                    bad.push(format!("{size:?} left {left} at {t:.2} s: {what}"));
                }
                if t > on[0].from && t < on[0].to {
                    let low = |finger: usize| model.tip(finger).iter().map(|&i| Vec3::from(skin[i as usize].pos)).min_by(|a, b| r.height(*a).total_cmp(&r.height(*b))).unwrap();
                    let (tip, over) = (low(2), r.height(low(2)));
                    let up = plan.clicking(t).0.max(plan.finger(t).1);
                    if (up == 0.0 && over.abs() > 1.2) || !(-1.5..RAISE * 1000.0 + 8.0).contains(&over) {
                        bad.push(format!("{size:?} left {left} at {t:.2} s: the fingertip is {over:.1} mm over the glass, raised {up:.2}"));
                    }
                    if plan.two(t) >= 1.0 && up == 0.0 && r.height(low(3)).abs() > 2.0 {
                        bad.push(format!("{size:?} left {left} at {t:.2} s: the second finger is {:.1} mm over the glass", r.height(low(3))));
                    }
                    if tip.x.abs() > r.pad.half.x || (r.along(tip) - r.pad.along).abs() > r.pad.half.y {
                        bad.push(format!("{size:?} left {left} at {t:.2} s: the fingertip is off the pad"));
                    }
                }
            }
        }
        assert!(bad.is_empty(), "{}", bad.join("\n"));
    }

    #[test]
    fn the_finger_goes_the_way_the_pointer_does_and_never_jumps() {
        let r = rig(DeviceSize::Laptop);
        let (path, clicks) = (path(), clicks());
        for path in [Some(&path), None] {
            let plan = Plan::new(path, None, &clicks, ASPECT);
            let on = always(&plan);
            for left in [false, true] {
                let mirror = if left { -1.0 } else { 1.0 };
                let tip = |t: f64| r.at(&plan, &on, t, left).map(|o| o.arm.ball * Vec3::new(mirror, 1.0, 1.0));
                // Wherever it is on the glass and the pointer moves, it moves that way.
                let mut moved = 0;
                for i in 0..400 {
                    let t = i as f64 / 60.0;
                    let on_glass = |t: f64| plan.runs.iter().position(|r| t >= r.from && t <= r.to);
                    if on_glass(t).is_none() || on_glass(t) != on_glass(t + 0.05) || t < on[0].from || t + 0.05 > on[0].to { continue }
                    let went = plan.gone(false, t, t + 0.05);
                    if went.length() < 0.02 { continue }
                    let by = tip(t + 0.05).unwrap() - tip(t).unwrap();
                    let by = Vec2::new(by.x, -by.dot(r.base.dir()));
                    assert!(by.normalize_or_zero().dot(went.normalize()) > 0.97, "at {t:.2} s the pointer went {went} and the finger {by}");
                    moved += 1;
                }
                assert!(moved > 20, "{moved}");
                let way: Vec<Vec3> = (0..500).filter_map(|i| tip(i as f64 / 60.0)).collect();
                assert!(way.len() > 150);
                for w in way.windows(3) {
                    let jump = (w[2] - w[1] - (w[1] - w[0])).length() / r.unit * 1000.0;
                    assert!(jump < 7.0, "a jump of {jump:.1} mm");
                }
            }
        }
    }

    /// Strokes one after the other the same way: the finger lifts and goes back between them, as
    /// there is no room for them all.
    #[test]
    fn it_lifts_to_start_again() {
        let across = sampled(&[(2.0, 0.0, 0.5), (2.5, 0.5, 0.5), (3.2, 0.5, 0.5), (3.7, 1.0, 0.5), (4.4, 1.0, 0.5), (4.41, 1.0, 0.5)]);
        let plan = Plan::new(Some(&across), None, &[], ASPECT);
        assert_eq!(plan.runs.len(), 2, "{:?}", plan.runs);
        let (end, next) = (plan.finger(plan.runs[0].to).0, plan.runs[1].start);
        assert!(next.x < end.x - 0.3, "back for the next stroke: {end} then {next}");
        assert!((0..60).any(|i| plan.finger(2.5 + i as f64 / 60.0).1 > 0.9), "off the glass on its way back");
        for r in &plan.runs {
            assert!(r.scale > 0.6, "{r:?}");
            assert!((0..30).all(|i| plan.finger(r.from + (r.to - r.from) * i as f64 / 30.0).1 == 0.0), "it never lifts while the pointer moves");
        }
    }

    /// A long recording is planned, and any moment of it asked for, in no time to speak of.
    #[test]
    fn ten_minutes_are_planned_quickly() {
        let path = track(&(0..36_000).map(|i| i as f32 / 60.0).map(|t| (t, 0.5 + 0.4 * (t * 1.7).sin() * (t * 0.13).sin(), 0.5 + 0.4 * (t * 0.9).cos())).collect::<Vec<_>>());
        let clicks: Vec<TouchTrack> = (1..200).map(|i| track(&[(i as f32 * 3.0, 0.5, 0.5), (i as f32 * 3.0 + 0.1, 0.5, 0.5)])).collect();
        let start = std::time::Instant::now();
        let plan = Plan::new(Some(&path), Some(&path), &clicks, ASPECT);
        let planned = start.elapsed();
        let r = rig(DeviceSize::Laptop);
        let on = always(&plan);
        let start = std::time::Instant::now();
        for i in 0..1000 {
            std::hint::black_box(r.at(&plan, &on, 5.0 + i as f64 * 0.59, false));
        }
        let each = start.elapsed() / 1000;
        println!("planned in {planned:?}, {each:?} a moment");
        assert!(planned.as_millis() < 1500 && each.as_micros() < 400, "planned in {planned:?}, {each:?} a moment");
    }

    /// Two fingers push up for a page that goes on, and start again lower for each push.
    #[test]
    fn two_fingers_scroll() {
        let plan = Plan::new(None, Some(&scroll()), &[], ASPECT);
        assert_eq!(plan.runs.len(), 2, "{:?}", plan.runs);
        assert!(plan.two(7.4) >= 1.0 && plan.two(6.0) == 0.0 && plan.two(9.5) == 0.0);
        for (from, to) in [(7.22, 7.58), (8.02, 8.38)] {
            assert!(plan.finger(to).0.y > plan.finger(from).0.y + 0.3, "the fingers go up the pad");
        }
        assert!(!plan.is_empty() && Plan::new(None, None, &[], ASPECT).is_empty());
        assert_eq!(always(&plan).len(), 1, "scrolling alone brings it");
    }

    #[test]
    fn the_finger_goes_on_with_the_pointer_after_a_scroll_in_its_way() {
        let plan = Plan::new(Some(&sampled(&[(2.0, 0.1, 0.5), (10.0, 0.9, 0.5)])), Some(&sampled(&[(5.0, 0.0, 0.0), (6.0, 0.0, 0.6)])), &[], ASPECT);
        let kinds: Vec<bool> = plan.runs.iter().map(|r| r.scroll).collect();
        assert_eq!(kinds, [false, true, false], "{:?}", plan.runs);
        assert!((plan.runs[2].from - 6.0).abs() < 0.1 && (plan.runs[2].to - 10.0).abs() < 0.1, "{:?}", plan.runs);
    }

    #[test]
    fn a_slow_pointer_brings_the_hand_too() {
        // 0.0008 of the screen a frame.
        let slow = track(&(0..300).map(|i| (2.0 + i as f32 / 60.0, 0.2 + i as f32 * 0.0008, 0.5)).collect::<Vec<_>>());
        assert_eq!(always(&Plan::new(Some(&slow), None, &[], ASPECT)).len(), 1);
    }

    #[test]
    fn it_stays_through_a_lull_and_leaves_a_pointer_that_rests() {
        let on = |points: &[(f32, f32, f32)]| always(&Plan::new(Some(&sampled(points)), None, &[], ASPECT));
        assert_eq!(on(&[(2.0, 0.1, 0.1), (3.0, 0.4, 0.1), (6.0, 0.4, 0.1), (7.0, 0.6, 0.1)]).len(), 1);
        assert_eq!(on(&[(2.0, 0.1, 0.1), (3.0, 0.4, 0.1), (20.0, 0.4, 0.1), (21.0, 0.8, 0.1), (22.0, 0.9, 0.1)]).len(), 2, "gone while nothing moves");
        assert!(on(&[(2.0, 0.1, 0.1), (30.0, 0.1, 0.1)]).is_empty(), "nothing moves");
        // A cut's offset, and the laptop's own entrance.
        let plan = Plan::new(None, None, &[track(&[(12.0, 0.5, 0.5), (12.1, 0.5, 0.5)])], ASPECT);
        let s = spans(&plan, 10.0, 0.0, &[], |_| 92.0, &[]);
        assert!(s.len() == 1 && s[0].from < 1.7 && s[0].to > 2.1, "{s:?}");
        let s = spans(&plan, 11.9, 0.0, &[], |_| 92.0, &[]);
        assert!(s.iter().all(|s| s.from >= COME), "{s:?}");
    }

    /// The lid opens by the hand, shuts and opens again: the hand goes from it to the pad in one
    /// movement, through nothing, and is never under a lid that comes down.
    #[test]
    fn it_goes_from_the_lid_to_the_pad_in_one_movement() {
        let (model, lid, pose) = hand();
        let key = |at: f64, deg: f32, takes: f64| crate::FoldMarker { at, pose: crate::DuoPose::Open, fold_deg: deg, duration: takes, turned: false };
        let keys = [key(0.0, 0.0, 0.05), key(1.0, 92.0, 1.5), key(9.0, 0.0, 1.0), key(12.0, 100.0, 1.4)];
        let path = track(&(0..1200).map(|i| (i as f32 / 60.0, 0.5 + 0.4 * (i as f32 / 20.0).sin(), 0.5)).collect::<Vec<_>>());
        let plan = Plan::new(Some(&path), None, &[], ASPECT);
        let mut bad = Vec::new();
        for (size, left) in [(DeviceSize::Laptop, false), (DeviceSize::Laptop, true), (DeviceSize::Laptop16, false)] {
            let r = rig(size);
            let angle = |t: f64| laptop::lid_opened_by_hand(&keys, r.base.rest_deg(), t, |_| 0.0) * r.base.rest_deg();
            let moves: Vec<[f64; 2]> = keys.iter().map(|k| [k.at, k.at + k.duration]).collect();
            let opened = lid_hand::openings(&[0.0, 1.0, 9.0, 12.0], angle);
            assert_eq!(opened.len(), 2);
            let on = spans(&plan, 0.0, 0.0, &moves, angle, &opened);
            assert_eq!(on.len(), 2, "{on:?}");
            assert!(on.iter().all(|s| s.lid.is_some()), "{on:?}");
            let at_lid = |t: f64| lid_hand::placement(&r.d, &r.base, r.unit, &opened, angle, t, true);
            let hand_at = |t: f64| placement(&r.base, &r.pad, r.unit, &plan, &on, 0.0, t, left, at_lid).or_else(|| at_lid(t).map(Into::into));
            for s in &on {
                let let_go = s.lid.unwrap();
                let way: Vec<Vec3> = (-20..100).map(|i| hand_at(let_go + i as f64 / 60.0).expect("it is there all the way").arm.ball).collect();
                for w in way.windows(3) {
                    let jump = (w[2] - w[1] - (w[1] - w[0])).length() / r.unit * 1000.0;
                    assert!(jump < 7.0, "a jump of {jump:.1} mm");
                }
                for i in 0..=14 {
                    let t = let_go + TURN * i as f64 / 14.0;
                    let at = hand_at(t).unwrap();
                    let joints = at.pose(&lid, Some(&pose), None);
                    let skin = at.vertices(&model, &joints, &r.base, r.unit, left);
                    if let Some(what) = r.hits(&skin, &model.pointing_as(&joints)) {
                        bad.push(format!("{size:?} left {left}, {:.2} s after the lid: {what}", t - let_go));
                    }
                }
            }
            for i in 0..1260 {
                let t = i as f64 / 60.0;
                let there = on.iter().any(|s| t >= s.lid.unwrap() && t < s.to + LEAVE);
                assert!(!there || angle(t) > 60.0, "under a lid at {:.0} degrees at {t:.2} s", angle(t));
            }
        }
        assert!(bad.is_empty(), "{}", bad.join("\n"));
    }
}
