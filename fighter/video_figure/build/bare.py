"""Skin before the coating: the same five light parts, same unwrapping, drawn in the colours of the trunk.  python bare.py <out> [torso armR armL legR legL]   (after rig_video.py <out> part..)"""
import sys
from paint import *
import body
from rig import BARE, PARTS
SIZE = 1024; NAVY = (17, 35, 112)


def texels(p, size): d = np.load(f"{CACHE}/light_{p}.npz"); V, F = d["V"].astype(float), d["F"]; uv = d["uv"].reshape(-1, 3, 2).astype(float); return Canvas(V, np.column_stack([F, F[:, 2]]), np.concatenate([uv, uv[:, 2:]], 1).reshape(-1, 2), V, size)
def light_canvas(p):
    """every texel of the light mesh, with the smooth normal and the hollows of the full mesh"""
    from scipy.spatial import cKDTree
    c = texels(p, SIZE * 2)
    V, G, _, _ = load(p); N = normals(V, G); M = neighbours(G, len(V)); h = ((M @ V - V) * N).sum(1)
    e = np.linalg.norm(V[G[:, 0]] - V[G[:, 1]], axis=1).mean(); h = h / e ** 2
    for _ in range(3): h = M @ h
    r, i = cKDTree(V).query(c.P, 6, workers=4); w = np.clip((N[i] * c.N[:, None]).sum(2), .02, 1) ** 2 / (r + .02) ** 2; w /= w.sum(1)[:, None]; c.N = unit((N[i] * w[..., None]).sum(1)); c.h = (h[i] * w).sum(1); return c                                     # h > 0: hollow
def done(c, p, out):
    f = f"{out}/textures/{BARE[p]}.png"; c.save(f); Image.open(f).resize((SIZE, SIZE), Image.BOX).save(f, optimize=True); print("bare", p, flush=True)
def skin(c, light, wob, edge=-.30): c.fill(SKIN); c.mix(MID, 1 - toon(c.N @ light + wob, edge, .02))
def hollows(c, w=1., mid=5., ink=11.): c.mix(MID, toon(c.h, mid, .8) * w); c.mix(INK, toon(c.h, ink, .8) * w)
def bulges(c, specs, light, w=1.):
    """under every muscle: a brown crescent and a pen line that follow its lower edge"""
    for a, b, r, _ in specs:
        r = np.mean(r); L = np.linalg.norm(b - a); m = muscle(a, b, r, r, over=1. + r / L); g = m(c.P); edge = toon(.96 - (grad(m, c.P) * c.N).sum(1), .0, .05); t = np.clip((c.P - a) @ (b - a) / L ** 2, -.2, 1.2); o = unit(c.P - a - t[:, None] * (b - a)) @ light; end = toon(.46 - np.abs(t - .5), -.12, .15)
        c.mix(MID, toon(g, -.005, .012) * toon(-g, -.13 - .05 * o, .012) * toon(-o, .05 + .35 * np.abs(t - .5), .10) * w); c.mix(INK, toon(-np.abs(g - .004), -.013, .008) * toon(-o, .22 + .6 * np.abs(t - .5), .08) * w * end * edge)
def hatch(f, axis, rng, groups, w=.028, size=(.10, .18), t01=(.1, .85), twist=.10):
    """small groups of parallel pen strokes"""
    C = curve(np.asarray(axis, float), 60); T, N, B = frames(C, (.2, 1, .1)); L = []
    for g in range(groups):
        a = 2 * np.pi * (g * .618034 + .15) + rng.uniform(-.3, .3); t = rng.uniform(*t01); n = rng.integers(2, 5); ln = rng.uniform(*size)
        for j in range(n):
            k = np.clip(np.linspace(t + j * .012, t + j * .012 + ln * (1 - .18 * j), 5), 0, 1); ang = a + j * .10 + np.linspace(0, 1, 5) * twist * np.sign(np.sin(7 * g + 1)); i = (k * 59).astype(int); L.append((cast(f, C[i], N[i] * np.cos(ang)[:, None] + B[i] * np.sin(ang)[:, None], 2.6, 110), w * rng.uniform(.8, 1.2), INK))
    return L


