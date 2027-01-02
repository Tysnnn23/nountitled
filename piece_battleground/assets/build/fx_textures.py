"""Draws every picture of the transformation effects into assets/textures.   python fx_textures.py OUT_DIR [names]"""
import os, sys
import numpy as np
from fx_draw import *

TAU = 2 * np.pi
ease = lambda t, p=3: 1 - (1 - np.clip(t, 0, 1)) ** p
step = lambda a, b, t: (lambda q: q * q * (3 - 2 * q))(np.clip((t - a) / (b - a), 0, 1))


def light(field, px, flow, soft, inner=.25, halo=.62, blur=1):
    """Smoke of the clip: white rim, pale body, flat blue-grey shadow shapes, soft white light around. flow = shadow fields [(field, colour, strength)]."""
    a = edge(field, px * blur); d = depth(a); rgb = np.broadcast_to(BODY, a.shape + (3,)).copy()
    for f, color, k in flow: rgb = mix(rgb, color, edge(f, px * blur) * k)
    rgb = mix(rgb, WHITE, np.exp(-(d / (soft * inner)) ** 2)); g = glow(a, soft) * halo
    return mix(rgb, WHITE, 1 - a), np.maximum(a, g)


# ------------------------------------------------------------------ strips for beams: the tail is the top row, the head the bottom row
def ribbon(kind):
    w, h = 256, 1024; x, y = coords(w * S, h * S); px = 2 / w; A = h / w
    wob = .05 * np.sin(y * 4.2 + kind) + .02 * np.sin(y * 9 + 2 * kind); X = x + wob
    st = lambda pts, width, **k: stroke(X, y, curve(pts), width, aspect=A, **k); c = comma
    if kind == 0:  # a long lick whose head rolls over itself, with a thin strand that leaves its back
        P = [(.3, .98), (.16, .6), (-.1, .24), (-.4, -.1), (-.58, -.4), (-.5, -.68), (-.1, -.84), (.34, -.8), (.56, -.64), (.44, -.5), (.14, -.48), (.04, -.58)]; W = lambda u: .012 + .31 * np.clip(u / .52, 0, 1) ** 1.3 * np.clip((1.03 - u) / .5, 0, 1) ** .55
        main = st(P, W); back = st([(.02, .56), (-.46, .2), (-.82, -.1), (-.88, -.36)], lambda u: .06 * c(.6)(u)); tip = st([(.1, -.84), (.5, -.95), (.84, -.84)], lambda u: .1 * (1 - u) ** .8); field = np.maximum.reduce([main, back, tip])
        drops = [(.84, -.62, .05), (.88, -.54, .03), (-.84, -.5, .045), (-.88, -.44, .024), (.46, .3, .026)]
        flow = [(np.minimum(main - .03, -st([(q + .13, v + .016) for q, v in P], W)), SHADE, .7), (st([(.0, .2), (-.26, -.1), (-.42, -.4), (-.34, -.66), (-.02, -.78)], lambda u: .045 * c(.6)(u)), SHADE, .6)]
    elif kind == 1:  # twin strands that cross and part
        P = [(-.34, .97), (-.04, .64), (.08, .3), (-.06, -.1), (-.3, -.46), (-.3, -.78)]; W = lambda u: .38 * np.clip(u / .7, 0, 1) ** 1.35 * np.sqrt(np.clip(1 - np.clip((u - .7) / .31, 0, 1) ** 2, 0, 1)); main = st(P, W)
        Q = [(.3, .8), (.1, .46), (.08, .12), (.3, -.2), (.5, -.5), (.34, -.9)]; V = lambda u: .24 * c(.62, .8)(u); two = st(Q, V); field = np.maximum(main, two); hole = st([(.14, .0), (.1, -.24), (.14, -.52), (.06, -.84)], lambda u: .085 * np.clip(u * 1.6, 0, 1) ** .9); field = np.minimum(field, -hole)
        drops = [(.7, -.72, .045), (.66, -.8, .026), (-.66, -.24, .04), (-.7, -.17, .022), (.36, .6, .024)]
        flow = [(np.minimum(np.minimum(main, field), -st([(p[0] - .11, p[1] + .01) for p in P], W)), SHADE, .9), (np.minimum(np.minimum(two, field), -st([(p[0] - .08, p[1]) for p in Q], V)), SHADE, .75), (st([(-.02, .34), (-.14, .0), (-.38, -.36), (-.4, -.64)], lambda u: .05 * c(.6)(u)), SHADE, .6), (st([(.34, -.2), (.5, -.46), (.42, -.74)], lambda u: .035 * c(.5)(u)), DEEP, .5)]
    else:  # thin whip line
        field = st([(.1, .97), (.16, .5), (-.1, .0), (-.06, -.5), (.16, -.94)], lambda u: .17 * c(.7, 1.1)(u)); field = np.maximum(field, st([(.1, .4), (.26, .1), (.3, -.2)], lambda u: .05 * c(.5)(u)))
        drops = [(-.3, -.6, .03), (-.34, -.54, .018)]; flow = [(st([(.08, .2), (-.02, -.1), (-.0, -.5)], lambda u: .05 * c(.6)(u)), SHADE, .7)]
    for cx, cy, r in drops: field = np.maximum(field, blob(X, y * A, cx, cy * A, r, .5))
    rgb, a = light(field, px, flow, 24 if kind < 2 else 16, blur=3); side = np.clip((1 - np.abs(x)) / .1, 0, 1); end = np.clip((1 - np.abs(y)) / .02, 0, 1)
    return finish(rgb, a * np.minimum(side, end))


