# The arm behind the hand. The scan has 22 cm of forearm, near enough a tube, with a plain drawn skin:
# enough behind a phone, and the largest thing in the picture when a hand opens a laptop. Everything
# past the wrist's seam is made again here: a forearm with its muscles, the knob of the ulna, an
# elbow and an upper arm, 56 cm in all at true size, and a skin for it grown from the painted back of
# the hand (its own fine folds, laid out afresh), with veins, hairs, freckles and a paler inside.
# It also paints the web of the thumb, which no painting saw: it had a pale smear.
# usage: arm.py <hand_r.glb> <pictures in> <pictures out>
#   rewrites the mesh in place (after web.py and seams.py; once: it says so if it is done already);
#   reads hand_{light,medium,dark} and hand_detail (.png, or the app's .jpg), writes them with the arm's skin.
import json, os, struct, subprocess, sys, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb
from texgen import fbm, noise, smoothstep, unit

SIZE = 4096
# The arm's own part of the atlas (texels: left, top, width, height), and what of the arm it shows:
# all the way round, and from FIRST to LAST mm past the wrist. Beyond that the skin is the same again,
# there and back (between TURN and LAST).
BOX = (24, 20, 1444, 1492); PAD = 20
FIRST, LAST, TURN = -12.0, 232.0, 70.0
CUT = np.radians(-128.0)                    # where the sheet of skin is slit: inside, on the little finger's side
END = 560.0
# Round the arm an angle is 0 on the back, 90 on the thumb's side, 180 inside and -90 on the little
# finger's side. Half as wide, half as deep, by how far past the wrist (mm).
AT = [0, 25, 50, 80, 120, 155, 190, 215, 240, 262, 300, 350, 420, 500, 560]
WIDE = [28.0, 27.5, 28.0, 30.0, 34.0, 37.5, 39.5, 39.0, 37.5, 36.5, 36.0, 38.5, 42.0, 45.0, 46.0]
DEEP = [25.0, 24.5, 25.0, 27.0, 30.5, 33.5, 35.5, 35.5, 35.0, 34.5, 36.5, 40.5, 45.0, 48.0, 49.0]
# Muscle and bone on that: angle, how far along, how wide round (mm), how long (mm), how high (mm).
SHAPE = [(-38, 24, 8.5, 9.0, 2.6),                                           # the ulna's head, the wrist's knob
         (72, 165, 16, 58, 4.0), (16, 145, 13, 60, 2.6), (44, 140, 6.5, 70, -2.4),    # the long muscles over the thumb's side, a groove between
         (-60, 125, 5.5, 85, -2.0), (-100, 165, 20, 55, 2.0),                       # the ulna's edge, the flexors behind it
         (150, 175, 18, 50, 1.8), (165, 28, 3.2, 24, 0.9), (140, 26, 3.0, 22, 0.7), (152, 26, 3.0, 24, -0.8),   # inside: the belly, two cords at the wrist
         (-22, 258, 12, 14, 5.5), (-85, 250, 11, 13, 3.0), (85, 256, 12, 14, 1.6), (178, 252, 22, 12, -3.0)]   # the elbow's point and sides, and its fold
BEND, OVER = 13.0, 60.0                      # the elbow is bent this far (degrees), over so many mm

def read(path):
    """A picture (a .png or the app's .jpg, the relief's fourth channel beside it)."""
    if not os.path.exists(path): a = read(path[:-3] + "jpg"); n = path[:-4] + "_a.png"; a[..., 3] = read(n)[..., 0] if os.path.exists(n) else 1; return a
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgba", "-"], capture_output=True, check=True).stdout
    return np.frombuffer(raw, np.uint8).reshape(SIZE, SIZE, 4).astype(np.float32) / 255
def write(path, a):
    raw = (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8).tobytes()
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{SIZE}x{SIZE}", "-i", "-", path], input=raw, check=True)

def blur(a, sigma, wrap=False):
    """A Gaussian blur of a picture; `wrap` round its sides."""
    r = max(1, int(sigma * 3)); k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2).astype(np.float32); k /= k.sum()
    for axis in (0, 1):
        n = a.shape[axis]; mode = "wrap" if wrap and axis == 1 else "edge"
        pad = [(0, 0)] * a.ndim; pad[axis] = (r, r); b = np.pad(a, pad, mode)
        F = np.fft.rfft(b, axis=axis); K = np.fft.rfft(np.r_[k, np.zeros(b.shape[axis] - len(k), np.float32)])
        F *= K.reshape([-1 if i == axis else 1 for i in range(a.ndim)])
        b = np.fft.irfft(F, b.shape[axis], axis=axis); a = np.take(b, np.arange(2 * r, 2 * r + n), axis).astype(np.float32)
    return a

