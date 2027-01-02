"""The character on a plain Roblox R6 body: geometry. Units are studs, X = left of the character, Y up, Z front, ground at 0.
Every part is a dict V N F uv W ink; W = weights over JOINTS. The hair comes from cheveux.py (cheveux.npz in $TEX)."""
import os
import numpy as np
from math import pi, sin, cos, tau
A = lambda *a: np.array(a, float)
# the first six are the R6 body parts (at their Motor6D pivots), the others become Roblox Bones
JOINTS = {"Torso": (None, (0, 3, 0)), "Head": ("Torso", (0, 4, 0)), "LA": ("Torso", (1.5, 3.5, 0)), "RA": ("Torso", (-1.5, 3.5, 0)), "LL": ("Torso", (.5, 2, 0)), "RL": ("Torso", (-.5, 2, 0))}
CLOUD_L = [(0, 3.98, -1.20), (.66, 4.10, -1.00), (1.04, 4.34, -.22), (.90, 4.18, .52), (.90, 3.66, .80), (.86, 3.14, .88), (.98, 2.66, .90), (1.16, 2.24, .84), (1.22, 1.86, .70)]
CLOUD_R = [(0, 3.98, -1.20), (-.66, 4.10, -1.00), (-1.02, 4.30, -.22), (-.88, 4.10, .52), (-.94, 3.56, .78), (-1.06, 3.02, .86), (-1.06, 2.50, .88), (-.90, 2.06, .84), (-.84, 1.66, .74)]
for s, C in (("G", CLOUD_L), ("D", CLOUD_R)):
    for i, p in enumerate(C[1:-1]):
        JOINTS[f"Nuage{s}{i + 1}"] = (f"Nuage{s}{i}" if i else "Torso", p)
for n, q, p in (("Cheveux1", "Head", (0, 5.3, -.2)), ("Cheveux2", "Cheveux1", (0, 6.0, -.5)), ("MecheG", "Head", (.95, 4.9, -.1)), ("MecheD", "Head", (-.95, 4.9, -.1)), ("MecheDos", "Head", (0, 4.9, -.9)),
                ("VesteG", "Torso", (.80, 2.15, .40)), ("VesteD", "Torso", (-.80, 2.15, .40)), ("VesteDos", "Torso", (0, 2.15, -.52)), ("Chapeau", "Torso", (0, 3.75, -.58)),
                ("Pan1", "Torso", (.34, 2.14, .64)), ("Pan2", "Pan1", (.66, 1.55, .74)), ("Pan3", "Pan2", (1.02, 1.02, .72))):
    JOINTS[n] = (q, p)
NAMES = list(JOINTS)
JP = {n: A(*JOINTS[n][1]) for n in NAMES}
IX = {n: i for i, n in enumerate(NAMES)}
SWN = "skin skin2 white inner gold gold2 straw sole brown black purple purple2 fur".split()
SW = {n: ((i + .5) / 16, .985) for i, n in enumerate(SWN)}  # colour swatches at the bottom of every texture
unit = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def h(*a):
    v = np.sin(sum(x * k for x, k in zip(a, (127.1, 311.7, 74.7, 19.3))) + 11.7) * 43758.5453
    return v - np.floor(v)


class Part:
    def __init__(s):
        s.P = []

    def add(s, V, F, uv, W=None, joint=None, N=None, ink=0, crease=.76):
        V, F, uv = np.asarray(V, float), np.asarray(F, int), np.asarray(uv, float)
        q = V[F]
        fn = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
        ok = np.linalg.norm(fn, axis=1) > 1e-9
        F, fn = F[ok], fn[ok]
        if N is None:  # smooth inside a fold of 40 degrees, hard above (crease = its cosine)
            fu = unit(fn)
            key = np.round(V / 1e-4).astype(np.int64)
            _, vi = np.unique(key, axis=0, return_inverse=True)
            vi = vi.reshape(-1)
            C = [[] for _ in range(vi.max() + 1)]
            for f, t in enumerate(F):
                for c in t:
                    C[vi[c]].append(f)
            V2, uv2, N2, W2, F2, seen = [], [], [], [], [], {}
            for f, t in enumerate(F):
                r = []
                for c in t:
                    L = C[vi[c]]
                    n = unit(sum(fn[g] for g in L if fu[g] @ fu[f] > crease))
                    k = (c, *np.round(n, 2))
                    if k not in seen:
                        seen[k] = len(V2)
                        V2.append(V[c]), uv2.append(uv[c]), N2.append(n)
                        if W is not None:
                            W2.append(W[c])
                    r.append(seen[k])
                F2.append(r)
            V, uv, N, F = np.array(V2), np.array(uv2), np.array(N2), np.array(F2)
            W = np.array(W2) if W is not None else None
        if W is None:
            W = np.zeros((len(V), len(NAMES)))
            W[:, IX[joint]] = 1
        s.P.append((V, N, F, uv, W, np.full(len(V), float(ink))))

    def done(s):
        o = np.cumsum([0] + [len(p[0]) for p in s.P])
        return dict(V=np.vstack([p[0] for p in s.P]), N=np.vstack([p[1] for p in s.P]), F=np.vstack([p[2] + k for p, k in zip(s.P, o)]), uv=np.vstack([p[3] for p in s.P]), W=np.vstack([p[4] for p in s.P]), ink=np.concatenate([p[5] for p in s.P]))


