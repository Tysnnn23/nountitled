"""Torso, two arms with the big fists, two lower legs.  python body.py [torso armR armL legR legL]   (R / L = character's right / left)"""
import sys
from mesh import *
from pose import *


def dist2(Q, pts):
    """distance and position (0..1) along a polyline drawn in a 2-D chart"""
    pts = np.asarray(pts, float); d = np.full(len(Q), 99.); t_ = np.zeros(len(Q)); seg = np.linalg.norm(np.diff(pts, axis=0), axis=1); s0 = np.r_[0, np.cumsum(seg)]
    for i in range(len(pts) - 1): ab = pts[i + 1] - pts[i]; t = np.clip((Q - pts[i]) @ ab / (ab @ ab), 0, 1); r = np.linalg.norm(Q - pts[i] - t[:, None] * ab, axis=1); m = r < d; d[m] = r[m]; t_[m] = (s0[i] + t[m] * seg[i]) / s0[-1]
    return d, t_


# ------------------------------------------------------------------ torso, local space
#            points (|x|, z), depth, softness
GROOVES = [([(0, 3.62), (0, 3.1), (0, 2.5)], .085, .10), ([(.03, 2.47), (.5, 2.40), (1.0, 2.50), (1.42, 2.78), (1.60, 3.10)], .095, .085), ([(0, 2.42), (0, 1.5), (0, .40)], .070, .060),
           ([(.02, 1.90), (.35, 1.84), (.70, 1.92)], .065, .070), ([(.02, 1.30), (.35, 1.23), (.72, 1.30)], .065, .070), ([(.02, .80), (.35, .73), (.64, .80)], .055, .065), ([(.66, 2.36), (.78, 1.85), (.77, 1.2), (.62, .6)], .035, .080),
           ([(.90, 2.12), (1.40, 2.28), (1.95, 2.55)], .050, .080), ([(.90, 1.70), (1.45, 1.78), (2.08, 2.02)], .050, .080), ([(.90, 1.24), (1.45, 1.22), (2.05, 1.40)], .045, .080), ([(.06, 3.60), (.55, 3.72), (1.2, 3.86)], .050, .070)]


class Torso:
    def __init__(s):
        b = Form(sym=True)
        b.add(ball((0, -.20, 1.35), (2.20, 1.75, 1.78), p=2.1), 0); b.add(ball((0, -.10, .10), (1.66, 1.28, .80), p=2.4), .45); b.add(ball((0, .0, -.75), (1.30, 1.00, .70), p=2.4), .35)      # round belly, belt, pelvis
        b.add(ball((0, .05, 2.85), (1.82, 1.42, 1.38), p=2.3), .50); b.add(limb((0, .45, 3.85), (1.75, .60, 3.72), .72, .74), .45)                                                        # ribs, shoulder girdle
        b.add(ball((1.15, .85, 2.75), (.90, .72, 1.20)), .35); b.add(ball((.85, 1.15, 3.55), (.75, .45, .70)), .30)                                                                        # back muscles
        b.add(ball((.88, -.66, 3.08), (.94, .74, .84), basis((-.04, .42, 1), (1, .28, 0)), 2.3), .16); b.add(ball((.86, -.86, 2.86), (.84, .66, .50), basis((0, .1, 1), (1, .25, 0)), 2.2), .25)   # chest
        for z, y in ((2.15, -1.24), (1.58, -1.60), (1.02, -1.62), (.45, -1.38)): b.add(ball((.37, y, z), (.43, .36, .34), p=2.3), .12)
        b.cut(ball((0, -2.02, .62), (.035, .14, .05)), .05); b.cut(path([(0, 1.05, -.2), (0, 1.35, 1), (0, 1.50, 2.4), (0, 1.42, 3.8)], .08), .2)
        s.b = b; n = Form(); N0, N1 = A(0, .12, 3.80), A(-.39, -.26, 5.02); s.N = N0, N1
        n.add(limb(N0, N1, .64, .47), 0); n.add(limb((-.95, .42, 4.72), (-1.85, .55, 3.95), .34, .46), .2); n.add(limb((-.30, .30, 4.95), (-1.0, .42, 4.66), .38, .36), .2); n.add(limb((.0, .30, 4.98), (1.0, .42, 4.80), .38, .40), .2); n.add(limb((1.0, .42, 4.80), (1.95, .55, 4.42), .40, .52), .2)     # trapezius, higher on the raised-arm side
        n.add(limb((-.66, -.28, 4.90), (-.12, -.76, 3.92), .11, .075), .07); n.add(limb((-.05, -.50, 4.95), (.14, -.76, 3.92), .11, .075), .07); n.cut(ball((0, -.96, 3.96), (.12, .16, .12)), .1)
        n.add(limb((-.18, -.74, 3.90), (-1.7, .0, 3.95), .07, .15), .16); n.add(limb((.18, -.74, 3.90), (1.7, .0, 4.12), .07, .15), .16); s.n = n
    def __call__(s, P, lines=False):
        P = np.asarray(P, float); d = blend(s.b(P), s.n(P), .18); X = np.column_stack([np.abs(P[:, 0]), P[:, 2]]); m = (np.abs(d) < .5) & (P[:, 1] < -.15); e = np.zeros(len(P)); w = np.clip((-P[m, 1] - .15) / .4, 0, 1)
        for pts, dep, wid in GROOVES: q, t = dist2(X[m], pts); e[m] += dep * np.exp(-(np.sqrt(q * q + 4e-4) - .02) / wid) * w * np.minimum(1, 4 * (1.06 - t))
        return carve(d + np.minimum(e, .13), P[:, 2] + .30, .12)


