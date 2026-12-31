"""Transformed arms and legs: SDF anatomy + hand-laid quad cages."""
import numpy as np
from sdf import *
from meshkit import sculpt

# ------------------------------------------------------------------ ARM (+x side)
SH, EL, WR = A(.905, .17, 3.905), A(1.385, .27, 3.16), A(1.69, .03, 2.55)
OUT = A(.92, 0, .38)       # outward, perpendicular-ish to the arm
FWD = A(0, -1, 0)

# hand frame: fingers run down/forward, back of the hand faces outward
HD = norm(A(.10, -.22, -1.0))            # along the metacarpals
HB = norm(A(1, .05, .10) - HD * np.dot(A(1, .05, .10), HD))   # back of hand
HF = np.cross(HB, HD)
if HF[1] > 0: HF = -HF                   # toward index finger (front)
KN = WR + HD * .45

FING = {}
def _finger(name, base, lens, rad, bend, spread, d0):
    """joint chain: bend curls toward the palm (-HB)."""
    pts, d = [base], norm(d0 + HF * spread)
    side = norm(np.cross(d, HB))
    for L, b in zip(lens, bend):
        c, s = np.cos(b), np.sin(b)
        d = norm(d * c + np.cross(side, d) * s * (1 if np.dot(np.cross(side, d), -HB) > 0 else -1))
        pts.append(pts[-1] + d * L)
    FING[name] = (np.array(pts), rad)

_finger("index",  KN + HF * .180 - HB * .005 + HD * .015, (.170, .130, .105), (.074, .068, .063, .055), (.16, .34, .26), .16, HD)
_finger("middle", KN + HF * .060 + HB * .008 + HD * .035, (.185, .140, .110), (.076, .070, .065, .056), (.20, .37, .28), .05, HD)
_finger("ring",   KN - HF * .062 + HB * .000 + HD * .020, (.170, .130, .105), (.074, .068, .063, .055), (.25, .40, .30), -.06, HD)
_finger("pinky",  KN - HF * .178 - HB * .016 - HD * .015, (.135, .105, .090), (.066, .060, .056, .049), (.30, .42, .32), -.18, HD)
_TB = WR + HD * .13 + HF * .13 - HB * .05
_td = norm(HD * .75 + HF * .42 - HB * .62)
_t2 = norm(HD * .95 + HF * .22 - HB * .34)
_t3 = norm(HD * 1.0 + HF * .08 - HB * .05)
THUMB = np.array([_TB, _TB + _td * .19, _TB + _td * .19 + _t2 * .16, _TB + _td * .19 + _t2 * .16 + _t3 * .11])
TR = (.10, .083, .074, .064)


