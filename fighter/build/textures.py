"""Procedural texture painter.  python textures.py <geo cache> <tex dir> [part ...]

Object-space position / AO are baked with Cycles into the UV layout; colours, roughness and
height are then evaluated per texel with numpy, so seams never show. Height -> tangent normals.
"""
import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi
from sdf import *
from meshkit import new_mesh
import torso, limbs, head, wear

SRGB = lambda *c: np.array(c, float) / 255.0
mix = lambda a, b, t: a * (1 - t[..., None]) + b * t[..., None]
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def bake(geo, name, res, kinds=("POSITION",), samples=20, extra=(), snarl=False):
    import addon_utils
    bpy.ops.wm.read_factory_settings(use_empty=True)
    addon_utils.enable("cycles", default_set=True)
    s = bpy.context.scene; s.render.engine = "CYCLES"
    w = bpy.data.worlds.new("w"); s.world = w
    obs = []
    for i, n in enumerate((name,) + tuple(extra)):
        d = np.load(f"{geo}/{n}.npz")
        me = new_mesh(n, d["V"], d["F"], d["uv"])
        o = bpy.data.objects.new(n, me); s.collection.objects.link(o); obs.append(o)
    ob = obs[0]
    m = bpy.data.materials.new("m"); m.use_nodes = True; ob.data.materials.append(m)
    nt = m.node_tree; tn = nt.nodes.new("ShaderNodeTexImage"); nt.nodes.active = tn
    ob.select_set(True); bpy.context.view_layer.objects.active = ob
    out = {}
    for k in kinds:
        r = res if k == "POSITION" else min(res, 1024)
        im = bpy.data.images.new(k, r, r, float_buffer=True, is_data=True, alpha=True)
        im.generated_color = (0, 0, 0, 0)
        tn.image = im
        s.cycles.samples = 1 if k == "POSITION" else samples
        if k == "AO": w.light_settings.distance = .22
        bpy.ops.object.bake(type=k, margin=0 if k == "POSITION" else 8, margin_type="EXTEND")
        a = np.empty(r * r * 4, np.float32); im.pixels.foreach_get(a); a = a.reshape(r, r, 4)
        if r != res: a = np.stack([np.asarray(Image.fromarray(a[..., c]).resize((res, res), Image.BICUBIC)) for c in range(4)], -1)
        out[k] = a
    return out


def dilate(img, mask, px=12):
    """bleed colours past the island borders."""
    idx = ndi.distance_transform_edt(~mask, return_distances=False, return_indices=True)
    return img[idx[0], idx[1]]


def save(path, a, q=92):
    a = np.clip(a, 0, 1)[::-1]
    Image.fromarray((a * 255 + .5).astype(np.uint8)).save(path, quality=q)


def normal_from_height(h, wrap=False, k=1.0):
    gx = ndi.sobel(h, 1) / 8; gy = ndi.sobel(h, 0) / 8
    n = np.dstack([-gx * k, -gy * k, np.ones_like(h)])
    return norm(n) * .5 + .5


def noise(P, f, seed=0, oct=4):
    """cheap band-limited noise in [-1, 1] at 3-D points."""
    r = np.random.RandomState(seed); v = np.zeros(len(P)); a = 1; tot = 0
    for o in range(oct):
        for _ in range(4):
            k = norm(r.randn(3)) * f * 2 ** o; q = norm(r.randn(3)) * f * 2 ** o * .7
            v += a * np.sin(P @ k + 2.2 * np.sin(P @ q + r.rand() * 6) + r.rand() * 6) / 2.4
        tot += a; a *= .5
    return np.clip(v / tot, -1, 1)


SCALE = float(os.environ.get("TEX_SCALE", 1))      # 0.5 = quick preview


def mesh_normals(geo, name, P):
    """smooth surface normals at texel positions (nearest three vertices)."""
    from scipy.spatial import cKDTree
    d = np.load(f"{geo}/{name}.npz"); V = d["V"].astype(float); N = torso.vnormals(V, d["F"])
    e, k = cKDTree(V).query(P, k=3, workers=2); w = 1 / (e + 1e-5)
    return norm((N[k] * w[..., None]).sum(1))


class Surf:
    def __init__(s, geo, name, res, kinds=("POSITION",), **kw):
        res = int(res * SCALE)
        cf, src = f"{geo}/bake_{name}_{res}.npz", f"{geo}/{name}.npz"
        if not os.path.exists(cf) or os.path.getmtime(cf) < os.path.getmtime(src):
            np.savez(cf, **bake(geo, name, res, kinds, **kw))
        b = np.load(cf)
        p = b["POSITION"]
        s.res, s.mask = res, (np.abs(p[..., :3]).sum(-1) > 1e-6)
        s.corner = None
        s.P = p[..., :3][s.mask].astype(np.float32)
        s.ao = np.ones(len(s.P))
        if "AO" in b:                                                          # masked blur takes the sampling grain out
            sg = res / 900; m = s.mask.astype(np.float32); s.ao = (ndi.gaussian_filter(b["AO"][..., 0].astype(np.float32) * m, sg) / np.maximum(ndi.gaussian_filter(m, sg), 1e-3))[s.mask].astype(float)
        yy, xx = np.nonzero(s.mask); s.u, s.v = (xx + .5) / res, (yy + .5) / res

    def img(s, a):
        a = np.asarray(a, np.float32)
        o = np.zeros((s.res, s.res) + a.shape[1:], np.float32); o[s.mask] = a
        o = dilate(o, s.mask)
        if s.corner is not None and a.ndim > 1: k = int(s.res * .012); o[:k, :k] = s.corner
        return o

    def write(s, out, name, col=None, rough=None, height=None, hk=1.0):
        if col is not None: save(f"{out}/{name}_color.jpg", s.img(col))
        if rough is not None:
            g = s.img(rough); save(f"{out}/{name}_rough.jpg", np.dstack([np.ones_like(g), g, np.zeros_like(g)]), 88)
        if height is not None: save(f"{out}/{name}_normal.jpg", normal_from_height(s.img(height), k=hk), 93)


