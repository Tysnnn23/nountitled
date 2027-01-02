"""Gear 5 skin -> Roblox:  python roblox.py <texture dir> <out dir>
One FBX with 13 skinned meshes (11 parts + 2 spare faces) on one armature, in studs, feet at 0; a light one without the ink outline; the Studio script."""
import sys, os
import numpy as np
import bpy
from PIL import Image
import geo
HERE = os.path.dirname(os.path.abspath(__file__))
# unique bone names: a bone called like a body part would be taken over by that part
OS = {"Torso": "Os_Torse", "Head": "Os_Tete", "LA": "Os_BrasG", "RA": "Os_BrasD", "LL": "Os_JambeG", "RL": "Os_JambeD"}
name = lambda j: OS.get(j) or (OS[j[:2]] + j[2:] if j[:2] in OS and j[2:].isdigit() else "Os_" + j)
bl = lambda p: np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1)  # X left, Y up, Z front -> Blender
ALL = list(geo.PARTS) + ["Tete_Rire", "Tete_Choc"]
HOST = {"Torso": "Torso", "Head": "Head", "LA": "Left Arm", "RA": "Right Arm", "LL": "Left Leg", "RL": "Right Leg"}


def armature():
    ar = bpy.data.armatures.new("Armature")
    o = bpy.data.objects.new("Armature", ar)
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode="EDIT")
    for j in geo.NAMES:
        e = ar.edit_bones.new(name(j))
        h = bl(geo.JP[j])
        e.head, e.tail, e.roll = h, h + np.array([0, 0, .25]), 0
        if geo.JOINTS[j][0]:
            e.parent = ar.edit_bones[name(geo.JOINTS[j][0])]
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def mesh(n, png, arm, light):
    g = geo.PARTS[n.split("_")[0]][0]()
    F = g["F"]
    if light:
        F = F[g["ink"][F[:, 0]] < .5]
        u, inv = np.unique(F, return_inverse=True)
        F = inv.reshape(-1, 3)
        g = {k: (v[u] if k != "F" else v) for k, v in g.items()}
    me = bpy.data.meshes.new(n)
    me.from_pydata(bl(g["V"]).tolist(), [], F.tolist())
    uv = g["uv"][F.reshape(-1)].copy()
    uv[:, 1] = 1 - uv[:, 1]
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", uv.astype(np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.ones(len(F), bool))
    me.normals_split_custom_set_from_vertices(bl(g["N"]).tolist())
    m = bpy.data.materials.new(n + "_Mat")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value = .9, 0
    t = m.node_tree.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(png, check_existing=True)
    m.node_tree.links.new(t.outputs[0], b.inputs["Base Color"])
    m.use_backface_culling = True
    me.materials.append(m)
    o = bpy.data.objects.new(n, me)
    bpy.context.scene.collection.objects.link(o)
    o.parent = arm
    o.modifiers.new("Armature", "ARMATURE").object = arm
    for j, i in geo.IX.items():
        w = np.round(g["W"][:, i], 3)
        if w.max() > 0:
            vg = o.vertex_groups.new(name=name(j))
            for v in np.unique(w[w > 0]):
                vg.add(np.where(w == v)[0].tolist(), float(v), "REPLACE")
    return len(F)


def lua(out):
    """fills the Studio script: host of each part, and its bones as {name, parent, position from the centre of the host}"""
    mid = {"Torso": (0, 3, 0), "Head": (0, 4.5, 0), "LA": (1.5, 3, 0), "RA": (-1.5, 3, 0), "LL": (.5, 1, 0), "RL": (-.5, 1, 0)}
    L = []
    for n in ALL:
        f, h = geo.PARTS[n.split("_")[0]]
        W = f()["W"]
        need = [j for j in geo.NAMES if W[:, geo.IX[j]].max() > 0]
        for j in list(need):  # the whole chain up to the root bone of the part
            while geo.JOINTS[j][0] and geo.JOINTS[j][0] not in need and j != h:
                j = geo.JOINTS[j][0]
                need.append(j)
        need = [j for j in geo.NAMES if j in need]
        p = lambda j: geo.JP[j] - np.array(mid[h])
        b = ", ".join('{{"{}", "{}", Vector3.new({:.3f}, {:.3f}, {:.3f})}}'.format(name(j), name(geo.JOINTS[j][0]) if geo.JOINTS[j][0] in need else "", *(p(j) * [-1, 1, -1] + 0.)) for j in need)
        L.append(f'\t{n} = {{Hote = "{HOST[h]}", Os = {{{b}}}}}')
    s = open(f"{HERE}/Installer.lua", encoding="utf8").read().replace("{--@PIECES@--}", "{\n" + ",\n".join(L) + "\n}")
    box = lambda n: (lambda V: (V.min(0) + V.max(0)) / 2)(geo.PARTS[n][0]()["V"])
    s = s.replace("@ECART@", f"{np.linalg.norm(box('BrasG') - box('BrasD')):.4f}").replace("@TORSE@", "{:.4f}, {:.4f}, {:.4f}".format(*(box("Torse") * [-1, 1, -1] + 0.)))
    for k in ("Gear5", "Gear5Souple"):
        s = s.replace(f"--@{k}@--", open(f"{HERE}/{k}.lua", encoding="utf8").read())
    open(f"{out}/Installer.lua", "w", encoding="utf8").write(s)


if __name__ == "__main__":
    tex, out = map(os.path.abspath, sys.argv[1:3])
    os.makedirs(out, exist_ok=True)
    os.makedirs(f"{tex}/1k", exist_ok=True)
    for n in ALL:
        Image.open(f"{tex}/{n}.png").convert("RGB").resize((1024, 1024), 3).save(f"{tex}/1k/{n}.png", optimize=True)
    for light, f in ((False, "Gear5_R6"), (True, "Gear5_R6_leger")):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.context.scene.unit_settings.system = "NONE"
        arm = armature()
        t = sum(mesh(n, f"{tex}/1k/{n}.png", arm, light) for n in ALL)
        bpy.ops.export_scene.fbx(filepath=f"{out}/{f}.fbx", object_types={"ARMATURE", "MESH"}, global_scale=1.0, apply_scale_options="FBX_SCALE_UNITS", axis_forward="-Z", axis_up="Y", mesh_smooth_type="OFF", add_leaf_bones=False, primary_bone_axis="Y", secondary_bone_axis="X", bake_anim=False, path_mode="COPY", embed_textures=True)
        print(f, t, "triangles", f"{os.path.getsize(f'{out}/{f}.fbx') / 1e6:.1f} MB")
        if not light:
            bpy.ops.file.pack_all()
            bpy.ops.wm.save_as_mainfile(filepath=f"{out}/{f}.blend", compress=True)
    lua(out)
