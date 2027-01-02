"""Jacket, sash with its flying tail, shorts, fur cuffs, rope necklace, straw hat.  python wear.py [jacket sash shorts fur rope hat]"""
import sys
from mesh import *
from pose import *
from body import Torso, leg_right, leg_left, arm_right, arm_left

TORSO = Torso()
def ring_mesh(R, closed=True):
    """R: (nv, nu, 3) rows -> quads"""
    nv, nu = R.shape[:2]; return R.reshape(-1, 3), grid(nu, nv, closed), grid_uv(nu, nv, closed)


# ------------------------------------------------------------------ shorts
def thigh(side):
    """hip, knee, centre of the cuff and the way its opening looks (down the calf, slightly forward)"""
    H = torso(A(.78 * side, .0, -.35)); L = leg_right() if side < 0 else leg_left(); d, c = unit(L.K - H), unit(L.N - L.K); ax = unit(c * .62 + d * .50 + A(0, -.20, -.1)); K = L.K - d * .10 - c * .05; return H, K, K + ax * .22, ax
class Shorts:
    def __init__(s):
        f = Form(); PEL = Form().add(ball((0, 0, .10), (1.74, 1.38, .78), p=2.5), 0).add(ball((0, .02, -.62), (1.44, 1.16, .80), p=2.3), .3); f.add(lambda P: PEL(torso_inv(P)), 0); s.cuts = [thigh(-1), thigh(1)]
        for H, K, c, d in s.cuts: f.add(limb(H, K, .92, .64), .22); f.add(muscle(H + (K - H) * .25, K, .88, .82), .2); f.add(limb(K, c + d * .3, .60, .62), .10)
        s.f = f
    def __call__(s, P):
        P = np.asarray(P, float); d = s.f(P); d = np.maximum(d, torso_inv(P)[:, 2] - .36)
        for side, (H, K, c, n) in zip((-1, 1), s.cuts):
            t = (P - c) @ n; r = np.linalg.norm(P - c - t[:, None] * n, axis=1); near = (r < 1.1) & (np.abs(t) < 1.); d = np.where(near, np.maximum(d, t), d); d = np.where(near, carve(d, np.maximum(r - .50, -.40 - t), .03), d)          # open hem
            m = unit(K - H); q = (P - H) @ m / np.linalg.norm(K - H); X = unit(np.cross(m, A(0, 0, 1))); a = np.arctan2((P - H) @ np.cross(X, m), (P - H) @ X); d = d + .035 * np.sin(9 * np.clip(q, 0, 1.1) * np.pi + 2.2 * np.sin(a * 2 + side)) * step(.25, .8, q) * (np.linalg.norm(P - K, axis=1) < 1.6)      # cloth folds
        return d


# ------------------------------------------------------------------ fur cuffs: a fat ring made of tufts
class Fur:
    def __init__(s, side, seed):
        rng = np.random.default_rng(seed); _, _, K, d = thigh(side); s.K, s.d = K, d; X = unit(np.cross(d, A(0, 0, 1))); Y = np.cross(d, X); s.b = []
        for ring, (n, R, off, r) in enumerate(((15, .60, .02, .165), (15, .67, -.15, .145), (13, .53, .14, .12))):
            for i in range(n): a = 2 * np.pi * (i + .5 * ring + rng.uniform(-.18, .18)) / n; s.b.append((K + d * (off + rng.uniform(-.03, .03)) + (X * np.cos(a) + Y * np.sin(a)) * R * rng.uniform(.97, 1.05), r * rng.uniform(.88, 1.15)))
    def __call__(s, P):
        q = P - s.K; t = q @ s.d; r = np.linalg.norm(q - t[:, None] * s.d, axis=1); d = np.sqrt((r - .60) ** 2 + (t * .85) ** 2) - .17
        for c, k in s.b: d = blend(d, np.linalg.norm(P - c, axis=1) - k, .04)
        return d


