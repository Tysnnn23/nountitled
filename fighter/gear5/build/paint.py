"""Gear 5 skin: textures (skia).  python paint.py <out dir>   One PNG per part, colours flat and cel-shaded, ink lines drawn in."""
import sys, os
import numpy as np
import skia
from math import sin, cos, pi, tau
import geo
S = 2048
COL = dict(ink="#1b1626", skin="#f6c9a4", skin2="#dd9c7c", white="#fdfdfe", shade="#cfcfe8", fur="#ffffff", gold="#f7c63c", gold2="#c07c17", wood="#e6bd7c", wood2="#a86e38", strap="#3a2f46", inner="#8d88b4", pants="#f5f3ee", purple="#7a3cb8", purple2="#4f2387", nail="#ffe2cd")
c4 = lambda h, a=1.: skia.Color4f(*(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)), a)
H = geo.h


class Cv:
    def __init__(s, base, size=S):
        s.n = size
        s.sf = skia.Surface(size, size)
        s.c = s.sf.getCanvas()
        s.c.clear(c4(base))

    def paint(s, col, a=1., w=0, blur=0, cap=True):
        p = skia.Paint(AntiAlias=True, Color4f=c4(col, a))
        if w:
            p.setStyle(skia.Paint.kStroke_Style)
            p.setStrokeWidth(w)
            p.setStrokeJoin(skia.Paint.kRound_Join)
            p.setStrokeCap(skia.Paint.kRound_Cap)
        if blur:
            p.setMaskFilter(skia.MaskFilter.MakeBlur(skia.kNormal_BlurStyle, blur))
        return p

    def rect(s, u0, v0, u1, v1, col, a=1.):
        s.c.drawRect(skia.Rect(u0 * s.n, v0 * s.n, u1 * s.n, v1 * s.n), s.paint(col, a))

    def poly(s, P, col, a=1., w=0, closed=True, smooth=False, blur=0):
        s.c.drawPath(path(P, closed, smooth), s.paint(col, a, w, blur))

    def stroke(s, P, w, col="#1b1626", a=1., t0=.15, t1=.0, n=40):
        """tapered ink line through P: full in the middle, t0 / t1 of the width at the ends"""
        s.c.drawPath(taper(P, w, t0, t1, n), s.paint(col, a))

    def grad(s, u0, v0, u1, v1, stops, vertical=True):
        a, b = ((0, v0 * s.n), (0, v1 * s.n)) if vertical else ((u0 * s.n, 0), (u1 * s.n, 0))
        p = skia.Paint(Shader=skia.GradientShader.MakeLinear([skia.Point(*a), skia.Point(*b)], [c4(x).toColor() for _, x in stops], [t for t, _ in stops]))
        s.c.drawRect(skia.Rect(u0 * s.n, v0 * s.n, u1 * s.n, v1 * s.n), p)

    def save(s, f):
        for i, n in enumerate(list(geo.SW)):  # swatches
            s.c.drawRect(skia.Rect(i * s.n / 16, s.n * 15.05 / 16, (i + 1) * s.n / 16, s.n), s.paint(COL[n]))
        s.sf.makeImageSnapshot().save(f, skia.kPNG)


def path(P, closed=True, smooth=False):
    p = skia.Path()
    P = np.asarray(P, float)
    if smooth:
        Q = np.vstack([P[-1:], P, P[:2]]) if closed else np.vstack([2 * P[:1] - P[1:2], P, 2 * P[-1:] - P[-2:-1]])
        p.moveTo(*Q[1])
        for i in range(1, len(Q) - 2):
            p.cubicTo(*(Q[i] + (Q[i + 1] - Q[i - 1]) / 6), *(Q[i + 1] - (Q[i + 2] - Q[i]) / 6), *Q[i + 1])
    else:
        p.moveTo(*P[0])
        for q in P[1:]:
            p.lineTo(*q)
    if closed:
        p.close()
    return p


