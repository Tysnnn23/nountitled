"""Clothing and accessories: jacket, straw hat, rope, fur cuffs, sandals, smoke."""
import numpy as np
from sdf import *
from meshkit import *
from head import tube, cube_sphere
import torso, limbs

# ------------------------------------------------------------------ JACKET
JC = A(0, .10, 3.42)


def jacket_field():
    f = Sculpt(mirror=True)
    f.add(Ell((0, .055, 3.60), (.785, .575, .80), None, 3.0), 0)
    f.add(Ell((0, .115, 2.72), (.945, .71, .98), None, 2.3), .12)
    f.add(Ell((.44, .06, 3.92), (.44, .38, .36)), .10)
    f.add(Cone((.10, .10, 4.40), (.66, .12, 4.16), .165, .165), .12)
    f.add(Cone((0, .0, 4.05), (0, -.0, 4.60), .275, .255), .10)
    return f


def solid(V, F, uv, th):
    """thickness by offsetting inwards; rim closed with quads."""
    N = torso.vnormals(V, F)
    n = len(V)
    from collections import Counter
    E = Counter()
    for q in F:
        for a, b in zip(q, q[1:] + q[:1]): E[(a, b)] += 1
    bd = [(a, b) for (a, b) in E if (b, a) not in E]
    F2 = [tuple(i + n for i in q[::-1]) for q in F]
    k, u2 = 0, []
    vu = np.zeros((n, 2))
    for q in F:
        u2.append(uv[k:k + 4][::-1])
        for j, i in enumerate(q): vu[i] = uv[k + j]
        k += 4
    R = [(b, a, a + n, b + n) for a, b in bd]
    ur = [(vu[b], vu[a], vu[a], vu[b]) for a, b in bd]
    return np.concatenate([V, V - N * np.asarray(th)[..., None] if np.ndim(th) else V - N * th]), list(F) + F2 + R, np.concatenate([uv, np.concatenate(u2), np.array(ur).reshape(-1, 2)])


def jacket_mesh(levels=2):
    f = jacket_field()
    nu, nv = 49, 25
    u = np.linspace(-1, 1, nu)                      # -1 character's right front edge ... +1 left front edge
    el = np.r_[np.linspace(-32.5, 12, 11), np.linspace(16, 56, 9), np.linspace(60, 70.5, 5)]
    edge = np.interp(el, [-32, -8, 10, 30, 50, 60, 72], [66, 60, 56, 52, 46, 40, 34])
    D = []
    for j in range(nv):
        lon = 180 + u * (180 - edge[j])
        # hem dips at the front corners, lifts a little at the back
        e = el[j] + (1 - j / (nv - 1)) ** 2 * (-6.0 * np.abs(u) ** 6 - 2.6 * np.cos(u * 9)) 
        a, e = np.radians(lon), np.radians(e)
        D.append(np.stack([-np.sin(a) * np.cos(e) * -1, -np.cos(a) * np.cos(e), np.sin(e)], 1))
    D = np.concatenate(D)
    P, ok = raycast(f, np.tile(JC, (len(D), 1)), D, 1.9)
    V = P
    ix = lambda i, j: j * nu + i
    # armholes: block of cells warped on to an oval
    holes = set()
    lon = (180 + u * 128)
    fixed = []
    f2 = f
    for sg in (1, -1):
        c = A(sg * .80, .165, 3.86)
        ci = int(np.argmin(np.abs(u - (-.72 if sg > 0 else .72)) if False else np.linalg.norm(P[:, :].reshape(nv, nu, 3)[13] - c, axis=1)))
        i0, i1, j0, j1 = ci - 4, ci + 4, 9, 18
        ring = [ix(i, j0) for i in range(i0, i1)] + [ix(i1, j) for j in range(j0, j1)] + [ix(i, j1) for i in range(i1, i0, -1)] + [ix(i0, j) for j in range(j1, j0, -1)]
        for j in range(j0, j1):
            for i in range(i0, i1): holes.add((i, j))
        n = len(ring)
        t = np.array([np.arctan2(V[q][2] - c[2], V[q][1] - c[1]) for q in ring])
        t = np.unwrap(t)
        tt = .5 * t + .5 * np.linspace(t[0], t[0] + np.sign(t[-1] - t[0]) * 2 * np.pi, n + 1)[:-1]
        for q, a in zip(ring, tt):
            tgt = A(sg * .5, c[1] + .300 * np.cos(a), c[2] + .345 * np.sin(a) + .02)
            h, _ = raycast(f, A(0.1 * sg, tgt[1], tgt[2])[None], A(sg, 0, 0)[None], 1.5)
            V[q] = h[0]
        fixed += ring
    F = [(ix(i, j), ix(i + 1, j), ix(i + 1, j + 1), ix(i, j + 1)) for j in range(nv - 1) for i in range(nu - 1) if (i, j) not in holes]
    used = np.zeros(len(V), bool)
    for q in F: used[list(q)] = True
    rm = np.cumsum(used) - 1
    bnd = set(fixed) | {ix(i, 0) for i in range(nu)} | {ix(i, nv - 1) for i in range(nu)} | {ix(i, j) for i in (0, nu - 1) for j in range(nv)}
    fx = np.array(sorted(int(rm[b]) for b in bnd if used[b]))
    arm = np.zeros(len(V)); arm[fixed] = 1
    V, arm = V[used], arm[used]
    F = [tuple(int(rm[i]) for i in q) for q in F]
    V = relax(f, V, F, 12, .5, fixed=fx)
    # orientation check
    N = torso.vnormals(V, F)
    if (N * (V - JC)).sum() < 0: F = [q[::-1] for q in F]
    uv = []
    for q in F:
        for i in q:
            d = V[i] - JC
            a = np.arctan2(d[0], d[1]) / (2 * np.pi)             # 0 at the back centre
            uv.append((.5 + a * .98 * 1.35 * .72, .04 + .92 * np.clip((np.arctan2(d[2], np.hypot(d[0], d[1])) + .62) / 1.92, 0, 1)))
    uv = np.array(uv) * A(1, .5)                                # outside gets the lower half of the sheet
    w = arm
    for l in range(levels):
        am, _, _ = subdivide(np.stack([w, 0 * w, 0 * w], 1), F)
        V, F, uv = subdivide(V, F, uv); w = am[:, 0]
        if l == levels - 1: V = jacket_folds(V, F)
    # torn armholes: jagged displacement along the surface away from the hole centre
    r = np.random.RandomState(2)
    c = np.stack([np.sign(V[:, 0]) * .80, 0 * V[:, 0] + .165, 0 * V[:, 0] + 3.88], 1)
    d = V - c; d[:, 0] = 0; a = np.arctan2(d[:, 2], d[:, 1]) + (V[:, 0] > 0) * 1.7
    jag = .5 * np.sin(a * 23 + 2 * np.sin(a * 5)) + .5 * np.sign(np.sin(a * 37 + 1)) * np.abs(np.sin(a * 37 + 1)) ** .5 + .4 * np.sin(a * 61)
    near = np.clip((w - .35) / .65, 0, 1)
    V = V - norm(d) * (jag * .016 * near)[:, None]
    V, F, uv = solid(V, F, uv, .020)
    # ---- collar
    parts = [(V, F, uv)]
    parts.append(collar(f))
    parts += buttons(f)
    parts += frays(f, V)
    return merge(parts)


