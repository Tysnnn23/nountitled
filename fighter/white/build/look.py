"""Cel scene: materials, ink hulls, light, shots.
  python look.py build  <cache> <tex> <out.blend>
  python look.py render <blend> <out dir> <shot> [<shot> ...]      (names from SHOTS)"""
import sys, os, math, time, pickle
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
import bpy
from mathutils import Vector, Matrix

lin = lambda h: tuple(((int(h[i:i + 2], 16) / 255 + .055) / 1.055) ** 2.4 if int(h[i:i + 2], 16) > 10 else int(h[i:i + 2], 16) / 255 / 12.92 for i in (1, 3, 5)) + (1,)

# material: texture or flat colour, shade tint, deep tint (multiplied), tone offset, gloss threshold / colour
M = dict(
    skin_head=("head", "#d09d9c", "#8f5f70", .12, None), skin_ears=("ears", "#d09d9c", "#8f5f70", .0, None), skin_body=("body", "#d09d9c", "#8f5f70", .0, None),
    skin_arm_L=("arm_L", "#d09d9c", "#8f5f70", .0, None), skin_arm_R=("arm_R", "#d09d9c", "#8f5f70", .0, None), skin_leg_L=("leg_L", "#d09d9c", "#8f5f70", .0, None), skin_leg_R=("leg_R", "#d09d9c", "#8f5f70", .0, None),
    hair=("hair", "#c9c5e6", "#a39ecb", -.10, None), vapor=("vapor", "#d3cff0", "#b0aadc", .10, None), jacket=("jacket", "#bcbdd6", "#8b8bb0", .0, None), sleeve=("sleeve", "#bcbdd6", "#8b8bb0", .0, None),
    trousers=("trousers", "#bcbdd6", "#8b8bb0", .0, None), fur=("fur", "#cbc4d6", "#9c95b4", .05, None), sash=("sash", "#8f7cb4", "#6b5c98", .08, (.955, "#b57fe0")), hat=("hat", "#c08a72", "#85565a", .0, None),
    band=("#c02a32", "#9a6a86", "#5c3a5c", .0, None), cork=("cork", "#bb8878", "#7c5560", .0, None), outsole=("#5b3b28", "#9a7a86", "#6a5068", .0, None), strap=("#5a3a2a", "#8f7080", "#5c4458", .0, (.97, "#8a6248")),
    button=("#edbf4a", "#b9805a", "#7a4c44", .0, (.93, "#fff2c0")), eye=("eye", "#c4bedc", "#a49cc4", .22, None), teeth=("#fbf8f2", "#c9c0d4", "#9a8fae", .14, None), tongue=("#d8606a", "#a86a86", "#6c4060", .05, (.94, "#f6b0b0")),
    brow=("#fbf9fd", "#c3bfe0", "#8f8abb", .2, None), ink=("#1d0f14", None, None, 0, None))

# object -> material, ink colour, ink width (sheet units)
INK_D, INK_W, INK_H, INK_V = "#22131a", "#37304a", "#453e62", "#8d87b4"
OBJ = [("head", "skin_head", INK_D, .0085), ("ears", "skin_ears", INK_D, .0070), ("lipline", "ink", None, 0), ("lids", "ink", None, 0), ("browline", "ink", None, 0), ("brow", "brow", INK_D, .0055), ("teeth", "teeth", "#4a2a36", .0032), ("tongue", "tongue", INK_D, .004),
       ("eyes", "eye", None, 0), ("body", "skin_body", INK_D, .0085), ("arm_L", "skin_arm_L", INK_D, .0085), ("arm_R", "skin_arm_R", INK_D, .0085), ("leg_L", "skin_leg_L", INK_D, .0085), ("leg_R", "skin_leg_R", INK_D, .0085),
       ("jacket", "jacket", INK_W, .0085), ("sleeve", "sleeve", INK_W, .0085), ("button", "button", INK_D, .0060), ("trousers", "trousers", INK_W, .0085), ("fur", "fur", "#5c556e", .0058), ("sash", "sash", "#190a26", .0085), ("hat", "hat", "#3a2014", .0085), ("band", "band", "#3a0c14", .0055),
       ("sandal", "cork", "#2e1a10", .0075), ("outsole", "outsole", "#1c0f0a", .0075), ("strap", "strap", "#170c08", .0065), ("hair", "hair", INK_H, .0068), ("vapor", "vapor", INK_V, .0070)]
