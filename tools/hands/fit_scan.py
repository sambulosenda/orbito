# Fits the rigged hand onto a scanned arm, inside Blender: the asset keeps its rig, skin weights,
# UVs and nails, and takes the scan's real shape. Lengths in mm.
#
#   1. the scan, mirrored into a right hand, is turned to lie along the template (forearm axis,
#      hand plane, thumb side) and the template is scaled to its size;
#   2. the template is posed onto it bone by bone (articulated ICP, the root free);
#   3. its skin is drawn onto the scan's surface, a smooth field of small moves (non-rigid);
#   4. each joint goes where the skin round it went, then the finger knuckles and the thumb's base
#      go where a hand has them (place_joints);
#   5. the hand is bound as the scan lies (bind): its rest pose is the scanned pose, so at rest it
#      is the real hand exactly, with no unposing to bend it;
#   6. the skin is made four times finer and laid onto the scan again (densify), and its weights
#      are worked out afresh from the bones where they now are (reweight).
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree


def log(*a): print("[fit]", *a, flush=True)
TIP_SMOOTH = 10


def load_scan(path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new if o.type == 'MESH']
    for o in bpy.context.view_layer.objects: o.select_set(o in meshes)
    bpy.context.view_layer.objects.active = meshes[0]; bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    new = [o for o in bpy.data.objects if o not in before]
    ob.data.transform(ob.matrix_world); ob.parent = None; ob.matrix_world = Matrix.Identity(4)
    for o in new:
        if o is not ob: bpy.data.objects.remove(o)
    b = bmesh.new(); b.from_mesh(ob.data)
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-4)
    for v in b.verts: v.co.x = -v.co.x                       # a left arm, mirrored into a right one
    bmesh.ops.reverse_faces(b, faces=b.faces); b.normal_update()
    edge = np.array([v.index for v in b.verts if v.is_boundary])
    b.to_mesh(ob.data); b.free()
    ob.hide_render = True; ob.name = "scan"
    return ob, edge


def verts(ob):
    a = np.empty(len(ob.data.vertices) * 3, np.float32); ob.data.vertices.foreach_get("co", a); return a.reshape(-1, 3).astype(float)


def vnormals(V, T):
    fn = np.cross(V[T[:, 1]] - V[T[:, 0]], V[T[:, 2]] - V[T[:, 0]])
    N = np.zeros_like(V)
    for k in range(3): np.add.at(N, T[:, k], fn)
    return N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)


def frame(P, ends_away):
    """forearm axis (towards the hand), the thumb's side across it, and their cross: from points."""
    c = P.mean(0); w, U = np.linalg.eigh(np.cov((P - c).T)); u = U[:, 2]
    if np.dot(c - ends_away, u) < 0: u = -u
    s = (P - c) @ u; top = s.max()
    hand = P[s > top - 170]; hc = hand.mean(0)
    w2, U2 = np.linalg.eigh(np.cov((hand - hc).T)); n = U2[:, 0]
    a = np.cross(n, u); a /= np.linalg.norm(a)
    side = P[(s > top - 200) & (s < top - 80)]; l = (side - hc) @ a
    if abs(l.min()) > abs(l.max()): a = -a                 # the thumb sticks out furthest
    n = np.cross(a, u)
    return np.array([u, a, n]), hc, top


def kabsch(p, y, w, pivot=None, scale=False):
    w = w / w.sum()
    if pivot is None: cp, cy = w @ p, w @ y
    else: cp = cy = pivot
    P, Y = p - cp, y - cy
    H = (P * w[:, None]).T @ Y
    U, S, Vt = np.linalg.svd(H); d = np.sign(np.linalg.det(Vt.T @ U.T))
    D = np.diag([1, 1, d]); R = Vt.T @ D @ U.T
    s = (S * np.diag(D)).sum() / (w @ (P * P).sum(1)) if scale else 1.0
    return R, s, cy - s * R @ cp


def rot_quat(R):
    t = np.trace(R)
    if t > 0: s = math.sqrt(t + 1) * 2; return np.array([s / 4, (R[2, 1] - R[1, 2]) / s, (R[0, 2] - R[2, 0]) / s, (R[1, 0] - R[0, 1]) / s])
    i = int(np.argmax(np.diag(R))); j, k = (i + 1) % 3, (i + 2) % 3
    s = math.sqrt(1 + R[i, i] - R[j, j] - R[k, k]) * 2; q = np.zeros(4)
    q[0] = (R[k, j] - R[j, k]) / s; q[1 + i] = s / 4; q[1 + j] = (R[j, i] + R[i, j]) / s; q[1 + k] = (R[k, i] + R[i, k]) / s
    return q


