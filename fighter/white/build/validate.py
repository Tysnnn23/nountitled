"""Checks the delivered files:  python validate.py <blend> <glb>   (exit code 1 on any failure)"""
import sys, os
import numpy as np
import bpy, bmesh

bad = []


def check(ok, msg):
    print(("ok   " if ok else "FAIL ") + msg)
    bad.append(msg) if not ok else None


bpy.ops.wm.open_mainfile(filepath=sys.argv[1])
ms = [o for o in bpy.data.objects if o.type == "MESH"]
nf = nq = 0
for o in ms:
    me = o.data
    nf += len(me.polygons)
    c = np.empty(len(me.polygons), np.int32)
    me.polygons.foreach_get("loop_total", c)
    nq += int((c == 4).sum())
    co = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    bm = bmesh.new()
    bm.from_mesh(me)
    nonman = sum(len(e.link_faces) > 2 for e in bm.edges)
    flip = sum(not e.is_contiguous for e in bm.edges if len(e.link_faces) == 2)
    zero = sum(f.calc_area() < 1e-14 for f in bm.faces)
    loose = sum(not v.link_faces for v in bm.verts)
    closed = not any(len(e.link_faces) == 1 for e in bm.edges)
    vol = bm.calc_volume(signed=True) if closed else 1
    bm.free()
    uv = np.empty(len(me.loops) * 2, np.float32)
    me.uv_layers[0].data.foreach_get("uv", uv)
    k = len(me.shape_keys.key_blocks) - 1 if me.shape_keys else 0
    ok = np.isfinite(co).all() and not (nonman or flip or loose) and vol > 0 and np.isfinite(uv).all() and uv.min() > -.01 and uv.max() < 1.01
    check(ok, f"{o.name:14s} {len(me.polygons):6d} f  quads {100 * (c == 4).mean():5.1f}%  nonman {nonman} flip {flip} zero {zero} loose {loose} closed {closed} vol {'+' if vol > 0 else '-'} uv {uv.min():.2f}..{uv.max():.2f} keys {k}")
check(nq / nf > .97, f"quads {100 * nq / nf:.2f}% of {nf} faces")
V = np.concatenate([np.array([o.matrix_world @ v.co for v in o.data.vertices]) for o in ms if not o.name.startswith("vapor")])
check(abs(V[:, 2].min()) < .01, f"stands on the ground (z min {V[:, 2].min():.4f} m), height {np.ptp(V[:, 2]):.3f} m")
need = dict(head={"Mouth_Laugh", "Mouth_Shout_O", "Mouth_Snarl", "Mouth_Smirk", "Eyes_Wide", "Eyes_Closed_Happy", "Eyes_Focused", "Eyes_Wink_Squint_R"}, brow={"Brows_Focused", "Brows_Raised"}, arm_L={"Hand_Relaxed", "Hand_Open"}, arm_R={"Hand_Relaxed", "Hand_Open"})
for n, ks in need.items():
    have = set(bpy.data.objects[n].data.shape_keys.key_blocks.keys())
    check(ks <= have, f"{n}: shape keys {sorted(ks - have) or 'complete'}")
check(all(i.packed_file for i in bpy.data.images if i.source == "FILE"), "textures packed in the .blend")
names = {o.name for o in ms}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=sys.argv[2])
g = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
check(names <= set(g), f"GLB re-imports with every part ({len(g)} meshes) {sorted(names - set(g)) or ''}")
check(len(g["head"].data.shape_keys.key_blocks) == 9 and len(g["brow"].data.shape_keys.key_blocks) == 3, "GLB keeps the ten face shape keys")
W = np.concatenate([np.array([o.matrix_world @ v.co for v in o.data.vertices]) for n, o in g.items() if n in names and not n.startswith("vapor")])
check(np.abs(W.min(0) - V.min(0)).max() < .002 and np.abs(W.max(0) - V.max(0)).max() < .002, "GLB has the same size and place as the .blend")
for p in sys.argv[1:3]:
    check(os.path.getsize(p) < 95e6, f"{os.path.basename(p)} {os.path.getsize(p) / 1e6:.1f} MB (GitHub limit 100)")
print("RESULT", "FAILED: " + "; ".join(bad) if bad else "all checks passed")
sys.exit(bool(bad))
