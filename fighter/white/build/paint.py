"""Hand-drawn look textures:  python paint.py <cache dir> <tex dir> [part ...]

Every texture is RGBA: RGB = lit colour with the ink already drawn on it, A = tone bias (0.5 neutral,
lower = pushed into shadow). Strokes are laid in object space, so UV seams never show."""
import sys, os, time, pickle
for _k in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS"):
    os.environ.setdefault(_k, "1")                            # one thread per worker process
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
from PIL import Image
from scipy import ndimage as ndi
from scipy.spatial import cKDTree

C8 = lambda h: np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], float) / 255
SKIN, INK, INK_SOFT = C8("#f6cda6"), C8("#2a1519"), C8("#8c4a3e")
RES = float(os.environ.get("TEX", 1))


def noise(P, f, seed=0, oct=2):
    """band-limited noise in [-1, 1], single precision (millions of texels)."""
    r, P = np.random.RandomState(seed), np.asarray(P, np.float32)
    v, a, tot = np.zeros(len(P), np.float32), 1.0, 0.0
    for o in range(oct):
        for _ in range(3):
            k, q = (norm(r.randn(3)) * f * 2 ** o).astype(np.float32), (norm(r.randn(3)) * f * 2 ** o * .7).astype(np.float32)
            v += np.float32(a / 1.8) * np.sin(P @ k + np.float32(2.2) * np.sin(P @ q + np.float32(r.rand() * 6)) + np.float32(r.rand() * 6))
        tot += a
        a *= .5
    return np.clip(v / tot, -1, 1)


def cavity(V, F):
    """signed curvature, positive in valleys."""
    ad, N, Fa = adjacency(F, len(V)), vnormals(V, F), np.array(F)
    e, c = np.zeros(len(V)), np.zeros(len(V))
    for k in range(4):
        np.add.at(e, Fa[:, k], np.linalg.norm(V[Fa[:, k]] - V[Fa[:, (k + 1) % 4]], axis=1))
        np.add.at(c, Fa[:, k], 1)
    h = e / np.maximum(c, 1)
    k = ((ad @ V - V) * N).sum(1) / np.maximum(h, 1e-5) ** 2
    for _ in range(9):                                                            # removes the grid of the quads, keeps the folds
        k = .4 * k + .6 * (ad @ k)
    return k


