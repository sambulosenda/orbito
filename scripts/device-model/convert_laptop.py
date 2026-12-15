# Apple AR laptop (exported by export.py) -> Bezelcut model file (BCLM, see common.py).
# python3 convert_laptop.py <stem> <out.bclm> <this folder>
# Lid space: x right, y up the lid, z out of the screen; millimetres; the screen's middle at
# (0, 0, lid_half_depth). The base is turned about Apple's hinge pivot so the lid stands REST
# degrees open (Apple's file has it at 110).
import sys, struct, os, numpy as np
sys.path.insert(0, sys.argv[3])
import common as F
src, out = sys.argv[1], sys.argv[2]
REST = np.radians(92.0); LEAN = REST - np.pi / 2
parts = F.load(src)
f = F.frame(parts, None); c, u, n = f['c'], f['u'], f['n']; hw, hh = f['half']
lid_group = [g for g in F.find_lid_group(parts)][1][0]
PIVOT = np.array(F.groups(src)[lid_group][1:])                 # the lid group's origin (y, z), mm: its hinge
def in_lid(p): return any(lid_group in a for a in p['anc'])
def lidc(q): return np.stack([q[:, 0] - c[0], (q - c) @ u, (q - c) @ n], 1)
ALU = np.array([0.093, 0.089, 0.095])
def is_alu(m):
    bc, me, ro = m.get('Base Color'), m.get('Metallic'), m.get('Roughness')
    return isinstance(bc, list) and not isinstance(me, str) and me is not None and me > 0.99 and isinstance(ro, str) and np.abs(np.array(bc[:3]) - ALU).max() < 0.03
def classify(m, lid):
    """-> None to drop, or (cls, colour, metal, rough): cls 0 as given, 1 aluminium, 2 the mark"""
    if 'Base Color' not in m or F.is_screen(m) or m.get('blend') == 'BLENDED': return None
    bc, me, ro = m['Base Color'], m.get('Metallic', 0.0), m.get('Roughness', 0.5)
    if isinstance(bc, str):
        if isinstance(me, str): return (0, [0.03, 0.03, 0.032], 0.0, 0.7)      # the feet
        return (0, [0.008, 0.009, 0.014], 0.0, 0.5)
    if is_alu(m): return (1, [1, 1, 1], 1.0, 0.4)
    if min(bc[:3]) > 0.95 and lid: return (2, [1, 1, 1], 1.0, 0.1)           # the mark on the lid's back
    return (0, list(bc[:3]), float(me) if not isinstance(me, str) else 0.5, float(ro) if not isinstance(ro, str) else 0.5)

base_alu = np.concatenate([p['pos'] for p in parts if not in_lid(p) and any(is_alu(m) for m in p['mats'])])
z_deck = np.percentile(base_alu[:, 2], 99.5); y_front, y_back = base_alu[:, 1].min(), base_alu[:, 1].max()
z_feet = np.concatenate([p['pos'] for p in parts if not in_lid(p)])[:, 2].min()
lid_all = np.concatenate([lidc(p['pos']) for p in parts if in_lid(p)])
v_top, v_bot, lid_hw = lid_all[:, 1].max(), lid_all[:, 1].min(), np.abs(lid_all[:, 0]).max()
alu_lid = np.concatenate([lidc(p['pos']) for p in parts if in_lid(p) and any(is_alu(m) for m in p['mats'])])
w_back = alu_lid[np.abs(alu_lid[:, 1]) < 60][:, 2].min()
half_depth = -w_back / 2
P3 = np.array([0.0, PIVOT[0], PIVOT[1]])
pv = np.array([(P3 - c) @ u, (P3 - c) @ n])                      # the pivot in the lid's (y, z), before + half_depth
dirv = np.array([-np.sin(LEAN), np.cos(LEAN)]); upv = np.array([np.cos(LEAN), np.sin(LEAN)])
def base_to_lid(q, vec=False):
    # The base turned about the pivot: world -y (toward the front) runs along dirv, world z up upv.
    dy, dz = (q[:, 1], q[:, 2]) if vec else (q[:, 1] - PIVOT[0], q[:, 2] - PIVOT[1])
    yz = np.outer(-dy, dirv) + np.outer(dz, upv)
    if not vec: yz += pv
    return np.stack([q[:, 0] - (0 if vec else c[0]), yz[:, 0], yz[:, 1]], 1)