def raster(uv, tri, values):
    """The texels a mesh's triangles cover in the atlas (flat indices), and `values` (a point) there."""
    p = uv * SIZE - 0.5; q = p[tri]; lo = np.ceil(q.min(1)).astype(int); hi = np.floor(q.max(1)).astype(int)
    e1, e2 = q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]; den = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
    ok = np.abs(den) > 1e-9; at, val = [], []
    for dy in range(int((hi - lo)[:, 1].max()) + 1):
        for dx in range(int((hi - lo)[:, 0].max()) + 1):
            x = lo + [dx, dy]; m = ok & (x <= hi).all(1)
            if not m.any(): continue
            d = x[m] - q[m, 0]; b = (d[:, 0] * e2[m, 1] - d[:, 1] * e2[m, 0]) / den[m]; c = (e1[m, 0] * d[:, 1] - e1[m, 1] * d[:, 0]) / den[m]
            i = (b > -1e-4) & (c > -1e-4) & (b + c < 1.0002)
            if not i.any(): continue
            t = tri[m][i]; b, c = b[i, None], c[i, None]
            at.append(x[m][i, 1] * SIZE + x[m][i, 0]); val.append(values[t[:, 0]] * (1 - b - c) + values[t[:, 1]] * b + values[t[:, 2]] * c)
    at = np.concatenate(at); val = np.concatenate(val); at, i = np.unique(at, return_index=True); return at, val[i]

class Arm:
    """The arm's own measure: how far past the wrist a point is (mm) and its angle round the arm."""
    def __init__(self, H):
        g = H.rest; self.o = g[H.idx["wrist.R"]][:3, 3]; e = g[H.idx["lowerarm01.R"]][:3, 3]; a = self.a = unit(e - self.o)
        kn = [g[H.idx[f"finger{i}-1.R"]][:3, 3] - self.o for i in (2, 5)]; side = kn[0] - kn[1]; side = side - a * a.dot(side)
        self.thumb = unit(side); back = np.cross(self.thumb, a)                   # which of the two is the back: away from the thumb's tip
        tip = g[H.idx["finger1-3.R"]][:3, 3] - self.o
        self.back = -back if back @ tip > 0 else back
    def of(self, P):
        d = P - self.o; s = d @ self.a; c = self.middle(s); x, y = d @ self.back - c[0], d @ self.thumb - c[1]
        return s, np.arctan2(y, x), np.hypot(x, y)
    @staticmethod
    def middle(s): return np.interp(s, [0, 30, 60, 90, 600], [0.5, 3.0, 5.0, 6.0, 6.0]), np.interp(s, [0, 40, 600], [3.0, 1.0, 1.0])
    @staticmethod
    def radius(s, f):
        k = np.arange(AT[0], AT[-1] + 1.0); ker = np.exp(-0.5 * (np.arange(-24, 25) / 9.0) ** 2); ker /= ker.sum()
        w, d = (np.interp(s, k, np.convolve(np.pad(np.interp(k, AT, v), 24, "edge"), ker, "valid")) for v in (WIDE, DEEP))
        n = 2.25; r = (np.abs(np.cos(f) / d) ** n + np.abs(np.sin(f) / w) ** n) ** (-1 / n)
        for ang, at, round_, long_, high in SHAPE:
            off = (np.degrees(f) - ang + 180) % 360 - 180
            r = r + high * np.exp(-0.5 * (np.radians(off) * r / round_) ** 2 - 0.5 * ((s - at) / long_) ** 2)
        return r
    def point(self, s, f, r):
        c = self.middle(s); return self.o + s[..., None] * self.a + (c[0] + r * np.cos(f))[..., None] * self.back + (c[1] + r * np.sin(f))[..., None] * self.thumb
    def bent(self, P):
        """The upper arm turned back at the elbow, the way it lies with the palm down."""
        d = P - self.o; s = d @ self.a; x = d @ self.back; t = np.linspace(0, END + 60, 1200)
        ang = np.radians(BEND) * smoothstep(262 - OVER / 2, 262 + OVER / 2, t); step = t[1] - t[0]
        ls = np.r_[0, np.cumsum(np.cos(ang))[:-1]] * step; lx = np.r_[0, np.cumsum(np.sin(ang))[:-1]] * step
        g = np.where(s > 0, np.interp(s, t, ang), 0); ns = np.where(s > 0, np.interp(s, t, ls), s); nx = np.where(s > 0, np.interp(s, t, lx), 0)
        return P + np.multiply.outer(ns - x * np.sin(g) - s, self.a) + np.multiply.outer(nx + x * np.cos(g) - x, self.back)

def sheet(s, f):
    """Where a point of the arm is in the atlas (texels), `f` counted on from the slit."""
    b = np.mod(s - LAST, 2 * (LAST - TURN)); s = np.where(s > LAST, LAST - np.minimum(b, 2 * (LAST - TURN) - b), s)
    return np.stack([BOX[0] + PAD + (f - CUT) / (2 * np.pi) * (BOX[2] - 2 * PAD), BOX[1] + PAD + (s - FIRST) / (LAST - FIRST) * (BOX[3] - 2 * PAD)], -1)

def islands(H):
    """Each point's piece of the atlas."""
    lab = np.arange(len(H.v))
    while True:
        m = lab[H.tri].min(1); new = lab.copy()
        for k in range(3): np.minimum.at(new, H.tri[:, k], m)
        new = new[new]
        if (new == lab).all(): return lab
        lab = new

