# Apple AR iPhone (exported by export.py, once per colour) -> Bezelcut model file (BCLM, see
# common.py). Apple's file holds the Pro and the Pro Max, each posed for AR; this takes one,
# stands it upright facing +z (the screen's middle at the origin, millimetres) and samples each
# textured colour into the vertices, for every colour.
# python3 convert_phone.py <pro|max> <out.bclm> <textures folder> <name=stem> [name=stem ...]
import sys, os, numpy as np
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as F

which, out, tex_dir = sys.argv[1], sys.argv[2], sys.argv[3]
stems = [a.split('=', 1) for a in sys.argv[4:]]
textures = {}
for root, _, files in os.walk(tex_dir):
    for f in files: textures[f] = os.path.join(root, f)

def phone_parts(stem):
    parts = F.load(stem)
    # The Pro Max is the wider; Blender names its copies `.001`.
    sets = {False: [], True: []}
    for p in parts: sets['.001' in ''.join(p['anc'])].append(p)
    width = {k: np.ptp(np.concatenate([p['pos'] for p in v]), 0).max() for k, v in sets.items()}
    wide = max(width, key=lambda k: np.ptp(np.concatenate([p['pos'] for p in sets[k]])[:, 0]) + np.ptp(np.concatenate([p['pos'] for p in sets[k]])[:, 2]))
    return sets[wide] if which == 'max' else sets[not wide]

def frame(parts):
    scr = [(p, mi) for p in parts for mi, m in enumerate(p['mats']) if F.is_screen(m)][0]
    p, mi = scr
    q = p['pos'][np.unique(p['tri'][p['tm'] == mi])]
    c0 = q.mean(0); _, _, vt = np.linalg.svd(q - c0)
    up, n = vt[0], vt[2]
    allpos = np.concatenate([x['pos'] for x in parts])
    if ((allpos - c0) @ n).mean() > 0: n = -n                       # the body is behind the screen
    back = allpos[((allpos - c0) @ n) < ((allpos - c0) @ n).min() + 1.0]
    if ((back - c0) @ up).mean() < 0: up = -up                      # the cameras are at the top
    x = np.cross(up, n)
    l = np.stack([(q - c0) @ x, (q - c0) @ up], 1)
    mid = (l.max(0) + l.min(0)) / 2
    c = c0 + x * mid[0] + up * mid[1]
    return c, x, up, n

def srgb_to_linear(c):
    c = c / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)

def sample(path, uv):
    im = np.asarray(Image.open(path).convert('RGB')).astype(np.float64)
    h, w = im.shape[:2]
    x = np.mod(uv[:, 0], 1.0) * (w - 1); y = (1.0 - np.mod(uv[:, 1], 1.0)) * (h - 1)
    return srgb_to_linear(im[y.round().astype(int).clip(0, h - 1), x.round().astype(int).clip(0, w - 1)])

def texture_mean(path):
    return float(np.asarray(Image.open(path).convert('L')).mean() / 255.0)

def scalar(v, default):
    if isinstance(v, str):
        name = v.split('/')[-1].replace('tex:', '')
        return texture_mean(textures[name]) if name in textures else default
    return float(v) if v is not None else default

# Geometry, materials and classes from the first colour; colours from each.
first = phone_parts(stems[0][1])
c, X, U, N = frame(first)
def local(q): return np.stack([(q - c) @ X, (q - c) @ U, (q - c) @ N], 1)
def local_n(v): return np.stack([v @ X, v @ U, v @ N], 1)
allp = local(np.concatenate([p['pos'] for p in first]))
# The back glass: the deepest plane holding much of the phone's footprint (the camera plateau
# is deeper but smaller; inside plates are larger but shallower).
zs, areas = [], []
for p in first:
    l = local(p['pos']); t = l[p['tri']]
    nz = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]); a = np.linalg.norm(nz, axis=1) / 2
    facing = nz[:, 2] / np.maximum(2 * a, 1e-12) < -0.95
    zs.append(t[facing][:, :, 2].mean(1)); areas.append(a[facing])
zs, areas = np.concatenate(zs), np.concatenate(areas)
hist, edges = np.histogram(zs, bins=np.arange(zs.min(), 0.5, 0.1), weights=areas)
foot = np.ptp(allp[:, 0]) * np.ptp(allp[:, 1])
back_z = edges[np.nonzero(hist > 0.4 * foot)[0].min()] + 0.05
half_depth = -back_z / 2
print('back glass at', round(back_z, 2), 'mm; half depth', round(half_depth, 3))

