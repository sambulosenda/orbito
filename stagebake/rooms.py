"""The rooms the engine's baked stages show, built at real size, in two arrangements.

blender -b --factory-startup -P rooms.py -- look ROOM OUT.png [W H SPP] [yaw pitch dist]
blender -b --factory-startup -P rooms.py -- bake ROOM OUT_DIR [RES SPP] [group ...]
ROOM alone is the close-up made around one phone, its shadow baked in. ROOM-desk is the whole desk
with nothing standing on it, for a laptop or several devices: how much of each spot's light is the
key light's is baked beside it, so the engine can cast what stands there into it.
ROOM is walnut (Warm Desk), oak (Daylight Desk), concrete (Epic Concrete), obsidian (Obsidian Desk),
loft (Golden Loft) or midnight (Midnight Studio).

Blender space is metres, Z up, the camera on -Y. The engine's stage space is x right, y up, z toward the
camera, in units of 75 mm, with y = 0 the surface the phone's stand sits on and the phone's centre over the origin.
"""
import bpy, bmesh, math, os, sys, random, struct
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "assets")
PHONE_UNIT = 0.075                # metres per engine unit when the device is a phone
PHONE_Z = (1.0 + 0.28 + 0.002) * PHONE_UNIT  # centre of the phone above the mat
WALL_Y = 0.50
MAT_T = 0.003
DESK_TOP = -MAT_T  # 0 in a room without a mat
R = {}             # the room being built, one of ROOMS
GROUPS = ["mat", "desk", "wall", "props", "far"]
DESK = False       # the desk arrangement
STAND_AT = Vector((0.20, 0.08, 0.0))  # where its phone stand is lit; the engine moves it to the phone
KEYS_Y = -0.145    # the middle of the keyboard, on the mat in front of a display's foot
# The room's sizes: desk's half width, its finely textured middle, its front edge; the room's half
# width, height and depth in front.
SIZE = dict(half=0.95, mid=0.5, front=-0.30, room=1.6, top=1.4, back=-2.4, fine=0.78)

random.seed(7)


# ---------- materials ----------

def new_mat(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    return m, nt, bsdf


def image(nt, asset, kind, colour=True):
    n = nt.nodes.new('ShaderNodeTexImage')
    n.image = bpy.data.images.load(os.path.join(ASSETS, asset, f"{asset}_{kind}_2k.jpg"), check_existing=True)
    if not colour:
        n.image.colorspace_settings.name = 'Non-Color'
    n.projection = 'BOX'
    n.projection_blend = 0.1
    return n


def coords(nt, size, rot=(0, 0, 0), per_object=False):
    """Object-space coordinates scaled so the texture covers `size` metres; each object shifted if asked."""
    tc = nt.nodes.new('ShaderNodeTexCoord')
    mp = nt.nodes.new('ShaderNodeMapping')
    mp.inputs['Scale'].default_value = (1 / size,) * 3
    mp.inputs['Rotation'].default_value = rot
    src = tc.outputs['Object']
    if per_object:
        info = nt.nodes.new('ShaderNodeAttribute')
        info.attribute_name = "rnd"
        add = nt.nodes.new('ShaderNodeVectorMath')
        add.operation = 'MULTIPLY_ADD'
        comb = nt.nodes.new('ShaderNodeCombineXYZ')
        for s in comb.inputs:
            nt.links.new(info.outputs['Fac'], s)
        nt.links.new(comb.outputs[0], add.inputs[0])
        add.inputs[1].default_value = (3.1, 5.7, 9.3)
        nt.links.new(src, add.inputs[2])
        src = add.outputs[0]
    nt.links.new(src, mp.inputs['Vector'])
    return mp.outputs[0]


def ramp(nt, src, stops):
    bw = nt.nodes.new('ShaderNodeRGBToBW')
    nt.links.new(src, bw.inputs[0])
    r = nt.nodes.new('ShaderNodeValToRGB')
    el = r.color_ramp.elements
    while len(el) < len(stops):
        el.new(0.5)
    for e, (pos, col) in zip(el, stops):
        e.position = pos
        e.color = (*col, 1)
    nt.links.new(bw.outputs[0], r.inputs[0])
    return r.outputs[0], bw.outputs[0]


def map_range(nt, src, lo, hi, a=0.0, b=1.0):
    n = nt.nodes.new('ShaderNodeMapRange')
    n.inputs['From Min'].default_value = a
    n.inputs['From Max'].default_value = b
    n.inputs['To Min'].default_value = lo
    n.inputs['To Max'].default_value = hi
    nt.links.new(src, n.inputs['Value'])
    return n.outputs[0]


def bump(nt, bsdf, height, strength, distance=0.001):
    b = nt.nodes.new('ShaderNodeBump')
    b.inputs['Strength'].default_value = strength
    b.inputs['Distance'].default_value = distance
    nt.links.new(height, b.inputs['Height'])
    nt.links.new(b.outputs[0], bsdf.inputs['Normal'])


def wood(name, asset, size, stops, rot=(0, 0, 0), per_object=False, rough=(0.32, 0.5), coat=0.15):
    m, nt, bsdf = new_mat(name)
    uv = coords(nt, size, rot, per_object)
    d = image(nt, asset, "diff")
    nt.links.new(uv, d.inputs[0])
    col, lum = ramp(nt, d.outputs[0], stops)
    nt.links.new(col, bsdf.inputs['Base Color'])
    r = image(nt, asset, "rough", False)
    nt.links.new(uv, r.inputs[0])
    nt.links.new(map_range(nt, r.outputs[0], *rough), bsdf.inputs['Roughness'])
    bump(nt, bsdf, lum, 0.25, 0.0004)
    bsdf.inputs['Coat Weight'].default_value = coat
    bsdf.inputs['Coat Roughness'].default_value = 0.25
    return m


def cloth(name, asset, size, stops, strength=0.6):
    m, nt, bsdf = new_mat(name)
    uv = coords(nt, size)
    d = image(nt, asset, "diff")
    nt.links.new(uv, d.inputs[0])
    col, _ = ramp(nt, d.outputs[0], stops)
    nt.links.new(col, bsdf.inputs['Base Color'])
    h = image(nt, asset, "disp", False)
    nt.links.new(uv, h.inputs[0])
    bump(nt, bsdf, h.outputs[0], strength, 0.0006)
    bsdf.inputs['Roughness'].default_value = 0.95
    bsdf.inputs['Sheen Weight'].default_value = 0.35
    bsdf.inputs['Sheen Roughness'].default_value = 0.5
    bsdf.inputs['Specular IOR Level'].default_value = 0.2
    return m


def leather(name, asset, size, value, saturation, rough):
    m, nt, bsdf = new_mat(name)
    uv = coords(nt, size)
    d = image(nt, asset, "diff")
    nt.links.new(uv, d.inputs[0])
    hsv = nt.nodes.new('ShaderNodeHueSaturation')
    hsv.inputs['Value'].default_value = value
    hsv.inputs['Saturation'].default_value = saturation
    nt.links.new(d.outputs[0], hsv.inputs['Color'])
    nt.links.new(hsv.outputs[0], bsdf.inputs['Base Color'])
    r = image(nt, asset, "rough", False)
    nt.links.new(uv, r.inputs[0])
    nt.links.new(map_range(nt, r.outputs[0], *rough), bsdf.inputs['Roughness'])
    bump(nt, bsdf, r.outputs[0], 0.3, 0.0003)
    return m


def shadowless(m):
    """Shadow rays pass through the material. Unlike an object's own shadow visibility, this
    survives joining a bake group into one mesh."""
    nt = m.node_tree
    out = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL')
    src = out.inputs['Surface'].links[0].from_socket
    path = nt.nodes.new('ShaderNodeLightPath')
    clear = nt.nodes.new('ShaderNodeBsdfTransparent')
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(path.outputs['Is Shadow Ray'], mix.inputs[0])
    nt.links.new(src, mix.inputs[1])
    nt.links.new(clear.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs['Surface'])
    return m


def plain(name, colour, rough=0.5, metal=0.0, coat=0.0, speckle=None, emit=None):
    m, nt, bsdf = new_mat(name)
    bsdf.inputs['Base Color'].default_value = (*colour, 1)
    bsdf.inputs['Roughness'].default_value = rough
    bsdf.inputs['Metallic'].default_value = metal
    bsdf.inputs['Coat Weight'].default_value = coat
    if speckle:
        scale, amount, dark = speckle
        tc = nt.nodes.new('ShaderNodeTexCoord')
        n = nt.nodes.new('ShaderNodeTexNoise')
        n.inputs['Scale'].default_value = scale
        n.inputs['Detail'].default_value = 6
        nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
        mix = nt.nodes.new('ShaderNodeMix')
        mix.data_type = 'RGBA'
        mix.inputs[6].default_value = (*colour, 1)
        mix.inputs[7].default_value = (*dark, 1)
        nt.links.new(map_range(nt, n.outputs['Fac'], 0.0, amount, 0.55, 0.75), mix.inputs[0])
        nt.links.new(mix.outputs[2], bsdf.inputs['Base Color'])
        bump(nt, bsdf, n.outputs['Fac'], 0.08, 0.0003)
    if emit:
        colour_e, strength = emit
        bsdf.inputs['Emission Color'].default_value = (*colour_e, 1)
        bsdf.inputs['Emission Strength'].default_value = strength
    return m


# ---------- geometry ----------

def link(ob, group=None):
    bpy.context.scene.collection.objects.link(ob)
    if group:
        ob["bake"] = group
    return ob


def from_bm(name, bm, mat, group, flat_faces=False, sharp_deg=35.0):
    me = bpy.data.meshes.new(name)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    if mat:
        me.materials.append(mat)
    link(ob, group)
    if flat_faces:
        mod = ob.modifiers.new("wn", 'WEIGHTED_NORMAL')
        mod.keep_sharp = False
        mod.weight = 100
    else:
        me.set_sharp_from_angle(angle=math.radians(sharp_deg))
    return ob


def box(name, size, loc, mat, group, bevel=0.001, segs=3, rot=(0, 0, 0), cull=None, rest=False):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=segs, profile=0.5, affect='EDGES')
    ob = from_bm(name, bm, mat, group, flat_faces=True)
    ob.location = loc
    ob.rotation_euler = rot
    if cull:
        ob["cull"] = [c for v in cull for c in v]
    if rest:
        ob["rest"] = True
    return ob


def rounded(profile, radius, n=5):
    """Rounds the inner corners of an (r, z) polyline."""
    out = [Vector(profile[0])]
    for i in range(1, len(profile) - 1):
        p0, p1, p2 = Vector(profile[i - 1]), Vector(profile[i]), Vector(profile[i + 1])
        a, b = (p0 - p1), (p2 - p1)
        r = min(radius, a.length * 0.45, b.length * 0.45)
        if r < 1e-5 or abs(a.normalized().dot(b.normalized())) > 0.995:
            out.append(p1)
            continue
        s, e = p1 + a.normalized() * r, p1 + b.normalized() * r
        for k in range(n + 1):
            t = k / n
            out.append((1 - t) ** 2 * s + 2 * t * (1 - t) * p1 + t ** 2 * e)
    out.append(Vector(profile[-1]))
    return out


