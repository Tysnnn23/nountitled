"""Brakk, the forge fighter, as a six-block R6 avatar: meshes, rig, `Swell` shape keys and painted cel maps.
python r6.py [--res 1024] [--no-tex]   -> glb/r6.glb, tex/r6_*.png          axes: +x = his left, -y = front, +z = up; 1 unit = 1 stud; feet at z = 0"""
import copy, os, sys, time, numpy as np
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
import bpy, kit, paint as pt
from paint import A, ss, curve, poly, stroke
kit.HERE = HERE; T0 = time.time(); RES = int(sys.argv[sys.argv.index("--res") + 1]) if "--res" in sys.argv else 1024; log = lambda *a: print(f"{time.time() - T0:5.1f}s", *a, flush=True)

INK = "#1c100c"; SKIN, SKIN_S, SKIN_L, SKIN_D = "#b9784e", "#7d4a30", "#d0946a", "#5c3321"; TEAL, TEAL_S, TEAL_L, TEAL_D = "#1fa7a0", "#136f70", "#55cabf", "#0d5355"; CREAM, CREAM_S = "#f2e5c2", "#b8a580"
LEATHER, LEATHER_S, LEATHER_L = "#563321", "#351e14", "#84563a"; BRASS, BRASS_S, BRASS_L = "#d8a23e", "#8f6226", "#ffe3a0"; RUST, RUST_S, RUST_D, RUST_L = "#b4512b", "#79321a", "#5a2413", "#cf6c40"; COAL, COAL_S, COAL_L = "#383b43", "#212329", "#616672"
SILVER, SILVER_S, SILVER_D = "#eceff3", "#a7b0c0", "#7c879b"; LENS, LENS_S, LENS_L = "#25b9b2", "#0f6f73", "#d6fbf4"; WRAP, WRAP_S = "#eadfc6", "#ab9b7d"; AMBER, AMBER_D = "#f2a51f", "#b9620d"; EYE_W = "#f8efdd"


# ------------------------------------------------------------------ blocks
BEV = .05; FACES = dict(front=(0, 2, 1, -1), back=(0, 2, 1, 1), right=(1, 2, 0, -1), left=(1, 2, 0, 1), top=(0, 1, 2, 1), bottom=(0, 1, 2, -1))      # name: in-plane axes, normal axis, sign


def ticks(h, r=BEV, per=24):
    """grid lines on -h..h: even in the flat part, three steps over the rounded edge"""
    f = h - r; n = max(2, int(round(2 * f * per))); e = f + r * np.tan(np.radians([15, 30, 45])); return np.r_[-e[::-1], np.linspace(-f, f, n + 1), e]


class Block:
    """rounded box.  p = point on the sharp box (used for painting), V = rounded surface; every face has its own island in the map"""
    def __init__(s, c, h, layout, size):
        s.c, s.h, s.layout, s.size = A(*c), A(*h), layout, size; s.p, s.V, s.uv, s.f, s.F, n = [], [], [], [], [], 0
        for fi, (nm, (a, b, k, sg)) in enumerate(FACES.items()):
            ta, tb = ticks(s.h[a]), ticks(s.h[b]); U, W = np.meshgrid(ta, tb, indexing="ij"); q = np.zeros(U.shape + (3,)); q[..., a], q[..., b], q[..., k] = U, W, sg * s.h[k]; q = q.reshape(-1, 3); i, j = np.meshgrid(np.arange(len(ta) - 1), np.arange(len(tb) - 1), indexing="ij"); i, j = i.ravel(), j.ravel(); m = len(tb)
            F = np.vstack([np.c_[i * m + j, (i + 1) * m + j, (i + 1) * m + j + 1], np.c_[i * m + j, (i + 1) * m + j + 1, i * m + j + 1]]); F = F if (sg > 0) == (k != 1) else F[:, ::-1]
            s.add(q + s.c, s.round(q) + s.c, s.island(nm, q), fi, F)
        s.grid = len(s.p)

    def round(s, q): i = s.h - BEV; c = np.clip(q, -i, i); d = q - c; l = np.linalg.norm(d, axis=1, keepdims=True); return c + d / np.maximum(l, 1e-9) * BEV

    def island(s, nm, q):
        """local point -> map coordinates"""
        a, b, k, sg = FACES[nm]; x, y, w, h = s.layout[nm]; pad = .024; u = (q[:, a] / s.h[a] + 1) / 2; v = (q[:, b] / s.h[b] + 1) / 2; W, H = s.size; return np.stack([(x + pad + u * (w - 2 * pad)) / W, 1 - (y + h - pad - v * (h - 2 * pad)) / H], 1)

    def add(s, p, V, uv, fi, F): n = sum(map(len, s.p)); s.p.append(p); s.V.append(V); s.uv.append(uv); s.f.append(np.full(len(p), fi)); s.F.append(F + n)

    def plate(s, x0, x1, z0, z1, thick):
        """flat raised piece on the front (buckle, knee pad), painted through the front island"""
        def run(a, b): n = max(2, int(round((b - a) * 24))); return np.r_[a, a, a + .008, np.linspace(a + .022, b - .022, n + 1), b - .008, b, b]
        xs, zs = run(x0, x1), run(z0, z1); lv = lambda t: np.r_[-.03, thick - .020, thick - .006, np.full(len(t) - 6, thick), thick - .006, thick - .020, -.03]; X, Z = np.meshgrid(xs, zs, indexing="ij"); D = np.minimum(*np.meshgrid(lv(xs), lv(zs), indexing="ij")); y = -s.h[1] - D; P = np.stack([X, y, Z], -1).reshape(-1, 3); m = len(zs)
        i, j = np.meshgrid(np.arange(len(xs) - 1), np.arange(m - 1), indexing="ij"); i, j = i.ravel(), j.ravel(); F = np.vstack([np.c_[i * m + j, (i + 1) * m + j, (i + 1) * m + j + 1], np.c_[i * m + j, (i + 1) * m + j + 1, i * m + j + 1]]); q = P - s.c; q[:, 1] = -s.h[1]
        s.add(q + s.c, P + [0, s.c[1], 0], s.island("front", q), 0, F)

    def done(s): s.p, s.V, s.uv, s.f, s.F = np.vstack(s.p), np.vstack(s.V), np.vstack(s.uv), np.concatenate(s.f), np.vstack(s.F); return s

    def swell(s, V):
        """the block blown up like a balloon"""
        u = (V - s.c) / s.h; c = np.clip(u, -1, 1); x, y, z = c.T; d = np.stack([x * np.sqrt(1 - y * y / 2 - z * z / 2 + y * y * z * z / 3), y * np.sqrt(1 - z * z / 2 - x * x / 2 + z * z * x * x / 3), z * np.sqrt(1 - x * x / 2 - y * y / 2 + x * x * y * y / 3)], 1)
        l = np.linalg.norm(d, axis=1, keepdims=True); e = 2.5; d = d / np.maximum((np.abs(d) ** e).sum(1, keepdims=True) ** (1 / e), 1e-9) * l; H = s.h * [1.45, 1.45, 1.10]; out = np.maximum(np.abs(u) - 1, 0) * s.h; n = d / H; n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9); q = s.c + d * H + n * out.sum(1, keepdims=True); q[:, 2] += .10 * s.h[2] * (s.c[2] < 1.5); return q

    def mesh(s, name, mat, keys=True):
        k = np.round(s.V, 5); _, first, inv = np.unique(k, axis=0, return_index=True, return_inverse=True); inv = inv.ravel(); V = s.V[first]; F = inv[s.F]; ok = (F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2]); return kit.mesh(name, V, F[ok], s.uv[s.F[ok]].reshape(-1, 2), mat, keys=dict(Swell=s.swell(V)) if keys else None, ink=1.7)

    def tex(s, res, lit, shd): X = np.eye(6)[s.f]; t = pt.Tex(s.p, s.F, s.uv[s.F].reshape(-1, 2), res, lit, shd, extra=X); t.f = {n: (t.A[:, 3 + i] > .5) * 1. for i, n in enumerate(FACES)}; return t


LIMB = dict(front=(0, 0, 1, 2), left=(1, 0, 1, 2), back=(2, 0, 1, 2), right=(3, 0, 1, 2), top=(0, 2, 1, 1), bottom=(1, 2, 1, 1)); TRUNK = dict(front=(0, 0, 2, 2), back=(2, 0, 2, 2), right=(0, 2, 1, 2), left=(1, 2, 1, 2), top=(2, 2, 2, 1), bottom=(2, 3, 2, 1))


