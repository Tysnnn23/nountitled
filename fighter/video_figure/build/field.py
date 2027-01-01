"""Distance fields used to sculpt the figure: negative inside, units are model units."""
import numpy as np
A = lambda *v: np.array(v, float)
def unit(v): v = np.asarray(v, float); return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)
def step(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def blend(a, b, k):
    """smooth union"""
    if k <= 0: return np.minimum(a, b)
    h = np.clip(.5 + .5 * (b - a) / k, 0, 1); return b * (1 - h) + a * h - k * h * (1 - h)
def carve(a, b, k): return -blend(-a, b, k)
def rot(ax=0, ay=0, az=0):
    """degrees, applied x then y then z"""
    a, b, c = np.radians([ax, ay, az]); X = A([1, 0, 0], [0, np.cos(a), -np.sin(a)], [0, np.sin(a), np.cos(a)]); Y = A([np.cos(b), 0, np.sin(b)], [0, 1, 0], [-np.sin(b), 0, np.cos(b)]); Z = A([np.cos(c), -np.sin(c), 0], [np.sin(c), np.cos(c), 0], [0, 0, 1]); return Z @ Y @ X
def basis(z, x=(1, 0, 0)):
    """rows = local axes, third one along z, first one as close as possible to x"""
    z = unit(z); x = unit(A(*x) - z * (A(*x) @ z)); return np.stack([x, np.cross(z, x), z])


def ball(c, r, R=None, p=2.0):
    c, r = A(*c), A(*(r if np.ndim(r) else (r,) * 3))
    def f(P):
        q = P - c; q = q @ R.T if R is not None else q
        if p == 2: k = np.sqrt(((q / r) ** 2).sum(1)); g = np.sqrt(((q / r ** 2) ** 2).sum(1)); return k * (k - 1) / np.maximum(g, 1e-9)
        u = np.abs(q / r) + 1e-9; k = (u ** p).sum(1) ** (1 / p); g = np.sqrt((((u ** (p - 1)) / r) ** 2).sum(1)) * k ** (1 - p); return (k - 1) / np.maximum(g, 1e-9)
    return f
def limb(a, b, ra, rb):
    """tapered capsule"""
    a, b = A(*a), A(*b); d = b - a; L = d @ d
    def f(P): t = np.clip((P - a) @ d / L, 0, 1); return np.linalg.norm(P - a - t[:, None] * d, axis=1) - (ra + (rb - ra) * t)
    return f
def muscle(a, b, r, r2=None, side=(1, 0, 0), over=1.0):
    """ellipsoid stretched between two points, r wide, r2 thick"""
    a, b = A(*a), A(*b); return ball((a + b) / 2, (r, r2 or r, np.linalg.norm(b - a) / 2 * over), basis(b - a, side))
def path(C, r):
    """tube of varying radius along a polyline"""
    C = np.asarray(C, float); r = np.broadcast_to(np.asarray(r, float), len(C)); D = np.diff(C, axis=0); L = np.maximum((D * D).sum(1), 1e-12)
    def f(P):
        d = np.full(len(P), 99.)
        for i in range(len(D)): t = np.clip((P - C[i]) @ D[i] / L[i], 0, 1); d = np.minimum(d, np.linalg.norm(P - C[i] - t[:, None] * D[i], axis=1) - r[i] - (r[i + 1] - r[i]) * t)
        return d
    return f
class Form:
    """ordered list of additions and cuts; sym=True mirrors every shape across x=0"""
    def __init__(s, sym=False): s.o, s.sym = [], sym
    def add(s, f, k=.05): s.o.append((1, f, k)); return s
    def cut(s, f, k=.05): s.o.append((-1, f, k)); return s
    def __call__(s, P):
        P = np.asarray(P, float); P = np.column_stack([np.abs(P[:, 0]), P[:, 1:]]) if s.sym else P; d = None
        for g, f, k in s.o: v = f(P); d = v if d is None else blend(d, v, k) if g > 0 else carve(d, v, k)
        return d
def moved(f, M):
    """field given in a local frame, seen from the world; M = (R, t): world = R @ local + t"""
    R, t = M; return lambda P: f((np.asarray(P, float) - t) @ R)
def put(V, M): return np.asarray(V) @ M[0].T + M[1]
def chain(M1, M2): return M1[0] @ M2[0], M1[0] @ M2[1] + M1[1]
def grad(f, P, e=2e-3): return unit(np.stack([f(P + o) - f(P - o) for o in np.eye(3) * e], 1))
def curve(pts, n):
    """smooth curve through the points, n samples evenly spaced; extra columns are interpolated too"""
    from scipy.interpolate import PchipInterpolator, CubicSpline
    P = np.asarray(pts, float); s = np.r_[0, np.cumsum(np.maximum(np.linalg.norm(np.diff(P[:, :3], axis=0), axis=1), 1e-6) ** .6)]
    f = CubicSpline(s, P[:, :3]); g = PchipInterpolator(s, P[:, 3:]) if P.shape[1] > 3 else None; u = np.linspace(0, s[-1], 20 * n); C = f(u); a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]; u = np.interp(np.linspace(0, a[-1], n), a, u)
    return f(u) if g is None else np.c_[f(u), g(u)]
def loop(pts, n):
    """closed smooth curve, n samples"""
    from scipy.interpolate import CubicSpline
    P = np.asarray(pts, float); Q = np.concatenate([P, P, P, P[:1]]); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1) ** .5)]; m = len(P); C = CubicSpline(s, Q)(np.linspace(s[m], s[2 * m], 20 * n + 1)); a = np.r_[0, np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]
    return np.stack([np.interp(np.linspace(0, a[-1], n + 1)[:-1], a, C[:, i]) for i in range(P.shape[1])], 1)
def frames(C, up=(0, 0, 1)):
    """tangent, normal, side without twist"""
    T = unit(np.gradient(C, axis=0)); N = np.empty_like(T); n = A(*up) - T[0] * (A(*up) @ T[0]); N[0] = unit(n)
    for i in range(1, len(C)): n = N[i - 1] - T[i] * (N[i - 1] @ T[i]); N[i] = unit(n)
    return T, N, np.cross(T, N)
def cast(f, O, D, far=4., n=160):
    """last crossing from inside to outside along the rays (start inside)"""
    O, D = np.broadcast_arrays(np.asarray(O, float), np.asarray(D, float)); t = np.linspace(0, far, n); hit = np.zeros(len(O)); v = np.stack([f(O + D * q) for q in t], 1); i = np.where((v < 0).any(1), n - 1 - np.argmax((v < 0)[:, ::-1], 1), 0); i = np.minimum(i, n - 2); a, b = t[i], t[i + 1]
    for _ in range(18): m = (a + b) / 2; w = f(O + D * m[:, None]) < 0; a = np.where(w, m, a); b = np.where(w, b, m)
    return O + D * ((a + b) / 2)[:, None]