def fist_skin(left):
    """the same fist as in paint.py: four fingers with swollen segments and the thumb, in skin"""
    p = Plate((-1.6, -1.6, 1.6, 1.6), 620, SKIN, flip=True, clear=True); B = body.bulbs(left); pen = lambda q, w=.034, tip=(.15, .15): p.line(q, w, INK, tip); low = lambda q, w=.10: p.line(q, w, MID)
    if left: low([(-.72, .98), (-.94, .62), (-.97, .20)], .13); low([(.90, -.98), (.45, -1.13), (.0, -1.14)], .10); pen([(-.66, .55), (-.72, .25), (-.64, .0)]); pen([(-.80, .80), (-.88, .55)], .026)
    else: low([(-.72, .44), (-.55, .22), (-.44, .02), (-.42, -.16)], .12); low([(-1.20, .05), (-1.13, -.25), (-1.10, -.55)], .10); low([(-.72, -.97), (-.40, -1.06), (.10, -1.03), (.45, -.92)], .10); pen([(-.66, .46), (-.49, .22), (-.38, .02), (-.38, -.16)]); pen([(-.98, .46), (-.93, .26), (-.95, .06)], .028); pen([(-1.04, .40), (-1.0, .25)], .024)
    for i in range(4):
        row = B[3 * i:3 * i + 3]; x0 = row[0][2][0] - row[0][3][0]; x1 = row[2][2][0] + row[2][3][0]; yc = row[1][2][1]; h = row[2][3][1]
        p.poly([(x0, yc - h * .7), (x0 - .03, yc + h * .5), (x0 + .1, yc + h * .95), (x1 - .2, yc + h), (x1, yc + h * .6), (x1 + .01, yc - h * .3), (x1 - .12, yc - h), (x0 + .15, yc - h * .95)], SKIN)
        for j, (_, _, c, r) in enumerate(row):                                             # each segment: shade underneath, crease at its start
            x, rx, ry = c[0], r[0], r[1]; a = np.radians(np.linspace(200, 340, 24)); lo = np.stack([x + rx * .97 * np.cos(a), yc + ry * 1.02 * np.sin(a)], 1); up = np.stack([x + rx * .86 * np.cos(a), yc + ry * (-.10 + .36 * np.sin(a))], 1)[::-1]; p.poly(np.concatenate([lo, up]), MID, 0)
            e = x - rx * .98; pen([(e + .07, yc + ry * 1.0), (e - .005, yc + ry * .45), (e + .01, yc - ry * .2), (e + .09, yc - ry * 1.02)], .040, (.3, .1))
        _, _, c, r = row[2]; a = np.radians(np.linspace(88, -78, 30)); pen([(c[0] + r[0] * 1.02 * np.cos(t), yc + r[1] * 1.02 * np.sin(t)) for t in a], .045, (.4, .4)); pen([(x0 - .06, yc - h * .98), (x0 + .25, yc - h * 1.05), (x1 - .35, yc - h * 1.06), (x1 - .05, yc - h * .84)], .050, (.2, .5)); pen([(x1 - .36, yc + h * .30), (x1 - .24, yc + h * .44)], .022); pen([(x1 - .30, yc + h * .20), (x1 - .18, yc + h * .34)], .022)
    if left:
        for (u0, u1) in ((1.05, .56), (.56, -.03), (-.03, -.62), (-.62, -1.05)): pen([(-.30, u0), (-.52, u0 * .7 + u1 * .3), (-.54, u0 * .3 + u1 * .7), (-.34, u1)], .042, (.4, .4))
        p.oval((-.80, -.60), (.36, .42), SKIN); low([(-.50, -.86), (-.72, -.98), (-1.0, -.92), (-1.16, -.68)], .13); pen([(-.42, -.66), (-.44, -.34), (-.70, -.08), (-1.02, -.16), (-1.24, -.46), (-1.22, -.86)], .050, (.3, .1)); pen([(-.50, -.80), (-.66, -.90), (-.86, -.80), (-.90, -.56)], .036); p.poly([(-.82, -.40), (-.62, -.30), (-.50, -.44), (-.56, -.62), (-.74, -.64)], (250, 216, 190)); pen([(-.82, -.40), (-.62, -.30), (-.50, -.44), (-.56, -.62)], .022); return p
    low([(-.96, -.44), (-.78, -.50), (-.58, -.50), (-.46, -.44)], .09); pen([(-1.00, -.36), (-.84, -.23), (-.60, -.20), (-.40, -.32)], .042); [pen(q, .030) for q in ([(-.66, -.50), (-.70, -.64), (-.78, -.78)], [(-.58, -.50), (-.58, -.66), (-.54, -.82)])]
    p.poly([(-.40, -.30), (-.28, -.19), (-.13, -.20), (-.07, -.33), (-.09, -.60), (-.16, -.86), (-.30, -.92), (-.40, -.78), (-.42, -.5)], SKIN); low([(-.37, -.46), (-.36, -.66), (-.30, -.84)], .09); pen([(-.43, -.72), (-.415, -.45), (-.39, -.27), (-.28, -.175), (-.14, -.18), (-.055, -.32), (-.055, -.58), (-.12, -.84), (-.28, -1.02), (-.50, -1.13)], .045, (.4, .1)); p.poly([(-.27, -.25), (-.17, -.26), (-.12, -.40), (-.17, -.52), (-.26, -.44)], (250, 216, 190)); pen([(-.27, -.25), (-.28, -.42), (-.17, -.53), (-.11, -.42)], .020); return p


