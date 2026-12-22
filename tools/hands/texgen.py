# Draws the hand's textures from its baked geometry: for every texel of the atlas, the point of
# the skin it shows (mm), the way that skin faces, and how near it is to a nail, a fingertip, a
# knuckle. Everything is worked out here in millimetres on the hand itself, so nothing depends on
# a photographed skin and no seam of the atlas shows.
#
# usage: python3 texgen.py <out dir>     (reads geometry.npz and joints.json that build_hand.py writes)
#
# Writes, on the atlas:
#   hand_light.png, hand_medium.png, hand_dark.png   colour (sRGB)
#   hand_detail.png   R height (0.5 flat, a millimetre either way), G ambient occlusion,
#                     B how thin the flesh is (light passes through), A fingernail
import json, os, sys, zlib, struct
import numpy as np

# ---------- noise, in millimetres on the hand ----------

def _hash(ix, iy, iz, seed):
    h = (ix * 73856093) ^ (iy * 19349663) ^ (iz * 83492791) ^ (seed * 2654435761)
    h = (h ^ (h >> 13)) * 1274126177
    h = h ^ (h >> 16)
    return (h & 0xFFFFFF).astype(np.float32) / float(0xFFFFFF)

def noise(P, scale, seed=0):
    """Smooth value noise, 0..1, features about `scale` mm across."""
    Q = P / scale
    i = np.floor(Q).astype(np.int64)
    f = (Q - i).astype(np.float32)
    u = f * f * f * (f * (f * 6 - 15) + 10)
    x, y, z = i[:, 0], i[:, 1], i[:, 2]
    def h(dx, dy, dz): return _hash(x + dx, y + dy, z + dz, seed)
    x00 = h(0, 0, 0) + (h(1, 0, 0) - h(0, 0, 0)) * u[:, 0]
    x10 = h(0, 1, 0) + (h(1, 1, 0) - h(0, 1, 0)) * u[:, 0]
    x01 = h(0, 0, 1) + (h(1, 0, 1) - h(0, 0, 1)) * u[:, 0]
    x11 = h(0, 1, 1) + (h(1, 1, 1) - h(0, 1, 1)) * u[:, 0]
    y0 = x00 + (x10 - x00) * u[:, 1]
    y1 = x01 + (x11 - x01) * u[:, 1]
    return y0 + (y1 - y0) * u[:, 2]

def fbm(P, scale, seed=0, octaves=4):
    """Noise with its finer copies added in, -1..1 about 0."""
    total, amp, norm = 0.0, 1.0, 0.0
    for o in range(octaves):
        total = total + amp * (noise(P, scale / 2 ** o, seed + 17 * o) * 2 - 1)
        norm += amp
        amp *= 0.5
    return total / norm

def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True).clip(1e-9)

# ---------- skin tones ----------
# Each tone: the colour of the back of the hand (sRGB, a measured average), and how much melanin
# it has, which scales everything melanin does here (palms much paler on darker skin, knuckles
# darker, freckles only on fair skin).
TONES = {
    "light":  {"srgb": (172, 129, 108), "melanin": 0.25, "freckles": 1.0},
    "medium": {"srgb": (150, 104, 79), "melanin": 0.65, "freckles": 0.2},
    # (back, palm and nail measured off a photographed reference: the palm is an orange tan, not
    # the pink that taking melanin away gives, and the nails have next to none)
    "dark":   {"srgb": (138, 80, 56), "melanin": 1.4, "freckles": 0.0, "palm": (201, 134, 102), "nail": (198, 160, 152)},
}
# How much more each colour is absorbed for a little more melanin (it takes blue most, red least)
# and for a little more blood near the surface (it takes green, then blue).
K_MELANIN = np.array([0.42, 0.62, 1.0], np.float32)
K_BLOOD = np.array([0.06, 1.0, 0.7], np.float32)