# ------------------------------------------------------------------ painting helpers
def tri(x): return 1 - 4 * np.abs(x - np.floor(x) - .5)                        # triangle wave, -1..1


def band(T, d, s, w, mask, period=.22):
    """cream border with a zigzag; d = distance inwards from the edge, s = along it"""
    b = T.aa(d) * T.aa(w - d) * mask; T.fill(b, CREAM, CREAM_S); z = .5 * w + .25 * w * tri(s / period); T.fill(T.aa(.16 * w - np.abs(d - z) * .72) * b, TEAL, TEAL_S); [T.fill(T.aa(.011 - np.abs(d - e)) * mask, INK, INK) for e in (0, w)]


def rivet(T, Q, c, r, mask=1.):
    d = np.hypot(Q[:, 0] - c[0], Q[:, 1] - c[1]); T.fill(T.aa(r + .010 - d) * mask, INK, INK); T.fill(T.aa(r - d) * mask, BRASS, BRASS_S); T.fill(T.aa(r * .42 - np.hypot(Q[:, 0] - c[0] + r * .3, Q[:, 1] - c[1] - r * .3)) * mask, BRASS_L, BRASS)


def frame(T, Q, x0, x1, z0, z1, w, mask, col=INK): d = np.maximum(np.maximum(x0 - Q[:, 0], Q[:, 0] - x1), np.maximum(z0 - Q[:, 1], Q[:, 1] - z1)); T.fill(T.aa(w - np.abs(d)) * mask, col, col); return d


def shape(T, Q, pts, mask=1., smooth=False): return T.aa(poly(pts, 8, smooth)(Q)) * mask


def folds(T, Q, lines, w, col, mask): [T.line(Q, l, w, col, INK if col == INK else col, mask) for l in lines]


# ------------------------------------------------------------------ torso
EDGE_A, EDGE_B = A(.36, 4.05), A(-1.0, 2.98); BELT = (2.06, 2.47); BUCKLE = (-.25, .25, 2.00, 2.52)


def torso():
    B = Block((0, 0, 3), (1, .5, 1), TRUNK, (4, 4)); B.plate(*BUCKLE, .055); B.done()
    if "--no-tex" in sys.argv: return B.mesh("Torso", "r6_torso")
    T = B.tex(RES, SKIN, SKIN_S); f = T.f; x, y, z = T.P.T; XZ, YZ, XY = T.P[:, [0, 2]], T.P[:, [1, 2]], T.P[:, [0, 1]]; fb = f["front"] + f["back"]; side = f["right"] + f["left"]; up = f["top"]
    e = EDGE_B - EDGE_A; L = np.hypot(*e); e = e / L; n = A(-e[1], e[0]); n = n if n[0] > 0 else -n; rel = XZ - EDGE_A; s = rel @ e; d = rel @ n; d = np.where(f["right"] > 0, (EDGE_B[1] - z) * abs(n[1]) + .0 * y, np.where(f["left"] > 0, 9., np.where(up > 0, (x - EDGE_A[0] + .05 * abs(n[1]) / n[0]) * n[0] + .007, np.where(f["bottom"] > 0, 9., d)))); d = d + np.where(fb > 0, .05 * np.sin(np.pi * np.clip(s / L, 0, 1)), 0); s = np.where(f["right"] > 0, (A(-1, 0) - EDGE_A)[0] * e[0] + (z - EDGE_A[1]) * e[1] + y + .5, np.where(up > 0, (x - EDGE_A[0]) * e[0] + (4 - EDGE_A[1]) * e[1] - y - .5, s))
    # bare skin: collar bone, chest, shoulder blade, hatching
    fr, bk = f["front"], f["back"]
    folds(T, XZ, [[(.10, 3.90), (-.16, 3.84), (-.38, 3.86)], [(-.96, 3.44), (-.84, 3.32), (-.66, 3.28), (-.50, 3.33)], [(-.02, 3.80), (-.035, 3.71), (-.03, 3.64)], [(-.95, 3.72), (-.90, 3.62), (-.92, 3.52)]], .013, INK, fr); T.shade(shape(T, XZ, [(-1.0, 3.40), (-.84, 3.31), (-.66, 3.27), (-.48, 3.33), (-.48, 3.16), (-.80, 3.08), (-1.0, 3.14)], fr)); T.shade(shape(T, XZ, [(.14, 3.88), (-.16, 3.82), (-.42, 3.845), (-.16, 3.78)], fr))
    folds(T, XZ, [[(-.52, 3.78), (-.40, 3.60), (-.42, 3.42)], [(-.94, 3.56), (-.86, 3.42), (-.84, 3.26)]], .013, INK, bk); T.shade(shape(T, XZ, [(-.52, 3.78), (-.40, 3.60), (-.42, 3.40), (-.30, 3.55)], bk)); T.hatch(XZ, (-.80, 3.60), .9, 4, .035, .13, .007, SKIN_D, INK, fr); T.hatch(XZ, (-.20, 3.70), 2.2, 3, .035, .10, .007, SKIN_D, INK, fr)
    pass
    # leather strap of the bare shoulder
    st = np.where(up > 0, x + .64, x + .64 - (4 - z) * .16); sm = T.aa(.115 - np.abs(st)) * (fb + up); T.shade(T.aa(.10 - np.abs(st + .075)) * (fb + up)); T.b = np.where(sm > .5, .5, T.b); T.fill(sm, LEATHER, LEATHER_S); T.fill(T.aa(.010 - np.abs(np.abs(st) - .115)) * (fb + up), INK, INK); dash = (np.mod(np.where(up > 0, y, z), .085) < .05) * 1.; T.fill(T.aa(.006 - np.abs(np.abs(st) - .083)) * dash * (fb + up), LEATHER_L, LEATHER_L)
    c = (-.555, 3.60); m = np.maximum(np.abs(x - c[0]), np.abs(z - c[1])); T.fill(T.aa(.150 - m) * fr, INK, INK); T.fill(T.aa(.136 - m) * fr, BRASS, BRASS_S); T.fill(T.aa(.088 - m) * fr, INK, INK); T.fill(T.aa(.076 - m) * fr, LEATHER, LEATHER_S); T.fill(T.aa(.016 - np.abs(z - c[1])) * T.aa(.12 - np.abs(x - c[0])) * fr, BRASS_L, BRASS); T.fill(T.aa(.012 - np.abs(x - z - c[0] + c[1] + .18)) * T.aa(.136 - m) * T.aa(m - .088) * fr, BRASS_L, BRASS_L)
    # tunic
    on = T.aa(d) * T.aa(z - BELT[0] - .1 + 9 * (up > 0)); T.shade(T.aa(d + .075) * T.aa(-d) * (fb + f["right"])); T.b = np.where(on > .5, .5, T.b); T.fill(on, TEAL, TEAL_S); inn = (d > .19) * 1.
    fl = [[(.92, 3.92), (.70, 3.50), (.44, 3.10), (.30, 2.62)], [(.97, 3.62), (.86, 3.22), (.70, 2.86), (.64, 2.52)], [(.10, 3.40), (.06, 3.10), (-.04, 2.84), (-.10, 2.60)], [(-.38, 2.98), (-.36, 2.78), (-.44, 2.56)], [(-.80, 2.72), (-.76, 2.62), (-.80, 2.52)]]; folds(T, XZ, fl, .013, INK, fr * inn)
    for q in ([(.92, 3.92), (.70, 3.50), (.44, 3.10), (.30, 2.50), (.20, 2.50), (.34, 3.06), (.60, 3.52)], [(.97, 3.62), (.86, 3.22), (.70, 2.86), (.64, 2.48), (.50, 2.48), (.60, 2.90), (.80, 3.28)], [(.10, 3.40), (.06, 3.10), (-.04, 2.84), (-.10, 2.48), (-.24, 2.48), (-.14, 2.84), (.00, 3.12)], [(-.38, 2.98), (-.36, 2.78), (-.44, 2.48), (-.56, 2.48), (-.46, 2.76)], [(-.80, 2.72), (-.76, 2.60), (-.80, 2.47), (-.92, 2.47), (-.84, 2.60)]): T.shade(shape(T, XZ, q, fr * inn))
    T.fill(shape(T, XZ, [(.80, 3.90), (.58, 3.52), (.36, 3.20), (.44, 3.48), (.66, 3.86)], fr * inn), TEAL_L); T.fill(shape(T, XZ, [(.46, 3.00), (.42, 2.74), (.40, 2.62), (.50, 2.80)], fr * inn), TEAL_L); T.hatch(XZ, (.74, 3.10), 1.1, 5, .035, .16, .007, TEAL_D, INK, fr * inn); T.hatch(XZ, (.02, 2.72), 1.5, 4, .035, .13, .007, TEAL_D, INK, fr * inn)
    fl = [[(.90, 3.86), (.56, 3.40), (.40, 2.94), (.42, 2.55)], [(.20, 3.60), (.10, 3.20), (.06, 2.80), (.12, 2.55)], [(-.36, 3.14), (-.36, 2.80), (-.28, 2.55)], [(.96, 3.30), (.82, 2.96), (.80, 2.60)]]; folds(T, XZ, fl, .013, INK, bk * inn); [T.shade(shape(T, XZ, q, bk * inn)) for q in ([(.90, 3.86), (.56, 3.40), (.40, 2.94), (.42, 2.48), (.28, 2.48), (.30, 2.96), (.46, 3.42)], [(.20, 3.60), (.10, 3.20), (.06, 2.80), (.12, 2.48), (-.04, 2.48), (-.04, 2.82), (.04, 3.22)])]
    folds(T, YZ, [[(.0, 3.95), (.04, 3.5), (-.06, 3.0), (-.02, 2.55)], [(.34, 3.7), (.26, 3.2), (.30, 2.6)], [(-.36, 3.5), (-.28, 3.0), (-.34, 2.55)]], .012, INK, f["left"]); folds(T, YZ, [[(.12, 2.76), (.08, 2.62), (.12, 2.50)], [(-.2, 2.76), (-.16, 2.62), (-.2, 2.50)]], .012, INK, f["right"])
    band(T, d, s, .185, (fb + f["right"] + up) * (z > BELT[1] - .05), .20); T.shade(T.aa(.07 - np.abs(z - 2.50)) * (fb + side) * (d > 0))
    # belt, buckle, strip of the trousers
    m = T.aa(z - BELT[0]) * T.aa(BELT[1] - z) * (fb + side); T.b = np.where(m > .5, .5, T.b); T.fill(m, LEATHER, LEATHER_S); u = np.where(side > 0, y, x); [T.fill(T.aa(.006 - np.abs(z - q)) * ((np.mod(u, .09) < .055) * 1.) * m, LEATHER_L, LEATHER_L) for q in (BELT[0] + .045, BELT[1] - .045)]; [T.fill(T.aa(.012 - np.abs(z - q)) * (fb + side), INK, INK) for q in BELT]
    T.fill(T.aa(.022 * np.sin(np.pi * np.clip((u + .90) / .55, 0, 1)) - .004 - np.abs(z - 2.35)) * m, LEATHER_L); [T.fill(T.aa(.026 - np.hypot(u - q, z - 2.265)) * fr, INK, INK) for q in (.42, .58, .74)]; T.shade(T.aa(.022 - np.abs(z - 2.095)) * m)
    for q in (-.62, .62): T.fill(T.aa(.075 - np.abs(x - q)) * m * bk, LEATHER_S, LEATHER_S); T.fill(T.aa(.010 - np.abs(np.abs(x - q) - .075)) * m * bk, INK, INK)
    low = T.aa(BELT[0] - z) * (fb + side); T.fill(low, RUST, RUST_S); T.fill(f["bottom"], RUST, RUST_S); T.shade(low)
    x0, x1, z0, z1 = BUCKLE; inb = (x > x0 - .004) & (x < x1 + .004) & (z > z0 - .004) & (z < z1 + .004) & (fr > 0); m = inb * 1.; T.b = np.where(inb, .62, T.b); cz = (z0 + z1) / 2; k = np.maximum(np.abs(x) / .25, np.abs(z - cz) / .26) * .25; T.fill(m, BRASS, BRASS_S); T.fill(m * T.aa(.165 - k), INK, INK); T.fill(m * T.aa(.150 - k), LEATHER, LEATHER_S); T.fill(m * T.aa(.010 - np.abs(k - .242)), INK, INK); T.fill(m * T.aa(.006 - np.abs(k - .208)), BRASS_S, INK)
    bar = np.maximum(np.abs(z - cz) - .030, np.maximum(-x - .01, x - .20)); T.fill(m * T.aa(.010 - bar), INK, INK); T.fill(m * T.aa(-bar), BRASS, BRASS_S); T.fill(m * T.aa(.008 - np.abs(z - cz - .012)) * (x > .01) * (x < .18), BRASS_L, BRASS_L)
    for o, w in ((.28, .030), (.36, .012), (-.34, .020)): T.fill(m * T.aa(w - np.abs(x - (z - cz) + o) * .7) * T.aa(k - .165) * T.aa(.232 - k), BRASS_L, BRASS)
    neck = np.where(up > 0, .68 - np.hypot(x, y), .46 - np.hypot(x, (4 - z) * 3.1)) * 1.; T.shade(T.aa(neck) * (up + fr)); T.shade(T.aa(.36 - np.hypot(x, (4 - z) * 3.6)) * bk)
    T.save("r6_torso"); return B.mesh("Torso", "r6_torso")