def arm(p, out):
    c = light_canvas(p); right = p == "armR"; a = body.arm_right() if right else body.arm_left(); q = a.local(c.P); hand = toon(q[:, 2], .30, .25) * toon(1.5 - np.hypot(q[:, 0], q[:, 1]), .05, .05); hand = hand * toon(c.N @ a.R[2], .18, .20); rng = np.random.default_rng(4 if right else 9)
    axes = [[a.pts[1], a.pts[2], a.pts[3], a.C]] if right else [[a.pts[1], a.pts[3], a.pts[5]], [a.pts[5], a.pts[6], a.pts[7], a.C]]; ax = axes[0]; d = unit(A(*ax[-1]) - A(*ax[0])); t = (c.P - ax[0]) @ d; X = unit(np.cross(d, A(0, .2, 1))); th = np.arctan2((c.P - ax[0]) @ np.cross(X, d), (c.P - ax[0]) @ X); S = []
    LT = unit(A(-.10, -.50, .86)) if right else unit(A(-.42, -.58, .70)); skin(c, LT, spikes_noise(t, th, 2.0, .24)); near = toon(1.75 - np.linalg.norm(q, axis=1), .0, .3); hollows(c, 1 - hand, 5. + 4 * near, 11. + 14 * near); bulges(c, [m for m in a.spec if m[1] is not None], LT, 1 - hand)
    if right: S += limb_strokes(a.f, ax, rng, 20, .17, (MID,), (.14, .28), .35, (.05, .86)); S += hatch(a.f, ax, rng, 12)
    else:
        up, fore, _ = body.arm_left_parts()
        for f, x, n in ((up, axes[0], 14), (fore.f, axes[1], 14)): S += limb_strokes(f, x, rng, n, .15, (MID,), (.18, .32), .35, (.05, .9)) + hatch(f, x, rng, 6)
    m = c.c.copy(); c.strokes(S); w = hand[:, None]; c.c = c.c * (1 - w) + m * w; c.c = np.where((hand > .5)[:, None] & (c.N @ a.R[2] > .2)[:, None], np.array(SKIN, np.float32), c.c); c.over(fist_skin(a.m), q[:, :2], hand); done(c, p, out)
