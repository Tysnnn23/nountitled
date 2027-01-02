"""Textures of the character (skia):  python paint.py <out dir> [names]     The hair texture comes from cheveux.py."""
import sys
import numpy as np
import skia
from math import sin, cos, pi, tau
import geo
S = 2048
COL = dict(skin="#efb592", skin2="#c77a62", white="#f6f4fc", inner="#b7b1d6", gold="#f2bd3e", gold2="#a5651a", straw="#d3ac66", sole="#8a6434", brown="#4a2f26", black="#17131d", purple="#7b3db4", purple2="#4a1f7e", fur="#fbfaff")
WH, W1, W2, W3 = COL["white"], "#d9d5ee", "#b5aed6", "#6f679a"  # white cloth: light, soft shade, deep shade, drawn line
c4 = lambda h, a=1.: skia.Color4f(*(int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)), a)
H = geo.h
INK = "#35182c"


def spline(P, n):
    P = np.asarray(P, float)
    Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    t = np.linspace(0, len(P) - 1 - 1e-9, n)
    i = t.astype(int)
    f = (t - i)[:, None]
    a, b, c, d = Q[i], Q[i + 1], Q[i + 2], Q[i + 3]
    return .5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - a - 3 * c + d) * f ** 3)


def path(P, closed=True, smooth=False):
    p, P = skia.Path(), np.asarray(P, float)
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


class Cv:
    """canvas with its own axes: m maps studs to pixels"""

    def __init__(s, base, m, k):
        s.sf = skia.Surface(S, S)
        s.c, s.m, s.k = s.sf.getCanvas(), m, k  # k = pixels per stud
        s.c.clear(c4(base))

    def P(s, P):
        return np.array([s.m(x, y) for x, y in P])

    def ink(s, col, a=1., w=0, blur=0):
        p = skia.Paint(AntiAlias=True, Color4f=c4(col, a))
        if w:
            p.setStyle(skia.Paint.kStroke_Style)
            p.setStrokeWidth(w * s.k)
            p.setStrokeJoin(skia.Paint.kRound_Join)
            p.setStrokeCap(skia.Paint.kRound_Cap)
        if blur:
            p.setMaskFilter(skia.MaskFilter.MakeBlur(skia.kNormal_BlurStyle, blur * s.k))
        return p

    def poly(s, P, col, a=1., smooth=False, blur=0, w=0, closed=True):
        s.c.drawPath(path(s.P(P), closed, smooth), s.ink(col, a, w, blur))

    def line(s, P, w, col=INK, a=1., t0=.15, t1=0., blur=0, n=40):
        """brush line: full in the middle, t0 / t1 of the width at the ends"""
        C = spline(s.P(P), n)
        T = geo.unit(np.gradient(C, axis=0))
        k = np.linspace(0, 1, n)
        k = np.minimum(1, np.minimum(t0 + k * 3.2, t1 + (1 - k) * 2.2)) * w * s.k / 2
        N = np.c_[-T[:, 1], T[:, 0]] * k[:, None]
        s.c.drawPath(path(np.r_[C + N, (C - N)[::-1]]), s.ink(col, a, 0, blur))

    def oval(s, x, y, rx, ry, col, a=1., rot=0., w=0, blur=0):
        t = np.linspace(0, tau, 40, endpoint=False)
        r = np.radians(rot)
        s.poly([(x + rx * cos(q) * cos(r) - ry * sin(q) * sin(r), y + rx * cos(q) * sin(r) + ry * sin(q) * cos(r)) for q in t], col, a, True, blur, w)

    def clip(s, P, smooth=True):
        s.c.save()
        s.c.clipPath(path(s.P(P), True, smooth), True)

    def box(s, x0, y0, x1, y1, col, a=1., blur=0):
        s.poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], col, a, False, blur)

    def save(s, f):
        for i, n in enumerate(geo.SWN):
            s.c.drawRect(skia.Rect(i * S / 16, S * .97, (i + 1) * S / 16, S), skia.Paint(Color4f=c4(COL[n])))
        s.sf.makeImageSnapshot().save(f, skia.kPNG)


def layer(per, y1, y0, box):
    """axes of one layer of a limb: x = studs along the outline from the middle of the front, y = height"""
    return lambda x, y: ((.5 + .992 * x / per) * S, (box[0] + (box[1] - box[0]) * (y1 - y) / (y1 - y0)) * S)


