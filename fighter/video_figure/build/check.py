"""Re-reads fighter_rig.fbx in an empty scene, checks it, then renders it in test poses.
   python check.py <folder> report        |   python check.py <folder> <out.png> <pose> <yaw,pitch> <res> [cx/cy/cz/size] [all | final | bare]          bare = before the coating, final = after it"""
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
    of = {o.name: o for o in ms}; kg = lambda o: [sorted((o.vertex_groups[g.group].name, round(g.weight, 4)) for g in v.groups if g.weight > 0) for v in o.data.vertices]
    for p, n in BARE.items():                                                              # the skin lies right under its part and moves with it
        a, b = of.get(PARTS[p][0]), of.get(n); same = a and b and len(a.data.vertices) == len(b.data.vertices) and len(a.data.loops) == len(b.data.loops)
        if not same: bad.append(f"{n}: missing or not the twin of {PARTS[p][0]}"); continue
        u, v = [np.zeros(len(o.data.loops) * 2) for o in (a, b)]; a.data.uv_layers[0].data.foreach_get("uv", u); b.data.uv_layers[0].data.foreach_get("uv", v); d = np.linalg.norm(coords(a.data) @ np.array(a.matrix_world.to_3x3()).T - coords(b.data) @ np.array(b.matrix_world.to_3x3()).T, axis=1)
        for t, why in ((np.abs(u - v).max() > 1e-4, "other unwrapping"), (kg(a) != kg(b), "other weights"), (np.abs(d - INSET).max() > 2e-3, f"distance {d.min():.4f}..{d.max():.4f}")):
            if t: bad.append(f"{n}: {why}")
    w = {g.name for o in ms for g in o.vertex_groups}; print("total", tot, "| meshes", len(ms), "| bones", len(ao.data.bones), "| root weighted:", "Root" in w, "| size", np.round(hi - lo, 2), "| feet at", round(lo[2], 3)); print("PROBLEMS:" if bad else "OK: no problem found", *bad, sep="\n  " if bad else " ")