def ring(a, b, r, n=14, m=8, c=3):
    """rounded rectangle from the back centre, by -x, front, +x, back; n points on the wide sides, m on the thin ones"""
    P = []
    side = lambda p, q, k: [A(*p) + (A(*q) - A(*p)) * i / k for i in range(k)]
    arc = lambda x, z, t0: [A(x + r * cos(t), z + r * sin(t)) for t in (t0 - (pi / 2) * i / c for i in range(c))]
    P += side((0, -b), (-a + r, -b), n // 2) + arc(-a + r, -b + r, -pi / 2) + side((-a, -b + r), (-a, b - r), m) + arc(-a + r, b - r, pi) + side((-a + r, b), (a - r, b), n) + arc(a - r, b - r, pi / 2) + side((a, b - r), (a, -b + r), m) + arc(a - r, -b + r, 0) + side((a - r, -b), (0, -b), n // 2) + [A(0, -b)]
    return np.array(P)


def skin(cx, a, b, r, rows, vbox, y0, y1, top=True, bot=True, n=14, m=8, jag=None, relief=None):
    """tube around (cx, 0): rows = (y, grow); vbox = (v at y1, v at y0) in the texture; caps close it. jag(u, y) moves the rows, relief(u, row) adds to grow"""
    Rg = ring(a, b, r, n, m)
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(ring(a, b, r, n, m), axis=0), axis=1))]
    U = d / d[-1]
    V, uv, K = [], [], len(Rg)
    v = lambda y: vbox[0] + (vbox[1] - vbox[0]) * (y1 - y) / (y1 - y0)
    for i, (y, g) in enumerate(rows):
        q = Rg * (1 + (g + (relief(U, i)[:, None] if relief else 0)) / A(a, b))
        yy = np.full(K, float(y))
        if jag is not None:
            yy = np.array([jag(u, y) for u in U])
        V.append(np.stack([cx + q[:, 0], yy, q[:, 1]], 1))
        uv.append(np.stack([.004 + .992 * U, np.clip(v(yy), *sorted(vbox))], 1))
    F = [(i * K + j, i * K + j + 1, (i + 1) * K + j + 1) for i in range(len(rows) - 1) for j in range(K - 1)] + [(i * K + j, (i + 1) * K + j + 1, (i + 1) * K + j) for i in range(len(rows) - 1) for j in range(K - 1)]
    V, uv = np.vstack(V), np.vstack(uv)
    for on, i, dy in ((top, 0, 1), (bot, len(rows) - 1, -1)):
        if on:
            c = V[i * K:i * K + K]
            o = len(V)
            V = np.vstack([V, c, [[cx, c[:, 1].mean(), 0]]])
            e = uv[i * K:i * K + K]
            uv = np.vstack([uv, e, [e.mean(0)]])
            F += [(o + j + 1, o + j, o + K) if dy > 0 else (o + j, o + j + 1, o + K) for j in range(K - 1)]
    return V, np.array(F)[:, ::-1], uv


CLOTH, BODY = (.004, .470), (.490, .960)  # v boxes of the two layers in every limb texture
BEV = .045


def sw(n, k):
    return np.tile(SW[n], (k, 1))


def block(c, half, R=np.eye(3)):
    """small box -> V, F"""
    q = np.array([[x, y, z] for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)], float) * half @ R.T + np.asarray(c, float)
    V, F = [], []
    for f in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
        o = len(V)
        V += [q[i] for i in f]
        F += [(o, o + 1, o + 2), (o, o + 2, o + 3)]
    return np.array(V), np.array(F)


