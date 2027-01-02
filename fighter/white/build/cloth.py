"""Jacket, sleeves, buttons, trousers, fur, sash, straw hat, sandals."""
from kit import *
import body as B_
from mathutils.bvhtree import BVHTree
from scipy.interpolate import CubicSpline


def net_surface(N, nu, nv):
    """bicubic surface through a control net N (rows, cols, 3)."""
    N = np.asarray(N, float)
    r, c = N.shape[:2]
    a = CubicSpline(np.arange(c), N, axis=1, bc_type="natural")(np.linspace(0, c - 1, nu))
    return CubicSpline(np.arange(r), a, axis=0, bc_type="natural")(np.linspace(0, r - 1, nv))


def crisp(x, p=.55):
    """fold profile with a narrow valley and a broad crest (drawn cloth rather than a sine wave)."""
    return 2 * (.5 + .5 * np.sin(x)) ** p - 1


def push_out(V, f, gap, it=4):
    for _ in range(it):
        d = f(V)
        m = d < gap
        if not m.any():
            break
        V[m] += f.grad(V[m]) * (gap - d[m])[:, None]
    return V


# ------------------------------------------------------------------ JACKET
NET = np.array([
    [(.155, -.215, 3.735), (.168, -.120, 3.780), (.168, -.020, 3.805), (.120, .085, 3.820), (0, .125, 3.825)],
    [(.215, -.245, 3.665), (.300, -.160, 3.730), (.360, -.010, 3.750), (.270, .145, 3.752), (0, .185, 3.745)],
    [(.265, -.290, 3.560), (.400, -.190, 3.600), (.515, .000, 3.615), (.380, .205, 3.610), (0, .245, 3.600)],
    [(.300, -.350, 3.420), (.410, -.260, 3.420), (.465, .000, 3.400), (.370, .235, 3.420), (0, .275, 3.420)],
    [(.345, -.372, 3.220), (.440, -.265, 3.200), (.455, -.020, 3.180), (.360, .250, 3.200), (0, .285, 3.200)],
    [(.420, -.380, 3.000), (.500, -.255, 2.970), (.495, .000, 2.950), (.380, .295, 2.970), (0, .335, 2.970)],
    [(.560, -.385, 2.760), (.620, -.215, 2.730), (.590, .080, 2.710), (.450, .420, 2.740), (0, .470, 2.740)],
    [(.700, -.330, 2.520), (.770, -.110, 2.500), (.700, .210, 2.500), (.540, .600, 2.540), (0, .660, 2.540)],
    [(.800, -.250, 2.320), (.860, -.010, 2.330), (.770, .330, 2.370), (.600, .780, 2.440), (0, .840, 2.450)]])
EDGE_R = [-.155, -.212, -.240, -.240, -.245, -.300, -.450, -.640, -.770]        # the button side hangs closer to the chest


def jacket_body(nu=121, nv=96):
    right = NET[:, :4].copy()
    right[:, :, 0] *= -1
    k = (np.array(EDGE_R) - right[:, 0, 0])
    right[:, 0, 0] += k
    right[:, 1, 0] += k * .35
    N = np.concatenate([NET, right[:, ::-1]], 1)
    G = net_surface(N, nu, nv)
    u = np.linspace(-1, 1, nu)[None].repeat(nv, 0)                               # -1 = left front edge, 0 = spine, +1 = right front edge
    v = np.linspace(0, 1, nv)[:, None].repeat(nu, 1)                             # 0 = collar, 1 = hem
    V = G.reshape(-1, 3)
    F = grid_faces(nu, nv)
    n = vnormals(V, F)
    sgn = 1 if (n[:, 1] * np.sign(V[:, 1] + .05)).mean() > 0 else -1
    U, W = u.ravel(), v.ravel()
    lo = smooth(.42, 1.0, W)
    # flutes blown by the wind, strongest at the back hem; they wander so no two are alike
    ph = U * 23.0 + 1.3 * np.sin(U * 5.3 + 1.0) + .8 * np.sin(W * 4.2 + U * 2.0)
    h = .070 * lo ** 1.2 * crisp(ph, .8) * (.35 + .65 * np.exp(-(U / .55) ** 4))
    # drag folds from the armpit and across the chest
    for a, b, w, am in (((.45, -.10, 3.36), (.30, .27, 2.98), .022, -.020), ((.44, .05, 3.30), (.18, .29, 3.10), .020, -.016), ((.46, -.12, 3.28), (.42, -.33, 2.92), .018, -.014), ((.44, .10, 3.42), (.10, .28, 3.34), .018, -.012),
                        ((.50, -.05, 3.05), (.60, -.22, 2.60), .024, -.020), ((.40, .22, 3.05), (.52, .50, 2.60), .026, -.022),
                        ((.49, -.06, 3.44), (.36, -.34, 3.18), .020, -.020), ((.47, .00, 3.22), (.47, -.30, 2.72), .022, -.020), ((.36, .24, 3.50), (.06, .28, 3.20), .020, -.014), ((.43, .16, 3.20), (.24, .36, 2.72), .024, -.024), ((.12, .29, 3.08), (.20, .46, 2.66), .024, -.020)):
        for s in (1, -1):
            a_, b_ = np.array(a) * [s, 1, 1], np.array(b) * [s, 1, 1]
            h += ridge(V, a_, b_, w, am) + ridge(V, a_ + [0, 0, .035], b_ + [0, 0, .035], w * 1.2, -am * .55)
    h += .006 * noise(V, 4.5, 3) * smooth(.1, .4, W)
    V = V + n * (h * sgn)[:, None]
    # the hem rolls and lifts at the back corners (the curl on the side view)
    k = smooth(.80, 1.0, W) * np.exp(-((np.abs(U) - .36) / .16) ** 2)
    V[:, 1] += .12 * k
    V[:, 2] += .05 * k + .030 * lo * np.sin(U * 9 + .6)
    push_out(V, B_.torso_field(False), .022)
    uv = grid_uv(nu, nv, False, (.01, .01, .99, .60))
    if sgn < 0:
        F = [f[::-1] for f in F]
        uv = uv.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
    return V.reshape(nv, nu, 3), F, uv


