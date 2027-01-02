"""Builds the meshes of the effects and the picture carriers, exports one FBX (1 file centimetre = 1 stud).   python fx_meshes.py TEXTURES_DIR OUT.fbx"""
import sys, math, random
import bpy, numpy as np
from mathutils import Vector

TEX, OUT = sys.argv[1], sys.argv[2]
TAU = 2 * math.pi; LIGHT = np.array([-.45, -.5, .74]); LIGHT /= np.linalg.norm(LIGHT)  # Blender axes: -Y is the front, Z is up
NAMES = ["Smoke", "Dust", "DustB", "Trunk", "CurlR", "CurlL", "RibbonA", "RibbonB", "Whip", "Wind", "Glow", "Ink", "Ember", "Crack", "CrackStrip", "Shock", "Flash", "White", "Spikes", "Nova", "Shard"]

bpy.ops.wm.read_factory_settings(use_empty=True)
import addon_utils; addon_utils.enable("io_scene_fbx", default_set=True)


def material(name, image=None, color=(1, 1, 1)):
    m = bpy.data.materials.new(name); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; b.inputs["Roughness"].default_value = 1; b.inputs["Base Color"].default_value = (*color, 1)
    if image: n = m.node_tree.nodes.new("ShaderNodeTexImage"); n.image = bpy.data.images.load(image, check_existing=True); m.node_tree.links.new(n.outputs["Color"], b.inputs["Base Color"])
    return m


def add(name, V, F, uv, mat, smooth=True):
    me = bpy.data.meshes.new(name); me.from_pydata([tuple(map(float, v)) for v in V], [], [tuple(map(int, f)) for f in F]); me.uv_layers.new(name="UVMap"); idx = np.array([l.vertex_index for l in me.loops]); me.uv_layers[0].data.foreach_set("uv", np.asarray(uv, np.float32)[idx].ravel())
    me.polygons.foreach_set("use_smooth", [smooth] * len(me.polygons)); me.materials.append(mat); me.update(); o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); return o


def normals(V, F):
    N = np.zeros_like(V)
    for f in F:
        p = V[list(f)]; n = np.cross(p[1] - p[0], p[2] - p[0]) + (np.cross(p[2] - p[0], p[3] - p[0]) if len(f) == 4 else 0); N[list(f)] += n
    return N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)


def tone(V, F, dark=0.): u = np.clip(.5 + .5 * normals(V, F) @ LIGHT - dark, .02, .98); return np.column_stack([u, np.full(len(V), .5)])


def blades(name, list, mat, across=(1., 0, 0)):
    """Closed blades with a lens section: each one is (path(u), half width(u), half thickness(u)); the width lies along `across`."""
    n = 40; S = [(1, 0), (.55, 1), (-.55, 1), (-1, 0), (-.55, -1), (.55, -1)]; k = len(S); V = []; F = []
    for path, width, thick in list:
        base = len(V)
        for i in range(n + 1):
            u = i / n; p = np.array(path(u)); d = np.array(path(min(u + .004, 1))) - np.array(path(max(u - .004, 0))); d /= np.linalg.norm(d); a = np.array(across, float); a -= d * (a @ d); a /= np.linalg.norm(a); b = np.cross(d, a); w, t = max(width(u), .004), max(thick(u), .003)
            V += [p + a * w * x + b * t * y for x, y in S]
        for i in range(n):
            for j in range(k): q = (j + 1) % k; F.append(tuple(base + v for v in (i * k + j, i * k + q, (i + 1) * k + q, (i + 1) * k + j)))
        F += [tuple(base + j for j in range(k)), tuple(base + n * k + j for j in range(k))[::-1]]
    V = np.array(V); return add(name, V, F, tone(V, F), mat)


def revolve(name, section, n, mat, wob=lambda a, v: (0, 0)):
    """Ring from a closed section [(radius, height)]; wob(angle, k) moves point k of the section."""
    V = []; F = []; k = len(section)
    for i in range(n):
        a = i / n * TAU
        for j, (r, z) in enumerate(section): dr, dz = wob(a, j); V.append(((r + dr) * math.cos(a), (r + dr) * math.sin(a), z + dz))
    for i in range(n):
        for j in range(k): q = (j + 1) % k; m = (i + 1) % n; F.append((i * k + j, m * k + j, m * k + q, i * k + q))
    V = np.array(V); return add(name, V, F, tone(V, F), mat)


