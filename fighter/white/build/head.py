"""Head: one quad grid with concentric loops round both eyes and the mouth. Every facial state is
built on the same topology, so each one becomes a blendshape. Teeth, tongue, lid lines and the
mouth line are rebuilt per state the same way."""
from kit import *

C0 = -.12                       # vertical axis of the head
EYE_C = (.128, 4.190)


def head_field(jaw=0.0):
    """young round face: U-shaped jaw, short chin right under the grin, small pointed nose."""
    f = Sculpt(mirror=True)
    f.add(Ell((0, -.065, 4.350), (.262, .310, .270)), 0)                                     # cranium
    f.add(Ell((0, -.180, 4.165), (.237, .222, .190)), .07)                                   # mid face
    f.add(Ell((0, -.220, 4.044 - jaw * .5), (.194, .192, .150 + jaw * .5)), .04)             # lower face, a plain U from the front
    f.add(Cone((.158, -.090, 4.075 - jaw * .4), (.080, -.270, 3.966 - jaw * .9), .038, .036), .050)  # jaw seen from the side
    f.add(Ell((0, -.348, 3.934 - jaw), (.058, .058, .046)), .050)                                 # chin
    f.add(Ell((0, -.292, 4.040 - jaw * .5), (.166, .134, .098 + jaw * .4)), .05)                 # muzzle
    f.add(Ell((.150, -.282, 4.112), (.078, .084, .055)), .05)                                    # cheek
    f.add(Cone((0, -.384, 4.262), (.190, -.318, 4.285), .030, .030), .075)                   # brow ridge
    f.add(Ell((0, -.282, 4.350), (.205, .115, .135)), .07)                                   # forehead
    f.cut(Ell((.132, -.455, 4.190), (.085, .070, .068)), .040)                               # sockets
    f.add(Cone((0, -.030, 3.60), (0, -.070, 4.05), .105, .105), .060)                       # neck stump (sits inside the body's neck)
    f.add(Cone((0, -.392, 4.196), (0, -.470, 4.124), .012, .011), .026)
    f.add(Ell((0, -.492, 4.116), (.014, .028, .011)), .013)
    f.add(Ell((.018, -.434, 4.114), (.013, .021, .012)), .014)
    return f


# ------------------------------------------------------------------ eye openings (character's left eye)
# 12 control points: inner corner, over the top to the outer corner, back underneath
def _eye(cx, cz, rx, rz, a=None, b=None, soft=.012, n=36):
    """near-circular opening whose top is sliced by the straight line a-b (the glare of the lid)."""
    th = np.linspace(np.pi, -np.pi, n, endpoint=False)                       # inner corner, over the top, outer, back
    x, z = cx + rx * np.cos(th), cz + rz * np.sin(th)
    if a is not None:
        cut = a[1] + (b[1] - a[1]) * (x - a[0]) / (b[0] - a[0])
        z = np.where(np.sin(th) > -.2, smin(z, cut, soft), z)
    return list(zip(x, z))


EYES = dict(
    base=_eye(.130, 4.189, .0700, .0640, (.062, 4.208), (.196, 4.268)),
    wide=_eye(.130, 4.198, .0730, .0730),
    focused=_eye(.130, 4.186, .0695, .0600, (.062, 4.184), (.196, 4.250)),
    squint=_eye(.130, 4.182, .0690, .0420, (.062, 4.190), (.196, 4.222)),
)
_arc = lambda x, d: (x, 4.160 + .046 * np.sin(np.pi * np.clip((x - .060) / .138, 0, 1)) ** .9 + d)
_t = np.linspace(0, 1, 19)
EYES["closed"] = [_arc(.060 + .138 * t, .0026 * np.sin(np.pi * t) + .0006) for t in _t[:-1]] + [_arc(.060 + .138 * t, -.0026 * np.sin(np.pi * t) - .0006) for t in _t[:0:-1]]