# Covers: the flat, round see-through panes over the cameras and the flash. They aren't drawn;
# what lies under one is, as seen through glass (class 5), along with the see-through lens
# elements there.
mid_z = -half_depth
covers = []                        # (centre, radius, depth, kind): 'lens', 'flash' or 'front'
cover_kind = {}                    # (part, material) -> its kind
for pi, p in enumerate(first):
    for mi, m in enumerate(p['mats']):
        sel = p['tm'] == mi
        if not sel.any() or m.get('blend') != 'BLENDED': continue
        q = local(p['pos'][np.unique(p['tri'][sel])])
        ext = np.ptp(q, 0)
        if ext[2] < 0.05 and 1.0 < ext[0] < 15.0 and abs(ext[0] - ext[1]) < 0.1 * ext[0]:
            # (A metal one is the flash's.)
            kind = 'front' if q[:, 2].mean() > mid_z else 'flash' if scalar(m.get('Metallic'), 0.0) >= 0.9 else 'lens'
            covers.append((q[:, :2].mean(0), ext[0] / 2 * 0.98, abs(q[:, 2].mean() - mid_z), kind))
            cover_kind[(pi, mi)] = kind
print('covers', [(c[3], np.round(c[0], 1).tolist()) for c in covers])
# The polished rings round the lenses: every point just outside a lens's cover.
lens_covers = [(ctr, r) for ctr, r, _, kind in covers if kind == 'lens']
def ring_of(c):
    d = np.min([np.linalg.norm(c[:, :2] - ctr, axis=1) / r for ctr, r in lens_covers], 0)
    return (d > 0.85) & (d < 1.3)
def under_cover(c, which):
    out = np.zeros(len(c), bool)
    for ctr, r, out_z, kind in covers:
        if kind != which: continue
        depth = np.abs(c[:, 2] - mid_z)
        out |= (np.linalg.norm(c[:, :2] - ctr, axis=1) < r) & (depth < out_z - 0.005) & (depth > out_z - 5.0)
    return out

# The back's see-through coat: a large flat sheet over the glass window. It isn't drawn; what
# lies just under it is, under the engine's own satin coat (class 7), the maker's mark among it
# (class 6: a small part in the middle of the back).
sheets = []
by_material = {}
for p in first:
    for mi, m in enumerate(p['mats']):
        sel = p['tm'] == mi
        if sel.any() and m.get('blend') == 'BLENDED':
            by_material.setdefault(m['name'], []).append(local(p['pos'][p['tri'][sel].reshape(-1)]).reshape(-1, 3, 3))
for t in by_material.values():
    t = np.concatenate(t); q = t.reshape(-1, 3)
    if np.ptp(q[:, 2]) < 0.6 and abs(q[:, 2].mean() - back_z) < 0.6 and np.ptp(q[:, 0]) > 30.0:
        # Its outline as a mask (all its parts: the mark's is apart), 0.1 mm a pixel, a little
        # inside the edge.
        lo, hi = q.min(0), q.max(0)
        img = Image.new('L', (int((hi[0] - lo[0]) * 10) + 1, int((hi[1] - lo[1]) * 10) + 1))
        draw = ImageDraw.Draw(img)
        for tri in t:
            draw.polygon([((x - lo[0]) * 10, (y - lo[1]) * 10) for x, y in tri[:, :2]], fill=255)
        mask = np.asarray(img.filter(ImageFilter.MinFilter(5))) > 0
        sheets.append((lo, hi, mask))
print('coats', len(sheets))
def under_coat(c):
    out = np.zeros(len(c), bool)
    for lo, hi, mask in sheets:
        i = np.clip(((c[:, 1] - lo[1]) * 10).astype(int), 0, mask.shape[0] - 1)
        j = np.clip(((c[:, 0] - lo[0]) * 10).astype(int), 0, mask.shape[1] - 1)
        inside = np.all((c[:, :2] > lo[:2]) & (c[:, :2] < hi[:2]), 1) & mask[i, j]
        out |= inside & (c[:, 2] > lo[2] - 0.05) & (c[:, 2] < hi[2] + 1.0)
    return out
def is_mark(pts):
    lo, hi = pts.min(0), pts.max(0)
    return (hi - lo)[:2].max() < 25.0 and abs((hi[0] + lo[0]) / 2) < 2.0 and hi[1] < 30.0 and (hi - lo)[:2].min() > 5.0