def poly_sdf(polys, box, res):
    """signed distance (units) of a union of polygons drawn in (x, z)."""
    x0, z0, x1, z1 = box
    W, H = int((x1 - x0) * res), int((z1 - z0) * res)
    im = Image.new("L", (W, H), 0); d = ImageDraw.Draw(im)
    for p in polys: d.polygon([((x - x0) * res, (z - z0) * res) for x, z in p], fill=255)
    m = np.asarray(im) > 127
    return (ndi.distance_transform_edt(~m) - ndi.distance_transform_edt(m)) / res


def smooth_poly(pts, n=400, sharp=()):
    """closed curve through pts; indices in `sharp` stay pointed."""
    pts = [tuple(map(float, p)) for p in pts]
    sharp = sorted(sharp)
    if not sharp: return [tuple(q) for q in head.closed(pts, n)]
    out = []
    pts = pts[sharp[0]:] + pts[:sharp[0]]; sh = [i - sharp[0] for i in sharp] + [len(pts)]
    pts = pts + [pts[0]]
    for a, b in zip(sh[:-1], sh[1:]):
        seg = np.array(pts[a:b + 1])
        out += [tuple(q) for q in (spline(seg, max(8, 14 * (b - a))) if len(seg) > 2 else seg)][:-1]
    return out


SKIN, SKIN_S, SKIN_R = SRGB(243, 196, 157), SRGB(190, 116, 82), SRGB(228, 156, 120)


def skin(s, P):
    n = noise(P, 5, 1)
    c = mix(SKIN[None], SKIN_R[None], .10 + .10 * n)
    a = ss(.98, .45, s.ao)
    c = mix(c, SKIN_S[None], a * .80)
    h = .3 * noise(P, 160, 4, 2)
    return c, .50 + .05 * n + .08 * a, h


# ------------------------------------------------------------------ parts
def t_torso(geo, out):
    s = Surf(geo, "torso", 2048, ("POSITION", "AO"))
    P = s.P; c, r, h = skin(s, P)
    f = torso.torso_field(); gap = np.empty(len(P))
    for i in range(0, len(P), 400000): gap[i:i + 400000] = f(P[i:i + 400000], crease=True)[1]
    k = ss(2.55, 2.7, P[:, 2]) * ss(4.15, 3.9, P[:, 2]) * np.where(P[:, 1] < .1, 1., .50)
    N = mesh_normals(geo, "torso", P); nz = noise(P, 7, 21, 3)
    # painted form shading: warm shadow gathered under every pad, light on the upper planes, darker flanks
    under = np.clip(-N[:, 2] * 1.7 + .18, 0, 1)
    c = mix(c, SRGB(255, 222, 184)[None], np.clip(N[:, 2] * 1.3, 0, 1) * np.exp(-((gap - .075) / .05) ** 2) * .30 * k)
    c = mix(c, SRGB(204, 132, 94)[None], np.exp(-(gap / .040) ** 1.3) * .42 * k)
    c = mix(c, SRGB(172, 98, 66)[None], np.exp(-(gap / .055) ** 1.4) * under * .72 * k)
    side = ss(.42, .70, np.abs(P[:, 0])) * ss(4.0, 3.6, P[:, 2]) * ss(.25, -.05, P[:, 1])
    c = mix(c, SRGB(188, 116, 80)[None], side * .42)
    c = mix(c, SRGB(138, 72, 48)[None], np.exp(-(gap / .0065) ** 2) * np.clip(.24 + .30 * nz + .35 * under, 0, .6) * k)
    ax = np.abs(P[:, 0])
    c = mix(c, SRGB(166, 92, 64)[None], ss(4.20, 4.40, P[:, 2]) * ss(.20, -.02, P[:, 1]) * .72)                       # shadow the jaw throws on the neck
    d = np.hypot((ax - .555), (P[:, 2] - 3.625) * 1.25) + (P[:, 1] > 0) * 9
    c = mix(c, SRGB(196, 116, 88)[None], ss(.040, .032, d) * .85)
    c = mix(c, SRGB(176, 96, 74)[None], ss(.014, .009, d) * .8)
    h = h + 2.0 * ss(.014, .008, d)
    s.write(out, "torso", c, r, h, .7)


