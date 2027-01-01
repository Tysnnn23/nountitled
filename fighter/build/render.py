"""python render.py <geo> <tex> <out dir> <samples> <shot> [...]   (see SHOTS)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, math, addon_utils, numpy as np
from mathutils import Vector
from PIL import Image
from meshkit import S
import assemble

def backdrop(w, h):
    """very light neutral studio backdrop: bright pool behind the figure, a touch darker towards the edges."""
    y, x = np.mgrid[0:h, 0:w]; d = np.hypot((x / w - .5) * 1.15, (y / h - .46) * 1.0)
    k = np.clip(d / .72, 0, 1)[..., None] ** 1.5
    a = np.array([249, 249, 250]) * (1 - k) + np.array([206, 209, 215]) * k + np.random.RandomState(0).normal(0, .5, (h, w, 1))
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).convert("RGBA")
#        yaw  pitch target            height  w     h    options
SHOTS = {
    "front": (0, 0, (0, 0, 2.86), 6.1, 1700, 1800, {}), "side": (90, 0, (0, -.30, 2.86), 6.1, 1300, 1800, {}), "back": (180, 0, (0, 0, 2.86), 6.1, 1700, 1800, {}),
    "three_quarter": (-32, 3, (0, 0, 2.86), 6.2, 1600, 1800, {}), "three_quarter_back": (148, 6, (0, 0, 2.86), 6.2, 1600, 1800, {}),
    "close_face": (-14, 2, (0, -.1, 4.36), 1.55, 1500, 1400, dict(p=85)), "close_face_snarl": (-14, 0, (0, -.1, 4.76), 1.25, 1500, 1400, dict(p=85, snarl=1)),
    "check_ear": (78, 4, (0, -.05, 4.72), 1.05, 1300, 1300, dict(p=85, hide=("smoke",))), "check_nape": (165, 6, (0, 0, 4.62), 1.25, 1300, 1300, dict(p=85, hide=("smoke", "hat", "band"))),
    "check_body": (150, 4, (0, 0, 3.5), 2.4, 1300, 1400, dict(p=85, hide=("smoke", "hat", "band", "jacket", "rope"))), "check_jaw": (62, -4, (0, -.1, 4.45), .75, 1300, 1000, dict(p=85, hide=("smoke", "jacket", "rope", "hat", "band"))),
    "check_face": (0, 0, (0, -.1, 4.69), 1.1, 1200, 1100, dict(hide=("smoke",))), "check_34": (-32, 3, (0, -.1, 4.72), 1.25, 1100, 1200, dict(hide=("smoke",))),
    "close_smoke": (0, 6, (0, .7, 5.2), 1.7, 1800, 1300, dict(p=85)),
    "close_fist": (28, 4, (2.28, -.9, 2.15), 2.3, 1400, 1500, dict(p=85)), "close_chest": (0, 4, (0, -.3, 3.22), 2.2, 1500, 1400, dict(p=85)),
    "close_hat_jacket": (158, 10, (0, .5, 3.72), 2.35, 1500, 1500, dict(p=85)), "close_sash_shorts": (16, 4, (.12, -.2, 2.05), 1.85, 1500, 1400, dict(p=85)),
    "close_legs": (-24, 12, (0, 0, .62), 1.75, 1500, 1400, dict(p=85)), "brief_variant": (-32, 3, (0, 0, 2.86), 6.2, 1240, 1800, dict(snarl=1, wisps=1)),
}


def studio():
    sc = bpy.context.scene
    addon_utils.enable("cycles", default_set=True)
    sc.render.engine = "CYCLES"; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 6; sc.cycles.transparent_max_bounces = 8
    sc.cycles.use_adaptive_sampling = True; sc.cycles.adaptive_threshold = .03
    sc.view_settings.view_transform = "Khronos PBR Neutral"; sc.view_settings.exposure = float(os.environ.get("EXPO", .12)); sc.render.film_transparent = True
    w = bpy.data.worlds.new("Studio"); sc.world = w; w.use_nodes = True
    bg = w.node_tree.nodes["Background"]; bg.inputs[0].default_value = (.93, .95, 1, 1); bg.inputs[1].default_value = .48
    nt = w.node_tree; lp = nt.nodes.new("ShaderNodeLightPath"); mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["To Min"].default_value = .34; mr.inputs["To Max"].default_value = .10
    nt.links.new(lp.outputs["Is Glossy Ray"], mr.inputs["Value"]); nt.links.new(mr.outputs["Result"], bg.inputs[1])
    col = bpy.data.collections.new("Studio"); sc.collection.children.link(col)
    for n, loc, tg, e, sx, sy, c in (("Key", (-2.2, -3.3, 3.5), (0, 0, 1.15), 135, .9, 1.2, (1, .955, .90)), ("Fill", (3.2, -2.8, 1.4), (0, 0, .95), 24, 2.0, 2.4, (.86, .92, 1)), ("Top", (0, -.2, 4.3), (0, 0, 1), 34, 2.2, 2.2, (1, .99, .97)),
                                     ("RimL", (-2.6, 2.6, 2.6), (0, 0, 1.15), 80, .6, 2.2, (.86, .92, 1)), ("RimR", (2.6, 2.5, 2.4), (0, 0, 1.15), 95, .6, 2.2, (.90, .94, 1)), ("Back", (0, 4.2, 1.9), (0, 0, 1.2), 26, 2.4, 1.8, (1, 1, 1))):
        l = bpy.data.lights.new(n, "AREA"); l.shape = "RECTANGLE"; l.size, l.size_y, l.energy, l.color = sx, sy, e, c
        o = bpy.data.objects.new(n, l); o.location = loc; o.rotation_euler = (Vector(tg) - Vector(loc)).to_track_quat("-Z", "Y").to_euler(); col.objects.link(o)
    me = bpy.data.meshes.new("ShadowCatcher"); me.from_pydata([(-60, -60, 0), (60, -60, 0), (60, 60, 0), (-60, 60, 0)], [], [(0, 1, 2, 3)])
    f = bpy.data.objects.new("ShadowCatcher", me); f.is_shadow_catcher = True; col.objects.link(f)
    return col


def camera(shot):
    yaw, pitch, tg, h, w, hh, op = shot
    sc = bpy.context.scene
    cam = bpy.data.cameras.new("cam"); o = bpy.data.objects.new("cam", cam); sc.collection.objects.link(o)
    a, p = math.radians(yaw), math.radians(pitch); d = Vector((math.sin(a) * math.cos(p), -math.cos(a) * math.cos(p), math.sin(p)))
    cam.sensor_fit = "VERTICAL"; cam.sensor_height = 24
    if "p" in op: cam.lens = op["p"]; dist = h * S / 2 / (12 / op["p"])
    else: cam.type = "ORTHO"; cam.ortho_scale = h * S; dist = 8
    o.location = Vector(tg) * S + d * dist; o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); sc.camera = o
    return o


if __name__ == "__main__":
    geo, tex, out, smp = sys.argv[1:5]; sm = int(smp); k = float(os.environ.get("RES", 1)); os.makedirs(out, exist_ok=True)
    O = assemble.build(geo, tex); studio(); sc = bpy.context.scene; sc.cycles.samples = sm
    for n in sys.argv[5:] or SHOTS:
        s = SHOTS[n]; cam = camera(s); assemble.snarl(O, s[6].get("snarl", 0))
        for q in O.values(): q.hide_render = False
        for q in s[6].get("hide", ()): O[q].hide_render = True
        O["wisps"].hide_render = not s[6].get("wisps", 0)
        sc.render.resolution_x, sc.render.resolution_y = int(s[4] * k), int(s[5] * k)
        sc.render.image_settings.file_format = "PNG"; sc.render.image_settings.color_mode = "RGBA"
        p = f"{out}/{n}.png"; sc.render.filepath = os.path.abspath(p); bpy.ops.render.render(write_still=True)
        im = Image.open(p); bg = backdrop(*im.size); bg.alpha_composite(im); bg.convert("RGB").save(p)
        bpy.data.objects.remove(cam); print("shot", n, flush=True)
