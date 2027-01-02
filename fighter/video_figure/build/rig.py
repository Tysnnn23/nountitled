"""Shared tools of the Roblox rig: weights (4 at most per vertex), light triangle meshes, drawings copied onto them, even ink outline, FBX export.  Run through rig_video.py"""
import sys, json
from mesh import *
from pose import *
from scene import PARTS
from mathutils import Vector, Matrix
STUDS = 9.0                                                                                # height in studs, feet to hair tips
TRIS = dict(torso=4200, head=4000, eyes=260, teeth=420, tongue=120, hair=2800, armR=5800, armL=7000, legR=1600, legL=1600, jacket=4200, sash=2800, shorts=2800, fur=3400, rope=1500, hat=1900, band=240)
INK = dict(Ink_Body=("torso", "head", "hair", "hat"), Ink_Limbs=("armR", "armL", "legR", "legL"), Ink_Clothes=("jacket", "sash", "shorts", "fur"))          # the outline: each light mesh pushed outward and turned inside out, so the line is even everywhere
SIZE = dict(torso=2048, head=2048, armR=2048, armL=2048, jacket=2048, shorts=1024, legR=1024, legL=1024, hair=512, fur=1024, sash=1024, rope=512, hat=1024, band=256, eyes=1024, teeth=512, tongue=512)
REDRAW = ("torso", "head", "armR", "armL", "legR", "legL", "jacket", "shorts", "fur", "sash")
INK_SCALE = 1.25
BARE = dict(armR="Arm_R_Bare", armL="Arm_L_Bare", legR="Leg_R_Bare", legL="Leg_L_Bare", torso="Torso_Bare"); INSET = .01          # skin seen before the coating: twin of the part, this many studs under it (drawn by bare.py)
WRIST, ELBOW, LEN = 3.95, 2.35, 5.355                                                      # along the arm, from the shoulder
L = lambda *p: torso(A(*p))


# ------------------------------------------------------------------ joints
def skeleton():
    import body; B = {}; add = lambda n, p, parent: B.__setitem__(n, (np.asarray(p, float), parent)); ring = lambda c, x, y, r: [c + r * (np.cos(a) * x + np.sin(a) * y) for a in np.radians([90, 210, 330])]
    add("Root", (0, 0, 0), None); add("LowerTorso", L(0, .05, -.10), "Root"); add("UpperTorso", L(0, .10, .55), "LowerTorso")
    for i, p in enumerate(ring(L(0, .10, 2.2), A(1, 0, 0), A(0, 1, 0), 7.)): add(f"TorsoVolume{i + 1}", p, "UpperTorso")
    add("Head", L(0, .12, 4.72), "UpperTorso"); add("Hat", L(0, 1.15, 4.75), "UpperTorso"); add("JacketBack", L(0, 1.45, 2.9), "UpperTorso")
    for s, n in ((-1, "Right"), (1, "Left")):
        m = A(1, 1, 1) if s < 0 else A(-1, 1, 1); S = ARM_N; d = ARM_DIR; u = unit(ARM_UP - d * (ARM_UP @ d)); r = np.cross(u, d); P = lambda t: (S + d * t) * m
        add(n + "UpperArm", P(0), "UpperTorso"); add(n + "LowerArm", P(ELBOW), n + "UpperArm"); add(n + "Hand", P(WRIST), n + "LowerArm")
        for i, p in enumerate(ring(S + d * 1.1, r, u, 5.)): add(f"{n}ArmVolume{i + 1}", p * m, n + "UpperArm")
        for i, p in enumerate(ring(S + d * WRIST, r, u, 8.)): add(f"{n}Fist{i + 1}", p * m, n + "Hand")
        add(f"{n}Fist4", P(WRIST + 9.), n + "Hand")
        g = body.leg_right() if s < 0 else body.leg_left(); add(n + "UpperLeg", L(.78 * s, 0, -.35), "LowerTorso"); add(n + "LowerLeg", g.K, n + "UpperLeg"); add(n + "Foot", g.N, n + "LowerLeg")
    K = L(2.05, -.2, .1); z = A(0, 0, -1)
    for i, t in enumerate((0, .8, 1.6)): add(f"SashTail{i + 1}", K + z * t + A(.12 * i, -.05 * i, 0), "LowerTorso" if i == 0 else f"SashTail{i}")
    return B
ARM_DIR = unit((ARM_C - ARM_V) @ ARM_TURN); ARM_UP = unit(A(.09, -.38, .92) @ ARM_TURN)


