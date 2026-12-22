# Renders a posed hand (.obj from grip.py, in the phone's frame) round its phone.
# usage: Blender -b --python preview.py -- posed.obj texture.png out_prefix w h t(mm) [views...]
import bpy, sys, math
from mathutils import Vector, Matrix
a = sys.argv[sys.argv.index("--") + 1:]; obj, tex, out = a[:3]; pw, ph, pt = (float(x) / 1000 for x in a[3:6]); views = a[6:] or ["front", "left", "top", "back"]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=obj, forward_axis='Y', up_axis='Z'); hand = bpy.context.selected_objects[0]
for p in hand.data.polygons: p.use_smooth = True
def mat(name, **kw):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]
    for k, v in kw.items(): b.inputs[k].default_value = v
    return m, b
m, b = mat("skin", Roughness=0.5); t = m.node_tree.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(tex)
m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"]); b.inputs["Subsurface Weight"].default_value = 0.2; b.inputs["Subsurface Radius"].default_value = (0.01, 0.004, 0.002)
hand.data.materials.clear(); hand.data.materials.append(m)
bpy.ops.mesh.primitive_cube_add(size=1); box = bpy.context.object; box.scale = (pw, ph, pt)
bv = box.modifiers.new("b", "BEVEL"); bv.width = 0.003; bv.segments = 6
box.data.materials.append(mat("body", **{"Base Color": (0.05, 0.05, 0.06, 1), "Metallic": 0.8, "Roughness": 0.35})[0])
bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 0, pt / 2 + 0.0002)); s = bpy.context.object; s.scale = (pw * 0.94, ph * 0.97, 1)
s.data.materials.append(mat("screen", **{"Base Color": (0.15, 0.3, 0.8, 1), "Emission Color": (0.25, 0.45, 1, 1), "Emission Strength": 0.5})[0])
sc = bpy.context.scene; cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.lens = 85
def aim(o, at): o.rotation_euler = (Vector(at) - o.location).to_track_quat('-Z', 'Y').to_euler()
for loc, e in (((-0.4, 0.6, 0.8), 22), ((0.8, 0, 0.6), 9), ((0, 0.5, -0.5), 12)):
    l = bpy.data.objects.new("l", bpy.data.lights.new("l", "AREA")); l.data.energy = e; l.data.size = 0.6; l.location = loc; sc.collection.objects.link(l); aim(l, (0, 0, 0))
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.8, 0.8, 0.82, 1)
sc.render.engine = 'BLENDER_EEVEE'; sc.render.resolution_x = 560; sc.render.resolution_y = 620
V = {"front": (0, 0, 0.8), "left": (-0.6, 0.1, 0.5), "top": (0, 0.65, 0.35), "back": (0, 0.1, -0.75), "right": (0.6, 0.1, 0.5)}
for n in views:
    z = Vector(V[n]).normalized(); x = Vector((0, 1, 0)).cross(z).normalized(); y = z.cross(x)
    cam.matrix_world = Matrix((x, y, z)).transposed().to_4x4(); cam.location = Vector(V[n]) + Vector((0, -0.03, 0))
    sc.render.filepath = f"{out}_{n}.png"; bpy.ops.render.render(write_still=True)
