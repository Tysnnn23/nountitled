"""The hair, sculpted as one solid: overlapping lobes (distance fields) turned into a mesh; folds and spirals are carved in and drawn in the texture.
Units: studs, origin = centre of the head, X = left of the character, Y up, Z front."""
import numpy as np
from math import pi, sin, cos, radians as rd
import numba as nb
A = lambda *a: np.array(a, float)
unit = lambda v: v / np.linalg.norm(v, axis=-1, keepdims=True)
N = 20  # points per lock
C0, E0 = A(0, .40, -.14), A(.86, .86, .84)


def dirv(az, el):  # az from the front, towards the left of the character
    return A(sin(rd(az)) * cos(rd(el)), sin(rd(el)), cos(rd(az)) * cos(rd(el)))


def skull(az, el, r=.80):
    return C0 + dirv(az, el) * E0 * r


def bez(P, n=N):
    t = np.linspace(0, 1, n)[:, None]
    P = [np.asarray(p, float) for p in P]
    return (1 - t) ** 3 * P[0] + 3 * (1 - t) ** 2 * t * P[1] + 3 * (1 - t) * t * t * P[2] + t ** 3 * P[3]


def strip(P, R, flat=.50, full=.34, root=.80, pw=1.02):
    """tapered lock along P; its thin side faces the skull"""
    t = np.linspace(0, 1, len(P))
    T = unit(np.gradient(P, axis=0))
    o = P - (C0 - A(0, .25, 0))
    n = unit(o - T * (o * T).sum(1, keepdims=True))
    r = np.where(t < full, root + (1 - root) * np.sin(t / full * pi / 2), np.clip((1 - t) / (1 - full), 0, 1) ** pw)
    return ("lock", P, r * R, n, flat)


def flame(az, el, tip, R, hook=(0, 0, 0), up=.75, flat=.50, bulge=.10, **k):
    """flame: rooted on the skull at (az, el), follows it, then leaves for `tip`; hook bends the point"""
    P0, tip = skull(az, el), A(*tip)
    L = np.linalg.norm(tip - P0)
    o = unit(P0 - C0)
    u = unit(A(0, 1, 0) - o * o[1] * .9)
    d = unit(A(0, up, 0) + unit((tip - C0) * A(1, .25, 1)) * (1 - up) + A(*hook))
    return strip(bez([P0, P0 + u * L * .36 + o * (bulge + .10), tip - d * L * .42 + o * bulge, tip]), R, flat, **k)


def wave(P0, P3, R, d0, d1):
    P0, P3 = A(*P0), A(*P3)
    L = np.linalg.norm(P3 - P0)
    return strip(bez([P0, P0 + unit(A(*d0)) * L * .42, P3 - unit(A(*d1)) * L * .42, P3]), R, .66, full=.25, root=.95, pw=.95)


def puff(x, y, z, rx, ry, rz):
    """rounded lobe of the front"""
    return ("puff", A(x, y, z), A(rx, ry, rz))


# the front is one soft mass; its folds are STROKES
FRONT = [("puff", C0, E0 * A(.95, .95, .86)),
         puff(-.10, 1.04, .26, .60, .54, .44), puff(-.06, .68, .46, .36, .30, .27), puff(-.60, .58, .26, .34, .31, .34), puff(.48, .80, .28, .42, .35, .35),
         puff(.90, .62, -.02, .33, .37, .38), puff(.66, .36, .24, .33, .34, .32), puff(-.72, .94, .00, .38, .40, .40), puff(.62, 1.14, .00, .44, .40, .42),
         puff(-.94, .36, .00, .24, .28, .28), puff(.96, .18, .06, .24, .26, .28), puff(-.38, 1.34, -.10, .40, .34, .38), puff(.30, 1.42, -.08, .42, .32, .40),
         # fringe: short pointed locks parted above the nose, the eyes and the brows stay free
         strip(bez([(-.34, .66, .40), (-.40, .52, .58), (-.28, .40, .66), (-.06, .38, .63)]), .15, .6),
         strip(bez([(.36, .70, .42), (.46, .54, .60), (.38, .40, .66), (.20, .33, .63)]), .15, .6),
         strip(bez([(-.58, .54, .34), (-.70, .30, .46), (-.70, .06, .44), (-.57, -.12, .38)]), .16, .6),
         # the outline: broad waves that end in flame points
         wave((-.72, .08, .00), (-1.56, 1.06, -.06), .30, (-1, .0, 0), (.05, 1, 0)), wave((-.66, .78, .04), (-1.34, 1.98, -.20), .38, (-1, .5, 0), (.25, 1, -.1)),
         wave((.74, .74, .02), (1.50, 1.80, -.16), .38, (1, .3, 0), (-.10, 1, 0)), wave((.74, .06, .04), (1.64, .70, .00), .28, (1, -.1, 0), (.25, 1, 0)),
         wave((.64, -.02, .14), (1.12, -.34, .14), .19, (.7, -.6, 0), (1, .2, 0)),
         # sides: down to the cheek on his right, to the jaw on his left
         puff(-.66, .14, .02, .20, .36, .32), puff(.70, .04, .04, .23, .38, .34),
         strip(bez([(-.66, .06, .10), (-.72, -.12, .18), (-.68, -.28, .18), (-.58, -.40, .14)]), .14, .7),
         strip(bez([(.70, .06, .22), (.78, -.14, .30), (.72, -.34, .28), (.58, -.46, .24)]), .19, .7)]