def puff(name, seed, balls, mat):
    """Cloud of round lobes that keep their creases; hidden faces removed, shadow near the creases. About 10 studs wide."""
    rng = random.Random(seed); B = [(0, 0, 0, 3.3)]
    for i in range(balls): z = 1 - 2 * (i + .5) / balls; a = i * 2.4 + rng.uniform(-.2, .2); r = math.sqrt(1 - z * z); d = rng.uniform(2.3, 3.); B.append((r * math.cos(a) * d, r * math.sin(a) * d, z * d * .95, rng.uniform(1.5, 2.2)))
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=3, radius=1); o = bpy.context.object; U = np.array([v.co[:] for v in o.data.vertices]); T = [tuple(p.vertices) for p in o.data.polygons]; bpy.data.objects.remove(o); V = []; F = []; C = np.array(B)
    for i, (x, y, z, r) in enumerate(B):
        P = U * r + (x, y, z); others = np.delete(C, i, 0); gap = np.linalg.norm(P[:, None] - others[None, :, :3], axis=2) - others[None, :, 3]; inside = (gap < 0).any(1); keep = [f for f in T if not inside[list(f)].all()]; base = len(V); V += list(P); F += [tuple(base + q for q in f) for f in keep]
    V = np.array(V); F = np.array(F); used = np.unique(F); mapv = -np.ones(len(V), int); mapv[used] = np.arange(len(used)); V = V[used]; F = mapv[F]; gap = np.sort(np.linalg.norm(V[:, None] - C[None, :, :3], axis=2) - C[None, :, 3], axis=1)[:, 1]
    return add(name, V, F, tone(V, F, .17 * np.clip(1 - gap / .55, 0, 1)), mat)


def rock(name, seed, mat):
    rng = np.random.default_rng(seed); bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=1); o = bpy.context.object; V = np.array([v.co[:] for v in o.data.vertices]); F = [tuple(p.vertices) for p in o.data.polygons]; bpy.data.objects.remove(o); V *= rng.uniform(.72, 1.15, (len(V), 1)) * np.array([1, .78, .66]); L = rng.normal(size=(3, 3)); L /= np.linalg.norm(L, axis=1, keepdims=True)
    for d in L: h = V @ d; V -= np.outer(np.clip(h - .55, 0, None), d)
    W = V[np.array(F)].reshape(-1, 3); G = [(3 * i, 3 * i + 1, 3 * i + 2) for i in range(len(F))]; return add(name, W, G, tone(W, G), mat, smooth=False)


def fold(name, mat):
    """One fold of the arm that sinks into itself: a soft thick ring, lying flat, 2.6 studs across; around it a second skin turned inside out, a little larger,
    which shows only at the edge: the crimson contour. The picture TEX_Fold has the drawing in its upper half and the crimson in its lower half."""
    n, k = 40, 10; V = []; UV = []; F = []
    for skin, out in enumerate((0., .055)):
        base = len(V)
        for i in range(n + 1):
            a = i / n * TAU; big = 1.3 * (1 + .03 * math.sin(2 * a + .7) + .022 * math.sin(3 * a + 2)); high = .05 * math.sin(a + 1.1) + .035 * math.sin(2 * a); fat = 1 + .1 * math.sin(2 * a + 2.6) + .07 * math.sin(5 * a)
            for j in range(k + 1):
                b = math.pi - j / k * TAU; c, s = math.cos(b), math.sin(b); r = big - .36 + (.36 + out) * math.copysign(abs(c) ** .8, c); z = high + (.25 * fat + out) * math.copysign(abs(s) ** .8, s); V.append((r * math.cos(a), r * math.sin(a), z)); UV.append((i / n, .25 if skin else 1 - .5 * (.03 + .94 * j / k)))
        for i in range(n):
            for j in range(k): p, q = base + i * (k + 1) + j, base + (i + 1) * (k + 1) + j; f = (p, q, q + 1, p + 1); F.append(f if skin else f[::-1])
    return add(name, np.array(V), F, UV, mat)


tones = material("FX_Tones", f"{TEX}/TEX_Tones.png"); plain = material("FX_Plain", f"{TEX}/TEX_White.png"); rng = np.random.default_rng(8); made = []

