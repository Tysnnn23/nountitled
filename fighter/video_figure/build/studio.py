"""Shows an FBX the way Roblox Studio does: one-sided faces, lit smooth plastic, textures at their real size.  studio.py <fbx> <out.png> <yaw,pitch> <res> <cx/cy/cz/size> [lit|set|flat] [texture limit]
   lit: plain import (sun + ambient)   set: with the colour settings of reglages_studio.lua, (light + strength) x tint x drawing   flat: the drawing alone"""
import sys
from mesh import *
import look, scene, addon_utils
def load_fbx(f):
    bpy.ops.wm.read_factory_settings(use_empty=True); addon_utils.enable("cycles", default_set=True); addon_utils.enable("io_scene_fbx", default_set=True); bpy.ops.import_scene.fbx(filepath=f); ao = next(o for o in bpy.data.objects if o.type == "ARMATURE"); ao.scale *= 100; bpy.context.view_layer.update(); return ao, [o for o in bpy.data.objects if o.type == "MESH"]
AMBIENT, STRENGTH, TINT = .45, 4., .2
def one_sided(m, lit, limit=1024, settings=False):
    t = [x.image for x in m.node_tree.nodes if x.type == "TEX_IMAGE"]; nt = m.node_tree; nt.nodes.clear(); N = nt.nodes.new; o, x, tr, g = N("ShaderNodeOutputMaterial"), N("ShaderNodeMixShader"), N("ShaderNodeBsdfTransparent"), N("ShaderNodeNewGeometry"); s = N("ShaderNodeBsdfPrincipled" if lit else "ShaderNodeEmission")
    if t:
        i = t[0]; (i.scale(min(limit, i.size[0]), min(limit, i.size[1])) if i.size[0] > limit else None); k = N("ShaderNodeTexImage"); k.image = i; nt.links.new(k.outputs[0], s.inputs[0])
    else: s.inputs[0].default_value = (.008, .004, .005, 1)
    if lit:
        s.inputs["Roughness"].default_value = .8; e, tint = (AMBIENT + STRENGTH, TINT) if settings and t else (AMBIENT, 1); q = s.inputs["Base Color"]; col = q.links[0].from_socket if q.links else None
        if col: mul = N("ShaderNodeVectorMath"); mul.operation = "SCALE"; mul.inputs["Scale"].default_value = tint; nt.links.new(col, mul.inputs[0]); nt.links.new(mul.outputs[0], q); nt.links.new(mul.outputs[0], s.inputs["Emission Color"]); s.inputs["Emission Strength"].default_value = e
    nt.links.new(g.outputs["Backfacing"], x.inputs[0]); nt.links.new(s.outputs[0], x.inputs[1]); nt.links.new(tr.outputs[0], x.inputs[2]); nt.links.new(x.outputs[0], o.inputs[0])
if __name__ == "__main__":
    f, out, view, res, box, mode, *lim = sys.argv[1:]; ao, ms = load_fbx(f); lit = mode != "flat"; [one_sided(m, lit, int(lim[0]) if lim else 1024, mode == "set") for m in bpy.data.materials if m.users and m.node_tree]; sc = bpy.context.scene; scene.stage(sc, samples=24)
    if lit: l = bpy.data.lights.new("s", "SUN"); l.energy = 2.6; q = bpy.data.objects.new("s", l); q.rotation_euler = (np.radians(40), 0, np.radians(-30)); sc.collection.objects.link(q)
    for o in ms: o.visible_shadow = 'Ink' not in o.name                                    # CastShadow off on the outline, as set by reglages_studio.lua
    y, p = [float(q) for q in view.split(",")]; c = [float(q) for q in box.split("/")]; look.ortho(sc, y, p, c[:3], c[3], int(res)); look.shoot(out)
