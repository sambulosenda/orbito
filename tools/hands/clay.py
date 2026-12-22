# Renders the hand in plain grey clay, holding its device as a grip says, to judge its SHAPE by
# eye with no skin to flatter it: from the front, the thumb's side, the back, and close on the
# thumb. With no grip, the hand at rest from its palm, its back and its thumb's side.
# usage: Blender -b --python clay.py -- <hand_r.glb> <out.png> [grip.json]
import bpy, sys, os, json
import numpy as np
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb
a = sys.argv[sys.argv.index("--") + 1:]; path, out = a[:2]; grip = json.load(open(a[2])) if len(a) > 2 else None
H = glb.Hand(path)
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
if grip and "device_in_hand" in grip:
    V = H.skin(H.fk({k: tuple(v) for k, v in grip["euler"].items()}))
    M = np.array(grip["device_in_hand"]); V = (V - M[:3, 3]) @ M[:3, :3]          # into the device's frame
    pw, ph, pt = (v / 1000 for v in grip["device_mm"])
    bpy.ops.mesh.primitive_cube_add(size=1); box = bpy.context.object; box.scale = (pw, ph, pt)
    bv = box.modifiers.new("b", "BEVEL"); bv.width = 0.004; bv.segments = 6
    X, Y, Z = np.eye(3)
    views = [("front", Z, X, Y, (0, 0, 0), 0.26), ("thumb side", X, -Z, Y, (0, 0, 0), 0.26), ("back", -Z, -X, Y, (0, 0, 0), 0.26),
             ("thumb", (Z + X * 0.9) / np.linalg.norm(Z + X * 0.9), None, Y, (pw / 2 + 0.01, -0.02, 0.0), 0.13),
             ("below", (Z * 0.5 - Y + X * 0.4) / np.linalg.norm(Z * 0.5 - Y + X * 0.4), None, Z, (pw / 4, -0.03, 0), 0.2)]
else:
    # at rest, or in a pose alone: {"euler": {joint: [x, y, z] degrees}} with no device
    V = H.skin(H.fk({k: tuple(v) for k, v in grip["euler"].items()})) if grip else H.v; g = H.rest
    def head(n): return g[H.idx[n]][:3, 3]
    wrist = head("wrist.R"); kn = np.array([head(f"finger{i}-1.R") for i in (2, 3, 4, 5)])
    f = kn.mean(0) - wrist; f /= np.linalg.norm(f)
    x = kn[0] - kn[3]; x -= f * x.dot(f); x /= np.linalg.norm(x)
    n = np.cross(x, f)
    if np.dot(head("finger1-3.R") - (kn.mean(0) + wrist) / 2, n) < 0: n = -n
    hv = H.v[(H.v - wrist) @ f > -50]; c = tuple(((hv.min(0) + hv.max(0)) / 2 / 1000).tolist())
    views = [("palm", n, None, f, c, 0.27), ("back", -n, None, f, c, 0.27), ("thumb side", x, None, f, c, 0.27),
             ("thumb", (x + n) / np.linalg.norm(x + n), None, f, c, 0.27), ("little finger side", -x, None, f, c, 0.27)]
me = bpy.data.meshes.new("hand"); me.from_pydata((V / 1000).tolist(), [], H.tri.tolist()); me.update()
for p in me.polygons: p.use_smooth = True
sc.collection.objects.link(bpy.data.objects.new("hand", me))
sc.render.engine = 'BLENDER_WORKBENCH'
sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'SINGLE'; sh.single_color = (0.62, 0.62, 0.62)
sh.show_cavity = True; sh.cavity_type = 'BOTH'; sh.cavity_ridge_factor = 0.8; sh.cavity_valley_factor = 1.2
sc.world = bpy.data.worlds.new("w"); sh.background_type = 'VIEWPORT'; sh.background_color = (0.82, 0.82, 0.82)
sc.render.resolution_x = 900; sc.render.resolution_y = 1200
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = 'ORTHO'; cam.data.clip_start = 0.001; cam.data.clip_end = 10
tmp = []
for i, (name, z, right, up, at, span) in enumerate(views):
    z = np.array(z, float); z /= np.linalg.norm(z); up = np.array(up, float); up = up - z * up.dot(z); up /= np.linalg.norm(up)
    right = np.cross(up, z)
    cam.matrix_world = Matrix((right.tolist(), up.tolist(), z.tolist())).transposed().to_4x4()
    cam.location = Vector((np.array(at) + z * 1.0).tolist()); cam.data.ortho_scale = span
    sc.render.filepath = f"{out}.{i}.png"; bpy.ops.render.render(write_still=True); tmp.append(sc.render.filepath)
import subprocess
subprocess.check_call(["magick"] + tmp + ["+append", out])
for t in tmp: os.remove(t)
print("CLAY", out, [v[0] for v in views])
