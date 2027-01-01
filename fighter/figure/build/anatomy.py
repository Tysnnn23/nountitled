"""Torso, transformed arms with fists, bare legs with toes.  python anatomy.py [torso] [arm] [leg]"""
import sys
from kit import *

# ------------------------------------------------------------------ torso
def front(px):
    """panel pixels of the front view -> (|x|, z)"""
    return np.array([(abs(675 - u) / 100, (1208 - v) / 100) for u, v in px])


# creases traced on the front panel, left half:  points, depth, width of the pillow on each side
CREASES = [
    ([(474, 388), (512, 397), (556, 396), (604, 388), (644, 373), (664, 358), (674, 338)], .095, .10),         # under the chest
    ([(675, 246), (675, 300), (675, 345), (675, 372)], .10, .13),                                              # sternum
    ([(675, 372), (675, 440), (675, 505), (675, 552)], .085, .075), ([(675, 552), (675, 600), (675, 630)], .035, .05),
    ([(566, 440), (571, 452), (582, 461), (604, 463), (636, 455), (660, 448), (675, 440)], .075, .085),        # first row
    ([(562, 486), (568, 500), (580, 511), (604, 517), (636, 514), (662, 507), (675, 498)], .080, .085),        # second row
    ([(675, 556), (660, 561), (643, 569)], .050, .035),                                                        # fold of the navel
    ([(675, 250), (668, 240), (644, 229), (600, 225), (552, 221), (500, 216)], .060, .07),                     # collarbone shelf
    ([(565, 440), (556, 425), (556, 408)], .018, .10), ([(560, 488), (552, 476), (556, 462)], .022, .08),      # outer edge of the rows
    ([(545, 520), (520, 508), (500, 490), (484, 470)], .016, .06), ([(500, 440), (482, 452), (468, 470)], .020, .07), ([(520, 418), (494, 428), (474, 446)], .020, .07),
]


class Torso(Sculpt):
    def __call__(s, P, crease=False):
        P = np.asarray(P, float); d = super().__call__(P); x = np.abs(P[:, 0]); z = P[:, 2]
        near = (np.abs(d) < .5) & (P[:, 1] < -.2) & (z > 5.6) & (z < 10.3)
        if near.any():
            X, Z, e = x[near], z[near], np.zeros(near.sum()); w = np.clip((-P[near, 1] - .35) / .4, 0, 1)
            for pts, dep, wid in CREASES_:
                q = np.full(len(X), 9.); tp = np.ones(len(X))
                n = len(pts) - 1
                for i in range(n):
                    a, b = pts[i], pts[i + 1]; ab = b - a; t = np.clip(((X - a[0]) * ab[0] + (Z - a[1]) * ab[1]) / (ab @ ab), 0, 1)
                    r = np.hypot(X - a[0] - t * ab[0], Z - a[1] - t * ab[1]); m = r < q; q[m] = r[m]; u = (i + t) / n; tp[m] = np.minimum(1, (u[m] + .12) * 3.2)     # fades at the open end
                e = e + dep * tp * np.exp(-(np.sqrt(q * q + 2.5e-4) - .0158) / wid)
            d = d.copy(); d[near] += np.minimum(e, .13) * w
        return d


CREASES_ = [(front(p), d, w) for p, d, w in CREASES]