# ------------------------------------------------------------------ arms
def around(f, x, y, c):
    """0..4 round a limb: front, his left side, back, his right side"""
    return np.select([f["front"] > 0, f["left"] > 0, f["back"] > 0], [x - c + .5, 1.5 + y, 2.5 - (x - c)], 3.5 - y)


def arm(name, sd):
    """sd = 1 his left arm (sleeve), -1 his right arm (bare)"""
    mat = "r6_arm_l" if sd > 0 else "r6_arm_r"; B = Block((1.5 * sd, 0, 3), (.5, .5, 1), LIMB, (4, 4)).done()
    if "--no-tex" in sys.argv: return B.mesh(name, mat)
    T = B.tex(RES, SKIN, SKIN_S); f = T.f; x, y, z = T.P.T; x = x - 1.5 * sd; XZ, YZ = np.stack([x, z], 1), np.stack([y, z], 1); wall = 1 - f["top"] - f["bottom"]; s = around(f, x, y, 0); out, inn = f["left" if sd > 0 else "right"], f["right" if sd > 0 else "left"]; fr, bk = f["front"], f["back"]
    # muscles
    folds(T, XZ, [[(-.34, 3.66), (-.20, 3.44), (.02, 3.34), (.26, 3.38)], [(.30, 3.28), (.36, 3.16), (.30, 3.06)], [(-.30, 3.22), (-.24, 3.12), (-.28, 3.04)]], .013, INK, fr); T.shade(shape(T, XZ, [(-.36, 3.68), (-.20, 3.44), (.02, 3.34), (.28, 3.38), (.04, 3.26), (-.26, 3.34)], fr)); T.fill(shape(T, XZ, [(-.30, 3.88), (-.10, 3.90), (-.06, 3.70), (-.22, 3.62)], fr), SKIN_L)
    folds(T, YZ, [[(-.30, 3.58), (-.10, 3.36), (.14, 3.34), (.32, 3.52)], [(.02, 3.30), (.06, 3.18), (.02, 3.08)]], .013, INK, out); T.shade(shape(T, YZ, [(-.30, 3.58), (-.10, 3.36), (.14, 3.34), (.32, 3.52), (.18, 3.24), (-.14, 3.26)], out)); folds(T, XZ, [[(.06, 3.72), (.0, 3.40), (.08, 3.12)]], .013, INK, bk); T.hatch(XZ, (.22, 3.52), .8, 4, .035, .13, .007, SKIN_D, INK, fr); T.hatch(YZ, (.22, 3.16), 2.1, 4, .035, .12, .007, SKIN_D, INK, out)
    if sd > 0:
        hem = 3.34; d = z - hem; on = T.aa(d) * wall + f["top"]; T.shade(T.aa(.07 + d) * T.aa(-d) * wall); T.b = np.where(on > .5, .5, T.b); T.fill(on, TEAL, TEAL_S)
        folds(T, XZ, [[(-.36, 3.92), (-.24, 3.72), (-.28, 3.52)], [(.10, 3.94), (.18, 3.70), (.10, 3.52)], [(.38, 3.80), (.34, 3.64), (.38, 3.52)]], .012, INK, (fr + bk) * (d > .16)); folds(T, YZ, [[(-.24, 3.94), (-.16, 3.72), (-.22, 3.52)], [(.16, 3.90), (.24, 3.70), (.18, 3.52)]], .012, INK, (out + inn) * (d > .16)); T.shade(shape(T, XZ, [(.10, 3.94), (.18, 3.70), (.10, 3.48), (.24, 3.48), (.28, 3.72)], fr)); T.fill(shape(T, XZ, [(-.18, 3.92), (-.06, 3.90), (-.02, 3.62), (-.12, 3.56)], fr), TEAL_L)
        band(T, d, s, .165, wall, .25)
    # bandage: one strip wound upwards, 8 turns
    lo, hi = 2.30, 3.04; top = hi + .02 * np.sin(s * np.pi / 2 * 2 + sd); bot = lo + .015 * np.sin(s * np.pi / 2 * 3); m = T.aa(z - bot) * T.aa(top - z) * wall; T.shade(T.aa(.05 + bot - z) * T.aa(z - bot + .06) * T.aa(bot - z) * wall); T.b = np.where(m > .5, .5, T.b); T.fill(m, WRAP, WRAP_S); pitch = .148; q = (z - lo) / pitch - s / 4; g = (q - np.floor(q)) * pitch; T.shade(T.aa(.026 - g) * (np.sin(s * np.pi * 1.5 + np.floor(q) * 2.1) > -.1) * m); T.fill(T.aa(.0085 - np.minimum(g, pitch - g)) * m, INK, INK)
    q2 = (z - lo) / (pitch * 3) + s / 4 * 2 + .3; g2 = np.abs(q2 - np.round(q2)) * pitch * 3; cross = m * T.aa(.060 - g2) * (z > 2.45) * (z < 2.92); T.b = np.where(cross > .5, .5, T.b); T.fill(cross, WRAP, WRAP_S); T.fill(T.aa(.0085 - np.abs(g2 - .060)) * m * (z > 2.45) * (z < 2.92), INK, INK); [T.fill(T.aa(.011 - np.abs(z - e)) * wall, INK, INK) for e in (top, bot)]
    T.fill(shape(T, YZ, [(.06, 2.92), (.16, 3.02), (.30, 2.80), (.34, 2.66), (.24, 2.70), (.20, 2.78)], out), WRAP, WRAP_S); folds(T, YZ, [[(.06, 2.92), (.16, 2.90), (.26, 2.78), (.24, 2.69)], [(.16, 3.02), (.27, 2.88), (.35, 2.65)], [(.24, 2.69), (.29, 2.70), (.35, 2.65)]], .010, INK, out)
    # fist
    hand = (z < 2.27) * 1.; folds(T, XZ, [[(q, 2.17), (q + .012, 2.08), (q, 1.99)] for q in (-.25, 0, .25)], .012, INK, (fr + bk) * hand); folds(T, np.stack([x, y], 1), [[(q, -.5), (q, .1)] for q in (-.25, 0, .25)], .012, INK, f["bottom"]); folds(T, YZ, [[(-.34, 2.26), (-.16, 2.20), (-.06, 2.10), (-.12, 2.0)], [(-.30, 2.12), (-.22, 2.14), (-.14, 2.10)]], .012, INK, inn); T.shade(T.aa(.035 - np.abs(z - 2.255)) * hand * wall); T.shade(f["bottom"])
    T.save(mat); return B.mesh(name, mat)