def quat_rot(q):
    w, x, y, z = q / np.linalg.norm(q)
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def damp(R, axis, amount, twist):
    """R turned only `amount` of the way, and its twist about `axis` only `twist` of that."""
    q = rot_quat(R)
    if q[0] < 0: q = -q
    tw = np.r_[q[0], axis * np.dot(q[1:], axis)]; tw = tw / max(np.linalg.norm(tw), 1e-12)
    qi = np.r_[tw[0], -tw[1:]]
    def mul(a, b): return np.r_[a[0] * b[0] - a[1:] @ b[1:], a[0] * b[1:] + b[0] * a[1:] + np.cross(a[1:], b[1:])]
    sw = mul(q, qi)
    def powq(q, t):
        ang = 2 * math.acos(np.clip(q[0], -1, 1)); v = q[1:]; nv = np.linalg.norm(v)
        if nv < 1e-9: return np.array([1.0, 0, 0, 0])
        return np.r_[math.cos(ang * t / 2), v / nv * math.sin(ang * t / 2)]
    return quat_rot(mul(powq(sw, amount), powq(tw, amount * twist)))


class Template:
    def __init__(self, ob, rig):
        self.ob, self.rig = ob, rig
        me = ob.data; Wm = np.array(ob.matrix_world)
        self.V0 = (verts(ob) @ Wm[:3, :3].T + Wm[:3, 3]) * 1000.0
        me.calc_loop_triangles()
        T = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("vertices", T); self.T = T.reshape(-1, 3)
        E = np.empty(len(me.edges) * 2, np.int32); me.edges.foreach_get("vertices", E); self.E = E.reshape(-1, 2)
        self.names = [b.name for b in rig.data.bones]
        self.k = {n: i for i, n in enumerate(self.names)}
        self.parent = [self.k[b.parent.name] if b.parent else -1 for b in rig.data.bones]
        R = np.array(rig.matrix_world)
        self.M = []
        for b in rig.data.bones:
            m = R @ np.array(b.matrix_local); m[:3, 3] *= 1000.0; self.M.append(m)
        self.M = np.array(self.M)
        self.tail = np.array([(R @ np.r_[np.array(b.tail_local), 1.0])[:3] * 1000.0 for b in rig.data.bones])
        gi = {g.index: g.name for g in ob.vertex_groups}
        W = np.zeros((len(me.vertices), len(self.names)))
        for v in me.vertices:
            for g in v.groups:
                n = gi[g.group]
                if n in self.k: W[v.index, self.k[n]] += g.weight
        s = W.sum(1); W[s == 0, self.k["lowerarm01.R"]] = 1; self.W = W / W.sum(1, keepdims=True)
        self.dom = self.W.argmax(1)
        self.order = sorted(range(len(self.names)), key=self.depth)
        self.kids = {i: [j for j in range(len(self.names)) if self.parent[j] == i] for i in range(len(self.names))}
    def depth(self, i): return 0 if self.parent[i] < 0 else 1 + self.depth(self.parent[i])
    def subtree(self, i):
        out = [i]
        for c in self.kids[i]: out += self.subtree(c)
        return out
    def skin(self, S, V):     # S: bones x 4 x 4 skinning matrices (posed from rest), V: rest verts
        A = np.einsum("vk,kij->vij", self.W, S)
        return np.einsum("vij,vj->vi", A[:, :3, :3], V) + A[:, :3, 3]
    def unskin(self, S, P):
        A = np.einsum("vk,kij->vij", self.W, S)
        return np.einsum("vij,vj->vi", np.linalg.inv(A[:, :3, :3]), P - A[:, :3, 3])


