"""Shared helpers for the scene scripts (run inside Blender's Python: numpy + OpenImageIO)."""
import subprocess
import numpy as np
import OpenImageIO as oiio


def parse_args(argv, defaults):
    a = argv[argv.index("--") + 1:] if "--" in argv else []
    o = dict(defaults)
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


def read_image(path):
    """Any image as float32 HxWxC, values as stored (PNG: display-encoded, 0..1)."""
    inp = oiio.ImageInput.open(path)
    sp = inp.spec()
    px = inp.read_image(0, 0, 0, sp.nchannels, "float").reshape(sp.height, sp.width, sp.nchannels)
    inp.close()
    return px


def write_png(path, px, bits=8):
    """float 0..1 HxW or HxWxC -> PNG, values written as given."""
    px = np.ascontiguousarray(px, dtype=np.float32)
    if px.ndim == 2:
        px = px[..., None]
    h, w, c = px.shape
    spec = oiio.ImageSpec(w, h, c, oiio.UINT16 if bits == 16 else oiio.UINT8)
    spec.attribute("oiio:ColorSpace", "sRGB")
    out = oiio.ImageOutput.create(path)
    out.open(path, spec)
    out.write_image(np.clip(px, 0.0, 1.0))
    out.close()


def srgb_to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((np.maximum(c, 0.0) + 0.055) / 1.055) ** 2.4)


def linear_to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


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


def fit_cover(img, aspect):
    """Centre-crops the picture to the screen's aspect (w / h)."""
    h, w = img.shape[:2]
    a = w / h
    if abs(a - aspect) < 1e-3:
        return img
    if a > aspect:
        nw = int(round(h * aspect))
        x0 = (w - nw) // 2
        return img[:, x0:x0 + nw]
    nh = int(round(w / aspect))
    y0 = (h - nh) // 2
    return img[y0:y0 + nh]


def homography(corners):
    """3x3 matrix taking a frame position (x, y as fractions, origin top left) to the picture's (u, v),
    u right and v down, given where the picture's TL, TR, BR, BL corners sit in the frame."""
    dst = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
    a, b = [], []
    for (x, y), (u, v) in zip(corners, dst):
        a.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        b.append(u)
        a.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        b.append(v)
    h = np.linalg.solve(np.array(a, np.float64), np.array(b, np.float64))
    return np.append(h, 1.0).reshape(3, 3)


def apply_homography(hm, x, y):
    w = hm[2, 0] * x + hm[2, 1] * y + hm[2, 2]
    return (hm[0, 0] * x + hm[0, 1] * y + hm[0, 2]) / w, (hm[1, 0] * x + hm[1, 1] * y + hm[1, 2]) / w


class VideoReader:
    """Frames of a video as numpy arrays, decoded by ffmpeg."""

    def __init__(self, path, w, h, pix="rgb48le"):
        self.shape = {"rgb48le": (h, w, 3), "rgb24": (h, w, 3), "gray": (h, w)}[pix]
        self.dtype = np.uint16 if pix == "rgb48le" else np.uint8
        self.n = int(np.prod(self.shape)) * np.dtype(self.dtype).itemsize
        self.p = subprocess.Popen(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", pix, "-"],
                                  stdout=subprocess.PIPE)

    def read(self):
        buf = self.p.stdout.read(self.n)
        if len(buf) < self.n:
            return None
        a = np.frombuffer(buf, self.dtype).reshape(self.shape).astype(np.float32)
        return a / (65535.0 if self.dtype == np.uint16 else 255.0)

    def close(self):
        self.p.stdout.close()
        self.p.wait()