def taper(P, w, t0=.15, t1=0., n=40):
    C = geo.spline(np.c_[np.asarray(P, float), np.zeros(len(P))], n)[:, :2]
    T = geo.unit(np.gradient(C, axis=0))
    s = np.linspace(0, 1, n)
    k = np.minimum(1, np.minimum(t0 + s * 3.2, t1 + (1 - s) * 2.2)) * w / 2
    N = np.c_[-T[:, 1], T[:, 0]] * k[:, None]
    return path(np.r_[C + N, (C - N)[::-1]])


def folds(cv, u0, v0, u1, v1, seed, n, shade, line="#8f8bb6", dirn=0., top=.0):
    """cloth: leaf-shaped hard shadows that start at a seam, and a few thin lines beside them"""
    N = cv.n
    for i in range(n):
        r = lambda k: H(i * 3.1 + seed, k)
        x = (u0 + (u1 - u0) * (i + .2 + .6 * r(1)) / n) * N
        L = (v1 - v0) * N * (.28 + .55 * r(2))
        y = (v0 + top) * N if r(3) < .5 else v1 * N
        sg = 1 if y < (v0 + v1) / 2 * N else -1
        dx = (dirn + (r(4) - .5) * .9) * L * .55
        w = N * (u1 - u0) / n * (.20 + .35 * r(5))
        P = [(x - w, y), (x - w * .3 + dx * .3, y + sg * L * .4), (x + dx, y + sg * L), (x + w * .5 + dx * .35, y + sg * L * .45), (x + w, y)]
        cv.c.drawPath(path(P, True, True), cv.paint(shade, .95))
        if r(6) < .6:
            cv.stroke([(x - w * 1.1, y), (x - w * .5 + dx * .3, y + sg * L * .35), (x + dx * .9, y + sg * L * .8)], N * .0032, line, .9, .8, 0)


# ---------------------------------------------------------------- body
def torso():
    cv = Cv(COL["skin"])
    N = cv.n
    X = lambda x: (.5 + x * .40) * N
    Y = lambda y: (4 - y) / 2 * .90 * N
    L = lambda P: [(X(a), Y(b)) for a, b in P]
    sh = "#eeb18c"
    for k in (1, -1):
        cv.poly(L([(k * .05, 3.30), (k * .30, 3.17), (k * .62, 3.18), (k * .84, 3.36), (k * .90, 3.60), (k * .80, 3.42), (k * .60, 3.27), (k * .30, 3.25)]), sh, smooth=True)
        cv.poly(L([(k * 1.1, 3.1), (k * .80, 3.05), (k * .66, 2.7), (k * .70, 2.3), (k * .62, 1.9), (k * 1.1, 1.9)]), sh, smooth=True)
        cv.stroke(L([(k * .04, 3.24), (k * .30, 3.13), (k * .62, 3.15), (k * .86, 3.38)]), N * .0058, t0=.3)
        cv.stroke(L([(k * .10, 3.84), (k * .40, 3.79), (k * .74, 3.84)]), N * .0045, "#a8664c", 1, .2)
        for j, y in enumerate((2.86, 2.60)):
            cv.stroke(L([(k * .07, y), (k * .24, y - .03), (k * .40, y + .02)]), N * .0042, "#a8664c", 1, .5)
        cv.stroke(L([(k * .48, 3.05), (k * .52, 2.75), (k * .46, 2.42)]), N * .0042, "#a8664c", 1, .2)
        for j in range(3):
            cv.stroke(L([(k * (.66 + .03 * j), 2.98 - .15 * j), (k * (.78 + .02 * j), 2.93 - .15 * j)]), N * .0036, "#a8664c", 1, .6)
        cv.c.drawOval(skia.Rect.MakeXYWH(X(k * .56) - N * .012, Y(3.33) - N * .010, N * .024, N * .020), cv.paint("#d98a72"))
    cv.stroke(L([(0, 3.72), (.01, 3.45), (0, 3.22)]), N * .0042, "#a8664c", 1, .2)
    cv.stroke(L([(0, 3.12), (-.01, 2.8), (0, 2.5)]), N * .0042, "#a8664c", 1, .2)
    # the X scar over the chest: two burnt strokes with ragged edges
    for (a, b), sd in ((((-.58, 3.74), (.56, 2.78)), 1), (((.58, 3.72), (-.56, 2.80)), 2)):
        a, b = np.array(a), np.array(b)
        d = b - a
        n = np.array([-d[1], d[0]]) / np.hypot(*d)
        for wd, col, jg in ((.090, "#b4584a", .007), (.074, "#d98572", .007)):
            s = np.linspace(0, 1, 23)
            w = wd * (.25 + .75 * np.sin(np.clip(s * .98 + .01, 0, 1) * pi) ** .6)
            e = lambda q: (np.array([H(i, sd, q) for i in range(23)]) - .5) * 2 * jg
            P = np.r_[a + d * s[:, None] + n * (w + e(1))[:, None], (a + d * s[:, None] - n * (w + e(2))[:, None])[::-1]]
            cv.poly(L(P), col, smooth=True)
        for i in range(2, 13):  # puckered skin across the scar
            q, m = a + d * (i + .35 * H(i, sd)) / 14, .050 * (.7 + .5 * H(i, sd, 9))
            cv.stroke(L([q + n * m, q + d * .012, q - n * m * .6]), N * .0042, "#b4584a", 1, .2, .1)
    return cv


