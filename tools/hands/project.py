# Puts painted skin onto the hand's atlas. ai_views.py renders the hand in clay from four sides
# and writes the cameras; an image model (or a retoucher) repaints those pictures as skin without
# moving anything; this projects the paintings back through the same cameras onto every texel.
# Where two paintings see the same skin the one that sees it more squarely wins, almost wholly:
# two paintings never agree pore for pore, and an even mix of them is a blur. Skin that faces no
# camera squarely takes the colour of the nearest painted skin, found on the hand itself in
# millimetres, so no seam of the atlas shows and no backdrop bleeds in.
#
# usage: python3 project.py <out dir> <name> <view>=<painting.png> ...   (Blender's python: numpy only)
#   views are those of <out dir>/ai/views.json (back, palm, thumbside, littleside); any may be left out.
#   reads <out dir>/geometry.npz, writes <out dir>/hand_<name>.png and <out dir>/ai/coverage.png
#   (white = painted, black = filled in).
#   TONE=r,g,b (0-255) brings the hand's average skin colour to that one: a painting's skin is
#   whatever tone its painter gave it, and three tones want to stand well apart. KNUCKLES (0-1,
#   0.7) is how far the skin over each knuckle is brought to the tone of the skin round it.
import json, os, subprocess, sys
import numpy as np
from texgen import write_png, smoothstep

def read_rgb(path):
    """A picture as float RGB 0..1, rows from the top (ImageMagick decodes it)."""
    w, h = map(int, subprocess.check_output(["magick", "identify", "-format", "%w %h", path + "[0]"]).split())
    raw = subprocess.check_output(["magick", path + "[0]", "-alpha", "off", "-depth", "8", "rgb:-"])
    return np.frombuffer(raw, np.uint8).reshape(h, w, 3).astype(np.float32) / 255

def sample(img, x, y):
    """Bilinear, x right and y down in pixels."""
    h, w, _ = img.shape
    x = np.clip(x, 0, w - 1.001); y = np.clip(y, 0, h - 1.001)
    x0 = x.astype(np.int64); y0 = y.astype(np.int64); fx = (x - x0)[:, None]; fy = (y - y0)[:, None]
    top = img[y0, x0] * (1 - fx) + img[y0, x0 + 1] * fx
    bot = img[y0 + 1, x0] * (1 - fx) + img[y0 + 1, x0 + 1] * fx
    return top * (1 - fy) + bot * fy

def view(P, N, cam, img):
    """Each texel's colour as this camera's painting shows it, and how far to trust it (0..1)."""
    M = np.array(cam["matrix_world"], np.float32); R = M[:3, :3]; t = M[:3, 3] * 1000.0   # mm, as P is
    pc = (P - t) @ R                                   # camera space: x right, y up, z toward the camera
    h, w, _ = img.shape
    px_mm = h / (cam["ortho_scale"] * 1000.0)          # the ortho scale spans the longer (vertical) side
    x = pc[:, 0] * px_mm + w / 2; y = h / 2 - pc[:, 1] * px_mm
    facing = N @ R[:, 2]
    # What lies in front: the nearest skin at each pixel, a few pixels wide so a texel is not hidden
    # by its own neighbours.
    s = 4; gw, gh = w // s + 1, h // s + 1
    cell = np.clip((y / s).astype(np.int64), 0, gh - 1) * gw + np.clip((x / s).astype(np.int64), 0, gw - 1)
    order = np.argsort(pc[:, 2], kind="stable")       # the last written to a cell is the nearest
    near = np.full(gw * gh, -1e6, np.float32); near[cell[order]] = pc[order, 2]
    # Within a few millimetres of the front, read between the cells so the line where one part
    # of the hand hides another has no steps in it.
    front = sample(near.reshape(gh, gw, 1), x / s - 0.5, y / s - 0.5)[:, 0]
    seen = smoothstep(6.0, 3.0, np.maximum(front, near[cell]) - pc[:, 2])
    # The painting's edge is where a repaint is least sure and the backdrop begins: trust falls
    # away over the last few pixels inside the silhouette.
    cover = np.zeros(gw * gh, np.float32); cover[cell] = 1; cover = cover.reshape(gh, gw)
    for _ in range(2):                                 # shrink the silhouette by two cells
        c = cover.copy()
        c[1:] = np.minimum(c[1:], cover[:-1]); c[:-1] = np.minimum(c[:-1], cover[1:])
        c[:, 1:] = np.minimum(c[:, 1:], cover[:, :-1]); c[:, :-1] = np.minimum(c[:, :-1], cover[:, 1:])
        cover = c
    for _ in range(3):                                 # and soften what is left, so trust has no steps
        c = cover.copy()
        c[1:] += cover[:-1]; c[:-1] += cover[1:]; c[:, 1:] += cover[:, :-1]; c[:, :-1] += cover[:, 1:]
        cover = np.minimum(cover, c / 5)
    inside = sample(cover[:, :, None], x / s - 0.5, y / s - 0.5)[:, 0]
    edge = np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y))   # pixels in from the picture's border
    # Skin turned more than about 55 degrees from the camera is stretched in the painting and sits
    # in its rim shading: the nearest squarely seen skin colours it instead.
    trust = smoothstep(0.5, 0.82, facing) * seen * smoothstep(0.3, 1.0, inside) * smoothstep(4.0, 0.05 * h, edge)
    return sample(img, x, y), trust.astype(np.float32)

