# Samsung's Galaxy S26 Ultra (exported by export.py) -> Bezelcut model file (BCLM, see common.py),
# upright facing +z, the screen's middle at the origin, millimetres. Samsung publishes one file a
# colour, all the same shape: one is packed, and the engine tints it (galaxy_model.rs, whose
# classes these are). Its lenses are flat photographs with a highlight painted in, so only their
# sizes are kept, for the engine's own optics; the flash is the engine's too.
# python3 convert_galaxy.py <out.bclm> <stem>
import sys, os, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common as F

out, stem = sys.argv[1:3]
FRAME, ANTENNA, RECESS, BACK, COLLAR, BEVEL, LENS, DARK, CONTACT, MARK, FRONT, HOLE, FRONT_LENS = range(20, 33)
ROLES = {
    'Rearcase': FRAME, 'Rearcase_light': FRAME, 'Antenna_Plastic': ANTENNA, 'Antenna_Plastic_light': ANTENNA, 'Rearcase_hole': RECESS,
    'Backcover_Glass': BACK, 'BackCam_Frame': COLLAR, 'BackCam_Frame_2': COLLAR, 'BackCam_Frame_Edge': BEVEL, 'BackCam_Glass': LENS,
    'Flash_Glass': None, 'Blackhole': DARK, 'USB_1': DARK, 'USB_2': CONTACT, 'Samsung_Logo': MARK, 'Front_Bezel': FRONT,
    'FrontCam_Glass': FRONT_LENS, 'BackCam_Body': None, 'BackCam_Lense': None, 'BackCam_Ring': None, 'BackCam_Sensor': None,
}
# The file leaves out the cover glass, and shows what's under it that much below the frame's rim.
COVER = 0.35
# Each camera's front element as a share of its glass, by its place down the back (mm above the
# middle), and how strongly it's coated. The upper small one is the laser's plain dark window.
ELEMENTS = {(24, 67): (0.34, 1.0), (24, 49): (0.32, 1.0), (24, 30): (0.44, 1.0), (6, 67): (0.30, 0.25), (6, 49): (0.36, 1.0)}
CENTRES = [(24.17, 66.92), (24.17, 48.7), (24.17, 30.49), (6.17, 66.9), (6.17, 48.7)]

parts = F.load(stem)
# The file stands along +z with its back to +y.
def turn(v): return np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)
name = lambda p: p['mats'][0]['name'].split('.')[0]
display = next(p for p in parts if name(p) == 'Display_Activearea')
c = np.array([0.0, 0.0, (display['pos'][:, 2].min() + display['pos'][:, 2].max()) / 2])
shell = turn(np.concatenate([p['pos'] for p in parts if name(p) == 'Rearcase_light']) - c)
half_depth = -shell[:, 2].min()

mats, rows, vmat, tris, at = [], [], [], [], 0
def add(cls, t, pos, nrm, uv, pbr=(0.0, 0.0)):
    global at
    key = [cls, 0, 0, 0, pbr[0], pbr[1], 0.0, 0.0]
    if key not in mats: mats.append(key)
    loops = t.reshape(-1)
    row = np.concatenate([pos[loops], nrm[loops], uv[loops]], 1)
    k = np.concatenate([np.round(row[:, :3] * 2000), np.round(row[:, 3:6] * 200), np.round(row[:, 6:] * 2000)], 1)
    _, first, inv = np.unique(k, axis=0, return_index=True, return_inverse=True)
    rows.append(row[first]); vmat.append(np.full(len(first), mats.index(key), np.uint32)); tris.append(inv.reshape(-1) + at)
    at += len(first)

