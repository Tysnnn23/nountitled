"""Fast clay previews, framed exactly like the reference sheet for comparison."""
import bpy, addon_utils, math, numpy as np
from mathutils import Vector
from meshkit import S


def setup(samples=24, light=1.0):
    addon_utils.enable("cycles", default_set=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.samples = samples
    s.cycles.use_denoising = True
    s.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("W"); s.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (1, 1, 1, 1)
    w.node_tree.nodes["Background"].inputs[1].default_value = .55 * light
    for name, loc, e, size in (("key", (-2.2, -3.5, 3.6), 150, 1.6), ("fill", (3, -2.5, 1.8), 40, 2.5), ("rim", (1.8, 3.2, 3), 120, 1.5), ("rim2", (-2.4, 2.8, 2.4), 80, 1.5)):
        l = bpy.data.lights.new(name, "AREA"); l.energy = e * light; l.size = size
        o = bpy.data.objects.new(name, l); o.location = loc
        o.rotation_euler = (Vector((0, 0, .95)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        s.collection.objects.link(o)


def shoot(path, yaw=0, target=(0, 0, 2.92), height=6.0, w=600, h=880, pitch=0, persp=None):
    """yaw 0 = front, 90 = character's left side, 180 = back. height in sheet units."""
    s = bpy.context.scene
    cam = bpy.data.cameras.new("c"); o = bpy.data.objects.new("c", cam); s.collection.objects.link(o)
    t = Vector(target) * S
    a, p = math.radians(yaw), math.radians(pitch)
    d = Vector((math.sin(a) * math.cos(p), -math.cos(a) * math.cos(p), math.sin(p)))
    if persp:
        cam.lens = persp; cam.sensor_fit = "VERTICAL"; cam.sensor_height = 24
        dist = height * S / 2 / math.tan(math.atan(12 / persp))
    else:
        cam.type = "ORTHO"; cam.sensor_fit = "VERTICAL"; cam.ortho_scale = height * S; dist = 8
    cam.clip_end = 100
    o.location = t + d * dist
    o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    s.camera = o
    s.render.resolution_x, s.render.resolution_y = w, h
    s.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(o)


def clay(name, col=(.6, .5, .45), rough=.45):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Roughness"].default_value = rough
    return m


def sheet(files, out, cols=None):
    from PIL import Image
    ims = [Image.open(f).convert("RGB") for f in files]
    h = max(i.height for i in ims)
    ims = [i.resize((int(i.width * h / i.height), h)) for i in ims]
    W = Image.new("RGB", (sum(i.width for i in ims), h), "white"); x = 0
    for i in ims: W.paste(i, (x, 0)); x += i.width
    W.save(out)
