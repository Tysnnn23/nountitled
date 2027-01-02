"""Roblox version of the approved figure, unchanged: same pose, same volumes, same drawings; only lighter, with a skeleton placed inside that pose.
   VF_CACHE=<video cache> VF_TEX=<video textures, torso with its markings> python rig_video.py <out> [part..]   (parts first, in parallel; then without parts)"""
import rig, body
from rig import *
assert not STAND
K_ = 0.7266                                                                                # world -> studs, same size as before
rig.INK_SCALE = 1.0; KNEE = .55
S_, E_, C_, F_L = place(541, 101, .60), place(629, 57, 1.35), place(588, 92, -.1), place(604, 76, .55)          # left arm: shoulder, elbow, fist, forearm
DL = unit(C_ - E_); WL = np.linalg.norm(C_ - E_) - 1.15; UL = unit(S_ - E_)
DR, UR = unit(ARM_C - ARM_V), A(.09, -.38, .92)
def seg(P, a, b): t = np.clip((P - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1); return np.linalg.norm(P - a - t[:, None] * (b - a), axis=1), t
LEGS = {"Right": body.leg_right(), "Left": body.leg_left()}; HIP = {"Right": torso(A(-.78, 0, -.35)), "Left": torso(A(.78, 0, -.35))}
KNOT, TAIL2, TAIL3 = place(551, 281, .75), place(582, 284, 1.05), place(602, 253, 1.3)


def skeleton():
    B = {}; add = lambda n, p, parent: B.__setitem__(n, (np.asarray(p, float), parent)); ring = lambda c, x, y, r: [c + r * (np.cos(a) * x + np.sin(a) * y) for a in np.radians([90, 210, 330])]
    add("Root", (0, 0, 0), None); add("LowerTorso", L(0, .05, -.10), "Root"); add("UpperTorso", L(0, .10, .55), "LowerTorso"); c = L(0, .10, 2.2); x = unit(L(.1, .1, 2.2) - c); y = L(0, .2, 2.2) - c; y = unit(y - x * (x @ y))
    for i, p in enumerate(ring(c, x, y, 7.)): add(f"TorsoVolume{i + 1}", p, "UpperTorso")
    add("Head", L(-.29, -.10, 4.72), "UpperTorso"); add("Hat", load("hat")[0].mean(0), "UpperTorso"); add("JacketBack", L(0, 1.45, 2.9), "UpperTorso")
    for n in ("Right", "Left"):
        if n == "Right": S, E, H, d1, d2, u = ARM_V, ARM_V + DR * ELBOW, ARM_V + DR * WRIST, DR, DR, UR
        else: S, E, H, d1, d2, u = S_, E_, E_ + DL * WL, unit(E_ - S_), DL, A(-.5, -.2, .8)
        add(n + "UpperArm", S, "UpperTorso"); add(n + "LowerArm", E, n + "UpperArm"); add(n + "Hand", H, n + "LowerArm"); q = lambda d: (lambda v: (np.cross(v, d), v))(unit(u - d * (u @ d)))
        for i, p in enumerate(ring(S + d1 * (1.1 if n == "Right" else .9), *q(d1), 5.)): add(f"{n}ArmVolume{i + 1}", p, n + "UpperArm")
        for i, p in enumerate(ring(H, *q(d2), 8.)): add(f"{n}Fist{i + 1}", p, n + "Hand")
        add(f"{n}Fist4", H + d2 * 9., n + "Hand"); g = LEGS[n]; add(n + "UpperLeg", HIP[n], "LowerTorso"); add(n + "LowerLeg", g.K, n + "UpperLeg"); add(n + "Foot", g.N, n + "LowerLeg"); d = unit(g.K - HIP[n])
        for i, p in enumerate(ring(HIP[n], *(lambda v: (np.cross(v, d), v))(unit(A(0, 0, 1) - d * d[2])), 5.)): add(f"{n}LegVolume{i + 1}", p, n + "UpperLeg")          # ring square to the thigh, centred on the hip: the thigh swells around its own axis
    add("SashTail1", KNOT, "LowerTorso"); add("SashTail2", TAIL2, "SashTail1"); add("SashTail3", TAIL3, "SashTail2"); return B


def fist_w(P, B, n, t, wrist, f):
    F = [B[f"{n}Fist{i}"][0] for i in (1, 2, 3)]; tip = B[f"{n}Fist4"][0]; M = np.linalg.inv(np.stack([a - tip for a in F], 1)); q = (P - tip) @ M.T; return np.where((t > wrist)[:, None], np.column_stack([q, 1 - q.sum(1)]), np.column_stack([1 / 3 + (bary3(P, F) - 1 / 3) / np.maximum(f, .06)[:, None] ** .2, 0 * t])) * f[:, None]          # towards the elbow the forearm keeps more of the swelling than of the turn of the wrist
def w_arm(P, B, n, fore=None):
    U = [B[f"{n}ArmVolume{i}"][0] for i in (1, 2, 3)]
    if n == "Right": t = (P - ARM_V) @ DR; e, f, wr = step(ELBOW - .75, ELBOW + .15, t), step(ELBOW + .15, WRIST, t), WRIST
    else: a, _ = seg(P, S_, E_); b, _ = seg(P, E_, C_); e = step(-.50, .50, a - b); t = (P - E_) @ DL; f = step(.25, WL, t); wr = WL
    if fore is not None: e, f = fore * 1., f * fore                                        # two closed volumes that turn on each other at the elbow
    own = .12 * ((fore == 0) if fore is not None else step(ELBOW - .75, ELBOW - 1.2, t)); w1 = (bary3(P, U) - own[:, None] / 3) * (1 - e)[:, None]          # the bone of the arm itself keeps a small share (importers may drop a bone that moves nothing), taken evenly from the three volume bones: the swelling stays whole
    w2 = fist_w(P, B, n, t, wr, f * e); hand = .12 * (t <= wr) * step(wr - .14, wr - .07, t) * e; w2[:, :3] += ((e * (1 - f) * (hand > 0) - hand) / 3)[:, None]
    return {**{f"{n}ArmVolume{i + 1}": w1[:, i] for i in range(3)}, n + "UpperArm": own * (1 - e), n + "LowerArm": e * (1 - f) * (hand == 0), n + "Hand": hand, **{f"{n}Fist{i + 1}": w2[:, i] for i in range(4)}}
def w_leg(P, B, n): g = LEGS[n]; a, _ = seg(P, g.K, g.N); b, _ = seg(P, g.N, g.T); f = step(-.12, .12, a - b); return {n + "LowerLeg": 1 - f, n + "Foot": f}
def thigh(P, B, n, v): u = bary3(P, [B[f"{n}LegVolume{i}"][0] for i in (1, 2, 3)]); return u * v[:, None] + (1 - v[:, None]) / 3          # v = 0: the three bones together move like the thigh bone alone
def shape(p, V):
    """the knee end of the lower leg, hidden in the cuff, is drawn in so that it stays inside the cloth when the leg straightens"""
    if p not in ("legR", "legL"): return V
    g = LEGS["Right" if p == "legR" else "Left"]; r = V - g.K; return g.K + r * (1 - KNEE * (1 - step(-.30, .12, r @ unit(g.N - g.K))))[:, None]
def w_shorts(P, B):
    """two thighs joined in the middle: the swelling fades out towards the seam, where the plain thigh bones take over, so that no vertex needs more than 4 bones"""
    d, t = zip(*[seg(P, HIP[n], LEGS[n].K) for n in ("Right", "Left")]); g = d[0] - d[1]; r = step(-.45, .45, g); lg = np.where(r < .5, step(-.02, .55, t[0]), step(-.02, .55, t[1])); out = {"LowerTorso": 1 - lg}; v = step(.45, 1.15, np.abs(g)); seam = np.abs(g) < .45
    for n, k, q in (("Right", 1 - r, t[0]), ("Left", r, t[1])):
        c = .5 * step(.72, 1.0, q); u = thigh(P, B, n, v * (1 - .5 * step(.6, 1., q))) * (lg * k * (1 - c) * ~seam)[:, None]; out[n + "UpperLeg"] = lg * k * (1 - c) * seam; out[n + "LowerLeg"] = lg * k * c
        for i in range(3): out[f"{n}LegVolume{i + 1}"] = u[:, i]
    return out
def w_fur(P, B):
    """follows the hem of the shorts: half thigh (with half its swelling), half lower leg"""
    r = (np.linalg.norm(P - LEGS["Left"].K, axis=1) < np.linalg.norm(P - LEGS["Right"].K, axis=1)) * 1.; out = {}
    for n, k in (("Right", 1 - r), ("Left", r)): u = thigh(P, B, n, np.full(len(P), .5)) * k[:, None] * .5; out.update({n + "LowerLeg": k * .5, **{f"{n}LegVolume{i + 1}": u[:, i] for i in range(3)}})
    return out
def w_jacket(P, B, piece):
    w = w_torso(P, B); Q = torso_inv(P); f = (1 - step(.6, 2.6, Q[:, 2])) * .85 * step(-.2, .8, Q[:, 1]); s = w.pop("LowerTorso") + w.pop("Head"); k = (1 - f) / np.maximum(1 - s, 1e-6); w = {n: a * k for n, a in w.items()}; w["JacketBack"] = f
    for i, n in ((1, "Right"), (2, "Left")):
        t = (P - ARM_V) @ DR if n == "Right" else (P - S_) @ unit(E_ - S_); b = .55 * (1 - step(-.3, 1.0, t)); U = bary3(P, [B[f"{n}ArmVolume{j}"][0] for j in (1, 2, 3)]); here = piece == i
        for a in w: w[a] = np.where(here, 0, w[a])
        for j in range(3): w[f"{n}ArmVolume{j + 1}"] = np.where(here, U[:, j] * (1 - b), 0)
        w["UpperTorso"] = w.get("UpperTorso", 0) + here * b
    return w
def w_sash(P, B, tail):
    w = w_torso(P, B); w.pop("Head"); _, t = seg(P, KNOT, TAIL2); _, t2 = seg(P, TAIL2, TAIL3); a, b = step(.45, 1.0, t), step(.35, 1., t2); q = {"SashTail1": 1 - a, "SashTail2": a * (1 - b), "SashTail3": a * b}; return {**{n: np.where(tail, 0, k) for n, k in w.items()}, **{n: np.where(tail, k, 0) for n, k in q.items()}}
def weights(p, V, F, B):
    if p == "armR": return w_arm(V, B, "Right")
    if p == "armL": i = islands(V, F); far = np.array([np.linalg.norm(V[i == j] - S_, axis=1).min() for j in range(i.max() + 1)]); return w_arm(V, B, "Left", (i != np.abs(far - .76).argmin()) if i.max() else None)
    if p in ("legR", "legL"): return w_leg(V, B, "Right" if p == "legR" else "Left")
    if p == "shorts": return w_shorts(V, B)
    if p == "fur": return w_fur(V, B)
    if p in ("jacket", "sash"):
        i = islands(V, F); n = i.max() + 1; C = [V[i == j] for j in range(n)]
        if p == "jacket": big = int(np.argmax([np.linalg.norm(np.ptp(c, 0)) for c in C])); k = np.array([0 if j == big else 1 if c[:, 0].mean() < -1 else 2 for j, c in enumerate(C)]); return w_jacket(V, B, k[i])
        k = np.array([c[:, 0].min() > KNOT[0] - .6 and len(c) > 12 and np.ptp(c[:, 0]) > .85 for c in C]); return w_sash(V, B, k[i])
    return rig.weights(p, V, F, B)
if __name__ == "__main__":
    b = float(os.environ.get("BUDGET", 1))
    if b != 1: [D.__setitem__(k, int(v * b)) for D in (rig.TRIS,) for k, v in D.items()]
    if len(sys.argv) > 2: [rig.light(p, sys.argv[1]) for p in sys.argv[2:]]
    else:
        B = skeleton(); lo = min(load(p)[0][:, 2].min() for p in ("legR", "legL")); o = A(*B["LowerTorso"][0][:2], lo - .018); B["Root"] = (o, None); rig.build(sys.argv[1], B, weights, o, K_, shape)
