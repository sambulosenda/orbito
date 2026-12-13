"""Builds the "Desk" showcase scene in Blender and renders it.

  blender -b --factory-startup -P scenes/desk/build_scene.py -- [options]

Options (after "--"):
  --save PATH            write the .blend
  --still PATH           render one frame (beauty, screens off) to PATH
  --frame N              frame for --still (default 1)
  --res WxH              render size (default 1920x1080)
  --samples N            Cycles samples (default 256)
  --shot NAME            camera shot (default front_push)
  --anim DIR             render the shot's frames into DIR (multilayer EXR, with screen AOVs)
  --pass beauty|spill_disp|spill_phone   what --anim/--still renders (default beauty)
  --start/--end N        frame range for --anim

Units are metres; z is up, the camera looks toward +y, the wall is at y = 0.40 and the desk top
at z = 0.75. Screens carry AOVs: "uv_disp" / "uv_phone" = (u, v, 1) premultiplied by coverage,
so a compositor recovers the screen UV as rg / b and the coverage as b.
"""
import bpy, bmesh, math, os, re, sys
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.normpath(os.path.join(HERE, "..", "assets"))
REPO = os.path.normpath(os.path.join(HERE, "..", ".."))
MM = 0.001
DESK_Z = 0.75
DESK_LEFT, DESK_RIGHT = -0.635, 1.05          # the plant sits near the left end; vines hang over it
DESK_W, DESK_X = DESK_RIGHT - DESK_LEFT, (DESK_LEFT + DESK_RIGHT) / 2
WALL_Y = 0.40
# Oiled American walnut, linear: dark late-wood lines through warm mid-brown.
WALNUT = [(0.15, (0.017, 0.0055, 0.002)), (0.205, (0.035, 0.012, 0.004)), (0.245, (0.050, 0.018, 0.006)),
          (0.285, (0.068, 0.026, 0.009))]
SUN_DIR = (0.22, 0.88, -0.42)


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    o = {"save": None, "still": None, "frame": 1, "res": "1920x1080", "samples": 256, "shot": "front_push",
         "anim": None, "pass": "beauty", "start": None, "end": None, "hide": "",
         "disp_img": None, "phone_img": None, "screen_k": 1.0, "frames": None, "dump": None}
    i = 0
    while i < len(a):
        k = a[i].lstrip("-")
        o[k] = a[i + 1]
        i += 2
    return o


# ----------------------------------------------------------------------------- geometry helpers

def link(ob, parent=None):
    bpy.context.scene.collection.objects.link(ob)
    if parent:
        ob.parent = parent
    return ob


def rrect(w, h, r, seg=12, cx=0.0, cy=0.0):
    """Counter-clockwise rounded rectangle outline, w x h, corner radius r."""
    r = min(r, w / 2, h / 2)
    pts = []
    corners = [(w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)]
    for x, y, a0 in corners:
        for i in range(seg + 1):
            a = math.radians(a0 + 90 * i / seg)
            pts.append((cx + x + r * math.cos(a), cy + y + r * math.sin(a)))
    # drop exact duplicates where r == w/2 etc.
    out = []
    for p in pts:
        if not out or (abs(out[-1][0] - p[0]) > 1e-7 or abs(out[-1][1] - p[1]) > 1e-7):
            out.append(p)
    if abs(out[0][0] - out[-1][0]) < 1e-7 and abs(out[0][1] - out[-1][1]) < 1e-7:
        out.pop()
    return out


def circle(r, seg=96):
    return [(r * math.cos(2 * math.pi * i / seg), r * math.sin(2 * math.pi * i / seg)) for i in range(seg)]


def smooth(ob, angle=35):
    me = ob.data
    me.shade_smooth()
    try:
        me.set_sharp_from_angle(angle=math.radians(angle))
    except Exception:
        pass


def finish(ob, bevel=0.0, seg=4, angle=40, weighted=True):
    if bevel > 0:
        m = ob.modifiers.new("bevel", "BEVEL")
        m.width = bevel
        m.segments = seg
        m.limit_method = "ANGLE"
        m.angle_limit = math.radians(angle)
        m.miter_outer = "MITER_ARC"
    smooth(ob, 30)
    if weighted:
        w = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
        w.keep_sharp = True
        w.weight = 50
    return ob


def prism(name, pts, depth, mat=None, bevel=0.0, seg=4, z0=None, top=None, angle=40):
    """Extrudes a 2D outline (in x, y) along z by depth, centred on z = 0 unless z0 is given.
    top(x, y) -> z overrides the height of the top face (for wedges)."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    base = -depth / 2 if z0 is None else z0
    vs = [bm.verts.new((x, y, base)) for x, y in pts]
    f = bm.faces.new(vs)
    res = bmesh.ops.extrude_face_region(bm, geom=[f])
    up = [g for g in res["geom"] if isinstance(g, bmesh.types.BMVert)]
    for v in up:
        v.co.z = base + depth if top is None else top(v.co.x, v.co.y)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    if mat:
        me.materials.append(mat)
    link(ob)
    return finish(ob, bevel, seg, angle)


def plane(name, pts, mat=None, uv_box=None):
    """A flat face from an outline in x, y (z = 0). uv_box = (x0, y0, w, h) maps UVs over that box."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    vs = [bm.verts.new((x, y, 0)) for x, y in pts]
    bm.faces.new(vs)
    if uv_box:
        uvl = bm.loops.layers.uv.new("UVMap")
        x0, y0, w, h = uv_box
        for f in bm.faces:
            for l in f.loops:
                l[uvl].uv = ((l.vert.co.x - x0) / w, (l.vert.co.y - y0) / h)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    if mat:
        me.materials.append(mat)
    return link(ob)


def cone(name, r1, r2, depth, mat=None, bevel=0.0, seg=96, cap_top=True, cap_bottom=True, solidify=0.0):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=seg, radius1=r1, radius2=r2, depth=depth)
    if not cap_top or not cap_bottom:
        kill = []
        for f in bm.faces:
            if len(f.verts) == seg:
                z = f.calc_center_median().z
                if (z > 0 and not cap_top) or (z < 0 and not cap_bottom):
                    kill.append(f)
        bmesh.ops.delete(bm, geom=kill, context="FACES_ONLY")
    bmesh.ops.translate(bm, vec=(0, 0, depth / 2), verts=bm.verts)  # base at z = 0
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    if mat:
        me.materials.append(mat)
    link(ob)
    if solidify:
        s = ob.modifiers.new("solid", "SOLIDIFY")
        s.thickness = solidify
        s.offset = -1
    return finish(ob, bevel, 4)


def place(ob, loc=(0, 0, 0), rot=(0, 0, 0)):
    ob.location = loc
    ob.rotation_euler = tuple(math.radians(a) for a in rot)
    return ob


def empty(name, loc=(0, 0, 0), rot=(0, 0, 0)):
    e = bpy.data.objects.new(name, None)
    link(e)
    return place(e, loc, rot)


# ----------------------------------------------------------------------------- materials

def mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    return m, m.node_tree.nodes, m.node_tree.links, m.node_tree.nodes["Principled BSDF"]


def setp(bsdf, **kw):
    names = {"color": "Base Color", "metal": "Metallic", "rough": "Roughness", "ior": "IOR", "coat": "Coat Weight",
             "coat_rough": "Coat Roughness", "sheen": "Sheen Weight", "sheen_rough": "Sheen Roughness",
             "sheen_tint": "Sheen Tint", "spec": "Specular IOR Level", "aniso": "Anisotropic",
             "emit": "Emission Color", "emit_k": "Emission Strength", "sss": "Subsurface Weight"}
    for k, v in kw.items():
        inp = bsdf.inputs[names[k]]
        if isinstance(v, (tuple, list)) and len(v) == 3:
            v = (*v, 1.0)
        inp.default_value = v


def solid(name, color, rough, metal=0.0, **kw):
    m, n, l, b = mat(name)
    setp(b, color=color, rough=rough, metal=metal, **kw)
    return m


def textured(name, folder, scale, tint=(1, 1, 1), rough_mul=1.0, rough_add=0.0, bump=1.0, coat=0.0, coat_rough=0.1,
             value=1.0, sat=1.0, hue=0.5, coords="Object", flat=0.0):
    """Poly Haven texture set with box projection in object space; scale = metres per tile."""
    m, n, l, b = mat(name)
    tc = n.new("ShaderNodeTexCoord")
    mp = n.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1 / scale, 1 / scale, 1 / scale)
    l.new(tc.outputs[coords], mp.inputs["Vector"])
    d = os.path.join(ASSETS, folder)

    def tex(suffix, noncolor):
        path = [f for f in os.listdir(d) if f"_{suffix}_" in f]
        if not path:
            return None
        t = n.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(os.path.join(d, path[0]), check_existing=True)
        if noncolor:
            t.image.colorspace_settings.name = "Non-Color"
        t.projection = "BOX"
        t.projection_blend = 0.25
        l.new(mp.outputs["Vector"], t.inputs["Vector"])
        return t

    diff = tex("diff", False)
    hsv = n.new("ShaderNodeHueSaturation")
    hsv.inputs["Hue"].default_value = hue
    hsv.inputs["Saturation"].default_value = sat
    hsv.inputs["Value"].default_value = value
    l.new(diff.outputs["Color"], hsv.inputs["Color"])
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    ins = {i.identifier: i for i in mix.inputs}
    src = hsv.outputs["Color"]
    if flat > 0:                                         # pull the pattern toward mid grey: lower contrast
        fm = n.new("ShaderNodeMix")
        fm.data_type = "RGBA"
        fi = {i.identifier: i for i in fm.inputs}
        fi["Factor_Float"].default_value = flat
        l.new(src, fi["A_Color"])
        fi["B_Color"].default_value = (0.42 * value, 0.42 * value, 0.42 * value, 1)
        src = next(o for o in fm.outputs if o.identifier == "Result_Color")
    l.new(src, ins["A_Color"])
    ins["B_Color"].default_value = (*tint, 1)
    l.new(next(o for o in mix.outputs if o.identifier == "Result_Color"), b.inputs["Base Color"])
    r = tex("rough", True)
    if r:
        mr = n.new("ShaderNodeMath")
        mr.operation = "MULTIPLY_ADD"
        mr.inputs[1].default_value = rough_mul
        mr.inputs[2].default_value = rough_add
        l.new(r.outputs["Color"], mr.inputs[0])
        l.new(mr.outputs[0], b.inputs["Roughness"])
    nm = tex("nor_gl", True)
    if nm and bump > 0:
        nmap = n.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = bump
        l.new(nm.outputs["Color"], nmap.inputs["Color"])
        l.new(nmap.outputs["Normal"], b.inputs["Normal"])
    setp(b, coat=coat, coat_rough=coat_rough)
    return m


