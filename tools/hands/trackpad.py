# The hand on a laptop's trackpad: palm down, the index fingertip on the glass, the others at rest
# just over it. It has six poses: resting, then (each after a `pose` line) the index reaching out,
# drawn in, raised before a click, the whole hand loose as it comes and goes, and two fingers down
# to scroll.
# usage: trackpad.py <hand_r.glb> <out.txt>
# Writes lines as lid.py's: tip, the middle of the ball of the index fingertip (metres); axis, the
# way the forearm points; pad, the way the palm faces.
# The poses are fitted, not set by eye: the engine moves the hand by its fingertip, so a finger
# that reaches out by REACH mm has to go exactly that far, and level, or the palm would bob.
import sys, numpy as np, glb
H = glb.Hand(sys.argv[1]); BALL = 7.2
SLOPE, ROLL = 0.0, 4.0             # the forearm's and the palm's tilt: `pad_hand.rs` has the same
REACH, RAISE = 6.0, 13.0           # mm: `pad_hand.rs` has the second
WRIST = (-18, 0, -13)               # towards the thumb, about the arm, towards the palm (- is back)
SPREAD = {2: 5.5, 3: -0.5, 4: -9, 5: -12}
INDEX = (20, 25, 13)
OVER = {3: 3.5, 4: 4.5, 5: 3.0}    # how high the other fingertips rest over the glass (mm)
CURL = {3: (24, 31, 17), 4: (25, 36, 19), 5: (22, 34, 18)}
THUMB = ((12, 0, 10), (10, 0, 0), (14, 0, 0)); THUMB_OVER = 4.0
if len(sys.argv) > 3: exec(open(sys.argv[3]).read())
unit = lambda v: v / np.linalg.norm(v)
def turn(v, axis, deg):
    a = np.radians(deg); return v * np.cos(a) + np.cross(axis, v) * np.sin(a) + axis * (axis @ v) * (1 - np.cos(a))
def joints(bends, thumb=None, wrist=WRIST):
    thumb = thumb or THUMB
    out = {f"finger{f}-{j}.R": (b[j - 1], 0, SPREAD[f] if j == 1 else 0) for f, b in bends.items() for j in (1, 2, 3)}
    out.update({f"finger1-{j}.R": thumb[j - 1] for j in (1, 2, 3)}); out["wrist.R"] = wrist; return out
ends = {f: np.where((H.vj == H.idx[f"finger{f}-3.R"]).astype(float).__mul__(H.vw).sum(1) > 0.5)[0] for f in (1, 2, 3, 4, 5)}
start = {2: INDEX, **CURL}; g = H.fk(joints(start)); head = lambda g, n: g[H.idx[n]][:3, 3]
axis = unit(head(g, "wrist.R") - head(g, "lowerarm01.R"))
kn = np.array([head(g, f"finger{i}-1.R") for i in (2, 3, 4, 5)]); pad = np.cross(unit(kn[0] - kn[3]), unit(kn.mean(0) - head(g, "wrist.R")))
way = unit(g[H.idx["finger2-3.R"]][:3, 1])
if (way - unit(head(g, "finger2-2.R") - head(g, "finger2-1.R"))) @ pad < 0: pad = -pad     # fingers bend to the palm's side
pad = unit(pad - axis * (pad @ axis))
# The desk's up and level, as the engine lays the hand down: `axis` SLOPE over level, the palm turned ROLL.
side = np.cross(axis, pad); across = -turn(pad, axis, ROLL)
UP = unit(across * np.cos(np.radians(SLOPE)) + axis * np.sin(np.radians(SLOPE)))
ahead = head(g, "finger2-3.R") - head(g, "finger2-1.R"); FWD = unit(ahead - UP * (ahead @ UP))      # the way the finger reaches, level
# The ball of the index fingertip, as a point its last joint carries.
k = H.idx["finger2-3.R"]; V = H.skin(g, ends[2]); along = (V - g[k][:3, 3]) @ way
ring = V[np.abs(along - (along.max() - BALL)) < 1.5]; ball = (ring.min(0) + ring.max(0)) / 2
own = np.linalg.inv(g[k]) @ np.r_[ball, 1]
at = lambda g: (g[k] @ own)[:3]
low = lambda g, f: (H.skin(g, ends[f]) @ UP).min()
floor = low(g, 2); radius = ball @ UP - floor
def solve(fn, x, want, n=14):       # Newton, by differences
    x = np.array(x, float); want = np.array(want, float)
    for _ in range(n):
        r = fn(x) - want; J = np.array([(fn(x + d) - fn(x)) / 0.5 for d in np.eye(len(x)) * 0.5]).T
        x = x - np.clip(np.linalg.lstsq(J, r, rcond=None)[0], -12, 12)
    assert np.abs(fn(x) - want).max() < 0.1, f"not reached: {fn(x)} for {want}"
    return x