SWITCH = {}


def rule(n):
    return max((r for r in OBJ if n.startswith(r[0])), key=lambda r: len(r[0]))


# ------------------------------------------------------------------ shader
def cel_group():
    g = bpy.data.node_groups.new("Cel_Encre", "ShaderNodeTree")
    I = g.interface
    for n, t, d in (("Couleur", "Color", (1, 1, 1, 1)), ("Biais", "Float", .5), ("Ombre", "Color", (.5, .5, .6, 1)), ("Ombre profonde", "Color", (.3, .3, .4, 1)), ("Decalage", "Float", 0), ("Seuil brillance", "Float", 2), ("Brillance", "Color", (1, 1, 1, 1)), ("Ombres portees", "Float", 1)):
        s = I.new_socket(n, in_out="INPUT", socket_type="NodeSocket" + t)
        s.default_value = d
    I.new_socket("Shader", in_out="OUTPUT", socket_type="NodeSocketShader")
    N, L = g.nodes, g.links
    gi, go = N.new("NodeGroupInput"), N.new("NodeGroupOutput")

    def math_(op, a, b=None, c=None, clamp=False):
        n = N.new("ShaderNodeMath")
        n.operation, n.use_clamp = op, clamp
        for i, v in enumerate((a, b, c)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                L.new(v, n.inputs[i])
        return n.outputs[0]

    def step(x, t, w=.012):
        n = N.new("ShaderNodeMapRange")
        n.interpolation_type = "SMOOTHSTEP"
        L.new(x, n.inputs["Value"])
        n.inputs["From Min"].default_value = t - w
        n.inputs["From Max"].default_value = t + w
        return n.outputs["Result"]

    def mix(f, a, b, mode="MIX"):
        n = N.new("ShaderNodeMix")
        n.data_type, n.blend_type = "RGBA", mode
        for s, v in ((n.inputs[0], f), (n.inputs[6], a), (n.inputs[7], b)):
            if isinstance(v, (int, float, tuple)):
                s.default_value = v
            else:
                L.new(v, s)
        return n.outputs[2]
    dif = N.new("ShaderNodeBsdfDiffuse")
    dif.inputs["Color"].default_value = (1, 1, 1, 1)
    s2r = N.new("ShaderNodeShaderToRGB")
    L.new(dif.outputs[0], s2r.inputs[0])
    sep = N.new("ShaderNodeSeparateColor")
    L.new(s2r.outputs[0], sep.inputs[0])
    light = N.new("ShaderNodeCombineXYZ")
    light.name = light.label = "LUMIERE"
    geo = N.new("ShaderNodeNewGeometry")
    dot = lambda a, b: (lambda n: (setattr(n, "operation", "DOT_PRODUCT"), L.new(a, n.inputs[0]), L.new(b, n.inputs[1]), n.outputs["Value"])[-1])(N.new("ShaderNodeVectorMath"))
    nl = dot(geo.outputs["Normal"], light.outputs[0])
    bias = math_("ADD", math_("MULTIPLY", math_("SUBTRACT", gi.outputs["Biais"], .5), 1.5), gi.outputs["Decalage"])
    own = math_("MAXIMUM", nl, 0.0)
    use = gi.outputs["Ombres portees"]
    lum = math_("ADD", math_("MULTIPLY", sep.outputs[0], use), math_("MULTIPLY", own, math_("SUBTRACT", 1.0, use)))
    lit = step(math_("ADD", lum, bias), .30)
    notdeep = step(math_("ADD", nl, bias), -.46)
    tint = mix(lit, gi.outputs["Ombre"], (1, 1, 1, 1))
    tint = mix(notdeep, gi.outputs["Ombre profonde"], tint)
    col = mix(1.0, gi.outputs["Couleur"], tint, "MULTIPLY")
    # gloss: one hard-edged shape
    hv = N.new("ShaderNodeVectorMath")
    hv.operation = "ADD"
    L.new(light.outputs[0], hv.inputs[0])
    L.new(geo.outputs["Incoming"], hv.inputs[1])
    nh = N.new("ShaderNodeVectorMath")
    nh.operation = "NORMALIZE"
    L.new(hv.outputs[0], nh.inputs[0])
    gl = math_("MULTIPLY", math_("GREATER_THAN", dot(geo.outputs["Normal"], nh.outputs[0]), gi.outputs["Seuil brillance"]), lit)
    col = mix(gl, col, gi.outputs["Brillance"])
    # rim light: hard back light, strength 0 on white backgrounds
    rim = N.new("ShaderNodeCombineXYZ")
    rim.name = rim.label = "CONTRE-JOUR direction"
    rim.inputs[0].default_value, rim.inputs[1].default_value, rim.inputs[2].default_value = .75, .55, .35
    amt = N.new("ShaderNodeValue")
    amt.name = amt.label = "CONTRE-JOUR force"
    amt.outputs[0].default_value = 0
    rc = N.new("ShaderNodeRGB")
    rc.name = rc.label = "CONTRE-JOUR couleur"
    rc.outputs[0].default_value = lin("#fff3df")
    fc = math_("SUBTRACT", 1.0, math_("ABSOLUTE", dot(geo.outputs["Normal"], geo.outputs["Incoming"])))
    rm = math_("MULTIPLY", math_("MULTIPLY", step(fc, .62, .02), step(dot(geo.outputs["Normal"], rim.outputs[0]), .30, .03)), amt.outputs[0])
    col = mix(rm, col, rc.outputs[0])
    amb = N.new("ShaderNodeRGB")
    amb.name = amb.label = "AMBIANCE"
    amb.outputs[0].default_value = (1, 1, 1, 1)
    am = mix(rm, amb.outputs[0], (1, 1, 1, 1))
    col = mix(1.0, col, am, "MULTIPLY")
    em = N.new("ShaderNodeEmission")
    L.new(col, em.inputs["Color"])
    L.new(em.outputs[0], go.inputs[0])
    return g


def cel_material(name, spec, tex, group):
    src, sh, dp, off, gloss = spec
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    if sh is None:
        e = nt.nodes.new("ShaderNodeEmission")
        e.inputs[0].default_value = lin(src)
        nt.links.new(e.outputs[0], out.inputs[0])
        m.diffuse_color = lin(src)
        return m
    g = nt.nodes.new("ShaderNodeGroup")
    g.node_tree = group
    g.inputs["Ombre"].default_value, g.inputs["Ombre profonde"].default_value = lin(sh), lin(dp)
    g.inputs["Decalage"].default_value = off
    g.inputs["Ombres portees"].default_value = 0 if name in ("hair", "vapor", "brow", "fur", "eye", "teeth", "sleeve", "skin_arm_L", "skin_arm_R") else 1
    if gloss:
        g.inputs["Seuil brillance"].default_value, g.inputs["Brillance"].default_value = gloss[0], lin(gloss[1])
    if src.startswith("#"):
        g.inputs["Couleur"].default_value = lin(src)
        m.diffuse_color = lin(src)
    else:
        t = nt.nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(os.path.abspath(f"{tex}/{src}.png"), check_existing=True)
        t.image.alpha_mode = "CHANNEL_PACKED"
        t.interpolation = "Cubic" if src in ("eye", "head") else "Linear"
        nt.links.new(t.outputs[0], g.inputs["Couleur"])
        nt.links.new(t.outputs[1], g.inputs["Biais"])
    nt.links.new(g.outputs[0], out.inputs[0])
    return m


def ink_material(col):
    n = "encre_" + col[1:]
    if n in bpy.data.materials:
        return bpy.data.materials[n]
    m = bpy.data.materials.new(n)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e, out = nt.nodes.new("ShaderNodeEmission"), nt.nodes.new("ShaderNodeOutputMaterial")
    e.inputs[0].default_value = lin(col)
    lp, tr, mx = nt.nodes.new("ShaderNodeLightPath"), nt.nodes.new("ShaderNodeBsdfTransparent"), nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(lp.outputs["Is Shadow Ray"], mx.inputs[0])                       # the ink itself casts no shadow
    nt.links.new(e.outputs[0], mx.inputs[1])
    nt.links.new(tr.outputs[0], mx.inputs[2])
    nt.links.new(mx.outputs[0], out.inputs[0])
    m.use_backface_culling = True
    m.use_transparent_shadow = True
    m.diffuse_color = lin(col)
    return m


def ink_weight(n, d):
    """line weight: thick in hollows and undersides, thin on top planes, tapering at lock tips."""
    V = d["V"]
    N = vnormals(V, d["F"])
    w = .62 + .24 * noise(V, 5.0, 11) + .26 * np.clip(-N[:, 2], -.5, 1)
    if n.startswith(("hair_fringe", "hair_crown", "hair_back", "fur")):
        v = np.zeros(len(V))
        v[np.array(d["F"]).ravel()] = np.asarray(d["uv"]).reshape(-1, 2)[:, 1]
        w *= .45 + .55 * np.clip((1 - v) / .35, 0, 1)
    return np.clip(w, .16, 1)


def build(cache, tex, out):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    P = {}
    for g in ("head", "body", "cloth", "hair"):
        P.update(pickle.load(open(f"{cache}/{g}.pkl", "rb")))
    grp = cel_group()
    mats = {k: cel_material(k, v, tex, grp) for k, v in M.items()}
    root = bpy.context.scene.collection
    cols = {}
    for c in ("Tete", "Corps", "Cheveux", "Vapeur", "Vetements", "Chapeau", "Sandales"):
        cols[c] = bpy.data.collections.new(c)
        root.children.link(cols[c])
    where = lambda n: "Cheveux" if n.startswith("hair") else "Vapeur" if n.startswith("vapor") else "Chapeau" if n in ("hat", "band") else "Sandales" if n.startswith(("sandal", "outsole", "strap")) else "Corps" if n.startswith(("body", "arm", "leg")) else \
        "Tete" if n.startswith(("head", "ears", "lip", "lids", "brow", "teeth", "tongue", "eyes")) else "Vetements"
    for n, d in P.items():
        _, mat, ink, w = rule(n)
        me = new_mesh(n, d["V"] * S, [tuple(int(i) for i in f) for f in d["F"]], d["uv"])
        me.materials.append(mats[mat])
        o = bpy.data.objects.new(n, me)
        cols[where(n)].objects.link(o)
        # drawn faces are lit as simple volumes: the shading normals are those of a smooth egg
        if n in ("head", "ears") or n.startswith("hair"):
            N = vnormals(d["V"], d["F"])
            c, r, k = (A(0, -.06, 4.19), A(.27, .36, .34), .85) if n == "head" else (A(0, -.06, 4.19), A(.36, .36, .34), .6) if n == "ears" else (A(0, .02, 4.38), A(.5, .55, .55), .42)
            if n == "head":
                k = (k * (1 - .6 * np.exp(-((d["V"][:, 0] / .030) ** 2 + ((d["V"][:, 2] - 4.115) / .022) ** 2) * (d["V"][:, 1] < -.43))))[:, None]
            E = norm((d["V"] - c) / r ** 2)
            me.normals_split_custom_set_from_vertices([tuple(v) for v in norm(N * (1 - k) + E * k)])
        if n in ("lids", "browline", "lipline", "brow", "button"):
            o.visible_shadow = False                                                  # drawn lines never cast a shadow
        if d["keys"]:
            o.shape_key_add(name="Basis", from_mix=False)
            for k, v in d["keys"].items():
                kb = o.shape_key_add(name=k, from_mix=False)
                kb.data.foreach_set("co", (v * S).astype(np.float32).ravel())
                kb.value = 0
        if ink:
            me.materials.append(ink_material(ink))
            vg = o.vertex_groups.new(name="Encre")
            ww = np.round(ink_weight(n, d), 2)
            for val in np.unique(ww):
                vg.add(np.where(ww == val)[0].tolist(), float(val), "REPLACE")
            md = o.modifiers.new("Encre", "SOLIDIFY")
            md.thickness, md.offset = w * 1.18 * S, 1
            md.use_flip_normals, md.use_rim = True, False
            md.material_offset = 1
            md.vertex_group = "Encre"
            md.thickness_vertex_group = .0
    s = bpy.context.scene
    l = bpy.data.lights.new("Soleil", "SUN")
    l.energy, l.angle = math.pi, 0
    l.use_shadow, l.use_shadow_jitter, l.shadow_filter_radius = True, False, 0.0          # razor-sharp cast shadows
    l.shadow_maximum_resolution = .0004
    o = bpy.data.objects.new("Soleil", l)
    root.objects.link(o)
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    cam.data.type, cam.data.sensor_fit = "ORTHO", "VERTICAL"
    root.objects.link(cam)
    s.camera = cam
    s.render.engine = "BLENDER_EEVEE"
    s.eevee.taa_render_samples, s.eevee.shadow_pool_size = 16, "1024"
    s.render.film_transparent = True
    s.render.image_settings.color_mode = "RGBA"
    s.view_settings.view_transform = "Standard"
    s.render.filter_size = 1.0
    w = bpy.data.worlds.new("Studio")
    s.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[1].default_value = 0
    s.unit_settings.system = "METRIC"
    aim(-38, 42, 0, (0, 0, 2.45), 5.2)
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out), compress=True)
    print("saved", out, len(bpy.data.objects), "objects")


