"""Skin: torso + neck, arms with open hands (bent into fists / relaxed hands along smooth joint
arcs), legs with sculpted feet. Anatomy is a distance field, topology is hand-laid quads."""
from kit import *

# ------------------------------------------------------------------ TORSO
def torso_field(detail=True):
    f = Sculpt(mirror=True)
    f.add(Ell((0, -.072, 3.34), (.325, .235, .40)), 0)                                        # rib cage
    f.add(Ell((0, -.045, 3.52), (.370, .185, .19)), .07)                                      # upper chest
    f.add(Ell((0, -.160, 2.95), (.262, .190, .36)), .08)                                      # waist, carried forward
    f.add(Ell((0, -.130, 2.46), (.325, .245, .27)), .08)                                      # hips
    f.add(Ell((.335, .00, 3.555), (.155, .140, .135)), .07)                                   # shoulder girdle
    f.add(Cone((0, -.010, 3.52), (0, -.078, 4.06), .136, .119), .05)
    f.add(Cone((0, -.078, 4.02), (0, -.085, 4.16), .112, .100), .03)                          # neck
    f.add(Cone((.07, .055, 3.80), (.38, .030, 3.635), .070, .070), .07)                       # trapezius slope
    if not detail:
        return f
    base = torso_field(False)
    M, k = True, .014

    def on(x, z, sink, r, tilt=0.0, p=2.0, back=False):
        P, _ = raycast(base, A(x, -.05, z)[None], A(0, 1 if back else -1, 0)[None], .8)
        n = base.grad(P)[0]
        return Ell(P[0] - n * sink, (r[1], r[0], r[2]), frame(n, A(np.sin(tilt), 0, np.cos(tilt))), p)

    b2 = Sculpt()
    b2.ops = list(f.ops)
    f.add(b2, 0, M)
    f.add(on(.170, 3.470, .030, (.172, .128, .068), -.16, 2.5), k, M)                          # pectoral
    f.add(Cone((.10, -.225, 3.56), (.36, -.07, 3.60), .050, .060), .05)                        # upper pec to the shoulder
    for z, h, w in ((3.205, .078, .094), (3.060, .070, .092), (2.922, .068, .088)):            # six pack
        f.add(on(.086, z, .030, (w, h, .056), .04, 2.8), .012, M)
    f.add(on(.080, 2.770, .034, (.086, .110, .054), .0, 2.5), .016, M)
    for x, z in ((.232, 3.300), (.250, 3.215), (.258, 3.128)):                                 # serratus
        f.add(on(x, z, .034, (.095, .040, .056), -.9), .012, M)
    f.add(on(.215, 2.960, .040, (.080, .150, .062), .10), .022, M)                             # obliques
    f.add(on(.205, 2.760, .040, (.090, .110, .062), .25), .022, M)
    f.add(Cone((.022, -.196, 3.672), (.190, -.150, 3.700), .019, .016), .018, M)               # collar bones
    f.add(Cone((.190, -.150, 3.700), (.370, -.030, 3.690), .016, .018), .022, M)
    f.add(Cone((.022, -.190, 3.690), (.108, -.020, 4.020), .021, .032), .022, M)               # neck cords
    f.add(Cone((0, -.178, 3.86), (0, -.172, 3.92), .024, .026), .03)                           # throat
    f.cut(Cone((0, -.295, 3.58), (0, -.325, 3.30), .012, .012), .030)                          # sternum
    f.cut(Cone((0, -.400, 3.24), (0, -.400, 2.80), .016, .014), .024)                          # linea alba
    f.cut(Ell((0, -.212, 3.695), (.024, .022, .026)), .02)                                     # notch
    f.cut(Ell((0, -.372, 2.985), (.011, .040, .017)), .012)                                    # navel
    B = dict(back=True)
    f.add(on(.110, 3.560, .040, (.13, .17, .060), .40, **B), .03, M)
    f.add(on(.060, 3.300, .040, (.075, .22, .055), .12, **B), .03, M)
    f.add(on(.235, 3.450, .040, (.115, .105, .064), -.35, **B), .025, M)                       # shoulder blade
    f.add(on(.210, 3.200, .046, (.140, .250, .064), .32, **B), .03, M)
    f.add(on(.062, 2.900, .036, (.060, .260, .056), .02, **B), .025, M)
    f.cut(Cone((0, .190, 3.60), (0, .080, 2.60), .020), .04)
    return f