def index(forward, up):             # the index's bends that put its ball there, from where it rests
    bends = lambda x: (x[0], x[1], x[1] * INDEX[2] / INDEX[1])
    def fn(x): p = at(H.fk(joints({**start, 2: bends(x)}))) - ball; return np.array([p @ FWD, p @ UP])
    return bends(solve(fn, INDEX[:2], (forward, up)))
def finger(f, over, more=0.0):      # another's, its tip `over` the glass
    bends = lambda x: (CURL[f][0] + x[0] - more, CURL[f][1] + more, CURL[f][2] + more * 0.6)
    return bends(solve(lambda x: np.array([low(H.fk(joints({**start, f: bends(x)})), f) - floor]), [0.0], [over]))
down = lambda x: ((THUMB[0][0], THUMB[0][1], x[0]), *THUMB[1:])      # the thumb beside them, as near the glass
THUMB = down(solve(lambda x: np.array([low(H.fk(joints(start, down(x))), 1) - floor]), [THUMB[0][2]], [THUMB_OVER]))
rest = {2: INDEX, **{f: finger(f, OVER[f]) for f in OVER}}
poses = {
    "rest": joints(rest),
    # (the others go some of the way with the index, as they do on a real hand)
    "out": joints({2: index(REACH, 0), 3: finger(3, OVER[3], -9), 4: finger(4, OVER[4], -5), 5: finger(5, OVER[5], -2)}),
    "in": joints({2: index(-REACH, 0), 3: finger(3, OVER[3], 9), 4: finger(4, OVER[4], 6), 5: finger(5, OVER[5], 3)}),
    "raised": joints({2: index(0, RAISE), 3: finger(3, OVER[3] + 1.5), 4: rest[4], 5: rest[5]}),
    "loose": joints({2: index(-3, 5), 3: finger(3, 6, 4), 4: finger(4, 4, 6), 5: finger(5, 1, 6)}, THUMB, (WRIST[0], 0, WRIST[2] + 9)),
    "two": joints({**rest, 3: finger(3, 0.0)}),
}
with open(sys.argv[2], "w") as o:
    for n, v in (("tip", ball / 1000), ("axis", axis), ("pad", pad)): o.write(n + " " + " ".join(f"{x:.6f}" for x in v) + "\n")
    for i, p in enumerate(poses.values()):
        if i: o.write("pose\n")
        for n, q in H.quats(p).items(): o.write(f"joint {n} " + " ".join(f"{x:.6f}" for x in q) + "\n")
print(f"the ball is {radius:.2f} mm over the glass; perpendicular {axis @ pad:.4f}")
for n, p in poses.items():
    g = H.fk(p); S = H.skin(g); h = S @ UP - floor; q = at(g) - ball
    print(f"{n:7} index {q @ FWD:6.1f} {q @ UP:5.1f} | tips over the glass", [round(float(low(g, f) - floor), 1) for f in (1, 2, 3, 4, 5)],
          "| wrist", round(head(g, "wrist.R") @ UP - floor, 1), "knuckles", round(head(g, "finger3-1.R") @ UP - floor, 1),
          "lowest skin", round(h.min(), 1), "highest of the hand", round(h[(S - head(g, "wrist.R")) @ FWD > 0].max(), 1),
          "| bends", [tuple(round(p[f"finger{f}-{j}.R"][0]) for j in (1, 2, 3)) for f in (2, 3, 4, 5)])
g = H.fk(poses["rest"]); S = H.skin(g); print("tips ahead / beside the index:", [((S[ends[f]].mean(0) - S[ends[2]].mean(0)) @ np.array([FWD, np.cross(FWD, UP)]).T).round().tolist() for f in (1, 3, 4, 5)], "wrist behind", round((head(g, "wrist.R") - ball) @ FWD))
