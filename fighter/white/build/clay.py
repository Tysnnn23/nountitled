"""Quick clay preview of cached parts:  python clay.py <parts.pkl> <out.png> <view> [<view> ...]
view = yaw,pitch,tx,ty,tz,height,w,h"""
import sys, pickle, math
from kit import *
import bpy, addon_utils
from mathutils import Vector

COL = dict(outsole=(.10, .06, .03), sleeve=(.86, .86, .88), head=(.80, .50, .33), ears=(.80, .50, .33), body=(.80, .50, .33), arm=(.80, .50, .33), leg=(.80, .50, .33), hair=(.80, .80, .86), vapor=(.72, .74, .86),
           jacket=(.86, .86, .88), trousers=(.7, .7, .74), fur=(.9, .88, .84), sash=(.18, .05, .35), hat=(.55, .38, .14), band=(.35, .02, .02), sandal=(.45, .27, .11), strap=(.08, .04, .02),
           eyes=(.9, .9, .9), teeth=(.92, .92, .9), tongue=(.7, .15, .2), lipline=(.03, .01, .01), lids=(.02, .01, .01), browline=(.02, .01, .01), brow=(.9, .9, .93), button=(.7, .45, .08))


def color_of(n):
    for k in sorted(COL, key=len, reverse=True):
        if n.startswith(k):
            return COL[k]
    return (.5, .5, .5)


def load(P, keys=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for n, d in P.items():
        V = d["V"].copy()
        for k, w in (keys or {}).items():
            if k in d["keys"]:
                V = V + (d["keys"][k] - d["V"]) * w
        me = new_mesh(n, V * S, [tuple(f) for f in d["F"]])
        m = bpy.data.materials.new(n)
        m.use_nodes = True
        b = m.node_tree.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = (*color_of(n), 1)
        b.inputs["Roughness"].default_value = .5
        me.materials.append(m)
        o = bpy.data.objects.new(n, me)
        bpy.context.scene.collection.objects.link(o)
    addon_utils.enable("cycles", default_set=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.samples = int(os.environ.get("SMP", 12))
    s.cycles.use_denoising = True
    s.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("W")
    s.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = .45
    for e, rot in ((1.9, (50, 0, -35)), (.5, (65, 0, 60)), (1.0, (60, 0, 180))):
        l = bpy.data.lights.new("s", "SUN")
        l.energy = e
        l.angle = .4
        o = bpy.data.objects.new("s", l)
        o.rotation_euler = [math.radians(a) for a in rot]
        s.collection.objects.link(o)


def shoot(path, yaw, pitch, tg, h, w, hh):
    s = bpy.context.scene
    cam = bpy.data.cameras.new("c")
    o = bpy.data.objects.new("c", cam)
    s.collection.objects.link(o)
    a, p = math.radians(yaw), math.radians(pitch)
    d = Vector((math.sin(a) * math.cos(p), -math.cos(a) * math.cos(p), math.sin(p)))
    cam.type = "ORTHO"
    cam.sensor_fit = "VERTICAL"
    cam.ortho_scale = h * S
    o.location = Vector(tg) * S + d * 12
    o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    s.camera = o
    s.render.resolution_x, s.render.resolution_y = w, hh
    s.render.filepath = os.path.abspath(path)
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(o)


if __name__ == "__main__":
    P = {}
    for f in sys.argv[1].split(","):
        P.update(pickle.load(open(f, "rb")))
    keys = dict((k, float(v)) for k, v in (x.split("=") for x in os.environ.get("KEYS", "").split(",") if x))
    load(P, keys)
    from PIL import Image
    ims = []
    for i, v in enumerate(sys.argv[3:]):
        y, p, tx, ty, tz, h, w, hh = map(float, v.split(","))
        shoot(f"{sys.argv[2]}.{i}.png", y, p, (tx, ty, tz), h, int(w), int(hh))
        ims.append(Image.open(f"{sys.argv[2]}.{i}.png").convert("RGB"))
    H = max(i.height for i in ims)
    out = Image.new("RGB", (sum(i.width for i in ims), H), "white")
    x = 0
    for i in ims:
        out.paste(i, (x, 0))
        x += i.width
    out.save(sys.argv[2])
