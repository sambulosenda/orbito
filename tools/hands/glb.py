# Reads the hand .glb into numpy: joints, rest pose, skin and mesh. Lengths in mm.
import json, struct, numpy as np
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
def quat_mat(q):
    x, y, z, w = q
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])
def mat_quat(m):
    t = m[0, 0] + m[1, 1] + m[2, 2]
    if t > 0: s = np.sqrt(t + 1) * 2; q = [(m[2,1]-m[1,2])/s, (m[0,2]-m[2,0])/s, (m[1,0]-m[0,1])/s, s/4]
    elif m[0,0] > m[1,1] and m[0,0] > m[2,2]: s = np.sqrt(1+m[0,0]-m[1,1]-m[2,2])*2; q = [s/4, (m[0,1]+m[1,0])/s, (m[0,2]+m[2,0])/s, (m[2,1]-m[1,2])/s]
    elif m[1,1] > m[2,2]: s = np.sqrt(1+m[1,1]-m[0,0]-m[2,2])*2; q = [(m[0,1]+m[1,0])/s, s/4, (m[1,2]+m[2,1])/s, (m[0,2]-m[2,0])/s]
    else: s = np.sqrt(1+m[2,2]-m[0,0]-m[1,1])*2; q = [(m[0,2]+m[2,0])/s, (m[1,2]+m[2,1])/s, s/4, (m[1,0]-m[0,1])/s]
    return np.array(q)
def euler(e):   # degrees, about the joint's own X then Y then Z
    x, y, z = np.radians(e); cx, sx, cy, sy, cz, sz = np.cos(x), np.sin(x), np.cos(y), np.sin(y), np.cos(z), np.sin(z)
    return np.array([[cz,-sz,0],[sz,cz,0],[0,0,1]]) @ np.array([[cy,0,sy],[0,1,0],[-sy,0,cy]]) @ np.array([[1,0,0],[0,cx,-sx],[0,sx,cx]])
class Hand:
    def __init__(self, path):
        d = open(path, "rb").read(); n = struct.unpack("<I", d[12:16])[0]; self.j = J = json.loads(d[20:20+n]); bin_ = d[28+n:]
        def acc(i):
            a = J["accessors"][i]; bv = J["bufferViews"][a["bufferView"]]; k = NC[a["type"]]; dt = CT[a["componentType"]]
            off = bv.get("byteOffset", 0) + a.get("byteOffset", 0); st = bv.get("byteStride")
            if st and st != k * np.dtype(dt).itemsize:
                return np.array([np.frombuffer(bin_, dt, k, off + i * st) for i in range(a["count"])])
            return np.frombuffer(bin_, dt, a["count"] * k, off).reshape(a["count"], k)
        sk = J["skins"][0]; nodes = J["nodes"]; self.joints = sk["joints"]; self.names = [nodes[i]["name"] for i in self.joints]
        self.idx = {n: i for i, n in enumerate(self.names)}
        self.ibm = acc(sk["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1).astype(float); self.ibm[:, :3, 3] *= 1000
        par = {}
        for i, nd in enumerate(nodes):
            for c in nd.get("children", []): par[c] = i
        def local(nd):
            m = np.eye(4); m[:3, :3] = quat_mat(nd.get("rotation", [0, 0, 0, 1])) * np.array(nd.get("scale", [1, 1, 1])); m[:3, 3] = np.array(nd.get("translation", [0, 0, 0])) * 1000; return m
        def glob(i): return (glob(par[i]) if i in par else np.eye(4)) @ local(nodes[i])
        self.parent = [self.joints.index(par[i]) if par.get(i) in self.joints else -1 for i in self.joints]
        self.root = [glob(par[i]) if (i in par and par[i] not in self.joints) else None for i in self.joints]
        self.local = [local(nodes[i]) for i in self.joints]
        self.rest_q = [np.array(nodes[i].get("rotation", [0, 0, 0, 1]), float) for i in self.joints]
        self.order = sorted(range(len(self.joints)), key=lambda k: self._depth(k))
        m = next(nd for nd in nodes if "mesh" in nd and "skin" in nd); pr = J["meshes"][m["mesh"]]["primitives"][0]; at = pr["attributes"]
        self.v = acc(at["POSITION"]).astype(float) * 1000; self.uv = acc(at["TEXCOORD_0"]).astype(float); self.tri = acc(pr["indices"]).reshape(-1, 3).astype(int)
        self.vj = acc(at["JOINTS_0"]).astype(int); self.vw = acc(at["WEIGHTS_0"]).astype(float)
        if self.vw.max() > 1.5: self.vw /= 255.0 if self.vw.max() <= 255 else 65535.0
        self.vw /= self.vw.sum(1, keepdims=True); self.vh = np.c_[self.v, np.ones(len(self.v))]
        self.dom = self.vj[np.arange(len(self.v)), self.vw.argmax(1)]
        g = self.fk({}); self.rest = g
        self.child = {k: [c for c in range(len(self.joints)) if self.parent[c] == k] for k in range(len(self.joints))}
        self.len = {}
        for k in range(len(self.joints)):
            y = g[k][:3, 1]; own = self.v[self.dom == k]
            ch = [c for c in self.child[k] if self.names[c][:7] == self.names[k][:7]]
            self.len[k] = float(np.dot(g[ch[0]][:3, 3] - g[k][:3, 3], y)) if ch else (float(((own - g[k][:3, 3]) @ y).max()) - 4.0 if len(own) else 20.0)
    def _depth(self, k): return 0 if self.parent[k] < 0 else 1 + self._depth(self.parent[k])
    def fk(self, pose):   # pose: {joint name: (x, y, z) degrees added to the rest rotation}
        g = [None] * len(self.joints)
        for k in self.order:
            m = self.local[k]
            if self.names[k] in pose: m = m.copy(); m[:3, :3] = m[:3, :3] @ euler(pose[self.names[k]])
            g[k] = (g[self.parent[k]] if self.parent[k] >= 0 else (self.root[k] if self.root[k] is not None else np.eye(4))) @ m
        return g
    def skin(self, g, idx=None):   # the skinned vertices (those in `idx`, or all)
        S = np.array([g[k] @ self.ibm[k] for k in range(len(g))])                      # J x 4 x 4
        if idx is None: return np.einsum("vk,vkij,vj->vi", self.vw, S[self.vj], self.vh)[:, :3]
        return np.einsum("vk,vkij,vj->vi", self.vw[idx], S[self.vj[idx]], self.vh[idx])[:, :3]
    def quats(self, pose): return {n: mat_quat(quat_mat(self.rest_q[self.idx[n]]) @ euler(e)).tolist() for n, e in pose.items()}