# the folds of the front, traced on the reference (picture of 650 px, hair centred at 310, 230, radius 262): an edge, its shade on the right-hand side of the
# stroke, and a hook at the end. (width, depth, points)
STROKES = [
    (1.0, 1.0, [(196, 205), (200, 165), (238, 131), (285, 135), (320, 166), (327, 206), (305, 240), (276, 236), (266, 211)]),
    (.85, .9, [(160, 150), (163, 210), (186, 262), (228, 297), (290, 308), (352, 298), (398, 262), (412, 215)]),
    (1.0, 1.0, [(392, 345), (366, 394), (320, 420), (274, 406), (245, 370), (246, 330), (271, 307), (306, 310), (325, 336), (315, 364), (290, 368)]),
    (1.0, 1.0, [(252, 412), (214, 428), (168, 416), (135, 386), (136, 358), (166, 350), (200, 359), (209, 381), (194, 398), (174, 393)]),
    (1.0, 1.0, [(456, 244), (420, 262), (396, 292), (398, 330), (428, 352), (458, 340), (462, 314), (444, 304)]),
    (.9, .9, [(566, 268), (528, 288), (509, 326), (518, 366), (546, 376), (560, 352), (550, 334)]),
    (.8, .8, [(410, 372), (420, 402), (446, 428), (480, 434), (512, 418), (528, 392)]),
    (.7, .8, [(100, 330), (92, 290), (110, 250), (146, 240)]),
    (.6, .9, [(400, 70), (440, 112), (458, 160), (448, 214), (424, 248)]),
    (.6, .8, [(470, 130), (512, 168), (530, 216), (520, 262)]),
    (.6, .8, [(120, 232), (106, 190), (118, 150), (150, 122)]),
    (.5, .7, [(440, 462), (468, 448), (496, 424)])]
AX = 49.  # height of the eye in that picture


def strokes(n=40):
    from scipy.interpolate import CubicSpline
    O, K = np.zeros((len(STROKES), n, 2)), np.zeros((len(STROKES), 2))
    for i, (w, dp, L) in enumerate(STROKES):
        L = (A(*L) - A(310, 230)) * A(1, -1) / 262
        r = np.linalg.norm(L, axis=1, keepdims=True)
        L = L / np.maximum(r, 1e-6) * np.arcsin(np.minimum(r, .985))  # angle from the axis of the eye
        t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(L, axis=0), axis=1))]
        O[i], K[i] = CubicSpline(t, L)(np.linspace(0, t[-1], n)), (w, dp)
    return O, K


