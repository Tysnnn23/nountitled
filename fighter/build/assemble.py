"""Scene assembly: objects, materials, shape key, collections.  import and call build(geo, tex)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
from meshkit import S, new_mesh
import torso as T_
import boundman


def lin(r, g, b):
    c = np.array([r, g, b]) / 255.
    return (*np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4), 1)


def material(name, tex=None, color=None, rough=.5, rough_map=None, normal=None, nstr=1.0, coat=0, coat_r=.08, sheen=0, sss=0, alpha=False, spec=.5, glow=0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes["Principled BSDF"]; L = nt.links

    def img(path, data=False):
        n = nt.nodes.new("ShaderNodeTexImage"); i = bpy.data.images.load(path, check_existing=True)
        i.colorspace_settings.name = "Non-Color" if data else "sRGB"; n.image = i
        return n
    if tex:
        n = img(tex); L.new(n.outputs["Color"], b.inputs["Base Color"])
        if alpha: L.new(n.outputs["Alpha"], b.inputs["Alpha"])
    elif color: b.inputs["Base Color"].default_value = lin(*color)
    b.inputs["Roughness"].default_value = rough
    if rough_map:
        n = img(rough_map, True); s = nt.nodes.new("ShaderNodeSeparateColor"); L.new(n.outputs["Color"], s.inputs[0]); L.new(s.outputs["Green"], b.inputs["Roughness"])
    if normal:
        n = img(normal, True); k = nt.nodes.new("ShaderNodeNormalMap"); k.inputs["Strength"].default_value = nstr; L.new(n.outputs["Color"], k.inputs["Color"]); L.new(k.outputs["Normal"], b.inputs["Normal"])
    b.inputs["Specular IOR Level"].default_value = spec
    if coat: b.inputs["Coat Weight"].default_value = coat; b.inputs["Coat Roughness"].default_value = coat_r
    if sheen: b.inputs["Sheen Weight"].default_value = sheen; b.inputs["Sheen Roughness"].default_value = .5
    if glow:
        L.new(n.outputs["Color"], b.inputs["Emission Color"]) if (n := next((q for q in nt.nodes if q.type == "TEX_IMAGE" and q.image.filepath == tex), None)) else None; b.inputs["Emission Strength"].default_value = glow
    if sss:
        b.inputs["Subsurface Weight"].default_value = sss; b.inputs["Subsurface Scale"].default_value = .012; b.inputs["Subsurface Radius"].default_value = (1, .35, .2)
    return m


def build(geo, tex, extras=True, bound=True):
    """bound: the Boundman proportions and stance; False keeps the base sculpt (before the transformation)."""
    shape = (lambda part, V: boundman.warp(part, V)) if bound else (lambda part, V: V)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    root = bpy.data.collections.new("Fighter"); sc.collection.children.link(root)
    t = lambda n: f"{tex}/{n}"
    M = dict(
        skin=material("Skin_Body", t("torso_color.jpg"), rough_map=t("torso_rough.jpg"), normal=t("torso_normal.jpg"), nstr=.5, sss=.10),
        face=material("Skin_Face", t("head_color.jpg"), rough_map=t("head_rough.jpg"), normal=t("head_normal.jpg"), nstr=.6, sss=.08),
        ear=material("Skin_Ear", t("ear_color.jpg"), rough_map=t("ear_rough.jpg"), sss=.10),
        eye=material("Eye", t("eye_color.jpg"), rough=.35, coat=.18),
        teeth=material("Teeth", color=(246, 243, 234), rough=.22, coat=.6), gums=material("Gums", color=(150, 44, 52), rough=.3, coat=.4),
        hair=material("Hair", t("hair_color.jpg"), rough_map=t("hair_rough.jpg"), normal=t("hair_normal.jpg"), nstr=.7, coat=.06, coat_r=.35),
        arm=material("Transformed_Arm", t("arm_color.jpg"), rough_map=t("arm_rough.jpg"), normal=t("arm_normal.jpg"), nstr=.35, coat=.85, coat_r=.20, spec=.35),
        leg=material("Transformed_Leg", t("leg_color.jpg"), rough_map=t("leg_rough.jpg"), normal=t("leg_normal.jpg"), nstr=.35, coat=.75, coat_r=.22, spec=.35),
        jacket=material("Jacket_Fabric", t("jacket_color.jpg"), rough_map=t("jacket_rough.jpg"), normal=t("jacket_normal.jpg"), nstr=.6, sheen=.15),
        hat=material("Straw", t("hat_color.jpg"), rough_map=t("hat_rough.jpg"), normal=t("hat_normal.jpg"), nstr=.9), band=material("Hat_Band", t("band_color.jpg"), rough=.7, normal=t("band_normal.jpg"), nstr=.3, sheen=.2),
        rope=material("Rope", color=(204, 192, 166), rough=.85), sash=material("Sash_Fabric", t("sash_color.jpg"), rough_map=t("sash_rough.jpg"), normal=t("sash_normal.jpg"), nstr=.5, sheen=.25),
        shorts=material("Shorts_Denim", t("shorts_color.jpg"), rough_map=t("shorts_rough.jpg"), normal=t("shorts_normal.jpg"), nstr=.8, sheen=.1),
        fur=material("Fur", t("fur_color.jpg"), rough=.9, sheen=.5), sandal=material("Sandal_Straw", color=(196, 160, 104), rough=.82),
        smoke=material("Smoke", t("smoke_color.jpg"), rough=.55, normal=t("smoke_normal.jpg"), nstr=.3, spec=.3, glow=.42), wisps=material("Smoke_Extra", t("wisps_color.jpg"), rough=.55, spec=.3, glow=.42),
        marks=material("Markings", t("marks_color.png"), rough=.62, normal=t("marks_normal.jpg"), nstr=.8, alpha=True))
    M["marks"].surface_render_method = "DITHERED"

    def obj(name, part, mat, mirror=False, coll=root):
        d = np.load(f"{geo}/{part}.npz"); V, F, uv = shape(part, d["V"].astype(float)), d["F"], d["uv"]
        if mirror: V = V * [-1, 1, 1]; F = F[:, ::-1]; uv = uv.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
        o = bpy.data.objects.new(name, new_mesh(name, V * S, F, uv)); o.data.materials.append(M[mat]); coll.objects.link(o)
        return o
    O = {}
    O["body"] = obj("01_Body", "torso", "skin")
    h = O["head"] = obj("02_Head", "head", "face")
    h.shape_key_add(name="Basis"); k = h.shape_key_add(name="Snarl_ClenchedTeeth"); k.value = 0
    k.data.foreach_set("co", (shape("head", np.load(f"{geo}/head_snarl.npz")["V"].astype(float)) * S).astype(np.float32).ravel())
    for n, s in (("L", False), ("R", True)):
        for a, p, m in ((f"02_Head_Ear_{n}", "ear", "ear"), (f"02_Head_Eye_{n}", "eye", "eye")):
            O[a] = obj(a, p, m, s); O[a].parent = h
    for a, p, m in (("02_Head_Teeth", "teeth", "teeth"), ("02_Head_Gums", "gums", "gums")): O[a] = obj(a, p, m); O[a].parent = h
    O["hair"] = obj("03_Hair", "hair", "hair")
    O["armL"] = obj("04_Arm_Left", "arm", "arm"); O["armR"] = obj("05_Arm_Right", "arm", "arm", True)
    O["legL"] = obj("06_Leg_Left", "leg", "leg"); O["legR"] = obj("07_Leg_Right", "leg", "leg", True)
    O["jacket"] = obj("08_Jacket", "jacket", "jacket"); O["hat"] = obj("09_StrawHat", "hat", "hat")
    b = O["band"] = obj("09_StrawHat_Band", "hatband", "band"); b.parent = O["hat"]
    O["rope"] = obj("10_RopeNecklace", "rope", "rope"); O["sash"] = obj("11_Sash", "sash", "sash"); O["shorts"] = obj("12_Shorts", "shorts", "shorts")
    for n, s in (("L", False), ("R", True)):
        O["fur" + n] = obj(f"13_FurCuff_{n}", "fur", "fur", s); O["san" + n] = obj(f"16_Sandal_{n}", "sandal", "sandal", s)
    O["smoke"] = obj("14_Smoke", "smoke", "smoke")
    # markings : conformal shell lifted off the chest, cut out by alpha
    d = np.load(f"{geo}/torso.npz"); V, F = d["V"].astype(float), d["F"]; N = T_.vnormals(V, F)
    nk = np.clip((V[:, 2] - 4.02) / .12, 0, 1)                                     # wraps further round at the neck, under the collar
    ok = (N[:, 1] < .12 + .75 * nk) & (V[:, 2] > 2.97) & (V[:, 2] < 4.545) & (np.abs(V[:, 0]) < .79) & (V[:, 1] < .05 + .34 * nk) & ~((V[:, 1] > .08) & (np.abs(V[:, 0]) < .17))
    F0 = F; F = F[ok[F].all(1)]; use = np.unique(F); rm = np.full(len(V), -1); rm[use] = np.arange(len(use)); F = rm[F]
    X = shape("marks", V); W = X[use] + T_.vnormals(X, F0)[use] * .0045; q = V[use][:, [0, 2]].copy(); q[:, 0] += np.sign(q[:, 0]) * 1.25 * np.maximum(V[use][:, 1] + .02, 0) * nk[use]
    uv = np.clip((q - [-.80, 2.95]) / 1.6, 0, 1)[F.ravel()]
    o = bpy.data.objects.new("15_TorsoMarkings", new_mesh("15_TorsoMarkings", W * S, F, uv)); o.data.materials.append(M["marks"]); root.objects.link(o); O["marks"] = o
    for k in ("body", "head", "armL", "armR", "legL", "legR", "jacket", "shorts", "sash", "hair", "rope", "sanL", "sanR", "marks"):
        md = O[k].modifiers.new("Subdivision", "SUBSURF"); md.uv_smooth = "NONE"; md.levels = 0; md.render_levels = 1      # smooth at render, light in the viewport
    if extras:
        ex = bpy.data.collections.new("Optional_ExtraSmoke"); sc.collection.children.link(ex)
        O["wisps"] = obj("14b_Smoke_LimbWisps_optional", "wisps", "wisps", coll=ex); O["wisps"].hide_render = True; O["wisps"].hide_viewport = True
    return O


def snarl(O, v):
    O["head"].data.shape_keys.key_blocks["Snarl_ClenchedTeeth"].value = v
