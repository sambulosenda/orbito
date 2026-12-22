"""Mends the painted skins, in place (out/hand_painted_<tone>.png), after project.py: their nails,
and the skin no painting saw.

Where two paintings meet on a fingertip the nail's wall came out twice, side by side, and no
painting saw the middle of the thumb's nail. Each finger is laid flat (texgen.nail_frame) and its
worse side takes the better one's skin, mirrored; the middle of the thumb's nail is then the
index finger's.

What no painting saw (the ball of the thumb, the fingers' sides) was filled in smooth, and looks
airbrushed: it takes the fine grain of the well-painted skin elsewhere on the hand.

  python mend.py out        (once: grain is added to what is smooth, so a second run finds none to add to)
"""
import os, sys, json
import numpy as np
import texgen as T

STEP, HALF, LONG = 0.05, 11.0, 22.0             # the flat picture: mm a pixel, mm each side, mm down from the tip
CLEAN = {1: 1, 2: -1, 3: 1, 4: 1, 5: 1}               # the side each finger's nail came out well on

def read_png(path):
    import subprocess
    w, h = map(int, subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "stream=width,height", "-of", "csv=p=0:s=x", path]).split(b"x"))
    raw = subprocess.check_output(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"])
    return np.frombuffer(raw, np.uint8).reshape(h, w, 3)[::-1].astype(np.float32) / 255

def flat(col, back, x):
    """Skin seen square on: a picture of it, its gaps filled from beside them."""
    n = int(2 * HALF / STEP); m = int(LONG / STEP)
    X = ((x + HALF) / STEP).astype(int); Y = ((back + 1) / STEP).astype(int)
    ok = (X >= 0) & (X < n) & (Y >= 0) & (Y < m); at = Y[ok] * n + X[ok]
    w = np.bincount(at, minlength=n * m).astype(np.float32)
    im = np.stack([np.bincount(at, col[ok, c], n * m) for c in range(3)], 1).astype(np.float32) / np.maximum(w, 1)[:, None]
    im = im.reshape(m, n, 3); has = (w > 0).reshape(m, n)
    for _ in range(60):
        if has.all(): break
        s = np.zeros_like(im); c = np.zeros((m, n), np.float32)
        for d in ((0, 1), (1, 0), (0, -1), (-1, 0)):
            h = np.roll(has, d, (0, 1)); s += np.roll(im, d, (0, 1)) * h[..., None]; c += h
        new = ~has & (c > 0); im[new] = (s[new] / c[new][:, None]); has = has | new
    return im

def at(im, back, x):
    fx = np.clip((x + HALF) / STEP - 0.5, 0, im.shape[1] - 1.01); fy = np.clip((back + 1) / STEP - 0.5, 0, im.shape[0] - 1.01)
    i = fx.astype(int); j = fy.astype(int); a = (fx - i)[:, None]; b = (fy - j)[:, None]
    return (im[j, i] * (1 - a) + im[j, i + 1] * a) * (1 - b) + (im[j + 1, i] * (1 - a) + im[j + 1, i + 1] * a) * b

def place(k, u, xn):
    mid, hw, base, end = T.NAIL_AT[k]
    return base - u * (base - end), mid + xn * hw

def join(was, new, w):
    """`new` over `was`, brought to the tone of the skin round it."""
    ring = (w > 0.02) & (w < 0.6)
    if ring.sum() > 200: new = new * np.clip(np.median(was[ring] / np.maximum(new[ring], 0.02), 0), 0.8, 1.25)
    return was * (1 - w[:, None]) + new * w[:, None]

def grain(skin, sel, size, texel, usable):
    """`skin` with the fine detail of its best-painted patches laid over where it has none."""
    lum = np.log(np.maximum(skin, 0.02)) @ np.array([0.3, 0.55, 0.15], np.float32)
    fine = lum - T.blur_atlas(lum, sel, size, 0.7 / texel, usable)
    energy = np.sqrt(np.maximum(T.blur_atlas(fine * fine, sel, size, 1.6 / texel, usable), 0))
    typical = np.median(energy[usable]); side = int(13.0 / texel)
    full = np.zeros(size * size, np.float32); full[sel] = fine; full = full.reshape(size, size)
    level = np.zeros(size * size, np.float32); level[sel[usable]] = energy[usable]; level = level.reshape(size, size)
    # Patches of even, ordinary skin: detail all over them, no knuckle's deep folds.
    found = []
    for y in range(0, size - side, side // 3):
        for x in range(0, size - side, side // 3):
            e = level[y:y + side, x:x + side]
            if e.min() > 0.55 * typical: found.append((e.std() / e.mean() + abs(e.mean() / typical - 1.0), y, x))
    found.sort(); assert found, "no patch of evenly painted skin"
    found = np.array([f[1:] for f in found[:12]])
    # Laid as overlapping scraps, each from a patch picked at random: no scrap is seen to repeat.
    Y, X = np.divmod(sel, size); cell = side // 2; laid = np.zeros(len(sel), np.float32); power = np.zeros(len(sel), np.float32)
    pick = np.random.default_rng(7).integers(0, len(found), (size // cell + 2, size // cell + 2))
    for dy in (0, 1):
        for dx in (0, 1):
            cy, cx = Y // cell + dy, X // cell + dx; oy, ox = Y - cy * cell, X - cx * cell        # from the scrap's middle
            w = (T.smoothstep(0, 1, 1 - np.abs(oy) / cell) * T.smoothstep(0, 1, 1 - np.abs(ox) / cell)).astype(np.float32)
            f = found[pick[cy, cx]]
            laid += w * full[f[:, 0] + (oy + cell).clip(0, side - 1), f[:, 1] + (ox + cell).clip(0, side - 1)]; power += w * w
    laid *= 0.85 / np.sqrt(np.maximum(power, 1e-6))             # overlapping scraps wash each other out: as strong as one
    bare = (1 - T.smoothstep(0.45, 0.85, energy / typical)) * usable
    bare = T.blur_atlas(bare.astype(np.float32), sel, size, 0.8 / texel) * usable
    print("grain: %.0f%% of the hand's skin was bare" % (100 * bare[usable].mean()))
    return skin * np.exp((laid * bare)[:, None] * np.array([0.8, 1.05, 1.15], np.float32))

def main(out):
    geo = np.load(os.path.join(out, "geometry.npz")); J = json.load(open(os.path.join(out, "joints.json")))
    size = geo["size"].item(); sel = geo["texels"]; P = geo["P"].astype(np.float32); N = T.unit(geo["N"].astype(np.float32))
    palm = np.array(J["palm"], np.float32); ss = T.smoothstep
    frames = {k: T.nail_frame(P, N, J["bones"], palm, geo["nail"], k) for k in T.NAIL_AT}
    texel = T.texel_mm(P, sel, size)
    usable = (geo["forearm"] < 0.5) & (T.nails(P, N, J["bones"], palm, geo["nail"])[0] < 0.1)
    for tone in ("light", "medium", "dark"):
        path = os.path.join(out, f"hand_painted_{tone}.png"); img = read_png(path).reshape(-1, 3); skin = img[sel].copy()
        for k in (2, 3, 4, 5, 1):
            near, back, x, face = frames[k]; on = near & (face > -0.1); u, xn, _ = T.nail_coords(k, back[on], x[on]); was = skin[on]
            good = CLEAN[k]; b, a = place(k, u, -xn); across = -xn * good
            w = (ss(0.0, 0.2, across) if k == 1 else ss(0.25, 0.6, across)) * (1 - ss(1.25, 1.5, across)) * ss(-0.35, -0.1, u) * (1 - ss(1.1, 1.25, u))
            was = join(was, at(flat(was, back[on], x[on]), b, a), w)
            if k == 1:                               # no painting saw its middle, least of all toward the base
                f = frames[2]; of = f[0] & (f[3] > -0.1); b, a = place(2, u, xn)
                wide = 0.2 + 0.5 * (1 - ss(0.2, 0.6, u))
                w = (1 - ss(wide, wide + 0.25, np.abs(xn))) * ss(-0.24, -0.1, u) * (1 - ss(0.86, 0.96, u))
                was = join(was, at(flat(skin[of], f[1][of], f[2][of]), b, a), w)
            skin[on] = was
        skin = grain(skin, sel, size, texel, usable)
        img = img.copy(); img[sel] = skin
        rgba = np.ones((size * size, 4), np.float32); rgba[:, :3] = img
        T.write_png(path, np.clip(rgba, 0, 1).reshape(size, size, 4)[::-1]); print("mended", path)

if __name__ == "__main__":
    main(sys.argv[1])