def torso_field():
    f = Torso(mirror=True)
    f.add(Ell((0, -.40, 7.12), (2.19, 1.55, 1.74), p=2.15), 0)                                     # belly barrel
    f.add(Ell((0, -.42, 6.05), (2.03, 1.36, 1.20), p=2.3), .45)
    f.add(Ell((0, .10, 8.55), (2.30, 1.60, 1.60), p=2.3), .55)                                    # rib cage
    f.add(Ell((0, -.30, 5.55), (1.70, 1.05, .62), p=2.5), .3)                                     # pelvis, hidden by the shorts
    f.add(Cone((0, .55, 9.45), (2.35, .95, 9.20), .78, .80), .55)                                 # shoulder girdle
    f.add(Ell((1.32, 1.02, 8.10), (1.05, .78, 1.45), frame(A(.12, .05, 1), A(1, .3, 0))), .35)    # latissimus
    f.add(Cone((.40, .62, 5.9), (.44, 1.40, 8.2), .34, .42), .30)                                # erectors
    f.add(Ell((.95, 1.38, 9.1), (.80, .50, .80)), .30)                                            # scapula
    # neck, trapezius, clavicle
    f.add(Cone((0, .12, 9.50), (0, -.10, 10.50), .72, .455), .18)
    f.add(Cone((.34, .62, 10.14), (1.75, .84, 9.50), .34, .42), .14)
    f.add(Cone((.44, -.06, 10.45), (.12, -.78, 9.72), .120, .085), .08)                             # sternomastoid
    f.add(Cone((.20, -.76, 9.72), (1.9, .05, 9.68), .10, .18), .18)                              # clavicle
    f.cut(Ell((0, -.95, 9.86), (.12, .18, .12)), .12)                                            # jugular notch
    # chest: flat at the top, full at the bottom
    f.add(Ell((1.00, -.74, 8.86), (1.10, .80, 1.02), frame(A(-.04, .52, 1), A(1, .26, 0)), 2.3), .16)
    f.add(Ell((1.00, -.96, 8.60), (1.00, .74, .58), frame(A(-.05, .10, 1), A(1, .24, 0)), 2.2), .30)
    f.add(Ell((1.475, -1.665, 8.42), (.075, .05, .07)), .03)                                      # nipple
    # abdominal wall: two rows, then a smooth lower belly.  The creases are traced (CREASES)
    f.add(Ell((.560, -1.42, 7.86), (.66, .40, .42), frame(A(0, .13, 1), A(1, .12, .05)), 2.3), .20)
    f.add(Ell((.580, -1.58, 7.30), (.68, .38, .42), frame(A(0, .03, 1), A(1, .14, .04)), 2.3), .20)
    f.add(Ell((.52, -1.52, 6.52), (.80, .38, .66), frame(A(0, -.08, 1), A(1, .14, 0))), .25)
    f.cut(Ell((0, -2.02, 6.53), (.040, .14, .045)), .05)                                          # navel
    # spine furrow
    f.cut(Wire([(0, 1.12, 5.6), (0, 1.34, 6.4), (0, 1.84, 7.4), (0, 2.08, 8.6), (0, 2.02, 9.6)], [.07, .08, .09, .09, .05]), .22)
    return f


# ------------------------------------------------------------------ arm (character's left)
AX = A(3.90, 1.45, 7.55), A(4.28, 1.20, 5.45)            # forearm axis
UX = A(2.80, 1.00, 9.10), A(3.62, 1.42, 7.55)             # upper-arm axis


def pad(p, along, around, thick, ax=AX, tilt=0.0, pw=2.0):
    """muscle segment: ellipsoid sitting under surface point p, long axis along the limb (tilted in the tangent plane)."""
    p = A(*p); d = norm(ax[1] - ax[0]); q = ax[0] + d * ((p - ax[0]) @ d); n = norm(p - q); s = np.cross(d, n)
    z = d * np.cos(tilt) + s * np.sin(tilt)
    R = np.stack([np.cross(z, n), n, z])
    return Ell(p - n * thick, (around, thick, along), R, pw)