def shell(V, F, uv, t):
    """solidify, making sure the given side is the outside."""
    return solidify(V, F, uv, t)


def jacket():
    G, F, uv = jacket_body()
    parts = [shell(G.reshape(-1, 3), F, uv, .020)]
    # folded collar running round the neck and down both front edges
    top = np.r_[G[10:0:-1, 0], G[0], G[1:11, -1]]
    C = path(top, 110)
    T = tangents(C)
    c0 = A(0, -.04, 0)
    out = norm((C - c0) * [1, 1, 0])
    s = np.linspace(-1, 1, 110)
    k = smooth(1.0, .74, np.abs(s))                                              # dies out along the fronts
    rows = []
    for up, o in ((.000, .004), (.028, .008), (.048, .020), (.046, .048), (.016, .072), (-.022, .090), (-.046, .100)):
        rows.append(C + A(0, 0, 1) * (up * (.05 + .95 * k))[:, None] + out * (o * (.06 + .94 * k) + .006 * np.sin(s * 11) * (o > .05))[:, None])
    R = CubicSpline(np.arange(7), np.array(rows), axis=0)(np.linspace(0, 6, 26))
    Fc = grid_faces(110, 26)
    Vc = R.reshape(-1, 3)
    n = vnormals(Vc, Fc)
    uvc = grid_uv(110, 26, False, (.01, .62, .99, .70))
    if (n[60:110 * 2 - 60] * np.tile(out, (2, 1))[60:-60]).sum() > 0:            # first rows face the neck
        Fc = [f[::-1] for f in Fc]
        uvc = uvc.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
    parts.append(shell(Vc, Fc, uvc, .014))
    return merge(parts), G


CUFF = B_.EL + (B_.WR - B_.EL) * .30


def sleeve():
    SH, EL = B_.SH, B_.EL
    d = norm(CUFF - EL)
    C = path([SH + A(-.085, .0, .030), SH + A(.01, .0, -.005), SH + (EL - SH) * .35 + A(.004, .005, .004), SH + (EL - SH) * .72 + A(.008, .012, .0), EL + A(.012, .012, .0), EL + d * .09, CUFF + d * .02], 84)
    s = np.linspace(0, 1, 84)
    r = np.interp(s, [0, .10, .25, .55, .78, .92, 1], [.140, .172, .168, .150, .152, .166, .176])

    def sec(a, t):
        # compression folds: diagonal at the armpit, stacked at the elbow, sharp valleys
        e = np.exp(-((t - .70) / .16) ** 2)
        g = .055 * e * crisp(t * 62 + 1.6 * np.sin(a + .5) + 1.2 * np.sin(2 * a), .45)
        g += .050 * np.exp(-((t - .22) / .13) ** 2) * crisp(t * 26 + 2.2 * np.cos(a + 2.4), .5) * (.5 + .5 * np.cos(a + 2.4))
        g += .035 * smooth(.45, .9, t) * np.sin(3 * a + 5 * t) + .020 * np.sin(2 * a - 7 * t)
        return 1 + g
    V, F, uv = sweep(C, r, r * .96, 56, up=(0, -1, 0), section=sec, caps=False, uvbox=(.01, .72, .99, .99))
    return shell(V, F, uv, .018)


