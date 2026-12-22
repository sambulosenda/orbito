# Fits the right hand round a phone box and writes the grip. Run with Blender's python (numpy).
# usage: grip.py <hand_r.glb> <out.json> <width> <height> <thickness mm> [--screen w h] [--grid nu nv] [--obj posed.obj] [--tap u v] [--from grip.json] [--taps]
#   --taps: not the hold but the grip a hand shifts to before its thumb types (see TAPS below; regrip.py joins the two)
#   --screen: the screen's size in mm (default: the body less 2.6 mm a side); taps are in its coordinates
#   --grid: also fit the thumb to a grid of screen points, for the engine to tap between (default 5 7; 0 0 for none)
import json, sys, math, numpy as np, glb
rng = np.random.default_rng(1)
H = glb.Hand(sys.argv[1]); pw, ph, pt = (float(x) for x in sys.argv[3:6]); HALF = np.array([pw, ph, pt]) / 2
def opt(name, n, default):
    return [float(v) for v in sys.argv[sys.argv.index(name) + 1:][:n]] if name in sys.argv else default
sw, sh = opt("--screen", 2, [pw - 5.2, ph - 5.2])
G0 = H.rest
def head(g, n): return g[H.idx[n]][:3, 3]
wrist = head(G0, "wrist.R"); kn = np.array([head(G0, f"finger{i}-1.R") for i in (2, 3, 4, 5)])
O = (kn.mean(0) + wrist) / 2
f = kn.mean(0) - wrist; f /= np.linalg.norm(f)
a = kn[0] - kn[3]; a -= f * a.dot(f); a /= np.linalg.norm(a)
p = np.cross(a, f)                      # out of the palm
if np.dot(head(G0, "finger1-3.R") - O, p) < 0: p = -p
NP = 6                                  # the phone's place in the hand: ox, oy, gap, tilt, roll, pitch
def frame(g):                           # the phone in the hand: centre and rows right, up, screen-out
    # tilt turns the phone in the palm's plane. roll turns it about its own long axis, out of that
    # plane: a hand does not hold a phone flat against the palm, the edge by the thumb comes
    # forward to lie against the thumb's base and the far edge goes down into the curl of the
    # fingers, so the thumb can lie straight up that edge instead of hooking round it from behind.
    # pitch tips its top toward the fingers or away.
    ox, oy, gap, tilt, roll, pitch = g; th = math.radians(tilt); ro = math.radians(roll); pi = math.radians(pitch); gg = np.cross(f, p)
    R = -math.cos(th) * f + math.sin(th) * gg; U = math.sin(th) * f + math.cos(th) * gg
    S = math.cos(ro) * p + math.sin(ro) * R; R = math.cos(ro) * R - math.sin(ro) * p
    S, U = math.cos(pi) * S + math.sin(pi) * U, math.cos(pi) * U - math.sin(pi) * S
    return O + S * (pt / 2 + gap) + R * ox + U * oy, np.array([R, U, S])
def sd(q):
    d = np.abs(q) - HALF
    return np.linalg.norm(np.maximum(d, 0), axis=-1) + np.minimum(d.max(-1), 0)