def trunk():
    """Length of smoke that tiles: a soft body with long waves for edges, strands that leave it and roll back, a few pale shadows along the flow.
    Nothing pointed: it must not look like feathers. The same picture at both ends."""
    w, h = 512, 1024; n, m = w * S, h * S; x, y = coords(n, m); px = 2 / w; A = 2; again = (-2, 0, 2); wave = lambda k, p: np.sin(np.pi * k * y + p)
    right = .46 + .13 * wave(1, .5) + .05 * wave(2, 2.6); left = .44 + .12 * wave(1, 3.4) + .06 * wave(3, .4)
    line = lambda pts, width: np.maximum.reduce([stroke(x, y, curve([(a, b + o) for a, b in pts], 90), width, aspect=A) for o in again])
    field = np.minimum(right - x, left + x); deep = np.full(x.shape, -9., np.float32)
    for s, cy, out, r, b in [(1, .34, .66, .055, .5), (-1, -.34, .74, .075, .56)]:  # s: side, out: how far the strand goes, r: width, b: length
        field = np.maximum(field, line([(s * .26, cy + b), (s * .54, cy + b * .5), (s * out, cy), (s * (out - .06), cy - b * .5), (s * .36, cy - b)], lambda u: r * comma(.56, .8)(u)))
    field = np.maximum(field, line([(.3, .1), (.56, -.06), (.8, -.24), (.82, -.38), (.62, -.43), (.54, -.34)], lambda u: .1 * comma(.7, .6)(u)))  # one that rolls back
    for cx, cy, b, r, t in [(-.1, .55, .46, .05, .14), (.16, -.05, .5, .06, -.16), (-.16, -.6, .4, .05, .12), (.3, .8, .32, .035, -.08), (-.3, .1, .34, .04, .08)]: deep = np.maximum(deep, line([(cx, cy + b), (cx + t, cy), (cx - t * .3, cy - b)], lambda u: r * comma(.5, 1.)(u)))
    for cx, cy, r in [(.9, -.12, .03), (.84, -.2, .018), (-.9, -.66, .028), (-.82, .2, .02), (.78, .74, .022)]: field = np.maximum.reduce([field] + [blob(x, y * A, cx, (cy + o) * A, r) for o in again])
    T = lambda q: np.vstack([q] * 3); mid = np.s_[m:2 * m]; a = edge(field, px * 5); rgb = mix(np.broadcast_to(BODY, a.shape + (3,)).copy(), SHADE, edge(np.minimum(deep, field - .05), px * 4) * .6)
    rgb = mix(rgb, WHITE, np.exp(-(depth(T(a))[mid] / 20) ** 2)); g = glow(T(a), 44, 1.5)[mid] * .6
    return finish(mix(rgb, WHITE, 1 - a), np.maximum(a, g) * np.clip((1 - np.abs(x)) / .1, 0, 1))


def wind():
    """Speed wind: pale blue hair lines that thicken and die, no body."""
    w, h = 256, 1024; x, y = coords(w * S, h * S); px = 2 / w; A = h / w; rng = np.random.default_rng(3); field = np.full(x.shape, -9., np.float32); core = field.copy()
    for cx, y0, y1, r, b in [(-.02, .95, -.9, .05, .05), (.3, .7, -.55, .032, -.06), (-.34, .5, -.96, .036, .08), (.52, .25, -.8, .02, .04), (-.58, .86, -.1, .02, -.05), (.13, .2, -.97, .02, .03), (-.2, .98, .2, .018, .04), (.68, .9, .3, .014, 0), (-.74, .1, -.6, .014, .02)]:
        pts = [(cx, y0), (cx + b + rng.uniform(-.02, .02), y0 * .6 + y1 * .4), (cx - b * .4, y1)]; field = np.maximum(field, stroke(x, y, curve(pts), lambda u: r * comma(.72, 1.1, 1.3)(u), aspect=A)); core = np.maximum(core, stroke(x, y, curve(pts), lambda u: r * .45 * comma(.75, 1.2)(u), start=.25, aspect=A))
    a = edge(field, px); rgb = mix(np.broadcast_to(np.array([178, 214, 250]) / 255, a.shape + (3,)).copy(), WHITE, edge(core, px)); g = glow(a, 9) * .4
    return finish(rgb, np.maximum(a * .92, g) * np.clip((1 - np.abs(x)) / .08, 0, 1) * np.clip((1 - np.abs(y)) / .02, 0, 1))