def leg(p, out):
    c = light_canvas(p); a = body.leg_right() if p == "legR" else body.leg_left(); d = unit(a.N - a.K); t = (c.P - a.K) @ d; X = unit(np.cross(d, A(0, 1, 0))); r = c.P - a.K - t[:, None] * d; th = np.arctan2(r @ np.cross(X, d), r @ X); foot = (c.P - a.N) @ a.R.T; L = np.linalg.norm(a.T - a.N); rng = np.random.default_rng(3)
    skin(c, unit(A(-.25, -.80, .55)), spikes_noise(t * 2, th, 1.6, .22)); hollows(c, 1., 9., 22.); c.strokes(limb_strokes(a, [a.K, a.N], rng, 7, .07, (MID,), (.25, .45), .25, (.1, .95)) + hatch(a, [a.K, a.N], rng, 4, .016, (.10, .18)) + hatch(a, [a.N, a.N * .3 + a.T * .7], rng, 2, .014, (.15, .25), (.3, .8)), step=.004)
    toes = toon(foot[:, 1], L * .76, .05); top = toon(foot[:, 2], -.16, .03)
    for m in (.103, .0, -.088, -.168): c.mix(MID, toes * toon(-np.abs(foot[:, 0] * a.sx - m), -.022, .006)); c.mix(INK, toes * toon(-np.abs(foot[:, 0] * a.sx - m), -.009, .006))
    for (x, l, w) in ((.155, 1.0, .050), (.045, .985, .034), (-.045, .95, .032), (-.125, .90, .030), (-.20, .84, .028)):
        g = np.hypot((foot[:, 0] * a.sx - x * 1.05) / w, (foot[:, 1] - L * l + w * 1.1) / (w * 1.15)); up = toon(c.N @ a.R[2], .25, .05); c.mix(INK, toon(-g, -1.28, .25) * up); c.mix((250, 216, 190), toon(-g, -1., .2) * up)          # nails
    done(c, p, out)
def torso_bare(out):
    c = light_canvas("torso"); px = project(c.P); f = (unit(CAM - c.P) * c.N).sum(1); q = torso_inv(c.P); front = toon(f + .9 * (-q[:, 1] - .1).clip(-.3, .3), .05, .05); c.fill(SKIN); c.mix(MID, 1 - toon(c.N @ SUN, -.28, .02)); c.over(back_plate(False), q[:, [0, 2]]); c.over(torso_plate("scar"), px, front); c.over(chest(), q[:, [0, 2]], toon(c.N @ A(0, -.6, .8), .12, .1) * toon(-q[:, 1], -.35, .05) * (c.c[:, 2] < .88 * c.c[:, 1])); waist(c, q); done(c, "torso", out)
    f = f"{out}/textures/{PARTS['torso'][0]}.png"; im = np.asarray(Image.open(f).convert("RGB")); c = texels("torso", len(im)); c.c = im[c.m].astype(np.float32); waist(c, torso_inv(c.P)); c.save(f)          # same waistband on the marked trunk
def chest():
    """what the markings used to cover: collar bones, top of the chest, shoulders; drawn in upright torso space"""
    p = Plate((-2.6, -1., 2.6, 5.8), 300, flip=True, clear=True)
    for s in (-1, 1):
        for q in ([(.16, 3.66), (.50, 3.60), (.95, 3.66), (1.45, 3.84), (.95, 3.54), (.45, 3.47)], [(1.62, 3.52), (1.70, 3.20), (1.60, 2.86), (1.46, 2.72), (1.52, 3.10)], [(.55, 4.22), (.95, 4.06), (1.45, 4.04), (.98, 3.96), (.62, 4.06)]): p.poly([(s * x, z) for x, z in q], MID)
        p.lines([[(s * x, z) for x, z in q] for q in ([(.10, 3.60), (.30, 3.67), (.62, 3.69), (1.05, 3.78), (1.50, 3.95)], [(.22, 3.50), (.52, 3.48), (.86, 3.54)], [(1.66, 3.60), (1.73, 3.25), (1.62, 2.88)])], .030); p.lines([[(s * (1.02 + .11 * i), 3.36 - .03 * i), (s * (1.10 + .11 * i), 3.16 - .03 * i)] for i in range(3)], .022)
    return p
def waist(c, q): c.mix(NAVY, toon(-q[:, 2], .03, .02))                                     # under the sash the trunk is the waistband of the shorts
if __name__ == "__main__":
    out = sys.argv[1]
    for p in sys.argv[2:] or BARE: torso_bare(out) if p == "torso" else leg(p, out) if p[0] == "l" else arm(p, out)