def mesh(path, H, A):
    """The arm built on to the hand at the wrist's seam. Returns the old arm's texels and where they were."""
    lab = islands(H); s, f, _ = A.of(H.v); names, count = np.unique(lab, return_counts=True)
    old = lab == names[np.argmax([s[lab == n].max() for n in names])]; gone = old[H.tri].all(1)
    was = raster(H.uv[:], H.tri[gone], H.v)
    _, first, weld = np.unique(np.round(H.v, 3), axis=0, return_index=True, return_inverse=True); weld = weld.ravel()
    def edges(T): e = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]]); return e[(weld[e[:, 0]] != weld[e[:, 1]])]
    kept, cut = edges(H.tri[~gone]), {tuple(sorted(e)) for e in weld[edges(H.tri[gone])]}
    rim = np.array([e for e in kept if tuple(sorted(weld[e])) in cut]); nxt = {weld[a]: b for a, b in rim}; assert len(nxt) == len(rim) > 50, "no seam at the wrist"
    loop = [rim[0, 0]]
    while weld[nxt[weld[loop[-1]]]] != weld[loop[0]]: loop.append(nxt[weld[loop[-1]]])
    loop = np.array(loop); assert len(loop) == len(rim), "the wrist's seam is not one loop"
    s0, f0, r0 = s[loop], np.unwrap(f[loop]), A.of(H.v[loop])[2]; turn = np.sign(f0[-1] - f0[0])
    if turn < 0: loop, s0, f0, r0 = loop[::-1], s0[::-1], f0[::-1], r0[::-1]
    j = np.argmin(np.mod(f0 - CUT, 2 * np.pi)); loop, s0, r0 = np.roll(loop, -j), np.roll(s0, -j), np.roll(r0, -j)      # from the slit on, once round
    f0 = np.unwrap(np.roll(f0, -j)); f0 += CUT + np.mod(f0[0] - CUT, 2 * np.pi) - f0[0]
    m = len(loop); f0 = np.minimum.accumulate(np.maximum.accumulate(f0)[::-1])[::-1]
    # Rings, close by the seam and further apart on the upper arm; each point goes from its place on
    # the seam to its place on an even ring over the first 30 mm. The scan's own shape gives way to the drawn one over 60.
    t = np.concatenate([np.arange(0, 50, 1.6), np.arange(50, 270, 2.6), np.arange(270, END + 1, 6.0)]); n = len(t)
    w = smoothstep(0, 30, t)[:, None]; even = CUT + 2 * np.pi * np.arange(m) / m
    F = f0[None] * (1 - w) + even[None] * w; S = t[:, None] + s0[None] * (1 - w)
    # the scan's radius where it still counts: the mean of its points near by
    pts = np.nonzero((s > -14) & (s < 75))[0]; ps, pf, pr = s[pts], f[pts], A.of(H.v[pts])[2]; R = A.radius(S, F); near = t < 66
    for i in np.nonzero(near)[0]:
        for a in np.array_split(np.arange(m), 8):
            d2 = (ps[None] - S[i, a, None]) ** 2 + (((pf[None] - F[i, a, None] + np.pi) % (2 * np.pi) - np.pi) * 27) ** 2; q = np.exp(-d2 / (2 * 1.3 ** 2))
            r = (q * pr[None]).sum(1) / np.maximum(q.sum(1), 1e-12); k = smoothstep(18, 64, t[i])
            R[i, a] = r * (1 - k) + R[i, a] * k
    off = r0 - R[0]; R += off[None] * (1 - smoothstep(0, 8, t))[:, None]
    # (the scan has next to no knob on the wrist: the drawn one stands on it too)
    ang, at, rd, lg, hi = SHAPE[0]; o_ = (np.degrees(F) - ang + 180) % 360 - 180
    R += hi * np.exp(-0.5 * (np.radians(o_) * R / rd) ** 2 - 0.5 * ((S - at) / lg) ** 2) * (1 - smoothstep(18, 64, t))[:, None] * smoothstep(0, 10, t)[:, None]
    X = A.point(S, F, R); X[0] = H.v[loop]
    X = A.bent(X)
    # normals: across the grid; at the seam the hand's own
    dn = np.roll(X, -1, 1) - np.roll(X, 1, 1); dt = np.gradient(X, axis=0); N = unit(np.cross(dn, dt)); out = X - X.mean(1, keepdims=True)
    if (N * out).sum(-1).mean() < 0: N = -N
    raw = open(path, "rb").read(); hn = acc(raw, H.j, "NORMAL").astype(float); k = smoothstep(0, 5, t)[:, None, None]
    N = unit(hn[loop][None] * (1 - k) + N * k)
    # each ring closes on a copy of its first point, a turn further round the sheet
    ring = lambda a: np.concatenate([a, a[:, :1]], 1); F2 = np.concatenate([F, F[:, :1] + 2 * np.pi], 1)
    uv = sheet(ring(S), F2).reshape(-1, 2) / SIZE; px = uv * SIZE - BOX[:2]
    assert px.min() >= 2 and (px <= np.array(BOX[2:]) - 2).all(), "the arm runs off its sheet of skin: %s to %s" % (px.min(0), px.max(0))
    at_ = np.arange(n * (m + 1)).reshape(n, m + 1); a, b, c, d = at_[:-1, :-1].ravel(), at_[:-1, 1:].ravel(), at_[1:, :-1].ravel(), at_[1:, 1:].ravel()
    T = np.concatenate([np.stack([a, b, d], 1), np.stack([a, d, c], 1)]); Xf, Nf = ring(X).reshape(-1, 3), ring(N).reshape(-1, 3)
    if (np.cross(Xf[T[:, 1]] - Xf[T[:, 0]], Xf[T[:, 2]] - Xf[T[:, 0]]) * Nf[T[:, 0]]).sum() < 0: T = T[:, ::-1]
    # weights: the seam's own at the seam, all the forearm's from 25 mm on
    fore = H.idx["lowerarm02.R"]; W = np.zeros((m + 1, len(H.names))); L = np.r_[loop, loop[0]]
    for c_ in range(4): np.add.at(W, (np.arange(m + 1), H.vj[L, c_]), H.vw[L, c_])
    W = W[None] * (1 - smoothstep(0, 25, t))[:, None, None]; W[:, :, fore] += 1 - W.sum(2)
    vj = np.argsort(-W, axis=2)[:, :, :4].reshape(-1, 4); vw = np.take_along_axis(W.reshape(-1, W.shape[2]), vj, 1); vw /= vw.sum(1, keepdims=True)
    # the hand's points that are still used, then the arm's
    use = np.unique(H.tri[~gone]); new = np.full(len(H.v), -1); new[use] = np.arange(len(use))
    rewrite(path, raw, H.j, {"POSITION": np.r_[H.v[use], Xf] / 1000, "NORMAL": np.r_[hn[use], Nf], "TEXCOORD_0": np.r_[H.uv[use], uv],
        "JOINTS_0": np.r_[H.vj[use], vj], "WEIGHTS_0": np.r_[H.vw[use], vw]}, np.r_[new[H.tri[~gone]], T + len(use)])
    print("the arm:", len(Xf), "points on", m, "round the seam, in place of", int(old.sum()), "; the hand", len(use))
    return was