def closed(pts, n):
    """resample a closed 2-D polyline (Catmull) to n points starting at pts[0]."""
    from scipy.interpolate import CubicSpline
    P = np.array(list(pts) * 3, float)
    m = len(pts)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1) ** .5)]
    Cu = CubicSpline(s, P)(np.linspace(s[m], s[2 * m], 40 * n + 1))
    a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(Cu, axis=0), axis=1))]
    u = np.linspace(0, a[-1], n + 1)[:-1]
    return np.stack([np.interp(u, a, Cu[:, i]) for i in range(2)], 1)


# ------------------------------------------------------------------ mouth shapes
class Mouth:
    """upper(t), lower(t), split(t) for t in [-1, 1]; x = cx + t*w."""

    def __init__(s, w, uc, ue, lc, le, sp, jaw=0.0, corner=None, skew=0.0, pu=2.2, pl=2.4, teeth=(1.0, 1.0), cx=0.0, round_=0.0):
        s.w, s.uc, s.ue, s.lc, s.le, s.sp, s.jaw, s.skew, s.pu, s.pl, s.teeth, s.cx, s.round = w, uc, ue, lc, le, sp, jaw, skew, pu, pl, teeth, cx, round_

    def x(s, t):
        return s.cx + np.asarray(t, float) * s.w

    def corner(s, t):
        return s.ue + s.skew * np.sign(t)

    def upper(s, t):
        t = np.asarray(t, float)
        a = np.abs(t)
        z = s.uc + (s.ue + s.skew * t - s.uc) * a ** s.pu
        if s.round:                                                                     # open O
            z = s.ue + (s.uc - s.ue) * np.clip(1 - a ** 2, 0, 1) ** .5
        return z

    def lower(s, t):
        t = np.asarray(t, float)
        a = np.abs(t)
        z = s.lc + (s.ue + s.skew * t - s.lc) * a ** s.pl
        if s.round:
            z = s.ue - (s.ue - s.lc) * np.clip(1 - a ** 2, 0, 1) ** .5
        return z

    def split(s, t):
        return np.clip(s.sp + (s.ue - s.sp) * np.abs(t) ** 2.4 + s.skew * np.asarray(t, float) * .8, s.lower(t), s.upper(t))


MOUTHS = dict(
    grin=Mouth(.200, uc=4.074, ue=4.097, lc=3.946, le=0, sp=4.012, pu=2.6, pl=3.0),
    laugh=Mouth(.196, uc=4.080, ue=4.098, lc=3.868, le=0, sp=3.960, jaw=.070, pu=2.0, pl=2.2, teeth=(.052, .038)),
    o=Mouth(.100, uc=4.064, ue=3.990, lc=3.892, le=0, sp=3.980, jaw=.060, round_=1.0, teeth=(.034, .012)),
    snarl=Mouth(.176, uc=4.066, ue=4.046, lc=3.952, le=0, sp=4.008, pu=5.0, pl=5.0),
    smirk=Mouth(.180, uc=4.050, ue=4.070, lc=3.975, le=0, sp=4.016, skew=.030, cx=.022, pu=2.2, pl=2.4),
)


def jaw_warp(V, jaw):
    V = V.copy()
    w = smooth(4.050, 3.945, V[:, 2]) * smooth(.06, -.22, V[:, 1]) * smooth(3.74, 3.86, V[:, 2])
    V[:, 2] -= jaw * w
    return V


# ------------------------------------------------------------------ head grid
CX = [0, .022, .046, .076, .108, .142, .176, .206, .230]
ROWS = [(4.39, 80), (4.39, 66), (4.39, 50), (4.39, 34), (4.40, 18), (4.40, 6),
        (4.405, 0), (4.350, 0), (4.297, 0), (4.258, 0), (4.224, 0), (4.190, 0), (4.156, 0), (4.121, 0),
        (4.108, 0), (4.075, 0), (4.046, 0), (4.017, 0), (3.987, 0), (3.956, 0), (3.922, 0),
        (3.905, -12), (3.945, -36), (3.965, -60)]