# ------------------------------------------------------------------ flipbooks
def cloud(t, size, seed, tones, big):
    """A drawn cloud lit from the upper left: round lobes, each with a flat crescent of shadow and a shadow cast on the lobe behind.
    It swells, rolls, then a few large round bites cut it into crescents and drops."""
    n = size * S; x, y = coords(n, n); px = 2 / size; rng = np.random.default_rng(seed); N = noise(n, n, 2, 2, seed); M = noise(n, n, 2, 2, seed + 1); X = x + (N - .5) * .16; Y = y + (M - .5) * .16
    g = ease(t / .45, 2.4); late = np.clip((t - .4) / .6, 0, 1); lit, mid, dark, line = [np.array(c) / 255 for c in tones]; k = .34 + .66 * g; L = [(0, -.05, .36, 1.)]
    for i in range(7): ang = (i + rng.uniform(-.3, .3)) / 7 * TAU; L.append((np.cos(ang) * rng.uniform(.34, .5) * (1.15 if big else 1), np.sin(ang) * rng.uniform(.3, .44), rng.uniform(.21, .33), rng.uniform(.75, 1.3)))
    for i in range(2): L.append((rng.uniform(-.3, .2), rng.uniform(-.1, .3), rng.uniform(.2, .27), rng.uniform(.8, 1.2)))
    L.sort(key=lambda q: -(q[0] * .8 - q[1]) - q[2] * .5); rgb = np.broadcast_to(mid, (n, n, 3)).copy(); body = np.full((n, n), -9., np.float32); stretch = 1 + .14 * t
    for cx, cy, r, v in L:
        r *= (.4 + .6 * ease(t * v / .34)) * k ** .35 * (1 - .3 * late * v); cx *= k * stretch; cy = cy * k * stretch + .03 * t; f = blob(X, Y, cx, cy, r); m = edge(f, px)
        cast = np.minimum(body, blob(X, Y, cx + r * .2, cy - r * .2, r * 1.03)); rgb = mix(rgb, mid, edge(cast, px)); rgb = mix(rgb, lit, m)
        for off, grow, color, q in ((.3, 1.02, mid, 1), (.14, 1.03, dark, .9)): rgb = mix(rgb, color, edge(np.minimum(f, -blob(X, Y, cx - r * off, cy + r * off * 1.1, r * grow)), px) * m * q)
        a0 = rng.uniform(1.7, 2.5); arc = np.array([(cx + np.cos(a0 - u * 1.5) * r * (.72 - .1 * u), cy + np.sin(a0 - u * 1.5) * r * (.72 - .1 * u)) for u in np.linspace(0, 1, 14)]); rgb = mix(rgb, mid, edge(stroke(X, Y, arc, lambda u: r * .06 * np.sin(np.clip(u, 0, 1) * np.pi)), px) * m * .8)
        lip = np.minimum(f, .011 + .02 * r - f); up = np.clip((cx - X) + (Y - cy), 0, None) / (1.42 * r); rgb = mix(rgb, line, edge(lip, px) * step(.25, .7, up) * step(.2, .45, np.minimum(1, body + .5)) * (body > 0) * .8); body = np.maximum(body, f)
    for j, (bx, by, when, full) in enumerate([(.66, .5, 0, .6), (-.56, -.62, .08, .58), (-.34, .62, .2, .5), (.42, -.6, .28, .46), (-.02, .02, .62, .34)]):
        q = np.clip((late - when) / (1 - when), 0, 1); body = np.minimum(body, -blob(X, Y, bx * (1.25 - .25 * q) * (1 if j < 2 else 1), by * (1.25 - .25 * q), full * q ** .75 * 1.06 - .001)) if q > 0 else body
    return body - .12 * step(.66, 1.05, t), rgb, px


def smoke(t, size):
    body, rgb, px = cloud(t, size, 11, [(255, 255, 255), (219, 227, 245), (192, 203, 231), (172, 184, 217)], True); a = edge(body, px); g = glow(a, 13) * .5
    rgb = mix(rgb, WHITE, np.exp(-(depth(a) / 3) ** 2) * .8); return finish(mix(rgb, WHITE, 1 - a), np.maximum(a, g) * (1 - step(.93, 1, t)), 5)


