"""The sculpting kit behind tools/models.py.

A part is a handful of layers. A layer is one material: soft shapes melted together as a distance field. Each layer is
meshed on its own, so colours meet in a clean line, then thinned by Blender's decimator and painted per corner with
occlusion, worn edges and a little unevenness. Nothing is loaded from outside: every shape is written down here.
"""
import math
import numpy as np
import bpy

MATTE, METAL, SKIN, LIGHT, ICE, STONE, FUR, TINT = range(8)


def rot(pitch=0.0, yaw=0.0, roll=0.0):
    """Degrees. Pitch lifts +x toward +y, yaw turns +x toward +z, roll turns +y toward +z."""
    a, b, c = (math.radians(v) for v in (pitch, yaw, roll))
    z = np.array([[math.cos(a), -math.sin(a), 0], [math.sin(a), math.cos(a), 0], [0, 0, 1]])
    y = np.array([[math.cos(b), 0, -math.sin(b)], [0, 1, 0], [math.sin(b), 0, math.cos(b)]])
    x = np.array([[1, 0, 0], [0, math.cos(c), -math.sin(c)], [0, math.sin(c), math.cos(c)]])
    return y @ z @ x


def _hash(i):
    i = (i ^ (i >> 13)) * 1274126177 & 0xFFFFFFFF
    return ((i ^ (i >> 16)) & 0xFFFF) / 65535.0


def noise(p, f):
    q = p * f + 91.7
    i = np.floor(q).astype(np.int64)
    t = q - i
    t = t * t * (3 - 2 * t)
    s = 0
    for c in range(8):
        o = np.array([c & 1, c >> 1 & 1, c >> 2 & 1])
        k = i + o
        w = np.prod(np.where(o == 1, t, 1 - t), axis=1)
        s = s + w * _hash((k[:, 0] * 374761393 + k[:, 1] * 668265263 + k[:, 2] * 2147483647) & 0xFFFFFFFF)
    return s


