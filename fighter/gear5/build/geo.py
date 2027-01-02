"""Gear 5 skin for a plain Roblox R6 body: geometry. Units are studs, X = left of the character, Y up, Z front, ground at 0.
Every mesh is a dict V N F uv W ink, W = weights over JOINTS."""
import numpy as np
from math import pi, sin, cos, tau
A = lambda *a: np.array(a, float)
# joints: name -> (parent, position). The first six are the R6 body parts (at their Motor6D pivots), the others become Roblox Bones.
JOINTS = {"Torso": (None, (0, 3, 0)), "Head": ("Torso", (0, 4, 0)), "LA": ("Torso", (1.5, 3.5, 0)), "RA": ("Torso", (-1.5, 3.5, 0)), "LL": ("Torso", (.5, 2, 0)), "RL": ("Torso", (-.5, 2, 0))}
for s, x in (("LA", 1.5), ("RA", -1.5)):
    for i, y in enumerate((3.1, 2.7, 2.3)):
        JOINTS[f"{s}{i + 1}"] = (f"{s}{i}" if i else s, (x, y, 0))
for s, x in (("LL", .5), ("RL", -.5)):
    for i, y in enumerate((1.5, 1.0, .5)):
        JOINTS[f"{s}{i + 1}"] = (f"{s}{i}" if i else s, (x, y, 0))
SASH = [(.80, 2.12, .70), (1.08, 1.72, .78), (1.34, 1.30, .66), (1.58, .92, .36), (1.84, .62, -.06), (2.16, .44, -.50)]
for i, p in enumerate(SASH[:-1]):
    JOINTS[f"Echarpe{i + 1}"] = (f"Echarpe{i}" if i else "Torso", p)
for n, x, z in (("PanG", .95, .55), ("PanD", -.95, .55), ("PanDos", 0, -.70)):
    JOINTS[n + "1"], JOINTS[n + "2"] = ("Torso", (x, 2.15, z)), (n + "1", (x * 1.05, 1.80, z * 1.08))
CLOUD_L = [(0, 4.22, -.80), (.55, 4.34, -.74), (1.05, 4.36, -.36), (1.42, 4.28, .16), (1.86, 4.14, .34), (2.34, 4.22, .10), (2.66, 4.60, -.26), (2.60, 5.10, -.58), (2.84, 5.56, -.78), (3.30, 5.78, -.86)]
CLOUD_R = [(0, 4.22, -.80), (-.55, 4.34, -.74), (-1.05, 4.36, -.36), (-1.44, 4.26, .14), (-1.90, 4.04, .28), (-2.36, 3.84, .02), (-2.78, 3.92, -.40), (-3.02, 4.34, -.70), (-3.34, 4.72, -.82), (-3.84, 4.78, -.84)]
for s, C in (("G", CLOUD_L), ("D", CLOUD_R)):
    for i, p in enumerate(C[1:-1]):
        JOINTS[f"Nuage{s}{i + 1}"] = (f"Nuage{s}{i}" if i else "Torso", p)
for n, p in (("Cheveux1", (0, 5.0, -.05)), ("Cheveux2", (0, 5.55, -.10)), ("MecheG", (.55, 4.9, -.05)), ("MecheD", (-.55, 4.9, -.05)), ("MecheDos", (0, 4.7, -.55))):
    JOINTS[n] = ("Cheveux1" if n == "Cheveux2" else "Head", p)
NAMES = list(JOINTS)
JP = {n: A(*JOINTS[n][1]) for n in NAMES}
IX = {n: i for i, n in enumerate(NAMES)}
SW = {}  # colour swatches: name -> uv, filled by paint.py order
for i, n in enumerate("ink skin skin2 white shade fur gold gold2 wood wood2 strap inner pants purple purple2 nail".split()):
    SW[n] = ((i + .5) / 16, 1 - .5 / 16)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def rot(ax, a):
    ax = unit(np.asarray(ax, float))
    K = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]])
    return np.eye(3) + sin(a) * K + (1 - cos(a)) * K @ K


def spline(P, n):
    """Catmull-Rom through P, n points, even parameter"""
    P = np.asarray(P, float)
    Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    t = np.linspace(0, len(P) - 1 - 1e-9, n)
    i = t.astype(int)
    f = (t - i)[:, None]
    a, b, c, d = Q[i], Q[i + 1], Q[i + 2], Q[i + 3]
    return .5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - a - 3 * c + d) * f ** 3)


def h(*a):
    v = sin(sum(x * k for x, k in zip(a, (127.1, 311.7, 74.7, 19.3))) + 11.7) * 43758.5453
    return v - np.floor(v)


class Part:
    """collects pieces; each piece = grid or triangles with uv, weights and its own ink outline"""

    def __init__(s):
        s.P = []

    def add(s, V, F, uv, joint, out=None, ink=.016, merge=True):
        V, F, uv = np.asarray(V, float), np.asarray(F, int), np.asarray(uv, float)
        q = V[F]
        fn = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
        keep = np.linalg.norm(fn, axis=1) > 1e-9
        F, fn = F[keep], fn[keep]
        if out is not None:  # outward check: out = centre point or direction field
            c = V[F].mean(1)
            d = c - out if isinstance(out, np.ndarray) else out(c)
            if (fn * d).sum() < 0:
                F, fn = F[:, ::-1], -fn
        _, inv = np.unique(np.round(V, 4), axis=0, return_inverse=True) if merge else (0, np.arange(len(V)))
        inv = inv.reshape(-1)
        n = np.zeros((inv.max() + 1, 3))
        for k in range(3):
            np.add.at(n, inv[F[:, k]], fn)
        N = unit(n)[inv]
        W = joint(V) if callable(joint) else np.eye(len(NAMES))[np.full(len(V), IX[joint])]
        s.P.append((V, N, F, uv, W, np.zeros(len(V))))
        if ink:
            s.P.append((V + N * ink, N, F[:, ::-1], np.tile(SW["ink"], (len(V), 1)), W, np.ones(len(V))))
        return s

    def grid(s, P, uv, joint, closed=False, **k):
        r, c = P.shape[:2]
        i = np.arange(r * c).reshape(r, c)
        a, b, d, e = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, 1:].ravel(), i[1:, :-1].ravel()
        return s.add(P.reshape(-1, 3), np.r_[np.c_[a, b, d], np.c_[a, d, e]], uv.reshape(-1, 2), joint, **k)

    def done(s):
        o, n = [[] for _ in range(6)], 0
        for V, N, F, uv, W, k in s.P:
            for L, x in zip(o, (V, N, F + n, uv, W, k)):
                L.append(x)
            n += len(V)
        V, N, F, uv, W, k = (np.concatenate(x) for x in o)
        used = np.unique(F)
        m = np.full(len(V), -1)
        m[used] = np.arange(len(used))
        return dict(V=V[used], N=N[used], F=m[F], uv=uv[used], W=W[used], ink=k[used])


