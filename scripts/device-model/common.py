# Shared by convert_laptop.py and convert_phone.py: load what export.py wrote, find the
# laptop's lid and screen, weld a screen, write the model file.
import json, numpy as np

def load(w):
    P = json.load(open(w + '.json'))['parts']; A = np.load(w + '.npz')
    parts = []
    for p in P:
        k = p['key']
        parts.append(dict(name=p['name'], anc=p['ancestors'], mats=p['materials'], pos=A[k + '_pos'].astype(np.float64) * 1000.0,
                          nrm=A[k + '_nrm'].astype(np.float64), uv=A[k + '_uv'], tri=A[k + '_tri'], tm=A[k + '_mat']))
    return parts

def groups(w):
    return json.load(open(w + '.json'))['groups']

def is_screen(m): return isinstance(m.get('Emission Color'), str)

def find_lid_group(parts):
    # The lid is the group that holds the screen (the part whose material glows from a texture).
    for p in parts:
        if any(is_screen(m) for m in p['mats']):
            # the highest ancestor that doesn't also hold the keyboard: walk up while the group's parts stay off the deck
            for a in p['anc']:
                members = [q for q in parts if a in q['anc']]
                zmax = max(q['pos'][:, 2].max() for q in members); n = sum(len(q['pos']) for q in members)
                yield a, len(members), n
            return

def frame(parts, lid_group):
    scr = next(p for p in parts if any(is_screen(m) for m in p['mats']))
    q = scr['pos']
    c0 = q.mean(0); _, _, vt = np.linalg.svd(q - c0)
    n = vt[2]; n = n if n[1] < 0 else -n          # faces the front (-y)
    x = np.array([1.0, 0, 0]); u = np.cross(n, x); u = u if u[2] > 0 else -u; u /= np.linalg.norm(u)
    v = (q - c0) @ u; xs = q[:, 0]
    c = c0 + u * (v.max() + v.min()) / 2; c[0] = (xs.max() + xs.min()) / 2
    return dict(scr=scr, c=c, u=u, n=n, half=np.array([(xs.max() - xs.min()) / 2, (v.max() - v.min()) / 2]), planar=float(np.abs((q - c0) @ n).max()))

def weld_screen(screen_tris):
    """The screen's triangles (x, y pairs, three per) -> welded points, indices, and its outline's
    boundary points."""
    from collections import Counter
    su, sinv = np.unique(np.round(screen_tris, 3), axis=0, return_inverse=True)
    e = Counter()
    for a, b, c in sinv.reshape(-1, 3):
        for i, j in ((a, b), (b, c), (c, a)): e[(min(i, j), max(i, j))] += 1
    bpts = su[np.unique(np.array([k for k, v in e.items() if v == 1]))]
    return su, sinv.reshape(-1).astype(np.uint32), bpts

def write_bclm(out, kind, hdr, mats, pos, vmat, tris, screen_pts, screen_idx, colours=()):
    """BCLM version 3 (read by core/crates/engine/src/measured.rs). kind 0 a laptop, 1 a phone.
    mats: rows of (class, r, g, b, metallic, roughness, 0, lid). pos: rows of position, normal, uv.
    colours: (name, rows of (metallic, roughness) per material, sRGB u8 rgb per vertex)."""
    import struct, os
    with open(out, 'wb') as f:
        f.write(b'BCLM'); f.write(struct.pack('<III', 3, kind, len(hdr))); f.write(np.array(hdr, '<f4').tobytes())
        f.write(struct.pack('<I', len(mats))); f.write(np.array(mats, '<f4').tobytes())
        f.write(struct.pack('<II', len(pos), tris.size)); f.write(pos.astype('<f4').tobytes()); f.write(vmat.astype('<u4').tobytes()); f.write(tris.astype('<u4').tobytes())
        f.write(struct.pack('<II', len(screen_pts), screen_idx.size)); f.write(screen_pts.astype('<f4').tobytes()); f.write(screen_idx.astype('<u4').tobytes())
        f.write(struct.pack('<I', len(colours)))
        for name, pbr, rgb in colours:
            f.write(name.encode('ascii').ljust(16, b'\0')[:16]); f.write(np.array(pbr, '<f4').tobytes()); f.write(np.asarray(rgb, np.uint8).tobytes())
    print('bytes', os.path.getsize(out))