# ------------------------------------------------------------------ legs
PAD = (-.28, .28, 1.00, 1.56)


def leg(name, sd):
    L = LIMB if sd > 0 else LIMB; B = Block((.5, 0, 1), (.5, .5, 1), L, (4, 4)); B.plate(.5 + PAD[0], .5 + PAD[1], PAD[2], PAD[3], .075); B.done()
    if sd > 0 and "--no-tex" not in sys.argv:
        T = B.tex(RES, RUST, RUST_S); f = T.f; x, y, z = T.P.T; x = x - .5; XZ, YZ = np.stack([x, z], 1), np.stack([y, z], 1); wall = 1 - f["top"] - f["bottom"]; fr, bk, lr = f["front"], f["back"], f["left"] + f["right"]; u = np.where(lr > 0, y, x)
        # trousers
        folds(T, XZ, [[(-.40, 1.96), (-.26, 1.80), (-.30, 1.62)], [(.06, 1.98), (.16, 1.80), (.36, 1.66)], [(.42, 1.90), (.30, 1.78), (.20, 1.74)], [(-.42, 1.02), (-.20, .92), (.10, .94)], [(.40, .98), (.26, .86), (.0, .80)], [(-.44, .84), (-.28, .78), (-.16, .80)]], .013, INK, fr); [T.shade(shape(T, XZ, q, fr)) for q in ([(-.40, 1.96), (-.26, 1.80), (-.30, 1.56), (-.42, 1.56), (-.38, 1.78)], [(.06, 1.98), (.16, 1.80), (.36, 1.66), (.40, 1.56), (.14, 1.60), (.04, 1.78)], [(-.46, 1.0), (-.20, .92), (.12, .94), (.42, 1.0), (.20, .84), (-.10, .82), (-.34, .88)])]; T.fill(shape(T, XZ, [(-.16, 1.94), (-.04, 1.94), (.02, 1.72), (-.08, 1.62)], fr), RUST_L)
        folds(T, XZ, [[(-.36, 1.94), (-.10, 1.70), (.02, 1.36)], [(.38, 1.90), (.20, 1.66), (.14, 1.40)], [(-.34, 1.16), (-.06, 1.06), (.28, 1.14)], [(-.30, .96), (.04, .88), (.36, .96)]], .013, INK, bk); T.shade(shape(T, XZ, [(-.36, 1.94), (-.10, 1.70), (.02, 1.36), (-.12, 1.38), (-.24, 1.68)], bk)); folds(T, YZ, [[(-.10, 1.98), (-.02, 1.70), (-.10, 1.42)], [(.28, 1.90), (.20, 1.66), (.28, 1.44)], [(-.30, 1.10), (.0, 1.0), (.30, 1.06)], [(-.36, .92), (-.06, .84), (.20, .88)]], .013, INK, lr); T.shade(shape(T, YZ, [(-.10, 1.98), (-.02, 1.70), (-.10, 1.40), (.02, 1.40), (.10, 1.70), (.02, 1.96)], lr)); T.hatch(XZ, (-.34, 1.72), 1.3, 4, .03, .12, .007, RUST_D, INK, fr); T.hatch(YZ, (.14, 1.24), .9, 5, .035, .15, .007, RUST_D, INK, lr); T.fill(T.aa(.007 - np.abs(y + .02 - .02 * np.sin(z * 5))) * lr * (z > .72) * .8, RUST_D, INK)
        # strap of the knee pad, pad
        m = T.aa(.075 - np.abs(z - 1.28)) * (lr + bk + fr * (np.abs(x) > .27)); T.b = np.where(m > .5, .5, T.b); T.fill(m, LEATHER, LEATHER_S); T.fill(T.aa(.011 - np.abs(np.abs(z - 1.28) - .075)) * wall * (1 - fr * (np.abs(x) < .28)), INK, INK); T.fill(T.aa(.006 - np.abs(np.abs(z - 1.28) - .048)) * (np.mod(u, .09) < .055) * m, LEATHER_L, LEATHER_L)
        x0, x1, z0, z1 = PAD; T.shade(T.aa(.06 - np.maximum(np.maximum(x0 - x, x - x1), np.maximum(z0 - .03 - z, z - z1))) * fr * (z < z1)); inp = (x > x0 - .003) & (x < x1 + .003) & (z > z0 - .003) & (z < z1 + .003) & (fr > 0); m = inp * 1.; T.b = np.where(inp, .60, T.b); T.fill(m, COAL, COAL_S); k = frame(T, XZ, x0 + .010, x1 - .010, z0 + .010, z1 - .010, .011, m); cz = (z0 + z1) / 2; w = .185; ins = T.aa(w - np.maximum(np.abs(x), np.abs(z - cz))) * m; X, Z = x, z - cz
        for c, c2, t in (("#585d69", "#33363e", Z - np.abs(X)), ("#474b55", "#2b2e35", -X - np.abs(Z)), ("#2c2f36", "#1b1d22", X - np.abs(Z)), ("#24262c", "#17181c", -Z - np.abs(X))): T.fill(ins * T.aa(t), c, c2)
        T.fill(ins * T.aa(.008 - np.abs(np.abs(X) - np.abs(Z)) * .71), INK, INK); r = np.maximum(np.abs(X), np.abs(Z)); T.fill(m * T.aa(.010 - np.abs(r - w)), INK, INK); T.fill(m * T.aa(.062 - r), COAL, COAL_S); T.fill(m * T.aa(.009 - np.abs(r - .062)), INK, INK); T.fill(m * T.aa(.010 - np.abs(Z - .034)) * T.aa(.042 - np.abs(X)), COAL_L, COAL_L); T.fill(m * T.aa(.010 - np.abs(r - .225)) * ((Z > .21) | (X < -.21)) * (r > .2), COAL_L, COAL_L)
        [rivet(T, XZ, (a, b), .022, m) for a in (x0 + .042, x1 - .042) for b in (z0 + .042, z1 - .042)]
        # boots
        ct = .70 + .012 * np.sin(u * 9); m = T.aa(ct - z) * wall + f["bottom"]; T.shade(T.aa(.05 + ct - z + .0) * T.aa(z - ct) * wall); T.b = np.where(m > .5, .5, T.b); T.fill(m, COAL, COAL_S); cuff = T.aa(z - .55) * T.aa(ct - z) * wall; T.fill(cuff, "#4b4f59", "#2c2f36"); T.shade(T.aa(.03 - np.abs(z - .525)) * wall); [T.fill(T.aa(.012 - np.abs(z - e)) * wall, INK, INK) for e in (ct, .55)]; T.fill(T.aa(.010 - np.abs(z - .655)) * (np.sin(u * 7 + 2) > -.3) * cuff, COAL_L, COAL_L)
        for zc in (.445,):
            m = T.aa(.050 - np.abs(z - zc)) * wall; T.fill(m, LEATHER, LEATHER_S); T.fill(T.aa(.010 - np.abs(np.abs(z - zc) - .050)) * wall, INK, INK); k = np.maximum(np.abs(x - .24), np.abs(z - zc)); T.fill(T.aa(.086 - k) * fr, INK, INK); T.fill(T.aa(.074 - k) * fr, BRASS, BRASS_S); T.fill(T.aa(.042 - k) * fr, INK, INK); T.fill(T.aa(.030 - k) * fr, LEATHER, LEATHER_S); T.fill(T.aa(.010 - np.abs(x - .24 - z + zc + .085)) * T.aa(.074 - k) * T.aa(k - .042) * fr, BRASS_L, BRASS_L)
        sole = T.aa(.085 - z) * wall + f["bottom"]; cap = .385 - .17 * (np.abs(x) / .5) ** 2.4; d = np.where(fr > 0, cap - z, np.where(lr > 0, np.minimum(.215 - (y + .5) * .30 - z, -.20 - y), -9.)); m = T.aa(d) * (1 - f["bottom"]) * (z > .08); T.b = np.where(m > .5, .62, T.b); T.fill(m, BRASS, BRASS_S); T.fill(T.aa(.012 - np.abs(d)) * wall * (z > .08), INK, INK); T.fill(T.aa(.006 - np.abs(d - .035)) * (fr + lr) * (z > .08), BRASS_S, INK)
        for q in ([(-.33, .26), (-.20, .33), (-.24, .14), (-.36, .13)], [(-.14, .345), (-.09, .355), (-.13, .14), (-.18, .14)]): T.fill(shape(T, XZ, q, fr), BRASS_L, BRASS)
        T.shade(shape(T, XZ, [(.18, .09), (.50, .09), (.50, .26), (.36, .24)], fr)); T.b = np.where(sole > .5, .35, T.b); T.fill(sole, "#26282e", "#17181c"); T.fill(T.aa(.011 - np.abs(z - .085)) * wall, INK, INK); T.fill(T.aa(.010 - np.abs(np.mod(u + .07, .14) - .07)) * T.aa(.05 - z) * wall, INK, INK); folds(T, YZ, [[(-.10, .36), (.04, .28), (.02, .14)], [(.30, .40), (.36, .26), (.32, .12)]], .011, INK, lr); T.fill(shape(T, YZ, [(.10, .38), (.24, .38), (.26, .18), (.16, .14)], lr), COAL_L, COAL); folds(T, XZ, [[(0, .39), (.01, .24), (0, .10)]], .011, INK, bk)
        T.save("r6_leg")
    if sd < 0:                                                                 # mirror image of the left leg, same map
        B.V = B.V * [-1, 1, 1]; B.c = B.c * [-1, 1, 1]; B.F = B.F[:, ::-1]
    return B.mesh(name, "r6_leg")