def dust(t, size, kind=0):
    """A low bank of dust that runs to the sides: wide, torn into wisps as it thins, its foot melts into the floor so that no cut shows there."""
    n = size * S; x, y = coords(n, n); px = 2 / size; rng = np.random.default_rng(37 + 9 * kind); N, M, Q = [noise(n, n, k, 3, 50 + 5 * kind + i) for i, k in enumerate((3, 3, 3))]; X = x + (N - .5) * .3; Y = y + (M - .5) * .24; g = ease(t / .6, 2.2); late = step(.25, 1, t); k = .62 + .38 * g
    lit, mid, dark = [np.array(c) / 255 for c in ((253, 252, 250), (233, 230, 226), (204, 200, 196))]; rgb = np.broadcast_to(mid, (n, n, 3)).copy(); body = np.full((n, n), -9., np.float32); lobes = []
    for i in range(11):
        u = (i + rng.uniform(.2, .8)) / 11 * 2 - 1; high = (1 - u * u) * .62 if kind == 0 else .2 + .5 * step(-1, .8, u) * (1 - step(.75, 1, u)); lobes.append((u * .74 * k, -.36 + high * rng.uniform(.1, 1) * k + .08 * t, (.15 + .2 * (1 - u * u) * rng.uniform(.6, 1.1)) * (.55 + .45 * g)))
    for cx, cy, r in sorted(lobes, key=lambda q: -q[1]):
        f = r - np.hypot((X - cx) * .78, Y - cy); up = ((Y - cy) - (X - cx) * .5) / r + (N - .5); rgb = mix(rgb, mix(mix(np.broadcast_to(dark, rgb.shape), mid, step(-.75, -.45, up)), lit, step(.05, .3, up)), edge(f, px * 2.5)); body = np.maximum(body, f)
    body = body - 1.5 * late * np.clip(Q - .75 + .6 * late, 0, 1) - .05 * late; a = edge(body, px * (2.5 + 6 * late)); foot = step(-.84, -.34, Y); side = np.clip((1 - np.abs(x)) / .1, 0, 1)
    return finish(rgb, a * foot * side * .95 * (1 - step(.88, 1, t)), 5)


def curl(t, size):
    """A lick of smoke that shoots up, rolls over itself, then thins out from the tail and leaves drops."""
    n = size * S; x, y = coords(n, n); px = 2 / size; N = noise(n, n, 2, 2, 8); X = x + (N - .5) * .07; Y = y + (N.T - .5) * .07
    path = curve([(-.3, -.9), (-.16, -.5), (-.34, -.05), (-.3, .36), (.08, .58), (.46, .4), (.42, .08), (.1, .02), (.06, .22)]); end = .22 + .78 * ease(t / .55, 2.2); start = np.clip((t - .38) * 1.35, 0, .84) * end; thin = 1 - .55 * step(.5, 1, t)
    main = stroke(X, Y, path, lambda u: .235 * thin * comma(.66, .75)(u), start, end); sub = stroke(X, Y, curve([(-.24, -.72), (.02, -.4), (.2, -.16), (.5, -.1), (.66, -.26)]), lambda u: .1 * thin * comma(.6)(u), np.clip((t - .3) * 1.3, 0, .9), np.clip((t - .08) * 2.6, .02, 1)); third = stroke(X, Y, curve([(-.32, -.3), (-.56, .0), (-.66, .34), (-.6, .56)]), lambda u: .075 * thin * comma(.6)(u), np.clip((t - .36) * 1.5, 0, .9), np.clip((t - .14) * 2.4, .02, 1))
    field = np.maximum.reduce([main, sub, third]); k = step(.3, .6, t)
    for cx, cy, r, v in [(.7, -.36, .05, .3), (-.6, .62, .05, .4), (.64, .5, .045, .6), (.74, .38, .028, .7), (-.3, .68, .03, .5), (.2, -.42, .03, .6)]: field = np.maximum(field, blob(X, Y, cx * (1 + .12 * t), cy + .1 * t, r * k * (1 - step(.75, 1, t)) * (1.3 - v) * 1.3 - (.02 if k < .05 else 0)))
    shadow = np.minimum(main, -stroke(X + .055, Y - .05, path, lambda u: .235 * thin * comma(.66, .75)(u), start, end)); line = stroke(X, Y, path * .9 + np.array([-.015, .0]), lambda u: .03 * thin * comma(.6)(u), min(start + .18, .95), max(end - .1, .03))
    rgb, a = light(field, px, [(shadow, SHADE, .9), (line, SHADE, .6)], 15); return finish(rgb, a * (1 - step(.93, 1, t)), 5)


# ------------------------------------------------------------------ single pictures
def soft():
    x, y = coords(256 * S, 256 * S); r = np.hypot(x, y); return finish(np.ones(x.shape + (3,)), np.clip(.75 * np.exp(-(r / .42) ** 2) + .35 * np.exp(-(r / .16) ** 2), 0, 1) * np.clip((1 - r) / .2, 0, 1))