def wood(name, folder, scale, ramp, rough=0.48, coat=0.12, coat_rough=0.30, bump=0.45, rot_z=0.0):
    """Finished wood: the veneer scan supplies figure and pores; the colour comes from a ramp over its
    luminance, as oil darkens and warms raw wood."""
    m, n, l, b = mat(name)
    tc = n.new("ShaderNodeTexCoord")
    mp = n.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (1 / scale, 1 / scale, 1 / scale)
    mp.inputs["Rotation"].default_value = (0, 0, math.radians(rot_z))
    l.new(tc.outputs["Object"], mp.inputs["Vector"])
    d = os.path.join(ASSETS, folder)

    def tex(suffix, noncolor):
        f = next(f for f in os.listdir(d) if f"_{suffix}_" in f)
        t = n.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(os.path.join(d, f), check_existing=True)
        if noncolor:
            t.image.colorspace_settings.name = "Non-Color"
        t.projection = "BOX"
        t.projection_blend = 0.3
        l.new(mp.outputs["Vector"], t.inputs["Vector"])
        return t

    diff = tex("diff", False)
    bw = n.new("ShaderNodeRGBToBW")
    l.new(diff.outputs["Color"], bw.inputs["Color"])
    rp = n.new("ShaderNodeValToRGB")
    els = rp.color_ramp.elements
    for _ in range(len(ramp) - 2):
        els.new(0.5)
    for e, (pos, col) in zip(els, ramp):
        e.position = pos
        e.color = (*col, 1)
    l.new(bw.outputs["Val"], rp.inputs["Fac"])
    l.new(rp.outputs["Color"], b.inputs["Base Color"])
    nm = tex("nor_gl", True)
    nmap = n.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = bump
    l.new(nm.outputs["Color"], nmap.inputs["Color"])
    l.new(nmap.outputs["Normal"], b.inputs["Normal"])
    setp(b, rough=rough, coat=coat, coat_rough=coat_rough, spec=0.30)
    return m


def felt():
    m, n, l, b = mat("felt")
    tc = n.new("ShaderNodeTexCoord")
    big = n.new("ShaderNodeTexNoise")
    big.inputs["Scale"].default_value = 14.0
    big.inputs["Detail"].default_value = 6.0
    big.inputs["Roughness"].default_value = 0.6
    l.new(tc.outputs["Object"], big.inputs["Vector"])
    fine = n.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = 900.0
    fine.inputs["Detail"].default_value = 4.0
    fine.inputs["Roughness"].default_value = 0.7
    l.new(tc.outputs["Object"], fine.inputs["Vector"])
    fleck = n.new("ShaderNodeTexNoise")
    fleck.inputs["Scale"].default_value = 260.0
    fleck.inputs["Detail"].default_value = 2.0
    l.new(tc.outputs["Object"], fleck.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.40
    ramp.color_ramp.elements[0].color = (0.040, 0.036, 0.031, 1)
    ramp.color_ramp.elements[1].position = 0.75
    ramp.color_ramp.elements[1].color = (0.090, 0.082, 0.072, 1)
    add = n.new("ShaderNodeMath")
    add.operation = "MULTIPLY_ADD"
    add.inputs[1].default_value = 0.35
    l.new(fleck.outputs["Fac"], add.inputs[0])
    l.new(big.outputs["Fac"], add.inputs[2])
    l.new(add.outputs[0], ramp.inputs["Fac"])
    l.new(ramp.outputs["Color"], b.inputs["Base Color"])
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.25
    bump.inputs["Distance"].default_value = 0.0004
    l.new(fine.outputs["Fac"], bump.inputs["Height"])
    l.new(bump.outputs["Normal"], b.inputs["Normal"])
    setp(b, rough=0.95, sheen=0.0, spec=0.04)
    return m


def desk_top():
    m, n, l, b = mat("desk_top")
    tc = n.new("ShaderNodeTexCoord")
    nz = n.new("ShaderNodeTexNoise")
    nz.inputs["Scale"].default_value = 3.0
    nz.inputs["Detail"].default_value = 3.0
    l.new(tc.outputs["Object"], nz.inputs["Vector"])
    mr = n.new("ShaderNodeMapRange")
    mr.inputs["To Min"].default_value = 0.05
    mr.inputs["To Max"].default_value = 0.12
    l.new(nz.outputs["Fac"], mr.inputs["Value"])
    l.new(mr.outputs["Result"], b.inputs["Coat Roughness"])
    setp(b, color=(0.30, 0.255, 0.205), rough=0.45, coat=1.0, spec=0.4)
    b.inputs["Coat IOR"].default_value = 1.6
    return m


def screen_mat(name, aov):
    """Black glass that writes its UV into an AOV and can emit (for the spill renders)."""
    m, n, l, b = mat(name)
    setp(b, color=(0.0, 0.0, 0.0), rough=0.10, ior=1.52, spec=0.03)
    tc = n.new("ShaderNodeTexCoord")
    sep = n.new("ShaderNodeSeparateXYZ")
    l.new(tc.outputs["UV"], sep.inputs["Vector"])
    comb = n.new("ShaderNodeCombineXYZ")
    l.new(sep.outputs["X"], comb.inputs["X"])
    l.new(sep.outputs["Y"], comb.inputs["Y"])
    comb.inputs["Z"].default_value = 1.0
    out = n.new("ShaderNodeOutputAOV")
    out.aov_name = aov
    l.new(comb.outputs["Vector"], out.inputs["Color"])
    b.inputs["Emission Color"].default_value = (1, 1, 1, 1)
    lp = n.new("ShaderNodeLightPath")
    inv = n.new("ShaderNodeMath")
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1.0
    l.new(lp.outputs["Is Camera Ray"], inv.inputs[1])
    k = n.new("ShaderNodeValue")
    k.name = "spill_k"
    k.outputs[0].default_value = 0.0
    mul = n.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    l.new(inv.outputs[0], mul.inputs[0])
    l.new(k.outputs[0], mul.inputs[1])
    l.new(mul.outputs[0], b.inputs["Emission Strength"])
    return m


def screen_truth(which, path, k):
    """Ground truth: the recording frame shown by the screen itself (for checking the composite)."""
    m = bpy.data.materials["screen_" + which]
    n, l = m.node_tree.nodes, m.node_tree.links
    b = n["Principled BSDF"]
    t = n.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(path)
    t.extension = "EXTEND"
    tc = n.new("ShaderNodeTexCoord")
    l.new(tc.outputs["UV"], t.inputs["Vector"])
    l.new(t.outputs["Color"], b.inputs["Emission Color"])
    for link_ in list(b.inputs["Emission Strength"].links):
        l.remove(link_)
    b.inputs["Emission Strength"].default_value = k


# ----------------------------------------------------------------------------- props

def logo_outlines():
    src = open(os.path.join(REPO, "core/crates/engine/src/logo.rs")).read()
    body = src[src.index("OUTLINES"):]
    outs = []
    for chunk in re.findall(r"&\[(\[.*?\])\]", body, re.S):
        pts = [(float(a), float(b)) for a, b in re.findall(r"\[(-?[\d.]+),\s*(-?[\d.]+)\]", chunk)]
        if len(pts) > 10:
            outs.append(pts)
    return outs[:2]


def build(o):
    sc = bpy.context.scene
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)

    M = {
        "alu": solid("aluminium", (0.66, 0.66, 0.67), 0.30, 1.0),
        "alu_plate": solid("aluminium_plate", (0.70, 0.70, 0.71), 0.36, 1.0),
        "alu_dark": solid("aluminium_foot", (0.60, 0.60, 0.61), 0.17, 1.0),
        "alu_stand": solid("aluminium_stand", (0.062, 0.061, 0.059), 0.45, 1.0),
        "alu_mac": solid("aluminium_mac", (0.078, 0.075, 0.071), 0.40, 1.0),
        "alu_foot": solid("aluminium_foot_top", (0.24, 0.235, 0.23), 0.50, 1.0),
        "mirror": solid("logo_mirror", (0.016, 0.016, 0.018), 0.30, 1.0),
        "phone_back": solid("phone_back", (0.30, 0.29, 0.27), 0.55, 0.0, spec=0.3),
        "glass": solid("black_glass", (0.0, 0.0, 0.0), 0.06, 0.0, ior=1.52, spec=0.25),
        "kb_body": solid("kb_body", (0.03, 0.03, 0.033), 0.45, 1.0),
        "kb_key": solid("kb_key", (0.012, 0.012, 0.013), 0.55, 0.0, spec=0.25),
        "kb_legend": solid("kb_legend", (0.42, 0.42, 0.43), 0.5, 0.0, spec=0.3),
        "kb_touch": solid("kb_touch", (0.10, 0.10, 0.105), 0.25, 1.0),
        "mouse": solid("mouse", (0.022, 0.021, 0.021), 0.45, 0.0, spec=0.3),
        "mouse_rub": solid("mouse_rubber", (0.022, 0.022, 0.022), 0.8, 0.0, spec=0.3),
        "mouse_base": solid("mouse_base", (0.010, 0.0095, 0.009), 0.50, 0.0, spec=0.3),
        "mouse_trim": solid("mouse_trim", (0.20, 0.19, 0.175), 0.38, 1.0),
        "mouse_knurl": knurl_material(),
        "mouse_btn": solid("mouse_btn", (0.006, 0.006, 0.006), 0.5, 0.0, spec=0.3),
        "mouse_led": solid("mouse_led", (0.0, 0.0, 0.0), 0.3, 0.0, emit=(0.25, 1.0, 0.35), emit_k=6.0),
        "phone_frame": solid("phone_frame", (0.86, 0.86, 0.87), 0.18, 1.0),
        "white_plastic": solid("white_plastic", (0.86, 0.86, 0.84), 0.22, 0.0, coat=0.6, coat_rough=0.08),
        "cable": solid("cable", (0.008, 0.008, 0.008), 0.62, 0.0, spec=0.25),
        "lamp_shade": solid("lamp_shade", (0.018, 0.018, 0.018), 0.45, 0.0, spec=0.5),
        "lamp_inner": solid("lamp_inner", (0.9, 0.88, 0.84), 0.6),
        "bronze": solid("bronze", (0.42, 0.33, 0.24), 0.32, 1.0),
        "champagne": solid("champagne", (0.78, 0.72, 0.62), 0.28, 1.0),
        "felt": felt(),
        "soil": solid("soil", (0.045, 0.032, 0.024), 0.95),
        "desk": desk_top(),
        "wall": textured("wall", "beige_wall_001", 2.0, tint=(1.0, 0.88, 0.84), value=1.15, sat=0.55, bump=0.6,
                         rough_add=0.15),
        "stone": textured("stone", "marble_rock_01", 1.1, tint=(0.95, 0.78, 0.62), value=0.15, sat=0.5, bump=0.10,
                          flat=0.45,
                          rough_add=0.1),
        "concrete": textured("concrete", "concrete_wall_008", 0.30, tint=(0.95, 0.86, 0.72), value=0.075, sat=0.4,
                             bump=1.3),
        "walnut": wood("walnut", "black_walnut_veneer_02", 0.40, WALNUT, rot_z=90.0),
        "walnut_stand": wood("walnut_stand", "black_walnut_veneer_02", 0.40, WALNUT),
        "screen_disp": screen_mat("screen_disp", "uv_disp"),
        "screen_phone": screen_mat("screen_phone", "uv_phone"),
    }
    lamp_emit = bpy.data.materials.new("lamp_emit")
    lamp_emit.use_nodes = True
    em = lamp_emit.node_tree.nodes.new("ShaderNodeEmission")
    em.inputs["Color"].default_value = (1.0, 0.78, 0.55, 1)
    em.inputs["Strength"].default_value = 20.0
    lamp_emit.node_tree.links.new(em.outputs[0], lamp_emit.node_tree.nodes["Material Output"].inputs["Surface"])
    M["lamp_emit"] = lamp_emit

    # Room: back wall, floor, and a side wall on the right with the desk against the back wall.
    wall = plane("wall", rrect(8.0, 4.0, 0.0), M["wall"])
    place(wall, (0, WALL_Y, 2.0), (90, 0, 0))
    floor = plane("floor", rrect(8.0, 8.0, 0.0), solid("floor", (0.10, 0.075, 0.06), 0.5))
    place(floor, (0, -3.6, 0))
    side = plane("side_wall", rrect(8.0, 4.0, 0.0), M["wall"])
    place(side, (1.75, -3.6, 2.0), (90, 0, 90))

    # Desk: thick top over a stone plinth.
    top = prism("desk_top", rrect(DESK_W, 0.92, 0.004), 0.03, M["desk"], bevel=0.003)
    place(top, (DESK_X, -0.06, DESK_Z - 0.015))
    plinth = prism("desk_plinth", rrect(DESK_W - 0.04, 0.905, 0.002), DESK_Z - 0.03, M["stone"], bevel=0.004)
    place(plinth, (DESK_X, -0.0525, (DESK_Z - 0.03) / 2))

    # Felt mat.
    matt = prism("desk_mat", rrect(1.0, 0.36, 0.018), 0.003, M["felt"], bevel=0.0012, seg=3)
    place(matt, (0.05, -0.15, DESK_Z + 0.0015))
    mat_top = DESK_Z + 0.003

    studio_display(M)
    macbook(M)
    phone(M)
    keyboard(M, mat_top)
    mouse(M, mat_top)
    plant(M)
    airpods_dish(M)
    lamp(M)
    cables(M)
    lights(M)
    return M


