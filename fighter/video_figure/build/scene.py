"""Assemble the figure: named objects, flat drawn materials, ink outline.  Also renders.  python scene.py <out.png> <view> <res> [part..]   or   python scene.py build <file.blend>   (packed textures, no backdrop)"""
import sys, math
from mesh import *
from pose import *
from mathutils import Vector, Matrix
TEX = os.environ.get("VF_TEX", os.path.join(CACHE, "..", "textures"))
#        part: (object name, material name, outline thickness, collection)
PARTS = dict(torso=("Body_Torso", "Skin", .022), markings=("Torso_Markings", "Markings_Scar", 0), head=("Face", "Face", .017), eyes=("Eyes", "Eyes", 0), teeth=("Teeth", "Teeth", 0), tongue=("Tongue", "Tongue", 0), hair=("Hair", "Hair", .010), armR=("Arm_R_Transformed", "Arm_R", .030), armL=("Arm_L_Transformed", "Arm_L", .026), legR=("Leg_R_Transformed", "Leg_R", .018), legL=("Leg_L_Transformed", "Leg_L", .018),
             jacket=("Jacket", "Jacket", .020), sash=("Sash", "Sash", .018), shorts=("Shorts", "Shorts", .022), fur=("Fur_Cuffs", "Fur", .018), rope=("Rope_Necklace", "Rope", .010), hat=("Straw_Hat", "Straw", .018), band=("Straw_Hat_Band", "Hat_Band", 0), smoke=("Smoke", "Smoke", 0), backdrop=("Backdrop_Video_Shot", "Backdrop", 0))


def drawn(name, img, alpha=False):
    """unlit material: the drawing is the colour"""
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); o = nt.nodes.new("ShaderNodeOutputMaterial"); e = nt.nodes.new("ShaderNodeEmission"); t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(img, check_existing=True); t.interpolation = "Cubic"; nt.links.new(t.outputs[0], e.inputs[0]); s = e.outputs[0]; m.use_backface_culling = False
    if alpha: x, tr = nt.nodes.new("ShaderNodeMixShader"), nt.nodes.new("ShaderNodeBsdfTransparent"); nt.links.new(t.outputs[1], x.inputs[0]); nt.links.new(tr.outputs[0], x.inputs[1]); nt.links.new(s, x.inputs[2]); s = x.outputs[0]
    nt.links.new(s, o.inputs[0]); return m
def ink_material():
    """only the far side of the hull is seen, which leaves a contour"""
    m = bpy.data.materials.new("Ink_Outline"); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); o, e, tr, x, g = [nt.nodes.new(k) for k in ("ShaderNodeOutputMaterial", "ShaderNodeEmission", "ShaderNodeBsdfTransparent", "ShaderNodeMixShader", "ShaderNodeNewGeometry")]; e.inputs[0].default_value = (.008, .004, .005, 1); nt.links.new(g.outputs["Backfacing"], x.inputs[0]); nt.links.new(e.outputs[0], x.inputs[1]); nt.links.new(tr.outputs[0], x.inputs[2]); nt.links.new(x.outputs[0], o.inputs[0]); m.use_backface_culling = True; return m