def ink():
    """Drop thrown out: round head at the bottom, long tail, two specks torn off."""
    n = 256 * S; x, y = coords(n, n); px = 2 / 256; N = noise(n, n, 3, 2, 4); X = x + (N - .5) * .14; Y = y + (N.T - .5) * .1
    f = np.maximum.reduce([stroke(X, Y, curve([(-.1, .9), (.03, .4), (-.04, -.1), (.0, -.46)]), lambda u: .34 * u ** 1.9 + .012), blob(X, Y, .0, -.46, .36), stroke(X, Y, curve([(.16, -.3), (.34, .0), (.36, .3)]), lambda u: .12 * (1 - u) ** 1.3), blob(X, Y, .3, .56, .07), blob(X, Y, -.3, .2, .085), blob(X, Y, -.26, .4, .04)])
    a = edge(f, px); rgb = mix(np.full(x.shape + (3,), .9), np.array([1., 1, 1]), edge(blob(X, Y, -.1, -.38, .1), px)); return finish(rgb, a * np.clip((1 - np.maximum(np.abs(x), np.abs(y))) / .04, 0, 1))


def ember():
    """Crimson spark: pale hot heart, red blade pointed at both ends, dark red light. Colours are baked in; the top leads."""
    n = 256 * S; x, y = coords(n, n); px = 2 / 256; P = curve([(-.05, .74), (.06, .2), (-.03, -.25), (.05, -.78)]); W = lambda u: .17 * np.sin(np.clip(u, 0, 1) ** .7 * np.pi) ** 1.1 + .004
    f = np.maximum(stroke(x, y, P, W), blob(x, y, .3, -.5, .045)); a = edge(f, px); g = glow(a, 46, 2.4) * .62; rgb = mix(np.broadcast_to(np.array([.84, .04, .09]), x.shape + (3,)).copy(), np.array([1., .2, .2]), a)
    rgb = mix(rgb, np.array([1., .87, .78]), edge(stroke(x, y, P, lambda u: W(u) * .5 - .02), px)); return finish(rgb, np.maximum(a, g) * np.clip((1 - np.hypot(x, y)) / .1, 0, 1))


def crack():
    """Broken ground around the feet: forked cracks that leave the centre, pale broken lip on the lit side, darker dust around."""
    w = 1024; n = w * S; x, y = coords(n, n); px = 2 / w; rng = np.random.default_rng(21); deep = np.full(x.shape, -9., np.float32); lip = deep.copy()
    def crackline(a0, r0, r1, width, level):
        nonlocal deep, lip
        m = 8 if level == 0 else 5; rr = np.linspace(r0, r1, m); ang = a0 + np.cumsum(rng.uniform(-.34, .34, m)) * (.3 if level == 0 else .5); p = np.column_stack([np.cos(ang) * rr, np.sin(ang) * rr]); prof = lambda u: width * (1 - u) ** .8 * (.75 + .5 * np.abs(np.sin(u * 17 + a0 * 5)))
        deep = np.maximum(deep, stroke(x, y, p, lambda u: np.interp(u, np.linspace(0, 1, m), prof(np.linspace(0, 1, m))))); lip = np.maximum(lip, stroke(x + .006, y - .007, p, lambda u: np.interp(u, np.linspace(0, 1, m), prof(np.linspace(0, 1, m)) * 1.3)))
        if level < 2:
            for _ in range(2 if level == 0 else 1): i = rng.integers(2, m - 1); crackline(np.arctan2(p[i, 1], p[i, 0]) + rng.choice([-1, 1]) * rng.uniform(.14, .5), rr[i], min(rr[i] + rng.uniform(.14, .34), .96), width * (1 - i / m) * .7, level + 1)
    for i in range(9): crackline(i / 9 * TAU + rng.uniform(-.25, .25), rng.uniform(.03, .07), rng.uniform(.6, .95), rng.uniform(.016, .027), 0)
    a = edge(deep, px); l = edge(lip, px) * (1 - a); N = noise(n, n, 7, 4, 2); r = np.hypot(x, y); stain = np.clip(.5 - r * .62, 0, 1) * (.35 + .65 * N) + np.exp(-(nd.distance_transform_edt(a < .5) / (26 * S)) ** 2) * .28
    rgb = np.broadcast_to(np.array([.16, .12, .1]), x.shape + (3,)).copy(); rgb = mix(rgb, np.array([.05, .035, .04]), a); rgb = mix(rgb, np.array([.86, .8, .7]), l); return finish(rgb, np.maximum.reduce([a, l * .75, stain]) * np.clip((1 - r) / .12, 0, 1))


