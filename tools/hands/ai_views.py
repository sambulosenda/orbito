# Renders the hand at rest in plain grey clay from four sides (straight onto its back, its palm,
# its thumb's side and its little finger's side) and close on the thumb's pad, for an image model
# to repaint as skin; writes the
# cameras beside them so the paintings can be projected back onto the hand (project.py).
# usage: Blender -b --python ai_views.py -- <hand_r.blend> <out dir>
import bpy, sys, os, json
import numpy as np
from mathutils import Vector, Matrix
a = sys.argv[sys.argv.index("--") + 1:]; blend, out = a[:2]
bpy.ops.wm.open_mainfile(filepath=blend)
rig = next(o for o in bpy.data.objects if o.type == 'ARMATURE'); ob = next(o for o in bpy.data.objects if o.type == 'MESH')
W = rig.matrix_world
def head(n): return np.array(W @ rig.data.bones[n].head_local)
wrist = head("wrist.R"); kn = np.array([head(f"finger{i}-1.R") for i in (2, 3, 4, 5)])
f = kn.mean(0) - wrist; f /= np.linalg.norm(f)                      # up the hand
x = kn[0] - kn[3]; x -= f * x.dot(f); x /= np.linalg.norm(x)          # across, to the index side
n = np.cross(x, f)                                                    # out of one face
if np.dot(head("finger1-3.R") - (kn.mean(0) + wrist) / 2, n) < 0: n = -n   # n: out of the palm
V = np.array([ob.matrix_world @ v.co for v in ob.data.vertices])
hand = V[(V - wrist) @ f > -0.07]                                     # the hand and a little wrist
c = hand.mean(0)
sc = bpy.context.scene; sc.render.engine = 'BLENDER_WORKBENCH'
sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'SINGLE'; sh.single_color = (0.62, 0.62, 0.62)
sh.show_cavity = True; sh.cavity_type = 'WORLD'; sh.cavity_ridge_factor = 0.6; sh.cavity_valley_factor = 1.0
sc.render.film_transparent = False; sc.world = sc.world or bpy.data.worlds.new("w")
sh.background_type = 'VIEWPORT'; sh.background_color = (0.82, 0.82, 0.82)
sc.render.resolution_x = 1536; sc.render.resolution_y = 2048
rig.hide_render = True
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.clip_start = 0.001; cam.data.clip_end = 10
span = max(np.ptp(hand @ f), np.ptp(hand @ x) * 2048 / 1536) * 1.08
cam.data.ortho_scale = float(span)          # ortho scale covers the longer (vertical) side
meta = {}
for name, d in (("back", -n), ("palm", n), ("thumbside", x), ("littleside", -x)):
    z = d / np.linalg.norm(d)                # camera looks along -z: placed on the d side
    right = np.cross(f, z)                   # up the hand is up the picture: a true, unmirrored view
    R = Matrix((right.tolist(), f.tolist(), z.tolist())).transposed()
    cam.matrix_world = R.to_4x4(); cam.location = Vector((c + z * 1.0).tolist())
    sc.render.filepath = os.path.join(out, f"hand_{name}_clay.png"); bpy.ops.render.render(write_still=True)
    meta[name] = {"matrix_world": [list(r) for r in cam.matrix_world], "ortho_scale": float(span), "size": [1536, 2048]}
# A fifth view, close on the thumb's pad. In a flat hand the thumb lies turned on its side, so
# none of the four sees its pad squarely, and the pad is what taps the screen. The camera goes
# wherever on the palm's side faces most of the thumb's skin the others miss, the thumb upright
# in the picture and filling most of it (so the painting has several times the detail there).
def weight(names):
    ids = {ob.vertex_groups[g].index for g in names if g in ob.vertex_groups}
    return np.array([sum(g.weight for g in v.groups if g.group in ids) for v in ob.data.vertices])
M3 = np.array(ob.matrix_world.to_3x3())
VN = np.array([v.normal[:] for v in ob.data.vertices]) @ M3.T; VN /= np.maximum(np.linalg.norm(VN, axis=1, keepdims=True), 1e-9)
end = weight(["finger1-2.R", "finger1-3.R"]) > 0.5; whole = weight(["finger1-1.R", "finger1-2.R", "finger1-3.R"]) > 0.5
missed = end & (VN @ n < 0.6) & (VN @ x < 0.6) & (VN @ -n < 0.6) & (VN @ -x < 0.6)
best = None
for lat in range(10, 90, 5):
    for lon in range(0, 360, 10):
        la, lo = np.radians(lat), np.radians(lon)
        d = np.sin(la) * n + np.cos(la) * (np.cos(lo) * x + np.sin(lo) * f)
        got = float(np.clip(VN[missed] @ d, 0, 1).sum())
        if best is None or got > best[0]: best = (got, d, lat, lon)
z = best[1]
tip = np.array(W @ rig.data.bones["finger1-3.R"].tail_local); up = tip - head("finger1-1.R")
up -= z * up.dot(z); up /= np.linalg.norm(up)
right = np.cross(up, z)
tc = V[whole].mean(0); span = float(np.ptp(V[whole] @ up) * 1.45)
cam.data.ortho_scale = span
cam.matrix_world = Matrix((right.tolist(), up.tolist(), z.tolist())).transposed().to_4x4(); cam.location = Vector((tc + z * 1.0).tolist())
sc.render.filepath = os.path.join(out, "hand_thumbpad_clay.png"); bpy.ops.render.render(write_still=True)
meta["thumbpad"] = {"matrix_world": [list(r) for r in cam.matrix_world], "ortho_scale": span, "size": [1536, 2048]}
print("THUMBPAD from %d deg off the palm's face, %d round; %d of %d thumb vertices were missed; span %.0f mm" % (90 - best[2], best[3], int(missed.sum()), int(end.sum()), span * 1000))
json.dump(meta, open(os.path.join(out, "views.json"), "w"), indent=1)