SLIM = (.72, .72, .58, .68)                                                                # torso, upper arms, fists, thighs
R = lambda ax, deg: np.array(Matrix.Rotation(np.radians(deg), 3, ax))
def pose(ao, name):
    """test poses, all reached from the pose of the video by turning bones only"""
    pb = ao.pose.bones; up = bpy.context.view_layer.update; M0 = ao.matrix_world.copy(); at = lambda n: np.array((M0 @ pb[n].matrix).translation)
    def turn(n, r, move=(0, 0, 0)): up(); b = pb[n]; m = M0 @ b.matrix; h = m.translation.copy(); b.matrix = M0.inverted() @ (Matrix.Translation(h + Vector(move)) @ Matrix(np.asarray(r).tolist()).to_4x4() @ Matrix.Translation(-h) @ m); up()
    def aim(n, child, d, roll=0): up(); a = Vector(unit(at(child) - at(n)).tolist()); d = Vector(unit(A(*d)).tolist()); turn(n, np.array(Matrix.Rotation(np.radians(roll), 3, d)) @ np.array(a.rotation_difference(d).to_matrix()))
    def arm(n, d, d2=None, roll=0): aim(n + "UpperArm", n + "LowerArm", d, roll); aim(n + "LowerArm", n + "Hand", d2 or d)
    def leg(n, d, d2, foot=0): aim(n + "UpperLeg", n + "LowerLeg", d); aim(n + "LowerLeg", n + "Foot", d2); turn(n + "Foot", R("X", foot))
    def swell(names, centre, f):
        up(); c = at(centre)
        for n in names: turn(n, np.eye(3), (at(n) - c) * (f - 1))
    upright = lambda: turn("LowerTorso", np.stack([L(1, 0, 0) - L(0, 0, 0), L(0, 1, 0) - L(0, 0, 0), L(0, 0, 1) - L(0, 0, 0)], 1).T)          # takes away the tilt the trunk has in the video
    fist = [f"RightFist{i}" for i in (1, 2, 3, 4)]
    if name == "rest": return
    upright()
    if name == "stand": arm("Right", (-.62, -.15, -.75), (-.35, -.35, -.87)); turn("LeftUpperArm", np.eye(3), (.1, .05, -.95)); arm("Left", (.62, -.15, -.75), (.35, -.35, -.87)); leg("Right", (-.2, -.06, -1), (-.06, .06, -1)); leg("Left", (.2, -.06, -1), (.06, .06, -1))
    if name == "slim":                                                                     # start of the transformation: same stance, every volume drawn in
        turn("UpperTorso", R("X", 6)); arm("Right", (-.50, -.12, -.85), (-.22, -.30, -.92)); turn("LeftUpperArm", np.eye(3), (.05, .05, -.95)); arm("Left", (.50, -.12, -.85), (.22, -.30, -.92)); leg("Right", (-.2, -.06, -1), (-.06, .06, -1)); leg("Left", (.2, -.06, -1), (.06, .06, -1)); ring = lambda n: [f"{n}{i}" for i in (1, 2, 3)]; swell(ring("TorsoVolume"), "UpperTorso", SLIM[0])
        for n in ("Right", "Left"): swell(ring(n + "ArmVolume"), n + "UpperArm", SLIM[1]); swell(ring(n + "Fist") + [n + "Fist4"], n + "Hand", SLIM[2]); swell(ring(n + "LegVolume"), n + "UpperLeg", SLIM[3])
    if name == "punch": turn("UpperTorso", R("X", 10) @ R("Z", 12)); arm("Right", (.12, -1, -.05)); arm("Left", (.8, .35, -.3), (.5, -.75, .1)); leg("Right", (-.2, -.6, -.8), (0, .25, -1)); leg("Left", (.25, .35, -.9), (.05, .7, -.7))
    if name == "giant": turn("UpperTorso", R("X", 8) @ R("Z", 14)); arm("Right", (0, -1, 0)); swell(fist, "RightHand", 2.6); arm("Left", (.8, .5, -.4)); leg("Right", (-.2, -.5, -.85), (0, .2, -1)); leg("Left", (.25, .4, -.9), (.05, .6, -.8))
    if name == "kick": turn("LowerTorso", R("X", -18)); arm("Right", (-.8, .3, -.3)); arm("Left", (.8, .3, -.3)); leg("Right", (-.15, .3, -1), (0, 1, -.35)); leg("Left", (.1, -1, .1), (.05, -1, .15), -50)
def flat(ms):
    for o in ms:
        for i, m in enumerate(o.data.materials): t = [x.image for x in m.node_tree.nodes if x.type == "TEX_IMAGE"]; o.data.materials[i] = scene.ink_material() if not t else emit(m.name, t[0])
def hide(ms, look):
    """what the game shows at the start (bare) and at the end (final)"""
    for o in ms: o.hide_render = look == "final" and o.name.endswith("_Bare") or look == "bare" and (o.name.endswith("_Transformed") or o.name == "Body_Torso")
def emit(n, im): m = bpy.data.materials.new("flat_" + n); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); o, e, t = nt.nodes.new("ShaderNodeOutputMaterial"), nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeTexImage"); t.image = im; nt.links.new(t.outputs[0], e.inputs[0]); nt.links.new(e.outputs[0], o.inputs[0]); return m
if __name__ == "__main__":
    f, o, *a = sys.argv[1:]
    if o == "report": report(f)
    else:
        name, view, res = a[:3]; c = [float(q) for q in (a[3] if len(a) > 3 else "0/0/4.6/10.5").split("/")]; ao, ms = read(f); flat(ms); hide(ms, a[4] if len(a) > 4 else "all"); pose(ao, name); sc = bpy.context.scene; scene.stage(sc); y, p = [float(q) for q in view.split(",")]; look.ortho(sc, y, p, c[:3], c[3], int(res)); look.shoot(o)