def spread(P, vals, weight, cell=2.5):
    """`vals` averaged over the skin within a few millimetres, by `weight`, found in space (not
    on the atlas, whose seams it would stop at): the values' broad run, without their detail.
    Returns the average and the weight that went into it."""
    lo = P.min(0) - cell; g = (P - lo) / cell; i0 = np.floor(g).astype(np.int64); f = g - i0
    dims = i0.max(0) + 3; n = int(dims.prod())
    acc = np.zeros((n, vals.shape[1] + 1), np.float64)
    corners = []
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                k = (np.where(dx, f[:, 0], 1 - f[:, 0]) * np.where(dy, f[:, 1], 1 - f[:, 1]) * np.where(dz, f[:, 2], 1 - f[:, 2])).astype(np.float32)
                idx = ((i0[:, 0] + dx) * dims[1] + (i0[:, 1] + dy)) * dims[2] + (i0[:, 2] + dz)
                corners.append((idx, k))
                for c in range(vals.shape[1]): acc[:, c] += np.bincount(idx, k * weight * vals[:, c], n)
                acc[:, -1] += np.bincount(idx, k * weight, n)
    # Once more across the cells, so the average reaches a few millimetres either way.
    a3 = acc.reshape(tuple(dims) + (-1,)); sm = a3.copy()
    for ax in range(3):
        t = sm.copy(); t[tuple(slice(1, None) if k == ax else slice(None) for k in range(3))] += sm[tuple(slice(None, -1) if k == ax else slice(None) for k in range(3))]
        t[tuple(slice(None, -1) if k == ax else slice(None) for k in range(3))] += sm[tuple(slice(1, None) if k == ax else slice(None) for k in range(3))]
        sm = t / 3
    acc = sm.reshape(n, -1)
    out = np.zeros((len(P), vals.shape[1] + 1), np.float32)
    for idx, k in corners: out += acc[idx] * k[:, None]
    wsum = out[:, -1]
    return out[:, :-1] / np.maximum(wsum, 1e-6)[:, None], wsum

