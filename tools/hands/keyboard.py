# The right hand on a laptop's keyboard: the four fingertips on J K L ; and the thumb over the space
# bar. It has nine poses: that, then (each after a `pose` line) every finger reaching out to the row
# ahead, drawn in to the row behind, the index reaching aside (for H), aside and out (Y), aside and
# in (N), all with the thumb tucked out of the other hand's way; every finger raised off the keys,
# the thumb down, and the whole hand loose as it comes and goes. The engine (`type_hand.rs`) mixes them finger by finger and moves the hand
# so that the finger that presses is on its key.
# usage: keyboard.py <hand_r.glb> <out.txt>      (needs numpy and scipy)
# Writes lines as trackpad.py's: tip, the middle of the ball of the index fingertip (metres); axis,
# the way the forearm points; pad, the way the palm faces.
import sys, numpy as np, glb
from scipy.optimize import least_squares
H = glb.Hand(sys.argv[1]); BALL = 7.2
SLOPE, ROLL, YAW = 4.0, 8.0, 16.0    # the forearm over level, the palm's tilt, the arm in from the side: as `type_hand.rs` has them
PITCH = 18.8                         # between keys (mm), across and from row to row
RAISE = 14.0
# How far each finger reaches for the rows by itself (mm); the hand goes the rest of the way.
OUT = {2: 11.0, 3: 12.0, 4: 11.0, 5: 3.0}; IN = {2: -11.0, 3: -12.0, 4: -11.0, 5: -8.0}
ASIDE, TUCK = -11.0, (17.0, 3.0, 13.0)  # how far the index reaches to the side; the thumb then, from where it was, and its height
WRIST_AT, CLEAR = 34.0, 4.0          # the wrist over the keys' tops, and the palm's skin over the deck (mm)
THUMB_AT = (-13.0, -34.0)            # the thumb's tip on the space bar, from the index's: right, ahead
FINGERS = (2, 3, 4, 5)
# How the hand would lie by itself (degrees: each finger's two bends and its spread; the thumb's; the wrist's).
EASY = {2: (40, 38, 2), 3: (44, 44, 0), 4: (42, 44, -4), 5: (38, 32, -8)}
THUMB = (12, 0, 10, 10, 10, 14, 0); WRIST = (-6, 0, -12)
unit = lambda v: v / np.linalg.norm(v)
def turn(v, axis, deg):
    a = np.radians(deg); return v * np.cos(a) + np.cross(axis, v) * np.sin(a) + axis * (axis @ v) * (1 - np.cos(a))
def joints(x):    # x: 3 a finger, 7 the thumb, 3 the wrist
    out = {}
    for i, f in enumerate(FINGERS):
        a, b, s = x[3 * i:3 * i + 3]; out.update({f"finger{f}-1.R": (a, 0, s), f"finger{f}-2.R": (b, 0, 0), f"finger{f}-3.R": (b * 0.5, 0, 0)})
    t = x[12:19]; out.update({"finger1-1.R": t[:3], "finger1-2.R": (t[3], 0, t[4]), "finger1-3.R": (t[5], 0, t[6])}); out["wrist.R"] = tuple(x[19:22]); return out
start = np.array([v for f in FINGERS for v in EASY[f]] + list(THUMB) + list(WRIST), float)
ends = {f: np.where((H.vj == H.idx[f"finger{f}-3.R"]).astype(float).__mul__(H.vw).sum(1) > 0.5)[0] for f in (1, *FINGERS)}
g = H.fk(joints(start)); head = lambda g, n: g[H.idx[n]][:3, 3]
axis = unit(head(g, "wrist.R") - head(g, "lowerarm01.R"))
kn = np.array([head(g, f"finger{i}-1.R") for i in FINGERS]); pad = np.cross(unit(kn[0] - kn[3]), unit(kn.mean(0) - head(g, "wrist.R")))
if (head(g, "finger3-3.R") - head(g, "finger3-1.R")) @ pad < 0: pad = -pad
pad = unit(pad - axis * (pad @ axis))
side = np.cross(axis, pad); across = -turn(pad, axis, ROLL)
UP = unit(across * np.cos(np.radians(SLOPE)) + axis * np.sin(np.radians(SLOPE)))
level = unit(axis - UP * (axis @ UP)); little = unit(kn[3] - kn[0]); little = unit(little - UP * (little @ UP) - level * (little @ level))
AHEAD = unit(level * np.cos(np.radians(YAW)) + little * np.sin(np.radians(YAW)))      # the arm points in, so ahead is to the little finger's side of it
RIGHT = unit(little - AHEAD * (little @ AHEAD))
FRAME = np.array([RIGHT, AHEAD, UP])
# Each fingertip's ball, as a point its last joint carries: the middle of a ring of its skin.
own = {}
for f in ends:
    k = H.idx[f"finger{f}-3.R"]; V = H.skin(g, ends[f]); way = unit(g[k][:3, 1]); along = (V - g[k][:3, 3]) @ way
    if abs(along.min()) > along.max(): way, along = -way, -along
    ring = V[np.abs(along - (along.max() - BALL)) < 1.5]; own[f] = np.linalg.inv(g[k]) @ np.r_[(ring.min(0) + ring.max(0)) / 2, 1]
