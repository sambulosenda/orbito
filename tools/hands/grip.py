# Fits the right hand round a phone box and writes the grip. Run with Blender's python (numpy).
# usage: grip.py <hand_r.glb> <out.json> <width> <height> <thickness mm> [--screen w h] [--grid nu nv] [--obj posed.obj] [--tap u v]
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
def frame(g):                           # the phone in the hand: centre and rows right, up, screen-out
    ox, oy, gap, tilt = g; th = math.radians(tilt); S = p; gg = np.cross(f, S)
    R = -math.cos(th) * f + math.sin(th) * gg; U = math.sin(th) * f + math.cos(th) * gg
    return O + S * (pt / 2 + gap) + R * ox + U * oy, np.array([R, U, S])
def sd(q):
    d = np.abs(q) - HALF
    return np.linalg.norm(np.maximum(d, 0), axis=-1) + np.minimum(d.max(-1), 0)
PART = {n: np.where(H.dom == H.idx[n])[0] for n in H.names}
PALM = np.concatenate([PART[n] for n in ("metacarpal1.R", "metacarpal2.R", "metacarpal3.R", "metacarpal4.R", "wrist.R", "finger1-1.R")])
ARM = np.concatenate([PART["lowerarm01.R"], PART["lowerarm02.R"]])
SUB = np.arange(0, len(H.v), 5)        # one vertex in five is plenty for a search
def through(V, B, C, slack=1.0):   # skin squashes a millimetre; more is going through the phone
    return float((np.maximum(0, -sd((V - C) @ B.T) - slack) ** 2).sum())
def tip(g, i): k = H.idx[f"finger{i}-3.R"]; return g[k][:3, 3] + g[k][:3, 1] * H.len[k]
def fingers_pose(x):
    pose = {}
    for n, i in enumerate((2, 3, 4, 5)):
        c1, s, c2, c3 = x[4 + n * 4: 8 + n * 4]
        pose[f"finger{i}-1.R"] = (c1, 0, s); pose[f"finger{i}-2.R"] = (c2, 0, 0); pose[f"finger{i}-3.R"] = (c3, 0, 0)
    return pose
import os
SEAT = [float(v) for v in os.environ.get('SEAT', '-12,4,0').split(',')]   # thumb base: no further behind the screen plane than this, this far right of the edge, weight
OPEN_THUMB = {"finger1-1.R": (-25, -15, 0)}     # out of the way while the fingers are fitted
def cost(x):
    pose = fingers_pose(x); pose.update(OPEN_THUMB); C, B = frame(x[:4]); g = H.fk(pose); V = H.skin(g); Q = (V - C) @ B.T; D = sd(Q)
    c = float((np.maximum(0, -D[SUB] - 1.0) ** 2).sum()) * 60
    c += max(0.0, float(D[PALM].min())) ** 2 * 3                       # the palm touches the back
    c += float((np.maximum(0, 6 - D[ARM]) ** 2).sum()) * 2             # the forearm stays clear of it
    for i in (2, 3, 4, 5):
        t = B @ (tip(g, i) - C); far = PART[f"finger{i}-3.R"]; mid = PART[f"finger{i}-2.R"]
        c += max(0.0, float(D[far].min())) ** 2 * 2 + max(0.0, float(D[mid].min())) ** 2 * 0.5
        w = 0.5 if i < 5 else 0.12                                     # hooked over the left edge, pad on the glass's rim
        c += ((t[0] - (-pw / 2 + 4)) ** 2 + (t[2] - (pt / 2 + 6)) ** 2) * w
        c1, s, c2, c3 = x[4 + (i - 2) * 4: 8 + (i - 2) * 4]
        c += s * s * 0.05 + (c3 - 0.7 * c2) ** 2 * 0.004
        for v, lo, hi in ((c1, -10, 90), (c2, 0, 105), (c3, 0, 75), (s, -12, 12)): c += (max(0, lo - v) + max(0, v - hi)) ** 2 * 5
    k3 = B @ (head(g, "finger3-1.R") - C); c += (k3[1] + 12) ** 2 * 0.05   # held a little below the middle
    # The device's edge sits in beside the thumb's base, not out in front of it: a thumb that
    # starts behind the device spends its length getting round the edge and reaches nothing.
    tb = B @ (head(g, "finger1-1.R") - C); c += (max(0.0, SEAT[0] - tb[2]) ** 2 + max(0.0, pw / 2 + SEAT[1] - tb[0]) ** 2) * SEAT[2]
    c += (max(0, 8 - x[3]) + max(0, x[3] - 40)) ** 2 * 5
    return c
