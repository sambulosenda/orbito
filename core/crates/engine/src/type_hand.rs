//! Two hands that type on a laptop: each key by the finger a typist has for it, on the moment.
//!
//! The hands rest over the home row, in the poses `tools/hands/keyboard.py` fitted to it. A finger
//! reaches some of the way to a key in another row by itself; its hand goes the rest, so that at
//! each press the finger is on its key exactly. All that is typed is known beforehand (`Plan`), so
//! any moment can be asked for by itself.
use crate::hand::wander;
use crate::laptop::{self, key, LaptopBase};
use crate::lid_hand::Arm;
use crate::mesh::PhoneDims;
use crate::pad_hand::LaptopHand;
use glam::{Mat4, Vec2, Vec3};

/// How long the hands take to come and to leave, or to go to the keys from the trackpad.
pub const COME: f64 = 0.70;
/// They stay through a pause this long, and this much longer than there is typing.
const PAUSE: f64 = 2.6;
const BEFORE: f64 = 0.35;
const AFTER: f64 = 0.55;

/// As `tools/hands/keyboard.py` fitted the poses: the arm's tilt over level, the palm's, the arm's
/// way in from the side (degrees); the ball of the index over its key; the thumb's tip from the
/// index's, right and ahead; how far each finger reaches by itself, thumb first (metres).
const SLOPE: f32 = 4.0;
const ROLL: f32 = 8.0;
const YAW: f32 = 16.0;
const BALL: f32 = 0.00714;
const PITCH: f32 = 0.0188;
/// How many poses the file has after the first.
pub const POSES: usize = 8;
const ASIDE: f32 = -0.011;
const THUMB: Vec2 = Vec2::new(-0.013, -0.034);
const OUT: [f32; 5] = [0.0, 0.011, 0.012, 0.011, 0.003];
const IN: [f32; 5] = [0.0, -0.011, -0.012, -0.011, -0.008];

/// How far a key goes down, and the finger with it (metres).
pub const TRAVEL: f32 = 0.0009;

/// What is held down with a key.
pub const COMMAND: u8 = 1;
pub const CONTROL: u8 = 2;
pub const OPTION: u8 = 4;
pub const SHIFT: u8 = 8;

/// A key pressed: when (the recording's seconds), what it types (or one of `laptop::key`'s) and
/// what is held with it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TypedKey {
    pub t: f64,
    pub key: char,
    pub held: u8,
}

fn ease(x: f64) -> f32 {
    let x = x.clamp(0.0, 1.0) as f32;
    x * x * (3.0 - 2.0 * x)
}

/// One finger's press: 0 the thumb to 4 the little finger.
#[derive(Clone, Copy, Debug)]
struct Press {
    from: f64,
    to: f64,
    key: char,
    finger: usize,
}

impl Press {
    /// How far down the key is at `t` (0..1).
    fn down(&self, t: f64) -> f32 {
        ease((t - self.from + 0.06) / 0.055) * (1.0 - ease((t - self.to) / 0.09))
    }
}

/// All that is typed, by the hand that types it: the left's and the right's.
#[derive(Clone, Debug, Default)]
pub struct Plan {
    hands: [Vec<Press>; 2],
    busy: Vec<[f64; 2]>,
}

/// The key a character is on, and whether it takes shift.
fn unshifted(c: char) -> (char, bool) {
    const PAIRS: &str = "~`!1@2#3$4%5^6&7*8(9)0_-+={[}]|\\:;\"'<,>.?/";
    if c.is_ascii_uppercase() { return (c.to_ascii_lowercase(), true) }
    let all: Vec<char> = PAIRS.chars().collect();
    if let Some(p) = all.chunks(2).find(|p| p[0] == c) { return (p[1], true) }
    // (as a phone's or a word processor's text has them)
    match c {
        '’' | '‘' => ('\'', false),
        '“' | '”' => ('\'', true),
        '–' | '—' => ('-', false),
        '…' => ('.', false),
        '\r' => (key::RETURN, false),
        c => (c, false),
    }
}

/// Whose key it is: the right hand's or the left's, and which finger's.
fn finger(k: char) -> Option<(bool, usize)> {
    Some(match k {
        '`' | '1' | 'q' | 'a' | 'z' | key::TAB | key::ESC | key::SHIFT_LEFT | key::CONTROL => (false, 4),
        '2' | 'w' | 's' | 'x' | key::OPTION => (false, 3),
        '3' | 'e' | 'd' | 'c' => (false, 2),
        '4' | '5' | 'r' | 't' | 'f' | 'g' | 'v' | 'b' => (false, 1),
        '6' | '7' | 'y' | 'u' | 'h' | 'j' | 'n' | 'm' => (true, 1),
        '8' | 'i' | 'k' | ',' | key::UP | key::DOWN => (true, 2),
        '9' | 'o' | 'l' | '.' => (true, 3),
        '0' | '-' | '=' | 'p' | '[' | ']' | '\\' | ';' | '\'' | '/' | key::DELETE | key::RETURN | key::SHIFT_RIGHT => (true, 4),
        key::LEFT => (true, 1),
        key::RIGHT => (true, 3),
        ' ' => (true, 0),
        key::COMMAND_LEFT => (false, 0),
        key::COMMAND_RIGHT => (true, 0),
        _ => return None,
    })
}

