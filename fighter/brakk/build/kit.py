"""Shared helpers of the Boundman build: export meshes (with shape keys) to GLB, save flat colour maps.
Blender axes while building: +x = character's left, -y = front, +z = up.  1 unit = one head height (chin to top of the skull, hair not counted)."""
import os, sys, numpy as np, bpy
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def reset(): bpy.ops.wm.read_factory_settings(use_empty=True)


def mesh(name, V, F, uv, mat, keys=None, ink=1.7, ink_color="#0d0709", thr=.46, two_sided=False, ink_w=None, coll=None):
    """V (n,3); F list of faces; uv per face corner (sum(len(f)), 2), v up; keys {shape key: V'}; ink = outline px at 720p (0 none); ink_w per vertex 0..1 (1 = no line)."""
    me = bpy.data.meshes.new(name); me.from_pydata(np.asarray(V, float).tolist(), [], [tuple(int(i) for i in f) for f in F]); me.validate()
    if uv is not None: l = me.uv_layers.new(name="UVMap"); l.data.foreach_set("uv", np.asarray(uv, np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.ones(len(me.polygons), bool)); me.update()
    if ink_w is not None: a = me.attributes.new("_INK", "FLOAT", "POINT"); a.data.foreach_set("value", np.asarray(ink_w, np.float32))
    m = bpy.data.materials.get(mat) or bpy.data.materials.new(mat); m.use_backface_culling = not two_sided; me.materials.append(m)
    o = bpy.data.objects.new(name, me); (coll or bpy.context.scene.collection).objects.link(o); o["ink"] = float(ink); o["inkColor"] = ink_color; o["thr"] = float(thr)
    if keys:
        o.shape_key_add(name="Basis")
        for k, W in keys.items(): s = o.shape_key_add(name=k); s.data.foreach_set("co", np.asarray(W, np.float32).ravel()); s.value = 0
    return o


def export(path, objs=None):
    path = os.path.join(HERE, path); bpy.ops.object.select_all(action="DESELECT")
    for o in objs or bpy.context.scene.objects: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_extras=True, export_attributes=True, export_morph=True, export_morph_normal=True, export_animations=False, export_apply=False, export_image_format="NONE", export_skins=True)
    print(os.path.basename(path), round(os.path.getsize(path) / 1e6, 2), "MB")


def save(name, a):
    """a: (h, w, 3) or (h, w) floats 0..1 in display (sRGB) values, row 0 = top of the picture (v = 1)."""
    from PIL import Image
    Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)).save(os.path.join(HERE, "tex", name + ".png"))
