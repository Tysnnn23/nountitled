"""Brakk, Anvil Form: wedge-shaped body, cobalt stone forearms with square fists, angular turquoise marks, raised crest.  python anvil.py [texture size]"""
import sys, numpy as np, kit
from paint import *

SKIN, SKIN_S, LINE = "#b9784e", "#7d4a30", "#2b1510"
STONE, STONE_S, EDGE = "#2f56b0", "#1a2f6b", "#8fb4ee"
MARK, MARK_S = "#2fd6c6", "#178f8a"
CLOTH, CLOTH_S, IRON, IRON_S = "#b4512b", "#74301a", "#3a3b42", "#212228"

rng = np.random.default_rng(12)
DIRS = rng.normal(size=(26, 3)); DIRS /= np.linalg.norm(DIRS, axis=1, keepdims=True)


def facet(P, c, r, turn=0):
    """Cut stone: a convex polyhedron stretched to the radii r."""
    a = turn * 1.7; R = np.array([[1, 0, 0], [0, np.cos(a), -np.sin(a)], [0, np.sin(a), np.cos(a)]]); q = (P - A(*c)) / A(*r)
    return ((q @ (DIRS @ R).T).max(-1) - .88) * min(r)


def box(P, c, h, b=.06):
    q = np.abs(P - A(*c)) - (A(*h) - b); return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - b


def sym(P): return np.stack([np.abs(P[..., 0]), P[..., 1], P[..., 2]], -1)


def body(P):
    Q = sym(P); z = P[..., 2]
    d = ell(P, A(0, .06, 4.10), A(1.62, .92, .98)); d = smin(d, ell(P, A(0, .02, 3.05), A(.86, .62, .95)), .34)                 # wide back, short waist
    d = smin(d, ell(Q, A(.62, -.50, 4.22), A(.62, .40, .46)), .08); d = smin(d, ell(Q, A(1.42, .05, 4.62), A(.62, .58, .56)), .16)   # chest plates, shoulders
    for k, zz in enumerate((3.42, 3.08, 2.74)): d = smin(d, box(Q, (.24, -.50 + .03 * k, zz), (.21, .14, .14), .07), .05)
    d = smin(d, cap(P, (0, .10, 4.75), (0, .02, 5.35), .46, .38)[0], .16)
    d = smin(d, cap(Q, (1.55, .05, 4.52), (2.55, .05, 4.40), .46, .36)[0], .12)
    d = smin(d, cap(Q, (.42, .04, 2.35), (.86, -.06, 1.25), .50, .40)[0], .18); return smin(d, cap(Q, (.86, -.06, 1.25), (1.00, .06, .30), .40, .30)[0], .10)


def stone(P):
    Q = sym(P); d = facet(Q, (3.05, .05, 4.40), (.78, .56, .58)); d = np.minimum(d, facet(Q, (2.62, .05, 4.66), (.34, .30, .30), 1)); d = np.minimum(d, box(Q, (4.10, .02, 4.40), (.56, .58, .56), .09))
    for v in (-.42, -.14, .14, .42): d = np.minimum(d, box(Q, (4.66, v, 4.46), (.17, .125, .40), .05))                            # four square knuckles
    return np.minimum(d, box(Q, (4.18, -.60, 4.16), (.34, .16, .17), .06))


def boots(P):
    Q = sym(P); d = box(Q, (1.00, -.16, .22), (.36, .58, .22), .09); d = np.minimum(d, box(Q, (1.00, .05, .62), (.37, .38, .30), .10)); return np.minimum(d, box(Q, (.87, -.42, 1.28), (.26, .12, .26), .05))


def head(P):
    Q = sym(P); d = ell(P, A(0, .04, 5.80), A(.50, .56, .58)); d = smin(d, box(P, (0, -.14, 5.42), (.40, .36, .24), .12), .12); d = smin(d, box(P, (0, -.50, 5.72), (.075, .10, .15), .05), .06)
    return smin(d, ell(Q, A(.52, .08, 5.72), A(.08, .14, .17)), .04)


def crest(P):
    d = np.full(P.shape[:-1], 9.)
    for y0, z0, y1, z1, r in ((-.34, 6.20, -.52, 6.86, .17), (-.12, 6.32, -.10, 7.16, .20), (.14, 6.32, .36, 7.18, .20), (.36, 6.16, .78, 6.92, .18), (.50, 5.90, 1.04, 6.44, .15)): d = smin(d, cap(P, (0, y0, z0), (0, y1, z1), r, .02)[0], .05)
    return d


def build(name, f, lo, hi, h, res, lit, shd, draw, n=3, **k):
    V, F = mc(f, lo, hi, h); V = relax(V, F, n) if n else V; uv = unwrap(V, F); T = Tex(V, F, uv, res, lit, shd); draw(T); T.save(name); print(name, len(V), len(F)); return lambda: kit.mesh(name, V, F, uv, name, ink=2.0, **k)