def fill(P, col, w, reach=30):
    """Colour for every texel from the trusted ones near it on the hand: trusted colour is put
    into millimetre cells and spread outward a cell at a time, `reach` mm at most. Returns the
    colour and how many mm it travelled (reach + 1 where none arrived)."""
    lo = P.min(0) - 2; cellmm = 1.0
    ijk = ((P - lo) / cellmm).astype(np.int64); dim = ijk.max(0) + 3
    key = (ijk[:, 0] * dim[1] + ijk[:, 1]) * dim[2] + ijk[:, 2]
    cells, at = np.unique(key, return_inverse=True)   # only the cells the skin passes through
    n = len(cells)
    # Only squarely seen skin seeds the spread: a cell half trusted lies in the painting's rim.
    count = np.bincount(at, None, n).astype(np.float32)
    seed = np.bincount(at, w, n) / count >= 0.6
    wt = np.where(seed, np.bincount(at, w, n), 0).astype(np.float32)
    acc = (np.stack([np.bincount(at, col[:, c] * w, n) for c in range(3)], 1) * seed[:, None]).astype(np.float32)
    steps = [int(dim[1] * dim[2]), -int(dim[1] * dim[2]), int(dim[2]), -int(dim[2]), 1, -1]
    nb = []                                            # each cell's six neighbours among the cells, -1 where none
    for s in steps:
        j = np.clip(np.searchsorted(cells, cells + s), 0, n - 1)
        nb.append(np.where(cells[j] == cells + s, j, -1))
    def around(v):
        """The sum of each cell's neighbours' values, and how many neighbours it has."""
        t = np.zeros_like(v); k = np.zeros(n, np.float32)
        for j in nb:
            ok = j >= 0; t[ok] += v[j[ok]]; k[ok] += 1
        return t, k
    far = np.where(seed, 0, reach + 1).astype(np.float32)
    for step in range(1, reach + 1):
        empty = wt < 1e-4
        if not empty.any(): break
        a, _ = around(acc); b, _ = around(wt)
        got = empty & (b > 1e-4)
        if not got.any(): break
        acc[got] = a[got] / b[got][:, None] * 1e-3; wt[got] = 1e-3; far[got] = step
    c = acc / np.maximum(wt, 1e-6)[:, None]
    # The spread arrives in steps along the cells. Relaxing it between the seeds (each filled cell
    # the mean of its neighbours) leaves a smooth blend from one painted side round to the other.
    free = ~seed & (wt > 0); have = (wt > 0).astype(np.float32)
    for _ in range(60):
        t, _ = around(c * have[:, None]); k, _ = around(have)
        c[free] = (t[free] / np.maximum(k[free], 1)[:, None])
    return c[at], far[at]

def knuckles(out, P, N, col, much):
    """Painted knuckles come out as dark, flushed patches: a painter's shorthand for a knuckle.
    A real one differs from the skin round it by its folds, hardly by its tone. So the skin
    over each joint, on the back of the hand, is brought toward the tone of the ring of skin
    round it: its average only, every fold and pore kept."""
    import glb
    H = glb.Hand(os.path.join(out, "hand_r.glb")); G = H.fk({})
    here = lambda v: np.array([v[0], -v[2], v[1]], np.float32)          # the hand file's axes to the atlas's
    for name in H.names:
        if not name.startswith("finger") or name == "finger1-1.R": continue
        M = np.array(G[H.idx[name]]); c = here(M[:3, 3]); back = here(-M[:3, 2])
        reach = 15.0 if name.endswith("-1.R") else 10.0 if name.endswith("-2.R") else 8.5
        d = P - c; deep = d @ back
        flat = np.linalg.norm(d - deep[:, None] * back, axis=1)
        near = np.where((flat < reach * 2.0) & (deep > 0) & (deep < 30))[0]
        if not len(near): continue
        facing = smoothstep(0.15, 0.5, N[near] @ back)
        inner = smoothstep(reach, reach * 0.45, flat[near]) * facing
        ring = smoothstep(reach * 1.05, reach * 1.25, flat[near]) * facing
        if inner.sum() < 100 or ring.sum() < 100: continue
        was = (col[near] * inner[:, None]).sum(0) / inner.sum()
        round_it = (col[near] * ring[:, None]).sum(0) / ring.sum()
        col[near] *= 1 + inner[:, None] * much * (round_it / np.maximum(was, 1e-3) - 1)
    return np.clip(col, 0, 1)

def toned(col, skin, to):
    """The skin's colours with their average (over `skin`) brought to `to`: one gain a channel,
    in light not in its encoding, so every fold keeps its contrast, and a shoulder so that
    nothing made brighter is cut off at white."""
    lin = lambda c: np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    enc = lambda c: np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1 / 2.4) - 0.055)
    L = lin(col); y = L * (lin(np.asarray(to, np.float32)) / np.maximum(L[skin].mean(0), 1e-4))
    knee = 0.6
    y = np.where(y > knee, knee + (1 - knee) * np.tanh((y - knee) / (1 - knee)), y)
    return np.clip(enc(y), 0, 1).astype(np.float32)

