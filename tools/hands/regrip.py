# Joins a hold and a typing grip (grip.py, and grip.py --taps) into the one file the engine reads,
# with the hand half way between them. The engine shifts from one grip to the other by turning
# every joint, and the hand about its wrist, from the hold's to the typing grip's, bending
# towards a half-way hand (hand.rs, Grip::pose). Half way between two grips that each wrap the
# phone the fingers are inside it: this fits the half-way hand (the hand backed off a little,
# its fingers and thumb opened) so that the skin stays out of the phone all the way across.
# usage: regrip.py <hand_r.glb> <hold.json> <taps.json> <out.txt>   (reads <hold>.txt and <taps>.txt beside the .json)
import json, sys, numpy as np, glb
rng = np.random.default_rng(2)
H = glb.Hand(sys.argv[1]); A = json.load(open(sys.argv[2])); B = json.load(open(sys.argv[3]))
HALF = np.array(A["device_mm"]) / 2
def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return np.array([aw*bx + ax*bw + ay*bz - az*by, aw*by - ax*bz + ay*bw + az*bx, aw*bz + ax*by - ay*bx + az*bw, aw*bw - ax*bx - ay*by - az*bz])
def slerp(a, b, k):
    d = float(a @ b)
    if d < 0: b, d = -b, -d
    if d > 0.9995: q = a + (b - a) * k; return q / np.linalg.norm(q)
    th = np.arccos(d); return (np.sin((1 - k) * th) * a + np.sin(k * th) * b) / np.sin(th)
def bend(a, m, b, k): return slerp(slerp(a, m, k), slerp(m, b, k), k)
NAMES = sorted(set(A["rotations"]) | set(B["rotations"]))
def quats(g): return {n: np.array(g["rotations"][n]) if n in g["rotations"] else H.rest_q[H.idx[n]] for n in NAMES}
def placed(g):          # the hand's space to the device's: a turn, and where the wrist goes (mm)
    M = np.array(g["device_in_hand"]); R = M[:3, :3].T; return glb.mat_quat(R), R @ (WRIST - M[:3, 3])
WRIST = H.rest[H.idx["wrist.R"]][:3, 3]
QA, QB = quats(A), quats(B); (RA, PA), (RB, PB) = placed(A), placed(B)
def fk(q):
    g = [None] * len(H.joints)
    for k in H.order:
        m = H.local[k]
        if H.names[k] in q: m = m.copy(); m[:3, :3] = glb.quat_mat(q[H.names[k]])
        g[k] = (g[H.parent[k]] if H.parent[k] >= 0 else (H.root[k] if H.root[k] is not None else np.eye(4))) @ m
    return g
SUB = np.arange(len(H.v))[::max(1, len(H.v) // 5000)]
def sd(q):
    d = np.abs(q) - HALF
    return np.linalg.norm(np.maximum(d, 0), axis=-1) + np.minimum(d.max(-1), 0)
def skin_at(QM, RM, PM, k):   # the skin in the device's frame (mm), k of the way across
    q = {n: bend(QA[n], QM[n], QB[n], k) for n in NAMES}; r = glb.quat_mat(bend(RA, RM, RB, k))
    p = (1 - k) ** 2 * PA + 2 * k * (1 - k) * PM + k * k * PB
    return (H.skin(fk(q), SUB) - WRIST) @ r.T + p
# The half-way hand, from the mean of the two: backed off (3), turned (3), each finger opened at
# its knuckle and middle joint (8), the thumb's three joints turned (6).
FINGERS = [f"finger{i}-{j}.R" for i in (2, 3, 4, 5) for j in (1, 2)]
THUMB = ["finger1-1.R", "finger1-2.R", "finger1-3.R"]
def middle(x):
    QM = {n: slerp(QA[n], QB[n], 0.5) for n in NAMES}
    for n, c in zip(FINGERS, x[6:14]):
        if n in QM: QM[n] = qmul(QM[n], glb.mat_quat(glb.euler((c, 0, 0))))
    e = x[14:20]
    for n, t in zip(THUMB, ((e[0], e[1], e[2]), (e[3], 0, e[4]), (e[5], 0, 0))):
        if n in QM: QM[n] = qmul(QM[n], glb.mat_quat(glb.euler(t)))
    RM = qmul(glb.mat_quat(glb.euler(tuple(x[3:6]))), slerp(RA, RB, 0.5))
    return QM, RM, (PA + PB) / 2 + x[:3]
KS = (0.12, 0.25, 0.38, 0.5, 0.62, 0.75, 0.88)
def inside(x, slack=1.0):
    QM, RM, PM = middle(x)
    return [float((np.maximum(0, -sd(skin_at(QM, RM, PM, k)) - slack) ** 2).sum()) for k in KS]
SCALE = np.array([8, 8, 8, 6, 6, 6] + [12] * 8 + [10, 8, 10, 10, 4, 10.0])
def cost(x): return sum(inside(x)) * len(H.v) / len(SUB) / 50 + float(((x / SCALE) ** 2).sum()) * 2
x = np.zeros(20); c = cost(x); print("straight across: skin inside the phone at", [round(v) for v in inside(x)], "cost", round(c, 1))
for it in range(int(__import__("os").environ.get("TRIES", "2500"))):
    k = rng.integers(1, 4); idx = rng.choice(20, k, replace=False); y = x.copy(); y[idx] += rng.normal(0, 1, k) * SCALE[idx] * (0.3 if it > 1500 else 1.0); cy = cost(y)
    if cy < c: x, c = y, cy
print("bent through the half-way hand:", [round(v) for v in inside(x)], "cost", round(c, 1))
print("  backed off mm", x[:3].round(1).tolist(), "turned", x[3:6].round(1).tolist(), "fingers opened", x[6:14].round(0).tolist(), "thumb", x[14:].round(0).tolist())
QM, RM, PM = middle(x); R = glb.quat_mat(RM); M = np.eye(4); M[:3, :3] = R.T; M[:3, 3] = (WRIST - R.T @ PM) / 1000     # device -> hand, metres
stem = lambda p: p.rsplit(".", 1)[0] + ".txt"
with open(sys.argv[4], "w") as o:
    o.write(open(stem(sys.argv[2])).read().rstrip("\n") + "\ntaps\n" + open(stem(sys.argv[3])).read().rstrip("\n") + "\nbetween\n")
    o.write("device " + " ".join(f"{v:.6f}" for v in M.ravel()) + "\n")
    for n in NAMES: o.write(f"joint {n} " + " ".join(f"{v:.6f}" for v in QM[n]) + "\n")
