"""Smoke formations and the pieces that only the written brief asks for (straw hat, rope).  python extras.py [smokeL] [smokeR] [hat] [rope]"""
import sys
from kit import *
import anatomy as an, wear

# control points (x, y, z, radius) of the character's left-hand side, read off the front and side panels; second list: extra lobes
STRANDS = [
    # main plume: climbs over the shoulder, its tail runs down the front of the sleeve
    ([(2.72, 2.35, 11.45, .30), (2.86, 2.50, 11.15, .27), (2.98, 2.50, 10.84, .25), (3.16, 2.30, 10.52, .36), (3.02, 1.55, 10.42, .36), (2.78, .72, 10.16, .35), (2.60, .08, 9.72, .33), (2.66, -.14, 9.30, .28), (2.98, -.16, 9.00, .24), (3.34, -.06, 8.76, .19), (3.46, -.10, 8.48, .13), (3.30, -.20, 8.22, .07), (3.28, -.26, 8.05, .02)],
     [(2.86, 2.75, 11.50, .28), (2.30, 2.05, 11.20, .30), (3.02, 2.80, 11.20, .26), (2.50, 1.90, 11.42, .30), (2.62, 2.65, 11.66, .17), (3.34, 2.60, 10.34, .30)]),
    # side branch: folds over the outer shoulder, then drifts back towards the second plume
    ([(3.28, 2.45, 10.98, .05), (3.56, 2.62, 10.86, .17), (3.92, 2.66, 10.52, .25), (4.02, 2.30, 10.10, .26), (3.98, 1.66, 9.84, .27), (4.16, 1.10, 9.50, .27), (4.34, 1.18, 9.10, .25), (4.52, 1.75, 8.82, .22), (4.62, 2.35, 8.58, .20), (4.62, 2.85, 8.36, .21), (4.70, 3.30, 8.26, .18)],
     [(4.02, 2.78, 10.28, .22), (4.30, 1.0, 9.34, .22)]),
    # second plume: hooks over behind the elbow and snakes down behind the forearm
    ([(4.34, 2.35, 9.34, .03), (4.48, 2.80, 9.42, .17), (4.70, 3.32, 9.36, .30), (4.86, 3.80, 9.05, .33), (4.92, 4.00, 8.62, .27), (4.84, 3.86, 8.22, .30), (4.70, 3.42, 8.16, .26), (4.84, 3.16, 7.92, .24), (5.05, 3.26, 7.58, .23), (5.22, 3.56, 7.24, .20), (5.42, 3.72, 6.86, .21), (5.50, 3.56, 6.46, .24), (5.46, 3.16, 6.24, .21), (5.50, 2.92, 5.90, .23), (5.46, 2.84, 5.52, .28), (5.36, 2.70, 5.22, .18)],
     [(4.95, 4.12, 8.30, .24), (4.78, 3.55, 9.22, .30), (5.52, 2.72, 5.48, .22), (5.56, 3.66, 6.62, .20), (5.0, 3.04, 7.74, .22)]),
    # thin wisp that loops over the forearm
    ([(4.96, 3.05, 7.86, .17), (5.22, 2.40, 7.80, .19), (5.14, 1.50, 7.76, .18), (4.74, .62, 7.72, .17), (4.20, .14, 7.56, .16), (3.94, .00, 7.28, .145), (4.16, -.08, 7.10, .14), (4.56, .04, 7.20, .13), (4.96, .42, 7.10, .11), (5.28, .95, 6.94, .07), (5.46, 1.45, 6.88, .015)], []),
    ([(4.74, 3.05, 8.05, .15), (4.90, 2.92, 7.60, .19), (5.08, 2.66, 7.28, .20), (5.18, 2.28, 7.44, .18), (5.20, 1.84, 7.32, .11), (5.18, 1.36, 7.20, .015)], []),
    # the same plume seen from behind: over the back of the sleeve into the armpit
    ([(3.02, 2.55, 10.78, .20), (2.98, 2.72, 10.34, .28), (2.72, 2.80, 9.92, .32), (2.86, 2.86, 9.46, .30), (3.36, 2.82, 9.12, .25), (3.60, 2.76, 8.76, .21), (3.34, 2.70, 8.42, .16), (3.00, 2.66, 8.12, .10), (2.82, 2.60, 7.86, .02)], [(2.58, 2.70, 9.74, .24)]),
    # drift between the arm and the back
    ([(3.45, 2.70, 7.40, .02), (3.06, 2.90, 6.86, .16), (2.74, 2.95, 6.34, .22), (2.66, 2.85, 5.78, .28), (3.02, 2.72, 5.38, .30), (3.50, 2.62, 5.26, .24), (3.95, 2.70, 5.50, .10)], [(2.62, 2.80, 6.05, .24), (3.20, 2.62, 5.24, .26)]),
]


