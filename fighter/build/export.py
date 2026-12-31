"""python export.py <geo> <tex> <out dir>   ->  Fighter.blend (textures packed) and Fighter.glb"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy
import assemble, render

geo, tex, out = sys.argv[1:4]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
render.studio()
O = assemble.build(geo, tex)
sc = bpy.context.scene
cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera")); sc.collection.objects.link(cam); sc.camera = cam
cam.location = (-3.6, -5.7, 1.35); cam.rotation_euler = (1.5359, 0, -.5585); cam.data.lens = 70
sc.render.resolution_x, sc.render.resolution_y = 1240, 1800
bpy.context.view_layer.update()

bpy.ops.object.select_all(action="DESELECT")
for o in bpy.data.collections["Fighter"].all_objects:
    if o.type == "MESH" and not o.hide_render: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=f"{out}/Fighter.glb", export_format="GLB", use_selection=True, export_apply=False, export_morph=True, export_morph_normal=False,
                          export_image_format="AUTO", export_yup=True, export_animations=False)
bpy.ops.object.select_all(action="DESELECT")
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(f"{out}/Fighter.blend"), compress=True)
for f in ("Fighter.glb", "Fighter.blend"): print(f, round(os.path.getsize(f"{out}/{f}") / 1e6, 1), "MB")