def sheet(P, uv, W, t, inner=None, away=False):
    """a piece of cloth of thickness t from a grid of points (rows, columns); closed on its edges. inner = swatch of the back side; away = the front side looks away from the body"""
    m, k = P.shape[:2]
    n = unit(np.cross(np.gradient(P, axis=1), np.gradient(P, axis=0)))
    if away and (n * P * [1, 0, 1]).sum() < 0:
        n = -n
    V = np.vstack([(P + n * t / 2).reshape(-1, 3), (P - n * t / 2).reshape(-1, 3)])
    K = m * k
    i, j = [x.reshape(-1) for x in np.meshgrid(np.arange(m - 1), np.arange(k - 1), indexing="ij")]
    a, b, c, d = i * k + j, i * k + j + 1, (i + 1) * k + j + 1, (i + 1) * k + j
    O = np.vstack([np.stack([a, b, c], 1), np.stack([a, c, d], 1)])
    q = V[O]
    if (np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]) * n.reshape(-1, 3)[O[:, 0]]).sum() < 0:
        O = O[:, ::-1]
    E = {}
    for f in O:
        for x in range(3):
            E[(f[x], f[(x + 1) % 3])] = 1
    R = [t for (x, y) in E if (y, x) not in E for t in ((y, x, x + K), (y, x + K, y + K))]
    uv = np.asarray(uv, float).reshape(-1, 2)
    return V, np.vstack([O, O[:, ::-1] + K, R]), np.vstack([uv, np.tile(SW[inner], (K, 1)) if inner else uv]), np.vstack([W, W])


def tube(C, r, n=8):
    """round cord along C"""
    C = np.asarray(C, float)
    T = unit(np.gradient(C, axis=0))
    u = unit(np.cross(T, A(.3, .2, 1)))
    v = np.cross(T, u)
    k = np.linspace(0, tau, n, endpoint=False)
    V = (C[:, None] + r * (np.cos(k)[None, :, None] * u[:, None] + np.sin(k)[None, :, None] * v[:, None])).reshape(-1, 3)
    F = [f for i in range(len(C) - 1) for j in range(n) for f in ((i * n + j, (i + 1) * n + (j + 1) % n, i * n + (j + 1) % n), (i * n + j, (i + 1) * n + j, (i + 1) * n + (j + 1) % n))]
    V = np.vstack([V, C[:1], C[-1:]])
    F += [f for j in range(n) for f in ((len(V) - 2, j, (j + 1) % n), (len(V) - 1, len(V) - 2 - n + (j + 1) % n, len(V) - 2 - n + j))]
    F = np.array(F)
    q = V[F]
    if np.einsum("ij,ij->i", q[:, 0] - C.mean(0), np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])).sum() < 0:
        F = F[:, ::-1]
    return V, F


def lathe(prof, c, ax, n=40, wob=0.):
    """turned around the axis ax from c: prof = (radius, height, v)"""
    ax = unit(A(*ax))
    u = unit(np.cross(A(0, 1, 0), ax) if abs(ax[1]) < .9 else A(1, 0, 0))
    w = np.cross(ax, u)
    V, uv = [], []
    for r, y, v in prof:
        for i in range(n + 1):
            t = tau * i / n
            k = 1 + wob * (sin(5 * t + 1) + .6 * sin(9 * t)) * ss(.5, 1, r / prof[-1][0] if prof[-1][0] else 0)
            V.append(A(*c) + r * k * (cos(t) * u + sin(t) * w) + y * ax)
            uv.append((.5 + v * cos(t), .5 + v * sin(t)))
    F = [f for i in range(len(prof) - 1) for j in range(n) for f in ((i * (n + 1) + j, (i + 1) * (n + 1) + j + 1, i * (n + 1) + j + 1), (i * (n + 1) + j, (i + 1) * (n + 1) + j, (i + 1) * (n + 1) + j + 1))]
    V, F = np.array(V), np.array(F)
    q = V[F]
    if np.einsum("ij,ij->i", q[:, 0] - A(*c), np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])).sum() < 0:
        F = F[:, ::-1]
    return V, F, np.array(uv)


def one(j, k):
    W = np.zeros((k, len(NAMES)))
    W[:, IX[j]] = 1
    return W


def lumps(seed, cols, rows, amp, wu, wr):
    """staggered soft bumps of the fur: u around, r = row 0..1"""
    C = [((i + .5 * (j % 2) + .5 * (h(i, j, seed) - .5)) / cols, (j + .5 + .3 * (h(i, j, seed + 1) - .5)) / rows, .7 + .5 * h(i, j, seed + 2)) for j in range(rows) for i in range(cols)]

    def f(u, r):
        o = 0
        for a, b, k in C:
            d = np.abs(u - a % 1)
            d = np.minimum(d, 1 - d)
            o = np.maximum(o, k * np.sqrt(np.clip(1 - (d / wu) ** 2 - ((r - b) / wr) ** 2, 0, 1)))
        return amp * o
    return f, C