# shockwave just above the ground: a narrow blade, knife edge outside, small torn tongues inside, 10 studs across
T = rng.uniform(.1, 1, 53); torn = lambda a: np.interp((a / TAU * 53) % 53, np.arange(54), np.r_[T, T[0]])
made.append(revolve("FX_Ring", [(5, .0), (4.93, .13), (4.85, .0), (4.93, -.13)], 212, plain, lambda a, j: (-.34 * torn(a) ** 2.5 if j == 2 else 0, 0)))
# dust-and-air wall behind it: leans outward, broken crest, 10 studs across at the foot, 2 high
crest = lambda a: .55 + .45 * np.interp((a / TAU * 29) % 29, np.arange(30), np.r_[T[:29], T[0]])
made.append(revolve("FX_Wall", [(5, 0), (4.95, .8), (5.25, 2), (4.78, .8)], 116, plain, lambda a, j: ((.35 * crest(a) - .2) if j == 2 else 0, 2 * crest(a) - 2 if j == 2 else .25 * math.sin(a * 7) if j in (1, 3) else 0)))
# pressure that runs over the ground at each push and each landing: a thin flat band, torn on both sides, 10 studs across
S = rng.uniform(0, 1, 37); rough = lambda a, q: np.interp((a / TAU * 37 + q) % 37, np.arange(38), np.r_[S, S[0]])
made.append(revolve("FX_Pulse", [(5, 0), (4.5, .06), (3.8, 0), (4.5, -.06)], 148, plain, lambda a, j: (-.5 * rough(a, 9) ** 3 if j == 0 else -1.3 * rough(a, 0) ** 2 if j == 2 else 0, 0)))
# edge of the bubble of pressed air: a bare arch that faces the eye, thin at the top and nothing at the feet, 10 studs across, 5 high
made.append(blades("FX_Lens", [(lambda u: (-4.93 * math.cos(u * math.pi), 0, 4.93 * math.sin(u * math.pi)), lambda u: .03, lambda u: .085 * math.sin(u * math.pi) ** 2)], plain, (0, 1., 0)))
# tongue of dark energy that lies along a limb: needle tail, belly in the first third, long point, a second tongue that parts from it; 5 studs long
for side, s in (("R", 1), ("L", -1)):
    fat = lambda u, k: math.sin(min(u / k, 1) * math.pi / 2) ** 1.3 if u < k else max(1 - (u - k) / (1 - k), 0) ** .8
    main = (lambda u, s=s: (s * (.22 * math.sin(u * 4.4) + .3 * u * u), -.5 * math.sin(u * math.pi) * (1 - .4 * u), 5 * (u - .5)), lambda u: .3 * fat(u, .36), lambda u: .09 * fat(u, .36))
    side_tongue = (lambda u, s=s: (s * (.1 - .62 * u ** .8), -.5 + .1 * u, -1.2 + 2.5 * u), lambda u: .15 * fat(u, .3), lambda u: .05 * fat(u, .3))
    made.append(blades(f"FX_Swirl{side}", [main, side_tongue], plain))
made += [puff("FX_PuffA", 4, 13, tones), puff("FX_PuffB", 9, 11, tones), rock("FX_RockA", 3, plain), rock("FX_RockB", 12, plain)]

made.append(fold("FX_Fold", material("FX_Skin", f"{TEX}/TEX_Fold.png")))

# ------------------------------------------------ picture carriers: one small plane each, facing up
for i, n in enumerate(NAMES):
    o = add(f"TEX_{n}", [(-.5, -.5, 0), (.5, -.5, 0), (.5, .5, 0), (-.5, .5, 0)], [(0, 1, 2, 3)], [(0, 0), (1, 0), (1, 1), (0, 1)], material(f"TEX_{n}", f"{TEX}/TEX_{n}.png"), False); o.location = (i * 1.4 - 11.9, -9, 0); made.append(o)
for i, o in enumerate(made[:-len(NAMES)]): o.location = ((i % 4) * 13 - 19.5, (i // 4) * 13, 0)

for o in made: o.select_set(True)
rep = {o.name: (len(o.data.polygons), sum(len(p.vertices) - 2 for p in o.data.polygons), [round(v, 2) for v in o.dimensions]) for o in made}
for k, v in rep.items():
    if k.startswith("FX"): print(k, v)
print("triangles", sum(v[1] for v in rep.values()))
if len(sys.argv) > 3: bpy.ops.wm.save_as_mainfile(filepath=sys.argv[3])
bpy.ops.export_scene.fbx(filepath=OUT, object_types={"MESH"}, global_scale=.01, apply_scale_options="FBX_SCALE_UNITS", bake_space_transform=True, bake_anim=False, mesh_smooth_type="FACE", path_mode="COPY", embed_textures=True, axis_forward="-Z", axis_up="Y")