def torso():
    f = torso_field()
    key = np.array([[0, 2.42, 0, -.13], [.50, 3.28, 0, -.08], [.66, 3.46, 3, -.05], [.77, 3.52, 28, -.04], [.85, 3.57, 50, -.04], [.92, 3.70, 36, -.045], [1, 4.10, 0, -.08]])
    nu, nv = 64, 54
    t = np.linspace(0, 1, nv)
    th = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    O, D = [], []
    for q in t:
        z, el, y = (np.interp(q, key[:, 0], key[:, i]) for i in (1, 2, 3))
        e = np.radians(el)
        O.append(np.stack([0 * th, 0 * th + y, 0 * th + z], 1))
        D.append(np.stack([np.sin(th) * np.cos(e), -np.cos(th) * np.cos(e), 0 * th + np.sin(e)], 1))
    V, _ = raycast(f, np.concatenate(O), np.concatenate(D), .9)
    F = grid_faces(nu, nv, True) + cap_faces(0, nu, True) + cap_faces((nv - 1) * nu, nu, False)
    uv = np.concatenate([grid_uv(nu, nv, True, (.005, .01, .995, .95)), np.full(((nu - 2) * 4, 2), .98)])
    for _ in range(2):
        V = relax(f, V, F, 3, .4, fixed=np.where((V[:, 2] < 2.44) | (V[:, 2] > 4.08))[0])
        V, F, uv = subdivide(V, F, uv)
        V = project(f, V, 6, .04)
    return V, F, uv, f(V, crease=True)[1]


# ------------------------------------------------------------------ ARM (+x side)
SH, EL, WR = A(.415, .010, 3.560), A(.800, .070, 3.030), A(1.055, -.015, 2.490)
OUT = norm(A(.80, 0, .58))
HK = .58                                                    # hand scale
HD = norm(A(.20, -.10, -1.0))                               # along the metacarpals
HB = norm(A(1, -.10, .16) - HD * np.dot(A(1, -.10, .16), HD))   # back of the hand
HF = np.cross(HB, HD)
HF = -HF if HF[1] > 0 else HF                               # toward the index finger
KN = WR + HD * .44 * HK


def _hand_frame():
    F_ = {}
    for name, o, lens, rad, sp in (("index", (.180, -.005, .015), (.185, .135, .105), (.070, .064, .060, .052), .17), ("middle", (.060, .008, .035), (.205, .150, .110), (.072, .066, .062, .053), .05),
                                   ("ring", (-.062, .0, .020), (.185, .140, .105), (.070, .064, .060, .052), -.07), ("pinky", (-.178, -.016, -.015), (.150, .110, .095), (.062, .056, .053, .046), -.20)):
        b = KN + (HF * o[0] + HB * o[1] + HD * o[2]) * HK
        d = norm(HD + HF * sp - HB * .05)
        p = [b]
        for L in lens:
            p.append(p[-1] + d * L * HK)
        F_[name] = (np.array(p), np.array(rad) * HK, d)
    return F_


FING = _hand_frame()
_TB = WR + (HD * .12 + HF * .13 - HB * .04) * HK
_td = norm(HD * .70 + HF * .66 - HB * .26)
THUMB = np.array([_TB, _TB + _td * .20 * HK, _TB + _td * .37 * HK, _TB + _td * .50 * HK])
TR = np.array((.098, .078, .070, .060)) * HK