def arm(s):
    """bare arm, loose sleeve of the jacket, gathered cuff"""
    p, j, cx = Part(), ("LA" if s > 0 else "RA"), 1.5 * s
    p.add(*skin(cx, .5, .5, BEV, [(3.4, 0), (2.6, 0), (2 + BEV, 0), (2 + BEV * .3, -BEV * .3), (2, -BEV)], BODY, 2, 4, top=False, n=6, m=6), joint=j)
    G, end = .040, 2.94
    ys = [4 + G, 4 + G * .7, 4 - BEV, 3.8, 3.6, 3.4, 3.2, 3.08, end]
    gs = [-BEV, 0, G, G + .004, G + .006, G + .012, G + .026, G + .030, G + .004]
    wr = lambda U, i: (0 if i < 3 else 1) * .016 * np.sin(tau * (3 * U + .11 * i * (1 + np.sin(tau * U))) + s) * np.sin(tau * (2 * U) + i * 1.3)
    p.add(*skin(cx, .5, .5, BEV, list(zip(ys, gs)), CLOTH, 2.7, 4.04, bot=False, n=20, m=20, relief=wr), joint=j)
    # cuff: pleats that open downwards, then back up inside
    R = [(end + .03, G + .030), (end - .03, G + .012), (end - .10, G + .034), (end - .17, G + .050), (end - .22, G + .052), (end - .225, G + .030), (end - .05, .004)]
    am = A(.012, .004, .030, .050, .060, .058, 0)
    pl = lambda U, i: am[i] * np.sin(tau * 15 * U + .9 * np.sin(tau * 2 * U + s))
    V, F, uv = skin(cx, .5, .5, .07, R, BODY, 2, 4, top=False, bot=False, n=34, m=34, relief=pl, jag=lambda u, y: y + (.022 * sin(tau * 15 * u + 2.1) * (y < end - .09)))
    uv[:, 1] = BODY[0] + (BODY[1] - BODY[0]) * (.04 + .26 * np.clip((end + .03 - V[:, 1]) / .28, 0, 1))  # its own strip, over the hidden top of the arm
    p.add(V, F, uv, joint=j)
    return p.done()


def strap(cx, yf, hh, g):
    """band around the foot; yf(u) = its height"""
    return skin(cx, .5, .5, BEV, [(hh, g * .3), (hh * .8, g), (-hh * .8, g), (-hh, g * .3)], CLOTH, 0, 2, top=False, bot=False, n=20, m=8, jag=lambda u, y: y + yf(u))


def leg(s):
    """bare leg, shorts with a fur hem, straw sandal"""
    p, j, cx = Part(), ("LL" if s > 0 else "RL"), .5 * s
    p.add(*skin(cx, .5, .5, BEV, [(1.25, 0), (.8, 0), (.40, 0), (.10, 0)], BODY, 0, 2, top=False, bot=False, n=10, m=10), joint=j)
    # sandal: thick straw sole, a little wider than the foot, and the brown straps
    V, F, uv = skin(cx, .5, .5, .16, [(.115, -.02), (.115, .050), (.095, .062), (.060, .056), (.030, .062), (.0, .050), (.0, .0)], BODY, 0, 2, n=12, m=10)
    V[:, 2] += .035
    p.add(V, F, sw("straw", len(V)), joint=j)
    V, F, uv = strap(cx, lambda u: .40 - .235 * max(0, 1 - abs(u - .5) / .125) ** .8 - .05 * ss(.30, 0, abs(abs(u - .5) - .5)), .036, .034)
    p.add(V, F, sw("brown", len(V)), joint=j)
    G = .036
    ys = [2, 2 - BEV, 1.8, 1.6, 1.4, 1.2, 1.05, .95]
    gs = [-BEV, G * .4, G * .8, G, G + .008, G + .020, G + .034, .02]
    wr = lambda U, i: .016 * ss(0, 4, i) * np.sin(tau * 3 * U + i * .8 + s) * np.sin(tau * U * 2 + i * .7)
    p.add(*skin(cx, .5, .5, BEV, list(zip(ys, gs)), CLOTH, .9, 2, bot=False, n=20, m=20, relief=wr), joint=j)
    # fur hem
    f, _ = lumps(5 + s, 17, 3, .060, .040, .23)
    t = np.linspace(0, 1, 11)
    R = [(1.10 - .36 * k, .018 + .095 * sin(pi * k) ** .7) for k in t] + [(.755, .0)]
    V, F, uv = skin(cx, .5, .5, .10, R, BODY, 0, 2, top=False, bot=False, n=30, m=26, relief=lambda U, i: f(U, min(i / 10, 1)) * (i < 11) * (.35 + .65 * sin(pi * min(i / 10, 1))))
    row = np.repeat(np.r_[t, 1.], len(V) // 12)
    uv[:, 1] = BODY[0] + (BODY[1] - BODY[0]) * (.04 + .24 * row)
    p.add(V, F, uv, joint=j)
    return p.done()


def torso():
    """bare chest, and the cord of the hat around the neck"""
    p = Part()
    p.add(*skin(0, 1, .5, BEV, [(4, -BEV), (4 - BEV * .3, -BEV * .3), (4 - BEV, 0), (3, 0), (2 + BEV, 0), (2 + BEV * .3, -BEV * .3), (2, -BEV)], BODY, 2, 4, n=12, m=6), joint="Torso")
    z = .518
    L = [(.66, 4.00, .10), (.62, 4.01, .36), (.50, 3.97, .505), (.30, 3.82, z), (.13, 3.70, z), (.01, 3.66, z + .01), (-.12, 3.70, z), (-.30, 3.82, z), (-.50, 3.97, .505), (-.62, 4.01, .36), (-.66, 4.00, .10)]
    for C, r in ((L, .017), ([(.01, 3.66, z + .01), (-.03, 3.58, z + .012), (-.06, 3.48, z + .004)], .013), ([(.01, 3.66, z + .01), (.05, 3.59, z + .012), (.06, 3.51, z + .004)], .013), ([(-.025, 3.66, z + .008), (.01, 3.66, z + .018), (.045, 3.66, z + .008)], .030)):
        V, F = tube(C, r)
        p.add(V, F, sw("brown", len(V)), joint="Torso")
    return p.done()


def outline(a, b, r, s):
    """point and normal of the rounded rectangle at the arc length s from the middle of the front, going to +x; and its length"""
    P = ring(a, b, r, 40, 20, 8)[:-1]
    i = int(np.argmin(np.abs(P[:, 0]) - 10 * (P[:, 1] > 0)))
    P = np.roll(P, -i, axis=0)
    if P[1, 0] < 0:
        P = np.vstack([P[:1], P[:0:-1]])
    P = np.vstack([P, P[:1]])
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]
    q = np.stack([np.interp(s, d, P[:, k]) for k in (0, 1)], -1)
    e = np.stack([np.interp(s + 1e-2, d, P[:, k]) - np.interp(s - 1e-2, d, P[:, k]) for k in (0, 1)], -1)
    return q, unit(np.stack([e[..., 1], -e[..., 0]], -1)) * -1, d[-1]