def arm_cells():
    F = [
        pad((4.96, .86, 6.56), 1.00, .74, .64, tilt=.10),               # big front-lateral belly
        pad((4.90, 2.02, 6.90), .62, .46, .50),
        pad((4.96, 1.92, 6.00), .52, .50, .50, tilt=-.3),
        pad((4.55, 2.46, 6.42), .92, .40, .50),
        pad((3.92, 2.56, 6.46), .62, .56, .50, tilt=.35),
        pad((3.62, 2.34, 7.06), .30, .58, .42, tilt=.2),
        pad((3.02, 1.70, 6.62), .84, .46, .48),
        pad((3.10, .92, 6.42), .80, .44, .48),
        pad((3.92, .32, 6.24), .34, .66, .46, tilt=.55),               # diagonal segment at the front
        pad((3.62, .42, 6.92), .44, .46, .46, tilt=.4),
        pad((3.66, .55, 5.78), .30, .48, .40),
        pad((4.55, .48, 5.62), .28, .50, .38, tilt=-.3),
        pad((5.06, 1.20, 5.66), .32, .40, .38),
        pad((4.60, 2.05, 5.60), .32, .44, .40),
        pad((3.70, 1.95, 5.64), .34, .50, .40),
        pad((3.32, 1.20, 5.66), .32, .42, .38),
    ]
    E = [
        pad((4.55, .58, 7.52), .28, .60, .46, tilt=.25),               # elbow roll, front
        pad((4.76, 1.46, 7.60), .27, .50, .46, tilt=-.25),
        pad((4.34, 2.24, 7.52), .40, .44, .46),                        # round elbow point
        pad((3.62, 2.40, 7.62), .30, .36, .44),
        pad((2.98, 1.66, 7.30), .34, .52, .44),
    ]
    U = [
        pad((3.30, .32, 7.96), .70, .74, .68, UX, .15),                # biceps
        pad((4.34, 1.06, 8.12), .60, .78, .66, UX, -.10),
        pad((4.20, 2.02, 8.08), .56, .42, .58, UX),                    # lateral triceps head
        pad((3.68, 2.40, 8.08), .62, .60, .62, UX),
        pad((2.78, 1.95, 7.92), .74, .60, .60, UX),
        pad((2.52, 1.02, 7.90), .62, .48, .55, UX),
    ]
    return F, E, U


# fist frame: a = towards the knuckles, b = out of the back of the hand, t = thumb side
HC = A(4.19, 1.00, 4.77); HS = .96
_a = norm(A(.02, -.10, -1)); _b = norm(A(.80, -.60, 0)); _b = norm(_b - _a * (_a @ _b)); _t = np.cross(_a, _b)
if _t[1] > 0: _t = -_t
HR = np.stack([_t, _b, _a])                                # rows: local axes


def H(t, b, a): return HC + HR.T @ A(t, b, a) * HS


def fist_cells():
    """all radii below are for a unit hand; HS scales the whole fist."""
    P, K, D = [], [], []
    # back of the hand: four metacarpal pads that fan out from the wrist
    P += [Ell(H(-.16, .16, -.10), A(.74, .44, .68) * HS, HR, 2.5), Ell(H(.60, .12, -.10), A(.36, .38, .66) * HS, HR, 2.4)]      # broad plate and index-side plate
    P.append(spindle(H(.55, -.42, -.50), H(.60, -.38, .25), .42, .36, HR[0], 1.25))          # thenar mass
    P.append(spindle(H(-.45, -.35, -.55), H(-.50, -.35, .30), .42, .40, HR[0], 1.2))         # heel of the hand
    for t, a, r, l in ((.64, .50, .265, 1.0), (.215, .58, .275, 1.04), (-.215, .54, .265, 1.0), (-.60, .42, .235, .88)):
        a -= .07; m = H(t, .36, a); p = H(t * .97, .06, a + .46 * l); q = H(t * .93, -.50, a + .38 * l); e = H(t * .92, -.60, a - .10 * l)
        K.append(Ell(m + HR[1] * .07, (r * 1.02,) * 3))
        d = lambda u, v, s, e=0: Cone(u + (v - u) * (.10 + e), v - (v - u) * .08, r * s, r * s * .97)
        D += [d(m, p, .98, .12), d(p, q, .97), d(q, e, .92)]
    th = [H(.62, .02, -.50), H(.90, -.20, -.02), H(.90, -.56, .38), H(.50, -.86, .60)]
    D += [Cone(th[0], th[1] - (th[1] - th[0]) * .08, .33, .315), Cone(th[1] + (th[2] - th[1]) * .08, th[2] - (th[2] - th[1]) * .06, .30, .275), Cone(th[2] + (th[3] - th[2]) * .08, th[3], .27, .225)]
    for c in P + K + D:
        if isinstance(c, Ell): c.r = c.r * (1 if c in P[:2] else HS if c not in P else A(HS, HS, 1))           # palm spindles already carry the scaled length
        else: c.ra *= HS; c.rb *= HS
    return P, K, D