palm = np.where(np.isin(H.dom, [k for k, n in enumerate(H.names) if n.startswith(("wrist", "metacarpal", "lowerarm"))]))[0][::7]
at = lambda g, f: (g[H.idx[f"finger{f}-3.R"]] @ own[f])[:3]
low = lambda g, f: (H.skin(g, ends[f]) @ UP).min()
def tips(g):      # each from the index's: right, ahead, and its skin's lowest point over the index's
    o, l = at(g, 2), low(g, 2); return {f: np.r_[(FRAME @ (at(g, f) - o))[:2], low(g, f) - l] for f in ends}
def fit(want, near, hold=0.03, wrist=None, own_at=None):
    # The bends that put every tip where `want` has it, as near to `near` as can be. With the wrist
    # held the index's own way from where it was counts too (`own_at`).
    free = np.ones(len(near), bool)
    if wrist is not None: free[19:22] = False
    def full(x): y = near.copy(); y[free] = x; return y
    def miss(x):
        y = full(x); g = H.fk(joints(y)); t = tips(g); r = []
        for f, w in want.items():
            if own_at is None: r += list((t[f] - w) if f != 2 else [])
            else:
                o, l = own_at; r += [*(FRAME @ (at(g, f) - o))[:2] - w[:2], low(g, f) - l - w[2]]
        if own_at is None:
            floor = low(g, 2); S = H.skin(g, palm); S = S[(S - at(g, 2)) @ AHEAD > -170]
            r += [0.6 * (head(g, "wrist.R") @ UP - floor - WRIST_AT), 0.8 * min(0.0, (S @ UP).min() - floor - CLEAR)]
        # (the thumb comes down on its tip, not along its length)
        r.append(2.0 * (head(g, "finger1-3.R") @ UP - at(g, 1) @ UP - 8.0))
        spread = np.array([1, 1, 2.0] * 4 + [1.0] * 7 + [2.5, 3, 1.2])
        return np.r_[np.array(r), hold * (y - near) * spread]
    lo = np.array([-25, 2, -22] * 4 + [-40, -30, -40, -40, -40, -30, -30] + [-30, -12, -45], float); hi = np.array([85, 100, 22] * 4 + [50, 30, 50, 50, 40, 70, 30] + [25, 12, 20], float)
    s = least_squares(miss, np.clip(near[free], lo[free] + 0.1, hi[free] - 0.1), bounds=(lo[free], hi[free]), diff_step=1e-3)
    return full(s.x)
over = lambda f: PITCH * (f - 2)
home_at = {**{f: np.array([over(f), 0, 0]) for f in FINGERS}, 1: np.array([*THUMB_AT, 5.0])}
home = fit(home_at, start)
g0 = H.fk(joints(home)); here = (at(g0, 2), low(g0, 2))
def moved(dy=0, dz=0, thumb=5.0, hold=0.02, aside=0.0, tuck=(0.0, 0.0)):
    dy = dy if isinstance(dy, dict) else {f: dy for f in FINGERS}
    return fit({**{f: np.array([over(f) + aside * (f == 2), dy[f], dz]) for f in FINGERS}, 1: np.array([THUMB_AT[0] + tuck[0], THUMB_AT[1] + tuck[1], thumb])}, home, hold, wrist=True, own_at=here)
poses = {"home": home, "out": moved(dy=OUT), "in": moved(dy=IN),
         **{n: moved(dy={**{f: 0.0 for f in FINGERS}, 2: d}, thumb=TUCK[2], aside=ASIDE, tuck=TUCK[:2]) for n, d in (("aside", 0.0), ("y", OUT[2]), ("n", IN[2]))},
         "raised": moved(dz=RAISE, dy=2.0, thumb=5 + RAISE * 0.8), "thumb": moved(thumb=0.0)}
loose = home.copy(); loose[[0, 3, 6, 9]] -= 14; loose[[1, 4, 7, 10]] -= 8; loose[21] += 6; poses["loose"] = loose
ball = here[0]
with open(sys.argv[2], "w") as o:
    o.write("fixed\n")      # the hand is placed by the palm: where the index was at home, not where it is
    for n, v in (("tip", ball / 1000), ("axis", axis), ("pad", pad)): o.write(n + " " + " ".join(f"{x:.6f}" for x in v) + "\n")
    for i, p in enumerate(poses.values()):
        if i: o.write("pose\n")
        for n, q in H.quats(joints(p)).items(): o.write(f"joint {n} " + " ".join(f"{x:.6f}" for x in q) + "\n")
print(f"the index's ball is {ball @ UP - here[1]:.2f} mm over its key; perpendicular {axis @ pad:.4f}")
for n, p in poses.items():
    g = H.fk(joints(p)); S = H.skin(g); h = S @ UP - here[1]; near = (S - ball) @ AHEAD > -150
    print(f"{n:7}", {f: [round(float(v), 1) for v in (*(FRAME @ (at(g, f) - ball))[:2], low(g, f) - here[1])] for f in ends},
          "| knuckles", round(float(head(g, "finger3-1.R") @ UP - here[1])), "wrist", round(float(head(g, "wrist.R") @ UP - here[1])), "behind", round(float((ball - head(g, "wrist.R")) @ AHEAD)),
          "lowest", round(float(h[near].min()), 1), "| bends", [tuple(np.round(p[3 * i:3 * i + 3]).astype(int).tolist()) for i in range(4)], "thumb", np.round(p[12:19]).astype(int).tolist(), "wrist", np.round(p[19:22]).astype(int).tolist())