def to_linear(c): c = np.asarray(c, np.float32) / 255; return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def to_srgb(x): x = np.clip(x, 0, 1); return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1 / 2.4) - 0.055)

# ---------- reading and writing ----------

def write_png(path, rgba):
    """8-bit RGBA PNG (no imaging library needed)."""
    h, w, _ = rgba.shape
    px = (np.clip(rgba, 0, 1) * 255 + 0.5).astype(np.uint8)
    raw = b"".join(b"\x00" + px[y].tobytes() for y in range(h))
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))
    print("TEX", os.path.basename(path), w)

def texel_mm(P, sel, size):
    """How far apart neighbouring texels are on the hand, mm (the median)."""
    idx = np.full(size * size, -1, np.int64); idx[sel] = np.arange(len(sel))
    right = idx[np.minimum(sel + 1, size * size - 1)]; ok = (right >= 0) & ((sel + 1) % size != 0)
    return float(np.median(np.linalg.norm(P[ok] - P[right[ok]], axis=1)))

def blur_space(vals, P, mm):
    """A Gaussian blur through space, `mm` wide, on a grid: one that no seam of the atlas shows in."""
    step = mm / 2; q = (P - P.min(0)) / step + 7; i = q.astype(int); f = (q - i).astype(np.float32)
    dim = i.max(0) + 9; n = int(np.prod(dim)); a = np.zeros(n); w = np.zeros(n); at = []
    for c in np.ndindex(2, 2, 2):
        j = i + np.array(c); k = (np.abs(1 - np.array(c) - f)).prod(1); flat = (j[:, 0] * dim[1] + j[:, 1]) * dim[2] + j[:, 2]
        a += np.bincount(flat, vals * k, n); w += np.bincount(flat, k, n); at.append((flat, k))
    a = a.reshape(dim); w = w.reshape(dim)
    for axis in range(3):
        k = np.exp(-0.5 * (np.arange(-6, 7) / 2.0) ** 2)
        a = sum(kk * np.roll(a, o, axis) for o, kk in zip(range(-6, 7), k)); w = sum(kk * np.roll(w, o, axis) for o, kk in zip(range(-6, 7), k))
    a = (a / np.maximum(w, 1e-9)).ravel()
    return sum(a[flat] * k for flat, k in at).astype(np.float32)

def blur_atlas(vals, sel, size, sigma, weight=None):
    """A Gaussian blur on the atlas, `sigma` texels, of the hand's texels only (the rest, and those
    of no weight, don't count)."""
    img = np.zeros(size * size, np.float32); w = np.zeros(size * size, np.float32)
    wt = np.ones(len(sel), np.float32) if weight is None else weight.astype(np.float32)
    img[sel] = vals * wt; w[sel] = wt; img = img.reshape(size, size); w = w.reshape(size, size)
    r = max(1, int(sigma * 3)); k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2).astype(np.float32)
    for axis in (0, 1):
        a = np.zeros_like(img); b = np.zeros_like(w)
        for o, kk in zip(range(-r, r + 1), k):
            a += kk * np.roll(img, o, axis); b += kk * np.roll(w, o, axis)
        img, w = a, b
    return (img / np.maximum(w, 1e-6)).ravel()[sel]

# Each nail as it is painted on this hand's skins (thumb to little finger), measured in mm on the
# fingertip laid flat (`nail_frame`): its middle across the finger, half its width, and how far
# its base and its free edge are from the tip. A size guessed from the finger's own came out half
# as big again: the skin round every nail then shone like nail and had no pores.
NAIL_AT = {1: (-0.7, 6.7, 13.9, 1.1), 2: (0.4, 5.05, 11.2, 1.2), 3: (0.75, 5.4, 11.1, 1.1),
           4: (0.2, 5.35, 13.5, 2.0), 5: (-0.9, 4.15, 9.8, 1.1)}