def lathe(name, profile, mat, group, segs=72, radius=0.0, loc=(0, 0, 0), rot=(0, 0, 0), rest=False):
    pts = rounded(profile, radius) if radius > 0 else [Vector(p) for p in profile]
    bm = bmesh.new()
    rings = []
    for p in pts:
        if p.x < 1e-6:
            rings.append([bm.verts.new((0, 0, p.y))])
        else:
            rings.append([bm.verts.new((p.x * math.cos(2 * math.pi * k / segs), p.x * math.sin(2 * math.pi * k / segs), p.y)) for k in range(segs)])
    for a, b in zip(rings, rings[1:]):
        for k in range(segs):
            k2 = (k + 1) % segs
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[k2], b[k]))
            elif len(b) == 1:
                bm.faces.new((a[k], a[k2], b[0]))
            else:
                bm.faces.new((a[k], a[k2], b[k2], b[k]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = from_bm(name, bm, mat, group, sharp_deg=50)
    ob.location = loc
    ob.rotation_euler = rot
    if rest:
        ob["rest"] = True
    return ob


def tube(name, points, radius, mat, group):
    cu = bpy.data.curves.new(name, 'CURVE')
    cu.dimensions = '3D'
    sp = cu.splines.new('NURBS')
    sp.points.add(len(points) - 1)
    for p, c in zip(sp.points, points):
        p.co = (*c, 1)
    sp.use_endpoint_u = True
    sp.order_u = 4
    cu.resolution_u = 16
    cu.bevel_depth = radius
    cu.bevel_resolution = 4
    cu.use_fill_caps = True
    tmp = bpy.data.objects.new(name, cu)
    link(tmp)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
    bpy.data.objects.remove(tmp)
    ob = bpy.data.objects.new(name, me)
    for p in me.polygons:
        p.use_smooth = True
    me.materials.append(mat)
    return link(ob, group)


def desk_section(name, x0, x1, mat, group, cap0=False, cap1=False):
    """A length of the desk top: flat top, rounded front edge, front and under faces."""
    front, back, top, bot, r = SIZE["front"], WALL_Y - 0.002, DESK_TOP, DESK_TOP - 0.032, 0.0025
    prof = [(back, top), (front + r, top)]
    prof += [(front + r - r * math.sin(a), top - r + r * math.cos(a)) for a in [math.pi / 2 * k / 6 for k in range(1, 7)]]
    prof += [(front, bot + r)]
    prof += [(front + r - r * math.cos(a), bot + r - r * math.sin(a)) for a in [math.pi / 2 * k / 6 for k in range(1, 7)]]
    bm = bmesh.new()
    a = [bm.verts.new((x0, y, z)) for y, z in prof]
    b = [bm.verts.new((x1, y, z)) for y, z in prof]
    for i in range(len(prof) - 1):
        bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
    if cap0:
        bm.faces.new(a[::-1])
    if cap1:
        bm.faces.new(b)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.faces.ensure_lookup_table()
    if bm.faces[0].normal.z < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    return from_bm(name, bm, mat, group, sharp_deg=30)


def quad(name, corners, mat, group):
    bm = bmesh.new()
    bm.faces.new([bm.verts.new(c) for c in corners])
    return from_bm(name, bm, mat, group)


def import_asset(name):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ASSETS, name, f"{name}_2k.gltf"), merge_vertices=True)
    new = [o for o in bpy.data.objects if o not in before]
    for o in new:
        o["asset_uv"] = True
    return new


def bounds(objs):
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in objs:
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c)
            lo, hi = Vector(map(min, lo, w)), Vector(map(max, hi, w))
    return lo, hi


# ---------- the room ----------

def phone_stand(M, preview_phone):
    """The close-up's stand, props and stand-in phone."""
    # Phone stand, to the engine's measurements: weighted base, stem, hinge and charging puck.
    by = 0.18 * PHONE_UNIT
    lathe("stand pad", [(0, 0.0), (0.0300, 0.0), (0.0300, 0.0008)], M["rubber"], "mat", loc=(0, by, 0), rest=True)
    lathe("stand base", [(0, 0.0008), (0.0315, 0.0008), (0.0315, 0.0035), (0, 0.0035)], M["alu"], "mat", radius=0.0008, loc=(0, by, 0))
    puck_front = 0.059 * PHONE_UNIT
    puck_t = 0.044 * PHONE_UNIT
    lathe("stand puck", [(0, 0), (0.0176, 0), (0.0176, puck_t), (0, puck_t)], M["alu"], "mat", radius=0.0007,
          loc=(0, puck_front, PHONE_Z), rot=(math.radians(-90), 0, 0))
    lathe("stand puck face", [(0, -0.0006), (0.0166, -0.0006), (0.0166, 0.0), (0, 0.0)], M["rubber"], "mat",
          loc=(0, puck_front, PHONE_Z), rot=(math.radians(-90), 0, 0))
    knuckle_y = puck_front + puck_t + 0.044 * PHONE_UNIT
    lathe("stand barrel", [(0, -0.0055), (0.0029, -0.0055), (0.0029, 0.0055), (0, 0.0055)], M["alu"], "mat", radius=0.0005,
          loc=(0, knuckle_y, PHONE_Z), rot=(0, math.radians(90), 0))
    box("stand collar", (0.0087, knuckle_y - puck_front - puck_t + 0.001, 0.0054), (0, (puck_front + puck_t + knuckle_y) / 2, PHONE_Z), M["alu"], "mat", bevel=0.0005)
    s0 = Vector((0, by + 0.08 * PHONE_UNIT, 0.0025))
    s1 = Vector((0, knuckle_y, PHONE_Z))
    stem = s1 - s0
    box("stand stem", (0.0102, 0.0027, stem.length), (s0 + s1) / 2, M["alu"], "mat", bevel=0.0008,
        rot=(-math.atan2(stem.y, stem.z), 0, 0))
    tube("stand cable", [(0, by + 0.030, 0.0016), (0.0, by + 0.07, 0.0016), (0.03, 0.16, DESK_TOP + 0.0016), (0.06, 0.27, DESK_TOP + 0.0016), (0.045, WALL_Y - 0.02, DESK_TOP + 0.0016)],
         0.0016, M["cable"], "desk")

    R["props"](M)

    # The phone: only there to cast its shadow and block light; the engine draws the real one.
    m_proxy = plain("phone proxy", (0.02, 0.02, 0.022), rough=0.3)
    phone = box("phone proxy", (0.0719, 0.00875, 0.150), (0, 0, PHONE_Z), m_proxy, None, bevel=0.0035, segs=4)
    phone["proxy"] = True
    # Its reflection in the stand's metal would be baked as one camera sees it, a dark band
    # that stays put while the camera moves; the engine's own phone takes its place.
    phone.visible_glossy = False
    if preview_phone:
        m_scr = plain("phone screen", (0, 0, 0), emit=((0.75, 0.8, 1.0), 1.6))
        quad("phone screen", [(-0.033, -0.0045, PHONE_Z - 0.072), (0.033, -0.0045, PHONE_Z - 0.072), (0.033, -0.0045, PHONE_Z + 0.072), (-0.033, -0.0045, PHONE_Z + 0.072)], m_scr, None)