def opening(y, s):
    """half width of the opening of the jacket; it falls open below the waist"""
    return np.interp(y, [1.3, 1.9, 2.3, 3.0, 3.6, 4.1], [.86, .66, .56, .50, .45, .40]) + (.02 if s > 0 else 0)


JH = (1.40, 4.0)  # bottom and top of the jacket


def jacket():
    """open jacket: wide hem, turned lapels, gold buttons on his right edge"""
    p, nu, nv = Part(), 92, 21
    L = outline(1, .5, .14, np.zeros(1))[2]
    U, K = np.meshgrid(np.linspace(0, 1, nu), np.linspace(0, 1, nv))
    Y = JH[1] - .008 + (JH[0] - JH[1]) * K

    def surf(s, Y, e):  # s = arc length, e = lift
        q, n, _ = outline(1, .5, .14, s % L)
        low = ss(2.75, 1.45, Y)
        g = .046 + e + .052 * ss(2.85, 2.45, Y) + low * (.105 + .038 * np.sin(s * 6.1 + .6) + .022 * np.sin(s * 11.3 + 2.)) + .010 * np.sin(s * 5. + Y * 4.) * ss(4, 3.6, Y)
        q = q + n * g[..., None]
        return np.stack([q[..., 0], Y, q[..., 1]], -1)
    s0, s1 = opening(Y, 1), L - opening(Y, -1)
    s = s0 + (s1 - s0) * U
    edge = np.exp(-np.minimum(s - s0, s1 - s) / .10)
    back = np.sin(pi * U)
    Y2 = Y + K ** 3 * (.10 * back ** 2 + .035 * np.sin(s * 6.1 + 2.2) - .05 * edge)
    P = surf(s, Y2, edge * (.018 + .05 * K ** 2))

    def weigh(P):
        P = P.reshape(-1, 3)
        W, t = np.zeros((len(P), len(NAMES))), ss(2.25, 1.55, P[:, 1])
        b = ss(.25, -.35, P[:, 2])
        l = ss(-.35, .35, P[:, 0])
        W[:, IX["VesteDos"]], W[:, IX["VesteG"]], W[:, IX["VesteD"]] = t * b, t * (1 - b) * l, t * (1 - b) * (1 - l)
        W[:, IX["Torso"]] = 1 - W.sum(1)
        return W
    p.add(*sheet(P, np.stack([.004 + .992 * U, .004 + .60 * K], -1), weigh(P), .022, "inner", True), crease=.2)
    for k in (-1, 1):
        V, F = block((k * .71, 4.008, 0), (.31, .018, .535))  # shoulders
        p.add(V, F, sw("white", len(V)), joint="Torso")
        # lapel: starts on the edge, folded back on the jacket
        v, w = np.meshgrid(np.linspace(0, 1, 13), np.linspace(0, 1, 7), indexing="ij")
        y = 4.02 - 1.22 * v
        wd = .24 * (1 - v) ** .75 + .012
        notch = .07 * np.exp(-((v - .26) / .05) ** 2)
        sg = opening(y, k) + w * (wd - notch)
        Pl = surf(sg if k > 0 else L - sg, y + .05 * w * (1 - v), .020 + .040 * np.sin(pi * np.minimum(w * 1.15 + .12, 1)))
        uv = np.stack([(.02 if k > 0 else .52) + .44 * v, .64 + .15 * w], -1)
        if k < 0:
            Pl, uv = Pl[:, ::-1], uv[:, ::-1]
        p.add(*sheet(Pl, uv, weigh(Pl), .020, None, True))
    for i, y in enumerate((3.14, 2.76, 2.38, 2.00, 1.66)):  # buttons, turned
        sg = A(L - opening(y, -1) - .115)
        c = surf(sg, A(y), A(.006))[0]
        n = outline(1, .5, .14, sg % L)[1][0]
        V, F, uv = lathe([(0, .030, 0), (.030, .030, 0), (.036, .038, 0), (.050, .036, 0), (.060, .024, 0), (.062, 0, 0)], c, (n[0], .0, n[1]), 18)
        r = np.linalg.norm(np.cross(V - c, A(n[0], 0, n[1])), axis=1)
        p.add(V, F, np.where((np.abs(r - .033) < .006)[:, None], sw("gold2", len(V)), sw("gold", len(V))), weigh(V))
    return p.done()