# ------------------------------------------------------------------ jacket: back and sides in one sheet, two short wide sleeves
def jacket():
    nu, nv = 97, 45; th = np.radians(np.linspace(-20, 200, nu)); v = np.linspace(0, 1, nv); G = np.zeros((nv, nu, 3)); side = np.abs(np.cos(th)); el = np.radians(62 - 20 * side ** 2); hem = .34 + 1.1 * side ** 3 - (0 if STAND else .55) * np.exp(-((np.degrees(th) + 20) / 11) ** 2) - (0 if STAND else .35) * np.exp(-((np.degrees(th) - 200) / 10) ** 2)
    for j, t in enumerate(v):
        a = np.clip(1 - t / .30, 0, 1); e = el * a; z = np.where(t < .30, 3.0, 3.0 + (hem - 3.0) * (t - .30) / .70); O = np.stack([0 * th, 0 * th + .30, z], 1); D = np.stack([np.cos(th) * np.cos(e), np.sin(th) * np.cos(e), np.sin(e)], 1); H = cast(TORSO, O, D, 4.5)
        s = np.clip((t - .25) / .75, 0, 1); L = step(.55, 1., np.cos(th)) * (.30 if STAND else 1); flare = .10 + s ** 1.4 * (.22 + .45 * side ** 2) + L * .62 * step(0, .45, s) * (1 - .55 * step(.5, 1, s)); flare = flare + .085 * s * np.sin(7 * th + 1.5 * s) + .04 * s * np.sin(13 * th + .7); G[j] = H + D * flare[:, None]
    from scipy.ndimage import gaussian_filter
    G = np.stack([gaussian_filter(G[..., k], (1.1, 1.3), mode="nearest") for k in range(3)], -1); ps, Qs = [], []
    def piece(W, wrap, out, shift):
        nv, nu = W.shape[:2]; du = np.linalg.norm(np.diff(W, axis=1), axis=2).mean(0); dv = np.linalg.norm(np.diff(W, axis=0), axis=2).mean(1); a, b = np.r_[0, np.cumsum(du)], np.r_[0, np.cumsum(dv)]; q = np.stack(np.broadcast_arrays(a[None, :], b[:, None]), -1).reshape(-1, 2)
        V, F, u = shell(W.reshape(-1, 3), nu, nv, .055, False, out=out); ps.append((V, F, u)); k = len(V) // len(q); return a[-1], b[-1]
    W = torso(G); sizes = [piece(W, False, torso(A(0, .3, 2.)), 0)]
    SL = ((torso_video(A(-1.75, .55, 3.55)), place(397, 186, -1.25), (1.10, 1.16), (1.42, 1.44), .04), (torso_video(A(1.40, .55, 3.75)), place(545, 119, .80), (.84, .90), (.98, 1.0), .05)); SL = [SL[0], tuple(q * A(-1, 1, 1) if k < 2 else q for k, q in enumerate(SL[0]))] if STAND else SL
    for i_, (S0, S1, r0, r1, wob) in enumerate(SL):
        d = unit(S1 - S0); X = unit(np.cross(d, A(0, 0, 1))); Y = np.cross(X, d); n, m = 73, 15; a = np.linspace(0, 2 * np.pi, n) - np.pi / 2; T = np.linspace(0, 1, m); R = []
        for t in T: k = np.sqrt(t); rx, ry = r0[0] + (r1[0] - r0[0]) * k, r0[1] + (r1[1] - r0[1]) * k; w = 1 + wob * t * np.sin(5 * a + 1) + .4 * wob * t * np.sin(11 * a); R.append(S0 + (S1 - S0) * t + X * (np.cos(a) * rx * w)[:, None] + Y * (np.sin(a) * ry * w)[:, None])
        if STAND: R = [arm_stand(q, 2 * i_ - 1) for q in R]; S0, S1 = arm_stand(S0, 2 * i_ - 1), arm_stand(S1, 2 * i_ - 1)
        sizes.append(piece(np.array(R), False, (S0 + S1) / 2, 0))
    # texture atlas: every piece keeps its true proportions, in cloth units
    x = 0; U = []; lay = []
    for (w, h), p in zip(sizes, ps): U.append(p[2] * [w, h] + [x, 0]); lay.append((x, 0, w, h)); x += w + .25
    H = max(s[1] for s in sizes); V, F, u = join([(p[0], p[1], q) for p, q in zip(ps, U)]); return V, F, u / [x, x], np.array(lay) / x, x