def arm_field():
    f, M = Sculpt(), True
    h = HK
    fa = WR - EL
    f.add(Cone(SH, EL, .108, .080), 0)
    f.add(Cone(EL, EL + fa * .5, .084, .082), .04)
    f.add(Cone(EL + fa * .45, WR, .078, .058), .04, M)
    k = .016
    dl = norm(EL - SH)
    R = frame(dl, OUT)
    f.add(Ell(SH + A(.030, -.005, -.005), (.140, .135, .185), R), .03, M)                      # deltoid
    f.add(Ell(SH + A(.012, -.070, -.020), (.110, .080, .165), R), k, M)
    f.add(Ell(SH + A(.012, .070, -.020), (.110, .080, .165), R), k, M)
    f.add(spindle(SH + A(.060, -.055, -.095), EL + A(-.030, -.045, .050), .078, .074, A(0, 1, 0), 1.10), k, M)      # biceps
    f.add(spindle(SH + A(.120, .025, -.085), EL + A(.035, .030, .075), .070, .070, A(0, 1, 0), 1.10), k, M)          # triceps, outer
    f.add(spindle(SH + A(.030, .055, -.100), EL + A(-.030, .050, .060), .074, .070, A(0, 1, 0), 1.10), k, M)         # triceps, long
    f.add(Ell(EL + A(.014, .060, .0), (.040, .040, .055)), .03, M)
    f.add(spindle(EL + A(.030, -.048, .085), EL + fa * .80 + A(.016, -.022, 0), .066, .062, A(0, 1, 0), 1.06), k, M)
    f.add(spindle(EL + A(.046, .020, .030), EL + fa * .88 + A(.022, .012, 0), .058, .052, A(0, 1, 0), 1.06), k, M)
    f.add(spindle(EL + A(-.036, -.022, .010), EL + fa * .80 + A(-.018, -.006, 0), .070, .060, A(0, 1, 0), 1.06), k, M)
    f.add(Ell(WR + HB * .030 - HF * .030, (.024, .024, .030)), .02, M)                          # wrist bone
    f.add(Ell(WR + HD * .02 * h, (.118 * h * 1.02, .102 * h, .10 * h), frame(HD, HF)), .03)
    f.add(Ell(WR + HD * .25 * h, (.238 * h, .100 * h, .285 * h), frame(HD, HF), 2.6), .025, M)
    f.add(Ell(WR + (HD * .27 - HB * .05 - HF * .12) * h, (.105 * h, .078 * h, .195 * h), frame(HD, HF)), .025)
    for n, (p, r, d) in FING.items():
        a = WR + HD * .10 * h + (p[0] - KN) @ HF * HF * .55 + HB * .050 * h
        f.add(Cone(a, p[0] + HB * .020 * h, .017 * h, .027 * h), .020)                          # tendon
        f.add(Ell(p[0] + HB * .012 * h, (r[0] * 1.03, r[0] * 1.05, r[0] * 1.15), frame(HD, HF)), .012, M)
        for i in range(3):
            a, b = p[i], p[i + 1]
            L = b - a
            f.add(spindle(a + L * .02, b - L * .02, r[i] * 1.03, r[i], HF, 1.26, 2.6), .007, M)
            f.add(Cone(a, b, r[i] * .86, r[i + 1] * .86), .007)
            if i:
                f.add(Ell(a + HB * r[i] * .18, (r[i] * 1.0, r[i] * .98, r[i] * .62), frame(L, HF)), .007, M)
        f.add(Ell(p[3] - d * .012, (r[3] * 1.10, r[3] * 1.03, r[3] * 1.25), frame(d, HF)), .008)
        nb = norm(HB - d * (HB @ d))
        f.add(Ell(p[3] - d * .006 + nb * r[3] * .80, (r[3] * .68, r[3] * .30, r[3] * .88), frame(d, HF), 3.0), .003)
    t = THUMB
    f.add(spindle(t[0] - _td * .05, t[1] + _td * .03, .100 * h, .088 * h, HF, 1.2), .035, M)
    f.add(Cone(WR + (HD * .31 + HF * .14) * h, t[1], .045 * h, .05 * h), .05)
    for i in (1, 2):
        a, b = t[i], t[i + 1]
        f.add(spindle(a, b, TR[i] * 1.04, TR[i], HF, 1.26, 2.6), .007, M)
        f.add(Cone(a, b, TR[i] * .88, TR[i + 1] * .88), .007)
        f.add(Ell(a, (TR[i] * 1.03, TR[i] * 1.03, TR[i] * .7), frame(b - a, HF)), .007, M)
    f.add(Ell(t[3], np.array((.062, .056, .072)) * h, frame(_td, HF)), .008)
    nb = norm(THUMB_NAIL - _td * (THUMB_NAIL @ _td))
    f.add(Ell(t[3] + nb * TR[3] * .80, (TR[3] * .72, TR[3] * .30, TR[3] * .92), frame(_td, np.cross(nb, _td)), 3.0), .003)
    return f


