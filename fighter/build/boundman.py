"""Boundman form: one pure function reshapes every part (and the joints of the rig) from the base sculpt.
inflated barrel torso, short legs, huge limbs, giant closed fists, longer wilder hair, and the smooth steam scarf."""
import numpy as np
import limbs as Lm
from sdf import norm, spline, transport

A = lambda *v: np.array(v, float)
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def curve(z, K):
    """smooth interpolation through (z, value) knots."""
    from scipy.interpolate import PchipInterpolator
    k = np.array(sorted(K), float); return PchipInterpolator(k[:, 0], k[:, 1])(np.clip(z, k[0, 0], k[-1, 0]))


# ------------------------------------------------------------------ torso, clothes, legs: one continuous warp of space
CY = -.04
SX = [(0, 1.20), (.35, 1.20), (1.40, 1.28), (1.95, 1.36), (2.35, 1.44), (2.60, 1.50), (2.80, 1.58), (3.05, 1.56), (3.40, 1.38), (3.75, 1.22), (4.05, 1.13), (4.28, 1.05), (4.48, 1.0), (6, 1.0)]
SF = [(0, 1.0), (1.40, 1.16), (1.95, 1.34), (2.35, 1.50), (2.60, 1.55), (2.85, 1.60), (3.10, 1.54), (3.45, 1.34), (3.80, 1.20), (4.10, 1.08), (4.35, 1.0), (6, 1.0)]       # towards the front
SB = [(0, 1.0), (1.40, 1.16), (1.95, 1.30), (2.35, 1.38), (2.80, 1.42), (3.40, 1.30), (3.90, 1.16), (4.30, 1.02), (4.45, 1.0), (6, 1.0)]                                   # towards the back
ZM = [(0, 0.), (.36, .36), (1.40, 1.12), (2.40, 1.90), (2.62, 2.11), (6, 5.49)]                       # feet untouched, shins and shorts shortened, the rest only comes down
DROP = 6 - 5.49


def zm(z): return np.interp(z, *np.array(ZM).T)


def space(P):
    P = np.asarray(P, float); x, y, z = P.T; f = y < CY
    return np.stack([x * curve(z, SX), CY + (y - CY) * np.where(f, curve(z, SF), curve(z, SB)), zm(z)], 1)


def leg(P):
    """limb axis follows the widened hips, the calf keeps its own thickness and tapers to a thin ankle."""
    z = P[:, 2]; J = np.array([Lm.ANK, Lm.KNEE, Lm.HIP]); ax = np.stack([np.interp(z, J[:, 2], J[:, i]) for i in (0, 1)], 1)
    k = curve(z, [(0, 1.06), (.25, 1.06), (.42, 1.0), (1.0, 1.10), (1.40, 1.06), (2.5, 1.0)])[:, None]
    foot = ss(.40, .24, z)[:, None]; kk = k * (1 - foot) + 1.06 * foot; c = ax * (1 - foot) + Lm.ANK[:2] * foot
    o = np.empty_like(P); o[:, :2] = c * np.stack([curve(z, SX), 1 + 0 * z], 1) + (P[:, :2] - c) * kk; o[:, 2] = zm(z)
    return o


def feet(P): return np.stack([Lm.ANK[0] * 1.20 + (P[:, 0] - Lm.ANK[0]) * 1.06, Lm.ANK[1] + (P[:, 1] - Lm.ANK[1]) * 1.06, P[:, 2]], 1)


# ------------------------------------------------------------------ arms: inflate in the sculpted pose, then bend
HAND = 2.25                                                                                            # fist size against the base sculpt
UA, FA = Lm.EL - Lm.SH, Lm.WR - Lm.EL; LU, LF = np.linalg.norm(UA), np.linalg.norm(FA); ua, fa = UA / LU, FA / LF
CU = [(-.3, 1.20), (0, 1.24), (.25, 1.34), (.55, 1.46), (.85, 1.38), (1.0, 1.34), (1.3, 1.34)]
CF = [(-.3, 1.34), (0, 1.36), (.30, 1.66), (.60, 1.90), (.85, 2.10), (1.0, 2.18), (1.3, 2.18)]
SH2 = space(Lm.SH[None])[0] + A(.10, 0, .0); EL2 = SH2 + UA * 1.06; WR2 = EL2 + FA * 1.02