screen = None
for p in parts:
    cls = ROLES.get(name(p), None if name(p) == 'Display_Activearea' else 'unknown')
    if cls == 'unknown': sys.exit('a part this converter does not know: ' + name(p))
    pos, nrm, t = turn(p['pos'] - c), turn(p['nrm']), p['tri']
    # (Positions are shared between triangles, normals are per corner: one row a corner.)
    if len(pos) != len(nrm): sys.exit('positions and normals differ')
    uv = np.zeros((len(pos), 2))
    if name(p) == 'Display_Activearea':
        screen = pos[t.reshape(-1)][:, :2]
        # Black behind the screen and a little past it: the border stops exactly at its edge, and
        # the room showed through the join as a dashed line.
        pos[:, :2] *= 1.006; pos[:, 2] = half_depth - 0.03
        add(FRONT, t, pos, nrm, uv); continue
    if cls is None: continue
    if cls in (FRONT, FRONT_LENS): pos[:, 2] += COVER
    if cls == MARK: pos[:, 2] -= 0.03
    if cls == FRAME:
        # The step under the camera island, in the back's own finish: as metal, its lip (thinner
        # than a pixel) broke up into dashes.
        step = (pos[t][:, :, 2] < -half_depth - 1e-3).any(1)
        add(BACK, t[step], pos, nrm, uv); t = t[~step]
    if cls == FRONT:
        # The dot round the front camera is a part of its own, inside the screen.
        mid = pos[t].mean(1); dot = np.hypot(mid[:, 0], mid[:, 1] - 75.4) < 2.0
        add(HOLE, t[dot], pos, nrm, uv); t = t[~dot]
    if cls == FRONT_LENS: pos[:, 2] += 0.02
    if cls == BEVEL:
        # The collar's flat top is as dark as its side, and so is the hair-thin edge inside it
        # (bright, it was a dotted ring): only the outer cut edge shines.
        mid = pos[t].mean(1); near = np.min([np.hypot(mid[:, 0] - x, mid[:, 1] - y) - (8.0 if x > 10 else 4.4) for x, y in CENTRES], 0)
        dull = (np.abs(nrm[t].mean(1)[:, 2]) > 0.97) | (near < 0)
        add(COLLAR, t[dull], pos, nrm, uv); t = t[~dull]
    if cls == LENS:
        # Only the glass's face: the shader draws what's behind it.
        face = t[nrm[t].mean(1)[:, 2] < -0.5]; mid = pos[face].mean(1)
        for (x, y), pbr in ELEMENTS.items():
            mine = face[np.hypot(mid[:, 0] - x, mid[:, 1] - y) < 9.0]; q = pos[mine.reshape(-1)]
            m = (q.min(0) + q.max(0)) / 2; r = np.ptp(q[:, 0]) / 2
            # Seen from behind, across runs the other way. (A hair larger, to run in under the
            # collar: it stopped 0.03 mm short, which showed as a dotted ring.)
            wide = pos.copy(); wide[:, :2] = m[:2] + (pos[:, :2] - m[:2]) * 1.012
            add(LENS, mine, wide, nrm, np.stack([-(pos[:, 0] - m[0]), pos[:, 1] - m[1]], 1) / r, pbr)
            print('lens', (x, y), 'middle', m.round(2), 'radius', round(r, 2), 'tris', len(mine))
        continue
    add(cls, t, pos, nrm, uv)

pos, vmat = np.concatenate(rows), np.concatenate(vmat)
T = np.concatenate(tris).astype(np.uint32).reshape(-1, 3)
T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]
su, sidx, edge = F.weld_screen(screen)
hw, hh = np.abs(su).max(0)
corner = hw - np.abs(edge[np.abs(edge[:, 1] - hh) < 1e-2][:, 0]).max()
half = np.abs(shell[:, :2]).max(0)
hdr = [hw, hh, corner, half[0], half[1], half_depth, 0.0]
print('screen', np.round([hw, hh, corner], 2), 'half', np.round(half, 2), 'half depth', round(half_depth, 2), 'verts', len(pos), 'tris', len(T))
F.write_bclm(out, 1, hdr, mats, pos.astype(np.float32), vmat, T, su, sidx, [('black', [[r[4], r[5]] for r in mats], np.full((len(pos), 3), 128))])
