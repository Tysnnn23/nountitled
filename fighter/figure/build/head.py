"""Head, ears, eyes with inked contour, teeth, hair.  python head.py [head] [face] [hair]"""
import sys
from kit import *

px = lambda u, v: np.array([(u - 670) / 100, (1208 - v) / 100])
zoom = lambda P: np.array([px(540 + a / 3, b / 3) for a, b in P])                    # 6x crop of the face in the front panel


def closed(pts, n):
    """closed Catmull-like resample, n points."""
    from scipy.interpolate import CubicSpline
    P = np.array(list(pts) * 3, float); m = len(pts)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1) ** .5)]
    C = CubicSpline(s, P)(np.linspace(s[m], s[2 * m], 30 * n + 1)); a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
    u = np.linspace(0, a[-1], n + 1)[:-1]
    return np.stack([np.interp(u, a, C[:, i]) for i in range(2)], 1)


# outlines on the character's left side (x > 0), going round
WHITE = [(.118, 10.715), (.175, 10.748), (.255, 10.792), (.350, 10.838), (.392, 10.800), (.398, 10.740), (.362, 10.668), (.285, 10.628), (.200, 10.642), (.145, 10.676)]
INK = [(.045, 10.722), (.140, 10.770), (.250, 10.835), (.448, 10.955), (.452, 10.860), (.446, 10.745), (.400, 10.645), (.290, 10.596), (.185, 10.610), (.105, 10.660)]
MOUTH = [(0, 10.487), (.14, 10.494), (.27, 10.512), (.335, 10.480), (.350, 10.395), (.325, 10.300), (.25, 10.262), (.12, 10.262), (0, 10.266),
         (-.12, 10.262), (-.25, 10.262), (-.325, 10.300), (-.350, 10.395), (-.335, 10.480), (-.27, 10.512), (-.14, 10.494)]


WHITE = [(.265 + (x - .258) * .80, z + .018) for x, z in WHITE]; INK = [(.252 + (x - .248) * .84, z + .016) for x, z in INK]
SOCKET = [tuple((A(*a) * .45 + A(*b) * .55)) for a, b in zip(WHITE, INK)]


def ndi(a):
    from scipy.ndimage import gaussian_filter1d
    return gaussian_filter1d(a, 1.0, mode='wrap')


class Prism:
    """2-D outline (x, z) extruded along y; negative inside."""
    def __init__(s, pts, ymax): s.p, s.y = closed(pts, 90), ymax
    def __call__(s, P):
        q = P[:, [0, 2]]; d = np.full(len(q), 9.); ins = np.zeros(len(q), bool); near = (np.abs(q[:, 0]) < .6) & (np.abs(q[:, 1] - 10.6) < .55) & (P[:, 1] < s.y + .2)
        if near.any():
            k = q[near]; A_, B_ = s.p, np.roll(s.p, -1, 0); dd = np.full(len(k), 9.); ii = np.zeros(len(k), bool)
            for a, b in zip(A_, B_):
                ab = b - a; t = np.clip((k - a) @ ab / (ab @ ab), 0, 1); dd = np.minimum(dd, np.linalg.norm(k - a - t[:, None] * ab, axis=1))
                c = (a[1] > k[:, 1]) != (b[1] > k[:, 1]); ii ^= c & (k[:, 0] < (b[0] - a[0]) * (k[:, 1] - a[1]) / (b[1] - a[1] + 1e-12) + a[0])
            d[near] = dd; ins[near] = ii
        return np.maximum(np.where(ins, -d, d), P[:, 1] - s.y)