def smoke_material():
    m = bpy.data.materials.new("Smoke"); m.use_nodes = True; nt = m.node_tree; nt.nodes.clear(); N = lambda k: nt.nodes.new(k); o, e, tr, x, lw, r, lp = N("ShaderNodeOutputMaterial"), N("ShaderNodeEmission"), N("ShaderNodeBsdfTransparent"), N("ShaderNodeMixShader"), N("ShaderNodeLayerWeight"), N("ShaderNodeValToRGB"), N("ShaderNodeTexCoord"); e.inputs[0].default_value = (.86, .88, .97, 1); lw.inputs[0].default_value = .5; c = r.color_ramp; c.elements[0].position = .22; c.elements[0].color = (.98, .98, .98, 1); c.elements[1].position = .88; c.elements[1].color = (0, 0, 0, 1); k = c.elements.new(.52); k.color = (.66, .66, .66, 1); nt.links.new(lw.outputs["Facing"], r.inputs[0]); nt.links.new(r.outputs[0], x.inputs[0]); nt.links.new(tr.outputs[0], x.inputs[1]); nt.links.new(e.outputs[0], x.inputs[2])
    bf, g, y = N("ShaderNodeMixShader"), N("ShaderNodeNewGeometry"), N("ShaderNodeBsdfTransparent"); nt.links.new(g.outputs["Backfacing"], bf.inputs[0]); nt.links.new(x.outputs[0], bf.inputs[1]); nt.links.new(y.outputs[0], bf.inputs[2]); nt.links.new(bf.outputs[0], o.inputs[0]); m.blend_method = "BLEND" if hasattr(m, "blend_method") else None; m.use_backface_culling = True; return m


def assemble(parts=None, outline=True):
    bpy.ops.wm.read_factory_settings(use_empty=True); import addon_utils; addon_utils.enable("cycles", default_set=True); sc = bpy.context.scene; root = bpy.data.collections.new("Figure"); ol = bpy.data.collections.new("Ink_Outlines"); sc.collection.children.link(root); sc.collection.children.link(ol); ink = ink_material()
    for p in (parts or PARTS):
        if not os.path.exists(f"{CACHE}/{p}.npz"): continue
        n, mat, t = PARTS[p]; V, F, u, _ = load(p); ob = bpy.data.objects.new(n, to_mesh(V, F, u, n)); root.objects.link(ob); ob.data.materials.append(smoke_material() if p == "smoke" else drawn(mat, f"{TEX}/{p}.png", p == "markings"))
        if t and outline:
            N = normals(V, F); h = bpy.data.objects.new("Ink_" + n, to_mesh(V + N * t, F[:, ::-1], None, "Ink_" + n)); ol.objects.link(h); h.data.materials.append(ink)
    return sc
def stage(sc, colour=(.93, .935, .95), samples=16):
    sc.render.engine = "CYCLES"; sc.cycles.samples = samples; sc.cycles.use_denoising = False; sc.cycles.max_bounces = 2; sc.cycles.transparent_max_bounces = 48; sc.cycles.pixel_filter_type = "BLACKMAN_HARRIS"; sc.view_settings.view_transform = "Standard"; w = bpy.data.worlds.new("World"); sc.world = w; w.use_nodes = True; b = w.node_tree.nodes["Background"]; b.inputs[0].default_value = (*[c ** 2.2 for c in colour], 1)


if __name__ == "__main__":
    import look
    if sys.argv[1] == "build": sc = assemble([p for p in PARTS if p != "backdrop"]); stage(sc); look.video_camera(sc); bpy.ops.file.pack_all(); bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(sys.argv[2]), compress=True); print("quads only:", all(len(f.vertices) == 4 for o in bpy.data.objects if o.type == "MESH" for f in o.data.polygons), "| objects", len(bpy.data.objects)); sys.exit()
    o, view, res, *parts = sys.argv[1:]; res = int(res); sc = assemble(parts or None); stage(sc, (.47, .55, .64) if view.startswith("v65") else (.93, .935, .95)); v, *z = view.split("@")
    if v == "v65": x0, y0, x1, y1 = [float(q) for q in z[0].split("/")] if z else (230, 20, 660, 420); k = res / (x1 - x0); look.video_camera(sc, (int(W * k), int(H * k))); r = sc.render; r.use_border = r.use_crop_to_border = True; r.border_min_x, r.border_max_x, r.border_min_y, r.border_max_y = x0 / W, x1 / W, 1 - y1 / H, 1 - y0 / H
    else: c = [float(q) for q in z[0].split("/")] if z else (.9, 0, 6.2, 13.5); yaw, pit = look.VIEWS[v] if v in look.VIEWS else [float(q) for q in v.split(",")]; look.ortho(sc, yaw, pit, c[:3], c[3], res)
    look.shoot(o)