# ------------------------------------------------------------------ fist: local axes r (towards the big knuckles), u (up), n (towards the viewer)
ROWS = [(.50, -.52, .54, .172), (.155, -.24, .84, .176), (-.155, -.14, .92, .176), (-.475, -.12, .76, .168)]                       # height, start, end, radius of each finger


ROWS_L = [(.84, -.50, .84, .290), (.27, -.42, 1.00, .305), (-.33, -.40, .98, .305), (-.88, -.34, .78, .270)]                       # the raised fist shows wider fingers (63 s image)


def bulbs(left=False):
    """swollen segments of every finger, the last one much longer"""
    out = []
    for i, (u, a, b, r) in enumerate(ROWS_L if left else ROWS):
        L = b - a; r = r * 1.05
        for j, (c, h) in enumerate(((.05, .07), (.19, .09), (.645, .365)) if left else ((.10, .13), (.335, .145), (.735, .285))): x = a + L * c; out.append((i, j, A(x, u - (.05 if not left else .02) * (x - .3), .90 - .20 * (x - .15) ** 2 - (.34 if left else .16) * u * u), A(h * L * 1.04, r * (1.0 if j == 2 else .93), .34)))
    return out


def fist(left=False):
    f = Form(); f.add(ball((0, 0, -.02), (1.27, 1.16, 1.00), p=2.35), 0); f.add(ball((-.78, .10, .10), (.56, .92, .84)), .12); B, R = bulbs(left), ROWS_L if left else ROWS
    for i in range(4): p, q = B[3 * i], B[3 * i + 2]; f.add(limb(p[2] - A(0, 0, .03), q[2] + A(q[3][0] * .45, 0, -.02), R[i][3] * .90, R[i][3]), .03)          # a continuous core under the segments
    for i, j, c, r in B: f.add(ball(c, r, p=2.4), .035)
    if left: f.add(path(curve([(-1.02, -.95, .42, .24), (-1.06, -.55, .62, .25), (-.86, -.28, .78, .22), (-.62, -.38, .88, .18), (-.66, -.60, .92, .14)], 14)[:, :3], curve([(-1.02, -.95, .42, .24), (-1.06, -.55, .62, .25), (-.86, -.28, .78, .22), (-.62, -.38, .88, .18), (-.66, -.60, .92, .14)], 14)[:, 3]), .04)        # thumb curled on itself
    else: f.add(ball((-.66, -.40, .72), (.32, .26, .32)), .07); f.add(limb((-.40, -.40, .84), (-.25, -.36, 1.00), .15, .15), .04); f.add(limb((-.24, -.34, 1.02), (-.26, -.80, .90), .150, .145), .03)          # thumb: base, then the hooked tip
    return f