# ------------------------------------------------------------------ sash: three twisted wraps, a knot, a long tail thrown by the wind
def carry(W): return torso(torso_video_inv(W)) if STAND else W
def hang(P, K):
    """standing: the tail falls from the knot instead of flying"""
    if not STAND: return P
    P = carry(np.array(P)) - K; a = np.radians(82); return K + A(.62, -.20, 0) * np.linspace(0, 1, len(P))[:, None] + np.stack([P[:, 0] * np.cos(a) + P[:, 2] * np.sin(a), P[:, 1], -P[:, 0] * np.sin(a) + P[:, 2] * np.cos(a)], 1)
def sash():
    SH = Shorts(); body = lambda Q: np.minimum(TORSO(Q), SH(torso(Q))); nu, nv = 120, 13; a = np.linspace(0, 2 * np.pi, nu, endpoint=False); ps = []; t = np.linspace(0, 1, nv); R = np.zeros((nv, nu, 3))
    for j, k in enumerate(t):
        z = -.16 + .58 * k + .04 * np.sin(a * 2 + 1) * (1 if 0 < k < 1 else .6); D = np.stack([np.cos(a), np.sin(a), 0 * a], 1); H = cast(lambda P: TORSO(P), np.stack([0 * a, 0 * a + .05, z * .0 + .12], 1), D, 4.); rr = np.linalg.norm(H - [0, .05, .12], axis=1); rr = np.maximum(rr, np.maximum(np.roll(rr, 4), np.roll(rr, -4))); rr = sum(np.roll(rr, q) for q in range(-5, 6)) / 11
        fold = .10 + .075 * np.sin(np.pi * k) ** .6 + .035 * np.cos(2 * np.pi * (2.6 * k + .25 * np.sin(a + .5) + .1 * np.sin(3 * a))); p = D * (rr + fold)[:, None] + [0, .05, 0]; p[:, 2] = z; R[j] = p
    F, u = grid(nu, nv, True), grid_uv(nu, nv, True, (0, 0, 1, .30)); V = torso(R.reshape(-1, 3)); inner = torso((R * [.93, .93, 1]).reshape(-1, 3)); n = len(V); E = [np.stack([np.arange(nu) + o, (np.arange(nu) + 1) % nu + o], 1) for o in (0, (nv - 1) * nu)]
    F2 = np.concatenate([F, F[:, ::-1] + n, np.stack([E[0][:, 1], E[0][:, 0], E[0][:, 0] + n, E[0][:, 1] + n], 1), np.stack([E[1][:, 0], E[1][:, 1], E[1][:, 1] + n, E[1][:, 0] + n], 1)]); uu = np.concatenate([u.reshape(-1, 4, 2)] * 2 + [np.zeros((2 * nu, 4, 2))]).reshape(-1, 2); uu[len(u) * 2:] = [.5, .01]; ps.append(outward(np.concatenate([V, inner]), F2, uu))
    K = carry(place(551, 281, .75)); N = ball(K, (.34, .30, .30), basis((.3, -.5, .8)), 2.4); v, f, w = sculpt(lambda P: blend(N(P), blend(ball(K + A(.05, -.08, .17), (.30, .22, .13))(P), ball(K + A(.05, -.06, -.16), (.28, .22, .13))(P), .02), .04), K - .8, K + .8, .05, 500, 0); ps.append((v, f, w * [.2, .2] + [.78, .78]))
    for pts, wid, box in (([(551, 282, .75), (562, 288, .85), (577, 288, 1.0), (589, 277, 1.15), (595, 262, 1.25), (602, 252, 1.3), (609, 253, 1.3), (610, 261, 1.25), (604, 264, 1.2)], [.16, .20, .24, .27, .28, .27, .22, .17, .12], (0, .32, 1, .52)), ([(550, 284, .72), (556, 292, .95), (566, 296, 1.25), (580, 293, 1.6), (594, 284, 1.9)], [.14, .19, .22, .20, .06], (0, .54, 1, .74))):
        C = curve(np.c_[hang([place(*p) for p in pts], K), wid], 46); m = 9; T = unit(np.gradient(C[:, :3], axis=0)); B = unit(np.cross(T, A(.25, 1, .1))); B = unit(B + .55 * np.sin(np.linspace(0, 5, 46))[:, None] * A(0, 1, 0)); q = np.linspace(-1, 1, m); Nn = unit(np.cross(T, B)); W = C[:, None, :3] + B[:, None] * (q[None, :] * C[:, 3:4])[..., None] + Nn[:, None] * (.045 * np.sin(q * 5 + np.linspace(0, 7, 46)[:, None]))[..., None]; X, G, U = shell(W.reshape(-1, 3), m, 46, .04, box=(0, 0, 1, 1)); U = U[:, ::-1] * [box[2] - box[0], box[3] - box[1]] + [box[0], box[1]]; ps.append((X, G, U))
    return join(ps)