def acc(raw, J, name):
    pr = J["meshes"][0]["primitives"][0]; a = J["accessors"][pr["indices"] if name == "indices" else pr["attributes"][name]]; bv = J["bufferViews"][a["bufferView"]]
    n = struct.unpack("<I", raw[12:16])[0]; k = glb.NC[a["type"]]
    return np.frombuffer(raw, glb.CT[a["componentType"]], a["count"] * k, 28 + n + bv.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, k)

def rewrite(path, raw, J, arrays, tri):
    n = struct.unpack("<I", raw[12:16])[0]; base = 28 + n; pr = J["meshes"][0]["primitives"][0]; blob = b""; put = {}
    for name, a in list(arrays.items()) + [("indices", tri.reshape(-1, 1))]:
        i = pr["indices"] if name == "indices" else pr["attributes"][name]; c = J["accessors"][i]; dt = glb.CT[c["componentType"]]
        a = np.asarray(a); a = a * (np.iinfo(dt).max if np.issubdtype(dt, np.integer) and name == "WEIGHTS_0" else 1)
        if name == "indices" and a.max() > np.iinfo(dt).max: dt = np.uint32; c["componentType"] = 5125
        a = (np.round(a) if np.issubdtype(dt, np.integer) else a).astype(dt); put[c["bufferView"]] = a.tobytes(); c["count"] = len(a)
        if "min" in c: c["min"], c["max"] = a.min(0).tolist(), a.max(0).tolist()
    for i, bv in enumerate(J["bufferViews"]):
        b = put.get(i, raw[base + bv.get("byteOffset", 0):base + bv.get("byteOffset", 0) + bv["byteLength"]]); blob += b"\0" * (-len(blob) % 4)
        bv["byteOffset"], bv["byteLength"] = len(blob), len(b); blob += b
    blob += b"\0" * (-len(blob) % 4); J["buffers"][0]["byteLength"] = len(blob); J["asset"]["extras"] = {"arm": 1}
    j = json.dumps(J, separators=(",", ":")).encode(); j += b" " * (-len(j) % 4)
    open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28 + len(j) + len(blob)) + struct.pack("<I4s", len(j), b"JSON") + j + struct.pack("<I4s", len(blob), b"BIN\0") + blob)