def fold(cv, x, y, dx, L, w, col=None, deep=None, line=None):
    """one fold of cloth from (x, y), leaning by dx over the height L (negative = downwards): soft side, deep core, brush line"""
    col, deep, line = col or W1, deep or W2, line or W3
    q = lambda k, o: (x + dx * k ** 1.3 + o * w * (1 - k) ** .7, y + L * k)
    cv.poly([q(0, -1.3), q(.35, -1.2), q(.7, -.8), q(1, 0), q(.7, .5), q(.35, .9), q(0, 1.2)], col, .95, True, w * .16)
    cv.poly([q(0, -.5), q(.35, -.45), q(.8, 0), q(.35, .35), q(0, .5)], deep, .75, True, w * .10)
    cv.line([q(0, -.55), q(.3, -.55), (q(.65, -.35)), q(.92, 0)], w * .17 + .004, line, .85, .7, 0)


def folds(cv, per, y0, y1, seed, n, w=.05, up=.5):
    for i in range(n):
        r = lambda k: H(i * 3.1 + seed, k)
        x, top = -per / 2 + per * (i + .15 + .7 * r(1)) / n, r(3) < up
        L = (y1 - y0) * (.30 + .42 * r(2))
        fold(cv, x, y1 if top else y0, (r(4) - .5) * .42, -L if top else L, w * (.6 + .9 * r(5)))


def torso():
    per = 5.90
    cv = Cv(COL["skin"], layer(per, 4, 2, geo.BODY), .992 * S / per)
    S1, S2, LN, HI = "#dc9778", "#c47559", "#8c4338", "#f9cdae"
    # planes of the chest and of the belly, lit from the front and above
    for k in (1, -1):
        cv.poly([(k * .035, 3.60), (k * .05, 3.30), (k * .18, 3.17), (k * .48, 3.16), (k * .78, 3.32), (k * .9, 3.60), (k * .95, 3.05), (k * .5, 3.02), (k * .2, 3.06), (k * .03, 3.15)], S1, .95, True, .018)
        cv.poly([(k * .12, 3.74), (k * .45, 3.76), (k * .72, 3.62), (k * .55, 3.40), (k * .22, 3.40)], HI, .55, True, .05)
        for y, d in ((2.97, .19), (2.74, .18), (2.52, .17)):  # abs
            cv.poly([(k * .03, y - .005), (k * .03, y - d), (k * .30, y - d + .005), (k * .33, y - .02)], HI, .45, True, .03)
            cv.poly([(k * .03, y - d + .03), (k * .30, y - d + .035), (k * .34, y - d - .005), (k * .18, y - d - .030), (k * .03, y - d - .018)], S1, .95, True, .008)
            cv.line([(k * .05, y - d - .004), (k * .18, y - d - .018), (k * .31, y - d + .010)], .013, LN, .8, .2, .1)
        cv.poly([(k * .36, 3.02), (k * .40, 2.7), (k * .36, 2.35), (k * .46, 2.35), (k * .52, 2.7), (k * .50, 3.0)], S1, .85, True, .02)
        cv.line([(k * .39, 2.94), (k * .415, 2.70), (k * .36, 2.40)], .012, LN, .6, .1, .1)
        for i in range(3):  # ribs
            cv.line([(k * (.50 + .03 * i), 2.96 - .13 * i), (k * (.62 + .02 * i), 2.91 - .13 * i), (k * .76, 2.94 - .13 * i)], .012, S2, .75, .2, .0)
        cv.line([(k * .03, 3.20), (k * .17, 3.115), (k * .46, 3.12), (k * .74, 3.27), (k * .86, 3.50)], .020, LN, .95, .2, .1)
        cv.poly([(k * .06, 3.90), (k * .40, 3.925), (k * .80, 3.99), (k * .8, 3.93), (k * .42, 3.865), (k * .14, 3.83)], S1, .9, True, .012)  # collar bones
        cv.line([(k * .07, 3.875), (k * .36, 3.885), (k * .68, 3.95)], .014, LN, .85, .2, 0)
    cv.line([(0, 3.62), (.004, 3.4), (0, 3.16)], .016, LN, .85, .1, .4)
    cv.line([(0, 3.10), (.004, 2.7), (0, 2.38)], .013, LN, .8, .2, .2)
    cv.oval(0, 2.43, .016, .026, LN)
    # the scar: a burn in X with torn edges
    n = 46
    P = []
    for i in range(n):
        t = tau * i / n
        r = .17 + .50 * np.exp(-(((t % (pi / 2)) - pi / 4) / .33) ** 2)
        r *= 1 + (.20 if i % 2 else -.13) * (.5 + H(i, 3)) + .05 * sin(3 * t)
        P.append((r * cos(t) * 1.04, 3.29 + r * sin(t) * .94))
    cv.poly(P, "#a04a46", 1, False, 0, .026)
    cv.poly(P, "#cf7468")
    cv.clip(P, False)
    for k in (1, -1):
        cv.poly([(k * .03, 3.20), (k * .2, 3.12), (k * .5, 3.14), (k * .7, 3.28), (k * .6, 2.9), (0, 2.9)], "#b55a52", .7, True, .02)
        cv.line([(k * .03, 3.20), (k * .17, 3.115), (k * .46, 3.12)], .018, "#7c2f34", .9, .2, .1)
        for i in range(5):
            a = pi / 4 + .30 * (H(i, 8) - .5)
            r0 = .10 + .09 * i
            for q in (1, -1):
                cv.line([(k * r0 * cos(a), 3.29 + q * r0 * sin(a)), (k * (r0 + .07) * cos(a + .1), 3.29 + q * (r0 + .07) * sin(a + .1)), (k * (r0 + .15) * cos(a), 3.29 + q * (r0 + .15) * sin(a))], .010, "#e79a88" if i % 2 else "#8f3d3e", .85, .2, 0)
    cv.line([(0, 3.62), (.004, 3.4), (0, 3.16)], .016, "#7c2f34", .9, .1, .4)
    cv.c.restore()
    cv.box(-3, 2.44, 3, 2.3, S2, .8, .03)  # shadow above the sash
    for k in (1, -1):  # shadow of the jacket
        cv.poly([(k * .40, 4.1), (k * .47, 3.3), (k * .54, 2.3), (k * 1, 2.3), (k * 1, 4.1)], S2, .55, False, .03)
    return cv


