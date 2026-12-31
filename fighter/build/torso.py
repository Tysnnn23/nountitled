"""Main body: torso + neck. One polar quad grid projected on the anatomy field."""
import numpy as np
from sdf import *
from meshkit import *

M = True


def torso_base_ref(f):
    """snapshot of the smooth masses, so muscle/base boundaries register as creases too."""
    g = Sculpt(); g.ops = list(f.ops)
    return g


def torso_field(detail=True):
    f = Sculpt(mirror=True)
    # masses
    f.add(Ell((0, -.080, 3.45), (.69, .530, .84)), 0)
    f.add(Ell((0, -.100, 2.98), (.685, .545, .64)), .08)
    f.add(Ell((0, -.05, 2.35), (.56, .41, .42)), .08)
    f.add(Ell((0, -.07, 2.62), (.60, .475, .30)), .08)
    f.add(Ell((.44, .02, 3.86), (.42, .33, .34)), .10)                                       # shoulder girdle
    f.add(Cone((0, -.02, 4.05), (0, -.045, 4.70), .235, .172), .10)                           # neck
    f.add(Cone((.10, .10, 4.36), (.62, .12, 4.13), .150, .150), .12)                          # trapezius slope
    f.add(Ell((.27, .28, 3.98), (.30, .16, .40), frame(A(-.45, 0, 1), A(1, 0, .4))), .10)       # traps back
    f.add(torso_base_ref(f), 0, True) if detail else None                                  # base surface joins the crease map
    if not detail:
        return f
    base = torso_field(False)
    k = .020
    M = True

    def on(x, z, sink, r, tilt=0.0, p=2.0, back=False):
        """muscle pad centred `sink` below the base surface at front coordinates (x, z)."""
        P, _ = raycast(base, A(x, 0, z)[None], A(0, 1 if back else -1, 0)[None], 1.2)
        n = base.grad(P)[0]
        up = A(np.sin(tilt), 0, np.cos(tilt))
        R = frame(n, up)                       # local z = normal, x = up-ish
        return Ell(P[0] - n * sink, (r[1], r[0], r[2]), R, p)

    # lats, obliques, serratus
    f.add(spindle((.60, .20, 3.92), (.46, .16, 2.75), .20, .25, A(1, .2, 0), 1.06), .05)
    f.add(on(.50, 2.78, .10, (.19, .29, .135), .10), .06, M)
    f.add(on(.44, 3.390, .068, (.215, .100, .112), -.95), .026, M)
    f.add(on(.515, 3.225, .070, (.215, .100, .112), -.95), .026, M)
    f.add(on(.57, 3.055, .072, (.205, .100, .112), -.95), .026, M)
    f.add(on(.605, 2.89, .076, (.18, .095, .110), -.95), .026, M)
    # pecs
    f.add(Ell((.355, -.410, 3.765), (.385, .250, .272), frame(A(-.08, .20, 1), A(1, .33, .06)), 2.3), k, M)
    f.add(Ell((.33, -.29, 4.00), (.36, .19, .16), frame(A(0, .3, 1), A(1, .3, .1))), .10)
    # abs : three rows of squared pads
    f.add(on(.186, 3.225, .058, (.192, .178, .116), .06, 2.6), .020, M)
    f.add(on(.180, 2.930, .057, (.186, .142, .113), .0, 2.6), .020, M)
    f.add(on(.172, 2.665, .060, (.176, .148, .100), .0, 2.5), .020, M)
    # neck / collar bones
    f.add(Cone((.045, -.270, 4.13), (.165, -.03, 4.56), .040, .055), .035)
    f.add(Cone((.075, -.265, 4.125), (.50, -.13, 4.20), .038, .030), .10)
    # back
    B = dict(back=True)
    f.add(on(.185, 3.93, .078, (.24, .36, .112), .42, 2.0, **B), .055, M)          # trapezius, upper sheet
    f.add(on(.110, 3.50, .070, (.150, .36, .096), .16, 2.0, **B), .050, M)         # trapezius, lower point
    f.add(on(.455, 3.80, .082, (.23, .165, .115), -.35, 2.0, **B), .045, M)        # infraspinatus
    f.add(on(.500, 3.60, .084, (.24, .125, .115), -.45, 2.0, **B), .045, M)       # teres major
    f.add(on(.430, 3.22, .092, (.30, .56, .125), .36, 2.0, **B), .050, M)         # latissimus sheet
    f.add(on(.125, 2.82, .068, (.120, .52, .098), .02, 2.0, **B), .045, M)         # erector column
    f.add(on(.440, 2.70, .088, (.24, .22, .115), .25, 2.0, **B), .06)         # rear oblique
    f.cut(Cone((0, .545, 3.95), (0, .475, 2.5), .062), .07)
    # navel, nipples
    f.cut(Ell((0, -.635, 2.745), (.022, .07, .017)), .022)
    q = on(.56, 3.625, 0, (1, 1, 1))
    f.nip = A(.555, 0, 3.625)
    return f


