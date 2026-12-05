# Builds the hand asset from a MakeHuman body (MPFB add-on, CC0 assets).
# usage: Blender -b --python build_hand.py -- <skins dir> <out dir> [size, default 2048]
#
# Writes hand_r.glb (a skinned right hand and forearm, its UVs repacked so the hand fills the
# texture) and, for each skin, two textures on those UVs:
#   hand_<skin>.png         colour, with knuckles and fingertips reddened and creases darkened
#   hand_<skin>_detail.png  R height (0.5 flat, 1 mm either way), G ambient occlusion,
#                           B how thin the flesh is (light passes through), A fingernail
# The body's own texture gives the hand a few hundred pixels, so the creases over each joint, the
# furrows of the skin and the nails are drawn here from the skeleton, in millimetres.
import bpy, addon_utils, bmesh, sys, os, math
import numpy as np
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
skins, out = args[:2]
SIZE = int(args[2]) if len(args) > 2 else 2048
SKINS = {"light": "young_caucasian_male/young_lightskinned_male_diffuse.png",
         "dark": "young_african_male/young_darkskinned_male_diffuse.png"}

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

# ---- the atlas: the same islands, each at its true size, packed to fill the square ----
me.uv_layers[0].name = "body"
atlas = me.uv_layers.new(name="atlas"); me.uv_layers.active = atlas; atlas.active_render = True
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.uv.select_all(action='SELECT')
bpy.ops.uv.average_islands_scale(); bpy.ops.uv.pack_islands(rotate=True, margin=0.004)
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
               (head(f"finger{i}-1.R") + axis(f"finger{i}-1.R") * 0.017, axis(f"finger{i}-1.R"), 0.0, 1.0)]   # where the finger leaves the palm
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

# ---- the material the textures are baked from ----
mat = bpy.data.materials.new("bake"); mat.use_nodes = True; nt = mat.node_tree; nt.nodes.clear()
def node(kind, **props):
    n = nt.nodes.new(kind)
    for k, v in props.items(): setattr(n, k, v)
    return n
def link(a, b): nt.links.new(a, b)
def math_(op, x, y=None, clamp=False):
    n = node("ShaderNodeMath", operation=op, use_clamp=clamp)
    for i, v in enumerate((x, y)):
        if v is None: continue
        if isinstance(v, (int, float)): n.inputs[i].default_value = v
        else: link(v, n.inputs[i])
    return n.outputs[0]
dors = node("ShaderNodeAttribute", attribute_name="dorsum"); ds = node("ShaderNodeSeparateColor"); link(dors.outputs["Color"], ds.inputs[0])
crease = node("ShaderNodeAttribute", attribute_name="crease"); flesh = node("ShaderNodeAttribute", attribute_name="flesh")
cs = node("ShaderNodeSeparateColor"); link(crease.outputs["Color"], cs.inputs[0])
fs_ = node("ShaderNodeSeparateColor"); link(flesh.outputs["Color"], fs_.inputs[0])
s_mm = math_('MULTIPLY', math_('SUBTRACT', cs.outputs[0], 0.5), 48.0); k_win, k_winp = cs.outputs[1], cs.outputs[2]
back = math_('MULTIPLY', math_('SUBTRACT', crease.outputs["Alpha"], 0.55), 5.0, clamp=True)      # 0 on the palm .. 1 on the back
under = math_('MULTIPLY', math_('SUBTRACT', 0.45, crease.outputs["Alpha"]), 5.0, clamp=True)
k_red, k_thin, k_nail = fs_.outputs[0], fs_.outputs[1], fs_.outputs[2]
skin_only = math_('SUBTRACT', 1.0, k_nail, clamp=True)
geo = node("ShaderNodeNewGeometry")
wob = node("ShaderNodeTexNoise"); wob.inputs["Scale"].default_value = 260.0; wob.inputs["Detail"].default_value = 2.0; link(geo.outputs["Position"], wob.inputs["Vector"])
wobble = math_('SUBTRACT', wob.outputs["Fac"], 0.5)
# wrinkles over a joint: lines a millimetre and a half apart across the finger, wandering a little
phase = math_('ADD', math_('MULTIPLY', s_mm, 2 * math.pi / 1.5), math_('MULTIPLY', wobble, 7.0))
lines = math_('POWER', math_('ADD', math_('MULTIPLY', math_('COSINE', phase), 0.5), 0.5), 5.0)
wrinkle = math_('MULTIPLY', math_('MULTIPLY', lines, k_win), back)
# creases under a joint: two, deeper
off = math_('ABSOLUTE', math_('ADD', s_mm, math_('MULTIPLY', wobble, 0.9)))
g2 = math_('DIVIDE', math_('SUBTRACT', off, 1.1), 0.32)
fold = math_('MULTIPLY', math_('MULTIPLY', math_('EXPONENT', math_('MULTIPLY', math_('MULTIPLY', g2, g2), -1.0)), k_winp), under)
# the skin's own furrows: a net of cells a couple of millimetres across on the back, finer on the palm
def furrows(scale, width):
    v = node("ShaderNodeTexVoronoi", feature='DISTANCE_TO_EDGE'); v.inputs["Scale"].default_value = scale; link(geo.outputs["Position"], v.inputs["Vector"])
    return math_('SUBTRACT', 1.0, math_('DIVIDE', v.outputs["Distance"], width, clamp=True))