def arm(k):
    cv = Cv(COL["skin"])
    N = cv.n
    # forearm and fist: u 0..1 from the back by -x, front, +x; v 0 .. .42 for y 2.95 .. 2.0 (and the cap under it)
    V = lambda y: (2.95 - y) / (.95 + .12) * .42
    for c in (.0, .25, .5, .75, 1.):
        cv.poly([((c - .055) * N, 0), ((c - .03) * N, .18 * N), ((c - .05) * N, V(2.45) * N), ((c - .03) * N, .42 * N), ((c + .02) * N, .42 * N), ((c + .0) * N, V(2.5) * N), ((c + .02) * N, .15 * N), ((c + .0) * N, 0)], "#eeb18c", .9, smooth=True)
    for j in range(5):  # four fingers on the front and the outside
        for c in ((.5, .75) if k > 0 else (.25, .5)):
            x = (c - .09 + .18 * j / 4) * N
            cv.stroke([(x, V(2.36) * N), (x + N * .003, V(2.2) * N), (x, .43 * N)], N * .0055, t0=.4, t1=.9)
    for c in ((.5, .75) if k > 0 else (.25, .5)):
        for j in range(4):
            x = (c - .09 + .18 * (j + .5) / 4) * N
            cv.stroke([(x - N * .016, V(2.345) * N), (x, V(2.38) * N), (x + N * .016, V(2.345) * N)], N * .004, "#a8664c")
    cv.rect(0, .43, 1, .815, COL["white"])
    folds(cv, 0, .44, 1, .80, 3 + k, 13, COL["shade"], dirn=.3)
    cv.rect(0, .445, 1, .47, COL["shade"])
    fur(cv)
    return cv


def fur(cv):
    N = cv.n
    cv.rect(0, .82, .25, .935, "#ffffff")
    cv.poly([(-.01 * N, .905 * N), (.06 * N, .893 * N), (.125 * N, .902 * N), (.19 * N, .893 * N), (.26 * N, .905 * N), (.26 * N, .936 * N), (-.01 * N, .936 * N)], "#d3d4ee", smooth=True)
    for x, y in ((.07, .868), (.15, .880), (.20, .862)):
        cv.stroke([((x - .016) * N, y * N), (x * N, (y + .009) * N), ((x + .016) * N, (y + .001) * N)], N * .0032, "#a9a8cf", 1, .2, .2)


def leg(k):
    cv = Cv(COL["skin"])
    N = cv.n
    for c in (.0, .25, .5, .75, 1.):
        cv.poly([((c - .05) * N, 0), ((c - .03) * N, .2 * N), ((c - .05) * N, .42 * N), ((c + .01) * N, .42 * N), ((c - .005) * N, .2 * N), ((c + .01) * N, 0)], "#eeb18c", .9, smooth=True)
    cv.rect(0, .43, 1, .815, COL["pants"])
    folds(cv, 0, .44, 1, .80, 9 + k, 12, "#d3cfe2", dirn=-.2)
    cv.rect(0, .445, 1, .475, "#d3cfe2")
    fur(cv)
    return cv