def draw_body(T):
    P = T.P; S = np.stack([np.abs(P[:, 0]), P[:, 2]], -1); front = (P[:, 1] < .15) * 1.; z = P[:, 2]; waist = T.aa(2.62 + .05 * np.sin(P[:, 0] * 6) - z)
    T.fill(waist, CLOTH, CLOTH_S); T.fill(T.aa(.13 - np.abs(z - 2.62)), IRON, IRON_S); L = lambda p, w=.012, m=front: T.line(S, p, w, LINE, "#160a07", m * (1 - waist))
    L([(.02, 3.92), (.40, 3.82), (.86, 3.86), (1.14, 4.06)], .018); L([(0, 4.50), (.01, 4.10), (0, 3.70)], .012); L([(1.02, 3.66), (.90, 3.30), (.78, 2.95)]); L([(.10, 5.05), (.26, 4.78), (.60, 4.66)])
    for zz in (3.58, 3.25, 2.91): L([(.03, zz), (.24, zz - .03), (.46, zz + .03)], .012)
    # broken turquoise lines running from the breastbone to the shoulders, hips and elbows
    for p, w in (([(0, 4.36), (.30, 4.36), (.52, 4.58), (.98, 4.58), (1.20, 4.80), (1.62, 4.80)], .045), ([(0, 4.16), (.42, 4.16), (.66, 3.98), (1.02, 4.20), (1.40, 4.20)], .036), ([(0, 3.72), (.52, 3.60), (.60, 3.20), (.46, 2.86)], .034), ([(1.70, 4.62), (1.98, 4.40), (2.30, 4.52), (2.60, 4.40)], .040)):
        q = poly_line(p); T.fill(T.aa(w + .016 - q(S)) * front, "#10494a", "#0a2f33"); T.fill(T.aa(w - q(S)) * front, MARK, MARK_S)


def poly_line(pts):
    K = np.array(pts, float)
    def f(Q):
        d = np.full(len(Q), 9.)
        for a, b in zip(K[:-1], K[1:]): t = np.clip(((Q - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1); d = np.minimum(d, np.linalg.norm(Q - a - t[:, None] * (b - a), axis=1))
        return d
    return f


def draw_stone(T):
    Q = (sym(T.P) - A(3.05, .05, 4.40)) / A(.78, .56, .58); s = np.sort(Q @ DIRS.T, 1); arm = (np.abs(T.P[:, 0]) < 3.62); T.fill(np.clip(1 - (s[:, -1] - s[:, -2]) / .035, 0, 1) * arm, EDGE, "#4f74c0")


def draw_head(T):
    P = T.P; X = np.stack([P[:, 0], P[:, 2]], -1); S = sym(X[:, [0, 1, 1]])[:, [0, 1]]; f = (P[:, 1] < -.12) * 1.; L = lambda p, w=.012, Q=S: T.line(Q, p, w, LINE, "#160a07", f)
    T.fill(T.aa(poly([(-.60, 5.70), (0, 5.64), (.60, 5.70), (.60, 5.58), (0, 5.51), (-.60, 5.58)], smooth=False)(X)) * f, MARK, MARK_S)                       # stripe across the nose
    eye = [(.10, 5.80), (.36, 5.93), (.40, 5.84), (.28, 5.765), (.13, 5.755)]; T.fill(T.aa(poly(eye, smooth=False)(S) + .020) * f, LINE, "#160a07"); T.fill(T.aa(poly(eye, smooth=False)(S)) * f, "#ffb52e", "#e08a1c")
    L([(0, 5.345), (.16, 5.335), (.28, 5.30)], .014); L([(.12, 5.26), (.0, 5.245)], .008); L([(.44, 5.46), (.36, 5.28), (.20, 5.19)], .009); L([(.05, 5.90), (.09, 6.02)], .009)


if __name__ == "__main__":
    res = int(sys.argv[1]) if len(sys.argv) > 1 else 1024
    mk = [build("an_body", body, (-3.1, -1.3, .1), (3.1, 1.3, 5.6), .055, res, SKIN, SKIN_S, draw_body), build("an_stone", stone, (-5.0, -.95, 3.6), (5.0, .85, 5.2), .045, res, STONE, STONE_S, draw_stone, 0),
          build("an_boots", boots, (-1.6, -.95, -.1), (1.6, .65, 1.75), .04, res, IRON, IRON_S, lambda T: T.fill(T.aa(-.52 - T.P[:, 1]) * (T.P[:, 2] < .5), "#d09a3c", "#8a5f22"), 1), build("an_head", head, (-.75, -.8, 5.0), (.75, .75, 6.5), .024, res, SKIN, SKIN_S, draw_head),
          build("an_crest", crest, (-.3, -.75, 5.7), (.3, 1.2, 7.3), .024, res, "#e4e9f2", "#9aa6c0", lambda T: T.fill(ss(6.55, 7.05, T.P[:, 2]), "#ffc24a", "#f08a2a"))]
    kit.reset(); [m() for m in mk]; kit.export("glb/anvil.glb")