def aim(laz, lel, yaw, tg, h, pitch=0):
    """key light azimuth is relative to the camera, so every view is lit from its upper left."""
    a, e = math.radians(yaw + laz), math.radians(lel)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    bpy.data.objects["Soleil"].rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    g = bpy.data.node_groups["Cel_Encre"].nodes
    for i in range(3):
        g["LUMIERE"].inputs[i].default_value = d[i]
    r = Matrix.Rotation(math.radians(yaw), 3, "Z") @ Vector((.72, .62, .30))
    for i in range(3):
        g["CONTRE-JOUR direction"].inputs[i].default_value = r[i]
    c = bpy.data.objects["Camera"]
    y, p = math.radians(yaw), math.radians(pitch)
    v = Vector((math.sin(y) * math.cos(p), -math.cos(y) * math.cos(p), math.sin(p)))
    c.data.ortho_scale = h * S
    c.location = Vector(tg) * S + v * 6
    c.rotation_euler = (-v).to_track_quat("-Z", "Y").to_euler()


HEADS = ("head", "ears", "lip", "lids", "brow", "teeth", "tongue", "eyes")
EXPR = dict(
    grin={}, laugh=dict(Mouth_Laugh=1, Brows_Raised=.7), focus=dict(Mouth_Snarl=1, Eyes_Focused=1, Brows_Focused=1), surprise=dict(Mouth_Shout_O=1, Eyes_Wide=1, Brows_Raised=1),
    laugh_closed=dict(Mouth_Laugh=1, Eyes_Closed_Happy=1, Brows_Raised=.6), smirk=dict(Mouth_Smirk=1, Eyes_Wink_Squint_R=1, Brows_Focused=.4))
