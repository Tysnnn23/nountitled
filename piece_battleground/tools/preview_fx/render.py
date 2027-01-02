"""Draws the frames of dump.luau: the real mesh of the fighter, the particles, beams and shapes of the effects with their real pictures.
   python render.py <dump.json> <out.png> [cols] [width]      The camera is the one of each frame. Blender's Cycles, flat colours: a composition check, not Roblox's light."""
import sys, os, json, math
import numpy as np, bpy
from mathutils import Matrix, Vector
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE + "/../preview"); from render import Body
ROOT = HERE + "/../.."; TEX = os.path.abspath(ROOT + "/assets/textures"); A = np.array
dump, out = sys.argv[1:3]; cols, W = int(sys.argv[3]) if len(sys.argv) > 3 else 3, int(sys.argv[4]) if len(sys.argv) > 4 else 480; H = W * 9 // 16
B3 = lambda p: np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1)                         # Roblox -> Blender axes
body = Body(os.environ.get("FIGHTER_BLEND", "/tmp/claude-0/s/791550625914/scratchpad/work/assets/out/fighter_rig.blend")); sc = bpy.context.scene
with bpy.data.libraries.load(os.environ.get("FX_BLEND", "/tmp/claude-0/s/791550625914/scratchpad/work/fx/fx.blend")) as (a, b): b.meshes = [m for m in a.meshes if m.startswith("FX_")]
SHAPES = {}
for m in b.meshes:
    V = A([v.co[:] for v in m.vertices]); V = np.stack([V[:, 0], V[:, 2], -V[:, 1]], 1); lo, hi = V.min(0), V.max(0); SHAPES[m.name[3:]] = ((V - (lo + hi) / 2) / (hi - lo), [tuple(p.vertices) for p in m.polygons], A([l.uv[:] for l in m.uv_layers[0].data]), [p.use_smooth for p in m.polygons])
mats = {}
LIN = lambda c: c / 12.92 if c < .04 else ((c + .055) / 1.055) ** 2.4
def material(tex, rgb, alpha, outside=False):                                           # outside: a shape shows its outer side only, like a MeshPart
    k = (tex, tuple(round(c, 2) for c in rgb), round(alpha, 2), outside); m = mats.get(k)
    if m: return m
    m = mats[k] = bpy.data.materials.new("m"); m.use_nodes = True; t = m.node_tree; t.nodes.clear(); N = t.nodes.new; o, e, x, c, mu = N("ShaderNodeOutputMaterial"), N("ShaderNodeEmission"), N("ShaderNodeMixShader"), N("ShaderNodeBsdfTransparent"), N("ShaderNodeMath"); mu.operation = "MULTIPLY"; mu.inputs[0].default_value = alpha; mu.inputs[1].default_value = 1
    if tex:
        i = N("ShaderNodeTexImage"); i.image = bpy.data.images.load(f"{TEX}/{tex}.png", check_existing=True); v = N("ShaderNodeVectorMath"); v.operation = "MULTIPLY"; v.inputs[1].default_value = [LIN(q) for q in rgb]; t.links.new(v.inputs[0], i.outputs[0]); t.links.new(e.inputs[0], v.outputs[0])
        if not tex.endswith(("Tones", "Fold")): t.links.new(mu.inputs[1], i.outputs[1])
    else: e.inputs[0].default_value = (*[LIN(q) for q in rgb], 1)
    if outside: g, h = N("ShaderNodeNewGeometry"), N("ShaderNodeMath"); h.operation = "SUBTRACT"; h.use_clamp = True; t.links.new(h.inputs[0], mu.outputs[0]); t.links.new(h.inputs[1], g.outputs["Backfacing"]); mu = h
    t.links.new(x.inputs[0], mu.outputs[0]); t.links.new(x.inputs[1], c.outputs[0]); t.links.new(x.inputs[2], e.outputs[0]); t.links.new(o.inputs[0], x.outputs[0]); return m
def add(P, F, uv, mat, smooth=None):
    me = bpy.data.meshes.new("fx"); me.from_pydata(B3(P).tolist(), [], F); me.uv_layers.new().data.foreach_set("uv", A(uv, float).ravel()); me.materials.append(mat); o = bpy.data.objects.new("fx", me); sc.collection.objects.link(o); made.append(o)
