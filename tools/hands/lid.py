# The hand that opens a laptop, as one does it: the thumb catches the lid's lip at the notch, the
# fingers lie on top of it, and the two lift it. Part of the way up the fingers come off over the
# lid's edge and the thumb pushes it on. The palm is down all along, so the hand can go straight on
# to the trackpad. Its poses: the hold of a shut lid, then (each after a `pose` line) open round the
# lip before it closes on it, the hold of a lid open by each of ANGLES after the first, and at ease.
# usage: lid.py <hand_r.glb> <out.txt>
# Writes lines as point.py's, meaning: tip, the middle of the ball of the index fingertip (metres);
# axis, the way the forearm points; pad, the way the palm faces.
# The poses are fitted: with the lid at each angle the thumb's ball has to be on its face and the
# fingers' on its back. HOLD, printed, is `lid_hand.rs`'s table of the same name.
import sys, numpy as np, glb
H = glb.Hand(sys.argv[1]); THICK = 4.6; YAW = 48.0
ANGLES = (0, 15, 30, 45, 60)
IN = (50, 48, 36, 4, -42)                # mm the index's ball is in from the lid's edge, along its back,
OFF = (0, 0, 2, 20, 26)                 # and off the back
ROUND = (32, 65, 90, 90, 90)            # degrees the thumb's ball has gone round the lip: 0 in front of it, 90 on the face
UNDER = (0, 0, 5, 8, 9)                 # mm it is then in from the edge
SLOPES = (-7, 2, 12, 22, 28)           # the forearm's tilt that is asked for, and the palm's roll (180 flat)
ROLLS = (-172, -170, -168, -164, -160)
if len(sys.argv) > 3: exec(open(sys.argv[3]).read())
unit = lambda v: v / np.linalg.norm(v); rad = np.radians
TOGETHER = {2: 5, 3: -1, 4: -9, 5: -12}
#        wrist: to the thumb, about the arm, to the palm;  index and middle: knuckle, middle;  thumb: first x, y, z, second, end
EASY = np.array([0, 0, -4,   16, 16,   18, 18,   10, 0, 12, 10, 14.0])
LOOSE = np.array([.22, .22, .20,   .10, .14,   .10, .14,   .09, .16, .09, .09, .09])        # mm of miss a degree off that is worth
def joints(x, more=0.0):
    f = {2: (x[3], x[4], x[4] * .55), 3: (x[5], x[6], x[6] * .55)}
    f[4] = (x[5] + 3 + more, x[6] + 4 + more, x[6] * .55 + 2); f[5] = (x[5] + 3 + more, x[6] + 6 + more, x[6] * .55 + 3)
    out = {f"finger{i}-{j}.R": (b[j - 1], 0, TOGETHER[i] if j == 1 else 0) for i, b in f.items() for j in (1, 2, 3)}
    out.update({"finger1-1.R": (x[7], x[8], x[9]), "finger1-2.R": (x[10], 0, 0), "finger1-3.R": (x[11], 0, 0), "wrist.R": (x[0], x[1], x[2])}); return out
g = H.fk(joints(EASY)); head = lambda g, n: g[H.idx[n]][:3, 3]
axis = unit(head(g, "wrist.R") - head(g, "lowerarm01.R"))
kn = np.array([head(g, f"finger{i}-1.R") for i in (2, 3, 4, 5)]); pad = np.cross(unit(kn[0] - kn[3]), unit(kn.mean(0) - head(g, "wrist.R")))
way = unit(g[H.idx["finger2-3.R"]][:3, 1])
if (way - unit(head(g, "finger2-2.R") - head(g, "finger2-1.R"))) @ pad < 0: pad = -pad
pad = unit(pad - axis * (pad @ axis)); OWN = np.array([axis, pad, np.cross(axis, pad)])
# Each fingertip's ball, the way it points and the way its pad faces, as its last joint carries them.
class Tip:
    def __init__(self, f, back):
        self.k = k = H.idx[f"finger{f}-3.R"]; near = np.where(H.dom == k)[0]; V = H.skin(g, near); w = unit(g[k][:3, 1]); along = (V - g[k][:3, 3]) @ w
        ring = V[np.abs(along - (along.max() - back)) < 1.5]; c = (ring.min(0) + ring.max(0)) / 2
        bent = H.fk({**joints(EASY), f"finger{f}-3.R": (joints(EASY)[f"finger{f}-3.R"][0] + 8, 0, 0)}); face = (bent[k][:3, 1] - w); face = unit(face - w * (face @ w))
        inv = np.linalg.inv(g[k]); self.c = inv @ np.r_[c, 1]; self.w = inv[:3, :3] @ w; self.face = inv[:3, :3] @ face
        self.r = float(((ring - c) @ face).max())
    def at(self, g): return (g[self.k] @ self.c)[:3]
    def way(self, g): return g[self.k][:3, :3] @ self.w
    def pad(self, g): return g[self.k][:3, :3] @ self.face