def jacket():
    """u = along the jacket from his left edge, around the back, to his right edge; v = down.  Lapels underneath"""
    per, y0, y1 = 4.95, 1.40, 4.0
    cv = Cv(WH, lambda x, y: ((.004 + .992 * (x / per + .5)) * S, (.004 + .60 * (y1 - y) / (y1 - y0)) * S), .992 * S / per)
    X = per / 2
    cv.box(-X, 2.2, X, 1.3, W1, .28, .25)
    folds(cv, per, 1.42, 3.9, 21, 17, .062, .12)
    for x, dx, L in ((-X + .30, .25, -.9), (X - .30, -.25, -.9), (-.55, .2, -1.2), (.6, -.25, -1.1), (.05, .05, -.8)):
        fold(cv, x, 4.0, dx, L, .055)
    for k in (1, -1):
        fold(cv, k * (X - .55), 2.60, -k * .30, .5, .05)  # pulled by the sash
        fold(cv, k * (X - .85), 2.45, -k * .22, -.75, .06)
        cv.poly([(k * 1.44, 4.0), (k * 1.52, 3.0), (k * 1.44, 2.2), (k * 1.18, 2.1), (k * 1.22, 4.0)], W2, .55, True, .06)  # under the arm
    for d, w in ((.045, .016), (.085, .010)):  # hem and edges, sewn
        cv.line([(-X, 1.40 + d + .03), (0, 1.40 + d + .03), (X, 1.40 + d + .03)], w, W3 if w > .012 else W2, .9, 1, 1)
        for k in (1, -1):
            cv.line([(k * (X - d + .01), 4), (k * (X - d + .01), 2.7), (k * (X - d + .01), 1.4)], w, W3 if w > .012 else W2, .9, 1, 1)
    for y in (3.14, 2.76, 2.38, 2.00, 1.66):  # button holes
        cv.line([(-X + .11, y), (-X + .22, y)], .022, W3, 1, .6, .4)
    for y in (3.14, 2.76, 2.38, 2.00, 1.66):  # shadow of the buttons
        cv.oval(X - .105, y - .025, .078, .078, W2, .8, 0, 0, .012)
    # lapels: boxes u .02-.46 and .52-.96, v .64-.79
    for u in (.02, .52):
        cv.m = lambda x, y: ((u + .44 * x) * S, (.64 + .15 * y) * S)
        cv.k = .15 * S
        cv.box(-.1, -.2, 1.1, 1.2, WH)
        cv.poly([(0, 0), (1, 0), (1, .20), (.6, .30), (.3, .22), (0, .34)], W1, 1, True, .05)
        cv.line([(0, .86), (.5, .88), (1, .80)], .05, W2, .9, 1, .6)
        cv.line([(.05, .5), (.2, .6), (.34, .95)], .05, W3, .8, .4, 0)
        cv.line([(0, 1.0), (.5, 1.0), (1, 1.0)], .07, W3, .8, 1, 1)
    return cv


