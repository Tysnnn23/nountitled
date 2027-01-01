"""python preview.py <out.png> <view> <res> part[:mirror] ...   flat-shaded check against the reference panel"""
import sys, math
from kit import *
import addon_utils
from mathutils import Vector
from PIL import Image
COL = dict(torso=(.80, .48, .32), head=(.80, .48, .32), leg=(.80, .48, .32), ear=(.8, .48, .32), arm=(.10, .02, .03), jacket=(.03, .035, .09), collar=(.03, .035, .09), trim=(.75, .42, .06), shorts=(.05, .13, .38), sash=(.72, .42, .05), band=(.5,.02,.02), rope=(.7,.62,.45), hat=(.65,.42,.14), hair=(.012, .012, .016), ink=(.01,.01,.01), mouth=(.05,.005,.01), smoke=(.85, .85, .92), fur=(.8, .8, .82), sole=(.1, .06, .05), strap=(.01, .01, .01), eye=(.9, .9, .9), teeth=(.9, .9, .88))
VIEWS = dict(front=(0, 0), side=(90, 0), back=(180, 0), q=(28, 3), ql=(-30, 3), low=(25, -25), top=(20, 45))

def scene(parts, samples=12):
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; addon_utils.enable("cycles", default_set=True)
    sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 3
    sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .42
    l = bpy.data.lights.new("k", "AREA"); l.energy = 2600; l.size = 6; o = bpy.data.objects.new("k", l); o.location = (-7, -12, 17); o.rotation_euler = (Vector((0, 0, 6)) - o.location).to_track_quat("-Z", "Y").to_euler(); sc.collection.objects.link(o)
    o2 = o.copy(); o2.data = l.copy(); o2.data.energy = 1500; o2.location = (9, 9, 14); o2.rotation_euler = (Vector((0, 0, 6)) - o2.location).to_track_quat("-Z", "Y").to_euler(); sc.collection.objects.link(o2)
    for p in parts:
        n, *m = p.split(":"); V, F, uv = load(n)
        for s in (1, -1) if m else (1,):
            X, G = (V, F) if s == 1 else (V * [-1, 1, 1], F[:, ::-1])
            ob = bpy.data.objects.new(n, new_mesh(n, X, G)); sc.collection.objects.link(ob)
            k = next((q for q in COL if n.startswith(q)), None); mt = bpy.data.materials.new(n); mt.use_nodes = True; b = mt.node_tree.nodes["Principled BSDF"]
            b.inputs["Base Color"].default_value = (*COL.get(k, (.6, .6, .6)), 1); b.inputs["Roughness"].default_value = .25 if k == "arm" else .55; ob.data.materials.append(mt)

def shoot(path, view, res=900, target=None, size=12.54):
    sc = bpy.context.scene; yaw, pitch = VIEWS[view] if isinstance(view, str) else view
    c = target or {"front": (-.43, 0, 5.81), "side": (0, .27, 5.81), "back": (.43, 0, 5.81)}.get(view, (0, .2, 5.81))
    a, p = math.radians(yaw), math.radians(pitch); d = Vector((math.sin(a) * math.cos(p), -math.cos(a) * math.cos(p), math.sin(p)))
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = size; o = bpy.data.objects.new("c", cam); sc.collection.objects.link(o)
    o.location = Vector(c) + d * 30; o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); sc.camera = o
    sc.render.resolution_x = sc.render.resolution_y = res; sc.render.filepath = path; bpy.ops.render.render(write_still=True); bpy.data.objects.remove(o)

if __name__ == "__main__":
    TMP = sys.argv[1] + ".tmp.png"
    out, views, res, *parts = sys.argv[1:]; scene(parts); res = int(res); ims = []
    R = os.environ.get("REF_DIR", "")
    for v in views.split(","):
        v, *z = v.split("@"); z = [float(q) for q in z[0].split("/")] if z else None                    # view@x/y/z/size
        shoot(TMP, v, res, *((tuple(z[:3]), z[3]) if z else ())); im = Image.open(TMP).convert("RGB")
        r = f"{R}/{v}.png"
        if os.path.exists(r):
            k = Image.open(r)
            if z:                                                                                 # same crop of the panel
                cx = {"front": 670 + 100 * z[0], "back": 670 - 100 * z[0], "side": 600 + 100 * z[1]}.get(v, 627); cy = 1208 - 100 * z[2]; h = z[3] * 50
                k = k.crop((int(cx - h), int(cy - h), int(cx + h), int(cy + h)))
            k = k.resize((res, res), 3)
            ims.append(k)
        ims.append(im)
    W = Image.new("RGB", (res * 2 if len(ims) > 1 else res, res * ((len(ims) + 1) // 2)))
    for i, m in enumerate(ims): W.paste(m, ((i % 2) * res, (i // 2) * res))
    W.save(out)