THUMB_NAIL = norm(HF * .55 + HB * .85 - HD * .2)


class Cage:
    def __init__(s):
        s.V, s.F = [], []

    def v(s, p):
        s.V.append(np.asarray(p, float))
        return len(s.V) - 1

    def extrude(s, ring, rings):
        for R in rings:
            nr = [s.v(p) for p in R]
            n = len(ring)
            for i in range(n):
                s.F.append((ring[i], ring[(i + 1) % n], nr[(i + 1) % n], nr[i]))
            ring = nr
        return ring


def flat_ring(c, w, t, hw, ht, m, sq=0.0):
    P = []
    for sgn in (1, -1):
        for i in range(m + 1):
            u = (1 - 2 * i / m) * sgn
            ang = np.pi * (i + .5) / (m + 1)
            x = u * sq + np.cos(ang) * sgn * (1 - sq)
            y = sgn * sq + np.sin(ang) * sgn * (1 - sq)
            P.append(c + w * x * hw + t * y * ht)
    return P


def bend_digit(V, p, r, axis, ang, sel, zone=.95):
    """bend a straight digit along smooth arcs. p: joints, axis: rotation axis, ang: angle at each joint."""
    d = norm(p[1] - p[0])
    L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    q = V[sel] - p[0]
    s = q @ d
    off = q - s[:, None] * d
    S_ = np.linspace(-.5 * L[-1], 1.4 * L[-1], 700)
    th = np.zeros_like(S_)
    for i, a in enumerate(ang):
        z = r[i] * zone
        th += a * smooth(L[i] - z, L[i] + z, S_)
    ax = norm(axis)
    side = np.cross(ax, d)
    dirs = np.cos(th)[:, None] * d + np.sin(th)[:, None] * side
    C = np.cumsum(dirs, 0) * (S_[1] - S_[0])
    C -= np.stack([np.interp(0, S_, C[:, i]) for i in range(3)])
    C += 0
    t = np.interp(s, S_, th)
    c = np.stack([np.interp(s, S_, C[:, i]) for i in range(3)], 1)
    # rotate the offset about the axis
    oa = (off @ ax)[:, None] * ax
    op = off - oa
    rot = oa + op * np.cos(t)[:, None] + np.cross(ax, op) * np.sin(t)[:, None]
    out = V.copy()
    out[sel] = p[0] + c + rot
    return out


def digit_masks(V):
    """which vertices belong to which digit (straight rest pose)."""
    names = list(FING)
    D = []
    for n in names:
        p, r, d = FING[n]
        D.append(Wire(np.r_[[p[0] - d * .03], p[1:] + 0], r.mean())(V))
    D.append(Wire(THUMB[1:] - _td * .02, TR.mean())(V))
    D = np.array(D)
    own = D.argmin(0)
    sel = {}
    for i, n in enumerate(names):
        p, r, d = FING[n]
        sel[n] = np.where((own == i) & ((V - p[0]) @ d > -r[0] * 1.0) & ((V - KN) @ HD > -.05))[0]
    sel["thumb"] = np.where((own == 4) & ((V - THUMB[1]) @ _td > -TR[1]) & (D[4] < .035))[0]
    return sel


def pose_hand(V, curl, thumb):
    sel = digit_masks(V)
    out = V.copy()
    for n in FING:
        p, r, d = FING[n]
        ax = np.cross(d, -HB)
        out2 = bend_digit(V, p, r, ax, curl[n], sel[n])
        out[sel[n]] = out2[sel[n]]
    (a1, a2), ax_mix = thumb
    ax = norm(np.cross(_td, norm(-HB * ax_mix[0] - HF * ax_mix[1] + HD * ax_mix[2])))
    base = THUMB[1:]
    out2 = bend_digit(V, base, TR[1:], ax, (a1, a2), sel["thumb"], 1.0)
    out[sel["thumb"]] = out2[sel["thumb"]]
    return out