def buttons(G):
    """four domed gold buttons on the right front (viewer's left), one pair overlapping."""
    f_edge = G[:, -1]
    parts = []
    for z, inset, rad, rot in ((3.525, .056, .046, 0), (3.350, .060, .045, .2), (3.282, .066, .040, -.2), (3.075, .062, .048, .1)):
        j = np.argmin(np.abs(f_edge[:, 2] - z))
        row = G[j]
        dd = np.r_[0, np.cumsum(np.linalg.norm(np.diff(row[::-1], axis=0), axis=1))]
        i = len(row) - 1 - np.searchsorted(dd, inset)
        p = G[j, i]
        n = norm(np.cross(G[j, i - 2] - G[j, i + 2], G[j + 2, i] - G[j - 2, i]))
        n = -n if n[1] > 0 else n
        nr, na = 9, 28
        prof = np.array([(.10, .020), (.35, .0195), (.62, .0165), (.80, .0125), (.86, .0105), (.92, .0125), (.99, .0095), (1.0, .002), (.96, -.006)])
        R = frame(n, A(0, 0, 1))
        V = []
        for q, h in prof:
            a = np.linspace(0, 2 * np.pi, na, endpoint=False)
            V.append(p + (np.stack([np.cos(a) * q * rad, np.sin(a) * q * rad * .95, 0 * a + h + .004], 1)) @ R)
        V = np.concatenate(V)
        F = [f[::-1] for f in grid_faces(na, nr, True)] + cap_faces(0, na, False) + cap_faces((nr - 1) * na, na, True)
        uv = np.tile([[0, 0], [1, 0], [1, 1], [0, 1]], (len(F), 1)).astype(float)
        parts.append((V, F, uv))
    V, F, uv = merge(parts)
    F, uv, _, _ = orient(V, F, uv)
    return V, F, uv


# ------------------------------------------------------------------ TROUSERS
LEG_A, LEG_B = A(.200, -.100, 2.160), A(.585, -.025, 1.650)


def trouser_field():
    f = Sculpt(mirror=True)
    f.add(Ell((0, -.120, 2.540), (.372, .315, .46), None, 2.5), 0)
    f.add(Cone((.170, -.110, 2.420), LEG_B, .238, .312), .05)
    return f


def trouser_folds(V, N):
    """creases radiating from the crotch and knee-break folds, sharp valley plus soft roll."""
    P = V.copy()
    sg = np.sign(P[:, 0])
    P[:, 0] = np.abs(P[:, 0])
    fr, bk = smooth(-.05, -.20, P[:, 1]), smooth(-.10, .05, P[:, 1])
    h = np.zeros(len(P))
    L = [((.03, 2.28), (.44, 1.95), .020, .026, fr), ((.03, 2.31), (.40, 2.16), .018, .022, fr), ((.05, 2.22), (.36, 1.80), .020, .022, fr), ((.03, 2.38), (.33, 2.36), .015, .014, fr), ((.06, 2.52), (.32, 2.47), .014, .012, fr),
         ((.60, 2.10), (.30, 2.02), .020, .018, fr), ((.80, 1.86), (.46, 1.84), .020, .018, fr), ((.34, 1.72), (.66, 1.78), .018, .014, fr), ((.02, 2.27), (.40, 2.06), .020, .024, bk), ((.03, 2.24), (.36, 1.84), .020, .022, bk), ((.05, 2.36), (.34, 2.30), .018, .016, bk),
         ((.72, 1.98), (.38, 1.90), .020, .016, bk), ((.78, 1.80), (.50, 1.76), .018, .014, bk)]
    for i, (a, b, w, am, face) in enumerate(L):
        a, b = np.array(a), np.array(b)
        ab = b - a
        l = np.hypot(*ab)
        q = P[:, [0, 2]] - a
        t = np.clip(q @ ab / l ** 2, 0, 1)
        n = np.array([-ab[1], ab[0]]) / l
        c = q - t[:, None] * ab
        sd = c @ n - .05 * l * np.sin(np.pi * t)
        e = np.hypot(np.linalg.norm(c - (c @ n)[:, None] * n, axis=1), sd)
        ww = w * (.7 + .8 * t)
        tp = np.clip(t / .05, 0, 1) * (1 - t) ** .5
        k = am * (1 + .35 * np.sin(i * 2.1 + sg * 1.3)) * tp * face
        h += k * (-np.exp(-(np.abs(e) / ww) ** 1.5) + .65 * np.exp(-((sd - 2.0 * ww) / (1.3 * ww)) ** 2) * np.exp(-(np.maximum(e - np.abs(sd), 0) / ww) ** 2))
    h += .006 * noise(V, 5.0, 5) * smooth(2.7, 2.5, P[:, 2])
    h -= .007 * np.exp(-(V[:, 0] / .010) ** 2) * (P[:, 2] > 2.30) * (V[:, 1] < -.1)       # fly
    h -= .006 * np.exp(-(V[:, 0] / .010) ** 2) * (V[:, 1] > 0)
    return h