def sash():
    """purple sash: pleated belt, knot on his left, two tails"""
    p = Part()
    R = [(2.40, .0), (2.395, .050), (2.345, .066), (2.315, .046), (2.285, .070), (2.235, .076), (2.205, .052), (2.175, .076), (2.120, .080), (2.090, .056), (2.060, .076), (2.005, .068), (1.965, .046), (1.962, .0)]
    V, F, uv = skin(0, 1, .5, .15, R, (.004, .28), 1.95, 2.41, top=False, bot=False, n=34, m=12, jag=lambda u, y: y + .020 * sin(tau * u * 2 + y * 9) + .05 * (u - .5) * (abs(u - .5) < .2))
    p.add(V, F, uv, joint="Torso")
    # knot: a cushion, gathered in the middle
    V, F, uv = lathe([(0, .10, .0), (.05, .098, .05), (.10, .082, .11), (.14, .05, .17), (.155, 0, .22), (.13, -.04, .24)], (.36, 2.18, .575), (.05, -.05, 1), 24)
    c = A(.36, 2.18, .575)
    d = V - c
    t = np.arctan2(d[:, 1], d[:, 0])
    V = c + d * np.stack([1.0 + .10 * np.cos(2 * t + .5), 1.15 + .10 * np.cos(2 * t + .5), 1 + .16 * np.cos(5 * t)], 1)
    p.add(V, F, np.stack([.25 + (uv[:, 0] - .5) * .45, .79 + (uv[:, 1] - .5) * .35], 1), joint="Torso")

    def tail(C, w0, w1, seed, x0, x1, nv=22, nu=17):
        C = np.array(C, float)
        from scipy.interpolate import CubicSpline
        t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
        k = np.linspace(0, 1, nv)
        M = CubicSpline(t, C)(k * t[-1])
        T = unit(np.gradient(M, axis=0))
        side = unit(np.cross(T, A(0, 0, 1)))  # across the cloth, mostly in the picture plane
        out = np.cross(side, T)
        wd = w0 + (w1 - w0) * ss(0, .55, k)
        u = np.linspace(-1, 1, nu)
        P = M[:, None] + side[:, None] * (u[None, :, None] * wd[:, None, None]) + out[:, None] * ((.050 * np.cos(u * 7.5 + seed) + .05 * k[:, None] * np.sin(u * 3 + k[:, None] * 5 + seed))[..., None] * (1 - .35 * k)[:, None, None])
        P[-1] += T[-1] * (.07 * np.sin(u * 4 + seed))[:, None]
        uv = np.stack([np.tile(x0 + (x1 - x0) * (u + 1) / 2, (nv, 1)), np.tile(.30 + .66 * k[:, None], (1, nu))], -1)
        W = np.zeros((nv, len(NAMES)))
        y = k * 3
        for i, n in enumerate(("Pan1", "Pan2", "Pan3")):
            W[:, IX[n]] = np.clip(1 - np.abs(y - i - .5), 0, 1)
        W[y < .5] *= 0
        W[y < .5, IX["Pan1"]] = 1
        W[y > 2.5] *= 0
        W[y > 2.5, IX["Pan3"]] = 1
        W = np.repeat(W / W.sum(1, keepdims=True), nu, 0)
        return sheet(P, uv, W, .024)
    p.add(*tail([(.38, 2.14, .665), (.50, 1.86, .74), (.66, 1.50, .79), (.90, 1.10, .79), (1.24, .78, .74), (1.60, .62, .66)], .085, .235, .4, .50, .98))
    p.add(*tail([(.34, 2.12, .64), (.36, 1.84, .69), (.42, 1.54, .71), (.56, 1.26, .70), (.70, 1.10, .68)], .070, .150, 2.2, .50, .98, 14, 13))
    return p.done()