def obstacles():
    J, R = wear.jacket_field(), an.Arm()
    sl = Cone(wear.SL[0], wear.SL[1], 1.02, 1.06)
    return lambda P: np.minimum(np.minimum(J(P), sl(P)), R(P))


def strand(pts, lobes, seed, mir):
    """two tubes that wind around each other and melt together, plus rounded lobes."""
    from scipy.ndimage import gaussian_filter1d as g1
    r = np.random.RandomState(seed + 31 * mir); pts = np.array(pts, float); lobes = np.array(lobes, float).reshape(-1, 4); lobes[:, 3] *= 1.20; pts[:, 3] *= 1.24 if seed < 3 else 1.10
    if mir: pts[:, :3] += r.normal(0, .07, (len(pts), 3)) * np.minimum(1, pts[:, 3:] * 4); pts[:, 3] *= 1 + r.normal(0, .06, len(pts)); lobes[:, :3] += r.normal(0, .07, (len(lobes), 3))
    C = spline(pts, 130); C[:, 3] = np.maximum(C[:, 3], .012); ob = obstacles()
    for _ in range(3):                                                                     # rest on the cloth and the arm, never inside
        d = ob(C[:, :3]); g = norm(np.stack([ob(C[:, :3] + o) - ob(C[:, :3] - o) for o in np.eye(3) * 4e-3], 1)); push = np.maximum(C[:, 3] * .80 - d, 0)
        C[:, :3] += g1(g * push[:, None], 2.5, axis=0)
    T, N, B = transport(C[:, :3], (.3, -1, .2)); L_ = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C[:, :3], axis=0), axis=1))]; k = C[:, 3]
    f = Sculpt(); w = L_ * 1.9 + r.rand() * 6; off = (N * np.cos(w)[:, None] + B * np.sin(w)[:, None]) * k[:, None]
    f.add(Wire(C[:, :3] + off * .36, k * .80), 0); f.add(Wire(C[:, :3] - off * .50, k * (.60 + .10 * np.sin(L_ * 2.2 + seed))), .045)
    s, side = .3, 1
    while s < L_[-1] - .3:                                                                  # soft swellings on alternating sides
        i = np.searchsorted(L_, s); q = C[i]; a = w[i] + np.pi / 2 * side + r.uniform(-.4, .4); o = N[i] * np.cos(a) + B[i] * np.sin(a)
        if q[3] > .16: f.add(Ell(q[:3] + o * q[3] * r.uniform(.34, .52), (q[3] * r.uniform(.72, .86),) * 3), .30 * q[3])
        s += max(q[3], .15) * r.uniform(1.7, 2.8); side = -side
    for q in lobes: f.add(Ell(q[:3], (q[3],) * 3), .22 * q[3])
    P = np.concatenate([C[:, :3], lobes[:, :3]]) if len(lobes) else C[:, :3]
    return f, P.min(0) - .6, P.max(0) + .6


