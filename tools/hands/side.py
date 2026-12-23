# Seats a hold of a device's side edge (grip.py with LIE, see README) on another device: the hand
# keeps its place from the right edge (and from the bottom one, or the middle), then all five
# fingertips are pressed on that device's own faces, and the hand that lets go of it is fitted
# (as regrip.py does for the phones held upright). Run with Blender's python (numpy).
# usage: side.py <hand_r.glb> <fitted.txt> <W H T mm fitted to> <out.txt> <W H T mm> <bottom|middle> [bend bend bend bend]
#   bend: degrees more at the middle joints of the index, middle, ring and little finger
import os, sys, numpy as np, glb
THUMB = [float(v) for v in os.environ.get('THUMB', '').split(',') if v]      # how far the thumb's tip goes from where it was fitted: across, up (mm)
A = sys.argv; H = glb.Hand(A[1]); text = open(A[2]).read().split("\n"); WAS = np.array([float(v) for v in A[3:6]]); NOW = np.array([float(v) for v in A[7:10]]); HALF = NOW / 2
BEND = ([float(v) for v in A[11:15]] + [0] * 4)[:4]; rng = np.random.default_rng(3)
Q0 = {l.split()[1]: np.array([float(v) for v in l.split()[2:6]]) for l in text if l.startswith("joint ")}; Q0 = {n: q / np.linalg.norm(q) for n, q in Q0.items()}
D = np.array([float(v) for v in next(l for l in text if l.startswith("device ")).split()[1:17]]).reshape(4, 4); D[:3, 3] *= 1000
# BACK=1: it stays on the back, a thicker device coming out towards the thumb.
# OUT=mm: further off the side edge than it was fitted, for a palm too far into it.
# BEHIND=x: the four fingers lie on the back, none of their tips further over it than x (mm
# from its middle): for a device they can't reach round.
BEHIND = float(os.environ["BEHIND"]) if os.environ.get("BEHIND") else None
move = np.array([(NOW[0] - WAS[0]) / 2 + float(os.environ.get("OUT", "0")), (WAS[1] - NOW[1]) / 2 if A[10] == "bottom" else 0, (WAS[2] - NOW[2]) / 2 if os.environ.get("BACK") else 0])
D[:3, 3] -= D[:3, :3] @ move        # the hand goes `move` over the device
# TURN=deg: the hand turned that far about the palm's place on the right edge, clockwise from the front
# (a right hand's fingers go further up, and its forearm further down).
if os.environ.get("TURN"):
    t = np.radians(float(os.environ["TURN"])); r = np.eye(4); r[:2, :2] = [[np.cos(t), -np.sin(t)], [np.sin(t), np.cos(t)]]
    at = np.array([HALF[0], -30.0, 0]); r[:3, 3] = at - r[:3, :3] @ at; D = D @ r
INV = np.linalg.inv(D); FINGERS = (1, 2, 3, 4, 5)
def fk(q):
    g = [None] * len(H.joints)
    for k in H.order:
        m = H.local[k]
        if H.names[k] in q: m = m.copy(); m[:3, :3] = glb.quat_mat(q[H.names[k]])
        g[k] = (g[H.parent[k]] if H.parent[k] >= 0 else (H.root[k] if H.root[k] is not None else np.eye(4))) @ m
    return g
def sd(q):
    d = np.abs(q) - HALF
    return np.linalg.norm(np.maximum(d, 0), axis=-1) + np.minimum(d.max(-1), 0)
name = lambda f, j: f"finger{f}-{j}.R"
def qmul(a, b): return glb.mat_quat(glb.quat_mat(a) @ glb.quat_mat(b))
def turned(f, x):
    e = ((x[0], x[4], x[1]), (x[2], 0, 0), (x[3], 0, 0))
    return {name(f, j): qmul(Q0.get(name(f, j), H.rest_q[H.idx[name(f, j)]]), glb.mat_quat(glb.euler(e[j - 1]))) for j in (1, 2, 3)}
Q = dict(Q0)
for f in FINGERS:                    # one finger at a time: they don't move each other
    ix = [np.where(H.dom == H.idx[name(f, j)])[0][::3] for j in (1, 2, 3)]; pick = np.concatenate(ix); cut = np.cumsum([len(i) for i in ix])[:2]
    def look(x):
        g = fk({**Q, **turned(f, x)}); v = H.skin(g, pick) @ INV[:3, :3].T + INV[:3, 3]; k = H.idx[name(f, 3)]
        return [-p[:, 2] - HALF[2] if BEHIND is not None and f > 1 else sd(p) for p in np.split(v, cut)], INV[:3, :3] @ (g[k][:3, 3] + g[k][:3, 1] * H.len[k]) + INV[:3, 3]
    d0, tip0 = look(np.zeros(5)); bend = 0 if f == 1 else BEND[f - 2]
    if f == 1 and THUMB: tip0 = tip0 + np.array([*THUMB, 0])
    if BEHIND is not None and f > 1: tip0 = np.array([max(tip0[0], BEHIND), tip0[1], -HALF[2] - 6])
    def errors(x):
        d, tip = look(x); d = [np.sort(p)[:6].mean() for p in d]
        return np.array([(d[2] + 1.1) * 6, max(0, -1.2 - d[0]) * 4, max(0, -1.2 - d[1]) * 4, (x[2] - bend) * 0.12, x[0] * 0.04, x[1] * 0.08, x[3] * 0.06, x[4] * (0.08 if f == 1 else 5), *((tip - tip0) * ([0.5, 0.5, 0.05] if f == 1 and THUMB else [0.15, 0.15, 0.05]))])
    x, lam = np.zeros(5), 1.0; e = errors(x)
    for _ in range(40):
        J = np.array([(errors(x + np.eye(5)[i] * 0.2) - e) / 0.2 for i in range(5)]).T
        y = x + np.clip(np.linalg.solve(J.T @ J + lam * np.eye(5), -J.T @ e), -6, 6); ey = errors(y)
        if ey @ ey < e @ e:
            small = e @ e - ey @ ey < 1e-4; x, e, lam = y, ey, lam * 0.4
            if small: break
        else: lam *= 4
    d, tip = look(x); print(f"finger {f}: turned {x.round(1).tolist()} off mm, by bone {[round(float(p.min()), 1) for p in d]} (tip was {d0[2].min():.1f}), tip at {tip.round(0).tolist()}")
    Q.update(turned(f, x))