FIST = dict(index=(1.45, 1.72, .95), middle=(1.48, 1.72, .95), ring=(1.52, 1.72, .95), pinky=(1.56, 1.70, .95))
RELAX = dict(index=(.22, .38, .24), middle=(.34, .46, .30), ring=(.44, .52, .32), pinky=(.48, .55, .34))


def arm():
    f = arm_field()
    c, m = Cage(), 4
    ua, fa = norm(EL - SH), norm(WR - EL)
    st = [(SH - ua * .135, ua, .055, .055), (SH - ua * .09, ua, .11, .11), (SH, ua, .135, .135), (SH + ua * .10, ua, .135, .13), (SH + ua * .20, ua, .12, .115), (SH + ua * .30, ua, .11, .105), (SH + ua * .40, ua, .10, .10),
          (SH + ua * .50, ua, .095, .095), (EL - ua * .07, ua, .09, .09), (EL, norm(ua + fa), .09, .09), (EL + fa * .07, fa, .09, .09), (EL + fa * .16, fa, .095, .09), (EL + fa * .26, fa, .09, .085), (EL + fa * .36, fa, .08, .075),
          (EL + fa * .46, fa, .07, .065), (WR - fa * .05, fa, .066, .056), (WR + HD * .01, norm(fa + HD), .066, .055)]
    ring = None
    for i, (p, d, rw, rt) in enumerate(st):
        w = norm(HF - d * (HF @ d))
        t = np.cross(d, w)
        t = -t if t @ HB < 0 else t
        R = flat_ring(p, w, t, rw, rt, m, 0.0 if i < 14 else .3)
        if ring is None:
            ring = first = [c.v(q) for q in R]
        else:
            ring = c.extrude(ring, [R])
    palm, h = [], HK
    for u, w, th in ((.12, .17, .085), (.25, .23, .09), (.40, .242, .080)):
        r2 = c.extrude(ring, [flat_ring(WR + HD * u * h, HF, HB, w * h, th * h, m, .8)])
        palm.append((ring, r2))
        ring = r2
    n = 2 * (m + 1)
    for i, name in enumerate(FING):
        p, r, d = FING[name]
        base = [ring[i], ring[i + 1], ring[n - 2 - i], ring[n - 1 - i]]
        R = []
        L = np.linalg.norm(np.diff(p, axis=0), axis=1)
        sts = []
        for j in range(3):
            for u in ((.22, .52, .84) if j == 0 else (.14, .5, .86)):
                sts.append((p[j] + (p[j + 1] - p[j]) * u, r[j] + (r[j + 1] - r[j]) * u))
        sts.append((p[3] + d * r[3] * .75, r[3] * .7))
        w = norm(HF - d * (HF @ d))
        t = np.cross(d, w)
        t = -t if t @ HB < 0 else t
        for q, rr in sts:
            R.append([q + w * rr + t * rr, q - w * rr + t * rr, q - w * rr - t * rr, q + w * rr - t * rr])
        c.F.append(tuple(c.extrude(base, R)))
    a, b = palm[1]
    base = [a[n - 1], b[n - 1], b[n - 2], a[n - 2]]
    for k_, fc in enumerate(c.F):
        if set(fc) == set(base):
            del c.F[k_]
            break
    R, pts = [], THUMB
    sts = [(pts[0] + (pts[1] - pts[0]) * .8, TR[1] * 1.05)] + [(pts[i] + (pts[i + 1] - pts[i]) * u, TR[i]) for i in (1, 2) for u in (.14, .5, .86)] + [(pts[3] + _td * .022, TR[3] * .7)]
    w0 = norm(c.V[b[n - 1]] - c.V[a[n - 1]])
    t0 = c.V[a[n - 1]] - c.V[a[n - 2]]
    for q, rr in sts:
        t = norm(t0 - _td * (t0 @ _td))
        w = np.cross(_td, t)
        w = -w if w @ w0 < 0 else w
        R.append([q - w * rr + t * rr, q + w * rr + t * rr, q + w * rr - t * rr, q - w * rr - t * rr])
    c.F.append(tuple(c.extrude(base, R)))
    r0 = first[::-1]
    for i in range(m):
        c.F.append((r0[i], r0[i + 1], r0[n - 2 - i], r0[n - 1 - i]))
    V, F, uv = sculpt(f, np.array(c.V), c.F, 3, first=14, relax_it=3)
    cr = f(V, crease=True)[1]
    return V, F, uv, cr