# ------------------------------------------------------------------ head: upright cylinder with well rounded edges
HR, HZ0, HZ1, HF = .625, 4.0, 5.2, .22


def head_profile(n=14):
    """(radius, z) from the middle of the underside to the middle of the top"""
    a = np.linspace(0, np.pi / 2, n); lo = np.stack([HR - HF + HF * np.sin(a), HZ0 + HF - HF * np.cos(a)], 1); r = np.linspace(0, HR - HF, 12)[:-1]; w = np.linspace(HZ0 + HF, HZ1 - HF, 22)[1:-1]; up = np.stack([HR - HF + HF * np.cos(a), HZ1 - HF + HF * np.sin(a)], 1); return np.vstack([np.c_[r, np.full(len(r), HZ0)], lo, np.c_[np.full(len(w), HR), w], up, np.c_[r[::-1], np.full(len(r), HZ1)]])


def radius(z): return np.where(z > HZ1 - HF, HR - HF + np.sqrt(np.maximum(HF ** 2 - (z - HZ1 + HF) ** 2, 0)), np.where(z < HZ0 + HF, HR - HF + np.sqrt(np.maximum(HF ** 2 - (HZ0 + HF - z) ** 2, 0)), HR))


def head():
    R = head_profile(); n, m = len(R), 128; th = np.linspace(-np.pi, np.pi, m + 1); l = np.r_[0, np.cumsum(np.hypot(*np.diff(R, axis=0).T))]; l /= l[-1]; k = np.sign(th) * np.interp(np.abs(th), [0, np.pi * .5, np.pi], [0, .36, .495]); V = np.stack([R[:, None, 0] * np.sin(th), -R[:, None, 0] * np.cos(th), np.broadcast_to(R[:, None, 1], (n, m + 1))], -1).reshape(-1, 3); uv = np.stack(np.broadcast_arrays(.5 + k[None], .01 + .98 * l[:, None]), -1).reshape(-1, 2)
    i, j = np.meshgrid(np.arange(n - 1), np.arange(m), indexing="ij"); i, j = i.ravel(), j.ravel(); q = lambda a, b: a * (m + 1) + b; F = np.vstack([np.c_[q(i, j), q(i, j + 1), q(i + 1, j + 1)], np.c_[q(i, j), q(i + 1, j + 1), q(i + 1, j)]]); keep = np.r_[i < 1e9, i > 0]; top = np.r_[i == n - 2, i == n - 2]; F = F[np.r_[i > 0, i < n - 2]]; log("head grid", V.shape)
    at = np.stack([np.broadcast_to(th[None], (n, m + 1)), np.broadcast_to(l[:, None], (n, m + 1))], -1).reshape(-1, 2); return V, F, uv, at


def eye(T, Q, sg, kind):
    """angular eye; sg = 1 his left.  Only the lid line frames it: no brows"""
    X = np.stack([Q[:, 0] * sg, Q[:, 1]], 1)
    if kind == "calm": P = [(.105, 4.615), (.125, 4.672), (.265, 4.728), (.425, 4.765), (.445, 4.728), (.385, 4.612), (.235, 4.580)]; c, r, lid = (.262, 4.662), .074, [(.105, 4.615), (.125, 4.672), (.265, 4.728), (.425, 4.765), (.445, 4.728)]
    elif kind == "effort": P = [(.115, 4.618), (.140, 4.650), (.270, 4.690), (.420, 4.722), (.438, 4.700), (.380, 4.640), (.240, 4.612)]; c, r, lid = (.262, 4.654), .064, [(.115, 4.618), (.140, 4.650), (.270, 4.690), (.420, 4.722), (.438, 4.700)]
    else: P = [(.085, 4.640), (.105, 4.720), (.250, 4.778), (.425, 4.790), (.465, 4.725), (.410, 4.600), (.240, 4.560), (.120, 4.580)]; c, r, lid = (.262, 4.676), .056, [(.085, 4.640), (.105, 4.720), (.250, 4.778), (.425, 4.790), (.465, 4.725)]
    d = poly(P, 1, False)(X); inside = T.aa(d); T.light(T.aa(d + .03)); T.fill(T.aa(d + .013), INK, INK); T.fill(inside, EYE_W, "#c9b89a"); T.fill(inside * T.aa(d * 0 + .030 - np.abs(X[:, 1] - np.interp(X[:, 0], [p[0] for p in lid], [p[1] for p in lid]) + .034)), "#cdb994", "#a08c6c")
    a = np.arange(6) / 6 * 2 * np.pi + .26; h = lambda k: poly(np.stack([c[0] + r * k * np.cos(a), c[1] + r * k * 1.12 * np.sin(a)], 1), 1, False)(X); T.fill(inside * T.aa(h(1.16)), INK, INK); T.fill(inside * T.aa(h(1.)), AMBER, AMBER_D); T.fill(inside * T.aa(h(1.)) * T.aa(X[:, 1] - c[1] - r * .18), AMBER_D, AMBER_D); T.fill(inside * T.aa(h(.42)), INK, INK); T.fill(inside * T.aa(.013 - np.maximum(np.abs(X[:, 0] - c[0] + .030 * sg), np.abs(X[:, 1] - c[1] - .032))), "#fffaf0", "#fffaf0")
    edge = np.array(P[:4]); T.line(X, edge, .0105, INK, prof=[.5, 1, 1, .6], smooth=0); T.line(X, [(.150, P[-1][1] - .030), (.250, P[-1][1] - .034), (.350, P[-2][1] - .022)], .007, SKIN_D, INK)


