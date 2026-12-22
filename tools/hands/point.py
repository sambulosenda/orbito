# The second hand: a right hand pointing, its index finger out to tap the screen.
# usage: point.py <hand_r.glb> <out.txt> [--obj posed.obj u v]   (obj: tapping screen point u, v of a Pro, for preview.py)
# Writes the pose (joint lines, as a grip's) and where the fingertip's pad is in the hand's space:
#   tip x y z (metres), axis (the way the finger points), pad (the way the pad faces).
import sys, json, math, numpy as np, glb
H = glb.Hand(sys.argv[1]); G0 = H.rest
def head(g, n): return g[H.idx[n]][:3, 3]
wrist = head(G0, "wrist.R"); kn = np.array([head(G0, f"finger{i}-1.R") for i in (2, 3, 4, 5)])
f = kn.mean(0) - wrist; f /= np.linalg.norm(f)
a = kn[0] - kn[3]; a -= f * a.dot(f); a /= np.linalg.norm(a)
p = np.cross(a, f)
if np.dot(head(G0, "finger1-3.R") - (kn.mean(0) + wrist) / 2, p) < 0: p = -p
pose = {"finger2-1.R": (12, 0, 0), "finger2-2.R": (14, 0, 0), "finger2-3.R": (8, 0, 0)}
for i, (c1, c2, c3) in ((3, (70, 92, 55)), (4, (76, 95, 58)), (5, (80, 92, 55))):
    pose[f"finger{i}-1.R"] = (c1, 0, 0); pose[f"finger{i}-2.R"] = (c2, 0, 0); pose[f"finger{i}-3.R"] = (c3, 0, 0)
# The thumb rests across the curled middle finger, out of the way of the screen and of a hand
# holding the device: fitted so its tip lies on that finger's middle joint without going into it.
rng = np.random.default_rng(3)
LIM = np.array([70, 60, 70, 75, 25, 85.0])
def thumb_pose(t): return {"finger1-1.R": (t[0], t[1], t[2]), "finger1-2.R": (t[3], 0, t[4]), "finger1-3.R": (t[5], 0, 0)}
def seg(P, a, b):
    ab = b - a; s = np.clip(((P - a) @ ab) / ab.dot(ab), 0, 1); return np.linalg.norm(P - a - np.outer(s, ab), axis=1)
TV = np.where(np.isin(H.dom, [H.idx[f"finger1-{j}.R"] for j in (2, 3)]))[0][::2]
def cost(t):
    q = dict(pose); q.update(thumb_pose(t)); g = H.fk(q); P = H.skin(g, TV)
    k = H.idx["finger1-3.R"]; tip = g[k][:3, 3] + g[k][:3, 1] / np.linalg.norm(g[k][:3, 1]) * 22
    rest = (head(g, "finger3-2.R") + head(g, "finger2-1.R")) / 2 + p * 4 + a * 9      # on the side of the middle finger, by the index knuckle
    c = np.linalg.norm(tip - rest) ** 2 * 0.02
    for f in (2, 3, 4):
        for j in (1, 2):
            c += (np.maximum(0, 8.0 - seg(P, head(g, f"finger{f}-{j}.R"), head(g, f"finger{f}-{j + 1}.R"))) ** 2).sum() * 0.5
    return c + (np.maximum(0, np.abs(t) - LIM) ** 2).sum()
t = np.zeros(6); c = cost(t)
for i in range(4000):
    n = t + rng.normal(0, 1, 6) * np.array([10, 8, 10, 10, 4, 10.0]) * (1 - i / 4400)
    cn = cost(n)
    if cn < c: t, c = n, cn
print("thumb", t.round(1).tolist(), "cost", round(c, 2))
pose.update(thumb_pose(t))
g = H.fk(pose); V = H.skin(g)
k = H.idx["finger2-3.R"]; axis = g[k][:3, 1] / np.linalg.norm(g[k][:3, 1])
pad = p - axis * p.dot(axis); pad /= np.linalg.norm(pad)
own = V[H.dom == k]; along = (own - g[k][:3, 3]) @ axis
far = own[along > along.max() - 9.0]                      # the last 9 mm of the finger
tip = far[np.argmax(far @ pad)]                           # its point furthest to the pad's side
with open(sys.argv[2], "w") as o:
    o.write("tip " + " ".join(f"{v / 1000:.6f}" for v in tip) + "\naxis " + " ".join(f"{v:.6f}" for v in axis) + "\npad " + " ".join(f"{v:.6f}" for v in pad) + "\n")
    for n, q in H.quats(pose).items(): o.write(f"joint {n} " + " ".join(f"{v:.6f}" for v in q) + "\n")
print("tip mm", tip.round(1).tolist())
if "--obj" in sys.argv:
    i = sys.argv.index("--obj"); u, v = float(sys.argv[i + 2]), float(sys.argv[i + 3])
    # as the engine places it: the finger comes down onto the glass from the lower right
    d = np.array([-0.42, 0.60, -0.68]); d /= np.linalg.norm(d); m = np.array([0.0, 0.0, -1.0]); m -= d * m.dot(d); m /= np.linalg.norm(m)
    A = np.array([axis, pad, np.cross(axis, pad)]); Bm = np.array([d, m, np.cross(d, m)]); Rm = Bm.T @ A
    target = np.array([(u - 0.5) * 66.6, (0.5 - v) * 144.7, 4.4])
    Q = ((V - tip) @ Rm.T + target) / 1000
    with open(sys.argv[i + 1], "w") as o:
        for q in Q: o.write(f"v {q[0]:.5f} {q[1]:.5f} {q[2]:.5f}\n")
        for t in H.uv: o.write(f"vt {t[0]:.5f} {1 - t[1]:.5f}\n")
        for t in H.tri + 1: o.write(f"f {t[0]}/{t[0]} {t[1]}/{t[1]} {t[2]}/{t[2]}\n")