net = math_('ADD', math_('MULTIPLY', furrows(950.0, 0.16), back), math_('MULTIPLY', furrows(1300.0, 0.18), math_('MULTIPLY', under, 0.6)))
# a nail: ridges along it, raised a little from the skin round it
ridge = node("ShaderNodeTexWave"); ridge.inputs["Scale"].default_value = 900.0; link(geo.outputs["Position"], ridge.inputs["Vector"])
# height in mm: down into wrinkles, folds and furrows
h = math_('ADD', math_('ADD', math_('MULTIPLY', wrinkle, -0.30), math_('MULTIPLY', fold, -0.45)), math_('MULTIPLY', net, -0.028))
h = math_('ADD', h, math_('ADD', math_('MULTIPLY', ds.outputs[0], 0.62), math_('MULTIPLY', ds.outputs[1], 0.42)))   # tendons and veins stand up from it
h = math_('ADD', math_('MULTIPLY', h, skin_only), math_('MULTIPLY', k_nail, math_('ADD', 0.06, math_('MULTIPLY', ridge.outputs["Fac"], 0.004))))
height = math_('ADD', math_('MULTIPLY', h, 0.5), 0.5, clamp=True)
depth = math_('MULTIPLY', math_('ADD', math_('ADD', math_('MULTIPLY', wrinkle, 0.5), fold), math_('MULTIPLY', net, 0.07)), skin_only, clamp=True)
uvb = node("ShaderNodeUVMap", uv_map="body"); src = node("ShaderNodeTexImage"); link(uvb.outputs[0], src.inputs["Vector"])
def mix(fac, c1, c2, kind='MIX'):
    n = node("ShaderNodeMix", data_type='RGBA', blend_type=kind)
    link(fac, n.inputs["Factor"]) if not isinstance(fac, float) else setattr(n.inputs["Factor"], "default_value", fac)
    for sock, c in ((n.inputs["A"], c1), (n.inputs["B"], c2)):
        if isinstance(c, tuple): sock.default_value = c
        else: link(c, sock)
    return n.outputs["Result"]
col = mix(math_('MULTIPLY', k_red, 0.55), src.outputs["Color"], (1.0, 0.62, 0.58, 1.0), 'MULTIPLY')        # blood near the surface
col = mix(math_('MULTIPLY', ds.outputs[1], 0.42), col, (0.70, 0.84, 0.90, 1.0), 'MULTIPLY')                 # a vein shows blue-green through the skin
# No skin is one colour: it is blotched redder and yellower in patches a centimetre or two across, and freckled.
def cloud(scale, detail):
    n = node("ShaderNodeTexNoise"); n.inputs["Scale"].default_value = scale; n.inputs["Detail"].default_value = detail; link(geo.outputs["Position"], n.inputs["Vector"]); return n.outputs["Fac"]
