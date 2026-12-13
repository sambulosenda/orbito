"""Plays a scene pack with recordings on its screens and writes a video: the reference for what the app does.

  blender -b --factory-startup -P scenes/play_pack.py -- --pack DIR --out OUT.mp4 \
      [--display FRAMES_DIR] [--phone FRAMES_DIR] [--brightness 1.0] [--frames 1-150] [--still OUT.png]

Per frame, in linear display light:
  out = plate + sum over screens( recording(uv) * matte * brightness ) + spill * mean(recording) * brightness
Recording FRAMES_DIR holds PNGs; frame n of the shot uses the n-th (the last one repeats).
"""
import os, sys, glob, json, subprocess
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scenelib as sl


def main():
    o = sl.parse_args(sys.argv, {"pack": None, "out": None, "display": None, "phone": None, "brightness": "1.0",
                                 "frames": None, "still": None})
    pack = o["pack"]
    shot = json.load(open(os.path.join(pack, "shot.json")))
    w, h, total = shot["width"], shot["height"], shot["frames"]
    k = float(o["brightness"])
    first, last = (int(v) for v in o["frames"].split("-")) if o["frames"] else (1, total)
    plate = sl.VideoReader(os.path.join(pack, shot["plate"]), w, h, "rgb48le")
    matte = sl.VideoReader(os.path.join(pack, shot["matte"]["file"]), w, h * len(shot["screens"]), "gray")
    sw, sh = shot["spill"]["width"], shot["spill"]["height"]
    spill = sl.VideoReader(os.path.join(pack, shot["spill"]["file"]), sw, sh, "rgb24")
    files = {s["id"]: sorted(glob.glob(os.path.join(o[s["id"]], "*.png"))) if o.get(s["id"]) else []
             for s in shot["screens"]}
    enc = None
    if o["out"]:
        enc = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb48le",
                                "-s", f"{w}x{h}", "-r", str(shot["fps"]), "-i", "-", "-c:v", "libx264",
                                "-preset", "slow", "-crf", "14", "-pix_fmt", "yuv420p", "-colorspace", "bt709",
                                "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart",
                                o["out"]], stdin=subprocess.PIPE)
    yy, xx = np.mgrid[0:h, 0:w]
    for n in range(1, total + 1):
        p, m, s = plate.read(), matte.read(), spill.read()
        if p is None or n > last:
            break
        if n < first:
            continue
        out = sl.srgb_to_linear(p)
        s = s.astype(np.float32) ** 2
        half = sw // len(shot["screens"])
        for i, scr in enumerate(shot["screens"]):
            fl = files[scr["id"]]
            if not fl:
                continue
            pic = sl.srgb_to_linear(sl.read_image(fl[min(n - 1, len(fl) - 1)])[..., :3])
            pic = sl.fit_cover(pic, scr["aspect"]) * k
            cov = m[i * h:(i + 1) * h]
            ys, xs = np.nonzero(cov > 1.5 / 255.0)
            if len(ys):
                hm = sl.homography(scr["corners"][n - 1])
                u, v = sl.apply_homography(hm, (xs + 0.5) / w, (ys + 0.5) / h)
                span = max(xs.max() - xs.min(), ys.max() - ys.min()) + 1
                ph_, pw_ = pic.shape[:2]
                scale = min(1.0, 1.6 * span / max(pw_, ph_))
                small = sl.resize(pic, max(int(pw_ * scale), 2), max(int(ph_ * scale), 2)) if scale < 1 else pic
                qh, qw = small.shape[:2]
                out[ys, xs] += sl.bilinear(small, np.clip(u, 0, 1) * (qw - 1), np.clip(v, 0, 1) * (qh - 1)) \
                    * cov[ys, xs, None]
            glow = sl.resize(s[:, i * half:(i + 1) * half] * scr["spill_gain"], w, h)
            out += glow * pic.reshape(-1, 3).mean(axis=0)
        px = sl.linear_to_srgb(out)
        if o["still"] and n == first:
            sl.write_png(o["still"], px, bits=8)
        if enc:
            enc.stdin.write((px * 65535.0 + 0.5).astype(np.uint16).tobytes())
        print("frame", n, flush=True)
    if enc:
        enc.stdin.close()
        enc.wait()
    for r in (plate, matte, spill):
        r.close()


main()