# the flames: few, long and supple petals that start right behind the forehead and are thrown back
FL, FB = dict(full=.40, root=.95, pw=1.32), dict(full=.36, root=.90, pw=1.28)
FLAMES = [
    flame(10, 64, (.18, 2.74, -1.40), .60, (-.75, 0, -.1), .60, **FL), flame(-46, 50, (-.74, 2.42, -1.16), .54, (.55, 0, -.1), .60, **FL), flame(56, 48, (.94, 2.30, -1.10), .53, (-.45, 0, -.1), .60, **FL),
    flame(-78, 28, (-1.26, 1.74, -.98), .46, (.35, 0, -.1), .65, **FL), flame(80, 26, (1.36, 1.56, -.96), .46, (-.35, 0, -.1), .65, **FL),
    # sides
    flame(94, 2, (1.46, .94, -.66), .36, (-.2, .1, -.1), .65, **FB), flame(-94, 2, (-1.42, 1.04, -.66), .36, (.2, .1, -.1), .65, **FB),
    # back, upper row
    flame(178, 52, (-.34, 2.34, -1.86), .54, (.7, 0, -.1), .6, **FL), flame(-138, 30, (-1.04, 1.96, -1.50), .50, (.45, 0, -.1), .65, **FL), flame(140, 28, (1.02, 1.84, -1.50), .50, (-.45, 0, -.1), .65, **FL),
    flame(170, 4, (.30, 1.88, -2.04), .54, (-.7, 0, -.1), .64, **FL),
    # back, from the nape
    flame(-154, -30, (-.62, 1.40, -1.86), .50, (.6, 0, 0), .72, **FB), flame(150, -40, (.84, 1.12, -1.70), .48, (-.5, 0, 0), .7, **FB),
    flame(-112, -24, (-1.34, .96, -1.12), .42, (.3, 0, 0), .68, **FB), flame(112, -28, (1.40, .74, -1.06), .42, (-.3, 0, 0), .66, **FB),
    flame(-172, -66, (-.20, .50, -1.58), .42, (.5, 0, 0), .7, **FB), flame(132, -62, (.86, .20, -1.20), .32, (-.3, 0, 0), .6, **FB), flame(-132, -60, (-.90, .26, -1.18), .32, (.3, 0, 0), .6, **FB)]


def pack(L):
    n = len(L)
    kind, C, R, NN, fl = np.zeros(n, np.int64), np.zeros((n, N, 3)), np.zeros((n, N)), np.zeros((n, N, 3)), np.ones(n)
    for i, l in enumerate(L):
        if l[0] == "puff":
            C[i, 0], R[i, :3] = l[1], l[2]
        else:
            kind[i], C[i], R[i], NN[i], fl[i] = 1, l[1], l[2], l[3], l[4]
    f = dirv(0, AX)
    return kind, C, R, NN, fl, *strokes(), np.stack([A(1, 0, 0), np.cross(f, A(1, 0, 0)), f, C0])


NF = len(FRONT)
PK = pack(FRONT + FLAMES)
LINE, DEEP, SOFT = .0150, .050, .16
RT = .22  # how far the root of a flame melts into what is under it


@nb.njit(fastmath=True)
def lobe(x, y, z, i, kind, C, R, NN, fl):
    if kind[i] == 0:
        a, b, c = x - C[i, 0, 0], y - C[i, 0, 1], z - C[i, 0, 2]
        k0 = np.sqrt((a / R[i, 0]) ** 2 + (b / R[i, 1]) ** 2 + (c / R[i, 2]) ** 2) + 1e-9
        k1 = np.sqrt((a / R[i, 0] ** 2) ** 2 + (b / R[i, 1] ** 2) ** 2 + (c / R[i, 2] ** 2) ** 2) + 1e-9
        return k0 * (k0 - 1) / k1, 0.
    best, tb = 9., 0.
    for j in range(C.shape[1] - 1):
        ex, ey, ez = C[i, j + 1, 0] - C[i, j, 0], C[i, j + 1, 1] - C[i, j, 1], C[i, j + 1, 2] - C[i, j, 2]
        px, py, pz = x - C[i, j, 0], y - C[i, j, 1], z - C[i, j, 2]
        h = min(1., max(0., (px * ex + py * ey + pz * ez) / (ex * ex + ey * ey + ez * ez + 1e-12)))
        px, py, pz = px - ex * h, py - ey * h, pz - ez * h
        nx = NN[i, j, 0] + (NN[i, j + 1, 0] - NN[i, j, 0]) * h
        ny = NN[i, j, 1] + (NN[i, j + 1, 1] - NN[i, j, 1]) * h
        nz = NN[i, j, 2] + (NN[i, j + 1, 2] - NN[i, j, 2]) * h
        m = px * nx + py * ny + pz * nz
        t2 = max(px * px + py * py + pz * pz - m * m, 0.)
        r = R[i, j] + (R[i, j + 1] - R[i, j]) * h
        f = fl[i]
        e = (np.sqrt(t2 + (m / f) ** 2) - r) * (.62 + .38 * f)
        if e < best:
            best, tb = e, (j + h) / (C.shape[1] - 1)
    return best, tb


