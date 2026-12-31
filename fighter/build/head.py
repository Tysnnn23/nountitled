"""Head: quad grid with concentric loops around both eyes and the mouth, ears, eyes, teeth. No eyebrows: the glare comes from the lid shape and the brow ridge.
The closed frown (reference sheet) is the basis; a second pose with the same topology
(clenched-teeth snarl from the written brief) becomes a shape key."""
import numpy as np
from sdf import *
from meshkit import *

EYE_Z = 4.648


def head_field(snarl=0.0):
    f = Sculpt(mirror=True)
    j = snarl * .040
    f.add(Ell((0, -.055, 4.80), (.272, .300, .285)), 0)
    f.add(Ell((0, -.115, 4.675), (.248, .262, .235)), .06)
    f.add(Cone((.156, -.03, 4.562 - j * .3), (.066, -.215, 4.458 - j), .064, .058), .07)          # jaw
    f.add(Cone((0, -.250, 4.442 - j), (.045, -.238, 4.448 - j), .056, .054), .05)
    f.add(Ell((0, -.262, 4.446 - j), (.080, .080, .062)), .05)                                    # chin
    f.add(Ell((0, -.235, 4.52), (.150, .115, .085)), .06)                                        # muzzle
    f.add(Ell((.150, -.215, 4.605), (.082, .090, .060)), .06)                                     # cheek bone
    f.add(Cone((.03, -.338, 4.690), (.19, -.252, 4.768), .030, .028), .085)                      # brow ridge
    f.add(Ell((.085, -.300, 4.85), (.10, .070, .07)), .07)                                       # forehead
    f.cut(Ell((.116, -.385, EYE_Z), (.074, .056, .052)), .05)                                    # sockets
    f.add(Cone((0, -.338, 4.700), (0, -.392, 4.578), .020, .023), .030)                          # nose bridge
    f.add(Ell((0, -.398, 4.568), (.026, .026, .020)), .018)                                       # tip
    f.add(Ell((.026, -.372, 4.562), (.017, .022, .015)), .012)                                    # wings
    f.cut(Ell((.013, -.392, 4.548), (.007, .010, .006)), .005)
    # frown creases between the brows, forehead furrows
    for a, b, w in (((.015, -.388, 4.688), (.034, -.386, 4.752), .008),):
        f.cut(Cone(a, b, w * .9, w * .4), .018)
    if snarl:
        f.cut(Cone((.065, -.365, 4.565), (.165, -.315, 4.470), .014, .010), .035)                 # nasolabial fold
        f.add(Ell((.13, -.275, 4.575), (.055, .055, .035)), .04)
        f.cut(Cone((.02, -.405, 4.625), (.045, -.375, 4.640), .006, .004), .015)
    return f


def closed(pts, n):
    """resample a closed 2-D polyline (Catmull) to n points starting at pts[0]."""
    P = np.array(list(pts) * 3, float)
    m = len(pts)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1) ** .5)]
    from scipy.interpolate import CubicSpline
    C = CubicSpline(s, P)(np.linspace(s[m], s[2 * m], 40 * n + 1))
    a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
    u = np.linspace(0, a[-1], n + 1)[:-1]
    return np.stack([np.interp(u, a, C[:, i]) for i in range(2)], 1)


# eye opening, character's left eye, going round from the inner corner over the top
EYE = [(.050, 4.630), (.082, 4.652), (.120, 4.675), (.152, 4.692), (.168, 4.691), (.176, 4.664), (.171, 4.635), (.152, 4.609), (.120, 4.596), (.084, 4.601), (.060, 4.614)]
EYE_S = (.100, .080)          # half size of the eyeball disc
PUPIL = (.112, 4.650)


def eye_curve(n=200):
    return closed(EYE, n)


