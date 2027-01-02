"""Flat drawing plates (polygons, tapered ink strokes) and the tools that carry them onto a mesh texture."""
import numpy as np
from PIL import Image, ImageDraw
from numba import njit, prange
from field import unit, step, curve
SKIN, MID, DARK, INK = (244, 194, 158), (160, 104, 67), (126, 73, 43), (58, 27, 17)
BLACK, CRIM, DCRIM, HOT, WHITE, SHEEN = (17, 14, 18), (196, 32, 62), (138, 18, 32), (232, 58, 98), (251, 238, 242), (47, 45, 57)


def soft(pts, it=2, closed=True):
    P = np.asarray(pts, float)
    for _ in range(it):
        A, B = (P, np.roll(P, -1, 0)) if closed else (P[:-1], P[1:]); Q = np.stack([A * .78 + B * .22, A * .22 + B * .78], 1).reshape(-1, 2); P = Q if closed else np.concatenate([P[:1], Q, P[-1:]])
    return P
def ribbon(pts, w, tip=(0, 0), n=60):
    """outline of a brush stroke: full width w in the middle, tip = relative width at both ends"""
    P = np.asarray(pts, float); C = curve(np.c_[P, np.zeros(len(P))], n)[:, :2] if len(P) > 2 else P[0] + (P[-1] - P[0]) * np.linspace(0, 1, n)[:, None]; T = unit(np.gradient(C, axis=0)); N = np.stack([-T[:, 1], T[:, 0]], 1); t = np.linspace(0, 1, n); k = np.sin(np.pi * t) ** .7; k = np.maximum(k, np.where(t < .5, tip[0], tip[1])); return np.concatenate([C + N * (w / 2 * k)[:, None], (C - N * (w / 2 * k)[:, None])[::-1]])