def teeth(T, Q, mask, cx, y0, y1, xs):
    """white band between the curves y0 and y1 with lines between the teeth"""
    m = mask * T.aa(Q[:, 1] - y0) * T.aa(y1 - Q[:, 1]); T.fill(m, "#fbf6ea", "#cfc6b2"); [T.fill(m * T.aa(.0055 - np.abs(Q[:, 0] - a)), INK, INK) for a in xs]; return m


def scalp(H):
    """everything the three faces have in common: shaved sides, stripe across nose and cheeks"""
    V, F, uv, at = H; T = pt.Tex(V, F, uv[F].reshape(-1, 2), 2 * RES, SKIN, SKIN_S, extra=at); s = HR * T.A[:, 3]; z = T.P[:, 2]; a = np.abs(s); up = z > HZ1 - .004; wall = np.hypot(T.P[:, 0], T.P[:, 1]) > .30; T.px = 1 / (2 * RES * .36 / (HR * np.pi / 2))
    hl = [(0, 5.02), (.40, 5.00), (.56, 4.93), (.62, 4.74), (.70, 4.50), (.80, 4.49), (.90, 4.66), (1.02, 4.70), (1.14, 4.46), (1.55, 4.42), (1.97, 4.40)]; ph = np.array(hl); m = np.where(up, 1., T.aa((z - np.interp(a, *ph.T)) * .6)); T.fill(m, "#a08d84", "#685650"); g = np.sin(s * 113 + np.floor(z * 24) * 2.4) * np.cos(z * 151 + np.floor(s * 20)); T.fill(m * (g > .86) * wall, "#d9dbe0", "#8f95a3"); T.fill(T.aa(stroke(ph[1:], .008)(np.stack([a, z], 1))) * (~up), INK, INK); T.shade(T.aa(4.055 - z) * 1.)
    e = .50 + .030 * pt.noise1(z, 3, 46); m = T.aa(e - a) * T.aa(4.545 - z + .006 * np.sin(s * 21)) * T.aa(z - 4.425 + .006 * np.sin(s * 17 + 1)); T.fill(m, TEAL, TEAL_S); [T.fill(m * T.aa(.004 - np.abs(z - q)) * (a > .36), SKIN, SKIN_S) for q in (4.452, 4.492, 4.52)]; return T


def face(S, kind):
    i = np.nonzero((np.abs(S.A[:, 3]) * HR < .70) & (S.P[:, 2] < 4.90) & (np.hypot(S.P[:, 0], S.P[:, 1]) > .35))[0]; keep = S.lit.copy(), S.shd.copy(), S.b.copy(); T = copy.copy(S); T.A, T.P, T.lit, T.shd, T.b = S.A[i], S.P[i], S.lit[i], S.shd[i], S.b[i]; z = T.P[:, 2]; s = HR * T.A[:, 3]; Q = np.stack([s, z], 1)
    # nose: a wedge and one nostril stroke
    w = shape(T, Q, [(.0, 4.56), (.052, 4.425), (.030, 4.395), (-.016, 4.405)]); T.shade(w); T.line(Q, [(.004, 4.585), (.030, 4.49), (.058, 4.420), (.030, 4.390), (-.030, 4.398)], .0085, INK, prof=[.2, .7, 1, .9, .3])
    [eye(T, Q, sg, kind) for sg in (-1, 1)]; line = lambda p, w=.0085, c=INK: [T.line(np.stack([Q[:, 0] * sg, Q[:, 1]], 1), p, w, c, INK) for sg in (-1, 1)]
    if kind == "calm":
        T.line(Q, [(-.175, 4.262), (-.10, 4.285), (.02, 4.286), (.12, 4.282), (.20, 4.250)], .0135, INK, prof=[.5, 1, .9, 1, .3]); T.line(Q, [(-.06, 4.222), (.0, 4.214), (.07, 4.222)], .0075, SKIN_D, INK); T.shade(shape(T, Q, [(-.085, 4.222), (0, 4.212), (.09, 4.222), (.03, 4.190), (-.03, 4.190)])); line([(.055, 4.70), (.040, 4.665), (.048, 4.63)], .007); line([(.50, 4.40), (.47, 4.34), (.49, 4.29)], .0065, SKIN_D); T.hatch(Q, (-.40, 4.36), 1.0, 3, .028, .075, .0055, SKIN_D, INK)
    if kind == "effort":
        line([(.060, 4.735), (.030, 4.690), (.042, 4.640), (.030, 4.595)], .0095); line([(.022, 4.76), (.012, 4.71), (.018, 4.66)], .007); line([(.47, 4.70), (.52, 4.725), (.56, 4.77)], .007); line([(.47, 4.675), (.53, 4.680), (.58, 4.70)], .007); line([(.47, 4.648), (.52, 4.635), (.56, 4.64)], .0065)
        P = [(-.245, 4.345), (-.10, 4.368), (.06, 4.370), (.235, 4.352), (.270, 4.300), (.235, 4.190), (.08, 4.168), (-.09, 4.168), (-.235, 4.186), (-.275, 4.285)]; d = poly(P, 1, False)(Q); T.light(T.aa(d + .02)); T.fill(T.aa(d + .014), INK, INK); mid = 4.270 + .012 * np.cos(s * 9); k = T.aa(d); teeth(T, Q, k, 0, mid + .005, 9 + 0 * s, np.arange(-.22, .25, .073)); teeth(T, Q, k, 0, -9 + 0 * s, mid - .005, np.arange(-.185, .2, .073)); T.fill(k * T.aa(.0055 - np.abs(z - mid)), INK, INK); T.fill(k * T.aa(.022 - d) * .0, INK, INK)
        line([(.315, 4.395), (.345, 4.300), (.315, 4.195)], .0095); [T.shade(shape(T, np.stack([Q[:, 0] * sg, Q[:, 1]], 1), [(.315, 4.40), (.348, 4.30), (.315, 4.19), (.385, 4.28)])) for sg in (-1, 1)]; T.line(Q, [(-.10, 4.128), (0, 4.118), (.10, 4.128)], .0085, INK); T.hatch(Q, (.42, 4.38), 2.1, 4, .026, .08, .0055, SKIN_D, INK); T.hatch(Q, (-.43, 4.36), 1.0, 4, .026, .08, .0055, SKIN_D, INK)
    if kind == "roar":
        line([(.046, 4.77), (.026, 4.72), (.034, 4.67), (.026, 4.62)], .0085); line([(.50, 4.74), (.55, 4.765), (.59, 4.81)], .007); line([(.50, 4.69), (.56, 4.695), (.60, 4.72)], .007)
        P = [(-.215, 4.360), (-.08, 4.385), (.08, 4.385), (.225, 4.362), (.325, 4.275), (.305, 4.125), (.205, 4.070), (-.20, 4.070), (-.300, 4.125), (-.325, 4.270)]; d = poly(P, 1, False)(Q); T.light(T.aa(d + .02)); T.fill(T.aa(d + .015), INK, INK); k = T.aa(d); T.fill(k, "#3a1613", "#2a0f0d"); t = poly([(-.20, 4.02), (-.17, 4.130), (-.06, 4.175), (.01, 4.150), (.08, 4.175), (.18, 4.130), (.20, 4.02)], 8, True)(Q); T.fill(k * T.aa(t), "#c2504c", "#8d3433"); T.fill(k * T.aa(poly([(-.13, 4.10), (-.06, 4.145), (-.02, 4.128), (-.04, 4.085)], 8, True)(Q)), "#ea8b80", "#c2504c")
        top = 4.305 - .35 * s ** 2; bot = 4.120 + .25 * s ** 2; teeth(T, Q, k, 0, top, 9 + 0 * s, np.arange(-.24, .26, .08)); T.fill(k * T.aa(.006 - np.abs(z - top)), INK, INK); teeth(T, Q, k, 0, -9 + 0 * s, bot, np.arange(-.20, .22, .08)); T.fill(k * T.aa(.006 - np.abs(z - bot)), INK, INK); line([(.34, 4.42), (.395, 4.30), (.385, 4.16), (.33, 4.05)], .0095); [T.shade(shape(T, np.stack([Q[:, 0] * sg, Q[:, 1]], 1), [(.34, 4.42), (.395, 4.30), (.385, 4.16), (.33, 4.05), (.45, 4.18), (.44, 4.32)])) for sg in (-1, 1)]; T.hatch(Q, (.47, 4.34), 2.1, 4, .026, .08, .0055, SKIN_D, INK); T.hatch(Q, (-.48, 4.33), 1.0, 4, .026, .08, .0055, SKIN_D, INK)
    S.lit[i], S.shd[i], S.b[i] = T.lit, T.shd, T.b; S.save("r6_face_" + kind); S.lit, S.shd, S.b = keep


