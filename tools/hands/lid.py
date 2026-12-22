# The hand that opens a laptop: the index and middle fingers catch the lid's lip from under it,
# the ring and little ones curl away, the thumb lies along them. It moves, so it has four poses:
# lifting, then (each after a `pose` line) reaching in, high up with the lid, and at ease as it leaves.
# usage: lid.py <hand_r.glb> <out.txt>
# Writes lines as point.py's, meaning: tip, the middle of the ball of the index fingertip (metres);
# axis, the way the forearm points; pad, the way the palm faces.
import sys, numpy as np, glb
H = glb.Hand(sys.argv[1]); BALL = 7.2
# Degrees on top of the scan's own bends (its hand lies nearly flat, its fingers spread): each
# finger's knuckle, middle and end; how much of `TOGETHER` its knuckles close; the thumb's three as
# x, y, z; and the wrist's: towards the thumb, about the arm, towards the palm.
TOGETHER = {2: 6, 3: -1, 4: -10, 5: -13}
POSES = {
    "lift": dict(wrist=(17, 0, -16), close=1.0, thumb=((18, 0, 16), (12, 0, 0), (12, 0, 0)), f2=(5, 13, 8), f3=(8, 17, 10), f4=(9, 19, 11), f5=(7, 20, 12)),
    "reach": dict(wrist=(8, 0, -19), close=0.4, thumb=((6, 0, 6), (4, 0, 0), (4, 0, 0)), f2=(-5, 5, 4), f3=(-4, 9, 5), f4=(-1, 12, 7), f5=(-3, 14, 8)),
    "high": dict(wrist=(15, 0, 8), close=1.0, thumb=((22, 0, 18), (14, 0, 0), (16, 0, 0)), f2=(-4, 9, 6), f3=(-1, 13, 8), f4=(3, 18, 11), f5=(4, 22, 13)),
    "ease": dict(wrist=(6, 0, -14), close=0.7, thumb=((12, 0, 8), (8, 0, 0), (10, 0, 0)), f2=(8, 18, 10), f3=(14, 24, 13), f4=(18, 29, 16), f5=(19, 31, 17)),
}
if len(sys.argv) > 3: exec(open(sys.argv[3]).read())
def joints(p):
    out = {f"finger{f}-{j}.R": (p[f"f{f}"][j - 1], 0, TOGETHER[f] * p["close"] if j == 1 else 0) for f in (2, 3, 4, 5) for j in (1, 2, 3)}
    out.update({f"finger1-{j}.R": p["thumb"][j - 1] for j in (1, 2, 3)}); out["wrist.R"] = p["wrist"]; return out
unit = lambda v: v / np.linalg.norm(v)
pose = joints(POSES["lift"]); g = H.fk(pose); V = H.skin(g); head = lambda n: g[H.idx[n]][:3, 3]
k = H.idx["finger2-3.R"]; way = unit(g[k][:3, 1]); own = V[H.dom == k]; along = (own - g[k][:3, 3]) @ way
ring = own[np.abs(along - (along.max() - BALL)) < 1.5]; tip = (ring.min(0) + ring.max(0)) / 2
axis = unit(head("wrist.R") - head("lowerarm01.R"))
kn = np.array([head(f"finger{i}-1.R") for i in (2, 3, 4, 5)]); pad = np.cross(unit(kn[0] - kn[3]), unit(kn.mean(0) - head("wrist.R")))
bend = way - unit(head("finger2-2.R") - head("finger2-1.R"))          # fingers bend to the palm's side
if bend @ pad < 0: pad = -pad
pad = unit(pad - axis * (pad @ axis))
with open(sys.argv[2], "w") as o:
    for n, v in (("tip", tip / 1000), ("axis", axis), ("pad", pad)): o.write(n + " " + " ".join(f"{x:.6f}" for x in v) + "\n")
    for i, p in enumerate(POSES.values()):
        if i: o.write("pose\n")
        for n, q in H.quats(joints(p)).items(): o.write(f"joint {n} " + " ".join(f"{x:.6f}" for x in q) + "\n")
B = np.array([axis, pad, np.cross(axis, pad)]); P = (V - tip) @ B.T
print("fingertip points", (B @ way).round(2).tolist(), "whole hand", P.min(0).round().tolist(), P.max(0).round().tolist())