def chain(names, pts=None, soft=1.):
    """weights along a polyline of joints: each vertex blends the two joints around its projection"""
    P = np.array([JP[n] for n in names] if pts is None else pts, float)

    def f(V):
        best, W = np.full(len(V), 9e9), np.zeros((len(V), len(NAMES)))
        for i in range(len(P) - 1):
            d = P[i + 1] - P[i]
            t = np.clip(((V - P[i]) @ d) / (d @ d), 0, 1)
            e = np.linalg.norm(V - P[i] - t[:, None] * d, axis=1)
            g = e < best - 1e-9
            best[g] = e[g]
            W[g] = 0
            W[g, IX[names[i]]] = 1 - t[g]
            W[g, IX[names[min(i + 1, len(names) - 1)]]] += t[g]
        return W
    return f


def limb(n):
    """rubber limb: blends down the arm or the leg"""
    N = [n, n + "1", n + "2", n + "3"]
    Y = np.array([JP[x][1] for x in N])

    def f(V):
        W = np.zeros((len(V), len(NAMES)))
        t = np.interp(-V[:, 1], -Y + .0, np.arange(4))
        i = np.minimum(t.astype(int), 2)
        g = t - i
        r = np.arange(len(V))
        W[r, [IX[N[k]] for k in i]] += 1 - g
        W[r, [IX[N[k + 1]] for k in i]] += g
        return W
    return f


def ring(a, b, r, seg=3, flat=3):
    """rounded rectangle from the back centre, by -x, front, +x; returns points (x, z) and the arc fraction"""
    r = min(r, a - 1e-3, b - 1e-3)
    L = []
    for (x0, z0), (x1, z1), (cx, cz), a0 in (((0, -b), (-a + r, -b), (-a + r, -b + r), 1.5 * pi), ((-a, -b + r), (-a, b - r), (-a + r, b - r), pi), ((-a + r, b), (a - r, b), (a - r, b - r), .5 * pi), ((a, b - r), (a, -b + r), (a - r, -b + r), 0)):
        full = 2 if x0 and abs(z0) == b else 1
        for t in np.linspace(0, 1, (flat * full if full == 2 else flat) + 1)[:-1]:
            L.append((x0 + (x1 - x0) * t, z0 + (z1 - z0) * t))
        for t in np.linspace(0, 1, seg + 1)[:-1]:
            g = a0 - t * pi / 2
            L.append((cx + r * cos(g), cz + r * sin(g)))
    for t in np.linspace(0, 1, flat + 1):
        L.append((a - r + (0 - (a - r)) * t, -b))
    L = np.array(L)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(L, axis=0), axis=1))]
    return L, d / d[-1]