def mouth_ring(snarl):
    """18 opening points matched to the 6x3-cell block (7 top, 2 side, 7 bottom, 2 side), top-left first."""
    x = np.linspace(-1, 1, 7)
    if snarl:
        up = np.stack([x * .112, 4.546 + .006 * np.sin(np.abs(x) * 3) - .010 * x ** 4], 1)
        lo = np.stack([x * .098, 4.402 + .020 * np.abs(x) ** 2.5], 1)
        side = [(.138, 4.505), (.130, 4.452)]
    else:
        g = .0016
        zc = 4.507 - .034 * np.abs(x) ** 2.0
        up = np.stack([x * .094, zc + g], 1); lo = np.stack([x * .094, zc - g], 1)
        side = [(.1045, 4.4685), (.1035, 4.4665)]
    return np.array(list(map(tuple, up)) + side + list(map(tuple, lo[::-1])) + [(-a, b) for a, b in side[::-1]])


def warp(x, z, s):
    """open the area round the mouth for the snarl."""
    w = np.exp(-(x / .17) ** 2) * s
    return z + w * (np.where(z > 4.49, .030 * np.exp(-((z - 4.545) / .05) ** 2), -.050 * np.exp(-((z - 4.44) / .06) ** 2)))


def head_mesh(levels=2):
    outs = [_head(levels, s) for s in (0.0, 1.0)]
    return outs[0][0], outs[0][1], outs[0][2], outs[1][0], outs[0][3]