def arm_field():
    f = Sculpt()
    M = True
    ua, fa = norm(EL - SH), norm(WR - EL)
    # bones / mass
    f.add(Cone(SH + A(.03, 0, .03), EL, .30, .20), 0, False)
    f.add(Cone(EL, EL + (WR - EL) * .55, .22, .19), .05)
    f.add(Cone(EL + (WR - EL) * .5, WR, .19, .148), .05, M)
    k = .022
    # deltoid: three heads sitting on one dome
    dl = A(.37, .0, -.62)
    f.add(Ell(SH + A(.075, 0, .04), (.275, .30, .33), frame(dl, OUT)), 0)
    f.add(Ell(SH + A(.105, -.01, .035), (.31, .180, .365), frame(dl, OUT)), k, M)            # lateral
    f.add(Ell(SH + A(.045, -.180, .015), (.295, .185, .340), frame(dl, OUT)), k, M)         # anterior
    f.add(Ell(SH + A(.045, .175, .015), (.295, .185, .340), frame(dl, OUT)), k, M)          # posterior
    # upper arm
    f.add(spindle(SH + A(.10, -.18, -.15), EL + A(-.05, -.18, .03), .235, .205, A(1, 0, .3), 1.08), k, M)   # biceps
    f.add(spindle(SH + A(.30, -.02, -.24), EL + A(.14, -.02, .06), .145, .15, OUT, 1.1), k, M)                 # brachialis
    f.add(spindle(SH + A(.23, .18, -.14), EL + A(.10, .13, .12), .190, .185, A(0, 1, 0), 1.10), k, M)       # triceps lateral
    f.add(spindle(SH + A(.02, .17, -.16), EL + A(-.12, .10, .08), .190, .190, A(0, 1, 0), 1.10), k, M)      # triceps long
    f.add(Ell(EL + A(.03, .13, -.02), (.10, .10, .14)), .05, M)                                             # olecranon
    # forearm
    fv = WR - EL
    f.add(spindle(EL + A(.07, -.13, .19), EL + fv * .78 + A(.05, -.07, 0), .185, .165, A(0, 1, 0), 1.08), k, M)   # brachioradialis
    f.add(spindle(EL + A(.15, .04, .08), EL + fv * .88 + A(.065, .035, 0), .160, .140, A(0, 1, 0), 1.08), k, M)    # extensors
    f.add(spindle(EL + A(.02, .14, -.0), EL + fv * .86 + A(.0, .08, 0), .150, .170, A(0, 1, 0), 1.06), k, M)       # ulnar side
    f.add(spindle(EL + A(-.11, -.07, .02), EL + fv * .78 + A(-.06, -.02, 0), .205, .165, A(0, 1, 0), 1.08), k, M)  # flexors
    # wrist line + hand
    f.add(Ell(WR + HD * .02, (.172, .138, .10), frame(HD, HF)), .035)
    f.add(Ell(WR + HD * .25, (.245, .112, .29), frame(HD, HF), 2.6), .035, M)
    f.add(Ell(WR + HD * .27 - HB * .06 - HF * .12, (.11, .085, .20), frame(HD, HF)), .04)          # hypothenar
    for n, (p, r) in FING.items():
        a = WR + HD * .10 + (p[0] - KN) @ HF * HF * .55 + HB * .055
        f.add(Cone(a, p[0] + HB * .022, .020, .030), .035)                                        # tendon
        f.add(Ell(p[0] + HB * .012, (r[0] * 1.05, r[0] * 1.06, r[0] * 1.15), frame(HD, HF)), .02, M)  # knuckle
        for i in range(3):
            a, b = p[i], p[i + 1]
            L = b - a
            f.add(spindle(a + L * .02, b - L * .02, r[i] * 1.06, r[i] * 1.02, HF, 1.26, 2.6), .012, M)     # segment
            f.add(Cone(a, b, r[i] * .86, r[i + 1] * .86), .012)
            if i:
                f.add(Ell(a + HB * r[i] * .18, (r[i] * .98, r[i] * .98, r[i] * .62), frame(L, HF)), .012, M)
        f.add(Ell(p[3] - norm(p[3] - p[2]) * .02, (r[3] * 1.12, r[3] * 1.05, r[3] * 1.25), frame(p[3] - p[2], HF)), .014)
        d = norm(p[3] - p[2])
        nb = norm(HB - d * (HB @ d))
        f.add(Ell(p[3] - d * .012 + nb * r[3] * .80, (r[3] * .66, r[3] * .30, r[3] * .85), frame(d, HF), 3.0), .006)   # nail
    t = THUMB
    f.add(spindle(t[0] - _td * .10, t[1] + _td * .04, .115, .100, HF, 1.2), .06, M)            # thenar
    f.add(Cone(WR + HD * .33 + HF * .14 - HB * .01, t[1], .055, .06), .10)                  # web
    for i in range(1, 3):
        a, b = t[i], t[i + 1]
        f.add(spindle(a, b, TR[i] * 1.05, TR[i], HF, 1.26, 2.6), .012, M)
        f.add(Cone(a, b, TR[i] * .88, TR[i + 1] * .88), .012)
        f.add(Ell(a, (TR[i] * 1.03, TR[i] * 1.03, TR[i] * .7), frame(b - a, HF)), .012, M)
    f.add(Ell(t[3], (.064, .06, .073), frame(t[3] - t[2], HF)), .014)
    return f


class Cage:
    def __init__(s):
        s.V, s.F = [], []

    def v(s, p):
        s.V.append(np.asarray(p, float))
        return len(s.V) - 1

    def bridge(s, a, b):
        n = len(a)
        for i in range(n):
            s.F.append((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))

    def extrude(s, ring, rings):
        for R in rings:
            nr = [s.v(p) for p in R]
            s.bridge(ring, nr)
            ring = nr
        return ring


def flat_ring(c, w, t, half_w, half_t, m, sq=0.0):
    """2*(m+1) verts: m+1 along +t from +w to -w, then m+1 along -t back. sq=1 -> box, 0 -> ellipse."""
    P = []
    for sgn in (1, -1):
        for i in range(m + 1):
            u = 1 - 2 * i / m
            if sgn < 0: u = -u
            ex, ey = u, sgn
            # ellipse version
            ang = np.pi * (i + .5) / (m + 1)
            cx, cy = np.cos(ang) * (1 if sgn > 0 else -1), np.sin(ang) * sgn
            x, y = ex * sq + cx * (1 - sq), ey * sq + cy * (1 - sq)
            P.append(c + w * x * half_w + t * y * half_t)
    return P