# ------------------------------------------------------------------ LEG (+x side)
HIP, KNEE, ANK = A(.250, -.110, 2.420), A(.600, -.030, 1.360), A(.925, .190, .400)
FK = 1.13                                                   # foot scale
FD = norm(A(.44, -.90, 0))                                  # foot direction
FS = norm(A(-.90, -.44, 0))                                 # toward the big toe
UP = A(0, 0, 1)
SOLE = .100
G0 = ANK * A(1, 1, 0)
TL = norm(FS * .27 + FD * .10)
TOES = []
for off, L, r, back in ((.126, .165, .056, .0), (.042, .150, .041, .004), (-.030, .135, .038, .026), (-.094, .118, .035, .058), (-.150, .095, .033, .100)):
    _b = G0 + (FD * (.36 - back) + FS * off) * FK + UP * (SOLE + (r + .018) * FK)
    TOES.append((np.array([_b, _b + (FD + FS * off * -.25) * L * .55 * FK + UP * .014, _b + (FD + FS * off * -.4) * L * FK - UP * .012]), r * FK))


def leg_field():
    f, M = Sculpt(), True
    f.add(Cone(HIP, KNEE, .185, .100), 0)
    f.add(Cone(KNEE, ANK, .102, .066), .04, M)
    k = .022
    ax = lambda t: KNEE + (ANK - KNEE) * t
    f.add(spindle(HIP + A(.05, -.09, .0), KNEE + A(.0, -.050, .09), .110, .090, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(.10, .0, .0), KNEE + A(.055, -.015, .07), .095, .095, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(-.04, -.03, -.15), KNEE + A(-.055, -.025, .03), .090, .085, A(1, 0, 0), 1.05), k, M)
    f.add(spindle(HIP + A(.03, .09, .0), KNEE + A(.02, .060, .0), .120, .090, A(1, 0, 0), 1.05), k, M)
    f.add(Ell(KNEE + A(-.006, -.082, .0), (.056, .036, .064)), .016, M)                          # knee cap
    f.add(Cone(KNEE + A(.004, -.066, -.055), KNEE + A(.040, -.040, -.170), .024, .020), .035, M)
    f.add(Ell(KNEE + A(-.062, -.030, -.030), (.036, .050, .066)), .018, M)
    f.add(Ell(KNEE + A(.064, -.026, -.040), (.036, .050, .066)), .018, M)
    f.add(spindle(ax(.02) + A(-.052, .045, 0), ax(.64) + A(-.034, .044, 0), .098, .126, A(1, 0, 0), 1.05), .016, M)     # calf, inner head
    f.add(spindle(ax(.02) + A(.052, .045, 0), ax(.58) + A(.034, .044, 0), .092, .120, A(1, 0, 0), 1.05), .016, M)      # calf, outer head
    f.add(spindle(ax(.08) + A(.064, -.010, 0), ax(.82) + A(.036, .012, 0), .056, .078, A(1, 0, 0), 1.05), .018, M)
    f.add(spindle(ax(.08) + A(.020, -.060, 0), ax(.88) + A(.006, -.026, 0), .058, .052, A(1, 0, 0), 1.05), .018, M)    # shin
    f.add(Cone(ax(.50) + A(0, .052, 0), ANK + A(0, .070, -.10), .030, .034), .05)                                # achilles
    f.add(Ell(ANK + A(-.060, -.020, .020), (.028, .038, .040)), .018, M)
    f.add(Ell(ANK + A(.060, .012, -.006), (.028, .038, .040)), .018, M)
    g, q = G0, FK
    f.add(Ell(g - FD * .045 * q + UP * (SOLE + .086 * q), (.092 * q, .116 * q, .092 * q), frame(UP, FS), 2.2), .09)                  # heel
    f.add(Cone(ANK + A(0, .035, .02), g - FD * .075 * q + UP * (SOLE + .10 * q), .062, .086 * q), .06)
    f.add(Cone(ANK - UP * .03, g + (FD * .27 + FS * .03) * q + UP * (SOLE + .078 * q), .078, .056 * q), .05, M)
    f.add(Cone(ANK - UP * .08 - FS * .03, g + (FD * .22 - FS * .085) * q + UP * (SOLE + .060 * q), .066, .048 * q), .04)
    f.add(Ell(g + (FD * .185 + FS * .008) * q + UP * (SOLE + .056 * q), (.178 * q, .155 * q, .062 * q), frame(UP, TL), 2.6), .03, M)
    for p, r in TOES:
        a = g + (FD * .12) * q + FS * ((p[0] - g) @ FS * .5) + UP * (SOLE + .150 * q)
        f.add(Cone(a, p[0] + UP * r * .5, .011, .015), .022)
        f.add(Cone(p[0] - FD * .10, p[1], r * .98, r * .90), .014, M)
        f.add(Ell(p[1], (r * 1.04, r * 1.0, r * .8), frame(p[1] - p[0], FS)), .007, M)
        f.add(Ell(p[2], (r * 1.12, r * 1.02, r * 1.28), frame(p[2] - p[1], FS)), .007, M)
        d = norm(p[2] - p[1])
        nb = norm(UP - d * (UP @ d))
        f.add(Ell(p[2] + d * r * .30 + nb * r * .80, (r * .74, r * .30, r * .74), frame(d, FS), 3.0), .003)
    f.cut(Ell(g + UP * (SOLE - 5.0), (5, 5, 5), None, 40.0), .010)
    return f