EYE_BLOCK = (2, 8, 8, 13)       # i0, i1, j0, j1
MOUTH_BLOCK = (-8, 8, 14, 20)


def _grid():
    tt = np.linspace(0, 1.45, 240)                                        # angle that really lands on each wanted x
    hit, _ = raycast(head_field(), np.tile([0, C0, 4.15], (240, 1)), np.stack([np.sin(tt), -np.cos(tt), 0 * tt], 1), .75)
    th = np.interp(CX, np.maximum.accumulate(hit[:, 0]) + 1e-9 * np.arange(240), tt)
    th = np.r_[th, np.linspace(th[-1], np.pi, 13)[1:]]
    th = np.r_[th, -th[1:-1][::-1]]
    nu, nv = len(th), len(ROWS)
    O, D = [], []
    for z, el in ROWS:
        e = np.radians(el)
        O.append(np.stack([0 * th, 0 * th + C0, 0 * th + z], 1))
        D.append(np.stack([np.sin(th) * np.cos(e), -np.cos(th) * np.cos(e), 0 * th + np.sin(e)], 1))
    return nu, nv, np.concatenate(O), np.concatenate(D)


def front(f, x, z):
    """surface point hit looking straight from the front at (x, z)."""
    x, z = np.broadcast_arrays(np.asarray(x, float), np.asarray(z, float))
    O = np.stack([x.ravel(), np.full(x.size, -.10), z.ravel()], 1)
    return raycast(f, O, np.tile([0, -1., 0], (x.size, 1)), .6, n=160)[0]


