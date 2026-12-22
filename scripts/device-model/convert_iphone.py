# Apple AR iPhone 17 or iPhone Air (exported by export.py) -> Bezelcut model file (BCLM, see
# common.py), upright facing +z, the screen's middle at the origin, millimetres. Each file holds
# one phone in one colour, so its parts are named here by material; the engine tints them to the
# other finishes (phone_model.rs, whose classes these are).
# python3 convert_iphone.py <17|air> <out.bclm> <textures folder> <stem>
import sys, os, numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as F

which, out, tex_dir, stem = sys.argv[1:5]
textures = {f: os.path.join(r, f) for r, _, fs in os.walk(tex_dir) for f in fs}

# Material (its name's first six letters) -> class, or per part (by number). None: not drawn.
# The back is a see-through shell over an inner plate; the shell is drawn, solid, in the plate's
# place, so its rounded edge meets the frame. Likewise the maker's mark.
ROLES = {
    '17': dict(name='lavender', materials={
        'GSJgRp': 8, 'DxdFoU': 5, 'QHnEMQ': 8, 'fYsaJy': 14, 'EbFQbF': 6, 'kqZbam': None, 'eqbTxK': 0, 'TeFnKc': None,
        'jDXRoU': None, 'EjuWyg': 8, 'KChxKE': None, 'ttTjyn': 8, 'SSCOTR': 9, 'botRks': 7, 'fWQfgg': 5, 'wiybng': 0,
        'yYDPOM': 14, 'HktMNK': 14, 'clyywH': 5, 'oKEipc': 17, 'jRmiBE': None, 'ZjKSoj': 4, 'usxIwv': 0, 'eACjfD': 8,
        'sWPfdE': 8, 'BZMPiK': 8, 'XccLaG': 13, 'EIyjzt': 15, 'VvBkqo': 14, 'qctyuj': 8, 'lBQHEy': None, 'ThlRTl': 9, 'NWVRqx': 7,
    }, seal=(6, 18), metal=(0.63, 0.53, 0.75), parts={6: 8, 18: 8, 10: 5, 15: 12, 17: None, 25: 12, 29: 5, 33: 15, 39: 16, 51: 16, 52: 16, 62: 5, 68: 16, 69: 16, 74: 5}),
    'air': dict(name='skyblue', materials={
        'nDDUru': 0, 'bozFpt': None, 'cdkzsM': 9, 'bRQxpe': 8, 'OEfwEa': 6, 'iQihqV': 5, 'KwWjcB': 0, 'IJiGJX': 7, 'XbIMcO': 13,
        'XJBDPV': 0, 'VhajVE': None, 'IQfpoX': None, 'qzTeHy': 7, 'AzVoGz': None, 'mOhEPS': 4, 'EPeQHr': 5, 'VKeMIH': 0,
        'wVjTyq': 5, 'xsPKrM': None, 'aDgAKT': 8, 'giFWus': None, 'EDOyia': 7, 'FVWIzb': 7, 'vGjIKD': 14, 'offBMu': 15,
        'ChSRIS': 9, 'WRXPXf': 8, 'rXVscJ': 14, 'aYWcAJ': 8, 'dzQFRw': 14, 'FbKvlZ': 7, 'wICDXt': 14, 'ZvqQfy': 16, 'RNSswM': 8,
    }, seal=(23, 36), metal=(0.44, 0.53, 0.60), holes=(7, 21), parts={2: 12, 5: 16, 9: 5, 23: 8, 25: 5, 36: 8, 35: 15, 45: 0, 47: 16, 49: 0, 64: 16}),
}[which]

def lin(c):
    c = c / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
def texture(v): return textures.get(v.split('/')[-1].replace('tex:', '')) if isinstance(v, str) else None
def scalar(v, default):
    if isinstance(v, str):
        return float(np.asarray(Image.open(texture(v)).convert('L')).mean() / 255.0) if texture(v) else default
    return default if v is None else float(v)
def base(m, uv):
    path = texture(m['Base Color'])
    if path is None:
        return np.tile(np.array(m['Base Color'][:3]) if not isinstance(m['Base Color'], str) else np.full(3, 0.5), (len(uv), 1))
    im = np.asarray(Image.open(path).convert('RGB')).astype(np.float64); h, w = im.shape[:2]
    x = np.mod(uv[:, 0], 1.0) * (w - 1); y = (1.0 - np.mod(uv[:, 1], 1.0)) * (h - 1)
    return lin(im[y.round().astype(int), x.round().astype(int)])