def leg():
    f = leg_field()
    c, m, n, g, q = Cage(), 5, 12, G0, FK
    ring = None
    st = []
    for z, rw, rt in ((2.30, .17, .17), (2.14, .18, .18), (1.98, .165, .165), (1.82, .15, .15), (1.66, .13, .13), (1.53, .115, .115), (1.44, .11, .105), (1.36, .108, .10), (1.28, .108, .10), (1.20, .112, .11),
                      (1.10, .118, .12), (1.00, .116, .12), (.90, .105, .11), (.80, .09, .095), (.70, .078, .082), (.60, .070, .074), (.50, .070, .074)):
        p = HIP + (KNEE - HIP) * (HIP[2] - z) / (HIP[2] - KNEE[2]) if z > KNEE[2] else KNEE + (ANK - KNEE) * (KNEE[2] - z) / (KNEE[2] - ANK[2])
        st.append((p + A(0, .02 if .6 < z < 1.3 else 0, 0), rw, rt))
    for p, rw, rt in st:
        tw = np.clip((1.38 - p[2]) / .9, 0, 1)
        t = norm(A(0, -1, 0) * (1 - tw) + FD * tw)
        w = np.cross(UP, t)
        w = -w if w @ FS < 0 else w
        R = flat_ring(p, w, t, rw, rt, m)
        if ring is None:
            ring = first = [c.v(v) for v in R]
        else:
            ring = c.extrude(ring, [R])
    for topd, toph, botd, both, w, sq in ((.075, .300, -.165, .21, .078, .1), (.110, .268, -.125, .085, .090, .3), (.160, .230, .0, 0, .108, .5), (.212, .195, .10, 0, .130, .7), (.260, .160, .20, 0, .160, .85), (.305, .135, .285, 0, .182, 1.0)):
        a = g + FD * topd * q + UP * (toph * q + SOLE * .6)
        b = g + FD * botd * q + UP * (both * q + SOLE)
        ring = c.extrude(ring, [flat_ring((a + b) / 2, norm(FS * (1 - sq) + TL * sq), (a - b) / 2, w * q, 1.0, m, sq)])
    for i in range(5):
        p, r = TOES[i]
        base = [ring[i], ring[i + 1], ring[n - 2 - i], ring[n - 1 - i]]
        R = []
        for v, rr, d in ((p[0] + FD * .01, r, p[1] - p[0]), ((p[0] + p[1]) / 2, r, p[1] - p[0]), (p[1], r, p[2] - p[0]), ((p[1] + p[2]) / 2, r, p[2] - p[1]), (p[2] + norm(p[2] - p[1]) * r * .5, r * .9, p[2] - p[1]), (p[2] + norm(p[2] - p[1]) * r * 1.1, r * .6, p[2] - p[1])):
            d = norm(d)
            w = norm(FS - d * (FS @ d))
            t = np.cross(d, w)
            t = -t if t[2] < 0 else t
            R.append([v + w * rr + t * rr, v - w * rr + t * rr, v - w * rr - t * rr, v + w * rr - t * rr])
        c.F.append(tuple(c.extrude(base, R)))
    r0 = first[::-1]
    for i in range(m):
        c.F.append((r0[i], r0[i + 1], r0[n - 2 - i], r0[n - 1 - i]))
    V, F, uv = sculpt(f, np.array(c.V), c.F, 3, first=14)
    return V, F, uv, f(V, crease=True)[1]