def _head(mouth="grin", eyes=("base", "base")):
    mo = MOUTHS[mouth]
    f0, fj = head_field(0.0), head_field(mo.jaw)
    nu, nv, O, D = _grid()
    P, _ = raycast(f0, O, D, .75)
    P = jaw_warp(P, mo.jaw)
    V = list(P)
    mask = [1.0] * len(V)
    dark = [0.0] * len(V)
    ix = lambda i, j: j * nu + (i % nu)
    holes, F = set(), []

    def block(i0, i1, j0, j1):
        for j in range(j0, j1):
            for i in range(i0, i1):
                holes.add((i % nu, j))
        return ([ix(i, j0) for i in range(i0, i1)] + [ix(i1, j) for j in range(j0, j1)]
                + [ix(i, j1) for i in range(i1, i0, -1)] + [ix(i0, j) for j in range(j1, j0, -1)])

    def add_ring(prev, Q, mk, dk=0.0):
        n = len(prev)
        r = list(range(len(V), len(V) + n))
        V.extend(Q)
        mask.extend([mk] * n)
        dark.extend([dk] * n)
        for i in range(n):
            F.append((prev[i], r[i], r[(i + 1) % n], prev[(i + 1) % n]))
        return r

    def close(prev):
        n = len(prev)
        for i in range(n // 2 - 1):
            F.append((prev[i], prev[n - 2 - i], prev[n - 1 - i], prev[i]) if False else (prev[i], prev[n - 1 - i], prev[n - 2 - i], prev[i + 1]))

    # eyes
    for side, state in ((1, eyes[0]), (-1, eyes[1])):
        i0, i1, j0, j1 = EYE_BLOCK
        if side < 0:
            i0, i1 = -i1, -i0
        b = block(i0, i1, j0, j1)
        B = np.array([V[i] for i in b])
        n = len(b)
        cur = closed(EYES[state], 200)
        c = cur.mean(0)
        ang = lambda q: np.arctan2(q[:, 1] - c[1], q[:, 0] - c[0])
        Bm = B[:, [0, 2]]
        ab = np.unwrap(ang(Bm * [side, 1]))
        cc = np.r_[cur, cur[:1]]
        ac = np.unwrap(ang(cc))
        if (ac[-1] - ac[0]) * (ab[-1] - ab[0]) < 0:
            cur = cur[::-1]
            cc = np.r_[cur, cur[:1]]
            ac = np.unwrap(ang(cc))
        a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(cc, axis=0), axis=1))]
        k0 = np.argmin(np.abs(np.angle(np.exp(1j * (ac[:-1] - ab[0])))))
        u_arc = (a[k0] + np.linspace(0, 1, n + 1)[:-1] * a[-1]) % a[-1]
        T = np.stack([np.interp(u_arc, a, cc[:, i]) for i in range(2)], 1) * [side, 1]
        prev = b
        for t, lift in ((.38, 0), (.72, .001), (.92, .0085), (1.0, .0065)):
            Q2 = Bm * (1 - t) + T * t
            Q = front(f0, Q2[:, 0], Q2[:, 1])
            Q[:, 1] -= lift
            prev = add_ring(prev, Q, 1.0 if t < .8 else .0)
        last = np.array([V[i] for i in prev])
        ctr = last.mean(0)
        prev = add_ring(prev, last + [0, .014, 0], 0.0)
        prev = add_ring(prev, ctr + (last - ctr) * [1.06, 1, 1.08] + [0, .040, 0], 0.0)
        prev = add_ring(prev, ctr + (last - ctr) * [.5, 1, .5] + [0, .052, 0], 0.0)
        close(prev)

    # mouth
    b = block(*[MOUTH_BLOCK[0], MOUTH_BLOCK[1], MOUTH_BLOCK[2], MOUTH_BLOCK[3]])
    B = np.array([V[i] for i in b])
    n = len(b)                                  # 16 + 6 + 16 + 6 = 44 ; corners sit mid-side (19 and 41)
    T = np.zeros((n, 2))
    up = [(41 + k) % n for k in range(23)]
    lo = [19 + k for k in range(23)]
    t = np.linspace(-1, 1, 23)
    t = np.sin(t * np.pi / 2) * .45 + t * .55
    T[up] = np.stack([mo.x(t), mo.upper(t)], 1)
    T[lo] = np.stack([mo.x(t[::-1]), mo.lower(t[::-1])], 1)
    prev = b
    for fr, mk, lift in ((.36, 1.0, 0), (.70, 1.0, 0), (.91, 1.0, .004), (1.0, 0.0, .003)):
        Q2 = B[:, [0, 2]] * (1 - fr) + T * fr
        Q = front(fj, Q2[:, 0], Q2[:, 1])
        Q[:, 1] -= lift
        prev = add_ring(prev, Q, mk, 1.0 if fr == 1.0 else 0.0)
    rim = list(prev)
    last = np.array([V[i] for i in prev])
    ctr = last.mean(0)
    prev = add_ring(prev, last + [0, .012, 0], 0.0, 1)
    prev = add_ring(prev, ctr + (last - ctr) * [1.05, 1, 1.12] + [0, .050, 0], 0.0, 1)
    prev = add_ring(prev, ctr + (last - ctr) * [.86, 1, .95] + [0, .105, 0], 0.0, 1)
    prev = add_ring(prev, ctr + (last - ctr) * [.4, 1, .4] + [0, .120, 0], 0.0, 1)
    close(prev)

    for j in range(nv - 1):
        for i in range(nu):
            if (i, j) not in holes:
                F.append((ix(i, j), ix(i, j + 1), ix(i + 1, j + 1), ix(i + 1, j)))
    h = nu // 2
    for row, top in ((0, True), (nv - 1, False)):
        r = [row * nu + i for i in range(nu)]
        for i in range(h - 1):
            q = (r[i], r[i + 1], r[nu - 2 - i], r[nu - 1 - i])
            F.append(q if top else q[::-1])
    V, mask, dark = np.array(V), np.array(mask), np.array(dark)
    used = np.zeros(len(V), bool)
    for q in F:
        used[list(q)] = True
    remap = np.cumsum(used) - 1
    rim = remap[rim]
    V, mask, dark = V[used], mask[used], dark[used]
    F = [tuple(int(remap[i]) for i in q) for q in F]
    return V, F, mask, dark, rim, fj