def crackstrip():
    """Crack that runs outward, tiles along its length (top row joins the bottom row)."""
    w, h = 256, 1024; n, m = w * S, h * S; x, y = coords(n, m); px = 2 / w; A = h / w; rng = np.random.default_rng(6); k = 21; off = rng.uniform(-.26, .26, k); off[-1] = off[0]; wid = rng.uniform(.035, .12, k); wid[-1] = wid[0]; ys = np.linspace(1, -1, k); ys[1:-1] += rng.uniform(-.035, .035, k - 2); d = np.full(x.shape, -9., np.float32); l = d.copy()
    for i in range(k - 1):
        p = np.array([(off[i], ys[i]), (off[i + 1], ys[i + 1])]); f = lambda u, i=i: wid[i] * (1 - u) + wid[i + 1] * u; d = np.maximum(d, stroke(x, y, p, f, aspect=A)); l = np.maximum(l, stroke(x + .07, y - .006, p, lambda u, i=i: f(u) * 1.15, aspect=A))
    for i in (2, 5, 9, 12, 15, 18): s = -1 if off[i] > 0 else 1; p = np.array([(off[i], ys[i]), (off[i] + s * .3, ys[i] - .045), (off[i] + s * .62, ys[i] - .05 - rng.uniform(0, .06))]); d = np.maximum(d, stroke(x, y, p, lambda u: .07 * (1 - u) + .004, aspect=A)); l = np.maximum(l, stroke(x + .05, y - .005, p, lambda u: .08 * (1 - u) + .004, aspect=A))
    a = edge(d, px); q = edge(l, px) * (1 - a); near = nd.distance_transform_edt(np.vstack([a, a, a]) < .5)[m:2 * m] / S; N = noise(n, m, 5, 3, 9); st = np.exp(-(near / 26) ** 2) * (.25 + .4 * N)
    rgb = mix(np.broadcast_to(np.array([.16, .12, .1]), x.shape + (3,)).copy(), np.array([.05, .035, .04]), a); rgb = mix(rgb, np.array([.86, .8, .7]), q); return finish(rgb, np.maximum.reduce([a, q * .75, st]) * np.clip((1 - np.abs(x)) / .1, 0, 1))


def shock():
    """Front of the shockwave, unrolled: along = the circumference (tiles). It stands on the ground with its middle on the floor: the same flames go up from the
    middle on both sides, so the half above the ground is right whichever side of the picture Roblox puts on top. Dense foot, licks of uneven height swept one way."""
    w, h = 512, 1024; n, m = w * S, h * S; x, y = coords(n, m); px = 2 / w; A = .7; rng = np.random.default_rng(4); X = np.abs(x); field = .2 + .035 * np.sin(y * np.pi * 3) + .03 * np.sin(y * np.pi * 7 + 1) - X; shade = np.full(x.shape, -9., np.float32); cy = -1.
    while cy < .97:
        L = rng.choice([rng.uniform(.3, .46), rng.uniform(.5, .7), rng.uniform(.78, .95)], p=[.3, .3, .4]); r = .05 + .17 * L * rng.uniform(.7, 1.2); lean = rng.uniform(.3, .75) * L
        for o in (-2, 0, 2):
            p = curve([(.02, cy + o), (L * .4, cy + o + lean * .22), (L * .78, cy + o + lean * .66), (L, cy + o + lean * 1.3)], 50); field = np.maximum(field, stroke(X, y, p, lambda u: r * (1 - u) ** .8 * (1 + .5 * np.sin(u * 3)) + .003, aspect=A)); shade = np.maximum(shade, stroke(X + .01, y - .016, p, lambda u: r * .34 * np.sin(np.clip(u * 1.1, 0, 1) * np.pi), aspect=A))
        cy += rng.uniform(.12, .3)
    for i in range(26):
        cx, cy, r = rng.uniform(.45, .93), rng.uniform(-1, 1), rng.uniform(.006, .02)
        for o in (-2, 0, 2): field = np.maximum(field, blob(X, y * A, cx, (cy + o) * A, r))
    T = lambda q: np.vstack([q] * 3); mid = np.s_[m:2 * m]; a = edge(field, px); rgb = mix(np.broadcast_to(BODY, a.shape + (3,)).copy(), SHADE, edge(np.minimum(shade, field), px) * .8); rgb = mix(rgb, WHITE, np.maximum(np.exp(-(X / .24) ** 2), np.exp(-(depth(T(a))[mid] / 7) ** 2))); g = np.maximum(glow(T(a), 30, 1.5)[mid] * .6, .55 * np.exp(-(X / .42) ** 2))
    return finish(mix(rgb, WHITE, 1 - a), np.maximum(a * (1 - .35 * step(.35, .95, X)), g) * np.clip((1 - X) / .05, 0, 1))