def slim(V, a, b, c, t1, amount):
    """pull the limb a-b-c toward its axis, fading out at parameter t1 of the second bone."""
    d1, d2 = b - a, c - b
    t = np.clip((V - a) @ d1 / (d1 @ d1), -.3, 1)
    u = np.clip((V - b) @ d2 / (d2 @ d2), 0, 1)
    up = np.where(u > 0, 1, 0)
    ax = np.where(up[:, None] > 0, b + u[:, None] * d2, a + t[:, None] * d1)
    k = amount * (1 - smooth(t1 - .16, t1, np.where(up > 0, 1 + u, t)))
    return V + (ax - V) * k[:, None]


UP_ = A(0, 0, 1)


def build():
    out = {}
    V, F, uv, cr = torso()
    k = smooth(3.50, 3.62, V[:, 2]) * smooth(.24, .36, np.abs(V[:, 0]))                       # shoulder tops, under the jacket
    V = V - vnormals(V, F) * (.035 * k)[:, None]
    out["body"] = part((V, F, uv), crease=cr)
    V, F, uv, cr = arm()
    V = slim(V, SH, EL, WR, 1.24, .30)
    fist = pose_hand(V, FIST, ((.75, 1.05), (.55, .55, .35)))
    rel = pose_hand(V, RELAX, ((.15, .30), (.8, .2, .2)))
    # a pad of flesh closes the little window between thumb and index when the fist is clenched;
    # in the open poses it hides inside the palm
    ry = np.radians(28)
    right, view = A(np.cos(ry), np.sin(ry), 0), A(-np.sin(ry), np.cos(ry), 0)
    o = A(1.09, 0, 2.262) - right * .107
    q = fist - o
    near = np.hypot(q @ right, q[:, 2]) < .034
    dep = np.percentile(q[near] @ view, 12)
    pv, pf = cube_sphere(6)
    pv = pv * [.040, .030, .036]
    home = pv * .25 + WR + HD * .26 * HK
    spot = np.argmin(np.linalg.norm(V - (WR + HB * .1 * HK + HD * .1 * HK), axis=1))
    fi = next(i for i, f_ in enumerate(F) if spot in f_)
    cuv = np.asarray(uv).reshape(-1, 4, 2)[fi].mean(0)
    nv = len(V)
    uv = np.concatenate([np.asarray(uv), np.tile(cuv, (len(pf) * 4, 1)) + np.tile([[0, 0], [1e-4, 0], [1e-4, 1e-4], [0, 1e-4]], (len(pf), 1))])
    F = [tuple(f_) for f_ in F] + [tuple(int(i) + nv for i in f_) for f_ in pf]
    cr = np.r_[cr, np.zeros(len(pv))]
    fist, rel, V = np.r_[fist, pv @ np.stack([right, view, UP_]) + o + view * (dep + .019)], np.r_[rel, home], np.r_[V, home]
    for n, sg in (("arm_L", 1), ("arm_R", -1)):
        g = (fist, F, uv) if sg > 0 else mirror(fist, F, uv)
        out[n] = part(g, crease=cr)
        out[n]["keys"] = dict(Hand_Relaxed=rel * [sg, 1, 1], Hand_Open=V * [sg, 1, 1])
    V, F, uv, cr = leg()
    V = slim(V, HIP, KNEE, ANK, .82, .34)
    out["leg_L"] = part((V, F, uv), crease=cr)
    out["leg_R"] = part(mirror(V, F, uv), crease=cr)
    return out
