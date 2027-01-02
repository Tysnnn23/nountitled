"""Re-reads fighter_rig.fbx in an empty scene, checks it, then renders it in test poses.
   VF_POSE=stand python check.py <folder> report        |   python check.py <folder> <out.png> <pose> <yaw,pitch> <res> [cx/cy/cz/size]"""
import sys, json
from rig import *
import look, scene
def read(folder):
    # Roblox reads 1 file centimetre as 1 stud; Blender reads metres, hence the factor 100
    bpy.ops.wm.read_factory_settings(use_empty=True); import addon_utils; addon_utils.enable("cycles", default_set=True); addon_utils.enable("io_scene_fbx", default_set=True); bpy.ops.import_scene.fbx(filepath=f"{folder}/fighter_rig.fbx", automatic_bone_orientation=False); ao = next(o for o in bpy.data.objects if o.type == "ARMATURE"); ao.scale *= 100; bpy.context.view_layer.update(); return ao, [o for o in bpy.data.objects if o.type == "MESH"]
def report(folder):
    ao, ms = read(folder); bad = []; tot = 0; lo, hi = np.full(3, 9e9), np.full(3, -9e9); print(f"{'mesh':22}{'tris':>7}{'verts':>7}{'max bones/vertex':>18}{'weight sum':>18}  texture")
    for o in sorted(ms, key=lambda o: o.name):
        me = o.data; n = sum(len(p.vertices) - 2 for p in me.polygons); tot += n; c = [len([g for g in v.groups if g.weight > 0]) for v in me.vertices]; s = [sum(g.weight for g in v.groups) for v in me.vertices]; W = coords(me) @ np.array(o.matrix_world.to_3x3()).T + np.array(o.matrix_world.translation); lo, hi = np.minimum(lo, W.min(0)), np.maximum(hi, W.max(0)); im = [x.image.name if x.image.size[0] else "MISSING " + x.image.name for m in me.materials if m and m.node_tree for x in m.node_tree.nodes if x.type == "TEX_IMAGE"]; un = {g.name for g in o.vertex_groups} - {b.name for b in ao.data.bones}
        print(f"{o.name:22}{n:7}{len(me.vertices):7}{max(c):18}{min(s):9.3f}..{max(s):.3f}  {im}"); u = np.zeros(len(me.loops) * 2); me.uv_layers and me.uv_layers[0].data.foreach_get("uv", u)
        for t, why in ((n > 20000, "over 20 000 triangles"), (max(c) > 4, "more than 4 bones"), (min(c) < 1, "vertex without bone"), (abs(min(s) - 1) > .01, "weights do not add to 1"), (bool(un), f"unknown bones {un}"), ("Ink" not in o.name and (not im or "MISSING" in im[0]), "no texture"), (u.min() < -1e-3 or u.max() > 1.001, "uv out of range"), (not any(m.type == "ARMATURE" for m in o.modifiers), "not skinned")):
            if t: bad.append(f"{o.name}: {why}")
    w = {g.name for o in ms for g in o.vertex_groups}; print("total", tot, "| meshes", len(ms), "| bones", len(ao.data.bones), "| root weighted:", "Root" in w, "| size", np.round(hi - lo, 2), "| feet at", round(lo[2], 3)); print("PROBLEMS:" if bad else "OK: no problem found", *bad, sep="\n  " if bad else " ")