def tube(rows, cx=0, cz=0, cap=(False, False), rect=(0, 0, 1, 1), disp=None, flat=3, seg=3):
    """rows = (y, half x, half z, corner) from top to bottom; rect = uv box (u0, v0, u1, v1), v down"""
    _, u = ring(rows[len(rows) // 2][1], rows[len(rows) // 2][2], rows[len(rows) // 2][3], seg, flat)
    ys = np.array([r[0] for r in rows])
    R = [np.c_[q[:, 0] + cx, np.full(len(q), y), q[:, 1] + cz] for (y, a, b, r) in rows for q in [ring(a, b, r, seg, flat)[0]]]
    v = np.r_[0, np.cumsum(np.hypot(np.diff(ys), np.diff([r[1] for r in rows])))]
    v /= v[-1]
    for side, k in ((0, 0), (1, -1)):
        if cap[side]:
            y, a, b, r = rows[k]
            c = A(cx, y, cz)
            extra = [c + (R[k] - c) * f for f in ((0, .55) if k == 0 else (.55, 0))]
            R = extra + R if k == 0 else R + extra
            v = np.r_[v[0], v[0], v] if k == 0 else np.r_[v, v[-1], v[-1]]
    P = np.array(R)
    U = np.stack(np.broadcast_arrays(rect[0] + (rect[2] - rect[0]) * u[None], rect[1] + (rect[3] - rect[1]) * v[:, None]), -1)
    if disp is not None:
        c = P.copy()
        c[..., 0] -= cx
        c[..., 2] -= cz
        o = unit(c * A(1, 0, 1))
        P = P + o * disp(u[None], P[..., 1])[..., None]
    return P, U


def rbox(a, hh, b, r, c, R=np.eye(3), rect=None, sw="skin", n=2):
    """small rounded box"""
    g = [(hh - r + r * sin(t), r - r * cos(t)) for t in np.linspace(pi / 2, 0, n + 1)]
    rows = [(y, a - i, b - i, max(r - i, .01)) for y, i in g] + [(-y, a - i, b - i, max(r - i, .01)) for y, i in g[::-1]]
    P, U = tube(rows, cap=(True, True), rect=rect or (0, 0, 1, 1), flat=1, seg=2)
    if rect is None:
        U = np.broadcast_to(SW[sw], U.shape).copy()
    return P @ R.T + c, U


def sweep(C, wid, thk, nrm, sides=6, tip=True):
    """tapered tube along C (n,3): half width wid, half thickness thk, nrm = direction of the thin side at the root"""
    n = len(C)
    T = unit(np.gradient(C, axis=0))
    B = np.empty((n, 3))
    x = unit(np.asarray(nrm, float) - T[0] * (T[0] @ nrm))
    for i in range(n):
        x = unit(x - T[i] * (T[i] @ x))
        B[i] = x
    S = np.cross(T, B)
    a = np.linspace(0, tau, sides + 1)
    P = C[:, None] + S[:, None] * (np.cos(a)[None, :, None] * wid[:, None, None]) + B[:, None] * (np.sin(a)[None, :, None] * thk[:, None, None])
    U = np.stack(np.broadcast_arrays((a / tau)[None], np.linspace(0, 1, n)[:, None]), -1)
    return P, U


def lock(P0, d0, nrm, L, w, k0, k1, ax=None, n=14, flat=.5, tip=.0, pw=1.5):
    """hair lock: starts along d0, turns by k0 along its length, then winds by k1 towards the tip (a curl)"""
    d0 = unit(np.asarray(d0, float))
    ax = unit(np.cross(d0, nrm)) if ax is None else unit(np.asarray(ax, float))
    s = np.linspace(0, 1, n * 4)
    ang = k0 * s + k1 * np.maximum(0, (s - .45) / .55) ** pw
    D = np.array([rot(ax, a) @ d0 for a in ang])
    step = L / len(s) * (1 - .35 * s)
    C = np.asarray(P0, float) + np.r_[np.zeros((1, 3)), np.cumsum(D[:-1] * step[:-1, None], 0)]
    C = C[np.linspace(0, len(s) - 1, n).round().astype(int)]
    t = np.linspace(0, 1, n)
    W = w * np.minimum(1, .62 + 1.5 * t) * np.maximum(1 - t, 0) ** .55 * (1 + .25 * np.sin(t * pi))
    W = np.maximum(W, w * tip * np.sqrt(np.maximum(0, 1 - t ** 6)))
    return C, W, W * flat


def puffball(part, c, r, joint, uv, lat=5, lon=8, sq=(1, 1, 1), ink=.015, seed=0):
    """one ball of cotton, slightly uneven; uv = box of the texture it takes"""
    th, ph = np.linspace(0, pi, lat + 1), np.linspace(0, tau, lon + 1) + h(seed, 1) * 6
    k = np.array([[1 + .10 * sin(3 * q + seed) * sin(t) for q in np.linspace(0, tau, lon + 1)] for t in th])
    d = np.stack(np.broadcast_arrays(np.sin(th)[:, None] * np.cos(ph)[None], np.cos(th)[:, None], np.sin(th)[:, None] * np.sin(ph)[None]), -1)
    P = c + d * (k * r)[..., None] * A(*sq)
    U = np.stack([uv[0] + (uv[2] - uv[0]) * (.5 + .46 * d[..., 0]), uv[1] + (uv[3] - uv[1]) * (.5 - .48 * d[..., 1])], -1)
    part.grid(P, U, joint, out=np.asarray(c, float), ink=ink)


def furring(part, y, a, b, r, cx, cz, joint, n=15, R=.135, seed=0):
    """fur cuff: two rows of cotton balls around the hem"""
    q, u = ring(a, b, r, 3, 3)
    for k, (dy, s) in enumerate(((.05, 1.), (-.085, .84))):
        for i in range(n):
            t = (i + .5 * k + .30 * h(i, k, seed)) / n % 1
            x, z = np.interp(t, u, q[:, 0]), np.interp(t, u, q[:, 1])
            puffball(part, A(cx + x * .97, y + dy + .03 * (h(i, k, seed + 1) - .5), cz + z * .97), R * s * (.88 + .30 * h(i, k, seed + 2)), joint, (.005, .825, .245, .93), 5, 7, seed=i + seed * 7 + k * 3, ink=.013)


# ------------------------------------------------------------------------------------------------ the pieces
def arm(s):
    n, k = ("LA", 1) if s > 0 else ("RA", -1)
    cx, p, J = 1.5 * k, Part(), limb(n)
    P, U = tube([(2.95, .41, .41, .09), (2.62, .42, .42, .09), (2.50, .45, .45, .10), (2.38, .485, .485, .11), (2.20, .49, .49, .11), (2.09, .485, .485, .11), (2.03, .455, .455, .10), (2.0, .40, .40, .09)], cx, cap=(False, True), rect=(0, 0, 1, .42))
    p.grid(P, U, J, out=A(cx, 2.5, 0))
    R = rot((0, 0, 1), .25 * k) @ rot((1, 0, 0), -.25)
    P, U = rbox(.115, .20, .115, .07, A(cx - .33 * k, 2.25, .50), R)
    p.grid(P, U, J, out=A(cx - .33 * k, 2.25, .50))
    f = lambda u, y: (.022 * np.sin(u * tau * 3 + y * 6 + k) + .016 * np.sin(u * tau * 5 - y * 9)) * np.clip((3.9 - y) / .8, 0, 1)
    P, U = tube([(4.045, .40, .40, .12), (4.03, .50, .50, .14), (3.96, .555, .555, .15), (3.75, .565, .565, .13), (3.45, .565, .565, .12), (3.2, .575, .575, .12), (2.95, .59, .59, .12), (2.72, .615, .615, .12), (2.56, .64, .64, .12)], cx, cap=(True, False), rect=(0, .44, 1, .80), disp=f, flat=4)
    p.grid(P, U, J, out=A(cx, 3.2, 0))
    P, U = tube([(2.56, .63, .63, .12), (2.80, .50, .50, .1)], cx)
    p.grid(P, np.broadcast_to(SW["inner"], U.shape), J, out=lambda c: -(c - A(cx, 2.4, 0)), ink=0)
    furring(p, 2.56, .60, .60, .13, cx, 0, J, seed=k)
    return p.done()


def leg(s):
    n, k = ("LL", 1) if s > 0 else ("RL", -1)
    cx, p, J = .5 * k, Part(), limb(n)
    P, U = tube([(1.05, .37, .37, .10), (.80, .375, .375, .10), (.55, .37, .37, .10), (.40, .36, .36, .10), (.28, .37, .38, .10), (.12, .38, .40, .10)], cx, cap=(False, True), rect=(0, 0, 1, .42))
    p.grid(P, U, J, out=A(cx, .6, 0))
    P, U = rbox(.385, .135, .33, .10, A(cx, .235, .22), rect=(.02, .30, .12, .40))
    p.grid(P, U, J, out=A(cx, .235, .22))
    for i in range(5):
        x = cx + k * (.30 - .15 * i)
        r = .075 + (.03 if i == 4 else 0)
        P, U = rbox(r, .085, .11, .06, A(x, .20, .55 + .018 * i), n=1)
        p.grid(P, U, J, out=A(x, .20, .55 + .018 * i), ink=.011)
    P, U = tube([(.115, .44, .60, .22), (.085, .47, .63, .24), (.02, .47, .63, .24), (.0, .44, .60, .22)], cx, .07, cap=(True, True), rect=(0, .90, 1, .92))
    U[...] = SW["wood"]
    p.grid(P, U, J, out=A(cx, .06, .07))
    for e in (1, -1):
        C = spline([(cx - .07 * k, .14, .56), (cx - .05 * k + e * .10, .36, .40), (cx + e * .30, .385, .20), (cx + e * .40, .26, -.02), (cx + e * .42, .10, -.16)], 9)
        P, U = sweep(C, np.full(9, .042), np.full(9, .030), A(0, 1, .3), 5)
        p.grid(P, np.broadcast_to(SW["strap"], U.shape), J, out=None, ink=.010)
    f = lambda u, y: (.030 * np.sin(u * tau * 3 + y * 5 + k) + .018 * np.sin(u * tau * 5 - y * 8)) * np.clip((1.95 - y) / .6, 0, 1)
    P, U = tube([(2.04, .46, .47, .10), (1.98, .50, .53, .11), (1.75, .50, .545, .12), (1.45, .505, .56, .13), (1.15, .515, .575, .14), (.92, .53, .59, .14), (.80, .54, .60, .14)], cx + .035 * k, cap=(True, False), rect=(0, .44, 1, .80), disp=f, flat=4)
    p.grid(P, U, J, out=A(cx, 1.4, 0))
    P, U = tube([(.80, .53, .59, .14), (1.02, .42, .46, .1)], cx + .035 * k)
    p.grid(P, np.broadcast_to(SW["inner"], U.shape), J, out=lambda c: -(c - A(cx, .6, 0)), ink=0)
    furring(p, .80, .485, .545, .14, cx + .035 * k, 0, J, n=14, R=.125, seed=7 + k)
    return p.done()


def torso():
    p = Part()
    P, U = tube([(4.0, .88, .40, .12), (3.985, .95, .46, .13), (3.92, .99, .495, .13), (3.6, .99, .50, .12), (3.2, .985, .495, .12), (2.8, .97, .485, .12), (2.4, .97, .485, .12), (2.02, .97, .485, .12)], cap=(True, True), flat=4)
    x = P[..., 0]
    fr = P[..., 2] > .30
    u = np.where(fr, .5 + x * .40, np.where(U[..., 0] < .5, .10 * np.clip(U[..., 0] / .30, 0, 1), 1 - .10 * np.clip((1 - U[..., 0]) / .30, 0, 1)))
    U = np.stack([u, np.clip((4.0 - P[..., 1]) / 2.0, 0, 1) * .90], -1)
    p.grid(P, U, "Torso", out=A(0, 3, 0))
    # cord of the hat, with its knot
    for k in (1, -1):
        C = spline([(.60 * k, 4.10, -.42), (.70 * k, 4.10, .05), (.56 * k, 4.07, .44), (.26 * k, 3.86, .585), (.05 * k, 3.70, .60)], 12)
        P, U = sweep(C, np.full(12, .030), np.full(12, .030), A(0, 1, 0), 5)
        p.grid(P, np.broadcast_to(SW["white"], U.shape), "Torso", ink=.012)
        C = spline([(.0, 3.69, .60), (.17 * k, 3.80, .63), (.24 * k, 3.69, .64), (.12 * k, 3.64, .63), (0, 3.69, .61)], 10)
        P, U = sweep(C, np.full(10, .026), np.full(10, .026), A(0, 0, 1), 5)
        p.grid(P, np.broadcast_to(SW["white"], U.shape), "Torso", ink=.011)
        C = spline([(.01 * k, 3.69, .61), (.06 * k, 3.54, .62), (.10 * k, 3.38, .58)], 6)
        P, U = sweep(C, np.linspace(.026, .030, 6), np.full(6, .024), A(0, 0, 1), 5)
        p.grid(P, np.broadcast_to(SW["white"], U.shape), "Torso", ink=.011)
    return p.done()


def jacket():
    """open jacket: two mirrored halves from the back centre to the opening, lined, with a collar and hanging tails"""
    p = Part()

    def W(V):
        w = np.zeros((len(V), len(NAMES)))
        t = np.clip((2.35 - V[:, 1]) / .75, 0, 1)
        b = np.clip((-V[:, 2] + .15) / .5, 0, 1)
        for n, m in (("PanDos", b), ("PanG", (1 - b) * (V[:, 0] > 0)), ("PanD", (1 - b) * (V[:, 0] <= 0))):
            w[:, IX[n + "1"]] += m * np.minimum(t * 2, 1) * (1 - np.maximum(0, t * 2 - 1))
            w[:, IX[n + "2"]] += m * np.maximum(0, t * 2 - 1)
        w[:, IX["Torso"]] = 1 - w.sum(1)
        return w
    rows = [(4.035, .62, .50, .30, .40), (4.055, .84, .535, .22, .40), (4.01, 1.02, .58, .16, .41), (3.88, 1.07, .605, .14, .43), (3.6, 1.075, .615, .13, .46), (3.3, 1.075, .62, .13, .49), (3.0, 1.08, .625, .13, .53), (2.7, 1.085, .635, .13, .57), (2.42, 1.10, .665, .14, .62), (2.15, 1.14, .715, .15, .68), (1.88, 1.20, .775, .16, .75), (1.62, 1.26, .835, .17, .82), (1.40, 1.31, .885, .18, .88)]
    Q = np.r_[np.linspace(0, .40, 7), np.linspace(.40, .60, 5)[1:], np.linspace(.60, 1, 7)[1:]]

    def half(a, b, r, g):
        """from the back centre (0) round the side to the opening (1)"""
        q, u = ring(a, b, r, 6, 12)
        q = q * A(-1, 1)
        m = len(q) // 2 + 1
        x, z = q[:m, 0], q[:m, 1]
        d = np.r_[0, np.cumsum(np.hypot(np.diff(x), np.diff(z)))]
        i0, i1 = np.argmin(abs(x - a) + abs(z + b - r)), np.argmin(abs(x - a) + abs(z - b + r))
        end = d[-1] - g
        t = np.interp(Q, [0, .40, .60, 1], [0, d[i0], d[i1], end])
        return np.interp(t, d, x), np.interp(t, d, z)
    for k in (1, -1):
        G = []
        for i, (y, a, b, r, g) in enumerate(rows):
            x, z = half(a, b, r, g)
            dn = np.clip((3.9 - y) / 2.3, 0, 1)
            o = unit(np.c_[x / a, z / b * .8])
            w = dn * (.030 * np.sin(Q * 17 + y * 2.3 + k) + .022 * np.sin(Q * 31 - y * 4)) + (.05 * np.clip((2.3 - y) / .9, 0, 1)) * np.sin(Q * 24 + k * 1.3)
            yy = np.full(len(Q), y) + np.clip((2.2 - y) / .8, 0, 1) * (.06 * np.sin(Q * 13 + k) - .10 * Q ** 4)
            G.append(np.c_[(x + o[:, 0] * w) * k, yy, z + o[:, 1] * w])
        P = np.array(G)
        u = (.5 - .5 * Q * .98) if k < 0 else (.5 + .5 * Q * .98)
        v = np.r_[0, np.cumsum([abs(rows[i + 1][0] - rows[i][0]) + .5 * abs(rows[i + 1][1] - rows[i][1]) for i in range(len(rows) - 1)])]
        U = np.stack(np.broadcast_arrays(u[None], (v / v[-1] * .74)[:, None]), -1)
        out = lambda c: (c - A(0, 3, 0)) * A(1, .2, 1)
        n0 = len(p.P)
        p.grid(P, U, W, out=out, ink=.017)
        N = p.P[n0][1].reshape(P.shape)
        I = P - N * .045
        p.grid(I, np.stack([U[..., 0], (.76 + U[..., 1] / .74 * .035)], -1), W, out=lambda c: -out(c), ink=0)
        for a_, b_ in ((P[:, -1], I[:, -1]), (P[-1], I[-1]), (P[0], I[0])):
            m = len(a_)
            e = np.stack([a_, b_])
            p.grid(e, np.broadcast_to(SW["white"], e.shape[:2] + (2,)), W, out=None, ink=0)
            p.grid(e[::-1], np.broadcast_to(SW["white"], e.shape[:2] + (2,)), W, out=None, ink=0)
        # collar
        CR = [(4.00, .72, .62, .36, .44), (4.08, .77, .68, .36, .45), (4.18, .83, .74, .38, .46), (4.14, .90, .80, .40, .50), (4.02, .94, .83, .40, .58)]
        C = np.array([np.c_[x * k, y - .13 * Q ** 3 * (i > 0), z] for i, (y, a, b, r, g) in enumerate(CR) for x, z in [half(a, b, r, g)]])
        UC = np.stack(np.broadcast_arrays(u[None], np.linspace(.885, .932, 5)[:, None]), -1)
        p.grid(C, UC, "Torso", out=lambda c: (c - A(0, 4.0, 0)), ink=.015)
        p.grid(C + A(0, -.03, 0), np.broadcast_to(SW["shade"], UC.shape), "Torso", out=lambda c: -(c - A(0, 4.0, 0)), ink=0)
    # gold buttons, evenly spaced on the right flap, and holes on the left one are painted
    for i, y in enumerate((3.62, 3.20, 2.78, 2.36)):
        g = np.interp(-y, [-r[0] for r in rows], [r[4] for r in rows]) + .10
        zf = np.interp(-y, [-r[0] for r in rows], [r[2] for r in rows])
        c = A(-g, y, zf + .035)
        t = np.linspace(0, pi / 2, 4)
        a = np.linspace(0, tau, 13)
        P = np.stack(np.broadcast_arrays(c[0] + .088 * np.sin(t)[:, None] * np.cos(a)[None], c[1] + .088 * np.sin(t)[:, None] * np.sin(a)[None], c[2] + .060 * np.cos(t)[:, None] + 0 * a[None]), -1)
        U = np.stack(np.broadcast_arrays(.94 + .05 * np.sin(t)[:, None] * np.cos(a)[None], .84 - .033 * np.sin(t)[:, None] * np.sin(a)[None]), -1)
        p.grid(P, U, "Torso", out=A(c[0], c[1], c[2] - .1), ink=.013)
    return p.done()


def sash():
    p = Part()
    rg = lambda u, y: .020 * np.sin((y - 1.9) * 38 + np.sin(u * tau) * 1.6) + .012 * np.sin(u * tau * 4 + y * 11)
    ys = np.linspace(2.46, 1.92, 11)
    P, U = tube([(y, 1.045 + .03 * sin((y - 1.92) / .54 * pi), .575 + .03 * sin((y - 1.92) / .54 * pi), .14) for y in ys], rect=(0, 0, 1, .30), disp=rg, flat=4)
    p.grid(P, U, "Torso", out=A(0, 2.2, 0))
    c = A(.72, 2.20, .70)
    for a, L, w in ((2.5, .34, .15), (.5, .30, .14), (-2.3, .22, .11)):
        d = A(cos(a), sin(a), .25)
        C = np.array([c + unit(d) * L * t + A(0, -.05 * t * t, .05 * sin(t * pi)) for t in np.linspace(-.1, 1, 7)])
        t = np.linspace(0, 1, 7)
        P, U = sweep(C, w * (.45 + .75 * np.sin(t * pi * .8)) * (1 - t ** 5 * .6), w * .55 * np.sqrt(np.maximum(.05, 1 - t ** 4)), A(0, 0, 1), 7)
        p.grid(P, np.stack([.05 + .25 * U[..., 0], .33 + .12 * U[..., 1]], -1), "Torso", out=c)
    P, U = rbox(.105, .15, .09, .06, c + A(0, -.01, .07), rot((0, 0, 1), .25), rect=(.35, .34, .55, .45))
    p.grid(P, U, "Torso", out=c)

    def tail(C, w, rect, joints, tw, ragged):
        n, m = 22, 9
        C = spline(C, n)
        T = unit(np.gradient(C, axis=0))
        s = np.linspace(0, 1, n)
        G, H = [], []
        for i in range(n):
            o = unit(A(C[i, 0] * .6, 0, C[i, 2]) + A(.25, 0, 0))
            o = rot(T[i], tw * s[i]) @ unit(o - T[i] * (o @ T[i]))
            b = np.cross(T[i], o)
            q = np.linspace(-1, 1, m)
            hw = np.interp(s[i], [0, .12, .5, .9, 1], w)
            e = .05 * np.cos(q * 5.5 + s[i] * 5) * min(1, s[i] * 4)
            r = C[i] + b * (q * hw)[:, None] + o * e[:, None]
            if i > n - 6:
                r = r + T[i] * (ragged * (i - n + 6) / 5 * (np.abs(((q + 1) * 2.0) % 1 - .5) * 2 - .5))[:, None]
            G.append(r)
            H.append(o)
        P = np.array(G)
        U = np.stack(np.broadcast_arrays(rect[0] + (rect[2] - rect[0]) * np.linspace(0, 1, m)[None], rect[1] + (rect[3] - rect[1]) * s[:, None]), -1)
        H = np.array(H)[:, None]
        J = chain(joints, [JP[j] for j in joints] + [A(*SASH[-1])])
        p.grid(P + H * .018, U, J, out=lambda c, H=H: np.broadcast_to(H, P.shape)[:-1, :-1].reshape(-1, 3).repeat(1, 0)[np.r_[np.arange((n - 1) * (m - 1)), np.arange((n - 1) * (m - 1))]][:len(c)], ink=.016)
        p.grid(P - H * .018, U, J, out=lambda c, H=H: -np.broadcast_to(H, P.shape)[:-1, :-1].reshape(-1, 3)[np.r_[np.arange((n - 1) * (m - 1)), np.arange((n - 1) * (m - 1))]][:len(c)], ink=.016)
    E = [f"Echarpe{i + 1}" for i in range(5)]
    tail(SASH, [.10, .17, .27, .36, .33], (0, .50, .5, 1 - .07), E, .9, .22)
    tail([(.74, 2.12, .72), (.80, 1.78, .84), (.86, 1.42, .86), (.98, 1.12, .78)], [.08, .13, .19, .22, .20], (.52, .50, .98, 1 - .07), E[:3], -.3, .16)
    return p.done()


def hat():
    p = Part()
    ax, c = unit(A(0, .20, -1)), A(0, 3.42, -.84)
    e1, e2 = A(1, 0, 0), None
    e2 = np.cross(ax, e1)
    R = [(0, .50), (.20, .495), (.36, .46), (.455, .38), (.49, .22), (.505, .10), (.53, .035), (.66, .005), (.82, -.005), (.95, .02), (1.0, .045), (.985, .015), (.80, -.05), (.50, -.06), (0, -.06)]
    a = np.linspace(0, tau, 33)
    P = np.array([[c + ax * hh + (e1 * cos(t) + e2 * sin(t)) * r * (1 + .012 * sin(t * 5)) for t in a] for r, hh in R])
    r = np.array([x[0] for x in R])
    v = np.r_[0, np.cumsum(np.hypot(np.diff(r), np.diff([x[1] for x in R])))]
    i = 10
    vv = np.where(np.arange(len(R)) <= i, v / v[i] * .50, .50 + .40 * (v - v[i]) / (v[-1] - v[i]))
    U = np.stack(np.broadcast_arrays((a / tau)[None], vv[:, None]), -1)
    p.grid(P, U, "Torso", out=c + ax * .1, ink=.018)
    return p.done()


def cloud():
    """the cloud that rests on the shoulders: balls of cotton along one path, two different tails that end in flame tips"""
    p = Part()
    for k, C0, nm in ((1, CLOUD_L, "NuageG"), (-1, CLOUD_R, "NuageD")):
        names = ["Torso"] + [f"{nm}{i}" for i in range(1, 9)]
        J = chain(names, [A(*CLOUD_L[0])] + [JP[x] for x in names[1:]])
        C = spline([A(*q) for q in C0], 300)
        d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
        x, i = (0. if k > 0 else .30), 0
        end = .50 if k > 0 else .46
        while x < d[-1] * end:  # balls over the shoulders
            t = x / d[-1]
            r = np.interp(t, [0, .25, end], [.31, .34, .24]) * (.86 + .30 * h(i, 5, k))
            c = np.array([np.interp(x, d, C[:, j]) for j in range(3)]) + (np.array([h(i, 6, k), h(i, 7, k), h(i, 8, k)]) - .5) * r * A(.5, .9, .7)
            u0 = .25 * (i % 4)
            puffball(p, c, r, J, (u0 + .01, .02, u0 + .24, .90), 7, 11, (1, .92, .95), seed=i * 1.7 + k, ink=.017)
            x += r * .80
            i += 1
        # the tail: one smooth flame that leaves the balls, waves and thins out, with two smaller flames along it
        i0 = int(np.searchsorted(d, d[-1] * (end - .10)))
        m = 46
        L = C[np.linspace(i0, 299, m).round().astype(int)]
        s = np.linspace(0, 1, m)
        w = .30 * (1 - s) ** .62 * (1 + .16 * np.sin(s * 15 + k)) * np.minimum(1, .7 + s * 4) + .004
        P, U = sweep(L, w, w * .62, A(0, .2, 1), 9)
        R = np.repeat(L[:-1], 9, 0)
        p.grid(P, np.stack([.02 + .2 * U[..., 0], .05 + .85 * np.abs(1 - 2 * U[..., 0]) * .8], -1), J, out=lambda c, R=R: c - np.r_[R, R][:len(c)], ink=.017)
        for q, L_, w_, a0, k0, k1 in ((L[7], .95, .20, 1.25, .5, 1.5), (L[18], .85, .17, 1.15, .6, 1.7), (L[3], .70, .17, -.9, -.5, -1.9), (L[24], .55, .11, -.6, -.5, -1.8)):
            C2, W2, H2 = lock(q - A(.08 * k, .05, 0), A(cos(a0) * k, sin(a0), -.05), A(0, 0, 1), L_, w_, k0 * -k, k1 * -k, ax=A(0, 0, -1), n=14, flat=.62, tip=.05)
            P, U = sweep(C2, W2, H2, A(0, 0, 1), 7)
            R = np.repeat(C2[:-1], 7, 0)
            near = J(q[None])[0]
            p.grid(P, np.stack([.02 + .2 * U[..., 0], .05 + .3 * U[..., 1]], -1), lambda V, near=near: np.tile(near, (len(V), 1)), out=lambda c, R=R: c - np.r_[R, R][:len(c)], ink=.015)
    return p.done()


def geo_dir(C, i):
    return unit(C[i] - C[i - 14])


def head():
    """classic round-cornered head, a bit squarer; uv = front view on the left, skin elsewhere"""
    p = Part()
    n, m = 40, []
    c = .19
    for i in range(5):
        a = i / 4 * pi / 2
        m.append((.6 - c + c * cos(a) if 0 else .6 - c + c * sin(pi / 2 - a) if 0 else .6 - c * (1 - cos(a)) if 0 else 0, 0))
    rows = [(1.2, 0), (1.2, .22), (1.2, .6 - c)] + [(1.2 - c + c * cos(a), .6 - c + c * sin(a)) for a in np.linspace(0, pi / 2, 6)[1:]] + [(y, .6) for y in (.85, .7, .55, .4)] + [(c - c * sin(a), .6 - c + c * cos(a)) for a in np.linspace(0, pi / 2, 6)[:-1]] + [(0, .6 - c), (0, .22), (0, 0)]
    t = np.linspace(0, tau, n + 1)
    e = 2 / 2.7
    sx, sz = np.sign(np.sin(t)) * np.abs(np.sin(t)) ** e, np.sign(np.cos(t)) * np.abs(np.cos(t)) ** e
    P = np.array([np.c_[-sx * r, np.full(n + 1, 4 + y), -sz * r * .97] for y, r in rows])
    fr = (P[..., 2] > -.02)
    U = np.stack([.5 + P[..., 0] / 1.2 * .92, .46 - (P[..., 1] - 4.6) / 1.2 * .90], -1)
    U[..., 0] = np.where(fr, U[..., 0], np.where(P[..., 0] > 0, .965, .035))
    U[..., 1] = np.where(fr, U[..., 1], np.clip(U[..., 1], .05, .90))
    p.grid(P, U, "Head", out=A(0, 4.6, 0), ink=.018)
    return p.done()


def hair():
    p = Part()
    HC = A(0, 4.6, 0)

    def W(V):
        w = np.zeros((len(V), len(NAMES)))
        up = np.clip((V[:, 1] - 5.15) / .9, 0, 1)
        sd = np.clip((np.abs(V[:, 0]) - .62) / .5, 0, 1) * (1 - up)
        bk = np.clip((-V[:, 2] - .60) / .5, 0, 1) * (1 - up) * (1 - sd)
        w[:, IX["Cheveux1"]] = np.minimum(up * 2, 1) * (1 - np.maximum(0, up * 2 - 1))
        w[:, IX["Cheveux2"]] = np.maximum(0, up * 2 - 1)
        sd, bk = (v * (1 - w[:, IX["Cheveux1"]] - w[:, IX["Cheveux2"]]) / np.maximum(1 - up, 1e-6) for v in (sd, bk))
        w[:, IX["MecheG"]], w[:, IX["MecheD"]], w[:, IX["MecheDos"]] = sd * (V[:, 0] > 0), sd * (V[:, 0] <= 0), bk
        w[:, IX["Head"]] = 1 - w.sum(1)
        return w
    # cap under the locks
    t = np.linspace(0, tau, 29)
    e = 2 / 2.7
    sx, sz = np.sign(np.sin(t)) * np.abs(np.sin(t)) ** e, np.sign(np.cos(t)) * np.abs(np.cos(t)) ** e
    low = np.where(np.cos(t) < -.35, 1.11, np.where(np.cos(t) < .15, .62, .46))  # front higher
    R = [(1.255, 0), (1.25, .30), (1.235, .46), (1.16, .59), (1.02, .65), (None, .66), (None, .60)]
    P = np.array([np.c_[-sx * r, 4 + (np.maximum(y, low + .004) if y is not None else low), -sz * r * .99] for y, r in R])
    p.grid(P, np.stack(np.broadcast_arrays(np.linspace(0, .25, len(t))[None], np.linspace(.3, .5, len(R))[:, None]), -1), W, out=HC, ink=.016)

    def put(a, el, L, w, k0, k1, tilt=0., flat=.52, tip=.0, up=.0, side=0., v=0, n=14, r=.60, ax=None, pw=1.5):
        """a = angle round the head (0 front, +left), el = height on the head 0 sides .. 1 top; direction = outward + up; curl about ax"""
        o = A(sin(a) * cos(el), sin(el), cos(a) * cos(el))
        b = HC + A(o[0] * r, .02 + o[1] * .58, o[2] * r)
        lat = A(cos(a), 0, -sin(a))
        d = unit(o * 1.0 + A(0, up, 0) + lat * side)
        C, WW, H = lock(b - d * .10, d, o, L, w, k0, k1, ax=ax if ax is not None else unit(np.cross(d, A(0, 1, 0) + o * .01) * (1 - abs(tilt)) + np.cross(lat, d) * tilt) if tilt < 9 else lat, n=n, flat=flat, tip=tip, pw=pw)
        nr = np.cross(unit(C[2] - C[0]), lat)
        P, U = sweep(C, WW, H, o if abs(o @ unit(C[1] - C[0])) < .9 else nr, 6)
        U = np.stack([(v % 4) / 4 + .005 + .24 * U[..., 0], .02 + .86 * U[..., 1]], -1)
        p.grid(P, U, W, out=None if 0 else lambda c, C=C: c - np.repeat(C[:-1], 6, 0)[np.r_[np.arange((len(C) - 1) * 6), np.arange((len(C) - 1) * 6)]][:len(c)], ink=.016)
    Z = A(0, 0, 1)
    # crown: a big flame, every lock ends in a curl that turns away from the middle
    for i, (a, el, L, w, k0, k1, tp) in enumerate([(.0, 1.30, 1.80, .33, -.35, 3.4, .30), (3.1, 1.25, 1.95, .34, .25, -3.4, .30), (.75, .95, 1.50, .32, .35, 4.0, .33), (-.75, .95, 1.55, .32, -.35, -4.0, .33), (1.57, .88, 1.45, .31, .45, 4.2, .34), (-1.57, .88, 1.40, .31, -.45, -4.2, .34), (2.3, .92, 1.50, .32, .35, 3.8, .30), (-2.3, .92, 1.55, .32, -.35, -3.8, .30), (1.1, 1.20, 2.10, .31, .15, 3.2, .28), (-1.2, 1.20, 2.02, .31, -.20, -3.2, .28)]):
        put(a, el, L, w, k0, k1, up=.62, tip=tp, v=i, ax=-Z, flat=.66, n=17, pw=1.3)
    # middle ring: wide, out and up
    for i in range(13):
        a = 1.16 + i * (tau - 2.32) / 12
        s = 1 if sin(a) >= 0 else -1
        bk = abs(sin(a)) < .5
        put(a, .42 + .22 * (i % 2), (1.02 if bk else 1.12) + .20 * h(i, 1), .28, .25 * s, (3.4 + 1.2 * h(i, 2)) * s, up=.30 + .25 * (i % 2), tip=.34, v=i, ax=A(-cos(a), 0, .01) if bk else -Z, flat=.62, n=14, pw=1.35)
    # lower rings: flips over the ears and the nape
    for i in range(15):
        a = 1.34 + i * (tau - 2.68) / 14
        put(a, .05 - .30 * (i % 2), .70 + .20 * h(i, 3), .225, -.9, 2.8, up=-.25 - .30 * (i % 2), v=i + 1, ax=A(-cos(a), 0, sin(a)), flat=.58, n=11)
    # fringe: a few thick locks thrown up and aside, the brows stay free
    for i, (x, y, L, w, d, k0, k1) in enumerate([(-.09, 5.16, .92, .21, (-.35, 1.0, .62), .5, 3.9), (.13, 5.16, .98, .22, (.30, 1.0, .62), .5, 3.7), (-.33, 5.14, .84, .20, (-.75, .95, .50), .35, 4.0), (.37, 5.14, .86, .20, (.75, .95, .50), .35, 4.0), (-.53, 5.04, .74, .18, (-1.0, .55, .30), .25, 3.9), (.54, 5.04, .74, .18, (1.0, .55, .30), .25, 3.9)]):
        k = 1 if x > 0 else -1
        C, WW, HH = lock(A(x, y, .46 - abs(x) * .18), A(*d), A(0, .5, .8), L, w, k0 * k, k1 * k, ax=A(0, .25, -1), n=14, flat=.55, tip=.30, pw=1.35)
        P, U = sweep(C, WW, HH, A(0, .5, .85), 6)
        R = np.repeat(C[:-1], 6, 0)
        p.grid(P, np.stack([(i % 4) / 4 + .005 + .24 * U[..., 0], .02 + .86 * U[..., 1]], -1), W, out=lambda c, R=R: c - np.r_[R, R][:len(c)], ink=.015)
    for i, (x, L, w, k, sd) in enumerate([(-.50, .30, .115, .2, -.45), (-.20, .25, .11, .1, -.15), (.04, .31, .11, -.1, .08), (.27, .24, .10, -.1, .22), (.50, .30, .115, -.2, .45)]):  # short points on the forehead
        C, WW, HH = lock(A(x, 5.19, .48 - abs(x) * .16), A(sd, .05, .95), A(0, 1, .4), L, w, 1.55, .25, ax=A(1, 0, 0), n=9, flat=.45)
        P, U = sweep(C, WW, HH, A(0, .8, .6), 6)
        R = np.repeat(C[:-1], 6, 0)
        p.grid(P, np.stack([(i % 4) / 4 + .005 + .24 * U[..., 0], .02 + .86 * U[..., 1]], -1), W, out=lambda c, R=R: c - np.r_[R, R][:len(c)], ink=.015)
    return p.done()


PARTS = dict(Torse=(torso, "Torso"), Tete=(head, "Head"), BrasG=(lambda: arm(1), "LA"), BrasD=(lambda: arm(-1), "RA"), JambeG=(lambda: leg(1), "LL"), JambeD=(lambda: leg(-1), "RL"), Veste=(jacket, "Torso"), Echarpe=(sash, "Torso"), Chapeau=(hat, "Torso"), Nuage=(cloud, "Torso"), Cheveux=(hair, "Head"))
if __name__ == "__main__":
    tot = 0
    for n, (f, hst) in PARTS.items():
        g = f()
        tot += len(g["F"])
        print(f"{n:10s} {len(g['F']):6d} tris {len(g['V']):6d} verts  {np.round(g['V'].min(0), 2)} {np.round(g['V'].max(0), 2)}  uv {g['uv'].min(0).round(2)} {g['uv'].max(0).round(2)}")
    print("total", tot)