def jacket():
    cv = Cv(COL["white"])
    N = cv.n
    folds(cv, .02, .0, .98, .74, 21, 20, "#d2d3ea", dirn=.1)
    for k in (1, -1):  # light shadow along the opening, hem and the seam lines
        x = (.5 + k * .49) * N
        cv.stroke([(x - k * N * .030, .02 * N), (x - k * N * .032, .38 * N), (x - k * N * .030, .73 * N)], N * .0036, "#8f8bb6", 1, .9, .9)
        for v in (.145, .265, .385, .505):  # button holes
            if k > 0:
                cv.stroke([(x - N * .020, v * N), (x - N * .010, v * N), (x - N * .002, v * N)], N * .006, "#5f5a86", 1, .7, .7)
    cv.rect(0, .712, 1, .722, "#8f8bb6")
    cv.rect(0, .745, 1, .803, "#b4b2d6")
    cv.rect(0, .875, 1, .94, "#ffffff")
    cv.rect(0, .922, 1, .94, "#c9c9e4")
    x, y = .94 * N, .84 * N
    cv.c.save()
    cv.c.translate(x, y)
    cv.c.scale(1, .66)
    for r, col, dx in ((.054, COL["gold2"], 0), (.047, COL["gold"], -.002), (.030, COL["gold2"], 0), (.027, "#ffe07a", -.002)):
        cv.c.drawCircle(dx * N, dx * N, r * N, cv.paint(col))
    cv.c.drawOval(skia.Rect.MakeXYWH(-.030 * N, -.036 * N, .022 * N, .012 * N), cv.paint("#fffbe6"))
    cv.c.restore()
    return cv


def sash():
    cv = Cv(COL["purple"])
    N = cv.n
    for i in range(9):  # wound cloth
        v = .012 + .032 * i
        P = [(-.02 * N + j * N / 12, (v + .006 * sin(j * 1.3 + i * 2)) * N) for j in range(14)]
        cv.poly(P + [(q[0], q[1] + N * (.008 + .006 * H(i, 1))) for q in P[::-1]], COL["purple2"], smooth=True)
        cv.stroke([(.1 * N + .2 * N * H(i, 2), (v + .022) * N), (.35 * N + .2 * N * H(i, 2), (v + .024) * N), (.6 * N + .3 * N * H(i, 2), (v + .020) * N)], N * .005, "#a86be0")
    for i in range(10):
        x = (.05 + .05 * i) * N
        cv.stroke([(x, .33 * N), (x + N * .01, .39 * N), (x - N * .005, .46 * N)], N * .008, COL["purple2"], 1, .6, .2)
    for u0, u1, n, sd in ((.0, .5, 7, 4), (.52, .98, 6, 8)):
        for i in range(n):
            x = (u0 + (u1 - u0) * (i + .5) / n) * N
            j = lambda q: (H(i, q, sd) - .5) * .02 * N
            cv.poly([(x - .012 * N, .49 * N), (x + j(1), .62 * N), (x - .006 * N + j(2), .80 * N), (x + j(3), .935 * N), (x + .014 * N + j(3), .935 * N), (x + .010 * N + j(2), .76 * N), (x + .014 * N, .49 * N)], COL["purple2"], .95, smooth=True)
            cv.stroke([(x + .020 * N, .52 * N), (x + .022 * N + j(2), .68 * N), (x + .020 * N, .84 * N)], N * .006, "#a86be0")
    return cv


def hat():
    st, dk, lt = "#f2c85c", "#b67c26", "#ffe596"
    cv = Cv(st)
    N = cv.n
    Z = np.linspace(0, .90, 46)
    for i, v in enumerate(Z):  # braided rings
        cv.rect(0, v, 1, v + .0035, dk, .9)
        n = 90
        for j in range(n):
            x = (j + .5 * (i % 2)) / n * N
            cv.c.drawLine(x, (v + .004) * N, x + N / n * .55, (v + .0185) * N, cv.paint(dk if H(i, j) < .6 else lt, .75, N * .0022))
    cv.rect(0, .215, 1, .325, "#c9232c")  # the red band
    cv.rect(0, .215, 1, .232, "#7d1020")
    cv.rect(0, .300, 1, .325, "#8e1524")
    cv.rect(0, .325, 1, .334, COL["ink"])
    cv.rect(0, .485, 1, .505, dk)
    cv.rect(0, .56, 1, .90, "#7a4a1a", .28)
    return cv


