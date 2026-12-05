# Builds the hand asset from a MakeHuman body (MPFB add-on, CC0 assets).
# usage: Blender -b --python build_hand.py -- <skins dir> <out dir>
#   writes hand_r.glb (skinned right hand + forearm, light skin embedded) and hand_dark.png (same UVs).
import bpy, addon_utils, bmesh, sys, os
import numpy as np
skins, out = sys.argv[sys.argv.index("--") + 1:][:2]
LIGHT = os.path.join(skins, "young_caucasian_male/young_lightskinned_male_diffuse.png")
DARK = os.path.join(skins, "young_african_male/young_darkskinned_male_diffuse.png")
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
    if g.name not in KEEP: bm.vertex_groups.remove(g)
# only the arm's bones
bpy.context.view_layer.objects.active = rig; bpy.ops.object.mode_set(mode='EDIT')
for eb in list(rig.data.edit_bones):
    if eb.name not in KEEP: rig.data.edit_bones.remove(eb)
bpy.ops.object.mode_set(mode='OBJECT')
# smooth once, weights carried along
bpy.context.view_layer.objects.active = bm
sub = bm.modifiers.new("sub", "SUBSURF"); sub.levels = 1
bpy.ops.object.modifier_move_to_index(modifier="sub", index=0); bpy.ops.object.modifier_apply(modifier="sub")
for p in bm.data.polygons: p.use_smooth = True
# crop the body texture to the hand's UVs
uv = bm.data.uv_layers.active.data; co = np.array([l.uv[:] for l in uv])
lo = np.floor(co.min(0) * 512) / 512 - 4 / 512; hi = np.ceil(co.max(0) * 512) / 512 + 4 / 512
lo = np.clip(lo, 0, 1); hi = np.clip(hi, 0, 1)
for l in uv: l.uv = ((l.uv[0] - lo[0]) / (hi[0] - lo[0]), (l.uv[1] - lo[1]) / (hi[1] - lo[1]))
def crop(path, name):
    im = bpy.data.images.load(path); w, h = im.size; px = np.array(im.pixels[:], dtype=np.float32).reshape(h, w, 4)
    x0, x1, y0, y1 = int(lo[0] * w), int(hi[0] * w), int(lo[1] * h), int(hi[1] * h)
    c = px[y0:y1, x0:x1]; o = bpy.data.images.new(name, c.shape[1], c.shape[0], alpha=False); o.pixels = c.ravel().tolist()
    o.scale(1024, int(round(1024 * c.shape[0] / c.shape[1] / 4) * 4)) if c.shape[1] > 1024 else None
    o.filepath_raw = os.path.join(out, name + ".png"); o.file_format = 'PNG'; o.save(); print("TEX", name, tuple(o.size), "from", (w, h))
    return o
light = crop(LIGHT, "hand_light"); crop(DARK, "hand_dark")
mat = bpy.data.materials.new("skin"); mat.use_nodes = True
bsdf = mat.node_tree.nodes["Principled BSDF"]; tex = mat.node_tree.nodes.new("ShaderNodeTexImage"); tex.image = light
mat.node_tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"]); bsdf.inputs["Roughness"].default_value = 0.55
bm.data.materials.clear(); bm.data.materials.append(mat)
bpy.ops.object.select_all(action='DESELECT'); bm.select_set(True); rig.select_set(True)
bpy.ops.export_scene.gltf(filepath=os.path.join(out, "hand_r.glb"), use_selection=True, export_format='GLB', export_animations=False,
                          export_skins=True, export_image_format='JPEG', export_jpeg_quality=90, export_tangents=False, export_yup=True)
print("VERTS", len(bm.data.vertices), "BONES", len(rig.data.bones))
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out, "hand_r.blend"))