screen_tris = None
mats, mat_index, rows, vmat, tris, base = [], {}, [], [], [], 0
sources = []                       # per kept chunk: (part index, material index, loops)
for pi, p in enumerate(first):
    for mi, m in enumerate(p['mats']):
        sel = p['tm'] == mi
        if not sel.any(): continue
        if F.is_screen(m):
            screen_tris = local(p['pos'][p['tri'][sel].reshape(-1)])[:, :2]; continue
        if 'Base Color' not in m: continue
        tri = p['tri'][sel]
        cen = local(p['pos'][tri].mean(1))
        ext = np.ptp(local(p['pos'][np.unique(tri)]), 0)
        rgb0 = m['Base Color'] if not isinstance(m['Base Color'], str) else [1.0, 1.0, 1.0]
        if cover_kind.get((pi, mi)) in ('flash', 'front'):
            continue                   # not drawn: what's under them is seen
        if cover_kind.get((pi, mi)) == 'lens':
            fixed = 13                 # a lens's cover: a soft mirror of the studio, as Matte draws it
        elif m.get('blend') != 'BLENDED' and scalar(m.get('Metallic'), 0.0) > 0.5 and scalar(m.get('Roughness'), 0.5) < 0.1 \
                and lens_covers and np.all(ring_of(cen)):
            fixed = 12                 # the polished rings round the lenses: the finish's metal
        elif max(rgb0[:3]) < 0.06 and scalar(m.get('Roughness'), 0.5) < 0.05 and ext[:2].max() < 9.0 and cen[:, 2].mean() < back_z - 0.5:
            fixed = 10                 # the LiDAR window: polished black glass on the plateau
        else:
            fixed = None
        # 0 plain, 1 under a lens's cover, 2 under the back's coat, 3 under the flash's cover, 4
        # under the front camera's.
        where = np.zeros(len(tri), int) if fixed is not None else \
            np.select([under_cover(cen, 'flash'), under_cover(cen, 'front'), under_cover(cen, 'lens'), under_coat(cen)], [3, 4, 1, 2], 0)
        for g in (0, 1, 2, 3, 4):
            keep = where == g
            # (See-through parts elsewhere, the covers and coat among them, aren't drawn; but for
            # metal ones, the flash's.)
            see_through = m.get('blend') == 'BLENDED' and scalar(m.get('Metallic'), 0.0) < 0.9
            if not keep.any() or (see_through and g not in (1, 3, 4) and fixed is None): continue
            loops = tri[keep].reshape(-1)
            pos = local(p['pos'][loops]); nrm = local_n(p['nrm'][loops])
            dark = not isinstance(m['Base Color'], str) and max(m['Base Color'][:3]) < 0.06
            front = pos[:, 2].min() > -0.8 and (nrm[:, 2] > 0.9).mean() > 0.5
            # 4: the front's black glass; 5 seen through a cover; 6, 7 under the back's coat; 10 a
            # mirror of the studio; 12 the lenses' rings; 13 their covers; 14 the flash, seen through its
            # cover; 15 the island; 16 the front camera in it. (8 and 9,
            # the finish's own metal, come below.)
            island = dark and front and np.ptp(pos[:, 0]) < 30.0 and pos[:, 1].min() > allp[:, 1].max() - 15.0
            cls = fixed if fixed is not None else 16 if g == 4 else 15 if island else 14 if g == 3 else 5 if g == 1 else (6 if is_mark(pos) else 7) if g == 2 else 4 if dark and front else 0
            key = (m['name'], cls)
            if key not in mat_index:
                mat_index[key] = len(mats)
                mats.append([cls, 0, 0, 0, scalar(m.get('Metallic'), 0.0), scalar(m.get('Roughness'), 0.5), 0.0, 0.0])
            if cls in (6, 7) or g == 2:
                # The window is flat: its normals, blended across long thin triangles from its
                # rounded edge, would lay light wedges over it.
                nrm = np.where(nrm[:, 2:3] < -0.5, np.array([0.0, 0.0, -1.0]), nrm)
            pos[:, 2] += half_depth
            row = np.concatenate([pos, nrm, np.zeros((len(pos), 2))], 1)
            k = np.concatenate([np.round(row[:, :3] * 2000), np.round(row[:, 3:6] * 200)], 1)
            _, firsti, inv = np.unique(k, axis=0, return_index=True, return_inverse=True)
            rows.append(row[firsti]); vmat.append(np.full(len(firsti), mat_index[key], np.uint32)); tris.append(inv.reshape(-1) + base)
            sources.append((pi, mi, loops[firsti], key)); base += len(firsti)