class Arm:
    """balloon muscles given as (centre or two ends, radii, softness) in world space, plus the fist.  mirror: left hand"""
    def __init__(s, C, fist_R, mirror, masses):
        s.C, s.R, s.m, s.spec, f = C, fist_R, mirror, [(A(*a), None if b is None else A(*b), r, k) for a, b, r, k in masses], Form(); s.pts = [C]
        for a, b, r, k in masses: f.add(ball(a, r) if b is None else muscle(a, b, r, r, over=1.0 + r / np.linalg.norm(A(*b) - A(*a))), k); s.pts += [A(*a)] if b is None else [A(*a), A(*b)]
        s.f, s.h = f, fist(mirror)
    def local(s, P): q = (P - s.C) @ s.R.T; return q * [-1, 1, 1] if s.m else q
    def world(s, q): q = np.asarray(q, float) * ([-1, 1, 1] if s.m else [1, 1, 1]); return q @ s.R + s.C
    def __call__(s, P): P = np.asarray(P, float); return blend(s.f(P), s.h(s.local(P)), .05)


def arm_right():
    C = place(352, 187, -4.05); n = unit(CAM - C); r = unit(A(1, 0, -.10) - n * (A(1, 0, -.10) @ n)); R = np.stack([r, np.cross(n, r), n]); S = torso_video(A(-1.75, .35, 3.75)); U = place(390, 177, -1.9)
    return Arm(C, R, False, [(S, None, .84, 0), (S * .5 + U * .5, None, (1.08, 1.12, 1.08), .45), (U, None, (1.28, 1.26, 1.28), .45), (place(372, 183, -3.0), None, (1.20, 1.15, 1.18), .45),      # shoulder, upper arm, forearm
                             (place(392, 147, -2.7), place(428, 156, -1.4), .66, .10), (place(372, 146, -3.3), place(412, 150, -2.0), .62, .06), (place(414, 200, -2.3), place(400, 214, -1.6), .55, .15)])


def arm_left():
    if STAND: return arm_mirror()
    C = place(588, 92, -.1); n = unit(unit(CAM - C) + A(-.34, 0, .04)); u = A(.36, 0, 1); u = unit(u - n * (u @ n)); R = np.stack([np.cross(u, n), u, n]); S, E = place(541, 101, .60), place(629, 57, 1.35); f = place(604, 76, .55)
    M = S * .5 + E * .5 + A(-.1, .35, -.15); g = f * .45 + E * .55
    return Arm(C, R, True, [(S, None, .76, 0), (S * .55 + M * .45, None, .84, .5), (M, None, (.98, .94, .95), .5), (M * .5 + E * .5, None, .95, .5), (E, None, (.94, .92, .90), .5), (g, None, (.99, .97, .97), .5), (f, None, (1.02, 1.0, 1.0), .5),       # shoulder, upper arm, elbow, forearm
                            (place(598, 60, .4), place(630, 50, .9), .60, .12), (place(610, 82, .3), place(638, 68, .8), .56, .12)])


def arm_left_parts():
    """the same left arm in two closed volumes, upper arm / forearm with fist, so that the elbow can open: folded, they give the same outside as arm_left()"""
    a = arm_left(); up = Form(); [up.add(ball(c, np.asarray(r) * (.97 if i == 4 else 1)), k) for i, (c, _, r, k) in enumerate(a.spec[:5])]; return up, Arm(a.C, a.R, True, a.spec[4:]), a.pts


def arm_mirror():
    """standing figure: the left arm takes the volumes of the right one, with its own fist (still in the punching position; pose.arm_stand lowers it)"""
    a = arm_right(); m = A(-1, 1, 1); b = Arm(a.C * m, a.R * m * A([-1], [1], [1]), True, [(tuple(p * m), None if q is None else tuple(q * m), r, k) for p, q, r, k in a.spec]); return b


