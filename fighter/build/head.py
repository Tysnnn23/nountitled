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
    f.add(Ell((0, -.055, 4.80), (.264, .302, .285)), 0)
    f.add(Ell((0, -.112, 4.675), (.234, .260, .235)), .06)
    f.add(Cone((.156, -.040, 4.560 - j * .3), (.066, -.222, 4.446 - j), .056, .054), .070)       # jaw line
    f.add(Ell((0, -.262, 4.440 - j), (.076, .082, .060)), .060)                                   # chin
    f.add(Ell((0, -.235, 4.52), (.145, .112, .085)), .06)                                        # muzzle
    f.add(Ell((.142, -.212, 4.590), (.078, .084, .062)), .07)                                     # cheek
    f.add(Cone((.0, -.330, 4.706), (.19, -.250, 4.764), .030, .028), .085)                      # brow plane
    f.add(Ell((0, -.262, 4.825), (.185, .098, .125)), .08)                                       # forehead, one smooth dome
    f.cut(Ell((.116, -.385, EYE_Z), (.074, .056, .050)), .045)                                   # sockets
    f.cut(Ell((0, -.110, 4.318 - j), (.150, .170, .058)), .030)                                   # flat underside behind the chin
    # nose : straight narrow bridge, small sharp upturned tip, flat underside
    f.add(Cone((0, -.330, 4.694), (0, -.388, 4.588), .017, .018), .030)
    f.add(Cone((0, -.384, 4.584), (0, -.409, 4.572), .0190, .0125), .016)
    f.add(Ell((.0165, -.374, 4.566), (.0155, .024, .0135)), .016)
    f.cut(Ell((0, -.400, 4.5290), (.075, .075, .0215)), .010)
    # scowl: two folds rising from the inner corners, a pinch at the root of the nose
    for a, b, w in (((.020, -.386, 4.682), (.070, -.392, 4.790), .0040),):
        f.cut(Cone(a, b, w, w * .3), .018)
    f.add(Ell((.042, -.352, 4.706), (.018, .016, .030), frame(A(.45, 0, 1), A(1, 0, 0))), .030)
    # lower lid pad and the fold under it
    t = np.linspace(-.9, .9, 7)
    pad = np.stack([.118 + .056 * t, -.292 + .050 * (.5 + .5 * t) ** 1.6, 4.578 + .012 * t ** 2], 1)
    f.add(Wire(pad, [.004, .008, .009, .009, .009, .008, .004]), .016)
    if snarl:
        f.add(Ell((.112, -.290, 4.588), (.050, .055, .032)), .035)                                 # cheek pushed up
        q = mouth_ring(1); q = np.r_[q, q[:1]]; q = q[q[:, 0] > -.03]; c0 = A(0, 4.4775); q = c0 + (q - c0) * A(1.03, 1.12)
        Y = raycast(f, np.stack([q[:, 0], 0 * q[:, 0] - .10, q[:, 1]], 1), np.tile([0, -1., 0], (len(q), 1)), .6)[0][:, 1]
        k = np.argsort(np.arctan2(q[:, 1] - 4.4775, q[:, 0])); f.add(Wire(np.stack([q[k, 0], Y[k] + .0035, q[k, 1]], 1), .0078), .016)     # tensed lips, laid on the skin
        f.cut(Wire([(.040, -.386, 4.578), (.082, -.366, 4.556), (.126, -.338, 4.516), (.146, -.312, 4.462)], [.004, .0075, .0075, .003]), .022)      # nasolabial fold
        f.cut(Cone((.018, -.408, 4.628), (.044, -.380, 4.646), .0055, .003), .014)                 # wrinkled nose
        f.cut(Cone((0, -.366, 4.396), (.050, -.350, 4.402), .008, .004), .022)                     # chin fold
    else:
        f.add(Ell((0, -.330, 4.522), (.070, .026, .012)), .022)                                   # upper lip
        f.add(Ell((0, -.330, 4.484), (.060, .028, .0125)), .014)                                  # lower lip
        f.cut(Ell((0, -.366, 4.457), (.058, .022, .0085)), .024)                                  # hollow under it
        f.cut(Cone((.100, -.345, 4.474), (.116, -.325, 4.452), .0050, .0030), .018)               # corner tuck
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