def jacket_folds(V, F):
    return V + torso.vnormals(V, F) * jacket_fold_h(V)[:, None]


def jacket_fold_h(V):
    P = V.copy(); sg = np.sign(V[:, 0]); P[:, 0] = np.abs(P[:, 0])
    h = np.zeros(len(P))
    # swags hanging between the shoulder blades and flares at the hem
    for z0, dip, am in ((3.60, .30, .026), (3.36, .27, .030), (3.12, .21, .026)):
        zc = z0 - dip * (1 - (P[:, 0] / .62) ** 2)
        h += am * np.exp(-((P[:, 2] - zc) / .055) ** 2) * (P[:, 1] > .2) * np.clip(1.3 - P[:, 0] / .7, 0, 1)
        h -= am * .7 * np.exp(-((P[:, 2] - zc - .09) / .05) ** 2) * (P[:, 1] > .2) * np.clip(1.3 - P[:, 0] / .7, 0, 1)
    a = np.arctan2(V[:, 0], V[:, 1] - .1)
    hem = np.clip((3.35 - V[:, 2]) / .5, 0, 1)
    h += hem ** 1.5 * (.042 * np.sin(a * 7 + .6) + .022 * np.sin(a * 12 + 2))
    h += torso.fold_noise(V, 11, 10, .013, (3, 10)) * np.clip((4.3 - P[:, 2]) / .4, .2, 1)
    # armpit pulls
    for A0, B0 in (((.78, .45, 3.45), (.55, .66, 3.15)), ((.80, .42, 3.38), (.80, .52, 2.95)), ((.80, -.10, 3.42), (.80, -.12, 3.0))):
        h += torso.ridge(P, A0, B0, .045, .016)
    # hammock drapes across the back, hanging between the shoulder blades and the side hems
    bk = np.clip((V[:, 1] - .22) * 6, 0, 1); ax = np.abs(V[:, 0])
    for z0, c, amp, w, x1 in ((3.40, .95, .015, .030, .52), (3.245, .85, .021, .034, .62), (3.085, .62, .022, .034, .70), (2.955, .40, .016, .030, .66)):
        d = (V[:, 2] - z0 - c * ax ** 2 - .03 * np.sin(V[:, 0] * 4 + z0 * 9)) / np.sqrt(1 + (2 * c * ax) ** 2)
        k = amp * bk * np.clip((x1 - ax) / .22, 0, 1) ** .8
        h += k * (-np.exp(-(d / w) ** 2) + .75 * np.exp(-((d + 1.9 * w) / (1.25 * w)) ** 2))
    return h