def face_base():
    """skin without the mouth opening."""
    f = Sculpt(mirror=True)
    f.add(Ell((0, .03, 11.02), (.575, .78, .60)), 0)
    f.add(Ell((0, -.20, 10.74), (.515, .665, .54), p=2.4), .10)
    f.add(Cone((.385, -.08, 10.47), (.155, -.67, 10.215), .135, .130), .09)                          # jaw line
    f.add(Ell((0, -.745, 10.205), (.215, .135, .120)), .07)                                          # chin
    f.add(Ell((0, -.52, 10.38), (.395, .36, .23), p=2.3), .10)                                        # muzzle
    f.add(Ell((.335, -.58, 10.53), (.175, .22, .16)), .10)                                            # cheekbone
    f.add(Ell((0, -.44, 11.00), (.455, .46, .36)), .12)                                               # forehead
    f.add(Cone((.045, -.875, 10.765), (.40, -.665, 11.00), .060, .050), .08)                       # scowling brow ridge
    f.cut(Ell((.255, -1.00, 10.735), (.175, .175, .115), frame(A(-.45, 0, 1), A(1, 0, 0))), .05)    # sockets
    f.add(Cone((0, -.865, 10.76), (0, -.930, 10.600), .038, .044), .05)                             # nose: short, blunt
    f.add(Ell((0, -.950, 10.578), (.052, .056, .042)), .03)
    f.add(Ell((.052, -.900, 10.566), (.032, .044, .032)), .025)
    f.cut(Ell((.030, -.930, 10.534), (.016, .028, .014)), .014)
    # angry folds: between the brows, beside the nose, over the lip corner
    f.cut(Cone((.030, -.960, 10.79), (.055, -.93, 10.93), .007, .004), .035)
    f.cut(Wire([(.095, -.930, 10.580), (.20, -.880, 10.560), (.32, -.79, 10.530), (.405, -.69, 10.45), (.42, -.64, 10.34)], [.006, .012, .014, .012, .004]), .05)
    f.cut(Cone((0, -.905, 10.215), (.15, -.87, 10.205), .012, .006), .05)                          # fold under the lower lip
    f.cut(Ell((0, -.20, 10.02), (.33, .42, .10)), .05)                                              # underside of the jaw
    return f


def lip_line(f, n=72, grow=1.0):
    c = A(0, 10.385); q = c + (closed(MOUTH, n) - c) * grow
    Y = raycast(f, np.stack([q[:, 0], 0 * q[:, 0] - .2, q[:, 1]], 1), np.tile([0, -1., 0], (n, 1)), 1.2)[0][:, 1]
    return np.stack([q[:, 0], Y, q[:, 1]], 1)


def head_field():
    f = face_base(); q = lip_line(f, 60, 1.07); q = np.r_[q, q[:1]]
    f.mirror = False                                                                                 # symmetric parts first, then the lips
    g = Sculpt(mirror=True); g.ops = f.ops
    class M:
        def __call__(s, P): return g(P)
    h = Sculpt(); h.add(M(), 0); h.add(Wire(q + A(0, .012, 0), .034), .035); h.cut(Prism(MOUTH, -.42), .012)
    for s in (1, -1): h.cut(Prism([(x * s, z) for x, z in SOCKET], -.60), .008)
    return h


def ear():
    """left ear as its own piece, sunk into the side of the head."""
    R = frame(A(.10, .28, 1), A(1, .42, 0)); c = A(.575, -.095, 10.745)
    w = lambda u, v, z: c + R.T @ A(u, v, z)
    f = Sculpt(); f.add(Ell(w(0, 0, .02), (.085, .125, .195), R), 0)
    rim = [w(.07, .13 * np.cos(a) * (1.0 if np.sin(a) > -.3 else .8), .02 + .195 * np.sin(a)) for a in np.linspace(-2.2, 2.75, 16)]
    f.cut(Ell(w(.10, -.005, .035), (.060, .082, .135), R), .03)
    f.add(Wire(rim, np.r_[.018, np.full(14, .031), .018]), .02)
    f.add(Wire([w(.055, .02, -.10), w(.062, .055, 0), w(.058, .035, .10)], [.016, .024, .012]), .025)
    f.add(Ell(w(.02, -.045, -.15), (.05, .065, .06), R), .04)
    f.add(Ell(w(.03, -.105, -.01), (.035, .03, .045), R), .02)
    return f


def surf_y(f, q):
    return raycast(f, np.stack([q[:, 0], 0 * q[:, 0] - .2, q[:, 1]], 1), np.tile([0, -1., 0], (len(q), 1)), 1.2)[0][:, 1]