# ---------- the skin ----------
def patchwork(src, ok, h, w, rng, block=54, lap=18):
    """`src`'s texture over an `h` by `w` sheet that meets itself at its sides: squares of it laid
    edge over edge, each the one of many that fits those beside it best, joined along the line where they differ least."""
    out = np.zeros((h + block, w + block, src.shape[2]), np.float32); step = block - lap
    good = np.argwhere(ok[:ok.shape[0] - block, :ok.shape[1] - block] & ok[block - 1:-1, block - 1:-1] & ok[:ok.shape[0] - block, block - 1:-1] & ok[block - 1:-1, :ok.shape[1] - block])
    def seam(e):                                       # down a strip: 0 before the line of least difference, 1 after
        c = e.copy()
        for y in range(1, len(c)):
            p = np.pad(c[y - 1], 1, constant_values=1e9); c[y] += np.minimum(np.minimum(p[:-2], p[1:-1]), p[2:])
        m = np.zeros_like(c); x = int(c[-1].argmin())
        for y in range(len(c) - 1, -1, -1):
            if y < len(c) - 1: lo = max(x - 1, 0); x = lo + int(c[y, lo:x + 2].argmin())
            m[y] = np.clip((np.arange(c.shape[1]) - x) / 2.0 + 0.5, 0, 1)
        return m
    for y in range(0, h, step):
        for x in range(0, w, step):
            best = None
            for gy, gx in good[rng.integers(0, len(good), 60)]:
                b = src[gy:gy + block, gx:gx + block]; b = b[:, ::-1] if rng.random() < 0.5 else b; e = 0.0
                if x: e += ((b[:, :lap] - out[y:y + block, x:x + lap]) ** 2).sum()
                if y: e += ((b[:lap] - out[y:y + lap, x:x + block]) ** 2).sum()
                if best is None or e < best[0]: best = (e, b)
            b = best[1]; m = np.ones((block, block), np.float32)
            if x: m[:, :lap] = np.minimum(m[:, :lap], seam(((b[:, :lap] - out[y:y + block, x:x + lap]) ** 2).sum(2)))
            if y: m[:lap] = np.minimum(m[:lap], seam(((b[:lap] - out[y:y + lap, x:x + block]) ** 2).sum(2).T).T)
            out[y:y + block, x:x + block] = out[y:y + block, x:x + block] * (1 - m[..., None]) + b * m[..., None]
    k = smoothstep(0, block - 1, np.arange(block, dtype=np.float32))[None, :, None]      # the sides meet
    out[:, :block] = out[:, :block] * np.sqrt(k) + out[:, w:w + block] * np.sqrt(1 - k)
    return out[:h, :w]

def lines(shape, paths, metric, width):
    """How near each texel is to any of `paths` (points across, down; a strength each), as a ridge `width` mm wide."""
    out = np.zeros(shape, np.float32); h, w = shape
    for P, k in paths:
        for (x0, y0), (x1, y1), ka in zip(P[:-1], P[1:], k):
            mx = metric[int(np.clip(y0, 0, h - 1))]; r = 4 * width; rx, ry = int(r / mx[0]) + 1, int(r / mx[1]) + 1
            X = np.arange(int(min(x0, x1)) - rx, int(max(x0, x1)) + rx + 1); Y = np.arange(max(int(min(y0, y1)) - ry, 0), min(int(max(y0, y1)) + ry + 1, h))
            if len(Y) == 0: continue
            gx, gy = np.meshgrid(X, Y); dx, dy = (x1 - x0) * mx[0], (y1 - y0) * mx[1]; q = np.clip(((gx - x0) * mx[0] * dx + (gy - y0) * mx[1] * dy) / max(dx * dx + dy * dy, 1e-9), 0, 1)
            d = np.hypot((gx - x0) * mx[0] - q * dx, (gy - y0) * mx[1] - q * dy); v = ka * np.exp(-0.5 * (d / width) ** 2)
            np.maximum.at(out, (gy, gx % w), v.astype(np.float32))
    return out

# The veins that show, by angle and mm past the wrist, and how much each does.
VEINS = [([(48, -8), (62, 30), (70, 75), (84, 125), (104, 175), (128, 240)], 1.0), ([(4, -8), (14, 28), (30, 62), (58, 100), (82, 124)], 0.8),
         ([(-44, -8), (-58, 38), (-76, 90), (-98, 150), (-118, 240)], 0.8), ([(14, 28), (-10, 62), (-40, 96), (-74, 116)], 0.6), ([(30, 62), (24, 110), (34, 160), (22, 205)], 0.45),
         ([(172, 6), (164, 60), (178, 110), (158, 168), (136, 226)], 0.75), ([(178, 110), (202, 150), (214, 190), (232, 236)], 0.6), ([(148, 10), (136, 50), (112, 92), (90, 128)], 0.5)]

