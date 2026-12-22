# Closes the seams the scan was stitched along: narrow grooves up the side of a finger, where the
# surface folds by up to 60 degrees from one point to the next and a light from the side draws a
# crack (the index finger's is 46 mm long). The points on a groove and close round it relax toward
# their neighbours, less with the distance; the rest of the hand is left to the bit.
# usage: seams.py <hand_r.glb>      (rewrites the file's points and normals in place)
import json, struct, sys, numpy as np
SHARP = 17.0                                      # degrees between neighbouring normals: more is a fold
LONG = 7.0                                        # mm: shorter runs of folds are skin
FULL, REACH = 1.6, 4.5                            # mm from the groove: relaxed all the way, and not at all
FINGERS = ("finger2-2.R", "finger2-3.R", "finger4-3.R")          # the ones it shows on
def main(path, passes=150):
    d = bytearray(open(path, "rb").read()); n = struct.unpack("<I", d[12:16])[0]; J = json.loads(d[20:20 + n]); base = 28 + n
    pr = J["meshes"][0]["primitives"][0]; at = pr["attributes"]
    def view(i, k):
        a = J["accessors"][i]; bv = J["bufferViews"][a["bufferView"]]; dt = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}[a["componentType"]]
        off = base + bv.get("byteOffset", 0) + a.get("byteOffset", 0); return off, np.frombuffer(bytes(d), dt, a["count"] * k, off).reshape(-1, k).copy()
    po, P = view(at["POSITION"], 3); no, N = view(at["NORMAL"], 3); T = view(pr["indices"], 1)[1].reshape(-1, 3).astype(int)
    who = np.array([J["nodes"][k]["name"] for k in J["skins"][0]["joints"]])[view(at["JOINTS_0"], 4)[1][np.arange(len(P)), view(at["WEIGHTS_0"], 4)[1].argmax(1)]]
    _, first, weld = np.unique(np.round(P.astype(float) * 1000, 3), axis=0, return_index=True, return_inverse=True); weld = weld.ravel()
    X = P[first].astype(float) * 1000; M = N[first].astype(float); who = who[first]; T = weld[T]
    E = np.unique(np.sort(np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]]), 1), axis=0); E = E[E[:, 0] != E[:, 1]]
    fold = np.degrees(np.arccos(np.clip((M[E[:, 0]] * M[E[:, 1]]).sum(1), -1, 1))) > SHARP
    root = {}
    def find(a):
        while root.setdefault(a, a) != a: root[a] = root[root[a]]; a = root[a]
        return a
    for a, b in E[fold]: root[find(a)] = find(b)
    runs = {}
    for a in list(root): runs.setdefault(find(a), []).append(a)
    seam = [g for g in runs.values() if np.isin(who[g], FINGERS).mean() > 0.5 and np.linalg.norm(np.ptp(X[g], 0)) > LONG]
    assert seam, "no seam: closed already?"
    seam = np.concatenate(seam); far = np.full(len(X), np.inf)
    for g in np.array_split(seam, len(seam) // 40 + 1): far = np.minimum(far, np.linalg.norm(X[:, None] - X[g][None], axis=2).min(1))
    k = np.clip((REACH - far) / (REACH - FULL), 0, 1); k = (k * k * (3 - 2 * k))[:, None]; near = k[:, 0] > 0
    e = E[near[E].any(1)]; deg = np.maximum(np.bincount(e.ravel(), minlength=len(X)), 1)[:, None]; was = X.copy()
    for _ in range(passes):
        s = np.stack([np.bincount(e[:, 0], X[e[:, 1], c], len(X)) + np.bincount(e[:, 1], X[e[:, 0], c], len(X)) for c in range(3)], 1)
        X += (s / deg - X) * k * 0.5
    F = np.cross(X[T[:, 1]] - X[T[:, 0]], X[T[:, 2]] - X[T[:, 0]]); S = np.zeros_like(X)
    for c in range(3): np.add.at(S, T[:, c], F)
    S /= np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-9); mine = near[weld]
    P[mine] = (X[weld][mine] / 1000).astype(np.float32)
    b = N[mine] * (1 - k[weld][mine]) + S[weld][mine] * k[weld][mine]; N[mine] = (b / np.linalg.norm(b, axis=1, keepdims=True)).astype(np.float32)
    d[po:po + P.nbytes] = P.tobytes(); d[no:no + N.nbytes] = N.tobytes(); open(path, "wb").write(d)
    print("closed", len(seam), "points of seam; moved", int(mine.sum()), "of", len(P), "at most", round(float(np.linalg.norm(X - was, axis=1).max()), 2), "mm")
if __name__ == "__main__": main(sys.argv[1])