def search(cost, x, sig, n):
    best = cost(x)
    for it in range(n):
        k = rng.integers(1, 4); idx = rng.choice(len(x), k, replace=False); y = x.copy()
        y[idx] += rng.normal(0, 1, k) * sig[idx] * (0.3 if it > n // 2 else 1.0); cy = cost(y)
        if cy < best: x, best = y, cy
    return x, best
x, c = search(cost, np.array([-5, 40, 18, 28] + [25, 0, 60, 45] * 4, float), np.array([6, 6, 3, 5] + [10, 3, 12, 10] * 4, float), 6000)
C, B = frame(x[:4]); base = fingers_pose(x)
print("fingers cost", round(c, 1), "phone ox, oy, gap, tilt", x[:4].round(1).tolist())
R_T = 8.0
LIMS = [float(v) for v in os.environ.get('LIMS', '70,60,70,75,25,85').split(',')]
FLAT = float(os.environ.get('FLAT', '0.6'))
BASE_SLACK = float(os.environ.get('BASE_SLACK', '2.5'))
def thumb_pose(t): return {"finger1-1.R": tuple(t[:3]), "finger1-2.R": (t[3], 0, t[4]), "finger1-3.R": (t[5], 0, 0)}
THUMB = np.concatenate([PART[f"finger1-{j}.R"] for j in (2, 3)])[::3]          # the thumb itself
THENAR = np.concatenate([PART["finger1-1.R"], PART["wrist.R"], PART["metacarpal1.R"]])[::3]   # the flesh at its base
def thumb(target, lift, start=None, pull=None, along=0.0):     # target: right, up on the screen in mm from its centre
    def tc(t):
        pose = dict(base); pose.update(thumb_pose(t)); g = H.fk(pose); c = through(H.skin(g, THUMB), B, C, 1.5) * 180 + through(H.skin(g, THENAR), B, C, BASE_SLACK) * 180
        q = B @ (tip(g, 1) - C); c += ((q[0] - target[0]) ** 2 + (q[1] - target[1]) ** 2) + (q[2] - (pt / 2 + R_T * 0.75 + lift)) ** 2 * 2
        k = H.idx["finger1-3.R"]; c += max(0, abs((B @ g[k][:3, 1])[2]) - FLAT) ** 2 * 300      # the pad, not the nail, faces the glass
        c += sum(max(0, abs(v) - lim) ** 2 for v, lim in zip(t, LIMS)) * 3 + float((t * t).sum()) * 0.002
        if along: c += (1.0 - (B @ (g[k][:3, 1] / np.linalg.norm(g[k][:3, 1])))[1]) ** 2 * along   # lying up the device's edge
        if pull is not None: c += float(((t - pull) ** 2).sum()) * 0.02
        return c
    t, c = search(tc, np.zeros(6) if start is None else start.copy(), np.array([10, 8, 10, 10, 4, 10.0]) * (1.0 if start is None else 0.5), 2500 if start is None else ITER)
    pose = dict(base); pose.update(thumb_pose(t)); q = B @ (tip(H.fk(pose), 1) - C)
    return t, float(np.hypot(q[0] - target[0], q[1] - target[1]))
tb = B @ (head(G0, "finger1-1.R") - C)
print("thumb base in the phone's frame (right, up, out) mm", tb.round(1).tolist(), "thumb bones mm", [round(H.len[H.idx[f"finger1-{j}.R"]], 1) for j in (1, 2, 3)])
ITER = int(os.environ.get("ITER", "900"))
# At rest the thumb lies up the device's edge, its pad on the frame: it comes over the glass only to press.
rest_t, err = thumb(np.array([pw / 2 - 2.5, tb[1] + 58]), 0.0, along=400.0); print("thumb rest miss mm", round(err, 1))
pose = dict(base); pose.update(thumb_pose(rest_t)); out = {"device_mm": [pw, ph, pt]}
if "--tap" in sys.argv:
    u, v = opt("--tap", 2, None); t, err = thumb(np.array([(u - 0.5) * sw, (0.5 - v) * sh]), 0.0, rest_t)
    print("tap miss mm", round(err, 1)); pose.update(thumb_pose(t))
# The thumb at a grid of screen points, touching and lifted: the engine taps anywhere by blending
# between them. Each starts from its neighbour and is held near it, so the blend is smooth.
nu, nv = (int(v) for v in opt("--grid", 2, [5, 7])); LIFT = 9.0; grid = []
for iv in range(nv):
    row_start = grid[-nu]["t"] if grid else rest_t
    for iu in range(nu):
        u = 1 - (iu + 0.5) / nu; v = 1 - (iv + 0.5) / nv               # from the thumb's corner outwards
        tgt = np.array([(u - 0.5) * sw, (0.5 - v) * sh]); start = row_start if iu == 0 else grid[-1]["t"]
        t, miss = thumb(tgt, 0.0, start, start); h, _ = thumb(tgt, LIFT, t, t)
        grid.append({"u": u, "v": v, "miss": miss, "t": t, "h": h})
if grid: print("thumb reaches", sum(c["miss"] < 5 for c in grid), "of", len(grid), "grid points; misses mm:", [round(c["miss"]) for c in grid])
g = H.fk(pose); V = H.skin(g); D = sd((V - C) @ B.T)
print("through the phone: verts", int((D < -1).sum()), "deepest mm", round(float(-D.min()), 1))
M = np.eye(4); M[:3, :3] = B.T; M[:3, 3] = C     # device -> hand space (mm)
out.update({"device_in_hand": M.tolist(), "rotations": H.quats(pose), "euler": {k: list(map(float, v)) for k, v in pose.items()}})
json.dump(out, open(sys.argv[2], "w"), indent=1)
# The engine reads this one (hand.rs, Grip::parse): metres, the matrix row by row.
Mm = M.copy(); Mm[:3, 3] /= 1000
with open(sys.argv[2].rsplit(".", 1)[0] + ".txt", "w") as o:
    o.write(f"height {ph / 1000:.5f}\ndevice " + " ".join(f"{v:.6f}" for v in Mm.ravel()) + "\n")
    for n, q in H.quats(pose).items(): o.write(f"joint {n} " + " ".join(f"{v:.6f}" for v in q) + "\n")
    # thumb <u> <v> <miss mm> then the three thumb joints touching and the three lifted, x y z w each
    for c in grid:
        qs = [q for t in (c["t"], c["h"]) for q in H.quats(thumb_pose(t)).values()]
        o.write(f"thumb {c['u']:.4f} {c['v']:.4f} {c['miss']:.2f} " + " ".join(f"{v:.6f}" for q in qs for v in q) + "\n")
if "--obj" in sys.argv:
    with open(sys.argv[sys.argv.index("--obj") + 1], "w") as o:
        Q = ((V - C) @ B.T) / 1000                     # in the phone's frame, metres
        for q in Q: o.write(f"v {q[0]:.5f} {q[1]:.5f} {q[2]:.5f}\n")
        for t in H.uv: o.write(f"vt {t[0]:.5f} {1 - t[1]:.5f}\n")
        for t in H.tri + 1: o.write(f"f {t[0]}/{t[0]} {t[1]}/{t[1]} {t[2]}/{t[2]}\n")