def _head(levels, s):
    f = head_field(s)
    cx = [0, .026, .062, .098, .134, .170, .206]
    dep = .30
    th = [np.arctan2(x, np.sqrt(max(dep ** 2 - (x * .75) ** 2, 1e-4))) for x in cx]
    th = np.r_[th, np.linspace(th[-1], np.pi, 13)[1:]]
    half = len(th)
    th = np.r_[th, -th[1:-1][::-1]]
    nu = len(th)
    c0 = -.045
    rows = [(4.74, 78), (4.74, 64), (4.74, 50), (4.74, 37), (4.74, 25), (4.75, 14), (4.77, 5), (4.765, 0), (4.715, 0), (4.668, 0), (4.622, 0), (4.578, 0), (4.546, 0), (4.512, 0), (4.480, 0), (4.450, 0),
            (4.420, 0), (4.44, -14), (4.47, -30), (4.50, -48)]
    nv = len(rows)
    O, D = [], []
    for z, el in rows:
        e = np.radians(el)
        zz = warp(np.sin(th) * .3, np.full(nu, z), s if el == 0 else 0)
        O.append(np.stack([0 * th, 0 * th + c0, zz], 1))
        D.append(np.stack([np.sin(th) * np.cos(e), -np.cos(th) * np.cos(e), 0 * th + np.sin(e)], 1))
    P, ok = raycast(f, np.concatenate(O), np.concatenate(D), .7)
    V = list(P)
    mask = [1.0] * len(V)
    ix = lambda i, j: j * nu + (i % nu)
    holes = set()

    def block(i0, i1, j0, j1):
        for j in range(j0, j1):
            for i in range(i0, i1):
                holes.add((i % nu, j))
        # boundary, starting bottom/top... clockwise from (i0,j0)
        b = [ix(i, j0) for i in range(i0, i1)] + [ix(i1, j) for j in range(j0, j1)] + [ix(i, j1) for i in range(i1, i0, -1)] + [ix(i0, j) for j in range(j1, j0, -1)]
        return b

    F = []
    extra = []

    def rings(b, curve, fr, inner, explicit=None):
        n = len(b)
        B = np.array([V[i] for i in b])
        c = curve.mean(0)
        # match opening samples to the boundary by normalised arc position from the matching angle
        ang = lambda q: np.arctan2(q[:, 1] - c[1], q[:, 0] - c[0])
        ab = np.unwrap(ang(B[:, [0, 2]]))
        ac = np.unwrap(ang(curve))
        if (ac[-1] - ac[0]) * (ab[-1] - ab[0]) < 0:
            curve = curve[::-1]; ac = np.unwrap(ang(curve))
        k0 = np.argmin(np.abs(np.angle(np.exp(1j * (ac - ab[0])))))
        curve = np.roll(curve, -k0, 0)
        m = len(curve)
        # blend uniform arc-length sampling and angular sampling
        a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.r_[curve, curve[:1]], axis=0), axis=1))]
        ac = np.unwrap(ang(np.r_[curve, curve[:1]]))
        sg = np.sign(ab[-1] - ab[0])
        u_arc = np.linspace(0, 1, n + 1)[:-1] * a[-1]
        u_ang = np.interp((ab - ab[0]) * sg, (ac - ac[0]) * sg, a)
        u = .5 * u_arc + .5 * u_ang
        cc = np.r_[curve, curve[:1]]
        T = np.stack([np.interp(u, a, cc[:, i]) for i in range(2)], 1)
        if explicit is not None:
            T = explicit
        prev = b
        def addring(Q, mk):
            nonlocal prev
            r = list(range(len(V), len(V) + n)); V.extend(Q); mask.extend([mk] * n)
            for i in range(n):
                q = (prev[i], prev[(i + 1) % n], r[(i + 1) % n], r[i])
                F.append(q[::-1])
            prev = r
        for t in fr:
            Q2 = B[:, [0, 2]] * (1 - t) + T * t
            o = np.stack([Q2[:, 0], np.full(n, -.08), Q2[:, 1]], 1)
            Q, _ = raycast(f, o, np.tile([0, -1., 0], (n, 1)), .6)
            addring(Q, 1.0)
        last = Q
        for (dy, sc, dz) in inner:
            ctr = last.mean(0)
            Q = ctr + (last - ctr) * A(sc[0], 1, sc[1]) + A(0, dy, dz)
            addring(Q, 0.0)
        h = n // 2
        for i in range(h - 1):
            F.append((prev[i], prev[i + 1], prev[n - 2 - i], prev[n - 1 - i])[::-1])

    ec = eye_curve()
    eye_in = [(.012, (1.0, 1.0), 0), (.045, (1.06, 1.08), 0)]
    bl = block(1, 6, 7, 11)
    rings(bl, ec, (.36, .72, .97, 1.0), eye_in)
    br = block(-6, -1, 7, 11)
    rings(br, ec * A(-1, 1), (.36, .72, .97, 1.0), eye_in)
    bm = block(-3, 3, 12, 15)
    rings(bm, closed(mouth_ring(1), 200), (.45, .80, .95, 1.0), [(.010, (1, 1), 0), (.030, (.96, 1.05 if s else 4), 0), (.045, (.80, 1.0), 0)], mouth_ring(s))
    for j in range(nv - 1):
        for i in range(nu):
            if (i, j) in holes: continue
            F.append((ix(i, j), ix(i, j + 1), ix(i + 1, j + 1), ix(i + 1, j)))
    # caps (crown under the hair; neck stump inside the neck)
    h = nu // 2
    for row, fl in ((0, True), (nv - 1, False)):
        r = [row * nu + i for i in range(nu)]
        for i in range(h - 1):
            q = (r[i], r[i + 1], r[nu - 2 - i], r[nu - 1 - i])
            F.append(q[::-1] if not fl else q)
    V, mask = np.array(V), np.array(mask)
    used = np.zeros(len(V), bool)
    for q in F: used[list(q)] = True
    remap = np.cumsum(used) - 1
    V, mask = V[used], mask[used]
    F = [tuple(int(remap[i]) for i in q) for q in F]
    uv = head_uv(V, F).reshape(-1, 4, 2)
    uv[[i for i, q in enumerate(F) if (mask[list(q)] == 0).any()]] = .004          # pockets use the dark corner texel
    uv = uv.reshape(-1, 2)
    for l in range(levels):
        Mv, _, _ = subdivide(np.stack([mask, 0 * mask, 0 * mask], 1), F)
        V, F, uv = subdivide(V, F, uv)
        mask = np.clip(Mv[:, 0], 0, 1)
        mm = np.where(mask > .93, 1.0, np.where(mask > .5, mask, 0))
        V = project(f, V, 5, .05, mm)
    return V, F, uv, f


def head_uv(V, F):
    """cylindrical wrap with a seam at the back; inner pockets reuse it (they are plain dark)."""
    uv = []
    for q in F:
        P = V[list(q)]
        a = np.arctan2(P[:, 0], -(P[:, 1] + .045)) / (2 * np.pi) + .5
        if a.max() - a.min() > .5:
            a = np.where(a < .5, a + 1, a) if False else np.where(a > .5, a, a + 1)
        z = np.arctan2(P[:, 2] - 4.665, np.hypot(P[:, 0], P[:, 1] + .045)) / np.radians(168) + .5          # monotonic even under the jaw
        uv += list(np.stack([.02 + .96 * np.clip(a, 0, 1), .02 + .96 * np.clip(z, 0, 1)], 1))
    return np.array(uv)


