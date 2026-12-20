# Renders the hand at rest in plain grey clay from four sides (straight onto its back, its palm,
# its thumb's side and its little finger's side) for an image model to repaint as skin; writes the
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
json.dump(meta, open(os.path.join(out, "views.json"), "w"), indent=1)