# ------------------------------------------------------------------ hair: one crest of thick horns swept to the back
def horn(root, d0, bend, L, wx, wl, n=14, m=18):
    """root on the scalp, first direction, bending, length, half width across and along; section = rounded diamond"""
    t = np.r_[-.55, -.28, np.linspace(-.06, 1, n - 2)][:, None]; C = A(*root) + L * (A(*d0) * t + A(*bend) * np.maximum(t, 0) ** 2); g = np.gradient(C, axis=0); g /= np.linalg.norm(g, axis=1, keepdims=True); X = A(1., 0, 0) - g * g[:, :1]; X /= np.linalg.norm(X, axis=1, keepdims=True); Y = np.cross(g, X); w = np.interp(t[:, 0], [-.55, -.28, -.06, .30, .62, .86, 1], [.30, .62, .84, 1, .68, .29, 0])[:, None]; a = np.arange(m + 1) / m * 2 * np.pi; c, s = np.cos(a), np.sin(a); r = 1 / (np.abs(c) ** 1.35 + np.abs(s) ** 1.35) ** (1 / 1.35)
    V = C[:, None] + X[:, None] * (w * wx)[:, None] * (r * c)[None, :, None] + Y[:, None] * (w * wl)[:, None] * (r * s)[None, :, None]; uv = np.stack(np.broadcast_arrays((a / 2 / np.pi)[None], np.clip(t, 0, 1)), -1); i, j = np.meshgrid(np.arange(n - 1), np.arange(m), indexing="ij"); i, j = i.ravel(), j.ravel(); q = lambda a, b: a * (m + 1) + b; F = np.vstack([np.c_[q(i, j), q(i, j + 1), q(i + 1, j + 1)], np.c_[q(i, j), q(i + 1, j + 1), q(i + 1, j)]]); return V.reshape(-1, 3), F, uv.reshape(-1, 2)


def hair():
    VV, FF, UU, n = [], [], [], 0; prof = np.array([(-.44, 5.17), (-.30, 5.20), (-.10, 5.20), (.10, 5.20), (.30, 5.20), (.47, 5.16), (.58, 5.04), (.625, 4.86), (.625, 4.66)]); k = np.linspace(0, 1, len(prof))
    def put(u, x, d, b, L, wx, wl):
        nonlocal n; r = A(x, np.interp(u, k, prof[:, 0]), np.interp(u, k, prof[:, 1]) - .05 - abs(x) * .18); V, F, uv = horn(r, d, b, L, wx, wl); VV.append(V); FF.append(F + n); UU.append(uv); n += len(V)
    for u, d, b, L, w in ((.02, (0, .10, .99), (0, .62, -.06), .50, .125), (.16, (0, .22, .97), (0, .66, -.08), .66, .150), (.31, (0, .34, .94), (0, .66, -.10), .74, .160), (.46, (0, .48, .88), (0, .62, -.14), .74, .160), (.60, (0, .64, .77), (0, .52, -.20), .68, .155), (.73, (0, .82, .57), (0, .36, -.28), .60, .145), (.86, (0, .94, .30), (0, .16, -.40), .50, .130), (.98, (0, .96, .05), (0, .02, -.50), .38, .110)): put(u, 0, d, b, L, w, w * 1.35)
    for sg in (-1, 1):
        for u, L, w in ((.09, .36, .085), (.24, .46, .10), (.39, .50, .105), (.53, .50, .105), (.67, .44, .10), (.80, .38, .09), (.93, .30, .08)): v = np.interp(u, [0, .5, 1], [.12, .58, .98]); put(u, .125 * sg, (.34 * sg, v * .9, np.sqrt(1 - v * v) + .05), (.06 * sg, .46, -.14 - .22 * u), L, w, w * 1.4)
    V, F, uv = np.vstack(VV), np.vstack(FF), np.vstack(UU); c = V[F].mean(1); nn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); i = 0
    for a in FF: q = slice(i, i + len(a)); m = V[a].mean((0, 1)); F[q] = a if ((c[q] - m) * nn[q]).sum() > 0 else a[:, ::-1]; i += len(a)
    o = kit.mesh("Hair", V, F, uv[F].reshape(-1, 2), "r6_hair", ink=1.7)
    if "--no-tex" in sys.argv: return o
    w, h = 1024, 512; U, W = np.meshgrid((np.arange(w) + .5) / w, 1 - (np.arange(h) + .5) / h); px = 1 / 512; aa = lambda d: np.clip(.5 + d / px, 0, 1); hx = pt.srgb; L, Sd = np.tile(hx(SILVER), (h, w, 1)), np.tile(hx(SILVER_S), (h, w, 1)); bias = np.full((h, w), .5); U = np.mod(U + .5, 1)                 # .25 = front ridge, .75 = underside (towards the back)
    def put2(m, a, b): L[:] += m[..., None] * (hx(a) - L); Sd[:] += m[..., None] * (hx(b) - Sd)
    und = np.abs(U - .75); facet = aa(.17 * (1 - W) ** .45 - und); bias -= facet * .5; put2(aa(.055 * (1 - W) ** .6 * ss(.05, .2, W) - und), SILVER_S, SILVER_D)
    for c, a0, a1, q in ((.04, .10, .86, .0085), (.13, .22, .70, .007), (.37, .16, .74, .007), (.46, .08, .88, .0085), (.62, .2, .6, .007), (.90, .25, .7, .007)): t = np.clip((W - a0) / (a1 - a0), 0, 1); put2(aa(q * np.sin(np.pi * t) ** .6 * (W > a0) * (W < a1) - np.abs(U - c - .02 * np.sin(W * 5)) - 1e-4), "#5f6a7f", "#3d4557")
    for c, a0, a1, q in ((.085, .30, .80, .020), (.41, .34, .84, .020)): t = np.clip((W - a0) / (a1 - a0), 0, 1); put2(aa(q * np.sin(np.pi * t) * (W > a0) * (W < a1) - np.abs(U - c) - 1e-4), "#c6cdd9", "#8b95a8")
    put2(aa((.15 + .07 * tri(U * 7 + .2) - W) * .5), SILVER_S, SILVER_D); put2(aa((.055 + .04 * tri(U * 9) - W) * .5), SILVER_D, "#5f6a7f"); kit.save("r6_hair_lit", L); kit.save("r6_hair_shd", Sd); kit.save("r6_hair_bias", bias); return o