def cube_sphere(n=3):
    """quad sphere cage."""
    pts, idx, F = [], {}, []
    def vid(p):
        k = tuple(np.round(p, 6))
        if k not in idx: idx[k] = len(pts); pts.append(p)
        return idx[k]
    g = np.tan(np.linspace(-1, 1, n + 1) * np.pi / 4)
    for ax in range(3):
        for sg in (-1, 1):
            for i in range(n):
                for j in range(n):
                    q = []
                    for a, b in ((g[i], g[j]), (g[i + 1], g[j]), (g[i + 1], g[j + 1]), (g[i], g[j + 1])):
                        p = np.zeros(3); p[ax] = sg; p[(ax + 1) % 3] = a; p[(ax + 2) % 3] = b
                        q.append(vid(norm(p)))
                    F.append(tuple(q if sg > 0 else q[::-1]))
    return np.array(pts), F


def ear_mesh(levels=3):
    # local frame : X outward normal, Y back, Z up
    f = Sculpt()
    f.add(Ell((0, 0, .008), (.020, .046, .062)), 0)
    f.add(Ell((0, -.010, -.048), (.017, .024, .026)), .02)
    # helix rim
    t = np.linspace(-2.2, 2.6, 15)
    pts = np.stack([0 * t + .020, .040 * np.sin(t + .3) + .002, .056 * np.cos(t + .3) + .010], 1)
    for a, b in zip(pts[:-1], pts[1:]): f.add(Cone(a, b, .0092), .003)
    f.cut(Ell((.030, -.002, .010), (.026, .028, .040)), .006)
    an = np.linspace(-.9, 1.5, 9); ap = np.stack([0 * an + .012, .020 * np.cos(an) - .002, .030 * np.sin(an) + .010], 1)
    for a, b in zip(ap[:-1], ap[1:]): f.add(Cone(a, b, .0055), .005)              # antihelix
    f.cut(Ell((.018, -.010, .000), (.012, .012, .016)), .006)                      # bowl
    f.add(Ell((.010, -.034, -.006), (.012, .012, .014)), .008)
    V, F = cube_sphere(4)
    V = V * A(.026, .055, .078)
    V, F, uv = sculpt(f, V, F, levels, 0)
    R = frame(A(.16, .10, 1), A(1, -.85, 0))       # rows x(out), y, z
    ax = np.stack([R[0], np.cross(R[2], R[0]), R[2]])
    V = (V * 1.22) @ ax + A(.272, -.050, 4.618)
    return V, F, uv


def eye_mesh():
    """a domed disc cut to the lid outline (a little larger), so the white always fills the opening."""
    V, F = cube_sphere(6)
    V, F, _ = subdivide(V, F, None, 2)
    V = norm(V)
    hf = head_field()
    q = eye_curve(240); c = q.mean(0); d = q - c
    aq = np.arctan2(d[:, 1], d[:, 0]); o = np.argsort(aq); rq = np.hypot(d[:, 0], d[:, 1])[o]; aq = aq[o]
    r = np.hypot(V[:, 0], V[:, 2]); a = np.arctan2(V[:, 2], V[:, 0])
    R = np.interp(a, np.r_[aq - 2 * np.pi, aq, aq + 2 * np.pi], np.tile(rq, 3)) + .013
    X = c[0] + r * R * np.cos(a); Z = c[1] + r * R * np.sin(a)
    P, _ = raycast(hf, np.stack([X, 0 * X - .08, Z], 1), np.tile([0, -1., 0], (len(V), 1)), .6)
    n = hf.grad(P)
    dome = -.0075 + .011 * np.clip(1 - r ** 2, 0, 1) ** .8
    front = np.clip(-V[:, 1], 0, 1)
    W = P + n * (dome - np.where(V[:, 1] > 0, V[:, 1] * .030, 0) - .010 * (1 - np.clip(front * 4, 0, 1)))[:, None]
    uv = [(.5 + (X[i] - c[0]) / EYE_S[0] * .49, .5 + (Z[i] - c[1]) / EYE_S[1] * .49) if V[i][1] < .1 else (.02, .02) for f_ in F for i in f_]
    return W, F, np.clip(np.array(uv), .001, .999)


