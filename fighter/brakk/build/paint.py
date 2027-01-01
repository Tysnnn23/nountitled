"""Implicit shapes -> mesh, UV atlas, per-texel maps and drawn strokes."""
import os, hashlib, tempfile, numpy as np, numba as nb
from scipy import ndimage as ndi

nb.set_num_threads(min(3, nb.config.NUMBA_NUM_THREADS))
A = lambda *v: np.array(v, float)
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def smin(a, b, k): h = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b * (1 - h) + a * h - k * h * (1 - h)


def ell(P, c, r): q = (P - c) / r; k0 = np.linalg.norm(q, axis=-1); k1 = np.linalg.norm(q / r, axis=-1); return k0 * (k0 - 1) / np.maximum(k1, 1e-9)


def cap(P, a, b, ra, rb):
    """tapered capsule; returns distance and parameter 0..1 along it"""
    a, b = A(*a), A(*b); d = b - a; h = np.clip(((P - a) @ d) / (d @ d), 0, 1); return np.linalg.norm(P - a - h[..., None] * d, axis=-1) - (ra + (rb - ra) * h), h


def mc(f, lo, hi, h, smooth=0):
    from skimage.measure import marching_cubes
    lo, hi = A(*lo), A(*hi); n = np.ceil((hi - lo) / h).astype(int) + 1; ax = [lo[i] + h * np.arange(n[i]) for i in range(3)]; D = np.empty(n, np.float32)
    Y, Z = np.meshgrid(ax[1], ax[2], indexing="ij"); Q = np.empty(Y.shape + (3,)); Q[..., 1] = Y; Q[..., 2] = Z
    for i, x in enumerate(ax[0]): Q[..., 0] = x; D[i] = f(Q)
    V, F, _, _ = marching_cubes(D, 0., spacing=(h,) * 3); V = V + lo; F = F.astype(np.int64)
    for _ in range(2): V -= (f(V) / 1.)[:, None] * grad(f, V)
    return V, F


def grad(f, P, e=2e-3):
    g = np.stack([f(P + e * d) - f(P - e * d) for d in np.eye(3)], -1); return g / np.maximum(np.linalg.norm(g, axis=-1, keepdims=True), 1e-9)


def relax(V, F, it=6, lam=.5, keep=None):
    """tangential smoothing: evens the triangles out without shrinking the shape"""
    from scipy.sparse import coo_matrix
    E = np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]); M = coo_matrix((np.ones(len(E) * 2), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 0]])), shape=(len(V),) * 2).tocsr(); M.data[:] = 1; d = np.asarray(M.sum(1)).ravel()
    for _ in range(it):
        N = vnorm(V, F); L = M @ V / d[:, None] - V; L -= (L * N).sum(1)[:, None] * N; V = V + lam * L
    return V


def vnorm(V, F): n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); N = np.zeros_like(V); [np.add.at(N, F[:, i], n) for i in range(3)]; return N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)