def fit(ob, rig, scan_path, report=None):
    tp = Template(ob, rig)
    scan, edge = load_scan(scan_path)
    Ye = verts(scan)[edge]
    # a light copy to fit against: the full scan has three million triangles a few tenths of a mm
    # across, and a search for the nearest of them from a point still far off visits thousands
    dec = scan.modifiers.new("dec", "DECIMATE"); dec.ratio = 0.06
    dg = bpy.context.evaluated_depsgraph_get()
    cme = bpy.data.meshes.new_from_object(scan.evaluated_get(dg)); scan.modifiers.remove(dec)
    coarse = bpy.data.objects.new("scan_coarse", cme); bpy.context.scene.collection.objects.link(coarse); coarse.hide_render = True
    Yc = verts(coarse); Nc = np.array([v.normal for v in cme.vertices])
    log("scan verts", len(verts(scan)), "coarse", len(Yc), "boundary", len(edge), "template verts", len(tp.V0))
    bvh_c = BVHTree.FromObject(coarse, bpy.context.evaluated_depsgraph_get())
    kd_edge = KDTree(len(Ye))
    for i, e in enumerate(Ye): kd_edge.insert(e, i)
    kd_edge.balance()

    # ---- 1. the scan into the template's frame (G: scan -> template), the template to its size ----
    Fs, hs, tops = frame(Yc, Ye.mean(0))
    Ft, ht, topt = frame(tp.V0, tp.M[tp.k["lowerarm01.R"]][:3, 3])
    R0 = Ft.T @ Fs
    # the tips of the middle fingers lined up along the arm, the hands' middles across it
    t0 = ht - R0 @ hs + Ft[0] * ((topt - tops) - ((ht - tp.V0.mean(0)) @ Ft[0] - (hs - Yc.mean(0)) @ Fs[0]))
    G = np.eye(4); G[:3, :3] = R0; G[:3, 3] = t0
    def to_s(P): return (P - G[:3, 3]) @ G[:3, :3]
    def to_t(Q): return Q @ G[:3, :3].T + G[:3, 3]

    def nearest_on_scan(P, N, cut, idx=None):
        idx = np.arange(len(P)) if idx is None else idx
        Ps = to_s(P[idx]); Ns = N[idx] @ G[:3, :3]
        a, b = [], []
        for j, i in enumerate(idx):
            co, nn, fi, d = bvh_c.find_nearest(Ps[j], cut)
            if co is None or nn.dot(Ns[j]) < 0.3 or kd_edge.find(co)[2] < 4.0: continue
            a.append(i); b.append(co)
        return np.array(a, int), to_t(np.array(b, float).reshape(-1, 3)), None

    def nearest_on_template(P, N, cut):
        kd = KDTree(len(P))
        for i, p in enumerate(P): kd.insert(p, i)
        kd.balance()
        Yt = to_t(Yc); Nt = Nc @ G[:3, :3].T
        a, b = [], []
        for j in range(len(Yt)):
            co, i, d = kd.find(Yt[j])
            if d > cut or np.dot(N[i], Nt[j]) < 0.3: continue
            a.append(i); b.append(j)
        return np.array(a, int), Yt[np.array(b, int)]

    # scale and place: a similarity fit of the hand, the template kept where it is (only scaled
    # about its wrist) and the scan moved by the rest of it
    hand = np.where(((tp.V0 - ht) @ Ft[0]) > -60)[0][::3]
    S = np.repeat(np.eye(4)[None], len(tp.names), 0)
    sig = 1.0; piv = tp.M[tp.k["wrist.R"]][:3, 3]
    for it in range(14):
        V = piv + (tp.V0 - piv) * sig; N = vnormals(V, tp.T)
        a, b, _ = nearest_on_scan(V, N, max(6.0, 30.0 - it * 2.5), hand)
        R, s, t = kabsch(V[a], b, np.ones(len(a)), scale=True)
        sig *= s
        # s R V + t ~ b, and the template is scaled about the wrist, not the origin:
        # piv + s (V - piv) ~ R^T (b - t) + (1 - s) piv
        Gi = np.eye(4); Gi[:3, :3] = R.T; Gi[:3, 3] = -R.T @ t + (1 - s) * piv
        G = Gi @ G
        log(f"similarity {it}: pairs {len(a)} scale {sig:.3f} rms {np.sqrt(((V[a] - b) ** 2).sum(1).mean()):.2f}")
    V0 = piv + (tp.V0 - piv) * sig
    M0 = tp.M.copy(); M0[:, :3, 3] = piv + (M0[:, :3, 3] - piv) * sig
    tail0 = piv + (tp.tail - piv) * sig

    # ---- 2. articulated ICP ----
    heads0 = M0[:, :3, 3]
    soft = {n: (0.35, 0.0) for n in tp.names if n.startswith("metacarpal")}
    soft.update({"lowerarm02.R": (0.5, 0.0), "wrist.R": (0.8, 0.2)})
    for sweep in range(26):
        cut = max(4.0, 24.0 - sweep * 1.2)
        P = tp.skin(S, V0); N = vnormals(P, tp.T)
        a1, b1, _ = nearest_on_scan(P, N, cut, np.arange(0, len(P), 2))
        a2, b2 = nearest_on_template(P, N, cut)
        A = np.r_[a1, a2]; B = np.r_[b1, b2]
        for k in tp.order:
            P = tp.skin(S, V0)
            subt = tp.subtree(k); m = np.isin(tp.dom[A], subt)
            if m.sum() < 30: continue
            if tp.parent[k] < 0:
                R, _, t = kabsch(P[A[m]], B[m], np.ones(m.sum()))
                D = np.eye(4); D[:3, :3] = R; D[:3, 3] = t
            else:
                c = (S[k] @ np.r_[heads0[k], 1])[:3]
                R, _, _ = kabsch(P[A[m]], B[m], np.ones(m.sum()), pivot=c)
                ax = (S[k][:3, :3] @ M0[k][:3, 1]); ax /= np.linalg.norm(ax)
                amt, tw = soft.get(tp.names[k], (0.9, 0.3))
                R = damp(R, ax, amt, tw)
                D = np.eye(4); D[:3, :3] = R; D[:3, 3] = c - R @ c
            for j in subt: S[j] = D @ S[j]
        P = tp.skin(S, V0)
        d1 = np.linalg.norm(P[a1] - b1, axis=1)
        log(f"articulated {sweep}: cut {cut:.1f} pairs {len(A)} median {np.median(d1):.2f} p90 {np.percentile(d1, 90):.2f}")

    scan.data.transform(Matrix(G.tolist())); scan.data.update()
    bvh = BVHTree.FromObject(scan, bpy.context.evaluated_depsgraph_get())
    kd_edge = KDTree(len(Ye))
    for i, e in enumerate(to_t(Ye)): kd_edge.insert(e, i)
    kd_edge.balance()
    bpy.data.objects.remove(coarse)

    # ---- 3. non-rigid: the skin onto the scan's surface ----
    P = tp.skin(S, V0)
    heads = np.array([(S[k] @ np.r_[heads0[k], 1])[:3] for k in range(len(tp.names))])
    # each joint as the mean of the skin round it, plus what it was off that mean
    reg = []
    for k, n in enumerate(tp.names):
        own = np.isin(tp.dom, [k] + ([tp.parent[k]] if tp.parent[k] >= 0 else []))
        r = 9.0 if n.startswith("finger") else (16.0 if n.startswith(("metacarpal", "wrist")) else 28.0)
        d = np.linalg.norm(P - heads[k], axis=1); w = np.exp(-(d / r) ** 2) * own * (d < 2.2 * r)
        if w.sum() < 1e-6: w = np.exp(-(d / r) ** 2) * (d < 2.2 * r)
        reg.append((w / w.sum(), heads[k] - (w / w.sum()) @ P))
    e0, e1 = tp.E[:, 0], tp.E[:, 1]; nv = len(P); deg = np.bincount(e0, minlength=nv) + np.bincount(e1, minlength=nv)
    def smooth(D, w, lam, n):
        X = D.copy()
        for _ in range(n):
            acc = np.zeros_like(X)
            for c in range(3): acc[:, c] = np.bincount(e0, X[e1, c], nv) + np.bincount(e1, X[e0, c], nv)
            X = (w[:, None] * D + lam * acc) / (w + lam * deg)[:, None]
        return X
    for it, lam in enumerate([40, 25, 15, 9, 5, 3, 2, 1.2, 0.7, 0.4, 0.25]):
        N = vnormals(P, tp.T); D = np.zeros_like(P); w = np.zeros(nv)
        for i in range(nv):
            p = Vector(P[i]); n = Vector(N[i]); best = None
            for sgn in (1.0, -1.0):
                co, nn, fi, d = bvh.ray_cast(p - n * 0.0, n * sgn, 7.0)
                if co is not None and nn.dot(n) > 0.3 and (best is None or d < best[1]): best = (co, d)
            if best is None:
                co, nn, fi, d = bvh.find_nearest(p, 3.0)
                if co is not None and nn.dot(n) > 0.3: best = (co, d)
            if best is None: continue
            # near the scan's own edges (its cut end, the holes where it saw nothing) it curls and
            # frays: trust it less the nearer, so the skin eases off it instead of creasing
            de = kd_edge.find(best[0])[2]
            if de < 3.0: continue
            D[i] = np.array(best[0]) - P[i]; w[i] = min(1.0, (de - 3.0) / 9.0) ** 2
        X = smooth(D, w, lam, 60)
        P = P + X
        log(f"non-rigid {it}: lam {lam} hits {int(w.sum())} mean move {np.linalg.norm(X, axis=1).mean():.3f} "
            f"residual median {np.median(np.linalg.norm(D[w > 0], axis=1)):.3f}")
    # what folded anyway (a face turned against its neighbours), smoothed out with a ring round it
    for rnd in range(3):
        F = np.cross(P[tp.T[:, 1]] - P[tp.T[:, 0]], P[tp.T[:, 2]] - P[tp.T[:, 0]]); F /= np.maximum(np.linalg.norm(F, axis=1, keepdims=True), 1e-12)
        bad = (F * vnormals(P, tp.T)[tp.T].mean(1)).sum(1) < 0.5
        if not bad.any(): break
        m = np.zeros(nv, bool); m[tp.T[bad].ravel()] = True
        for _ in range(2): m[e0[m[e1]]] = True; m[e1[m[e0]]] = True
        for _ in range(15):
            acc = np.zeros_like(P)
            for c in range(3): acc[:, c] = np.bincount(e0, P[e1, c], nv) + np.bincount(e1, P[e0, c], nv)
            P[m] = 0.5 * P[m] + 0.5 * acc[m] / deg[m][:, None]
        log(f"folds: {int(bad.sum())} faces, {int(m.sum())} verts smoothed")
    # The forearm's shape is broad (muscle, a tendon or two); what the scan has finer there is
    # mostly its stitching, the seams between the scanner's passes. Smoothed off (Taubin, so it
    # doesn't shrink), easing in from the wrist.
    arm = np.clip((tp.W[:, tp.k["lowerarm01.R"]] + tp.W[:, tp.k["lowerarm02.R"]]) * 1.4 - 0.2, 0, 1)[:, None]
    for it in range(24):
        acc = np.zeros_like(P)
        for c in range(3): acc[:, c] = np.bincount(e0, P[e1, c], nv) + np.bincount(e1, P[e0, c], nv)
        P = P + arm * (0.5 if it % 2 == 0 else -0.53) * (acc / deg[:, None] - P)
    # The scanner barely saw the very ends of the fingers (crumpled tips, ragged nail edges): the
    # last part of each fingertip is smoothed the same way, harder towards the end. Lightly: forty
    # passes left round blobs with no nail's end to them.
    tip = np.zeros(nv)
    for f in range(1, 6):
        k = tp.k[f"finger{f}-3.R"]; ax = tp.M[k][:3, 1]; sv = (tp.V0 - tp.M[k][:3, 3]) @ ax
        L = sv[tp.dom == k].max(); near = tp.W[:, k] + tp.W[:, tp.parent[k]]
        tip = np.maximum(tip, np.clip((sv / L - 0.55) / 0.3, 0, 1) * np.clip(near * 2, 0, 1))
    tip = tip[:, None]
    for it in range(TIP_SMOOTH):
        acc = np.zeros_like(P)
        for c in range(3): acc[:, c] = np.bincount(e0, P[e1, c], nv) + np.bincount(e1, P[e0, c], nv)
        P = P + tip * (0.5 if it % 2 == 0 else -0.53) * (acc / deg[:, None] - P)
    posed = P.copy()

    # ---- 4. joints into the fitted skin, then where a hand has them ----
    q = place_joints(tp, np.array([w @ P + o for w, o in reg]), bvh)
    if report is not None:
        report.update(dict(scan=scan, posed=posed, S=S, tail0=tail0, heads0=heads0, tp=tp, bvh=bvh, q=q))
    return tp, posed, q, S, tail0, heads0, scan, bvh