impl Plan {
    pub fn new(keys: &[TypedKey]) -> Plan {
        let mut keys: Vec<TypedKey> = keys.iter().copied().filter(|k| k.t.is_finite()).collect();
        keys.sort_by(|a, b| a.t.total_cmp(&b.t));
        let mut plan = Plan::default();
        let mut last_right = false;
        for k in keys {
            let (which, shifted) = unshifted(k.key);
            let Some((mut right, finger)) = finger(which) else { continue };
            // Space is the thumb's of the hand that is free.
            if which == ' ' { right = !last_right }
            last_right = right;
            let held = k.held | if shifted { SHIFT } else { 0 };
            // What is held is the other hand's to hold (control and option are only on the left).
            let mut hold = |right: bool, key: char, finger: usize| {
                let on = &mut plan.hands[right as usize];
                // (with time to get there from what the hand did before)
                let from = on.last().map_or(k.t - 0.11, |p| (k.t - 0.11).max(p.from + 0.085)).min(k.t - 0.02);
                let press = Press { from, to: k.t + 0.09, key, finger };
                match on.last_mut().filter(|p| p.key == key && press.from - p.to < 0.16) {
                    Some(p) => p.to = press.to,
                    None => on.push(press),
                }
            };
            if held & SHIFT != 0 { hold(!right, if right { key::SHIFT_LEFT } else { key::SHIFT_RIGHT }, 4) }
            if held & COMMAND != 0 { hold(!right, if right { key::COMMAND_LEFT } else { key::COMMAND_RIGHT }, 0) }
            if held & CONTROL != 0 { hold(false, key::CONTROL, 4) }
            if held & OPTION != 0 { hold(false, key::OPTION, 3) }
            plan.hands[right as usize].push(Press { from: k.t, to: k.t + 0.07, key: which, finger });
            match plan.busy.last_mut() {
                Some(l) if k.t - l[1] < PAUSE => l[1] = k.t,
                _ => plan.busy.push([k.t, k.t]),
            }
        }
        for hand in &mut plan.hands {
            hand.sort_by(|a, b| a.from.total_cmp(&b.from));
            // One press is over before the next begins, but for two fingers down at once.
            for i in 1..hand.len() {
                let next = hand[i].from;
                let p = &mut hand[i - 1];
                if next - p.from > 0.03 { p.to = p.to.min(next - 0.02).max(p.from + 0.01) }
            }
        }
        plan
    }

    pub fn is_empty(&self) -> bool {
        self.busy.is_empty()
    }

    /// The keys that are down at `t` (the recording's seconds), and how far (0..1), the furthest first.
    pub fn down(&self, t: f64) -> Vec<(char, f32)> {
        let mut out: Vec<(char, f32)> = Vec::new();
        for p in self.hands.iter().flatten().filter(|p| t > p.from - 0.1 && t < p.to + 0.1) {
            let k = p.down(t);
            match out.iter_mut().find(|o| o.0 == p.key) {
                Some(o) => o.1 = o.1.max(k),
                None => out.push((p.key, k)),
            }
        }
        out.retain(|o| o.1 > 0.0);
        out.sort_by(|a, b| b.1.total_cmp(&a.1));
        out
    }
}

/// The times the hands are on the keys, in the video's seconds: `offset` is the recording's time
/// at 0. Not before `from`, nor with the lid (`angle`, how far open it is) in the way.
pub fn spans(plan: &Plan, offset: f64, from: f64, angle: impl Fn(f64) -> f32) -> Vec<[f64; 2]> {
    plan.busy.iter()
        .map(|b| [(b[0] - offset - BEFORE).max(from + COME), b[1] - offset + AFTER])
        .filter(|s| s[1] - s[0] > 0.2 && [s[0] - COME, s[0], s[1]].iter().all(|t| angle(*t) >= crate::pad_hand::CLEAR))
        .collect()
}

/// A hand's way straight from the screen it touched to the keys, or back: over `from`...`to`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Crossing {
    pub from: f64,
    pub to: f64,
    /// Which touch it goes from, or to.
    pub touch: usize,
    pub to_keys: bool,
}

/// One time a hand is at the screen, away from the keys: for the touches `first`...`last`.
#[derive(Clone, Copy, Debug)]
struct Trip {
    from: f64,
    to: f64,
    first: usize,
    last: usize,
}

/// How one hand shares its time between a laptop's screen and its keys, in the video's seconds.
#[derive(Clone, Debug, Default)]
pub struct Turns {
    /// Which of the touches it plays.
    pub plays: Vec<bool>,
    trips: Vec<Trip>,
    crossings: Vec<Crossing>,
}

/// Where a hand is at a moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Turn {
    /// Crossing, and how far it is to the keys.
    Crossing(Crossing, f32),
    /// At the screen, for these touches (the first and the last).
    Screen(usize, usize),
    /// On the keys, or neither has to do with the other.
    Own,
}