OPEN = dict(Hand_Relaxed=1)
VAP = ("vapor",)
# name: yaw, pitch, target, height, w, h, options(keys, hide, only, light)
SHOTS = dict(
    front=(0, 0, (0, 0, 2.47), 5.15, 1400, 1600, {}), side=(90, 0, (0, .25, 2.47), 5.15, 1400, 1600, {}), back=(180, 0, (0, 0, 2.47), 5.15, 1400, 1600, {}), q34=(-38, 2, (0, .05, 2.47), 5.15, 1400, 1600, {}), q34b=(38, 2, (0, .05, 2.47), 5.15, 1400, 1600, {}),
    face=(0, 0, (0, 0, 4.24), 1.06, 1000, 1000, {}), face_q=(-32, 0, (0, 0, 4.24), 1.16, 1000, 1000, {}), face_s=(90, 0, (0, -.02, 4.25), 1.26, 1000, 1000, dict(hide=VAP)), hair_back=(180, 4, (0, 0, 4.36), 1.40, 1000, 1000, {}),
    d_chest=(0, 0, (.02, 0, 3.22), .98, 1000, 1000, dict(hide=VAP)), d_button=(-16, 0, (-.30, 0, 3.32), .72, 1000, 1000, dict(hide=VAP)), d_fur=(-10, 0, (-.62, 0, 1.64), .86, 1000, 1000, {}), d_sash=(24, 4, (.30, -.1, 2.68), .98, 1000, 1000, dict(hide=VAP)),
    d_hat=(158, 12, (0, .5, 3.36), 1.30, 1000, 1000, dict(hide=VAP)), d_fist=(-28, 6, (-1.09, 0, 2.30), .62, 1000, 1000, dict(hide=VAP)), d_hand=(-34, 4, (-1.13, 0, 2.20), .76, 1000, 1000, dict(hide=VAP, keys=OPEN)),
    d_foot=(14, 26, (1.06, -.12, .20), .98, 1000, 1000, {}), d_vapor=(20, 2, (.95, .2, 3.98), 1.50, 1000, 1000, {}), d_curl=(62, 8, (.18, -.05, 4.44), .86, 1000, 1000, {}))