def build(preview_phone):
    sc = bpy.context.scene
    m_desk = wood("desk wood", *R["desk"][:2], R["desk"][2], rough=R["desk"][3], coat=R["desk"][4]) if isinstance(R["desk"], tuple) else R["desk"]()
    slat_stops = [(0.05, (0.014, 0.0062, 0.0030)), (0.17, (0.050, 0.022, 0.0095)), (0.34, (0.13, 0.062, 0.027))]
    m_room = plain("room plaster", R["room"], rough=0.9)
    m_floor = plain("floor", R["floor"], rough=0.6)
    # Rough enough that the dark room behind the camera blurs to a gradient on the base, not an edge.
    stand, stand_rough = R.get("stand", ((0.78, 0.78, 0.79), 0.64))
    M = dict(
        desk=m_desk,
        alu=plain("aluminium", stand, rough=stand_rough, metal=1.0),  # bead-blasted: a baked reflection has to be a soft one
        rubber=plain("rubber", (0.012, 0.012, 0.013), rough=0.75),
        black=plain("powder black", (0.012, 0.012, 0.013), rough=0.42),
        brass=plain("brass", (0.83, 0.58, 0.28), rough=0.28, metal=1.0),
        coffee=plain("coffee", (0.012, 0.005, 0.002), rough=0.04, coat=0.5),
        cork=plain("cork", (0.36, 0.22, 0.11), rough=0.85, speckle=(700.0, 0.9, (0.16, 0.09, 0.04))),
        pages=plain("pages", (0.78, 0.74, 0.66), rough=0.8),
        band=plain("band", (0.01, 0.01, 0.011), rough=0.8),
        cable=plain("cable", R["cable"], rough=0.6),
    )

    half, mid, front, W, H, back, fine = (SIZE[k] for k in ("half", "mid", "front", "room", "top", "back", "fine"))
    # Desk: the middle metre keeps its own fine texture, the rest is baked coarsely.
    desk_section("desk mid", -mid, mid, m_desk, "desk")
    desk_section("desk left", -half, -mid, m_desk, "far", cap0=True)
    desk_section("desk right", mid, half, m_desk, "far", cap1=True)

    # The desk mat, its top at z = 0.
    if R["mat"]:
        mw, md = (0.90, 0.40) if DESK else (0.70, 0.32)
        box("mat", (mw, md, MAT_T), (0.0, -0.02, -MAT_T / 2), R["mat"](), "mat", bevel=0.0012, segs=3, rest=True)
        if R.get("stitch"):
            stitches(mw / 2, md / 2, (0.0, -0.02), 0.0065, 0.0042, plain("thread", R["stitch"], rough=0.6))

    if R["wall"] == "slats":
        m_slat = wood("slat walnut", "black_walnut_veneer_02", 0.42, slat_stops, rot=(0, math.radians(90), 0), per_object=True, rough=(0.38, 0.56), coat=0.08)
        m_backing = plain("wall felt", (0.006, 0.006, 0.007), rough=1.0)
        # Slat wall: 27 mm slats at a 40 mm pitch over black felt.
        pitch, sw, st = 0.040, 0.027, 0.012
        n = int(2 * W / pitch)
        for i in range(n):
            x = (i - (n - 1) / 2) * pitch
            y = WALL_Y - st / 2
            hidden = [(0, 1, 0), (0, 0, 1), (0, 0, -1)]
            if abs(x) < fine:
                box(f"slat {i} low", (sw, st, 0.70), (x, y, 0.30), m_slat, "wall", bevel=0.0016, cull=hidden)
                box(f"slat {i} high", (sw, st, H - 0.65), (x, y, (H + 0.65) / 2), m_slat, "far", bevel=0.0016, cull=hidden)["density"] = 0.5
            else:
                box(f"slat {i}", (sw, st, H + 0.05), (x, y, (H - 0.05) / 2), m_slat, "far", bevel=0.0016, cull=hidden)
        quad("wall backing", [(-W, WALL_Y, -0.75), (W, WALL_Y, -0.75), (W, WALL_Y, H), (-W, WALL_Y, H)], m_backing, "far")["density"] = 0.3
        quad("desk under", [(-half, front, DESK_TOP - 0.032), (-half, WALL_Y, DESK_TOP - 0.032), (half, WALL_Y, DESK_TOP - 0.032), (half, front, DESK_TOP - 0.032)], m_desk, "far")["density"] = 0.3
    elif R["wall"] == "fluted":
        m_flute = plain("flutes", (0.022, 0.022, 0.024), rough=0.62, speckle=(300.0, 0.25, (0.012, 0.012, 0.013)))
        fluted("flutes low", -fine, fine, -0.1, 0.65, 0.030, 0.011, m_flute, "wall")
        fluted("flutes high", -fine, fine, 0.65, H, 0.030, 0.011, m_flute, "far")["density"] = 0.5
        fluted("flutes side a", -W - 0.02, -fine, -0.1, H, 0.030, 0.011, m_flute, "far")["density"] = 0.3
        fluted("flutes side b", fine, W + 0.02, -0.1, H, 0.030, 0.011, m_flute, "far")["density"] = 0.3
        quad("wall backing", [(-W, WALL_Y, -0.75), (W, WALL_Y, -0.75), (W, WALL_Y, -0.1), (-W, WALL_Y, -0.1)], m_flute, "far")["density"] = 0.3
        quad("desk under", [(-half, front, DESK_TOP - 0.032), (-half, WALL_Y, DESK_TOP - 0.032), (half, WALL_Y, DESK_TOP - 0.032), (half, front, DESK_TOP - 0.032)], m_desk, "far")["density"] = 0.3
    else:
        # Plaster: the stretch behind the desk keeps a fine texture of its own.
        m_wall = R["wall"]()
        y, x0, z1 = WALL_Y, 0.95 if DESK else 1.2, 0.72 if DESK else 1.15
        quad("wall mid", [(-x0, y, -0.1), (x0, y, -0.1), (x0, y, z1), (-x0, y, z1)], m_wall, "wall")
        quad("wall low", [(-W, y, -0.75), (W, y, -0.75), (W, y, -0.1), (-W, y, -0.1)], m_wall, "far")["density"] = 0.3
        quad("wall high", [(-W, y, z1), (W, y, z1), (W, y, H), (-W, y, H)], m_wall, "far")["density"] = 0.8 if DESK else 0.3
        quad("wall side a", [(-W, y, -0.1), (-x0, y, -0.1), (-x0, y, z1), (-W, y, z1)], m_wall, "far")["density"] = 1.6 if DESK else 0.6
        quad("wall side b", [(x0, y, -0.1), (W, y, -0.1), (W, y, z1), (x0, y, z1)], m_wall, "far")["density"] = 1.6 if DESK else 0.6
        quad("desk under", [(-half, front, DESK_TOP - 0.032), (-half, WALL_Y, DESK_TOP - 0.032), (half, WALL_Y, DESK_TOP - 0.032), (half, front, DESK_TOP - 0.032)], m_desk, "far")["density"] = 0.3

    # The rest of the room, for bounce light and so that no view runs off into nothing.
    quad("wall left", [(-W, back, -0.75), (-W, WALL_Y, -0.75), (-W, WALL_Y, H), (-W, back, H)], m_room, "far")["density"] = 0.12
    quad("wall right", [(W, WALL_Y, -0.75), (W, back, -0.75), (W, back, H), (W, WALL_Y, H)], m_room, "far")["density"] = 0.12
    quad("wall front", [(W, back, -0.75), (-W, back, -0.75), (-W, back, H), (W, back, H)], m_room, "far")["density"] = 0.12
    quad("floor", [(-W, back, -0.75), (W, back, -0.75), (W, WALL_Y, -0.75), (-W, WALL_Y, -0.75)], m_floor, "far")["density"] = 0.12
    quad("ceiling", [(-W, WALL_Y, H), (W, WALL_Y, H), (W, back, H), (-W, back, H)], m_room, "far")["density"] = 0.12

    # The shell casts no shadow, so a sun outside it can reach in.
    shadowless(m_room)

    if DESK:
        desk_stand(M)
        desk_keyboard(R.get("dark_keys", False))
        R["desk_props"](M)
        if preview_phone:
            proxies(preview_phone)
    else:
        phone_stand(M, preview_phone)

    world, strength = R["world"]
    w = bpy.data.worlds.new("world")
    bpy.context.scene.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (*world, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = strength
    R["desk_lights" if DESK else "lights"]()
    apply_modifiers()


def mug(M, m_mug, mx=-0.128, my=0.085, ms=0.76, coaster=True):
    """Mug of coffee, on a cork coaster unless told otherwise."""
    if coaster:
        lathe("coaster", [(0, 0), (0.049, 0), (0.049, 0.005), (0, 0.005)], M["cork"], "mat", radius=0.0012, loc=(mx, my, 0), rest=True).scale = (ms, ms, 0.8)
    lathe("mug", [(0, 0.005), (0.035, 0.005), (0.040, 0.012), (0.041, 0.088), (0.0375, 0.088), (0.0365, 0.014), (0.032, 0.010), (0, 0.010)],
          m_mug, "mat", radius=0.0016, loc=(mx, my, 0), segs=96, rest=True).scale = (ms,) * 3
    lathe("coffee", [(0, 0.074), (0.0370, 0.074)], M["coffee"], "mat", loc=(mx, my, 0), segs=96).scale = (ms,) * 3
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=8, v_segments=4, radius=1)  # placeholder so bmesh has a layer
    bm.clear()
    seg_major, seg_minor, major, minor = 56, 18, 0.022, 0.0052
    ring = []
    for i in range(seg_major):
        a = 2 * math.pi * i / seg_major
        c = Vector((math.cos(a) * major, 0, math.sin(a) * major * 1.15))
        ring.append([bm.verts.new(c + Vector((math.cos(a) * math.cos(b) * minor, math.sin(b) * minor * 1.25, math.sin(a) * math.cos(b) * minor))) for b in [2 * math.pi * k / seg_minor for k in range(seg_minor)]])
    for i in range(seg_major):
        for k in range(seg_minor):
            bm.faces.new((ring[i][k], ring[(i + 1) % seg_major][k], ring[(i + 1) % seg_major][(k + 1) % seg_minor], ring[i][(k + 1) % seg_minor]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(-0.0085, 0, 0), plane_no=(1, 0, 0), clear_inner=True)
    handle = from_bm("mug handle", bm, m_mug, "mat")
    ang = math.radians(205)
    handle.rotation_euler = (0, 0, ang)
    handle.scale = (ms,) * 3
    handle.location = (mx + math.cos(ang) * 0.0475 * ms, my + math.sin(ang) * 0.0475 * ms, 0.049 * ms)


def notebook(M, m_cover, at=(0.168, -0.012), rz=-13.0):
    """Notebook with a pen across it."""
    nb = Matrix.Translation((at[0], at[1], 0)) @ Matrix.Rotation(math.radians(rz), 4, 'Z')
    def on_nb(ob, loc, rz=0.0):
        ob.matrix_world = nb @ Matrix.Translation(loc) @ Matrix.Rotation(rz, 4, 'Z')
    on_nb(box("notebook cover", (0.128, 0.182, 0.0135), (0, 0, 0), m_cover, "mat", bevel=0.0018, rest=True), (0, 0, 0.00675))
    on_nb(box("notebook pages", (0.1235, 0.176, 0.0105), (0, 0, 0), M["pages"], "mat", bevel=0.0003, segs=1), (0.0035, 0, 0.00675))
    on_nb(box("notebook band", (0.0065, 0.1826, 0.0141), (0, 0, 0), M["band"], "mat", bevel=0.0004, segs=2), (0.040, 0, 0.00675))
    pen = lathe("pen", [(0, -0.068), (0.0012, -0.066), (0.0043, -0.052), (0.0043, 0.064), (0.0038, 0.068), (0, 0.068)], M["black"], "mat", radius=0.0006, segs=32)
    pen.matrix_world = nb @ Matrix.Translation((-0.018, 0.004, 0.0135 + 0.0043)) @ Matrix.Rotation(math.radians(24), 4, 'Z') @ Matrix.Rotation(math.radians(90), 4, 'X')
    clip = box("pen clip", (0.0016, 0.036, 0.0012), (0, 0, 0), M["brass"], "mat", bevel=0.0003, segs=1)
    clip.matrix_world = pen.matrix_world @ Matrix.Rotation(math.radians(-90), 4, 'X') @ Matrix.Translation((0, 0.044, 0.0049))


def dome_lamp(M, m_lamp, m_opal, glow, power, lx=-0.215, ly=0.335, ls=0.86):
    """Table lamp with an opal dome, glowing when `power` > 0."""
    lathe("lamp base", [(0, 0), (0.050, 0), (0.050, 0.004), (0.046, 0.008), (0.016, 0.014), (0.0075, 0.030), (0.0060, 0.060), (0.0060, 0.150), (0, 0.150)],
          m_lamp, "props", radius=0.004, loc=(lx, ly, DESK_TOP), rest=True).scale = (ls,) * 3
    lathe("lamp collar", [(0, 0.148), (0.014, 0.148), (0.014, 0.156), (0, 0.156)], m_lamp, "props", radius=0.0015, loc=(lx, ly, DESK_TOP)).scale = (ls,) * 3
    dome = [(0.074 * math.sin(a), 0.156 + 0.070 * math.cos(a)) for a in [math.radians(4 + 86 * k / 20) for k in range(21)]]
    dome = [(0, 0.156 + 0.070)] + dome + [(0.074, 0.152), (0.071, 0.150), (0.071, 0.156)]
    inner = [(0.071 * math.sin(a), 0.156 + 0.067 * math.cos(a)) for a in [math.radians(90 - 86 * k / 20) for k in range(1, 21)]] + [(0, 0.156 + 0.067)]
    lamp = lathe("lamp dome", dome + inner, m_opal, "props", loc=(lx, ly, DESK_TOP), segs=96)
    shadowless(m_opal)  # the bulb inside lights the room through it
    # Brighter low on the dome, near the bulb, than at its crown.
    nt = m_opal.node_tree
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(tc.outputs['Object'], sep.inputs[0])
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    if glow[2] > 0:
        nt.links.new(map_range(nt, sep.outputs['Z'], glow[2], glow[3], 0.156, 0.226), bsdf.inputs['Emission Strength'])
    lamp.scale = (ls,) * 3
    bulb = bpy.data.lights.new("lamp bulb", 'POINT')
    bulb.color = (1.0, 0.55, 0.26)
    bulb.energy = power
    bulb.shadow_soft_size = 0.03
    link(bpy.data.objects.new("lamp bulb", bulb)).location = (lx, ly, DESK_TOP + 0.175 * ls)


def plant(m_planter, px=0.225, py=0.335, ps=0.23, rz=200.0):
    """Potted plant 02 in a planter of our own."""
    parts = import_asset("potted_plant_02")
    root = bpy.data.objects.new("plant root", None)
    link(root)
    for o in parts:
        if o.parent is None:
            o.parent = root
    root.scale = (ps,) * 3
    root.rotation_euler = (0, 0, math.radians(rz))
    root.location = (px, py, DESK_TOP)
    bpy.context.view_layer.update()
    dirt = next(o for o in parts if "dirt" in o.name)
    pot = next(o for o in parts if o.name.endswith("pot"))
    leaves = next(o for o in parts if "leaves" in o.name)
    dlo, dhi = bounds([dirt])
    plo, phi = bounds([pot])
    centre = ((plo.x + phi.x) / 2, (plo.y + phi.y) / 2)
    rad = max(phi.x - plo.x, phi.y - plo.y) / 2
    top = phi.z - DESK_TOP
    print("PLANT pot radius %.3f top %.3f dirt top %.3f" % (rad, top, dhi.z - DESK_TOP))
    bpy.data.objects.remove(pot)
    for o in (dirt, leaves):
        o["bake"] = "props"
        o.visible_shadow = True
    r0, r1, h = rad * 0.86, rad * 1.02, top + 0.004
    lathe("planter", [(0, 0), (r0, 0), (r1, h), (r1 - 0.004, h), (r0 - 0.003, 0.006), (0, 0.006)], m_planter, "props", radius=0.003,
          loc=(centre[0], centre[1], DESK_TOP), segs=96, rest=True)
    lm = leaves.data.materials[0]
    lb = next(n for n in lm.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    lb.inputs['Subsurface Weight'].default_value = 0.0
    src = lb.inputs['Base Color'].links[0].from_socket
    hsv = lm.node_tree.nodes.new('ShaderNodeHueSaturation')
    hsv.inputs['Saturation'].default_value = 1.1
    hsv.inputs['Value'].default_value = 0.8
    lm.node_tree.links.new(src, hsv.inputs['Color'])
    lm.node_tree.links.new(hsv.outputs[0], lb.inputs['Base Color'])


def props_classic(M):
    """Warm Desk and Daylight Desk: mug, notebook, mushroom lamp, plant."""
    m_lamp = M["brass"] if R["lamp"] == "brass" else plain("lamp enamel", R["lamp"], rough=0.4)
    m_opal = plain("opal", R["dome"][0], rough=0.35, emit=(R["dome"][1], 1.0) if R["dome"][2] > 0 else None)
    m_mug = plain("stoneware", R["mug"][0], rough=0.55, speckle=(900.0, 0.5, R["mug"][1]))
    m_planter = plain("planter", R["planter"][0], rough=0.7, speckle=(1200.0, 0.4, R["planter"][1]))
    if R["cover"] == "leather":
        m_leather = leather("leather", "fabric_leather_01", 0.5, 0.62, 1.05, (0.42, 0.7))
    else:
        m_leather = cloth("cover linen", "rough_linen", 0.12, [(0.1, tuple(c * 0.55 for c in R["cover"])), (0.6, R["cover"])], strength=0.5)
    mug(M, m_mug)
    notebook(M, m_leather)
    dome_lamp(M, m_lamp, m_opal, R["dome"], R["bulb"])
    plant(m_planter)


def area(name, loc, target, size, colour, power, spread=180.0):
    l = bpy.data.lights.new(name, 'AREA')
    l.shape = 'RECTANGLE'
    l.size, l.size_y = size
    l.color = colour
    l.energy = power
    l.spread = math.radians(spread)
    ob = bpy.data.objects.new(name, l)
    ob.location = loc
    ob.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    link(ob)
    ob.visible_camera = False
    return ob


def lights_walnut():
    # A large soft source front left and high: the room's evening key.
    area("key", (-0.95, -0.85, 0.95), (0.0, 0.1, 0.05), (1.1, 0.8), (1.0, 0.86, 0.72), 13.0)
    # A strip washing down the slats from above, so each one catches an edge.
    area("wash", (0.0, WALL_Y - 0.16, 1.05), (0.0, WALL_Y - 0.02, 0.2), (2.2, 0.06), (1.0, 0.70, 0.44), 14.0, spread=100.0)
    # A little cool light from the right, against all the warmth.
    area("cool", (1.25, -0.5, 0.55), (0.1, 0.1, 0.1), (0.7, 0.9), (0.62, 0.75, 1.0), 4.5)


def window_sun(aim, toward, energy, colour, angle, opening, bars, far=1.1):
    """A sun through a window that is never seen itself: only its shadow pattern reaches the room.
    `bars` are (size, offset) pairs in the window's own plane, x across and y up."""
    aim, toward = Vector(aim), Vector(toward).normalized()  # from the scene to the sun
    sun = bpy.data.lights.new("sun", 'SUN')
    sun.energy = energy
    sun.color = colour
    sun.angle = math.radians(angle)
    ob = link(bpy.data.objects.new("sun", sun))
    ob.rotation_euler = (-toward).to_track_quat('-Z', 'Y').to_euler()
    m = plain("window", (0.5, 0.5, 0.5), rough=0.9)
    frame = Matrix.Translation(aim + toward * far) @ toward.to_track_quat('Z', 'Y').to_matrix().to_4x4()
    def bar(name, size, at):
        b = box(name, size, (0, 0, 0), m, None, bevel=0.0)
        b.matrix_world = frame @ Matrix.Translation(at)
        b.visible_camera = False
        b.visible_diffuse = False
        b.visible_glossy = False
    w, h = opening
    for sx in (-1, 1):
        bar(f"window side {sx}", (1.6, 3.4, 0.01), (sx * (w / 2 + 0.8), 0, 0))
        bar(f"window end {sx}", (w, 1.6, 0.01), (0, sx * (h / 2 + 0.8), 0))
    for i, (size, at) in enumerate(bars):
        bar(f"window bar {i}", size, at)
    return ob


def lights_oak():
    # Morning sun from the front right through a louvred window: its stripes, the plant's leaves
    # and the phone's own shadow fall on the wall and desk behind the phone, where the cameras look.
    w, h = 0.80, 0.62
    bars = [((0.022, h, 0.03), (0.03, 0, 0))] + [((w, 0.044, 0.004), (0, -h / 2 + (i + 0.5) * h / 6, 0)) for i in range(6)]
    window_sun(SUN_AIM, SUN_DIR, 15.0, (1.0, 0.93, 0.82), 2.2, (w, h), bars)
    # The sky through the same window, and the pale room giving it back.
    area("sky", (1.1, -0.9, 0.9), (0.0, 0.1, 0.1), (1.3, 1.1), (0.80, 0.88, 1.0), 16.0)
    area("fill", (-0.9, -1.2, 0.8), (0.0, 0.1, 0.1), (1.2, 1.0), (1.0, 0.97, 0.93), 4.0)


def lights_concrete():
    # Late-morning sun from the left through a four-pane window: a warm patch with its cross
    # thrown across the board-formed wall behind the phone.
    w, h = 0.40, 0.50
    bars = [((0.025, h, 0.04), (0, 0, 0)), ((w, 0.025, 0.04), (0, 0.04, 0))]
    window_sun((0.12, 0.49, 0.17), (-0.70, -0.42, 0.58), 16.0, (1.0, 0.80, 0.58), 1.6, (w, h), bars)
    # Daylight from the same side, and the grey room returning a little.
    area("window", (-1.25, -0.35, 0.75), (0.0, 0.15, 0.1), (1.0, 1.2), (0.90, 0.94, 1.0), 10.0)
    area("fill", (0.9, -1.1, 0.6), (0.0, 0.1, 0.1), (1.0, 0.8), (1.0, 0.98, 0.95), 2.0)


def lights_obsidian():
    # A narrow warm spot from above front left, a gallery light: a pool on the leather and the phone,
    # the rest of the room falling away into dark.
    spot("key", (-0.30, -0.42, 0.95), (0.0, 0.03, 0.0), 22.0, 0.35, 0.04, (1.0, 0.88, 0.74), 30.0)
    # Light grazing down the flutes from the top of the wall, so each one turns.
    area("graze", (0.0, WALL_Y - 0.10, 1.0), (0.0, WALL_Y - 0.005, 0.25), (2.0, 0.05), (1.0, 0.80, 0.60), 5.5, spread=60.0)
    # A cool edge from the back right.
    area("rim", (0.95, 0.25, 0.45), (0.0, 0.15, 0.08), (0.4, 0.6), (0.60, 0.72, 1.0), 3.2)
    # Soft pools on the mug and the vases, or black things on black are lost.
    spot("left pool", (-0.60, -0.42, 0.80), (-0.14, 0.09, 0.03), 18.0, 0.9, 0.08, (1.0, 0.86, 0.70), 4.5)
    spot("right pool", (0.70, -0.40, 0.85), (0.29, 0.34, 0.08), 22.0, 0.9, 0.08, (1.0, 0.88, 0.74), 12.0)


def lights_loft():
    # Low golden sun from the right through Venetian blinds: long warm stripes across wall and desk.
    w, h = 0.95, 0.80
    bars = [((w, 0.034, 0.003), (0, -h / 2 + (i + 0.5) * h / 14, 0)) for i in range(14)]
    window_sun((0.02, 0.32, 0.12), (0.86, -0.30, 0.34), 9.5, (1.0, 0.66, 0.38), 1.0, (w, h), bars)
    area("bounce", (-0.4, -1.3, 0.25), (0.0, 0.1, 0.1), (1.4, 0.6), (1.0, 0.82, 0.66), 5.0)
    area("sky", (1.3, -0.6, 0.9), (0.0, 0.1, 0.1), (0.8, 0.8), (0.72, 0.80, 1.0), 3.0)


def lights_midnight():
    # Two scallops down the dark wall, amber at the left and indigo at the right.
    spot("amber wash", (-0.34, WALL_Y - 0.05, 0.62), (-0.34, WALL_Y, -0.2), 50.0, 0.3, 0.015, (1.0, 0.52, 0.18), 15.0)
    spot("indigo wash", (0.40, WALL_Y - 0.05, 0.62), (0.40, WALL_Y, -0.2), 50.0, 0.3, 0.015, (0.34, 0.38, 1.0), 30.0)
    # Just enough cool light from the front to read the desk.
    area("fill", (0.2, -1.2, 0.55), (0.0, 0.1, 0.05), (1.0, 0.7), (0.80, 0.85, 1.0), 2.4)


def spot(name, loc, target, size_deg, blend, radius, colour, power):
    l = bpy.data.lights.new(name, 'SPOT')
    l.spot_size = math.radians(size_deg)
    l.spot_blend = blend
    l.shadow_soft_size = radius
    l.color = colour
    l.energy = power
    ob = bpy.data.objects.new(name, l)
    ob.location = loc
    ob.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    link(ob)
    ob.visible_camera = False
    return ob


def plaster_white():
    m, nt, bsdf = new_mat("wall plaster")
    uv = coords(nt, 0.9)
    d = image(nt, "beige_wall_001", "diff")
    nt.links.new(uv, d.inputs[0])
    col, lum = ramp(nt, d.outputs[0], [(0.25, (0.60, 0.57, 0.52)), (0.75, (0.80, 0.78, 0.74))])
    nt.links.new(col, bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.88
    bump(nt, bsdf, lum, 0.35, 0.0015)
    return m


def textured(name, asset, size, stops, rough, height=0.3, kind="diff", coat=0.0):
    """A Poly Haven surface, its colour remapped by `stops`, relief from its displacement map."""
    m, nt, bsdf = new_mat(name)
    uv = coords(nt, size)
    d = image(nt, asset, kind)
    nt.links.new(uv, d.inputs[0])
    col, _ = ramp(nt, d.outputs[0], stops)
    nt.links.new(col, bsdf.inputs['Base Color'])
    r = image(nt, asset, "rough", False)
    nt.links.new(uv, r.inputs[0])
    nt.links.new(map_range(nt, r.outputs[0], *rough), bsdf.inputs['Roughness'])
    h = image(nt, asset, "disp", False)
    nt.links.new(uv, h.inputs[0])
    bump(nt, bsdf, h.outputs[0], height, 0.002)
    bsdf.inputs['Coat Weight'].default_value = coat
    return m


def concrete_wall():
    return textured("wall concrete", "concrete_slab_wall", 1.7, [(0.27, (0.17, 0.168, 0.162)), (0.49, (0.52, 0.51, 0.49))], (0.7, 0.95), 1.2)


def concrete_desk():
    return textured("desk concrete", "concrete_floor_02", 1.1, [(0.08, (0.13, 0.128, 0.122)), (0.32, (0.30, 0.295, 0.285))], (0.42, 0.7), 0.12, coat=0.08)


def slate_desk():
    """Honed dark slate: near black, a faint cleft and grain."""
    m, nt, bsdf = new_mat("desk slate")
    tc = nt.nodes.new('ShaderNodeTexCoord')
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value = 9.0
    n.inputs['Detail'].default_value = 12
    n.inputs['Roughness'].default_value = 0.62
    n.inputs['Distortion'].default_value = 0.4
    nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
    fine = nt.nodes.new('ShaderNodeTexNoise')
    fine.inputs['Scale'].default_value = 900.0
    fine.inputs['Detail'].default_value = 4
    nt.links.new(tc.outputs['Object'], fine.inputs['Vector'])
    col, _ = ramp(nt, n.outputs['Fac'], [(0.35, (0.040, 0.042, 0.046)), (0.65, (0.075, 0.077, 0.082))])
    nt.links.new(col, bsdf.inputs['Base Color'])
    nt.links.new(map_range(nt, fine.outputs['Fac'], 0.42, 0.62), bsdf.inputs['Roughness'])
    mix = nt.nodes.new('ShaderNodeMath')
    mix.operation = 'MULTIPLY_ADD'
    mix.inputs[1].default_value = 0.15
    nt.links.new(fine.outputs['Fac'], mix.inputs[0])
    nt.links.new(n.outputs['Fac'], mix.inputs[2])
    bump(nt, bsdf, mix.outputs[0], 0.12, 0.0006)
    return m


def charcoal_desk():
    return textured("desk charcoal", "black_oak_veneer", 1.0, [(0.10, (0.012, 0.012, 0.013)), (0.15, (0.045, 0.044, 0.045))], (0.45, 0.62), 0.25, coat=0.05)


def plaster_warm():
    m, nt, bsdf = new_mat("wall plaster")
    uv = coords(nt, 0.9)
    d = image(nt, "beige_wall_001", "diff")
    nt.links.new(uv, d.inputs[0])
    col, lum = ramp(nt, d.outputs[0], [(0.25, (0.58, 0.52, 0.44)), (0.75, (0.76, 0.70, 0.61))])
    nt.links.new(col, bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.9
    tc = nt.nodes.new('ShaderNodeTexCoord')
    n = nt.nodes.new('ShaderNodeTexNoise')
    n.inputs['Scale'].default_value = 40.0
    n.inputs['Detail'].default_value = 10
    n.inputs['Roughness'].default_value = 0.6
    nt.links.new(tc.outputs['Object'], n.inputs['Vector'])
    bump(nt, bsdf, n.outputs['Fac'], 0.35, 0.002)
    return m


def plaster_dark():
    return textured("wall plaster dark", "grey_plaster_02", 1.4, [(0.13, (0.030, 0.030, 0.032)), (0.35, (0.085, 0.083, 0.082))], (0.75, 0.95), 0.35)


def felt_charcoal():
    return cloth("mat felt", "poly_wool_herringbone", 0.11, [(0.10, (0.008, 0.008, 0.009)), (0.32, (0.040, 0.040, 0.042))], strength=1.0)


def leather_black():
    m, nt, bsdf = new_mat("mat leather")
    uv = coords(nt, 0.4)
    d = image(nt, "brown_leather", "albedo")
    nt.links.new(uv, d.inputs[0])
    col, _ = ramp(nt, d.outputs[0], [(0.02, (0.010, 0.010, 0.011)), (0.045, (0.030, 0.029, 0.029))])
    nt.links.new(col, bsdf.inputs['Base Color'])
    r = image(nt, "brown_leather", "rough", False)
    nt.links.new(uv, r.inputs[0])
    nt.links.new(map_range(nt, r.outputs[0], 0.48, 0.7), bsdf.inputs['Roughness'])
    h = image(nt, "brown_leather", "disp", False)
    nt.links.new(uv, h.inputs[0])
    bump(nt, bsdf, h.outputs[0], 0.5, 0.0004)
    bsdf.inputs['Sheen Weight'].default_value = 0.1
    return m


def print_art(name, paper, disc, ring):
    """A plain art print on UVs: paper, a disc, a thin offset ring."""
    m, nt, bsdf = new_mat(name)
    tc = nt.nodes.new('ShaderNodeTexCoord')
    def circle(c, r, soft):
        d = nt.nodes.new('ShaderNodeVectorMath')
        d.operation = 'DISTANCE'
        d.inputs[1].default_value = (*c, 0)
        nt.links.new(tc.outputs['UV'], d.inputs[0])
        return map_range(nt, d.outputs['Value'], 1.0, 0.0, r - soft, r + soft)
    col = nt.nodes.new('ShaderNodeMix')
    col.data_type = 'RGBA'
    col.inputs[6].default_value = (*paper, 1)
    col.inputs[7].default_value = (*disc, 1)
    nt.links.new(circle((0.5, 0.58), 0.25, 0.003), col.inputs[0])
    edge = nt.nodes.new('ShaderNodeMath')
    edge.operation = 'SUBTRACT'
    nt.links.new(circle((0.42, 0.36), 0.20, 0.002), edge.inputs[0])
    nt.links.new(circle((0.42, 0.36), 0.192, 0.002), edge.inputs[1])
    col2 = nt.nodes.new('ShaderNodeMix')
    col2.data_type = 'RGBA'
    nt.links.new(col.outputs[2], col2.inputs[6])
    col2.inputs[7].default_value = (*ring, 1)
    nt.links.new(edge.outputs[0], col2.inputs[0])
    nt.links.new(col2.outputs[2], bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.85
    return m


# ---------- props of the new rooms ----------

def place(name, x, y, s, rz, z=None, group="props"):
    """A Poly Haven model standing at (x, y), scaled and turned about its own origin."""
    parts = import_asset(name)
    root = bpy.data.objects.new(name + " root", None)
    link(root)
    for o in parts:
        if o.parent is None:
            o.parent = root
    root.scale = (s,) * 3
    root.rotation_euler = (0, 0, math.radians(rz))
    root.location = (x, y, DESK_TOP if z is None else z)
    bpy.context.view_layer.update()
    meshes = [o for o in parts if o.type == 'MESH']
    for o in meshes:
        o["bake"] = group
        o.visible_shadow = True
    return meshes


def drop_faces(objs, contains):
    """Deletes the faces of `objs` whose material name contains `contains`. For glass:
    an atlas can't hold see-through surfaces, and a transparent face bakes solid black."""
    keep = []
    for o in objs:
        idx = {i for i, s in enumerate(o.material_slots) if s.material and contains in s.material.name}
        if not idx:
            keep.append(o)
            continue
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in idx], context='FACES')
        empty = not bm.faces
        if not empty:
            bm.to_mesh(o.data)
            keep.append(o)
        bm.free()
        if empty:
            bpy.data.objects.remove(o)
    return keep


def restyle(objs, contains, colour=None, rough=None, metal=None, emit=None):
    """Changes the materials of `objs` whose names contain `contains`."""
    for o in objs:
        for slot in o.material_slots:
            m = slot.material
            if not m or contains not in m.name:
                continue
            nt = m.node_tree
            bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
            for key, val in (('Base Color', colour), ('Roughness', rough), ('Metallic', metal)):
                if val is None:
                    continue
                for l in list(bsdf.inputs[key].links):
                    nt.links.remove(l)
                bsdf.inputs[key].default_value = (*val, 1) if key == 'Base Color' else val
            if emit:
                for l in list(bsdf.inputs['Emission Color'].links):
                    nt.links.remove(l)
                bsdf.inputs['Emission Color'].default_value = (*emit[0], 1)
                bsdf.inputs['Emission Strength'].default_value = emit[1]


def assign(objs, mat):
    for o in objs:
        o.data.materials.clear()
        o.data.materials.append(mat)


def anglepoise(x, y, s, rz, colour, metal, power):
    """The arm lamp on a weighted round base; its head aimed down in front of it."""
    base_r, base_h = 0.064, 0.016
    m_base = plain("lamp base", colour, rough=0.35 if metal else 0.45, metal=1.0 if metal else 0.0)
    lathe("lamp base", [(0, 0), (base_r, 0), (base_r, base_h - 0.004), (base_r - 0.006, base_h), (0, base_h)], m_base, "props",
          radius=0.003, loc=(x, y, DESK_TOP), segs=96, rest=True)
    parts = place("desk_lamp_arm_01", x, y, s, rz, z=DESK_TOP + base_h)
    restyle(parts, "desk_lamp_arm_01", colour=colour, rough=0.32 if metal else 0.4, metal=1.0 if metal else 0.0)
    lit = power > 0
    restyle(parts, "_light", colour=(0.9, 0.88, 0.84), emit=((1.0, 0.72, 0.45), 6.0 if lit else 0.0))
    if lit:
        rot = Matrix.Rotation(math.radians(rz), 4, 'Z')
        at = Vector((x, y, DESK_TOP + base_h))
        head = at + rot @ (Vector((0, 0.177, 0.68)) * s)
        aim = at + rot @ (Vector((0, 0.42, 0.0)) * s)
        spot("lamp head", head, aim, 70.0, 0.5, 0.02, (1.0, 0.70, 0.42), power)
    return parts


def globe_lamp(m_base, glow, power, x=-0.215, y=0.335, base_r=0.042, base_h=0.062, r=0.066):
    """An opal globe on a short solid base, about 20 cm tall."""
    lathe("lamp base", [(0, 0), (base_r, 0), (base_r, base_h), (0, base_h)], m_base, "props", radius=0.0025, loc=(x, y, DESK_TOP), segs=96, rest=True)
    neck_h = 0.010
    lathe("lamp neck", [(0, base_h - 0.001), (0.013, base_h - 0.001), (0.013, base_h + neck_h), (0, base_h + neck_h)], m_base, "props",
          radius=0.0015, loc=(x, y, DESK_TOP), segs=64)
    zc = base_h + neck_h + r - 0.006
    prof = [(r * math.sin(a), zc - r * math.cos(a)) for a in [math.radians(14 + 166 * k / 40) for k in range(41)]] + [(0, zc + r)]
    prof = [(0, zc - r * math.cos(math.radians(14)))] + prof
    m_opal = plain("opal", (0.9, 0.88, 0.84), rough=0.3, emit=(glow, 1.0) if power > 0 else None)
    if power > 0:
        nt = m_opal.node_tree
        tc = nt.nodes.new('ShaderNodeTexCoord')
        sep = nt.nodes.new('ShaderNodeSeparateXYZ')
        nt.links.new(tc.outputs['Object'], sep.inputs[0])
        bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
        nt.links.new(map_range(nt, sep.outputs['Z'], 0.9, 0.55, zc - r, zc + r), bsdf.inputs['Emission Strength'])
    globe = lathe("lamp globe", prof, m_opal, "props", loc=(x, y, DESK_TOP), segs=96)
    shadowless(m_opal)
    if power > 0:
        bulb = bpy.data.lights.new("lamp bulb", 'POINT')
        bulb.color = glow
        bulb.energy = power
        bulb.shadow_soft_size = 0.035
        link(bpy.data.objects.new("lamp bulb", bulb)).location = (x, y, DESK_TOP + zc)


def picture_frame(x, y, s, rz, frame_colour, art):
    parts = place("standing_picture_frame_02", x, y, s, rz)
    restyle(parts, "standing_picture_frame_02", colour=frame_colour, rough=0.5)
    parts = drop_faces(parts, "_glass")
    for o in parts:
        for slot in o.material_slots:
            if slot.material and "_artwork" in slot.material.name:
                slot.material = art
    return parts


def stitches(hx, hy, centre, inset, pitch, mat):
    """A stitched seam round the mat's edge."""
    cx, cy = centre
    ax, ay = hx - inset, hy - inset
    runs = [((-ax, -ay), (ax, -ay)), ((ax, -ay), (ax, ay)), ((ax, ay), (-ax, ay)), ((-ax, ay), (-ax, -ay))]
    bm = bmesh.new()
    for (x0, y0), (x1, y1) in runs:
        length = math.hypot(x1 - x0, y1 - y0)
        n = int(length / pitch)
        ang = math.atan2(y1 - y0, x1 - x0)
        for i in range(n):
            t = (i + 0.5) / n
            geom = bmesh.ops.create_cube(bm, size=1.0)
            vs = geom['verts']
            bmesh.ops.scale(bm, vec=(pitch * 0.62, 0.0009, 0.0005), verts=vs)
            bmesh.ops.rotate(bm, cent=(0, 0, 0), matrix=Matrix.Rotation(ang, 3, 'Z'), verts=vs)
            bmesh.ops.translate(bm, vec=(cx + x0 + (x1 - x0) * t, cy + y0 + (y1 - y0) * t, 0.0001), verts=vs)
    return from_bm("mat stitches", bm, mat, "mat", flat_faces=True)


def fluted(name, x0, x1, z0, z1, pitch, depth, mat, group):
    """Half-round flutes standing proud of the wall, as one corrugated sheet."""
    n_flutes = int(round((x1 - x0) / pitch))
    seg = 14
    xs, ys = [], []
    for f in range(n_flutes):
        for k in range(seg):
            u = k / seg
            xs.append(x0 + (f + u) * pitch)
            ys.append(WALL_Y - depth * math.sin(math.pi * u) ** 0.8)
    xs.append(x1)
    ys.append(WALL_Y)
    bm = bmesh.new()
    lo = [bm.verts.new((x, y, z0)) for x, y in zip(xs, ys)]
    hi = [bm.verts.new((x, y, z1)) for x, y in zip(xs, ys)]
    for i in range(len(xs) - 1):
        bm.faces.new((lo[i], lo[i + 1], hi[i + 1], hi[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.faces.ensure_lookup_table()
    if bm.faces[len(bm.faces) // 2].normal.y > 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    return from_bm(name, bm, mat, group, sharp_deg=60)


def stoneware(name, colour, dark):
    return plain(name, colour, rough=0.55, speckle=(900.0, 0.5, dark))


def props_concrete(M):
    mug(M, stoneware("stoneware", (0.80, 0.79, 0.76), (0.35, 0.33, 0.30)))
    notebook(M, cloth("cover linen", "rough_linen", 0.12, [(0.1, (0.012, 0.012, 0.013)), (0.6, (0.05, 0.05, 0.055))], strength=0.5))
    globe_lamp(textured("lamp concrete", "brushed_concrete_03", 0.3, [(0.09, (0.20, 0.198, 0.19)), (0.15, (0.42, 0.41, 0.40))], (0.6, 0.85), 0.4), (1.0, 0.62, 0.32), 1.8)
    picture_frame(0.165, 0.42, 1.0, -98.0, (0.40, 0.27, 0.15), print_art("print", (0.80, 0.77, 0.70), (0.55, 0.22, 0.10), (0.08, 0.08, 0.08)))
    aloe = place("potted_plant_04", 0.285, 0.33, 0.95, 30.0)
    restyle([o for o in aloe if o.name.endswith("pot")], "potted_plant_04", colour=(0.62, 0.60, 0.57), rough=0.6)


def props_obsidian(M):
    mug(M, stoneware("stoneware", (0.055, 0.053, 0.052), (0.14, 0.13, 0.125)), coaster=False)
    notebook(M, leather("cover leather", "fabric_leather_01", 0.5, 0.34, 0.35, (0.42, 0.66)))
    dome_lamp(M, plain("lamp enamel", (0.014, 0.014, 0.015), rough=0.38), plain("opal", (0.9, 0.84, 0.74), rough=0.35, emit=((1.0, 0.6, 0.3), 1.0)),
              ((0.9, 0.84, 0.74), (1.0, 0.6, 0.3), 0.40, 0.17), 1.6)
    brass = place("brass_vase_03", 0.25, 0.375, 0.8, 0.0)
    restyle(brass, "brass_vase_03", colour=(0.62, 0.43, 0.20), rough=0.34, metal=1.0)
    vase = place("ceramic_vase_04", 0.335, 0.335, 0.5, 140.0)
    restyle(vase, "ceramic_vase_04", colour=(0.075, 0.071, 0.068), rough=0.6)


def props_loft(M):
    mug(M, stoneware("stoneware", (0.74, 0.70, 0.62), (0.32, 0.26, 0.20)))
    notebook(M, leather("cover leather", "fabric_leather_01", 0.5, 0.95, 1.1, (0.42, 0.68)))
    globe_lamp(M["brass"], (1.0, 0.62, 0.32), 0.9)
    plant(stoneware("planter", (0.42, 0.20, 0.11), (0.25, 0.11, 0.06)))
    brass = place("brass_vase_03", 0.115, 0.43, 0.9, 0.0)
    restyle(brass, "brass_vase_03", colour=(0.83, 0.58, 0.28), rough=0.3, metal=1.0)


def props_midnight(M):
    mug(M, stoneware("stoneware", (0.06, 0.06, 0.065), (0.15, 0.15, 0.15)))
    notebook(M, cloth("cover linen", "rough_linen", 0.12, [(0.1, (0.025, 0.025, 0.03)), (0.6, (0.09, 0.09, 0.10))], strength=0.5))
    dome_lamp(M, plain("lamp enamel", (0.02, 0.02, 0.022), rough=0.4), plain("opal", (0.9, 0.82, 0.7), rough=0.35, emit=((1.0, 0.55, 0.24), 1.0)),
              ((0.9, 0.82, 0.7), (1.0, 0.55, 0.24), 0.50, 0.22), 2.4)
    vase = place("ceramic_vase_04", 0.20, 0.41, 0.72, 160.0)
    restyle(vase, "ceramic_vase_04", colour=(0.16, 0.155, 0.15), rough=0.6)
    aloe = place("potted_plant_04", 0.295, 0.33, 0.95, -20.0)
    restyle([o for o in aloe if o.name.endswith("pot")], "potted_plant_04", colour=(0.045, 0.045, 0.048), rough=0.55)


# ---------- the desk arrangement ----------
# Everything stands clear of where devices go: x -0.30..0.32 from the desk's front to y = 0.20.

def desk_stand(M):
    """The phone's charging stand, for the engine to put under whichever phone is there. No ray
    from anything else meets it, so its shadow and reflection aren't baked where it isn't."""
    before = set(bpy.data.objects)
    alu, rubber = M["alu"].copy(), M["rubber"].copy()
    alu.name, rubber.name = "STAND alu", "STAND rubber"
    by = 0.18 * PHONE_UNIT
    lathe("stand pad", [(0, 0.0), (0.0300, 0.0), (0.0300, 0.0008)], rubber, "props", loc=(0, by, 0), rest=True)
    lathe("stand base", [(0, 0.0008), (0.0315, 0.0008), (0.0315, 0.0035), (0, 0.0035)], alu, "props", radius=0.0008, loc=(0, by, 0))
    puck_front, puck_t = 0.059 * PHONE_UNIT, 0.044 * PHONE_UNIT
    lathe("stand puck", [(0, 0), (0.0176, 0), (0.0176, puck_t), (0, puck_t)], alu, "props", radius=0.0007,
          loc=(0, puck_front, PHONE_Z), rot=(math.radians(-90), 0, 0))
    lathe("stand puck face", [(0, -0.0006), (0.0166, -0.0006), (0.0166, 0.0), (0, 0.0)], rubber, "props",
          loc=(0, puck_front, PHONE_Z), rot=(math.radians(-90), 0, 0))
    knuckle_y = puck_front + puck_t + 0.044 * PHONE_UNIT
    lathe("stand barrel", [(0, -0.0055), (0.0029, -0.0055), (0.0029, 0.0055), (0, 0.0055)], alu, "props", radius=0.0005,
          loc=(0, knuckle_y, PHONE_Z), rot=(0, math.radians(90), 0))
    box("stand collar", (0.0087, knuckle_y - puck_front - puck_t + 0.001, 0.0054), (0, (puck_front + puck_t + knuckle_y) / 2, PHONE_Z), alu, "props", bevel=0.0005)
    s0, s1 = Vector((0, by + 0.08 * PHONE_UNIT, 0.0025)), Vector((0, knuckle_y, PHONE_Z))
    stem = s1 - s0
    box("stand stem", (0.0102, 0.0027, stem.length), (s0 + s1) / 2, alu, "props", bevel=0.0008, rot=(-math.atan2(stem.y, stem.z), 0, 0))
    for o in set(bpy.data.objects) - before:
        o.location += STAND_AT
        o["density"] = 1.5
    for m in (alu, rubber):
        unseen(m)


def slab(name, w, d, r, low, top, mat, edge, at=(0, 0), segs=5, rounds=3, faces=None):
    """A flat plate with round corners, its under side at `low(y)` and its top at `top(y)`, the
    top's edge rounded by `edge`. `faces`: the top's own material."""
    bm = bmesh.new()

    def ring(inset, z):
        c = max(r - inset, 1e-5)
        pts = []
        for sx, sy, a0 in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
            for k in range(segs + 1):
                a = math.radians(a0 + 90 * k / segs)
                x, y = at[0] + sx * (w / 2 - r) + c * math.cos(a), at[1] + sy * (d / 2 - r) + c * math.sin(a)
                pts.append(bm.verts.new((x, y, z(y))))
        return pts
    rings = [ring(0.0, low)]
    for k in range(rounds + 1):
        a = math.pi / 2 * k / rounds
        rings.append(ring(edge * (1 - math.cos(a)), lambda y, a=a: top(y) - edge * (1 - math.sin(a))))
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))
    lid = bm.faces.new(rings[-1])
    if faces:
        lid.material_index = 1
    ob = from_bm(name, bm, mat, "props", flat_faces=True)
    if faces:
        ob.data.materials.append(faces)
    return ob


def key_paint(name, colour, rough, ink=None, slot=None, metal=0.0):
    """A keyboard's surface with keyboard_map.png on it: a key's legend in `ink`, or on the metal
    between the keys the dark `slot` round each."""
    m, nt, bsdf = new_mat(name)
    uv = nt.nodes.new('ShaderNodeUVMap')
    uv.uv_map = "UVMap"
    n = nt.nodes.new('ShaderNodeTexImage')
    n.image = bpy.data.images.load(os.path.join(HERE, "keyboard_map.png"), check_existing=True)
    n.image.colorspace_settings.name = 'Non-Color'
    nt.links.new(uv.outputs[0], n.inputs[0])
    part = nt.nodes.new('ShaderNodeSeparateColor')
    nt.links.new(n.outputs[0], part.inputs[0])
    mix = nt.nodes.new('ShaderNodeMix')
    mix.data_type = 'RGBA'
    mix.inputs[6].default_value = (*colour, 1)
    mix.inputs[7].default_value = (*(slot or ink), 1)
    nt.links.new(part.outputs[1 if slot else 0], mix.inputs[0])
    nt.links.new(mix.outputs[2], bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = rough
    bsdf.inputs['Metallic'].default_value = metal
    return m


def desk_keyboard(dark):
    """A display's keyboard and trackpad, where they are for a display at the origin; the engine
    puts them before whichever display is there, and leaves them out without one."""
    from keyboard_map import keys, W, D
    before = set(bpy.data.objects)
    mm = 0.001
    x0, y0 = -W / 2 * mm - 0.03, KEYS_Y - D / 2 * mm
    metal = (0.10, 0.10, 0.105) if dark else (0.78, 0.78, 0.79)
    alu = plain("keyboard alu", metal, rough=0.5, metal=1.0)
    deck = key_paint("keyboard deck", metal, 0.5, slot=(0.004, 0.004, 0.004), metal=1.0)
    cap = key_paint("key caps", (0.012, 0.012, 0.013) if dark else (0.78, 0.78, 0.78), 0.5, ink=(0.62, 0.62, 0.62) if dark else (0.10, 0.10, 0.105))

    def top(y):  # the wedge both are
        return (4.9 + (y - y0) / mm / D * 6.0) * mm

    def under(y):
        return 0.0006
    slab("keyboard", W * mm, D * mm, 0.0075, under, top, alu, 0.0007, at=(x0 + W / 2 * mm, KEYS_Y), segs=8, faces=deck)
    for x, y, w, d, _ in keys():
        slab("key", w * mm, d * mm, 0.0016 if d > 9 else 0.0012, lambda v: top(v) - 0.0004, lambda v: top(v) + 0.0011, cap, 0.0003,
             at=(x0 + (x + w / 2) * mm, y0 + (y + d / 2) * mm), segs=3, rounds=2)
    for o in set(bpy.data.objects) - before:  # the picture lies flat on all of it
        uv = o.data.uv_layers.new(name="UVMap").uv
        for l in o.data.loops:
            v = o.data.vertices[l.vertex_index].co
            uv[l.index].vector = ((v.x - x0) / mm / W, (v.y - y0) / mm / D)
    pad = x0 + W * mm + 0.022 + 0.08
    glass = plain("trackpad glass", (0.02, 0.02, 0.021) if dark else (0.74, 0.74, 0.745), rough=0.38)
    slab("trackpad", 0.160, D * mm, 0.0085, under, lambda v: top(v) - 0.0004, alu, 0.0003, at=(pad, KEYS_Y), segs=8)
    slab("trackpad top", 0.1588, D * mm - 0.0012, 0.0080, lambda v: top(v) - 0.0006, top, glass, 0.0003, at=(pad, KEYS_Y), segs=8)
    for o in set(bpy.data.objects) - before:
        o["own_only"] = True
        o["density"] = 1.6


def unseen(m):
    """Only the camera (and the bake) sees the material: every other ray passes through."""
    nt = m.node_tree
    out = next(n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL')
    src = out.inputs['Surface'].links[0].from_socket
    path = nt.nodes.new('ShaderNodeLightPath')
    total = None
    for ray in ('Is Shadow Ray', 'Is Diffuse Ray', 'Is Glossy Ray'):
        if total is None:
            total = path.outputs[ray]
            continue
        add = nt.nodes.new('ShaderNodeMath')
        add.operation = 'MAXIMUM'
        nt.links.new(total, add.inputs[0])
        nt.links.new(path.outputs[ray], add.inputs[1])
        total = add.outputs[0]
    clear = nt.nodes.new('ShaderNodeBsdfTransparent')
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(total, mix.inputs[0])
    nt.links.new(src, mix.inputs[1])
    nt.links.new(clear.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs['Surface'])


def proxies(kind):
    """Stand-in devices for a look, never baked: `laptop`, `pair` with a phone at its right,
    or a `display` with its keyboard."""
    if kind != "pair":  # the stand is a phone's
        for o in bpy.data.objects:
            if o.name.startswith("stand "):
                o.hide_render = True
    if kind != "display":
        for o in bpy.data.objects:
            if o.get("own_only"):
                o.hide_render = True
    if kind == "empty":
        return
    body = plain("proxy body", (0.30, 0.30, 0.31), rough=0.35, metal=1.0)
    keys = plain("proxy keys", (0.012, 0.012, 0.013), rough=0.5)
    glow = plain("proxy screen", (0, 0, 0), emit=((0.75, 0.8, 1.0), 1.3))
    if kind == "display":
        box("proxy foot", (0.20, 0.17, 0.006), (0.0, 0.04, 0.004), body, None, bevel=0.002)
        box("proxy stem", (0.17, 0.012, 0.22), (0.0, 0.10, 0.11), body, None, bevel=0.002)
        box("proxy display", (0.623, 0.02, 0.362), (0.0, 0.012, 0.297), body, None, bevel=0.004)
        quad("proxy screen", [(-0.298, 0.0015, 0.129), (0.298, 0.0015, 0.129), (0.298, 0.0015, 0.465), (-0.298, 0.0015, 0.465)], glow, None)
        return
    x = -0.055 if kind == "pair" else 0.0
    box("proxy base", (0.312, 0.221, 0.012), (x, 0.0, 0.0075), body, None, bevel=0.004)
    box("proxy keys", (0.272, 0.108, 0.0006), (x, 0.030, 0.0137), keys, None, bevel=0.0)
    box("proxy lid", (0.312, 0.0045, 0.212), (x, 0.1145, 0.121), body, None, bevel=0.002)
    quad("proxy screen", [(x - 0.151, 0.1118, 0.024), (x + 0.151, 0.1118, 0.024), (x + 0.151, 0.1118, 0.222), (x - 0.151, 0.1118, 0.222)], glow, None)
    if kind == "pair":
        c = STAND_AT + Vector((0, 0, PHONE_Z))
        box("proxy phone", (0.0719, 0.00875, 0.150), c, keys, None, bevel=0.0035, segs=4)
        quad("proxy phone screen", [c + Vector(v) for v in ((-0.033, -0.0045, -0.072), (0.033, -0.0045, -0.072), (0.033, -0.0045, 0.072), (-0.033, -0.0045, 0.072))], glow, None)


def key(ob):
    """Marks the light devices cast their shadow from."""
    ob["key"] = True
    return ob


def books(x, y, rz, first, count, s=1.0, colour=None):
    """Some of a set of volumes standing in a row, their spines toward the room."""
    parts = place("book_encyclopedia_set_01", x, y, s, rz)
    rows = {}
    for o in parts:
        lo, hi = bounds([o])
        rows.setdefault(round((lo.x + hi.x) / 2 * math.cos(math.radians(rz)) + (lo.y + hi.y) / 2 * math.sin(math.radians(rz)), 2), []).append(o)
    keep = []
    for i, k in enumerate(sorted(rows)):
        for o in rows[k]:
            if first <= i < first + count:
                keep.append(o)
            else:
                bpy.data.objects.remove(o)
    if colour:
        restyle(keep, "_cover", colour=colour, rough=0.6)
    return keep


def lying_books(M, x, y, rz, covers):
    """A stack of closed books lying flat, each turned a little."""
    z = DESK_TOP
    for i, (w, d, h, colour, turn) in enumerate(covers):
        m = cloth(f"book cloth {i}", "rough_linen", 0.12, [(0.1, tuple(c * 0.55 for c in colour)), (0.6, colour)], strength=0.4)
        at = Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rz + turn), 4, 'Z')
        def on(ob, loc):
            ob.matrix_world = at @ Matrix.Translation(loc)
        on(box(f"book under {i}", (w, d, 0.0026), (0, 0, 0), m, "props", bevel=0.0008), (0, 0, 0.0013))
        on(box(f"book pages {i}", (w - 0.008, d - 0.008, h - 0.0052), (0, 0, 0), M["pages"], "props", bevel=0.0002, segs=1), (0.003, 0, h / 2))
        on(box(f"book over {i}", (w, d, 0.0026), (0, 0, 0), m, "props", bevel=0.0008), (0, 0, h - 0.0013))
        on(box(f"book spine {i}", (0.0026, d, h), (0, 0, 0), m, "props", bevel=0.0008), (-w / 2 + 0.0013, 0, h / 2))
        z += h
    return z


def leaning_art(x, w, h, colour, art, lean=7.0):
    """A framed print standing on the desk, leaning on the wall."""
    a = math.radians(lean)
    foot = WALL_Y - 0.016 - h * math.sin(a)
    at = Matrix.Translation((x, foot, DESK_TOP)) @ Matrix.Rotation(-a, 4, 'X')
    wood_m = plain("art frame", colour, rough=0.45)
    f, t = 0.014, 0.022
    for name, size, loc in (("low", (w, t, f), (0, 0, f / 2)), ("top", (w, t, f), (0, 0, h - f / 2)),
                            ("left", (f, t, h - 2 * f), (-w / 2 + f / 2, 0, h / 2)), ("right", (f, t, h - 2 * f), (w / 2 - f / 2, 0, h / 2))):
        box(f"art {name}", size, (0, 0, 0), wood_m, "props", bevel=0.001).matrix_world = at @ Matrix.Translation(loc)
    q = quad("art print", [(-w / 2 + f, -0.004, f), (w / 2 - f, -0.004, f), (w / 2 - f, -0.004, h - f), (-w / 2 + f, -0.004, h - f)], art, "props")
    uv = q.data.uv_layers.new(name="UVMap")  # the scans' own name: joined, they share it
    for l, c in zip(uv.data, ((0, 0), (1, 0), (1, 1), (0, 1))):
        l.uv = c
    q["asset_uv"] = True
    q.matrix_world = at


def desk_walnut(M):
    m_opal = plain("opal", (0.9, 0.82, 0.7), rough=0.35, emit=((1.0, 0.58, 0.27), 1.0))
    dome_lamp(M, M["brass"], m_opal, ((0.9, 0.82, 0.7), (1.0, 0.58, 0.27), 0.55, 0.24), 6.0, lx=-0.40, ly=0.40, ls=1.45)
    mug(M, stoneware("stoneware", (0.022, 0.021, 0.021), (0.09, 0.08, 0.07)), mx=-0.335, my=0.10, ms=1.0)
    lying_books(M, 0.405, 0.36, 8.0, [(0.17, 0.235, 0.030, (0.16, 0.055, 0.025), 0), (0.155, 0.22, 0.022, (0.05, 0.05, 0.052), -7)])
    plant(plain("planter", (0.028, 0.027, 0.026), rough=0.7, speckle=(1200.0, 0.4, (0.07, 0.065, 0.06))), px=0.64, py=0.42, ps=0.31, rz=200.0)
    notebook(M, leather("leather", "fabric_leather_01", 0.5, 0.62, 1.05, (0.42, 0.7)), at=(0.40, 0.06), rz=-13.0)


def desk_oak(M):
    leaning_art(-0.30, 0.34, 0.46, (0.50, 0.36, 0.21), print_art("print", (0.82, 0.79, 0.73), (0.62, 0.26, 0.14), (0.10, 0.10, 0.11)))
    dome_lamp(M, plain("lamp enamel", (0.80, 0.79, 0.76), rough=0.4), plain("opal", (0.86, 0.85, 0.82), rough=0.35), ((0.86, 0.85, 0.82), (1, 1, 1), 0.0, 0.0), 0.0,
              lx=-0.52, ly=0.36, ls=1.5)
    mug(M, stoneware("stoneware", (0.72, 0.70, 0.65), (0.30, 0.27, 0.22)), mx=-0.335, my=0.10, ms=1.0)
    plant(plain("planter", (0.70, 0.68, 0.63), rough=0.7, speckle=(1200.0, 0.4, (0.42, 0.40, 0.36))), px=0.58, py=0.42, ps=0.33, rz=200.0)
    linen = lambda c: cloth("cover linen", "rough_linen", 0.12, [(0.1, tuple(v * 0.55 for v in c)), (0.6, c)], strength=0.5)
    notebook(M, linen((0.30, 0.31, 0.32)), at=(0.40, 0.07), rz=-13.0)


def desk_concrete(M):
    anglepoise(-0.44, 0.42, 0.62, 150.0, (0.018, 0.018, 0.019), False, 7.0)
    mug(M, stoneware("stoneware", (0.80, 0.79, 0.76), (0.35, 0.33, 0.30)), mx=-0.335, my=0.10, ms=1.0)
    books(0.20, 0.47, 0.0, 0, 6, 0.95, colour=(0.075, 0.078, 0.080))
    aloe = place("potted_plant_04", 0.59, 0.40, 1.15, 30.0)
    restyle([o for o in aloe if o.name.endswith("pot")], "potted_plant_04", colour=(0.62, 0.60, 0.57), rough=0.6)
    notebook(M, cloth("cover linen", "rough_linen", 0.12, [(0.1, (0.012, 0.012, 0.013)), (0.6, (0.05, 0.05, 0.055))], strength=0.5), at=(0.40, 0.07), rz=-13.0)


def desk_obsidian(M):
    dome_lamp(M, plain("lamp enamel", (0.014, 0.014, 0.015), rough=0.38), plain("opal", (0.9, 0.84, 0.74), rough=0.35, emit=((1.0, 0.6, 0.3), 1.0)),
              ((0.9, 0.84, 0.74), (1.0, 0.6, 0.3), 0.50, 0.21), 5.0, lx=-0.42, ly=0.40, ls=1.5)
    mug(M, stoneware("stoneware", (0.055, 0.053, 0.052), (0.14, 0.13, 0.125)), mx=-0.335, my=0.10, ms=1.0, coaster=False)
    brass = place("brass_vase_03", 0.50, 0.44, 1.25, 0.0)
    restyle(brass, "brass_vase_03", colour=(0.62, 0.43, 0.20), rough=0.34, metal=1.0)
    vase = place("ceramic_vase_04", 0.655, 0.38, 0.95, 140.0)
    restyle(vase, "ceramic_vase_04", colour=(0.075, 0.071, 0.068), rough=0.6)
    notebook(M, leather("cover leather", "fabric_leather_01", 0.5, 0.34, 0.35, (0.42, 0.66)), at=(0.40, 0.06))


def desk_loft(M):
    globe_lamp(M["brass"], (1.0, 0.62, 0.32), 2.6, x=-0.42, y=0.36, base_r=0.055, base_h=0.085, r=0.095)
    mug(M, stoneware("stoneware", (0.74, 0.70, 0.62), (0.32, 0.26, 0.20)), mx=-0.335, my=0.10, ms=1.0)
    z = lying_books(M, 0.28, 0.40, -6.0, [(0.18, 0.25, 0.034, (0.30, 0.12, 0.06), 0), (0.165, 0.235, 0.024, (0.42, 0.33, 0.22), 6), (0.15, 0.21, 0.020, (0.10, 0.12, 0.10), -5)])
    brass = place("brass_vase_03", 0.28, 0.40, 0.8, 0.0, z=z)
    restyle(brass, "brass_vase_03", colour=(0.83, 0.58, 0.28), rough=0.3, metal=1.0)
    plant(stoneware("planter", (0.42, 0.20, 0.11), (0.25, 0.11, 0.06)), px=0.56, py=0.42, ps=0.32)
    notebook(M, leather("cover leather", "fabric_leather_01", 0.5, 0.95, 1.1, (0.42, 0.68)), at=(0.40, 0.07))


def desk_midnight(M):
    dome_lamp(M, plain("lamp enamel", (0.02, 0.02, 0.022), rough=0.4), plain("opal", (0.9, 0.82, 0.7), rough=0.35, emit=((1.0, 0.55, 0.24), 1.0)),
              ((0.9, 0.82, 0.7), (1.0, 0.55, 0.24), 0.60, 0.26), 9.0, lx=-0.42, ly=0.38, ls=1.5)
    mug(M, stoneware("stoneware", (0.06, 0.06, 0.065), (0.15, 0.15, 0.15)), mx=-0.335, my=0.10, ms=1.0)
    vase = place("ceramic_vase_04", 0.51, 0.45, 1.0, 160.0)
    restyle(vase, "ceramic_vase_04", colour=(0.16, 0.155, 0.15), rough=0.6)
    aloe = place("potted_plant_04", 0.67, 0.39, 1.15, -20.0)
    restyle([o for o in aloe if o.name.endswith("pot")], "potted_plant_04", colour=(0.045, 0.045, 0.048), rough=0.55)
    notebook(M, cloth("cover linen", "rough_linen", 0.12, [(0.1, (0.025, 0.025, 0.03)), (0.6, (0.09, 0.09, 0.10))], strength=0.5), at=(0.40, 0.07))


def desk_lights_walnut():
    key(area("key", (-1.45, -1.05, 1.35), (0.0, 0.15, 0.08), (0.9, 0.7), (1.0, 0.86, 0.72), 40.0))
    area("wash", (0.0, WALL_Y - 0.18, 1.45), (0.0, WALL_Y - 0.02, 0.2), (3.0, 0.06), (1.0, 0.70, 0.44), 34.0, spread=100.0)
    area("cool", (1.8, -0.7, 0.8), (0.1, 0.1, 0.1), (0.9, 1.1), (0.62, 0.75, 1.0), 11.0)


def desk_lights_oak():
    w, h = 1.35, 1.10
    bars = [((0.03, h, 0.03), (0.05, 0, 0))] + [((w, 0.075, 0.005), (0, -h / 2 + (i + 0.5) * h / 6, 0)) for i in range(6)]
    key(window_sun((-0.02, 0.40, 0.16), (0.55, -0.55, 0.68), 13.5, (1.0, 0.93, 0.82), 1.6, (w, h), bars, far=1.9))
    area("sky", (1.7, -1.3, 1.3), (0.0, 0.1, 0.1), (1.6, 1.4), (0.80, 0.88, 1.0), 40.0)
    area("fill", (-1.4, -1.8, 1.2), (0.0, 0.1, 0.1), (1.6, 1.4), (1.0, 0.97, 0.93), 11.0)


def desk_lights_concrete():
    w, h = 0.85, 0.95
    bars = [((0.045, h, 0.05), (0, 0, 0)), ((w, 0.045, 0.05), (0, 0.06, 0))]
    key(window_sun((0.10, 0.52, 0.22), (-0.70, -0.52, 0.52), 16.0, (1.0, 0.80, 0.58), 1.2, (w, h), bars, far=1.9))
    area("window", (-1.8, -0.6, 1.1), (0.0, 0.15, 0.1), (1.3, 1.5), (0.90, 0.94, 1.0), 26.0)
    area("fill", (1.3, -1.6, 0.9), (0.0, 0.1, 0.1), (1.3, 1.1), (1.0, 0.98, 0.95), 6.0)


def desk_lights_obsidian():
    key(spot("key", (-0.55, -0.75, 1.55), (0.0, 0.08, 0.0), 30.0, 0.5, 0.05, (1.0, 0.88, 0.74), 95.0))
    area("graze", (0.0, WALL_Y - 0.12, 1.5), (0.0, WALL_Y - 0.005, 0.3), (3.0, 0.05), (1.0, 0.80, 0.60), 17.0, spread=60.0)
    area("rim", (1.5, 0.3, 0.7), (0.0, 0.15, 0.1), (0.6, 0.8), (0.60, 0.72, 1.0), 9.0)
    # Two soft pools on what stands at either side, or black things on black are lost.
    spot("left pool", (-0.95, -0.55, 1.25), (-0.36, 0.20, 0.08), 26.0, 0.9, 0.12, (1.0, 0.86, 0.70), 21.0)
    spot("right pool", (0.95, -0.60, 1.30), (0.56, 0.36, 0.12), 26.0, 0.9, 0.12, (1.0, 0.88, 0.74), 34.0)


def desk_lights_loft():
    w, h = 1.70, 1.40
    bars = [((w, 0.055, 0.004), (0, -h / 2 + (i + 0.5) * h / 15, 0)) for i in range(15)]
    key(window_sun((0.02, 0.45, 0.18), (0.86, -0.34, 0.36), 9.5, (1.0, 0.66, 0.38), 0.9, (w, h), bars, far=2.0))
    area("bounce", (-0.6, -2.0, 0.4), (0.0, 0.1, 0.1), (1.8, 0.9), (1.0, 0.82, 0.66), 14.0)
    area("sky", (1.9, -0.9, 1.3), (0.0, 0.1, 0.1), (1.1, 1.1), (0.72, 0.80, 1.0), 8.0)


def desk_lights_midnight():
    spot("amber wash", (-0.55, WALL_Y - 0.08, 0.95), (-0.55, WALL_Y, -0.2), 52.0, 0.3, 0.02, (1.0, 0.52, 0.18), 34.0)
    spot("indigo wash", (0.62, WALL_Y - 0.08, 0.95), (0.62, WALL_Y, -0.2), 52.0, 0.3, 0.02, (0.34, 0.38, 1.0), 75.0)
    key(area("key", (0.5, -1.5, 1.2), (0.0, 0.1, 0.05), (0.9, 0.7), (0.72, 0.80, 1.0), 13.0))


SUN_AIM = (-0.04, 0.26, 0.10)
SUN_DIR = (0.62, -0.62, 0.48)

ROOMS = {
    "walnut": dict(
        desk_props=desk_walnut, desk_lights=desk_lights_walnut,
        mat=lambda: cloth("mat felt", "poly_wool_herringbone", 0.11, [(0.10, (0.0045, 0.0045, 0.005)), (0.32, (0.022, 0.0215, 0.022))], strength=1.0),
        wall="slats", props=props_classic,
        desk=("walnut_veneer_02", 0.30, [(0.05, (0.010, 0.0045, 0.0022)), (0.16, (0.036, 0.016, 0.0070)), (0.34, (0.105, 0.050, 0.022))], (0.26, 0.44), 0.3),
        room=(0.11, 0.09, 0.075), floor=(0.03, 0.022, 0.017), lamp="brass",
        dome=((0.9, 0.82, 0.7), (1.0, 0.58, 0.27), 0.46, 0.20), bulb=2.2,
        mug=((0.022, 0.021, 0.021), (0.09, 0.08, 0.07)), planter=((0.028, 0.027, 0.026), (0.07, 0.065, 0.06)),
        cover="leather", cable=(0.02, 0.02, 0.021), stand=((0.075, 0.068, 0.062), 0.5), world=((0.05, 0.04, 0.035), 0.25), lights=lights_walnut,
        look='AgX - Medium High Contrast', exposure=0.0, view=(-16, 10, 1.08)),
    "oak": dict(
        desk_props=desk_oak, desk_lights=desk_lights_oak,
        mat=None, wall=plaster_white, props=props_classic,
        desk=("oak_veneer_01", 0.32, [(0.08, (0.20, 0.125, 0.065)), (0.25, (0.42, 0.30, 0.175)), (0.50, (0.62, 0.48, 0.31))], (0.36, 0.55), 0.1),
        room=(0.62, 0.60, 0.56), floor=(0.30, 0.24, 0.17), lamp=(0.80, 0.79, 0.76),
        dome=((0.86, 0.85, 0.82), (1.0, 0.6, 0.3), 0.0, 0.0), bulb=0.0,
        mug=((0.72, 0.70, 0.65), (0.30, 0.27, 0.22)), planter=((0.70, 0.68, 0.63), (0.42, 0.40, 0.36)),
        cover=(0.30, 0.31, 0.32), cable=(0.75, 0.75, 0.74), world=((0.8, 0.9, 1.0), 0.3), lights=lights_oak,
        look='AgX - Medium High Contrast', exposure=-0.15, view=(16, 10, 1.08)),
    "concrete": dict(
        desk_props=desk_concrete, desk_lights=desk_lights_concrete,
        mat=None, wall=concrete_wall, props=props_concrete, desk=concrete_desk,
        room=(0.42, 0.41, 0.40), floor=(0.20, 0.19, 0.18), cable=(0.75, 0.75, 0.74),
        world=((0.85, 0.9, 1.0), 0.15), lights=lights_concrete,
        look='AgX - Medium High Contrast', exposure=-0.2, view=(-18, 10, 1.08)),
    "obsidian": dict(
        desk_props=desk_obsidian, desk_lights=desk_lights_obsidian,
        mat=leather_black, stitch=(0.05, 0.05, 0.052), wall="fluted", props=props_obsidian, desk=slate_desk,
        room=(0.03, 0.03, 0.032), floor=(0.02, 0.02, 0.02), cable=(0.02, 0.02, 0.021), stand=((0.04, 0.04, 0.042), 0.5), dark_keys=True,
        world=((0.03, 0.03, 0.035), 0.1), lights=lights_obsidian,
        look='AgX - Medium High Contrast', exposure=-0.15, view=(-18, 9, 1.08)),
    "loft": dict(
        desk_props=desk_loft, desk_lights=desk_lights_loft,
        mat=None, wall=plaster_warm, props=props_loft,
        desk=("oak_veneer_01", 0.32, [(0.08, (0.07, 0.04, 0.02)), (0.25, (0.17, 0.10, 0.05)), (0.50, (0.30, 0.19, 0.10))], (0.34, 0.52), 0.12),
        room=(0.50, 0.44, 0.37), floor=(0.18, 0.12, 0.08), cable=(0.75, 0.75, 0.74),
        world=((1.0, 0.8, 0.6), 0.2), lights=lights_loft,
        look='AgX - Medium High Contrast', exposure=0.0, view=(-16, 10, 1.08)),
    "midnight": dict(
        desk_props=desk_midnight, desk_lights=desk_lights_midnight,
        mat=felt_charcoal, wall=plaster_dark, props=props_midnight, desk=charcoal_desk,
        room=(0.04, 0.04, 0.045), floor=(0.02, 0.02, 0.02), cable=(0.02, 0.02, 0.021), dark_keys=True,
        world=((0.02, 0.02, 0.03), 0.1), lights=lights_midnight,
        look='AgX - Medium High Contrast', exposure=0.3, view=(-18, 9, 1.08)),
}


def apply_modifiers():
    dg = bpy.context.evaluated_depsgraph_get()
    for ob in list(bpy.context.scene.objects):
        if ob.type == 'MESH' and ob.modifiers:
            me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
            ob.modifiers.clear()
            ob.data = me
    # Every mesh in world space, so texture coordinates and the export need no transforms.
    bpy.context.view_layer.update()
    meshes = [(ob, ob.matrix_world.copy()) for ob in bpy.context.scene.objects if ob.type == 'MESH']
    for ob, mw in meshes:
        ob.parent = None
        ob.data.transform(mw)
        ob.matrix_world = Matrix.Identity(4)
    # Faces nothing can see (undersides resting on a surface, the backs and ends of slats) are dropped,
    # and each mesh carries one random number for its materials.
    for ob, _ in meshes:
        me = ob.data
        if "rnd" not in me.attributes:
            a = me.attributes.new("rnd", 'FLOAT', 'POINT')
            a.data.foreach_set("value", [random.random()] * len(me.vertices))
        cull = [Vector(ob["cull"][i:i + 3]) for i in range(0, len(ob.get("cull", [])), 3)]
        if not cull and not ob.get("rest"):
            continue
        bm = bmesh.new()
        bm.from_mesh(me)
        low = min(v.co.z for v in bm.verts)
        drop = [f for f in bm.faces if any(f.normal.dot(c) > 0.7 for c in cull)
                or (ob.get("rest") and f.normal.z < -0.7 and f.calc_center_median().z < low + 0.0015)]
        bmesh.ops.delete(bm, geom=drop, context='FACES')
        bm.to_mesh(me)
        bm.free()


# ---------- camera, render, bake ----------

def camera(yaw, pitch, dist):
    """The engine's orbit camera: `dist` 1 frames the phone as the engine does."""
    sc = bpy.context.scene
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    link(cam)
    sc.camera = cam
    cam.data.sensor_fit = 'VERTICAL'
    cam.data.angle_y = math.radians(30)
    cam.data.clip_start = 0.01
    d = 0.36 * dist
    target = Vector((0, 0, PHONE_Z))
    if DESK:  # as the engine frames a 14-inch MacBook on a desk, through its longer lens
        d, target = 1.28 * dist, Vector((0, 0.11, 0.106))
        cam.data.angle_y = math.radians(17.9)
    y, p = math.radians(yaw), math.radians(pitch)
    cam.location = target + Vector((d * math.sin(y) * math.cos(p), -d * math.cos(y) * math.cos(p), d * math.sin(p)))
    cam.rotation_euler = (target - cam.location).to_track_quat('-Z', 'Y').to_euler()
    return cam


def cycles(spp):
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    prefs = bpy.context.preferences.addons['cycles'].preferences
    prefs.compute_device_type = 'METAL'
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type == 'METAL'
    sc.cycles.device = 'GPU'
    sc.cycles.samples = spp
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.adaptive_threshold = 0.02
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 8
    sc.cycles.sample_clamp_indirect = 8.0
    sc.view_settings.view_transform = 'AgX'
    sc.view_settings.look = R["look"]
    sc.view_settings.exposure = R["exposure"]
    sc.render.image_settings.file_format = 'PNG'


def main():
    global DESK_TOP, DESK, WALL_Y
    args = sys.argv[sys.argv.index("--") + 1:]
    mode, room, args = args[0], args[1], args[2:]
    room, _, arrangement = room.partition("-")
    DESK = arrangement == "desk"
    if DESK:
        WALL_Y = 0.62
        SIZE.update(half=1.35, mid=0.62, front=-0.42, room=2.2, top=2.0, back=-2.6, fine=1.0)
    R.update(ROOMS[room])
    DESK_TOP = -MAT_T if R["mat"] else 0.0
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if mode == "look":
        out = args[0]
        w, h, spp = (int(v) for v in (args[1:4] + ["1280", "720", "96"][len(args[1:4]):]))
        yaw, pitch, dist = (float(v) for v in (args[4:7] + ["-16", "10", "1.08"][len(args[4:7]):]))
        build(preview_phone=(args[7:] or ["laptop"])[0])
        camera(yaw, pitch, dist)
        cycles(spp)
        sc = bpy.context.scene
        sc.render.resolution_x, sc.render.resolution_y = w, h
        sc.render.filepath = out
        bpy.ops.render.render(write_still=True)
    elif mode == "bake":
        import bake
        bake.run(args, build, camera, cycles, GROUPS, PHONE_UNIT, R["view"], centre=(0.0, 0.04, 0.12) if DESK else (0.0, 0.0, PHONE_Z), stand_at=STAND_AT if DESK else None)


if __name__ == "__main__":
    sys.path.insert(0, HERE)
    main()