def collar(f):
    """folded collar + lapel running along the neck opening."""
    lon = np.radians(np.linspace(-146, 146, 81))
    k = np.abs(np.linspace(-1, 1, 81))
    el = np.radians(np.interp(k, [0, .5, .8, 1], [69, 68, 61, 47]))
    D = np.stack([np.sin(lon) * np.cos(el), np.cos(lon) * np.cos(el), np.sin(el)], 1)
    P, _ = raycast(f, np.tile(JC, (81, 1)), D, 1.9)
    up = A(0, 0, 1)
    c = P * A(1, 1, 1); c = c - c.mean(0)
    outw = norm(P - A(0, .05, 0) - A(0, 0, 1) * P[:, 2:]) 
    outw[:, 2] = 0; outw = norm(outw)
    H = np.interp(k, [0, .55, .85, 1], [.055, .050, .030, .006])[:, None]
    L = np.interp(k, [0, .5, .8, .93, 1], [.085, .090, .105, .070, .012])[:, None]
    prof = [P - up * .02 - outw * .012, P + up * H * .6 - outw * .010, P + up * H + outw * .012, P + up * H * .85 + outw * .045]
    # outer leaf lies on the jacket
    for t in (.35, .7, 1.0):
        q = P + outw * (.045 + L * t * .9) + up * (H * .5 - L * t * .55)
        d = f(q); g = f.grad(q)
        q = q + g * (np.maximum(.030 + .010 * t - d, 0) - np.maximum(d - .055, 0))[:, None]
        prof.append(q)
    G = np.array(prof)
    m = len(prof)
    V = G.reshape(-1, 3)
    F = grid_faces(81, m)
    uv = grid_uv(81, m, False, (.02, .54, .98, .64))
    if (torso.vnormals(V, F)[81 * 5:81 * 6] @ up).mean() < 0: F = [q[::-1] for q in F]; uv = uv.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
    V, F, uv = subdivide(V, F, uv, 2)
    return solid(V, F, uv, .014)


def frays(f, V):
    """loose threads along the torn armholes."""
    r = np.random.RandomState(8); out = []
    n = len(V) // 2; Q = V[:n]
    for sg in (1, -1):
        c = A(sg * .80, .165, 3.88)
        d = Q - c; rad = np.hypot(d[:, 1] / .300, d[:, 2] / .345); k = np.nonzero((np.sign(Q[:, 0]) == sg) & (rad < 1.10) & (np.abs(Q[:, 0]) > .4))[0]
        for i in r.choice(k, min(80, len(k)), False):
            p = Q[i]; e = norm(A(0, c[1] - p[1], c[2] - p[2]) + r.randn(3) * .45); g = f.grad(p[None])[0]
            L = r.uniform(.03, .075)
            C = spline(np.array([p - e * .015, p + e * L * .5 + g * .010, p + e * L + g * r.uniform(-.004, .02) + A(0, 0, -.25 * L)]), 7)
            t = tube(C, np.linspace(.0032, .0012, 7), 6); out.append((t[0], t[1], np.full((len(t[1]) * 4, 2), A(.90, .985))))
    return out


def buttons(f):
    out = []
    B, FB = cube_sphere(3)
    B, FB, _ = subdivide(B, FB, None, 1); B = norm(B)
    for z in (3.86, 3.52, 3.18, 2.90):
        lo = np.radians(180 - np.interp(z, [2.8, 3.1, 3.5, 3.9], [68.5, 64, 60, 55.5]))
        # walk the elevation until the ray hits this height
        for e in np.linspace(-.7, 1.0, 400):
            D = A(-np.sin(lo) * np.cos(e), np.cos(lo) * np.cos(e), np.sin(e))
            q, _ = raycast(f, JC[None], D[None], 1.9, n=60)
            if q[0, 2] >= z: break
        n = f.grad(q)[0]
        R = frame(n, A(0, 0, 1))
        out.append(((B * A(.026, .026, .010)) @ R + q[0] + n * .012, FB, np.full((len(FB) * 4, 2), A(.985, .985))))
    return out


# ------------------------------------------------------------------ STRAW HAT
HATC, HATN = A(0, .665, 4.075), norm(A(0, .935, .355))