def skins(A, was, src, dst):
    x0, y0, w, h = BOX; iw, ih = w - 2 * PAD, h - 2 * PAD; rng = np.random.default_rng(7); perpx = (LAST - FIRST) / ih
    s = (FIRST + (np.arange(ih) + 0.5) * perpx).astype(np.float32); f = (CUT + (np.arange(iw) + 0.5) / iw * 2 * np.pi).astype(np.float32)
    R = A.radius(np.maximum(s, 0)[:, None], f[None]).astype(np.float32); metric = np.stack([R.mean(1) * 2 * np.pi / iw, np.full(ih, perpx)], 1)
    P = A.point(np.repeat(s[:, None], iw, 1), np.repeat(f[None], ih, 0), R).reshape(-1, 3).astype(np.float32); P = P - P.min(0) + 5
    n = lambda scale, seed, o=3: fbm(P, scale, seed, o).reshape(ih, iw)
    deg = np.degrees(f); inside = smoothstep(0.1, 0.85, -np.cos(np.radians(deg - 14)))[None] * np.ones((ih, 1), np.float32)       # 1 on the pale side
    # where each texel of the old wrist lies on the new sheet
    ws, wf, _ = A.of(was[1]); keep = ws < 40; xy = sheet(ws[keep], CUT + np.mod(wf[keep] - CUT, 2 * np.pi)) - [x0 + PAD, y0 + PAD]
    ix = np.full((ih, iw), -1); best = np.full((ih, iw), 9.0)
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            q = np.round(xy).astype(int) + [dx, dy]; d = np.hypot(*(q - xy).T); m = (q[:, 1] >= 0) & (q[:, 1] < ih); at = q[m, 1] * iw + q[m, 0] % iw
            o = np.argsort(-d[m]); B, I = best.ravel(), ix.ravel(); b2 = np.full(ih * iw, 9.0); i2 = np.full(ih * iw, -1); b2[at[o]] = d[m][o]; i2[at[o]] = was[0][keep][m][o]
            t = b2 < B; B[t] = b2[t]; I[t] = i2[t]
    seen = ix >= 0
    # hairs: over the back and the thumb's side, lying toward the little finger's side and the hand
    hairs = np.zeros((ih, iw), np.float32); area = (LAST - FIRST) * R.mean() * 2 * np.pi / 100
    grow = (0.10 + 0.90 * smoothstep(-0.35, 0.55, np.cos(np.radians(deg - 25)))) * 1.0; up = smoothstep(12, 60, s) * (1 - 0.75 * smoothstep(LAST - 45, LAST - 5, s))
    for _ in range(int(area * 6)):
        j, i = rng.integers(ih), rng.integers(iw)
        if rng.random() > grow[i] * (0.25 + 0.75 * up[j]): continue
        L = rng.uniform(3.5, 8.0); a = np.radians(rng.normal(58, 13)); bow = rng.normal(0.35, 0.3); steps = int(L / perpx / 0.6); q = np.linspace(0, 1, steps)
        ang = a + bow * q; ex = -np.cumsum(np.cos(ang)) * L / steps / metric[j, 0]; ey = -np.cumsum(np.sin(ang)) * L / steps / metric[j, 1]
        X, Y = i + ex, j + ey; k = rng.uniform(0.2, 0.8) * np.minimum(1, (1 - q) * 1.6) ** 0.7
        for ddx in (0, 1):
            for ddy in (0, 1):
                fx, fy = np.floor(X).astype(int), np.floor(Y).astype(int); wgt = (1 - np.abs(X - fx - ddx)) * (1 - np.abs(Y - fy - ddy)) * k; m = (fy + ddy >= 0) & (fy + ddy < ih)
                np.maximum.at(hairs, ((fy + ddy)[m], (fx + ddx)[m] % iw), wgt[m].astype(np.float32))
    # veins: each path rounded off and wandering a little, coming and going along its length
    paths = []
    for v, (pts, k) in enumerate(VEINS):
        pts = np.array(pts, float); t = np.linspace(0, len(pts) - 1, 70 * (len(pts) - 1)); c = np.stack([np.interp(t, np.arange(len(pts)), pts[:, q]) for q in (0, 1)], 1)
        r = 24; ker = np.hanning(2 * r + 1); ker /= ker.sum(); c = np.stack([np.convolve(np.pad(c[:, q], r, "reflect", reflect_type="odd"), ker, "valid") for q in (0, 1)], 1)
        ph = rng.uniform(0, 6, 4); c[:, 0] += 2.6 * np.sin(c[:, 1] / 7.5 + ph[0]) * np.sin(c[:, 1] / 19 + ph[1]) + 1.2 * np.sin(c[:, 1] / 4.1 + ph[2])
        k = k * np.clip(0.72 + 0.45 * np.sin(c[:, 1] / 23 + ph[3]), 0.2, 1) * np.clip(np.minimum(t, t[-1] - t) * 2.2 + 0.25, 0, 1)
        q = sheet(np.minimum(c[:, 1], LAST), CUT + np.mod(np.radians(c[:, 0]) - CUT, 2 * np.pi)) - [x0 + PAD, y0 + PAD]; q[:, 0] = np.unwrap(q[:, 0], period=iw); paths.append((q[::3], k[::3]))
    vein = lines((ih, iw), paths, metric, 1.25); wide = lines((ih, iw), paths, metric, 2.3); grown = smoothstep(2, 22, s)[:, None]
    moles = np.zeros((ih, iw), np.float32)
    for _ in range(46):
        j, i = rng.integers(60, ih - 10), rng.integers(iw); r = rng.uniform(0.25, 0.55) if rng.random() < 0.9 else rng.uniform(0.7, 1.1); g = np.arange(-14, 15)
        d = np.hypot(g[None] * metric[j, 0], g[:, None] * perpx * rng.uniform(0.8, 1.2)); yy = np.clip(j + g, 0, ih - 1)
        moles[yy[:, None], (i + g)[None] % iw] = np.maximum(moles[yy[:, None], (i + g)[None] % iw], rng.uniform(0.3, 1.0) * (1 - smoothstep(r * 0.6, r * 1.3, d)))
    detail = read(os.path.join(src, "hand_detail.png")); cloth = None; join = smoothstep(5, 15, s + 2.5 * n(9, 5)[:, :].mean(1))[:, None] * np.ones((1, iw), np.float32)
    join = np.where(seen, smoothstep(4, 16, s[:, None] + 5 * n(8.0, 5)), 1.0).astype(np.float32)[..., None]
    def onto(img, new, ch):          # the new skin over the old arm's place in the atlas
        clear(img, was[0], ch); box = np.concatenate([new[:, -PAD:], new, new[:, :PAD]], 1); img[y0 + PAD:y0 + PAD + ih, x0:x0 + w, :ch] = box
        img[y0:y0 + PAD, x0:x0 + w, :ch] = box[:1]; img[y0 + PAD + ih:y0 + h, x0:x0 + w, :ch] = box[-1:]
    for tone in os.environ.get("ONLY", "medium,light,dark").split(","):
        img = read(os.path.join(src, f"hand_{tone}.png")); web(img, np.random.default_rng(3))
        ln = np.log(np.maximum(img[..., :3], 0.02))
        if cloth is None:            # laid out once, for all three: which bit of the hand's skin goes where
            grid, ok = source(244.0 / 1452); pick = lambda a: sample(a, grid)
            cloth = patchwork(fine(pick(ln), ok), ok, ih, iw, rng)
            lum = cloth @ np.array([0.3, 0.55, 0.15], np.float32); lum = lum / lum.std()
        old = ln.reshape(-1, 3)[np.maximum(ix, 0)]
        # its broad tone: the wrist's own round the seam, going over to the back's and the inside's
        ring = (s > -3) & (s < 13); wt = (seen & ring[:, None]).astype(np.float32); tone_w = (old * wt[..., None]).sum(0) / np.maximum(wt.sum(0), 1)[:, None]; good = wt.sum(0) > 8
        for c in range(3): tone_w[:, c] = np.interp(np.arange(iw), np.nonzero(good)[0], tone_w[good, c], period=iw)
        tone_w = blur(np.repeat(tone_w[None], 3, 0), 55, wrap=True)[1]; cos = np.cos(np.radians(deg))
        l, t = np.array(SOURCE["at"], int) - 330; hand = ln[t:t + 660, l:l + 660][HAND[t:t + 660, l:l + 660]].mean(0)
        back, pale = 0.35 * tone_w[cos > 0.4].mean(0) + 0.65 * hand, tone_w[cos < -0.4].mean(0); back = back - [0.055, 0.035, 0.035]; pale = np.maximum(pale, back + [0.035, 0.05, 0.06])
        far = back + (pale - back) * inside[..., None]; k = smoothstep(4, 75, s)[:, None, None]; low = tone_w[None] * (1 - k) + far * k
        mel, blood = np.array([0.42, 0.62, 1.0]), np.array([0.08, 1.0, 0.75]); dark = {"light": 0.45, "medium": 1.0, "dark": 0.9}[tone]
        new = low + (cloth * (0.95 - 0.35 * smoothstep(20, 120, s))[:, None, None]) * {"light": 0.9, "medium": 1.0, "dark": 1.0}[tone]
        new = new - (0.050 * n(17, 80) + 0.030 * n(5.5, 81) + 0.035 * n(1.6, 82, 2))[..., None] * blood - (0.045 * n(42, 90) + 0.020 * n(7, 91))[..., None] * mel
        new = new - (moles * {"light": 0.42, "medium": 0.5, "dark": 0.45}[tone])[..., None] * mel
        show = {"light": 1.0, "medium": 0.75, "dark": 0.4}[tone] * (0.6 + 0.6 * inside) * grown
        new = new - (wide * show)[..., None] * np.array([0.115, 0.05, 0.02])
        new = new - (hairs * {"light": 0.36, "medium": 0.52, "dark": 0.55}[tone])[..., None] * np.array([0.75, 0.95, 1.05])
        new = old * (1 - join) + new * join; onto(img, np.exp(new), 3); write(os.path.join(dst, f"hand_{tone}.png"), img); print(tone, "back", (np.exp(back) * 255).round(), "inside", (np.exp(pale) * 255).round())
    # relief: the folds' (dark is deep), the veins', the hairs'; no shade of its own, and as thick as the old arm
    oldd = detail.reshape(-1, 4)[np.maximum(ix, 0)]
    mm = 0.022 * np.clip(lum, -3, 3) * (1 - 0.35 * smoothstep(20, 120, s))[:, None] + 0.75 * vein * grown + 0.014 * hairs + 0.03 * moles + 0.03 * n(2.4, 33, 2)
    new = np.stack([mm * 0.5 + 0.5, np.ones_like(mm), np.full_like(mm, 0.12), np.zeros_like(mm)], -1); new = oldd * (1 - join) + new * join
    onto(detail, new, 4); write(os.path.join(dst, "hand_detail.png"), detail)