def studio_display(M):
    W, H, D = 623 * MM, 362 * MM, 31 * MM
    cz = DESK_Z + 116 * MM + H / 2
    front = 0.1995
    root = empty("display", (0.0, front + D / 2, cz))
    body = prism("display_body", rrect(W, H, 5.5 * MM), D, M["alu"], bevel=1.2 * MM, seg=5)
    body.rotation_euler = (math.radians(90), 0, 0)
    body.parent = root
    glass = plane("display_glass", rrect(W - 2.0 * MM, H - 2.0 * MM, 4.8 * MM), M["glass"])
    glass.parent = root
    glass.location = (0, -D / 2 - 0.15 * MM, 0)
    glass.rotation_euler = (math.radians(90), 0, 0)
    SW, SH = 596.7 * MM, 335.6 * MM
    scr = plane("display_screen", rrect(SW, SH, 0.6 * MM), M["screen_disp"], uv_box=(-SW / 2, -SH / 2, SW, SH))
    scr.parent = root
    scr.location = (0, -D / 2 - 0.3 * MM, 0)
    scr.rotation_euler = (math.radians(90), 0, 0)
    # Rear hinge boss and the tilt stand: a foot plate in front, an arm leaning back to the hinge.
    boss = prism("display_hinge", rrect(130 * MM, 60 * MM, 8 * MM), 22 * MM, M["alu"], bevel=3 * MM)
    boss.parent = root
    boss.location = (0, D / 2 + 10 * MM, -20 * MM)
    boss.rotation_euler = (math.radians(90), 0, 0)
    foot = prism("display_foot", rrect(152 * MM, 160 * MM, 7 * MM), 6 * MM, M["alu_foot"], bevel=1.5 * MM)
    place(foot, (0, 0.165, DESK_Z + 3 * MM))
    y0, z0 = 0.228, DESK_Z + 5 * MM
    y1, z1 = front + D + 18 * MM, cz - 20 * MM
    arm_len = math.hypot(y1 - y0, z1 - z0)
    arm = prism("display_arm", rrect(146 * MM, arm_len, 4 * MM), 13 * MM, M["alu_stand"], bevel=2 * MM)
    ang = math.atan2(y1 - y0, z1 - z0)
    place(arm, (0, (y0 + y1) / 2, (z0 + z1) / 2), (90 - math.degrees(ang), 0, 0))
    scr["screen"] = "disp"


def macbook(M):
    W, H, T = 312.6 * MM, 221.2 * MM, 15.5 * MM
    cx, cy = 0.505, 0.31
    base_z = DESK_Z + 4 * MM + 9 * MM
    body = prism("mac_body", rrect(W, H, 9 * MM), T, M["alu_mac"], bevel=3.2 * MM, seg=6)
    place(body, (cx, cy, base_z + H / 2), (90, 0, 0))
    # Logo on the lid (the side facing the camera), upright with the hinge down.
    outs = logo_outlines()
    s = 46 * MM
    for i, pts in enumerate(outs):
        lg = plane(f"mac_logo_{i}", [(x * s, y * s) for x, y in pts], M["mirror"])
        place(lg, (cx, cy - T / 2 - 0.08 * MM, base_z + H / 2), (90, 0, 0))
    # Walnut dock: a trapezoid block, slotted for the Mac, on an aluminium plate.
    plate = prism("dock_plate", rrect(205 * MM, 66 * MM, 7 * MM), 3.5 * MM, M["alu_plate"], bevel=1.0 * MM)
    place(plate, (cx, cy, DESK_Z + 1.75 * MM))
    wb, wt, hd = 168 * MM, 150 * MM, 58 * MM
    face = [(-wb / 2, 0.0), (wb / 2, 0.0)]
    for i in range(17):                                   # slightly convex top, high in the middle
        f = i / 16
        x = wt / 2 - f * wt
        face.append((x, hd + 2.2 * MM * (1 - (2 * f - 1) ** 2)))
    for side, yoff in (("front", -T / 2 - 9.5 * MM), ("back", T / 2 + 9.5 * MM)):
        blk = prism(f"dock_{side}", face, 18 * MM, M["walnut"], bevel=3.2 * MM, seg=6, angle=30)
        place(blk, (cx, cy + yoff, DESK_Z + 3.5 * MM), (90, 0, 0))
    # Ports: two USB-C and MagSafe on the left edge (the display cable plugs into the upper one); HDMI,
    # USB-C and SD on the right.
    for i, (w, h, zz) in enumerate([(8.4, 3.0, 100), (8.4, 3.0, 78), (11.5, 2.4, 52)]):
        port = prism(f"mac_port_l{i}", rrect(w * MM, h * MM, h / 2 * MM), 2 * MM, M["cable"])
        place(port, (cx - W / 2 + 0.25 * MM, cy, base_z + zz * MM), (0, 90, 0))
    for i, (w, h, zz) in enumerate([(14.0, 4.5, 150), (8.4, 3.0, 125), (24.0, 1.8, 95)]):
        port = prism(f"mac_port_r{i}", rrect(w * MM, h * MM, min(h / 2, 1.0) * MM), 2 * MM, M["cable"])
        place(port, (cx + W / 2 - 0.25 * MM, cy, base_z + zz * MM), (0, 90, 0))


def fillet_path(pts, radii, n=12):
    """A polyline with each interior corner replaced by a tangent arc of the given radius."""
    out = [Vector(pts[0])]
    for i in range(1, len(pts) - 1):
        a, b, c = Vector(pts[i - 1]), Vector(pts[i]), Vector(pts[i + 1])
        d1, d2 = (b - a).normalized(), (c - b).normalized()
        turn = math.acos(max(-1.0, min(1.0, d1.dot(d2))))
        r = radii[i - 1]
        if turn < 1e-4 or r <= 0:
            out.append(b)
            continue
        k = r * math.tan(turn / 2)
        p1, p2 = b - d1 * k, b + d2 * k
        cross = d1.x * d2.y - d1.y * d2.x
        nrm = Vector((-d1.y, d1.x)) if cross > 0 else Vector((d1.y, -d1.x))
        ctr = p1 + nrm * r
        a0 = math.atan2(p1.y - ctr.y, p1.x - ctr.x)
        a1 = math.atan2(p2.y - ctr.y, p2.x - ctr.x)
        da = (a1 - a0 + math.pi) % (2 * math.pi) - math.pi
        for j in range(n + 1):
            t = a0 + da * j / n
            out.append(Vector((ctr.x + r * math.cos(t), ctr.y + r * math.sin(t))))
    out.append(Vector(pts[-1]))
    return out


def sheet_profile(path, t):
    """Outline of a bent sheet of thickness t along a centreline (2D)."""
    left, right = [], []
    for i, p in enumerate(path):
        a = path[max(i - 1, 0)]
        b = path[min(i + 1, len(path) - 1)]
        d = (b - a).normalized()
        nrm = Vector((-d.y, d.x))
        left.append(p + nrm * (t / 2))
        right.append(p - nrm * (t / 2))
    return [(v.x, v.y) for v in left + right[::-1]]


