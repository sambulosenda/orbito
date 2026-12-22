# Smooths a spot of the hand where the scan has a burr: the web between the middle and the ring
# finger, where the scanner saw neither side and left a torn flap. The skin within `reach` of the
# spot relaxes toward its neighbours, less toward the rim; the rest of the hand is left to the bit.
# usage: web.py <hand_r.glb> [x y z reach]      (rewrites the file's points and normals in place; mm, at rest)
import json, struct, sys, numpy as np
def main(path, spot, reach, passes=120):
    d = bytearray(open(path, "rb").read()); n = struct.unpack("<I", d[12:16])[0]; J = json.loads(d[20:20 + n]); base = 28 + n
    m = next(nd for nd in J["nodes"] if "mesh" in nd and "skin" in nd); pr = J["meshes"][m["mesh"]]["primitives"][0]; at = pr["attributes"]
    def view(i, k):
        a = J["accessors"][i]; bv = J["bufferViews"][a["bufferView"]]; dt = {5123: np.uint16, 5125: np.uint32, 5126: np.float32}[a["componentType"]]
        assert not bv.get("byteStride") or bv["byteStride"] == k * np.dtype(dt).itemsize
        off = base + bv.get("byteOffset", 0) + a.get("byteOffset", 0); return off, np.frombuffer(bytes(d), dt, a["count"] * k, off).reshape(-1, k).copy()
    po, P = view(at["POSITION"], 3); no, N = view(at["NORMAL"], 3); I = view(pr["indices"], 1)[1].reshape(-1, 3)
    V = P.astype(float) * 1000
    _, first, weld = np.unique(np.round(V, 3), axis=0, return_index=True, return_inverse=True); weld = weld.ravel()    # points a texture seam split are one
    X = V[first]; T = weld[I.astype(int)]; E = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]]); E = np.unique(np.sort(E, 1), axis=0); E = E[E[:, 0] != E[:, 1]]
    far = np.linalg.norm(X - spot, axis=1); k = np.clip(1 - far / reach, 0, 1); k = (k * k * (3 - 2 * k))[:, None]; near = k[:, 0] > 0
    E = E[near[E].any(1)]; deg = np.maximum(np.bincount(E.ravel(), minlength=len(X)), 1)[:, None]; was = X.copy()
    for _ in range(passes):
        s = np.zeros_like(X); np.add.at(s, E[:, 0], X[E[:, 1]]); np.add.at(s, E[:, 1], X[E[:, 0]]); X += (s / deg - X) * k * 0.5 * near[:, None]
    F = np.cross(X[T[:, 1]] - X[T[:, 0]], X[T[:, 2]] - X[T[:, 0]]); S = np.zeros_like(X)
    for c in range(3): np.add.at(S, T[:, c], F)
    S /= np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-9); mine = near[weld]
    P[mine] = (X[weld][mine] / 1000).astype(np.float32)
    b = N[mine] * (1 - k[weld][mine]) + S[weld][mine] * k[weld][mine]; N[mine] = (b / np.linalg.norm(b, axis=1, keepdims=True)).astype(np.float32)
    d[po:po + P.nbytes] = P.tobytes(); d[no:no + N.nbytes] = N.tobytes(); open(path, "wb").write(d)
    print("smoothed", int(mine.sum()), "of", len(P), "points; moved at most", round(float(np.linalg.norm(X - was, axis=1).max()), 2), "mm")
if __name__ == "__main__":
    v = [float(a) for a in sys.argv[2:6]] or [-491.7, 940.4, 261.8, 7.0]
    main(sys.argv[1], np.array(v[:3]), v[3])