# A finger's first bone against its second, and the thumb's: what hands measure (the first phalanx
# is about one and a half times the second and a little more).
KNUCKLE = {2: 1.69, 3: 1.55, 4: 1.47, 5: 1.76}
MOVED = {}                    # how far each finger's knuckle joint went back toward the wrist, mm

def hand_frame(q, k):
    """Up the hand, across it toward the thumb's side, out of the palm."""
    wrist = q[k["wrist.R"]]; kn = np.array([q[k[f"finger{i}-1.R"]] for i in (2, 3, 4, 5)])
    f = kn.mean(0) - wrist; f /= np.linalg.norm(f)
    x = kn[0] - kn[3]; x -= f * x.dot(f); x /= np.linalg.norm(x)
    n = np.cross(x, f)
    if np.dot(q[k["finger1-3.R"]] - (kn.mean(0) + wrist) / 2, n) < 0: n = -n
    return wrist, f, x, n

def place_joints(tp, q, bvh):
    """The template's rig bends each finger where it leaves the palm, at the web, and turns the
    thumb about the middle of the wrist. A hand bends its fingers at the knuckles, a centimetre
    or more further back inside the palm, and its thumb at the wrist's thumb side: with the
    joints at the webs the fingers are short, bend in the wrong place and cannot reach round a
    phone, and a thumb turned about the wrist's middle swings its whole ball as one lump."""
    q = q.copy(); k = tp.k; wrist, f, x, n = hand_frame(q, k)
    def between(pt, share):       # between the palm's skin and the back's, `share` of the way from the palm
        a = bvh.ray_cast(Vector(pt), Vector(n), 70.0); b = bvh.ray_cast(Vector(pt), Vector(-n), 70.0)
        if a[0] is None or b[0] is None: return np.array(pt)
        return np.array(a[0]) + (np.array(b[0]) - np.array(a[0])) * share
    for i in (2, 3, 4, 5):
        k1, k2, k3 = k[f"finger{i}-1.R"], k[f"finger{i}-2.R"], k[f"finger{i}-3.R"]
        ax = q[k2] - q[k1]; was = np.linalg.norm(ax); ax /= was
        L = KNUCKLE[i] * np.linalg.norm(q[k3] - q[k2])
        new = between(q[k2] - ax * L, 0.58)              # a knuckle's joint lies nearer the back of the hand
        MOVED[i] = float(np.linalg.norm(new - q[k1])); q[k1] = new
        log(f"finger {i} knuckle: first bone {was:.1f} -> {np.linalg.norm(q[k2] - q[k1]):.1f} mm (second {np.linalg.norm(q[k3] - q[k2]):.1f}), joint moved {MOVED[i]:.1f}")
    # the thumb's base: at the wrist's thumb side, a centimetre in from the skin and a centimetre up the hand
    k1, k2, k3 = k["finger1-1.R"], k["finger1-2.R"], k["finger1-3.R"]
    o = wrist + f * 10.0; hit = bvh.ray_cast(Vector(o), Vector(x), 90.0)
    out = min(hit[3] - 11.0, 26.0) if hit[0] is not None else 20.0
    new = between(o + x * out, 0.45)
    log(f"thumb base: {np.linalg.norm(new - q[k1]):.1f} mm from where it was, {out:.1f} to the thumb's side of the wrist; "
        f"metacarpal {np.linalg.norm(q[k2] - q[k1]):.1f} -> {np.linalg.norm(q[k2] - new):.1f} mm (first phalanx {np.linalg.norm(q[k3] - q[k2]):.1f})")
    q[k1] = new
    return q


