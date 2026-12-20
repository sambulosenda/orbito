# Builds the hand asset from a MakeHuman body (MPFB add-on, CC0).
# usage: Blender -b --python build_hand.py -- <out dir> [size, default 4096] [--scan <scan.gltf>]
#
# With --scan, the hand takes a scanned arm's shape (fit_scan.py: the rig, weights, UVs and nails
# stay the template's) and the scan's own relief, finer than the mesh, is baked into the detail
# map in place of the drawn wrinkles.
#
# Writes hand_r.glb (a skinned right hand and forearm, its UVs repacked so the hand fills the
# texture), and for its textures bakes what each texel of the atlas shows (the point of the skin,
# the way it faces, how near a nail, a fingertip, a knuckle) to geometry.npz and joints.json, then
# runs texgen.py, which draws the colour (three skin tones) and the detail map from them. No
# photographed skin is used: a body's texture gives a hand a few hundred pixels.
import bpy, addon_utils, bmesh, sys, os, math, json
import numpy as np
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
SCAN = args[args.index("--scan") + 1] if "--scan" in args else None
if SCAN: i = args.index("--scan"); args = args[:i] + args[i + 2:]
out = args[0]
SIZE = int(args[1]) if len(args) > 1 and args[1].isdigit() else 4096
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

bpy.ops.wm.read_factory_settings(use_empty=True)
addon_utils.enable("bl_ext.blender_org.mpfb")
from bl_ext.blender_org.mpfb.services.humanservice import HumanService
bm = HumanService.create_human(scale=0.1)
HumanService.add_builtin_rig(bm, "default")
rig = bm.parent
for m in list(bm.modifiers):
    if m.type == 'MASK': bm.modifiers.remove(m)
bpy.context.view_layer.objects.active = bm
if bm.data.shape_keys: bpy.ops.object.shape_key_remove(all=True, apply_mix=True)   # the body's shape lives in shape keys
KEEP = {b.name for b in rig.data.bones if b.name.endswith(".R") and any(k in b.name for k in ("lowerarm", "wrist", "finger", "metacarpal"))}
gi = {g.index: g.name for g in bm.vertex_groups}; body = bm.vertex_groups["body"].index
keep = {v.index for v in bm.data.vertices
        if any(g.group == body for g in v.groups) and sum(g.weight for g in v.groups if gi[g.group] in KEEP) > 0.5}
b = bmesh.new(); b.from_mesh(bm.data)
bmesh.ops.delete(b, geom=[v for v in b.verts if v.index not in keep], context='VERTS')
b.to_mesh(bm.data); b.free()
for g in list(bm.vertex_groups):
    if g.name not in KEEP and g.name != "fingernails": bm.vertex_groups.remove(g)
bpy.context.view_layer.objects.active = rig; bpy.ops.object.mode_set(mode='EDIT')
for eb in list(rig.data.edit_bones):
    if eb.name not in KEEP: rig.data.edit_bones.remove(eb)
bpy.ops.object.mode_set(mode='OBJECT')
bpy.context.view_layer.objects.active = bm
sub = bm.modifiers.new("sub", "SUBSURF"); sub.levels = 2
bpy.ops.object.modifier_move_to_index(modifier="sub", index=0); bpy.ops.object.modifier_apply(modifier="sub")
for p in bm.data.polygons: p.use_smooth = True
me = bm.data
POSED = None
if SCAN:
    import fit_scan
    tp, POSED, q, S, tail0, heads0, scan_ob, scan_bvh = fit_scan.fit(bm, rig, SCAN)
    fit_scan.bind(tp, POSED, q, S, tail0, heads0)
    POSED = fit_scan.densify(bm, rig, scan_ob, scan_bvh)        # the hand rests as the scan lies: the same points
    fit_scan.reweight(bm, rig)
    bpy.ops.object.select_all(action='DESELECT'); bm.select_set(True); bpy.context.view_layer.objects.active = bm
    me = bm.data
# Where a finger leaves the palm, along its first bone from the knuckle's joint: 17 mm on the
# template, whose joints are at the webs, and further on a scanned hand, whose joints went back.
WEB = {i: 0.017 + (fit_scan.MOVED.get(i, 0.0) / 1000.0 if SCAN else 0.0) for i in (2, 3, 4, 5)}