def hat():
    """straw hat hung on the back"""
    p = Part()
    R, d = .80, .45
    top = [(0, .440), (.12, .436), (.24, .420), (.34, .385), (.405, .330), (.435, .26), (.447, .18), (.452, .175), (.462, .168), (.464, .060), (.455, .050), (.50, .035), (.58, .030), (.68, .040), (.76, .060), (R, .072)]
    und = [(R + .004, .055), (R - .01, .040), (.68, .018), (.56, .006), (.44, .0), (0, .0)]
    a = np.r_[0, np.cumsum(np.hypot(*np.diff(np.array(top), axis=0).T))]
    k = .485 / a[-1]
    prof = [(r, y, v * k) for (r, y), v in zip(top, a)] + [(r, y, .485 * (.45 + .55 * min(r / R, 1))) for r, y in und]
    V, F, uv = lathe(prof, (0, 3.10, -.690), (0, -.035, -1), 56)
    c = A(0, 3.10, -.690)
    r = np.linalg.norm(V - c, axis=1)
    t = np.arctan2(V[:, 1] - c[1], V[:, 0])
    V = V + unit(V - c) * (.012 * np.sin(5 * t + 1) * ss(.55, .8, r))[:, None] + A(0, 0, -1) * (.030 * np.sin(2 * t + .7) * ss(.5, .8, r))[:, None]
    p.add(V, F, uv, one("Chapeau", len(V)))
    return p.done()


def head():
    """classic R6 head: a cylinder with rounded edges. The face is a flat projection on the front half"""
    p, n, r, hh, c = Part(), 48, .60, .60, .20
    prof = [(r - c + c * sin(t), hh - c + c * cos(t)) for t in np.linspace(0, pi / 2, 7)]
    prof = [(0, hh)] + prof + [(r, .25), (r, .1), (r, -.1), (r, -.25)] + [(a, -b) for a, b in prof[::-1]] + [(0, -hh)]
    V, uv = [], []
    for q, y in prof:
        for i in range(n + 1):
            a = -pi + tau * i / n
            x, z = q * sin(a), q * cos(a)
            V.append((x, 4.5 + y, z))
            uv.append((.5 + x / 1.28, .48 - y / 1.28))
    V, uv = np.array(V), np.array(uv)
    F = []
    for i in range(len(prof) - 1):
        for j in range(n):
            a, b, c_, d = i * (n + 1) + j, i * (n + 1) + j + 1, (i + 1) * (n + 1) + j + 1, (i + 1) * (n + 1) + j
            F += [(a, d, c_), (a, c_, b)]
    F = np.array(F)
    back = V[F][:, :, 2].mean(1) < .03
    V = np.vstack([V, V])
    uv = np.vstack([uv, sw("skin", len(uv))])
    F[back] += len(V) // 2
    p.add(V, F, uv, joint="Head")
    return p.done()


def hair(ink=0):
    g = np.load(os.environ.get("TEX", ".") + "/cheveux.npz")
    V, N, F = g["V"], g["N"], g["F"]
    x, y, z = V.T
    W = np.zeros((len(V), len(NAMES)))
    t2, t1 = ss(1.5, 2.3, y), ss(.7, 1.5, y)
    W[:, IX["Cheveux2"]] = .9 * t2
    W[:, IX["Cheveux1"]] = .9 * (t1 - t2).clip(0)
    left = 1 - W.sum(1)
    for n, k in (("MecheG", ss(.90, 1.40, x)), ("MecheD", ss(.90, 1.40, -x)), ("MecheDos", ss(.85, 1.45, -z))):
        W[:, IX[n]] = left * k * .9
        left = left * (1 - k * .9)
    W[:, IX["Head"]] = 1 - W.sum(1)
    p = Part()
    p.add(V + A(0, 4.5, 0) + N * (.009 if ink else 0), F[:, ::-1] if ink else F, sw("black", len(V)) if ink else g["uv"] * [1, -1] + [0, 1], W, N=-N if ink else N, ink=ink)
    return p.done()