def _tube(P, a, d, L, a2, l, K):
    s = (P - a) @ d; r = P - a - s[:, None] * d; t = s / L; c = curve(t, K)[:, None]
    return a2 + np.where(t < 0, s * c[:, 0], np.where(t > 1, L * l + (s - L) * c[:, 0], s * l))[:, None] * d + r * c


def _hand(P): return WR2 + (P - Lm.WR) * HAND


def fat_arm(P, W):
    """W: weights of the base rig.  Returns the inflated arm, still hanging with an open hand."""
    Q = _tube(P, Lm.SH, ua, LU, SH2, 1.06, CU) * W["upperarm"][:, None] + _tube(P, Lm.EL, fa, LF, EL2, 1.02, CF) * W["forearm"][:, None]
    h = 1 - W["upperarm"] - W["forearm"]; H = _hand(P)
    for n, (p, r) in list(Lm.FING.items()) + [("thumb", (Lm.THUMB, None))]:                            # stubbier, thicker fingers
        for i in range(3):
            w = W[f"{n}{i + 1}"]; d = norm(p[i + 1] - p[i]); q = P - p[i]; H += (q - (q @ d)[:, None] * d) * (w * .20)[:, None]
    return Q + H * h[:, None]


def rot(ax, a):
    x, y, z = norm(ax); c, s = np.cos(a), np.sin(a); K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]]); return np.eye(3) + s * K + (1 - c) * K @ K


def fromto(a, b):
    a, b = norm(a), norm(b); v = np.cross(a, b); n = np.linalg.norm(v)
    return np.eye(3) if n < 1e-9 else rot(v, np.arctan2(n, a @ b))


CURL = norm(np.cross(Lm.HD, -Lm.HB))
FIST = dict(index=(1.28, 1.45, .80), middle=(1.24, 1.42, .80), ring=(1.20, 1.40, .78), pinky=(1.16, 1.36, .76)); TH = ((.62, -.72, .20), (.42, -.42, -.80), (.05, -.05, -1.))
STANCE = dict(upperarm=A(.90, -.10, -.42), forearm=A(.46, -.62, -.62), hand=A(.16, -.72, -.66))        # powerful open stance, fists in front of the hips


def joints0():
    """inflated joints, arm still hanging: name -> (head, tail)."""
    J = {"upperarm": (SH2, EL2), "forearm": (EL2, WR2), "hand": (WR2, _hand(Lm.KN))}
    for n, p in [(n, v[0]) for n, v in Lm.FING.items()] + [("thumb", Lm.THUMB)]:
        for i in range(3): J[f"{n}{i + 1}"] = (_hand(p[i]), _hand(p[i + 1]))
    return J


def arm_pose():
    """bone -> (3x3 rotation, pivot, new pivot)."""
    J = joints0(); T = {}; R = np.eye(3); at = SH2
    for n in ("upperarm", "forearm", "hand"):
        d = norm(J[n][1] - J[n][0]); R = fromto(R @ d, STANCE[n]) @ R; T[n] = (R, J[n][0], at); at = at + R @ (J[n][1] - J[n][0])
    Rh, ph, qh = T["hand"]
    for f in list(FIST) + ["thumb"]:
        a = 0; q = None
        for i in range(3):
            h, t = J[f"{f}{i + 1}"]
            if f == "thumb": Q = fromto(norm(t - h), norm(Lm.HD * TH[i][0] + Lm.HB * TH[i][1] + Lm.HF * TH[i][2]))
            else: a += FIST[f][i]; Q = rot(CURL, a)
            q = qh + Rh @ (h - ph) if i == 0 else q; T[f"{f}{i + 1}"] = (Rh @ Q, h, q); q = q + Rh @ Q @ (t - h)
    return T


