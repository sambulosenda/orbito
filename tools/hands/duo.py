# The holds of an iPhone Duo by its right half, joined into the one file the engine reads: open
# (side.py on the whole phone laid flat), closed (side.py on the shut one, BACK=1), and between them
# the thumb out beside the edge, clear of the other half as it swings over. All in the frame of the
# right half: its middle, x away from the hinge, y up, z out of the inner screen.
# usage: duo.py <hand_r.glb> <open.txt> <closed.txt> <out.txt>
import sys, numpy as np, glb
H = glb.Hand(sys.argv[1]); W, HT, T, GAP = 82.3, 117.8, 5.2, 0.9; rng = np.random.default_rng(5)
def read(p):
    parts, now = {}, "hold"
    for l in open(p).read().split("\n"):
        w = l.split()
        if not w: continue
        if len(w) == 1: now = w[0]; continue
        g = parts.setdefault(now, {"q": {}})
        if w[0] == "device": g["m"] = np.array([float(v) for v in w[1:]]).reshape(4, 4); g["m"][:3, 3] *= 1000
        if w[0] == "joint": g["q"][w[1]] = np.array([float(v) for v in w[2:]])
    return parts
def onto(m, at): m = m.copy(); m[:3, 3] += m[:3, :3] @ np.array(at, float); return m       # the frame moved to `at` in it
A, B = read(sys.argv[2]), read(sys.argv[3])
for g in A.values(): g["m"] = onto(g["m"], (W / 2, 0, 0))
for g in B.values(): g["m"] = onto(g["m"], (0, 0, -(T + GAP) / 2))
NAMES = sorted(A["hold"]["q"]); THUMB = [f"finger1-{j}.R" for j in (1, 2, 3)]; WRIST = H.rest[H.idx["wrist.R"]][:3, 3]
def slerp(a, b, k):
    d = float(a @ b)
    if d < 0: b, d = -b, -d
    if d > 0.9995: q = a + (b - a) * k; return q / np.linalg.norm(q)
    th = np.arccos(d); return (np.sin((1 - k) * th) * a + np.sin(k * th) * b) / np.sin(th)
def bend(a, m, b, k): return slerp(slerp(a, m, k), slerp(m, b, k), k)
def fk(q):
    g = [None] * len(H.joints)
    for k in H.order:
        m = H.local[k]
        if H.names[k] in q: m = m.copy(); m[:3, :3] = glb.quat_mat(q[H.names[k]])
        g[k] = (g[H.parent[k]] if H.parent[k] >= 0 else (H.root[k] if H.root[k] is not None else np.eye(4))) @ m
    return g
def placed(g): R = g["m"][:3, :3].T; return glb.mat_quat(R), R @ (WRIST - g["m"][:3, 3])
(RA, PA), (RB, PB) = placed(A["hold"]), placed(B["hold"]); QA, QB = A["hold"]["q"], B["hold"]["q"]
print("the hand moves between open and closed, mm", (PB - PA).round(1).tolist())
SUB = np.arange(len(H.v))[::12]; TH = np.where(np.isin(H.dom, [H.idx[n] for n in THUMB]))[0][::4]
def pose(QM, k, ix):
    q = {n: bend(QA[n], QM[n], QB[n], k) for n in NAMES}; r = glb.quat_mat(bend(RA, slerp(RA, RB, 0.5), RB, k)); p = PA + (PB - PA) * k
    return (H.skin(fk(q), ix) - WRIST) @ r.T + p
def box(v, half): d = np.abs(v) - half; return np.linalg.norm(np.maximum(d, 0), axis=-1) + np.minimum(d.max(-1), 0)
LEAF = np.array([W, HT, T]) / 2
def leaves(v, fold):                 # how far skin is from either half, the other one `fold` degrees open (180 flat)
    a = np.radians(fold); h = v + np.array([W / 2, 0, -T / 2 - GAP / 2])      # from the hinge's line, between the inner faces
    # the other half lies along (cos a, sin a) from the hinge (over this one shut, away from it flat), its back beyond
    x, z = h[:, 0] * np.cos(a) + h[:, 2] * np.sin(a), -h[:, 0] * np.sin(a) + h[:, 2] * np.cos(a)
    return np.minimum(box(v, LEAF), box(np.c_[x - W / 2, h[:, 1], z - T / 2 - GAP / 2], LEAF))
def shift(fold): s = np.clip((fold - 50) / 60, 0, 1); return 0.5 * (1 - s * s * (3 - 2 * s))      # the engine's, moving
def middle(e):
    QM = {n: slerp(QA[n], QB[n], 0.5) for n in NAMES}
    for n, t in zip(THUMB, ((e[0], e[1], e[2]), (e[3], 0, 0), (e[4], 0, 0))):
        want = glb.mat_quat(glb.quat_mat(QM[n]) @ glb.euler(t)); QM[n] = slerp(QM[n], want, 2.0)       # the path only goes half way to it
    return QM
FOLDS = (0, 6, 15, 30, 50, 75, 100, 130, 160, 180)
def cost(e):
    QM = middle(e); c = sum(float((np.maximum(0, 2.5 - leaves(pose(QM, shift(f), TH), f)) ** 2).sum()) for f in FOLDS[:7])
    c += sum(float((np.maximum(0, -1.0 - leaves(pose(QM, k, TH), 0)) ** 2).sum()) for k in (0.6, 0.7, 0.8, 0.9)) + sum(float((np.maximum(0, -1.0 - leaves(pose(QM, k, TH), 180)) ** 2).sum()) for k in (0.1, 0.2, 0.3, 0.4))
    return c / len(TH) * 40 + float(((np.array(e) / 25) ** 2).sum())
x = np.zeros(5); c = cost(x); print("thumb straight across: cost", round(c, 1))
for it in range(500):
    ix = rng.choice(5, rng.integers(1, 4), replace=False); y = x.copy(); y[ix] += rng.normal(0, 14 if it < 300 else 4, len(ix)); y = np.clip(y, -60, 60); cy = cost(y)
    if cy < c: x, c = y, cy
QM = middle(x); print("thumb out beside the edge: cost", round(c, 1), "turned", x.round(0).tolist())
print("nearest mm (minus: inside) as it folds", {f: round(float(leaves(pose(QM, shift(f), SUB), f).min()), 1) for f in FOLDS})
print("  thumb leaving the cover", {k: round(float(leaves(pose(QM, k, SUB), 0).min()), 1) for k in (1.0, 0.9, 0.8, 0.7, 0.6, 0.5)})
def block(q, m):
    m = m.copy(); m[:3, 3] /= 1000
    return "device " + " ".join(f"{v:.6f}" for v in m.ravel()) + "\n" + "".join(f"joint {n} " + " ".join(f"{v:.6f}" for v in q[n]) + "\n" for n in NAMES)
R = glb.quat_mat(slerp(RA, RB, 0.5)); M = np.eye(4); M[:3, :3] = R.T; M[:3, 3] = WRIST - R.T @ ((PA + PB) / 2)
open(sys.argv[4], "w").write(f"height {HT / 1000:.5f}\n" + block(QA, A["hold"]["m"]) + "taps\n" + block(QB, B["hold"]["m"]) + "between\n" + block(QM, M) + "free\n" + block(B["free"]["q"], B["free"]["m"]))