# eye opening, character's left eye, going round from the inner corner over the top: flat slanted lid, full round below
EYE = [(.050, 4.634), (.080, 4.650), (.112, 4.6675), (.146, 4.686), (.1665, 4.694), (.1765, 4.672), (.1765, 4.645), (.165, 4.618), (.143, 4.602), (.116, 4.597), (.088, 4.603), (.065, 4.617)]
# outer edge of the dark contour: thin under the eye, drawn out to a point at the outer corner
RIM = [(.033, 4.6355), (.056, 4.6435), (.084, 4.6560), (.116, 4.6733), (.150, 4.6930), (.1890, 4.7150), (.1862, 4.688), (.1845, 4.655), (.1750, 4.620), (.152, 4.5978), (.117, 4.5903), (.085, 4.5963), (.059, 4.6115), (.045, 4.6250)]
EYE_S = (.100, .080)          # half size of the eyeball disc
PUPIL = (.110, 4.650)


def eye_curve(n=200):
    return closed(EYE, n)


def mouth_z(x):
    """height of the closed lip line: level in the middle, dropping towards the corners."""
    return 4.506 - .037 * np.minimum(np.abs(x) / .104, 1.12) ** 2.5


def mouth_ring(snarl):
    """22 opening points matched to the 8x3-cell block (9 top, 2 side, 9 bottom, 2 side), top-left first."""
    x = np.linspace(-1, 1, 9)
    if snarl:                                                                  # square bared-teeth mouth, corners dragged down and out
        up = np.stack([x * .104, 4.534 - .003 * np.exp(-(x / .16) ** 2) - .010 * np.abs(x) ** 3], 1)
        lo = np.stack([x * .092, 4.421 + .010 * np.abs(x) ** 3], 1)
        side = [(.1190, 4.497), (.1165, 4.453)]
    else:
        g = .0016
        up = np.stack([x * .088, mouth_z(x * .088) + g], 1); lo = np.stack([x * .088, mouth_z(x * .088) - g], 1)
        side = [(.0965, float(mouth_z(.0965)) + .0008), (.0962, float(mouth_z(.0962)) - .0010)]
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
    bm = block(-4, 4, 12, 15)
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
    t = np.linspace(-2.2, 2.6, 34)
    pts = np.stack([0 * t + .020, .040 * np.sin(t + .3) + .002, .056 * np.cos(t + .3) + .010], 1)
    f.add(Wire(pts, np.interp(t, [-2.2, -1.2, 1.6, 2.6], [.006, .0098, .0098, .0075])), .007)
    f.cut(Ell((.030, -.002, .010), (.026, .028, .040)), .006)
    an = np.linspace(-.9, 1.5, 18); ap = np.stack([0 * an + .012, .020 * np.cos(an) - .002, .030 * np.sin(an) + .010], 1)
    f.add(Wire(ap, .0062), .008)              # antihelix
    f.cut(Ell((.018, -.010, .000), (.012, .012, .016)), .006)                      # bowl
    f.add(Ell((.010, -.034, -.006), (.012, .012, .014)), .008)
    V, F = cube_sphere(4)
    V = V * A(.026, .055, .078)
    V, F, uv = sculpt(f, V, F, levels, 0)
    Q = np.array(F); e = np.concatenate([Q[:, [k, (k + 1) % 4]] for k in range(4)]); e = np.concatenate([e, e[:, ::-1]]); cnt = np.bincount(e[:, 0], minlength=len(V))[:, None]
    for _ in range(6):                                                     # iron out the folds left by the thin rim
        m = np.stack([np.bincount(e[:, 0], V[e[:, 1], i], len(V)) for i in range(3)], 1) / cnt; V = V * .45 + m * .55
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
    for zc, hgt, up in ((4.5095, .062, 1), (4.4485, .060, -1)):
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