index, middle, ring, little, thumb = Tip(2, 7.2), Tip(3, 7.5), Tip(4, 7.2), Tip(5, 6), Tip(1, 10)
# The laptop's space: x to the right, y up, z to the front (as the engine's, its deck level).
def arm(slope, roll):
    a = np.array([-np.sin(rad(YAW)) * np.cos(rad(slope)), np.sin(rad(slope)), -np.cos(rad(YAW)) * np.cos(rad(slope))])
    u = np.array([0, 1.0, 0]); u = unit(u - a * (u @ a)); c, s = np.cos(rad(roll)), np.sin(rad(roll)); p = u * c + np.cross(a, u) * s
    return np.array([a, p, np.cross(a, p)]).T @ OWN
def lid(deg): t = rad(deg); return np.array([0, -np.sin(t), -np.cos(t)]), np.array([0, np.cos(t), -np.sin(t)])     # in from the lip, and out of the back
def spots(i, spread=0.0):       # the balls' places from the lip (the edge of the face)
    inn, out = lid(ANGLES[i]); r = rad(ROUND[i]); far = thumb.r + 0.7
    f = out * (THICK + index.r + 0.6 + OFF[i] + spread) + inn * IN[i]
    return f, f + np.array([19.0, 0, 0]), inn * (UNDER[i] if ROUND[i] >= 90 else 0) - inn * np.cos(r) * far - out * np.sin(r) * far - inn * spread * .8 + out * spread * .45, inn, out      # (open, the thumb waits in front of the lip: under it is the desk)
def fit(i, start, spread=0.0, hold=None, before=None):
    f, m, th, inn, out = spots(i, spread); touching = OFF[i] < 3
    def miss(x):
        g = H.fk(joints(x[:12])); R = arm(x[12], x[13]); o = index.at(g); P = lambda t: R @ (t.at(g) - o) + f
        a = P(middle) - m; b = P(thumb) - th; w = R @ index.way(g); wm = R @ middle.way(g)
        r = [a @ out * (1.0 if touching else .4), a @ inn * (.3 if touching else .1), a[0] * .25, *(np.array([.35, 1, 1]) * b)]
        r += [12 * (R @ thumb.pad(g) @ (out if ROUND[i] >= 65 else unit(out * .8 + inn * .6)) - 1) * 1.5, (w @ out + (.22 if touching else .1)) * 9, (wm @ out + (.22 if touching else .1)) * 9]
        # (the others on top of it too, then clear over its edge: it goes on back under them)
        for t in (ring, little): r.append(min(0.0, (P(t) - f) @ out + 1.0) * .8 if touching else max(0.0, 8.0 - np.hypot(max(0, P(t) @ inn), P(t) @ out - THICK)) * .8 if P(t) @ out < THICK + 8 and P(t) @ inn > 0 else 0.0)
        if i == 4: r += [max(0.0, P(t) @ inn + 12) * .8 for t in (middle, ring, little)]
        if before is not None: r += list((x[:12] - before[:12]) * .10)
        w3 = x[:3]; r += list(np.maximum(np.abs(w3) - [18, 14, 38], 0) * .5)            # past what a wrist does
        r += list(np.minimum(x[[3, 4, 5, 6, 10, 11]] + [8, 0, 8, 0, 8, 12], 0) * .5)
        r += list((x[:12] - (EASY if hold is None else hold)) * LOOSE * (1 if hold is None else 1.5)) + [(x[12] - SLOPES[i]) * (.6 if hold is None else 3), (x[13] - ROLLS[i]) * (.3 if hold is None else 3)]
        return np.array(r)
    x = np.array(start, float); lam = 1.0; r = miss(x)
    for _ in range(60):
        J = np.array([(miss(x + d) - r) / .3 for d in np.eye(len(x)) * .3]).T; step = np.linalg.solve(J.T @ J + lam * .02 * np.eye(len(x)), -J.T @ r); new = miss(x + np.clip(step, -10, 10))
        if new @ new < r @ r: x = x + np.clip(step, -10, 10); done = (r @ r - new @ new) < 1e-5; r = new; lam = max(lam / 3, 1e-3)
        else: lam *= 4; done = lam > 1e6
        if done: break
    return x, r @ r
