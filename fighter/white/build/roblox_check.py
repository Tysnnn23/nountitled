"""Re-reads each delivered FBX and checks it against the Roblox rules:  python roblox_check.py <out dir>"""
import sys, os
import numpy as np
import bpy
from io_scene_fbx import parse_fbx

R15 = "Head UpperTorso LowerTorso LeftUpperArm LeftLowerArm LeftHand RightUpperArm RightLowerArm RightHand LeftUpperLeg LeftLowerLeg LeftFoot RightUpperLeg RightLowerLeg RightFoot".split()
bad = []


def ck(ok, msg):
    print(("ok   " if ok else "FAIL ") + msg)
    if not ok:
        bad.append(msg)


def raw(path):
    """what is really written in the file, before any importer has its say."""
    root, _ = parse_fbx.parse(path)
    get = lambda e, n: [c for c in e.elems if c.id == n]
    gs = {p.props[0]: p.props[4:] for p in get(get(root, b"GlobalSettings")[0], b"Properties70")[0].elems}
    nodes = {}
    for m in get(get(root, b"Objects")[0], b"Model"):
        nm = m.props[1].split(b"\x00")[0].decode()
        pr = {p.props[0]: p.props[4:] for p in get(m, b"Properties70")[0].elems}
        nodes[nm] = (m.props[2].decode(), np.array(pr.get(b"Lcl Translation", (0, 0, 0)), float), np.array(pr.get(b"Lcl Rotation", (0, 0, 0)), float), np.array(pr.get(b"Lcl Scaling", (1, 1, 1)), float))
    emb = sum(1 for v in get(get(root, b"Objects")[0], b"Video") if any(len(c.props[0]) > 1000 for c in get(v, b"Content") if c.props))
    return gs, nodes, emb


def check(path, rig, extras):
    print("==", os.path.basename(path), f"{os.path.getsize(path) / 1e6:.1f} MB")
    gs, nodes, emb = raw(path)
    ck(gs[b"UpAxis"][0] == 1 and gs[b"FrontAxis"][0] == 2 and gs[b"FrontAxisSign"][0] == 1, f"Y up, Z front; unit factor {gs[b'UnitScaleFactor'][0]}")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=path)
    ms = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
    ck(emb == len(ms), f"{emb} textures embedded for {len(ms)} meshes")
    arm = next((o for o in bpy.data.objects if o.type == "ARMATURE"), None)
    if rig:
        ck(set(ms) == {b + "_Geo" for b in R15} | set(extras), f"15 R15 meshes{' + ' + ', '.join(extras) if extras else ''}")
        b = arm.data.bones
        ck({x.name for x in b} == set(R15) | {"Root", "HumanoidRootNode"}, "17 joints, standard names")
        par = {x.name: x.parent.name if x.parent else None for x in b}
        want = dict(Root=None, HumanoidRootNode="Root", LowerTorso="HumanoidRootNode", UpperTorso="LowerTorso", Head="UpperTorso")
        for s in ("Left", "Right"):
            want.update({s + "UpperArm": "UpperTorso", s + "LowerArm": s + "UpperArm", s + "Hand": s + "LowerArm", s + "UpperLeg": "LowerTorso", s + "LowerLeg": s + "UpperLeg", s + "Foot": s + "LowerLeg"})
        ck(par == want, "R15 hierarchy")
        ck(all(np.abs((arm.matrix_world @ b[n].matrix_local).translation).max() < 1e-4 for n in ("Root", "HumanoidRootNode", "LowerTorso")), "Root and LowerTorso at 0,0,0")
        limb = {n: v for n, v in nodes.items() if v[0] == "LimbNode"}
        # Blender turns the armature by -90 about X and Root by +90: together the joints end up aligned with the world
        turn = {n: v[2] + (nodes[arm.name][2] if n == "Root" else 0) for n, v in limb.items()}
        ck(len(limb) == 17 and all(np.abs(t).max() < .01 for t in turn.values()) and all(np.abs(v[3] - 1).max() < 1e-4 for v in limb.values()), "every joint axis-aligned in world space, scale 1 (stock animations fit)")
        ck(limb["LeftUpperArm"][1][0] > 0 > limb["RightUpperArm"][1][0], "left is +X when facing +Z")
    tot, lo, hi = 0, np.full(3, 9e9), np.full(3, -9e9)
    for n, o in sorted(ms.items()):
        me = o.data
        t = sum(len(p.vertices) - 2 for p in me.polygons)
        tot += t
        V = np.array([o.matrix_world @ v.co for v in me.vertices])
        lo, hi = np.minimum(lo, V.min(0)), np.maximum(hi, V.max(0))
        uv = np.empty(len(me.loops) * 2, np.float32)
        me.uv_layers[0].data.foreach_get("uv", uv)
        im = [x.image for x in me.materials[0].node_tree.nodes if x.type == "TEX_IMAGE"]
        g = [[(o.vertex_groups[w.group].name, w.weight) for w in v.groups if w.weight > 1e-4] for v in me.vertices]
        inf = max(map(len, g)) if g else 0
        okw = not rig or (1 <= min(map(len, g)) and inf <= 4 and max(abs(sum(w for _, w in q) - 1) for q in g) < .01 and not any(b in ("Root", "HumanoidRootNode") for q in g for b, _ in q))
        s = np.abs(np.array(o.scale) - 1).max()
        ck(t < 20000 and len(me.materials) == 1 and len(me.uv_layers) == 1 and len(im) == 1 and max(im[0].size) <= 2048 and np.isfinite(V).all() and uv.min() >= 0 and uv.max() <= 1 and okw, f"{n:20s} {t:6d} tris  tex {im[0].size[0]}  influences {inf}  size {np.round(np.ptp(V, 0), 2)}")
    print(f"     total {tot} tris, size {np.round(hi - lo, 2)} studs, front is {'-Y' if rig else '?'}")


d = sys.argv[1]
check(f"{d}/Perso_R15.fbx", True, ("Chapeau", "Echarpe", "Vapeur"))
check(f"{d}/Perso_R15_leger.fbx", True, ())
check(f"{d}/Perso_Expressions.fbx", False, ())
print("RESULT", "FAILED: " + "; ".join(bad) if bad else "all checks passed")
sys.exit(bool(bad))