def teeth_mesh():
    """upper + lower arcs of separate rounded teeth, with gums."""
    parts, gums = [], []
    FF = (head_field(0.), head_field(1.))
    B, FB = cube_sphere(3)
    B, FB, _ = subdivide(B, FB, None, 1)
    B = np.sign(B) * np.abs(norm(B)) ** .5       # squarer
    for zc, hgt, up in ((4.506, .052, 1), (4.443, .050, -1)):
        k = 1.0 if up > 0 else .80
        xs = np.array([.0155, .046, .074, .099, .120]) * k
        for i, x in enumerate(xs):
            for sg in (1, -1):
                w = (.0158, .0150, .0140, .0125, .011)[i] * k
                a = x / .150
                y = max(_front(f, x, zc) for f in FF) + .030
                R = np.array([[np.cos(a), np.sin(a), 0], [-np.sin(a), np.cos(a), 0], [0, 0, 1]])
                q = B * A(w, .013, hgt / 2 * (1.12 if i == 2 else 1.0))
                q[:, 0] *= 1 + .10 * up * -np.sign(-1) * (q[:, 2] / hgt)
                V = q @ R + A(x, y, zc - (.002 if i == 2 else 0) * up)
                V[:, 0] *= sg
                parts.append((V, FB if sg > 0 else [f[::-1] for f in FB], None))
        # gum strip
        t = np.linspace(-1, 1, 25)
        x = t * .124 * k; a = np.abs(x) / .150
        y = np.array([max(_front(f, abs(q), zc) for f in FF) for q in x]) + .034
        C = np.stack([x, y, 0 * x + zc + up * hgt * .52], 1)
        gums.append(tube(C, lambda s: .016 + 0 * s, 8, A(0, 0, 1)))
    out = []
    for V, F, uv in (merge(parts), merge(gums)):
        for f in FF:                                   # never let them reach the skin in either pose
            d = f(V); V = V - f.grad(V) * np.maximum(d + .016, 0)[:, None]
        out.append((V, F, uv))
    return out


def _front(f, x, z):
    return raycast(f, A(x, -.05, z)[None], A(0, -1, 0)[None], .6)[0][0, 1]


def tube(C, rad, n=8, up=(0, 0, 1), cap=True, prof=None):
    """quad tube along curve C. rad(s) radius; prof (n,2) optional unit section."""
    T, N, B = transport(C, up)
    s = np.linspace(0, 1, len(C))
    r = rad(s) if callable(rad) else np.asarray(rad)
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    pr = np.stack([np.cos(a), np.sin(a)], 1) if prof is None else prof
    V = (C[:, None] + r[:, None, None] * (N[:, None] * pr[None, :, :1] + B[:, None] * pr[None, :, 1:])).reshape(-1, 3)
    F = grid_faces(n, len(C), True)
    L = np.linalg.norm(np.diff(C, axis=0), axis=1).sum()
    uv = grid_uv(n, len(C), True, (0, 0, 1, 1))
    if cap:
        h = n // 2
        for row, fl in ((0, True), (len(C) - 1, False)):
            for i in range(h - 1):
                q = (row * n + i, row * n + i + 1, row * n + n - 2 - i, row * n + n - 1 - i)
                F.append(q[::-1] if fl else q)
        uv = np.concatenate([uv, np.full(((h - 1) * 8, 2), .5)])
    return V, F, uv


# ------------------------------------------------------------------ HAIR
def hair_mass():
    """the smooth combed volume every lock rides on before it breaks away into a point."""
    m = Sculpt()
    m.add(Ell((0, -.010, 4.872), (.288, .336, .268)), 0)
    m.add(Ell((0, .070, 4.735), (.262, .248, .190)), .08)
    return m


MASS = hair_mass()