def body_grid(nu, rows, field):
    """rows: list of (origin z, elevation deg, origin y)."""
    th = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    O, D = [], []
    for z, el, y in rows:
        e = np.radians(el)
        O.append(np.stack([0 * th, 0 * th + y, 0 * th + z], 1))
        D.append(np.stack([np.sin(th) * np.cos(e), -np.cos(th) * np.cos(e), 0 * th + np.sin(e)], 1))
    P, ok = raycast(field, np.concatenate(O), np.concatenate(D), 1.6)
    return P, ok


def torso_rows(n=44):
    key = np.array([[0, 2.10, 0, -.03], [.42, 3.35, 0, -.02], [.60, 3.75, 6, 0], [.74, 3.90, 34, .02], [.84, 4.05, 52, .02], [.92, 4.18, 38, 0], [1, 4.62, 0, -.04]])
    t = np.linspace(0, 1, n)
    return [(np.interp(q, key[:, 0], key[:, 1]), np.interp(q, key[:, 0], key[:, 2]), np.interp(q, key[:, 0], key[:, 3])) for q in t]


def torso_mesh(levels=2, nu=64, nv=52):
    f = torso_field()
    P, ok = body_grid(nu, torso_rows(nv), f)
    F = grid_faces(nu, nv, True)
    uv = grid_uv(nu, nv, True, (.005, .005, .995, .82))
    # end caps as quad strips
    def cap(row, flip, x0):
        idx = [row * nu + i for i in range(nu)]
        fs, us, h = [], [], nu // 2
        for i in range(h - 1):
            q = [idx[i], idx[i + 1], idx[nu - 2 - i], idx[nu - 1 - i]]
            u = [(x0 + .14 * i / h, .84), (x0 + .14 * (i + 1) / h, .84), (x0 + .14 * (i + 1) / h, .98), (x0 + .14 * i / h, .98)]
            fs.append(tuple(q[::-1] if flip else q)); us += u[::-1] if flip else u
        return fs, us
    f0, u0 = cap(0, True, .01); f1, u1 = cap(nv - 1, False, .2)
    F = F + f0 + f1
    uv = np.concatenate([uv, u0, u1])
    V = P
    M_ = None
    for l in range(levels):
        V = relax(f, V, F, 3, .4, fixed=np.where((V[:, 2] < 2.13) | (V[:, 2] > 4.61))[0])
        V, F, uv = subdivide(V, F, uv)
        V = project(f, V, 6)
    return V, F, uv, f


# ------------------------------------------------------------------ SHORTS
def shorts_field():
    f = Sculpt(mirror=True)
    f.add(Ell((0, -.05, 2.33), (.592, .430, .52), None, 2.6), 0)
    f.add(Cone((.32, -.045, 2.12), (.425, -.05, 1.40), .315, .325), .07)
    return f


def fold_noise(P, seed=0, n=10, amp=.012, fr=(3, 9), aniso=(1, 1, .5)):
    r = np.random.RandomState(seed)
    h = np.zeros(len(P))
    for _ in range(n):
        k = norm(r.randn(3)) * r.uniform(*fr) * np.array(aniso)
        h += np.sin(P @ k + r.rand() * 7 + 1.4 * np.sin(P @ (k[[2, 0, 1]] * .6) + r.rand() * 7))
    return h / np.sqrt(n) * amp