def main(out, name, paintings):
    geo = np.load(os.path.join(out, "geometry.npz"))
    size = geo["size"].item(); sel = geo["texels"]
    P = geo["P"].astype(np.float32); N = geo["N"].astype(np.float32)
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    cams = json.load(open(os.path.join(out, "ai", "views.json")))
    seen = {v: view(P, N, cams[v], read_rgb(path)) for v, path in paintings.items()}
    trust = np.stack([t for _, t in seen.values()], 1)                 # texels x views
    share = trust ** 4; share /= np.maximum(share.sum(1, keepdims=True), 1e-9)
    # Two paintings of the same skin differ in tone as well as pore for pore (one's edge of the
    # palm's paler skin is not the other's). Mixed sharply the tones meet at a line; mixed
    # broadly the pores blur. So each painting is split: its broad run of colour, mixed with the
    # others' over several millimetres, and its detail, taken from the one that sees it best.
    broad = []; soft = []
    for c, t in seen.values():
        low, wsum = spread(P, c, t)
        broad.append(low); soft.append(wsum)
    soft = np.stack(soft, 1) ** 2; soft /= np.maximum(soft.sum(1, keepdims=True), 1e-9)
    col = sum(b * soft[:, i:i + 1] for i, b in enumerate(broad))
    col = col + sum((c - broad[i]) * share[:, i:i + 1] for i, (c, _) in enumerate(seen.values()))
    col = np.clip(col, 0, 1)
    w = trust.max(1)
    near, far = fill(P, col, w)
    near, _ = spread(P, near, np.ones(len(P), np.float32), 1.5)      # the fill is in millimetre cells: no blocks
    k = smoothstep(0.35, 0.95, w)[:, None]             # painted where trusted, the nearest paint elsewhere
    col = col * k + near * (1 - k)
    col = knuckles(out, P, N, col, float(os.environ.get("KNUCKLES", "0.7")))
    if os.environ.get("TONE"):
        skin = (geo["forearm"].astype(np.float32) < 0.5) & (geo["nail"].astype(np.float32) < 0.5) & (w > 0.35)
        before = col[skin].mean(0)
        col = toned(col, skin, np.array([float(v) for v in os.environ["TONE"].split(",")], np.float32) / 255)
        print("TONE", (before * 255).round(0).tolist(), "to", (col[skin].mean(0) * 255).round(0).tolist())
    # The paintings stop at the wrist. Past them the arm keeps texgen's drawn skin, whichever tone
    # is nearest, tinted so that it meets the painted wrist without a step.
    band = (far > 0) & (far <= 12) & (geo["forearm"].astype(np.float32) > 0.5)
    beyond = smoothstep(6.0, 28.0, far)[:, None]
    if beyond.max() > 0 and band.any():
        best = None
        for tone in ("light", "medium", "dark"):
            path = os.path.join(out, f"hand_{tone}.png")
            if not os.path.exists(path): continue
            drawn = read_rgb(path)[::-1].reshape(-1, 3)[sel]
            gain = col[band].mean(0) / np.maximum(drawn[band].mean(0), 1e-3)
            off = float(np.abs(np.log(gain)).sum())
            if best is None or off < best[0]: best = (off, tone, drawn * gain[None, :])
        print("ARM", best[1], "tinted, off by", round(best[0], 3))
        col = col * (1 - beyond) + np.clip(best[2], 0, 1) * beyond
    img = np.zeros((size * size, 4), np.float32); img[:, 3] = 1; img[sel, :3] = col
    write_png(os.path.join(out, f"hand_{name}.png"), img.reshape(size, size, 4)[::-1])
    cov = np.zeros((size * size, 4), np.float32); cov[:, 3] = 1; cov[sel, :3] = np.clip(w, 0, 1)[:, None]
    write_png(os.path.join(out, "ai", "coverage.png"), cov.reshape(size, size, 4)[::-1])
    print(f"PAINTED {float((w > 0.35).mean()):.3f} of the skin; " + ", ".join(f"{v} {float((t > 0.35).mean()):.3f}" for v, (_, t) in seen.items()))
    return col, w

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], dict(a.split("=", 1) for a in sys.argv[3:]))