def quad(c, x, y, mat, frame=-1, grid=4):
    uv = A([(0, 0), (1, 0), (1, 1), (0, 1)], float)
    if frame >= 0: uv = (uv + (frame % grid, grid - 1 - frame // grid)) / grid
    add(A([c - x - y, c + x - y, c + x + y, c - x + y]), [(0, 1, 2, 3)], uv, mat)
frameof = lambda m: (A(m[:3]), A(m[3:]).reshape(3, 3))
sc.render.engine = "CYCLES"; c = sc.cycles; c.samples = 12; c.use_denoising = False; c.max_bounces = 0; c.transparent_max_bounces = 90; c.use_adaptive_sampling = False; sc.view_settings.view_transform = "Standard"; sc.render.threads_mode = "FIXED"; sc.render.threads = 2; sc.render.resolution_x, sc.render.resolution_y = W, H
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.2, .45, .8, 1); made = []
add(A([(-400, -.01, -400), (400, -.01, -400), (400, -.01, 400), (-400, -.01, 400)], float), [(0, 1, 2, 3)], [(0, 0)] * 4, material(None, (.72, .66, .47), 1)); made.clear()
k = bpy.data.cameras.new("c"); cam = bpy.data.objects.new("c", k); sc.collection.objects.link(cam); sc.camera = cam; k.sensor_fit = "VERTICAL"
contour = next((i for n, (i, _) in body.fade.items() if n == "Ink_Limbs"), None)
from PIL import Image, ImageDraw
cells = []
for f in json.load(open(dump))["frames"]:
    body.pose(f); eye, turn = frameof(f["camera"]); k.angle = math.radians(f["fov"])
    cam.matrix_world = Matrix([(*r, t) for r, t in zip(B3(turn.T).T.tolist(), B3(eye).tolist())] + [(0, 0, 0, 1)])
    if contour and "edge" in f: next(n for n in contour.data.materials[0].node_tree.nodes if n.type == "EMISSION").inputs[0].default_value = (*[LIN(q) for q in f["edge"]], 1)
    for s in f["parts"]:
        if "frame" not in s: continue
        p, R = frameof(s["frame"]); size = A(s["size"])
        if s["name"] == "Decal": quad(p, R[:, 0] * size[0] / 2, R[:, 2] * -size[2] / 2, material(s["texture"], (1, 1, 1), s["alpha"])); continue
        if s["name"] in ("Enemy", "Brick"): add((A([(x, y, z) for x in (-.5, .5) for y in (-.5, .5) for z in (-.5, .5)]) * size) @ R.T + p, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], [(0, 0)] * 24, material(None, s["color"], 1)); continue
        if s["name"] not in SHAPES: sys.exit(f"{s['name']} is not in the effects file: build it again with fx_meshes.py and give it in FX_BLEND")
        V, F, uv, sm = SHAPES[s["name"]]; rock = s["name"].startswith("Rock"); smoke = s["name"].startswith("Puff")
        add((V * size) @ R.T + p, F, uv, material("TEX_Tones" if smoke or rock else "TEX_Fold" if s["name"] == "Fold" else None, s["color"], s["alpha"], True))
    for b in f["beams"]:
        (p0, R0), (p3, R3) = frameof(b["a"]), frameof(b["b"]); p1, p2 = p0 + R0[:, 0] * b["curve"][0], p3 - R3[:, 0] * b["curve"][1]; n = 24; t = np.linspace(0, 1, n + 1)[:, None]; P = p0 * (1 - t) ** 3 + 3 * p1 * t * (1 - t) ** 2 + 3 * p2 * t * t * (1 - t) + p3 * t ** 3; T = np.gradient(P, axis=0); wd = b["width"][0] * (1 - t) + b["width"][1] * t
        S = np.cross(T, P - eye) if b["face"] else R0[:, 1] * (1 - t) + R3[:, 1] * t; S = S / np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-9) * wd / 2; L = np.linalg.norm(p3 - p0); reach = L / b["wrap"] if b["wrap"] else 1
        V = np.concatenate([P - S, P + S]); F = [(i, n + 1 + i, n + 2 + i, i + 1) for i in range(n)]; down = lambda i: 1 - i / n * reach + b.get("slide", 0); uv = [q for i in range(n) for q in ((0, down(i)), (1, down(i)), (1, down(i + 1)), (0, down(i + 1)))]; add(V, F, uv, material(b["texture"], b["color"], b["alpha"]))
    for q in f["particles"]:
        at = A(q["at"]); d = (eye - at); d /= np.linalg.norm(d); x = np.cross((0, 1, 0), d); x /= np.linalg.norm(x); y = np.cross(d, x); a = math.radians(q["turn"])
        if q.get("lies"): y = np.cross(x, A(q["velocity"])); y /= np.linalg.norm(y); x = np.cross(y, A(q["velocity"])); x /= np.linalg.norm(x)   # across its own way: flat on the ground
        if q["along"]: v = A(q["velocity"]); v = v - d * (v @ d); v = v / max(np.linalg.norm(v), 1e-6); a = math.radians(q["turn"] + 90) ; y = v; x = np.cross(y, d); a = 0 if q["turn"] < 0 else math.pi
        X, Y = x * math.cos(a) + y * math.sin(a), y * math.cos(a) - x * math.sin(a); quad(at + d * q["z"], X * q["size"] / 2, Y * q["size"] / 2, material(q["texture"], q["color"], q["alpha"]), q["frame"], q.get("grid", 4))
    tmp = out + ".tmp.png"; sc.render.filepath = tmp; bpy.ops.render.render(write_still=True); im = Image.open(tmp).convert("RGB"); ImageDraw.Draw(im).text((5, 4), f["label"] + f" s   {len(f['particles'])} particles, {len(f['beams'])} beams", fill=(0, 0, 0)); cells.append(im)
    for o in made: m = o.data; bpy.data.objects.remove(o); bpy.data.meshes.remove(m)
    made.clear()
os.remove(tmp); rows = math.ceil(len(cells) / cols); S = Image.new("RGB", (cols * W, rows * H))
for i, im in enumerate(cells): S.paste(im, (i % cols * W, i // cols * H))
S.save(out); print(out, S.size)