mats, mat_index = [], {}
def mat_id(key):
    if key not in mat_index: mat_index[key] = len(mats); mats.append(key)
    return mat_index[key]
V, I, base = [], [], 0
screen_tris = None; grille = []
for p in parts:
    lid = in_lid(p)
    for mi, m in enumerate(p['mats']):
        sel = p['tm'] == mi
        if not sel.any(): continue
        loops = p['tri'][sel].reshape(-1)
        pos, nrm = p['pos'][loops], p['nrm'][loops]
        if F.is_screen(m):
            screen_tris = lidc(pos)[:, :2].copy(); continue
        if m.get('blend') == 'BLENDED' and isinstance(m.get('Transmission Weight'), str) and not lid:
            t = pos.reshape(-1, 3, 3)
            for side in (t[:, :, 0].mean(1) < 0, t[:, :, 0].mean(1) >= 0):
                q = t[side].reshape(-1, 3)
                if len(q): grille.append((q[:, 0].min(), q[:, 0].max(), q[:, 1].min(), q[:, 1].max(), q[:, 2].mean()))
            continue
        k = classify(m, lid)
        if k is None: continue
        cls, col, me, ro = k
        if lid: lp = lidc(pos); ln = np.stack([nrm[:, 0], nrm @ u, nrm @ n], 1)
        else:
            # (The key legends: lifted off the caps they're printed on, or the two fight.)
            if cls == 0 and min(col) > 0.7 and not lid: pos = pos + nrm * 0.02
            lp = base_to_lid(pos); ln = base_to_lid(nrm, vec=True)
        lp[:, 2] += half_depth
        mid = mat_id((cls, *[round(x, 4) for x in col], round(me, 3), round(ro, 3), 0.0, 1.0 if lid else 0.0))
        row = np.concatenate([lp, ln, np.zeros((len(lp), 2))], 1).astype(np.float32)
        key = np.concatenate([np.round(row[:, :3] * 2000), np.round(row[:, 3:6] * 200)], 1)
        _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
        V.append((row[first], np.full(len(first), mid, np.uint32))); I.append(inv.reshape(-1) + base); base += len(first)
# The speaker grilles: strips of round holes through the deck beside the keys, a row of
# holes per strip (the shader's perforation: uv.x is -(2 + the hole column), uv.y across the row).
PITCH = 0.78
gid = mat_id((3, 1, 1, 1, 1.0, 0.4, 0.0, 0.0))
for x0, x1, y0, y1, z in grille:
    cols = round((x1 - x0) / PITCH); rows = int((y1 - y0) / PITCH)
    for r in range(rows):
        ya, yb = y1 - r * PITCH, y1 - (r + 1) * PITCH
        q = np.array([[x0, ya, z + 0.02], [x1, ya, z + 0.02], [x1, yb, z + 0.02], [x0, yb, z + 0.02]])
        lp = base_to_lid(q); lp[:, 2] += half_depth
        ln = base_to_lid(np.array([[0, 0, 1.0]] * 4), vec=True)
        uv = np.array([[-2.0, 0.0], [-2.0 - cols, 0.0], [-2.0 - cols, 1.0], [-2.0, 1.0]])
        V.append((np.concatenate([lp, ln, uv], 1).astype(np.float32), np.full(4, gid, np.uint32)))
        I.append(np.array([0, 2, 1, 0, 3, 2]) + base); base += 4
pos_all = np.concatenate([v for v, _ in V]); mid_all = np.concatenate([m for _, m in V])
T = np.concatenate(I).astype(np.uint32).reshape(-1, 3)
T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]
# Screen: weld; the outline's corner.
su, sinv, bpts = F.weld_screen(screen_tris)
top = bpts[np.abs(bpts[:, 1] - hh) < 1e-3]; corner = hw - np.abs(top[:, 0]).max()
deck_back = base_to_lid(np.array([[0, y_back, z_deck]]))[0]
hdr = [hw, hh, corner, v_top, v_bot, lid_hw, half_depth, 0.0, pv[0], pv[1] + half_depth, deck_back[1], deck_back[2] + half_depth,
       y_back - y_front, z_deck - z_feet, np.degrees(REST)]
print('grilles', len(grille), 'header', np.round(hdr, 3)); print('materials', len(mats), 'verts', len(pos_all), 'tris', len(T), 'screen', len(su))
F.write_bclm(out, 0, hdr, mats, pos_all, mid_all, T, su, sinv)