# ------------------------------------------------------------------ rope: loop around the neck, resting on the chest and the shoulders
def rope():
    W = lambda P: TORSO(torso_inv(P)); pts = []
    for px, py, y in [(456, 140, -.8), (466, 144, -1.1), (478, 146, -1.3), (492, 146.5, -1.4), (506, 144, -1.4), (519, 140, -1.2), (531, 136.5, -.95)]: pts.append(torso_video_inv(place(px, py, y)))
    back = [(.95, -.25, 4.62), (.92, .35, 5.15), (.55, .95, 5.25), (-.10, 1.10, 5.20), (-.75, .95, 5.15), (-1.15, .35, 4.98), (-1.25, -.25, 4.72)]; C = loop(np.array(pts + [A(*b) for b in back]), 180)
    for _ in range(30): d = TORSO(C); C = C - grad(TORSO, C) * np.clip(np.minimum(d - .05, 0), -.1, .1)[:, None]; C = C * .7 + (np.roll(C, 1, 0) + np.roll(C, -1, 0)) * .15 if _ < 22 else C
    if STAND:                                                                             # let it down all round
        for _ in range(70): d = TORSO(C); C = C - grad(TORSO, C) * np.clip(d - .035, -.1, .02)[:, None]; C = C * .6 + (np.roll(C, 1, 0) + np.roll(C, -1, 0)) * .2
    for _ in range(8): d = TORSO(C); C = C - grad(TORSO, C) * np.minimum(d - .027, 0)[:, None]
    C0 = C; C = torso(C); T = unit(np.roll(C, -1, 0) - np.roll(C, 1, 0)); N = unit(np.cross(T, A(0, 0, 1))); B = np.cross(T, N); n = 10; a = np.linspace(0, 2 * np.pi, n, endpoint=False); s = np.arange(180) * 2 * np.pi * 46 / 180; rr = .026 * (1 + .12 * np.cos(2 * (a[None] - s[:, None] * .5))); V = (C[:, None] + N[:, None] * (np.cos(a)[None] * rr)[..., None] + B[:, None] * (np.sin(a)[None] * rr)[..., None]).reshape(-1, 3)
    i, j = np.meshgrid(np.arange(n), np.arange(180)); i, j = i.ravel(), j.ravel(); F = np.stack([j * n + i, j * n + (i + 1) % n, (j + 1) % 180 * n + (i + 1) % n, (j + 1) % 180 * n + i], 1); U = np.stack([np.stack([(i + p) / n * .1, (j + q) / 180], 1) for p, q in ((0, 0), (1, 0), (1, 1), (0, 1))], 1).reshape(-1, 2); ps = [outward(V, F, U)]
    k = int(np.argmin(np.linalg.norm(project(torso_video(C0)) - [531, 136.5], axis=1) + 50 * (C0[:, 1] > (.3 if STAND else -99) ) * STAND + 50 * (C[:, 1] > 0) * (not STAND))); K = C[k]; up = unit(grad(TORSO, C0[k:k + 1])[0]) if STAND else unit(CAM - K)
    for D, L, bx in ((A(1, 0, .12), .26, (.2, 0, .3, .2)), (A(-.10, 0, -1), .30, (.2, .25, .3, .45)), (A(.6, 0, .7), .10, (.2, .5, .3, .6)), (A(-.6, 0, -.3), .10, (.2, .65, .3, .75))): E = np.array([K + up * .03 + (unit(D - up * (D @ up)) if STAND else D) * L * q + up * (.05 * np.sin(q * np.pi) + .02) for q in np.linspace(0, 1, 14)]); ps.append(tube(E,   .031 if L > .2 else .040, 10, box=bx))
    return join(ps)