def bind(tp, posed, q, S, tail0, heads0):
    """The hand as the scan lies becomes its rest pose: the fitted skin as it is, each bone from
    its joint to the next, turned as the fit turned it."""
    ob, rig = tp.ob, tp.rig
    Wi = np.linalg.inv(np.array(ob.matrix_world))
    ob.data.vertices.foreach_set("co", ((posed / 1000.0) @ Wi[:3, :3].T + Wi[:3, 3]).astype(np.float32).ravel()); ob.data.update()
    Rw = np.array(rig.matrix_world); sc = float(np.linalg.norm(Rw[:3, 0])); Ri = np.linalg.inv(Rw); rot = Ri[:3, :3] * sc
    bpy.context.view_layer.objects.active = rig; bpy.ops.object.mode_set(mode='EDIT')
    eb = rig.data.edit_bones
    for b in eb: b.use_connect = False
    for k, n in enumerate(tp.names):
        A = S[k][:3, :3] @ tp.M[k][:3, :3]; A /= np.linalg.norm(A, axis=0, keepdims=True)     # the bone's axes as posed
        if n.startswith("metacarpal"):
            nxt = tp.k[{"metacarpal1.R": "finger2-1.R", "metacarpal2.R": "finger3-1.R", "metacarpal3.R": "finger4-1.R", "metacarpal4.R": "finger5-1.R"}[n]]
        else:
            kids = [c for c in tp.kids[k] if tp.names[c][:7] == n[:7] or n.startswith("lowerarm")]
            nxt = kids[0] if kids else None
        if nxt is not None: y = q[nxt] - q[k]; L = float(np.linalg.norm(y)); y /= L
        else: y = A[:, 1]; L = float(np.linalg.norm(tail0[k] - heads0[k]))
        xa = A[:, 0] - y * y.dot(A[:, 0]); xa /= np.linalg.norm(xa); z = np.cross(xa, y)
        M = np.eye(4); M[:3, :3] = rot @ np.c_[xa, y, z]; M[:3, 3] = (Ri @ np.r_[q[k] / 1000.0, 1.0])[:3]
        eb[n].matrix = Matrix(M.tolist()); eb[n].length = L / 1000.0 / sc
    bpy.ops.object.mode_set(mode='OBJECT')