def nail_frame(P, N, bones, palm_n, old, k):
    """Finger `k`'s tip laid flat: which texels are near it, how far each is from the tip along
    the finger and from its middle across it (mm), and how squarely it faces the nail's way."""
    A, B = (np.array(v, np.float32) for v in bones[f"finger{k}-3.R"]); a = unit(B - A); d = P - A; s = d @ a
    r = d - np.outer(s, a); near = (s > 0.2 * np.linalg.norm(B - A)) & (np.linalg.norm(r, axis=1) < 14.0)
    # The fingertip's back: across the finger is the way its section is widest; of the two
    # ways left, the one the template's nail (or the back of the hand) is on.
    tip = np.percentile(s[near], 99.8)
    band = near & (s > tip - 14.0) & (s < tip - 4.0)
    c = r[band].mean(0); q = r[band] - c
    w_, v_ = np.linalg.eigh(q.T @ q)
    side = unit(v_[:, 2] - (v_[:, 2] @ a) * a)
    hint = unit(N[near & (old > 0.6)].mean(0)) if (near & (old > 0.6)).sum() > 50 else -palm_n
    up = unit(np.cross(a, side));  up = up if up @ hint > 0 else -up
    side = unit(np.cross(up, a))
    return near, tip - s, (r - c) @ side, N @ up

def nail_coords(k, back, x):
    """A point's place on nail `k`: 0 at the base to 1 at the free edge, -1..1 across, and how
    many mm inside the nail's outline it is (straight walls, a base and a free edge both bowed)."""
    mid, hw, base, end = NAIL_AT[k]; ln = base - end
    u = (base - back) / ln; xn = (x - mid) / hw
    sd = np.minimum(np.minimum((1 - np.abs(xn)) * hw, (u - 0.30 * np.abs(xn) ** 3.2) * ln), ((1 - 0.36 * np.abs(xn) ** 2.2) - u) * ln)
    return u, xn, sd

def nails(P, N, bones, palm_n, old):
    """How far inside a nail's outline each texel is (0 well outside, 0.5 on the outline, 1 well
    inside), the nail's own coordinates (0 at its base to 1 at its free edge; -1..1 across), and
    how many mm outside the nearest nail it is."""
    out = np.full(len(P), 1e3, np.float32)
    nail = np.zeros(len(P), np.float32); nv = np.zeros(len(P), np.float32); nu = np.zeros(len(P), np.float32)
    for k in NAIL_AT:
        near, back, x, face = nail_frame(P, N, bones, palm_n, old, k)
        u, xn, sd = nail_coords(k, back, x)
        f = np.clip(0.5 + sd / 0.9, 0, 1) * smoothstep(0.1, 0.35, face) * near
        out = np.where(near, np.minimum(out, -sd), out)
        take = f > nail
        nail = np.where(take, f, nail); nv = np.where(take, np.clip(u, 0, 1), nv); nu = np.where(take, np.clip(xn, -1, 1), nu)
    return nail.astype(np.float32), nv.astype(np.float32), nu.astype(np.float32), out.astype(np.float32)