def head_uv(V, F, dark):
    uv = []
    for q in F:
        if min(dark[list(q)]) > .5:
            uv += [(.004, .004), (.006, .004), (.006, .006), (.004, .006)]
            continue
        P = V[list(q)]
        a = np.arctan2(P[:, 0], -(P[:, 1] - C0)) / (2 * np.pi) + .5
        if a.max() - a.min() > .5:
            a = np.where(a > .5, a, a + 1)
        # front of the face gets most of the texture
        a = np.interp(a, [0, .30, .5, .70, 1.0, 1.30], [0, .16, .5, .84, 1.0, 1.16])
        z = np.arctan2(P[:, 2] - 4.17, np.hypot(P[:, 0], P[:, 1] - C0)) / np.radians(170) + .5
        uv += list(np.stack([.02 + .96 * np.clip(a, 0, 1), .02 + .96 * np.clip(z, 0, 1)], 1))
    return np.array(uv)


def head_state(mouth="grin", eyes=("base", "base"), levels=2, topo=None):
    V, F, mask, dark, rim, fj = _head(mouth, eyes)
    uv = head_uv(V, F, dark)
    for l in range(levels):
        aux, _, _ = subdivide(np.stack([mask, dark, 0 * mask], 1), F)
        V, F, uv = subdivide(V, F, uv)
        mask, dark = np.clip(aux[:, 0], 0, 1), np.clip(aux[:, 1], 0, 1)
        mm = np.where(mask > .93, 1.0, np.where(mask > .5, mask, 0))
        V = project(fj, V, 5, .05, mm)
    return V, F, uv, dark


# ------------------------------------------------------------------ features that follow the face
def closed_tube(C, r, n=8, up=(0, -1, 0)):
    C = np.asarray(C, float)
    m = len(C)
    T = norm(np.roll(C, -1, 0) - np.roll(C, 1, 0))
    u = np.tile(np.asarray(up, float), (m, 1))
    N = norm(u - T * (u * T).sum(1, keepdims=True))
    B = np.cross(T, N)
    a = np.linspace(0, 2 * np.pi, n, endpoint=False)
    rr = np.broadcast_to(np.asarray(r, float), (m,))
    V = (C[:, None] + rr[:, None, None] * (N[:, None] * np.cos(a)[None, :, None] + B[:, None] * np.sin(a)[None, :, None])).reshape(-1, 3)
    F = [(j * n + i, j * n + (i + 1) % n, ((j + 1) % m) * n + (i + 1) % n, ((j + 1) % m) * n + i) for j in range(m) for i in range(n)]
    return V, F, np.tile([[0, 0], [1, 0], [1, 1], [0, 1]], (len(F), 1))


def mouth_line(mouth="grin"):
    mo = MOUTHS[mouth]
    f = head_field(mo.jaw)
    t = np.linspace(-1, 1, 41)
    t = np.sin(t * np.pi / 2) * .45 + t * .55
    x = np.r_[mo.x(t), mo.x(t[::-1])[1:-1]]
    z = np.r_[mo.upper(t), mo.lower(t[::-1])[1:-1]]
    P = front(f, x, z)
    P[:, 1] -= .0055
    r = .0034 + .0018 * np.abs(np.r_[t, t[::-1][1:-1]]) ** 4
    return closed_tube(P, r, 8)


def lid_lines(eyes=("base", "base")):
    f = head_field()
    parts = []
    for side, st in ((1, eyes[0]), (-1, eyes[1])):
        c = closed(EYES[st], 120)
        top = np.argmax(c[:, 0])
        for idx, r0, r1, lift, dz in ((np.r_[0:top + 1], .0044, .0078, .0115, .0010), (np.r_[top:120, 0], .0032, .0022, .0150, .0000)):
            q = c[idx]
            P = front(f, q[:, 0] * side, q[:, 1] + dz)
            P[:, 1] -= lift
            s = np.linspace(0, 1, len(P))
            r = np.interp(s, [0, .15, .6, .92, 1], [r0 * .55, r0, r1, r1 * .8, r1 * .4])
            g = sweep(P, r, r * .8, 8, up=(0, -1, 0))
            if side < 0:
                g = mirror(*mirror(*g))       # keeps winding
            parts.append(g)
    return merge(parts)