# ------------------------------------------------------------------ weights: lists of (bone, weight array)
def bary3(P, T):
    """weights of the three ring bones that give back the position in the plane of the ring: moving the bones away from the centre swells the part evenly"""
    a, b, c = T; u, v = b - a, c - a; q = P - a; uu, uv, vv, qu, qv = u @ u, u @ v, v @ v, q @ u, q @ v; D = uu * vv - uv * uv; s = (qu * vv - qv * uv) / D; t = (qv * uu - qu * uv) / D; return np.stack([1 - s - t, s, t], 1)
def w_torso(V, B):
    z = torso_inv(V)[:, 2]; T = [B[f"TorsoVolume{i}"][0] for i in (1, 2, 3)]; s = step(.0, 1.5, z); h = step(4.45, 5.15, z); k = s * (1 - h); w = bary3(V, T) * k[:, None]; return {"LowerTorso": 1 - s, "Head": h, **{f"TorsoVolume{i + 1}": w[:, i] for i in range(3)}}
def w_arm(V, B, n):
    m = A(1, 1, 1) if n == "Right" else A(-1, 1, 1); P = V * m; t = (P - ARM_N) @ ARM_DIR; U = [B[f"{n}ArmVolume{i}"][0] * m for i in (1, 2, 3)]; F = [B[f"{n}Fist{i}"][0] * m for i in (1, 2, 3)]; tip = B[f"{n}Fist4"][0] * m
    e = step(ELBOW - .75, ELBOW + .15, t); f = step(ELBOW + .15, WRIST, t); w1 = bary3(P, U) * (1 - e)[:, None]; over = np.maximum(t - WRIST, 0) / ((tip - ARM_N) @ ARM_DIR - WRIST)
    base = bary3(P - over[:, None] * (tip - (F[0] + F[1] + F[2]) / 3), F) ; w2 = base - (over / 3)[:, None] if 0 else None
    # inside the fist: four bones of a tetrahedron, otherwise the wrist ring fading into the forearm
    M = np.linalg.inv(np.stack([F[0] - tip, F[1] - tip, F[2] - tip], 1)); q = (P - tip) @ M.T; tet = np.column_stack([q, 1 - q.sum(1)]); flat = bary3(P, F); w = np.where((t > WRIST)[:, None], tet, np.column_stack([flat, 0 * t])) * f[:, None]
    return {**{f"{n}ArmVolume{i + 1}": w1[:, i] for i in range(3)}, n + "LowerArm": np.where(t > ELBOW + .15, 1 - f, e), **{f"{n}Fist{i + 1}": w[:, i] for i in range(4)}}
def w_leg(V, B, n):
    K, N = B[n + "LowerLeg"][0], B[n + "Foot"][0]; f = step(.22, -.10, V[:, 2] - N[2]) if 0 else 1 - step(N[2] - .10, N[2] + .22, V[:, 2]); return {n + "LowerLeg": 1 - f, n + "Foot": f}
def w_shorts(V, B):
    z = torso_inv(V)[:, 2]; x = V[:, 0]; leg = 1 - step(-1.25, .05, z); r = step(-.35, .35, x); r = np.where(z < -1.45, (x > 0) * 1., r); out = {"LowerTorso": 1 - leg}
    for n, k in (("Right", 1 - r), ("Left", r)): kz = B[n + "LowerLeg"][0][2]; c = .5 * (1 - step(kz - .15, kz + .75, V[:, 2])); out[n + "UpperLeg"] = leg * k * (1 - c); out[n + "LowerLeg"] = leg * k * c
    return out
def w_fur(V, B): r = (V[:, 0] > 0) * 1.; return {"RightUpperLeg": (1 - r) * .5, "RightLowerLeg": (1 - r) * .5, "LeftUpperLeg": r * .5, "LeftLowerLeg": r * .5}
def w_jacket(V, B, piece):
    w = w_torso(V, B); z = torso_inv(V)[:, 2]; f = (1 - step(.6, 2.6, z)) * .85 * step(-.2, .8, V[:, 1]); w["TorsoVolume1"] = w["TorsoVolume1"]; s = w.pop("LowerTorso") + w.pop("Head"); k = (1 - f) / np.maximum(1 - s, 1e-6); w = {n: a * k for n, a in w.items()}; w["JacketBack"] = f
    for i, n in ((1, "Right"), (2, "Left")):
        m = A(1, 1, 1) if n == "Right" else A(-1, 1, 1); t = (V * m - ARM_N) @ ARM_DIR; b = .55 * (1 - step(-.3, 1.0, t)); U = bary3(V * m, [B[f"{n}ArmVolume{j}"][0] * m for j in (1, 2, 3)]); here = piece == i
        for a in w: w[a] = np.where(here, 0, w[a])
        for j in range(3): w[f"{n}ArmVolume{j + 1}"] = np.where(here, U[:, j] * (1 - b), 0)
        w["UpperTorso"] = w.get("UpperTorso", 0) + here * b
    return w