class Layer:
    def __init__(self, col, mat=MATTE, k=0.03, cell=None, tris=1.0, rough=0.0, freq=6.0, wear=0.25, vary=0.1, facets=0, seed=1, glow=False):
        self.col, self.mat, self.k, self.cell, self.tris = np.array(col, float), mat, k, cell, tris
        self.rough, self.freq, self.wear, self.vary, self.facets, self.seed = rough, freq, wear, vary, facets, seed
        self.prims, self.lo, self.hi, self.last = [], np.full(3, 9e9), np.full(3, -9e9), None

    def _add(self, fn, lo, hi, col=None, mir=False, cut=False, k=None):
        lo, hi = np.array(lo, float), np.array(hi, float)
        if mir:
            m = max(abs(lo[2]), abs(hi[2]))
            lo[2], hi[2] = -m, m
        if not cut:
            self.lo, self.hi = np.minimum(self.lo, lo), np.maximum(self.hi, hi)
        self.prims.append((fn, None if col is None else np.array(col, float), mir, cut, self.k if k is None else k))
        return self

    def ell(self, c, r, rt=None, **kw):
        c, r = np.array(c, float), np.array(r, float)
        R = np.eye(3) if rt is None else rot(*rt)
        hew = None
        if self.facets and not kw.get("cut"):
            # Broad chisel cuts with soft, worn edges.
            g = np.random.default_rng(self.seed * 977 + len(self.prims))
            hew = g.normal(size=(13, 3))
            hew /= np.linalg.norm(hew, axis=1)[:, None]
            deep = g.uniform(0.6, 0.86, 13)

        def fn(p):
            q = (p - c) @ R
            a = np.linalg.norm(q / r, axis=1)
            b = np.linalg.norm(q / (r * r), axis=1)
            d = np.where(a < 1e-6, -r.min(), a * (a - 1) / np.maximum(b, 1e-9))
            if hew is None:
                return d
            f = np.concatenate([((q / r) @ hew.T - deep) * r.min(), d[:, None]], 1)
            k = 70 / r.min()
            top = f.max(axis=1)
            return top + np.log(np.exp((f - top[:, None]) * k).sum(axis=1)) / k
        e = np.abs(R) @ r
        return self._add(fn, c - e, c + e, **kw)

    def cap(self, a, b, ra, rb=None, **kw):
        a, b = np.array(a, float), np.array(b, float)
        rb = ra if rb is None else rb
        ab = b - a
        n = max(ab @ ab, 1e-9)

        def fn(p):
            t = np.clip((p - a) @ ab / n, 0, 1)
            return np.linalg.norm(p - a - t[:, None] * ab, axis=1) - (ra + (rb - ra) * t)
        return self._add(fn, np.minimum(a - ra, b - rb), np.maximum(a + ra, b + rb), **kw)

    def line(self, pts, radii, **kw):
        """A bent limb, horn or lock of hair through several points."""
        for i in range(len(pts) - 1):
            self.cap(pts[i], pts[i + 1], radii[i], radii[i + 1], **kw)
        return self

    def box(self, c, h, rd=0.02, rt=None, taper=0.0, **kw):
        c, h = np.array(c, float), np.array(h, float)
        R = np.eye(3) if rt is None else rot(*rt)

        def fn(p):
            q = (p - c) @ R
            if taper:
                s = 1 - taper * (q[:, 1] / h[1] * 0.5 + 0.5)
                q = np.stack([q[:, 0] / np.maximum(s, 0.05), q[:, 1], q[:, 2] / np.maximum(s, 0.05)], 1)
            d = np.abs(q) - h + rd
            return np.linalg.norm(np.maximum(d, 0), axis=1) + np.minimum(d.max(axis=1), 0) - rd
        e = np.abs(R) @ h
        return self._add(fn, c - e, c + e, **kw)

    def cyl(self, a, b, ra, rb=None, rd=0.02, sq=1.0, **kw):
        """A cut cone from a to b. sq flattens it along z."""
        a, b = np.array(a, float), np.array(b, float)
        rb = ra if rb is None else rb
        l = np.linalg.norm(b - a)
        d = (b - a) / l
        sc = np.array([1, 1, 1 / sq])

        def fn(p):
            q = p - a
            y = q @ d
            v = (q - y[:, None] * d) * sc
            r = np.linalg.norm(v, axis=1)
            t = np.clip(y / l, 0, 1)
            e = np.stack([r - (ra + (rb - ra) * t) + rd, np.abs(y - l / 2) - l / 2 + rd], 1)
            return np.linalg.norm(np.maximum(e, 0), axis=1) + np.minimum(e.max(axis=1), 0) - rd
        m = max(ra, rb) * max(1, sq)
        return self._add(fn, np.minimum(a, b) - m, np.maximum(a, b) + m, **kw)

    def tor(self, c, R0, r, rt=None, sq=1.0, tall=1.0, **kw):
        """A ring around y. sq stretches it along z, tall stretches the section."""
        c = np.array(c, float)
        R = np.eye(3) if rt is None else rot(*rt)

        def fn(p):
            q = (p - c) @ R
            a = np.hypot(q[:, 0], q[:, 2] / sq) - R0
            return np.hypot(a, q[:, 1] / tall) - r
        e = np.abs(R) @ np.array([R0 + r, r * tall, (R0 + r) * max(sq, 1)])
        return self._add(fn, c - e, c + e, **kw)

    def blade(self, c, l, w, t, rt=None, curve=0.0, tip=0.35, **kw):
        """A double edged blade from c along +y, l long, w and t half wide and half thick."""
        c = np.array(c, float)
        R = np.eye(3) if rt is None else rot(*rt)

        def fn(p):
            q = (p - c) @ R
            y = q[:, 1] / l
            s = np.clip((1 - y) / tip, 0, 1) ** 0.6
            ww = np.maximum(w * s, 1e-3)
            x = q[:, 0] - curve * y * y
            e = (np.abs(x) / ww + np.abs(q[:, 2]) / t - 1) * t * 0.85
            return np.maximum(e, np.maximum(-q[:, 1], q[:, 1] - l))
        pts = np.array([[x, y, z] for x in (-w - abs(curve), w + abs(curve)) for y in (0, l) for z in (-t, t)]) @ R.T + c
        return self._add(fn, pts.min(0), pts.max(0), **kw)

    def tufts(self, pts, r=0.05, col2=None, rng=0.2, seed=3, bend=0.25, **kw):
        """Pointed locks of fur or hair: pts are (root, tip) pairs."""
        g = np.random.default_rng(seed)
        for a, b in pts:
            a, b = np.array(a, float), np.array(b, float)
            l = np.linalg.norm(b - a)
            b = b + g.normal(0, rng * 0.3, 3) * l
            m = (a + b) / 2 + g.normal(0, bend * 0.3, 3) * l
            q = g.uniform(0.75, 1.25)
            c = self.col * g.uniform(0.82, 1.14) if col2 is None else self.col + (np.array(col2) - self.col) * g.uniform()
            self.cap(a, m, r * q, r * q * 0.82, col=np.clip(c, 0, 1), **kw)
            self.cap(m, b, r * q * 0.82, r * 0.1, col=np.clip(c * 1.08, 0, 1), **kw)
        return self

    def cut(self, kind, *a, **kw):
        """Removes a shape from everything added before it."""
        return getattr(self, kind)(*a, cut=True, **kw)

    # ---- evaluation
    def sdf(self, p, want_col=False):
        d = np.full(len(p), 9e9)
        col = np.tile(self.col, (len(p), 1))
        pm = p.copy()
        pm[:, 2] = np.abs(pm[:, 2])
        for fn, c, mir, cut, k in self.prims:
            e = fn(pm if mir else p)
            if cut:
                d = np.maximum(d, -e)
                continue
            kk = max(k, 1e-5)
            h = np.clip(0.5 + 0.5 * (d - e) / kk, 0, 1)
            if want_col:
                col = col * (1 - h[:, None]) + (self.col if c is None else c) * h[:, None]
            d = np.where(d > 1e8, e, d * (1 - h) + e * h - kk * h * (1 - h))
        if self.rough:
            d = d + self.rough * (0.45 if self.facets else 1.0) * (noise(p, self.freq) - 0.5)
        return (d, col) if want_col else d