impl Turns {
    /// `touches` are the hand's, from when to when, in order; `spans` when hands type. It goes to
    /// the screen and back between its keys where there is time to; else it doesn't play the touch.
    pub fn new(plan: &Plan, right: bool, spans: &[[f64; 2]], offset: f64, touches: &[[f64; 2]]) -> Turns {
        /// The least a crossing takes, and how close to a key it may start and end.
        const QUICK: f64 = 0.28;
        const OFF: f64 = 0.08;
        let (comes, goes) = (crate::hand::POINT_IN, crate::hand::POINT_OUT);
        let mut turns = Turns { plays: vec![true; touches.len()], ..Turns::default() };
        if spans.is_empty() { return turns }
        // Its keys, each with the span it is in.
        let keys: Vec<([f64; 2], [f64; 2])> = plan.hands[right as usize].iter()
            .map(|p| [p.from - offset, p.to - offset])
            .filter_map(|k| Some((k, *spans.iter().find(|s| k[0] >= s[0] && k[0] <= s[1])?)))
            .collect();
        'again: loop {
            (turns.trips, turns.crossings) = (Vec::new(), Vec::new());
            let plays: Vec<usize> = (0..touches.len()).filter(|i| turns.plays[*i]).collect();
            for (n, &i) in plays.iter().enumerate() {
                let [begin, end] = touches[i];
                let near = |j: Option<&usize>| j.map(|j| touches[*j]);
                let (before, after) = (near(n.checked_sub(1).and_then(|n| plays.get(n))), near(plays.get(n + 1)));
                let mid = (begin + end) / 2.0;
                let next = keys.partition_point(|k| k.0[0] < mid);
                // The key before it that the hand comes from, and the one after it that it goes to.
                let last = next.checked_sub(1).map(|k| keys[k]).filter(|(k, s)| s[1] + COME > begin - comes && before.is_none_or(|b| b[1] < k[0]));
                let then = keys.get(next).copied().filter(|(k, s)| s[0] - COME < end + goes && after.is_none_or(|a| a[0] > k[0]));
                let mut trip = Trip { from: begin - comes, to: end + goes, first: i, last: i };
                // (it doesn't go to the keys only to rest there)
                for s in spans.iter().filter(|s| s[0] - COME < end + goes && s[1] + COME > begin - comes) {
                    if last.is_none() && before.is_none_or(|b| b[1] + goes < s[0] - COME) { trip.from = trip.from.min(s[0] - COME) }
                    if then.is_none() && after.is_none_or(|a| a[0] - comes > s[1] + COME) { trip.to = trip.to.max(s[1] + COME) }
                }
                if let Some((key, span)) = last {
                    let to = begin - crate::hand::P_PRESS;
                    let from = (to - COME).min(span[1]).max(key[1] + OFF);
                    if to - from < QUICK { turns.plays[i] = false; continue 'again }
                    turns.crossings.push(Crossing { from, to, touch: i, to_keys: false });
                    trip.from = from;
                }
                if let Some((key, span)) = then {
                    let from = end + crate::hand::P_LIFT;
                    let to = (from + COME).max(span[0]).min(key[0] - OFF);
                    if to - from < QUICK { turns.plays[i] = false; continue 'again }
                    turns.crossings.push(Crossing { from: from.max(to - COME), to, touch: i, to_keys: true });
                    trip.to = to;
                }
                match turns.trips.last_mut() {
                    // (one time there for touches with no key between)
                    Some(t) if last.is_none() && trip.from < t.to => (t.to, t.last) = (trip.to, i),
                    _ => turns.trips.push(trip),
                }
            }
            return turns;
        }
    }

    pub fn at(&self, t: f64) -> Turn {
        if let Some(c) = self.crossings.iter().find(|c| t >= c.from && t < c.to) {
            let k = ease((t - c.from) / (c.to - c.from));
            return Turn::Crossing(*c, if c.to_keys { k } else { 1.0 - k });
        }
        self.trips.iter().find(|x| t >= x.from && t < x.to).map_or(Turn::Own, |x| Turn::Screen(x.first, x.last))
    }
}

/// A laptop's keyboard, as the hands need it.
pub struct Keyboard<'a> {
    pub dims: &'a PhoneDims,
    pub base: &'a LaptopBase,
    /// Device units to a metre of hand.
    pub unit: f32,
}