def smoke(mir):
    P = []
    for i, (st, lb) in enumerate(STRANDS):
        f, lo, hi = strand(st, lb, i, mir); q = np.array(st); n = int(95 * np.linalg.norm(np.diff(q[:, :3], axis=0), axis=1).sum() * (.25 / q[:, 3].mean()) ** .5 + 60)
        P.append(sculpt(f, lo, hi, .034, n, 1, uv=True))
    P = [(V, F, u * [.25, .5] + [(i % 4) / 4, (i // 4) * .5]) for i, (V, F, u) in enumerate(P)]; m = merge(P)
    return mirror_mesh(*m) if mir else m


# ------------------------------------------------------------------ straw hat, hanging on the back from its cord
HATC = A(0, 2.62, 9.15); HATN = norm(A(0, 1, .16))                                         # crown axis points backwards


def hat():
    X = A(1, 0, 0); Y = np.cross(HATN, X); nu = 160; a = np.linspace(0, 2 * np.pi, nu, endpoint=False); r = np.random.RandomState(2)
    prof = [(.03, .92), (.25, .915), (.50, .87), (.70, .77), (.83, .60), (.90, .38), (.93, .16), (.955, .05), (1.02, .0), (1.25, -.03), (1.55, -.07), (1.84, -.12), (1.90, -.145)]
    P = spline(np.array(prof), 90); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=1))]; n2 = np.gradient(P, axis=0); n2 = norm(np.c_[-n2[:, 1], n2[:, 0]]); n2 = n2 * np.sign(n2[0, 1]); rows = []
    for i in range(len(P)):
        rad, h = P[i]; rib = .016 * np.abs(np.sin(np.pi * s[i] / .105)) ** .6; br = wear.ss(1.0, 1.9, rad)
        wob = br * (.060 * np.sin(2 * a + .6) + .030 * np.sin(5 * a + 1) + .012 * np.sin(13 * a)); R_ = rad + n2[i, 0] * rib + br * .02 * np.sin(23 * a + 2 * np.sin(5 * a)); rows.append(HATC + np.outer(np.cos(a) * R_, X) + np.outer(np.sin(a) * R_, Y) + (h + n2[i, 1] * rib + wob)[:, None] * HATN)
    V = np.array(rows).reshape(-1, 3); fl = (vnormals(V, grid_faces(nu, len(P), True)) @ HATN).sum() < 0; H_ = thicken(V, nu, len(P), fl)
    bp = [(.905, .42), (.925, .36), (.945, .20), (.965, .09)]; bp = spline(np.array(bp), 10); B = np.concatenate([HATC + np.outer(np.cos(a) * (q + .022), X) + np.outer(np.sin(a) * (q + .022), Y) + np.outer(np.full(nu, h), HATN) for q, h in bp]); fb = (vnormals(B, grid_faces(nu, 10, True)) * (B - HATC)).sum() < 0
    return H_, wear.thicken(B, nu, 10, .02, None, True, fb)


def thicken(V, nu, nv, fl): return wear.thicken(V, nu, nv, .045, None, True, fl)


def rope():
    """three twisted strands from the hat over the shoulders, a loop on the chest and a small knot with two ends."""
    ob = wear.jacket_field(); tr = an.torso_field(); skin = lambda P: np.minimum(Sculpt.__call__(tr, P), np.where((P[:, 2] > 10.0) | (P[:, 1] > .2), ob(P), 9))
    half_ = [(1.15, 2.20, 10.35), (1.28, 1.55, 10.95), (1.25, .95, 11.06), (1.10, .35, 10.55), (1.02, -.35, 10.15), (.80, -1.10, 9.72), (.42, -1.50, 9.32), (.0, -1.62, 9.18)]
    C = spline(np.array(half_), 120)
    for _ in range(4):
        d = skin(C); g = norm(np.stack([skin(C + o) - skin(C - o) for o in np.eye(3) * 4e-3], 1)); C = C + g * np.maximum(.060 - d, 0)[:, None]; C[1:-1] = (C[:-2] + 2 * C[1:-1] + C[2:]) / 4
    C = np.concatenate([C, C[:-1][::-1] * [-1, 1, 1]]); C = spline(C, 420); P = []

    def twist(C, R, turns, n=3, nu=9):
        T, N, B = transport(C, (0, -1, .1)); L_ = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
        for k in range(n):
            w = L_ * turns + k * 2 * np.pi / n; P.append(tube(C + (N * np.cos(w)[:, None] + B * np.sin(w)[:, None]) * R * .55, R * .60, nu, (0, -1, .1)))
    twist(C, .052, 17.0); i = 232; c = C[i]; dn = norm(A(.05, -.25, -1))
    twist(spline([c + A(-.10, -.02, .05), c + A(-.02, -.10, .07), c + A(.07, -.07, .0), c + A(.01, -.08, -.08), c + A(-.07, -.05, -.02)], 50), .048, 17.0)
    for s in (-1, 1): e = project_out(skin, spline([c + A(0, -.06, -.03), c + A(.07 * s, -.10, -.17), c + A(.10 * s, -.06, -.34)], 40), .055); twist(e, .046, 17.0)
    return wear.fix(merge(P))


def project_out(f, C, m):
    for _ in range(3): d = f(C); g = norm(np.stack([f(C + o) - f(C - o) for o in np.eye(3) * 4e-3], 1)); C = C + g * np.maximum(m - d, 0)[:, None]
    return C


if __name__ == "__main__":
    w = sys.argv[1:] or ["smokeL", "smokeR", "hat", "rope"]; bpy.ops.wm.read_factory_settings(use_empty=True)
    if "smokeL" in w: save("smokeL", *smoke(False))
    if "smokeR" in w: save("smokeR", *smoke(True))
    if "hat" in w: h, b = hat(); save("hat", *h); save("hatband", *b)
    if "rope" in w: save("rope", *rope())