for _k, _v in EXPR.items():
    SHOTS["x_" + _k] = (0 if _k != "smirk" else -14, 0, (0, 0, 4.20), .98, 900, 900, dict(keys=_v, hide=VAP))


def shoot(path, sh, scale=1.0, samples=None):
    yaw, pitch, tg, h, w, hh, o = sh
    s = bpy.context.scene
    la = o.get("light", (-38, 42))
    aim(la[0], la[1], yaw, tg, h, pitch)
    for ob in bpy.data.objects:
        if ob.type != "MESH":
            continue
        ob.hide_render = ob.name.startswith(tuple(o.get("hide", ()))) if o.get("hide") else False
        if o.get("only"):
            ob.hide_render |= not ob.name.startswith(tuple(o["only"]))
        if ob.data.shape_keys:
            for k in ob.data.shape_keys.key_blocks[1:]:
                k.value = o.get("keys", {}).get(k.name, 0)
    s.render.resolution_x, s.render.resolution_y = int(w * scale), int(hh * scale)
    if samples:
        s.eevee.taa_render_samples = samples
    s.render.filepath = os.path.abspath(path)
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    if sys.argv[1] == "build":
        build(*sys.argv[2:5])
    else:
        bpy.ops.wm.open_mainfile(filepath=sys.argv[2])
        os.makedirs(sys.argv[3], exist_ok=True)
        for n in sys.argv[4:]:
            t = time.time()
            shoot(f"{sys.argv[3]}/{n}.png", SHOTS[n], float(os.environ.get("SCALE", 1)), int(os.environ.get("SMP", 0)) or None)
            print(n, f"{time.time() - t:.1f}s", flush=True)