def chest_marks(out, geo=None):
    """alpha-cut decal sheet for the separate marking mesh, planar in (x, z)."""
    X = lambda p: [(abs(700 - q[0]) / 800., 4.49 - q[1] / 800.) for q in p]
    A_ = ([(503, 50), (528, -46), (550, 30), (546, 120), (557, 220), (574, 288), (606, 305), (622, 338), (615, 372), (588, 394), (556, 393), (530, 374), (541, 364), (560, 370), (576, 352), (566, 332), (540, 320), (510, 324), (490, 345), (492, 378), (520, 420), (562, 466), (500, 436), (450, 398), (424, 355), (426, 315), (452, 285), (472, 250), (480, 200), (468, 178), (490, 130)], (1, 2, 4, 11, 22, 28))
    B_ = ([(488, 25), (490, 100), (455, 185), (420, 250), (395, 285), (374, 320), (385, 365), (412, 417), (345, 375), (270, 335), (285, 270), (320, 200), (355, 110), (405, 20), (470, -46)], (0, 7, 9, 14))
    C_ = ([(290, 405), (330, 440), (360, 490), (355, 530), (374, 578), (340, 555), (330, 520), (300, 505), (270, 525), (262, 565), (285, 610), (330, 640), (388, 655), (300, 662), (230, 642), (180, 600), (205, 530), (245, 450)], (0, 4, 12, 15))
    D_ = ([(140, 770), (180, 770), (185, 830), (205, 875), (257, 903), (195, 905), (160, 880), (135, 830)], (0, 1, 4, 7))
    E_ = ([(98, 925), (118, 928), (150, 955), (175, 995), (204, 1036), (150, 1010), (98, 985)], (0, 1, 4, 6))
    tat = []
    for p, sh in (A_, B_, C_, D_, E_):
        q = smooth_poly(X(p), sharp=sh); tat += [q, [(-x, z) for x, z in q]]
    S_ = [(362, 405), (440, 450), (500, 470), (560, 510), (590, 535), (605, 515), (625, 555), (650, 530), (665, 550), (695, 562), (720, 545), (770, 562), (795, 530), (815, 545), (860, 500), (885, 500), (915, 465), (970, 440), (1045, 390), (1000, 460), (975, 520), (960, 560), (930, 580), (920, 630), (890, 655), (905, 690), (880, 705), (885, 745), (900, 770), (888, 800), (915, 825), (895, 835), (940, 900), (1085, 1108), (1010, 1050), (960, 1010), (930, 975), (870, 940), (850, 910), (790, 895), (755, 870), (725, 870), (690, 890), (655, 870), (625, 890), (590, 900), (560, 930), (530, 935), (500, 965), (460, 975), (420, 1015), (310, 1110), (430, 940), (500, 830), (482, 820), (520, 795), (510, 770), (530, 745), (510, 710), (525, 690), (490, 650), (480, 610), (490, 570), (455, 545), (425, 500), (395, 455)]
    scar = [((x - 700) / 800., 4.49 - z / 800.) for x, z in S_]
    box = (-.80, 2.95, .80, 4.55); res = 1280
    st, sc = poly_sdf(tat, box, res), poly_sdf([scar], box, res)
    H, W = st.shape
    zz, xx = np.mgrid[0:H, 0:W]; P = np.stack([xx.ravel() / res, zz.ravel() * 0., zz.ravel() / res], 1)
    st = st - .020 * ss(3.72, 4.10, zz / res + box[1]) - .016 * ss(.42, .66, np.abs(xx / res + box[0])) * ss(3.45, 3.80, zz / res + box[1])      # fuller ink up to the shoulders, thin slits of skin left
    n = noise(P, 14, 3).reshape(H, W); n2 = noise(P * A(1, 1, .35), 60, 5, 3).reshape(H, W)
    e = .0045
    col = np.zeros((H, W, 3)) + SRGB(202, 134, 125)
    col = mix(col, SRGB(214, 150, 138)[None, None], np.clip(.5 + .5 * n2, 0, 1) * .55)
    col = mix(col, SRGB(176, 98, 94)[None, None], ss(-.05, 0, sc) * .55)
    col = mix(col, SRGB(104, 44, 42)[None, None], ss(-e * 1.5, -e * .9, sc))
    fade = np.clip(ss(3.52, 4.06, zz / res + box[1]) + .12 * n + .35 * ss(.50, .76, np.abs(xx / res + box[0])) * (zz / res + box[1] > 3.3), 0, 1)
    tc = mix(np.zeros((H, W, 3)) + SRGB(118, 14, 36), SRGB(13, 9, 14)[None, None], fade)
    tc = mix(tc, SRGB(54, 6, 18)[None, None], ss(-.008, -.002, st) * (1 - fade))
    on = st < .004
    col = np.where(on[..., None], tc, col)
    al = np.maximum(ss(.0010, -.0010, st), ss(.0010, -.0010, sc))
    if geo:                                                                   # carry the muscle shading of the chest through the ink and the scar
        from scipy.interpolate import griddata
        d = np.load(f"{geo}/torso.npz"); V = d["V"].astype(float); N = torso.vnormals(V, d["F"]); k = (N[:, 1] < -.05) & (V[:, 1] < 0) & (V[:, 2] > 2.8); V, N = V[k], N[k]
        gap = torso.torso_field()(V, crease=True)[1]; sh = np.exp(-(gap / .055) ** 1.3) * (.25 + .75 * np.clip(-N[:, 2] * 1.7 + .18, 0, 1)) * ss(4.15, 3.9, V[:, 2])
        g = np.mgrid[0:H:4, 0:W:4]; G = griddata(V[:, [0, 2]], sh, (g[1] / res + box[0], g[0] / res + box[1]), "linear", 0.)
        sh = np.asarray(Image.fromarray(G.astype(np.float32)).resize((W, H), Image.BICUBIC)); col = mix(col, SRGB(92, 34, 36)[None, None], np.clip(sh, 0, 1) * .55)
    im = np.dstack([col, al])[::-1]
    Image.fromarray((np.clip(im, 0, 1) * 255).astype(np.uint8)).save(f"{out}/marks_color.png")
    hgt = 5 * ss(0, -.006, np.minimum(st, sc)) + 1.2 * n2 * (sc < 0) * ~on
    save(f"{out}/marks_normal.jpg", normal_from_height(hgt, k=.55))


def limb(s, f, N, seed, w0=.016, lick=1.0, light=(.42, -.46, .78), knuckle=None, fr=1.0):
    """Boundman skin: black, crimson flames that start in the creases, hot pink cores, hard white highlights ringed with crimson."""
    P = s.P; gap = np.empty(len(P))
    for i in range(0, len(P), 400000): gap[i:i + 400000] = f(P[i:i + 400000], crease=True)[1]
    Q = P + .05 * np.stack([noise(P, 5, seed + k, 2) for k in (21, 22, 23)], 1)
    n = noise(P, 5, seed); tap = np.clip(.5 + .75 * noise(P, 3.6, seed + 9, 2), 0, 1)                   # swelling and thinning of every line
    w = w0 * (.25 + 1.75 * tap); line = ss(w, w * .72, gap); hot = ss(w * .45, w * .2, gap) * ss(.45, .8, tap)
    r = np.abs(noise(Q * A(1.5, 1.5, .55), 6.5 * fr, seed + 3, 2)); z = ss(-.15, .45, noise(P * A(1, 1, .6), 3.6 * fr, seed + 5, 2)) * lick      # licks: long tapered streaks along the limb
    fl = ss(.085 * z, .060 * z, r) * (z > .05)
    halo = np.exp(-(gap / (.040 + .05 * tap)) ** 1.5); k = np.clip(halo * .75 + (0 if knuckle is None else knuckle), 0, 1)
    c = mix(np.zeros((len(P), 3)) + SRGB(10, 9, 13), SRGB(26, 20, 28)[None], np.clip(.35 + .5 * n, 0, 1))
    c = mix(c, SRGB(98, 8, 30)[None], k * .85); red = np.maximum(line, fl * (1 - .35 * halo))
    c = mix(c, SRGB(186, 16, 50)[None], red); c = mix(c, SRGB(240, 78, 112)[None], hot * .9)
    l = N @ norm(A(*light)) + .030 * noise(P * A(1, 1, .5), 5, seed + 7, 2) - .55 * np.exp(-(gap / .030) ** 2)
    c = mix(c, SRGB(196, 20, 56)[None], ss(.938, .943, l)); c = mix(c, SRGB(252, 150, 172)[None], ss(.966, .970, l)); c = mix(c, SRGB(255, 244, 248)[None], ss(.978, .982, l))
    return c, .26 + .05 * n, .25 * n


