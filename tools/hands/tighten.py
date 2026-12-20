# Narrows the skin's blend across each joint of the fingers and thumb. Weights spread wider than
# the finger is thick bend it like a hose; a finger bends at a knuckle. For each pair of bones
# along a finger, a point's share between the two is pushed towards the nearer one:
# f -> f^p / (f^p + (1 - f)^p). What the point takes from other bones is left as it is.
# usage: tighten.py <hand_r.glb> <power>      (rewrites the file's weights in place; 1 changes nothing)
import numpy as np
def pairs(names):
    out = []
    for f in range(1, 6):
        for a, b in ((2, 3), (1, 2)):
            na, nb = f"finger{f}-{a}.R", f"finger{f}-{b}.R"
            if na in names and nb in names: out.append((names.index(na), names.index(nb)))
    return out
def tightened(names, vj, vw, p):
    vw = vw.copy(); rows = np.arange(len(vw))
    for ia, ib in pairs(list(names)):
        ka = (vj == ia) & (vw > 0); kb = (vj == ib) & (vw > 0); both = ka.any(1) & kb.any(1)
        ca = ka.argmax(1); cb = kb.argmax(1)
        wa = vw[rows, ca][both]; wb = vw[rows, cb][both]; t = wa + wb; f = wb / t
        f = f ** p / (f ** p + (1 - f) ** p)
        vw[rows[both], ca[both]] = t * (1 - f); vw[rows[both], cb[both]] = t * f
    return vw
if __name__ == "__main__":
    import sys, json, struct
    path, p = sys.argv[1], float(sys.argv[2])
    d = bytearray(open(path, "rb").read()); n = struct.unpack("<I", d[12:16])[0]; J = json.loads(d[20:20 + n]); base = 28 + n
    sk = J["skins"][0]; names = [J["nodes"][i]["name"] for i in sk["joints"]]
    m = next(nd for nd in J["nodes"] if "mesh" in nd and "skin" in nd); at = J["meshes"][m["mesh"]]["primitives"][0]["attributes"]
    def view(i, dt, k):
        a = J["accessors"][i]; bv = J["bufferViews"][a["bufferView"]]; assert not bv.get("byteStride") or bv["byteStride"] == k * np.dtype(dt).itemsize
        off = base + bv.get("byteOffset", 0) + a.get("byteOffset", 0); return a, off, np.frombuffer(d, dt, a["count"] * k, off).reshape(a["count"], k)
    CT = {5121: np.uint8, 5123: np.uint16, 5126: np.float32}
    ja, _, vj = view(at["JOINTS_0"], CT[J["accessors"][at["JOINTS_0"]]["componentType"]], 4)
    wa, off, vw = view(at["WEIGHTS_0"], CT[J["accessors"][at["WEIGHTS_0"]]["componentType"]], 4)
    assert wa["componentType"] == 5126, "weights are not floats"
    w = vw.astype(float); w /= w.sum(1, keepdims=True); new = tightened(names, vj.astype(int), w, p).astype(np.float32)
    changed = int((np.abs(new - vw) > 1e-4).any(1).sum())
    d[off:off + new.nbytes] = new.tobytes(); open(path, "wb").write(d)
    print("tightened", len(pairs(names)), "joints by", p, "; points changed", changed)
