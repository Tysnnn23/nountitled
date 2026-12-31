"""python validate.py <Fighter.blend> <Fighter.glb>   topology of every object, then a clean re-import of the GLB."""
import sys, bpy, numpy as np

blend, glb = sys.argv[1:3]
bad = 0


def check(cond, msg):
    global bad
    if not cond: bad += 1; print("FAIL", msg)


def stats(o):
    me = o.data; nl = np.empty(len(me.polygons), int); me.polygons.foreach_get("loop_total", nl)
    ev = np.empty(len(me.loops), int); me.loops.foreach_get("edge_index", ev); use = np.bincount(ev, minlength=len(me.edges))
    ar = np.empty(len(me.polygons)); me.polygons.foreach_get("area", ar)
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co)
    lv = np.empty(len(me.loops), int); me.loops.foreach_get("vertex_index", lv)
    return dict(v=len(me.vertices), f=len(nl), quad=float((nl == 4).mean()) if len(nl) else 0, over=int((use > 2).sum()), open=int((use == 1).sum()), zero=int((ar < 1e-13).sum()), loose=len(me.vertices) - len(np.unique(lv)), nan=not np.isfinite(co).all(), uv=len(me.uv_layers))


bpy.ops.wm.open_mainfile(filepath=blend)
tot = 0; obs = sorted((o for o in bpy.data.collections["Fighter"].all_objects if o.type == "MESH"), key=lambda o: o.name)
print(f"{'object':34s}{'verts':>9s}{'quads':>9s}  quad%  >2-face  open  zero  loose")
for o in obs:
    s = stats(o); tot += s["f"]
    print(f"{o.name:34s}{s['v']:9d}{s['f']:9d}  {100 * s['quad']:5.1f}  {s['over']:7d}  {s['open']:4d}  {s['zero']:4d}  {s['loose']:5d}")
    check(s["quad"] == 1, o.name + " has non-quads"); check(s["over"] == 0, o.name + " has edges shared by more than two faces"); check(not s["nan"], o.name + " has invalid coordinates")
    check(s["uv"] == 1, o.name + " has no UV map"); check(len(o.data.materials) == 1 and o.data.materials[0], o.name + " has no material")
print("total quads", tot, "| objects", len(obs), "| materials", len({o.data.materials[0].name for o in obs}))
check(not any("row" in o.name and "Brow" in o.name for o in bpy.data.objects), "eyebrow object still present")
check(any(o.data.shape_keys and "Snarl_ClenchedTeeth" in o.data.shape_keys.key_blocks for o in obs), "snarl shape key missing in .blend")
check(all(k.value == 0 for o in obs if o.data.shape_keys for k in o.data.shape_keys.key_blocks[1:]), ".blend opens with the snarl switched on")
check(all(i.packed_file for i in bpy.data.images if i.source == "FILE"), "unpacked texture in .blend")

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
M = [o for o in bpy.data.objects if o.type == "MESH"]; pts = np.array([o.matrix_world @ v.co for o in M for v in o.data.vertices])
tri = sum(len(o.data.polygons) for o in M)
print("GLB objects", len(M), "| triangles", tri, "| height", round(float(np.ptp(pts[:, 2])), 3), "m | images", len(bpy.data.images))
check(len(M) >= 15, "GLB lost objects"); check(np.isfinite(pts).all(), "GLB has invalid coordinates")
check(any(o.data.shape_keys and "Snarl_ClenchedTeeth" in o.data.shape_keys.key_blocks for o in M), "snarl shape key missing in GLB")
check(all(k.value == 0 for o in M if o.data.shape_keys for k in o.data.shape_keys.key_blocks[1:]), "GLB opens with the snarl switched on")
print("RESULT", "FAILED" if bad else "OK", bad)
sys.exit(bool(bad))