def t_arm(geo, out):
    s = Surf(geo, "arm", 2048); P = s.P; L = limbs; k = np.zeros(len(P))
    for nme, (p, r) in L.FING.items():
        for i, w in ((0, .060), (1, .036), (2, .030)): k = np.maximum(k, .55 * np.exp(-(np.linalg.norm(P - p[i] - L.HB * r[i], axis=1) / w) ** 2))
    hd = ss(-.05, .15, (P - L.WR) @ L.HD)[:, None]; N = mesh_normals(geo, "arm", P)
    c, r, h = limb(s, L.arm_field(), N, 3, .0135, knuckle=k); c2, _, _ = limb(s, L.arm_field(), N, 3, .0085, 1.25, (.80, -.20, .56), k, 1.7)          # finer lines on the small volumes of the hand
    s.write(out, "arm", c * (1 - hd) + c2 * hd, r, h, .4)


def t_leg(geo, out):
    s = Surf(geo, "leg", 2048); P = s.P; L = limbs; k = np.zeros(len(P))
    for p, r in L.TOES: k = np.maximum(k, .5 * np.exp(-(np.linalg.norm(P - p[1], axis=1) / .05) ** 2))
    c, r, h = limb(s, L.leg_field(), mesh_normals(geo, "leg", P), 7, .0085, 1.1, (.35, -.80, .30), k)
    s.write(out, "leg", c, r, h, .4)


def dist_poly2d(x, z, pts, pad=.07):
    """unsigned distance to a polyline (9 far outside its bounding box)."""
    lo, hi = np.min(pts, 0) - pad, np.max(pts, 0) + pad
    k = (x > lo[0]) & (x < hi[0]) & (z > lo[1]) & (z < hi[1])
    if k.sum() < len(x):
        o = np.full(len(x), 9.); o[k] = dist_poly2d(x[k], z[k], pts, 9.)
        return o
    d = np.full(len(x), 9.)
    q = np.stack([x, z], 1)
    for a, b in zip(pts[:-1], pts[1:]):
        a, b = np.array(a, float), np.array(b, float); ab = b - a
        t = np.clip((q - a) @ ab / (ab @ ab), 0, 1); d = np.minimum(d, np.linalg.norm(q - a - t[:, None] * ab, axis=1))
    return d


def in_poly(x, z, poly):
    lo, hi = np.min(poly, 0), np.max(poly, 0)
    k = (x >= lo[0]) & (x <= hi[0]) & (z >= lo[1]) & (z <= hi[1])
    if k.sum() < len(x):
        o = np.zeros(len(x), bool); o[k] = in_poly(x[k], z[k], poly)
        return o
    ins = np.zeros(len(x), bool); n = len(poly)
    for i in range(n):
        (x1, z1), (x2, z2) = poly[i], poly[(i + 1) % n]
        c = (z1 > z) != (z2 > z)
        with np.errstate(divide="ignore", invalid="ignore"): ins ^= c & (x < (x2 - x1) * (z - z1) / (z2 - z1 + 1e-12) + x1)
    return ins


def stroke(x, z, pts, w, soft=.45, n=260):
    """brush stroke through pts (x, z): w = half width at evenly spaced stops; returns coverage and the raw distance."""
    from scipy.spatial import cKDTree
    q = spline(np.array([(a, b, 0.) for a, b in pts], float), n)[:, :2]
    d, k = cKDTree(q).query(np.stack([x, z], 1), workers=2, distance_upper_bound=.08)
    d = np.where(np.isfinite(d), d, 1.); wk = np.interp(np.minimum(k, n - 1) / (n - 1), np.linspace(0, 1, len(w)), w)
    return ss(wk, wk * (1 - soft) - 2e-4, d), d


