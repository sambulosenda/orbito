# Rearranges the fingers of a finished grip without letting go: each of the index, middle and ring
# slides along the phone's edge and bends more or less, its tip still on the phone, as a hand that
# has settled holds one. The hold only: the phone's place, the thumb, the little finger under the
# bottom edge and the typing grip stay as they are. Run with Blender's python (numpy).
# usage: relax.py <hand_r.glb> <grip.txt> <out.txt> <width> <height> <thickness mm> <index> <middle> <ring> [bend bend bend]
#   index middle ring: how far up the edge each fingertip goes, mm
#   bend: degrees more at each one's middle joint (its end joint gives to keep the tip on the phone)
import sys, numpy as np, glb
H = glb.Hand(sys.argv[1]); text = open(sys.argv[2]).read().split("\n")
HALF = np.array([float(v) for v in sys.argv[4:7]]) / 2; UP = [float(v) for v in sys.argv[7:10]]; BEND = [float(v) for v in sys.argv[10:13]] or [0, 0, 0]
hold = next((i for i, l in enumerate(text) if l.strip() in ("taps", "free", "between")), len(text))
Q0 = {l.split()[1]: np.array([float(v) for v in l.split()[2:6]]) for l in text[:hold] if l.startswith("joint ")}
D = np.array([float(v) for v in next(l for l in text if l.startswith("device ")).split()[1:17]]).reshape(4, 4); D[:3, 3] *= 1000
INV = np.linalg.inv(D)
def fk(turns):                       # turns: {joint: (flex, spread) degrees on top of the grip's own}
    g = [None] * len(H.joints)
    for k in H.order:
        m = H.local[k].copy(); n = H.names[k]
        if n in Q0: m[:3, :3] = glb.quat_mat(Q0[n] / np.linalg.norm(Q0[n]))
        if n in turns: m[:3, :3] = m[:3, :3] @ glb.euler((turns[n][0], 0, turns[n][1]))
        g[k] = (g[H.parent[k]] if H.parent[k] >= 0 else (H.root[k] if H.root[k] is not None else np.eye(4))) @ m
    return g
def on_phone(g, ix): return H.skin(g, ix) @ INV[:3, :3].T + INV[:3, 3]
def sd(q):
    d = np.abs(q) - HALF
    return np.linalg.norm(np.maximum(d, 0), axis=-1) + np.minimum(d.max(-1), 0)
FINGERS = (2, 3, 4)
skin = {(f, j): np.where(H.dom == H.idx[f"finger{f}-{j}.R"])[0][::6] for f in (2, 3, 4, 5) for j in (1, 2, 3)}
PICK = np.concatenate(list(skin.values())); at = np.cumsum([0] + [len(v) for v in skin.values()]); part = {k: slice(at[i], at[i + 1]) for i, k in enumerate(skin)}
def bones(g, f):                     # its three bones, as segments in the phone's frame
    p = [g[H.idx[f"finger{f}-{j}.R"]][:3, 3] for j in (1, 2, 3)]; k = H.idx[f"finger{f}-3.R"]; p.append(p[2] + g[k][:3, 1] * H.len[k])
    return [INV[:3, :3] @ q + INV[:3, 3] for q in p]
def between(a, b):                   # the least distance of two fingers' middle lines, bone by bone
    t = np.linspace(0, 1, 9)[:, None]; out = []
    for i in (1, 2):
        P = a[i] * (1 - t) + a[i + 1] * t; Q = np.concatenate([b[j] * (1 - t) + b[j + 1] * t for j in (0, 1, 2)])
        out.append(np.linalg.norm(P[:, None] - Q[None], axis=2).min())
    return np.array(out)
def state(x):
    x = x.reshape(3, 4); turns = {}
    for (c1, sp, c2, c3), f in zip(x, FINGERS): turns.update({f"finger{f}-1.R": (c1, sp), f"finger{f}-2.R": (c2, 0), f"finger{f}-3.R": (c3, 0)})
    g = fk(turns); V = on_phone(g, PICK); d = sd(V); b = {f: bones(g, f) for f in (2, 3, 4, 5)}
    return d, b
d0, b0 = state(np.zeros(12)); WIDE = [15.5, 15.0]          # finger middles, touching: middle and end bones, mm
ROOM = {f: np.minimum(between(b0[f], b0[f + 1]), WIDE) for f in FINGERS}
def soft(d, k=1.5): return -k * np.log(np.exp(-d / k).mean())     # the nearest skin, smoothly
# A tip the grip leaves short of this phone (it was fitted to one a little wider) comes in to press as the rest do.
PRESS = 1.1; SHY = {f: max(0.0, float(d0[part[(f, 3)]].min()) + PRESS) for f in FINGERS}
def errors(x):
    d, b = state(x); e = []; X = x.reshape(3, 4)
    for n, f in enumerate(FINGERS):
        tip = b[f][3] - b0[f][3]; far = part[(f, 3)]
        e += [(tip[1] - UP[n]) * 1.0, tip[0] * 0.5, tip[2] * 0.5, (soft(d[far]) - soft(d0[far]) + SHY[f]) * 3.0]
        for j in (1, 2, 3): e.append(max(0.0, -d[part[(f, j)]].min() - max(1.2, -d0[part[(f, j)]].min())) * 4)
        e += list(np.maximum(0, ROOM[f] - between(b[f], b[f + 1])) * 2.0)
        e += [(X[n, 2] - BEND[n]) * 0.12, X[n, 0] * 0.03, X[n, 1] * 0.05, X[n, 3] * 0.03]
    return np.array(e)
x = np.zeros(12); lam = 1.0; e = errors(x)
for it in range(60):                 # Levenberg-Marquardt, slopes by small steps
    J = np.array([(errors(x + np.eye(12)[i] * 0.2) - e) / 0.2 for i in range(12)]).T
    step = np.linalg.solve(J.T @ J + lam * np.eye(12), -J.T @ e); y = x + np.clip(step, -6, 6); ey = errors(y)
    if ey @ ey < e @ e:
        done = e @ e - ey @ ey < 1e-5; x, e, lam = y, ey, lam * 0.4
        if done: break
    else: lam *= 4
d, b = state(x)
print("turns (knuckle, spread, middle, end)", x.reshape(3, 4).round(1).tolist())
print("  tips up", [round(float(b[f][3][1] - b0[f][3][1]), 1) for f in FINGERS], "off the phone", [round(float(d[part[(f, 3)]].min()), 1) for f in FINGERS], "was", [round(float(d0[part[(f, 3)]].min()), 1) for f in FINGERS])
print("  finger to finger", {f"{f}-{f+1}": between(b[f], b[f + 1]).round(1).tolist() for f in FINGERS}, "was", {f"{f}-{f+1}": between(b0[f], b0[f + 1]).round(1).tolist() for f in FINGERS})
new = {}
for n, f in enumerate(FINGERS):
    c1, sp, c2, c3 = x.reshape(3, 4)[n]
    for j, t in ((1, (c1, 0, sp)), (2, (c2, 0, 0)), (3, (c3, 0, 0))):
        k = f"finger{f}-{j}.R"; new[k] = glb.mat_quat(glb.quat_mat(Q0[k] / np.linalg.norm(Q0[k])) @ glb.euler(t))
for i in range(hold):
    w = text[i].split()
    if len(w) == 6 and w[0] == "joint" and w[1] in new: text[i] = f"joint {w[1]} " + " ".join(f"{v:.6f}" for v in new[w[1]])
open(sys.argv[3], "w").write("\n".join(text))