def finger_rings(p, r, w0, skip0=False):
    out = []
    n = len(p)
    st = []
    for i in range(n - 1):
        for u in ((.18, .5, .85) if i == 0 else (.12, .5, .88)):
            st.append((p[i] + (p[i + 1] - p[i]) * u, r[i] + (r[i + 1] - r[i]) * u, norm(p[i + 1] - p[i])))
    st.append((p[-1] + st[-1][2] * r[-1] * .75, r[-1] * .75, st[-1][2]))
    for c, rr, d in st:
        w = norm(w0 - d * (w0 @ d))
        t = np.cross(d, w)
        out.append((c, rr, w, t))
    return out


def arm_mesh(levels=4):
    f = arm_field()
    c = Cage()
    m = 4
    ua, fa = norm(EL - SH), norm(WR - EL)
    rings = []
    top = SH - ua * .02
    st = [(SH + A(-.12, 0, .17), norm(A(.62, .02, -.62)), .24, .24), (SH + A(.0, 0, .06), norm(A(.62, .02, -.7)), .36, .36), (SH + ua * .16, ua, .34, .32), (SH + ua * .32, ua, .32, .28),
          (SH + ua * .46, ua, .30, .27), (SH + ua * .60, ua, .29, .26), (SH + ua * .74, ua, .27, .25), (EL, norm(ua + fa), .27, .24),
          (EL + fa * .13, fa, .25, .24), (EL + fa * .27, fa, .24, .22), (EL + fa * .41, fa, .20, .18), (EL + fa * .54, fa, .17, .15),
          (WR - fa * .06, fa, .18, .15), (WR + HD * .04, norm(fa + HD), .19, .14)]
    ring = None
    for i, (p, d, rw, rt) in enumerate(st):
        w = norm(HF - d * (HF @ d)); t = np.cross(d, w)
        if t @ HB < 0: t = -t
        R = flat_ring(p, w, t, rw, rt, m, 0.0 if i < 11 else .3)
        if ring is None:
            ring = [c.v(q) for q in R]
            first = ring
        else:
            ring = c.extrude(ring, [R])
    # palm
    palm = []
    for u, w, th in ((.13, .21, .10), (.27, .24, .10), (.41, .245, .085)):
        ring2 = c.extrude(ring, [flat_ring(WR + HD * u, HF, HB, w, th, m, .8)])
        palm.append((ring, ring2)); ring = ring2
    # fingers: cell i uses top i,i+1 and bottom mirrored
    n = 2 * (m + 1)
    for i, name in enumerate(("index", "middle", "ring", "pinky")):
        p, r = FING[name]
        a, b = ring[i], ring[i + 1]
        cc, dd = ring[n - 2 - i], ring[n - 1 - i]
        base = [a, b, cc, dd]     # top(+w), top(-w), bottom(-w), bottom(+w)
        R = []
        for q, rr, w, t in finger_rings(p, r, HF):
            if t @ HB < 0: t = -t
            R.append([q + w * rr + t * rr, q - w * rr + t * rr, q - w * rr - t * rr, q + w * rr - t * rr])
        e = c.extrude(base, R)
        c.F.append(tuple(e))
    # thumb grows out of the palm-side face next to the index edge
    a, b = palm[1]
    base = [a[n - 1], b[n - 1], b[n - 2], a[n - 2]]
    for k, fc in enumerate(c.F):
        if set(fc) == set(base):
            del c.F[k]; break
    R = []
    pts = THUMB
    st = [(pts[0] + (pts[1] - pts[0]) * .75, .08, norm(pts[1] - pts[0]))]
    for i in (1, 2):
        for u in (.12, .5, .88):
            st.append((pts[i] + (pts[i + 1] - pts[i]) * u, TR[i], norm(pts[i + 1] - pts[i])))
    st.append((pts[3] + norm(pts[3] - pts[2]) * .04, .04, norm(pts[3] - pts[2])))
    w0 = c.V[b[n - 1]] - c.V[a[n - 1]]; t0 = c.V[a[n - 1]] - c.V[a[n - 2]]
    prev = norm(w0)
    for q, rr, d in st:
        t = norm(t0 - d * (t0 @ d))
        w = np.cross(d, t)
        if w @ prev < 0: w = -w
        prev = w
        R.append([q - w * rr + t * rr, q + w * rr + t * rr, q + w * rr - t * rr, q - w * rr - t * rr])
    e = c.extrude(base, R)
    c.F.append(tuple(e))
    # shoulder cap: 10-gon closed as a quad strip
    r0 = first[::-1]
    for i in range(m):
        c.F.append((r0[i], r0[i + 1], r0[n - 2 - i], r0[n - 1 - i]))
    V, F, uv = sculpt(f, np.array(c.V), c.F, levels)
    return V, F, uv, f