def t_head(geo, out, base=False):
    """base: the face before the transformation, thin eye outline and relaxed brow (used by the animation)."""
    s = Surf(geo, "head", 4096, ("POSITION", "AO")); P = s.P
    s.ao = np.maximum(s.ao, .60); s.corner = SRGB(38, 9, 13)              # mouth cavity and lid pockets
    c, r, h = skin(s, P)
    x, z, y = P[:, 0], P[:, 2], P[:, 1]; ax = np.abs(x); fr = (y < -.12) * 1.
    N = mesh_normals(geo, "head", P); mz = head.mouth_z(ax)
    tint = lambda col, a: mix(c, SRGB(*col)[None], np.clip(a, 0, 1) * fr)
    blob = lambda bx, bz, wx, wz: np.exp(-((ax - bx) / wx) ** 2 - ((z - bz) / wz) ** 2)
    # painted form shading: light on the planes that face up, warm shadow on the flanks and under every volume
    c = tint((255, 226, 192), np.clip(N[:, 2] * 1.2, 0, 1) * .30 + blob(.0, 4.83, .13, .06) * .28)
    c = tint((210, 142, 104), ss(.135, .245, ax) * .42)
    c = tint((186, 108, 76), np.clip(-N[:, 2] * 1.35 - .10, 0, 1) * .62 * (1 - blob(.105, 4.468, .030, .022)) * (1 - blob(0, 4.548, .045, .025)))
    c = mix(c, SRGB(150, 78, 54)[None], ss(4.425, 4.375, z) * ss(-.31, -.24, y) * .75)                      # under the jaw
    c = tint((226, 128, 104), blob(.150, 4.555, .055, .040) * .30 + blob(0, 4.568, .024, .022) * .32)                          # blush
    # nose: lit bridge, shaded sides, dark underside
    nb = ss(4.545, 4.575, z) * ss(4.70, 4.63, z)
    c = tint((196, 118, 84), np.exp(-((ax - .026) / .010) ** 2) * nb * .50); c = tint((255, 232, 204), np.exp(-(ax / .0085) ** 2) * nb * .55)
    un = ss(4.564, 4.552, z) * ss(-.350, -.372, y) * ss(.040, .030, ax)
    c = tint((168, 90, 66), un * .72); c = tint((92, 38, 32), blob(.0135, 4.5490, .0070, .0040) * un * .95)
    c = tint((206, 132, 100), blob(0, 4.535, .022, .010) * .35)
    # eye: warm hollow, dark contour drawn out to a point at the outer corner
    R = smooth_poly(head.RIM, sharp=(0, 5)); E = [tuple(q) for q in head.eye_curve(160)]
    de = dist_poly2d(ax, z, R + R[:1]); ins = in_poly(ax, z, R) | in_poly(ax, z, E)
    c = tint((168, 88, 66), np.exp(-(de / .020) ** 2) * .46); c = tint((150, 76, 58), blob(.040, 4.662, .024, .020) * .42)
    blk = np.maximum(ss(.0014, 0, de), ins * 1.) * fr
    if not base:                                                              # Boundman glare: heavy black mask round the eyes, tanned upper face, scratches
        c = tint((158, 92, 58), ss(4.588, 4.632, z + .10 * ax) * ss(4.99, 4.86, z) * .46); wd = .0035 + .0125 * ss(.060, .185, ax) + .0060 * ss(4.64, 4.69, z); blk = np.maximum(blk, ss(wd + .0016, wd, de) * fr)
    if base: blk = np.maximum(ss(.0052, .0034, dist_poly2d(ax, z, E + E[:1])), in_poly(ax, z, E) * 1.) * fr
    # lower lid: bright pad and the fold under it
    t = np.linspace(-.9, .9, 9); px, pz = .118 + .056 * t, 4.578 + .012 * t ** 2
    a, _ = stroke(ax, z, list(zip(px, pz + .003)), [0, .006, .007, .006, 0], .9); c = tint((255, 222, 200), a * .55)
    a, d = stroke(ax, z, list(zip(px[2:], pz[2:] - .0105)), [0, .0022, .0026, .0018, 0]); c = tint((166, 86, 66), a * .75 + np.exp(-(d / .010) ** 2) * .22)
    # scowl folds
    for pts, w, k in (([(.019, 4.680), (.030, 4.716), (.047, 4.752), (.071, 4.790)], [.0012, .0030, .0030, .0020, .0002], 1.), 
                      ([(.088, 4.752), (.104, 4.772), (.126, 4.784)], [.0001, .0014, .0001], .45)):
        a, d = stroke(ax, z, pts, w); c = tint((190, 112, 80), np.exp(-(d / .013) ** 2) * .34 * k); c = tint((124, 58, 42), a * .72 * k); h = h - 3 * a * k * fr
    c = mix(c, SRGB(42, 14, 18)[None] if base else SRGB(12, 7, 10)[None], blk)
    if not base:
        rs = np.random.RandomState(8); m = np.zeros(len(P))
        for cx, cz, an, ct in ((.175, 4.545, -.9, 4), (-.168, 4.540, -2.2, 4), (.120, 4.835, -1.1, 3), (-.140, 4.820, -2.0, 3), (.085, 4.425, -.8, 3), (-.095, 4.430, -2.3, 3), (-.215, 4.600, -1.9, 2), (.212, 4.610, -1.2, 2)):
            for i in range(ct):
                l = rs.uniform(.022, .044); a0 = an + rs.uniform(-.15, .15); qx, qz = cx + (i - ct / 2) * .0115 * np.sin(-an), cz + (i - ct / 2) * .0115 * np.cos(an) + rs.uniform(-.008, .008); e = A(np.cos(a0), np.sin(a0)) * l / 2
                m = np.maximum(m, stroke(x, z, [(qx - e[0], qz - e[1]), (qx, qz), (qx + e[0], qz + e[1])], [.0002, .0011, .0002])[0])
        c = tint((112, 58, 38), m * .78 * (1 - blk))
    # lips: soft upper shadow, dark tapering line, warm lower lip with its own light, shadow under it
    c = tint((198, 116, 88), np.exp(-((z - mz - .009) / .010) ** 2) * ss(.105, .06, ax) * .38)
    lo = ss(mz, mz - .005, z) * ss(mz - .033 + .14 * ax, mz - .020 + .10 * ax, z) * ss(.088, .060, ax)
    c = tint((224, 138, 114), lo * .75); c = tint((255, 206, 184), blob(0, 4.484, .036, .0055) * .55)
    c = tint((176, 98, 72), np.exp(-((z - 4.4585 + .6 * ax ** 2) / .0085) ** 2) * ss(.078, .035, ax) * .62)
    hx = np.linspace(-.006, .1035, 26); pts = list(zip(hx, head.mouth_z(hx))) + [(.1100, 4.4615), (.1140, 4.4500)]
    a, _ = stroke(ax, z, pts, [.0054, .0054, .0052, .0050, .0046, .0040, .0034, .0026, .0002]); c = tint((66, 22, 23), a)
    c = tint((186, 108, 80), blob(.114, 4.462, .012, .014) * .40); c = tint((255, 220, 188), blob(0, 4.418, .050, .018) * .30)
    r = np.where(lo > .4, .36, r)
    # small stitched scar under the left eye, nick on the right cheek
    a, _ = stroke(x, z, [(.104, 4.561), (.140, 4.553), (.178, 4.562)], [.0004, .0017, .0018, .0004]); m = a
    for qx, qz in ((.122, 4.556), (.142, 4.553), (.162, 4.556)): m = np.maximum(m, stroke(x, z, [(qx - .003, qz + .009), (qx, qz), (qx + .003, qz - .009)], [.0004, .0014, .0004])[0])
    c = tint((112, 46, 38), m * .9); c = tint((214, 128, 104), np.exp(-((x - .141) / .036) ** 2 - ((z - 4.556) / .010) ** 2) * .30); h = h - 3 * m * fr
    if base: save(f"{out}/headbase_color.jpg", s.img(c)); return
    s.write(out, "head", c, np.where(blk > .5, .40, r), h, .5)