def told(name, x, i, spread=0.0):
    f, m, th, inn, out = spots(i, spread); g = H.fk(joints(x[:12])); R = arm(x[12], x[13]); o = index.at(g); P = (H.skin(g) - o) @ R.T + f
    a = R @ (middle.at(g) - o) + f - m; b = R @ (thumb.at(g) - o) + f - th
    hinge = 216.0; q = P @ np.array([inn, out]).T; inside = (q[:, 0] > 0) & (q[:, 0] < hinge) & (q[:, 1] > 0) & (q[:, 1] < THICK); deep = np.where(inside, np.minimum(np.minimum(q[:, 0], q[:, 1]), THICK - q[:, 1]), 0)
    t = rad(ANGLES[i]); lift = hinge * np.sin(t); ahead = hinge * (np.cos(t) - 1); deck = P[:, 1] + lift; dz = P[:, 2] + ahead
    indeck = np.where((deck < -.5) & (dz < 0), np.minimum(-.5 - deck, -dz), 0); near = (P @ np.array([1, 0, 1]) < 330)
    print(f"{name:6} middle off {a.round(1)} thumb off {b.round(1)} | in the lid {deep.max():.1f}, the deck {indeck.max():.1f}, under the desk {max(0, (-13 - deck[near]).max()):.1f} | wrist {x[:3].round()} index {x[3:5].round()} middle {x[5:7].round()} thumb {x[7:12].round()} | slope {x[12]:.1f} roll {x[13]:.1f}")
if __name__ == "__main__":
    x = np.r_[EASY, SLOPES[0], ROLLS[0]]; held = []
    for i in range(len(ANGLES)):
        x, _ = min((fit(i, s, before=held[-1] if i else None) for s in ([x] if i else [x, x + np.r_[np.zeros(2), -20, np.zeros(11)], x + np.r_[np.zeros(2), 20, np.zeros(11)]])), key=lambda v: v[1]); held.append(x)
    reach, _ = fit(0, held[0], 15.0, held[0][:12])
    ease = np.r_[2, 0, -8, 24, 30, 28, 34, 10, 0, 8, 8, 10.0]
    told("reach", reach, 0, 15.0)
    for a, i in zip(ANGLES, range(9)): told(str(a), held[i], i)
    print("balls: index", round(index.r, 1), "thumb", round(thumb.r, 1))
    print("HOLD = " + ", ".join(f"[{a}.0, {IN[i]:.1f}, {index.r + 0.6 + OFF[i]:.1f}, {held[i][12]:.1f}, {held[i][13]:.1f}]" for i, a in enumerate(ANGLES)))
    gg = H.fk(joints(held[0][:12]))
    with open(sys.argv[2], "w") as o:
        for n, v in (("tip", index.at(gg) / 1000), ("axis", axis), ("pad", pad)): o.write(n + " " + " ".join(f"{c:.6f}" for c in v) + "\n")
        for i, p in enumerate([held[0], reach, *held[1:], ease]):
            if i: o.write("pose\n")
            for n, q in H.quats(joints(p[:12])).items(): o.write(f"joint {n} " + " ".join(f"{c:.6f}" for c in q) + "\n")