@nb.njit(fastmath=True)
def one(x, y, z, i, kind, C, R, NN, fl, sp, sk, fr, nf):
    """distance to body i (0 = the whole front, then the flames), distance to the nearest stroke, place along the flame, shade of the folds"""
    if i > 0:
        d, t = lobe(x, y, z, i + nf - 1, kind, C, R, NN, fl)
        return d, 9., t, 0.
    d, s, sh = 9., 9., 0.
    for j in range(nf):
        e = lobe(x, y, z, j, kind, C, R, NN, fl)[0]
        h = max(SOFT - abs(d - e), 0.) / SOFT
        d = min(d, e) - h * h * SOFT * .25
    if abs(d) < .25:
        a, b, c = x - fr[3, 0], y - fr[3, 1], z - fr[3, 2]
        u, v = a * fr[0, 0] + b * fr[0, 1] + c * fr[0, 2], a * fr[1, 0] + b * fr[1, 1] + c * fr[1, 2]
        w, r = a * fr[2, 0] + b * fr[2, 1] + c * fr[2, 2], np.sqrt(a * a + b * b + c * c) + 1e-9
        q = np.sqrt(u * u + v * v) + 1e-9
        th = np.arctan2(q, w)
        if th < 1.9:
            u, v, dp = u / q * th, v / q * th, 0.
            for i in range(len(sp)):
                m, t, g = 9., 0., 1.
                for j in range(sp.shape[1] - 1):
                    ex, ey = sp[i, j + 1, 0] - sp[i, j, 0], sp[i, j + 1, 1] - sp[i, j, 1]
                    px, py = u - sp[i, j, 0], v - sp[i, j, 1]
                    h = min(1., max(0., (px * ex + py * ey) / (ex * ex + ey * ey + 1e-12)))
                    o = (px - ex * h) ** 2 + (py - ey * h) ** 2
                    if o < m:
                        m, t, g = o, (j + h) / (sp.shape[1] - 1), ex * py - ey * px
                m = np.sqrt(m) * r
                if m > .5:
                    continue
                k = min(1., 5. * t) * min(1., 5. * (1. - t))
                k = k * (2. - k)
                s = min(s, m / (sk[i, 0] * (.25 + .75 * k)))
                e = k * sk[i, 1] * (np.exp(-(m / .11) ** 1.25) if g < 0 else np.exp(-(m / .034) ** 2))
                dp = max(dp, e)
                sh = max(sh, e if g < 0 else .5 * e)
            d += DEEP * dp
    return d, s, 0., sh


@nb.njit(parallel=True, fastmath=True)
def field(P, kind, C, R, NN, fl, sp, sk, fr, nf, k):
    """out: distance (smooth union), nearest body, second, their distances, spiral line"""
    n = len(P)
    O = np.zeros((n, 8))
    for q in nb.prange(n):
        d1, d2, i1, i2, s1, D, t1, t2, q1 = 9., 9., 0, 0, 9., 9., 0., 0., 0.
        for i in range(len(kind) - nf + 1):
            d, s, t, sh = one(P[q, 0], P[q, 1], P[q, 2], i, kind, C, R, NN, fl, sp, sk, fr, nf)
            g = min(1., max(0., (t - .12) / .40))
            m = RT + (k - RT) * g * g * (3 - 2 * g) if i else k
            h = max(m - abs(d - D), 0.) / m
            D = min(D, d) - h * h * m * .25
            if d < d1:
                d2, i2, t2, d1, i1, s1, t1, q1 = d1, i1, t1, d, i, s, t, sh
            elif d < d2:
                d2, i2, t2 = d, i, t
        O[q, 7] = q1
        O[q, 0], O[q, 1], O[q, 2], O[q, 3], O[q, 4], O[q, 5], O[q, 6] = D, i1, i2, d1, d2, s1, max(t1, t2)
    return O