def phone(M):
    W, H, T = 78.0 * MM, 163.4 * MM, 8.75 * MM
    stand = empty("phone_stand", (0.565, 0.14, DESK_Z), (0, 0, -10))
    # Stand profile in (y back, z up), millimetres: lip, base, fold, ramp rising forward.
    t_sheet = 8.0
    ramp_end = Vector((22.0, 48.0))
    path = fillet_path([(-12.0, 13.0), (-12.0, 4.0), (62.0, 4.0), tuple(ramp_end)], [6.0, 7.0])
    prof = [(y * MM, z * MM) for y, z in sheet_profile(path, t_sheet)]
    st = prism("stand_sheet", prof, 66 * MM, M["walnut_stand"], bevel=1.6 * MM, seg=4, angle=50)
    st.parent = stand
    st.rotation_euler = (math.radians(90), 0, math.radians(90))
    # Solve the lean: the phone's bottom edge on the base behind the lip, its back on the ramp's tip.
    d = (ramp_end - Vector((62.0, 4.0))).normalized()
    tip = ramp_end - Vector((abs(d.y), abs(d.x))) * (t_sheet / 2)
    base_top, lip_in = 8.0, -8.0
    th = math.radians(18)
    for _ in range(20):
        yb = lip_in + T / MM * math.cos(th)
        th = math.atan2(tip.x - yb, tip.y - base_top)
    yb = lip_in + T / MM * math.cos(th)
    up = Vector((math.sin(th), math.cos(th)))
    bottom_mid = Vector((yb - T / MM * math.cos(th) / 2, base_top + T / MM * math.sin(th) / 2))
    centre = bottom_mid + up * (H / MM / 2)
    tilt = math.degrees(th)
    # Phone frame: local +y up the phone, local +z out of the screen (toward the camera).
    ph = empty("phone", (0, 0, 0), (90 - tilt, 0, 0))
    ph.parent = stand
    ph.location = (0, centre.x * MM, centre.y * MM)
    body = prism("phone_body", rrect(W, H, 12.4 * MM), T, M["phone_frame"], bevel=2.6 * MM, seg=8)
    body.parent = ph
    back = plane("phone_back", rrect(W - 1.6 * MM, H - 1.6 * MM, 11.6 * MM), M["phone_back"])
    back.parent = ph
    back.location = (0, 0, -T / 2 - 0.15 * MM)
    back.rotation_euler = (0, math.radians(180), 0)
    glass = plane("phone_glass", rrect(W - 1.0 * MM, H - 1.0 * MM, 11.9 * MM), M["glass"])
    glass.parent = ph
    glass.location = (0, 0, T / 2 + 0.15 * MM)
    SW, SH = 72.9 * MM, 158.4 * MM
    scr = plane("phone_screen", rrect(SW, SH, 10.0 * MM), M["screen_phone"], uv_box=(-SW / 2, -SH / 2, SW, SH))
    scr.parent = ph
    scr.location = (0, 0, T / 2 + 0.3 * MM)
    isl = plane("phone_island", rrect(20.7 * MM, 6.1 * MM, 3.05 * MM), M["glass"])
    isl.parent = ph
    isl.location = (0, SH / 2 - 5.4 * MM, T / 2 + 0.45 * MM)


FONT_PATH = "/System/Library/Fonts/SFNS.ttf"


def text(name, body, size, mat, align_x="CENTER", align_y="CENTER"):
    cu = bpy.data.curves.new(name, "FONT")
    cu.body = body
    if FONT_PATH not in TEXT_FONTS:
        TEXT_FONTS[FONT_PATH] = bpy.data.fonts.load(FONT_PATH)
    cu.font = TEXT_FONTS[FONT_PATH]
    cu.size = size
    cu.align_x = align_x
    cu.align_y = align_y
    cu.fill_mode = "BOTH"
    cu.resolution_u = 4
    cu.materials.append(mat)
    ob = bpy.data.objects.new(name, cu)
    return link(ob)


TEXT_FONTS = {}

# US layout, Magic Keyboard with Touch ID. Each key: (width in units, legend). Legend kinds:
# "Q" one centred letter; ("!", "1") shifted pair; ("bl"/"br", word) small word in a bottom corner;
# ("mod", symbol, word, side) modifier; ("f", label) function row; "touch" Touch ID; ("a", glyph) arrow.
KB_ROWS = [
    (0.56, [(1.5, ("f", "esc", "bl"))] + [(1.0, ("f", f"F{i}", "c")) for i in range(1, 13)] + [(1.0, "touch")]),
    (1.0, [(1.0, ("~", "`"))] + [(1.0, (a, b)) for a, b in zip("!@#$%^&*()", "1234567890")]
     + [(1.0, ("_", "-")), (1.0, ("+", "=")), (1.5, ("br", "delete"))]),
    (1.0, [(1.5, ("bl", "tab"))] + [(1.0, c) for c in "QWERTYUIOP"]
     + [(1.0, ("{", "[")), (1.0, ("}", "]")), (1.0, ("|", "\\"))]),
    (1.0, [(1.75, ("bl", "caps lock"))] + [(1.0, c) for c in "ASDFGHJKL"]
     + [(1.0, (":", ";")), (1.0, ('"', "'")), (1.75, ("br", "return"))]),
    (1.0, [(2.25, ("bl", "shift"))] + [(1.0, c) for c in "ZXCVBNM"]
     + [(1.0, ("<", ",")), (1.0, (">", ".")), (1.0, ("?", "/")), (2.25, ("br", "shift"))]),
    (1.0, [(1.0, ("mod", "fn", "", "l")), (1.0, ("mod", "\u2303", "control", "l")),
           (1.0, ("mod", "\u2325", "option", "l")), (1.25, ("mod", "\u2318", "command", "l")),
           (5.0, None), (1.25, ("mod", "\u2318", "command", "r")), (1.0, ("mod", "\u2325", "option", "r")),
           (3.0, "arrows")]),
]


def keyboard(M, z):
    W, D = 278.9 * MM, 114.9 * MM
    front_t, back_t = 4.1 * MM, 10.9 * MM
    slope = math.atan((back_t - front_t) / D)
    root = empty("keyboard", (-0.03, -0.14, z), (0, 0, 0))

    def top(x, y):
        return front_t + (back_t - front_t) * (y + D / 2) / D

    body = prism("kb_body", rrect(W, D, 9 * MM), 1.0, M["kb_body"], bevel=1.6 * MM, seg=5, z0=0.0, top=top)
    body.parent = root
    u = 18.62 * MM
    cap = 0.865
    key_t = 1.3 * MM
    keys = []                                            # (x, y, w, h, legend)
    yb = sum(r[0] for r in KB_ROWS) * u / 2
    for rh, row in KB_ROWS:
        x = -14.5 * u / 2
        yc = yb - rh * u / 2
        for w, leg in row:
            if leg == "arrows":
                for i, g in enumerate(("\u25C0", None, "\u25B6")):
                    kx = x + (i + 0.5) * u
                    if g is None:
                        keys.append((kx, yc + u / 4, 1.0, 0.5, ("a", "\u25B2")))
                        keys.append((kx, yc - u / 4, 1.0, 0.5, ("a", "\u25BC")))
                    else:
                        keys.append((kx, yc - u / 4, 1.0, 0.5, ("a", g)))
            else:
                keys.append((x + w * u / 2, yc, w, rh, leg))
            x += w * u
        yb -= rh * u
    lm = M["kb_legend"]
    for i, (kx, ky, w, h, leg) in enumerate(keys):
        kw, kh = w * u - (1 - cap) * u, h * u - (1 - cap) * u
        k = prism(f"kb_key_{i}", rrect(kw, kh, 2.2 * MM), key_t, M["kb_key"], bevel=0.45 * MM, seg=3, z0=0.0)
        k.parent = root
        k.location = (kx, ky - 1.5 * MM, top(kx, ky - 1.5 * MM) - 0.35 * MM)
        k.rotation_euler = (slope, 0, 0)
        lz = key_t + 0.02 * MM
        pad = 1.9 * MM

        def put(body, size, dx, dy, ax="CENTER", ay="CENTER"):
            t = text(f"kb_leg_{i}_{len(body)}_{dx:.4f}", body, size, lm, ax, ay)
            t.parent = k
            t.location = (dx, dy, lz)

        if leg is None:
            continue
        if leg == "touch":
            ring = prism(f"kb_touch_{i}", circle(5.9 * MM, 64), 0.05 * MM, M["kb_touch"], z0=key_t + 0.005 * MM)
            ring.parent = k
            inner = prism(f"kb_touch_in_{i}", circle(5.4 * MM, 64), 0.05 * MM, M["kb_key"], z0=key_t + 0.02 * MM)
            inner.parent = k
        elif isinstance(leg, str):
            put(leg, 4.3 * MM, 0, -0.1 * MM)
        elif leg[0] == "f":
            _, lab, where = leg
            if where == "bl":
                put(lab, 2.4 * MM, -kw / 2 + pad, -kh / 2 + 1.3 * MM, "LEFT", "BOTTOM")
            else:
                put(lab, 2.2 * MM, 0, 0)
        elif leg[0] in ("bl", "br"):
            right = leg[0] == "br"
            put(leg[1], 2.5 * MM, (kw / 2 - pad) if right else (-kw / 2 + pad), -kh / 2 + pad,
                "RIGHT" if right else "LEFT", "BOTTOM")
        elif leg[0] == "mod":
            _, sym, word, side = leg
            if word:
                put(sym, 3.0 * MM, (kw / 2 - pad) if side == "l" else (-kw / 2 + pad), kh / 2 - pad,
                    "RIGHT" if side == "l" else "LEFT", "TOP")
                put(word, 2.3 * MM, (-kw / 2 + pad) if side == "l" else (kw / 2 - pad), -kh / 2 + pad,
                    "LEFT" if side == "l" else "RIGHT", "BOTTOM")
            else:
                put(sym, 2.5 * MM, kw / 2 - pad, kh / 2 - pad, "RIGHT", "TOP")
        elif leg[0] == "a":
            put(leg[1], 2.0 * MM, 0, 0)
        else:
            put(leg[0], 3.2 * MM, 0, 2.9 * MM)
            put(leg[1], 3.2 * MM, 0, -2.9 * MM)