def main(out):
    geo = np.load(os.path.join(out, "geometry.npz"))
    J = json.load(open(os.path.join(out, "joints.json")))
    size = geo["size"].item()
    sel = geo["texels"]                     # flat indices of the texels the hand covers (margin too)
    P = geo["P"].astype(np.float32)         # mm
    N = unit(geo["N"].astype(np.float32))
    red0, thin0, nail, finger, tips = (geo[k].astype(np.float32) for k in ("red", "thin", "nail", "finger", "tips"))
    ao = geo["ao"].astype(np.float32)
    palm_n = np.array(J["palm"], np.float32)        # the way the palm faces
    back = np.clip(-(N @ palm_n), -1, 1)            # +1 the back of the hand, -1 the palm
    on_back = smoothstep(0.05, 0.5, back)
    on_palm = smoothstep(0.05, 0.5, -back)
    nail, nv, nu, off_nail = nails(P, N, J["bones"], palm_n, nail)
    skin = 1 - smoothstep(0.3, 0.7, nail)

    # Each texel's nearest finger bone: the frame its wrinkles and creases are drawn in.
    bones = J["bones"]                               # name: [head, tail] mm
    best = np.full(len(P), 1e9, np.float32); along = np.zeros((len(P), 3), np.float32); which = np.full(len(P), -1)
    names = list(bones)
    for k, name in enumerate(names):
        A, B = (np.array(x, np.float32) for x in bones[name])
        ab = B - A; t = np.clip(((P - A) @ ab) / ab.dot(ab), 0, 1)
        d = np.linalg.norm(P - A - np.outer(t, ab), axis=1)
        take = d < best; best = np.where(take, d, best); along[take] = ab / np.linalg.norm(ab); which = np.where(take, k, which)

    # The thumb is turned from the rest of the hand: its back is where its nail faces, so its
    # palm skin is the pad's side, not whatever of it faces the way the palm does.
    tn = (nail > 0.6) & np.isin(which, [names.index("finger1-3.R")])
    if tn.any():
        thumb_up = unit(N[tn].mean(0))
        A, B = (np.array(x, np.float32) for x in bones["finger1-1.R"])
        t1 = np.clip(((P - A) @ (B - A)) / (B - A).dot(B - A), 0, 1)
        is_thumb = np.where(np.isin(which, [names.index(n) for n in ("finger1-2.R", "finger1-3.R")]), 1.0,
                            np.where(which == names.index("finger1-1.R"), smoothstep(0.35, 1.0, t1), 0.0)).astype(np.float32)
        back = back * (1 - is_thumb) + np.clip(N @ thumb_up, -1, 1) * is_thumb
        on_back = smoothstep(0.05, 0.5, back)
        on_palm = smoothstep(0.05, 0.5, -back)
        print("thumb's back", thumb_up.round(2), "from the hand's back %.0f deg" % np.degrees(np.arccos(np.clip(-thumb_up @ palm_n, -1, 1))))

    height = np.zeros(len(P), np.float32)          # mm, up out of the skin
    fold = np.zeros(len(P), np.float32)            # how deep in a crease (for colour and occlusion)

    # ---- the wrinkles over each knuckle ----
    # Loose skin over a bent joint lies in folds: arcs round the knuckle, about a millimetre and
    # a bit apart, each wandering and breaking off, crossed by a second, fainter set so that the
    # skin between them is cut into small diamonds. Strongest over the middle joint.
    for j in J["joints"]:
        C = np.array(j["at"], np.float32); ax = unit(np.array(j["axis"], np.float32))
        up = np.array(j["dorsal"], np.float32)
        b = up - ax * ax.dot(up); b = b / np.linalg.norm(b); e = np.cross(ax, b)
        d = P - C; s = d @ ax; u = d @ e
        face = smoothstep(0.15, 0.6, N @ b)
        seed = j["seed"]
        if j["back"] > 0:
            reach = j["reach"]
            r = np.sqrt((s / reach) ** 2 + (u / (reach * 2.4)) ** 2)
            env = np.exp(-r ** 2 * 1.1) * face
            live = env > 0.01
            if live.any():
                Pl = P[live]; sl, ul, rl = s[live], u[live], r[live]
                gap = 1.05 + 0.45 * fbm(Pl, 6.0, seed)                        # mm between folds
                wander = 1.4 * fbm(Pl, 3.0, seed + 1) + 0.6 * fbm(Pl, 1.2, seed + 2)
                arc = (sl + 0.12 * ul * ul / reach) / gap * 2 * np.pi + wander     # bowed toward the fingertip at the sides
                line = smoothstep(0.68, 0.98, 0.5 + 0.5 * np.cos(arc))
                pieces = smoothstep(0.3, 0.55, noise(Pl, 3.0, seed + 3))         # a fold runs a few mm, then stops
                deep = 0.55 + 0.45 * noise(Pl, 4.0, seed + 4)
                cross_arc = (sl * 0.55 + ul * 0.83) / (gap * 1.6) * 2 * np.pi + 1.6 * fbm(Pl, 2.5, seed + 5)
                cross = smoothstep(0.7, 0.98, 0.5 + 0.5 * np.cos(cross_arc)) * smoothstep(0.45, 0.7, noise(Pl, 1.8, seed + 6))
                w = (line * pieces * deep + 0.3 * cross) * env[live] * j["back"]
                height[live] -= 0.34 * w
                height[live] += 0.10 * env[live] * j["back"]                     # the loose skin is puffed up between folds
                fold[live] = np.maximum(fold[live], w)
        if j["under"] > 0:
            # On the palm side, the joint's creases: two or three deep lines across the finger,
            # each a little crooked, deeper in the middle than at the sides.
            face_p = smoothstep(0.1, 0.55, -(N @ b))
            live = (np.abs(s) < 6) & (np.abs(u) < 14) & (face_p > 0.01)
            if live.any():
                Pl = P[live]; sl, ul = s[live], u[live]
                bend = sl + 0.9 * fbm(Pl, 4.0, seed + 7) + 0.004 * ul * ul
                c = np.zeros(len(Pl), np.float32)
                for off, depth in j["creases"]:
                    g = (bend - off) / (0.28 + 0.1 * noise(Pl, 3.0, seed + 8))
                    c = np.maximum(c, depth * np.exp(-g * g))
                side = np.exp(-(ul / 9.0) ** 4)
                w = c * side * face_p[live] * j["under"]
                height[live] -= 0.42 * w
                fold[live] = np.maximum(fold[live], w)

    # ---- the skin's own grain ----
    # On the back of the hand and fingers, fine lines run two ways across the bones, cutting the
    # skin into tiny diamonds (fainter on the palm, which has its ridges; the shader draws the
    # finest cells).
    ang = np.radians(38)
    side_dir = unit(np.cross(along, N))
    d1 = np.cos(ang) * along + np.sin(ang) * side_dir
    d2 = np.cos(ang) * along - np.sin(ang) * side_dir
    grain = np.zeros(len(P), np.float32)
    for dvec, seed in ((d1, 50), (d2, 51)):
        t = np.einsum("ij,ij->i", P, dvec) / 0.85 * 2 * np.pi + 2.0 * fbm(P, 1.5, seed)
        grain = np.maximum(grain, smoothstep(0.72, 0.98, 0.5 + 0.5 * np.cos(t)) * smoothstep(0.35, 0.65, noise(P, 1.1, seed + 9)))
    height -= grain * (0.03 * on_back + 0.012 * on_palm) * skin

    # ---- tendons and veins on the back of the hand ----
    tendon = geo["tendon"].astype(np.float32); vein = geo["vein"].astype(np.float32)
    height += 0.32 * tendon + 0.16 * vein * (0.6 + 0.4 * noise(P, 5.0, 60))

    # ---- nails: their plate raised a little from the skin, with fine ridges along it ----
    # (each nail's own coordinates, base to free edge and across, are from `nails`)
    ridges = 0.5 + 0.5 * np.cos((nu * 26 + 1.5 * fbm(P, 2.0, 70)) * np.pi)
    # The skin round a nail stands a little over its plate (the folds it grows from), so there is
    # a groove at the plate's edge.
    rim = smoothstep(0.02, 0.2, nail) * (1 - smoothstep(0.25, 0.55, nail))
    height = height * skin + 0.07 * rim + nail * (0.02 + 0.002 * ridges)
    if "scan_height" in geo.files:
        # A scanned hand brings its own relief: its folds, creases, tendons, veins and grain as they
        # are. The drawn ones give way to it; the nail's plate and the faintest grain stay.
        sh = geo["scan_height"].astype(np.float32); hit = geo["scan_hit"].astype(np.float32) > 0.5 if "scan_hit" in geo.files else sh != 0
        texel = texel_mm(P, sel, size)
        # Where the ray found no scan, or something far off the skin (the scanner's noise at the
        # fingertips, a ray grazing a side), there is no relief; it fades out round such places.
        ok = hit & (np.abs(sh) < 0.6)
        local = sh - blur_atlas(sh, sel, size, 2.5 / texel, ok)              # the relief, its slow swell taken off
        ok &= np.abs(local) < 0.3
        local = np.where(ok, local, 0.0)
        fade = smoothstep(0.75, 0.97, blur_atlas(ok.astype(np.float32), sel, size, 1.2 / texel))
        forearm0 = geo["forearm"].astype(np.float32)
        # Round a nail the scanner saw little but its own noise.
        fade = fade * smoothstep(1.0, 4.5, off_nail)
        local = local * fade * (1 - 0.85 * tips) * (1 - 0.7 * forearm0)         # the forearm's is mostly the scanner's seams
        height = local * skin + 0.4 * (-grain * (0.03 * on_back + 0.012 * on_palm)) * skin + 0.07 * rim + nail * (0.02 + 0.002 * ridges)
        # a crease is a groove a few tenths of a mm across, not one pit in the grain
        # Only where creases are (the palm's, the knuckles'): elsewhere a dent in the scan is as
        # likely its noise, and painted it reads as a stain.
        where = np.clip(on_palm * (1 - smoothstep(0.05, 0.4, forearm0)) + np.clip(red0 * 2.5, 0, 1), 0, 1)
        fold = smoothstep(0.06, 0.16, -blur_atlas(local, sel, size, 0.6 / texel)) * skin * (1 - forearm0) * where
        vein = np.zeros_like(vein)          # the drawn veins' paths are not this hand's; its own show in its shape
        # Occlusion baked off a millimetre mesh draws its small creases as dark dashes, which read
        # as dirt: only the broad shade is kept (what is darker than its surroundings over a mm goes).
        ao = np.maximum(ao, blur_atlas(ao, sel, size, 1.0 / texel))
        # The thumb's two joints face the camera in most holds: less of the knuckles' red there.
        A0, B0 = (np.array(x, np.float32) for x in bones["finger1-2.R"]); B1 = np.array(bones["finger1-3.R"][1], np.float32)
        def seg_d(A, B):
            ab = B - A; t = np.clip(((P - A) @ ab) / ab.dot(ab), 0, 1); return np.linalg.norm(P - A - np.outer(t, ab), axis=1)
        thumb = np.exp(-(np.minimum(seg_d(A0, B0), seg_d(B0, B1)) / 14.0) ** 2)
        red0 = red0 * (1 - 0.55 * thumb)
        print("scan relief: texel %.3f mm, p1/p50/p99 %s" % (texel, np.percentile(local, [1, 50, 99]).round(3)))

    # ---- colour ----
    # Blood near the surface: over the knuckles, at the fingertips, in the palm, round and under
    # the nails, and in patches everywhere; less up the forearm.
    forearm = geo["forearm"].astype(np.float32)
    # (a scanned hand's own shape already shows its knuckles and creases: less of it drawn in red)
    rk = 0.38 if "scan_height" in geo.files else 0.55
    blood = (rk * red0 + 0.8 * rk * tips + 0.25 * on_palm * (1 - forearm) + 0.6 * rk * fold
             + 0.16 * fbm(P, 14.0, 80) + 0.07 * fbm(P, 3.0, 81) - 0.12 * forearm)
    knuckle = np.clip(red0 * 1.4, 0, 1)
    # Under a nail: its pink bed, paler at the half-moon by the cuticle, ivory where it overhangs.
    moon = np.clip(1 - ((nv / 0.2) ** 2 + (nu / 0.6) ** 2), 0, 1) ** 0.8
    edge = smoothstep(0.92, 0.97, nv + 0.04 * nu * nu)
    fold_ring = smoothstep(0.0, 0.25, nail) * (1 - smoothstep(0.35, 0.8, nail))      # the skin fold round a nail
    blood = blood + fold_ring * 0.4
    detail = np.zeros((size * size, 4), np.float32)
    detail[sel, 0] = np.clip(height * 0.5 + 0.5, 0, 1)
    detail[sel, 1] = ao * (1 - 0.5 * fold)
    # (worked out a point of the mesh at a time: its steps show as a zigzag round each fingertip)
    detail[sel, 2] = blur_space(thin0, P, 2.5)
    detail[sel, 3] = nail
    write_png(os.path.join(out, "hand_detail.png"), detail.reshape(size, size, 4)[::-1])

    for tone, t in TONES.items():
        mel = t["melanin"]
        inner = on_palm * (1 - forearm)
        melanin = ((0.0 if "palm" in t else -0.9 * mel) * inner      # palms are paler, far paler on darker skin
                   + 0.18 * mel * fbm(P, 30.0, 90) + 0.06 * fbm(P, 6.0, 91)
                   + 0.35 * mel * knuckle * on_back                    # knuckles darker
                   + 0.5 * mel * fold * on_palm)                       # and the palm's creases
        if t["freckles"]:
            spots = smoothstep(0.86, 0.93, noise(P, 0.9, 92)) * smoothstep(0.55, 0.8, noise(P, 25.0, 93))
            melanin += 0.18 * t["freckles"] * spots * on_back * skin
        base = to_linear(t["srgb"])
        col = base[None, :] * np.exp(-(melanin[:, None] * K_MELANIN + blood[:, None] * K_BLOOD))
        if "palm" in t:     # a measured palm: straight to its colour (the palm's share of blood is in it)
            col *= np.exp(inner[:, None] * (np.log(to_linear(t["palm"]) / base) + 0.25 * K_BLOOD)[None, :])
        col *= (1 - 0.16 * fold)[:, None]                                  # a fold's floor is darker
        # A vein shows blue-green through fair skin.
        col *= np.power(np.array([0.9, 0.95, 0.985], np.float32), (vein * smoothstep(0.2, 0.9, vein) * (1 - 0.6 * min(mel, 1.0)))[:, None])
        # The nail plate: no melanin to speak of, the bed's blood through it.
        bed = base * np.array([1.12, 1.0, 1.08], np.float32) * np.exp(-0.25 * K_BLOOD) * (1.0 + 0.04 * fbm(P, 1.5, 94))[:, None]
        plate = bed * (1 - 0.35 * moon[:, None]) + (bed * 1.35) * 0.35 * moon[:, None]
        plate = plate * (1 - edge[:, None]) + np.array([0.72, 0.64, 0.55], np.float32) * edge[:, None]
        if "nail" in t:
            nb = to_linear(t["nail"])[None, :] * (1.0 + 0.04 * fbm(P, 1.5, 94))[:, None]
            plate = nb * (1 - 0.2 * moon[:, None]) + (nb * 1.2) * 0.2 * moon[:, None]
            plate = plate * (1 - edge[:, None]) + np.array([0.72, 0.64, 0.55], np.float32) * edge[:, None]
        elif mel > 0.5:
            plate *= np.array([0.92, 0.88, 0.86], np.float32)
        n = smoothstep(0.35, 0.75, nail)[:, None]
        col = col * (1 - n) + plate * n
        img = np.zeros((size * size, 4), np.float32); img[:, 3] = 1
        img[sel, :3] = to_srgb(col)
        write_png(os.path.join(out, f"hand_{tone}.png"), img.reshape(size, size, 4)[::-1])
        back_m = (on_back > 0.5) & (skin > 0.9) & (forearm < 0.5)
        print(tone, "back of hand sRGB", (to_srgb(col[back_m]).mean(0) * 255).round())

if __name__ == "__main__":
    main(sys.argv[1])
