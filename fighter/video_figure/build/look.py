"""python look.py <out.png> <view,view..> <res> part..   quick clay check; view "v65" puts the render next to the video image"""
import sys, math
from mesh import *
from pose import *
from mathutils import Vector, Matrix
from PIL import Image
COL = dict(torso=(.85, .55, .36), head=(.85, .55, .36), ear=(.85, .55, .36), arm=(.13, .03, .04), leg=(.13, .03, .04), hair=(.02, .02, .025), jacket=(.05, .045, .12), shorts=(.07, .14, .45), sash=(.85, .65, .06), fur=(.8, .8, .8), hat=(.7, .45, .12), rope=(.7, .65, .5), smoke=(.9, .9, .95), eye=(.9, .9, .9), ink=(.01, .01, .01), teeth=(.9, .9, .88), tongue=(.7, .2, .2), mouth=(.06, .01, .01), band=(.6, .02, .03))
def setup(parts, samples=12):
    bpy.ops.wm.read_factory_settings(use_empty=True); import addon_utils; addon_utils.enable("cycles", default_set=True); sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 2; sc.view_settings.view_transform = "Standard"
    w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.8, .85, 1, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .5
    for p, e in (((-7, -11, 17), 3200), ((9, 9, 12), 1200)): l = bpy.data.lights.new("l", "AREA"); l.energy = e; l.size = 5; o = bpy.data.objects.new("l", l); o.location = p; o.rotation_euler = (Vector((-.5, 0, 6)) - o.location).to_track_quat("-Z", "Y").to_euler(); sc.collection.objects.link(o)
    for n in parts:
        V, F, u, _ = load(n); ob = bpy.data.objects.new(n, to_mesh(V, F, u)); sc.collection.objects.link(ob); m = bpy.data.materials.new(n); m.use_nodes = True; b = m.node_tree.nodes["Principled BSDF"]; k = next((c for c in COL if n.startswith(c)), None); b.inputs["Base Color"].default_value = (*COL.get(k, (.5, .5, .5)), 1); b.inputs["Roughness"].default_value = .3 if k in ("arm", "leg") else .55; ob.data.materials.append(m)
def video_camera(sc, res=(854, 480), crop=None):
    c = bpy.data.cameras.new("video"); c.sensor_fit = "HORIZONTAL"; c.sensor_width = 36; c.lens = FOC / W * 36; o = bpy.data.objects.new("video", c); sc.collection.objects.link(o); R = np.stack([A(1, 0, 0), U_, -F_], 1); M = np.eye(4); M[:3, :3] = R; M[:3, 3] = CAM; o.matrix_world = Matrix(M.tolist()); sc.camera = o; sc.render.resolution_x, sc.render.resolution_y = res; return o
def ortho(sc, yaw, pitch, c, size, res):
    a, p = math.radians(yaw), math.radians(pitch); d = Vector((math.sin(a) * math.cos(p), -math.cos(a) * math.cos(p), math.sin(p))); k = bpy.data.cameras.new("o"); k.type = "ORTHO"; k.ortho_scale = size; o = bpy.data.objects.new("o", k); sc.collection.objects.link(o); o.location = Vector(c) + d * 40; o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler(); sc.camera = o; sc.render.resolution_x = sc.render.resolution_y = res; return o
def shoot(path): bpy.context.scene.render.filepath = path; bpy.ops.render.render(write_still=True)
VIEWS = dict(front=(0, 0), side=(90, 0), back=(180, 0), right=(-90, 0), q=(35, 5), ql=(-35, 5))
if __name__ == "__main__":
    out, views, res, *parts = sys.argv[1:]; res = int(res); setup(parts); sc = bpy.context.scene; ims = []
    for v in views.split(","):
        v, *z = v.split("@"); t = out + ".t.png"
        if v == "v65":                                            # same crop of the image and of the render, v65@x0/y0/x1/y1
            x0, y0, x1, y1 = [float(q) for q in z[0].split("/")] if z else (230, 20, 660, 420); k = res / (x1 - x0); video_camera(sc, (int(W * k), int(H * k))); sc.render.use_border = sc.render.use_crop_to_border = True; sc.render.border_min_x, sc.render.border_max_x, sc.render.border_min_y, sc.render.border_max_y = x0 / W, x1 / W, 1 - y1 / H, 1 - y0 / H; shoot(t); sc.render.use_border = False; im = Image.open(t).convert("RGB")
            r = Image.open(os.environ["VID"]).convert("RGB").crop((int(x0), int(y0), int(x1), int(y1))).resize(im.size, 3); ims += [r, im]
        else:
            c = [float(q) for q in z[0].split("/")] if z else (.9, 0, 6.2, 13.5); ortho(sc, *VIEWS[v], c[:3], c[3], res); shoot(t); ims.append(Image.open(t).convert("RGB"))
    n = 2 if len(ims) > 1 else 1; h = [max(i.size[1] for i in ims[k:k + n]) for k in range(0, len(ims), n)]; S = Image.new("RGB", (res * n, sum(h)))
    for i, m in enumerate(ims): S.paste(m, ((i % n) * res, sum(h[:i // n])))
    S.save(out)