def cloud():
    """four balls side by side: white, lavender belly with a hard edge, one or two drawn curls"""
    cv = Cv("#ffffff")
    N = cv.n
    for s in range(4):
        u = s * .25
        P = [(u - .01, .66), (u + .05, .60 + .05 * H(s, 1)), (u + .11, .67), (u + .17, .60 + .06 * H(s, 2)), (u + .26, .66), (u + .26, .95), (u - .01, .95)]
        cv.c.save()
        cv.c.clipRect(skia.Rect(u * N, 0, (u + .25) * N, .935 * N))
        cv.poly([(a * N, b * N) for a, b in P], "#dcdef4", smooth=True)
        cv.poly([(a * N, (b + .13) * N) for a, b in P], "#c5c8e8", smooth=True)
        for j in range(2):
            x, y, r = (u + .07 + .11 * j + .02 * H(s, j)) * N, (.30 + .22 * H(s, j, 3)) * N, (.026 + .012 * H(s, j, 4)) * N
            k = 1 if (s + j) % 2 else -1
            q = np.linspace(.3, 5.2, 18)
            cv.stroke([(x + k * r * (1 - a / 7) * cos(a), y + r * 1.9 * (1 - a / 7) * sin(a)) for a in q], N * .0046, "#8d8bbb", 1, .1, .2)
        cv.c.restore()
    return cv


def hair():
    cv = Cv("#ffffff")
    N = cv.n
    for s in range(4):
        u0 = s * .25
        for v0, u_, w in ((.10, .05, .040), (.30, .16, .045), (.52, .09, .055), (.05, .20, .030)):  # long hard shadows that follow the lock
            j = (H(s, v0) - .5) * .03
            P = [(u0 + u_ + j, v0), (u0 + u_ + w + j, v0 + .16), (u0 + u_ + w * .6, v0 + .34), (u0 + u_ + w * .1, v0 + .42), (u0 + u_ - w * .1 + j, v0 + .2)]
            cv.poly([(a * N, min(b, .92) * N) for a, b in P], "#d9dbf3", smooth=True)
        for i in range(3):
            x = u0 + .04 + .08 * i + .02 * H(s, i)
            cv.stroke([(x * N, (.06 + .1 * H(i, s, 2)) * N), ((x + .01) * N, .35 * N), ((x - .004) * N, (.55 + .3 * H(i, s, 4)) * N)], N * .0036, "#9d9cc9", 1, .4, 0)
        cv.grad(u0, .80, u0 + .25, .93, [(0, "#ffffff"), (1, "#ffffff")]) if 0 else None
    return cv