def t_ear(geo, out):
    s = Surf(geo, "ear", 1024, ("POSITION", "AO")); c, r, h = skin(s, s.P); a = ss(.92, .45, s.ao)
    c = mix(c, SRGB(206, 118, 88)[None], ss(.98, .70, s.ao) * .45); c = mix(c, SRGB(140, 62, 46)[None], a * .75); s.write(out, "ear", c, r)


def t_eye(geo, out):
    R = 1024; g = (np.arange(R) + .5) / R; u, v = np.meshgrid(g, g)
    x, z = (u - .5) / .49 * head.EYE_S[0], (v - .5) / .49 * head.EYE_S[1]            # sheet units from the eye centre
    c = np.zeros((R, R, 3)) + SRGB(253, 252, 252); cx, cz = head.eye_curve(60).mean(0)
    X, Z = (x + cx).ravel(), (z + cz).ravel(); E = [tuple(q) for q in head.eye_curve(160)]
    de = dist_poly2d(X, Z, E + E[:1], .3).reshape(R, R)
    lid = np.interp(X, [.050, .080, .112, .146, .1665], [4.634, 4.650, 4.6675, 4.686, 4.694]).reshape(R, R) - Z.reshape(R, R)      # depth below the upper lid
    c = mix(c, SRGB(196, 188, 206)[None, None], np.exp(-(de / .011) ** 1.5) * .55); c = mix(c, SRGB(150, 138, 164)[None, None], ss(.020, .002, lid) * .60)
    d = np.hypot(x - (head.PUPIL[0] - cx), z - (head.PUPIL[1] - cz))
    c = mix(c, SRGB(44, 12, 14)[None, None], ss(.0206, .0192, d)); c = mix(c, SRGB(150, 58, 44)[None, None], ss(.0176, .0164, d)); c = mix(c, SRGB(104, 32, 28)[None, None], ss(.0176, .0164, d) * ss(-.004, .012, z - (head.PUPIL[1] - cz)) * .8)
    c = mix(c, SRGB(14, 7, 9)[None, None], ss(.0088, .0076, d)); c = mix(c, SRGB(255, 255, 255)[None, None], ss(.0044, .0030, np.hypot(x - (head.PUPIL[0] - cx) + .0070, z - (head.PUPIL[1] - cz) - .0075)))
    save(f"{out}/eye_color.jpg", c, 95)


def t_hair(geo, out):
    R = 1024; g = (np.arange(R) + .5) / R; u, v = np.meshgrid(g, g)
    r = np.random.RandomState(1); st = np.zeros((R, R))
    for f in (24, 46, 90, 170):
        k = np.interp((u + .004 * np.sin(v * 9)) * f % f, np.arange(f + 1), np.r_[(q := r.rand(f)), q[0]]); st += (k - .5) * (24 / f) ** .35
    st /= 2
    lit = np.clip(.30 + st * 1.15, 0, 1) * np.interp(v, [0, .10, .34, .62, .90, 1], [.12, .40, 1., .80, .30, .10])        # warm charcoal, lighter strands along the belly of each lock
    c = mix(np.zeros((R, R, 3)) + SRGB(17, 16, 17), SRGB(92, 88, 82)[None, None], lit * .85)
    save(f"{out}/hair_color.jpg", c); save(f"{out}/hair_normal.jpg", normal_from_height(st * 3.2, k=1.0))
    save(f"{out}/hair_rough.jpg", np.dstack([np.ones((R, R)), .50 - .12 * st, np.zeros((R, R))]))


FLOWERS = [((.31, .62, 3.66), .150), ((-.31, .62, 3.66), .150), ((.60, .66, 3.02), .150), ((-.60, .66, 3.02), .150), ((.90, .20, 3.10), .145), ((-.90, .20, 3.10), .145),
           ((.79, -.27, 3.52), .150), ((-.79, -.27, 3.52), .150), ((.88, -.16, 2.80), .150), ((-.88, -.16, 2.80), .150)]