def grad(f, p, e=0.004):
    g = np.stack([f(p + np.eye(3)[i] * e) - f(p - np.eye(3)[i] * e) for i in range(3)], 1)
    return g / np.maximum(np.linalg.norm(g, axis=1), 1e-9)[:, None]


def nets(f, lo, hi, cell):
    """Naive surface nets: one corner in every cell the surface passes through."""
    lo, hi = lo - cell * 2.5, hi + cell * 2.5
    n = np.maximum(((hi - lo) / cell).astype(int) + 1, 4)
    ax = [lo[i] + np.arange(n[i]) * cell for i in range(3)]
    g = np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)
    v = np.concatenate([f(q) for q in np.array_split(g, max(1, len(g) // 200000))]).reshape(n)
    s = v < 0
    cs = [(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)]
    m = n - 1

    def cor(a, c):
        return a[c[0]:c[0] + m[0], c[1]:c[1] + m[1], c[2]:c[2] + m[2]]
    acc, cnt = np.zeros((*m, 3)), np.zeros(m)
    for a in cs:
        for i in range(3):
            if a[i]:
                continue
            b = tuple(1 if j == i else a[j] for j in range(3))
            va, vb = cor(v, a), cor(v, b)
            x = cor(s, a) != cor(s, b)
            t = np.where(x, va / np.where(x, va - vb, 1), 0)
            for j in range(3):
                acc[..., j] += np.where(x, a[j] + (t if j == i else 0), 0)
            cnt += x
    on = cnt > 0
    idx = np.full(m, -1)
    idx[on] = np.arange(on.sum())
    cellpos = np.stack(np.nonzero(on), 1)
    pts = lo + (cellpos + acc[on] / cnt[on][:, None]) * cell
    quads = []
    for i in range(3):
        j, k = (i + 1) % 3, (i + 2) % 3
        sl = [slice(1, m[q]) for q in range(3)]
        sl[i] = slice(0, m[i])
        s0 = s[tuple(sl)]
        up = list(sl)
        up[i] = slice(1, m[i] + 1)
        x = s0 != s[tuple(up)]
        w = np.stack(np.nonzero(x), 1)
        w = w + np.array([0 if q == i else 1 for q in range(3)])
        flip = s0[x]
        ej, ek = np.eye(3, dtype=int)[j], np.eye(3, dtype=int)[k]
        q = np.stack([idx[tuple((w - o).T)] for o in (0 * ej, ej, ej + ek, ek)], 1)
        q[~flip] = q[~flip][:, ::-1]
        quads.append(q)
    return pts, np.concatenate(quads)


def thin(pts, faces, tris):
    """Blender's collapse decimator."""
    me = bpy.data.meshes.new("p")
    me.from_pydata(pts.tolist(), [], faces.tolist())
    ob = bpy.data.objects.new("p", me)
    bpy.context.scene.collection.objects.link(ob)
    have = sum(len(f) - 2 for f in faces)
    if tris < have:
        md = ob.modifiers.new("d", "DECIMATE")
        md.ratio = tris / have
        md.use_collapse_triangulate = True
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    m2 = ev.to_mesh()
    m2.calc_loop_triangles()
    v = np.empty(len(m2.vertices) * 3)
    m2.vertices.foreach_get("co", v)
    t = np.empty(len(m2.loop_triangles) * 3, dtype=np.int32)
    m2.loop_triangles.foreach_get("vertices", t)
    ev.to_mesh_clear()
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)
    return v.reshape(-1, 3), t.reshape(-1, 3)


class Part:
    """Layers that move as one piece. Returns corners as position, normal, colour and material."""

    def __init__(self, tris=700, detail=46):
        self.layers, self.tris, self.detail = [], tris, detail

    def __call__(self, col, mat=MATTE, **kw):
        l = Layer(col, mat, **kw)
        self.layers.append(l)
        return l

    def all(self, p):
        return np.min([l.sdf(p) for l in self.layers], axis=0)

    def build(self):
        raw = []
        for l in self.layers:
            ext = (l.hi - l.lo).max()
            c = l.cell or max(ext / (self.detail * 1.3), 0.0035)
            v, q = nets(l.sdf, l.lo, l.hi, c)
            for _ in range(2):
                d = l.sdf(v)
                v = v - grad(l.sdf, v) * np.clip(d, -c, c)[:, None]
            # What lies deep inside another layer is never seen.
            hid = np.zeros(len(v), bool)
            for o in self.layers:
                if o is not l:
                    hid |= o.sdf(v) < -c * 1.6
            q = q[~hid[q].all(axis=1)]
            a, b, cc, dd = (v[q[:, i]] for i in range(4))
            area = (np.linalg.norm(np.cross(b - a, cc - a), axis=1) + np.linalg.norm(np.cross(cc - a, dd - a), axis=1)).sum() / 2
            raw.append((l, v, q, area ** 0.75 * l.tris))
        tot = sum(r[3] for r in raw)
        self.size = max((l.hi - l.lo).max() for l in self.layers)
        out = []
        for frac in (2.5, 1.0, 0.25):
            P, N, C, M, T, base = [], [], [], [], [], 0
            for l, v, q, w in raw:
                if not len(q):
                    continue
                used = np.unique(q)
                re = np.full(len(v), -1)
                re[used] = np.arange(len(used))
                v2, t = thin(v[used], re[q], max(int(self.tris * frac * w / tot), 10))
                if not len(t):
                    continue
                p, n, c, t = self.paint(l, v2, t)
                P.append(p); N.append(n); C.append(c); M.append(np.full(len(p), l.mat)); T.append(t + base)
                base += len(p)
            out.append(tuple(np.concatenate(x) for x in (P, N, C, M, T)))
        return out

    def paint(self, l, v, t):
        # Corners keep the soft normal unless the face really turns away from it: that makes the edges crisp.
        fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
        ok = np.linalg.norm(fn, axis=1) > 1e-12
        t, fn = t[ok], fn[ok]
        fn /= np.linalg.norm(fn, axis=1)[:, None]
        sn = grad(l.sdf, v, max(self.size * 0.008, 0.003))
        cv, cn, key, tt = [], [], {}, np.empty_like(t)
        lim = 0.5
        for i, f in enumerate(t):
            for j in range(3):
                a = f[j]
                hard = sn[a] @ fn[i] < lim
                k = (a, tuple(np.round(fn[i], 2)) if hard else None)
                if k not in key:
                    key[k] = len(cv)
                    cv.append(v[a]); cn.append(fn[i] if hard else sn[a])
                tt[i, j] = key[k]
        p, n = np.array(cv), np.array(cn)
        _, col = l.sdf(p, True)
        h = self.size
        ao = np.ones(len(p))
        gn = grad(l.sdf, p, max(h * 0.008, 0.003))
        for r, w in ((0.03, 0.35), (0.08, 0.4), (0.18, 0.35)):
            ao -= w * np.clip(1 - self.all(p + gn * h * r) / (h * r), 0, 1)
        ao = np.clip(ao, 0.0, 1)
        # Convex edges are rubbed bright, hollows hold dirt.
        e = h * 0.022
        bend = (l.sdf(p - gn * e) + e) / e
        edge = np.clip(bend * 1.4 - 0.12, 0, 1)
        if l.mat != LIGHT:
            col = col * (0.4 + 0.6 * ao)[:, None]
            col = col * (1 + l.vary * 2 * (noise(p / h, 7.0) - 0.5))[:, None]
            col = col + (np.array([1.0, 0.97, 0.9]) - col) * (edge * l.wear)[:, None]
            col = col * (0.9 + 0.12 * n[:, 1])[:, None]
        return p, n, np.clip(col, 0.008, 1), tt


def merge(items, tris):
    """Bakes parts in a pose into one mesh. items: (lods, 3x4 matrix)."""
    from mathutils.kdtree import KDTree
    P, N, C, M, T, base = [], [], [], [], [], 0
    for lods, m in items:
        p, n, c, mt, t = lods[0]
        R = m[:, :3]
        if np.linalg.det(R) < 0:
            t = t[:, ::-1]
        nn = n @ np.linalg.inv(R)
        P.append(p @ R.T + m[:, 3]); N.append(nn / np.linalg.norm(nn, axis=1)[:, None]); C.append(c); M.append(mt); T.append(t + base)
        base += len(p)
    P, N, C, M, T = (np.concatenate(x) for x in (P, N, C, M, T))
    # Weld corners that share a place, or the decimator tears the seams open.
    u, inv = np.unique(np.round(P, 4), axis=0, return_inverse=True)
    tw = inv.reshape(-1)[T]
    tw = tw[(tw[:, 0] != tw[:, 1]) & (tw[:, 1] != tw[:, 2]) & (tw[:, 0] != tw[:, 2])]
    tree = KDTree(len(P))
    for i, q in enumerate(P):
        tree.insert(q, i)
    tree.balance()
    out = []
    for n in tris:
        v, t = thin(u, tw, n)
        fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
        fn /= np.maximum(np.linalg.norm(fn, axis=1), 1e-12)[:, None]
        p, nn, c, mt, tt, key = [], [], [], [], np.empty_like(t), {}
        for i, f in enumerate(t):
            mid = v[f].mean(0)
            for j in range(3):
                near = tree.find_n(v[f[j]] * 0.9 + mid * 0.1, 6)
                b = max(near, key=lambda q: N[q[1]] @ fn[i] - q[2] * 8)[1]
                k = (f[j], b)
                if k not in key:
                    key[k] = len(p)
                    p.append(v[f[j]]); nn.append(N[b] if N[b] @ fn[i] > 0.2 else fn[i]); c.append(C[b]); mt.append(M[b])
                tt[i, j] = key[k]
        out.append(tuple(np.array(x) for x in (p, nn, c, mt)) + (tt,))
    return out