def hat_mesh():
    R = frame(HATN, A(1, 0, 0))
    n = 144
    # (radius, height): underside brim -> edge -> top brim -> crown
    prof = [(.255, -.016), (.34, -.018), (.43, -.012), (.500, -.002)]
    outer = [(.516, .008)]
    r_top = np.linspace(.500, .300, 26)
    top = [(r, .014 - .010 * ((r - .3) / .2)) for r in r_top]
    wall = [(.292, .030), (.289, .055), (.286, .080), (.283, .105), (.279, .130)]
    a = np.linspace(.12, np.pi / 2 - .02, 24)
    dome = [(.279 * np.cos(q) ** .85, .130 + .165 * np.sin(q)) for q in a]
    pr = np.array(prof + outer + top + wall + dome)
    th = np.linspace(0, 2 * np.pi, n, endpoint=False)
    L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pr, axis=0), axis=1))]
    V = []
    for j, (r, h) in enumerate(pr):
        braid = .0032 * (1 if j % 2 else -1) if j > 3 else 0
        wob = .012 * np.sin(3 * th + .8) * np.clip((r - .3) / .2, 0, 1) + .006 * np.sin(7 * th + 2) * np.clip((r - .38) / .12, 0, 1)
        rr = r + .003 * np.sin(th * 9 + 1) * (r > .48)
        # brim droops slightly toward the back of the wearer
        V.append(np.stack([rr * np.cos(th), rr * np.sin(th), h + braid + wob], 1))
    V = np.concatenate(V)
    F = grid_faces(n, len(pr), True)
    uv = []
    m = len(pr)
    for j in range(m - 1):
        for i in range(n):
            for (ii, jj) in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)):
                rr = .48 * (1 - L[jj] / L[-1]) + .01
                q = 2 * np.pi * ii / n
                uv.append((.5 + rr * np.cos(q), .5 + rr * np.sin(q)))
    row = [(m - 1) * n + i for i in range(n)]
    for i in range(n // 2 - 1): F.append((row[i], row[i + 1], row[n - 2 - i], row[n - 1 - i]))
    uv = np.concatenate([uv, np.full(((n // 2 - 1) * 4, 2), .5)])
    # inner lining closes the crown opening from below
    V2 = np.concatenate([np.stack([r * np.cos(th), r * np.sin(th), 0 * th + h], 1) for r, h in ((.255, -.016), (.262, .02), (.255, .12), (.20, .22), (.06, .262))])
    F2 = [q[::-1] for q in grid_faces(n, 5, True)]
    rw = [4 * n + i for i in range(n)]
    F2 += [(rw[n - 1 - i], rw[n - 2 - i], rw[i + 1], rw[i]) for i in range(n // 2 - 1)]
    straw = merge([(V, F, uv), (V2, F2, np.full((len(F2) * 4, 2), .985))])
    fr = []; rs = np.random.RandomState(3)
    for _ in range(190):
        q = rs.rand() * 2 * np.pi; d = A(np.cos(q), np.sin(q), 0); tt = A(-np.sin(q), np.cos(q), 0) * rs.choice([-1, 1]); p = d * .508 + A(0, 0, .006 + .012 * np.sin(3 * q + .8) + .006 * np.sin(7 * q + 2))
        L_ = rs.uniform(.018, .050); C = spline(np.array([p, p + tt * L_ * .6 + d * .006, p + tt * L_ + d * rs.uniform(.006, .022) + A(0, 0, rs.uniform(-.010, .012))]), 5)
        t = tube(C, np.linspace(.0030, .0012, 5), 6); fr.append((t[0], t[1], np.full((len(t[1]) * 4, 2), .985)))
    straw = merge([straw] + fr)
    # red band
    bp = [(.292, .018), (.304, .022), (.302, .045), (.300, .070), (.297, .096), (.287, .102)]
    VB = np.concatenate([np.stack([(r + .0025 * np.sin(5 * th + j)) * np.cos(th), (r + .0025 * np.sin(5 * th + j)) * np.sin(th), h + .003 * np.sin(4 * th + 1) + 0 * th], 1) for j, (r, h) in enumerate(bp)])
    band = (VB, grid_faces(n, len(bp), True), grid_uv(n, len(bp), True, (0, 0, 8, 1)))
    out = []
    for V, F, uv in (straw, band):
        out.append(((V @ R + HATC), F, uv))
    return out


# ------------------------------------------------------------------ ROPE
def twisted(C, r, strands=3, pitch=.075, up=(0, 0, 1), n=8, seed=0):
    L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
    T, N, B = transport(C, up)
    parts = []
    for k in range(strands):
        a = L / pitch * 2 * np.pi + k * 2 * np.pi / strands
        H = C + (N * np.cos(a)[:, None] + B * np.sin(a)[:, None]) * r * .50
        parts.append(tube(H, np.full(len(C), r * .56), n, up))
    return merge(parts)


def rope_mesh():
    f = torso.torso_field()
    P = [(0, -.36, 4.170), (-.13, -.33, 4.200), (-.27, -.26, 4.290), (-.375, -.12, 4.370), (-.395, .06, 4.420), (-.31, .24, 4.430), (-.13, .345, 4.41)]
    P = P + [(0, .375, 4.40)] + [(-x, y, z) for x, y, z in P[:0:-1]]
    P = P + [P[0]]
    C = spline(np.array(P), 360)
    d = f(C); g = f.grad(C)
    C = C + g * np.maximum(.026 - d, 0)[:, None]
    jf = jacket_field()
    dj = jf(C)
    C = C + jf.grad(C) * (np.maximum(.058 - dj, 0) * np.clip((C[:, 1] + .33) / .10, 0, 1))[:, None]
    # settle the front section on to the skin
    fr = C[:, 1] < -.22
    C[fr] = C[fr] - g[fr] * np.maximum(d[fr] - .03, 0)[:, None] * .8
    for _ in range(12): C[1:-1] = C[1:-1] * .5 + (C[:-2] + C[2:]) * .25
    parts = [twisted(C, .0165)]
    y0 = C[0]
    # knot : two small loops and two hanging ends
    def on(x, z, h=.022):
        q, _ = raycast(f, A(x, 0, z)[None], A(0, -1, 0)[None], 1.0)
        return A(x, q[0, 1] - h, z)
    k = y0
    parts.append(twisted(spline(np.array([k + A(-.028, -.004, .014), k + A(-.012, -.034, .004), k + A(.016, -.036, -.012), k + A(.026, -.006, -.026), k + A(.004, .012, -.014), k + A(-.020, -.004, .010)]), 70), .0140))
    parts.append(twisted(spline(np.array([k + A(.028, -.004, .014), k + A(.010, -.028, .012), k + A(-.014, -.040, -.010), k + A(-.026, -.010, -.028), k + A(-.004, .010, -.012)]), 60), .0140))
    for sg, dx, dz in ((-1, .062, .128), (1, .062, .124)):
        E = spline(np.array([k + A(-sg * .012, -.020, .000), k + A(sg * .012, -.034, -.022), on(sg * dx * .62, k[2] - dz * .55, .028), on(sg * dx, k[2] - dz)]), 60)
        parts.append(twisted(E, .0135))
        parts.append(tube(np.array([E[-1] + (E[-1] - E[-4]) * t for t in (-.9, -.6, 0, .5, .7)]), np.array([.013, .0175, .019, .017, .008]), 10))
    # cord to the hat
    for sg in (-1, 1):
        E = spline(np.array([(sg * .27, .27, 4.475), (sg * .30, .36, 4.44), (sg * .305, .47, 4.33), (sg * .275, .575, 4.19)]), 60)
        parts.append(twisted(E, .010))
    return merge(parts)


# ------------------------------------------------------------------ FUR CUFFS (one leg, +x)
def fur_mesh(seed=5, tufts=640, hairs=1700):
    """sherpa cuff: a dense wool surface sculpted from overlapping curled tufts, with short loose hairs breaking the outline."""
    from scipy.spatial import cKDTree
    c = A(.425, -.052, 1.425); r = np.random.RandomState(seed); R0, R1, hz = .292, .044, .110

    def surf(a, b):
        rr = R0 + R1 * np.cos(b) * (1 + .10 * np.sin(5 * a + 1))
        return np.stack([np.sin(a) * rr, -np.cos(a) * rr, hz * np.sin(b) * (1 + .05 * np.sin(4 * a)) + .010 * np.sin(3 * a + .5)], -1) + c

    def normal(a, b):
        e = 1e-3; p = surf(a, b); n = norm(np.cross(surf(a + e, b) - p, surf(a, b + e) - p)); ax = c + np.stack([np.sin(a) * R0, -np.cos(a) * R0, 0 * a], -1)
        return p, n * np.sign((n * (p - ax)).sum(-1, keepdims=True))
    na, nb = 336, 88
    a, b = (q.ravel() for q in np.meshgrid(np.linspace(0, 2 * np.pi, na, endpoint=False), np.linspace(0, 2 * np.pi, nb, endpoint=False)))
    P, N = normal(a, b)
    ca, cb = r.rand(tufts) * 2 * np.pi, r.uniform(-2.3, 2.3, tufts); CP, CN = normal(ca, cb); cr = r.uniform(.028, .044, tufts); ch = r.uniform(.008, .014, tufts)
    cu = norm(r.randn(tufts, 3) + A(0, 0, -1.2)); cu = norm(cu - CN * (cu * CN).sum(1, keepdims=True)); cv = np.cross(CN, cu); hd = r.choice([-1, 1], tufts)
    d, ix = cKDTree(CP).query(P, k=7)
    H = np.zeros(len(P))
    for m in range(7):                                                     # every tuft is a domed comma with combed grooves spiralling to its tip
        q = ix[:, m]; D = P - CP[q]; x, y = (D * cu[q]).sum(1) / cr[q], (D * cv[q]).sum(1) / cr[q]
        rad = np.hypot(x, y * 1.35); an = np.arctan2(y, x)
        dome = np.sqrt(np.maximum(1 - rad ** 2, 0)); gr = np.cos(6 * an + hd[q] * 5.5 * rad + q) * np.clip(rad * 2, 0, 1) * dome
        H = np.maximum(H, ch[q] * (dome * (1 + .35 * x) + .17 * gr))
    H += .0022 * np.sin(P @ A(210, 90, 160) + 3 * np.sin(P @ A(60, -80, 70)))
    V = P + N * (H - .004)[:, None]
    F = grid_faces(na, nb, True) + [((nb - 1) * na + i, (nb - 1) * na + (i + 1) % na, (i + 1) % na, i) for i in range(na)]
    sh = np.clip(H / .016, .03, .97); parts = [(V, F, np.stack([np.full(4 * len(F), .5), sh[np.array(F).ravel()]], 1))]
    # loose curly hairs lying on the wool
    ha, hb = r.rand(hairs) * 2 * np.pi, r.uniform(-2.2, 2.2, hairs); p, n = normal(ha, hb); q = cKDTree(CP).query(p)[1]
    h0 = np.interp(cKDTree(P).query(p)[1], np.arange(len(H)), H); p = p + n * (h0 - .006)[:, None]
    t0 = norm(cu[q] + .9 * r.randn(hairs, 3)); t0 = norm(t0 - n * (t0 * n).sum(1, keepdims=True)); bt = np.cross(n, t0)
    L, w, sw = r.uniform(.012, .022, hairs), r.uniform(.0016, .0027, hairs), r.uniform(-1.6, 1.6, hairs)
    m, k = 5, 4; ang = np.linspace(0, 2 * np.pi, k, endpoint=False); Vt = np.zeros((hairs, m, k, 3))
    for j_, t in enumerate(np.linspace(0, 1, m)):
        C = p + n * (L * (.62 * np.sin(t * 2.5)))[:, None] + t0 * (L * t * .8)[:, None] + bt * (L * sw * .35 * t ** 2)[:, None]
        rr = w * np.sqrt(max(1 - t ** 3, 0)) + .0005; Vt[:, j_] = C[:, None] + rr[:, None, None] * (bt[:, None] * np.cos(ang)[None, :, None] + n[:, None] * np.sin(ang)[None, :, None])
    f1 = np.array(grid_faces(k, m, True) + [((m - 1) * k, (m - 1) * k + 1, (m - 1) * k + 2, (m - 1) * k + 3)])
    Ft = (f1[None] + np.arange(hairs)[:, None, None] * (m * k)).reshape(-1, 4)
    parts.append((Vt.reshape(-1, 3), [tuple(q_) for q_ in Ft], np.tile(np.array([(.5, .55 + .4 * (i // k) / (m - 1)) for q_ in f1 for i in q_]), (hairs, 1))))
    return merge(parts)


# ------------------------------------------------------------------ SANDALS (one foot, +x)
def sandal_mesh():
    L = limbs
    g = L.ANK * A(1, 1, 0)
    out = [(-.185, .0), (-.165, .085), (-.05, .115), (.10, .125), (.27, .185), (.42, .200), (.525, .165), (.555, .085), (.525, -.02), (.455, -.115), (.34, -.180), (.18, -.170), (.03, -.125), (-.09, -.112), (-.165, -.08)]
    from head import closed
    n = 96
    O = closed(out, n)
    ce = O.mean(0)
    to = lambda q, z: g + L.FD * q[..., :1] + L.FS * q[..., 1:] + A(0, 0, 1) * (z if np.ndim(z) else z)
    parts = []
    # sole : concentric quad rings, top and bottom
    zt, zb = L.SOLE - .004, .008
    rows = []
    for t, z in ((.25, zb), (.6, zb), (.9, zb), (.985, zb + .006), (1.0, (zt + zb) / 2), (.985, zt - .006), (.94, zt), (.7, zt), (.45, zt), (.2, zt)):
        rows.append(to(ce + (O - ce) * t, z))
    V = np.concatenate(rows); F = grid_faces(n, len(rows), True)
    if torso.vnormals(V, F)[n * 7][2] < 0: F = [q[::-1] for q in F]
    fl = F[0] == grid_faces(n, 2, True)[0]
    uv = []
    for q in F:
        for i in q:
            d = V[i] - g; uv.append((.5 + (d @ L.FS) * 1.2, .3 + (d @ L.FD) * 1.0))
    for r_, inv in ((0, True), (len(rows) - 1, False)):
        for i in range(n // 2 - 1):
            q = (r_ * n + i, r_ * n + i + 1, r_ * n + n - 2 - i, r_ * n + n - 1 - i)
            F.append(q if (inv != fl) else q[::-1]); uv += [(.5, .5)] * 4
    parts.append((V, F, np.array(uv)))
    # braided rope edge, two stacked coils
    OC = np.r_[O, O[:1]]
    for z in (.026, .056):
        C = to(ce + (np.repeat(OC, 1, 0) - ce) * .995, z)
        C = np.stack([np.interp(np.linspace(0, n, n * 4 + 1), np.arange(n + 1), C[:, i]) for i in range(3)], 1)
        parts.append(twisted(C, .0185, 2, .060, n=6))
    # straps follow the foot surface
    f = L.leg_field()
    def strap(pts, r, k=70, lift=.55):
        C = spline(np.array(pts), k)
        s = np.linspace(0, 1, k)
        for _ in range(4):
            d = f(C); gr = f.grad(C)
            inside = np.clip(np.minimum(s, 1 - s) * 12, 0, 1)
            C = C - gr * ((d - r * lift) * np.where(d < r * lift, 1, inside))[:, None]
            C[1:-1] = C[1:-1] * .5 + (C[:-2] + C[2:]) * .25
        return twisted(C, r, 2, .085, n=8)
    p = lambda fd, fs, z: g + L.FD * fd + L.FS * fs + A(0, 0, 1) * z
    toe = p(.375, .088, L.SOLE + .005)
    parts.append(strap([toe, p(.366, .088, .172), p(.27, .10, .24), p(.16, .125, .17), p(.06, .125, .07)], .021))
    parts.append(strap([toe, p(.366, .086, .172), p(.29, .0, .25), p(.20, -.10, .20), p(.12, -.165, .07)], .021))
    parts.append(strap([p(.10, .135, .07), p(.13, .12, .20), p(.15, .02, .32), p(.13, -.09, .24), p(.06, -.150, .07)], .021))
    return merge(parts)


# ------------------------------------------------------------------ SMOKE
def ring_fit(P):
    """pull the halo down/in and back so it sits where the sheet draws it."""
    P = np.array(P, float); u = np.clip((P[:, 2] - 4.60) / .90, 0, 1.05)
    P[:, 0] *= 1 - .055 * u; P[:, 1] += .075 * np.clip(u * 2, 0, 1)
    P[:, 1] -= .055 * np.exp(-((P[:, 2] - 3.55) / .30) ** 2) - .045 * np.exp(-((P[:, 2] - 4.22) / .16) ** 2)
    P[:, 2] -= .095 * u
    return P


def smoke_path():
    # half of the loop on the character's left (+x); x mirrored with small asymmetries for the other half
    L = [(1.265, .52, 2.475, .012), (1.17, .36, 2.58, .045), (1.055, .12, 2.70, .078), (1.055, -.07, 2.88, .088), (1.00, -.21, 3.02, .090), (.875, -.31, 3.15, .088), (.845, -.39, 3.34, .092), (.760, -.48, 3.52, .092),
         (.735, -.520, 3.69, .092), (.665, -.520, 3.87, .094), (.625, -.470, 4.05, .096), (.665, -.390, 4.24, .098), (.695, -.250, 4.38, .104), (.780, -.070, 4.50, .114), (.900, .10, 4.61, .130),
         (1.005, .26, 4.75, .140), (.985, .37, 4.90, .138), (1.010, .47, 5.05, .146), (.900, .57, 5.18, .142), (.750, .65, 5.31, .146), (.620, .71, 5.41, .152), (.450, .75, 5.43, .142), (.290, .78, 5.44, .138), (.130, .80, 5.48, .148), (-.02, .81, 5.51, .154)]
    R = [(-x * (1.0 + .012 * np.sin(i * 1.7)), y + .012 * np.sin(i * 2.3), z + .022 * np.sin(i * 1.3 + 1), r) for i, (x, y, z, r) in enumerate(L[:-1])]
    return ring_fit(np.array(L + R[::-1]))


def smoke_field(C, seed=1, curls=True):
    """puffs strung along the path; swirl grooves carved into the larger ones."""
    r = np.random.RandomState(seed)
    f = Sculpt()
    n = len(C)
    step = max(1, n // 95)
    big = lambda q: np.clip((q - .11) / .04, 0, 1)
    for i in range(0, n - step, step):
        f.add(Cone(C[i, :3], C[i + step, :3], C[i, 3] * (.92 - .38 * big(C[i, 3])), C[i + step, 3] * (.92 - .38 * big(C[i + step, 3]))), .02 if i else 0)
    L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C[:, :3], axis=0), axis=1))]
    pos = .12
    T = tangents(C[:, :3])
    j = 0
    while pos < L[-1] - .12:
        i = int(np.searchsorted(L, pos)); rad = C[i, 3]
        q = norm(np.cross(T[i], r.randn(3)))
        if j % 2: q = -q
        g = big(rad)
        f.add(Ell(C[i, :3] + q * rad * (.16 + .34 * g), np.full(3, rad * (r.uniform(.84, .96) + g * r.uniform(.05, .34)))), rad * (.6 - .30 * g))
        pos += rad * r.uniform(1.0, 1.35 + .25 * g); j += 1
    return f


SWIRLS = [((-.170, 5.505), .165, 1), ((.500, 5.440), .155, -1), ((-.930, 5.060), .145, 1), ((1.000, 4.760), .120, -1), ((.930, 5.110), .130, -1), ((-.560, 5.390), .120, -1)]


def swirl_curves(C):
    """scroll curls on viewer-facing puffs: (centre, R, groove polyline in x-z, groove half width)."""
    out = []
    for (x, z), R, hand in SWIRLS:
        x, _, z = ring_fit([(x, 0, z)])[0]
        i = np.argmin(np.hypot(C[:, 0] - x, C[:, 2] - z))
        c = A(x, C[i, 1] - C[i, 3] * .95 + R * .72, z)
        t = np.linspace(0, 1, 70)
        a = hand * (t * 1.65 * 2 * np.pi - .9)
        rr = R * (.10 + .88 * (1 - t) ** 1.05)
        out.append((c, R, np.stack([x + rr * np.cos(a), z + rr * np.sin(a)], 1), R * np.interp(t, [0, .15, .6, 1], [.10, .13, .11, .07])))
    return out


def swirl_depth(P, N, sw):
    """0..1 groove profile and 0..1 lip profile for one scroll at points P (front-facing only)."""
    c, R, G, w = sw
    k = np.nonzero((np.hypot(P[:, 0] - c[0], P[:, 2] - c[2]) < R * 1.35) & (P[:, 1] < c[1] + .02) & (N[:, 1] < -.05))[0]
    q = P[k][:, [0, 2]]; best = np.full(len(k), 9.); amp = np.zeros(len(k)); m = len(G) - 1
    for i, (g0, g1, ww) in enumerate(zip(G[:-1], G[1:], w)):
        ab = g1 - g0; t = np.clip((q - g0) @ ab / (ab @ ab), 0, 1)
        d = np.linalg.norm(q - g0 - t[:, None] * ab, axis=1) / ww; hit = d < best
        best = np.where(hit, d, best); amp = np.where(hit, np.clip((i + t) / m / .22, 0, 1) ** 1.5, amp)
    f = np.clip(-N[k, 1] * 2.2, 0, 1) * amp
    return k, np.exp(-best ** 2) * f, np.exp(-((best - 1.75) / .7) ** 2) * f


def smoke_curve():
    return spline(smoke_path(), 600)


def smoke_mesh(levels=2):
    K = smoke_path()
    C = spline(K, 600)
    f = smoke_field(C)
    SW = swirl_curves(C)
    for c, R, G, w in SW:
        f.add(Ell(c, (R * 1.10, R * .92, R * 1.10)), .09)
    n, m = 420, 24
    s = np.linspace(0, len(C) - 1, n)
    Cc = np.stack([np.interp(s, np.arange(len(C)), C[:, i]) for i in range(4)], 1)
    T, N, B = transport(Cc[:, :3], (0, 0, 1))
    a = np.linspace(0, 2 * np.pi, m, endpoint=False)
    V = (Cc[:, None, :3] + (Cc[:, 3] * 1.0)[:, None, None] * (N[:, None] * np.cos(a)[None, :, None] + B[:, None] * np.sin(a)[None, :, None])).reshape(-1, 3)
    F = grid_faces(m, n, True); uv = grid_uv(m, n, True, (0, 0, 1, 1))
    for row, fl in ((0, True), (n - 1, False)):
        for i in range(m // 2 - 1):
            q = (row * m + i, row * m + i + 1, row * m + m - 2 - i, row * m + m - 1 - i); F.append(q[::-1] if fl else q)
    uv = np.concatenate([uv, np.full(((m // 2 - 1) * 8, 2), .5)])
    V = project(f, V, 8, .05); V = relax(f, V, F, 6, .5)
    for l in range(levels):
        V, F, uv = subdivide(V, F, uv)
        V = project(f, V, 4, .03)
        if l == 0: V = relax(f, V, F, 6, .5)
    N = torso.vnormals(V, F)
    for sw in SW:
        k, g, lip = swirl_depth(V, N, sw)
        V[k] += N[k] * (sw[1] * (-.17 * g + .045 * lip))[:, None]
    return V, F, uv


def wisps_mesh():
    """extra loops named in the written brief (arms, waist, legs) - kept as a separate, optional object."""
    P = [
        [(1.05, -.35, 2.05, .012), (1.25, -.42, 1.86, .045), (1.30, -.18, 1.66, .062), (1.12, .16, 1.52, .066), (.80, .34, 1.32, .062), (.44, .32, 1.12, .058), (.20, .10, .95, .056), (.24, -.22, .82, .054), (.50, -.38, .72, .048), (.80, -.32, .60, .036), (.98, -.12, .52, .010)],
        [(-.92, .30, 1.98, .012), (-1.12, .36, 1.74, .046), (-1.05, .10, 1.52, .062), (-.92, -.25, 1.30, .064), (-.62, -.42, 1.10, .058), (-.30, -.26, .92, .054), (-.24, .10, .78, .052), (-.48, .36, .66, .046), (-.80, .34, .50, .034), (-1.0, .16, .42, .010)],
        [(1.20, -.62, 3.50, .010), (1.52, -.52, 3.40, .042), (1.86, -.22, 3.18, .056), (1.92, .22, 3.02, .060), (1.62, .56, 2.92, .056), (1.22, .46, 2.80, .050), (1.05, .16, 2.60, .038), (1.12, -.10, 2.42, .010)],
        [(-1.20, -.62, 3.50, .010), (-1.52, -.52, 3.38, .042), (-1.86, -.22, 3.16, .056), (-1.92, .22, 3.00, .060), (-1.62, .56, 2.88, .056), (-1.22, .46, 2.78, .050), (-1.05, .16, 2.58, .038), (-1.12, -.10, 2.40, .010)]]
    parts = []
    for k, p in enumerate(P):
        C = spline(np.array(p), 260)
        C[:, 3] = np.maximum(C[:, 3], .006)
        f = smoke_field(C, 20 + k)
        n, m = 130, 12
        s = np.linspace(0, 259, n)
        Cc = np.stack([np.interp(s, np.arange(260), C[:, i]) for i in range(4)], 1)
        T, N, B = transport(Cc[:, :3], (0, 0, 1))
        a = np.linspace(0, 2 * np.pi, m, endpoint=False)
        V = (Cc[:, None, :3] + Cc[:, 3][:, None, None] * (N[:, None] * np.cos(a)[None, :, None] + B[:, None] * np.sin(a)[None, :, None])).reshape(-1, 3)
        F = grid_faces(m, n, True); uv = grid_uv(m, n, True)
        for row, fl in ((0, True), (n - 1, False)):
            for i in range(m // 2 - 1):
                q = (row * m + i, row * m + i + 1, row * m + m - 2 - i, row * m + m - 1 - i); F.append(q[::-1] if fl else q)
        uv = np.concatenate([uv, np.full(((m // 2 - 1) * 8, 2), .5)])
        V = relax(f, project(f, V, 6, .03), F, 3, .5)
        V, F, uv = subdivide(V, F, uv); V = project(f, V, 4, .03)
        parts.append((V, F, uv))
    return merge(parts)
