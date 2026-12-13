"""Puts recordings onto the screens of a pre-rendered scene plate.

  blender -b --factory-startup -P scenes/composite.py -- --plate DIR --out DIR \
      --disp FRAMES_DIR --phone FRAMES_DIR [--spill_disp DIR] [--spill_phone DIR] \
      [--frames 1-180] [--screen_k 1.0] [--exposure 0.25]

Per frame, in scene-linear light (before the view transform, exactly like the render):
  out = plate + sum over screens( content(uv) * coverage * screen_k ) + spill * mean(content) * screen_k
The plate's black screens already hold the glass reflections, so adding the emitted picture on top is
the physically right blend. The view transform (AgX) is then applied by Blender when saving.

Content FRAMES_DIR holds PNGs named 0001.png ... (frame n of the shot uses n, clamped to the last).
"""
import bpy, os, sys, glob
import numpy as np
import OpenImageIO as oiio


def args():
    a = sys.argv[sys.argv.index("--") + 1:]
    o = {"plate": None, "out": None, "disp": None, "phone": None, "spill_disp": None, "spill_phone": None,
         "frames": None, "screen_k": "1.0", "exposure": "0.42", "look": "AgX - Punchy", "fit": "cover"}
    for i in range(0, len(a), 2):
        o[a[i].lstrip("-")] = a[i + 1]
    return o


def read_parts(path):
    """Multilayer EXR -> {pass name: float32 HxWxC (top row first)}."""
    inp = oiio.ImageInput.open(path)
    out, n = {}, 0
    while inp.seek_subimage(n, 0):
        sp = inp.spec()
        name = sp.channelnames[0].split(".")[1]
        out[name] = inp.read_image(n, 0, 0, sp.nchannels, "float").reshape(sp.height, sp.width, sp.nchannels)
        n += 1
    inp.close()
    return out


def read_rgb(path):
    buf = oiio.ImageBuf(path)
    a = buf.get_pixels(oiio.FLOAT)
    return a[..., :3]


def srgb_to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def resize(img, w, h):
    src = oiio.ImageBuf(np.ascontiguousarray(img, dtype=np.float32))
    dst = oiio.ImageBufAlgo.resize(src, roi=oiio.ROI(0, w, 0, h, 0, 1, 0, img.shape[2]))
    return dst.get_pixels(oiio.FLOAT)


def bilinear(img, x, y):
    h, w = img.shape[:2]
    x = np.clip(x, 0, w - 1.001)
    y = np.clip(y, 0, h - 1.001)
    x0, y0 = np.floor(x).astype(np.int32), np.floor(y).astype(np.int32)
    fx, fy = (x - x0)[..., None], (y - y0)[..., None]
    a, b = img[y0, x0], img[y0, x0 + 1]
    c, d = img[y0 + 1, x0], img[y0 + 1, x0 + 1]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def put_screen(out, uvc, content):
    """Adds the content picture where this screen's AOV says the screen is."""
    cov = uvc[..., 2]
    ys, xs = np.nonzero(cov > 1e-4)
    if len(ys) == 0:
        return
    c = cov[ys, xs]
    u = uvc[ys, xs, 0] / c
    v = uvc[ys, xs, 1] / c
    # Pre-filter the picture to about the size the screen covers in this frame (no shimmer on text).
    span_px = max(xs.max() - xs.min(), ys.max() - ys.min()) + 1
    ch, cw = content.shape[:2]
    scale = min(1.0, 1.6 * span_px / max(cw, ch))
    pic = resize(content, max(int(cw * scale), 2), max(int(ch * scale), 2)) if scale < 1.0 else content
    ph, pw = pic.shape[:2]
    x = u * (pw - 1)
    y = (1.0 - v) * (ph - 1)
    out[ys, xs] += bilinear(pic, x, y) * c[:, None]


def fit_content(img, aspect, mode):
    """Crops (cover) the picture to the screen's aspect (w / h)."""
    h, w = img.shape[:2]
    a = w / h
    if mode != "cover" or abs(a - aspect) < 1e-3:
        return img
    if a > aspect:
        nw = int(round(h * aspect))
        x0 = (w - nw) // 2
        return img[:, x0:x0 + nw]
    nh = int(round(w / aspect))
    y0 = (h - nh) // 2
    return img[y0:y0 + nh]


SCREEN_ASPECT = {"disp": 596.7 / 335.6, "phone": 72.9 / 158.4}


def frame_file(d, n):
    files = sorted(glob.glob(os.path.join(d, "*.png")))
    return files[min(n - 1, len(files) - 1)]


def main():
    o = args()
    k = float(o["screen_k"])
    sc = bpy.context.scene
    sc.view_settings.view_transform = "AgX"
    try:
        sc.view_settings.look = o["look"]
    except TypeError:
        pass
    sc.view_settings.exposure = float(o["exposure"])
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_depth = "8"
    os.makedirs(o["out"], exist_ok=True)
    plates = sorted(glob.glob(os.path.join(o["plate"], "*.exr")))
    if o["frames"]:
        a, b = (int(x) for x in o["frames"].split("-"))
        plates = [p for p in plates if a <= int(os.path.basename(p)[2:6]) <= b]
    img = None
    for path in plates:
        n = int(os.path.basename(path)[2:6])
        parts = read_parts(path)
        base = parts["Combined"][..., :3].copy()
        h, w = base.shape[:2]
        out = base.copy()
        for which in ("disp", "phone"):
            src = o[which]
            if not src:
                continue
            pic = srgb_to_linear(read_rgb(frame_file(src, n)))
            pic = fit_content(pic, SCREEN_ASPECT[which], o["fit"]) * k
            put_screen(out, parts["uv_" + which], pic)
            sd = o.get("spill_" + which)
            if sd:
                sp = read_parts(os.path.join(sd, os.path.basename(path)))["Combined"][..., :3]
                if sp.shape[:2] != (h, w):
                    sp = resize(sp, w, h)
                out += sp * pic.reshape(-1, 3).mean(axis=0)
        if img is None:
            img = bpy.data.images.new("comp", w, h, float_buffer=True, alpha=False)
        rgba = np.concatenate([out, np.ones((h, w, 1), np.float32)], axis=2)[::-1]
        img.pixels.foreach_set(rgba.astype(np.float32).ravel())
        img.save_render(os.path.join(o["out"], f"{n:04d}.png"), scene=sc)
        print("frame", n, flush=True)


main()