parts = F.load(stem)
allw = np.concatenate([p['pos'] for p in parts])
p, mi = next((p, i) for p in parts for i, m in enumerate(p['mats']) if F.is_screen(m))
q = p['pos'][np.unique(p['tri'][p['tm'] == mi])]
c = (q.min(0) + q.max(0)) / 2                       # (both files stand along +z, square to the axes)
N = np.zeros(3); N[int(np.argmin(np.ptp(q, 0)))] = 1.0
if ((allw - c) @ N).mean() > 0: N = -N              # the body is behind the screen
U = np.array([0.0, 0.0, 1.0]); X = np.cross(U, N)
def turn(v): return np.stack([v @ X, v @ U, v @ N], 1)
allp = turn(allw - c)

screen = None
mats, index, rows, vmat, tris, rgb, at = [], {}, [], [], [], [], 0
for pi, p in enumerate(parts):
    for mi, m in enumerate(p['mats']):
        t = p['tri'][p['tm'] == mi]
        if not len(t): continue
        if F.is_screen(m):
            screen = turn(p['pos'][t.reshape(-1)] - c)[:, :2]; continue
        cls = ROLES['parts'][pi] if pi in ROLES['parts'] else ROLES['materials'][m['name'][:6]]
        if cls is None: continue
        key = (m['name'], cls)
        if key not in index:
            index[key] = len(mats)
            mats.append([cls, 0, 0, 0, scalar(m.get('Metallic'), 0.0), scalar(m.get('Roughness'), 0.5), 0.0, 0.0])
        loops = t.reshape(-1)
        row = np.concatenate([turn(p['pos'][loops] - c), turn(p['nrm'][loops]), np.zeros((len(loops), 2))], 1)
        k = np.concatenate([np.round(row[:, :3] * 2000), np.round(row[:, 3:6] * 200)], 1)
        _, first, inv = np.unique(k, axis=0, return_index=True, return_inverse=True)
        rows.append(row[first]); vmat.append(np.full(len(first), index[key], np.uint32)); tris.append(inv.reshape(-1) + at)
        col = base(m, p['uv'][loops][first])
        if np.ptp(row[:, 1]) > 100.0 and cls == 7:
            # The back is one colour. (Its picture has shading painted in round the mark and the
            # flash, which sampled at the corners of large triangles smeared over the glass.)
            col[:] = np.median(col, 0)
        if pi in ROLES['seal']:
            # The black seal between glass and frame is thinner than a pixel, and flickered as
            # dashes along the join: a shade of the frame instead.
            col[:] = np.array(ROLES['metal']) * 0.45
        if pi in ROLES.get('holes', ()):
            # The bottoms of the microphone's and speaker's holes: dark, as they are in shadow.
            col *= 0.05; mats[index[key]][4:6] = [0.0, 0.9]
        rgb.append(col); at += len(first)
pos, vmat, rgb = np.concatenate(rows), np.concatenate(vmat), np.concatenate(rgb)
T = np.concatenate(tris).astype(np.uint32).reshape(-1, 3)
T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]

# The body's thickness: from the screen to the back's flat.
z = pos[(np.isin(vmat, [i for (n, k), i in index.items() if k == 6])), 2]
half_depth = -z.mean() / 2
pos[:, 2] += half_depth
su, sidx, edge = F.weld_screen(screen)
hw, hh = np.abs(su).max(0)
corner = hw - np.abs(edge[np.abs(edge[:, 1] - hh) < 1e-3][:, 0]).max()
lo, hi = allp[:, :2].min(0), allp[:, :2].max(0); half = (hi - lo) / 2
hdr = [hw, hh, corner, half[0], half[1], half_depth, (hi[1] + lo[1]) / 2]
srgb = np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * np.power(np.clip(rgb, 0, 1), 1 / 2.4) - 0.055)
print(which, 'screen', np.round([hw, hh, corner], 2), 'half', np.round(half, 2), 'half depth', round(half_depth, 2), 'centre y', round(hdr[6], 3), 'verts', len(pos), 'tris', len(T))
F.write_bclm(out, 1, hdr, mats, pos.astype(np.float32), vmat, T, su, sidx, [(ROLES['name'], [[r[4], r[5]] for r in mats], np.round(np.clip(srgb, 0, 1) * 255))])