def t_jacket(geo, out):
    s = Surf(geo, "jacket", 4096, ("POSITION", "AO")); P = s.P
    n = noise(P, 5, 2); a = np.arctan2(P[:, 0], P[:, 1] - .1)
    weave = np.sin(a * 900) * .5 + np.sin(P[:, 2] * 900) * .5
    c = mix(SRGB(38, 42, 60)[None], SRGB(60, 66, 90)[None], np.clip(.45 + .4 * n, 0, 1))
    c = c * (1 + .05 * weave)[:, None]; c = mix(c, SRGB(15, 16, 26)[None], ss(.95, .35, s.ao) * .75)
    h = .5 * weave; r = .86 + .04 * n
    fh = wear.jacket_fold_h(P.astype(float)) * (s.v < .5); c = mix(c, SRGB(18, 20, 32)[None], ss(-.003, -.022, fh) * .62); c = mix(c, SRGB(98, 106, 134)[None], ss(.006, .030, fh) * .45)
    f = wear.jacket_field(); lay = s.v < .5                      # main panel (inside + outside), not the collar strip
    for (q, R) in FLOWERS:
        q = A(*q)
        for _ in range(12): q = q - f.grad(q[None])[0] * f(q[None])[0]
        nn = f.grad(q[None])[0]; F = frame(nn, A(0, 0, 1)); d = P - q
        X, Z = d @ F[1], d @ F[0]; rr = np.hypot(X, Z); an = np.arctan2(Z, X); near = (np.abs(d @ nn) < .13) & (rr < R * 1.3) & lay
        pet = R * (.90 + .10 * np.abs(np.cos(an * 8)) ** .7)
        m1 = ss(pet, pet - .004, rr) * near; core = ss(R * .77, R * .77 - .004, rr) * near
        c = mix(c, SRGB(58, 30, 16)[None], ss(pet + .006, pet + .002, rr) * near)
        yl = mix(np.zeros((len(P), 3)) + SRGB(238, 196, 106), SRGB(206, 150, 62)[None], np.clip(.5 + .5 * np.cos(an * 16 + np.pi), 0, 1) * ss(R * .78, R * .9, rr))
        c = c * (1 - m1[:, None]) + yl * m1[:, None]
        k = np.pi / .036; g1 = np.abs(np.sin((X * .82 + Z * .57) * k)); g2 = np.abs(np.sin((X * .57 - Z * .82) * k)); gl = np.minimum(g1, g2)
        oc = mix(np.zeros((len(P), 3)) + SRGB(222, 122, 48), SRGB(238, 156, 74)[None], ss(.4, 1, gl)); oc = mix(oc, SRGB(116, 46, 18)[None], ss(.30, .14, gl))
        c = c * (1 - core[:, None]) + oc * core[:, None]
        c = mix(c, SRGB(92, 40, 18)[None], ss(.006, .002, np.abs(rr - R * .77)) * near)
        h = h + (1.6 * m1 + 1.0 * core * ss(.1, .5, gl)); r = r - .12 * m1
    lonj = np.degrees(np.arctan2(np.abs(P[:, 0]), -(P[:, 1] - .10))); elj = np.degrees(np.arctan2(P[:, 2] - 3.42, np.hypot(P[:, 0], P[:, 1] - .10)))
    edge = np.interp(elj, [-32, -8, 10, 30, 50, 60, 72], [66, 60, 56, 52, 46, 40, 34]); dl = lonj - edge
    for off, w in ((1.6, .22), (6.0, .22)):
        k = ss(w, w * .4, np.abs(dl - off)) * lay * (elj < 58) * (np.sin(P[:, 2] * 2 * np.pi / .030) > -.3)
        c = mix(c, SRGB(104, 112, 140)[None], k * .8); h = h + 2.0 * k
    k = ss(.5, .1, np.abs(dl - 7.0)) * lay * (elj < 58); c = mix(c, SRGB(18, 20, 32)[None], k * .7); h = h - 2 * k            # button placket seam
    b = (s.u > .97) & (s.v > .97); c[b] = SRGB(214, 170, 78); r[b] = .32
    s.write(out, "jacket", c, r, h, .55)


def t_shorts(geo, out):
    s = Surf(geo, "shorts", 4096, ("POSITION", "AO")); P = s.P
    n = noise(P, 4, 5); x, y, z = P.T; ax = np.abs(x); fr, bk = y < -.05, y > -.05
    a = np.arctan2(ax - .3 * (z < 1.95), -y)
    tw = np.sin((a * .33 * 300 + z * 300) * 2.2); sl = noise(P * A(1, 1, .15), 60, 8, 3)
    c = mix(SRGB(46, 78, 122)[None], SRGB(80, 116, 162)[None], np.clip(.42 + .45 * n + .18 * sl, 0, 1))
    c = mix(c, SRGB(142, 172, 200)[None], (.50 + .16 * sl) * np.exp(-((ax - .37) / .17) ** 2 - ((z - 1.78) / .25) ** 2))         # thigh fade
    c = c * (1 + .045 * tw)[:, None]; c = mix(c, SRGB(18, 36, 78)[None], ss(.96, .40, s.ao) * .72)
    h = .45 * tw + .4 * sl
    fh = torso.shorts_fold_h(P.astype(float)); c = mix(c, SRGB(20, 38, 74)[None], ss(-.0015, -.015, fh) * .72); c = mix(c, SRGB(150, 178, 206)[None], ss(.003, .014, fh) * .42)
    def seam(d, on, w=.0045):
        nonlocal c, h
        c = mix(c, SRGB(26, 48, 92)[None], ss(w, w * .3, d) * on * .9); h = h - 3 * ss(w * 1.6, 0, d) * on
    def stitch(d, off, on, u):
        nonlocal c, h
        k = ss(.0030, .0016, np.abs(d - off)) * on * (np.sin(u * 2 * np.pi / .022) > -.35); c = mix(c, SRGB(150, 178, 214)[None], k * .75); h = h + 1.5 * k
    # fly placket
    d = np.abs(x); seam(d, fr & (z > 1.96)); fl = dist_poly2d(x, z, [(-.075, 2.42), (-.075, 2.14), (-.060, 2.08), (0, 2.045)]); seam(fl, fr & (z > 2.03), .003); stitch(fl, .012, fr & (z > 2.03), z + x)
    # centre back, outer side seams
    seam(d, bk & (z > 1.94)); sd = np.abs(y + .05); seam(sd, ax > .4); stitch(sd, .014, ax > .4, z)
    # front slash pockets
    d = dist_poly2d(ax, z, [(.300, 2.42), (.315, 2.335), (.375, 2.270), (.470, 2.245), (.62, 2.240)]); seam(d, fr); stitch(d, .014, fr, ax * .8 + z)
    # back patch pockets
    pk = [(.120, 2.335), (.425, 2.345), (.420, 2.110), (.270, 2.055), (.125, 2.100), (.120, 2.335)]
    d = dist_poly2d(ax, z, pk); inside = in_poly(ax, z, pk[:-1]) & bk; seam(d, bk); stitch(d, .014, inside, ax + z); d2 = np.abs(z - 2.300); stitch(d2, 0, inside, ax); h = h + 1.2 * inside
    seam(np.abs(z - 2.415), np.ones(len(P), bool), .003)
    s.write(out, "shorts", c, .84 + .05 * n, h, .5)