def clear(img, at, ch): img.reshape(-1, 4)[at, :ch] = 0

def sample(a, grid):
    x, y = grid[..., 0], grid[..., 1]; i, j = np.floor(x).astype(int), np.floor(y).astype(int); u, v = (x - i)[..., None], (y - j)[..., None]
    return (a[j, i] * (1 - u) + a[j, i + 1] * u) * (1 - v) + (a[j + 1, i] * (1 - u) + a[j + 1, i + 1] * u) * v

def fine(a, ok, k=9):
    """What is finer than a couple of mm in it."""
    m = ok.astype(np.float32)[..., None]; return (a - blur(a * m, k) / np.maximum(blur(np.repeat(m, a.shape[2], 2), k), 0.05)) * m

def source(per):
    """A sheet of the back of the hand (across by along the arm, `per` mm to a texel): where each of its texels is in the atlas."""
    g = SOURCE; n = int(g["mm"] / per); c = (np.arange(n) - n / 2) * per; X, Y = np.meshgrid(c, c)
    px = g["at"][0] + (X * g["across"][0] + Y * g["along"][0]); py = g["at"][1] + (X * g["across"][1] + Y * g["along"][1]); x, y = np.clip(px, 1, SIZE - 3), np.clip(py, 1, SIZE - 3)
    ok = HAND[y.astype(int), x.astype(int)]; edge = blur((~ok).astype(np.float32)[..., None], 5)[..., 0] < 0.01
    return np.stack([x, y], -1), edge