# ---- the atlas: the same islands, each at its true size, packed to fill the square ----
me.uv_layers[0].name = "body"
atlas = me.uv_layers.new(name="atlas"); me.uv_layers.active = atlas; atlas.active_render = True
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.select_all(action='SELECT')
bpy.ops.uv.average_islands_scale()
bpy.ops.object.mode_set(mode='OBJECT')
# The forearm is seen from further off and has the least to show: its islands at ARM of the
# hand's scale, so the hand gets the texels (about half as many again along a finger).
ARM = 0.5
arm_groups = {g.index for g in bm.vertex_groups if "lowerarm" in g.name}
arm_v = np.array([sum(g.weight for g in v.groups if g.group in arm_groups) > 0.5 for v in me.vertices])
atlas = me.uv_layers["atlas"]                      # the layer as it is after leaving edit mode
UV = np.zeros(len(me.loops) * 2, np.float32); atlas.data.foreach_get("uv", UV); UV = UV.reshape(-1, 2)
LV = np.zeros(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", LV)
# Islands: faces joined across an edge whose two corners have the same place in the atlas.
root = list(range(len(me.polygons)))
def find(i):
    while root[i] != i: root[i] = root[root[i]]; i = root[i]
    return i
seen = {}
for f in me.polygons:
    ls = list(f.loop_indices); corner = [(int(LV[l]), round(float(UV[l, 0]), 5), round(float(UV[l, 1]), 5)) for l in ls]
    for i in range(len(ls)):
        key = tuple(sorted((corner[i], corner[(i + 1) % len(ls)])))
        if key in seen: root[find(f.index)] = find(seen[key])
        else: seen[key] = f.index
islands = {}
for f in me.polygons: islands.setdefault(find(f.index), []).extend(f.loop_indices)
for loops in islands.values():
    share = arm_v[LV[loops]].mean()
    print("atlas island", len(loops), "loops, forearm share %.2f" % share)
    if share > 0.5: UV[loops] = UV[loops].mean(0) + (UV[loops] - UV[loops].mean(0)) * ARM
atlas.data.foreach_set("uv", UV.ravel()); me.update()
print("atlas islands", len(islands))
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.select_all(action='SELECT')
bpy.ops.uv.pack_islands(rotate=True, margin=0.004, shape_method='CONCAVE')
bpy.ops.object.mode_set(mode='OBJECT')

# ---- where the creases, the redness and the nails go, worked out from the joints ----
W = rig.matrix_world
def head(n): return np.array(W @ rig.data.bones[n].head_local)
def axis(n): bn = rig.data.bones[n]; v = np.array(W @ bn.tail_local) - np.array(W @ bn.head_local); return v / np.linalg.norm(v)
wrist = head("wrist.R"); kn = np.array([head(f"finger{i}-1.R") for i in (2, 3, 4, 5)])
f = kn.mean(0) - wrist; f /= np.linalg.norm(f)
a = kn[0] - kn[3]; a -= f * a.dot(f); a /= np.linalg.norm(a)
palm = np.cross(a, f)
if np.dot(head("finger1-3.R") - (kn.mean(0) + wrist) / 2, palm) < 0: palm = -palm
V = np.array([bm.matrix_world @ v.co for v in me.vertices]) * 1000.0     # mm
N = np.array([bm.matrix_world.to_3x3() @ v.normal for v in me.vertices])
dz = -(N @ palm)                                                           # +1 the back of the hand, -1 the palm
# joint, the axis of the bone leaving it, wrinkles over it (back), creases under it (palm)
JOINTS = []
for i in (2, 3, 4, 5):
    JOINTS += [(head(f"finger{i}-1.R"), axis(f"finger{i}-1.R"), 0.55, 0.0), (head(f"finger{i}-2.R"), axis(f"finger{i}-2.R"), 1.0, 1.0),
               (head(f"finger{i}-3.R"), axis(f"finger{i}-3.R"), 0.7, 0.8),
               (head(f"finger{i}-1.R") + axis(f"finger{i}-1.R") * WEB[i], axis(f"finger{i}-1.R"), 0.0, 1.0)]   # where the finger leaves the palm
JOINTS += [(head("finger1-2.R"), axis("finger1-2.R"), 0.7, 0.8), (head("finger1-3.R"), axis("finger1-3.R"), 1.0, 1.0)]
s = np.zeros(len(V)); win = np.zeros(len(V)); winp = np.zeros(len(V)); red = np.zeros(len(V)); best = np.full(len(V), 1e9)
for J, ax, back, under in JOINTS:
    d = V - J * 1000.0; along = d @ ax; dist = np.linalg.norm(d, axis=1); near = np.exp(-(dist / 13.0) ** 2)
    take = dist < best; best = np.where(take, dist, best); s = np.where(take, along, s)
    win = np.where(take, back * np.exp(-(along / 5.5) ** 2) * near, win); winp = np.where(take, under * np.exp(-(along / 3.0) ** 2) * near, winp)
    red = np.maximum(red, 0.8 * (back > 0) * np.exp(-(dist / 9.0) ** 2) * np.clip(dz * 2, 0, 1))
gix = {g.name: g.index for g in bm.vertex_groups}
def weights(names):
    idx = {gix[n] for n in names if n in gix}
    return np.array([sum(g.weight for g in v.groups if g.group in idx) for v in me.vertices])
nail = np.clip(weights(["fingernails"]), 0, 1)
finger = np.clip(weights([n for n in KEEP if "finger" in n and not n.startswith("finger1-1")]), 0, 1)
tips = np.zeros(len(V))
for i in (1, 2, 3, 4, 5):
    J = head(f"finger{i}-3.R") * 1000.0; ax = axis(f"finger{i}-3.R"); d = V - J
    tips = np.maximum(tips, np.clip(((d @ ax) - 6.0) / 10.0, 0, 1) * (np.linalg.norm(d, axis=1) < 32))
palm_side = np.clip(-dz * 1.5, 0, 1)
red = np.clip(np.maximum(red, np.maximum(tips * 0.6 * palm_side + tips * 0.25, 0.3 * palm_side * (1 - finger))), 0, 1)
thin = np.clip(0.12 + 0.45 * finger + 0.5 * tips, 0, 1)
def attribute(name, rgba):
    at = me.color_attributes.new(name, 'FLOAT_COLOR', 'POINT'); at.data.foreach_set("color", np.asarray(rgba, np.float32).ravel())
attribute("crease", np.c_[np.clip(s / 48.0 + 0.5, 0, 1), win, winp, dz * 0.5 + 0.5])
attribute("flesh", np.c_[red, thin, nail, np.ones(len(V))])
# The back of the hand: a tendon from the wrist to each knuckle, and veins wandering between them.
# Both are laid out flat, looking down on the back, so they follow the skin whatever is under it.
def flat(P): return np.c_[P @ f, P @ a]
def to_line(P, A, B):
    ab = B - A; t = np.clip(((P - A) @ ab) / ab.dot(ab), 0, 1); return np.linalg.norm(P - A - np.outer(t, ab), axis=1), t
P2 = flat(V); w2 = flat(wrist[None] * 1000.0)[0]; k2 = flat(kn * 1000.0); span = (k2[:, 0] - w2[0]).mean()
on_back = np.clip(dz * 2.5 - 0.5, 0, 1) * (1 - finger)
tendon = np.zeros(len(V))
for k in k2:
    d, t = to_line(P2, w2 + (k - w2) * np.array([0.0, 0.45]), k)
    tendon = np.maximum(tendon, np.exp(-(d / 2.6) ** 2) * np.clip((t - 0.22) / 0.2, 0, 1) * np.clip((1.02 - t) / 0.12, 0, 1))
def path(points, wander, phase):
    pts = np.array(points, float); out = []
    for A, B in zip(pts[:-1], pts[1:]):
        for t in np.linspace(0, 1, 9)[:-1]: out.append(A + (B - A) * t)
    out = np.array(out + [pts[-1]]); n = np.arange(len(out))
    out[:, 1] += wander * np.sin(n * 0.9 + phase) * np.clip(np.minimum(n, len(out) - 1 - n) / 4.0, 0, 1)
    return np.c_[w2[0] + out[:, 0] * span, out[:, 1]]
gaps = (k2[:-1, 1] + k2[1:, 1]) / 2
VEINS = [path([(0.93, gaps[0]), (0.62, gaps[0] - 3), (0.38, gaps[0] - 9), (0.08, gaps[0] - 6)], 1.6, 0.0),
         path([(0.90, gaps[1]), (0.66, gaps[1] + 2), (0.42, gaps[0] - 8)], 1.4, 1.7),
         path([(0.88, gaps[2]), (0.60, gaps[2] + 4), (0.30, gaps[2] + 1), (0.05, gaps[2] + 6)], 1.8, 3.1),
         path([(0.55, gaps[1] + 1), (0.34, gaps[2] + 3)], 1.0, 0.6)]
vein = np.zeros(len(V))
for line in VEINS:
    for A, B in zip(line[:-1], line[1:]):
        d, _ = to_line(P2, A, B); vein = np.maximum(vein, np.exp(-(d / 1.7) ** 2))
attribute("dorsum", np.c_[tendon * on_back, vein * on_back, np.zeros(len(V)), np.ones(len(V))])

forearm = np.clip(weights([n for n in KEEP if "lowerarm" in n]), 0, 1)
attribute("more", np.c_[finger, tips, forearm, np.ones(len(V))])

# ---- the frames the wrinkles and creases are drawn in ----
# A finger's back faces the way its nail does.
bone_names = [b.name for b in rig.data.bones if b.name in KEEP]
def dorsal(i):
    J = head(f"finger{i}-3.R") * 1000.0
    m = (nail > 0.5) & (np.linalg.norm(V - J, axis=1) < 25)
    v = N[m].mean(0) if m.any() else -palm
    return (v / np.linalg.norm(v)).tolist()
joints = []
for i in (2, 3, 4, 5):
    up = dorsal(i)
    joints += [{"at": (head(f"finger{i}-1.R") * 1000).tolist(), "axis": axis(f"finger{i}-1.R").tolist(), "back": 0.45, "reach": 6.0, "under": 0.0, "creases": [], "dorsal": (-palm).tolist()},
               {"at": (head(f"finger{i}-2.R") * 1000).tolist(), "axis": axis(f"finger{i}-2.R").tolist(), "back": 1.0, "reach": 7.0, "under": 1.0, "creases": [[-0.9, 1.0], [0.9, 0.75]], "dorsal": up},
               {"at": (head(f"finger{i}-3.R") * 1000).tolist(), "axis": axis(f"finger{i}-3.R").tolist(), "back": 0.7, "reach": 5.0, "under": 0.8, "creases": [[0.0, 1.0]], "dorsal": up},
               {"at": ((head(f"finger{i}-1.R") + axis(f"finger{i}-1.R") * WEB[i]) * 1000).tolist(), "axis": axis(f"finger{i}-1.R").tolist(), "back": 0.0, "reach": 5.0, "under": 1.0, "creases": [[-0.6, 0.9], [0.8, 0.55]], "dorsal": (-palm).tolist()}]
up = dorsal(1)
joints += [{"at": (head("finger1-2.R") * 1000).tolist(), "axis": axis("finger1-2.R").tolist(), "back": 0.6, "reach": 5.0, "under": 0.8, "creases": [[0.0, 1.0]], "dorsal": up},
           {"at": (head("finger1-3.R") * 1000).tolist(), "axis": axis("finger1-3.R").tolist(), "back": 1.0, "reach": 5.5, "under": 1.0, "creases": [[-0.6, 1.0], [0.6, 0.7]], "dorsal": up}]
for k, j in enumerate(joints): j["seed"] = 100 + 7 * k
bones = {n: [(np.array(W @ rig.data.bones[n].head_local) * 1000).tolist(), (np.array(W @ rig.data.bones[n].tail_local) * 1000).tolist()] for n in bone_names}
json.dump({"palm": palm.tolist(), "joints": joints, "bones": bones}, open(os.path.join(out, "joints.json"), "w"))

# ---- what each texel shows, baked ----
mat = bpy.data.materials.new("bake"); mat.use_nodes = True; nt = mat.node_tree; nt.nodes.clear()
geo = nt.nodes.new("ShaderNodeNewGeometry")
emit = nt.nodes.new("ShaderNodeEmission"); outn = nt.nodes.new("ShaderNodeOutputMaterial"); nt.links.new(emit.outputs[0], outn.inputs["Surface"])
target = nt.nodes.new("ShaderNodeTexImage"); nt.nodes.active = target
me.materials.clear(); me.materials.append(mat)
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'
sc.render.bake.margin = 8; sc.render.bake.use_clear = True
bpy.ops.object.select_all(action='DESELECT'); bm.select_set(True); bpy.context.view_layer.objects.active = bm
rig.hide_render = True
def bake(sock, kind='EMIT', samples=1):
    img = bpy.data.images.new("bake", SIZE, SIZE, alpha=False, float_buffer=True); img.colorspace_settings.name = 'Non-Color'
    target.image = img; sc.cycles.samples = samples
    if sock is not None: nt.links.new(sock, emit.inputs["Color"])
    bpy.ops.object.bake(type=kind)
    px = np.array(img.pixels[:], np.float32).reshape(SIZE * SIZE, 4)[:, :3]; bpy.data.images.remove(img); return px
def shifted(sock, k):     # keeps baked values above 0, where the background is 0
    n = nt.nodes.new("ShaderNodeVectorMath"); n.operation = 'MULTIPLY_ADD'; nt.links.new(sock, n.inputs[0])
    n.inputs[1].default_value = (k, k, k); n.inputs[2].default_value = (1.0, 1.0, 1.0); return n.outputs[0]
def _attr(name): a = nt.nodes.new("ShaderNodeAttribute"); a.attribute_name = name; return shifted(a.outputs["Color"], 1.0)
Pb = bake(shifted(geo.outputs["Position"], 1.0)); sel = np.nonzero(Pb.sum(1) > 1.5)[0]
Nb = bake(shifted(geo.outputs["Normal"], 0.5)); Fl = bake(_attr("flesh")); Mo = bake(_attr("more")); Do = bake(_attr("dorsum"))
AO = bake(None, 'AO', 48)[:, 0]
scan_height = None
if POSED is not None:
    # The scan's relief: from each texel of the fitted skin, as the scan was posed, along its
    # normal to the scan's surface. What the mesh's millimetre triangles can't hold.
    po = bm.copy(); po.data = me.copy(); sc.collection.objects.link(po)
    for m in list(po.modifiers): po.modifiers.remove(m)
    Wi = np.linalg.inv(np.array(po.matrix_world))
    po.data.vertices.foreach_set("co", ((POSED / 1000.0) @ Wi[:3, :3].T + Wi[:3, 3]).astype(np.float32).ravel()); po.data.update()
    bpy.ops.object.select_all(action='DESELECT'); po.select_set(True); bpy.context.view_layer.objects.active = po
    Pp = (bake(shifted(geo.outputs["Position"], 1.0))[sel] - 1.0) * 1000.0; Np = (bake(shifted(geo.outputs["Normal"], 0.5))[sel] - 1.0) * 2.0
    Np /= np.maximum(np.linalg.norm(Np, axis=1, keepdims=True), 1e-9)
    scan_height = np.zeros(len(sel), np.float32); scan_hit = np.zeros(len(sel), np.float32); got = 0
    for i in range(len(sel)):
        p = Vector(Pp[i]); n = Vector(Np[i]); best = None
        for sgn in (1.0, -1.0):
            co, nn, fi, d = scan_bvh.ray_cast(p, n * sgn, 2.5)
            if co is not None and nn.dot(n) > 0.2 and (best is None or d < abs(best)): best = d * sgn
        if best is not None: scan_height[i] = best; scan_hit[i] = 1; got += 1
    print("SCAN HEIGHT texels", len(sel), "hit", got, "p1/p50/p99", np.percentile(scan_height, [1, 50, 99]).round(3))
    bpy.data.objects.remove(po); bpy.data.objects.remove(scan_ob); bpy.context.view_layer.objects.active = bm; bm.select_set(True)
np.savez_compressed(os.path.join(out, "geometry.npz"), size=SIZE, texels=sel.astype(np.int32),
    P=((Pb[sel] - 1.0) * 1000.0).astype(np.float32), N=((Nb[sel] - 1.0) * 2.0).astype(np.float16),
    red=(Fl[sel, 0] - 1).astype(np.float16), thin=(Fl[sel, 1] - 1).astype(np.float16), nail=(Fl[sel, 2] - 1).astype(np.float16),
    finger=(Mo[sel, 0] - 1).astype(np.float16), tips=(Mo[sel, 1] - 1).astype(np.float16), forearm=(Mo[sel, 2] - 1).astype(np.float16),
    tendon=(Do[sel, 0] - 1).astype(np.float16), vein=(Do[sel, 1] - 1).astype(np.float16), ao=AO[sel].astype(np.float16),
    **({"scan_height": scan_height.astype(np.float16), "scan_hit": scan_hit.astype(np.float16)} if scan_height is not None else {}))
print("TEXELS", len(sel))
import texgen
texgen.main(out)

# ---- the model: the atlas is its only UV map ----
me.uv_layers.remove(me.uv_layers["body"])
for at in list(me.color_attributes): me.color_attributes.remove(at)
bm.vertex_groups.remove(bm.vertex_groups["fingernails"])
me.materials.clear()
rig.hide_render = False; bpy.ops.object.select_all(action='DESELECT'); bm.select_set(True); rig.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(out, "hand_r.glb"), use_selection=True, export_format='GLB', export_animations=False,
                          export_skins=True, export_materials='NONE', export_texcoords=True, export_normals=True, export_tangents=False, export_yup=True)
print("VERTS", len(me.vertices), "BONES", len(rig.data.bones))
# The skin's blend across each finger joint is narrowed in the file (tighten.py): a finger bends
# at its knuckles, not along its length.
import subprocess
subprocess.check_call([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "tighten.py"), os.path.join(out, "hand_r.glb"), "2.5"])
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "hand_r.blend"))