def flash():
    """Short flash of the release: solid uneven star with a soft light, no thin icon rays."""
    n = 512 * S; x, y = coords(n, n); px = 2 / 512; rng = np.random.default_rng(5); N = noise(n, n, 3, 3, 3); X, Y = x + (N - .5) * .05, y + (N.T - .5) * .05; f = blob(X, Y, 0, 0, .27); ang = 0
    for i in range(13): ang += TAU / 13 * rng.uniform(.6, 1.4); L = rng.choice([rng.uniform(.42, .6), rng.uniform(.7, .95)], p=[.6, .4]); p = np.array([(0, 0), (np.cos(ang + .05) * L * .5, np.sin(ang + .05) * L * .5), (np.cos(ang) * L, np.sin(ang) * L)]); r = rng.uniform(.09, .17); f = np.maximum(f, stroke(X, Y, p, lambda u: r * (1 - u) ** 1.1))
    a = edge(f, px); rr = np.hypot(x, y); g = np.maximum(glow(a, 34) * .5, .4 * np.exp(-(rr / .4) ** 2)); return finish(np.ones(x.shape + (3,)), np.maximum(a, g) * np.clip((1 - rr) / .1, 0, 1))


def tones():
    """Four flat tones, dark to light: the meshes place their points on it by the angle to the light, which draws flat shadows on them."""
    u = (np.arange(256 * S) + .5) / 256 / S; c = np.where(u[:, None] < .2, DEEP, np.where(u[:, None] < .44, SHADE, np.where(u[:, None] < .62, BODY, WHITE))); return finish(np.broadcast_to(c, (32 * S, 256 * S, 3)).copy(), np.ones((32 * S, 256 * S)))


# ------------------------------------------------------------------ the special attack: flat colours, hard edges
def frames(draw, cell=512):
    """Four drawn pictures, left to right then down."""
    f = [draw(i, cell) for i in range(4)]; return np.concatenate([np.concatenate(f[:2], 1), np.concatenate(f[2:], 1)], 0)


def needle(x, y, angle, near, far, width, lean=0., bend=0.):
    """One sharp blade that leaves the centre: wide at its foot, a point at its end. lean: the foot moves along the circle; bend: half way, as broken."""
    a, b = angle + lean, angle; mid = (near + far) / 2; c = (a + b) / 2 + bend / max(mid, .1)
    p = np.array([(np.cos(a) * near, np.sin(a) * near), (np.cos(c) * mid, np.sin(c) * mid), (np.cos(b) * far, np.sin(b) * far)]); return stroke(x, y, p, lambda u: width * (1 - u) + .0015)


def spikes(k, size):
    """White star with many points and an open middle: bundles of blades, sharp at both ends, that shoot out, come loose, then end as thin shreds further away."""
    n = size * S; x, y = coords(n, n); px = 2 / size; rng = np.random.default_rng(17); f = np.full(x.shape, -9., np.float32); near, far, thick, belly = [(.2, .84, .95, .36), (.27, .97, 1., .32), (.43, .99, .6, .4), (.64, .99, .3, .5)][k]; bundles = 9
    for i in range(bundles):
        middle = (i + rng.uniform(-.2, .2)) / bundles * TAU; reach = rng.uniform(.66, 1); count = int(rng.integers(4, 7)); wide = rng.uniform(.36, .52)
        for j in range(count):
            q = (j + .5) / count * 2 - 1; long = reach * (1 - .4 * abs(q) ** 1.4) * rng.uniform(.7, 1.02); w = rng.uniform(.045, .075) * thick; start = near + rng.uniform(0, .13); bend = rng.uniform(-.05, .05) * (k > 1); gone = rng.random() < (0, 0, .15, .42)[k]; end = max(near + (far - near) * long, start + .1); t = middle + q * wide * .62
            p = np.array([(np.cos(t - q * .1) * start, np.sin(t - q * .1) * start), (np.cos(t + bend) * (start + end) / 2, np.sin(t + bend) * (start + end) / 2), (np.cos(t) * end, np.sin(t) * end)])
            if not gone: f = np.maximum(f, stroke(x, y, curve(p, 40) if k < 2 else p, lambda u: w * np.where(u < belly, u / belly, (1 - u) / (1 - belly)) + .0012))
    a = edge(f, px); r = np.hypot(x, y); rgb = mix(np.ones(x.shape + (3,)), SHADE, a * step(near + .2, near + .02, r) * .6); g = glow(a, 7) * .3
    return finish(mix(rgb, WHITE, 1 - a), np.maximum(a, g) * np.clip((1 - np.maximum(np.abs(x), np.abs(y))) / .015, 0, 1))