def sash():
    cv = Cv(COL["purple"], lambda x, y: (x * S, y * S), S)
    P2, LI, HI = COL["purple2"], "#9a5cd2", "#c398ee"
    for i in range(64):  # belt: long strokes along the pleats
        x, y, L = H(i, 1), .004 + .276 * H(i, 2), .06 + .16 * H(i, 3)
        cv.line([(x - L, y), (x, y + .008 * (H(i, 4) - .5)), (x + L, y + .004)], .004 + .006 * H(i, 5), P2 if i % 3 else LI, .8, .1, 0)
    for v in (.065, .135, .205):
        cv.line([(0, v + .004), (.25, v - .004), (.5, v + .006), (.75, v - .002), (1, v + .004)], .016, P2, .9, 1, 1)
        cv.line([(0, v + .022), (.25, v + .015), (.5, v + .024), (.75, v + .016), (1, v + .022)], .006, HI, .6, 1, 1)
    cv.box(.40, .0, .62, .29, P2, .25, .02)
    for i in range(18):  # knot (bottom left)
        a = tau * i / 18
        cv.line([(.25 + .03 * cos(a), .79 + .024 * sin(a)), (.25 + .07 * cos(a + .2), .79 + .056 * sin(a + .2)), (.25 + .13 * cos(a + .1), .79 + .10 * sin(a + .1))], .007, P2 if i % 2 else LI, .9, .2, 0)
    for i in range(30):  # tails: folds along the length
        x = .50 + .48 * (i + H(i, 7)) / 30
        cv.line([(x, .30), (x + .02 * (H(i, 8) - .5), .55), (x + .05 * (H(i, 9) - .5), .97)], .005 + .010 * H(i, 10), P2 if i % 3 else HI, .75 if i % 3 else .55, .8, .5)
    for x in (.60, .74, .88):
        cv.poly([(x - .01, .30), (x - .03, .6), (x - .02, .97), (x + .02, .97), (x + .03, .6), (x + .012, .30)], P2, .45, True, .008)
    cv.line([(.50, .945), (.74, .948), (.98, .945)], .004, P2, .9, 1, 1)
    return cv


def hat():
    """seen from above: rings of woven straw; the distance from the centre follows the profile"""
    cv = Cv("#dcb56c", lambda x, y: ((.5 + x) * S, (.5 + y) * S), S)
    a = np.r_[0, np.cumsum(np.hypot(*np.diff(np.array([(0, .440), (.12, .436), (.24, .420), (.34, .385), (.405, .330), (.435, .26), (.447, .18), (.452, .175), (.462, .168), (.464, .060), (.455, .050), (.50, .035), (.58, .030), (.68, .040), (.76, .060), (.80, .072)]), axis=0).T))]
    k = .485 / a[-1]
    b0, b1 = a[7] * k, a[10] * k
    rs = np.linspace(.012, .486, 34)
    for i, r in enumerate(rs):
        n = int(26 + r * 420)
        for j in range(n):
            t = tau * (j + .5 * (i % 2) + .3 * H(i, j)) / n
            q = lambda e, d: ((r + d) * cos(t + e * tau / n), (r + d) * sin(t + e * tau / n))
            g = H(i, j, 3)
            cv.line([q(-.48, -.003), q(0, .0), q(.48, .003)], .0125, "#efd08c" if g > .66 else "#c99c50" if g < .30 else "#e0bb74", 1, .5, .4, 0, 5)
        cv.oval(0, 0, r + .0070, r + .0070, "#8c6229", .8, 0, .0022)
    for c, w in (("#8f1d22", 0), ("#c6312f", .010)):
        t = np.linspace(0, tau, 90)
        cv.oval(0, 0, (b0 + b1) / 2, (b0 + b1) / 2, c, 1, 0, (b1 - b0) - w)
    cv.oval(0, 0, b0 + .030, b0 + .030, "#e5564a", .7, 0, .008)
    cv.oval(0, 0, b1 + .012, b1 + .012, "#7c5524", .55, 0, .026, .006)
    cv.oval(0, 0, .482, .482, "#a87a38", .9, 0, .012)
    return cv