# swollen cells that cover the arm: angle around the limb (0 front, 90 outer side, 180 back, 270 body side), height, size
CELLS = [(36, 6.56, .37), (92, 6.56, .42), (136, 6.76, .20), (182, 6.32, .32), (168, 6.95, .12), (224, 6.66, .22), (270, 6.50, .24), (312, 6.46, .20), (352, 6.20, .20), (340, 6.92, .14), (60, 7.12, .05), (112, 7.15, .04),
         (22, 5.70, .12), (66, 5.58, .10), (126, 5.84, .18), (185, 5.56, .18), (240, 5.74, .14), (290, 5.66, .14), (335, 5.60, .13),
         (58, 7.58, .14), (105, 7.62, .15), (152, 7.52, .18), (198, 7.50, .12), (240, 7.44, .14), (288, 7.46, .16), (12, 7.50, .14),
         (28, 8.20, .30), (342, 8.06, .22), (84, 8.40, .28), (134, 8.16, .20), (184, 8.22, .24), (236, 8.16, .22), (290, 8.24, .22), (60, 9.05, .2), (150, 9.05, .2), (240, 9.05, .2), (330, 9.05, .2)]
AXIS = A([4.26, 1.14, 5.3], [4.20, 1.26, 5.9], [4.02, 1.38, 6.55], [3.88, 1.45, 7.3], [3.50, 1.38, 8.0], [3.10, 1.20, 8.7], [2.72, 1.02, 9.3])


def seeds():
    out = []
    for g, z, w in CELLS:
        c = np.array([np.interp(z, AXIS[:, 2], AXIS[:, k]) for k in range(3)]); g = np.radians(g); out.append((*(c + .92 * A(np.sin(g), -np.cos(g), 0)), w))
    n = len(out)
    for t, b, a, w in ((.52, .50, -.22, .14), (.02, .56, .02, .20), (-.52, .48, -.02, .14), (.05, .5, -.75, .06)): out.append((*H(t, b, a), w))
    return np.array(out), n