@nb.njit(parallel=True, fastmath=True)
def grads(P, I, kind, C, R, NN, fl, sp, sk, fr, nf):
    G, e = np.zeros((len(P), 3)), .012
    for q in nb.prange(len(P)):
        x, y, z = P[q]
        i = int(I[q])
        g0 = one(x + e, y, z, i, kind, C, R, NN, fl, sp, sk, fr, nf)[0] - one(x - e, y, z, i, kind, C, R, NN, fl, sp, sk, fr, nf)[0]
        g1 = one(x, y + e, z, i, kind, C, R, NN, fl, sp, sk, fr, nf)[0] - one(x, y - e, z, i, kind, C, R, NN, fl, sp, sk, fr, nf)[0]
        g2 = one(x, y, z + e, i, kind, C, R, NN, fl, sp, sk, fr, nf)[0] - one(x, y, z - e, i, kind, C, R, NN, fl, sp, sk, fr, nf)[0]
        m = np.sqrt(g0 * g0 + g1 * g1 + g2 * g2) + 1e-9
        G[q, 0], G[q, 1], G[q, 2] = g0 / m, g1 / m, g2 / m
    return G


K = .030
dist = lambda P: field(np.ascontiguousarray(P, float), *PK, NF, K)
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def normal(P, e=.02):
    G = np.stack([dist(P + np.eye(3)[i] * e)[:, 0] - dist(P - np.eye(3)[i] * e)[:, 0] for i in range(3)], 1)
    return unit(G + 1e-12)


def mesh(step=.024, tris=17600):
    from skimage.measure import marching_cubes
    import fast_simplification as fs
    import trimesh
    lo, hi = A(-1.7, -.75, -2.2), A(1.78, 2.9, .95)
    g = [np.arange(a, b, step) for a, b in zip(lo, hi)]
    P = np.stack(np.meshgrid(*g, indexing="ij"), -1).reshape(-1, 3)
    D = dist(P)[:, 0]
    # the inside of the head and the face stay free
    V, F, _, _ = marching_cubes(D.reshape([len(a) for a in g]), 0, spacing=(step,) * 3, gradient_direction="ascent")
    V = V + lo
    m = trimesh.Trimesh(V, F, process=False)
    m = max(m.split(only_watertight=False), key=lambda c: len(c.faces))
    V, F = np.array(m.vertices), np.array(m.faces)
    q = V[F]
    inside = ((np.hypot(q[..., 0], q[..., 2]) < .54) & (np.abs(q[..., 1]) < .52)).all(1)
    F = F[~inside]
    u, F = np.unique(F, return_inverse=True)
    V, F = V[u].astype(np.float32), F.reshape(-1, 3)
    V, F = fs.simplify(V, F.astype(np.uint32), target_count=tris, agg=3)
    V = np.array(V, float)
    for i in range(5):  # even out the triangles, then back onto the exact surface
        E = np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]).astype(int)
        m, k = np.zeros_like(V), np.zeros(len(V))
        np.add.at(m, E[:, 0], V[E[:, 1]])
        np.add.at(k, E[:, 0], 1)
        if i < 4:
            V += .45 * (m / np.maximum(k, 1)[:, None] - V) * (k > 0)[:, None]
        V -= normal(V, .010) * np.clip(dist(V)[:, :1], -.05, .05)
    F = np.array(F, int)
    q = V[F]
    if (np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]) * normal(q.mean(1))).sum() < 0:
        F = F[:, ::-1]
    return V, F


