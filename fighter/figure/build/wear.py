"""Clothing.  python wear.py [jacket] [shorts] [sash] [fur] [sandal]"""
import sys
from kit import *
import anatomy as an

gauss = lambda x, w: np.exp(-(x / w) ** 2)
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def thicken(V, nu, nv, t, uv=None, wrap=False, flip=False):
    """grid sheet -> closed shell of thickness t (inner side inwards), rolled rim."""
    F = grid_faces(nu, nv, wrap); F = F[:, ::-1] if flip else F; N = vnormals(V, F); W = V - N * t; o = len(V)
    uv = grid_uv(nu, nv, wrap) if uv is None else uv; uv = uv.reshape(-1, 4, 2); uv = uv[:, ::-1] if flip else uv
    e = np.stack([F, np.roll(F, -1, 1)], -1).reshape(-1, 2); k = {}
    for q, (a, b) in enumerate(e): k.setdefault((min(a, b), max(a, b)), []).append(q)
    bd = np.array([v[0] for v in k.values() if len(v) == 1]); a, b = e[bd, 0], e[bd, 1]
    M = V - N * t / 2; n2 = 2 * o                                         # middle rim vertices pushed out a little: rounded hem
    rim = np.unique(e[bd]); cen = {}
    R1 = np.stack([b, a, a + n2, b + n2], 1); R2 = np.stack([b + n2, a + n2, a + o, b + o], 1)
    Vr = M.copy(); d = np.zeros_like(V); ed_ = norm(V[b] - V[a]); out = np.cross(ed_, N[a]); np.add.at(d, a, out); np.add.at(d, b, out); Vr[rim] += norm(d[rim]) * t * .45
    fl = uv.reshape(-1, 2); ua, ub = fl[bd], fl[(bd // 4) * 4 + (bd + 1) % 4]; ru = np.stack([ub, ua, ua, ub], 1)
    Va = np.concatenate([V, W, Vr]); Fa = np.concatenate([F, F[:, ::-1] + o, R1, R2]); U = np.concatenate([uv, uv[:, ::-1], ru, ru])
    use = np.unique(Fa); rm = np.full(len(Va), -1); rm[use] = np.arange(len(use))
    return Va[use], rm[Fa], U.reshape(-1, 2)


def curve(pts, n): return spline(np.asarray(pts, float), n)


# ------------------------------------------------------------------ jacket
#   front edge, neckline, collar edge and hem were read off the front, side and back panels
EDGE = [(2.74, .10, 6.98), (2.47, -.16, 7.22), (2.22, -.48, 7.56), (2.10, -.70, 7.96), (2.12, -.80, 8.38), (2.03, -.86, 8.78), (1.82, -.88, 9.20), (1.52, -.82, 9.68), (1.27, -.62, 10.02)]
HEM = [(2.74, .10, 6.98), (2.66, .55, 6.95), (2.42, 1.15, 6.96), (1.75, 1.62, 7.02), (.90, 1.82, 7.14), (0, 1.86, 7.20)]
NECK = [(1.27, -.62, 10.02), (1.42, -.14, 10.18), (1.38, .42, 10.26), (1.05, .95, 10.28), (.55, 1.20, 10.28), (0, 1.27, 10.28)]
COLLAR = [(1.79, -.08, 10.64), (1.78, .18, 10.74), (1.62, .52, 10.84), (1.22, .86, 10.94), (.62, 1.06, 11.00), (0, 1.12, 11.02)]
JC = A(0, .40, 8.35)
SL = A(2.68, .98, 9.06), A(3.20, 1.17, 8.34)                     # sleeve axis: shoulder ball -> cuff


def jacket_field():
    f = Sculpt(mirror=True)
    f.add(Ell((0, .18, 8.55), (2.42, 1.72, 1.95), p=2.4), 0); f.add(Ell((0, .30, 7.15), (2.62, 1.52, 1.15), p=2.6), .5)
    f.add(Ell((.95, 1.38, 9.15), (.95, .62, .85)), .35)
    f.add(Cone((0, .70, 9.75), (2.0, .92, 9.42), .74, .74), .4)
    f.add(Ell(SL[0], (1.0, 1.0, .99)), .25)
    f.cut(Cone(A(3.05, 1.08, 8.55), A(3.62, 1.42, 7.4), .62, .96), .22)                # the arm presses the side panel in
    t = an.torso_field()
    class Skin:                                                                            # ... but never into the body
        def __call__(s, P): return Sculpt.__call__(t, P) - .085
    f.add(Skin(), .12)
    return f


def half(pts, n):
    """left half curve -> full curve from left front (u=0) over the back to right front (u=1)."""
    P = curve(pts, n // 2 + 1); return np.concatenate([P, P[:-1][::-1] * [-1, 1, 1]])


def folds(V, N):
    """cloth relief: pull lines from the armpits, soft vertical flutes towards the hem, a tuck under the collar."""
    x, y, z = np.abs(V[:, 0]), V[:, 1], V[:, 2]; sx = np.sign(V[:, 0]); e = np.zeros(len(V)); bk = ss(.2, 1.0, y); fr = 1 - ss(-.3, .5, y)
    ph = .7 * sx
    e += .050 * np.sin(V[:, 0] * 3.1 + 1.1 * np.sin(z * 1.3) + ph) * ss(8.6, 7.1, z) * bk
    e += .045 * np.sin(y * 7 + z * 1.9 + ph) * ss(8.6, 7.2, z) * (1 - bk)
    for (cx, cz, dx, dz, w, a) in ((1.95, 8.35, -1.5, -.55, .10, .050), (2.0, 8.65, -1.6, -.15, .10, .045), (1.95, 8.95, -1.4, .35, .11, .035), (1.9, 8.05, -1.0, -.85, .10, .040)):      # back pulls
        d = np.hypot(dx, dz); u = ((x - cx) * dx + (z - cz) * dz) / d; v = (-(x - cx) * dz + (z - cz) * dx) / d + .10 * np.sin(u * 2.2 + ph)
        e += a * gauss(v, w) * ss(-.1, .25, u) * ss(d, d * .3, u) * bk
    for z0, a, w in ((10.02, .050, .07), (9.86, -.035, .06), (9.72, .022, .07)): e += a * gauss(z - z0 - .05 * np.cos(V[:, 0] * 1.7), w) * bk * ss(1.7, .9, x)
    for k in range(4): e += .035 * gauss(z - 9.1 + .42 * k - .55 * (x - 1.9) + .05 * np.sin(6 * x), .075) * fr * ss(1.75, 2.1, x)
    return V + N * e[:, None]


def jacket():
    J = jacket_field(); nu, nv = 121, 45
    H, B = half(HEM, nu), half(NECK, nu); H[:, 2] += .035 * np.sin(np.linspace(0, 9 * np.pi, nu)) * np.sin(np.linspace(0, np.pi, nu))
    E0 = curve(EDGE, nv); E1 = E0 * [-1, 1, 1]; u, v = np.meshgrid(np.linspace(0, 1, nu), np.linspace(0, 1, nv)); u, v = u[..., None], v[..., None]
    coons = lambda h, b, e0, e1: (1 - v) * h[None] + v * b[None] + (1 - u) * e0[:, None] + u * e1[:, None] - ((1 - u) * (1 - v) * h[0] + u * (1 - v) * h[-1] + (1 - u) * v * b[0] + u * v * b[-1])
    dirs = lambda P: norm(P - JC); D = norm(coons(dirs(H), dirs(B), dirs(E0), dirs(E1))).reshape(-1, 3)
    hit, ok = raycast(J, np.tile(JC, (len(D), 1)), D, 4.2, n=150); r = np.linalg.norm(hit - JC, axis=1).reshape(nv, nu, 1); R = lambda P: np.linalg.norm(P - JC, axis=1)[:, None]
    off = coons(R(H) - r[0], R(B) - r[-1], R(E0) - r[:, 0], R(E1) - r[:, -1])                # pull the sheet onto its traced borders, fading inwards
    uu, vv = u, v; fade = np.maximum.reduce([gauss(uu, .07), gauss(1 - uu, .07), gauss(vv, .16), gauss(1 - vv, .10)])
    V = (JC + D * (r + off * fade).reshape(-1, 1)); F = grid_faces(nu, nv); M = adjacency(F, len(V)); bd = np.zeros((nv, nu), bool); bd[0] = bd[-1] = True; bd[:, 0] = bd[:, -1] = True; bd = bd.ravel()
    for _ in range(14): V = np.where(bd[:, None], V, V * .5 + (M @ V) * .5)
    N = vnormals(V, F); N = N if (N * (V - JC)).sum() > 0 else -N; fl = (vnormals(V, F) * (V - JC)).sum() < 0
    W = folds(V, N); w = (1 - gauss(u, .02) - gauss(1 - u, .02)).reshape(-1, 1).clip(0, 1) * (1 - gauss(1 - v, .03)).reshape(-1, 1); V = V + (W - V) * w
    skin = an.torso_field(); body_ = lambda P: Sculpt.__call__(skin, P)                      # keep the cloth clear of the chest, border included
    for _ in range(3):
        d = body_(V); g = np.stack([body_(V + o) - body_(V - o) for o in np.eye(3) * 2e-3], 1); V = V + norm(g) * np.maximum(.095 - d, 0)[:, None]
        Q = M @ V; V = np.where(bd[:, None], V, V * .6 + Q * .4)
    G_ = V.reshape(nv, nu, 3)
    for k in (0, -1): G_[2:-2, k] = (G_[1:-3, k] + 2 * G_[2:-2, k] + G_[3:-1, k]) / 4
    w = (ss(.05, .15, np.linspace(0, 1, nu)) * ss(.95, .85, np.linspace(0, 1, nu)))[:, None]; G0 = G_.copy()                                             # the hem hangs straight down from the cloth above it
    for j in range(4): G_[j, :, :2] = G0[j, :, :2] * (1 - w) + w * (G0[5, :, :2] + (G0[5, :, :2] - G0[9, :, :2]) * .20 * (5 - j) / 5 + .012 * (4 - j) * norm(G0[5, :, :2]))
    parts = [thicken(V, nu, nv, .055, grid_uv(nu, nv, box=(.0, .50, 1, 1)), flip=fl)]
    V0 = V.reshape(nv, nu, 3)
    # collar: rises from the neckline and flares out, its back stays upright
    nc = 13; T = half(COLLAR, nu); B2 = V0[-1]; c = []
    for j, t in enumerate(np.linspace(0, 1, nc)):
        L = B2 * (1 - t) + T * t; mid = np.array([0, .35, 0]); o = norm((L - mid) * [1, 1, 0]); back = ss(.2, .9, L[:, 1])[:, None]
        L = L + o * (-.10 * np.sin(np.pi * t) * (1 - .3 * back)) + o * .030 * np.sin(np.linspace(0, 11 * np.pi, nu))[:, None] * np.sin(np.pi * t) * .5; c.append(L)
    C = np.array(c); CV = C.reshape(-1, 3); cf = (vnormals(CV, grid_faces(nu, nc)) * (CV - JC) * [1, 1, 0]).sum() < 0
    cuv = grid_uv(nu, nc, box=(0, .36, 1, .49)); parts.append(thicken(CV, nu, nc, .050, cuv, flip=cf)); body = merge(parts)
    # sleeves
    a = np.linspace(0, 2 * np.pi, 56, endpoint=False); ax = norm(SL[1] - SL[0]); X = norm(A(0, -1, 0) - ax * (A(0, -1, 0) @ ax)); Y = np.cross(ax, X); rows = []; ts = np.linspace(-.25, 1.0, 20)
    for t in ts:
        c0 = SL[0] + (SL[1] - SL[0]) * t; r0 = np.interp(t, [-.25, 0, .5, 1], [.70, .94, 1.01, 1.03]); th = a
        r1 = r0 + .028 * np.sin(3 * th + 5.0 * t) * ss(0, .6, t) + .030 * np.sin(t * 17 + 1.5 * np.sin(2 * th)) * ss(.05, .5, t) * (1 - .4 * ss(.8, 1, t))
        slant = -.10 * np.cos(th) * ss(.5, 1, t)
        rows.append(c0 + ax * slant[:, None] + X * (np.cos(th) * r1 * 1.02)[:, None] + Y * (np.sin(th) * r1)[:, None])
    SV = np.array(rows).reshape(-1, 3); sf = (vnormals(SV, grid_faces(56, 20, True)) * (SV - np.repeat(SL[0] + (SL[1] - SL[0]) * ts[:, None], 56, 0))).sum() < 0
    sl = thicken(SV, 56, 20, .055, grid_uv(56, 20, True, box=(0, .18, .5, .35)), True, sf); sr = mirror_mesh(*sl); sr = (sr[0], sr[1], sr[2] + [.5, 0])
    # gold edging: front edges, collar front and top, both hem corners;  plus the shoulder seam
    hem = V0[0, :5][::-1]; path = np.concatenate([hem[:-1], V0[:, 0], C[1:, 0], C[-1, 1:-1], C[:0:-1, -1], V0[::-1, -1], V0[0, -5:-1][::-1]])
    path = curve(path[::2], 420); k = np.arange(420) / 419; rr = .052 * np.minimum(1, np.minimum(k, 1 - k) * 60 + .25); trim = [tube(path, np.stack([rr * 1.15, rr], 1), 10, (0, 0, 1))]
    return merge([body, sl, sr]), fix(merge(trim))


def fix(m):
    """make every closed tube face outwards."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    V, F, uv = m; n = len(V); a = F.ravel(); b = np.roll(F, -1, 1).ravel(); _, lab = connected_components(coo_matrix((np.ones(len(a)), (a, b)), shape=(n, n)), directed=False); fl = lab[F[:, 0]]
    cen = np.zeros((lab.max() + 1, 3)); np.add.at(cen, lab, V); cen /= np.bincount(lab)[:, None]; P = V[F] - cen[fl][:, None]
    vol = np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 1], P[:, 2])) + np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 2], P[:, 3])); bad = np.bincount(fl, vol, minlength=lab.max() + 1)[fl] < 0
    F = F.copy(); uv = np.asarray(uv).reshape(-1, 4, 2).copy(); F[bad] = F[bad][:, ::-1]; uv[bad] = uv[bad][:, ::-1]
    return V, F, uv.reshape(-1, 2)


# ------------------------------------------------------------------ shorts
CUFF = A(1.74, -.06, 3.34); CAX = norm(A(.17, .05, -1))                     # leg opening: centre, axis (outer side a little higher)
RIPS = [(1, (1.97, 3.92), (.40, .135), .16, -1), (-1, (1.84, 4.06), (.40, .165), -.10, -1), (1, (1.80, 4.06), (.36, .115), -.08, 1)]      # side, (|x|, z), half size, tilt, front/back


def rip_field(P):
    """signed pseudo distance (in units) to the nearest torn hole."""
    d = np.full(len(P), 9.)
    for s, (cx, cz), (a, b), tl, fb in RIPS:
        x, z = P[:, 0] * s - cx, P[:, 2] - cz; u = x * np.cos(tl) + z * np.sin(tl); v = -x * np.sin(tl) + z * np.cos(tl); th = np.arctan2(v / b, u / a)
        j = 1 + .16 * np.sin(5 * th + cx * 9) + .13 * np.sin(11 * th + cz * 7) + .07 * np.sin(23 * th); k = (np.hypot(u / a, v / b) / j - 1) * b
        d = np.minimum(d, np.where(P[:, 1] * fb > -.1, k, 9.))
    return d


FOLDS_F = [([(648, 742), (590, 722), (520, 712), (452, 718)], 0.096, .09), ([(645, 758), (585, 760), (520, 776), (462, 772)], 0.088, .09), ([(640, 772), (600, 800), (560, 832), (530, 852)], 0.072, .08), ([(560, 660), (530, 690), (480, 700), (440, 690)], 0.048, .08),
           ([(420, 745), (450, 752), (500, 745)], 0.064, .07), ([(408, 800), (430, 830), (480, 850), (540, 850)], 0.072, .08), ([(648, 690), (610, 680), (560, 690)], 0.048, .08), ([(600, 838), (570, 846), (530, 872)], 0.072, .07), ([(405, 835), (440, 862), (490, 874)], 0.064, .07)]
FOLDS_B = [([(655, 740), (600, 715), (540, 700), (470, 705)], 0.080, .10), ([(650, 760), (590, 770), (530, 800), (470, 800)], 0.088, .09), ([(640, 775), (600, 810), (560, 845)], 0.072, .08), ([(430, 760), (480, 765), (530, 750)], 0.056, .08), ([(410, 820), (460, 840), (530, 845)], 0.072, .08)]


class Shorts(Sculpt):
    def __call__(s, P, crease=False):
        P = np.asarray(P, float); d = super().__call__(P); near = np.abs(d) < .45
        if near.any():
            Q = P[near]; X, Z, y = np.abs(Q[:, 0]), Q[:, 2], Q[:, 1]; e = np.zeros(len(Q))
            for L_, w in ((FOLDS_F, ss(-.15, -.75, y)), (FOLDS_B, ss(.05, .5, y))):
                for pts, dep, wid in L_:
                    q = np.full(len(X), 9.); tp = np.ones(len(X)); G = np.array([(abs(670 - a) / 100, (1208 - b) / 100) for a, b in pts]); n = len(G) - 1
                    for i in range(n):
                        a, b = G[i], G[i + 1]; ab = b - a; t = np.clip(((X - a[0]) * ab[0] + (Z - a[1]) * ab[1]) / (ab @ ab), 0, 1); r = np.hypot(X - a[0] - t * ab[0], Z - a[1] - t * ab[1]); m = r < q; q[m] = r[m]; tp[m] = np.sin(np.pi * np.clip(((i + t) / n)[m] * .9 + .08, 0, 1)) ** .6
                    e += dep * tp * (np.exp(-np.sqrt(q * q + .0012) / wid) - .45 * np.exp(-(q / (wid * 2.6)) ** 2)) * w * (1 + .25 * np.sin(Q[:, 0] * 4))
            e += .035 * np.sin(Z * 9.5 + 1.2 * np.sin(y * 2.6 + Q[:, 0])) * ss(1.9, 2.3, X) * ss(3.5, 3.9, Z) * ss(5.5, 5.0, Z)            # bunching down the outer seam
            fly = ss(.235, .205, np.abs(Q[:, 0] - .03)) * ss(4.50, 4.62, Z - np.maximum(0, .03 - Q[:, 0]) * .8) * ss(-.9, -1.2, y); e -= .030 * fly
            for c in (1, -1):                                                                                                     # back pockets
                px_ = np.abs(Q[:, 0] - c * .98); pz = Z - 5.02; e -= .022 * ss(.53, .50, px_) * ss(.42, .39, pz) * ss(-.52, -.48, pz + .22 * np.maximum(0, px_ - .1) * -.0 - .18 * px_ + .10) * ss(.4, .7, y)
            r = rip_field(Q); e += .085 * ss(.012, -.016, r) - .030 * gauss(r - .03, .035)                                            # torn holes with a curled lip
            d = d.copy(); d[near] += e
        return d


def shorts_field():
    f = Shorts(mirror=True)
    f.add(Ell((0, -.36, 5.55), (2.20, 1.36, .95), p=2.6), 0)
    f.add(Ell((1.02, .18, 4.95), (1.18, .98, .85)), .35)                                                        # seat
    f.add(Cone((1.10, -.36, 5.10), (1.68, -.10, 3.75), 1.22, 1.00), .28); f.add(Cone((1.68, -.10, 3.75), CUFF, 1.00, .96), .2)
    class Cut:                                                                                                  # open leg: flat cut, hollow inside
        def __call__(s, P): Q = P * [1, 1, 1]; return -((Q - CUFF) @ CAX)
    f.cut(Cut(), .03); f.cut(Cone(CUFF - CAX * .55, CUFF + CAX * .5, .78, .86), .06)
    class Top:
        def __call__(s, P): return 6.05 - P[:, 2]
    f.cut(Top(), .05)
    return f


def threads():
    """frayed white weft threads across the holes and a fringe around them."""
    r = np.random.RandomState(3); f = shorts_field(); P = []
    for s, (cx, cz), (a, b), tl, fb in RIPS:
        R2 = np.array([[np.cos(tl), np.sin(tl)], [-np.sin(tl), np.cos(tl)]]); lines = []
        for _ in range(5):                                                                                       # weft threads
            v = r.choice([-1, 1]) * r.uniform(.45, .9) * b; h = a * np.sqrt(max(0, 1 - (v / b) ** 2)) * 1.05; u = np.linspace(-h, h, 9); lines.append((np.stack([u, v + .018 * np.sin(u * 9 + r.rand() * 6) - .02 * (1 - (u / h) ** 2)], 1), .010, .020))
        for _ in range(38):                                                                                      # fringe
            t = r.rand() * 2 * np.pi; p0 = np.array([a * np.cos(t), b * np.sin(t)]); d = norm(np.array([np.cos(t) * .5, np.sin(t)])) * r.uniform(.05, .11) * r.choice([1, -1]); k = np.linspace(0, 1, 5)[:, None]; lines.append((p0 * 1.02 + d * k + np.c_[.02 * np.sin(k * 3 + t), 0 * k] , .0085, .045))
        for L2, rad, lift in lines:
            q = L2 @ R2 + [cx, cz]; O = np.stack([q[:, 0] * s, np.full(len(q), -.1), q[:, 1]], 1); H_ = raycast(f, O, np.tile([0, fb, 0.], (len(q), 1)), 2.4)[0]
            ins = rip_field(H_); H_[:, 1] += fb * np.where(ins < 0, .06, .012); H_ = H_ if len(H_) < 7 else np.c_[H_[:, 0], np.polyval(np.polyfit(H_[:, 0], H_[:, 1], 2), H_[:, 0]), H_[:, 2]]
            P.append(tube(H_, rad * np.linspace(1, .6, len(H_)), 5, (0, fb, .1)))
    return fix(merge(P))


# ------------------------------------------------------------------ sash
def sash():
    T = an.torso_field(); S_ = shorts_field(); nu, nv = 200, 46; ph = np.linspace(0, 2 * np.pi, nu, endpoint=False); K = 1.03                        # knot angle (character's left front)
    D = np.stack([np.sin(ph), -np.cos(ph), 0 * ph], 1); rows = []
    hit = []
    for z in np.linspace(5.52, 6.34, 9): O = np.tile([0, -.35, z], (nu, 1)); hit.append(np.linalg.norm(raycast(T, O, D, 3.2)[0] - O, axis=1)); 
    hit = np.maximum(np.array(hit), np.array([np.linalg.norm(raycast(S_, np.tile([0, -.35, z], (nu, 1)), D, 3.2)[0] - [0, -.35, z], axis=1) * (z < 5.95) for z in np.linspace(5.52, 6.34, 9)])); base = np.maximum(hit.max(0), 0)
    from scipy.ndimage import gaussian_filter1d as g1
    base = g1(base, 4, mode="wrap"); da = np.abs((ph - K + np.pi) % (2 * np.pi) - np.pi); pin = np.exp(-(da / .33) ** 2)                        # bands gather at the knot
    for j, t in enumerate(np.linspace(-.06, 1.06, nv)):
        top = 6.30 + .03 * np.sin(2 * ph + .5); bot = 5.60 + .035 * np.sin(ph * 2 + 2); c = (top + bot) / 2; h = (top - bot) / 2 * (1 - .22 * pin); tt = np.clip(t, 0, 1); z = c + h * (1 - 2 * tt)
        # crossing wraps: two families of folds with slowly drifting heights
        q = tt * 4.0 + .38 * np.sin(ph * 1.0 + .4) + .16 * np.sin(3 * ph + 2 * tt); r1 = np.abs(np.sin(np.pi * q)) ** .55; q2 = tt * 9 + 1.1 * np.sin(ph * 2 + 1.3) + .5 * np.sin(ph * 5); r2 = np.sin(np.pi * q2)
        env = (1 - np.abs(2 * tt - 1) ** 5) ** .5; r = base + .035 + .095 * env * (.45 + .55 * r1) + .012 * r2 * env + .02 * pin; r = np.where((t < 0) | (t > 1), base - .05, r)
        rows.append(np.stack([D[:, 0] * r, -.35 + D[:, 1] * r, z], 1))
    V = np.array(rows).reshape(-1, 3); F = grid_faces(nu, nv, True); F = F if (vnormals(V, F) * (V - [0, -.35, 6])).sum() > 0 else F[:, ::-1]; ring = (V, F, grid_uv(nu, nv, True, (0, .62, 1, 1)))

    def tail(path, w0, w1, n, amp, ph0, lean, box, back=0.0, hemcut=.10):
        """ribbon that opens from the knot into accordion folds."""
        m, k = 65, 46; C = curve(path, k); s = np.linspace(0, 1, k); T_ = tangents(C); W = norm(np.tile(A(*lean), (k, 1)) - T_ * (T_ @ A(*lean))[:, None]); Nn = np.cross(T_, W); Nn = Nn * np.sign(-Nn[:, 1:2].mean()); u = np.linspace(-1, 1, m); R_ = []
        for i in range(k):
            w = w0 + (w1 - w0) * s[i] ** .8; a_ = amp * ss(-.05, .75, s[i]) + .018; p = u * n * np.pi + ph0 + .6 * s[i]
            x = u * w + .55 * a_ * np.sin(2 * p) * ss(.2, 1, s[i]); y = a_ * np.sin(p) + .018 * np.sin(u * 17 + 2 * s[i])
            dz = -hemcut * ss(.6, 1, s[i]) * (.5 * np.sin(p * .5 + 1) + .5 * u) + .55 * a_ * np.sin(p) * ss(.45, 1, s[i])
            R_.append(C[i] + W[i] * x[:, None] + Nn[i] * y[:, None] + T_[i] * dz[:, None])
        V = np.array(R_).reshape(-1, 3); fl = (vnormals(V, grid_faces(m, k)) @ A(.3, -1, 0)).sum() < 0
        return thicken(V, m, k, .034, grid_uv(m, k, box=box), flip=fl)
    A1 = tail([(1.62, -1.40, 6.27), (1.62, -1.60, 6.02), (1.67, -1.66, 5.62), (1.80, -1.66, 5.15), (1.98, -1.64, 4.75), (2.06, -1.62, 4.58)], .24, .64, 2.1, .17, .4, (1, .30, .10), (0, 0, .5, .6))
    A2 = tail([(2.20, -1.02, 6.05), (2.36, -1.12, 5.72), (2.52, -1.16, 5.30), (2.68, -1.16, 4.85), (2.80, -1.14, 4.56)], .17, .46, 1.7, .14, 1.4, (.9, .55, .22), (.5, 0, 1, .6), hemcut=.16)
    # knot: a tight wrap over two bundled lobes
    f = Sculpt(); kc = A(2.00, -1.18, 5.98)
    f.add(Ell(kc, (.30, .24, .30), frame(A(.2, 0, 1), A(1, .55, 0))), 0); f.add(spindle(kc + A(-.42, -.14, .18), kc + A(.10, -.06, .02), .17, .15, (0, 0, 1), 1.1), .05); f.add(spindle(kc + A(-.05, -.02, .22), kc + A(.34, .26, .02), .19, .16, (0, 0, 1), 1.15), .05); f.add(spindle(kc + A(-.05, -.03, -.20), kc + A(.36, .24, -.14), .16, .15, (0, 0, 1), 1.1), .05)
    f.add(Wire([kc + A(-.20, -.10, .30), kc + A(-.16, -.25, .12), kc + A(-.08, -.27, -.08), kc + A(.0, -.16, -.28)], [.10, .13, .13, .10]), .04)
    for o in (-.10, .0, .11): f.cut(Wire([kc + A(-.12 + o, -.33 + abs(o) * .5, .22), kc + A(-.05 + o * 1.2, -.42 + abs(o) * .8, 0), kc + A(.03 + o, -.34 + abs(o) * .5, -.22)], .018), .05)
    for o in (.06, -.08, -.2): f.cut(Cone(kc + A(.08, -.27, o + .06), kc + A(.46, .06, o + .03), .016, .010), .05)
    k = sculpt(f, kc - .8, kc + .8, .022, 900, 1); k = (k[0], k[1], k[2] * .18 + [.80, .62])
    return merge([ring, A1, A2, (k[0], k[1], k[2] * [1, .5] + [0, 0])])


# ------------------------------------------------------------------ fur cuffs
def fur():
    """overlapping curled tufts on a soft ring, left cuff."""
    r = np.random.RandomState(7); f = shorts_field(); X = norm(A(0, -1, 0) - CAX * (A(0, -1, 0) @ CAX)); Y = np.cross(CAX, X); P = []; c0 = CUFF + CAX * .10; RX, RY = 1.02, 1.00
    th = np.linspace(0, 2 * np.pi, 72, endpoint=False); C = c0 + np.cos(th)[:, None] * X * RX + np.sin(th)[:, None] * Y * RY; al = np.linspace(0, 2 * np.pi, 12, endpoint=False); O = norm(C - c0)
    core = (C[:, None] + O[:, None] * (np.cos(al) * .155)[None, :, None] - CAX * (np.sin(al) * .215)[None, :, None]).reshape(-1, 3); cf = np.array([[i * 12 + j, i * 12 + (j + 1) % 12, ((i + 1) % 72) * 12 + (j + 1) % 12, ((i + 1) % 72) * 12 + j] for i in range(72) for j in range(12)]); P.append((core, cf, None))
    nu, nv = 10, 8; a = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    for ring, n in ((-2.45, 28), (-1.75, 36), (-1.0, 42), (-.25, 44), (.5, 42), (1.2, 36), (1.9, 30)):                              # angle around the tube: + is up
        for i in range(n):
            t = (i + .5 * (r.rand() - .5) * 1.4 + .5 * (ring > 0)) / n * 2 * np.pi; g = ring + r.normal(0, .16); o = np.cos(t) * X + np.sin(t) * Y; o = norm(o); ct = c0 + np.cos(t) * X * RX + np.sin(t) * Y * RY
            nr = np.cos(g) * o - np.sin(g) * CAX; root = ct + np.cos(g) * o * .10 - np.sin(g) * CAX * .15; tg = np.cross(CAX, o); L_ = r.uniform(.15, .27); w = r.uniform(.095, .165)
            dn = norm(nr * .75 + CAX * r.uniform(.0, .55) + tg * r.normal(0, .55)); cv = norm(CAX * r.uniform(-.2, .9) + tg * r.normal(0, .7) + nr * .1); s = np.linspace(0, 1, nv)[:, None]
            Cc = root + dn * L_ * s + cv * (s ** 2) * L_ * .48; rr = w * np.interp(s[:, 0], [0, .25, .55, .82, 1], [.80, 1.08, 1.10, .84, .10]); T_ = tangents(Cc); N_ = norm(nr - T_ * (T_ @ nr)[:, None]); B_ = np.cross(T_, N_)
            lob = 1 + .20 * np.cos(3 * a + r.rand() * 6); V = (Cc[:, None] + B_[:, None] * (np.cos(a) * lob)[None, :, None] * rr[:, None, None] + N_[:, None] * (np.sin(a) * lob * .72)[None, :, None] * rr[:, None, None]).reshape(-1, 3); P.append((V, grid_faces(nu, nv, True), None))
    V, F, uv = fix(merge(P)); return V, F, uv


# ------------------------------------------------------------------ sandals
def sandal():
    L = an.L; Lf = an.leg_field(); out = [(-.30, -.66), (.0, -.74), (.30, -.66), (.40, -.35), (.43, .0), (.49, .35), (.57, .70), (.62, 1.02), (.55, 1.32), (.34, 1.56), (.02, 1.68), (-.30, 1.70), (-.48, 1.52), (-.52, 1.15), (-.50, .75), (-.44, .35), (-.42, .0), (-.40, -.35)]
    from head import closed
    n = 96; Q = closed([(a * 1.13 + .01, b) for a, b in out], n); q_ = np.arange(n) * 2 * np.pi / n; Q = Q * (1 + .008 * np.sin(q_ * 23) + .006 * np.sin(q_ * 41 + 1))[:, None]; nm = np.roll(Q, -1, 0) - np.roll(Q, 1, 0); nm = norm(np.c_[nm[:, 1], -nm[:, 0]]); rows = []
    for z, o in ((.215, -.045), (.212, -.018), (.195, 0), (.15, .006), (.10, 0), (.05, .004), (.020, -.004), (.004, -.03)):
        step = -.020 * ss(.10, .0, Q[:, 1]) * (z < .06); q = Q + nm * (o if (nm * (Q - Q.mean(0))).sum() > 0 else -o); rows.append(np.stack([L(a, b, z) for a, b in q]) + np.c_[0 * step, 0 * step, 0 * step])
    V = np.concatenate(rows); F = grid_faces(n, len(rows), True); m = len(V); caps = []; Vx = [V]
    for e, z in ((0, .217), ((len(rows) - 1) * n, .002)):                                              # caps: bands of quads straight across
        idx = np.arange(n); pairs = [(i, n - 1 - i) for i in range(n // 2)]
        caps += [[e + pairs[i][0], e + pairs[i + 1][0], e + pairs[i + 1][1], e + pairs[i][1]] for i in range(n // 2 - 1)]
    s = fix((V, np.concatenate([F, np.array(caps)]), np.zeros(((len(F) + len(caps)) * 4, 2)))); uv = np.stack([(s[0][s[1].ravel()] @ an.FF) * .35, s[0][s[1].ravel()][:, 2] * .7 + (s[0][s[1].ravel()] @ an.FS) * .25], 1); sole = (s[0], s[1], uv)

    def strap(pts, w, t, hug=True):
        """flat band laid over the foot: cast from above / the side onto the skin."""
        C = curve([L(*p) for p in pts], 40)
        if hug:
            c = L(0, .75, .30); d = norm(C - c); H_ = raycast(Lf, np.tile(c, (40, 1)), d, 1.6)[0]; r0 = np.linalg.norm(H_ - c, axis=1); r0 = np.maximum(r0 + t * .6, np.where(C[:, 2] < .32, np.linalg.norm(C - c, axis=1), 0)); C = c + d * r0[:, None]
            C[1:-1] = (C[:-2] + C[2:] + 2 * C[1:-1]) / 4; N_ = d
        else: N_ = np.tile(A(0, 0, 1), (40, 1))
        T_ = tangents(C); N_ = norm(N_ - T_ * (N_ * T_).sum(1)[:, None]); B = np.cross(T_, N_); a = np.linspace(0, 2 * np.pi, 12, endpoint=False); ca, sa = np.cos(a), np.sin(a); ca = np.sign(ca) * np.abs(ca) ** .55; sa = np.sign(sa) * np.abs(sa) ** .8
        V = (C[:, None] + B[:, None] * (ca * w)[None, :, None] + N_[:, None] * (sa * t)[None, :, None]).reshape(-1, 3); return V, grid_faces(12, 40, True), grid_uv(12, 40, True)
    th = (-.150, 1.14)
    St = [strap([(th[0], th[1], .50), (-.28, .98, .62), (-.42, .72, .55), (-.455, .50, .36), (-.435, .38, .19)], .062, .030), strap([(th[0], th[1], .50), (.06, 1.04, .62), (.30, .84, .56), (.46, .58, .40), (.465, .42, .19)], .062, .030),
          strap([(-.425, .28, .19), (-.43, .40, .46), (-.28, .60, .74), (.0, .70, .80), (.26, .62, .68), (.45, .44, .44), (.455, .30, .19)], .070, .032), strap([(th[0] + .005, th[1] + .03, .20), (th[0], th[1] + .02, .36), (th[0], th[1], .50)], .036, .032, False)]
    return sole, fix(merge(St))


if __name__ == "__main__":
    w = sys.argv[1:] or ["jacket", "shorts", "threads", "sash", "fur", "sandal"]; LV = int(os.environ.get("LEVELS", 2)); bpy.ops.wm.read_factory_settings(use_empty=True)
    if "jacket" in w: j, t = jacket(); save("jacket", *j); save("trim", *t)
    if "shorts" in w: save("shorts", *sculpt(shorts_field(), (-3.1, -2.0, 2.9), (3.1, 1.6, 6.3), .036, 9000, max(LV - 1, 1)))
    if "threads" in w: save("threads", *threads())
    if "sash" in w: save("sash", *sash())
    if "fur" in w: save("fur", *fur())
    if "sandal" in w: a, b = sandal(); save("sole", *a); save("strap", *b)