def eye():
    """eyeball patch with planar uv + inked contour ring, both for the left eye."""
    n = 64; W, I = closed(WHITE, n), closed(INK, n); c = W.mean(0)
    I = np.stack([ndi(I[:, 0]), ndi(I[:, 1])], 1)
    ball = Sculpt().add(Ell((.255, -.56, 10.725), (.30, .225, .26)), 0); by = lambda q: surf_y(ball, q)
    rings = [c + (W - c) * r for r in np.linspace(.04, 1.06, 15)]
    V = np.concatenate([np.stack([r[:, 0], by(r), r[:, 1]], 1) for r in rings]); F = grid_faces(n, len(rings), True)
    m = len(V); V = np.r_[V, [A(c[0], by(c[None])[0], c[1])]]; capF = [[m, (i + 1) % n, i, m] for i in range(n)]
    # centre fan as quads (pairs)
    cap = np.array([[m, (i + 2) % n, i + 1, i] for i in range(0, n, 2)]); F = np.concatenate([F, cap])
    F = F[:, ::-1] if vnormals(V, F)[:, 1].mean() > 0 else F
    uv = (V[F.ravel()][:, [0, 2]] - (.255 - .25, 10.725 - .25)) / .5
    skin = face_base(); iy, oy = by(W), surf_y(skin, I); P = []
    for t, lift in ((-.14, .030), (0, -.006), (.12, -.022), (.5, -.022), (.88, -.014), (1.0, -.004), (1.06, .03)):
        q = W + (I - W) * t; P.append(np.stack([q[:, 0], iy + (oy - iy) * np.clip(t, 0, 1) + lift, q[:, 1]], 1))
    R = np.concatenate(P); G = grid_faces(n, len(P), True); G = G[:, ::-1] if vnormals(R, G)[:, 1].mean() > 0 else G
    return (V, F, uv), (R, G, grid_uv(n, len(P), True))


def superquad(c, r, R, p=3.2, n=6):
    """rounded box from a subdivided cube: clean quads, no poles."""
    u = np.linspace(-1, 1, n + 1); V, F = [], []
    for ax in range(3):
        for sg in (-1, 1):
            a, b = np.meshgrid(u, u, indexing="ij"); q = np.zeros((n + 1, n + 1, 3)); q[..., ax] = sg; q[..., (ax + 1) % 3] = a; q[..., (ax + 2) % 3] = b
            o = len(V) * (n + 1) ** 2; V.append(q.reshape(-1, 3)); i, j = np.meshgrid(np.arange(n), np.arange(n), indexing="ij"); i, j = i.ravel(), j.ravel()
            g = o + np.stack([i * (n + 1) + j, (i + 1) * (n + 1) + j, (i + 1) * (n + 1) + j + 1, i * (n + 1) + j + 1], 1); F.append(g if sg > 0 else g[:, ::-1])
    V, F = np.concatenate(V), np.concatenate(F); V = V / (np.abs(V) ** p).sum(1, keepdims=True) ** (1 / p)
    k, inv = np.unique(np.round(V, 6), axis=0, return_inverse=True); F = inv.ravel()[F]
    return A(*c) + (k * r) @ R, F


def teeth():
    T, mid = [], 10.382
    b = face_base(); xs_ = np.linspace(0, .34, 9); ys_ = surf_y(b, np.stack([xs_, 0 * xs_ + mid], 1)); cf = np.polyfit(np.r_[xs_, -xs_], np.r_[ys_, ys_], 4)
    arch = lambda x: np.polyval(cf, x); slope = lambda x: np.polyval(np.polyder(cf), x)
    for row, xs, ws in ((1, [.060, .178, .278, .345], [.062, .060, .046, .030]), (-1, [.054, .158, .254, .322], [.056, .052, .048, .028])):
        for x, w in zip(xs, ws):
            for s in (1, -1):
                sl = slope(x) * s; R = norm(np.array([[1, sl, 0], [-sl, 1, 0], [0, 0, 1.]])); h = .072 if row > 0 else .066
                V, F = superquad((x * s, arch(x) + (.010 if row < 0 else 0) + .098, mid + row * h * 1.0 + .010 * (x / .3) ** 2 * (row > 0)), (w, .055, h), R, 5.0, 5); T.append((V, F, None))
    M = merge(T)
    # dark mouth interior: a shallow bowl behind the teeth
    q = lip_line(face_base(), 48, 1.10); rows = [q * [s, 1, 1] * 1.0 for s in (1,)]; c = A(0, 0, 10.385); V = []
    for s, dy in ((1.0, .075), (.9, .17), (.6, .24), (.2, .25)): V.append(np.stack([q[:, 0] * s, q[:, 1] * (1 if s > .95 else .9) + dy, c[2] + (q[:, 2] - c[2]) * s], 1))
    B = np.concatenate(V); G = grid_faces(48, 4, True); e = 3 * 48; cap = np.array([[e + i, e + i + 1, e + 47 - i - 1, e + 47 - i] for i in range(23)]); G = np.concatenate([G, cap])
    G = G[:, ::-1] if vnormals(B, G)[:, 1].mean() > 0 else G
    return M, (B, G, None)


