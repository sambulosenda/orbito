# Blender: Apple AR .usdz -> raw triangles per part (world space, metres), as .npz + .json,
# and each group's origin (Apple turns the lid about its group's).
# blender -b --python export.py -- <in.usdz> <out stem>
import bpy, sys, json
import numpy as np
src, out = sys.argv[sys.argv.index('--')+1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.usd_import(filepath=src)
dg = bpy.context.evaluated_depsgraph_get()
parts, arrays = [], {}
for n, o in enumerate(bpy.data.objects):
    if o.type != 'MESH': continue
    me = o.evaluated_get(dg).to_mesh()
    me.calc_loop_triangles()
    M = np.array(o.matrix_world); R = np.linalg.inv(M[:3, :3]).T
    co = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
    nl = len(me.loops)
    lv = np.empty(nl, np.int32); me.loops.foreach_get('vertex_index', lv)
    ln = np.empty(nl * 3, np.float32); me.corner_normals.foreach_get('vector', ln); ln = ln.reshape(-1, 3)
    uv = np.zeros((nl, 2), np.float32)
    if me.uv_layers.active:
        u = np.empty(nl * 2, np.float32); me.uv_layers.active.data.foreach_get('uv', u); uv = u.reshape(-1, 2)
    nt = len(me.loop_triangles)
    tl = np.empty(nt * 3, np.int32); me.loop_triangles.foreach_get('loops', tl)
    tm = np.empty(nt, np.int32); me.loop_triangles.foreach_get('material_index', tm)
    pos = (co[lv] @ M[:3, :3].T + M[:3, 3]).astype(np.float32)
    nrm = ln @ R.T; nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    mats = []
    for s in o.material_slots:
        m = s.material; info = {'name': m.name if m else ''}
        if m and m.use_nodes:
            for nd in m.node_tree.nodes:
                if nd.type == 'BSDF_PRINCIPLED':
                    for k in ['Base Color', 'Metallic', 'Roughness', 'Alpha', 'Emission Color', 'Emission Strength', 'Transmission Weight']:
                        i = nd.inputs.get(k)
                        if i is None: continue
                        if i.is_linked:
                            f = i.links[0].from_node
                            while f.type not in ('TEX_IMAGE',) and any(x.is_linked for x in f.inputs): f = next(x for x in f.inputs if x.is_linked).links[0].from_node
                            info[k] = 'tex:' + (f.image.filepath if getattr(f, 'image', None) else f.type)
                        else:
                            v = i.default_value; info[k] = list(v) if hasattr(v, '__len__') else v
            info['blend'] = getattr(m, 'surface_render_method', '')
        mats.append(info)
    anc = []; p = o.parent
    while p: anc.append(p.name); p = p.parent
    key = f'p{n}'
    arrays[key + '_pos'] = pos; arrays[key + '_nrm'] = nrm.astype(np.float32); arrays[key + '_uv'] = uv
    arrays[key + '_tri'] = tl.reshape(-1, 3); arrays[key + '_mat'] = tm
    parts.append({'key': key, 'name': o.name, 'ancestors': anc, 'materials': mats})
np.savez_compressed(out + '.npz', **arrays)
groups = {o.name: [x * 1000.0 for x in o.matrix_world.translation] for o in bpy.data.objects if o.type != 'MESH'}
json.dump({'parts': parts, 'groups': groups}, open(out + '.json', 'w'), indent=1)
print('PARTS', len(parts))