def lock(root, tip, bulge, w, t, seed=0, n=28, top=30, bot=6):
    """one sculpted clump: keeled section, carved strand grooves converging on a sharp tip."""
    r = np.random.RandomState(seed)
    root, tip, bulge = A(*root), A(*tip), A(*bulge)
    mid = root * .52 + tip * .48 + bulge
    C = spline(np.array([root, (root + mid) / 2 + bulge * .28, mid, (mid + tip) / 2 + bulge * .10, tip]), n)
    s = np.linspace(0, 1, n)
    d = tip - root; L = np.linalg.norm(d); hk = A(0, -.25, 1); hk = hk - d * (hk @ d) / L ** 2                # the tip hooks upward
    C = C + hk * (L * .13 * (s ** 2.6 - s))[:, None] * np.clip(s * 4, 0, 1)[:, None]
    for _ in range(3):                                                        # ride over the hair mass
        dd = MASS(C); g = MASS.grad(C)
        C = C + g * np.maximum(.010 - .016 * np.clip(1 - s * 6, 0, 1) - dd, 0)[:, None]
    C[1:-1] = C[1:-1] * .5 + (C[:-2] + C[2:]) * .25
    T = tangents(C); g = MASS.grad(C); N = norm(g - T * (g * T).sum(1, keepdims=True)); B = np.cross(T, N)
    W = w * np.interp(s, [0, .12, .30, .55, .78, .92, 1], [1.0, 1.05, 1.0, .74, .41, .17, .005])
    H = t * np.interp(s, [0, .12, .30, .55, .78, .92, 1], [.30, .62, .90, .90, .58, .26, .006])
    a = np.r_[np.linspace(0, np.pi, top, endpoint=False), np.linspace(np.pi, 2 * np.pi, bot, endpoint=False)]
    m = top + bot
    x, y = np.cos(a), np.sin(a)
    # strand grooves : random centre, width, depth ; they wander a little along the clump
    gn = 9; gc = np.linspace(-.82, .82, gn) + r.uniform(-.06, .06, gn); gw = r.uniform(.035, .070, gn); gd = r.uniform(.08, .30, gn); gp = r.rand(gn) * 6
    tw = (r.rand() - .5) * .6
    V = []
    for i in range(n):
        up = np.clip(y, 0, 1)
        g = np.ones(m)
        fade = np.clip(s[i] * 6, .25, 1) * np.clip((1 - s[i]) * 5, 0, 1)
        for c, wd, dp, ph in zip(gc, gw, gd, gp): g -= dp * fade * np.exp(-((x - c - .05 * np.sin(s[i] * 5 + ph)) / wd) ** 2) * (up > .05)
        yy = np.where(y > 0, y * (1 - .30 * np.abs(x) ** 1.5) * g, y * .55)
        an = tw * s[i]
        X = x * np.cos(an) * W[i] - yy * np.sin(an) * H[i] * .3; Y = yy * H[i] + x * np.sin(an) * W[i]
        V.append(C[i] + B[i] * X[:, None] + N[i] * Y[:, None])
    V = np.concatenate(V)
    F = grid_faces(m, n, True)
    u0 = r.rand() * .8
    uv = grid_uv(m, n, True, (u0, 0, u0 + .2, 1))
    for row, fl in ((0, True), (n - 1, False)):
        for i in range(m // 2 - 1):
            q = (row * m + i, row * m + i + 1, row * m + m - 2 - i, row * m + m - 1 - i); F.append(q[::-1] if fl else q)
    return V, F, np.concatenate([uv, np.full(((m // 2 - 1) * 8, 2), .5)])


def clump(root, tip, bulge, w, t, seed=0, kids=2):
    """a main lock with thinner locks peeling away from it, so tips fork like brushed hair."""
    r = np.random.RandomState(900 + seed)
    root, tip, bulge = A(*root), A(*tip), A(*bulge)
    out = [lock(root, tip, bulge, w, t, seed)]
    d = norm(tip - root); L = np.linalg.norm(tip - root)
    nn = norm(root - A(0, -.03, 4.74)); sd = norm(np.cross(d, nn))
    for k in range(kids):
        q = (1 if k % 2 else -1) * (1 if seed % 2 else -1)
        off = sd * q * w * r.uniform(.42, .70)
        tp = root + (tip - root) * r.uniform(.70, .92) + sd * q * L * r.uniform(.07, .17) + nn * L * r.uniform(-.02, .07)
        out.append(lock(root + off + d * L * r.uniform(.0, .10), tp, bulge * .95 + sd * q * L * .035 + nn * t * r.uniform(.15, .40), w * r.uniform(.38, .55), t * r.uniform(.50, .70), 5000 + seed * 7 + k, n=22, top=18, bot=4))
    return out


def hair_mesh():
    parts = []
    hf = head_field()
    skull = lambda lon, el, out=0: _skull(hf, lon, el, out)
    # ---- hand-placed silhouette clumps  (root, tip, bulge, width, thick)
    K = [
        # crown front, sweeping up and back from the widow's peak
        ((-.050, -.326, 4.858), (-.005, -.060, 5.280), (-.045, -.085, .045), 0.102, 0.043),
        ((.050, -.326, 4.858), (.200, .030, 5.280), (.000, -.095, .075), 0.106, 0.043),
        ((-.128, -.300, 4.880), (-.222, -.110, 5.200), (-.035, -.075, .040), 0.095, 0.040),
        ((.130, -.300, 4.880), (.345, .060, 5.145), (.020, -.085, .070), 0.099, 0.040),
        ((.000, -.300, 4.905), (.090, .110, 5.215), (.0, -.060, .110), 0.092, 0.040),
        ((-.190, -.250, 4.870), (-.368, -.03, 5.050), (-.050, -.050, .045), 0.087, 0.037),
        ((.195, -.250, 4.870), (.392, .05, 5.040), (.040, -.060, .055), 0.087, 0.037),
        # temples / sides
        ((-.232, -.200, 4.815), (-.405, .00, 4.945), (-0.020, -.030, .030), 0.076, 0.033),
        ((.236, -.200, 4.815), (.432, .02, 4.965), (0.018, -.030, .025), 0.076, 0.033),
        ((-.250, -.165, 4.760), (-.402, .02, 4.830), (-0.018, -.020, .015), 0.069, 0.030),
        ((.254, -.165, 4.760), (.424, .01, 4.818), (0.016, -.020, .012), 0.069, 0.030),
        ((-.258, -.125, 4.722), (-.368, .02, 4.716), (-0.013, -.010, .010), 0.058, 0.026),
        ((.262, -.125, 4.722), (.388, .02, 4.708), (0.013, -.010, .010), 0.058, 0.026),
        ((-.262, -.140, 4.735), (-.268, -.100, 4.630), (-0.005, -.012, .0), 0.026, 0.018),   # sideburns
        ((.262, -.140, 4.735), (.268, -.100, 4.630), (0.005, -.012, .0), 0.026, 0.018),
        # middle of the hairline, closing the widow's peak
        ((.004, -.334, 4.856), (.085, -.050, 5.235), (-.020, -.060, .050), .092, .036),
        ((-.092, -.318, 4.884), (-.105, -.080, 5.225), (-.030, -.060, .050), .080, .034),
        ((.092, -.318, 4.884), (.265, .000, 5.200), (.010, -.070, .060), .080, .034),
        # behind the ears
        ((-.215, .11, 4.68), (-.290, .235, 4.635), (-.020, .010, .0), .050, .035),
        ((.215, .11, 4.68), (.295, .235, 4.630), (.020, .010, .0), .050, .035),
    ]
    for i, k in enumerate(K): parts += clump(*k, seed=i, kids=1 if k[3] > .04 else 0)
    # fine combed strands riding over the joins between neighbouring clumps
    r = np.random.RandomState(12)
    Q = sorted([k for k in K[:13]], key=lambda k: np.arctan2(k[0][0], .10 + k[0][2] - 4.70))
    for i, (p, q) in enumerate(zip(Q[:-1], Q[1:])):
        for m in range(3):
            u = (m + .5) / 3 + r.uniform(-.10, .10); g = r.uniform(.62, .92)
            a, b, c = (np.array(p[e]) * (1 - u) + np.array(q[e]) * u for e in (0, 1, 2)); nn = norm(a - A(0, -.03, 4.74))
            parts.append(lock(a + nn * .004, a + (b - a) * g + nn * .035, c * g + nn * .016, r.uniform(.026, .042), r.uniform(.014, .021), seed=700 + 5 * i + m, n=24, top=12, bot=4))
    # ---- layered rows covering crown and back; tips read as a stepped fan like the sheet
    rows = [(74, 5, .28, .100, (0, .85, .55)), (56, 6, .31, .104, (0, .75, .65)), (38, 6, .31, .104, (0, .66, .72)), (20, 7, .29, .100, (0, .62, .70)), (5, 7, .25, .094, (0, .62, .55)), (-8, 7, .20, .084, (0, .66, .25)), (-19, 7, .165, .076, (0, .55, -.25)), (-29, 7, .13, .066, (0, .35, -.80)), (-37, 7, .10, .056, (0, .22, -1.0))]
    r = np.random.RandomState(4)
    for ri, (el, n, L, w, d) in enumerate(rows):
        span = {74: 80, 56: 78, 38: 74, 20: 70, 5: 62, -8: 58, -19: 54, -29: 50, -37: 46}[el]             # leaves the ears clear
        for i in range(n):
            lon = 180 + (i - (n - 1) / 2) * (2 * span / (n - 1)) * (1 if el < 70 else 1.3) + (r.rand() - .5) * 8 + (ri % 2) * 7
            root = _skull(MASS, lon, el + (r.rand() - .5) * 5, -.006)
            nn = norm(root - A(0, -.04, 4.76))
            dirn = norm(A(*d) + nn * A(.42, .35, .20) + A((r.rand() - .5) * .22, 0, (r.rand() - .5) * .18))
            l = L * (.88 + .28 * r.rand())
            tip = root + dirn * l
            parts += clump(root, tip, nn * l * .13 + A(0, 0, .03 * l), w * (.9 + .2 * r.rand()), w * .40, seed=100 + 20 * ri + i, kids=1)
    # ---- scalp cap that closes every gap, trimmed to the hairline
    nu, nv = 128, 30
    th = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    tt = np.abs((th + np.pi) % (2 * np.pi) - np.pi)
    deg = np.degrees(tt)
    zh = np.interp(deg, [0, 8, 22, 36, 48, 60, 74, 84, 96, 112, 140, 180], [4.848, 4.868, 4.900, 4.890, 4.845, 4.765, 4.70, 4.665, 4.70, 4.655, 4.61, 4.60])
    P0, _ = raycast(hf, np.stack([0 * th, 0 * th - .045, zh], 1), np.stack([np.sin(th), -np.cos(th), 0 * th], 1), .7)
    V = []
    c = A(0, -.045, 4.70)
    for j in range(nv):
        t = j / (nv - 1) * .94
        d0 = norm(P0 - c)
        d = norm(d0 * (1 - t) + A(0, 0, 1) * t * 1.05)
        Q, _ = raycast(hf, np.tile(c, (nu, 1)), d, .7)
        M_, ok_ = raycast(MASS, np.tile(c, (nu, 1)), d, .7); g_ = np.where(ok_, np.maximum(((M_ - c) * d).sum(1) - ((Q - c) * d).sum(1), .012), .012)
        V.append(Q + d * (.004 + g_ * np.sin(min(1, j / 5) * np.pi / 2))[:, None])
    V = np.concatenate(V)
    F = grid_faces(nu, nv, True)
    uv = grid_uv(nu, nv, True, (0, 0, 4, 1))
    r0 = [(nv - 1) * nu + i for i in range(nu)]
    for i in range(nu // 2 - 1): F.append((r0[i], r0[i + 1], r0[nu - 2 - i], r0[nu - 1 - i]))
    parts.append((V, F, np.concatenate([uv, np.full(((nu // 2 - 1) * 4, 2), .5)])))
    return merge(parts)


def _skull(f, lon, el, out):
    a, e = np.radians(lon), np.radians(el)
    d = A(np.sin(a) * np.cos(e), -np.cos(a) * np.cos(e), np.sin(e))
    c = A(0, -.045, 4.75)
    P, _ = raycast(f, c[None], d[None], .7)
    return P[0] + d * out