class Plate:
    """drawing area; coordinates are those of the traced image, s = pixels per unit, flip: y grows upwards"""
    SS = 2
    def __init__(s, box, scale, col=SKIN, flip=False, clear=False):
        s.box, s.k, s.flip = box, scale * s.SS, flip; s.im = Image.new("RGBA", (int((box[2] - box[0]) * s.k), int((box[3] - box[1]) * s.k)), (*col, 0 if clear else 255)); s.d = ImageDraw.Draw(s.im); s.a = None
    def xy(s, P): P = np.asarray(P, float); x = (P[:, 0] - s.box[0]) * s.k; y = (s.box[3] - P[:, 1]) * s.k if s.flip else (P[:, 1] - s.box[1]) * s.k; return [tuple(p) for p in np.stack([x, y], 1)]
    def poly(s, pts, col, it=2): s.d.polygon(s.xy(soft(pts, it) if it else pts), fill=(*col, 255)); return s
    def line(s, pts, w, col=INK, tip=(0, 0)): s.d.polygon(s.xy(ribbon(pts, w, tip)), fill=(*col, 255)); return s
    def lines(s, L, w, col=INK): [s.line(p, w, col) for p in L]; return s
    def oval(s, c, r, col, ang=0): a = np.linspace(0, 2 * np.pi, 60, endpoint=False); q = np.stack([np.cos(a) * r[0], np.sin(a) * r[1]], 1); g = np.radians(ang); s.d.polygon(s.xy(q @ np.array([[np.cos(g), np.sin(g)], [-np.sin(g), np.cos(g)]]) + np.asarray(c, float)), fill=(*col, 255)); return s
    def fade(s, pts, c0, c1, v0, v1, it=2):
        """polygon filled with a vertical gradient between two heights"""
        m = Image.new("L", s.im.size, 0); ImageDraw.Draw(m).polygon(s.xy(soft(pts, it)), fill=255); y = np.arange(s.im.size[1]) / s.k; y = s.box[3] - y if s.flip else y + s.box[1]; t = step(0, 1, (y - v0) / (v1 - v0))[:, None]; g = (np.array(c0) * (1 - t) + np.array(c1) * t).astype(np.uint8); G = Image.fromarray(np.repeat(g[:, None], 1, 1)).resize(s.im.size, 0).convert("RGBA"); s.im.paste(G, (0, 0), m); return s
    def done(s):
        if s.a is None: s.a = np.asarray(s.im.resize((s.im.size[0] // s.SS, s.im.size[1] // s.SS), Image.BOX))
        return s
    def at(s, P):
        """colour and opacity at the given points, outside = nearest edge"""
        a = s.done().a; k = s.k / s.SS; x = (P[:, 0] - s.box[0]) * k - .5; y = ((s.box[3] - P[:, 1]) if s.flip else (P[:, 1] - s.box[1])) * k - .5; r = look(a, x.astype(np.float32), y.astype(np.float32)); return r[:, :3], r[:, 3] / 255


@njit(parallel=True, cache=True)
def look(a, x, y):
    h, w = a.shape[:2]; o = np.empty((len(x), 4), np.float32)
    for i in prange(len(x)):
        u, v = min(max(x[i], 0), w - 1.001), min(max(y[i], 0), h - 1.001); p, q = int(u), int(v); f, g = u - p, v - q; p1, q1 = min(p + 1, w - 1), min(q + 1, h - 1)
        for c in range(4): o[i, c] = (a[q, p, c] * (1 - f) + a[q, p1, c] * f) * (1 - g) + (a[q1, p, c] * (1 - f) + a[q1, p1, c] * f) * g
    return o


@njit(cache=True)
def _fill(T, U, size, idx, bar, lim):
    for t in range(len(T)):
        x0, y0, x1, y1, x2, y2 = U[t, 0, 0], U[t, 0, 1], U[t, 1, 0], U[t, 1, 1], U[t, 2, 0], U[t, 2, 1]; d = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(d) < 1e-12: continue
        for j in range(max(int(min(y0, y1, y2) - 1), 0), min(int(max(y0, y1, y2) + 2), size)):
            for i in range(max(int(min(x0, x1, x2) - 1), 0), min(int(max(x0, x1, x2) + 2), size)):
                a = ((y1 - y2) * (i + .5 - x2) + (x2 - x1) * (j + .5 - y2)) / d; b = ((y2 - y0) * (i + .5 - x2) + (x0 - x2) * (j + .5 - y2)) / d; c = 1 - a - b; m = min(a, b, c)
                if m >= lim and idx[j, i] < 0: idx[j, i] = t; bar[j, i, 0], bar[j, i, 1], bar[j, i, 2] = a, b, c


class Canvas:
    """texture of a mesh: P = world position, Q = painting-space position, N = world normal of every covered texel"""
    def __init__(s, V, F, uv, Q, size):
        from mesh import normals
        s.size = size; Nv = normals(V, F); T = np.stack([F[:, [0, 1, 2]], F[:, [0, 2, 3]]], 1).reshape(-1, 3); u = uv.reshape(-1, 4, 2).copy(); u[..., 1] = 1 - u[..., 1]; u *= size; U = np.stack([u[:, [0, 1, 2]], u[:, [0, 2, 3]]], 1).reshape(-1, 3, 2)
        idx = np.full((size, size), -1, np.int32); bar = np.zeros((size, size, 3), np.float32); _fill(T, U, size, idx, bar, -.0005); _fill(T, U, size, idx, bar, -.35); s.m = idx >= 0; t = idx[s.m]; b = bar[s.m].astype(float); f = lambda X: (X[T[t]] * b[..., None]).sum(1); s.P, s.Q, s.N = f(V), f(Q), unit(f(Nv)); s.UV = (np.argwhere(s.m)[:, ::-1] + .5) / size; s.UV[:, 1] = 1 - s.UV[:, 1]; s.c = np.zeros((len(s.P), 3), np.float32); s.a = np.ones(len(s.P), np.float32)
    def fill(s, col): s.c[:] = col; return s
    def mix(s, col, a): a = np.broadcast_to(np.asarray(a, np.float32), len(s.c)); s.c = s.c * (1 - a[:, None]) + np.asarray(col, np.float32) * a[:, None]; return s
    def over(s, plate, P, w=1.): c, a = plate.at(P); return s.mix(c, a * w)
    def strokes(s, L, base=None, step=.02):
        """3-D brush strokes [(points, width, colour)], painted in order"""
        from scipy.spatial import cKDTree
        by = []
        for pts, w, col in L:
            C = curve(np.asarray(pts, float), max(12, int(np.linalg.norm(np.diff(np.asarray(pts, float), axis=0), axis=1).sum() / step))) if len(pts) > 2 else np.linspace(pts[0], pts[1], 40); t = np.linspace(0, 1, len(C)); by.append((C, w / 2 * np.sin(np.pi * np.clip(t, .0, 1)) ** .8, np.tile(col, (len(C), 1))))
        C, R, K = [np.concatenate(q) for q in zip(*by)]; d, i = cKDTree(C).query(s.P, k=6, distance_upper_bound=R.max() + .02, workers=4); ok = np.isfinite(d); i = np.where(ok, i, 0); e = np.where(ok, R[i] - d, -1); b = e.argmax(1); r = np.arange(len(b)); return s.mix(K[i[r, b]], np.clip(e[r, b] / .006 + .5, 0, 1))
    def save(s, path, alpha=False, quality=None):
        from scipy.ndimage import distance_transform_edt
        im = np.zeros((s.size, s.size, 3), np.uint8); im[s.m] = np.clip(s.c + .5, 0, 255).astype(np.uint8)
        j = distance_transform_edt(~s.m[::1], return_distances=False, return_indices=True); im = im[j[0], j[1]]
        if alpha: al = np.zeros((s.size, s.size), np.uint8); al[s.m] = np.clip(s.a * 255, 0, 255).astype(np.uint8); im = np.dstack([im, al])
        Image.fromarray(im).save(path)
def toon(x, t, w=.012): return np.clip((x - t) / w + .5, 0, 1)
