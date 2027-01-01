"""Head, eyes, teeth, tongue, hair.  Shapes live in head space (see pose.head).  python head.py [head eyes teeth tongue hair]"""
import sys
from mesh import *
from pose import *
from face56 import *


def skull():
    b = Form(sym=True); b.add(ball((0, .10, .26), (.655, .72, .62)), 0); b.add(ball((0, -.10, .0), (.60, .53, .62), p=2.15), .15); b.add(ball((0, -.27, -.42), (.455, .385, .36), p=2.2), .18); b.add(ball((0, -.47, -.66), (.27, .20, .15), p=2.2), .14)
    b.add(ball((.36, -.36, -.16), (.17, .14, .15)), .12); b.add(muscle((.06, -.60, .11), (.40, -.47, .30), .10, .075), .09); b.add(ball((.0, -.57, .30), (.20, .06, .18)), .1); b.cut(ball((.29, -.66, .02), (.17, .11, .15)), .07)                             # cheek, angry brow, socket
    b.add(muscle((0, -.56, .10), (0, -.69, -.14), .075, .07), .05); b.add(ball((0, -.70, -.155), (.070, .065, .05)), .04); b.add(ball((.055, -.655, -.165), (.04, .045, .032)), .025)
    b.add(ball((.665, .06, -.12), (.055, .17, .25), rot(-14, 0, 24)), .035); b.cut(ball((.735, -.02, -.10), (.060, .115, .185), rot(-14, 0, 24)), .02); return b


SKULL = skull()
def poly(P, q):
    """signed distance to a polygon in 2-D, negative inside"""
    q = np.asarray(q, float); d = np.full(len(P), 1e9); s = np.ones(len(P)); n = len(q)
    for i in range(n):
        a, b = q[i], q[i - 1]; e = b - a; w = P - a; t = np.clip((w @ e) / (e @ e), 0, 1); d = np.minimum(d, ((w - t[:, None] * e) ** 2).sum(1)); c1, c2, c3 = P[:, 1] >= a[1], P[:, 1] < b[1], e[0] * w[:, 1] > e[1] * w[:, 0]; s = np.where((c1 & c2 & c3) | (~c1 & ~c2 & ~c3), -s, s)
    return s * np.sqrt(d)
def smooth(pts, n): return curve(np.c_[np.asarray(pts, float), np.zeros(len(pts))], n)[:, :2]
LIPS = np.concatenate([smooth(LIP_UP, 40), smooth(LIP_LOW, 60)[::-1][1:-1]])


class Head:
    """skull with the shouting mouth cut out along the line of sight of the image it was traced from"""
    def __call__(s, P):
        P = np.asarray(P, float); d = SKULL(P); m = (P[:, 1] < -.05) & (P[:, 2] < .1) & (np.abs(P[:, 0]) < .7) & (d > -.6) & (d < .3)
        if m.any(): q = P[m]; c = np.maximum(poly(V56.image(q), LIPS) / V56.q[5], -.30 - SKULL(q)); d[m] = carve(d[m], c, .012)
        return d


