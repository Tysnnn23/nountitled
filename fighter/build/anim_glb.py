"""python anim_glb.py <geo> <tex> <out.glb> [base]   rigged, lighter GLB used by the transformation scene (closed mouth, no shape key).
Boundman form by default; "base" keeps the body of the shots before the transformation."""
import sys, os, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, assemble, rig
from PIL import Image
geo, tex, out = sys.argv[1:4]
tmp = tempfile.mkdtemp()
for f in os.listdir(tex):
    if not f.endswith((".jpg", ".png")): continue
    im = Image.open(f"{tex}/{f}"); lim = 2048 if f in ("head_color.jpg", "torso_color.jpg", "arm_color.jpg", "head_normal.jpg", "jacket_color.jpg") else 1024
    if max(im.size) > lim: im = im.resize([max(1, round(q * lim / max(im.size))) for q in im.size], Image.LANCZOS)
    im.save(f"{tmp}/{f}", **({} if f.endswith("png") else dict(quality=88)))
bound = sys.argv[4:] != ["base"]; O = assemble.build(geo, tmp, bound=False)
R = dict(head=.42, hair=.20, smoke=.60, furL=.16, furR=.16, jacket=.22, shorts=.22, body=.45, marks=.45, sash=.25, rope=.30, sanL=.30, sanR=.30, hat=.22, band=.4, armL=.75, armR=.75, legL=.45, legR=.45)
R.update({k: .5 for k in O if "Ear" in k or "Eye" in k})
for k in [q for q in O if "Teeth" in q or "Gums" in q or q == "wisps"]: bpy.data.objects.remove(O.pop(k))
O["head"].shape_key_clear()
for k, o in O.items():
    o.modifiers.clear(); o.parent = None; m = o.modifiers.new("d", "DECIMATE"); m.ratio = R.get(k, 1); bpy.context.view_layer.update(); dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(o.evaluated_get(dg), depsgraph=dg); o.modifiers.clear(); o.data = me
ao = rig.rig(O, bound); print("tris", sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in O.values()))
bpy.ops.object.select_all(action="DESELECT"); ao.select_set(True)
for o in O.values(): o.select_set(True)
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_apply=False, export_yup=True, export_animations=False, export_skins=True, export_all_influences=False)
print("anim glb", round(os.path.getsize(out) / 1e6, 1), "MB")