R = lambda ax, deg: np.array(Matrix.Rotation(np.radians(deg), 3, ax))
def pose(ao, name):
    pb = ao.pose.bones; up = bpy.context.view_layer.update; M0 = ao.matrix_world.copy()
    def turn(n, r, move=(0, 0, 0)): up(); b = pb[n]; m = M0 @ b.matrix; h = m.translation.copy(); b.matrix = M0.inverted() @ (Matrix.Translation(h + Vector(move)) @ Matrix(r.tolist()).to_4x4() @ Matrix.Translation(-h) @ m); up()
    def arm(n, d, u, elbow=None):
        m = A(1, 1, 1) if n == "Right" else A(-1, 1, 1); up(); cur = np.array((M0 @ pb[n + "UpperArm"].matrix).to_3x3().normalized()); rest = np.array((M0 @ pb[n + "UpperArm"].bone.matrix_local).to_3x3().normalized()); turn(n + "UpperArm", _f(A(*d), A(*u)).T @ _f(ARM_DIR * m, ARM_UP * m) @ rest @ cur.T)
        if elbow is not None: turn(n + "LowerArm", elbow)
    def swell(names, centre, f):
        up(); c = np.array((M0 @ pb[centre].matrix).translation)
        for n in names: p = np.array((M0 @ pb[n].matrix).translation); turn(n, np.eye(3), (p - c) * (f - 1))
    def legs(a, b, c=0, d=0): turn("RightUpperLeg", R("X", a)); turn("RightLowerLeg", R("X", b)); turn("LeftUpperLeg", R("X", c)); turn("LeftLowerLeg", R("X", d))
    if name == "punch": turn("UpperTorso", R("X", 12) @ R("Z", 14)); turn("Head", R("X", -10) @ R("Z", -12)); arm("Right", (.12, -1, -.05), (.1, 0, 1)); arm("Left", (.95, .35, .15), (0, -.2, 1), R("X", -70)); legs(-38, 52, 22, 22)
    if name == "video": turn("LowerTorso", R("X", -8)); turn("Head", R("X", 12)); arm("Right", (-.15, -1, -.25), (.1, 0, 1)); arm("Left", (.75, .1, .65), (-.5, -.2, .8)); legs(-75, 95, -75, 95)
    if name == "giant": turn("UpperTorso", R("X", 10) @ R("Z", 18)); arm("Right", (.0, -1, .0), (.1, 0, 1)); swell([f"RightFist{i}" for i in (1, 2, 3, 4)], "RightHand", 2.6); arm("Left", (.8, .5, -.4), (-.5, -.2, .8)); legs(-30, 35, 25, 20)
    if name == "kick": turn("LowerTorso", R("X", -18)); turn("UpperTorso", R("X", 14)); arm("Right", (-.8, .3, -.3), (-.3, -.3, 1)); arm("Left", (.8, .3, -.3), (.3, -.3, 1)); legs(35, 70, -78, 5)
    if name == "slim": swell([f"TorsoVolume{i}" for i in (1, 2, 3)], "UpperTorso", .72); [swell([f"{s}ArmVolume{i}" for i in (1, 2, 3)], s + "UpperArm", .6) for s in ("Right", "Left")]; [swell([f"{s}Fist{i}" for i in (1, 2, 3, 4)], s + "Hand", .6) for s in ("Right", "Left")]
def _f(d, u): d = unit(d); u = unit(u - d * (u @ d)); return np.stack([np.cross(u, d), u, d])
def flat(ms):
    for o in ms:
        for i, m in enumerate(o.data.materials): t = [x.image for x in m.node_tree.nodes if x.type == "TEX_IMAGE"]; o.data.materials[i] = scene.ink_material() if not t else emit(m.name, t[0])
def emit(n, im): m = bpy.data.materials.new("flat_" + n); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); o, e, t = nt.nodes.new("ShaderNodeOutputMaterial"), nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeTexImage"); t.image = im; nt.links.new(t.outputs[0], e.inputs[0]); nt.links.new(e.outputs[0], o.inputs[0]); return m
if __name__ == "__main__":
    f, o, *a = sys.argv[1:]
    if o == "report": report(f)
    else:
        name, view, res = a[:3]; c = [float(q) for q in (a[3] if len(a) > 3 else "0/0/4.6/10.5").split("/")]; ao, ms = read(f); flat(ms); pose(ao, name); sc = bpy.context.scene; scene.stage(sc); y, p = [float(q) for q in view.split(",")]; look.ortho(sc, y, p, c[:3], c[3], int(res)); look.shoot(o)
