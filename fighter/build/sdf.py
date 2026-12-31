"""Small vectorised signed-distance toolkit used to sculpt the anatomy.

All distances are in "sheet units" (1 unit = 100 px of the reference sheet).
"""
import numpy as np

A = lambda *v: np.array(v, float)


def norm(v):
    v = np.asarray(v, float)
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def frame(z, hint=(0, 0, 1)):
    """Rows = local x,y,z axes. local z follows `z`, local x is `hint` made orthogonal."""
    z = norm(z)
    h = np.asarray(hint, float)
    x = h - z * np.dot(h, z)
    if np.linalg.norm(x) < 1e-6:
        x = np.cross(z, [0.3, 0.9, 0.1])
    x = norm(x)
    return np.stack([x, np.cross(z, x), z])


class Ell:
    """Ellipsoid, optionally oriented. p>2 gives a squarer 'pillow' section."""

    def __init__(s, c, r, R=None, p=2.0):
        s.c, s.r, s.R, s.p = A(*c), A(*r), R, p

    def __call__(s, P):
        q = P - s.c
        if s.R is not None:
            q = q @ s.R.T
        if s.p == 2.0:
            k0 = np.linalg.norm(q / s.r, axis=1)
            k1 = np.linalg.norm(q / s.r ** 2, axis=1)
            return k0 * (k0 - 1) / np.maximum(k1, 1e-9)
        a = np.abs(q / s.r)
        k0 = (a ** s.p).sum(1) ** (1 / s.p)
        g = (a ** (s.p - 1) / s.r) * np.maximum(k0, 1e-9)[:, None] ** (1 - s.p)
        return (k0 - 1) / np.maximum(np.linalg.norm(g, axis=1), 1.0 / s.r.max())


def spindle(a, b, rw, rt, hint, ext=1.0, p=2.0):
    """Muscle belly between a and b. rw = half width along hint, rt = other half thickness."""
    a, b = A(*a), A(*b)
    L = np.linalg.norm(b - a)
    return Ell((a + b) / 2, (rw, rt, L / 2 * ext), frame(b - a, hint), p)


class Cone:
    """Round cone / capsule from a (ra) to b (rb)."""

    def __init__(s, a, b, ra, rb=None):
        s.a, s.b, s.ra, s.rb = A(*a), A(*b), ra, ra if rb is None else rb

    def __call__(s, P):
        ab = s.b - s.a
        t = np.clip(((P - s.a) @ ab) / (ab @ ab), 0, 1)
        return np.linalg.norm(P - s.a - t[:, None] * ab, axis=1) - (s.ra + (s.rb - s.ra) * t)


class Wire:
    """Tube of constant (or per-point) radius along a polyline; exact distance, so no beads at the joints."""

    def __init__(s, pts, r):
        s.p, s.r = np.asarray(pts, float), np.broadcast_to(np.asarray(r, float), (len(pts),))

    def __call__(s, P):
        d = np.full(len(P), 1e3)
        for a, b, ra, rb in zip(s.p[:-1], s.p[1:], s.r[:-1], s.r[1:]):
            ab = b - a; t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
            d = np.minimum(d, np.linalg.norm(P - a - t[:, None] * ab, axis=1) - (ra + (rb - ra) * t))
        return d


def smin(a, b, k):
    if k <= 0:
        return np.minimum(a, b)
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k * 0.25


def smax(a, b, k):
    return -smin(-a, -b, k)


class Sculpt:
    """Ordered list of smooth unions / carves. `mirror` evaluates on |x|."""

    def __init__(s, mirror=False):
        s.ops, s.mirror = [], mirror

    def add(s, f, k=0.03, m=False):
        s.ops.append(("+", f, k, m))
        return s

    def cut(s, f, k=0.03):
        s.ops.append(("-", f, k, False))
        return s

    def __call__(s, P, crease=False):
        P = np.asarray(P, float)
        if s.mirror:
            P = P.copy()
            P[:, 0] = np.abs(P[:, 0])
        d = np.full(len(P), 1e3)
        m1 = np.full(len(P), 1e3)
        m2 = m1.copy()
        for op, f, k, m in s.ops:
            e = f(P)
            if op == "+":
                d = smin(d, e, k)
                if crease and m:
                    lo = np.minimum(m1, e)
                    m2 = np.minimum(np.maximum(m1, e), m2)
                    m1 = lo
            else:
                d = smax(d, -e, k)
        return (d, m2 - m1) if crease else d

    def grad(s, P, e=1.5e-3):
        g = np.empty_like(P)
        for i in range(3):
            o = np.zeros(3)
            o[i] = e
            g[:, i] = s(P + o) - s(P - o)
        return norm(g)


def project(f, P, it=8, step=0.12, mask=None):
    P = P.copy()
    act = np.arange(len(P))                      # only keep iterating on unconverged points
    for _ in range(it):
        d = f(P[act])
        keep = np.abs(d) > 2e-4
        act, d = act[keep], np.clip(d[keep], -step, step)
        if not len(act):
            break
        mv = f.grad(P[act]) * d[:, None]
        if mask is not None:
            mv = mv * mask[act, None]
        P[act] -= mv
    return P


def raycast(f, O, D, tmax=3.0, inside=True, n=400):
    """Farthest zero crossing along each ray (outer surface)."""
    ts = np.linspace(0, tmax, n)
    out = np.zeros(len(O))
    prev = f(O + D * tmax)
    found = np.zeros(len(O), bool)
    hi = np.full(len(O), tmax)
    lo = np.zeros(len(O))
    for t in ts[::-1][1:]:
        d = f(O + D * t)
        hit = (~found) & (d <= 0)
        lo[hit] = t
        hi[hit] = t + ts[1]
        found |= hit
        if found.all():
            break
    for _ in range(14):
        mid = (lo + hi) / 2
        d = f(O + D * mid[:, None])
        hi = np.where(d > 0, mid, hi)
        lo = np.where(d > 0, lo, mid)
    return O + D * lo[:, None], found


def spline(pts, n):
    """Centripetal-ish Catmull-Rom resample, n points, for any dimension."""
    from scipy.interpolate import CubicSpline
    pts = np.asarray(pts, float)
    m = min(3, pts.shape[1])
    s = np.r_[0, np.cumsum(np.sqrt(np.linalg.norm(np.diff(pts[:, :m], axis=0), axis=1)) + 1e-9)]
    cs = CubicSpline(s, pts, bc_type="natural")
    fine = cs(np.linspace(0, s[-1], 20 * n))
    a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(fine[:, :m], axis=0), axis=1))]
    u = np.linspace(0, a[-1], n)
    return np.stack([np.interp(u, a, fine[:, i]) for i in range(pts.shape[1])], 1)


def tangents(C):
    return norm(np.gradient(C, axis=0))


def transport(C, up):
    """Parallel-transport frames along a curve. returns T, N, B."""
    T = tangents(C)
    N = np.zeros_like(C)
    n = np.asarray(up, float)
    for i in range(len(C)):
        n = n - T[i] * (n @ T[i])
        n = n / max(np.linalg.norm(n), 1e-9)
        N[i] = n
    return T, N, np.cross(T, N)