def nova(k, size):
    """White star that bursts behind him: a jagged band all around, broken inside, with long uneven points; it widens, thins and breaks."""
    n = size * S; x, y = coords(n, n); px = 2 / size; rng = np.random.default_rng(29); near, far, hole, thick = [(.18, .82, .17, .9), (.34, .97, .36, 1.), (.5, .99, .56, .8), (.62, .99, .7, .62)][k]; f = np.full(x.shape, -9., np.float32); inner = np.full(x.shape, -9., np.float32); m = 31
    for i in range(m):
        a = (i + rng.uniform(-.35, .35)) / m * TAU; long = rng.choice([rng.uniform(.3, .46), rng.uniform(.55, .74), 1.], p=[.56, .26, .18]); w = rng.uniform(.075, .115) * thick; gap = k == 3 and np.sin(a * 5 + 1) > .35; t = rng.uniform(-.1, .1); deep = rng.uniform(.02, .17)
        if not gap: f = np.maximum(f, needle(x, y, a, near - .03, near + (far - near) * long, w, t))
        inner = np.maximum(inner, needle(x, y, a + .1, hole * .5, hole + deep, .085, t))
    f = np.minimum(f, -np.maximum(inner, blob(x, y, 0, 0, hole * .93))); a = edge(f, px); r = np.hypot(x, y); rgb = mix(np.ones(x.shape + (3,)), SHADE, a * step(hole + .12, hole - .02, r) * .6); g = glow(a, 8) * .3
    return finish(mix(rgb, WHITE, 1 - a), np.maximum(a, g) * np.clip((1 - np.maximum(np.abs(x), np.abs(y))) / .015, 0, 1))


def shard():
    """Splinter thrown out: a long blade with one broken side and two chips. The top leads. Drawn white: it takes the colour of its kind."""
    from PIL import ImageDraw
    n = 256 * S; im = Image.new("L", (n, n)); d = ImageDraw.Draw(im); to = lambda pts: [((a + 1) / 2 * n, (1 - b) / 2 * n) for a, b in pts]
    for pts in ([(.08, .97), (.24, -.12), (.14, -.2), (.2, -.56), (.02, -.36), (-.12, -.96), (-.19, -.3), (-.08, -.16), (-.16, .1)], [(-.3, .52), (-.24, .1), (-.38, -.2)], [(.36, .2), (.43, -.14), (.35, -.4)]): d.polygon(to(pts), fill=255)
    a = np.asarray(im, np.float32) / 255; return finish(np.ones(a.shape + (3,)), a)


def fold():
    """Skin of a fold of the arm. Upper half: across = around the arm, down = over the fold: black, crimson where it meets the next one, pink glints with
    a crimson edge, a grey sheen on the back. Lower half: the crimson of its contour."""
    w, h = 512, 256; n, m = w * S, h * S; yy, xx = np.mgrid[0:m, 0:n].astype(np.float32) + .5; u, v = xx / n, yy / m * 2; black, red, hot, pink, grey = [np.array(c) / 255 for c in ((21, 15, 20), (150, 16, 46), (226, 30, 76), (246, 214, 222), (74, 66, 84))]
    rgb = np.broadcast_to(black, (m, n, 3)).copy(); near = lambda c: np.abs((u - c + .5) % 1 - .5)
    for c in (.08, .41, .74): rgb = mix(rgb, grey, np.clip(1 - np.hypot(near(c) / .1, (v - .5) / .2), 0, 1) ** 1.3 * .75)
    line = .05 + .03 * np.sin(u * TAU * 2 + .6) + .02 * np.sin(u * TAU * 5); rgb = mix(rgb, red, np.clip((np.maximum(line - np.abs(v - .2), line * .7 - np.abs(v - .8))) / .012 + .5, 0, 1))
    for c, r in ((.17, .03), (.5, .024), (.83, .028)):
        d = np.hypot(near(c) / r, (v - .36) / .075); rgb = mix(rgb, hot, np.clip((1.5 - d) * 8, 0, 1)); rgb = mix(rgb, pink, np.clip((.92 - d) * 8, 0, 1)); e = np.hypot(near(c + .05) / (r * .34), (v - .38) / .04); rgb = mix(rgb, pink, np.clip((1 - e) * 6, 0, 1))
    return finish(mix(rgb, hot, (v > 1).astype(float)), np.ones((m, n)))


SETS = {"Tones": tones, "Smoke": lambda: sheet(smoke), "Dust": lambda: sheet(dust), "DustB": lambda: sheet(lambda t, c: dust(t, c, 1)), "CurlR": lambda: sheet(curl), "RibbonA": lambda: ribbon(0), "RibbonB": lambda: ribbon(1), "Whip": lambda: ribbon(2), "Trunk": trunk, "Wind": wind, "Glow": soft, "Ink": ink, "Ember": ember, "Crack": crack, "CrackStrip": crackstrip, "Shock": shock, "Flash": flash, "White": lambda: np.ones((64, 64, 4)),
        "Spikes": lambda: frames(spikes), "Nova": lambda: frames(nova), "Shard": shard, "Fold": fold}
if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    for name in sys.argv[2:] or SETS:
        img = SETS[name](); save(f"{out}/TEX_{name}.png", img); print(name, img.shape, flush=True)
        if name == "CurlR": save(f"{out}/TEX_CurlL.png", np.concatenate([np.concatenate([img[r:r + 256, c:c + 256][:, ::-1] for c in range(0, 1024, 256)], 1) for r in range(0, 1024, 256)], 0))