# The hand let go (regrip.py's way): backed off (3), turned (3), thumb and fingers opened to its rest (5).
NAMES = sorted(Q); REST = {n: H.rest_q[H.idx[n]] for n in NAMES}; WRIST = H.rest[H.idx["wrist.R"]][:3, 3]; ARM = H.rest[H.idx["lowerarm01.R"]][:3, 3] - WRIST; ARM /= np.linalg.norm(ARM)
RA = glb.mat_quat(D[:3, :3].T); PA = D[:3, :3].T @ (WRIST - D[:3, 3]); HELD = -sd((H.skin(fk(Q)) - D[:3, 3]) @ D[:3, :3]); SUB = np.union1d(np.arange(len(H.v))[::max(1, len(H.v) // 4000)], np.where(HELD > 1.0)[0])      # (all that is pressed in, a few of the rest)
def slerp(a, b, k):
    d = float(a @ b)
    if d < 0: b, d = -b, -d
    if d > 0.9995: q = a + (b - a) * k; return q / np.linalg.norm(q)
    th = np.arccos(d); return (np.sin((1 - k) * th) * a + np.sin(k * th) * b) / np.sin(th)
glide = lambda x: (lambda t: t * t * t * (t * (6 * t - 15) + 10))(min(max(x, 0.0), 1.0))
def opened(away, j):                 # hand.rs, `opened`: what is let go first (the thumb) to last (the palm)
    last = 0.21 if j is None else 0.21 * 0.8 * (0.12 if j[0] == 1 else (j[0] - 1) / 4) - (j[1] - 1) * 0.008
    return glide((away - max(last, 0)) / 0.24)
part = {n: (int(n[6]), int(n[8])) if n.startswith("finger") else None for n in NAMES}
def let_go(y):
    QF = {n: slerp(Q[n], REST[n], float(np.clip(y[5 + part[n][0]], 0, 1))) if part[n] else Q[n] for n in NAMES}
    return QF, qmul(glb.mat_quat(glb.euler(tuple(y[3:6]))), RA), PA + y[:3]
def skin(free, away, out=0.0):
    QF, RF, PF = free; k = opened(away, None); r = glb.quat_mat(slerp(RA, RF, k))
    return (H.skin(fk({n: slerp(Q[n], QF[n], opened(away, part[n])) for n in NAMES}), SUB) - WRIST) @ r.T + PA + (PF - PA) * k + r @ ARM * out
def over(v): return np.where(v[:, 2] > HALF[2], np.maximum(0, np.minimum(HALF[0] - np.abs(v[:, 0]), HALF[1] - np.abs(v[:, 1]))), 0)
SCALE = np.array([20, 20, 20, 10, 10, 10] + [0.3] * 5); W = len(H.v) / len(SUB) / 50
def cost(y):
    free = let_go(y); c = sum(float((np.maximum(0, -sd(skin(free, a)) - 1.0) ** 2).sum()) for a in (0.06, 0.12, 0.18, 0.24, 0.3, 0.36))
    for out in (0, 15, 40, 90, 160): v = skin(free, 0.45, out); c += float((np.maximum(0, 4 - sd(v)) ** 2).sum()) + float((over(v) ** 2).sum()) * 0.3
    return c * W + float(((y[:6] / SCALE[:6]) ** 2).sum()) * 2 + float(((y[6:] - 0.6) ** 2).sum()) * 4
y = np.array([25, -5, -12, 0, 0, 0] + [0.6] * 5, float); c = cost(y)
for it in range(700):
    ix = rng.choice(11, rng.integers(1, 4), replace=False); z = y.copy(); z[ix] += rng.normal(0, 1, len(ix)) * SCALE[ix] * (0.3 if it > 400 else 1.0); z[6:] = np.clip(z[6:], 0, 1); cz = cost(z)
    if cz < c: y, c = z, cz
free = let_go(y)
print("held: deepest mm", round(float(HELD.max()), 1)); print("let go: cost", round(c, 1), "deepest mm while it opens", [round(-float(sd(skin(free, a)).min()), 1) for a in (0, 0.06, 0.12, 0.18, 0.24, 0.3, 0.36, 0.45)], "nearest on the way out", [round(float(sd(skin(free, 0.45, o)).min()), 1) for o in (0, 40, 160)], "moved", y.round(1).tolist())
def block(q, R, P):
    r = glb.quat_mat(R); M = np.eye(4); M[:3, :3] = r.T; M[:3, 3] = (WRIST - r.T @ P) / 1000
    return "device " + " ".join(f"{v:.6f}" for v in M.ravel()) + "\n" + "".join(f"joint {n} " + " ".join(f"{v:.6f}" for v in q[n]) + "\n" for n in NAMES)
open(A[6], "w").write(f"height {NOW[1] / 1000:.5f}\n" + block(Q, RA, PA) + "free\n" + block(*free))
