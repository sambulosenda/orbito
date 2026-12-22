# Fits a photograph of a real hand onto one of the clay views (ai_views.py), so project.py can
# put its skin on the model. No two hands have the same outline: this finds the hand in the
# photograph, its fingertips and the webs between its fingers, the same on the model's own
# outline in that view, and bends the photograph so outline lies on outline (a thin-plate
# spline through points matched round both). A left hand, or a picture taken turned round, comes
# out the right way: the match runs thumb to little finger on both.
#
# usage: python3 align.py <out dir> <view> <photo> <aligned.png> [scale, default 2]
#   (Blender's python: numpy only; ImageMagick decodes the photograph)
#   <view> is one of <out dir>/ai/views.json; the result is that view's size times <scale>,
#   the hand on mid grey, ready for `project.py <out dir> <name> <view>=<aligned.png>`.
#   The photograph: the hand flat and spread on a plain backdrop that is not skin-coloured, the
#   forearm running off one edge of the picture, even light.
import json, os, sys
import numpy as np
from project import read_rgb, sample
from texgen import write_png

WORK = 640            # the longer side the outlines are found at
PER = 14              # matched points to a stretch of outline between two landmarks

def shrink(img, long_side):
    """A picture box-averaged down to about `long_side` on its longer side, and by how much."""
    k = max(1, int(round(max(img.shape[:2]) / long_side)))
    h, w = img.shape[0] // k * k, img.shape[1] // k * k
    return img[:h, :w].reshape(h // k, k, w // k, k, -1).mean((1, 3)), k

def biggest(mask):
    """The largest connected piece of a mask (4-connected)."""
    h, w = mask.shape; label = np.zeros((h, w), np.int32); best = (0, 0); n = 0
    for y0, x0 in zip(*np.nonzero(mask)):
        if label[y0, x0]: continue
        n += 1; stack = [(y0, x0)]; label[y0, x0] = n; size = 0
        while stack:
            y, x = stack.pop(); size += 1
            for yy, xx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if 0 <= yy < h and 0 <= xx < w and mask[yy, xx] and not label[yy, xx]:
                    label[yy, xx] = n; stack.append((yy, xx))
        best = max(best, (size, n))
    return label == best[1]

def erode(m):
    p = np.pad(m, 1, constant_values=True)      # the picture's edge is not the hand's edge
    return m & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]

def dilate(m):
    p = np.pad(m, 1); return m | p[:-2, 1:-1] | p[2:, 1:-1] | p[1:-1, :-2] | p[1:-1, 2:]

def tidy(mask):
    """Holes closed and specks dropped."""
    for _ in range(2): mask = dilate(mask)
    for _ in range(2): mask = erode(mask)
    mask = biggest(mask)
    return ~biggest(~np.pad(mask, 1))[1:-1, 1:-1]          # what the backdrop cannot reach is hand