def w_sash(V, B, tail):
    w = w_torso(V, B); w.pop("Head"); z = B["SashTail1"][0][2] - V[:, 2]; a, b = step(.35, 1.0, z), step(1.15, 1.8, z); t = {"SashTail1": 1 - a, "SashTail2": a * (1 - b), "SashTail3": a * b}; return {**{n: np.where(tail, 0, k) for n, k in w.items()}, **{n: np.where(tail, k, 0) for n, k in t.items()}}
def islands(V, F):
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    e = np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 3]]]); return connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), (len(V),) * 2), False)[1]
def weights(p, V, F, B):
    one = lambda n: {n: np.ones(len(V))}
    if p == "torso": return w_torso(V, B)
    if p == "rope": w = w_torso(V, B); w.pop("LowerTorso"); return w
    if p in ("head", "eyes", "teeth", "tongue", "hair"): return one("Head")
    if p in ("hat", "band"): return one("Hat")
    if p in ("armR", "armL"): return w_arm(V, B, "Right" if p == "armR" else "Left")
    if p in ("legR", "legL"): return w_leg(V, B, "Right" if p == "legR" else "Left")
    if p == "shorts": return w_shorts(V, B)
    if p == "fur": return w_fur(V, B)
    i = islands(V, F)
    if p == "jacket":                                                                     # sheet, right sleeve, left sleeve
        k = np.zeros(len(V), int)
        for j in range(i.max() + 1): c = V[i == j]; k[i == j] = 0 if np.ptp(c[:, 0]) > 4.2 else 1 if c[:, 0].mean() < 0 else 2
        return w_jacket(V, B, k)
    if p == "sash": tail = np.array([np.ptp(V[i == j][:, 2]) > .9 and np.ptp(V[i == j][:, 0]) < 2.5 for j in range(i.max() + 1)])[i]; return w_sash(V, B, tail)


# ------------------------------------------------------------------ light meshes
def decimate(ob, target):
    n = sum(len(f.vertices) - 2 for f in ob.data.polygons); m = ob.modifiers.new("light", "DECIMATE"); m.ratio = min(1, target / n); m.use_collapse_triangulate = True; dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg); old = ob.data; ob.modifiers.clear(); ob.data = me; bpy.data.meshes.remove(old); return me
def redraw(ob, p, size, src, dst):
    """gives the light mesh its own unwrapping and copies the drawing onto it, texel by texel, from the nearest point of the full mesh"""
    from PIL import Image; from plate import Canvas; from scipy.spatial import cKDTree
    me = ob.data; bpy.context.view_layer.objects.active = ob; bpy.ops.object.select_all(action="DESELECT"); ob.select_set(True); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=np.radians(66), island_margin=.006, area_weight=.3); bpy.ops.object.mode_set(mode="OBJECT"); me = ob.data
    uv = np.zeros(len(me.loops) * 2); me.uv_layers[0].data.foreach_get("uv", uv); uv = np.clip(uv, 0, 1).reshape(-1, 3, 2); me.uv_layers[0].data.foreach_set("uv", uv.ravel()); T = np.array([list(f.vertices) for f in me.polygons]); W = coords(me)
    V, F, u, _ = load(p + "_drawn" if os.path.exists(f"{CACHE}/{p}_drawn.npz") else p); im = np.asarray(Image.open(src).convert("RGB")).astype(np.float32); h = len(im); a = Canvas(V, F, u, V, min(h, int(size * 1.0))); col = im[np.clip(((1 - a.UV[:, 1]) * h).astype(int), 0, h - 1), np.clip((a.UV[:, 0] * h).astype(int), 0, h - 1)]
    b = Canvas(W, np.column_stack([T, T[:, 2]]), np.concatenate([uv, uv[:, 2:]], 1).reshape(-1, 2), W, size); from scipy.ndimage import binary_erosion; inner = binary_erosion(a.m, np.ones((3, 3)), 2)[a.m]; a.P, a.N, col = a.P[inner], a.N[inner], col[inner]          # the rim of the islands holds padding, not drawing
    d, i = cKDTree(a.P, balanced_tree=False, compact_nodes=False).query(b.P, 6, workers=int(os.environ.get('CORES', 4))); same = (a.N[i] * b.N[:, None]).sum(2); w = np.clip(same, .02, 1) ** 2 / (d + 2e-3) ** 2; b.c = ((col[i] * w[..., None]).sum(1) / w.sum(1)[:, None]).astype(np.float32); b.c = hidden(b, d[:, 0]) if p == "armL" else b.c; b.save(dst)