def trousers(levels=3):
    f = trouser_field()
    n, q = 40, 20
    V, F = [], []
    th = np.linspace(0, 2 * np.pi, n, endpoint=False)
    rings = []
    for z in (2.76, 2.69, 2.62, 2.55, 2.48, 2.41, 2.35, 2.30):
        P, _ = raycast(f, np.tile([0, -.12, z], (n, 1)), np.stack([np.sin(th), -np.cos(th), 0 * th], 1), 1.0)
        rings.append(list(range(len(V), len(V) + n)))
        V += list(P)
    for a, b in zip(rings[1:], rings[:-1]):
        for i in range(n):
            F.append((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    last = rings[-1]
    nb = 7
    yf, yb = V[last[0]][1], V[last[q]][1]
    br = []
    for i in range(1, nb + 1):
        t = i / (nb + 1)
        br.append(len(V))
        V.append(A(0, yf + (yb - yf) * t, 2.265 - .035 * np.sin(np.pi * t)))
    axd = norm(LEG_B - LEG_A)
    for side in (1, -1):
        ring = [last[i % n] for i in (range(0, q + 1) if side > 0 else range(n, q - 1, -1))] + br[::-1]
        m = len(ring)
        base = np.array([V[i] for i in ring])
        prev = ring
        for j in range(9):
            t = (j + .6) / 8.6
            c = (LEG_A + (LEG_B - LEG_A) * t) * [side, 1, 1]
            nrm = norm(A(0, 0, -1) * (1 - t * .75) + axd * [side, 1, 1] * t * .75)
            ex = norm(A(side, 0, 0) - nrm * nrm[0] * side)
            ey = np.cross(nrm, ex)
            ey = -ey if ey[1] < 0 else ey
            d0 = base - c
            ab = np.unwrap(np.arctan2(d0 @ ex, -(d0 @ ey)))
            au = np.linspace(ab[0], ab[0] + 2 * np.pi, m, endpoint=False)
            w = smooth(0, .45, t)
            an = ab * (1 - w) + au * w
            D = np.sin(an)[:, None] * ex - np.cos(an)[:, None] * ey
            P, _ = raycast(f, np.tile(c, (m, 1)), D, .8)
            P = c + (P - c) * [1, 1 + .14 * t, 1]
            lim = .012 + .30 * max(t - .06, 0)
            P[:, 0] = np.where(P[:, 0] * side < lim, side * lim, P[:, 0])
            r = list(range(len(V), len(V) + m))
            V += list(P)
            for i in range(m):
                fc = (r[i], r[(i + 1) % m], prev[(i + 1) % m], prev[i])
                F.append(fc if side > 0 else fc[::-1])
            prev = r
    V = np.array(V)
    uv = smart_uv(V, F, 60, .01)
    ad = adjacency(F, len(V))
    for _ in range(3):
        V[n:] = (V * .5 + (ad @ V) * .5)[n:]
    for l in range(levels):
        V, F, uv = subdivide(V, F, uv)
    N = vnormals(V, F)
    V = V + N * trouser_folds(V, N)[:, None]
    return shell(V, F, uv, .020)


# ------------------------------------------------------------------ FUR
def fur_ring(c, nrm, rx, ry, rt, hh, count, rows, seed, size):
    """a soft roll covered by overlapping curled tufts."""
    r = np.random.RandomState(seed)
    nrm = norm(nrm)
    R = frame(nrm, (1, 0, 0))
    ex, ey = R[0], R[1]
    a = np.linspace(0, 2 * np.pi, 72, endpoint=False)
    b = np.linspace(0, 2 * np.pi, 14, endpoint=False)
    V = []
    for i, t in enumerate(a):
        o = ex * np.cos(t) + ey * np.sin(t)
        cc = c + ex * np.cos(t) * rx + ey * np.sin(t) * ry
        V.append(cc + o[None] * (np.cos(b) * rt * .80)[:, None] + nrm[None] * (np.sin(b) * hh * .86)[:, None])
    V = np.concatenate(V)
    m, k = 72, 14
    F = [(j * k + i, j * k + (i + 1) % k, ((j + 1) % m) * k + (i + 1) % k, ((j + 1) % m) * k + i) for j in range(m) for i in range(k)]
    parts = [(V, F, np.full((len(F) * 4, 2), .5))]
    for row in range(rows):
        el = -1.15 + 2.3 * (row + .5) / rows
        for i in range(count):
            t = 2 * np.pi * (i + .5 * (row % 2) + r.uniform(-.22, .22)) / count
            o = norm(ex * np.cos(t) + ey * np.sin(t))
            tg = norm(-ex * np.sin(t) * rx + ey * np.cos(t) * ry)
            e = el + r.uniform(-.14, .14)
            p = c + ex * np.cos(t) * rx + ey * np.sin(t) * ry + o * np.cos(e) * rt * .72 - nrm * np.sin(-e) * hh * .78
            nn = norm(o * np.cos(e) + nrm * np.sin(e) * .8)
            dr = norm(nrm * r.uniform(.55, 1.0) + tg * r.uniform(-.75, .75) * (1 if i % 2 else 1) + nn * .25)
            l = size * r.uniform(.85, 1.25)
            sd = norm(np.cross(dr, nn)) * r.choice([-1, 1])
            C = path([p - dr * l * .45, p + nn * l * .22, p + dr * l * .42 + nn * l * .22 + sd * l * .06, p + dr * l * .74 + nn * l * .10 + sd * l * .22], 12)
            s = np.linspace(0, 1, 12)
            w = size * .42 * np.interp(s, [0, .2, .5, .8, 1], [.35, .85, 1.0, .55, .06]) * r.uniform(.85, 1.15)
            parts.append(sweep(C, w * .80, w, 8, up=nn))
    return merge(parts)


# ------------------------------------------------------------------ SASH
def sash_field():
    f = Sculpt(mirror=True)
    f.add(Ell((0, -.130, 2.760), (.362, .325, .62), None, 2.3), 0)
    return f


def ribbon(pts, n, m, thick, pleat, seed=0, ragged=0.0, freq=6.0):
    """rows: x, y, z, half width, side vector (3). A pleated closed strip."""
    C = spline(np.array(pts, float), n)
    T = tangents(C[:, :3])
    W = norm(C[:, 4:7] - T * (C[:, 4:7] * T).sum(1, keepdims=True))
    N = np.cross(T, W)
    ph = np.random.RandomState(seed).rand(3) * 6
    s, t = np.linspace(-1, 1, m), np.linspace(0, 1, n)
    rows = []
    for side in (1, -1):
        for j in (range(m) if side > 0 else range(m - 1, -1, -1)):
            fold = pleat * (crisp(s[j] * freq + ph[0] + t * 2.2, .6) + .35 * np.sin(s[j] * freq * 1.9 + ph[1] - t * 4)) * (.45 + .75 * t)
            P = C[:, :3] + W * (C[:, 3] * s[j])[:, None] + N * (fold + side * thick / 2 * (1 - abs(s[j]) ** 8 * .7))[:, None]
            if ragged:
                P = P + T * (ragged * (.6 * np.sin(s[j] * 3.6 + 1) + .4 * np.sin(s[j] * 8 + 2)) * smooth(.80, 1, t))[:, None]
            rows.append(P)
    V = np.array(rows).transpose(1, 0, 2).reshape(-1, 3)
    k = 2 * m
    F = grid_faces(k, n, True)
    F += cap_faces(0, k, True) + cap_faces((n - 1) * k, k, False)
    uv = np.concatenate([grid_uv(k, n, True, (0, .32, 1, 1)), np.full(((k - 2) * 4, 2), .5)])
    return V, F, uv


def sash():
    f = sash_field()
    nu, nv = 180, 19
    th = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    D = np.stack([np.sin(th), -np.cos(th), 0 * th], 1)
    parts = []

    def band(zc, hw, tilt, off, seed, ph):
        V = []
        s0 = np.random.RandomState(seed).rand() * 6
        for j in range(nv):
            s = -1 + 2 * j / (nv - 1)
            z = zc + tilt * np.sin(th + ph) + s * hw * (1 + .14 * np.sin(2 * th + ph))
            P, _ = raycast(f, np.stack([0 * th, 0 * th - .13, z], 1), D, .9)
            fold = .012 * crisp(s * 5.2 + 1.7 * np.sin(2 * th + ph) + s0, .6) + .003 * np.sin(s * 11 + 2.6 * np.sin(th + ph))
            V.append(P + D * (off + fold - .022 * np.abs(s) ** 6)[:, None])
        V = np.concatenate([(V[0] - D * .035)[None], np.array(V), (V[-1] - D * .035)[None]])
        F = grid_faces(nu, nv + 2, True)
        # close the inside so the band is a solid loop
        a, b = 0, (nv + 1) * nu
        F += [(a + (i + 1) % nu, a + i, b + i, b + (i + 1) % nu) for i in range(nu)]
        return V.reshape(-1, 3), F, np.concatenate([grid_uv(nu, nv + 2, True, (0, 0, 1, .3)), np.full((nu * 4, 2), .01)])
    parts += [band(2.678, .056, .012, .034, 1, .3), band(2.752, .060, -.018, .052, 2, 1.9), band(2.826, .058, .014, .040, 5, 4.0), band(2.882, .034, -.010, .026, 7, 2.6)]

    def at(x, z, off):
        q, _ = raycast(f, A(x, -.13, z)[None], A(0, -1, 0)[None], .9)
        return tuple(q[0] + f.grad(q)[0] * (.052 + off))
    X = .285
    # long tail: over the top of the belt, pinched, then thrown out to the side and back
    parts.append(ribbon([(*at(X - .03, 2.86, -.03), .070, 1, .2, .1), (*at(X - .005, 2.90, .035), .078, 1, .3, .15), (*at(X + .02, 2.84, .066), .080, 1, .35, .2), (*at(X + .05, 2.72, .060), .085, 1, .45, .3),
                         (.430, -.400, 2.560, .115, .95, .40, .45), (.540, -.270, 2.380, .160, .85, .35, .60), (.690, -.060, 2.200, .200, .70, .30, .75), (.860, .200, 2.060, .230, .55, .25, .85), (1.030, .480, 1.930, .250, .45, .20, .90),
                         (1.170, .740, 1.760, .250, .55, .10, .80), (1.240, .920, 1.540, .225, .80, -.05, .55), (1.235, .980, 1.320, .170, .95, -.15, .25), (1.170, .960, 1.150, .100, 1, -.2, .0)], 170, 27, .018, .024, 4, .10, 7.0))
    # second, shorter fold that peeks out under it
    parts.append(ribbon([(*at(X + .06, 2.74, .02), .06, 1, .4, .2), (.440, -.370, 2.540, .085, 1, .5, .3), (.560, -.220, 2.330, .120, .85, .45, .5), (.700, .010, 2.130, .140, .7, .4, .6), (.830, .240, 1.990, .130, .6, .4, .7), (.930, .420, 1.920, .070, .6, .4, .7)], 90, 15, .016, .018, 9, .08, 5.0))
    # the tuck that holds the tail
    parts.append(ribbon([(*at(X - .085, 2.800, -.03), .030, 0, 0, 1), (*at(X - .060, 2.812, .045), .046, 0, .1, 1), (*at(X - .010, 2.822, .100), .054, 0, .1, 1), (*at(X + .045, 2.818, .104), .054, 0, .1, 1), (*at(X + .080, 2.800, .060), .044, .1, .1, 1), (*at(X + .095, 2.786, -.03), .028, .1, .1, 1)], 46, 15, .030, .008, 8))
    return merge(parts)


# ------------------------------------------------------------------ HAT
HC = A(0, .470, 3.380)
HAX = norm(A(0, .955, .295))


def lathe(prof, nu, R, c, disp=None):
    a = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    V = []
    for j, (r, h) in enumerate(prof):
        rr = r * np.ones(nu)
        hh = h * np.ones(nu)
        if disp is not None:
            dr, dh = disp(j, a)
            rr, hh = rr + dr, hh + dh
        V.append(c + np.stack([np.cos(a) * rr, np.sin(a) * rr, hh], 1) @ R)
    return np.concatenate(V), grid_faces(nu, len(prof), True)


def hat():
    R = frame(HAX, (1, 0, 0))
    outer = np.array([(.012, .345), (.10, .340), (.19, .315), (.262, .250), (.303, .150), (.318, .040), (.325, .004), (.350, -.008), (.42, -.020), (.475, -.034), (.505, -.050)])
    inner = np.array([(.512, -.062), (.503, -.072), (.47, -.060), (.42, -.046), (.35, -.034), (.306, -.020), (.295, .040), (.282, .145), (.243, .232), (.176, .292), (.095, .316), (.012, .322)])
    po = spline(outer, 250)
    arc = np.r_[0, np.cumsum(np.linalg.norm(np.diff(po, axis=0), axis=1))]
    pi_ = spline(inner, 46)
    prof = np.r_[po, pi_]
    nrm = np.gradient(po, axis=0)
    nrm = norm(np.stack([-nrm[:, 1], nrm[:, 0]], 1))
    if nrm[10, 1] < 0:
        nrm = -nrm
    pitch = .0285

    def disp(j, a):
        if j >= len(po):
            k = j - len(po)
            w = np.exp(-k / 5)
            return .007 * np.sin(5 * a + 1) * w + .0015 * np.sin(23 * a) * w, .012 * np.sin(3 * a + .5) * w
        s = arc[j]
        ring = int(s / pitch)
        g = np.abs(np.sin(np.pi * s / pitch)) ** .5                         # plaited rows, deep seams
        w = .0055 * g - .004 + .0012 * np.sin(a * (26 + 5 * ring) * .5 + ring * 2.1) * g
        e = smooth(arc[-1] - .16, arc[-1], s)
        return nrm[j, 0] * w + (.007 * np.sin(5 * a + 1) + .0015 * np.sin(23 * a)) * e, nrm[j, 1] * w + .012 * np.sin(3 * a + .5) * e
    V, F = lathe(prof, 144, R, HC, disp)
    n = len(prof)
    F = F + cap_faces(0, 144, True) + cap_faces((n - 1) * 144, 144, False)
    uv = np.concatenate([grid_uv(144, n, True), np.full(((144 - 2) * 4, 2), .001)])
    F, uv, _, _ = orient(V, F, uv)
    b = np.array([(.3245, .010), (.3290, .014), (.3275, .050), (.3200, .096), (.3140, .101), (.305, .100), (.311, .050), (.316, .010)])
    bp = spline(np.r_[b, b[:1]], 30)[:-1]
    VB, FB = lathe(bp, 120, R, HC, lambda j, a: (.0022 * np.sin(3 * a + j * .3), .002 * np.sin(4 * a)))
    nb = len(bp)
    FB += [((nb - 1) * 120 + i, (nb - 1) * 120 + (i + 1) % 120, (i + 1) % 120, i) for i in range(120)]
    uvb = np.tile([[0, 0], [1, 0], [1, 1], [0, 1]], (len(FB), 1)).astype(float)
    FB, uvb, _, _ = orient(VB, FB, uvb)
    return (V, F, uv), (VB, FB, uvb)


# ------------------------------------------------------------------ SANDALS (left foot, +x)
def sandal():
    from head import closed
    FD, FS, G0 = B_.FD, B_.FS, B_.G0
    O = closed([(-.262, 0), (-.215, .098), (-.09, .130), (.08, .136), (.27, .190), (.44, .222), (.585, .175), (.655, .050), (.640, -.085), (.555, -.190), (.42, -.226), (.25, -.190), (.07, -.138), (-.09, -.126), (-.215, -.096)], 96)
    c = O.mean(0)
    parts = []

    def slab(z0, z1, grow, seed):
        rings = []
        ph = np.linspace(0, 2 * np.pi, 96, endpoint=False)
        w = .004 * np.sin(7 * ph + seed) + .003 * np.sin(17 * ph + seed * 2)
        for z, k in ((z0, -.060), (z0, -.016), (z0 + .006, -.004), (z0 + .016, .0), ((z0 + z1) / 2, .003), (z1 - .014, .0), (z1 - .005, -.004), (z1, -.016), (z1, -.060)):
            d = norm(O - c)
            q = O + d * (grow + k + w)[:, None]
            rings.append(G0 + FD * q[:, :1] + FS * q[:, 1:] + A(0, 0, 1) * z)
        V = np.concatenate(rings)
        F = grid_faces(96, len(rings), True) + cap_faces(0, 96, True) + cap_faces((len(rings) - 1) * 96, 96, False)
        uv = np.stack([.5 + ((V - G0) @ FD - .2) / 1.1, .5 + ((V - G0) @ FS) / 1.1], 1)[np.array(F).ravel()]
        F, uv, _, _ = orient(V, F, uv)
        return V, F, uv
    under, top = slab(.0, .030, -.010, 1.0), slab(.026, .100, .0, 2.2)
    sole = merge([top])

    f = B_.leg_field()

    def over(pts, lift):
        """plan points (along, across) laid on the foot; z from a ray straight down."""
        q = spline(np.array(pts, float), 40)
        P = G0 + FD * q[:, :1] + FS * q[:, 1:2]
        X, ok = raycast(f, P + A(0, 0, .085), np.tile([0, 0, 1.], (40, 1)), .5, n=160)
        z = np.where(ok, X[:, 2], .09)
        z = np.maximum(z + lift, .085)
        P[:, 2] = z
        for _ in range(12):
            P[1:-1, 2] = np.maximum(P[1:-1, 2], (P[:-2, 2] + P[2:, 2]) / 2)
        for _ in range(14):
            P[1:-1] = P[1:-1] * .5 + (P[:-2] + P[2:]) * .25
        return P
    straps = []
    for pts, w, t, lift in (([(.255, .204), (.275, .150), (.285, .06), (.255, -.05), (.190, -.15), (.140, -.186)], .040, .017, .016), ([(.190, .190), (.212, .140), (.222, .05), (.195, -.05), (.135, -.14), (.085, -.172)], .022, .015, .014),
                            ([(.560, .082), (.500, .074), (.420, .040), (.330, -.040), (.230, -.135), (.165, -.190)], .021, .015, .018)):
        P = over(pts, lift)
        P[0, 2] = min(P[0, 2], .10)
        P[-1, 2] = .088
        straps.append(sweep(path(P, 54), np.full(54, t), np.full(54, w), 12, up=(0, 0, 1), section=lambda a, s: 1 + .10 * np.cos(4 * a)))
    V, F, uv = merge(straps)
    F, uv, _, _ = orient(V, F, uv)
    return sole, under, (V, F, uv)


def cord():
    """the hat's string: round the neck, tied in a small bow on the chest."""
    V, F = B_.torso()[:2]
    tree = BVHTree.FromPolygons(V.tolist(), [tuple(map(int, q)) for q in F])
    hit = lambda o, d: np.array([tree.ray_cast(a, b)[0] for a, b in zip(o.tolist(), np.broadcast_to(d, o.shape).tolist())], float)

    def lay(x, z, gap):
        return hit(np.stack([x, 0 * x - 1, z], 1), np.array([0., 1, 0])) - [0, gap, 0]
    th = np.linspace(0, np.pi, 40)
    z = 3.985 - .255 * smooth(1.35, np.pi, th) ** 1.2
    d = np.stack([np.sin(th), np.cos(th), 0 * th], 1)
    P = hit(np.stack([0 * th, 0 * th - .05, z], 1) + d * .6, -d)
    P = P + d * .016
    parts = []
    r = lambda n, a=.0105: np.full(n, a) * np.interp(np.linspace(0, 1, n), [0, .03, .97, 1], [.5, 1, 1, .5])
    for s in (1, -1):
        parts.append(sweep(path(P * [s, 1, 1], 70), r(70), r(70), 10, up=(0, 0, 1)))
        q = path([(.004 * s, 3.728), (.050 * s, 3.762), (.092 * s, 3.748), (.096 * s, 3.712), (.055 * s, 3.700), (.004 * s, 3.726)], 50)
        L = lay(q[:, 0], q[:, 1], .020)
        parts.append(sweep(L, r(50, .0095), r(50, .0095), 10, up=(0, -1, 0)))
        q = path([(.004 * s, 3.724), (.022 * s, 3.680), (.030 * s, 3.630), (.052 * s, 3.585)], 30)
        L = lay(q[:, 0], q[:, 1], .018)
        parts.append(sweep(L, r(30, .0090), r(30, .0090), 10, up=(0, -1, 0)))
    k = lay(np.array([-.016, 0, .016]), np.array([3.728, 3.730, 3.728]), .026)
    parts.append(sweep(path(k, 12), np.interp(np.linspace(0, 1, 12), [0, .5, 1], [.008, .019, .008]), np.interp(np.linspace(0, 1, 12), [0, .5, 1], [.008, .019, .008]), 12, up=(0, 0, 1)))
    V, F, uv = merge(parts)
    F, uv, _, _ = orient(V, F, uv)
    return V, F, uv


def build():
    out = {}
    jk, G = jacket()
    out["jacket"] = part(jk, grid=G)
    sl = sleeve()
    out["sleeve_L"], out["sleeve_R"] = part(sl), part(mirror(*sl))
    out["button"] = part(buttons(G))
    out["trousers"] = part(trousers())
    out["cord"] = part(cord())
    ax = norm(LEG_B - LEG_A)
    nl = norm(A(0, 0, -1) * .66 + ax * .34)
    fl = fur_ring(LEG_B + ax * .005, nl, .262, .305, .098, .128, 30, 5, 1, .112)
    out["fur_leg_L"], out["fur_leg_R"] = part(fl), part(mirror(*fl))
    fd = norm(B_.WR - B_.EL)
    fa = fur_ring(CUFF + fd * .030, fd, .158, .154, .046, .062, 20, 4, 5, .070)
    out["fur_arm_L"], out["fur_arm_R"] = part(fa), part(mirror(*fa))
    out["sash"] = part(sash())
    h, b = hat()
    out["hat"], out["band"] = part(h), part(b)
    so, un, st = sandal()
    for n, g in (("sandal", so), ("outsole", un), ("strap", st)):
        out[n + "_L"], out[n + "_R"] = part(g), part(mirror(*g))
    return out