def densify(ob, rig, scan, bvh, reach=2.0):
    """Each face of the skin split in four and the new skin laid onto the scan: at a millimetre
    between points the knuckle folds, the creases and the nails' edges fall between them and the
    hand reads as a wax one. The forearm (the scan's seams) and the fingertips (its ragged ends)
    take less of the scan than the rest."""
    bpy.context.view_layer.objects.active = ob
    sub = ob.modifiers.new("dense", "SUBSURF"); sub.levels = 1
    bpy.ops.object.modifier_move_to_index(modifier="dense", index=0); bpy.ops.object.modifier_apply(modifier="dense")
    me = ob.data
    for p in me.polygons: p.use_smooth = True
    Wm = np.array(ob.matrix_world); Wi = np.linalg.inv(Wm)
    V = (verts(ob) @ Wm[:3, :3].T + Wm[:3, 3]) * 1000.0; nv = len(V)
    me.calc_loop_triangles(); T = np.empty(len(me.loop_triangles) * 3, np.int32); me.loop_triangles.foreach_get("vertices", T); T = T.reshape(-1, 3)
    E = np.empty(len(me.edges) * 2, np.int32); me.edges.foreach_get("vertices", E); E = E.reshape(-1, 2); e0, e1 = E[:, 0], E[:, 1]
    deg = np.bincount(e0, minlength=nv) + np.bincount(e1, minlength=nv)
    # the scan's own edges (its cut end, the holes where it saw nothing): no detail is taken near them
    b = bmesh.new(); b.from_mesh(scan.data); edge = np.array([np.array(v.co) for v in b.verts if v.is_boundary]); b.free()
    kd = KDTree(len(edge))
    for i, e in enumerate(edge): kd.insert(e, i)
    kd.balance()
    gi = {g.index: g.name for g in ob.vertex_groups}; arm = np.zeros(nv); last = np.zeros(nv)
    for v in me.vertices:
        for g in v.groups:
            nm = gi[g.group]
            if nm.startswith("lowerarm"): arm[v.index] += g.weight
            elif nm.startswith("finger") and nm.endswith("-3.R"): last[v.index] += g.weight
    N = vnormals(V, T); D = np.zeros_like(V); w = np.zeros(nv)
    for i in range(nv):
        p = Vector(V[i]); n = Vector(N[i]); best = None
        for sgn in (1.0, -1.0):
            co, nn, fi, d = bvh.ray_cast(p, n * sgn, reach)
            if co is not None and nn.dot(n) > 0.3 and (best is None or d < best[1]): best = (co, d)
        if best is None: continue
        de = kd.find(best[0])[2]
        if de < 3.0: continue
        D[i] = np.array(best[0]) - V[i]; w[i] = min(1.0, (de - 3.0) / 9.0) ** 2
    take = (1 - 0.85 * np.clip(arm * 1.4 - 0.2, 0, 1)) * (1 - 0.5 * np.clip(last * 1.5 - 0.3, 0, 1))
    X = D * (w * take)[:, None]
    for _ in range(3):                                  # a point the scan pulled far from its neighbours is one of its flaws
        acc = np.zeros_like(X)
        for c in range(3): acc[:, c] = np.bincount(e0, X[e1, c], nv) + np.bincount(e1, X[e0, c], nv)
        X = 0.8 * X + 0.2 * acc / np.maximum(deg, 1)[:, None]
    V = V + X
    me.vertices.foreach_set("co", ((V / 1000.0) @ Wi[:3, :3].T + Wi[:3, 3]).astype(np.float32).ravel()); me.update()
    el = np.linalg.norm(V[e0] - V[e1], axis=1)
    log(f"dense: {nv} verts, edges mm p50/p90/p99 {np.percentile(el, [50, 90, 99]).round(2).tolist()}, on the scan {int((w > 0).sum())}, moved mm p50/p99 {np.percentile(np.linalg.norm(X, axis=1), [50, 99]).round(3).tolist()}")
    return V