def hidden(b, d):
    """what the folded elbow hides has no drawing in the video: plain black coating with a few red strands along the arm"""
    P = b.P; a = unit(P.max(0) - P.min(0)); t = P @ a; q = P - t[:, None] * a; wob = .10 * np.sin(2.1 * t + 3 * q[:, 0]); s = np.sin(7.5 * q[:, 1] + 5 * q[:, 2] + 9 * wob + 1.3 * np.sin(1.7 * t)) * (.75 + .25 * np.sin(2.6 * t + 4 * q[:, 0])); c = np.where((s > .90)[:, None], A(196, 30, 60), np.where((s > .80)[:, None], A(120, 14, 34), A(17, 14, 18)))
    k = step(.24, .27, d)[:, None]; return (b.c * (1 - k) + c * k).astype(np.float32)
def put_weights(ob, W):
    n = len(ob.data.vertices); names = list(W); M = np.clip(np.stack([np.broadcast_to(W[k], n) for k in names], 1), 0, None); order = np.argsort(-M, 1); keep = np.zeros_like(M, bool); np.put_along_axis(keep, order[:, :4], True, 1); M = M * (keep & (M > 1e-3)); M /= M.sum(1, keepdims=True)
    for j, k in enumerate(names):
        idx = np.nonzero(M[:, j])[0]
        if len(idx): g = ob.vertex_groups.new(name=k) if k not in ob.vertex_groups else ob.vertex_groups[k]; [g.add([int(i)], float(M[i, j]), "REPLACE") for i in idx]
def coords(me): V = np.zeros(len(me.vertices) * 3); me.vertices.foreach_get("co", V); return V.reshape(-1, 3)


def material(name, img):
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; b = nt.nodes["Principled BSDF"]; b.inputs["Roughness"].default_value = 1
    if img: t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(img, check_existing=True); nt.links.new(t.outputs[0], b.inputs["Base Color"])
    else: b.inputs["Base Color"].default_value = (.008, .004, .005, 1)
    m.use_backface_culling = True; return m


def light(p, out):
    """phase 1, one part per process: light mesh, its texture and the light hull"""
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None; bpy.ops.wm.read_factory_settings(use_empty=True); name = PARTS[p][0]; s = SIZE[p]; tex = f"{out}/textures"; os.makedirs(tex, exist_ok=True); TEX = os.environ["VF_TEX"]; link = bpy.context.scene.collection.objects.link; V, F, u, _ = load(p); tri = lambda me: np.array([list(f.vertices) for f in me.polygons])
    ob = bpy.data.objects.new(name, to_mesh(V, F, u, name)); link(ob); decimate(ob, TRIS[p]); src = f"{TEX}/{p}.png"
    if p == "torso" and os.path.exists(f"{TEX}/markings.png"): a = Image.open(src).convert("RGBA"); a.alpha_composite(Image.open(f"{TEX}/markings.png").convert("RGBA")); src = f"{CACHE}/torso_marked.png"; a.convert("RGB").save(src, compress_level=1)          # markings and scar become part of the skin
    if p in REDRAW: redraw(ob, p, s, src, f"{tex}/{name}.png")
    else: Image.open(f"{TEX}/{p}.png").convert("RGB").resize((s, s), Image.LANCZOS).save(f"{tex}/{name}.png", optimize=True)
    me = ob.data; uv = np.zeros(len(me.loops) * 2); me.uv_layers[0].data.foreach_get("uv", uv); r = dict(V=coords(me), F=tri(me), uv=np.clip(uv, 0, 1))
    np.savez_compressed(f"{CACHE}/light_{p}.npz", **r); print("light", p, len(r["F"]), flush=True)
def raw(name, V, F, uv=None):
    me = bpy.data.meshes.new(name); me.from_pydata(V.tolist(), [], F.tolist())
    if uv is not None: me.uv_layers.new(name="UVMap").data.foreach_set("uv", uv)
    me.polygons.foreach_set("use_smooth", [True] * len(F)); me.update(); ob = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(ob); return ob