PART = {n: np.where(H.dom == H.idx[n])[0] for n in H.names}
PALM = np.concatenate([PART[n] for n in ("metacarpal1.R", "metacarpal2.R", "metacarpal3.R", "metacarpal4.R", "wrist.R", "finger1-1.R")])
ARM = np.concatenate([PART["lowerarm01.R"], PART["lowerarm02.R"]])
# A search needs only some of the skin: about six thousand points of the whole hand, and a share
# of each part it asks about. They are skinned together, once per try.
def some(ix, n): return ix[::max(1, len(ix) // n)]
SUB = some(np.arange(len(H.v)), 6000)
_parts = [SUB, some(PALM, 1500), some(ARM, 800)] + [some(PART[f"finger{i}-{j}.R"], 300) for i in (2, 3, 4, 5) for j in (3, 2)]
PICK = np.concatenate(_parts); _at = np.cumsum([0] + [len(q) for q in _parts])
def part(D, k): return D[_at[k]:_at[k + 1]]
def through(V, B, C, slack=1.0):   # skin squashes a millimetre; more is going through the phone
    return float((np.maximum(0, -sd((V - C) @ B.T) - slack) ** 2).sum())
def tip(g, i): k = H.idx[f"finger{i}-3.R"]; return g[k][:3, 3] + g[k][:3, 1] * H.len[k]
def fingers_pose(x):
    pose = {}
    for n, i in enumerate((2, 3, 4, 5)):
        c1, s, c2, c3 = x[NP + n * 4: NP + 4 + n * 4]
        pose[f"finger{i}-1.R"] = (c1, 0, s); pose[f"finger{i}-2.R"] = (c2, 0, 0); pose[f"finger{i}-3.R"] = (c3, 0, 0)
    pose["wrist.R"] = tuple(x[NP + 16: NP + 19])
    return pose
# The phone is placed against the hand as it rests; when the wrist bends, the hand and the phone
# in it turn together about the wrist, and the forearm stays.
W0I = np.linalg.inv(H.rest[H.idx["wrist.R"]])
def placed(x, g):
    C, B = frame(x[:NP]); T = g[H.idx["wrist.R"]] @ W0I
    return T[:3, :3] @ C + T[:3, 3], B @ T[:3, :3].T
def unit(v): return v / np.linalg.norm(v)
import os
# Where the hand sits on the phone, in the phone's frame (mm: right, up, out of the screen), as a
# hand holds one upright in front of it: the thumb's base beside the near edge and just behind
# the glass, low on the phone; the four fingertips on the far edge, their pads on its frame, one
# under another. SEAT=<right of the edge>,<up, as a share of the height>,<out>,<weight>.
# --taps: the grip for typing with the thumb. The hand has slid down and out and turned: the phone
# lies on the fingers, which run level across the low back of it (the index's tip on the far
# edge, the others flat on the back), and the thumb's base has come round in front of the glass,
# a third of the way up and a thumb's length to the side, so the thumb lies across the screen
# long and nearly straight instead of hooking round the edge from behind it.
TAPS = "--taps" in sys.argv
SEAT = [float(v) for v in os.environ.get('SEAT', '70,-0.34,6,1.5' if TAPS else '16,-0.40,-12,0.4').split(',')]
SEAT_AT = np.array([pw / 2 + SEAT[0], SEAT[1] * ph, SEAT[2]])
TIP_OUT = [float(v) for v in os.environ.get('TIP_OUT', '5,0').split(',')]         # a fingertip's end: beyond the far edge, out of the screen's plane
TIPS_UP = [float(v) for v in os.environ.get('TIPS_UP', '76,46,27,5').split(',')]      # each fingertip above the thumb's base, index first
TIP_AT = [np.array([-pw / 2 - TIP_OUT[0], SEAT_AT[1] + u, TIP_OUT[1]]) for u in TIPS_UP]
if TAPS:
    T = [float(v) for v in os.environ.get('TAP_TIPS', '-4,58,-1, 5,42,-7, 14,26,-7, 26,10,-9').split(',')]
    # each: right of the far edge, above the bottom edge, out of the screen's plane (behind the
    # back for the middle two)
    TIP_AT = [np.array([-pw / 2 + T[0], -ph / 2 + T[1], T[2]]), np.array([-pw / 2 + T[3], -ph / 2 + T[4], -pt / 2 + T[5]]),
              np.array([-pw / 2 + T[6], -ph / 2 + T[7], -pt / 2 + T[8]]), np.array([-pw / 2 + T[9], -ph / 2 + T[10], T[11]])]
# The forearm leaves down the picture, a little toward the thumb's side and a little behind the
# phone (right, up, out of the screen), as it does from a hand held up in front of its owner.
ARM_TO = unit(np.array([float(v) for v in os.environ.get('ARM_TO', '0.90,-0.42,0.10' if TAPS else '0.30,-0.92,-0.25').split(',')]))
ARM_W = float(os.environ.get('ARM_W', '160'))
ROLL = [float(v) for v in os.environ.get('ROLL', '0,80' if TAPS else '15,70').split(',')]     # how far the phone may roll out of the palm's plane, degrees
TILT = [float(v) for v in os.environ.get('TILT', '-25,35' if TAPS else '0,50').split(',')]   # and turn in it: 0 has the fingers level across its back
OPEN_THUMB = {"finger1-1.R": (-25, -15, 0)}     # out of the way while the fingers are fitted
def terms(x):
    pose = fingers_pose(x); pose.update(OPEN_THUMB); g = H.fk(pose); C, B = placed(x, g); D = sd((H.skin(g, PICK) - C) @ B.T)
    c = {"through": float((np.maximum(0, -part(D, 0) - 1.0) ** 2).sum()) * 60 * len(H.v) / (5 * len(SUB))}
    c["palm off"] = max(0.0, float(part(D, 1).min())) ** 2 * 3                    # the hand's heel touches the phone
    c["arm"] = float((np.maximum(0, 6 - part(D, 2)) ** 2).sum()) * 2 * len(ARM) / (_at[3] - _at[2])   # the forearm stays clear of it
    c["tips"] = c["pads off"] = c["joints"] = 0.0
    for n, i in enumerate((2, 3, 4, 5)):
        t = B @ (tip(g, i) - C); far = part(D, 3 + n * 2); mid = part(D, 4 + n * 2)
        c["pads off"] += max(0.0, float(far.min())) ** 2 * 2 + max(0.0, float(mid.min()) - 6.0) ** 2 * 0.3
        c["tips"] += float(((t - TIP_AT[n]) ** 2).sum()) * (1.0 if i < 5 else 0.5)
        c1, sp, c2, c3 = x[NP + n * 4: NP + 4 + n * 4]
        c["joints"] += sp * sp * 0.05 + (c3 - 0.7 * c2) ** 2 * 0.004
        for v, lo, hi in ((c1, -10, 90), (c2, 0, 105), (c3, 0, 75), (sp, -14, 14)): c["joints"] += (max(0, lo - v) + max(0, v - hi)) ** 2 * 5
    tb = B @ (head(g, "finger1-1.R") - C); c["seat"] = float(((tb - SEAT_AT) ** 2).sum()) * SEAT[3]
    c["turn"] = (max(0, TILT[0] - x[3]) + max(0, x[3] - TILT[1])) ** 2 * 5 + (max(0, ROLL[0] - x[4]) + max(0, x[4] - ROLL[1])) ** 2 * 5 + (max(0, abs(x[5]) - 25)) ** 2 * 5
    w = x[NP + 16: NP + 19]; c["wrist"] = float((np.maximum(0, np.abs(w) - 24) ** 2).sum()) * 5 + float((w * w).sum()) * 0.015
    c["arm way"] = (1.0 - float((B @ unit(head(g, "lowerarm01.R") - head(g, "wrist.R"))) @ ARM_TO)) * ARM_W
    return c
def cost(x): return sum(terms(x).values())
def search(cost, x, sig, n):
    best = cost(x)
    for it in range(n):
        k = rng.integers(1, 4); idx = rng.choice(len(x), k, replace=False); y = x.copy()
        y[idx] += rng.normal(0, 1, k) * sig[idx] * (0.3 if it > n // 2 else 1.0); cy = cost(y)
        if cy < best: x, best = y, cy
    return x, best
# Each start seats the thumb's base where it belongs at one roll (the phone's place is then three
# plain equations), the fingers bent at the knuckle and nearly straight beyond, across the back.
# A random search does not find that from a flat hold: the phone has to roll, slide toward the
# fingers and come down into them all at once.
# --from <grip.json>: an earlier grip (of this hand or one like it) is one more start.
def seated(roll, tilt=24.0, pitch=0.0):
    _, B0 = frame([0, 0, 0, tilt, roll, pitch]); h = B0 @ (head(H.fk(OPEN_THUMB), "finger1-1.R") - O)
    return [float(h[0] - SEAT_AT[0]), float(h[1] - SEAT_AT[1]), float(h[2] - SEAT_AT[2] - pt / 2), tilt, roll, pitch]
starts = [np.array(seated(roll, 5.0 if TAPS else 24.0) + [c1, 0, c2, c3] * 4 + [0, 0, 0], float) for roll in np.linspace(ROLL[0] + 5, ROLL[1] - 5, int(os.environ.get("STARTS", "4"))) for c1, c2, c3 in ((55, 30, 25), (30, 55, 40))]
if "--from" in sys.argv:
    prev = json.load(open(sys.argv[sys.argv.index("--from") + 1])); E = prev["euler"]
    starts.append(np.array((list(prev["phone"]) + [0.0, 0.0])[:NP] + [v for i in (2, 3, 4, 5) for v in (E[f"finger{i}-1.R"][0], E[f"finger{i}-1.R"][2], E[f"finger{i}-2.R"][0], E[f"finger{i}-3.R"][0])] + [E.get("wrist.R", [0, 0, 0])[0], 0.0, E.get("wrist.R", [0, 0, 0])[2]], float))
x, c = min((search(cost, x0, np.array([6, 6, 3, 5, 8, 5] + [10, 3, 12, 10] * 4 + [6, 0, 6], float), int(os.environ.get("TRIES", "6000"))) for x0 in starts), key=lambda r: r[1])
base = fingers_pose(x); C, B = placed(x, H.fk(base))
print("fingers cost", round(c, 1), "phone ox, oy, gap, tilt, roll, pitch", x[:NP].round(1).tolist())
print("  of which", {k: round(v, 1) for k, v in terms(x).items()})
print("  fingers (knuckle, spread, middle, end)", x[NP:NP + 16].round(0).reshape(4, 4).tolist(), "wrist", x[NP + 16:].round(0).tolist())
R_T = 8.0
# The thumb's limits (degrees, about its own axes): base x y z, knuckle bend and sideways, last
# joint. A thumb's knuckle hardly bends sideways and its base turns little about its length; let
# them and the fit reaches the screen with a hooked, kinked thumb.
LIMS = [float(v) for v in os.environ.get('LIMS', '70,35,70,75,8,85').split(',')]
FLAT = float(os.environ.get('FLAT', '0.6'))
# A typing thumb reaches out nearly straight and bends only for what is near: each joint past
# this many degrees costs.
STRAIGHT = [float(v) for v in os.environ.get('STRAIGHT', '25,0.02' if TAPS else '0,0').split(',')]
# And the hand goes with it: typing, nothing clamps the phone, it lies on the fingers, so the hand
# slides along it a little (right, up; mm at most, and what a mm costs) to keep the thumb out
# straight: back for what is near, in for what is far.
SLIDE = [float(v) for v in os.environ.get('SLIDE', '16,10,0.05' if TAPS else '0,0,0').split(',')]
NT = 8 if SLIDE[0] else 6
# And lies low over the glass, as a thumb laid across a screen does: its end joint no higher off
# the glass than this (mm; its knuckle 8 more), and what a mm over costs.
LOW = [float(v) for v in os.environ.get('LOW', '14,0.3' if TAPS else '0,0').split(',')]
BASE_SLACK = float(os.environ.get('BASE_SLACK', '2.5'))
def thumb_pose(t): return {"finger1-1.R": tuple(t[:3]), "finger1-2.R": (t[3], 0, t[4]), "finger1-3.R": (t[5], 0, 0)}
THUMB = np.concatenate([PART[f"finger1-{j}.R"] for j in (2, 3)])[::3]          # the thumb itself
THENAR = np.concatenate([PART["finger1-1.R"], PART["wrist.R"], PART["metacarpal1.R"]])[::3]   # the flesh at its base
OTHER = np.setdiff1d(SUB, np.concatenate([PART[n] for n in ("finger1-1.R", "finger1-2.R", "finger1-3.R", "wrist.R", "metacarpal1.R")]))
V_OTHER = H.skin(H.fk(base), OTHER); K_OTHER = 60 * len(H.v) / (5 * len(SUB))
def slid(t): return C - B.T @ np.array([t[6], t[7], 0.0]) if len(t) > 6 else C     # the hand slid is the phone moved the other way
def thumb(target, lift, start=None, pull=None, along=0.0, keep=None):     # target: right, up on the screen in mm from its centre
    def tc(t):
        if keep is not None: t = np.r_[t[:6], keep]
        Cs = slid(t)
        pose = dict(base); pose.update(thumb_pose(t)); g = H.fk(pose); c = through(H.skin(g, THUMB), B, Cs, 1.5) * 180 + through(H.skin(g, THENAR), B, Cs, BASE_SLACK) * 180
        if len(t) > 6: c += through(V_OTHER, B, Cs) * K_OTHER + (t[6] ** 2 + t[7] ** 2) * SLIDE[2] + (max(0, abs(t[6]) - SLIDE[0]) ** 2 + max(0, abs(t[7]) - SLIDE[1]) ** 2) * 5
        q = B @ (tip(g, 1) - Cs); c += ((q[0] - target[0]) ** 2 + (q[1] - target[1]) ** 2) + (q[2] - (pt / 2 + R_T * 0.75 + lift)) ** 2 * 2
        k = H.idx["finger1-3.R"]; c += max(0, abs((B @ g[k][:3, 1])[2]) - FLAT) ** 2 * 300      # the pad, not the nail, faces the glass
        c += sum(max(0, abs(v) - lim) ** 2 for v, lim in zip(t, LIMS)) * 3 + float((t * t).sum()) * 0.002
        if along: c += (1.0 - (B @ (g[k][:3, 1] / np.linalg.norm(g[k][:3, 1])))[1]) ** 2 * along   # lying up the device's edge
        c += (max(0, abs(t[3]) - STRAIGHT[0]) ** 2 + max(0, abs(t[5]) - STRAIGHT[0]) ** 2) * STRAIGHT[1]   # reaching, not hooked
        if LOW[1]: c += (max(0, (B @ (g[k][:3, 3] - Cs))[2] - pt / 2 - LOW[0]) ** 2 + max(0, (B @ (g[H.idx["finger1-2.R"]][:3, 3] - Cs))[2] - pt / 2 - LOW[0] - 8) ** 2) * LOW[1]
        if pull is not None: c += float(((t - pull) ** 2).sum()) * 0.02
        return c
    t, c = search(tc, np.zeros(NT) if start is None else start.copy(), np.array([10, 8, 10, 10, 4, 10.0, 4, 3][:NT]) * (1.0 if start is None else 0.5), 2500 if start is None else ITER)
    if keep is not None: t = np.r_[t[:6], keep]
    pose = dict(base); pose.update(thumb_pose(t)); q = B @ (tip(H.fk(pose), 1) - slid(t))
    return t, float(np.hypot(q[0] - target[0], q[1] - target[1]))
tb = B @ (head(H.fk(base), "finger1-1.R") - C)
print("thumb base in the phone's frame (right, up, out) mm", tb.round(1).tolist(), "thumb bones mm", [round(H.len[H.idx[f"finger1-{j}.R"]], 1) for j in (1, 2, 3)])
ITER = int(os.environ.get("ITER", "900"))
# At rest the thumb lies straight up the device's edge, its pad on the frame's side and its tip
# level with the glass: it comes over the glass only to press. REST=<tip above the thumb's base>,
# <tip right of the edge>,<tip out of the screen's plane> mm.
REST = [float(v) for v in os.environ.get('REST', '98,6.5,1').split(',')]
# Which way it lies there (right, up, out of the screen): up the edge; a hand that holds a wide
# device by its side (--side) lays it across the front.
LIE = unit(np.array([float(v) for v in os.environ.get('LIE', '0,1,0').split(',')]))
def thumb_rest():
    target = np.array([pw / 2 + REST[1], min(tb[1] + REST[0], ph / 2 - 22), REST[2]]); k = H.idx["finger1-3.R"]
    def tc(t):
        pose = dict(base); pose.update(thumb_pose(t)); g = H.fk(pose); S = sd((H.skin(g, THUMB) - C) @ B.T)
        c = float((np.maximum(0, -S - 1.5) ** 2).sum()) * 180 + through(H.skin(g, THENAR), B, C, BASE_SLACK) * 180
        c += max(0.0, float(S.min())) ** 2 * 4                                      # on the phone, not beside it
        q = B @ (tip(g, 1) - C) - target; c += (q[0] ** 2 + q[2] ** 2) * 1.5 + q[1] ** 2 * 0.15     # on the edge; how far up it matters less
        c += (1.0 - (B @ (g[k][:3, 1] / np.linalg.norm(g[k][:3, 1]))) @ LIE) ** 2 * 300   # lying up the edge
        c += (t[3] ** 2 + t[5] ** 2) * 0.08                                        # and straight
        return c + sum(max(0, abs(v) - lim) ** 2 for v, lim in zip(t, LIMS)) * 3
    t, c = min((search(tc, np.array(t0, float), np.array([10, 8, 10, 10, 4, 10.0]), 3000) for t0 in ((0, 0, 0, 0, 0, 0), (20, 0, 20, 10, 0, 10), (-20, 0, -20, 10, 0, 10))), key=lambda r: r[1])
    pose = dict(base); pose.update(thumb_pose(t)); q = B @ (tip(H.fk(pose), 1) - C)
    print("thumb at rest: tip (right, up, out) mm", q.round(1).tolist(), "wanted", target.round(1).tolist(), "joints", t.round(0).tolist(), "cost", round(c, 1))
    return t
rest_t = np.r_[thumb_rest(), np.zeros(NT - 6)]
pose = dict(base); pose.update(thumb_pose(rest_t)); out = {"device_mm": [pw, ph, pt]}
if "--tap" in sys.argv:
    u, v = opt("--tap", 2, None); t, err = thumb(np.array([(u - 0.5) * sw, (0.5 - v) * sh]), 0.0, rest_t)
    print("tap miss mm", round(err, 1)); pose.update(thumb_pose(t)); C = slid(t)
# The thumb at a grid of screen points, touching and lifted: the engine taps anywhere by blending
# between them. Each starts from its neighbour and is held near it, so the blend is smooth.
nu, nv = (int(v) for v in opt("--grid", 2, [5, 7])); LIFT = 9.0; grid = []
for iv in range(nv):
    row_start = grid[-nu]["t"] if grid else rest_t
    for iu in range(nu):
        u = 1 - (iu + 0.5) / nu; v = 1 - (iv + 0.5) / nv               # from the thumb's corner outwards
        tgt = np.array([(u - 0.5) * sw, (0.5 - v) * sh]); start = row_start if iu == 0 else grid[-1]["t"]
        t, miss = thumb(tgt, 0.0, start, start); h, _ = thumb(tgt, LIFT, t, t, keep=t[6:] if NT > 6 else None)
        grid.append({"u": u, "v": v, "miss": miss, "t": t, "h": h})
if grid: print("thumb reaches", sum(c["miss"] < 5 for c in grid), "of", len(grid), "grid points; misses mm:", [round(c["miss"]) for c in grid])
if grid: print("  bent (knuckle + end joint, degrees) where it reaches:", [round(abs(c["t"][3]) + abs(c["t"][5])) for c in grid if c["miss"] < 5])
if grid and NT > 6: print("  the hand slid (right, up mm) where it reaches:", [(round(c["t"][6]), round(c["t"][7])) for c in grid if c["miss"] < 5])
g = H.fk(pose); V = H.skin(g); D = sd((V - C) @ B.T)
print("through the phone: verts", int((D < -1).sum()), "deepest mm", round(float(-D.min()), 1))
M = np.eye(4); M[:3, :3] = B.T; M[:3, 3] = C     # device -> hand space (mm)
out.update({"phone": [float(v) for v in x[:NP]], "device_in_hand": M.tolist(), "rotations": H.quats(pose), "euler": {k: list(map(float, v)) for k, v in pose.items()}})
json.dump(out, open(sys.argv[2], "w"), indent=1)
# The engine reads this one (hand.rs, Grip::parse): metres, the matrix row by row.
Mm = M.copy(); Mm[:3, 3] /= 1000
with open(sys.argv[2].rsplit(".", 1)[0] + ".txt", "w") as o:
    o.write(f"height {ph / 1000:.5f}\ndevice " + " ".join(f"{v:.6f}" for v in Mm.ravel()) + "\n")
    for n, q in H.quats(pose).items(): o.write(f"joint {n} " + " ".join(f"{v:.6f}" for v in q) + "\n")
    # thumb <u> <v> <miss mm> then the three thumb joints touching and the three lifted, x y z w each,
    # then (a typing grip) how far the hand has slid along the device, right and up, metres
    for c in grid:
        qs = [q for t in (c["t"], c["h"]) for q in H.quats(thumb_pose(t)).values()]
        o.write(f"thumb {c['u']:.4f} {c['v']:.4f} {c['miss']:.2f} " + " ".join(f"{v:.6f}" for q in qs for v in q) + ("".join(f" {v / 1000:.5f}" for v in c["t"][6:]) if NT > 6 else "") + "\n")
if "--obj" in sys.argv:
    with open(sys.argv[sys.argv.index("--obj") + 1], "w") as o:
        Q = ((V - C) @ B.T) / 1000                     # in the phone's frame, metres
        for q in Q: o.write(f"v {q[0]:.5f} {q[1]:.5f} {q[2]:.5f}\n")
        for t in H.uv: o.write(f"vt {t[0]:.5f} {1 - t[1]:.5f}\n")
        for t in H.tri + 1: o.write(f"f {t[0]}/{t[0]} {t[1]}/{t[1]} {t[2]}/{t[2]}\n")