def unwrap(V, F, pad=4, res=1024):
    """per-corner UV (v up); kept in the temporary folder, since packing is the slow step"""
    key = hashlib.md5(V.astype(np.float32).tobytes() + F.tobytes() + bytes([pad, res // 256])).hexdigest(); fn = os.path.join(tempfile.gettempdir(), f"uv_{key}.npy")
    if os.path.exists(fn): return np.load(fn)
    import xatlas
    at = xatlas.Atlas(); at.add_mesh(V.astype(np.float32), F.astype(np.uint32)); co = xatlas.ChartOptions(); co.max_iterations = 2; co.max_cost = 4.; co.normal_deviation_weight = 1.; po = xatlas.PackOptions(); po.padding = pad; po.resolution = res; po.bilinear = True
    at.generate(co, po); vm, I, uv = at[0]; assert (vm[I] == F).all(); uv = uv[I].reshape(-1, 2).astype(float); np.save(fn, uv); return uv


@nb.njit(cache=True)
def _ras(T, At, res, out, mask):
    for t in range(T.shape[0]):
        x0, y0, x1, y1, x2, y2 = T[t, 0, 0], T[t, 0, 1], T[t, 1, 0], T[t, 1, 1], T[t, 2, 0], T[t, 2, 1]; d = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(d) < 1e-12: continue
        m = 1.5
        for y in range(max(0, int(min(y0, y1, y2) - m)), min(res, int(max(y0, y1, y2) + m) + 1)):
            for x in range(max(0, int(min(x0, x1, x2) - m)), min(res, int(max(x0, x1, x2) + m) + 1)):
                b = ((x - x0) * (y2 - y0) - (x2 - x0) * (y - y0)) / d; c = ((x1 - x0) * (y - y0) - (x - x0) * (y1 - y0)) / d; a = 1 - b - c; w = min(a, b, c); inside = w >= -1e-6
                if inside or (mask[y, x] == 0 and w > -.35):
                    if mask[y, x] == 2 and not inside: continue
                    mask[y, x] = 2 if inside else 1
                    for k in range(out.shape[2]): out[y, x, k] = a * At[t, 0, k] + b * At[t, 1, k] + c * At[t, 2, k]


def raster(F, uv, attr, res, grow=8):
    """attr (n,k) per vertex -> maps (res,res,k), row 0 = top; charts are grown by a few pixels.  Returns maps and filled mask."""
    T = uv.reshape(-1, 3, 2) * [res, -res] + [-.5, res - .5]; out = np.zeros((res, res, attr.shape[1]), np.float32); m = np.zeros((res, res), np.uint8); _ras(T.astype(np.float64), attr[F].astype(np.float64), res, out, m)
    d, (iy, ix) = ndi.distance_transform_edt(m == 0, return_indices=True); g = d <= grow; out[g] = out[iy[g], ix[g]]; return out, g


@nb.njit(cache=True, parallel=True, fastmath=True)
def _str(P, K, W, out):
    n, D = P.shape
    for i in nb.prange(n):
        best = -9.
        for j in range(K.shape[0] - 1):
            num = 0.; den = 1e-12
            for c in range(D): d = K[j + 1, c] - K[j, c]; num += (P[i, c] - K[j, c]) * d; den += d * d
            h = min(1., max(0., num / den)); q = 0.
            for c in range(D): e = P[i, c] - K[j, c] - h * (K[j + 1, c] - K[j, c]); q += e * e
            v = W[j] + (W[j + 1] - W[j]) * h - np.sqrt(q)
            if v > best: best = v
        out[i] = best


def stroke(pts, w):
    """brush stroke through the points (2D or 3D); returns f(P) -> signed value, > 0 inside; w = half width at each point"""
    K = np.asarray(pts, float); W = np.broadcast_to(np.asarray(w, float), (len(K),)).copy()
    def f(P): Q = np.ascontiguousarray(P.reshape(-1, K.shape[1]), np.float64); o = np.empty(len(Q)); _str(Q, K, W, o); return o.reshape(P.shape[:-1])
    return f


def curve(pts, n=24):
    """Catmull-Rom through the points"""
    P = np.asarray(pts, float); P = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]]); o = []
    for i in range(1, len(P) - 2):
        t = np.linspace(0, 1, n, endpoint=i == len(P) - 3)[:, None]; a, b, c, d = P[i - 1:i + 3]; o.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    return np.vstack(o)


def srgb(h): h = h.lstrip("#"); return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])


def over(img, col, m): img += m[..., None] * ((srgb(col) if isinstance(col, str) else col) - img)