def brows(state="base"):
    """two white curled brows with a dark under-line (the black edge of the sheet)."""
    f = head_field()
    K = dict(base=[(.222, 4.338), (.180, 4.312), (.128, 4.281), (.086, 4.252), (.058, 4.243)],
             focused=[(.226, 4.330), (.178, 4.300), (.124, 4.258), (.080, 4.222), (.052, 4.212)],
             raised=[(.224, 4.345), (.180, 4.362), (.122, 4.362), (.078, 4.338), (.052, 4.330)])[state]
    white, dark = [], []
    for side in (1, -1):
        p = np.array(K, float)
        base = spline(p, 26)
        T = norm(base[-1] - base[-3])
        curl = curl_points(base[-1], T, (-T[1], T[0]) if T[0] < 0 else (T[1], -T[0]), .024, 1.05, 26, .55)
        if curl[:, 1].mean() < base[-1][1]:
            curl = curl_points(base[-1], T, (T[1], -T[0]) if T[0] < 0 else (-T[1], T[0]), .024, 1.05, 26, .55)
        c = np.r_[base, curl]
        s = np.linspace(0, 1, len(c))
        w = np.interp(s, [0, .08, .30, .50, .72, .92, 1], [.002, .010, .0195, .0195, .0120, .0088, .005])
        P = front(f, c[:, 0] * side, c[:, 1])
        P[:, 1] -= .012
        white.append(sweep(P, w, w * .62, 10, up=(0, -1, 0)))
        cb = base[3:] - [0, .019]
        s2 = np.linspace(0, 1, len(cb))
        P = front(f, cb[:, 0] * side, cb[:, 1])
        P[:, 1] -= .006
        w2 = np.interp(s2, [0, .5, 1], [.002, .0062, .0035])
        dark.append(sweep(P, w2, w2 * .8, 8, up=(0, -1, 0)))
    return merge(white), merge(dark)


def eyeballs():
    """shallow domed discs sitting just behind the lids; larger than the widest opening."""
    f = head_field()
    out = []
    for side in (1, -1):
        c = closed(EYES["wide"], 96)
        ctr = c.mean(0)
        nr, na = 14, 96
        rings = []
        for k in range(nr):
            r = (k + 1) / nr
            q = ctr + (c - ctr) * r * 1.13
            rings.append(q)
        q = np.concatenate([ctr[None] + (c[::8] - ctr) * .03] + rings) if False else np.concatenate(rings)
        P = front(f, q[:, 0] * side, q[:, 1])
        rr = np.repeat(np.arange(1, nr + 1) / nr, na)
        P[:, 1] += .0135 - .0095 * np.clip(1 - rr ** 2, 0, 1)
        P0 = front(f, ctr[0] * side, ctr[1])[0]
        F = grid_faces(na, nr, True)
        F += cap_faces(0, na, False)
        # back face so the piece is closed
        back = P + [0, .03, 0]
        n = len(P)
        V = np.r_[P, back]
        Fb = [tuple(i + n for i in q_[::-1]) for q_ in F]
        rim = [(off, off + 1) for off in range((nr - 1) * na, nr * na)]
        rim = [((nr - 1) * na + i, (nr - 1) * na + (i + 1) % na) for i in range(na)]
        Fr = [(b_, a_, a_ + n, b_ + n) for a_, b_ in rim]
        F = F + Fb + Fr
        # planar UV centred on the pupil
        px, pz = .126 * side, 4.190
        uv = []
        for q_ in F:
            for i in q_:
                uv.append((.5 + (V[i, 0] - px) / .19, .5 + (V[i, 2] - pz) / .19) if i < n else (.01, .01))
        if side < 0:
            F = [q_[::-1] for q_ in F]
            uv = np.array(uv).reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
        out.append((V, F, np.clip(np.array(uv), .001, .999)))
    return merge(out)