# ------------------------------------------------------------------ goggles pushed up on the forehead
def goggles():
    VV, FF, UU, n = [], [], [], 0

    def add(V, F, uv, ref=None):
        nonlocal n; V = np.asarray(V, float); nn = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); c = V[F].mean(1); r = V.mean(0) if ref is None else ref(c); F = F if ((c - r) * nn).sum() > 0 else F[:, ::-1]; VV.append(V); FF.append(F + n); UU.append(uv); n += len(V)

    def sweep(G, closed=False): a, b = G; i, j = np.meshgrid(np.arange(a - 1), np.arange(b - 1), indexing="ij"); i, j = i.ravel(), j.ravel(); q = lambda x, y: x * b + y; return np.vstack([np.c_[q(i, j), q(i, j + 1), q(i + 1, j + 1)], np.c_[q(i, j), q(i + 1, j + 1), q(i + 1, j)]])
    for sg in (-1, 1):
        ax = A(.40 * sg, -.90, .42); ax /= np.linalg.norm(ax); c = A(.232 * sg, -.585, 4.975); r = np.cross(ax, [0, 0, 1.]); r /= np.linalg.norm(r); u = np.cross(r, ax); a = np.linspace(0, 2 * np.pi, 49); D = r * np.cos(a)[:, None] + u * np.sin(a)[:, None]; cup = np.array([(.170, -.14), (.192, -.06), (.200, .010), (.212, .030), (.216, .062), (.206, .088), (.186, .096), (.164, .090), (.154, .070), (.152, .052)]); V = c + D[None] * cup[:, 0, None, None] + ax * cup[:, 1, None, None]; v = np.linspace(.99, .55, len(cup)); add(V.reshape(-1, 3), sweep(V.shape[:2]), np.stack(np.broadcast_arrays((.01 + .47 * a / 2 / np.pi)[None], v[:, None]), -1).reshape(-1, 2), lambda q, c=c, ax=ax: c + ((q - c) @ ax)[:, None] * ax * .0 + ax * .03)
        k = np.linspace(0, 1, 9); dome = np.stack([.156 * k, .052 + .034 * (1 - k ** 2)], 1); V = c + D[None] * dome[:, 0, None, None] + ax * dome[:, 1, None, None]; add(V.reshape(-1, 3), sweep(V.shape[:2]), np.stack(np.broadcast_arrays(.75 + .23 * k[:, None] * np.cos(a)[None], .76 + .23 * k[:, None] * np.sin(a)[None]), -1).reshape(-1, 2), lambda q, c=c, ax=ax: c - ax)
    # leather strap round the head, rising towards the lenses
    t = np.linspace(-np.pi, np.pi, 129); zc = 4.86 + .085 * np.cos(t); off = np.array([(-.066, -.02), (-.062, .026), (-.030, .034), (.030, .034), (.062, .026), (.066, -.02)]); V = np.stack([np.stack([(radius(zc + a) + b) * np.sin(t), -(radius(zc + a) + b) * np.cos(t), zc + a], -1) for a, b in off]); add(V.reshape(-1, 3), sweep(V.shape[:2]), np.stack(np.broadcast_arrays((t / 2 / np.pi + .5)[None], np.linspace(.02, .22, len(off))[:, None]), -1).reshape(-1, 2), lambda q: q * [0, 0, 1])
    # bridge between the two rings
    b = np.linspace(-1, 1, 9); a = np.linspace(0, 2 * np.pi, 13); V = np.stack([np.stack([.075 * x + 0 * a, -.668 + .012 * x * x + .030 * np.cos(a), 5.00 + .034 * np.sin(a) * (1 - .25 * (1 - x * x))], -1) for x in b]); add(V.reshape(-1, 3), sweep(V.shape[:2]), np.stack(np.broadcast_arrays((.05 + .1 * a / 6.28)[None], (.595 + .012 * b[:, None])), -1).reshape(-1, 2))
    V, F, uv = np.vstack(VV), np.vstack(FF), np.vstack(UU); o = kit.mesh("Goggles", V, F, uv[F].reshape(-1, 2), "r6_goggles", ink=1.5)
    if "--no-tex" in sys.argv: return o
    N = 1024; U, W = np.meshgrid((np.arange(N) + .5) / N, 1 - (np.arange(N) + .5) / N); aa = lambda d: np.clip(.5 + d * N, 0, 1); hx = pt.srgb; L, Sd = np.tile(hx(BRASS), (N, N, 1)), np.tile(hx(BRASS_S), (N, N, 1)); bias = np.full((N, N), .5)
    def put(m, a, b): L[:] += m[..., None] * (hx(a) - L); Sd[:] += m[..., None] * (hx(b) - Sd)
    ring = (U < .5) & (W > .5); g = (U - .01) / .47
    for a0, w in ((.30, .035), (.37, .012), (.80, .025)): put(ring * aa((w - np.abs(g - a0)) * .47) * (W < .80), BRASS_L, BRASS)
    for e, w in ((.845, .004), (.625, .004), (.56, .010)): put(ring * aa(w - np.abs(W - e)), INK, INK)
    for i in range(8): d = np.hypot((g - (i + .5) / 8) * 1.3, (W - .735) * .68); put(ring * aa(.021 - d), INK, INK); put(ring * aa(.013 - d), BRASS_L, BRASS)
    put(ring * aa(W - .90), LEATHER, LEATHER_S); x, y = (U - .75) / .23, (W - .76) / .23; d = np.hypot(x, y); q = (U > .5) & (W > .5); k = lambda v: np.clip(.5 + v * .23 * N, 0, 1); put(q * 1., LENS, LENS_S); bias = np.where(q, .70, bias); put(q * k(d - .78) * k(y * .55 + x * .45 + .25 + .0), LENS_S, "#0a5054"); put(q * k(.13 - np.abs(x * .75 - y * .66 + .30)) * k(.80 - d), LENS_L, LENS); put(q * k(.035 - np.abs(x * .75 - y * .66 + .06)) * k(.80 - d), LENS_L, LENS); put(q * k(d - .955), INK, INK)
    st = W < .25; put(st * 1., LEATHER, LEATHER_S); [put(st * aa(.0035 - np.abs(W - e)) * (np.mod(U, .022) < .013), LEATHER_L, LEATHER_L) for e in (.075, .165)]; [put(st * aa(.006 - np.abs(W - e)), INK, INK) for e in (.038, .202)]
    for c in (.30, .70): m = np.maximum(np.abs(U - c) * 1.6, np.abs(W - .12) * .62); put(st * aa(.052 - m), INK, INK); put(st * aa(.045 - m), BRASS, BRASS_S); put(st * aa(.024 - m), INK, INK); put(st * aa(.018 - m), LEATHER, LEATHER_S)
    kit.save("r6_goggles_lit", L); kit.save("r6_goggles_shd", Sd); kit.save("r6_goggles_bias", bias); return o


# ------------------------------------------------------------------ rig
BONES = [("HumanoidRootPart", (0, 0, 3), None), ("Torso", (0, 0, 3), "HumanoidRootPart"), ("Head", (0, 0, 4), "Torso"), ("Left Arm", (1, 0, 3.5), "Torso"), ("Right Arm", (-1, 0, 3.5), "Torso"), ("Left Leg", (.5, 0, 2), "Torso"), ("Right Leg", (-.5, 0, 2), "Torso")]


def rig(objs):
    arm = bpy.data.armatures.new("Rig"); r = bpy.data.objects.new("Rig", arm); bpy.context.scene.collection.objects.link(r); bpy.context.view_layer.objects.active = r; bpy.ops.object.mode_set(mode="EDIT")
    for n, p, par in BONES:
        b = arm.edit_bones.new(n); b.head = p; b.tail = (p[0], p[1], p[2] + .25); b.roll = 0
        if par: b.parent = arm.edit_bones[par]
    bpy.ops.object.mode_set(mode="OBJECT")
    for o in objs: g = o.vertex_groups.new(name=dict(Hair="Head", Goggles="Head").get(o.name, o.name)); g.add(list(range(len(o.data.vertices))), 1., "REPLACE"); m = o.modifiers.new("Armature", "ARMATURE"); m.object = r; o.parent = r
    return r


if __name__ == "__main__":
    os.makedirs(os.path.join(HERE, "glb"), exist_ok=True); os.makedirs(os.path.join(HERE, "tex"), exist_ok=True); kit.reset(); O = [torso()]; log("torso"); O += [arm("Left Arm", 1), arm("Right Arm", -1)]; log("arms"); O += [leg("Left Leg", 1), leg("Right Leg", -1)]; log("legs")
    H = head(); V, F, uv, _ = H; k, first, inv = np.unique(np.round(V, 5), axis=0, return_index=True, return_inverse=True); inv = inv.ravel(); G = inv[F]; O.append(kit.mesh("Head", V[first], G, uv[F].reshape(-1, 2), "r6_face_calm", ink=1.7))
    if "--no-tex" not in sys.argv: SC = scalp(H); [face(SC, q) for q in ("calm", "effort", "roar")]
    log("head"); O += [hair(), goggles()]; log("hair, goggles"); rig(O)
    for o in O: print(f"{o.name:10s} vertices {len(o.data.vertices):6d} triangles {sum(len(p.vertices) - 2 for p in o.data.polygons):6d} keys {[k.name for k in o.data.shape_keys.key_blocks] if o.data.shape_keys else []}")
    print("triangles", sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in O)); kit.export(os.path.join(HERE, "glb", "r6.glb")); log("done")