def reweight(ob, rig, power=6.0, smooth=3.0):
    """The skin's weights from the bones where they are now. The template's weights were painted
    for its own joints: with the knuckles and the thumb's base moved, they would bend the skin
    about the wrong places. Each point is weighted by how near it lies to each bone (to the
    stretch from its joint to the next), steeply, so that the turn from one bone to the next is
    centred on the joint between them and about as wide as the finger there; the ball of the
    thumb goes with the thumb's first bone where it lies nearer that than the palm's. The
    template's weights still say whose skin is whose: a finger's skin takes only its own bones,
    so a finger never pulls its neighbour's. The weights are then spread over `smooth` mm of
    skin, so that no fold is sharper than skin folds."""
    names = [b.name for b in rig.data.bones]; K = {n: i for i, n in enumerate(names)}
    me = ob.data; nv = len(me.vertices); old = np.zeros((nv, len(names)))
    gi = {g.index: g.name for g in ob.vertex_groups}
    for v in me.vertices:
        for g in v.groups:
            nm = gi[g.group]
            if nm in K: old[v.index, K[nm]] = g.weight
    old /= np.maximum(old.sum(1, keepdims=True), 1e-9)
    Wm = np.array(ob.matrix_world); V = (verts(ob) @ Wm[:3, :3].T + Wm[:3, 3]) * 1000.0
    R = np.array(rig.matrix_world)
    def world(p): return (R @ np.r_[np.array(p), 1.0])[:3] * 1000.0
    d = np.zeros((nv, len(names)))
    for k, b in enumerate(rig.data.bones):
        A = world(b.head_local); B = world(b.tail_local); ab = B - A
        t = np.clip(((V - A) @ ab) / ab.dot(ab), 0, 1); d[:, k] = np.linalg.norm(V - A - np.outer(t, ab), axis=1)
    def chain(f): return [K[f"finger{f}-{j}.R"] for j in (1, 2, 3)]
    allow = np.ones((nv, len(names)), bool)
    own = np.zeros(nv, int)                                   # whose skin: 0 the palm and arm, else the finger
    for f in (1, 2, 3, 4, 5):
        mine = old[:, chain(f)[1:] if f == 1 else chain(f)].sum(1) > 0.5
        own[mine] = f
    for f in (1, 2, 3, 4, 5):
        row = np.zeros(len(names), bool); row[chain(f)] = True
        if f > 1: row[K[f"metacarpal{f - 1}.R"]] = True
        allow[own == f] = row
    palm = own == 0                                           # the palm: no finger's middle or end bone
    for f in (1, 2, 3, 4, 5): allow[np.ix_(palm, chain(f)[1:] if f > 1 else chain(f)[2:])] = False
    def norm(W):
        W = np.where(allow, W, 0); return W / np.maximum(W.sum(1, keepdims=True), 1e-12)
    W = norm((d + 0.5) ** -power)
    E = np.empty(len(me.edges) * 2, np.int32); me.edges.foreach_get("vertices", E); E = E.reshape(-1, 2); e0, e1 = E[:, 0], E[:, 1]
    deg = np.bincount(e0, minlength=nv) + np.bincount(e1, minlength=nv)
    el = float(np.median(np.linalg.norm(V[e0] - V[e1], axis=1)))
    for _ in range(int(round(2.0 * (smooth / el) ** 2))):          # each pass spreads about 0.7 of an edge
        acc = np.zeros_like(W)
        for k in range(W.shape[1]): acc[:, k] = np.bincount(e0, W[e1, k], nv) + np.bincount(e1, W[e0, k], nv)
        W = 0.5 * W + 0.5 * acc / np.maximum(deg, 1)[:, None]
    # The wrist is the thickest joint and bends far when a hand holds a phone up: its skin goes
    # over from the forearm to the hand along a band as long as the wrist is thick, or the inside
    # of the bend folds through itself.
    arm = [K[n] for n in names if n.startswith("lowerarm")]; hand = [k for k in range(len(names)) if k not in arm]
    A = world(rig.data.bones["wrist.R"].head_local); kn = np.array([world(rig.data.bones[f"finger{i}-1.R"].head_local) for i in (2, 3, 4, 5)])
    up = kn.mean(0) - A; up /= np.linalg.norm(up); t = np.clip(((V - A) @ up + 22.0) / 40.0, 0, 1); want = 1 - t * t * (3 - 2 * t)   # the forearm's share
    a = W[:, arm].sum(1); h = 1 - a
    W[:, arm] = np.where((a > 1e-6)[:, None], W[:, arm] * (want / np.maximum(a, 1e-6))[:, None], 0); W[a <= 1e-6, K["lowerarm02.R"]] = want[a <= 1e-6]
    W[:, hand] = np.where((h > 1e-6)[:, None], W[:, hand] * ((1 - want) / np.maximum(h, 1e-6))[:, None], 0); W[h <= 1e-6, K["wrist.R"]] += (1 - want)[h <= 1e-6]
    # The palm's own bones never turn (no pose bends the palm), so their skin goes with the wrist.
    # Left apart, five bones tie across the heel of the hand, the four a point may keep differ
    # from one point to the next, and the skin there comes out jagged when the wrist bends.
    meta = [K[n] for n in names if n.startswith("metacarpal")]
    W[:, K["wrist.R"]] += W[:, meta].sum(1); W[:, meta] = 0
    top = np.argsort(-W, axis=1)[:, :4]; keep = np.zeros_like(W, bool); np.put_along_axis(keep, top, True, axis=1)
    W = np.where(keep & (W > 0.01), W, 0); W /= np.maximum(W.sum(1, keepdims=True), 1e-12)
    every = list(range(nv))
    for k, n in enumerate(names):
        g = ob.vertex_groups[n] if n in ob.vertex_groups else ob.vertex_groups.new(name=n)
        g.remove(every)
        col = W[:, k]; vals = {}
        for i in np.nonzero(col > 0)[0]: vals.setdefault(round(float(col[i]), 3), []).append(int(i))
        for wv, idx in vals.items(): g.add(idx, wv, 'REPLACE')
    if not any(m.type == 'ARMATURE' for m in ob.modifiers):
        m = ob.modifiers.new("armature", "ARMATURE"); m.object = rig
    log(f"weights: {nv} verts, bones per point mean {float((W > 0).sum(1).mean()):.2f}, skin by finger {np.bincount(own, minlength=6).tolist()}")