def t_sash(geo, out):
    s = Surf(geo, "sash", 2048, ("POSITION", "AO")); P = s.P; n = noise(P, 7, 6); w = noise(P * A(1, 1, .3), 90, 7, 2)
    c = mix(SRGB(222, 178, 52)[None], SRGB(244, 208, 90)[None], np.clip(.55 + .22 * n, 0, 1)); c = mix(c, SRGB(150, 100, 24)[None], ss(.90, .15, s.ao) * .78)
    s.write(out, "sash", c * (1 + .03 * w)[:, None], .78 + .05 * n, .8 * w, .4)


def t_hat(geo, out):
    """one continuous coiled plait: herringbone straw slats, individually tinted, with fibres."""
    R = int(4096 * SCALE); g = ((np.arange(R) + .5) / R).astype(np.float32); u, v = np.meshgrid(g, g); x, y = u - .5, v - .5; r = np.hypot(x, y); a = np.arctan2(y, x)
    C = 44; k = r * C + a / (2 * np.pi); ring = np.floor(k); fr = k - ring
    s = np.pi * r * r * C                                                     # arc length along the coil, seamless
    sl = .0105; side = fr > .5; q = np.abs(fr - .5) * 2                       # 0 centre rib .. 1 coil edge
    ph = s / sl + q * 1.15 + side * .5; idx = np.floor(ph); f = ph - idx      # slat index / position across the slat
    key = (idx * 2 + side).astype(np.int64); rnd = np.random.RandomState(4).rand(4096).astype(np.float32); t1, t2 = rnd[key % 4096], rnd[(key * 7 + 13) % 4096]
    fib = .5 + .5 * np.sin((f * 5.2 + t2 * 6) * 2 * np.pi)
    prof = np.sin(np.pi * np.clip(f, 0, 1)) ** .45 * np.sin(np.pi * np.clip(.06 + .92 * (q * .5 + .5), 0, 1)) ** .30
    c = mix(np.zeros((R, R, 3), np.float32) + SRGB(222, 178, 98), SRGB(252, 226, 160)[None, None], np.clip(.12 + .80 * t1 + .10 * (fib - .5), 0, 1))
    c = mix(c, SRGB(150, 100, 46)[None, None], (t2 > .90) * .55 + (t2 < .05) * .35)
    c = mix(c, SRGB(98, 62, 26)[None, None], np.clip(ss(.62, .20, prof) * .80, 0, 1))
    c = mix(c, SRGB(116, 76, 32)[None, None], ss(.10, .0, np.minimum(fr, 1 - fr)) * .60)
    c = c * (.93 + .07 * fib)[..., None]
    save(f"{out}/hat_color.jpg", c); save(f"{out}/hat_normal.jpg", normal_from_height((7 * prof + .8 * fib + 3 * np.sin(np.pi * fr) ** .5) * R / 2048, k=.7))
    save(f"{out}/hat_rough.jpg", np.dstack([np.ones((R, R)), .62 + .18 * (1 - prof), np.zeros((R, R))]), 88)


def t_smoke(geo, out):
    """steam: white, with long soft blue strands that follow the band (u round it, v along it)."""
    R = 1024; g = (np.arange(R) + .5) / R; u, v = np.meshgrid(g, g); th = 2 * np.pi * u
    P = np.stack([np.cos(th).ravel() * .5, np.sin(th).ravel() * .5, v.ravel() * 1.6], 1); n = noise(P, 3.2, 9, 3).reshape(R, R); m = noise(P, 7, 12, 3).reshape(R, R)
    c = mix(np.zeros((R, R, 3)) + SRGB(250, 251, 255), SRGB(206, 216, 240)[None, None], ss(.05, .30, n)); c = mix(c, SRGB(184, 198, 232)[None, None], ss(.18, .36, m) * .45)
    for nm in ("smoke", "wisps"): save(f"{out}/{nm}_color.jpg", c)
    save(f"{out}/smoke_normal.jpg", normal_from_height(1.2 * n, k=.5))


def t_small(geo, out):
    R = 512; g = (np.arange(R) + .5) / R; u, v = np.meshgrid(g, g)
    save(f"{out}/fur_color.jpg", mix(np.zeros((R, R, 3)) + SRGB(188, 184, 181), SRGB(230, 227, 222)[None, None], ss(.0, .50, v)))
    tw = np.sin(u * R * .5) * .5 + np.sin(v * R * .5) * .5
    save(f"{out}/band_color.jpg", mix(np.zeros((R, R, 3)) + SRGB(172, 28, 34), SRGB(206, 48, 50)[None, None], .5 + .5 * tw)); save(f"{out}/band_normal.jpg", normal_from_height(tw))


PARTS = dict(torso=t_torso, marks=lambda g, o: chest_marks(o, g), arm=t_arm, leg=t_leg, head=t_head, headbase=lambda g, o: t_head(g, o, True), ear=t_ear, eye=t_eye, hair=t_hair, jacket=t_jacket, shorts=t_shorts, sash=t_sash, hat=t_hat, smoke=t_smoke, small=t_small)

if __name__ == "__main__":
    geo, out = sys.argv[1:3]; os.makedirs(out, exist_ok=True)
    for k in sys.argv[3:] or [q for q in PARTS if q != "headbase"]:
        t = time.time(); PARTS[k](geo, out); print(f"tex {k:8s} {time.time() - t:.1f}s", flush=True)