def gathers(cv, n, v0, v1, seed):
    """pleats of the cuff, painted in the strip v0-v1 of the body layer"""
    cv.m, cv.k = (lambda x, y: ((.004 + .992 * x) * S, (geo.BODY[0] + (geo.BODY[1] - geo.BODY[0]) * (v0 + (v1 - v0) * y)) * S)), .125 * S
    cv.box(-.1, -.15, 1.1, 1.14, WH)
    cv.box(-.1, -.15, 1.1, .16, W1, 1, .05)
    for i in range(n):
        x = (i + .5 * H(i, seed)) / n
        w = .36 / n
        cv.poly([(x - w * .25, .0), (x - w, 1.1), (x + w * .7, 1.1), (x + w * .25, .0)], W1, 1, False, .02)
        cv.poly([(x - w * .1, .0), (x - w * .4, 1.1), (x + w * .3, 1.1), (x + w * .1, .0)], W2, .8, False, .02)
        cv.line([(x, -.02), (x - w * .1, .35), (x - w * .35, .55 + .35 * H(i, seed + 1))], .045, W3, .9, .8, 0)
    cv.box(-.1, .90, 1.1, 1.0, W2, .35, .03)


def arm(s):
    per = 3.93
    cv = Cv(COL["skin"], layer(per, 4, 2, geo.BODY), .992 * S / per)
    cv.box(-2, 2.52, 2, 2.95, "#c47559", .85, .05)
    cv.box(-2, 1.98, 2, 2.06, "#dc9778", .8, .03)
    for x in (-1, 0, 1):
        cv.poly([(x - .30, 2.75), (x - .36, 2.3), (x - .2, 2.1), (x - .22, 2.5)], "#dc9778", .6, True, .03)
    cv.line([(.30 * s, 2.62), (.24 * s, 2.45), (.27 * s, 2.30)], .012, "#a9614e", .7, .1, 0)
    gathers(cv, 15, .04, .30, 41 + s)
    cv.m, cv.k = layer(per, 4.04, 2.7, geo.CLOTH), .992 * S / per
    cv.box(-2, 4.2, 2, 2.6, WH)
    folds(cv, per, 2.92, 4.0, 31 + 7 * s, 13, .05, .42)
    for x in (-1.5, -.5, .6, 1.5):
        fold(cv, x, 3.35, .28, .02, .03)
        fold(cv, x + .35, 3.20, -.30, .05, .03)
    cv.box(-2, 3.02, 2, 2.8, W2, .6, .035)
    return cv


def leg(s):
    per = 3.93
    cv = Cv(COL["skin"], layer(per, 2, 0, geo.BODY), .992 * S / per)
    cv.box(-2, .62, 2, 1.3, "#c47559", .85, .05)
    cv.box(-2, .135, 2, .08, "#c47559", .5, .02)
    # fur: small curls, in the strip over the hidden top of the leg
    f, C = geo.lumps(5 + s, 17, 3, .060, .040, .23)
    cv.m, cv.k = (lambda x, y: ((.004 + .992 * x) * S, (geo.BODY[0] + (geo.BODY[1] - geo.BODY[0]) * (.04 + .24 * y)) * S)), .115 * S
    ar = .115 / .992
    cv.box(-.1, -.15, 1.1, 1.14, COL["fur"])
    for a, b, q in C:
        for a in (a - 1, a, a + 1):
            for r, c, al in ((.25, W1, 1), (.205, COL["fur"], 1)):
                cv.oval(a + (.05 * ar if c != W1 else 0), b - (.06 if c != W1 else 0), r * ar, r * .98, c, al, 0, 0, .02)
            k = 1 if H(a * 31 % 7, b) < .5 else -1
            for d, L in ((.17, .9), (.09, 1.3)):
                T = np.linspace(.2 * pi, (.2 + L) * pi, 7)
                cv.line([(a + k * d * ar * cos(t), b + d * sin(t) * 1.0) for t in T], .036, W3 if d > .1 else W2, .75, .3, 0)
    cv.box(-.1, .86, 1.1, 1.1, W2, .6, .06)
    cv.m, cv.k = layer(per, 2, .9, geo.CLOTH), .992 * S / per
    cv.box(-2, 2.2, 2, .7, WH)
    folds(cv, per, .95, 1.95, 61 + 9 * s, 12, .055, .5)
    cv.line([(-.98 * s, 1.95), (-.97 * s, 1.0)], .016, W3, .9, 1, 1)
    cv.line([(-.93 * s, 1.95), (-.92 * s, 1.0)], .010, W2, .9, 1, 1)
    cv.line([(.40 * s, 1.80), (.30 * s, 1.66), (.12 * s, 1.58)][::-1], .016, W3, .8, .6, .4)
    cv.box(-2, 2.1, 2, 1.90, W2, .8, .05)
    cv.box(-2, 1.10, 2, .8, W2, .7, .04)
    return cv


