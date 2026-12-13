"""Turns a rendered shot (plate + spill EXRs) into the frames of a scene pack.

  blender -b --factory-startup -P scenes/pack_shot.py -- --shot_dir DIR --corners corners.json --tmp DIR

A scene pack is what the app plays. It holds, per shot:
  plate.mp4   the room with dark screens (their glass reflections included), finished colour (AgX applied)
  matte.mp4   how much of each pixel is screen: the display's matte stacked above the phone's, grey
  spill.mp4   the glow a white screen adds to the room: display on the left half, phone on the right,
              square-root encoded and scaled by the gains in shot.json
  shot.json   size, frame rate and, per frame, where each screen's corners are

The app's picture is then, in linear display light:
  out = plate + sum over screens( recording(uv) * matte * brightness ) + spill * mean(recording) * brightness
with uv from the homography through the screen's corners.

This script writes the frame images and shot.json into --tmp; pack_shot.sh encodes them.
"""
import bpy, os, sys, glob, json
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scenelib as sl

SCREENS = (("display", "disp"), ("phone", "phone"))


def view_transform(sc, img_cache, px, path):
    """Saves scene-linear pixels (HxWx3, top row first) through the scene's view transform as a 16-bit PNG."""
    h, w = px.shape[:2]
    key = (w, h)
    if key not in img_cache:
        img_cache[key] = bpy.data.images.new(f"buf_{w}x{h}", w, h, float_buffer=True, alpha=False)
    img = img_cache[key]
    rgba = np.concatenate([px, np.ones((h, w, 1), np.float32)], axis=2)[::-1]
    img.pixels.foreach_set(rgba.astype(np.float32).ravel())
    img.save_render(path, scene=sc)


def check_corners(parts, corners, w, h):
    """Largest gap, in picture fractions, between the rendered screen UVs and the corner homography."""
    worst = 0.0
    for (key, short), cs in zip(SCREENS, corners):
        uvc = parts["uv_" + short]
        cov = uvc[..., 2]
        ys, xs = np.nonzero(cov > 0.999)
        if len(ys) < 50:
            continue
        hm = sl.homography(cs)
        u, v = sl.apply_homography(hm, (xs + 0.5) / w, (ys + 0.5) / h)
        du = np.abs(u - uvc[ys, xs, 0])
        dv = np.abs((1.0 - v) - uvc[ys, xs, 1])
        worst = max(worst, float(du.max()), float(dv.max()))
    return worst


def main():
    o = sl.parse_args(sys.argv, {"shot_dir": None, "corners": None, "tmp": None,
                                 "look": "AgX - Punchy", "exposure": "0.42"})
    sc = bpy.context.scene
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = o["look"]
    sc.view_settings.exposure = float(o["exposure"])
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_depth = "16"
    sc.render.image_settings.color_mode = "RGB"
    sc.render.image_settings.compression = 15
    tmp = o["tmp"]
    for d in ("plate", "matte", "spill", "lo"):
        os.makedirs(os.path.join(tmp, d), exist_ok=True)
    shot = json.load(open(o["corners"]))
    plates = sorted(glob.glob(os.path.join(o["shot_dir"], "plate", "*.exr")))
    assert len(plates) == shot["frames"], (len(plates), shot["frames"])
    cache, deltas, worst = {}, [], 0.0
    for i, path in enumerate(plates):
        n = i + 1
        parts = sl.read_parts(path)
        base = parts["Combined"][..., :3]
        h, w = base.shape[:2]
        view_transform(sc, cache, base, os.path.join(tmp, "plate", f"{n:04d}.png"))
        matte = np.concatenate([parts["uv_" + short][..., 2] for _, short in SCREENS], axis=0)
        sl.write_png(os.path.join(tmp, "matte", f"{n:04d}.png"), matte)
        if n in (1, len(plates) // 2, len(plates)):
            worst = max(worst, check_corners(parts, [s["corners"][i] for s in shot["screens"]], w, h))
        # Glow of a white screen, as it shows after the view transform: three small pictures side by side
        # (the room, the room + display glow, the room + phone glow), then the differences in display light.
        name = os.path.basename(path)
        spills = [sl.read_parts(os.path.join(o["shot_dir"], "spill_" + short, name))["Combined"][..., :3]
                  for _, short in SCREENS]
        sh, sw = spills[0].shape[:2]
        lo = sl.resize(base, sw, sh)
        strip = np.concatenate([lo, lo + spills[0], lo + spills[1]], axis=1)
        lo_path = os.path.join(tmp, "lo", "strip.png")
        view_transform(sc, cache, strip, lo_path)
        shown = sl.srgb_to_linear(sl.read_image(lo_path)[..., :3])
        room = shown[:, :sw]
        deltas.append(np.stack([np.maximum(shown[:, sw:2 * sw] - room, 0.0),
                                np.maximum(shown[:, 2 * sw:] - room, 0.0)]).astype(np.float16))
        print("frame", n, flush=True)
    # One gain per screen for the whole shot, so the glow uses the full 8-bit range.
    peaks = [max(float(np.percentile(d[k].astype(np.float32), 99.9)) for d in deltas) for k in range(2)]
    gains = [max(p, 1e-4) for p in peaks]
    for i, d in enumerate(deltas):
        d = d.astype(np.float32)
        enc = np.concatenate([np.sqrt(np.clip(d[k] / gains[k], 0.0, 1.0)) for k in range(2)], axis=1)
        sl.write_png(os.path.join(tmp, "spill", f"{i + 1:04d}.png"), enc)
    for k, s in enumerate(shot["screens"]):
        s["spill_gain"] = round(gains[k], 6)
    shot.update({
        "version": 1,
        "plate": "plate.mp4",
        "matte": {"file": "matte.mp4", "layout": "stacked", "order": [s["id"] for s in shot["screens"]]},
        "spill": {"file": "spill.mp4", "layout": "side_by_side", "encoding": "sqrt",
                  "width": int(sw * 2), "height": int(sh), "order": [s["id"] for s in shot["screens"]]},
        "look": f'{o["look"]}, exposure {o["exposure"]}',
        "corner_check": round(worst, 6),
    })
    with open(os.path.join(tmp, "shot.json"), "w") as fh:
        json.dump(shot, fh)
    print("corner check (largest gap, picture fractions):", round(worst, 6))
    print("spill gains:", gains)


main()
