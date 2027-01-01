"""Skeleton and smooth skin weights for the Fighter, built from the same joint positions the sculpt uses.
rig(O) adds one armature (47 bones, fingers included) and binds every part."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
from mathutils import Vector
from meshkit import S
import limbs as Lm
import boundman

A = lambda *v: np.array(v, float)
PART = dict(armL="arm", armR="arm", legL="leg", legR="leg", furL="fur", furR="fur", sanL="sandal", sanR="sandal", band="hatband")
M_ = A(-1, 1, 1)


def bones():
    """name -> (head, tail, parent) in sheet units."""
    B = {"hips": (A(0, .06, 2.32), A(0, .06, 2.62), None), "spine": (A(0, .06, 2.62), A(0, .06, 3.15), "hips"), "chest": (A(0, .06, 3.15), A(0, .06, 4.22), "spine"),
         "neck": (A(0, .03, 4.22), A(0, -.02, 4.48), "chest"), "head": (A(0, -.02, 4.48), A(0, -.02, 5.05), "neck")}
    for sd, m in (("L", A(1, 1, 1)), ("R", M_)):
        B["upperarm_" + sd] = (Lm.SH * m, Lm.EL * m, "chest"); B["forearm_" + sd] = (Lm.EL * m, Lm.WR * m, "upperarm_" + sd); B["hand_" + sd] = (Lm.WR * m, Lm.KN * m, "forearm_" + sd)
        for n, (p, r) in list(Lm.FING.items()) + [("thumb", (Lm.THUMB, None))]:
            for i in range(3): B[f"{n}{i + 1}_{sd}"] = (p[i] * m, p[i + 1] * m, f"{n}{i}_{sd}" if i else "hand_" + sd)
        toe = Lm.ANK * A(1, 1, 0) + Lm.FD * .30 + A(0, 0, .10)
        B["thigh_" + sd] = (Lm.HIP * m, Lm.KNEE * m, "hips"); B["shin_" + sd] = (Lm.KNEE * m, Lm.ANK * m, "thigh_" + sd); B["foot_" + sd] = (Lm.ANK * m, toe * m, "shin_" + sd)
    return B


ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def seg(P, a, b):
    ab = b - a; t = (P - a) @ ab / (ab @ ab); c = np.clip(t, 0, 1)
    return np.linalg.norm(P - a - c[:, None] * ab, axis=1), t


def chain(P, joints, names, w):
    """weights along a limb: a soft hand-over at every joint plane."""
    W = {}; rest = np.ones(len(P))
    for i, n in enumerate(names):
        if i + 1 < len(names):
            j = joints[i + 1]; d = joints[i + 1] - joints[i]; e = joints[i + 2] - joints[i + 1]; ax = d / np.linalg.norm(d) + e / np.linalg.norm(e); ax /= np.linalg.norm(ax)
            k = ss(-w[i], w[i], (P - j) @ ax); W[n] = rest * (1 - k); rest = rest * k
        else: W[n] = rest
    return W


def arm_weights(P):
    W = chain(P, [Lm.SH, Lm.EL, Lm.WR, Lm.KN], ["upperarm", "forearm", "hand"], [.16, .09])
    ch = {**{n: p for n, (p, r) in Lm.FING.items()}, "thumb": Lm.THUMB}; D = {n: np.min([seg(P, p[i], p[i + 1])[0] for i in range(3)], 0) for n, p in ch.items()}
    names = list(ch); M = np.stack([D[n] for n in names], 1); own = np.exp(-(M - M.min(1, keepdims=True)) / .010); own /= own.sum(1, keepdims=True)
    hand = W.pop("hand"); keep = np.zeros(len(P))
    for i, n in enumerate(names):
        p = ch[n]; d0 = (p[1] - p[0]) / np.linalg.norm(p[1] - p[0]); k = ss(-.030, .040, (P - p[0]) @ d0)
        if n == "thumb": k = ss(-.02, .07, (P - p[0]) @ d0) * ss(.17, .10, M[:, i])
        f = chain(P, list(p), [n + "1", n + "2", n + "3"], [.026, .022]) if True else None
        for q, v in f.items(): W[q] = hand * own[:, i] * k * v
        keep += own[:, i] * (1 - k)
    W["hand"] = hand * keep
    return W


def weights(k, P):
    ax = np.abs(P[:, 0]); z = P[:, 2]; one = np.ones(len(P))
    if k in ("armL", "armR"):
        sd = k[-1]; return {f"{n}_{sd}": v for n, v in arm_weights(P * (A(1, 1, 1) if sd == "L" else M_)).items()}
    if k in ("legL", "legR"):
        sd = k[-1]; Q = P * (A(1, 1, 1) if sd == "L" else M_)
        return {f"{n}_{sd}": v for n, v in chain(Q, [Lm.HIP, Lm.KNEE, Lm.ANK, Lm.ANK + Lm.FD * .3], ["thigh", "shin", "foot"], [.12, .07]).items()}
    if k in ("sanL", "sanR"): return {"foot_" + k[-1]: one}
    if k in ("furL", "furR"): return {"thigh_" + k[-1]: one}
    if k == "shorts":
        t = ss(2.38, 1.98, z); r = ss(-.07, .07, P[:, 0]); return {"hips": 1 - t, "thigh_L": t * r, "thigh_R": t * (1 - r)}
    if k == "sash": return {"hips": one}
    if k in ("body", "marks"):
        a, b, c = ss(2.45, 2.75, z), ss(2.95, 3.40, z), ss(4.16, 4.42, z) * ss(.42, .22, ax); return {"hips": 1 - a, "spine": a * (1 - b), "chest": a * b * (1 - c), "neck": a * b * c}
    if k == "jacket":
        b = ss(2.85, 3.35, z); return {"spine": 1 - b, "chest": b}
    if k in ("hat", "band", "rope", "smoke", "wisps"): return {"chest": one}
    return {"head": one}                                                   # head, ears, eyes, teeth, hair


def rig(O, bound=False):
    """weights come from the base sculpt; with bound=True the meshes and the joints are then reshaped to the inflated body."""
    B = bones(); B = boundman.bones(B, False) if bound else B; arm = bpy.data.armatures.new("Fighter_Rig"); ao = bpy.data.objects.new("Fighter_Rig", arm); bpy.context.scene.collection.objects.link(ao)
    bpy.context.view_layer.objects.active = ao; ao.select_set(True); bpy.ops.object.mode_set(mode="EDIT")
    for n, (a, b, p) in B.items():
        e = arm.edit_bones.new(n); e.head, e.tail = Vector(a * S), Vector(b * S); e.roll = 0
        if p: e.parent = arm.edit_bones[p]
    bpy.ops.object.mode_set(mode="OBJECT"); arm.display_type = "STICK"; ao.show_in_front = True
    for k, o in O.items():
        me = o.data; P = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", P); P = P.reshape(-1, 3).astype(float) / S
        W = weights(k, P); T = sum(W.values())
        for n, w in W.items():
            g = o.vertex_groups.new(name=n); w = np.round(np.clip(w / np.maximum(T, 1e-6), 0, 1), 2)
            for v in np.unique(w[w > .015]): g.add(np.nonzero(w == v)[0].tolist(), float(v), "REPLACE")
        if bound:
            part = PART.get(k) or ("ear" if "Ear" in k else "eye" if "Eye" in k else k); m = M_ if part in ("arm", "leg", "fur", "sandal") and k[-1] == "R" else A(1, 1, 1)
            me.vertices.foreach_set("co", (boundman.warp(part, P * m, False) * m * S).astype(np.float32).ravel()); me.update()
        m = o.modifiers.new("Armature", "ARMATURE"); m.object = ao
        if len(o.modifiers) > 1: o.modifiers.move(len(o.modifiers) - 1, 0)                 # bend first, then smooth
        o.parent = ao
    return ao