def build(out, B=None, weights=weights, z0=None, k=None, shape=lambda p, V: V):
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None; bpy.ops.wm.read_factory_settings(use_empty=True); import addon_utils; addon_utils.enable("io_scene_fbx", default_set=True); sc = bpy.context.scene; B = B or skeleton(); tex = f"{out}/textures"; os.makedirs(tex, exist_ok=True); TEX = os.environ["VF_TEX"]
    if k is None: top = load("hair")[0][:, 2].max(); z0 = A(0, 0, min(load(p)[0][:, 2].min() for p in ("legR", "legL"))); k = STUDS / (top - z0[2]); B["Root"] = (z0, None)
    arm = bpy.data.armatures.new("Rig"); ao = bpy.data.objects.new("Rig", arm); sc.collection.objects.link(ao); bpy.context.view_layer.objects.active = ao; bpy.ops.object.mode_set(mode="EDIT")
    for n, (p, par) in B.items(): e = arm.edit_bones.new(n); e.head = Vector((p - z0) * k); e.tail = e.head + Vector((0, 0, .35)); e.roll = 0; e.parent = arm.edit_bones[par] if par else None; e.use_deform = n != "Root"           # every bone keeps the axes of the world: simpler to animate by script
    bpy.ops.object.mode_set(mode="OBJECT"); rep = {}; hulls = {}; twins = []; group = {p: g for g, l in INK.items() for p in l}
    def attach(ob): ob.parent = ao; m = ob.modifiers.new("Rig", "ARMATURE"); m.object = ao
    for p in TRIS:
        name = PARTS[p][0]; d = dict(np.load(f"{CACHE}/light_{p}.npz")); W = weights(p, d["V"], np.column_stack([d["F"], d["F"][:, 2]]), B); d["V"] = shape(p, d["V"]); q = lambda F: np.column_stack([F, F[:, 2]]); ob = raw(name, (d["V"] - z0) * k, d["F"], d["uv"]); put_weights(ob, W); ob.data.materials.append(material(name, f"{tex}/{name}.png")); attach(ob); rep[name] = len(d["F"])
        if p in BARE and os.path.exists(f"{tex}/{BARE[p]}.png"): twins.append((BARE[p], (d["V"] - z0) * k - normals(d["V"], q(d["F"])) * INSET, d["F"], d["uv"], W))
        if p in group: V, F = d["V"], d["F"]; h = raw("Ink_" + p, (V + normals(V, q(F)) * PARTS[p][2] * INK_SCALE - z0) * k, F[:, ::-1]); put_weights(h, W); hulls.setdefault(group[p], []).append(h)
    ink = material("Ink_Outline", None)
    for g, l in hulls.items():
        bpy.ops.object.select_all(action="DESELECT"); [h.select_set(True) for h in l]; bpy.context.view_layer.objects.active = l[0]; bpy.ops.object.join(); h = l[0]; h.name = h.data.name = g; h.data.materials.clear(); h.data.materials.append(ink); h.data.uv_layers.new(name="UVMap"); h.data.polygons.foreach_set("use_smooth", [True] * len(h.data.polygons)); attach(h); rep[g] = len(h.data.polygons)
    for name, V, F, uv, W in twins: ob = raw(name, V, F, uv); put_weights(ob, W); ob.data.materials.append(material(name, f"{tex}/{name}.png")); attach(ob); rep[name] = len(F)
    bpy.ops.wm.save_as_mainfile(filepath=f"{out}/fighter_rig.blend", compress=True); bpy.ops.file.make_paths_relative(); bpy.ops.wm.save_mainfile(compress=True); bpy.ops.file.make_paths_absolute()
    bpy.ops.export_scene.fbx(filepath=f"{out}/fighter_rig.fbx", object_types={"ARMATURE", "MESH"}, global_scale=.01, apply_scale_options="FBX_SCALE_NONE", add_leaf_bones=False, bake_anim=False, use_armature_deform_only=False, mesh_smooth_type="FACE", path_mode="COPY", embed_textures=True, axis_forward="-Z", axis_up="Y")
    assert not {o.name for o in bpy.data.objects if o.type == "MESH"} & set(B), "a mesh named like a bone: Studio would drop that bone"
    json.dump(dict(triangles=rep, total=sum(rep.values()), bones=list(B), scale=k, origin=[float(q) for q in z0]), open(f"{out}/report.json", "w"), indent=1); print(json.dumps(rep), "total", sum(rep.values()), "bones", len(B), "scale", round(k, 4))
if __name__ == "__main__": [light(p, sys.argv[1]) for p in sys.argv[2:]] if len(sys.argv) > 2 else build(sys.argv[1])