def cloud():
    """the white cloud: one chunky ribbon behind the neck, over both shoulders and down the front"""
    from skimage.measure import marching_cubes
    import fast_simplification as fs
    P = np.array(CLOUD_L[::-1] + CLOUD_R[1:], float)
    Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    C = []
    for i in range(len(P) - 1):
        for f in np.linspace(0, 1, 5, endpoint=False):
            a, b, c, d = Q[i:i + 4]
            C.append(.5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - a - 3 * c + d) * f ** 3))
    C = np.array(C + [P[-1]])
    n = len(C)
    t = np.arange(n) * 1.0
    R = .205 + .075 * np.sin(t * 1.15 + 1.4 * np.sin(t * .37)) + .035 * np.sin(t * 2.3 + 2.)
    R *= np.where(C[:, 2] > .6, .84, 1.)
    R[0], R[-1] = .16, .16
    k = np.arange(n)
    C = C + np.stack([.09 * np.sin(k * .83 + 1.), .05 * np.sin(k * 1.1), .05 * np.sin(k * .7 + 2.)], 1)
    # puffs that stick out on the shoulders, behind the neck and at the two ends
    E = np.array([(1.20, 4.56, .06, .27), (1.42, 4.50, .16, .20), (1.05, 4.66, -.14, .20), (-.98, 4.50, .14, .25), (-1.18, 4.36, .26, .18), (.30, 4.10, -1.28, .27), (-.30, 4.08, -1.30, .25), (.0, 3.80, -1.38, .22), (1.30, 2.06, .62, .22), (1.30, 1.74, .56, .15), (-.62, 1.52, .72, .20), (-1.22, 2.84, .80, .20)])
    C, R = np.vstack([C, E[:, :3]]), np.r_[R, E[:, 3]]
    lo, hi, st = C.min(0) - .45, C.max(0) + .45, .045
    g = [np.arange(a, b, st) for a, b in zip(lo, hi)]
    G = np.stack(np.meshgrid(*g, indexing="ij"), -1)
    D = np.full(G.shape[:3], 9.)
    for c, r in zip(C, R):
        e = np.sqrt((((G - c) * [1, 1, 1.12]) ** 2).sum(-1)) - r
        k = np.maximum(.13 - np.abs(D - e), 0) / .13
        D = np.minimum(D, e) - k * k * .0325
    V, F, _, _ = marching_cubes(D, 0, spacing=(st,) * 3, gradient_direction="ascent")
    V = V + lo
    V, F = fs.simplify(V.astype(np.float32), F.astype(np.uint32), target_count=5200, agg=4)
    V, F = np.array(V, float), np.array(F, int)
    q = V[F]
    if (np.einsum("ij,ij->i", q[:, 0], np.cross(q[:, 1], q[:, 2]))).sum() < 0:
        F = F[:, ::-1]
    W = np.zeros((len(V), len(NAMES)))
    for i, v in enumerate(V):
        s = "G" if v[0] > 0 else "D"
        L = np.array(CLOUD_L if s == "G" else CLOUD_R)
        b = (9, 0, 0.)
        for k in range(len(L) - 1):
            e = L[k + 1] - L[k]
            t = np.clip((v - L[k]) @ e / (e @ e), 0, 1)
            d = np.linalg.norm(v - L[k] - e * t)
            if d < b[0]:
                b = (d, k, t)
        u = b[1] + b[2]
        k = int(min(u, len(L) - 2))
        for m, w in ((k, 1 - (u - k)), (k + 1, u - k)):
            W[i, IX["Torso" if m == 0 else f"Nuage{s}{min(m, len(L) - 2)}"]] += w
    p = Part()
    p.add(V, F, np.tile([.5, .5], (len(V), 1)), W)
    return p.done()


PARTS = dict(Torse=(torso, "Torso"), Veste=(jacket, "Torso"), Echarpe=(sash, "Torso"), Chapeau=(hat, "Torso"), Tete=(head, "Head"), BrasG=(lambda: arm(1), "LA"), BrasD=(lambda: arm(-1), "RA"), JambeG=(lambda: leg(1), "LL"), JambeD=(lambda: leg(-1), "RL"), Cheveux=(hair, "Head"), Trait=(lambda: hair(1), "Head"), Nuage=(cloud, "Torso"))
if __name__ == "__main__":
    for n, (f, _) in PARTS.items():
        g = f()
        q = g["V"][g["F"]]
        fn = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
        print(f"{n:9} {len(g['F']):6} tris  {len(g['V']):6} pts  box {g['V'].min(0).round(2)} {g['V'].max(0).round(2)}  faces along normals {((fn * g['N'][g['F']].mean(1)).sum(1) > 0).mean():.3f}  weights {g['W'].sum(1).min():.3f}-{g['W'].sum(1).max():.3f}")