# ------------------------------------------------------------------ lower leg and bare foot
class Leg:
    def __init__(s, K, N, T, inner):
        """knee, ankle, tip of the toes; inner = +1 if the big toe is on the +x side"""
        s.K, s.N, s.T = K, N, T; f = Form(); d = unit(N - K); up = A(0, -1, .25); y = unit(T - N); z = unit(up - y * (up @ y)); x = np.cross(y, z); s.R = R = np.stack([x, y, z]); s.sx = sx = np.sign(x[0]) * inner; g = lambda a, b, c: N + A(a * sx, b, c) @ R
        back = unit(A(0, 1, .2) - d * (A(0, 1, .2) @ d)); side = np.cross(d, back)
        f.add(limb(K - d * .02, K, .37, .37), 0); f.add(limb(K, N, .34, .17), .1); f.add(muscle(K + d * .10 + back * .12 + side * .12, K + (N - K) * .66 + back * .10, .30, .30, side), .10); f.add(muscle(K + d * .12 + back * .10 - side * .14, K + (N - K) * .58 + back * .10, .28, .28, side), .10); f.add(muscle(K + d * .12 - back * .16, K + (N - K) * .6 - back * .08, .18, .17, side), .12)
        L = np.linalg.norm(T - N)
        f.add(ball(g(0, -.14, -.14), (.20, .24, .22), R), .10); f.add(limb(g(0, .02, -.02), g(0, L * .62, -.06), .185, .15), .12); f.add(ball(g(.02, L * .66, -.08), (.235, .22, .125), R, 2.2), .10); f.add(ball(g(.17, .0, .02), (.07, .09, .09), R), .05); f.add(ball(g(-.17, .0, .02), (.07, .09, .09), R), .05)
        s.toes = []
        for i, (a, l, r) in enumerate(((.155, 1.0, .088), (.045, .985, .062), (-.045, .95, .058), (-.125, .90, .055), (-.20, .84, .052))): p, q = g(a, L * .74, -.08), g(a * 1.05, L * l - r, -.13); s.toes.append((p, q, r)); f.add(limb(p, q, r, r * 1.05), .022)
        s.f = f
    def __call__(s, P): return s.f(np.asarray(P, float))


def leg_stand(s): K = torso(A(.78 * s, 0, -.35)) + A(.42 * s, -.38, -2.82); N = K + A(.10 * s, .36, -1.93); return Leg(K, N, N + A(.24 * s, -1.03, -.02), -s)
def leg_right(): return leg_stand(-1) if STAND else Leg(place(409, 334, -1.15), place(446, 377, .25), place(450, 405, -.62), 1)
def leg_left(): return leg_stand(1) if STAND else Leg(place(553, 330, -1.15), place(504, 372, .25), place(494, 395, -.62), -1)
def box(f_pts, m): P = np.array(f_pts); return P.min(0) - m, P.max(0) + m


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True); w = sys.argv[1:] or ["torso", "armR", "armL", "legR", "legL"]
    if "torso" in w: f = Torso(); V, F, u = sculpt(f, (-2.9, -2.6, -1.6), (2.9, 2.2, 5.9), .045, 9000); save("torso", torso(V), F, u, V)
    for n, g in (("armR", arm_right), ("armL", arm_left)):
        if n in w: a = g(); lo, hi = box(a.pts, 1.75); V, F, u = sculpt(a, lo, hi, .040, 13000); save(n, V, F, u)
    if "armL_parts" in w: up, fore, p = arm_left_parts(); lo, hi = box(p, 1.75); ps = [sculpt(g, lo, hi, .045, 9000, 0) for g in (up, fore)]; V, F, u = join(ps); save("armL", V, F, u)
    for n, g in (("legR", leg_right), ("legL", leg_left)):
        if n in w: a = g(); lo, hi = box([a.K, a.N, a.T], .95); V, F, u = sculpt(a, lo, hi, .024, 5000); save(n, V, F, u)