# ------------------------------------------------------------------ hair
SK = A(0, .03, 11.0)
#       root                 tip                  width  belly (how far it swells outwards)
LOCKS = [
    # front row, off the hairline
    ((.00, -.82, 11.16), (.00, -.47, 12.00), .205, .30), ((.13, -.80, 11.24), (.66, -.52, 11.77), .20, .24), ((.24, -.76, 11.27), (.35, -.44, 11.90), .16, .24),
    ((.33, -.70, 11.25), (.93, -.30, 11.43), .18, .18), ((.43, -.58, 11.17), (1.01, -.08, 11.20), .16, .14), ((.49, -.40, 11.15), (.97, .10, 11.09), .14, .10),
    # second row
    ((.12, -.52, 11.50), (.22, -.20, 11.97), .22, .14), ((.34, -.48, 11.46), (.80, -.08, 11.72), .22, .14), ((.48, -.32, 11.34), (1.04, .18, 11.42), .20, .12), ((.54, -.16, 11.20), (1.06, .36, 11.14), .18, .10),
    # crown
    ((.00, -.26, 11.60), (.03, .12, 12.00), .24, .12), ((.25, -.20, 11.58), (.46, .22, 11.92), .23, .12), ((.46, -.05, 11.45), (.84, .48, 11.66), .22, .12), ((.58, .10, 11.24), (1.00, .70, 11.32), .20, .10), ((.56, .18, 11.02), (.96, .62, 10.92), .17, .08),
    ((.12, .08, 11.62), (.16, .58, 11.90), .24, .12), ((.34, .16, 11.52), (.54, .72, 11.76), .23, .12), ((.50, .28, 11.32), (.80, .88, 11.45), .21, .10), ((.55, .34, 11.08), (.78, .90, 11.06), .18, .08), ((.52, .36, 10.86), (.70, .84, 10.70), .15, .07),
    # back, fanning upwards above the collar
    ((.00, .42, 11.36), (.02, .86, 11.90), .26, .10), ((.23, .44, 11.26), (.40, .94, 11.72), .26, .10), ((.44, .40, 11.06), (.74, .96, 11.40), .24, .10),
    ((.11, .58, 11.06), (.17, 1.02, 11.54), .26, .09), ((.32, .55, 10.96), (.50, 1.04, 11.28), .25, .08), ((.47, .45, 10.82), (.80, .80, 11.06), .17, .08),
    ((.00, .66, 10.86), (.00, 1.07, 11.27), .20, .08), ((.22, .62, 10.78), (.33, .95, 11.05), .18, .07), ((.42, .52, 10.68), (.62, .84, 10.80), .16, .06), ((.11, .62, 10.62), (.13, .86, 10.76), .17, .06), ((.30, .54, 10.54), (.40, .84, 10.56), .15, .05),
]


