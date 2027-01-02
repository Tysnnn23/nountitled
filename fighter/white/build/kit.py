"""Shared helpers for the white form. Units are "sheet units": 1 = 100 px of the reference sheet.
X = character's left (viewer right in the front view), -Y = forward, Z = up, ground at Z = 0."""
import os, sys
sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "build"))  # shared sdf/meshkit; never shadow local modules
import numpy as np
from sdf import *
from meshkit import S, new_mesh, arrays, subdivide, grid_faces, grid_uv, merge, mirror, smart_uv, adjacency, relax, sculpt, orient


def fv(u, v):
    """front-view sheet pixel -> (x, z)."""
    return (u - 166) / 100.0, (505 - v) / 100.0


def smooth(a, b, x):
    t = np.clip((np.asarray(x, float) - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def vnormals(V, F):
    F4 = np.asarray(F, int)
    fn = np.cross(V[F4[:, 2]] - V[F4[:, 0]], V[F4[:, 3]] - V[F4[:, 1]])
    N = np.zeros_like(V)
    for i in range(4):
        np.add.at(N, F4[:, i], fn)
    return norm(N)


def cap_faces(off, n, flip):
    """close an even-sided ring with a strip of quads."""
    F = []
    for i in range(n // 2 - 1):
        q = (off + i, off + i + 1, off + n - 2 - i, off + n - 1 - i)
        F.append(q[::-1] if flip else q)
    return F


def sweep(C, ra, rb=None, n=12, up=(0, 0, 1), section=None, caps=True, twist=0.0, uvbox=(0, 0, 1, 1)):
    """closed tube along curve C. ra/rb: radius arrays (along frame normal / binormal).
    section(angle, s) -> radial multiplier."""
    C = np.asarray(C, float)
    m = len(C)
    ra = np.broadcast_to(np.asarray(ra, float), (m,))
    rb = ra if rb is None else np.broadcast_to(np.asarray(rb, float), (m,))
    T, N, B = transport(C, up)
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    s = np.linspace(0, 1, m)
    V = []
    for i in range(m):
        k = np.ones(n) if section is None else section(a, s[i])
        tw = twist * s[i]
        ca, sa = np.cos(a), np.sin(a)
        x, y = ca * ra[i] * k, sa * rb[i] * k
        X, Y = x * np.cos(tw) - y * np.sin(tw), x * np.sin(tw) + y * np.cos(tw)
        V.append(C[i] + N[i] * X[:, None] + B[i] * Y[:, None])
    V = np.concatenate(V)
    F = grid_faces(n, m, True)
    uv = grid_uv(n, m, True, uvbox)
    if caps:
        extra = cap_faces(0, n, True) + cap_faces((m - 1) * n, n, False)
        F += extra
        uv = np.concatenate([uv, np.full((len(extra) * 4, 2), (uvbox[0] + uvbox[2]) / 2)])
    return V, F, uv


def path(pts, n):
    """smooth resample of control points (rows may carry extra columns such as radius)."""
    return spline(np.asarray(pts, float), n)


def curl_points(P0, T, side, radius, turns=1.15, n=24, shrink=.72):
    """spiral continuing from P0 with tangent T, curling toward `side`."""
    T = norm(T)
    side = np.asarray(side, float)
    side = norm(side - T * (side @ T))
    th = np.linspace(0, 2 * np.pi * turns, n)[1:]
    R = radius * (1 - shrink * th / th[-1])
    # integrate so the curve stays tangent-continuous while its radius shrinks
    d = np.diff(np.r_[0, th])
    step = (T[None] * np.cos(th)[:, None] + side[None] * np.sin(th)[:, None]) * (R * d)[:, None]
    return np.asarray(P0, float) + np.cumsum(step, 0)


def solidify(V, F, uv, t, out=False):
    """give an open quad surface thickness t (inward along normals); returns a closed shell."""
    V = np.asarray(V, float)
    F = [tuple(int(i) for i in f) for f in F]
    N = vnormals(V, F)
    tt = np.broadcast_to(np.asarray(t, float), (len(V),))
    n = len(V)
    V2 = V - N * tt[:, None] if not out else V + N * tt[:, None]
    allV = np.concatenate([V, V2])
    uv = np.asarray(uv).reshape(-1, 4, 2)
    inner = [tuple(i + n for i in f[::-1]) for f in F]
    uvi = uv[:, ::-1]
    edges = {}
    for k, f in enumerate(F):
        for j in range(4):
            a, b = f[j], f[(j + 1) % 4]
            edges[(a, b)] = (k, j)
    rim, rimuv = [], []
    for (a, b), (k, j) in edges.items():
        if (b, a) not in edges:
            rim.append((b, a, a + n, b + n))
            u0, u1 = uv[k, j], uv[k, (j + 1) % 4]
            rimuv.append([u1, u0, u0, u1])
    F2 = F + inner + rim
    uv2 = np.concatenate([uv.reshape(-1, 2), uvi.reshape(-1, 2), np.array(rimuv).reshape(-1, 2) if rim else np.zeros((0, 2))])
    if out:
        F2 = [f[::-1] for f in F2]
        uv2 = uv2.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
    return allV, F2, uv2


def cube_sphere(n=4):
    pts, idx, F = [], {}, []

    def vid(p):
        k = tuple(np.round(p, 6))
        if k not in idx:
            idx[k] = len(pts)
            pts.append(p)
        return idx[k]
    g = np.tan(np.linspace(-1, 1, n + 1) * np.pi / 4)
    for ax in range(3):
        for sg in (-1, 1):
            for i in range(n):
                for j in range(n):
                    q = []
                    for a, b in ((g[i], g[j]), (g[i + 1], g[j]), (g[i + 1], g[j + 1]), (g[i], g[j + 1])):
                        p = np.zeros(3)
                        p[ax] = sg
                        p[(ax + 1) % 3] = a
                        p[(ax + 2) % 3] = b
                        q.append(vid(norm(p)))
                    F.append(tuple(q if sg > 0 else q[::-1]))
    return np.array(pts), F


def ellipsoid(c, r, R=None, n=6, p=1.0):
    """quad (super-)ellipsoid. p<1 squarer."""
    V, F = cube_sphere(n)
    V = np.sign(V) * np.abs(V) ** p * np.asarray(r, float)
    if R is not None:
        V = V @ R
    uv = np.array([[0, 0], [1, 0], [1, 1], [0, 1]] * len(F), float)
    return V + np.asarray(c, float), F, uv


def noise(P, f, seed=0, octaves=3):
    r = np.random.RandomState(seed)
    v = np.zeros(len(P))
    a, tot = 1.0, 0
    for o in range(octaves):
        for _ in range(4):
            k = norm(r.randn(3)) * f * 2 ** o
            q = norm(r.randn(3)) * f * 2 ** o * .7
            v += a * np.sin(P @ k + 2.2 * np.sin(P @ q + r.rand() * 6) + r.rand() * 6) / 2.4
        tot += a
        a *= .5
    return np.clip(v / tot, -1, 1)


def ridge(P, a, b, w, amp):
    """soft fold along segment a-b, tapering at both ends."""
    a, b = np.array(a, float), np.array(b, float)
    ab = b - a
    t = (P - a) @ ab / (ab @ ab)
    d = np.linalg.norm(P - a - np.clip(t, 0, 1)[:, None] * ab, axis=1)
    return amp * np.exp(-(d / w) ** 2) * np.clip(np.sin(np.pi * np.clip(t, .02, .98)), 0, 1) ** .6


def part(g, **extra):
    """normalise a geometry tuple into the part dictionary used by the assembler."""
    V, F, uv = g[:3]
    F, uv, _, _ = orient(np.asarray(V, float), F, uv)                           # every closed shell faces outwards
    d = dict(V=np.asarray(V, float), F=np.array([tuple(int(i) for i in f) for f in F], np.int64), uv=np.asarray(uv, float), keys={})
    d.update(extra)
    return d
