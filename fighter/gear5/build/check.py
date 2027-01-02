"""Re-reads the delivered FBX files and checks them; dumps what Studio will see:  python check.py <out dir> <json>"""
import sys, json, os
import numpy as np
import bpy
import geo, roblox
bad = []
def ck(ok, m):
    print(("ok   " if ok else "FAIL ") + m)
    ok or bad.append(m)
for f in ("Gear5_R6", "Gear5_R6_leger"):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.fbx(filepath=f"{sys.argv[1]}/{f}.fbx")
    gl = lambda p: np.stack([p[..., 0], p[..., 2], -p[..., 1]], -1)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    ms = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
    ck(set(ms) == set(roblox.ALL), f"{f}: {len(ms)} meshes")
    B = {b.name: arm.matrix_world @ b.matrix_local for b in arm.data.bones}
    ck(set(B) == {roblox.name(j) for j in geo.NAMES} and len(B) == len(geo.NAMES), f"{len(B)} bones, names unique")
    err = max(np.abs(gl(np.array(B[roblox.name(j)].translation)) - geo.JP[j]).max() for j in geo.NAMES)
    ck(err < 1e-4, f"bones at their place ({err:.1e})")
    R = np.array([np.array(m.to_3x3()) for m in B.values()])
    ck(np.abs(R - R[0]).max() < 1e-4 and np.abs(np.abs(R[0]).max(0) - 1).max() < 1e-4, "all bones share the same axes, scale 1")
    tot, D = 0, {}
    for n, o in ms.items():
        me = o.data
        V = gl(np.array([o.matrix_world @ v.co for v in me.vertices]))
        t = len(me.polygons)
        tot += t
        W = [[(o.vertex_groups[g.group].name, g.weight) for g in v.groups if g.weight > 1e-4] for v in me.vertices]
        uv = np.array([l.uv for l in me.uv_layers[0].data])
        im = [x.image for x in me.materials[0].node_tree.nodes if x.type == "TEX_IMAGE"]
        ok = t < 20000 and max(map(len, W)) <= 4 and min(map(len, W)) >= 1 and max(abs(sum(w for _, w in q) - 1) for q in W) < .01 and uv.min() >= 0 and uv.max() <= 1 and len(im) == 1 and im[0].packed_file is not None
        ck(ok, f"  {n:10s} {t:6d} tris, {max(map(len, W))} bones max per point, texture {im[0].size[0]}, size {np.round(np.ptp(V, 0), 2)}")
        D[n] = dict(c=((V.min(0) + V.max(0)) / 2).tolist(), s=np.ptp(V, 0).tolist())
    print("    ", tot, "triangles")
    if f == "Gear5_R6":
        json.dump(dict(P=D, B={k: gl(np.array(m.translation)).tolist() for k, m in B.items()}), open(sys.argv[2], "w"))
print("RESULT", "FAILED " + "; ".join(bad) if bad else "all checks passed")
sys.exit(bool(bad))