def shade(P, Nn):
    """white of the hair, soft shade in the folds, dark line at the bottom of each fold and along the spirals -> rgb 0..1"""
    O = dist(P)
    i1, i2, d1, d2, s = O[:, 1], O[:, 2], O[:, 3], O[:, 4], O[:, 5]
    g1, g2 = grads(P, i1, *PK, NF), grads(P, i2, *PK, NF)
    w = np.linalg.norm(g1 - g2, axis=1)
    fold = (d2 - d1) / np.maximum(w, .05)  # distance to the fold along the surface
    free = ss(.16, .42, O[:, 6])  # no line where a flame melts into the mass
    hard = ss(.28, .70, w) * free * np.where((i1 == 0) | (i2 == 0), .25 + .75 * ss(.42, .62, O[:, 6]), 1)
    line = hard * (1 - ss(LINE * .7, LINE * 1.6, fold))
    soft = ss(.2, .6, w) * np.exp(-(fold / .085) ** 1.3) * (.25 + .75 * free)
    line = np.maximum(line, 1 - ss(LINE * .55, LINE * 1.35, s))
    soft = np.maximum(soft, O[:, 7])
    ao = np.zeros(len(P))
    for h in (.07, .16, .32):
        ao += np.clip(h - dist(P + Nn * h)[:, 0], 0, h) / h / 3
    c = A(.945, .925, .965) * np.ones((len(P), 1))
    c = c * (1 - ss(.10, .75, ao)[:, None] * (1 - A(.72, .66, .80)))
    c = c * (1 - .62 * soft[:, None] * (1 - A(.55, .46, .66)))
    c = c + (A(.30, .22, .38) - c) * (.94 * line[:, None])
    return np.clip(c, 0, 1)


def build(out, size=1024):
    import xatlas
    V, F = mesh()
    q = V[F]
    fn = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
    Nn = np.zeros_like(V)
    for c in range(3):
        np.add.at(Nn, F[:, c], fn)
    Nn = unit(Nn + 1e-12)
    at = xatlas.Atlas()
    at.add_mesh(V.astype(np.float32), F.astype(np.uint32), Nn.astype(np.float32))
    co = xatlas.ChartOptions()
    co.max_cost = 6.
    po = xatlas.PackOptions()
    po.resolution, po.padding, po.bilinear = 1024, 4, True
    at.generate(co, po)
    vm, F2, uv = at[0]
    V, Nn, F = V[vm], Nn[vm], F2.astype(int)
    img = bake(V, Nn, F, uv, size)
    np.savez(out + "/cheveux.npz", V=V, N=Nn, F=F, uv=np.stack([uv[:, 0], 1 - uv[:, 1]], 1))
    from PIL import Image
    Image.fromarray(img).save(out + "/Cheveux.png")
    return len(F), len(V)


@nb.njit
def raster(uv, F, S):
    T, B = np.full((S, S), -1, np.int64), np.zeros((S, S, 3))
    for f in range(len(F)):
        a, b, c = uv[F[f, 0]], uv[F[f, 1]], uv[F[f, 2]]
        dt = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        if abs(dt) < 1e-12:
            continue
        x0, x1 = int(min(a[0], b[0], c[0]) - 1), int(max(a[0], b[0], c[0]) + 2)
        y0, y1 = int(min(a[1], b[1], c[1]) - 1), int(max(a[1], b[1], c[1]) + 2)
        for y in range(max(y0, 0), min(y1, S)):
            for x in range(max(x0, 0), min(x1, S)):
                px, py = x + .5, y + .5
                w1 = ((px - a[0]) * (c[1] - a[1]) - (py - a[1]) * (c[0] - a[0])) / dt
                w2 = ((b[0] - a[0]) * (py - a[1]) - (b[1] - a[1]) * (px - a[0])) / dt
                w0 = 1 - w1 - w2
                if w0 > -1e-3 and w1 > -1e-3 and w2 > -1e-3:
                    T[y, x] = f
                    B[y, x, 0], B[y, x, 1], B[y, x, 2] = w0, w1, w2
    return T, B


def bake(V, Nn, F, uv, S):
    from scipy.ndimage import distance_transform_edt
    T, B = raster(uv.astype(float) * S, F, S)
    m = T >= 0
    f, b = F[T[m]], B[m][:, :, None]
    P, Q = (V[f] * b).sum(1), unit((Nn[f] * b).sum(1))
    P -= Q * np.clip(dist(P)[:, :1], -.03, .03)
    I = np.zeros((S, S, 3))
    I[m] = shade(P, Q)
    j = distance_transform_edt(~m, return_distances=False, return_indices=True)
    return (I[j[0], j[1]] * 255 + .5).astype(np.uint8)


if __name__ == "__main__":
    import sys, time
    t = time.time()
    print(build(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 1024), f"{time.time() - t:.0f} s")