def lock(root, tip, bulge, w, t, seed=0, n=28, top=30, bot=6, start=None, gn=9):
    """one sculpted clump: keeled section, carved strand grooves converging on a sharp tip."""
    r = np.random.RandomState(seed)
    root, tip, bulge = A(*root), A(*tip), A(*bulge)
    mid = root * .52 + tip * .48 + bulge
    C = spline(np.array([root, (root + mid) / 2 + bulge * .28, mid, (mid + tip) / 2 + bulge * .10, tip]), n)
    s = np.linspace(0, 1, n)
    d = tip - root; L = np.linalg.norm(d); hk = A(0, -.25, 1); hk = hk - d * (hk @ d) / L ** 2                # the tip hooks upward
    C = C + hk * (L * .13 * (s ** 2.6 - s))[:, None] * np.clip(s * 4, 0, 1)[:, None]
    ramp = np.ones(n) if start != "skin" else np.clip(s / .38, 0, 1) ** 1.2          # hairline locks leave the skin gradually
    for _ in range(3):                                                        # ride over the hair mass
        dd = MASS(C); g = MASS.grad(C)
        C = C + g * np.maximum(.010 - .016 * np.clip(1 - s * 6, 0, 1) - dd, 0)[:, None] * ramp[:, None]
    C[1:-1] = C[1:-1] * .5 + (C[:-2] + C[2:]) * .25
    T = tangents(C); g = MASS.grad(C); N = norm(g - T * (g * T).sum(1, keepdims=True)); B = np.cross(T, N)
    W = w * np.interp(s, [0, .12, .30, .55, .78, .92, 1], [1.0, 1.05, 1.0, .74, .41, .17, .005])
    H = t * np.interp(s, [0, .12, .30, .55, .78, .92, 1], [.30, .62, .90, .90, .58, .26, .006])
    if start: k = np.interp(s, [0, .10, .24, .40], [.22, .55, .88, 1.0] if start == "strand" else [.55, .80, .96, 1.0]); W = W * k; H = H * np.interp(s, [0, .12, .35], [.10, .55, 1.0])        # strands and side locks grow out of a point, never a blunt end
    a = np.r_[np.linspace(0, np.pi, top, endpoint=False), np.linspace(np.pi, 2 * np.pi, bot, endpoint=False)]
    m = top + bot
    x, y = np.cos(a), np.sin(a)
    # strand grooves : random centre, width, depth ; they wander a little along the clump
    gc = np.linspace(-.84, .84, gn) + r.uniform(-.06, .06, gn) * 9 / gn; gw = r.uniform(.035, .070, gn) * (9 / gn) ** .6; gd = r.uniform(.08, .30, gn); gp = r.rand(gn) * 6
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


def clump(root, tip, bulge, w, t, seed=0, kids=2, start=None):
    """a main lock with thinner locks peeling away from it, so tips fork like brushed hair."""
    r = np.random.RandomState(900 + seed)
    root, tip, bulge = A(*root), A(*tip), A(*bulge)
    out = [lock(root, tip, bulge, w, t, seed, start=start)]
    d = norm(tip - root); L = np.linalg.norm(tip - root)
    nn = norm(root - A(0, -.03, 4.74)); sd = norm(np.cross(d, nn))
    for k in range(kids):
        q = (1 if k % 2 else -1) * (1 if seed % 2 else -1)
        off = sd * q * w * r.uniform(.42, .70)
        tp = root + (tip - root) * r.uniform(.70, .92) + sd * q * L * r.uniform(.07, .17) + nn * L * r.uniform(-.02, .07)
        out.append(lock(root + off + d * L * r.uniform(.0, .10), tp, bulge * .95 + sd * q * L * .035 + nn * t * r.uniform(.15, .40), w * r.uniform(.38, .55), t * r.uniform(.50, .70), 5000 + seed * 7 + k, n=22, top=18, bot=4, start="strand"))
    return out


def hair_line(deg):
    """height of the hairline by angle from the front: widow's peak, high temples, sideburns."""
    return np.interp(deg, [0, 8, 22, 36, 48, 60, 74, 84, 96, 112, 140, 180], [4.848, 4.868, 4.900, 4.890, 4.845, 4.765, 4.70, 4.665, 4.70, 4.655, 4.61, 4.60])