class Tex:
    """Pair of flat colour maps (lit / shadow) painted per texel, with forced shadows (bias 0) and lights (bias 1)."""
    def __init__(self, V, F, uv, res, lit, shd, extra=None):
        At = V if extra is None else np.hstack([V, extra]); M, self.g = raster(F, uv, At, res); self.A = M[self.g].astype(float); self.P = self.A[:, :3]; self.res = res; n = len(self.P)
        self.lit = np.tile(srgb(lit), (n, 1)); self.shd = np.tile(srgb(shd), (n, 1)); self.b = np.full(n, .5); i = np.cbrt(1); self.px = self.texel(V, F, uv, res)

    @staticmethod
    def texel(V, F, uv, res):
        a = np.linalg.norm(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]), axis=1).sum() / 2; t = uv.reshape(-1, 3, 2); e, f = t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]; b = np.abs(e[:, 0] * f[:, 1] - e[:, 1] * f[:, 0]).sum() / 2; return np.sqrt(a / b) / res

    def aa(self, v, k=1.): return np.clip(.5 + v / (self.px * k), 0, 1)
    def fill(self, m, lit=None, shd=None):
        if lit is not None: over(self.lit, lit, m)
        if shd is not None: over(self.shd, shd, m)
    def shade(self, m): self.b = self.b * (1 - m)
    def light(self, m): self.b = self.b * (1 - m) + m
    def line(self, Q, pts, w, lit, shd=None, mask=1., taper=True, smooth=10, prof=None):
        """tapered pen or brush line in the coordinates Q; w = half width"""
        c = curve(pts, smooth) if smooth else np.asarray(pts, float); k = np.linspace(0, 1, len(c)); W = w * (np.sin(np.pi * np.clip(k * .96 + .02, 0, 1)) ** .6 if prof is None else np.interp(k, np.linspace(0, 1, len(prof)), prof)) if taper else np.full(len(c), w)
        m = self.aa(stroke(c, W)(Q)) * mask; self.fill(m, lit, lit if shd is None else shd); return m
    def hatch(self, Q, at, ang, n, gap, L, w, lit, shd=None, mask=1., rng=None):
        r = rng or np.random.default_rng(int(abs(at[0] * 997 + at[1] * 331)) + n); d = np.array([np.cos(ang), np.sin(ang)]); e = np.array([-d[1], d[0]])
        for i in range(n): c = np.array(at) + e * gap * (i - (n - 1) / 2) + d * r.normal(0, .12 * L); l = L * r.uniform(.6, 1.15) / 2; self.line(Q, [c - d * l, c + d * l], w, lit, shd, mask, smooth=0, prof=None) if False else self._seg(Q, c - d * l, c + d * l, w, lit, shd, mask)
    def _seg(self, Q, a, b, w, lit, shd, mask): self.fill(self.aa(stroke([a, (a + b) / 2, b], [w * .25, w, w * .15])(Q)) * mask, lit, lit if shd is None else shd)
    def save(self, name):
        import kit
        for n, a in (("lit", self.lit), ("shd", self.shd)): im = np.tile(a.mean(0), (self.res, self.res, 1)); im[self.g] = a; kit.save(f"{name}_{n}", im)
        b = np.full((self.res,) * 2, .5); b[self.g] = self.b; kit.save(name + "_bias", b)


@nb.njit(cache=True, parallel=True, fastmath=True)
def _inside(Q, C, out):
    for i in nb.prange(len(Q)):
        x, y = Q[i, 0], Q[i, 1]; w = False
        for j in range(len(C) - 1):
            x0, y0, x1, y1 = C[j, 0], C[j, 1], C[j + 1, 0], C[j + 1, 1]
            if (y0 > y) != (y1 > y) and x < (x1 - x0) * (y - y0) / (y1 - y0) + x0: w = not w
        out[i] = 1. if w else -1.


def poly(pts, n=10, smooth=True):
    """closed polygon (optionally smoothed) -> f(Q2) signed distance, > 0 inside"""
    P = np.asarray(pts, float); c = curve(np.vstack([P, P[:1]]), n) if smooth else np.vstack([P, P[:1]]); s = stroke(c, 0.)
    def f(Q): Q = np.ascontiguousarray(Q, np.float64); o = np.empty(len(Q)); _inside(Q, c, o); return -o * s(Q)
    return f


def noise1(x, seed=0, f=1.):
    """jagged 1D noise, -1..1"""
    r = np.random.default_rng(seed).uniform(-1, 1, 512); t = x * f; i = np.floor(t).astype(int); h = t - i; return r[i % 512] * (1 - h) + r[(i + 1) % 512] * h
