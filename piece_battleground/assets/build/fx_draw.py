"""Drawing tools of the effect pictures: tapered strokes, cloud lobes, flat shadows, soft glow. numpy + scipy + pillow, no source image."""
import numpy as np
from PIL import Image
from scipy import ndimage as nd

S = 2  # every picture is drawn twice as large, then reduced
WHITE, BODY, SHADE, DEEP = [np.array(c, float) / 255 for c in ((255, 255, 255), (241, 244, 252), (205, 215, 238), (170, 183, 217))]


def coords(w, h):
    """x to the right, y up, both -1..1 over the short side of a square; for strips, y runs 0 (top row) to 1."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32) + .5
    return x / w * 2 - 1, 1 - y / h * 2


def noise(w, h, scale, octaves=4, seed=0, wrap=True):
    """Smooth noise 0..1 that tiles in both directions. scale = bumps across the width."""
    rng = np.random.default_rng(seed); out = np.zeros((h, w), np.float32); amp = 1; total = 0
    for o in range(octaves):
        n = int(round(scale * 2 ** o)); m = max(1, int(round(n * h / w))); g = rng.random((m, n)).astype(np.float32); g = np.pad(g, 3, mode="wrap" if wrap else "edge")
        yy, xx = np.mgrid[0:h, 0:w]; out += amp * nd.map_coordinates(g, [(yy + .5) / h * m + 2.5, (xx + .5) / w * n + 2.5], order=3, mode="nearest"); total += amp; amp *= .5
    out /= total; lo, hi = np.percentile(out, [1, 99]); return np.clip((out - lo) / (hi - lo), 0, 1)


def curve(points, n=160):
    """Smooth path (Catmull-Rom) through the points, evenly spaced."""
    p = np.array(points, float); p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); out = []
    for i in range(1, len(p) - 2):
        t = np.linspace(0, 1, 40, endpoint=False)[:, None]; a, b, c, d = p[i - 1:i + 3]
        out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    q = np.vstack(out + [p[-2:-1]]); s = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]; u = np.linspace(0, s[-1], n)
    return np.column_stack([np.interp(u, s, q[:, 0]), np.interp(u, s, q[:, 1])])


def stroke(x, y, path, width, start=0., end=1., aspect=1.):
    """Brush stroke: positive inside. width(u) is the half width along the path. aspect = length of one unit of y in units of x."""
    n = len(path); u = np.linspace(0, 1, n); keep = (u >= start) & (u <= end); out = np.full(x.shape, -9., np.float32)
    if keep.sum() < 2: return out
    p = path[keep]; w = np.asarray(width((u[keep] - start) / max(end - start, 1e-6)), float); k = np.array([1, aspect])
    for i in range(len(p) - 1):
        a, b = p[i] * k, p[i + 1] * k; d = b - a; m = max(w[i], w[i + 1]) + .05
        x0, x1, y0, y1 = min(a[0], b[0]) - m, max(a[0], b[0]) + m, min(a[1], b[1]) - m, max(a[1], b[1]) + m
        col = np.where((x[0] >= x0) & (x[0] <= x1))[0]; row = np.where((y[:, 0] * aspect >= y0) & (y[:, 0] * aspect <= y1))[0]
        if not len(col) or not len(row): continue
        sl = np.s_[row[0]:row[-1] + 1, col[0]:col[-1] + 1]; X, Y = x[sl], y[sl] * aspect
        t = np.clip(((X - a[0]) * d[0] + (Y - a[1]) * d[1]) / (d @ d + 1e-9), 0, 1)
        out[sl] = np.maximum(out[sl], w[i] * (1 - t) + w[i + 1] * t - np.hypot(X - a[0] - t * d[0], Y - a[1] - t * d[1]))
    return out


def blob(x, y, cx, cy, r, aspect=1.):
    return r - np.hypot(x - cx, (y - cy) * aspect)


def comma(k=.72, tip=.9, sharp=1.):
    """Width profile of a smoke lick: needle tail, fat belly at k, quick rounded taper."""
    return lambda u: np.where(u < k, np.sin(np.clip(u / k, 0, 1) * np.pi / 2) ** (1.25 * sharp), np.cos(np.clip((u - k) / (1 - k), 0, 1) * np.pi / 2) ** tip)


def edge(f, px):
    """Crisp edge: 0 outside, 1 inside, about one final pixel wide. px = size of a pixel in the field's units."""
    return np.clip(f / (px * S * 1.1) + .5, 0, 1)


def glow(mask, radius, power=1.6):
    """Soft light around a shape, 1 at its edge and 0 at radius pixels (final size)."""
    d = nd.distance_transform_edt(mask < .5); return np.clip(1 - d / (radius * S), 0, 1) ** power


def depth(mask):
    """Distance to the edge inside the shape, in final pixels."""
    return nd.distance_transform_edt(mask > .5) / S


def mix(rgb, color, a):
    return rgb + (np.asarray(color) - rgb) * a[..., None]


def finish(rgb, a, pad=0):
    """Reduce by S with premultiplied colours, keep clean colours under transparent pixels."""
    a = np.clip(a, 0, 1).astype(np.float32)
    if pad: m = pad * S; a[:m] = a[-m:] = 0; a[:, :m] = a[:, -m:] = 0
    h, w = a.shape; r = lambda q: q.reshape(h // S, S, w // S, S, -1).mean((1, 3)); al = r(a); c = r(rgb * a[..., None]) / np.maximum(al, 1e-5)
    low = al[..., 0] < .004; idx = nd.distance_transform_edt(low, return_distances=False, return_indices=True) if low.any() and not low.all() else None
    if idx is not None: c = np.where(low[..., None], c[tuple(idx)], c)
    al = np.where(al < .004, 0, al); return np.concatenate([np.clip(c, 0, 1), al], 2)


def save(path, img):
    Image.fromarray((img * 255 + .5).astype(np.uint8), "RGBA").save(path, optimize=True)


def sheet(frame, grid=4, cell=256):
    """frame(t, size) -> finished RGBA of one cell; t from 0 (first) to 1 (last)."""
    n = grid * grid; out = np.zeros((grid * cell, grid * cell, 4))
    for i in range(n): r, c = divmod(i, grid); out[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = frame(i / (n - 1), cell)
    return out