def bend(Q, W): return sum(w[:, None] * ((Q - T[1]) @ T[0].T + T[2]) for (n, w), T in ((kv, POSE[kv[0]]) for kv in W.items()))


POSE = arm_pose()


# ------------------------------------------------------------------ hair: every lock grows out from the skull
def hair(P):
    c = A(0, .02, 4.66); d = P - c; r = np.linalg.norm(d, axis=1); k = ss(.30, .66, r) * ss(4.50, 4.78, P[:, 2] + .25 * np.abs(P[:, 0]))
    side = np.clip(np.abs(d[:, 0]) / np.maximum(r, 1e-6), 0, 1)
    return c + d * (1 + k * (.34 + .16 * side))[:, None] - A(0, 0, DROP)


HAT = A(0, .60, 4.05)


def warp(part, P, posed=True):
    """part: name of the geometry cache (left side for paired parts)."""
    P = np.asarray(P, float)
    if part == "arm":
        import rig; W = rig.arm_weights(P); Q = fat_arm(P, W); return bend(Q, W) if posed else Q
    if part == "leg": return leg(P)
    if part == "sandal": return feet(P)
    if part == "hair": return hair(P)
    if part in ("head", "eye"):
        d = np.stack([np.abs(P[:, 0]) - .118, P[:, 2] - 4.640], 1); k = np.exp(-((d / [.088, .080]) ** 2).sum(1) ** 1.5) * ss(-.10, -.16, P[:, 1]); Q = P.copy()
        Q[:, 0] += np.sign(P[:, 0]) * d[:, 0] * .10 * k; Q[:, 2] += d[:, 1] * .24 * k; return Q - A(0, 0, DROP)
    if part in ("ear", "teeth", "gums"): return P - A(0, 0, DROP)
    if part in ("hat", "hatband"): return P + space(HAT[None])[0] - HAT
    if part in ("smoke", "wisps"): return P - A(0, 0, DROP)                                            # modelled directly around the inflated body
    return space(P)                                                                                    # body, marks, jacket, sash, shorts, fur, rope


def bones(B, posed=True):
    """reshape the skeleton returned by rig.bones()."""
    J = joints0(); o = {}
    if posed:
        for n, (h, t) in list(J.items()): R, p, q = POSE[n]; J[n] = (q, q + R @ (t - h))
    for n, (h, t, par) in B.items():
        k, _, sd = n.partition("_"); m = A(-1, 1, 1) if sd == "R" else A(1, 1, 1)
        if k in J: a, b = J[k]
        elif k in ("thigh", "shin", "foot"): a, b = (leg((q * m)[None])[0] if k != "foot" else feet((q * m)[None])[0] for q in (h, t))
        else: a, b = h - A(0, 0, DROP), t - A(0, 0, DROP)
        o[n] = (a * m, b * m, par)
    return o


