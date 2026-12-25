"""Bakes a room's lighting into texture atlases and writes the pack the engine's baked stage loads.

A pack is a folder: stage.bin (the mesh, in the engine's stage space) and atlas_N.png, one per bake group,
display-referred sRGB. stage.bin: "OSTG", u32 version, vertices, indices, layers; then per vertex
9 f32 (position, normal, atlas uv, layer); then u32 indices.
Version 2 (a whole desk) is in metres, not the engine's units, and has after the layer count: u32 the
first index of the phone stand (last in the mesh, in the phone's units, round its own middle), then
4 f32: the way to the key light and how wide it looks (radians). Its shade_N.png says how much of each
spot's light is left without the key light.
"""
import bpy, math, os, struct, time
from mathutils import Matrix, Vector


def edit(objs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')


def flat_faces(o):
    """A scan's faces with next to no room on its own picture. Scaled with the rest to the same
    texels per metre, one such strip would stretch right across the atlas and shrink all else."""
    uv = o.data.uv_layers["bake"].uv
    share = {}
    for p in o.data.polygons:
        c = [uv[l].vector for l in p.loop_indices]
        share[p.index] = abs(sum((c[k] - c[0]).cross(c[k + 1] - c[0]) for k in range(1, len(c) - 1))) / 2 / max(p.area, 1e-12)
    usual = sorted(share.values())[len(share) // 2]
    return [i for i, v in share.items() if v < usual * 0.01]


def unwrap(objs, margin):
    """One atlas for the group: every island at the same texels per metre, but for objects with a `density`."""
    made, scanned = [o for o in objs if not o.get("asset_uv")], [o for o in objs if o.get("asset_uv")]
    for o in scanned:  # a scanned model keeps its own islands
        src = o.data.uv_layers[0]
        buf = [0.0] * (2 * len(o.data.loops))
        src.uv.foreach_get("vector", buf)
        o.data.uv_layers.new(name="bake", do_init=False).uv.foreach_set("vector", buf)
    for o in made:
        o.data.uv_layers.new(name="bake", do_init=False)
    for o in objs:
        o.data.uv_layers.active = o.data.uv_layers["bake"]
    if made:
        edit(made)
        bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.0, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
        bpy.ops.object.mode_set(mode='OBJECT')
    for o in scanned:
        flat = set(flat_faces(o))
        if flat:
            edit([o])
            bpy.ops.mesh.select_all(action='DESELECT')
            bpy.ops.object.mode_set(mode='OBJECT')
            for p in o.data.polygons:
                p.select = p.index in flat
            bpy.ops.object.mode_set(mode='EDIT')
            bpy.ops.mesh.select_mode(type='FACE')
            bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.0, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
            bpy.ops.object.mode_set(mode='OBJECT')
            print(f"UNWRAP {o.name}: {len(flat)} flat faces given room", flush=True)
    edit(objs)
    bpy.ops.uv.select_all(action='SELECT')
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode='OBJECT')
    for o in objs:
        k = o.get("density")
        if k:
            layer = o.data.uv_layers["bake"]
            buf = [0.0] * (2 * len(o.data.loops))
            layer.uv.foreach_get("vector", buf)
            layer.uv.foreach_set("vector", [v * k for v in buf])
    edit(objs)
    bpy.ops.uv.select_all(action='SELECT')
    bpy.ops.uv.pack_islands(margin=margin, rotate=True, scale=True, shape_method='AABB')
    bpy.ops.object.mode_set(mode='OBJECT')
    # As few meshes as possible: baking pays a fixed cost per object. A joined mesh takes its
    # ray visibility from one object, so objects that differ (the room shell and lamp shades cast
    # no shadow) are joined apart; they still share the group's atlas.
    def rays(o):
        return (o.visible_shadow, o.visible_diffuse, o.visible_glossy, o.visible_camera, o.visible_transmission, not o.get("own_only"))
    sets = {}
    for o in objs:
        sets.setdefault(rays(o), []).append(o)
    joined = []
    for key in sorted(sets):
        same = sets[key]
        bpy.ops.object.select_all(action='DESELECT')
        for o in same:
            o.select_set(True)
        first = ([o for o in same if o.get("asset_uv")] or same)[0]
        bpy.context.view_layer.objects.active = first
        if len(same) > 1:
            bpy.ops.object.join()
        layers = first.data.uv_layers
        layers.active = layers["bake"]
        for l in layers:
            if l.name != "bake":
                l.active_render = True
                break
        joined.append(first)
    return joined


def target(objs, img):
    for o in objs:
        for m in o.data.materials:
            nt = m.node_tree
            n = nt.nodes.get("BAKE") or nt.nodes.new('ShaderNodeTexImage')
            n.name = "BAKE"
            n.image = img
            for other in nt.nodes:
                other.select = False
            n.select = True
            nt.nodes.active = n


def key_light(scene, centre=(0.0, 0.1, 0.05)):
    """The way to the key light in the engine's axes, and how wide it looks from the desk."""
    ob = next(o for o in scene.objects if o.get("key"))
    if ob.data.type == 'SUN':
        way, wide = ob.matrix_world.to_3x3() @ Vector((0, 0, 1)), ob.data.angle
    else:
        way = ob.matrix_world.translation - Vector(centre)
        size = math.sqrt(ob.data.size * ob.data.size_y) if ob.data.type == 'AREA' else 2 * ob.data.shadow_soft_size
        wide = size / way.length
    way.normalize()
    return (way.x, way.z, -way.y, wide)


def export(path, groups, unit, stand_at=None):
    verts, idx, stand, keys = [], [], [], []
    for layer, g in enumerate(groups):
        for o in (o for o in bpy.context.scene.objects if o.get("bake") == g):
            me = o.data
            me.calc_loop_triangles()
            uv = me.uv_layers["bake"].data
            seen = {}
            normals = me.corner_normals
            loose = {i for i, m in enumerate(me.materials) if stand_at is not None and m.name.startswith("STAND")}
            keyboard = o.get("own_only") and stand_at is not None
            for t in me.loop_triangles:
                own = t.material_index in loose
                for li in t.loops:
                    v = me.vertices[me.loops[li].vertex_index].co
                    n = normals[li].vector
                    u = uv[li].uv
                    key = (me.loops[li].vertex_index, round(n.x, 3), round(n.y, 3), round(n.z, 3), round(u.x, 5), round(u.y, 5))
                    i = seen.get(key)
                    if i is None:
                        i = seen[key] = len(verts)
                        p, k = (v - stand_at, unit) if own else (v, 1.0 if stand_at is not None else unit)
                        verts.append((p.x / k, p.z / k, -p.y / k, n.x, n.z, -n.y, u.x, 1.0 - u.y, float(layer)))
                    (stand if own else keys if keyboard else idx).append(i)
    first = len(idx)
    idx += stand
    last = len(idx)
    idx += keys
    with open(path, "wb") as f:
        f.write(b"OSTG" + struct.pack("<4I", 1 if stand_at is None else 3, len(verts), len(idx), len(groups)))
        if stand_at is not None:
            f.write(struct.pack("<I4fI", first, *key_light(bpy.context.scene), last))
        for v in verts:
            f.write(struct.pack("<9f", *v))
        f.write(struct.pack(f"<{len(idx)}I", *idx))
    print(f"EXPORT {len(verts)} vertices, {len(idx) // 3} triangles", flush=True)


def shade(on_path, off_path, out):
    """How much of each spot's light is left without the key light, as the finished picture shows it."""
    import numpy as np
    def light(path):
        img = bpy.data.images.load(path)
        img.colorspace_settings.name = 'Non-Color'
        w, h = img.size
        px = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(px)
        bpy.data.images.remove(img)
        px = px.reshape(h, w, 4)[..., :3]
        lin = np.where(px <= 0.04045, px / 12.92, ((px + 0.055) / 1.055) ** 2.4)
        return lin @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    on, off = light(on_path), light(off_path)
    left = np.clip((off + 0.002) / (on + 0.002), 0, 1)
    img = bpy.data.images.new("shade", on.shape[1], on.shape[0], alpha=False)
    img.colorspace_settings.name = 'Non-Color'
    img.pixels.foreach_set(np.dstack([left, left, left, np.ones_like(left)]).astype(np.float32).ravel())
    img.filepath_raw = out
    img.file_format = 'PNG'
    img.save()
    bpy.data.images.remove(img)
    os.remove(off_path)


def panorama(path, centre, res=1024, spp=512, gain=1.0):
    """The room as the device sees it from `centre`, as a Radiance HDR in the engine's layout:
    the centre faces the camera (Blender -Y), up is the top row, and the room's +X is right of
    centre (Blender's panorama has it on the left, so the picture is flipped)."""
    import numpy as np
    sc = bpy.context.scene
    # Hidden: the stand-in phone, and the stand's parts against its back (seen from its centre
    # they would fill half the room). The lights show, as the softboxes they are.
    # And the keyboard, which only a display has.
    near = ("stand puck", "stand barrel", "stand collar", "stand stem")
    hidden = [o for o in sc.objects if o.get("proxy") or o.get("own_only") or o.name.startswith(near)]
    for o in hidden:
        o.hide_render = True
    lamps = [o for o in sc.objects if o.type == 'LIGHT' and o.data.type == 'AREA' and not o.visible_camera]
    for o in lamps:
        o.visible_camera = True
    cam = bpy.data.cameras.new("room panorama")
    cam.type = 'PANO'
    cam.panorama_type = 'EQUIRECTANGULAR'
    cam.clip_start = 0.001
    ob = bpy.data.objects.new("room panorama", cam)
    sc.collection.objects.link(ob)
    ob.location = centre
    ob.rotation_euler = (math.radians(90), 0, math.radians(180))
    keep = (sc.camera, sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage,
            sc.cycles.samples, sc.render.image_settings.file_format, sc.render.filepath)
    sc.camera = ob
    sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage = res, res // 2, 100
    sc.cycles.samples = spp
    sc.render.image_settings.file_format = 'HDR'
    raw = path + ".raw.hdr"
    sc.render.filepath = raw
    t = time.time()
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(raw)
    px = np.array(img.pixels[:], dtype=np.float32).reshape(res // 2, res, 4)
    px[..., :3] *= gain
    img.pixels.foreach_set(px[:, ::-1].ravel())
    img.filepath_raw = path
    img.file_format = 'HDR'
    img.save()
    os.remove(raw)
    lum = px[..., :3] @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    print(f"ENV {path}: {res}x{res // 2}, mean {lum.mean():.3f}, max {lum.max():.1f}, {time.time() - t:.1f}s", flush=True)
    (sc.camera, sc.render.resolution_x, sc.render.resolution_y, sc.render.resolution_percentage,
     sc.cycles.samples, sc.render.image_settings.file_format, sc.render.filepath) = keep
    for o in hidden:
        o.hide_render = False
    for o in lamps:
        o.visible_camera = False
    bpy.data.objects.remove(ob)


def run(args, build, camera, cycles, groups, unit, view, centre=None, stand_at=None):
    out = args[0]
    res = int(args[1]) if len(args) > 1 else 2048
    spp = int(args[2]) if len(args) > 2 else 64
    only = args[3:] or groups
    os.makedirs(out, exist_ok=True)
    build(preview_phone=False)
    camera(*view)  # glossy reflections are baked as this camera sees them
    cycles(spp)
    sc = bpy.context.scene
    sc.cycles.use_adaptive_sampling = False
    b = sc.render.bake
    b.view_from = 'ACTIVE_CAMERA'
    b.margin = max(4, res // 256)
    b.margin_type = 'EXTEND'
    b.use_clear = True
    b.target = 'IMAGE_TEXTURES'
    b.use_selected_to_active = False
    if centre is not None and spp > 0 and (not args[3:] or "env" in only):
        panorama(os.path.join(out, "env.hdr"), centre)
        if only == ["env"]:
            return
    # After the panorama: rendering it as HDR leaves PNG output at 16 bits, which the loaders refuse.
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGB'
    sc.render.image_settings.color_depth = '8'
    by_group = {}
    for g in groups:
        t = time.time()
        objs = [o for o in sc.objects if o.get("bake") == g]
        by_group[g] = unwrap(objs, 2.5 / res)
        print(f"UNWRAP {g}: {len(objs)} objects into {len(by_group[g])} meshes, {time.time() - t:.1f}s", flush=True)
        if len({o.get("own_only") is None for o in by_group[g]}) < len(by_group[g]):
            # Each mesh's bake margin paints over the other's islands nearby: nicks along seams.
            print(f"NOTE {g}: objects differ in ray visibility, so their margins can bleed into each other", flush=True)
        us, vs, area2, area3 = [], [], 0.0, 0.0
        for o in by_group[g]:
            me = o.data
            buf = [0.0] * (2 * len(me.loops))
            me.uv_layers["bake"].uv.foreach_get("vector", buf)
            us += buf[0::2]
            vs += buf[1::2]
            me.calc_loop_triangles()
            area3 += sum(t.area for t in me.loop_triangles)
            uv = me.uv_layers["bake"].uv
            area2 += sum(abs((uv[t.loops[1]].vector - uv[t.loops[0]].vector).cross(uv[t.loops[2]].vector - uv[t.loops[0]].vector)) / 2 for t in me.loop_triangles)
        print(f"UV {g}: u {min(us):.3f}..{max(us):.3f} v {min(vs):.3f}..{max(vs):.3f} fill {area2:.2f} surface {area3:.3f} m2 -> {math.sqrt(area2 / max(area3, 1e-9)) * res:.0f} px/m", flush=True)
        if area2 < 0.2:
            raise SystemExit(f"{g}: its pieces fill only {area2:.0%} of the picture, so it would come out blurred")
    export(os.path.join(out, "stage.bin"), groups, unit, stand_at)
    if spp == 0:
        return
    # The group with the keyboard last: joined to the rest of it, it can't be hidden from the others.
    for g in sorted((g for g in only if g in groups), key=lambda g: any(o.get("own_only") for o in by_group[g])):
        t = time.time()
        # The keyboard shades itself, never the desk under it: the engine puts it before a display.
        for o in sc.objects:
            if o.get("own_only"):
                o.hide_render = o.get("bake") != g
        own = [o for o in by_group[g] if o.get("own_only")]
        if own and len(by_group[g]) > len(own):  # (one mesh now, or their margins paint over each other)
            rest = next(o for o in by_group[g] if not o.get("own_only"))
            bpy.ops.object.select_all(action='DESELECT')
            for o in own + [rest]:
                o.select_set(True)
            bpy.context.view_layer.objects.active = rest
            by_group[g] = [o for o in by_group[g] if not o.get("own_only")]
            bpy.ops.object.join()
        img = bpy.data.images.new(f"atlas {g}", res, res, alpha=False, float_buffer=True)
        target(by_group[g], img)
        bpy.ops.object.select_all(action='DESELECT')
        for o in by_group[g]:
            o.select_set(True)
        bpy.context.view_layer.objects.active = by_group[g][0]
        bpy.ops.object.bake(type='COMBINED')
        img.save_render(os.path.join(out, f"atlas_{groups.index(g)}.png"), scene=sc)
        # Smaller copies: `medium` for the preview and 1080p, `small` for thumbnails.
        for tier, size in (("medium", 2048), ("small", 1024)):
            if res > size:
                os.makedirs(os.path.join(out, tier), exist_ok=True)
                img.scale(size, size)
                img.save_render(os.path.join(out, tier, f"atlas_{groups.index(g)}.png"), scene=sc)
        bpy.data.images.remove(img)
        if stand_at is not None and g != "far":
            # Again without the key light: what a device standing in its way leaves.
            size, n = min(res, 2048), groups.index(g)
            off = bpy.data.images.new(f"off {g}", size, size, alpha=False, float_buffer=True)
            target(by_group[g], off)
            keys = [o for o in sc.objects if o.get("key")]
            for o in keys:
                o.hide_render = True
            sc.cycles.samples, b.margin = max(16, spp * 2 // 3), max(4, size // 256)
            bpy.ops.object.bake(type='COMBINED')
            for o in keys:
                o.hide_render = False
            sc.cycles.samples, b.margin = spp, max(4, res // 256)
            path = os.path.join(out, f"off_{n}.png")
            off.save_render(path, scene=sc)
            bpy.data.images.remove(off)
            shade(os.path.join(out, "medium" if res > 2048 else "", f"atlas_{n}.png"), path, os.path.join(out, f"shade_{n}.png"))
        print(f"BAKE {g}: {time.time() - t:.1f}s", flush=True)
