"""GLB for engines and the web:  python export.py <cache> <tex dir> <out.glb>
glTF has no cel shader, so the drawn shadow shapes are flattened into the colour maps and the ink
outline becomes real geometry (an inside-out shell, one-sided, unlit) that follows every shape key."""
import sys, os, pickle
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
import bpy
import look
from PIL import Image

ROUGH = dict(hair=.52, vapor=.70, skin=.62, jacket=.80, sleeve=.80, trousers=.82, fur=.90, sash=.34, hat=.85, band=.50, cork=.80, outsole=.75, strap=.50, button=.28, eye=.25, teeth=.30, tongue=.40, brow=.60)
SIZE = dict(head=2048, body=2048, eye=1024, ears=512, hair=1024, vapor=1024, fur=1024, cork=1024)


def flat_maps(tex, out):
    """RGB = colour x drawn shadow tint (alpha below neutral = a shadow shape painted by hand)."""
    os.makedirs(out, exist_ok=True)
    for name, (src, sh, *_r) in look.M.items():
        p = f"{out}/{src}.jpg"
        if src.startswith("#") or os.path.exists(p):
            continue
        im = np.asarray(Image.open(f"{tex}/{src}.png").convert("RGBA"), np.float32) / 255
        t = np.array([int(sh[i:i + 2], 16) / 255 for i in (1, 3, 5)], np.float32)
        k = np.clip((.40 - im[..., 3]) / .02 + .5, 0, 1)[..., None]
        rgb = im[..., :3] * (1 - k * (1 - t))
        g = Image.fromarray((rgb * 255 + .5).astype(np.uint8))
        n = SIZE.get(src, 2048)
        g.resize((n, n), Image.LANCZOS).save(p, quality=90) if g.size[0] > n else g.save(p, quality=90)


def pbr(name, spec, maps):
    src = spec[0]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value = ROUGH.get(name.split("_")[0], .7)
    b.inputs["Metallic"].default_value = .9 if name == "button" else 0
    if src.startswith("#"):
        b.inputs["Base Color"].default_value = look.lin(src)
    else:
        t = m.node_tree.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(os.path.abspath(f"{maps}/{src}.jpg"), check_existing=True)
        m.node_tree.links.new(t.outputs[0], b.inputs["Base Color"])
    m.use_backface_culling = False
    return m


def unlit(col):
    n = "encre_" + col[1:]
    if n in bpy.data.materials:
        return bpy.data.materials[n]
    m = bpy.data.materials.new(n)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    b, o = nt.nodes.new("ShaderNodeBackground"), nt.nodes.new("ShaderNodeOutputMaterial")
    b.inputs[0].default_value = look.lin(col)
    nt.links.new(b.outputs[0], o.inputs[0])
    m.use_backface_culling = True
    return m


def obj(n, V, F, uv, mat, keys, parent):
    me = new_mesh(n, V * S, F, uv)
    me.materials.append(mat)
    o = bpy.data.objects.new(n, me)
    bpy.context.scene.collection.objects.link(o)
    o.parent = parent
    if keys:
        o.shape_key_add(name="Basis", from_mix=False)
        for k, v in keys.items():
            kb = o.shape_key_add(name=k, from_mix=False)
            kb.data.foreach_set("co", (v * S).astype(np.float32).ravel())
            kb.value = 0
    return o


if __name__ == "__main__":
    cache, tex, out = sys.argv[1:4]
    maps = os.path.join(cache, "flat")
    flat_maps(tex, maps)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    P = {}
    for g in ("head", "body", "cloth", "hair"):
        P.update(pickle.load(open(f"{cache}/{g}.pkl", "rb")))
    mats = {k: look.cel_material(k, v, tex, None) if v[1] is None else pbr(k, v, maps) for k, v in look.M.items()}
    mats["ink"] = unlit(look.M["ink"][0])
    mats["ink"].use_backface_culling = False
    root = bpy.data.objects.new("Personnage", None)
    bpy.context.scene.collection.objects.link(root)
    for n, d in P.items():
        _, mat, ink, w = look.rule(n)
        F = [tuple(int(i) for i in f) for f in d["F"]]
        obj(n, d["V"], F, d["uv"], mats[mat], d["keys"], root)
        if ink:
            ww = (w * 1.18 * np.round(look.ink_weight(n, d), 2))[:, None]
            hull = lambda V: V + vnormals(V, d["F"]) * ww
            obj(n + "_encre", hull(d["V"]), [f[::-1] for f in F], None, unlit(ink), {k: hull(v) for k, v in d["keys"].items()}, root)
    bpy.ops.export_scene.gltf(filepath=os.path.abspath(out), export_format="GLB", export_yup=True, export_morph=True, export_morph_normal=False, export_animations=False, export_image_format="JPEG", export_jpeg_quality=90)
    print("glb", round(os.path.getsize(out) / 1e6, 1), "MB")