TOOTH_T = [0, .205, .405, .595, .765, .915]


def teeth(mouth="grin"):
    mo = MOUTHS[mouth]
    f = head_field(mo.jaw)
    B, FB = cube_sphere(5)
    B = B / np.abs(B).max(1, keepdims=True) * .86 + B * .14
    B /= np.abs(B).max(0)
    out = []
    for up in (1, -1):
        parts = []
        for side in (1, -1):
            for i in range(5):
                a, b = TOOTH_T[i] * side, TOOTH_T[i + 1] * side
                if side < 0:
                    a, b = b, a
                gap = .0007 / mo.w
                s = (B[:, 0] + 1) / 2
                t = (a + gap) + (b - a - 2 * gap) * s
                x = mo.x(t)
                U, L, M = mo.upper(t), mo.lower(t), mo.split(t)
                if up > 0:
                    top = U + .006
                    bot = M + .0022 if mo.teeth[0] >= 1 else U - np.minimum(mo.teeth[0], (U - L) * .55)
                else:
                    top = M - .0022 if mo.teeth[1] >= 1 else L + np.minimum(mo.teeth[1], (U - L) * .4)
                    bot = L - .006
                top = np.maximum(top, bot + .004)
                z = bot + (top - bot) * (B[:, 2] + 1) / 2
                ys = front(f, x, np.clip(z, L - .004, U + .004))[:, 1]
                y = ys + .0105 + (B[:, 1] + 1) / 2 * .022 + .004 * (2 * s - 1) ** 2
                V = np.stack([x, y, z], 1)
                parts.append((V, FB, np.stack([np.tile(s[:, None], 1).ravel(), (B[:, 2] + 1) / 2], 1)[np.array(FB).ravel()]))
        out.append(merge(parts))
    return out


def tongue(mouth="grin"):
    mo = MOUTHS[mouth]
    f = head_field(mo.jaw)
    V, F = cube_sphere(10)
    lo0, up0 = float(mo.lower(0)), float(mo.upper(0))
    h = up0 - lo0
    y0 = front(f, mo.cx, lo0 + .02)[0, 1]
    P = V * [min(mo.w * .64, .11), .062, min(.028, h * .22)]
    P[:, 2] += .006 * -np.exp(-(P[:, 0] / .014) ** 2) * (V[:, 2] > 0) + .012 * V[:, 1] * (V[:, 1] > 0)
    P += [mo.cx, y0 + .090, lo0 + min(.036, h * .27)]
    return P, F, np.tile([[0, 0], [1, 0], [1, 1], [0, 1]], (len(F), 1))