def loft(name, rings, mat):
    """Closed surface through rings of points (lists of equal length), capped at both ends."""
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    vr = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(rings[0])
    for a, b in zip(vr, vr[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    for ring, flip in ((vr[0], True), (vr[-1], False)):
        c = bm.verts.new(sum((v.co for v in ring), Vector()) / n)
        for i in range(n):
            f = (ring[(i + 1) % n], ring[i], c) if flip else (ring[i], ring[(i + 1) % n], c)
            bm.faces.new(f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    me.materials.append(mat)
    link(ob)
    return ob


class Expr:
    """Tiny builder for shader math: Expr(tree)(op, a, b) -> socket, a/b sockets or floats."""

    def __init__(self, n, l):
        self.n, self.l = n, l

    def __call__(self, op, a, b=None, c=None):
        m = self.n.new("ShaderNodeMath")
        m.operation = op
        for i, v in enumerate((a, b, c)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                m.inputs[i].default_value = v
            else:
                self.l.new(v, m.inputs[i])
        return m.outputs[0]

    def band(self, v, centre, half):
        """1 within half of centre along v, fading to 0 over 0.15 mm."""
        d = self("ABSOLUTE", self("SUBTRACT", v, centre))
        return self("SUBTRACT", 1.0, self("MINIMUM", 1.0, self("DIVIDE", self("MAXIMUM", self("SUBTRACT", d, half), 0.0),
                                                                     0.00015)))


def mouse_material(wheel_xy, seam_y):
    """Graphite soft-touch shell: button split lines and wheel slot cut in, flowing ribs where the mesh's
    "rib" attribute says so (thumb wall and the back-left wrap)."""
    m, n, l, b = mat("mouse_shell")
    e = Expr(n, l)
    tc = n.new("ShaderNodeTexCoord")
    sep = n.new("ShaderNodeSeparateXYZ")
    l.new(tc.outputs["Object"], sep.inputs["Vector"])
    x, y, z = sep.outputs["X"], sep.outputs["Y"], sep.outputs["Z"]
    wx, wy = wheel_xy
    above = e("GREATER_THAN", z, 0.024)
    front = e("GREATER_THAN", y, seam_y)
    split = e("MAXIMUM", e.band(x, wx - 0.0075, 0.00022), e.band(x, wx + 0.0075, 0.00022))
    split = e("MULTIPLY", split, front)
    back_line = e("MULTIPLY", e.band(y, seam_y, 0.00022), e("LESS_THAN", e("ABSOLUTE", e("SUBTRACT", x, wx)), 0.0075))
    seams = e("MULTIPLY", e("MAXIMUM", split, back_line), above)
    slot = e("MULTIPLY", e("MULTIPLY", e("LESS_THAN", e("ABSOLUTE", e("SUBTRACT", x, wx)), 0.0048),
                                       e("LESS_THAN", e("ABSOLUTE", e("SUBTRACT", y, wy)), 0.0090)), above)
    at = n.new("ShaderNodeAttribute")
    at.attribute_name = "rib"
    # Ribs: diagonal flutes that fan a little toward the front, soft-edged by the attribute.
    q = e("ADD", e("ADD", e("MULTIPLY", y, 0.55), e("MULTIPLY", z, -1.0)), e("MULTIPLY", x, -0.6))
    q = e("ADD", q, e("MULTIPLY", e("MULTIPLY", y, z), 4.0))
    ribs = e("SINE", e("MULTIPLY", q, 2 * math.pi / 0.0135))
    ribs = e("MULTIPLY", ribs, at.outputs["Fac"])
    height = e("ADD", e("MULTIPLY", ribs, 0.75), e("MULTIPLY", e("MAXIMUM", seams, slot), -1.0))
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.6
    bump.inputs["Distance"].default_value = 0.0011
    l.new(height, bump.inputs["Height"])
    l.new(bump.outputs["Normal"], b.inputs["Normal"])
    dark = e("MAXIMUM", seams, slot)
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    ins = {i.identifier: i for i in mix.inputs}
    l.new(dark, ins["Factor_Float"])
    ins["A_Color"].default_value = (0.0085, 0.008, 0.0075, 1)
    ins["B_Color"].default_value = (0.002, 0.002, 0.002, 1)
    l.new(next(o for o in mix.outputs if o.identifier == "Result_Color"), b.inputs["Base Color"])
    setp(b, rough=0.42, spec=0.32)
    return m


def knurl_material():
    """Machined wheel: fine ridges around the axis."""
    m, n, l, b = mat("mouse_knurl")
    e = Expr(n, l)
    tc = n.new("ShaderNodeTexCoord")
    gr = n.new("ShaderNodeTexGradient")
    gr.gradient_type = "RADIAL"
    l.new(tc.outputs["Object"], gr.inputs["Vector"])
    ridge = e("SINE", e("MULTIPLY", gr.outputs["Fac"], 2 * math.pi * 72))
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.6
    bump.inputs["Distance"].default_value = 0.0002
    l.new(ridge, bump.inputs["Height"])
    l.new(bump.outputs["Normal"], b.inputs["Normal"])
    setp(b, color=(0.30, 0.30, 0.31), metal=1.0, rough=0.32)
    return m


# Mouse control cage, millimetres. One row per station from back to front:
# y, right base x, thumb wall x, wing edge x, crest height, crest x, wing curl-up.
MOUSE_STATIONS = [
    (-62.0, 7.0, -6.0, -8.0, 9.0, 0.0, 0.0),
    (-58.0, 17.0, -14.0, -17.0, 18.0, -1.0, 0.0),
    (-50.0, 25.5, -20.0, -24.0, 30.0, -3.0, 0.0),
    (-38.0, 32.0, -24.0, -28.0, 41.0, -5.0, 0.0),
    (-22.0, 35.5, -25.5, -31.0, 48.0, -6.5, 0.0),
    (-6.0, 36.5, -25.0, -38.0, 51.0, -7.0, 0.5),
    (10.0, 36.0, -23.5, -45.0, 49.5, -6.5, 1.5),
    (26.0, 34.5, -22.0, -49.0, 44.0, -5.5, 3.0),
    (40.0, 32.0, -21.0, -47.0, 36.5, -4.0, 5.0),
    (50.0, 29.0, -20.0, -39.0, 29.0, -3.0, 5.0),
    (57.0, 24.0, -18.0, -26.0, 22.0, -2.0, 3.0),
    (62.0, 17.0, -13.0, -17.0, 15.0, -1.0, 0.0),
    (65.0, 7.0, -6.0, -8.0, 9.0, 0.0, 0.0),
]


def mouse_ring(y, xr, xl, xw, h, xc, curl):
    """Sixteen cage points around one station: right base, trim, dome, thumb wall, trim, wing."""
    zt0, zt1 = 5.6, 7.0                                # trim band
    top = max(h, zt1 + 1.5)
    pts = [(xr - 4.5, 0.8), (xr - 0.8, 4.6), (xr + 0.35, zt0), (xr + 0.35, zt1)]  # the base tucks under
    for deg, n_ in ((22, 2.5), (48, 2.5), (72, 2.4)):   # right flank up to the crest: a boxy quarter ellipse
        t = math.radians(deg)
        pts.append((xc + (xr + 0.2 - xc) * math.cos(t) ** (2 / n_), zt1 + (top - zt1) * math.sin(t) ** (2 / n_)))
    pts.append((xc, top))
    wall = top - zt1
    pts.append((xl + 2.0, zt1 + wall * 0.93))           # the top rolls over the thumb side
    pts.append((xl - 1.6, zt1 + wall * 0.76))           # a visor over the thumb
    pts.append((xl + 2.8, zt1 + wall * 0.36))           # thumb hollow
    pts.append((xl + 0.6, zt1 + 2.2))
    pts.append((xl - 0.6, zt1 + 0.6))                   # trim, thumb side
    pts.append((xl - 3.0, zt0 + 0.3))
    pts.append((xw, 4.3 + curl))                        # wing edge, thin
    pts.append((xw + 3.5, 0.8 + curl * 0.5))
    return [(x * MM, y * MM, z * MM) for x, z in pts]


def mouse(M, z):
    """A right-handed ergonomic mouse, about 127 x 85 x 51 mm, sculpted as a subdivision cage: dome with its
    crest toward the thumb, hollow thumb wall with flowing ribs, a wing for the thumb, a trim line round the
    base, machined wheels, a status light and two side buttons."""
    rings = [mouse_ring(*st) for st in MOUSE_STATIONS]
    K = len(rings[0])
    me = bpy.data.meshes.new("mouse")
    bm = bmesh.new()
    crease = bm.edges.layers.float.new("crease_edge")
    vr = [[bm.verts.new(p) for p in ring] for ring in rings]
    BASE, TRIM, SHELL = 0, 1, 2
    strip_mat = [BASE, BASE, TRIM] + [SHELL] * 8 + [TRIM, BASE, BASE, BASE, BASE]
    for a, b in zip(vr, vr[1:]):
        for i in range(K):
            f = bm.faces.new((a[i], a[(i + 1) % K], b[(i + 1) % K], b[i]))
            f.material_index = strip_mat[i]
    for ring, flip in ((vr[0], True), (vr[-1], False)):
        c = bm.verts.new(sum((v.co for v in ring), Vector()) / K)
        for i in range(K):
            tri = (ring[(i + 1) % K], ring[i], c) if flip else (ring[i], ring[(i + 1) % K], c)
            bm.faces.new(tri).material_index = SHELL if 3 <= i <= 10 else BASE
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    sharp = {2: 0.75, 3: 0.75, 11: 0.6, 12: 0.75, 14: 0.9, 15: 0.9, 0: 0.9, 8: 0.35, 9: 0.55}
    for ring_a, ring_b in zip(vr, vr[1:]):
        for i, w in sharp.items():
            ed = bm.edges.get((ring_a[i], ring_b[i]))
            if ed:
                ed[crease] = w
    bm.to_mesh(me)
    bm.free()
    # Rib weight per cage vertex: the thumb wall, wrapping round the back on the thumb side.
    rib = me.attributes.new("rib", "FLOAT", "POINT")
    S = len(rings)
    for si in range(S):
        back = max(0.0, 1.0 - si / 4.0)                 # 1 at the back, 0 from the fifth station on
        front = 1.0 if si <= S - 4 else max(0.0, (S - 2 - si) / 2.0)
        for i in range(K):
            w = 0.0
            if 9 <= i <= 11:
                w = 1.0
            elif i == 8:
                w = 0.25 + 0.75 * back
            elif 5 <= i <= 7:
                w = back * (1.0 if i == 7 else 0.8 if i == 6 else 0.5)
            rib.data[si * K + i].value = w * front
    for mm_ in (M["mouse_base"], M["mouse_trim"], M["mouse"]):
        me.materials.append(mm_)
    ob = bpy.data.objects.new("mouse", me)
    link(ob)
    sub = ob.modifiers.new("sub", "SUBSURF")
    sub.levels = sub.render_levels = 3
    smooth(ob, 180)

    bpy.context.view_layer.update()
    dg = bpy.context.evaluated_depsgraph_get()
    from mathutils.bvhtree import BVHTree
    tree = BVHTree.FromObject(ob, dg)

    def hit(origin, direction):
        loc, nrm, _, _ = tree.ray_cast(Vector(origin), Vector(direction).normalized())
        return loc, nrm

    # Main wheel in its slot between the split buttons; a mode button behind it.
    wx, wy = -3.5 * MM, 31 * MM
    top, _ = hit((wx, wy, 0.2), (0, 0, -1))
    wh = cone("mouse_wheel", 11.5 * MM, 11.5 * MM, 8.5 * MM, M["mouse_knurl"], bevel=0.8 * MM, seg=72)
    wh.parent = ob
    wh.location = (wx - 4.25 * MM, wy, top.z - 7.5 * MM)
    wh.rotation_euler = (0, math.radians(90), 0)
    seam_y = wy - 17 * MM
    me.materials[SHELL] = mouse_material((wx, wy), seam_y)
    p, nr = hit((wx, wy - 26 * MM, 0.2), (0, 0, -1))
    mb = prism("mouse_mode", rrect(6.5 * MM, 10 * MM, 2.0 * MM), 1.4 * MM, M["mouse_btn"], bevel=0.5 * MM, seg=3,
               z0=-0.9 * MM)
    mb.parent = ob
    mb.location = p
    mb.rotation_euler = nr.to_track_quat("Z", "Y").to_euler()

    # Thumb side: a horizontal wheel high on the wall, a status light behind it, two buttons below.
    def wall(y_mm, frac):
        h = next(st[4] for st in MOUSE_STATIONS if st[0] >= y_mm)
        return hit((-0.2, y_mm * MM, (10.0 + (h - 10.0) * frac) * MM), (1, 0, 0))

    p, nr = wall(22, 0.70)
    tw = cone("mouse_thumbwheel", 6.0 * MM, 6.0 * MM, 15 * MM, M["mouse_knurl"], bevel=0.7 * MM, seg=64)
    tw.parent = ob
    tw.location = p - nr * 3.9 * MM - Vector((0, 7.5 * MM, 0))
    tw.rotation_euler = (math.radians(-90), 0, 0)
    gap = cone("mouse_thumbwheel_gap", 6.15 * MM, 6.15 * MM, 1.0 * MM, M["mouse_btn"], seg=48)
    gap.parent = ob
    gap.location = p - nr * 3.9 * MM - Vector((0, 0.5 * MM, 0))
    gap.rotation_euler = (math.radians(-90), 0, 0)
    p, nr = wall(7, 0.72)
    led = prism("mouse_led", rrect(3.4 * MM, 1.5 * MM, 0.75 * MM), 0.4 * MM, M["mouse_led"], z0=-0.1 * MM)
    led.parent = ob
    led.location = p + nr * 0.05 * MM
    led.rotation_euler = nr.to_track_quat("Z", "Y").to_euler()
    for k, yy in enumerate((13.0, 27.5)):
        p, nr = wall(yy, 0.40)
        gb = prism(f"mouse_side_{k}", rrect(12.5 * MM, 4.4 * MM, 2.2 * MM), 1.6 * MM, M["mouse_btn"],
                   bevel=0.5 * MM, seg=3, z0=-1.0 * MM)
        gb.parent = ob
        gb.location = p
        gb.rotation_euler = nr.to_track_quat("Z", "Y").to_euler()
    # A small dot on the wing.
    p, nr = hit((-36 * MM, 18 * MM, 0.2), (0, 0, -1))
    dot = cone("mouse_dot", 1.6 * MM, 1.6 * MM, 0.3 * MM, M["mouse_btn"], seg=24)
    dot.parent = ob
    dot.location = p - nr * 0.1 * MM
    dot.rotation_euler = nr.to_track_quat("Z", "Y").to_euler()
    place(ob, (0.33, -0.125, z), (0, 0, 12))


def plant(M):
    px, py = -0.44, 0.17
    sau = cone("pot_saucer", 96 * MM, 98 * MM, 13 * MM, M["concrete"], bevel=3 * MM)
    place(sau, (px, py, DESK_Z))
    pot = cone("pot", 66 * MM, 76 * MM, 168 * MM, M["concrete"], bevel=2.5 * MM, cap_top=False, solidify=6 * MM)
    place(pot, (px, py, DESK_Z + 13 * MM))
    soil_z = DESK_Z + 13 * MM + 168 * MM - 16 * MM
    soil = cone("pot_soil", 69 * MM, 69 * MM, 4 * MM, M["soil"], bevel=0.0)
    place(soil, (px, py, soil_z - 4 * MM))
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ASSETS, "potted_plant_02", "potted_plant_02_2k.gltf"))
    new = [ob for ob in bpy.data.objects if ob not in before]
    leaves = next(ob for ob in new if ob.name.endswith("leaves"))
    for ob in new:
        if ob is not leaves and ob.type == "MESH":
            bpy.data.objects.remove(ob)
    # The scan's leaves read washed out under strong sun: deepen and saturate their colour.
    lm = leaves.data.materials[0]
    nt = lm.node_tree
    hsv = nt.nodes.new("ShaderNodeHueSaturation")
    hsv.inputs["Saturation"].default_value = 1.3
    hsv.inputs["Value"].default_value = 0.72
    nt.links.new(nt.nodes["Image Texture"].outputs["Color"], hsv.inputs["Color"])
    nt.links.new(hsv.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
    root = empty("plant_root")
    leaves.parent = root
    s = 0.36
    root.scale = (s, s, s)
    root.rotation_euler = (0, 0, math.radians(200))
    bpy.context.view_layer.update()
    ws = [leaves.matrix_world @ Vector(c) for c in leaves.bound_box]
    root.location = (px - sum(v.x for v in ws) / 8, py - sum(v.y for v in ws) / 8, soil_z - 0.012 - min(v.z for v in ws))
    bpy.context.view_layer.update()
    vines(M, leaves, (px, py, soil_z))
    window_cookie(leaves)


def leaf_parts(leaves):
    """Single leaves (blade with its stalk) split out of the plant scan, each moved so its stalk base
    sits at the origin. Returns [(mesh, direction from base to blade)]."""
    src = leaves.data
    bm = bmesh.new()
    bm.from_mesh(src)
    bm.verts.ensure_lookup_table()
    seen, comps = set(), []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, comp = [v], []
        seen.add(v.index)
        while stack:
            a = stack.pop()
            comp.append(a.index)
            for e in a.link_edges:
                b = e.other_vert(a)
                if b.index not in seen:
                    seen.add(b.index)
                    stack.append(b)
        if len(comp) >= 200:
            comps.append(set(comp))
    out = []
    for k, comp in enumerate(comps):
        pb = bm.copy()
        pb.verts.ensure_lookup_table()
        bmesh.ops.delete(pb, geom=[v for v in pb.verts if v.index not in comp], context="VERTS")
        bmesh.ops.transform(pb, matrix=leaves.matrix_basis.to_3x3().to_4x4(), verts=pb.verts)
        base = min(pb.verts, key=lambda v: v.co.z).co.copy()
        for v in pb.verts:
            v.co -= base
        cen = sum((v.co for v in pb.verts), Vector()) / len(pb.verts)
        me = bpy.data.meshes.new(f"vine_leaf_{k}")
        pb.to_mesh(me)
        pb.free()
        for m in src.materials:
            me.materials.append(m)
        out.append((me, cen.normalized()))
    bm.free()
    return out


def vines(M, leaves, soil):
    """Trailing stems over the pot's left rim, across the desk and down past its left end."""
    import random
    rnd = random.Random(7)
    parts = leaf_parts(leaves)
    stem_mat = solid("vine_stem", (0.10, 0.16, 0.05), 0.6, 0.0)
    px, py, sz = soil
    top = DESK_Z + 0.0015
    paths = [
        [(px - 0.03, py - 0.01, sz + 0.004), (px - 0.075, py - 0.025, sz + 0.012), (px - 0.10, py - 0.04, sz - 0.04),
         (px - 0.135, py - 0.06, top + 0.03), (px - 0.17, py - 0.08, top + 0.004), (DESK_LEFT + 0.012, py - 0.10, top + 0.004),
         (DESK_LEFT - 0.010, py - 0.115, top - 0.03), (DESK_LEFT - 0.016, py - 0.12, top - 0.16),
         (DESK_LEFT - 0.012, py - 0.13, top - 0.30), (DESK_LEFT - 0.020, py - 0.125, top - 0.40)],
        [(px - 0.02, py - 0.035, sz + 0.004), (px - 0.05, py - 0.08, sz + 0.015), (px - 0.07, py - 0.105, sz - 0.03),
         (px - 0.09, py - 0.13, top + 0.06), (px - 0.12, py - 0.17, top + 0.006), (DESK_LEFT + 0.010, py - 0.24, top + 0.004),
         (DESK_LEFT - 0.012, py - 0.26, top - 0.04), (DESK_LEFT - 0.018, py - 0.27, top - 0.20)],
        [(px - 0.035, py + 0.02, sz + 0.004), (px - 0.08, py + 0.03, sz + 0.02), (px - 0.11, py + 0.035, sz - 0.03),
         (px - 0.13, py + 0.04, top + 0.05), (DESK_LEFT + 0.03, py + 0.05, top + 0.005), (DESK_LEFT - 0.012, py + 0.06, top - 0.05),
         (DESK_LEFT - 0.015, py + 0.065, top - 0.13)],
    ]
    for vi, pts in enumerate(paths):
        cv = curve(f"vine_stem_{vi}", pts, 1.3 * MM, stem_mat)
        cv.data.bevel_resolution = 3
        bpy.context.view_layer.update()
        from mathutils.geometry import interpolate_bezier
        bps = cv.data.splines[0].bezier_points
        centres = []
        for a, b in zip(bps, bps[1:]):
            seg = interpolate_bezier(a.co, a.handle_right, b.handle_left, b.co, 24)
            centres.extend(seg if not centres else seg[1:])
        dist, last = 0.0, None
        step = 0.034
        nxt = 0.025
        side = 1
        for i in range(1, len(centres)):
            seg = (centres[i] - centres[i - 1]).length
            dist += seg
            if dist < nxt:
                continue
            nxt += step * rnd.uniform(0.8, 1.2)
            p = centres[i]
            tan = (centres[i] - centres[i - 1]).normalized()
            hanging = tan.z < -0.5
            side = -side
            out = tan.cross(Vector((0, 0, 1)))
            if out.length < 1e-3:
                out = Vector((0, -1, 0))
            out.normalize()
            want = (out * side * 0.8 + Vector((0, 0, 0.55 if not hanging else 0.15)) + Vector((-0.4, -0.5, 0)) *
                    (0.6 if hanging else 0.0) + tan * 0.35).normalized()
            me_leaf, d = parts[rnd.randrange(len(parts))]
            lf = bpy.data.objects.new(f"vine_leaf_{vi}_{i}", me_leaf)
            link(lf)
            q = d.rotation_difference(want)
            roll = Matrix.Rotation(rnd.uniform(-0.6, 0.6), 4, want)
            sc = rnd.uniform(0.25, 0.34) * (0.8 if dist < 0.12 else 1.0)
            lf.matrix_world = Matrix.Translation(p) @ roll @ q.to_matrix().to_4x4() @ Matrix.Scale(sc, 4)


def shadow_only(ob):
    ob.visible_camera = False
    ob.visible_diffuse = False
    ob.visible_glossy = False
    ob.visible_transmission = False
    return ob


def window_cookie(leaves):
    """Sun through a window with glazing bars and foliage, all seen only by shadow rays.

    Built in the plane across the sun's direction: u = scene-left, v = up (see SUN_DIR). The opening
    covers the desk's left two thirds, the mat, the plant and the wall above; the MacBook and lamp sit in
    the window frame's shade so the lamp's glow reads. Near leaves give readable dapple on the desk; far
    ones give the big soft blobs on the wall."""
    d = Vector(SUN_DIR).normalized()
    rot = d.to_track_quat("Z", "Y").to_matrix()
    U, V = rot @ Vector((1, 0, 0)), rot @ Vector((0, 1, 0))
    aim = Vector((-0.15, 0.10, 0.95))
    m = bpy.data.materials.new("cookie")

    def at(dist, u, v):
        return aim - d * dist + U * u + V * v

    def quad(name, dist, pts):
        ob = plane(name, pts, m)
        ob.matrix_world = Matrix.Translation(aim - d * dist) @ rot.to_4x4()
        return shadow_only(ob)

    u0, u1, v0, v1 = -0.78, 1.15, -0.75, 0.95
    frame_d = 1.3
    for i, (a, b, c, e) in enumerate([(-6, 6, v1, 6), (-6, 6, -6, v0), (-6, u0, v0, v1), (u1, 6, v0, v1)]):
        quad(f"cookie_frame_{i}", frame_d, [(a, c), (b, c), (b, e), (a, e)])
    # Glazing bars, turned so their shadows cross the desk on the diagonal.
    cu, cv = (u0 + u1) / 2, (v0 + v1) / 2
    tilt = math.radians(25)

    def bar(name, along, offset, width):
        ca, sa = math.cos(tilt), math.sin(tilt)
        pts = []
        for x, y in [(-3, -width / 2), (3, -width / 2), (3, width / 2), (-3, width / 2)]:
            if along == "v":
                x, y = y, x
            if along == "v":
                x += offset
            else:
                y += offset
            pts.append((cu + x * ca - y * sa, cv + x * sa + y * ca))
        quad(name, frame_d - 0.01, pts)

    # The back right (MacBook, phone, lamp, the wall behind them) stays out of the sun, as in the reference;
    # the front of the mat still catches it.
    quad("cookie_jamb", frame_d - 0.02, [(-6, -0.10), (-0.40, -0.10), (-0.40, 6), (-6, 6)])
    bar("cookie_bar_0", "v", -0.28, 0.07)
    bar("cookie_bar_1", "v", 0.30, 0.07)
    bar("cookie_bar_2", "u", 0.18, 0.06)
    # Foliage: near sprigs for dapple on desk and mat, far canopy for soft blobs on the wall.
    gobos = [(1.15, 0.62, -0.30, 2.0, 20), (1.15, -0.22, -0.40, 1.6, 110), (1.25, 1.00, 0.10, 2.2, 200),
             (4.0, 0.50, 0.75, 8.0, 60), (4.0, -0.40, 0.95, 7.0, 170), (4.0, 1.10, 0.50, 7.0, 250),
             (2.2, 0.78, 0.42, 4.0, 30), (2.2, 0.18, 0.64, 3.6, 140), (2.2, 1.05, 0.12, 3.2, 300)]
    for i, (dist, u, v, sc, rz) in enumerate(gobos):
        g = leaves.copy()
        bpy.context.scene.collection.objects.link(g)
        g.parent = None
        g.location = at(dist, u, v)
        g.scale = (sc * 0.36, sc * 0.36, sc * 0.36)
        g.rotation_euler = (math.radians(60 + 20 * (i % 3)), math.radians(15 * i), math.radians(rz))
        g.name = f"gobo_{i}"
        shadow_only(g)


def airpods_dish(M):
    dx, dy = -0.345, -0.015
    dish = cone("dish", 56 * MM, 58 * MM, 11 * MM, M["concrete"], bevel=3 * MM)
    place(dish, (dx, dy, DESK_Z))
    case = prism("airpods_case", rrect(60.6 * MM, 45.2 * MM, 15 * MM), 21.7 * MM, M["white_plastic"], bevel=7.5 * MM,
                 seg=8)
    place(case, (dx, dy, DESK_Z + 11 * MM + 21.7 * MM / 2), (0, 0, 8))
    seam = prism("airpods_seam", rrect(60.9 * MM, 45.5 * MM, 15 * MM), 0.35 * MM,
                 solid("seam", (0.25, 0.25, 0.25), 0.5), bevel=0.0)
    place(seam, (dx, dy, DESK_Z + 11 * MM + 21.7 * MM * 0.72), (0, 0, 8))


def lamp(M):
    lx, ly = 0.95, 0.27
    base = cone("lamp_base", 72 * MM, 75 * MM, 11 * MM, M["champagne"], bevel=4 * MM)
    place(base, (lx, ly, DESK_Z))
    flare = cone("lamp_flare", 18 * MM, 5 * MM, 45 * MM, M["bronze"], bevel=1 * MM, cap_top=False)
    place(flare, (lx, ly, DESK_Z + 11 * MM))
    stem = cone("lamp_stem", 5 * MM, 5 * MM, 385 * MM, M["bronze"], bevel=0.8 * MM)
    place(stem, (lx, ly, DESK_Z + 11 * MM))
    shade_z = DESK_Z + 0.405
    me = bpy.data.meshes.new("lamp_shade")
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=96, v_segments=32, radius=1.0)
    kill = [v for v in bm.verts if v.co.z < -0.02]
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    for v in bm.verts:
        v.co = Vector((v.co.x * 0.118, v.co.y * 0.118, v.co.z * 0.062))
    bm.to_mesh(me)
    bm.free()
    sh = bpy.data.objects.new("lamp_shade", me)
    me.materials.append(M["lamp_shade"])
    me.materials.append(M["lamp_inner"])
    link(sh)
    so = sh.modifiers.new("solid", "SOLIDIFY")
    so.thickness = 2.5 * MM
    so.offset = -1
    so.material_offset = 1
    finish(sh, 0.8 * MM, 3, 50, weighted=False)
    smooth(sh, 70)
    place(sh, (lx, ly, shade_z))
    diff = plane("lamp_diffuser", circle(0.085, 96), M["lamp_emit"])
    place(diff, (lx, ly, shade_z + 0.012), (180, 0, 0))
    ld = bpy.data.lights.new("lamp_bulb", "POINT")
    ld.energy = 60.0
    ld.color = (1.0, 0.72, 0.45)
    ld.shadow_soft_size = 0.04
    lo = bpy.data.objects.new("lamp_bulb", ld)
    link(lo)
    lo.location = (lx, ly, shade_z + 0.002)
    ud = bpy.data.lights.new("lamp_up", "POINT")
    ud.energy = 14.0
    ud.color = (1.0, 0.72, 0.45)
    ud.shadow_soft_size = 0.06
    uo = bpy.data.objects.new("lamp_up", ud)
    link(uo)
    uo.location = (lx, ly + 0.02, shade_z + 0.10)


def curve(name, pts, radius, mat):
    cu = bpy.data.curves.new(name, "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = 6
    cu.resolution_u = 24
    sp = cu.splines.new("BEZIER")
    sp.bezier_points.add(len(pts) - 1)
    for bp, p in zip(sp.bezier_points, pts):
        bp.co = p
        bp.handle_left_type = bp.handle_right_type = "AUTO"
    sp.use_endpoint_u = True
    ob = bpy.data.objects.new(name, cu)
    cu.materials.append(mat)
    return link(ob)


def cables(M):
    r = 2.4 * MM
    z = DESK_Z + r
    # Display power: from the back of the arm, down behind and away to the left.
    curve("cable_display", [(-0.02, 0.262, DESK_Z + 0.09), (-0.04, 0.285, DESK_Z + 0.03), (-0.12, 0.30, z),
                            (-0.32, 0.31, z), (-0.48, 0.36, z), (-0.62, 0.395, z)], r, M["cable"])
    # Display to MacBook: from the panel's back right, sagging across, into the Mac's upper left port.
    mx = 0.505 - 312.6 * MM / 2
    pz = DESK_Z + 13 * MM + 100 * MM
    curve("cable_mac", [(0.17, 0.232, DESK_Z + 0.118), (0.215, 0.25, DESK_Z + 0.06), (0.27, 0.28, DESK_Z + 0.05),
                        (mx - 0.030, 0.31, pz - 0.006), (mx - 0.020, 0.31, pz)], r * 0.85, M["cable"])
    plug = prism("cable_mac_plug", rrect(21 * MM, 7.5 * MM, 3.2 * MM), 4.2 * MM, M["cable"], bevel=1.2 * MM)
    place(plug, (mx - 10.5 * MM, 0.31, pz), (90, 0, 0))
    # Phone stand cable to the wall.
    curve("cable_phone", [(0.57, 0.175, z), (0.60, 0.25, z), (0.64, 0.36, z), (0.68, 0.395, z)], r * 0.85, M["cable"])
    # Lamp cable.
    curve("cable_lamp", [(0.95, 0.33, z), (0.97, 0.37, z), (1.0, 0.395, z)], r, M["cable"])


def lights(M):
    sc = bpy.context.scene
    world = bpy.data.worlds.new("world")
    sc.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.66, 0.52, 0.40, 1)
    bg.inputs["Strength"].default_value = 0.25
    # Low warm sun through a window on the left, raking across the wall through leaves.
    sd = bpy.data.lights.new("sun", "SUN")
    sd.energy = 15.0
    sd.angle = math.radians(3.0)
    sd.color = (1.0, 0.84, 0.66)
    so = bpy.data.objects.new("sun", sd)
    link(so)
    d = Vector(SUN_DIR).normalized()
    so.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    # Soft fill from the room behind the camera (kept out of the screens' reflections).
    fd = bpy.data.lights.new("fill", "AREA")
    fd.shape = "RECTANGLE"
    fd.size, fd.size_y = 3.0, 1.6
    fd.energy = 170.0
    fd.color = (1.0, 0.84, 0.68)
    fo = bpy.data.objects.new("fill", fd)
    link(fo)
    fo.location = (-0.3, -2.6, 1.9)
    fo.rotation_euler = (Vector((0.1, 0.2, 0.95)) - Vector(fo.location)).to_track_quat("-Z", "Y").to_euler()
    fo.visible_glossy = False
    fo.visible_camera = False


SHOTS = {
    "debug_mat": (1, [(1, (0.25, -0.75, 1.05), (0.15, -0.15, 0.75), 50.0)]),
    "debug_dock": (1, [(1, (0.30, -0.30, 0.98), (0.53, 0.20, 0.81), 50.0)]),
    "debug_stand": (1, [(1, (0.86, -0.22, 0.90), (0.52, 0.20, 0.83), 50.0)]),
    "debug_kb": (1, [(1, (-0.03, -0.36, 1.00), (-0.03, -0.14, 0.76), 50.0)]),
    "debug_vine": (1, [(1, (-1.25, -1.05, 1.05), (-0.58, 0.02, 0.70), 40.0)]),
    "debug_mouse": (1, [(1, (0.06, -0.37, 0.93), (0.33, -0.125, 0.775), 85.0)]),
    "debug_mouse_r": (1, [(1, (0.60, -0.38, 0.90), (0.33, -0.125, 0.775), 85.0)]),
    "debug_mouse_f": (1, [(1, (0.33, -0.62, 0.95), (0.33, -0.125, 0.775), 100.0)]),
    "debug_mouse_t": (1, [(1, (0.20, -0.20, 1.20), (0.33, -0.125, 0.775), 100.0)]),
    # name: (frames, [(frame, camera location, target, focal mm)])
    "front_push": (180, [(1, (0.12, -3.75, 1.90), (0.12, 0.15, 0.97), 95.0),
                         (180, (0.12, -3.30, 1.76), (0.12, 0.15, 0.92), 95.0)]),
}


def orbit(target, az, el, dist):
    """Camera position round a target: az 0 = straight in front, positive = to the right; degrees."""
    a, e = math.radians(az), math.radians(el)
    return (target[0] + dist * math.sin(a) * math.cos(e), target[1] - dist * math.cos(a) * math.cos(e),
            target[2] + dist * math.sin(e))


def shot(frames, a, b, lens, focus="display_screen", fstop=11.0, portrait=False, open_wall=False):
    """A move between two orbit poses (target, az, el, dist)."""
    keys = [(1, orbit(*a), a[0], lens), (frames, orbit(*b), b[0], lens)]
    return {"frames": frames, "keys": keys, "focus": focus, "fstop": fstop, "portrait": portrait,
            "open_wall": open_wall}


# The scene's shots. Screens stay in focus in every one (the recording is put on them afterwards).
SHOTS.update({
    "wide_left": shot(150, ((0.15, 0.00, 0.88), -38, 22, 4.2), ((0.15, 0.00, 0.88), -33, 20, 3.8), 85.0),
    "low_left": shot(150, ((0.30, 0.02, 0.86), -48, 9, 2.3), ((0.30, 0.02, 0.86), -41, 8, 2.1), 85.0),
    "top_down": shot(150, ((0.24, -0.04, 0.76), -34, 46, 2.55), ((0.24, -0.04, 0.76), -26, 44, 2.4), 85.0,
                     focus="kb_body"),
    "left_plant": shot(150, ((-0.05, 0.08, 0.95), -30, 14, 3.6), ((-0.05, 0.08, 0.95), -24, 13, 3.45), 95.0),
    "right_phone": shot(150, ((0.28, 0.05, 0.88), 38, 18, 3.3), ((0.28, 0.05, 0.88), 31, 16, 3.0), 85.0,
                        open_wall=True),
    "display_close": shot(150, ((0.0, 0.2, 1.03), -14, 4, 2.6), ((0.0, 0.2, 1.03), -9, 4, 2.35), 100.0),
    "phone_close": shot(150, ((0.555, 0.15, 0.855), 22, 12, 1.15), ((0.555, 0.15, 0.855), 13, 11, 1.05), 85.0,
                        focus="phone_screen", fstop=32.0, open_wall=True),
    "v_phone": shot(150, ((0.56, 0.15, 0.875), 13, 9, 0.66), ((0.56, 0.15, 0.875), 6, 8, 0.61), 85.0,
                    focus="phone_screen", fstop=32.0, portrait=True, open_wall=True),
    "v_desk": shot(150, ((0.03, 0.10, 1.06), 0, 15, 3.9), ((0.03, 0.10, 1.07), 0, 13, 3.55), 95.0, portrait=True),
})


def camera(name):
    sh = SHOTS[name]
    if isinstance(sh, tuple):
        sh = {"frames": sh[0], "keys": sh[1], "focus": None if name.startswith("debug") else "display_screen",
              "fstop": 8.0, "portrait": False, "open_wall": False}
    sc = bpy.context.scene
    cd = bpy.data.cameras.new("cam")
    cd.sensor_width = 36.0
    cam = bpy.data.objects.new("cam", cd)
    link(cam)
    sc.camera = cam
    tgt = empty("cam_target")
    tc = cam.constraints.new("TRACK_TO")
    tc.target = tgt
    tc.track_axis = "TRACK_NEGATIVE_Z"
    tc.up_axis = "UP_Y"
    for f, loc, at, focal in sh["keys"]:
        cam.location = loc
        cam.keyframe_insert("location", frame=f)
        tgt.location = at
        tgt.keyframe_insert("location", frame=f)
        cd.lens = focal
        cd.keyframe_insert("lens", frame=f)
    cd.dof.use_dof = True
    cd.dof.focus_object = bpy.data.objects[sh["focus"]] if sh["focus"] else tgt
    cd.dof.aperture_fstop = sh["fstop"]
    sc.frame_start, sc.frame_end = 1, sh["frames"]
    sc.render.fps = 30
    if sh["open_wall"]:                                  # the camera stands where the side wall is
        bpy.data.objects["side_wall"].visible_camera = False
    return sh


def dump_shot(path, name):
    """Writes where each screen's four corners fall in the frame, for every frame of the shot. The app maps
    a recording onto them. Corners run top-left, top-right, bottom-right, bottom-left of the picture, as
    fractions of the frame with the origin at the top left."""
    import json
    from bpy_extras.object_utils import world_to_camera_view
    sc = bpy.context.scene
    out = {"shot": name, "fps": sc.render.fps, "frames": sc.frame_end,
           "width": sc.render.resolution_x, "height": sc.render.resolution_y, "screens": []}
    screens = []
    for key, ob_name in (("display", "display_screen"), ("phone", "phone_screen")):
        ob = bpy.data.objects[ob_name]
        xs = [v.co.x for v in ob.data.vertices]
        ys = [v.co.y for v in ob.data.vertices]
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        entry = {"id": key, "aspect": round((x1 - x0) / (y1 - y0), 5), "corners": []}
        out["screens"].append(entry)
        screens.append((ob, [(x0, y1), (x1, y1), (x1, y0), (x0, y0)], entry))
    for f in range(1, sc.frame_end + 1):
        sc.frame_set(f)
        for ob, local, entry in screens:
            pts = []
            for x, y in local:
                p = world_to_camera_view(sc, sc.camera, ob.matrix_world @ Vector((x, y, 0.0)))
                pts.append([round(p.x, 6), round(1.0 - p.y, 6)])
            entry["corners"].append(pts)
    with open(path, "w") as fh:
        json.dump(out, fh)
    print("dumped", path)


def render_setup(o):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    p = bpy.context.preferences.addons["cycles"].preferences
    p.compute_device_type = "METAL"
    p.get_devices()
    for d in p.devices:
        d.use = d.type == "METAL"
    sc.cycles.device = "GPU"
    w, h = (int(v) for v in o["res"].split("x"))
    if o["portrait"] and w > h:
        w, h = h, w
    sc.render.resolution_x, sc.render.resolution_y = w, h
    sc.render.resolution_percentage = 100
    sc.cycles.samples = int(o["samples"])
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.adaptive_threshold = 0.015
    sc.cycles.use_denoising = True
    sc.cycles.denoiser = "OPENIMAGEDENOISE"
    sc.cycles.max_bounces = 8
    sc.cycles.diffuse_bounces = 4
    sc.cycles.glossy_bounces = 4
    sc.cycles.transparent_max_bounces = 16
    sc.cycles.sample_clamp_indirect = 6.0
    sc.cycles.caustics_reflective = False
    sc.cycles.caustics_refractive = False
    sc.render.use_persistent_data = True
    sc.view_settings.view_transform = "AgX"
    for look in ("AgX - Punchy", "None"):
        try:
            sc.view_settings.look = look
            break
        except TypeError:
            continue
    sc.view_settings.exposure = 0.42
    vl = sc.view_layers[0]
    for name in ("uv_disp", "uv_phone"):
        if name not in vl.aovs:
            a = vl.aovs.add()
            a.name = name
            a.type = "COLOR"


def spill_setup(which):
    """Everything dark except one screen glowing white: its light on the room, for tinting later."""
    sc = bpy.context.scene
    for ob in bpy.data.objects:
        if ob.type == "LIGHT":
            ob.hide_render = True
    sc.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.0
    bpy.data.materials["lamp_emit"].node_tree.nodes["Emission"].inputs["Strength"].default_value = 0.0
    m = bpy.data.materials["screen_" + which]
    m.node_tree.nodes["spill_k"].outputs[0].default_value = 1.0


def slim_exr(path):
    """Rewrites a multilayer EXR without the noisy pass; beauty at half float, screen UVs at full float."""
    import OpenImageIO as oiio
    inp = oiio.ImageInput.open(path)
    parts, n = [], 0
    while inp.seek_subimage(n, 0):
        sp = inp.spec()
        name = sp.channelnames[0].split(".")[1]
        if name != "Noisy Image":
            parts.append((sp, inp.read_image(n, 0, 0, sp.nchannels, "float")))
        n += 1
    inp.close()
    specs = []
    for sp, _ in parts:
        full = sp.channelnames[0].split(".")[1].startswith("uv_")
        ns = oiio.ImageSpec(sp.width, sp.height, sp.nchannels, oiio.FLOAT if full else oiio.HALF)
        ns.channelnames = sp.channelnames
        ns.attribute("compression", "zip")
        ns.attribute("name", sp.channelnames[0].rsplit(".", 1)[0])
        specs.append(ns)
    tmp = path + ".tmp.exr"
    out = oiio.ImageOutput.create(tmp)
    out.open(tmp, specs)
    for i, (sp, px) in enumerate(parts):
        if i:
            out.open(tmp, specs[i], "AppendSubimage")
        out.write_image(px)
    out.close()
    os.replace(tmp, path)


def main():
    o = args()
    build(o)
    o["portrait"] = camera(o["shot"])["portrait"]
    render_setup(o)
    if o["dump"]:
        dump_shot(os.path.abspath(o["dump"]), o["shot"])
        return
    for pre in filter(None, o["hide"].split(",")):
        for ob in bpy.data.objects:
            if ob.name.startswith(pre):
                ob.hide_render = True
    if o["pass"].startswith("spill_"):
        spill_setup(o["pass"].split("_")[1])
    if o["pass"] == "truth":
        screen_truth("disp", os.path.abspath(o["disp_img"]), float(o["screen_k"]))
        screen_truth("phone", os.path.abspath(o["phone_img"]), float(o["screen_k"]))
    sc = bpy.context.scene
    if o["save"]:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(o["save"]))
    if o["still"]:
        sc.render.image_settings.file_format = "OPEN_EXR" if o["still"].endswith(".exr") else "PNG"
        sc.render.image_settings.color_depth = "32" if o["still"].endswith(".exr") else "8"
        frames = [int(v) for v in str(o["frames"]).split(",")] if o["frames"] else [int(o["frame"])]
        for f in frames:                                 # --frames 1,150 writes NAME_0001.png, NAME_0150.png
            sc.frame_set(sc.frame_end if f < 0 else f)
            base, ext = os.path.splitext(os.path.abspath(o["still"]))
            sc.render.filepath = f"{base}_{sc.frame_current:04d}{ext}" if o["frames"] else base + ext
            bpy.ops.render.render(write_still=True)
    if o["anim"]:
        sc.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
        sc.render.image_settings.file_format = "OPEN_EXR_MULTILAYER"
        sc.render.image_settings.color_depth = "32"
        sc.render.image_settings.exr_codec = "ZIP"
        sc.render.filepath = os.path.join(os.path.abspath(o["anim"]), "f_")
        if o["start"]:
            sc.frame_start = int(o["start"])
        if o["end"]:
            sc.frame_end = int(o["end"])

        def on_write(scene, *_):
            slim_exr(scene.render.frame_path(frame=scene.frame_current))
        bpy.app.handlers.render_write.append(on_write)
        bpy.ops.render.render(animation=True)


main()