# ------------------------------------------------------------------ scarf: smooth tapered bands of steam, flat in section, ending in flicks
def band(K, n=150, m=20, flat=.62, up=(0, 0, 1)):
    from meshkit import grid_faces, grid_uv
    C = spline(np.array(K, float), 500); s = np.linspace(0, 499, n); C = np.stack([np.interp(s, np.arange(500), C[:, i]) for i in range(4)], 1); C[:, 3] = np.maximum(C[:, 3], .004)
    T, N, B = transport(C[:, :3], up); a = np.linspace(0, 2 * np.pi, m, endpoint=False)
    V = (C[:, None, :3] + C[:, 3][:, None, None] * (N[:, None] * np.cos(a)[None, :, None] + B[:, None] * (flat * np.sin(a))[None, :, None])).reshape(-1, 3)
    F = grid_faces(m, n, True); uv = grid_uv(m, n, True)
    for row, fl in ((0, True), (n - 1, False)):
        for i in range(m // 2 - 1):
            q = (row * m + i, row * m + i + 1, row * m + m - 2 - i, row * m + m - 1 - i); F.append(q[::-1] if fl else q)
    return V, F, np.concatenate([uv, np.full(((m // 2 - 1) * 8, 2), .5)])


def both(K): return [K, [(-x, y, z, r) for x, y, z, r in K]]


def scarf_mesh():
    """one glowing band: a halo behind the head that comes over the shoulders and runs down the front; flame tongues leave it along its own flow."""
    from meshkit import merge
    half = [(0, 1.16, 5.88, .150), (.52, 1.12, 5.80, .165), (1.00, .98, 5.48, .180), (1.32, .72, 5.02, .190), (1.42, .28, 4.60, .180), (1.38, -.22, 4.42, .160), (1.20, -.70, 4.14, .140), (1.16, -1.06, 3.76, .125), (1.30, -1.24, 3.42, .120), (1.34, -1.30, 3.10, .110), (1.16, -1.36, 2.84, .088), (1.10, -1.38, 2.58, .062), (1.24, -1.34, 2.42, .038), (1.38, -1.30, 2.48, .018), (1.38, -1.30, 2.60, .004)]
    B = [band([(-x * 1.02, y, z + .05 * np.sin(i * 1.3), r * (1 + .10 * np.sin(i * 2.1))) for i, (x, y, z, r) in enumerate(half)][:0:-1] + half, 340, 24)]
    L = [[(.84, 1.02, 5.58, .10), (1.10, .98, 5.66, .135), (1.38, .98, 5.76, .100), (1.56, 1.00, 5.98, .062), (1.54, 1.02, 6.20, .034), (1.40, 1.02, 6.24, .016), (1.34, 1.02, 6.14, .004)],           # curls over the shoulders
         [(1.32, .62, 4.90, .10), (1.52, .52, 4.90, .130), (1.76, .50, 4.90, .100), (2.00, .54, 5.04, .060), (2.04, .56, 5.24, .032), (1.92, .56, 5.32, .014), (1.84, .56, 5.26, .004)],
         [(1.34, .30, 4.56, .10), (1.30, .78, 4.36, .140), (1.36, 1.14, 3.98, .130), (1.60, 1.28, 3.62, .105), (1.94, 1.24, 3.42, .070), (2.22, 1.12, 3.50, .036), (2.26, 1.08, 3.68, .016), (2.14, 1.08, 3.72, .004)]]
    D = [(.86, .03, .10), (1.03, .05, -.10), (1.0, 0, .06)]                                 # the other side is a little different
    for k, (sx, dy, dz) in zip(L, D):
        B += [band(k), band([(-x * sx, y + dy, z + dz, r * .95) for x, y, z, r in k])]
    return merge(B)


def loops_mesh():
    """steam around the forearms and the waist, a separate optional object."""
    from meshkit import merge
    w = POSE["hand"][2] + A(0, 0, DROP); e = POSE["forearm"][2] + A(0, 0, DROP); d = norm(w - e); u = norm(np.cross(d, A(0, 0, 1))); v = np.cross(u, d); K = []
    for i in range(13): t = i / 12; a = -1.2 + t * 7.6; c = e + (w - e) * (.10 + .75 * t); K.append((*(c + (u * np.cos(a) + v * np.sin(a)) * (.56 + .20 * t)), .085 * np.sin(np.pi * t) ** .7 + .005))
    H = [(1.30 * np.cos(a), -.10 + 1.25 * np.sin(a), 2.72 + .16 * np.sin(a * 1.5), .095 * np.sin(np.pi * i / 14) ** .7 + .005) for i, a in ((i, -2.4 + i * .33) for i in range(15))]
    return merge([band(k, 130, 16) for k in both(K)] + [band(H, 160, 16)])