def shorts_mesh(levels=3):
    """waist ring splits at the crotch into two leg tubes (standard trouser topology)."""
    f = shorts_field()
    n = 40          # waist verts; seam verts at front centre (0) and back centre (20)
    q = n // 2
    V, F = [], []
    th = np.linspace(0, 2 * np.pi, n, endpoint=False)
    zs = [2.50, 2.44, 2.38, 2.30, 2.22, 2.14, 2.06, 1.99]
    rings = []
    for z in zs:
        P, _ = raycast(f, np.tile([0, -.05, z], (n, 1)), np.stack([np.sin(th), -np.cos(th), 0 * th], 1), 1.4)
        rings.append(list(range(len(V), len(V) + n))); V += list(P)
    for a, b in zip(rings[1:], rings[:-1]):
        for i in range(n):
            F.append((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    last = rings[-1]
    # crotch bridge verts between front and back centre
    nb = 7
    yf, yb = V[last[0]][1], V[last[q]][1]
    br = []
    for i in range(1, nb + 1):
        t = i / (nb + 1)
        br.append(len(V)); V.append(A(0, yf + (yb - yf) * t, 1.955 - .03 * np.sin(np.pi * t)))
    for side in (1, -1):
        ring = [last[i % n] for i in (range(0, q + 1) if side > 0 else range(n, q - 1, -1))] + br[::-1]
        m = len(ring)
        base = np.array([V[i] for i in ring])
        ang = None
        prev = ring
        for j, z in enumerate((1.90, 1.82, 1.74, 1.66, 1.58, 1.51, 1.45, 1.40)):
            c = A(side * (.33 + (2.0 - z) * .16), -.05, z)
            # angle by position in the ring: start front-centre -> outside -> back -> inside
            a0 = np.linspace(0, 2 * np.pi, m, endpoint=False)
            w = np.clip(j / 3, 0, 1)
            d0 = base - c; d0[:, 2] = 0
            ab = np.unwrap(np.arctan2(d0[:, 0] * side, -d0[:, 1]))
            au = np.linspace(ab[0], ab[0] + 2 * np.pi, m, endpoint=False)
            an = ab * (1 - w) + au * w
            P, _ = raycast(f, np.tile(c, (m, 1)), np.stack([np.sin(an) * side, -np.cos(an), 0 * an], 1), 1.0)
            # inner thigh: keep a gap to the mid-plane
            P[:, 0] = np.where(P[:, 0] * side < .05 + (1.92 - z) * .17, side * (.05 + (1.92 - z) * .17), P[:, 0])
            r = list(range(len(V), len(V) + m)); V += list(P)
            for i in range(m):
                fc = (r[i], r[(i + 1) % m], prev[(i + 1) % m], prev[i])
                F.append(fc if side > 0 else fc[::-1])
            prev = r
    V = np.array(V)
    uv = smart_uv(V, F, 60, .01)
    ad = adjacency(F, len(V))
    for _ in range(3): V[n:] = (V * .5 + (ad @ V) * .5)[n:]
    for l in range(levels):
        V, F, uv = subdivide(V, F, uv)
        if l == levels - 1:
            V = shorts_folds(V, F)
    return V, F, uv, f


def vnormals(V, F):
    F4 = np.array(F)
    fn = np.cross(V[F4[:, 2]] - V[F4[:, 0]], V[F4[:, 3]] - V[F4[:, 1]])
    N = np.zeros_like(V)
    for i in range(4): np.add.at(N, F4[:, i], fn)
    return norm(N)


def ridge(P, a, b, w, amp):
    """soft fold along segment a-b, tapering at the ends."""
    a, b = A(*a), A(*b)
    ab = b - a
    t = (P - a) @ ab / (ab @ ab)
    d = np.linalg.norm(P - a - np.clip(t, 0, 1)[:, None] * ab, axis=1)
    return 3.3 * amp * np.exp(-(d / w) ** 2) * np.clip(np.sin(np.pi * np.clip(t, .02, .98)), 0, 1) ** .6


def shorts_folds(V, F):
    return V + vnormals(V, F) * shorts_fold_h(V)[:, None]


FRONT_FOLDS = [((.030, 1.985), (.34, 1.66), .022, .021), ((.035, 2.005), (.47, 1.80), .022, .021), ((.040, 1.93), (.20, 1.52), .020, .018), ((.035, 2.11), (.39, 2.065), .018, .015), ((.035, 2.18), (.35, 2.21), .018, .013),
               ((.05, 2.30), (.33, 2.345), .015, .010), ((.63, 1.98), (.43, 1.89), .022, .014), ((.64, 1.72), (.40, 1.785), .022, .013), ((.62, 1.60), (.32, 1.565), .018, .010), ((.63, 2.22), (.46, 2.12), .020, .011)]
BACK_FOLDS = [((.02, 1.99), (.44, 1.85), .022, .021), ((.03, 1.95), (.32, 1.65), .022, .019), ((.05, 2.04), (.42, 2.015), .020, .013), ((.63, 1.92), (.42, 1.80), .022, .013), ((.62, 1.66), (.34, 1.60), .020, .011)]


def shorts_fold_h(V):
    """height of the denim creases: sharp valleys radiating from the crotch, each with a soft roll beside it."""
    P = V.copy(); sgn = np.sign(P[:, 0]); P[:, 0] = np.abs(P[:, 0])
    h = np.zeros(len(P)); r = np.random.RandomState(3)
    for folds, face in ((FRONT_FOLDS, np.clip(-(P[:, 1] + .08) * 7, 0, 1)), (BACK_FOLDS, np.clip((P[:, 1] - .02) * 7, 0, 1))):
        for a, b, w, am in folds:
            a, b = np.array(a), np.array(b); ab = b - a; L = np.hypot(*ab); q = P[:, [0, 2]] - a
            t = np.clip(q @ ab / L ** 2, 0, 1); n = np.array([-ab[1], ab[0]]) / L; bow = .05 * L * np.sin(np.pi * t)
            c = q - t[:, None] * ab; side = c @ n - bow; e = np.hypot(np.linalg.norm(c - (c @ n)[:, None] * n, axis=1), side)
            ww = w * (.75 + .7 * t); tp = np.clip(t / .06, 0, 1) * (1 - t) ** .6
            k = am * (1 + .30 * sgn * r.uniform(-1, 1)) * tp * face
            h += k * (-np.exp(-(e / ww) ** 2) + .60 * np.exp(-((side - 2.0 * ww) / (1.2 * ww)) ** 2) * np.exp(-(np.maximum(e - np.abs(side), 0) / ww) ** 2))
    h += .55 * fold_noise(V, 3, 12, .020, (4, 11))
    h *= np.clip((2.47 - P[:, 2]) / .12, 0, 1) * np.clip((P[:, 2] - 1.38) / .15, 0, 1)
    # fly placket + centre-back seam
    fl = np.exp(-((V[:, 0]) / .010) ** 2) * ((P[:, 2] > 2.02) & (V[:, 1] < 0))
    h -= .008 * fl
    return h


# ------------------------------------------------------------------ SASH
def sash_parts():
    """wrapped bands, a knot and one long twisted tail (viewer right = character left)."""
    parts = []
    nu, nv = 200, 21
    f = Sculpt(mirror=True)
    f.add(Ell((0, -.065, 2.52), (.605, .455, .60), None, 2.35), 0)
    f.add(torso_field(), .03)
    th = np.linspace(0, 2 * np.pi, nu, endpoint=False)

    def band(zc, hw, tilt, off, seed, ph):
        V = []
        s0 = np.random.RandomState(seed).rand() * 6
        for j in range(nv):
            s = -1 + 2 * j / (nv - 1)
            z = zc + tilt * np.sin(th + ph) + s * hw * (1 + .10 * np.sin(2 * th + ph))
            D = np.stack([np.sin(th), -np.cos(th), 0 * th], 1)
            O = np.stack([0 * th, 0 * th - .06, z], 1)
            P, _ = raycast(f, O, D, 1.4)
            fold = .012 * np.sin(s * 4.6 + 1.5 * np.sin(2 * th + ph) + s0) + .0022 * np.sin(s * 10 + 2.6 * np.sin(th + ph))
            edge = -.020 * np.abs(s) ** 6
            V.append(P + D * (off + fold + edge)[:, None])
        # inner return edge for thickness
        V = np.concatenate([V[0][None] - np.stack([np.sin(th), -np.cos(th), 0 * th], 1) * .035] + [np.array(V)] + [V[-1][None] - np.stack([np.sin(th), -np.cos(th), 0 * th], 1) * .035])
        return V.reshape(-1, 3), grid_faces(nu, nv + 2, True), grid_uv(nu, nv + 2, True, (0, 0, 1, .3))

    parts.append(band(2.445, .060, .010, .030, 1, .3))
    parts.append(band(2.515, .062, -.014, .042, 2, 1.9))
    parts.append(band(2.585, .055, .012, .030, 5, 4.0))

    def ribbon(pts, n, m, thick=.016, pleat=.016, seed=0, ragged=0.0):
        """pts rows: x,y,z, half-width, side-vector(3)."""
        C = spline(pts, n)
        T = tangents(C[:, :3])
        W = norm(C[:, 4:7] - T * (C[:, 4:7] * T).sum(1, keepdims=True))
        N = np.cross(T, W)
        r = np.random.RandomState(seed)
        s = np.linspace(-1, 1, m)
        t = np.linspace(0, 1, n)
        rows = []
        ph = r.rand(3) * 6
        for side in (1, -1):
            g = []
            for j in (range(m) if side > 0 else range(m - 1, -1, -1)):
                fold = pleat * (np.sin(s[j] * 6 + ph[0] + t * 2.5) + .5 * np.sin(s[j] * 11 + ph[1] - t * 4)) * (.5 + .7 * t)
                P = C[:, :3] + W * (C[:, 3] * s[j])[:, None] + N * (fold + side * thick / 2 * (1 - abs(s[j]) ** 8 * .7))[:, None]
                if ragged:
                    e = ragged * (.6 * np.sin(s[j] * 4.2 + 1) + .5 * np.sin(s[j] * 11 + 2)) * np.clip((t - .85) / .15, 0, 1) ** 2
                    P = P + T * e[:, None]
                g.append(P)
            rows += g
        G = np.array(rows)            # (2m, n, 3)
        V = G.transpose(1, 0, 2).reshape(-1, 3)
        k = 2 * m
        F = grid_faces(k, n, True)
        uv = grid_uv(k, n, True, (0, .32, 1, 1))
        for row, fl in ((0, True), (n - 1, False)):
            for i in range(m - 1):
                q = (row * k + i, row * k + i + 1, row * k + k - 2 - i, row * k + k - 1 - i)
                F.append(q[::-1] if fl else q)
        uv = np.concatenate([uv, np.full(((m - 1) * 8, 2), .5)])
        return V, F, uv

    def at(x, z, off):
        """point `off` in front of the wrapped belt at front coordinates (x, z)."""
        q, _ = raycast(f, A(x, 0, z)[None], A(0, -1, 0)[None], 1.2)
        g = f.grad(q)[0]
        return tuple(q[0] + g * (.045 + off))
    # long tail: tucked over the top of the belt, gathered by the knot, then falls outward and back
    parts.append(ribbon([(.44, -.36, 2.655, .070, 1, .35, 0), (*at(.45, 2.655, .012), .078, 1, .4, 0), (*at(.465, 2.60, .040), .080, 1, .45, .05), (*at(.485, 2.50, .034), .058, 1, .5, .10), (*at(.53, 2.38, .050), .085, 1, .5, .3),
                         (.665, -.480, 2.20, .120, .9, .40, .50), (.800, -.330, 2.04, .135, .75, .30, .65), (.980, -.110, 1.90, .150, .55, .30, .75), (1.170, .100, 1.78, .160, .6, .15, .8)], 150, 23, .018, .017, 4, .10))
    # the knot: a fat band cinched around the tail
    parts.append(ribbon([(*at(.375, 2.500, -.035), .034, 0, 0, 1), (*at(.400, 2.505, .030), .050, 0, .1, 1), (*at(.445, 2.510, .078), .060, 0, .1, 1), (*at(.500, 2.505, .086), .060, 0, .1, 1), (*at(.550, 2.490, .052), .050, .1, .1, 1), (*at(.585, 2.475, -.035), .034, .1, .1, 1)], 48, 17, .034, .008, 8))
    # shorter under-tail peeking behind
    parts.append(ribbon([(.50, -.51, 2.50, .06, 1, .5, .2), (.62, -.41, 2.33, .085, 1, .6, .3), (.72, -.26, 2.15, .10, .8, .6, .4), (.84, -.08, 2.01, .115, .7, .5, .6), (.96, .12, 1.92, .12, .6, .5, .6)], 80, 13, .016, .016, 9, .08))
    V, F, uv = merge(parts)
    return V, F, uv