class Arm(Sculpt):
    """smooth limb covered in swollen cells; `edge` is the distance to the nearest groove between two cells."""
    def __init__(s, core_only=False):
        super().__init__(False)
        F, E, U = arm_cells(); P, K, D = fist_cells()
        s.core = [Cone(UX[0], A(3.45, 1.35, 8.0), .62, .86), Cone(A(3.5, 1.38, 8.0), A(3.88, 1.45, 7.3), .80, .84), Ell((4.02, 1.38, 6.55), (.98, 1.05, 1.15)),
                  Cone((4.20, 1.26, 5.9), (4.26, 1.14, 5.35), .78, .66)]
        s.S, s.ns = seeds()
        s.hcore = [Ell(H(0, .0, -.05), A(.78, .52, .66) * HS, HR, 2.6), Ell(H(0, -.32, .42), A(.70, .34, .44) * HS, HR, 2.4), Ell(H(.50, -.22, .30), A(.34, .36, .52) * HS, HR, 2.4), Ell(H(-.32, -.46, .18), A(.46, .30, .52) * HS, HR, 2.3)]
        s.seg = F + E + U; s.hand = P + K + D; s.nk = (len(P), len(K))

    def parts(s, P):
        return np.stack([c(P) for c in s.seg], 1), np.stack([c(P) for c in s.hand], 1)

    def cells(s, P, lo, hi):
        """distance to the nearest border of a warped cell pattern (half of second nearest minus nearest)."""
        W = P + .10 * np.stack([np.sin(P[:, 2] * 3.1 + 1.7 * P[:, 1]), np.sin(P[:, 0] * 2.7 + 2.3 * P[:, 2] + 1), np.sin(P[:, 0] * 3.3 - 2.1 * P[:, 1] + 2)], 1)
        D = np.stack([np.sqrt(((W - q[:3]) ** 2 * [1, 1, .62]).sum(1)) - q[3] for q in s.S[lo:hi]], 1); D = np.partition(D, 1, 1); return (D[:, 1] - D[:, 0]) * .5

    def __call__(s, P, crease=False):
        P = np.asarray(P, float); d = np.full(len(P), 1e3); pil = lambda e, w: 1 - np.clip(1 - e / w, 0, 1) ** 2.4
        for i, c in enumerate(s.core): d = smin(d, c(P), .25 if i else 0)
        a, h = s.parts(P)
        for i in range(a.shape[1]): d = smin(d, a[:, i] + .05, .16)
        ec = s.cells(P, 0, s.ns); d = d + .060 - .165 * pil(ec, .30)
        g = np.full(len(P), 1e3)
        for c in s.hcore: g = smin(g, c(P), .1)
        for i in range(h.shape[1]): g = smin(g, h[:, i], .05)
        q = np.sort(h, 1); eh = q[:, 1] - q[:, 0]; T = (P - HC) @ HR.T / HS; bk = np.clip((T[:, 1] - .22) / .12, 0, 1) * np.clip((.42 - T[:, 2]) / .15, 0, 1); ev = s.cells(P, s.ns, len(s.S)); eh = np.minimum(eh, ev + .5 * (1 - bk))
        g = g + .030 * np.exp(-(eh / .07) ** 2) - .050 * pil(ev, .30) * bk; d = d + .11 * np.exp(-((P[:, 2] - 5.48) / .13) ** 2)
        e = np.minimum(np.where(d < g, ec, eh), np.abs(d - g) * .7); d = smin(d, g, .05)                       # the fist meets the forearm in one deep fold
        return (d, e) if crease else d

    def edge(s, P): return s(P, True)[1]


# ------------------------------------------------------------------ leg (character's left)
FO = A(2.49, .42, 0); _f = np.radians(27); FF = A(np.sin(_f), -np.cos(_f), 0); FS = A(np.cos(_f), np.sin(_f), 0)        # foot origin, forward, outer side
TOES = [(-.285, 1.13, 1.49, .172, .165), (-.02, 1.16, 1.47, .125, .118), (.165, 1.12, 1.40, .118, .112), (.325, 1.05, 1.29, .112, .106), (.465, .95, 1.16, .106, .100)]


def L(s, f, z): return FO + FS * s + FF * f + A(0, 0, z)