def ears():
    """one shaped ear, mirrored."""
    f = Sculpt()
    f.add(Ell((0, 0, .008), (.021, .048, .064)), 0)
    f.add(Ell((0, -.010, -.048), (.018, .025, .027)), .02)
    t = np.linspace(-2.2, 2.6, 34)
    pts = np.stack([0 * t + .021, .042 * np.sin(t + .3) + .002, .058 * np.cos(t + .3) + .010], 1)
    f.add(Wire(pts, np.interp(t, [-2.2, -1.2, 1.6, 2.6], [.007, .0108, .0108, .008])), .007)
    f.cut(Ell((.031, -.002, .010), (.027, .029, .041)), .006)
    an = np.linspace(-.9, 1.5, 18)
    f.add(Wire(np.stack([0 * an + .012, .021 * np.cos(an) - .002, .031 * np.sin(an) + .010], 1), .0067), .008)
    f.cut(Ell((.019, -.010, .000), (.013, .013, .017)), .006)
    f.add(Ell((.010, -.036, -.006), (.012, .012, .014)), .008)
    V, F = cube_sphere(4)
    V = V * [.026, .056, .080]
    V, F, uv = sculpt(f, V, F, 3, 0)
    Q = np.array(F)
    e = np.concatenate([Q[:, [k, (k + 1) % 4]] for k in range(4)])
    e = np.concatenate([e, e[:, ::-1]])
    cnt = np.bincount(e[:, 0], minlength=len(V))[:, None]
    for _ in range(4):
        m = np.stack([np.bincount(e[:, 0], V[e[:, 1], i], len(V)) for i in range(3)], 1) / cnt
        V = V * .45 + m * .55
    local = V.copy()
    R = frame((1, .10, .06), (1, -.80, 0))
    ax = np.stack([R[0], np.cross(R[2], R[0]), R[2]])
    ax = np.stack([norm((1, -.95, 0)), norm((.95, 1, 0)), (0, 0, 1)])
    P = (local * [1.5, 1.52, 1.42]) @ ax + [.276, -.050, 4.128]
    # planar UV in the ear's own side plane, for painting the bowl
    uvl = np.clip(np.stack([.5 + local[:, 1] / .14, .5 + local[:, 2] / .18], 1), 0, 1)
    uv = uvl[np.array(F).ravel()].reshape(-1, 4, 2)
    uv[vnormals(local, F)[np.array(F)][:, :, 0].mean(1) < .05] = .004
    uv = uv.reshape(-1, 2)
    right = mirror(P, F, uv)
    return merge([(P, F, uv), right]), local


# ------------------------------------------------------------------ everything
MOUTH_KEYS = dict(Mouth_Laugh="laugh", Mouth_Shout_O="o", Mouth_Snarl="snarl", Mouth_Smirk="smirk")
EYE_KEYS = dict(Eyes_Wide=("wide", "wide"), Eyes_Closed_Happy=("closed", "closed"), Eyes_Focused=("focused", "focused"), Eyes_Wink_Squint_R=("base", "squint"))
BROW_KEYS = dict(Brows_Focused="focused", Brows_Raised="raised")
PRESETS = dict(
    Grin={},
    Laugh_Open=dict(Mouth_Laugh=1, Brows_Raised=.6, Eyes_Wink_Squint_R=0),
    Aggressive=dict(Eyes_Focused=1, Brows_Focused=1),
    Surprised=dict(Mouth_Shout_O=1, Eyes_Wide=1, Brows_Raised=1),
    Laugh_EyesClosed=dict(Mouth_Laugh=1, Eyes_Closed_Happy=1, Brows_Raised=.7),
    Happy_Grin_Closed=dict(Eyes_Closed_Happy=1, Brows_Raised=.5),
    Mischief=dict(Mouth_Smirk=1, Eyes_Wink_Squint_R=1, Brows_Focused=.6),
)


def build():
    out = {}
    V, F, uv, dark = head_state()
    head = part((V, F, uv), dark=dark)
    for k, m in MOUTH_KEYS.items():
        head["keys"][k] = head_state(m)[0]
    for k, e in EYE_KEYS.items():
        head["keys"][k] = head_state("grin", e)[0]
    out["head"] = head

    def keyed(fn, groups):
        g = fn()
        d = part(g)
        for keys, mk in groups:
            for k, v in keys.items():
                d["keys"][k] = np.asarray(mk(v)[0], float)
        return d
    out["lipline"] = keyed(mouth_line, [(MOUTH_KEYS, mouth_line)])
    out["lids"] = keyed(lid_lines, [(EYE_KEYS, lid_lines)])
    for i, n in enumerate(("brow", "browline")):
        out[n] = keyed(lambda: brows()[i], [(BROW_KEYS, lambda s: brows(s)[i])])
    for i, n in enumerate(("teeth_upper", "teeth_lower")):
        out[n] = keyed(lambda: teeth()[i], [(MOUTH_KEYS, lambda s: teeth(s)[i])])
    out["tongue"] = keyed(tongue, [(MOUTH_KEYS, tongue)])
    out["eyes"] = part(eyeballs())
    g, local = ears()
    out["ears"] = part(g, local=np.r_[local, local])
    return out