# ------------------------------------------------------------------ LEG (+x side)
HIP, KNEE, ANK = A(.30, .0, 2.25), A(.445, -.05, 1.38), A(.505, .075, .30)
FD = norm(A(.42, -.91, 0))              # foot direction, splayed outward
FS = norm(A(-.91, -.42, 0))             # toward the big toe (inner side)
UP = A(0, 0, 1)
SOLE = .075
TL = norm(FS * .27 + FD * .10)          # slanted toe line
TOES = []
for i, (off, L, r, back) in enumerate(((.128, .150, .056, .0), (.045, .135, .041, .012), (-.026, .120, .038, .035), (-.090, .105, .035, .065), (-.146, .085, .033, .105))):
    b = ANK * A(1, 1, 0) + FD * (.36 - back) + FS * off + UP * (SOLE + r + .022)
    TOES.append((np.array([b, b + (FD + FS * off * -.25) * L * .55 + UP * .012, b + (FD + FS * off * -.4) * L + UP * (-.014)]), r))


def leg_field():
    f = Sculpt()
    M = True
    g = ANK * A(1, 1, 0)
    f.add(Cone(HIP, KNEE, .25, .15), 0)
    f.add(Cone(KNEE, ANK + A(0, -.01, .0), .132, .084), .05, M)
    k = .045
    # thigh
    f.add(spindle(HIP + A(.02, -.12, .02), KNEE + A(.0, -.08, .10), .16, .13, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(.14, -.02, -.02), KNEE + A(.09, -.03, .08), .13, .13, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(-.08, -.06, -.2), KNEE + A(-.09, -.04, .02), .12, .12, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(.08, .14, -.0), KNEE + A(.08, .09, .0), .13, .13, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(-.06, .14, -.0), KNEE + A(-.06, .09, .0), .13, .13, A(1, 0, 0), 1.05), k, M)
    # knee
    f.add(Ell(KNEE + A(.0, -.105, -.01), (.085, .06, .095)), .03, M)
    f.add(Cone(KNEE + A(0, -.075, -.08), KNEE + A(.01, -.070, -.24), .035, .030), .07)
    f.add(Ell(KNEE + A(-.085, -.045, -.06), (.055, .08, .10)), .03, M)
    f.add(Ell(KNEE + A(.085, -.045, -.06), (.055, .08, .10)), .03, M)
    # calves
    c1 = KNEE + A(.02, .05, -.36)
    f.add(spindle(KNEE + A(-.078, .060, -.03), ANK + A(-.045, .055, .36), .118, .158, A(1, 0, 0), 1.05), .030, M)    # medial head
    f.add(spindle(KNEE + A(.078, .060, -.03), ANK + A(.045, .055, .40), .112, .150, A(1, 0, 0), 1.05), .030, M)     # lateral head
    f.add(spindle(KNEE + A(.105, -.02, -.10), ANK + A(.06, .02, .24), .062, .105, A(1, 0, 0), 1.05), .032, M)     # soleus/peroneus
    f.add(spindle(KNEE + A(.04, -.085, -.12), ANK + A(.02, -.045, .16), .084, .070, A(1, 0, 0), 1.05), .032, M)   # tibialis
    f.add(Cone(ANK + A(.0, .060, .52), ANK + A(-.012, .095, -.10), .040, .050), .09)                             # achilles
    # ankle + foot
    f.add(Ell(ANK + A(-.088, -.01, .015), (.038, .05, .05)), .03, M)
    f.add(Ell(ANK + A(.088, .02, -.01), (.038, .05, .05)), .03, M)
    f.add(Ell(g - FD * .06 + UP * (SOLE + .098), (.105, .13, .105), frame(UP, FS), 2.4), .05)
    f.add(Cone(ANK - UP * .02, g + FD * .27 + FS * .03 + UP * (SOLE + .085), .100, .062), .06, M)
    f.add(Cone(ANK - UP * .06 - FS * .035, g + FD * .22 - FS * .085 + UP * (SOLE + .065), .080, .052), .05)
    f.add(Ell(g + FD * .185 + FS * .01 + UP * (SOLE + .062), (.186, .155, .070), frame(UP, TL), 2.6), .04, M)
    for (p, r) in TOES:
        q = g + FD * .12 + FS * ((p[0] - g) @ FS * .5) + UP * (SOLE + .155)
        f.add(Cone(q, p[0] + UP * r * .5, .012, .016), .03)
        f.add(Cone(p[0] - FD * .10, p[1], r * .98, r * .92), .02, M)
        f.add(Ell(p[1], (r * 1.05, r * 1.0, r * .8), frame(p[1] - p[0], FS)), .010, M)
        f.add(Ell(p[2], (r * 1.12, r * 1.02, r * 1.28), frame(p[2] - p[1], FS)), .010, M)
        d = norm(p[2] - p[1])
        nb = norm(UP - d * (UP @ d))
        f.add(Ell(p[2] + d * r * .30 + nb * r * .80, (r * .72, r * .30, r * .72), frame(d, FS), 3.0), .005)
    f.cut(Ell(g + UP * (SOLE - 5.0), (5, 5, 5), None, 40.0), .012)                                              # flat sole
    return f