def leg_field():
    f = Sculpt()
    Z0 = .215                                                    # top of the sandal
    f.add(Cone((1.45, -.12, 4.75), (1.93, .12, 3.15), .80, .60), 0)                                 # thigh, hidden
    f.add(Cone((1.95, .22, 3.05), (2.08, .38, 1.95), .47, .345), .2); f.add(Cone((2.08, .38, 1.95), (2.27, .43, 1.25), .345, .285), .15); f.add(Cone((2.27, .43, 1.25), (2.44, .44, .72), .285, .31), .15)
    f.add(spindle((1.66, .36, 3.20), (1.90, .50, 1.75), .41, .46, (1, 0, 0), 1.0), .12)            # inner calf head, lower and fuller
    f.add(spindle((2.16, .34, 3.20), (2.22, .50, 1.90), .375, .44, (1, 0, 0), 1.0), .12)           # outer calf head
    f.add(spindle((2.16, -.10, 2.95), (2.26, .22, 1.40), .23, .21, (1, 0, 0), 1.05), .16)          # tibialis
    f.add(Cone((1.94, -.20, 2.75), (2.16, .12, 1.45), .13, .10), .16)                              # shin edge
    for w in ([(1.68, -.20, 2.95), (1.74, -.12, 2.5), (1.86, .02, 2.05), (2.02, .12, 1.7)], [(2.28, -.10, 2.9), (2.38, .04, 2.45), (2.42, .18, 2.0), (2.44, .28, 1.6)], [(1.93, .88, 3.0), (1.95, .97, 2.6), (2.04, .92, 2.2), (2.14, .80, 1.9)]):
        f.cut(Wire(w, [.02, .035, .03, .01]), .10)                                                     # lines between shin, calf heads
    f.add(Ell((1.93, -.36, 3.08), (.27, .20, .30)), .12)                                            # kneecap
    f.add(Ell((1.95, -.30, 2.72), (.15, .12, .17)), .12)
    f.add(Ell((1.66, -.10, 3.02), (.22, .28, .34)), .15); f.add(Ell((2.26, -.06, 3.05), (.20, .28, .32)), .15)
    f.add(Cone((2.10, .60, 1.95), (2.46, .70, .60), .15, .125), .18)                               # achilles
    f.add(Ell(L(.30, .02, .80), (.13, .16, .17), np.stack([FS, FF, A(0, 0, 1)])), .09)             # ankle bones
    f.add(Ell(L(-.29, .06, .90), (.12, .16, .17), np.stack([FS, FF, A(0, 0, 1)])), .09)
    R = np.stack([FS, FF, A(0, 0, 1)])
    f.add(Ell(L(0, -.28, .52), (.32, .38, .34), R), .18)                                            # heel
    f.add(Cone(L(0, .05, .78), L(-.05, .92, .46), .30, .235), .22)                                  # instep
    f.add(Cone(L(.18, .05, .58), L(.28, .88, .38), .26, .20), .18)
    f.add(Cone(L(-.14, .2, .55), L(-.25, .95, .40), .22, .215), .18)
    f.add(Ell(L(.04, .92, .37), (.46, .34, .19), R, 2.3), .14)                                      # ball
    for i, (s, a, b, r0, r1) in enumerate(TOES):
        bow = .055 if i else .03
        f.add(Cone(L(s * .96, a - .22, .40), L(s, (a + b) / 2, Z0 + r0 + bow), r0 * .92, r0 * .92), .05)
        f.add(Cone(L(s, (a + b) / 2, Z0 + r0 + bow), L(s * 1.02, b, Z0 + r1 * .92), r0 * .92, r1), .03)
    for i, (s, a, b, r0, r1) in enumerate(TOES):                                                    # toenail beds
        f.cut(Ell(L(s * 1.02, b + .035, Z0 + r1 * 1.95), (r1 * .62, r1 * .62, r1 * .16), np.stack([FS, norm(FF * .9 - A(0, 0, .42)), norm(FF * .42 + A(0, 0, .9))]), 3), .015)
    class Flat:                                                                                    # flat on the sandal
        def __call__(s, P): return P[:, 2] - Z0
    f.cut(Flat(), .05)
    return f


if __name__ == "__main__":
    LV = int(os.environ.get("LEVELS", 2)); w = sys.argv[1:] or ["torso", "arm", "leg"]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if "torso" in w:
        f = torso_field(); save("torso", *sculpt(f, (-3.4, -2.4, 4.3), (3.4, 2.5, 11.5), .05, 5500, LV, mirror=True))
    if "arm" in w:
        f = Arm(); save("arm", *sculpt(f, (1.8, -.6, 3.2), (5.8, 3.2, 10.3), .032, 14000, 1))
    if "leg" in w:
        f = leg_field(); save("leg", *sculpt(f, (.5, -1.5, .1), (3.6, 1.3, 5.6), .03, 7000, 1))