impl Keyboard<'_> {
    /// Where the index fingertip of a hand rests: across, and along from the deck's back edge. (A
    /// left hand is worked out as the right one it is the mirror image of.)
    fn home(&self, right: bool) -> Vec2 {
        let (at, _) = laptop::key_place(self.dims, if right { 'j' } else { 'f' }).unwrap_or_default();
        Vec2::new(at.x * if right { 1.0 } else { -1.0 }, at.y)
    }

    /// How far the hand goes from home for a press, right and ahead, and which way its finger
    /// reaches: the pose for it, or none.
    fn reach(&self, p: &Press, right: bool) -> (Vec2, Option<usize>) {
        let Some((at, half)) = laptop::key_place(self.dims, p.key) else { return (Vec2::ZERO, None) };
        let home = self.home(right);
        let want = Vec2::new(at.x * if right { 1.0 } else { -1.0 } - home.x, home.y - at.y);
        let (rest, row) = if p.finger == 0 { (THUMB * self.unit, 0.0) } else {
            let rest = Vec2::X * PITCH * (p.finger - 1) as f32 * self.unit;
            // (the arrows and what else is off the rows by less than half of one are in one)
            let rows = want.y / (PITCH * self.unit);
            (rest, if rows > 0.4 { 1.0 } else if rows < -0.4 { -1.0 } else { 0.0 })
        };
        let own = Vec2::Y * self.unit * if row > 0.0 { OUT[p.finger] } else if row < 0.0 { IN[p.finger] } else { 0.0 };
        // The index reaches to the side for what lies between the hands.
        let aside = p.finger == 1 && want.x - rest.x < -0.4 * PITCH * self.unit;
        let own = own + Vec2::X * if aside { ASIDE * self.unit } else { 0.0 };
        let pose = match (aside, row) {
            (true, r) => Some(if r > 0.0 { 3 } else if r < 0.0 { 4 } else { 2 }),
            (_, r) => if r > 0.0 { Some(0) } else if r < 0.0 { Some(1) } else { None },
        };
        let mut go = want - rest - own;
        // A wide key is pressed wherever on it the finger comes.
        let room = (half - 0.0075 * self.unit).max(0.0);
        go.x -= go.x.clamp(-room, room);
        (go, pose)
    }

    /// Where the hand has gone from home at `t`: at each press where that is made.
    fn gone(&self, presses: &[Press], right: bool, t: f64) -> Vec2 {
        const LEAD: f64 = 0.02;
        let next = presses.partition_point(|p| p.from - LEAD <= t);
        let last = next.checked_sub(1).map(|i| &presses[i]);
        let after = presses.get(next);
        let from = last.map_or(Vec2::ZERO, |p| self.reach(p, right).0);
        let to = after.map_or(Vec2::ZERO, |p| self.reach(p, right).0);
        let free = last.map_or(f64::NEG_INFINITY, |p| p.to + 0.01);
        match after.map(|p| p.from - LEAD) {
            // With time to spare it goes home between.
            Some(due) if due - free < 0.9 => {
                let start = free.max(due - 0.34).min(due - 0.06);
                from.lerp(to, ease((t - start) / (due - start).max(1e-3)))
            }
            due => {
                let back = from * (1.0 - ease((t - free - 0.10) / 0.42));
                back + due.map_or(Vec2::ZERO, |due| to * ease((t - due + 0.34) / 0.34))
            }
        }
    }

    /// A hand on the keys at `t` (the recording's seconds), or on its way there through the air
    /// (`off`: 0 on them, 1 out of the picture).
    fn hand(&self, plan: &Plan, right: bool, t: f64, off: f64, leaving: bool) -> LaptopHand {
        let (up, front) = (self.base.up(), self.base.dir());
        let presses = &plan.hands[right as usize];
        let seed = if right { 5.0 } else { 0.0 };
        let (mut to, mut raised, mut down) = ([[0.0f32; 6]; 5], [0.0f32; 6], [0.0f32; 6]);
        let mut push = 0.0f32;
        for (i, p) in presses.iter().enumerate().filter(|(_, p)| t > p.from - 0.5 && t < p.to + 0.5) {
            let f = p.finger + 1;
            // (off this key before it is on its next)
            let next = presses[i + 1..].iter().find(|n| n.finger == p.finger && n.key != p.key).map_or(1.0, |n| n.from - 0.02 - p.to);
            let last = (next - 0.03).clamp(0.0, 0.03);
            let going = ease((t - p.from + 0.16) / 0.13) * (1.0 - ease((t - p.to - last) / (next - last).clamp(0.02, 0.18)));
            if let Some(pose) = self.reach(p, right).1 { to[pose][f] = to[pose][f].max(going) }
            // It is lifted as it goes, and struck down.
            raised[f] = raised[f].max(0.62 * ease((t - p.from + 0.18) / 0.10) * (1.0 - ease((t - p.from + 0.065) / 0.055)));
            let on = p.down(t);
            down[f] = down[f].max(on);
            push = push.max(on);
        }
        // The rest hover, never quite still, and go a little with the one beside them.
        let go = |w: [f32; 6]| -> [f32; 6] { std::array::from_fn(|f| if f < 2 { w[f] } else {
            let beside = w[f - 1].max(*w.get(f + 1).unwrap_or(&0.0));
            w[f].max(if f == 2 { *w.get(3).unwrap_or(&0.0) } else { beside } * 0.28 * (1.0 - down[f]))
        }) };
        for w in &mut to[..2] { *w = go(*w) }
        // The thumb goes along with the index, out of the other hand's way.
        for w in &mut to[2..] { w[1] = w[2] * (1.0 - down[1]) }
        // This hand's too when it is the other that comes across, and it makes room.
        let mut room = 0.0f32;
        for p in plan.hands[!right as usize].iter().filter(|p| p.finger == 1 && t > p.from - 0.5 && t < p.to + 0.5) {
            if self.reach(p, !right).1.is_some_and(|pose| pose >= 2) {
                let across = ease((t - p.from + 0.19) / 0.13) * (1.0 - ease((t - p.to - 0.05) / 0.18));
                to[2][1] = to[2][1].max(across * (1.0 - down[1]));
                room = room.max(across * 0.006 * (1.0 - push));
            }
        }
        let raised: [f32; 6] = std::array::from_fn(|f| if f == 0 { 0.0 } else {
            let hover = 0.24 + 0.10 * wander(t, seed + f as f64 * 1.7);
            raised[f].max(hover) * (1.0 - down[f])
        });

        let (gone, high) = if leaving {
            let x = off as f32;
            (x * x * (0.35 + 0.65 * x), ease(off / 0.45))
        } else {
            let x = ((off - 0.16) / 0.84).max(0.0) as f32;
            (x * x * (0.35 + 0.65 * x), ease(off / 0.62))
        };
        const LAG: [f64; 6] = [0.0, 0.05, 0.0, 0.03, 0.06, 0.09];
        let loose = LAG.map(|lag| if leaving { ease((off - lag) / 0.5) } else { ease((off - 0.12 + lag) / 0.5) });
        let keys = [to[0], to[1], to[2], to[3], to[4], raised, [0.0, down[1], 0.0, 0.0, 0.0, 0.0], loose];

        let at = self.home(right) + Vec2::new(1.0, -1.0) * (self.gone(presses, right, t) + Vec2::X * room * self.unit + 0.0012 * self.unit * Vec2::new(wander(t, seed + 0.3), wander(t, seed + 0.9)) * (1.0 - push));
        let mut arm = Arm { ball: Vec3::ZERO, yaw: YAW.to_radians(), slope: SLOPE.to_radians(), roll: (-ROLL - 180.0).to_radians() };
        // The caps stand a hair under the deck. The hand gives a little with each press.
        let height = BALL - 0.0002 + 0.0012 * (1.0 - push) - TRAVEL * push + 0.050 * high;
        arm.ball = self.base.point(at.x, at.y, 0.0) + up * height * self.unit + (front * 0.36 - arm.level(self.base) * 0.10 + up * 0.03) * gone * self.unit;
        LaptopHand::on_keys(arm, keys)
    }

    /// The hands of the laptop at `t` (the video's seconds): the one that does everything else (the
    /// `left` one, or the right) and the one that only types. `other` is what the first does when
    /// it isn't typing; it goes to the keys from there, and back. `turns` are both hands' at the
    /// screen, and `there` where the first (0) or the other is at it as a crossing starts or ends.
    #[allow(clippy::too_many_arguments)]
    pub fn hands(&self, plan: &Plan, spans: &[[f64; 2]], offset: f64, t: f64, left: bool, other: impl Fn(f64) -> Option<LaptopHand>, turns: &[Turns; 2], there: impl Fn(usize, &Crossing) -> Mat4) -> [Option<LaptopHand>; 2] {
        let own = self.own_hands(plan, spans, offset, t, left, other);
        std::array::from_fn(|i| match turns[i].at(t) {
            Turn::Own => own[i],
            Turn::Screen(..) => None,
            Turn::Crossing(c, k) => Some(self.hand(plan, left == (i == 1), t + offset, 0.0, !c.to_keys).from_screen(there(i, &c), k)),
        })
    }

    fn own_hands(&self, plan: &Plan, spans: &[[f64; 2]], offset: f64, t: f64, left: bool, other: impl Fn(f64) -> Option<LaptopHand>) -> [Option<LaptopHand>; 2] {
        let Some(&[from, to]) = spans.iter().find(|s| t >= s[0] - COME && t < s[1] + COME) else { return [other(t), None] };
        let at = t + offset;
        let leaving = t > to;
        let off = if leaving { (t - to) / COME } else { ((from - t) / COME).max(0.0) };
        let near = (off > 0.0).then(|| other(if leaving { to + COME } else { from - COME })).flatten();
        let first = match near {
            Some(there) => there.toward(self.hand(plan, !left, at, 0.0, leaving), ease(1.0 - off), self.base.up(), self.unit),
            None => self.hand(plan, !left, at, off, leaving),
        };
        // (not both on one beat)
        let later = if leaving { off * 1.06 } else { (off * 1.10).min(1.0) };
        [Some(first), (later < 1.0).then(|| self.hand(plan, left, at, later, leaving))]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hand::{HandModel, Pointer};
    use crate::mesh::DeviceSize;

    fn typed(text: &str, start: f64, rate: f64) -> Vec<TypedKey> {
        text.chars().enumerate().map(|(i, key)| TypedKey { t: start + i as f64 / rate, key, held: 0 }).collect()
    }

    struct Rig {
        d: PhoneDims,
        base: LaptopBase,
        unit: f32,
    }

    fn rig(size: DeviceSize) -> Rig {
        let d = laptop::dims(1512.0 / 982.0, size);
        Rig { base: d.base.unwrap(), unit: 2.0 * d.half_h * d.hardware_scale / 0.212, d }
    }

    impl Rig {
        fn keyboard(&self) -> Keyboard<'_> {
            Keyboard { dims: &self.d, base: &self.base, unit: self.unit }
        }
        /// Across, along from the deck's back edge (device units) and over the deck (mm).
        fn on_deck(&self, p: Vec3) -> (f32, f32, f32) {
            let v = p - self.base.point(0.0, 0.0, 0.0);
            (p.x, v.dot(self.base.dir()), v.dot(self.base.up()) / self.unit * 1000.0)
        }
    }

    fn hand() -> (HandModel, Pointer, Pointer) {
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let read = |name: &str| Pointer::parse(&std::fs::read_to_string(dir.join(name)).unwrap()).unwrap();
        (HandModel::load(&dir.join("hand_r.glb")).unwrap(), read("lid.txt"), read("keyboard.txt"))
    }

    const SIZES: [DeviceSize; 4] = [DeviceSize::Laptop, DeviceSize::Laptop16, DeviceSize::LaptopOled, DeviceSize::Laptop16Oled];

    #[test]
    fn a_key_is_down_while_it_is_typed_and_up_after() {
        let plan = Plan::new(&typed("aL", 1.0, 2.0));
        assert_eq!(plan.down(1.02), vec![('a', 1.0)]);
        assert!(plan.down(1.3).is_empty());
        // A capital has shift down with it.
        let mut two: Vec<char> = plan.down(1.52).into_iter().map(|k| k.0).collect();
        two.sort();
        assert_eq!(two, { let mut v = vec!['l', key::SHIFT_LEFT]; v.sort(); v });
    }

    #[test]
    fn every_key_that_can_be_typed_has_a_place_and_a_finger() {
        for size in SIZES {
            let d = rig(size).d;
            let all = (' '..='~').chain(['\n', '\t', key::DELETE, key::ESC, key::LEFT, key::RIGHT, key::UP, key::DOWN, key::SHIFT_RIGHT, key::COMMAND_LEFT, key::COMMAND_RIGHT, key::CONTROL, key::OPTION, key::SHIFT_LEFT]);
            for c in all {
                let (k, _) = unshifted(c);
                assert!(finger(k).is_some(), "no finger for {c:?}");
                let (at, _) = laptop::key_place(&d, k).unwrap_or_else(|| panic!("no key for {c:?}"));
                assert!(at.x.abs() < d.half_w && at.y > 0.0 && at.y < d.base.unwrap().depth, "{c:?} at {at}");
            }
        }
        assert_eq!(unshifted('?'), ('/', true));
        assert_eq!(unshifted('A'), ('a', true));
    }

    #[test]
    fn at_each_press_the_finger_is_on_its_key_and_no_hand_is_in_the_laptop() {
        let (model, lid, keys) = hand();
        assert_eq!(keys.poses.len(), POSES);
        let list = typed("The quick brown fox jumps over 13 lazy dogs? [Yes] & 48 = 57, \"zip\"\n", 2.0, 6.0);
        let plan = Plan::new(&list);
        let mut bad = Vec::new();
        for size in [DeviceSize::Laptop, DeviceSize::Laptop16Oled] {
            let r = rig(size);
            let on = spans(&plan, 0.0, 0.0, |_| 92.0);
            assert_eq!(on.len(), 1);
            for (right, press) in [false, true].into_iter().flat_map(|right| plan.hands[right as usize].iter().map(move |p| (right, p))) {
                let t = press.from + 0.005;
                let [first, second] = r.keyboard().hands(&plan, &on, 0.0, t, false, |_| None, &Default::default(), |_, _| Mat4::IDENTITY);
                let o = if right { first } else { second }.unwrap();
                let joints = o.pose(&lid, None, Some(&keys));
                let skin = o.vertices(&model, &joints, &r.base, r.unit, !right);
                let low = model.tip(press.finger + 1).iter().map(|&i| r.on_deck(Vec3::from(skin[i as usize].pos))).min_by(|a, b| a.2.total_cmp(&b.2)).unwrap();
                let (at, half) = laptop::key_place(&r.d, press.key).unwrap();
                let tall = 0.5 * PITCH * r.unit;
                if (low.0 - at.x).abs() > half || (low.1 - at.y).abs() > tall || low.2.abs() > 2.5 {
                    bad.push(format!("{size:?} {:?} by finger {} at {t:.2}: {:.1} mm right, {:.1} near, {:.1} over", press.key, press.finger + 1, (low.0 - at.x) / r.unit * 1000.0, (low.1 - at.y) / r.unit * 1000.0, low.2));
                }
                let own = model.pointing_as(&joints);
                let deep = skin.iter().zip(&own).step_by(5).filter(|(_, own)| own.pos[0] > -0.42).map(|(v, _)| (r.on_deck(Vec3::from(v.pos)), v.pos[2])).filter(|(p, _)| p.0.abs() < r.d.half_w && p.1 > 0.0 && p.1 < r.base.depth);
                let (mut deck, mut screen) = (f32::MAX, f32::MAX);
                for (p, z) in deep { deck = deck.min(p.2); screen = screen.min((z - r.d.screen_z) / r.unit * 1000.0); }
                if deck < -2.5 || screen < 8.0 { bad.push(format!("{size:?} {:?} at {t:.2}: {deck:.1} mm over the deck, {screen:.0} from the screen", press.key)) }
            }
        }
        assert!(bad.is_empty(), "{} of them\n{}", bad.len(), bad.join("\n"));
    }

    #[test]
    fn the_hands_never_jump_nor_run_into_each_other() {
        let (model, lid, keys) = hand();
        let r = rig(DeviceSize::Laptop);
        let list: Vec<_> = typed("hybrid gym bug? ", 2.0, 8.0).into_iter().chain(typed("more", 9.0, 5.0)).collect();
        let plan = Plan::new(&list);
        let on = spans(&plan, 0.0, 0.0, |_| 92.0);
        assert_eq!(on.len(), 2, "{on:?}");
        let mut before: [Option<LaptopHand>; 2] = [None; 2];
        let mut t = 0.9;
        let mut bad = Vec::new();
        while t < 11.5 {
            let now = r.keyboard().hands(&plan, &on, 0.0, t, false, |_| None, &Default::default(), |_, _| Mat4::IDENTITY);
            for (a, b) in before.iter().zip(&now) {
                if let (Some(a), Some(b)) = (a, b) {
                    let step = (a.arm.ball - b.arm.ball).length() / r.unit;
                    let turn = a.keys.as_flattened().iter().zip(b.keys.as_flattened()).fold(0.0f32, |m, (a, b)| m.max((a - b).abs()));
                    // (a quick typist's hand goes a metre a second)
                    if step > 0.010 || turn > 0.30 { bad.push(format!("at {t:.3} s: {:.1} mm, {turn:.2} of a pose", step * 1000.0)) }
                }
            }
            before = now;
            t += 1.0 / 240.0;
        }
        for i in 0..20 {
            let t = 2.0 + i as f64 * 0.1;
            let hands = r.keyboard().hands(&plan, &on, 0.0, t, false, |_| None, &Default::default(), |_, _| Mat4::IDENTITY);
            let limbs = |o: LaptopHand, left: bool| -> Vec<_> { model.pointing_limbs(&o.pose(&lid, None, Some(&keys))).iter().map(|l| l.transformed(&o.arm.place(&r.base, r.unit, left), r.unit)).collect() };
            let (a, b) = (limbs(hands[0].unwrap(), false), limbs(hands[1].unwrap(), true));
            let along = |l: &crate::hand::Limb| { let (a, b) = (l.a, l.b); (0..=8).map(move |i| a.lerp(b, i as f32 / 8.0)).collect::<Vec<_>>() };
            let mut gap = (f32::MAX, 0.0, 0.0);
            for (a, b) in a.iter().flat_map(|a| b.iter().map(move |b| (a, b))) {
                let far = along(a).iter().flat_map(|p| along(b).into_iter().map(move |q| p.distance(q))).fold(f32::MAX, f32::min) - a.r - b.r;
                if far < gap.0 { gap = (far, a.part, b.part) }
            }
            // (their skins may touch: limbs are a little stouter than fingers)
            if gap.0 / r.unit * 1000.0 < -3.0 { bad.push(format!("at {t:.2} s the hands are {:.0} mm into each other: {} and {}", -gap.0 / r.unit * 1000.0, gap.1, gap.2)) }
        }
        assert!(bad.is_empty(), "{} of them\n{}", bad.len(), bad.join("\n"));
    }

    #[test]
    fn it_types_with_the_other_hand_on_shift_and_waits_for_the_lid() {
        let plan = Plan::new(&[TypedKey { t: 1.0, key: 'A', held: 0 }, TypedKey { t: 5.0, key: 'k', held: COMMAND }]);
        assert!(plan.hands[1].iter().any(|p| p.key == key::SHIFT_RIGHT && p.from < 1.0 && p.to > 1.0), "{plan:?}");
        assert!(plan.hands[0].iter().any(|p| p.key == key::COMMAND_LEFT && p.finger == 0), "{plan:?}");
        assert_eq!(spans(&plan, 0.0, 0.0, |t| if t < 3.0 { 20.0 } else { 92.0 }).len(), 1);
        assert!(Plan::new(&[]).is_empty());
        assert!(Plan::new(&[TypedKey { t: 1.0, key: '語', held: 0 }]).is_empty());
    }

    #[test]
    fn a_hand_that_touches_the_screen_keeps_out_of_the_laptop() {
        let (model, ..) = hand();
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let pointer = Pointer::parse(&std::fs::read_to_string(dir.join("pointer.txt")).unwrap()).unwrap();
        let mut own = model.pointing(&pointer).0.vertices;
        crate::lid_hand::lengthen(&mut own);
        let mut bad = Vec::new();
        for size in [DeviceSize::Laptop, DeviceSize::Laptop16Oled] {
            let r = rig(size);
            for (x, y, left, away) in (0..5).flat_map(|x| (0..5).flat_map(move |y| [false, true].into_iter().flat_map(move |l| [0.0, 0.3, 1.0].map(|a| (0.03 + x as f32 * 0.235, 0.03 + y as f32 * 0.235, l, a))))) {
                let pose = crate::hand::PointerPose { at: [x, y], lift: if away > 0.0 { 1.0 } else { 0.0 }, away, press: 0.0 };
                let place = crate::hand::laptop_placement(&own, pose, r.d.screen_half(), r.d.screen_z, r.unit, left, &r.base);
                let (mut deck, mut glass) = (f32::MAX, f32::MAX);
                for v in own.iter().step_by(3) {
                    let p = place.transform_point3(Vec3::from(v.pos));
                    let (x, along, over) = r.on_deck(p);
                    if x.abs() < r.d.half_w && along > 0.0 && along < r.base.depth { deck = deck.min(over) }
                    glass = glass.min((p.z - r.d.screen_z) / r.unit * 1000.0);
                }
                if deck < 0.0 || glass < -4.0 { bad.push(format!("{size:?} at {x:.2} {y:.2} left {left} away {away}: {deck:.1} mm over the deck, {glass:.1} over the glass")) }
            }
        }
        assert!(bad.is_empty(), "{} of them\n{}", bad.len(), bad.join("\n"));
    }

    #[test]
    fn a_hand_goes_straight_from_the_screen_to_the_keys_and_back() {
        // "jump" is the right hand's: j, u, m, p at 5.0, 5.2, 5.4, 5.6 s.
        let plan = Plan::new(&typed("jump", 5.0, 5.0));
        let on = spans(&plan, 0.0, 0.0, |_| 100.0);
        let turns = |touches: &[[f64; 2]]| Turns::new(&plan, true, &on, 0.0, touches);
        // Long before: it leaves the picture between, as ever.
        let far = turns(&[[1.0, 1.1]]);
        assert_eq!((far.plays.clone(), far.crossings.len()), (vec![true], 0));
        assert_eq!(far.at(4.5), Turn::Own);
        // A click in a field, then the words.
        let click = turns(&[[4.1, 4.2]]);
        assert_eq!(click.plays, [true]);
        assert_eq!(click.at(4.15), Turn::Screen(0, 0));
        assert!(matches!(click.at(4.6), Turn::Crossing(c, k) if c.to_keys && k > 0.0 && k < 1.0), "{click:?}");
        assert_eq!(click.at(4.95), Turn::Own);
        assert!(click.crossings[0].to <= 5.0);
        // The words, then a click.
        let after = turns(&[[6.4, 6.5]]);
        assert!(matches!(after.crossings[..], [c] if !c.to_keys && c.from > 5.67 && c.to < 6.4), "{after:?}");
        // Too close to a key, or on one: not its hand's.
        for t in [4.75, 5.3, 5.75] { assert_eq!(turns(&[[t, t + 0.1]]).plays, [false], "{t}") }
        // One it can't play is not in the way of one that it can.
        let two = turns(&[[4.1, 4.2], [4.75, 4.85]]);
        assert_eq!((two.plays.clone(), two.crossings.len()), (vec![true, false], 1), "{two:?}");
        // Two clicks before: one time at the screen, and one way down.
        let pair = turns(&[[3.4, 3.5], [4.1, 4.2]]);
        assert_eq!((pair.trips.len(), pair.crossings.len()), (1, 1), "{pair:?}");
        assert_eq!(pair.at(3.8), Turn::Screen(0, 1));
        // Between two fields: up and down again.
        let mut keys = typed("jump", 5.0, 5.0);
        keys.extend(typed("jump", 7.6, 5.0));
        let plan = Plan::new(&keys);
        let on = spans(&plan, 0.0, 0.0, |_| 100.0);
        let between = Turns::new(&plan, true, &on, 0.0, &[[6.5, 6.6]]);
        assert_eq!((between.plays.clone(), between.crossings.len()), (vec![true], 2), "{between:?}");
        // The other hand stays on the keys.
        let left = Turns::new(&plan, false, &on, 0.0, &[]);
        assert!((0..100).all(|i| left.at(i as f64 * 0.1) == Turn::Own));
    }

    #[test]
    fn a_hand_does_not_jump_on_its_way_from_the_screen() {
        let (model, _, keyboard) = hand();
        let dir = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../app/Resources/Hands");
        let pointer = Pointer::parse(&std::fs::read_to_string(dir.join("pointer.txt")).unwrap()).unwrap();
        let mut touching = model.pointing(&pointer).0.vertices;
        crate::lid_hand::lengthen(&mut touching);
        let whole = model.with_wrist(&pointer);
        let one = |size: DeviceSize, left: bool, x: f32, y: f32| -> Vec<String> {
            let mut bad = Vec::new();
            let r = rig(size);
            let word = if left { "fades" } else { "jump" };
            let mut keys = typed(word, 5.0, 5.0);
            keys.extend(typed(word, 7.8, 5.0));
            let plan = Plan::new(&keys);
            let on = spans(&plan, 0.0, 0.0, |_| 100.0);
            let turns = [Turns::new(&plan, !left, &on, 0.0, &[[4.0, 4.1], [6.7, 6.8]]), Turns::default()];
            assert_eq!(turns[0].crossings.len(), 3);
            let pose = crate::hand::PointerPose { at: [x, y], lift: 1.0, away: 0.0, press: 0.0 };
            let there = crate::hand::laptop_placement(&touching, pose, r.d.screen_half(), r.d.screen_z, r.unit, left, &r.base);
            let skin = |t: f64| -> Vec<Vec3> {
                let h = r.keyboard().hands(&plan, &on, 0.0, t, left, |_| None, &turns, |_, _| there)[0].expect("a hand");
                let first = if h.screen.is_some() { &whole } else { &keyboard };
                h.vertices(&model, &h.pose(first, None, Some(&keyboard)), &r.base, r.unit, left).iter().step_by(23).map(|v| Vec3::from(v.pos)).collect()
            };
            let still: Vec<Vec3> = touching.iter().step_by(23).map(|v| there.transform_point3(Vec3::from(v.pos))).collect();
            let far = |a: &[Vec3], b: &[Vec3]| a.iter().zip(b).map(|(a, b)| (*a - *b).length()).fold(0.0f32, f32::max) / r.unit * 1000.0;
            // (the way down before the first word is the way down after it)
            for c in &turns[0].crossings[1..] {
                let (screen, keys) = if c.to_keys { (c.from + 1e-4, c.to) } else { (c.to - 1e-4, c.from) };
                // From just where it was at the screen, to just where it is on the keys.
                let off = far(&skin(screen), &still);
                if off > 2.0 { bad.push(format!("{size:?} left {left} {x} {y}: {off:.1} mm from where it stood at the screen")) }
                let off = far(&skin(keys - 1e-3), &skin(keys + 1e-3));
                if off > 4.0 { bad.push(format!("{size:?} left {left} {x} {y}: {off:.1} mm at the keys")) }
                let (mut deck, mut glass, mut at) = (f32::MAX, f32::MAX, 0.0);
                for i in 0..=8 {
                    let t = c.from + (c.to - c.from) * (i as f64 / 8.0).clamp(0.001, 0.999);
                    for p in skin(t) {
                        let (px, along, over) = r.on_deck(p);
                        if px.abs() < r.d.half_w && along > 0.0 && along < r.base.depth && over < deck { (deck, at) = (over, i as f32 / 8.0) }
                        glass = glass.min((p.z - r.d.screen_z) / r.unit * 1000.0);
                    }
                }
                if deck < -3.0 || glass < -4.0 { bad.push(format!("{size:?} left {left} {x} {y} to keys {}: {deck:.1} mm over the deck at {at:.2}, {glass:.1} over the glass", c.to_keys)) }
            }
            bad
        };
        // (a size and a side to a thread: it is a lot of skin)
        let bad: Vec<String> = std::thread::scope(|s| {
            let one = &one;
            let all: Vec<_> = [DeviceSize::Laptop, DeviceSize::Laptop16Oled].into_iter().flat_map(|size| [false, true].map(|left| s.spawn(move || {
                [(0.55, 0.15), (0.6, 0.55), (0.95, 0.5), (0.7, 0.95)].into_iter().flat_map(|(x, y)| one(size, left, if left { 1.0 - x } else { x }, y)).collect::<Vec<_>>()
            }))).collect();
            all.into_iter().flat_map(|t| t.join().unwrap()).collect()
        });
        assert!(bad.is_empty(), "{} of them\n{}", bad.len(), bad.join("\n"));
    }
}