def lock(root, tip, w, belly, seed, nu=16, nv=15):
    """leaf-shaped lock: lens section with a raised spine and strand grooves, tip flicked up."""
    r = np.random.RandomState(seed); root, tip = A(*root), A(*tip); d = tip - root; Ln = np.linalg.norm(d); o = norm((root + tip) / 2 - SK); o = norm(o - d * (o @ d) / (d @ d))
    root = root - norm(root - SK) * .07
    m1, m2 = root + d * .34 + o * belly * .95, root + d * .72 + o * belly * .62
    m2 = m2 - A(0, 0, .035); C = spline([root, m1, m2, tip], nv); t = np.linspace(0, 1, nv)
    wp = .92 * w * np.interp(t, [0, .14, .36, .55, .72, .87, 1], [.10, .66, 1.0, .88, .55, .23, .012]); tp = wp * np.interp(t, [0, .5, 1], [.55, .52, .70])
    T = tangents(C); N = norm(o - T * (T @ o)[:, None]); B = np.cross(T, N); a = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    ca, sa = np.cos(a), np.sin(a); ph = r.rand(3) * 6
    prof = np.where(sa > 0, .55 * np.abs(sa) + .50 * (1 - np.abs(ca)), -.55 * np.abs(sa)); gr = 1 - .10 * (.5 + .5 * np.cos(7 * a + ph[0]))          # strand grooves
    V = C[:, None] + B[:, None] * (ca[None] * wp[:, None] * 1.0)[..., None] + N[:, None] * ((prof * gr)[None] * tp[:, None] - .22 * tp[:, None] * (np.abs(ca)[None] ** 2))[..., None]
    F = grid_faces(nu, nv, True); V = V.reshape(-1, 3)
    for e in (0, (nv - 1) * nu):                                                                       # close both ends with quads
        c = np.array([[e + i, e + i + 1, e + nu - 2 - i, e + nu - 1 - i] for i in range(nu // 2 - 1)]); F = np.concatenate([F, c if e else c[:, ::-1]])
    v = norm(np.cross(V[F[:, 2]] - V[F[:, 0]], V[F[:, 3]] - V[F[:, 1]])); cen = C[np.clip((F.mean(1) // nu).astype(int), 0, nv - 1)]
    if ((V[F].mean(1) - cen) * v).sum() < 0: F = F[:, ::-1]
    x0, y0 = r.rand(2) * [.75, .0]; f = F.reshape(-1); uu = (f % nu) / nu; uu = np.where((uu == 0) & (np.repeat((F % nu).max(1) == nu - 1, 4)), 1, uu)
    return V, F, np.stack([x0 + uu * .25, (f // nu) / (nv - 1)], 1)


def cap_field():
    """hair mass on the skull; the front edge is the traced hairline."""
    f = Sculpt(mirror=True); f.add(Ell((0, .03, 11.02), (.603, .82, .632)), 0); f.add(Ell((0, .30, 10.80), (.56, .48, .50)), .1); f.add(Ell((0, -.44, 11.00), (.478, .485, .385)), .12)
    hl = np.array([(0, 11.165), (.11, 11.235), (.28, 11.250), (.40, 11.16), (.465, 11.02), (.49, 10.86), (.50, 10.72), (.52, 10.55)])
    class Face:                                                                                        # region below / in front of the hairline
        def __call__(s, P):
            x = np.abs(P[:, 0]); zl = np.interp(x, hl[:, 0], hl[:, 1]); yl = np.interp(P[:, 2], [10.4, 10.55, 10.9, 11.25], [-.30, -.33, -.34, -.34])
            return np.maximum(P[:, 2] - zl, P[:, 1] - yl)
    f.cut(Face(), .03)
    f.cut(Ell((0, -.35, 10.30), (.80, .72, .26)), .03); f.cut(Ell((.60, -.05, 10.74), (.16, .135, .23)), .02); f.add(Ell((.493, -.265, 10.80), (.045, .080, .27)), .03)                   # clears the jaw and the ear
    return f


def hair():
    P = []; r = np.random.RandomState(4)
    for i, (a, b, w, bl) in enumerate(LOCKS):
        a, b = A(*a), A(*b)
        if a[0] == 0: P.append(lock(a, b, w, bl, i)); continue
        for s in (1, -1):
            j = norm(r.randn(3)) * .045 * (1 if s < 0 else .5); P.append(lock(a * [s, 1, 1], (b + j) * [s, 1, 1], w * (1 + .1 * r.randn()), bl, i * 2 + (s > 0) + 50))
    return merge(P)


if __name__ == "__main__":
    w = sys.argv[1:] or ["head", "face", "hair", "cap"]; LV = int(os.environ.get("LEVELS", 2)); bpy.ops.wm.read_factory_settings(use_empty=True)
    if "head" in w: save("head", *sculpt(head_field(), (-.95, -1.15, 9.85), (.95, .95, 11.8), .0135, 7000, max(LV - 1, 1), mirror=False))
    if "face" in w:
        save("ear", *sculpt(ear(), (.4, -.4, 10.35), (.95, .25, 11.15), .008, 1400, 1)); e, k = eye(); save("eye", *e); save("ink", *k); t, b = teeth(); save("teeth", *t); save("mouth", *b)
    if "cap" in w: V, F, u = sculpt(cap_field(), (-.85, -.95, 10.2), (.85, 1.0, 11.9), .022, 1500, 1); save("haircap", V, F, u)
    if "hair" in w: save("hair", *hair())