blotch = math_('MULTIPLY', math_('SUBTRACT', cloud(55.0, 3.0), 0.5), 2.0)
col = mix(math_('MULTIPLY', math_('MAXIMUM', blotch, 0.0), 0.16), col, (1.0, 0.80, 0.76, 1.0), 'MULTIPLY')
col = mix(math_('MULTIPLY', math_('MAXIMUM', math_('MULTIPLY', blotch, -1.0), 0.0), 0.12), col, (1.0, 0.95, 0.80, 1.0), 'MULTIPLY')
freckle = math_('MULTIPLY', math_('MULTIPLY', math_('SUBTRACT', cloud(900.0, 0.0), 0.68), 6.0, clamp=True), math_('MULTIPLY', back, skin_only))
col = mix(math_('MULTIPLY', freckle, 0.22), col, (0.72, 0.52, 0.40, 1.0), 'MULTIPLY')
col = mix(math_('MULTIPLY', depth, 0.5), col, (0.62, 0.42, 0.38, 1.0), 'MULTIPLY')                          # creases hold shadow
col = mix(math_('MULTIPLY', k_nail, 0.16), col, (1.0, 0.80, 0.80, 1.0), 'SCREEN')                           # a nail is a little paler and pinker than the skin round it
emit = node("ShaderNodeEmission"); outn = node("ShaderNodeOutputMaterial"); link(emit.outputs[0], outn.inputs["Surface"])
target = node("ShaderNodeTexImage"); nt.nodes.active = target
me.materials.clear(); me.materials.append(mat)

sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 4
sc.render.bake.margin = 8; sc.render.bake.use_clear = True
bpy.ops.object.select_all(action='DESELECT'); bm.select_set(True); bpy.context.view_layer.objects.active = bm
rig.hide_render = True
def bake(sock, kind='EMIT', samples=4):
    img = bpy.data.images.new("bake", SIZE, SIZE, alpha=False, float_buffer=True); img.colorspace_settings.name = 'Non-Color'
    target.image = img; sc.cycles.samples = samples
    if sock is not None: link(sock, emit.inputs["Color"])
    bpy.ops.object.bake(type=kind)
    px = np.array(img.pixels[:], np.float32).reshape(SIZE, SIZE, 4); bpy.data.images.remove(img); return px
def save(name, rgba, srgb):
    img = bpy.data.images.new(name, SIZE, SIZE, alpha=True); img.colorspace_settings.name = 'sRGB' if srgb else 'Non-Color'
    img.pixels = np.clip(rgba, 0, 1).astype(np.float32).ravel(); img.filepath_raw = os.path.join(out, name + ".png"); img.file_format = 'PNG'
    img.alpha_mode = 'STRAIGHT'; sc.render.image_settings.color_mode = 'RGBA'; img.save(); print("TEX", name, SIZE)
def grey(sock): return bake(sock)[:, :, 0]
H = grey(height); THIN = grey(k_thin); NAIL = grey(k_nail)
AO = bake(None, 'AO', 48)[:, :, 0]
def to_srgb(x): return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(np.clip(x, 0, None), 1 / 2.4) - 0.055)
for name, path in SKINS.items():
    src.image = bpy.data.images.load(os.path.join(skins, path))
    c = bake(col)                                                    # linear, as the shader worked it out
    save(f"hand_{name}", np.dstack([to_srgb(c[:, :, :3]), np.ones((SIZE, SIZE))]), True)
    save(f"hand_{name}_detail", np.dstack([H, AO, THIN, NAIL]), False) if name == "light" else None
os.replace(os.path.join(out, "hand_light_detail.png"), os.path.join(out, "hand_detail.png"))

# ---- the model: the atlas is its only UV map ----
me.uv_layers.remove(me.uv_layers["body"])
for at in list(me.color_attributes): me.color_attributes.remove(at)
bm.vertex_groups.remove(bm.vertex_groups["fingernails"])
me.materials.clear()
rig.hide_render = False; bpy.ops.object.select_all(action='DESELECT'); bm.select_set(True); rig.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(out, "hand_r.glb"), use_selection=True, export_format='GLB', export_animations=False,
                          export_skins=True, export_materials='NONE', export_texcoords=True, export_normals=True, export_tangents=False, export_yup=True)
print("VERTS", len(me.vertices), "BONES", len(rig.data.bones))
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "hand_r.blend"))