# ---------------------------------------------------------------- the face. x, y in studs from the centre of the head, y up
def face(kind="sourire"):
    cv = Cv(COL["skin"])
    N = cv.n
    X = lambda x: (.5 + x / 1.2 * .92) * N
    Y = lambda y: (.46 - y / 1.2 * .90) * N
    L = lambda P: [(X(a), Y(b)) for a, b in P]
    w_ = N * .92 / 1.2
    sh, INK = "#eeb18c", COL["ink"]
    laugh = kind == "rire"
    # shadow under the hair, sides and jaw
    cv.poly(L([(-.7, .7), (.7, .7), (.7, .34), (.52, .27), (.40, .36), (.27, .29), (.14, .40), (0, .31), (-.14, .40), (-.27, .29), (-.40, .36), (-.52, .27), (-.7, .34)]), sh)
    for k in (1, -1):
        cv.poly(L([(k * .7, .3), (k * .52, .2), (k * .53, -.15), (k * .42, -.45), (k * .2, -.62), (k * .7, -.7)]), sh, smooth=True)
    for k in (1, -1):
        M = lambda P: L([(k * a, b) for a, b in P])
        ex, ey, ew, eh = .225, .085, .165, .150 if not laugh else .165
        if kind == "choc":
            ew, eh = .185, .205
        eye = [(ex + ew * cos(a) * (1.0), ey + eh * (sin(a) if sin(a) > 0 else sin(a) * .82) + .012 * cos(a)) for a in np.linspace(0, tau, 40)[:-1]]
        p = path(M(eye))
        cv.c.drawPath(p, cv.paint("#ffffff"))
        cv.c.save()
        cv.c.clipPath(p, skia.ClipOp.kIntersect, True)
        cv.poly(M([(ex - .3, ey + .3), (ex + .3, ey + .3), (ex + .3, ey + .095), (ex + .05, ey + .075), (ex - .3, ey + .085)]), "#cfd0ea")
        # rings: glowing red iris, pale ring, dark centre
        ix, iy, r = ex - .020, ey - .005, .098 if kind != "choc" else .060
        for q, col in ((1.32, "#ffc2c4"), (1.12, INK), (1.0, "#e3202f"), (.78, "#ff6a5e"), (.60, "#b50f24"), (.44, "#ffe9dc"), (.27, "#8c0a1e")):
            cv.c.drawCircle(X(k * ix), Y(iy), r * q * w_, cv.paint(col, .75 if q > 1.2 else 1))
        cv.c.drawCircle(X(k * ix - .032), Y(iy + .036), r * .20 * w_, cv.paint("#ffffff"))
        cv.c.restore()
        # lids: heavy upper lash with a flick, thin lower line
        up = [(ex + ew * cos(a) * 1.02, ey + eh * sin(a) + .012 * cos(a)) for a in np.linspace(pi * 1.02, -.02, 12)]
        cv.stroke(M(up), N * .030, t0=.35, t1=.5)
        cv.stroke(M([(ex + ew * .96, ey + .03), (ex + ew * 1.16, ey + .055), (ex + ew * 1.36, ey + .11)]), N * .018, t0=.9)
        cv.stroke(M([(ex + ew * cos(a), ey + eh * sin(a) * .84) for a in np.linspace(-pi * .93, -.12, 12)]), N * .010, t0=.1, t1=.1)
        # swirled white brow, high and happy
        by = ey + eh + .072
        B = [(ex - .165, by - .040), (ex - .06, by + .030), (ex + .07, by + .045), (ex + .185, by + .000), (ex + .245, by - .060), (ex + .300, by - .045), (ex + .300, by + .010), (ex + .258, by + .016), (ex + .252, by - .014)]
        C = geo.spline(np.c_[np.array(B), np.zeros(len(B))], 70)[:, :2]
        t = np.linspace(0, 1, 70)
        wd = .058 * np.minimum(1, .25 + t * 4) * (1 - .72 * t ** 1.2)
        T = geo.unit(np.gradient(C, axis=0))
        Q = np.c_[-T[:, 1], T[:, 0]]
        for e, col in ((.0125, INK), (0, "#ffffff")):
            cv.poly(M(np.r_[C + Q * (wd + e)[:, None], (C - Q * (wd + e)[:, None])[::-1]]), col)
        cv.stroke(M(np.c_[C[8:44, 0], C[8:44, 1] - wd[8:44] * .45][::7]), N * .007, "#8f8dc0")
        # cheek lines
        cv.stroke(M([(.455, -.015), (.50, -.10), (.485, -.20)]), N * .008, t0=.2)
    # small scar with two stitches under the left eye
    cv.stroke(L([(.155, -.092), (.235, -.108), (.32, -.088)]), N * .011, "#7c2d24", 1, .5, .5)
    for x in (.205, .268):
        cv.stroke(L([(x, -.072), (x + .004, -.128)]), N * .010, "#7c2d24", 1, .6, .6)
    cv.stroke(L([(-.022, -.050), (.012, -.072), (.030, -.056)]), N * .010, t0=.3)
    if kind == "choc":
        m = path(L([(-.15, -.20), (0, -.165), (.15, -.20), (.17, -.33), (.10, -.45), (0, -.475), (-.10, -.45), (-.17, -.33)]), True, True)
    elif laugh:
        m = path(L([(-.475, -.055), (-.33, -.115), (-.15, -.150), (0, -.158), (.15, -.150), (.33, -.115), (.475, -.055), (.470, -.20), (.39, -.385), (.23, -.520), (0, -.560), (-.23, -.520), (-.39, -.385), (-.470, -.20)]), True, True)
    else:
        m = path(L([(-.475, -.045), (-.33, -.125), (-.15, -.168), (0, -.178), (.15, -.168), (.33, -.125), (.475, -.045), (.455, -.20), (.36, -.345), (.20, -.425), (0, -.448), (-.20, -.425), (-.36, -.345), (-.455, -.20)]), True, True)
    cv.c.drawPath(m, cv.paint("#ffffff" if kind == "sourire" else "#4b0f1e"))
    cv.c.save()
    cv.c.clipPath(m, skia.ClipOp.kIntersect, True)
    top = lambda x: -.168 + .50 * x * x
    if kind == "sourire":
        mid = [(x, -.300 + .78 * x * x) for x in np.linspace(-.5, .5, 21)]
        cv.poly(L(mid + [(.5, -.6), (-.5, -.6)]), "#e9e9f6")
        cv.stroke(L(mid[::4]), N * .009, "#4a4460", 1, .8, .8)
        for i in range(-7, 8):
            x = i * .062
            cv.stroke(L([(x, .02), (x * .965, -.16), (x * .84, -.46)]), N * .0055, "#6c6788", 1, .8, .8)
        cv.poly(L([(x, top(x) + .03) for x in np.linspace(-.5, .5, 15)] + [(x, top(x) - .022) for x in np.linspace(.5, -.5, 15)]), "#cfd0ea")
    else:
        b = .0 if laugh else -.06
        cv.poly(L([(-.30, -.60), (-.24, -.40 + b), (-.08, -.355 + b), (0, -.375 + b), (.08, -.355 + b), (.24, -.40 + b), (.30, -.60)]), "#e85a6c", smooth=True)
        cv.stroke(L([(0, -.385 + b), (.004, -.44 + b), (0, -.52 + b)]), N * .009, "#9a1f36", 1, .8)
        if laugh:
            T = [(x, top(x) + .06) for x in np.linspace(-.5, .5, 15)] + [(x, top(x) - .088 - .0 * x) for x in np.linspace(.5, -.5, 15)]
            cv.poly(L(T), "#ffffff")
            cv.stroke(L([(x, top(x) - .088) for x in np.linspace(-.47, .47, 7)]), N * .010, t0=.8, t1=.8)
            for i in range(-6, 7):
                x = i * .070
                cv.stroke(L([(x, top(x) + .05), (x * .98, top(x) - .084)]), N * .0055, "#6c6788", 1, .8, .8)
            cv.poly(L([(-.30, -.60), (-.20, -.500), (0, -.520), (.20, -.500), (.30, -.60)]), "#ffffff", smooth=True)
            cv.stroke(L([(-.24, -.52), (-.12, -.503), (0, -.512), (.12, -.503), (.24, -.52)]), N * .007, t0=.5, t1=.5)
    cv.c.restore()
    cv.c.drawPath(m, cv.paint(INK, 1, N * .0155))
    for k in (1, -1):
        if kind != "choc":
            cv.stroke(L([(k * .455, .005), (k * .505, -.035), (k * .515, -.085)]), N * .012, t0=.3)
    if kind != "choc":
        y = -.50 if not laugh else -.597
        if not laugh:
            cv.stroke(L([(-.07, y), (0, y - .012), (.07, y)]), N * .008, t0=.2, t1=.1)
    return cv


ALL = dict(Torse=torso, BrasG=lambda: arm(1), BrasD=lambda: arm(-1), JambeG=lambda: leg(1), JambeD=lambda: leg(-1), Veste=jacket, Echarpe=sash, Chapeau=hat, Nuage=cloud, Cheveux=hair, Tete=face, Tete_Rire=lambda: face("rire"), Tete_Choc=lambda: face("choc"))
if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    for n in sys.argv[2:] or ALL:
        ALL[n]().save(f"{out}/{n}.png")