# ------------------------------------------------------------------ straw hat hanging behind the neck
HAT = (basis(unit(A(-.10, 1, .42)), (1, 0, 0)), None)
def hat(part):
    C = place(463, 115, 1.45); R = basis(unit(A(-.10, 1., .34)), (1, 0, 0)); nu = 72; a = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    prof = [(1.16, .02), (1.02, .03), (.90, .035), (.78, .035), (.66, .035), (.615, .06), (.61, .14), (.605, .24), (.595, .34), (.56, .46), (.49, .56), (.38, .635), (.25, .675), (.12, .69), (.03, .692)] if part == "hat" else [(.622, .055), (.628, .10), (.628, .18), (.624, .25), (.610, .27)]
    P = np.array(prof); P = curve(np.c_[P, P * 0][:, :3], 30 if part == "hat" else 8)[:, :2] if part == "hat" else P; rows = []
    for r, z in P: w = step(.62, 1.16, r); rr = r * (1 + .015 * w * np.sin(3 * a)); rows.append(np.stack([np.cos(a) * rr, np.sin(a) * rr, z + w * .07 * np.sin(2 * a + .6)], 1))
    G = np.array(rows); nv = len(G); V, F, u = shell(G.reshape(-1, 3), nu, nv, .035 if part == "hat" else .02, True, out=A(0, 0, -.6))
    if part == "hat":                                                                     # close the small hole on top with quads
        r1 = lambda o: np.arange(nu) + o
        base = (nv - 1) * nu; k = np.arange(nu // 2 - 1); cap = np.stack([k, k + 1, nu - 2 - k, nu - 1 - k], 1)
    X = np.asarray(V) @ R + C; return X, F, u, V


def main(w):
    if "shorts" in w: S = Shorts(); lo, hi = box_of(S, 1.2); V, F, u = sculpt(S, lo, hi, .045, 8000); save("shorts", V, F, u)
    if "fur" in w:
        ps = []
        for i, side in enumerate((-1, 1)): f = Fur(side, 3 + i); V, F, u = sculpt(f, f.K - 1.15, f.K + 1.15, .030, 5000); ps.append((V, F, u * [.5, 1] + [.5 * i, 0]))
        save("fur", *join(ps))
    if "jacket" in w: V, F, u, lay, x = jacket(); save("jacket", V, F, u, lay=lay, size=x)
    if "sash" in w: V, F, u = sash(); save("sash", V, F, u)
    if "rope" in w: V, F, u = rope(); save("rope", V, F, u)
    if "hat" in w: V, F, u, Q = hat("hat"); save("hat", V, F, u, Q); V, F, u, Q = hat("band"); save("band", V, F, u, Q)
def box_of(S, m): P = np.concatenate([[torso(A(x, y, z)) for x in (-1.8, 1.8) for y in (-1.5, 1.5) for z in (-1.3, .4)]] + [[c[0]] for c in S.cuts] + [[c[2] + c[3] * .3] for c in S.cuts]); return P.min(0) - m * .5, P.max(0) + m * .5


if __name__ == "__main__": bpy.ops.wm.read_factory_settings(use_empty=True); main(sys.argv[1:] or ["shorts", "fur", "jacket", "sash", "rope", "hat"])