def patch(edge, centre, rings, lift):
    """round quad patch: the outline of an eye pulled towards its centre, laid on the skull"""
    n = len(edge); c = np.asarray(centre, float); t = np.linspace(1, .02, rings); G = np.concatenate([c + (edge - c) * k for k in t]); V = V56.onto(SKULL, G); N = grad(SKULL, V); bulge = np.repeat(.045 * np.sqrt(np.maximum(0, 1 - t ** 2)), n); V = V + N * (lift + bulge)[:, None]; F = np.concatenate([grid(n, rings, True), end_caps(n, rings)[n // 2 - 1:]]); return V, F, G


def image_uv(G, F, box):
    """texture coordinates straight from the image tracing"""
    x0, y0, x1, y1 = box; return (np.stack([(G[:, 0] - x0) / (x1 - x0), 1 - (G[:, 1] - y0) / (y1 - y0)], 1))[F].reshape(-1, 2)


def band(a, b, nu, nv, depth, lift=0., bow=0.):
    """curved strip between two traced lines, `depth` behind the lips"""
    a, b = smooth(a, nu), smooth(b, nu); t = np.linspace(0, 1, nv)[:, None, None]; G = (a[None] * (1 - t) + b[None] * t).reshape(-1, 2); V = V56.onto(SKULL, G); D = unit(V56.rays(G)); k = np.repeat(np.sin(np.linspace(0, np.pi, nv)) * bow, nu); return V + D * (depth - k)[:, None], G


#  spikes traced on the 63 s image: (x, y, depth, radius) from root to tip
SPIKES = [[(268, 100, .05, .22), (262, 62, .10, .20), (284, 32, .15, .11), (320, 10, .20, .01)], [(318, 95, -.05, .24), (322, 58, .0, .20), (350, 27, .05, .11), (385, 8, .10, .01)], [(360, 100, -.0, .22), (385, 72, .05, .17), (418, 62, .10, .09), (447, 46, .15, .01)],
          [(375, 115, .15, .22), (408, 102, .20, .17), (432, 96, .25, .09), (455, 96, .30, .01)], [(385, 140, .25, .18), (415, 142, .30, .11), (434, 141, .35, .06), (451, 138, .40, .01)], [(388, 165, .30, .16), (415, 166, .35, .11), (435, 168, .40, .06), (453, 173, .45, .01)],
          [(240, 130, .20, .22), (212, 104, .25, .17), (203, 75, .30, .10), (215, 42, .35, .01)], [(232, 160, .30, .20), (203, 145, .35, .14), (181, 128, .40, .07), (160, 113, .45, .01)], [(238, 190, .35, .18), (210, 190, .40, .12), (188, 187, .45, .07), (163, 180, .5, .01)], [(244, 215, .45, .17), (222, 222, .5, .12), (203, 224, .55, .07), (184, 221, .6, .01)],
          [(352, 78, .25, .12), (364, 58, .28, .07), (382, 42, .30, .01)], [(292, 82, .35, .16), (278, 45, .5, .10), (300, 22, .6, .01)], [(330, 80, .4, .18), (345, 42, .55, .11), (372, 24, .7, .01)], [(246, 110, .45, .18), (228, 72, .6, .11), (240, 42, .7, .01)]]
#  crown, back and nape: root on the skull (azimuth 0 = left side, 90 = back), length, lift
BACK = [(20, 40, .55, .35), (55, 62, .62, .55), (90, 70, .66, .60), (125, 62, .62, .55), (160, 40, .55, .35), (15, 5, .48, -.05), (45, 18, .60, .10), (75, 30, .66, .22), (105, 30, .66, .22), (135, 18, .60, .10), (165, 5, .48, -.05), (38, -10, .42, -.20), (60, -14, .54, -.32), (90, -10, .58, -.30), (120, -14, .54, -.32), (142, -10, .42, -.20), (70, -34, .40, -.55), (110, -34, .40, -.55)]
HAIRLINE = [(233, 170), (238, 140), (250, 112), (270, 90), (300, 63), (340, 40), (370, 35.5), (400, 40), (420, 47), (426, 46), (432, 28), (445, 15), (470, 14.5), (505, 24), (530, 40), (560, 75), (580, 102), (592, 140), (597, 175)]


H_ = V56.onto(SKULL, smooth(HAIRLINE, 80)); AZ = np.arctan2(H_[:, 0], H_[:, 2] + .15); O_ = np.argsort(AZ); AZ, HY = AZ[O_], H_[O_, 1]
def scalp(P):
    """> 0 behind the hairline"""
    a = np.arctan2(P[:, 0], P[:, 2] + .15); return P[:, 1] - np.where(np.abs(a) > 1.72, .10 + .25 * np.clip(-.05 - P[:, 2], 0, 1), np.interp(a, AZ, HY))
CAP = Form().add(ball((0, .10, .27), (.70, .765, .665)), 0).add(ball((0, .24, .42), (.74, .74, .66)), .1)
def hair_cap(P): P = np.asarray(P, float); d = CAP(P); d = -blend(-d, scalp(P) * .75, .03); return -blend(-d, P[:, 2] + .50, .05)


def spikes():
    """pointed locks: flat tubes that end in a sharp tip"""
    out = []; mid = A(0, .15, .25)
    for c in SPIKES: c = np.array(c, float); C = V63.at(c[:, :2], c[:, 2]); C = C[0] + (C - C[0]) * .93; out.append(curve(np.c_[C, c[:, 3] * 1.12], 20))
    for az, el, L, up in BACK:
        a, e = np.radians([az, el]); d = A(np.cos(a) * np.cos(e), np.sin(a) * np.cos(e), np.sin(e)); p = A(0, .14, .24) + d * A(.46, .52, .42); o = unit(d * A(1, 1, .4) + A(0, .25, up)); q = unit(o + A(.25 * np.cos(a * 3), .1, -.35 if el < 25 else .25)); out.append(curve([(*p, .25), (*(p + o * L * .50), .19), (*(p + o * L * .85 + q * L * .12), .10), (*(p + o * L * 1.1 + q * L * .40), .004)], 20))
    ps = []
    for k, C in enumerate(out): w = C[:, 3] * np.r_[np.ones(6) * 1.12, np.linspace(1.12, 1, 14)]; w[-1] = .004; V, F, u = tube(C[:, :3], np.stack([w * .62, w * 1.05], 1), 12, unit(C[3, :3] - mid), (0, 0, 1, 1)); ps.append((V, F, u * [1 / 8, 1 / 5] + [(k % 8) / 8, .0 + (k // 8) / 5]))
    return ps


def main(w):
    if "head" in w: V, F, u = sculpt(Head(), (-.95, -1., -1.05), (.95, 1., 1.05), .022, 9000); save("head", head(V), F, u, V)
    if "eyes" in w:
        ps = []
        for e, (x, y, r) in zip(EYE_W, IRIS): E = loop(e, 48); ps.append(patch(E, E.mean(0), 9, .006))
        V, F = np.concatenate([p[0] for p in ps]), np.concatenate([p[1] + i * len(ps[0][0]) for i, p in enumerate(ps)]); G = np.concatenate([p[2] for p in ps]); F = F if (normals(V, F) @ unit(-V56.rays([(440, 210)])[0])).mean() > 0 else F[:, ::-1]; save("eyes", head(V), F, image_uv(G, F, (300, 140, 570, 275)), V)
    if "teeth" in w:
        ps, Gs = [], []
        for a, b in ((LIP_UP[:10], TEETH_UP), (TEETH_LOW, LIP_LOW[4:])):
            V, G = band(a, b, 41, 6, .035, bow=.012); f = grid(41, 6); f = f if (normals(V, f) @ unit(-V56.rays([(480, 340)])[0])).mean() > 0 else f[:, ::-1]; W = V + unit(V56.rays(G)) * .05; n = len(V); i, j = np.arange(41), np.arange(6) * 41; r = np.r_[i, j[1:] + 40, j[-1] + i[::-1][1:], j[::-1][1:-1]]; rb = np.roll(r, -1); side = np.stack([r, rb, rb + n, r + n], 1); fb = f[:, ::-1] + n; VV = np.concatenate([V, W]); FF = np.concatenate([f, fb, side]); ps.append((VV, FF, image_uv(np.concatenate([G, G]), FF, (360, 265, 600, 415))))
        V, F, u = outward(*join(ps)); save("teeth", head(V), F, u, V)
    if "tongue" in w:
        V, G = band(TONGUE_TOP, [(374, 388), (394, 384), (430, 366), (462, 350), (494, 338), (520, 331), (540, 327), (552, 325)], 33, 9, .13, bow=.05); f = grid(33, 9); f = f if (normals(V, f) @ unit(-V56.rays([(480, 340)])[0])).mean() > 0 else f[:, ::-1]; u = image_uv(G, f, (360, 265, 600, 415)); save("tongue", head(V), f, u, V)
    if "hair" in w: V, F, u = sculpt(hair_cap, (-1., -1., -1.), (1., 1.2, 1.3), .03, 2600, 0); V, F, u = join([(V, F, u * [.60, .18] + [.35, .81])] + spikes()); save("hair", head(V), F, u, V)


if __name__ == "__main__": bpy.ops.wm.read_factory_settings(use_empty=True); main(sys.argv[1:] or ["head", "eyes", "teeth", "tongue", "hair"])
