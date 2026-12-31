"""python web.py <geo> <tex> <out.glb>   lighter GLB for browsers: 2K textures, decimated hair, smoke, fur and cloth."""
import sys, os, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
from PIL import Image
import assemble

geo, tex, out = sys.argv[1:4]
tmp = tempfile.mkdtemp()
for f in os.listdir(tex):
    if not f.endswith((".jpg", ".png")): continue
    im = Image.open(f"{tex}/{f}"); lim = 2048 if ("color" in f or f in ("torso_normal.jpg", "hat_normal.jpg")) else 1024
    if max(im.size) > lim: im = im.resize([max(1, round(q * lim / max(im.size))) for q in im.size], Image.LANCZOS)
    im.save(f"{tmp}/{f}", **({} if f.endswith("png") else dict(quality=88)))
bpy.ops.wm.read_factory_settings(use_empty=True)
O = assemble.build(geo, tmp)
RATIO = dict(smoke=.22, hair=.42, furL=.40, furR=.40, jacket=.55, shorts=.55, torso=1, sash=.6, rope=.6, sanL=.6, sanR=.6, hat=.7)
dg = bpy.context.evaluated_depsgraph_get()
for k, o in O.items():
    o.modifiers.clear()
    r = RATIO.get(k, 1)
    if r < 1:
        m = o.modifiers.new("d", "DECIMATE"); m.ratio = r; bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get()
        me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), depsgraph=dg); o.modifiers.clear(); o.data = me
bpy.ops.object.select_all(action="DESELECT")
for o in bpy.data.collections["Fighter"].all_objects:
    if o.type == "MESH" and not o.hide_render: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_apply=False, export_morph=True, export_morph_normal=True, export_yup=True, export_animations=False)
print("web glb", round(os.path.getsize(out) / 1e6, 1), "MB")