# The web of the thumb in the atlas (left, top, right, bottom): what no painting saw of it is a smear.
WEB = (2040, 540, 2960, 1090)
def web(img, rng, kept={}):
    """Paints the smear at the thumb's web, `img` its colour: the tone of the skin round it carried
    across, and the back of the hand's folds laid over."""
    l, t, r, b = WEB; a = np.log(np.maximum(img[t:b, l:r, :3], 0.02)); on = HAND[t:b, l:r]
    if not kept:
        lum = (a @ np.array([0.3, 0.55, 0.15], np.float32))[..., None]; lum = np.where(on[..., None], lum, lum[on].mean())
        busy = np.sqrt(blur((lum - blur(lum, 3)) ** 2, 9))[..., 0]; soft = (busy < 0.45 * np.median(busy[on])) & on
        # (in the middle of it is a scrap that was painted: a highlight, pink and grey)
        y, x = np.mgrid[t:b, l:r]; soft |= np.hypot((x - 2412) / 110, (y - 724) / 85) < 1
        grow = lambda m, k: blur(m.astype(np.float32)[..., None], k)[..., 0]
        m = grow(soft, 14) > 0.35; m = grow(m, 30) > 0.42; kept["mask"] = smoothstep(0.15, 0.85, grow(m & on, 20)) * on            # with the islands in it, and its edge soft
        grid, ok = source(1 / 12.5); kept["grid"] = grid, ok, rng.integers(1 << 30)
    m = kept["mask"][..., None]; grid, ok, seed = kept["grid"]; full = np.log(np.maximum(img[..., :3], 0.02))
    cloth = patchwork(fine(sample(full, grid), ok, 14), ok, b - t, r - l, np.random.default_rng(seed), 90, 30)
    out = ((m[..., 0] < 0.02) & on).astype(np.float32)[..., None]; low = np.zeros_like(a); have = np.zeros_like(out)
    for k in (90, 45, 22, 11):                             # from far off to close by: the nearer skin counts where there is any
        w = blur(np.repeat(out, 3, 2), k); v = blur(a * out, k) / np.maximum(w, 1e-4); q = smoothstep(0.02, 0.3, w); low = low * (1 - q) + v * q if k < 90 else v
    low = blur(low, 8); img[t:b, l:r, :3] = np.exp(a * (1 - m) + (low + cloth) * m)

def main(path, src, dst):
    global HAND, SOURCE
    H = glb.Hand(path); assert not H.j["asset"].get("extras", {}).get("arm"), "it has its arm already"
    A = Arm(H); s, f, _ = A.of(H.v)
    # the back of the hand's own texels, and which way the arm runs across the atlas there
    lab = islands(H); names = np.unique(lab); arm = lab == names[np.argmax([s[lab == n].max() for n in names])]; T = H.tri[~arm[H.tri].all(1)]
    at, val = raster(H.uv, T, np.c_[H.v, s, f]); HAND = np.zeros(SIZE * SIZE, bool); HAND[at] = True; HAND = HAND.reshape(SIZE, SIZE)
    # (y runs down in both: the glTF's v and a picture's rows)
    c = np.array([1960.0, 1560.0]); x, y = at % SIZE, at // SIZE; m = np.hypot(x - c[0], y - c[1]) < 160; M = np.c_[x[m] - c[0], y[m] - c[1], np.ones(m.sum())]
    G = np.linalg.lstsq(M, val[m, :3], rcond=None)[0][:2]; along = G @ A.a; along /= along @ along; per = 1 / np.linalg.norm(G @ A.a) ; across = np.array([-along[1], along[0]])
    SOURCE = {"at": c, "along": along, "across": across, "mm": 58.0}; print("the back of the hand: %.1f texels a mm, along" % np.linalg.norm(along), along.round(2), "s", val[m, 3].mean().round(1))
    was = mesh(path, H, A); os.makedirs(dst, exist_ok=True); skins(A, was, src, dst)

if __name__ == "__main__": main(*sys.argv[1:4])