def face():
    """broad grin and wild eyes; the light comes from his right, so the left half of the face sits in the shade"""
    LT, MD, SH, DK = "#f0ab84", "#d3825f", "#a4533f", "#6b2b2e"
    WT, LI, IR = "#f6f0fb", "#c9bce0", "#a3142a"
    cv = Cv(COL["skin"], lambda x, y: ((.5 + x / 1.28) * S, (.48 - y / 1.28) * S), S / 1.28)
    cv.box(-.7, .7, .7, -.7, LT)
    # planes of light and shade
    cv.poly([(-.7, .7), (-.7, -.7), (-.52, -.7), (-.50, -.30), (-.47, -.02), (-.50, .22), (-.44, .7)], MD, .9, True, .02)
    cv.poly([(-.7, .7), (.7, .7), (.7, .22), (.2, .24), (0, .30), (-.25, .25), (-.7, .30)], MD, .95, True, .015)
    edge = [(.10, .70), (.06, .34), (.015, .215), (.05, .10), (.085, -.03), (.10, -.075), (.045, -.085), (.03, -.13), (.05, -.30), (.02, -.44), (-.04, -.52), (-.08, -.70)]
    cv.poly(edge + [(.7, -.7), (.7, .7)], SH)
    cv.line(edge[1:6], .020, MD, .9, .6, .3)
    cv.poly([(.30, .7), (.34, .30), (.46, .12), (.48, -.05), (.50, -.25), (.38, -.46), (.24, -.7), (.7, -.7), (.7, .7)], DK, .55, True, .03)
    cv.poly([(.11, .02), (.20, -.02), (.32, -.045), (.40, -.02), (.30, -.09), (.16, -.11)], "#c26a50", .8, True, .012)  # cheek catching some light
    # nose: a sharp wedge between the brows
    cv.poly([(-.045, .25), (.018, .215), (.088, -.05), (.10, -.078), (.02, -.060), (.0, .06)], "#fbcaa6")
    cv.line([(.018, .20), (.055, .09), (.098, -.070)], .016, DK, .95, .4, .2)
    cv.line([(.100, -.072), (.055, -.095), (.005, -.078)], .014, DK, .95, .3, 0)
    cv.line([(-.03, -.055), (-.045, -.078), (-.03, -.095)], .010, MD, 1, .4, 0)
    for k in (-1, 1):  # frown
        cv.line([(k * .015 + .01, .30), (k * .035 + .01, .23), (k * .025 + .01, .165)], .014, DK, .9, .2, 0)
    # eyes: wide, round, the brow presses on them
    for k, x, y in ((-1, -.262, .078), (1, .285, .078)):
        white, grey = (WT, LI) if k < 0 else ("#dfd2ee", "#a08fc0")
        cv.oval(x, y, .150, .134, INK, 1, -k * 10)
        cv.oval(x + k * .004, y - .006, .128, .112, white, 1, -k * 10)
        cv.clip([(x + .128 * cos(t), y - .006 + .112 * sin(t)) for t in np.linspace(0, tau, 24, endpoint=False)])
        cv.poly([(x - .2, y + .2), (x + .2, y + .2), (x + .2, y + .045 - k * .02), (x - .2, y + .045 + k * .02)], grey, .95, False, .006)
        q = x - k * .018
        cv.oval(q, y - .002, .070, .074, INK)
        cv.oval(q, y - .004, .057, .061, IR)
        cv.oval(q, y - .022, .046, .036, "#e02a3c", .9, 0, 0, .006)
        cv.oval(q, y + .004, .030, .034, "#0d0509")
        cv.oval(q - .022, y + .026, .014, .012, "#ffffff")
        cv.c.restore()
        cv.line([(x - k * .150, y + .020), (x - k * .10, y + .112), (x + k * .02, y + .142), (x + k * .12, y + .100), (x + k * .168, y + .012)], .034, INK, 1, .5, .2)
        cv.line([(x - k * .125, y - .088), (x, y - .150), (x + k * .125, y - .092)], .012, DK if k > 0 else MD, 1, .2, .1)
        cv.line([(x + k * .03, y - .165), (x + k * .07, y - .215)], .009, DK if k > 0 else "#9c4634", .9, .4, 0)
        # brow: white, thick, slants down to the nose and ends in a curl
        B = [(x + k * .20, y + .215), (x + k * .07, y + .222), (x - k * .07, y + .170), (x - k * .155, y + .085)]
        for w, c in ((.082, INK), (.054, white)):
            cv.line(B, w, c, 1, .30, .75)
            cv.oval(x - k * .158, y + .078, w * .56, w * .50, c)
        cv.line([(x - k * .176, y + .086), (x - k * .152, y + .068), (x - k * .140, y + .086)], .010, "#6b5a86", 1, .5, .3)
        cv.line([(x + k * .17, y + .204), (x + k * .06, y + .206), (x - k * .07, y + .154)], .012, grey, 1, .3, .2)
    cv.line([(-.40, -.01), (-.345, -.055)], .012, "#9c4634", 1)  # small scar under his right eye
    cv.line([(-.385, -.055), (-.36, -.012)], .008, "#9c4634", 1)
    # mouth
    UP = [(-.478, -.018), (-.40, -.080), (-.27, -.140), (-.10, -.172), (.08, -.172), (.26, -.138), (.40, -.075), (.480, -.010)]
    LO = [(.455, -.105), (.37, -.225), (.24, -.325), (.08, -.378), (-.08, -.378), (-.24, -.328), (-.37, -.230), (-.455, -.108)]
    cv.poly(UP + LO, INK, 1, True, 0, .034)
    cv.poly(UP + LO, WT, 1, True)
    cv.clip(UP + LO)
    mid = lambda x: -.262 + .62 * x * x
    for i in range(-8, 9):  # teeth
        x = i * .060 + .012
        top, bot = -.172 + .62 * x * x, -.385 + .95 * x * x
        cv.line([(x, top + .02), (x * 1.01, mid(x) + .012)], .0075, "#8d7ba8", .95, .9, .1)
        cv.line([(x * .97 + .01, bot - .03), (x * .98 + .01, mid(x) - .030)], .0075, "#8d7ba8", .95, .9, .1)
    cv.line([(x, mid(x)) for x in np.linspace(-.47, .47, 12)], .010, "#5d4a78", 1, .3, .3)
    cv.poly([(x, -.172 + .62 * x * x) for x in np.linspace(-.5, .5, 14)] + [(x, -.200 + .62 * x * x) for x in np.linspace(.5, -.5, 14)], LI, .9, False, .005)
    cv.poly([(.045, .1), (.030, -.20), (.060, -.28), (.035, -.5), (.7, -.5), (.7, .1)], "#4c3b66", .82)
    cv.poly([(.30, .1), (.27, -.5), (.7, -.5), (.7, .1)], "#2a1b3c", .45, False, .03)
    cv.c.restore()
    cv.line(UP, .022, INK, 1, .7, .7)
    for k in (-1, 1):  # corners pull the cheeks
        cv.line([(k * .455, .030), (k * .500, -.030), (k * .492, -.110)], .018, INK if k > 0 else "#7a2c2a", 1, .2, 0)
    cv.line([(-.16, -.432), (0, -.452), (.15, -.430)], .012, DK, .8, .1, .1)
    cv.poly([(-.34, -.36), (-.20, -.43), (-.05, -.46), (-.06, -.54), (-.3, -.50)], "#fbcaa6", .6, True, .015)
    return cv


def plain(c):
    return lambda: Cv(c, lambda x, y: (x, y), 1)


DRAW = dict(Torse=torso, Veste=jacket, Echarpe=sash, Chapeau=hat, Tete=face, BrasG=lambda: arm(1), BrasD=lambda: arm(-1), JambeG=lambda: leg(1), JambeD=lambda: leg(-1), Trait=plain("#3d2c50"), Nuage=plain("#ffffff"))
if __name__ == "__main__":
    for n in sys.argv[2:] or DRAW:
        DRAW[n]().save(f"{sys.argv[1]}/{n}.png")