pos_all = np.concatenate(rows).astype(np.float32); vmat = np.concatenate(vmat)
T = np.concatenate(tris).astype(np.uint32).reshape(-1, 3)
T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]

su, sidx, bpts = F.weld_screen(screen_tris)
hw, hh = np.abs(su).max(0)
top = bpts[np.abs(bpts[:, 1] - hh) < 1e-3]; corner = hw - np.abs(top[:, 0]).max()
body_lo, body_hi = allp[:, :2].min(0), allp[:, :2].max(0)
body_half = (body_hi - body_lo) / 2
hdr = [hw, hh, corner, body_half[0], body_half[1], half_depth, (body_hi[1] + body_lo[1]) / 2]

# A material mostly under the coat is the window, all of it (its rounded rim runs past the
# coat's edge); one barely under it is not.
for name in {k[0] for k in mat_index}:
    n7 = sum((vmat == i).sum() for k, i in mat_index.items() if k[0] == name and mats[i][0] == 7)
    n = sum((vmat == i).sum() for k, i in mat_index.items() if k[0] == name)
    for k, i in mat_index.items():
        if k[0] == name and mats[i][0] in (0, 7):
            mats[i][0] = 7 if n7 >= 0.25 * n else 0

colours = []
for name, stem in stems:
    parts = phone_parts(stem)
    assert len(parts) == len(first), 'colours differ in parts'
    rgb = np.zeros((len(pos_all), 3)); pbr = [[r[4], r[5]] for r in mats]
    at = 0
    for (pi, mi, loops, key) in sources:
        p = parts[pi]; m = p['mats'][mi]
        assert m['name'] == key[0], (m['name'], key)
        bc = m['Base Color']
        if isinstance(bc, str):
            nm = bc.split('/')[-1].replace('tex:', '')
            col = sample(textures[nm], p['uv'][loops]) if nm in textures else np.full((len(loops), 3), 0.5)
        else:
            col = np.tile(np.array(bc[:3]), (len(loops), 1))
        rgb[at:at + len(loops)] = col
        pbr[mat_index[key]] = [scalar(m.get('Metallic'), 0.0), scalar(m.get('Roughness'), 0.5)]
        at += len(loops)
    # The window's colour: its top-to-bottom gradient, fitted (sampled at the corners of large
    # triangles, it laid wedges of light and shade over the glass).
    for k in [k for k, mt in enumerate(mats) if mt[0] == 7]:
        win = vmat == k
        y = pos_all[win, 1].astype(np.float64)
        A = np.stack([np.ones_like(y), y], 1)
        coef, *_ = np.linalg.lstsq(A, rgb[win], rcond=None)
        rgb[win] = A @ coef
    srgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.power(np.clip(rgb, 0, 1), 1 / 2.4) - 0.055)
    colours.append((name, pbr, np.round(np.clip(srgb, 0, 1) * 255)))
# The finish's own metal (8): what changes colour with the finish; the most of it (9) is the
# frame and plateau the engine's finishes are measured on.
lin_sets = np.stack([np.where(c[2] / 255.0 <= 0.04045, c[2] / 255.0 / 12.92, ((c[2] / 255.0 + 0.055) / 1.055) ** 2.4) for c in colours])
for i, mt in enumerate(mats):
    sel = vmat == i
    if mt[0] == 0 and sel.any():
        med = np.median(lin_sets[:, sel], 1)
        if np.ptp(med, 0).max() > 0.02:
            mt[0] = 8
finish = [i for i, mt in enumerate(mats) if mt[0] == 8]
mats[max(finish, key=lambda i: (vmat == i).sum())][0] = 9
print('classes', [int(m[0]) for m in mats])
print(which, 'screen', np.round([hw, hh, corner], 3), 'body half', np.round(body_half, 2), 'centre y', round(hdr[6], 3), 'materials', len(mats), 'verts', len(pos_all), 'tris', len(T), 'colours', [c[0] for c in colours])
F.write_bclm(out, 1, hdr, mats, pos_all, vmat, T, su, sidx, colours)