def raster(F, uv, attr, res):
    """interpolate per-vertex attributes over the UV layout. Row 0 is v = 0."""
    F, uv = np.array(F), np.asarray(uv, float).reshape(-1, 4, 2) * res - .5
    _, first = np.unique(np.round(np.c_[uv.mean(1), uv.max(1) - uv.min(1)], 2), axis=0, return_index=True)
    first.sort()
    F, uv = F[first], uv[first]
    out = np.zeros((res * res, attr.shape[1]), np.float32)
    hit = np.zeros(res * res, bool)
    for tri in ((0, 1, 2), (0, 2, 3)):
        p, f = uv[:, tri], F[:, tri]
        lo, hi = np.floor(p.min(1)).astype(int), np.ceil(p.max(1)).astype(int)
        sz = (hi - lo).max(1) + 1
        for k in (2, 4, 8, 12, 16, 24, 32, 48, 64, 128, 256, 512, 1024, 2048, 4096):
            sel = np.where((sz <= k) & (sz > {2: 0, 4: 2, 8: 4, 12: 8, 16: 12, 24: 16, 32: 24, 48: 32, 64: 48}.get(k, k // 2)))[0]
            step = max(1, int(3e6 // (k * k)))
            gy, gx = np.mgrid[:k, :k]
            g = np.stack([gx.ravel(), gy.ravel()], 1)
            for a in range(0, len(sel), step):
                s = sel[a:a + step]
                P = lo[s][:, None] + g[None]
                A_, B_, C_ = p[s, 0][:, None], p[s, 1][:, None], p[s, 2][:, None]
                cr = lambda u, v: u[..., 0] * v[..., 1] - u[..., 1] * v[..., 0]
                ar = cr(B_ - A_, C_ - A_)
                ar = np.where(np.abs(ar) < 1e-9, 1e-9, ar)
                w1, w2 = cr(P - A_, C_ - A_) / ar, cr(B_ - A_, P - A_) / ar
                w0 = 1 - w1 - w2
                m = (w0 > -.001) & (w1 > -.001) & (w2 > -.001) & (P >= 0).all(-1) & (P < res).all(-1)
                i, j = np.where(m)
                q = P[i, j]
                ix = q[:, 1] * res + q[:, 0]
                fa = f[s[i]]
                out[ix] = attr[fa[:, 0]] * w0[i, j, None] + attr[fa[:, 1]] * w1[i, j, None] + attr[fa[:, 2]] * w2[i, j, None]
                hit[ix] = True
    return out, hit.reshape(res, res)


class Canvas:
    """covered texels as a point list, with painting helpers."""

    def __init__(s, d, res, base, extra=(), rest=None):
        res = int(res * RES)
        V, F = d["V"], d["F"]
        N = vnormals(V, F)
        cv = cavity(V, F)
        cols = [V, N, cv[:, None]] + [np.asarray(d[e], float).reshape(len(V), -1) for e in extra] + ([rest, vnormals(rest, F)] if rest is not None else [])
        buf, s.hit = raster(F, d["uv"], np.concatenate(cols, 1), res)
        s.res, s.ix = res, np.where(s.hit.ravel())[0]
        q, t = np.asarray(d['uv']).reshape(-1, 4, 2), np.array(F)
        au = np.abs(np.cross(np.c_[q[:, 2] - q[:, 0], 0 * q[:, 0, :1]], np.c_[q[:, 3] - q[:, 1], 0 * q[:, 0, :1]])[:, 2])
        av = np.linalg.norm(np.cross(V[t[:, 2]] - V[t[:, 0]], V[t[:, 3]] - V[t[:, 1]]), axis=1)
        s.texel = 1 / (res * np.sqrt(np.median(au / np.maximum(av, 1e-12))))             # size of one texel in sheet units
        b = buf[s.ix]
        s.P, s.N, s.cav, s.extra = b[:, :3], b[:, 3:6], b[:, 6], b[:, 7:]
        s.uv = np.stack([s.ix % res, s.ix // res], 1) / res
        s.rgb = np.tile(np.asarray(base, float), (len(s.ix), 1)).astype(np.float32)
        s.bias = np.full(len(s.ix), .5, np.float32)

    def mix(s, col, a):
        s.rgb += (np.asarray(col) - s.rgb) * np.clip(a, 0, 1)[:, None]

    def shade(s, a):
        s.bias -= np.asarray(a, np.float32)

    def line(s, pts, w, col=INK, a=1.0, tip=(.25, .45), proj=None, sel=None, soft=.0022, n=160, wob=0.0, seed=0):
        """a pen stroke: pressure swells in the middle and dies out at both ends."""
        pts = np.asarray(pts, float)
        soft = max(soft, 1.5 * s.texel)
        Q = s.P if proj is None else s.P[:, proj]
        q = path(pts, n) if len(pts) > 2 else pts[0] + (pts[1] - pts[0]) * np.linspace(0, 1, n)[:, None]
        if wob:
            r = np.random.RandomState(seed)
            q = q + wob * np.stack([np.sin(np.linspace(0, 9, n) + r.rand() * 6), np.sin(np.linspace(0, 7, n) + r.rand() * 6)] + [np.zeros(n)] * (q.shape[1] - 2), 1)
        R = w + soft * 2
        m = np.all((Q > q.min(0) - R) & (Q < q.max(0) + R), 1)
        if sel is not None:
            m &= sel
        k = np.where(m)[0]
        if not len(k):
            return
        d, j = cKDTree(q).query(Q[k], distance_upper_bound=R)
        ok = np.isfinite(d)
        k, d, t = k[ok], d[ok], j[ok] / (n - 1)
        pr = np.minimum(1, t / max(tip[0], 1e-3)) ** .7 * np.minimum(1, (1 - t) / max(tip[1], 1e-3)) ** .7
        c = np.clip((w * (.10 + .90 * pr) - d) / soft + .5, 0, 1) * a * np.minimum(1, pr * 6 + .15)
        s.rgb[k] += (np.asarray(col) - s.rgb[k]) * c[:, None]

    def line3(s, pts, w, sel=None, P=None, flat=False, **k):
        """pen stroke snapped onto the surface. pts are 3-D guides (flat=True: x, z only, depth comes from the surface)."""
        P = s.P if P is None else P
        m = np.where(np.ones(len(P), bool) if sel is None else sel)[0]
        if len(m) < 50:
            return
        pts = np.asarray(pts, float)
        q = path(pts, 70) if len(pts) > 2 else pts[0] + (pts[1] - pts[0]) * np.linspace(0, 1, 70)[:, None]
        sub = m[::max(1, len(m) // 400000)]
        ax = [0, 2] if flat else [0, 1, 2]
        d, j = cKDTree(P[sub][:, ax]).query(q)
        q = P[sub[j]].astype(float)
        for _ in range(6):
            q[1:-1] = q[1:-1] * .5 + (q[:-2] + q[2:]) * .25
        d, j = cKDTree(P[sub]).query(q)                                              # back onto the surface after smoothing
        q = P[sub[j]].astype(float)
        keep = s.P
        s.P = P
        s.line(q, w, sel=sel, **k)
        s.P = keep

    def crease(s, v, t, w, col=INK, a=1.0, brk=.25, f=7.0, seed=1):
        """ink where a smooth field exceeds t; noise breaks the line as a dry pen would."""
        if isinstance(t, tuple):                                                 # (quantile, floor): only the deepest folds get ink
            t = max(np.quantile(v[::7], t[0]), t[1])
        b = noise(s.P, f, seed) * brk * t
        s.mix(col, smooth(t + b, t + b + w, v) * a)

    def save(s, path):
        im = np.zeros((s.res * s.res, 4), np.float32)
        im[s.ix, :3] = s.rgb
        im[s.ix, 3] = s.bias
        im = im.reshape(s.res, s.res, 4)
        if not s.hit.all():
            d, i = ndi.distance_transform_edt(~s.hit, return_indices=True)
            im = im[i[0], i[1]]
        im = im[::-1]
        Image.fromarray((np.clip(im, 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(path, compress_level=3)


def skin(c, flush=True):
    # very flat base; only a slow temperature drift, as in a painted cel
    c.rgb *= 1 + .018 * noise(c.P, 2.2, 4)[:, None] * [1, .9, .7]


def t_head(d, out):
    c = Canvas(d, 4096, SKIN, ("dark",))
    skin(c)
    P, fr = c.P, c.N[:, 1] < -.30
    X, Z = P[:, 0], P[:, 2]
    F2 = [0, 2]
    L = lambda pts, w, **k: c.line(pts, w, proj=F2, sel=fr & (P[:, 1] < -.15), **k)
    for s in (1, -1):                                                            # flat blush, as one painted shape
        q = np.hypot((X - s * .175) / .060, (Z - 4.108) / .022)
        c.mix(C8("#f0a88c"), smooth(1.04, .96, q) * .38 * fr)
        # very few lines: a crease at the smile corners, one under the eye, a frown
        L([(s * .214, 4.118), (s * .224, 4.098), (s * .222, 4.078)], .0030, tip=(.3, .5))
        L([(s * .090, 4.113), (s * .128, 4.104), (s * .164, 4.110)], .0018, col=INK_SOFT, a=.8)
        L([(s * .017, 4.236), (s * .013, 4.218), (s * .019, 4.202)], .0021, tip=(.4, .5), a=.9)
        L([(s * .010, 4.108), (s * .019, 4.105), (s * .027, 4.111)], .0030, tip=(.3, .3))
    L([(.022, 4.300), (.034, 4.322), (.040, 4.350)], .0016, col=INK_SOFT)
    L([(-.018, 4.296), (-.026, 4.316), (-.028, 4.336)], .0016, col=INK_SOFT)
    L([(.010, 4.182), (.014, 4.156), (.016, 4.132)], .0019, tip=(.7, .2), a=.85)
    L([(-.034, 3.918), (.000, 3.913), (.036, 3.919)], .0022, col=INK_SOFT)
    # scar under the left eye: one cut, two stitches
    L([(.118, 4.108), (.158, 4.098), (.204, 4.103)], .0030, col=C8("#4a1d1c"), tip=(.12, .2))
    for x, z, a in ((.146, 4.101, .35), (.172, 4.099, .05)):
        L([(x - a * .010, z + .017), (x + a * .010, z - .015)], .0022, col=C8("#4a1d1c"), tip=(.2, .2))
    c.shade(.30 * smooth(.022, .014, np.hypot(X * .75, Z - 4.100)) * fr * (Z < 4.108))
    dk = np.clip(c.extra[:, 0], 0, 1)
    c.mix(C8("#38101a"), smooth(.35, .65, dk))
    c.save(out)


def t_ears(d, out):
    """drawn flat in the ear's own plane: rim, bowl in shade, inner fold."""
    R = int(1024 * RES)
    v, u = (np.mgrid[:R, :R] + .5) / R
    y, z = (u - .5) * .14, (v - .5) * .18                                             # local ear axes: y back, z up
    im = np.zeros((R, R, 4), np.float32)
    im[..., :3], im[..., 3] = SKIN, .5
    px = .14 / R
    P = np.stack([y.ravel(), z.ravel()], 1)

    def pen(pts, w, col=INK, tip=(.25, .4)):
        q = path(pts, 200)
        d, j = cKDTree(q).query(P, distance_upper_bound=.02)
        t = np.minimum(j, 199) / 199
        pr = np.minimum(1, t / tip[0]) ** .7 * np.minimum(1, (1 - t) / tip[1]) ** .7
        a = np.clip((w * (.12 + .88 * pr) - d) / (1.5 * px) + .5, 0, 1).reshape(R, R)
        im[..., :3] += (np.asarray(col) - im[..., :3]) * a[..., None]
    from PIL import ImageDraw
    bowl = path([(-.012, .040), (.010, .041), (.023, .024), (.022, -.002), (.010, -.026), (-.008, -.036), (-.018, -.026), (-.010, -.008), (-.016, .010), (-.022, .028), (-.012, .040)], 120)
    g = Image.new("L", (R, R), 0)
    ImageDraw.Draw(g).polygon([((a / .14 + .5) * R, (b / .18 + .5) * R) for a, b in bowl], fill=255)
    m = np.asarray(g, np.float32) / 255
    im[..., 3] -= .42 * m
    im[..., :3] += (C8("#e9a98a") - im[..., :3]) * (m * .55)[..., None]
    pen([(-.022, .030), (-.008, .043), (.012, .041), (.024, .022), (.022, -.004), (.010, -.027), (-.006, -.037)], .0024, tip=(.2, .35))
    pen([(-.016, .016), (.002, .022), (.012, .008), (.008, -.010), (-.002, -.018)], .0020, tip=(.3, .5))
    pen([(-.022, .006), (-.014, -.004), (-.018, -.018)], .0020)
    Image.fromarray((np.clip(im[::-1], 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(out)


def scar_sdf(x, z):
    """jagged X across the chest: signed distance-like field (negative inside) plus the distance to its spine."""
    best, tpar = np.full(len(x), 9.0), np.zeros(len(x))
    r = np.random.RandomState(6)
    for a, b, w in (((-.215, 3.590), (.300, 3.155), .050), ((.265, 3.600), (-.215, 3.165), .048)):
        a, b = np.array(a), np.array(b)
        ab = b - a
        l = np.hypot(*ab)
        u = ab / l
        n = np.array([-u[1], u[0]])
        q = np.stack([x, z], 1) - a
        t, e = q @ u / l, q @ n - .014 * np.sin(np.pi * q @ u / l)
        k = 26
        tk = np.linspace(-.02, 1.02, k)
        up = w * (.62 + .75 * r.rand(k)) * np.where(np.arange(k) % 2, 1.18, .66)
        dn = w * (.62 + .75 * r.rand(k)) * np.where(np.arange(k) % 2, .66, 1.18)
        env = np.clip(np.minimum(t, 1 - t) / .20, 0, 1) ** .65 * (.82 + .35 * np.exp(-((t - .5) / .16) ** 2))
        h = np.where(e > 0, np.interp(t, tk, up), np.interp(t, tk, dn)) * env
        f = np.abs(e) - h
        f = np.where((t < 0) | (t > 1), np.maximum(f, np.maximum(-t, t - 1) * l), f)
        m = f < best
        best, tpar = np.where(m, f, best), np.where(m, e, tpar)
    return best, tpar


def t_body(d, out):
    c = Canvas(d, 4096, SKIN, ("crease",))
    skin(c)
    P, fr = c.P, c.N[:, 1] < .2
    X, Y, Z = P.T
    F2 = [0, 2]
    L = lambda pts, w, **k: c.line(pts, w, proj=F2, sel=fr, **k)
    k = c.extra[:, 0]
    # muscle drawing: a flat darker shape in each groove with a broken ink line at its core
    c.shade(.22 * smooth(.09, .17, k))
    c.crease(k, .170, .030, a=.92, brk=.22, f=6)
    for s in (1, -1):
        L([(s * .030, 3.700), (s * .110, 3.690), (s * .220, 3.715), (s * .330, 3.735)], .0055, tip=(.15, .5))
        L([(s * .046, 3.672), (s * .120, 3.660), (s * .190, 3.668)], .0030, col=INK_SOFT)
        L([(s * .028, 3.755), (s * .060, 3.830), (s * .086, 3.890)], .0026, tip=(.2, .6), col=INK_SOFT)
        for i in range(3):
            L([(s * (.215 + .012 * i), 3.185 - .060 * i), (s * (.262 + .010 * i), 3.205 - .060 * i), (s * (.300 + .008 * i), 3.245 - .060 * i)], .0042, tip=(.5, .3))
        for i in range(5):
            L([(s * (.150 + .016 * i), 3.272 + .004 * i), (s * (.163 + .016 * i), 3.246 + .004 * i)], .0022, col=INK_SOFT, tip=(.1, .7))
    L([(0, 3.640), (.003, 3.50), (-.002, 3.36), (.001, 3.28)], .0042, tip=(.3, .3))
    L([(-.006, 2.965), (0, 2.948), (.007, 2.962)], .0085, tip=(.3, .3))
    chin = 3.868 - .020 * np.cos(X * 16) + .012 * np.sin(X * 31 + 1)
    c.bias += .30 * smooth(3.66, 3.72, Z) * smooth(chin, chin - .006, Z)
    c.shade(.45 * smooth(chin - .004, chin + .004, Z))
    # scar
    f, e = scar_sdf(X, Z)
    f = np.where(fr, f, 9)
    c.mix(C8("#e9a184"), smooth(.030, .0, f) * .55)
    c.mix(C8("#b9564d"), smooth(.0015, -.0015, f))
    g = noise(P, 16, 3) + .5 * noise(P, 34, 5)
    c.mix(C8("#d27a69"), smooth(.05, .16, g) * smooth(-.006, -.014, f) * .9)
    c.mix(C8("#8f3836"), smooth(-.18, -.30, g) * smooth(-.004, -.010, f) * .8)
    c.mix(C8("#4b161b"), smooth(.0045, .0020, np.abs(f + .001)) * (.75 + .25 * np.sign(noise(P, 9, 8) + .5)))
    r = np.random.RandomState(4)
    for (a, b) in (((-.215, 3.590), (.300, 3.155)), ((.265, 3.600), (-.215, 3.165))):
        a, b = np.array(a), np.array(b)
        u = (b - a) / np.hypot(*(b - a))
        n = np.array([-u[1], u[0]])
        for t in np.linspace(.10, .90, 15):
            p = a + (b - a) * (t + r.uniform(-.015, .015))
            s = r.choice([-1, 1])
            o, l = r.uniform(.016, .034), r.uniform(.020, .040)
            L([p + n * s * o, p + n * s * (o + l) + u * r.uniform(-.012, .012)], .0026, col=C8("#5a1d20"), tip=(.1, .8))
    # back: spine and shoulder blades (only visible without the jacket)
    c.save(out)


def nail(c, P, N, ctr, along, up, a, b):
    """lighter plate with an ink cuticle; a = half length, b = half width."""
    along = norm(along - up * (along @ up))
    side = np.cross(up, along)
    q = P - ctr
    x, y, h = q @ along, q @ side, q @ up
    r = (np.abs(x / a) ** 2.6 + np.abs(y / b) ** 2.6) ** (1 / 2.6)
    on = (N @ up > .15) & (np.abs(h) < .04)
    c.mix(C8("#fde3cf"), smooth(1.02, .94, r) * on)
    c.mix(C8("#fff6ee"), smooth(.55, .62, x / a) * (r < .95) * on)
    c.mix(INK, smooth(.085, .045, np.abs(r - 1)) * on * smooth(1.05, .5, x / a))


def t_arm(d, out, left=True):
    import body as B
    c = Canvas(d, 2048, SKIN, ("crease",), rest=np.asarray(d["keys"]["Hand_Open"]))
    skin(c)
    k = c.extra[:, 0]
    R, RN = c.extra[:, 1:4], c.extra[:, 4:7]
    dors = RN @ B.HB > .10
    for n, (p, r, dr) in B.FING.items():
        sd = norm(np.cross(dr, B.HB))
        up = norm(B.HB - dr * (B.HB @ dr))
        # knuckle: two short arcs; joints: one line and its echo
        for o, w, m in ((-.010, .0021, .9), (.010, .0017, .65)):
            q = p[0] + dr * o + up * r[0]
            c.line3([q - sd * r[0] * .75 * m, q + dr * .007, q + sd * r[0] * .75 * m], w, sel=dors, P=R, tip=(.35, .35), col=INK if o < 0 else INK_SOFT)
        for i in (1, 2):
            for o, w in ((-.005, .0022), (.006, .0017)):
                q = p[i] + dr * o + up * r[i]
                c.line3([q - sd * r[i] * .7, q + dr * .003, q + sd * r[i] * .7], w, sel=dors, P=R, tip=(.35, .35), col=INK_SOFT)
        a_ = B.WR + B.HD * .20 * B.HK + (p[0] - B.KN) @ B.HF * B.HF * .62 + up * r[0]
        c.line3([a_, (a_ + p[0] + up * r[0]) / 2, p[0] + up * r[0] - dr * .03], .0022, sel=dors, P=R, tip=(.7, .2), col=INK_SOFT)
        nail(c, R, RN, p[3] - dr * .004 + up * r[3] * .9, dr, up, r[3] * .92, r[3] * .66)
    t, td = B.THUMB, B._td
    up = norm(B.THUMB_NAIL - td * (B.THUMB_NAIL @ td))
    nail(c, R, RN, t[3] + up * B.TR[3] * .9, td, up, B.TR[3] * .98, B.TR[3] * .70)
    c.shade(.20 * smooth(.030, .065, k))
    c.crease(np.where(c.cav > 4, k, 0), (.975, .050), .012, a=.9, brk=.25, f=9)
    c.crease(c.cav, (.993, 13.0), 3, a=.85, brk=.2, f=12)
    if left:
        w, h = B.WR, B.WR + (B.WR - B.EL) * .28
        ax = norm(h - w)
        for s, o, l in ((.35, .010, .07), (.55, -.022, .06)):
            p = w + (h - w) * s
            sd = norm(np.cross(ax, (0, -1, 0)))
            q = np.array([p + sd * (o - l * .5) + ax * .018, p + sd * (o + l * .5) - ax * .018])
            c.line(q[:, [0, 2]], .0045, proj=[0, 2], sel=c.N[:, 1] < 0, col=C8("#7c2b28"))
    c.save(out)


def t_leg(d, out, left=True):
    import body as B
    c = Canvas(d, 2048, SKIN, ("crease",))
    skin(c)
    k = c.extra[:, 0]
    c.shade(.20 * smooth(.045, .085, k))
    c.crease(np.where(c.cav > 3, k, 0), (.975, .070), .014, a=.9, brk=.25, f=8)
    c.crease(c.cav, (.990, 10.0), 2.5, a=.8, brk=.2, f=12)
    fr, F2 = c.N[:, 1] < .1, [0, 2]
    K = B.KNEE
    L = lambda pts, w, **q: c.line([(K[0] + a, K[2] + b) for a, b in pts], w, proj=F2, sel=fr, **q)
    for (q, r) in B.TOES:
        dr = norm(q[2] - q[1])
        up = norm(B.UP - dr * (B.UP @ dr))
        nail(c, c.P, c.N, q[2] + dr * r * .30 + up * r * .9, dr, up, r * .72, r * .70)
        sd = np.cross(up, dr)
        c.line3([q[1] - sd * r * .6 + up * r, q[1] + dr * .004 + up * r, q[1] + sd * r * .6 + up * r], .0020, col=INK_SOFT, tip=(.35, .35), sel=c.N[:, 2] > .2)
    L([(-.062, .040), (-.040, -.030), (-.004, -.058), (.040, -.040)], .0052, tip=(.4, .3))
    L([(.060, .050), (.066, .005), (.052, -.030)], .0042)
    L([(-.030, -.100), (-.012, -.135), (.006, -.150)], .0032, col=INK_SOFT)
    L([(-.012, -.24), (.040, -.46), (.090, -.66)], .0036, tip=(.5, .5), a=.8)
    if left:
        for (a, b), (x, y), w in (((.060, -.235), (.140, -.345), .0060), ((.135, -.245), (.075, -.330), .0050), ((.155, -.40), (.120, -.47), .0042)):
            L([(a, b), ((a + x) / 2 + .006, (b + y) / 2), (x, y)], w, col=C8("#7c2b28"))
    c.save(out)


CLOTH = C8("#f4f3f7")


def cloth_base(c, seed=3):
    weave = np.sin(c.uv[:, 0] * c.res * .9) * np.sin(c.uv[:, 1] * c.res * .9)
    c.rgb *= (1 + .006 * weave)[:, None]


def t_jacket(d, out):
    c = Canvas(d, 4096, CLOTH)
    cloth_base(c)
    X, Y, Z = c.P.T
    c.shade(.17 * smooth(.9, 2.4, c.cav))
    FOLD = C8("#3a3448")
    for i, (a, b) in enumerate((((.45, -.10, 3.36), (.30, .27, 2.98)), ((.44, .05, 3.30), (.18, .29, 3.10)), ((.46, -.12, 3.28), (.42, -.33, 2.92)), ((.44, .10, 3.42), (.10, .28, 3.34)), ((.50, -.05, 3.05), (.60, -.22, 2.60)), ((.40, .22, 3.05), (.52, .50, 2.60)),
                               ((.49, -.06, 3.44), (.36, -.34, 3.18)), ((.47, .00, 3.22), (.47, -.30, 2.72)), ((.43, .16, 3.20), (.24, .36, 2.72)), ((.12, .29, 3.08), (.20, .46, 2.66)), ((.06, .42, 2.86), (.03, .62, 2.52)), ((.36, .36, 2.90), (.40, .66, 2.52)))):
        for s in (1, -1):
            a_, b_ = np.array(a) * [s, 1, 1], np.array(b) * [s, 1, 1]
            c.line3([a_, (a_ + b_) / 2 + np.array([.014 * s * (-1) ** i, 0, .008]), b_], .0048, sel=(c.uv[:, 1] < .605) & (np.sign(X) == s), col=FOLD, tip=(.10, .80))
    u, v = (c.uv[:, 0] - .01) / .98, (c.uv[:, 1] - .01) / .59
    body = v < 1.0
    INKC = C8("#4a4458")
    for e in (.018, .982):                                    # top-stitching along both fronts
        c.mix(INKC, smooth(.0011, .0005, np.abs(u - e)) * body * (np.sin(v * 420) > -.2) * .8)
    for h in (.030, .970):
        c.mix(INKC, smooth(.0014, .0006, np.abs(v - h)) * body * (np.sin(u * 620) > -.2) * .8)
    c.mix(INKC, smooth(.0010, .0004, np.abs(u - .5)) * body * .55)                # centre back seam
    # button holes on the left front
    for z in (3.520, 3.330, 3.075):
        m = body & (X > 0) & (np.abs(Z - z) < .03) & (u < .12)
        if m.any():
            q = np.hypot((u - .036) / .016, (Z - z) / .0085)
            c.mix(INKC, smooth(.28, .14, np.abs(q - .8)) * m)
    c.save(out)


def t_sleeve(d, out):
    c = Canvas(d, 2048, CLOTH)
    cloth_base(c)
    c.shade(.16 * smooth(1.5, 3.8, c.cav))
    # the fold function of cloth.sleeve, inked only at the bottom of each valley
    a, t = (c.uv[:, 0] - .01) / .98 * 2 * np.pi, (c.uv[:, 1] - .72) / .27
    dist = lambda ph: np.abs(np.angle(np.exp(1j * (ph + np.pi / 2))))
    env = np.exp(-((t - .70) / .13) ** 2) * smooth(-.15, .55, noise(c.P, 6, 5))
    c.mix(C8("#3a3448"), smooth(.0, -.05, dist(t * 62 + 1.6 * np.sin(a + .5) + 1.2 * np.sin(2 * a)) - .42 * env) * (env > .12))
    env = np.exp(-((t - .22) / .12) ** 2) * (.5 + .5 * np.cos(a + 2.4)) * smooth(-.3, .5, noise(c.P, 5, 6))
    c.mix(C8("#3a3448"), smooth(.0, -.04, dist(t * 26 + 2.2 * np.cos(a + 2.4)) - .24 * env) * (env > .15))
    c.save(out)


def t_trousers(d, out):
    c = Canvas(d, 4096, CLOTH)
    X, Y, Z = c.P.T
    c.shade(.16 * smooth(1.0, 3.0, c.cav))
    fr, INKC = c.N[:, 1] < 0, C8("#4a4458")
    for i, (a, b, face) in enumerate((((.03, 2.28), (.44, 1.95), 1), ((.03, 2.31), (.40, 2.16), 1), ((.05, 2.22), (.36, 1.80), 1), ((.03, 2.38), (.33, 2.36), 1), ((.60, 2.10), (.30, 2.02), 1), ((.80, 1.86), (.46, 1.84), 1), ((.34, 1.72), (.66, 1.78), 1),
                                     ((.02, 2.27), (.40, 2.06), 0), ((.03, 2.24), (.36, 1.84), 0), ((.05, 2.36), (.34, 2.30), 0), ((.72, 1.98), (.38, 1.90), 0), ((.78, 1.80), (.50, 1.76), 0))):
        for s in (1, -1):
            a_, b_ = np.array(a), np.array(b)
            u = b_ - a_
            m = (a_ + b_) / 2 + np.array([-u[1], u[0]]) * .05
            q = np.array([a_, m, b_]) * [s, 1]
            c.line3(q, .0050 * (1 if i % 3 else 1.25), flat=True, sel=(c.N[:, 1] < -.15 if face else c.N[:, 1] > .15) & (np.sign(X) == s), col=C8("#3a3448"), tip=(.08, .8))
    L = lambda pts, w, **k: c.line(pts, w, proj=[0, 2], sel=fr, **{**dict(col=INKC), **k})
    L([(.0, 2.70), (.002, 2.55), (0, 2.40), (.0, 2.28)], .0040, tip=(.02, .2))
    L([(.050, 2.70), (.052, 2.52), (.040, 2.42), (.006, 2.36)], .0026, tip=(.02, .1))
    for s in (1, -1):
        L([(s * .245, 2.68), (s * .285, 2.56), (s * .345, 2.48)], .0038, tip=(.05, .2))
    L([(0, 2.70), (-.002, 2.5), (0, 2.28)], .0034, tip=(.02, .2)) if False else None
    c.mix(INKC, smooth(.0035, .0018, np.abs(X)) * (~fr) * (Z > 2.28) * .8)
    c.save(out)


def t_sash(d, out):
    c = Canvas(d, 2048, C8("#7d42b2"))
    u, v = c.uv.T
    belt = v < .31
    INKS = C8("#1c0b2c")
    c.shade(.18 * smooth(3, 9, c.cav) * belt)
    c.bias += .17 * smooth(-1.2, -4.5, c.cav) * belt
    c.crease(np.where(belt, c.cav, 0), (.968, 5.0), 2.0, col=INKS, a=.95, brk=.3, f=6)
    # tail: same pleat phase as the geometry (cloth.ribbon, seed 4, 7 rad across), drawn as long tapering shapes
    ph = np.random.RandomState(4).rand(3) * 6
    s, t = np.where(u < .5, 4 * u - 1, 3 - 4 * u), np.clip((v - .32) / .68, 0, 1)
    q = s * 7.0 + ph[0] + t * 2.2
    k = np.sin(q)
    w = .55 + .45 * np.sin(t * 9 + np.floor((q + np.pi / 2) / (2 * np.pi)) * 2.1)
    c.bias += .24 * smooth(.50, .56, k + .30 * (w - .5)) * ~belt
    c.shade(.22 * smooth(-.45, -.52, k - .25 * (w - .5)) * ~belt)
    c.mix(INKS, smooth(-.985 + .010 * w, -.994 + .010 * w, k) * ~belt * (w > .25))
    c.save(out)


def t_hat(d, out):
    c = Canvas(d, 4096, C8("#ddb468"))
    u, v = c.uv.T
    import cloth as K
    o = (c.P - K.HC)
    h = o @ K.HAX
    r = np.linalg.norm(o - h[:, None] * K.HAX, axis=1)
    a = u * 2 * np.pi
    # plaited straw: every ring carries slanted flat strands, dark seams between rings
    ring = np.floor(v * 24 * 1.25)
    f = v * 24 * 1.25 - ring
    n = np.maximum(10, np.round(r * 2 * np.pi / .030))
    s = a / (2 * np.pi) * n + f * (1 - 2 * (ring % 2)) * .8 + ring * .37
    k, g = np.floor(s), s - np.floor(s)
    rnd = np.modf(np.abs(np.sin(k * 12.9898 + ring * 78.233) * 43758.5453))[0]
    c.rgb *= (.90 + .20 * rnd)[:, None]
    c.mix(C8("#8a5a26"), smooth(.10, .03, np.minimum(g, 1 - g)) * .55)
    c.mix(C8("#5a3416"), smooth(.10, .03, np.minimum(f, 1 - f)) * .85)
    c.shade(.10 * (rnd < .25) + .10 * smooth(.25, .0, np.minimum(f, 1 - f)))
    c.save(out)


def t_hair(d, out, base="#f7f5fb", ink="#5d5878", res=1024, pick=(0, 1, 3, 5, 6)):
    """shared by all locks: u runs around the section (0..0.71 = visible top), v from root to tip."""
    R = int(res * RES)
    v, u = np.mgrid[:R, :R] / R
    im = np.zeros((R, R, 4), np.float32)
    im[..., :3] = C8(base)
    im[..., 3] = .5
    col = C8(ink)
    r = np.random.RandomState(3)
    for i, (u0, a, b, w) in enumerate(s for j, s in enumerate(((.10, .22, .72, .010), (.17, .40, .93, .008), (.25, .12, .42, .008), (.33, .52, .96, .011), (.41, .20, .58, .007), (.50, .46, .92, .010), (.58, .16, .66, .009), (.645, .50, .88, .007))) if j in pick):
        t = (v - a) / (b - a)
        pr = np.where((t > 0) & (t < 1), np.sin(np.pi * np.clip(t, 0, 1)) ** .7, 0)
        x = u0 + .012 * np.sin(v * 7 + i)
        im[..., :3] += (col - im[..., :3]) * (np.clip((w * pr - np.abs(u - x)) * R / 2 + .5, 0, 1) * (pr > 0))[..., None]
        im[..., 3] -= .10 * np.exp(-((u - x) / .030) ** 2) * pr
    im[..., 3] -= .16 * smooth(.30, .04, v)                                                     # roots sit in shade
    Image.fromarray((np.clip(im[::-1], 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(out)


def t_fur(d, out):
    R = int(512 * RES)
    v, u = np.mgrid[:R, :R] / R
    im = np.zeros((R, R, 4), np.float32)
    im[..., :3] = C8("#fbf9f6")
    im[..., 3] = .5 - .18 * smooth(.45, .05, v)
    for i, u0 in enumerate((.12, .37, .62, .87)):
        t = np.clip((v - .30 - .06 * i % .2) / .5, 0, 1)
        pr = np.sin(np.pi * t) ** .7 * ((t > 0) & (t < 1))
        im[..., :3] += (C8("#8d879c") - im[..., :3]) * (np.clip((.018 * pr - np.abs(u - u0)) * R / 2 + .5, 0, 1) * (pr > 0))[..., None]
    Image.fromarray((np.clip(im[::-1], 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(out)


def t_eye(d, out):
    """planar texture centred on the pupil (span .19 units)."""
    R = int(2048 * RES)
    y, x = (np.mgrid[:R, :R] + .5) / R - .5
    x, y = x * .19, y * .19
    r, a = np.hypot(x, y), np.arctan2(y, x)
    px = .19 / R
    im = np.zeros((R, R, 4), np.float32)
    im[..., :3] = C8("#fdfbfa")
    im[..., 3] = .5

    def put(col, m):
        im[..., :3] += (C8(col) - im[..., :3]) * np.clip(m, 0, 1)[..., None]
    step = lambda d, w=1.5: np.clip(d / (px * w) + .5, 0, 1)
    put("#cdc8e2", step(y - (.033 - .06 * np.abs(x) ** 1.2)))
    wob = .0006 * np.sin(5 * a + 1) + .0004 * np.sin(11 * a)
    ro = .0262 + wob
    put("#e2557a", step(ro - r))
    put("#f59ab2", step(.0205 - r) * smooth(.004, -.012, y) * step(r - .0115))
    fib = .5 + .5 * np.sin(a * 34 + 2 * np.sin(a * 7))
    put("#a92a55", step(ro - r) * step(r - .0108) * smooth(.62, .9, fib) * smooth(.012, .021, r) * .85)
    put("#8c1f47", step(ro - r) * smooth(.000, .010, y) * .55)                                # lid shadow on the iris
    put("#1a0a12", step(.0030 - np.abs(r - ro)))
    put("#1a0a12", step(.0100 + wob - r))
    put("#f59ab2", step(.0011 - np.abs(r - .0057)))
    put("#1a0a12", step(.0038 - r))
    put("#ffffff", step(.0052 - np.hypot(x + .0108, (y - .0108) * .9)))
    put("#ffffff", step(.0022 - np.hypot(x - .0105, y + .0112)))
    im[..., 3] -= .0
    Image.fromarray((np.clip(im[::-1], 0, 1) * 255 + .5).astype(np.uint8), "RGBA").save(out)


def t_cork(d, out):
    c = Canvas(d, 2048, C8("#c89a5f"))
    g = noise(c.P, 26, 2)
    c.mix(C8("#8a5c2c"), smooth(.34, .46, g) * .8)
    c.mix(C8("#e2bd86"), smooth(-.34, -.46, g) * .8)
    side = np.abs(c.N[:, 2]) < .6
    c.mix(C8("#5d3a1a"), smooth(.004, .0015, np.abs(c.P[:, 2] - .062 - .004 * np.sin(c.P[:, 0] * 30))) * side * .8)
    c.save(out)


JOBS = dict(head=("head", "head", t_head), ears=("head", "ears", t_ears), eye=("head", "eyes", t_eye), body=("body", "body", t_body), arm_L=("body", "arm_L", t_arm), arm_R=("body", "arm_L", lambda d, o: t_arm(d, o, False)),
            leg_L=("body", "leg_L", t_leg), leg_R=("body", "leg_L", lambda d, o: t_leg(d, o, False)), jacket=("cloth", "jacket", t_jacket), sleeve=("cloth", "sleeve_L", t_sleeve), trousers=("cloth", "trousers", t_trousers), sash=("cloth", "sash", t_sash),
            hat=("cloth", "hat", t_hat), cork=("cloth", "sandal_L", t_cork), hair=(None, None, lambda d, o: t_hair(d, o, pick=(1, 6))), vapor=(None, None, lambda d, o: t_hair(d, o, "#eceaf8", "#a29dc6", pick=(1, 3, 6))), fur=(None, None, t_fur))


def job(a):
    cache, out, n = a
    g, p, fn = JOBS[n]
    t = time.time()
    fn(pickle.load(open(f"{cache}/{g}.pkl", "rb"))[p] if g else None, f"{out}/{n}.png")
    return f"{n} {time.time() - t:.1f}s"


if __name__ == "__main__":
    import subprocess
    cache, out = sys.argv[1:3]
    os.makedirs(out, exist_ok=True)
    names = sys.argv[3:] or list(JOBS)
    if len(names) == 1:
        print(job((cache, out, names[0])), flush=True)
        sys.exit()
    todo, run, bad = list(names), [], 0                                          # one plain process per texture, four at a time
    while todo or run:
        while todo and len(run) < 4:
            run.append(subprocess.Popen([sys.executable, os.path.abspath(__file__), cache, out, todo.pop(0)]))
        for p in [p for p in run if p.poll() is not None]:
            run.remove(p)
            bad += p.returncode != 0
        time.sleep(.05)
    sys.exit(bad)