def leg_mesh(levels=4):
    f = leg_field()
    c = Cage()
    m = 5
    n = 12
    g = ANK * A(1, 1, 0)
    ring = None
    dn = -UP
    st = []
    for z, rw, rt in ((2.30, .22, .22), (2.1, .25, .25), (1.9, .23, .23), (1.7, .20, .20), (1.52, .17, .17), (1.38, .16, .15), (1.24, .165, .16), (1.10, .175, .18),
                      (.95, .165, .18), (.80, .14, .155), (.65, .12, .13), (.50, .10, .11), (.38, .10, .11)):
        if z > 1.38: p = HIP + (KNEE - HIP) * (HIP[2] - z) / (HIP[2] - KNEE[2])
        else: p = KNEE + (ANK - KNEE) * (KNEE[2] - z) / (KNEE[2] - ANK[2])
        st.append((p + A(0, .035 if .6 < z < 1.3 else 0, 0), rw, rt, 0.0))
    # orientation: +t = front of the leg (foot forward) ; w = toward big toe
    for p, rw, rt, a in st:
        tw = np.clip((1.38 - p[2]) / 1.0, 0, 1)
        t = norm(A(0, -1, 0) * (1 - tw) + FD * tw); w = np.cross(UP, t)
        if w @ FS < 0: w = -w
        R = flat_ring(p, w, t, rw, rt, m)
        if ring is None: ring = [c.v(q) for q in R]; first = ring
        else: ring = c.extrude(ring, [R])
    # fan around the instep from horizontal (leg) to vertical (toe line)
    for topd, toph, botd, both, w, sq in ((.095, .30, -.175, .20, .10, .1), (.125, .275, -.13, .085, .105, .3), (.165, .245, .0, SOLE, .115, .5), (.215, .215, .10, SOLE, .135, .7), (.260, .185, .20, SOLE, .165, .85), (.305, .165, .285, SOLE, .185, 1.0)):
        a = g + FD * topd + UP * toph; b = g + FD * botd + UP * both
        t = a - b
        ring = c.extrude(ring, [flat_ring((a + b) / 2, norm(FS * (1 - sq) + TL * sq), t / 2, w, 1.0, m, sq)])
    for i in range(5):
        p, r = TOES[i]
        base = [ring[i], ring[i + 1], ring[n - 2 - i], ring[n - 1 - i]]
        R = []
        for q, rr, d in ((p[0] + FD * .01, r, p[1] - p[0]), ((p[0] + p[1]) / 2, r, p[1] - p[0]), (p[1], r, p[2] - p[0]), ((p[1] + p[2]) / 2, r, p[2] - p[1]), (p[2] + norm(p[2] - p[1]) * r * .5, r * .9, p[2] - p[1]), (p[2] + norm(p[2] - p[1]) * r * 1.1, r * .6, p[2] - p[1])):
            d = norm(d); w = norm(FS - d * (FS @ d)); t = np.cross(d, w)
            if t[2] < 0: t = -t
            R.append([q + w * rr + t * rr, q - w * rr + t * rr, q - w * rr - t * rr, q + w * rr - t * rr])
        e = c.extrude(base, R)
        c.F.append(tuple(e))
    r0 = first[::-1]
    for i in range(m):
        c.F.append((r0[i], r0[i + 1], r0[n - 2 - i], r0[n - 1 - i]))
    V, F, uv = sculpt(f, np.array(c.V), c.F, levels)
    # the thigh hidden by the shorts is slimmed so it can never show through the cloth
    k = np.clip((V[:, 2] - 1.50) / .28, 0, 1); k = k * k * (3 - 2 * k) * .16
    ax = HIP + (KNEE - HIP) * ((HIP[2] - V[:, 2:3]) / (HIP[2] - KNEE[2]))
    V[:, :2] += (ax[:, :2] - V[:, :2]) * k[:, None]
    return V, F, uv, f