def find_hand(img):
    """The hand in a photograph: what is unlike the backdrop round the picture's edge."""
    h, w, _ = img.shape; b = max(2, h // 40)
    lum = img.mean(2, keepdims=True); chroma = img - lum
    feat = np.concatenate([chroma * 3.0, lum], 2)            # colour tells skin from a sheet better than light does
    edge = np.concatenate([feat[:b].reshape(-1, 4), feat[-b:].reshape(-1, 4), feat[:, :b].reshape(-1, 4), feat[:, -b:].reshape(-1, 4)])
    # The forearm leaves by one edge: the backdrop is what most of the border is.
    med = np.median(edge, 0); spread = np.median(np.abs(edge - med), 0) + 0.01
    d = np.sqrt((((feat - med) / (spread * 4)) ** 2).sum(2))
    # Where the two kinds part: the threshold that splits `d` best (Otsu).
    hist, bins = np.histogram(np.clip(d, 0, 12), 96); mid = (bins[:-1] + bins[1:]) / 2
    w0 = np.cumsum(hist); w1 = w0[-1] - w0; m0 = np.cumsum(hist * mid) / np.maximum(w0, 1); m1 = (np.sum(hist * mid) - np.cumsum(hist * mid)) / np.maximum(w1, 1)
    cut = mid[np.argmax(w0 * w1 * (m0 - m1) ** 2)]
    return tidy(d > cut)

def outline(mask):
    """The hand's edge as an open run of points (x, y) from where the forearm leaves the picture
    round the fingers and back to the picture's edge, and the palm's middle."""
    h, w = mask.shape
    # The palm's middle: the last of the hand to go as it is worn away from its edge.
    m = mask.copy(); last = m
    while m.any(): last = m; m = erode(m)
    cy, cx = (v.mean() for v in np.nonzero(last))
    edge = mask & ~erode(mask)                               # (the picture's own edge is not outline)
    ys, xs = np.nonzero(edge); pts = np.c_[xs, ys].astype(np.float32)
    # In order round the palm's middle, opened at the widest gap (where the forearm leaves).
    ang = np.arctan2(pts[:, 1] - cy, pts[:, 0] - cx); order = np.argsort(ang); pts = pts[order]; ang = ang[order]
    gap = np.diff(np.r_[ang, ang[0] + 2 * np.pi]); k = int(np.argmax(gap))
    pts = np.roll(pts, -(k + 1), axis=0)
    # Sorting by angle folds the outline where a finger overhangs: walk it instead, each point
    # to its nearest not yet taken, from the first.
    left = np.ones(len(pts), bool); run = [0]; left[0] = False
    while True:
        p = pts[run[-1]]; d = ((pts - p) ** 2).sum(1); d[~left] = 1e9; j = int(np.argmin(d))
        if d[j] > 9.0: break                                  # the rest is across the gap, or specks
        run.append(j); left[j] = False
    return pts[run], np.array([cx, cy], np.float32)

def smooth(v, n):
    k = np.ones(n) / n; p = np.pad(v, n, mode="edge"); return np.convolve(p, k, "same")[n:-n]

def landmarks(run, centre):
    """Where the fingertips and the webs between them are along the outline: five tips (the
    outline's far points from the palm's middle) and the four near points between them, thumb
    first. Indices into `run`, and whether the run had to be turned round to start at the thumb."""
    r = smooth(np.linalg.norm(run - centre, axis=1), max(3, len(run) // 150))
    n = len(r); win = max(4, n // 40)
    peaks = [i for i in range(win, n - win) if r[i] == r[i - win:i + win + 1].max()]
    # A tip stands out from the lowest point between it and its higher neighbours.
    def stands(i):
        lo = []
        for side in (range(i - 1, -1, -1), range(i + 1, n)):
            low = r[i]
            for j in side:
                low = min(low, r[j])
                if r[j] > r[i]: break
            lo.append(low)
        return r[i] - max(lo)
    peaks = sorted(sorted(peaks, key=stands, reverse=True)[:5])
    if len(peaks) < 5: raise SystemExit("could not find five fingertips: is the hand spread, on a plain backdrop?")
    webs = [a + int(np.argmin(r[a:b])) for a, b in zip(peaks, peaks[1:])]
    # The thumb stands apart: seen from the palm's middle it is further round from its
    # neighbour than the little finger is from its own.
    ang = [np.arctan2(*(run[i] - centre)[::-1]) for i in peaks]
    def apart(a, b): return abs((a - b + np.pi) % (2 * np.pi) - np.pi)
    turned = apart(ang[-1], ang[-2]) > apart(ang[0], ang[1])
    return peaks, webs, turned

def matched(run, centre):
    """Points round the outline that mean the same on any spread hand: from the wrist up to the
    thumb's tip, tip to web to tip across the fingers, and down the far side to the wrist."""
    peaks, webs, turned = landmarks(run, centre)
    if turned:
        run = run[::-1]; n = len(run); peaks = [n - 1 - i for i in peaks[::-1]]; webs = [n - 1 - i for i in webs[::-1]]
    marks = [peaks[0]]
    for wv, pk in zip(webs, peaks[1:]): marks += [wv, pk]
    # The wrist on each side: as far from the palm's middle as the middle finger's tip is.
    reach = np.linalg.norm(run[peaks[2]] - centre); r = np.linalg.norm(run - centre, axis=1)
    before = [i for i in range(marks[0]) if r[i] > reach]; after = [i for i in range(marks[-1], len(run)) if r[i] > reach]
    start = before[-1] if before else 0; end = after[0] if after else len(run) - 1
    marks = [start] + marks + [end]
    seg = np.r_[0, np.cumsum(np.linalg.norm(np.diff(run, axis=0), axis=1))]
    out = []
    for a, b in zip(marks, marks[1:]):
        at = np.linspace(seg[a], seg[b], PER, endpoint=False)
        out.append(np.c_[np.interp(at, seg, run[:, 0]), np.interp(at, seg, run[:, 1])])
    out.append(run[marks[-1]][None])
    return np.concatenate(out), turned

def spline(src, dst, relax=1e-3):
    """The thin-plate spline taking `src` points to `dst`: a function of points."""
    def U(a, b):
        d2 = ((a[:, None] - b[None]) ** 2).sum(2); return d2 * np.log(d2 + 1e-12) * 0.5
    n = len(src); scale = np.ptp(src, 0).max()
    s = src / scale
    K = U(s, s) + relax * np.eye(n); Pm = np.c_[np.ones(n), s]
    A = np.zeros((n + 3, n + 3)); A[:n, :n] = K; A[:n, n:] = Pm; A[n:, :n] = Pm.T
    coef = np.linalg.solve(A, np.r_[dst, np.zeros((3, 2))])
    def f(p):
        p = p / scale
        return U(p, s) @ coef[:n] + np.c_[np.ones(len(p)), p] @ coef[n:]
    return f

def model_mask(out, cam, h, w):
    """The model's own outline in a clay view, from the skin it shows there."""
    geo = np.load(os.path.join(out, "geometry.npz")); P = geo["P"].astype(np.float32)
    M = np.array(cam["matrix_world"], np.float32); R = M[:3, :3]; pc = (P - M[:3, 3] * 1000.0) @ R
    px_mm = h / (cam["ortho_scale"] * 1000.0)
    x = (pc[:, 0] * px_mm + w / 2).astype(int); y = (h / 2 - pc[:, 1] * px_mm).astype(int)
    ok = (x >= 0) & (x < w) & (y >= 0) & (y < h)
    m = np.zeros((h, w), bool); m[y[ok], x[ok]] = True
    return tidy(m)

def main(out, name, photo, dest, scale=2.0):
    cam = json.load(open(os.path.join(out, "ai", "views.json")))[name]
    W, H = cam["size"]; k = max(H, W) / WORK
    target = model_mask(out, cam, int(round(H / k)), int(round(W / k)))
    img = read_rgb(photo); small, ks = shrink(img, WORK)
    hand = find_hand(small)
    t_run, t_c = outline(target); p_run, p_c = outline(hand)
    t_pts, t_turned = matched(t_run, t_c); p_pts, p_turned = matched(p_run, p_c)
    turned = t_turned != p_turned
    # From the model's view to the photograph, both in their own full-size pixels.
    oh, ow = int(round(H * scale)), int(round(W * scale))
    f = spline((t_pts + 0.5) * k * scale, (p_pts + 0.5) * ks)
    step = 8; gy, gx = np.mgrid[0:oh + step:step, 0:ow + step:step]
    coarse = f(np.c_[gx.ravel(), gy.ravel()].astype(np.float64)).reshape(gy.shape + (2,)).astype(np.float32)
    yy, xx = np.mgrid[0:oh, 0:ow]; fy = (yy / step).astype(np.float32); fx = (xx / step).astype(np.float32)
    src = sample(coarse, fx.ravel(), fy.ravel())
    col = sample(img, src[:, 0], src[:, 1]).reshape(oh, ow, 3)
    # Outside the model's outline: grey (project.py takes no skin from there).
    iy = np.minimum((np.arange(oh) / (k * scale)).astype(int), target.shape[0] - 1); ix = np.minimum((np.arange(ow) / (k * scale)).astype(int), target.shape[1] - 1)
    inside = target[iy][:, ix]
    col = np.where(inside[:, :, None], col, 0.5)
    write_png(dest, np.dstack([col, np.ones((oh, ow, 1), np.float32)]))
    # How well outline lies on outline: the photograph's hand, carried over, against the model's.
    hx = np.clip((src[:, 0] / ks).astype(int), 0, hand.shape[1] - 1); hy = np.clip((src[:, 1] / ks).astype(int), 0, hand.shape[0] - 1)
    carried = hand[hy, hx].reshape(oh, ow)
    both = (carried & inside).sum(); either = (carried | inside).sum()
    print("ALIGN %s: outlines agree %.1f%% (a mirrored hand: %s)" % (name, 100.0 * both / max(either, 1), "yes" if turned else "no"))
    return both / max(either, 1)

if __name__ == "__main__":
    a = sys.argv[1:]
    main(a[0], a[1], a[2], a[3], float(a[4]) if len(a) > 4 else 2.0)