def hair_mesh():
    parts = []
    hf = head_field()
    skull = lambda lon, el, out=0: _skull(hf, lon, el, out)
    # ---- hand-placed silhouette clumps  (root, tip, bulge, width, thick)
    # (angle round the hairline, height above it, tip, half width): every tip is measured on the front and side views
    fan = [
        (-6, 0, (-.005, -.120, 5.278), .080), (10, 0, (.195, -.070, 5.266), .080), (-22, 0, (-.216, -.170, 5.192), .078), (27, 0, (.342, -.030, 5.138), .078), (-38, 0, (-.357, -.110, 5.046), .072), (43, 0, (.370, -.030, 5.012), .070),
        (-53, 0, (-.388, -.050, 4.930), .062), (57, 0, (.424, .000, 4.955), .062), (-66, 0, (-.398, .000, 4.834), .055), (69, 0, (.413, .000, 4.808), .055), (-77, 0, (-.356, .010, 4.747), .046), (78, 0, (.377, .020, 4.706), .046),
        (-14, .055, (-.115, -.020, 5.232), .078), (2, .050, (.095, .020, 5.262), .078), (18, .055, (.275, .040, 5.205), .078), (-31, .055, (-.298, -.040, 5.120), .074), (35, .055, (.372, .050, 5.078), .074), (-46, .055, (-.372, .000, 4.990), .066), (51, .055, (.402, .060, 4.975), .066)]
    for i, (dg, up, tip, w) in enumerate(fan):
        a = np.radians(dg); z = hair_line(abs(dg)) + .010 + up; side = min(1, abs(dg) / 70)
        root = raycast(hf if not up else MASS, A(0, -.045, z)[None], A(np.sin(a), -np.cos(a), 0)[None], .7)[0][0]
        out = norm(A(np.sin(a), -np.cos(a), .35))
        parts.append(lock(root, tip, out * (.075 - .045 * side) + A(0, 0, .035 * (1 - side)), w, w * .36, seed=40 + i, n=34, top=44, bot=6, start="skin" if not up else None, gn=13))
        if abs(dg) > 30 and not up:                                            # the sides fork, the centre stays one clean sweep
            q = np.sign(dg); parts.append(lock(root + A(.012 * q, .02, .012), A(*tip) * .80 + root * .20 + A(.012 * q, -.045, -.050), out * .035, w * .52, w * .24, seed=80 + i, n=26, top=22, bot=4, start="strand"))
    for i, k in enumerate((
        ((-.262, -.140, 4.735), (-.268, -.100, 4.630), (-0.005, -.012, .0), 0.026, 0.018), ((.262, -.140, 4.735), (.268, -.100, 4.630), (0.005, -.012, .0), 0.026, 0.018),       # sideburns
        ((-.215, .11, 4.68), (-.290, .235, 4.635), (-.020, .010, .0), .050, .035), ((.215, .11, 4.68), (.295, .235, 4.630), (.020, .010, .0), .050, .035))):                       # behind the ears
        parts += clump(*k, seed=13 + i, kids=1 if k[3] > .04 else 0)
    # ---- hairline: narrow locks rooted on the forehead itself, fanning up and back from the widow's peak
    r = np.random.RandomState(31)
    for row, (cnt, span, ww) in enumerate(((33, 80, .040), (30, 76, .046))):
        for i in range(cnt):
            dg = -span + 2 * span * (i + .5 * row + .1 * r.uniform(-1, 1)) / (cnt - 1); an = np.radians(dg)
            z = hair_line(abs(dg)) + .002 + .022 * row
            root = raycast(hf, A(0, -.045, z)[None], A(np.sin(an), -np.cos(an), 0)[None], .7)[0][0]
            k = min(1, abs(dg) / 60)
            d = norm(A(np.sin(an) * (.30 + .55 * k), .50 + .55 * k, 1.0 - .62 * k) + A(r.uniform(-.08, .08), 0, r.uniform(-.06, .06)))
            L = (.150 - .03 * k) * r.uniform(.85, 1.2); nn = norm(root - A(0, -.04, 4.72))
            parts.append(lock(root - nn * .006, root + d * L + nn * (.004 + .012 * k), nn * .012, ww * r.uniform(.85, 1.15), ww * .42, seed=1500 + 60 * row + i, n=26, top=16, bot=4, start="skin"))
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
    zh = hair_line(deg) + .012 * (deg < 78)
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
