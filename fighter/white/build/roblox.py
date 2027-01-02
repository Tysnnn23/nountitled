"""Roblox version: light meshes, R15 skeleton, one baked cel texture per part.
  python roblox.py mesh <cache> <work>            decimate, cull what is never seen, weights, neutral pose
  python roblox.py bake <work> [group ...]        unwrap + texture of each part
  python roblox.py fbx  <work> <out dir>          FBX files
Units: sheet units while building, studs in the files (x STUD)."""
import sys, os, pickle, math, time, subprocess
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
from scipy.spatial import cKDTree
from scipy.ndimage import distance_transform_edt
from PIL import Image
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import body as B_
import look

STUD = 1.15
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))
MX = A(-1, 1, 1)
PARENT = dict(Root=None, HumanoidRootNode="Root", LowerTorso="HumanoidRootNode", UpperTorso="LowerTorso", Head="UpperTorso")
for s_ in ("Left", "Right"):
    PARENT.update({s_ + "UpperArm": "UpperTorso", s_ + "LowerArm": s_ + "UpperArm", s_ + "Hand": s_ + "LowerArm", s_ + "UpperLeg": "LowerTorso", s_ + "LowerLeg": s_ + "UpperLeg", s_ + "Foot": s_ + "LowerLeg"})
BONES = [b for b in PARENT if b not in ("Root", "HumanoidRootNode")]
IX = {b: i for i, b in enumerate(BONES)}
PELVIS, WAIST, NECK = A(0, -.02, 2.46), A(0, .01, 2.80), A(0, -.03, 3.90)

# triangles kept per object (ink shells are added on top)
TRIS = dict(head=2400, lipline=420, lids=620, brow=420, browline=160, teeth_upper=420, teeth_lower=420, tongue=160, eyes=360, ears=560, body=1100, arm_L=1150, arm_R=1150, leg_L=1000, leg_R=1000, jacket=2000, sleeve_L=560, sleeve_R=560,
            button=220, trousers=1900, fur_leg_L=900, fur_leg_R=900, fur_arm_L=560, fur_arm_R=560, sash=1400, hat=1100, band=180, sandal_L=150, sandal_R=150, outsole_L=110, outsole_R=110, strap_L=260, strap_R=260,
            hair_fringe=1300, hair_crown=3450, hair_back=1200, hair_scalp=200, vapor=300)
NO_INK = ("lipline", "lids", "browline", "eyes", "tongue", "teeth", "button", "hair_scalp", "outsole")
INK_W = .0150
INK_RATIO = dict(hair=.80, vapor=.60, head=.60, fur=.35)
GROUP_RES = dict(Head=2048, UpperTorso=1024, LowerTorso=1024, Chapeau=1024, Echarpe=512, Vapeur=512, UpperLeg=512, LowerLeg=512, Foot=512, UpperArm=512, LowerArm=512, Hand=512)
DENS = dict(head=2.3, eye=3.2, ears=1.3, hair=.62, vapor=.6, fur=.7, hat=.9, body=1.3)
EXPR = dict(Rire=look.EXPR["laugh"], Rage=look.EXPR["focus"], Surprise=look.EXPR["surprise"], RireYeuxFermes=look.EXPR["laugh_closed"], Malice=look.EXPR["smirk"])
FACE = ("head", "ears", "lip", "lids", "brow", "teeth", "tongue", "eyes")


# ------------------------------------------------------------------ rig: weights in the sculpted pose, then the neutral pose
def rot(a, b):
    a, b = norm(a), norm(b)
    v, c = np.cross(a, b), a @ b
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + K + K @ K / (1 + c)


def rotz(t):
    c, s = math.cos(t), math.sin(t)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def limb_side(sg):
    """(joint in the sculpt, rotation, joint in the neutral pose) per bone of one side."""
    m = A(sg, 1, 1)
    out, n = {}, "Left" if sg > 0 else "Right"
    SH, EL, WR = B_.SH * m, B_.EL * m, B_.WR * m
    a1, a2 = norm(A(.34, .05, -.94)) * m, norm(A(.20, -.10, -.97)) * m
    R1, R2 = rot(EL - SH, a1), rot(WR - EL, a2)
    e = SH + R1 @ (EL - SH)
    w = e + R2 @ (WR - EL)
    out[n + "UpperArm"], out[n + "LowerArm"], out[n + "Hand"] = (SH, R1, SH), (EL, R2, e), (WR, R2, w)
    H, K, N = B_.HIP * m, B_.KNEE * m, B_.ANK * m
    l1, l2 = norm(A(.19, .03, -.98)) * m, norm(A(.07, .09, -.99)) * m
    yaw = rotz(-sg * math.radians(13))
    R1, R2 = yaw @ rot(K - H, yaw.T @ l1), yaw @ rot(N - K, yaw.T @ l2)
    k = H + R1 @ (K - H)
    a = k + R2 @ (N - K)
    out[n + "UpperLeg"], out[n + "LowerLeg"], out[n + "Foot"] = (H, R1, H), (K, R2, k), (N, yaw, a)
    return out


POSE = dict(LowerTorso=(PELVIS, np.eye(3), PELVIS), UpperTorso=(WAIST, np.eye(3), WAIST), Head=(NECK, np.eye(3), NECK), **limb_side(1), **limb_side(-1))


def chain(P, J, names, w, W, rest):
    for i, n in enumerate(names):
        if i + 1 < len(names):
            ax = norm(norm(J[i + 1] - J[i]) + norm(J[i + 2] - J[i + 1]))
            k = ss(-w[i], w[i], (P - J[i + 1]) @ ax)
            W[:, IX[n]] += rest * (1 - k)
            rest = rest * k
        else:
            W[:, IX[n]] += rest
    return W


def weights(n, P):
    W = np.zeros((len(P), len(BONES)))
    if n.startswith(FACE + ("hair",)):
        W[:, IX["Head"]] = 1
    elif n in ("hat", "band") or n.startswith("vapor"):
        W[:, IX["UpperTorso"]] = 1
    elif n.startswith(("arm", "sleeve", "fur_arm")):
        sg = 1 if n.endswith("L") else -1
        s, m = "Left" if sg > 0 else "Right", A(sg, 1, 1)
        J = [B_.SH * m, B_.EL * m, B_.WR * m, B_.KN * m]
        k = ss(-.12, .12, (P - J[0]) @ norm(J[1] - J[0]))
        W[:, IX["UpperTorso"]] = 1 - k
        chain(P, J, [s + "UpperArm", s + "LowerArm", s + "Hand"], [.13, .07], W, k)
    elif n.startswith(("sandal", "outsole", "strap")):
        W[:, IX[("Left" if n.endswith("L") else "Right") + "Foot"]] = 1
    elif n.startswith(("leg", "trousers", "fur_leg")):
        for sg, s in ((1, "Left"), (-1, "Right")):
            m = A(sg, 1, 1)
            own = ss(-.05, .05, P[:, 0] * sg) if n == "trousers" else np.full(len(P), float(n.endswith("L") == (sg > 0)))
            J = [B_.HIP * m, B_.KNEE * m, B_.ANK * m, B_.ANK * m + B_.FD * m * .3 + A(0, 0, -.2)]
            k = ss(-.20, .20, (P - J[0]) @ norm(J[1] - J[0]))
            W[:, IX["LowerTorso"]] += own * (1 - k)
            if n.startswith("leg"):
                chain(P, J, [s + "UpperLeg", s + "LowerLeg", s + "Foot"], [.10, .08], W, own * k)
            else:
                W[:, IX[s + "UpperLeg"]] += own * k
    else:                                                                           # body, jacket, buttons, sash
        t = ss(2.60, 3.00, P[:, 2])
        W[:, IX["UpperTorso"]], W[:, IX["LowerTorso"]] = t, 1 - t
        if n in ("jacket", "body"):
            for sg, s in ((1, "Left"), (-1, "Right")):
                m = A(sg, 1, 1)
                k = .75 * ss(-.05, .16, (P - B_.SH * m) @ norm((B_.EL - B_.SH) * m)) * ss(3.10, 3.34, P[:, 2]) * (P[:, 0] * sg > .2)
                W *= (1 - k)[:, None]
                W[:, IX[s + "UpperArm"]] += k
        if n == "sash":
            k = .40 * ss(.05, .5, 2.62 - P[:, 2]) * ss(.34, .48, P[:, 0])
            W *= (1 - k)[:, None]
            W[:, IX["LeftUpperLeg"]] += k
    top = np.argsort(-W, 1)[:, :4]
    M = np.zeros_like(W)
    np.put_along_axis(M, top, np.take_along_axis(W, top, 1), 1)
    M[M < .02] = 0
    return M / M.sum(1, keepdims=True)


def settle(n, P):
    """cloth that was spread by the wide stance falls closer to the body."""
    P = P.copy()
    if n in ("jacket",):
        k = ss(3.20, 2.35, P[:, 2])
        P[:, 0] *= 1 - .27 * k * ss(.20, .60, np.abs(P[:, 0]))
    if n == "sash":
        c = A(.43, -.30, 0)
        k = ss(.40, .62, P[:, 0]) * ss(2.66, 2.50, P[:, 2])
        for a in (1,):
            R = rotz(math.radians(24))
            P = P * (1 - k[:, None]) + ((P - c) @ R.T + c) * k[:, None]
    return P


def pose(P, N, W):
    Q, M = np.zeros_like(P), np.zeros_like(N)
    for b, i in IX.items():
        j, R, t = POSE[b]
        w = W[:, i:i + 1]
        Q += w * ((P - j) @ R.T + t)
        M += w * (N @ R.T)
    return Q, norm(M)


# ------------------------------------------------------------------ light meshes
def decimate(V, F, uv, target):
    """F: list of tris/quads, uv per corner -> triangles."""
    me = bpy.data.meshes.new("t")
    me.from_pydata([tuple(v) for v in V], [], [tuple(int(i) for i in f) for f in F])
    me.uv_layers.new(name="UV").data.foreach_set("uv", np.asarray(uv, np.float32).ravel())
    o = bpy.data.objects.new("t", me)
    bpy.context.scene.collection.objects.link(o)
    o.modifiers.new("t", "TRIANGULATE").quad_method = "SHORTEST_DIAGONAL"
    nt = sum(len(f) - 2 for f in F)
    if target < nt:
        m = o.modifiers.new("d", "DECIMATE")
        m.ratio, m.use_collapse_triangulate = target / nt, True
    ev = o.evaluated_get(bpy.context.evaluated_depsgraph_get())
    q = ev.to_mesh()
    v = np.empty(len(q.vertices) * 3)
    q.vertices.foreach_get("co", v)
    f = np.empty(len(q.loops), np.int32)
    q.loops.foreach_get("vertex_index", f)
    u = np.empty(len(q.loops) * 2)
    q.uv_layers[0].data.foreach_get("uv", u)
    assert len(f) == 3 * len(q.polygons)
    ev.to_mesh_clear()
    bpy.data.objects.remove(o)
    bpy.data.meshes.remove(me)
    return v.reshape(-1, 3), f.reshape(-1, 3), u.reshape(-1, 3, 2)


def tri_normals(V, F):
    n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    return n


def smooth_normals(n, V, F):
    """shading normals of the full sculpt (drawn faces and hair are lit as simple volumes)."""
    N = vnormals(V, F)
    if n in ("head", "ears") or n.startswith("hair"):
        c, r, k = (A(0, -.06, 4.19), A(.27, .36, .34), .80) if n == "head" else (A(0, -.06, 4.19), A(.36, .36, .34), .6) if n == "ears" else (A(0, .02, 4.38), A(.5, .55, .55), .35)
        N = norm(N * (1 - k) + norm((V - c) / r ** 2) * k)
    return N


def compact(V, F, uv, keep):
    F, uv = F[keep], uv[keep]
    u, inv = np.unique(F.ravel(), return_inverse=True)
    return V[u], inv.reshape(-1, 3), uv


def compact_n(V, F, uv, keep):
    F, uv = F[keep], uv[keep]
    u, inv = np.unique(F.ravel(), return_inverse=True)
    return V[u], inv.reshape(F.shape), uv


def visible(V, F, tree, rays=44):
    """a triangle is kept if one ray of its hemisphere gets out."""
    C = V[F].mean(1)
    N = norm(tri_normals(V, F) + 1e-12)
    D = norm(np.random.RandomState(3).normal(size=(rays, 3)))
    ok = np.zeros(len(F), bool)
    for i in range(len(F)):
        c = Vector(C[i] + N[i] * .006)
        s = D @ N[i]
        for j in np.argsort(-s)[:rays // 2]:
            if s[j] > .05 and tree.ray_cast(c, Vector(D[j]), 6)[0] is None:
                ok[i] = True
                break
    return ok


def grow(F, ok, nv, rings):
    for _ in range(rings):
        v = np.zeros(nv, bool)
        v[F[ok].ravel()] = True
        ok = v[F].any(1)
    return ok


def parts_of(P, expr=None, only=None):
    """raw sculpt parts, with an expression applied."""
    out = {}
    for n, d in P.items():
        if only and not n.startswith(only):
            continue
        V = d["V"].copy()
        for k, w in (expr or {}).items():
            if k in d["keys"]:
                V = V + (d["keys"][k] - d["V"]) * w
        F, uv = d["F"], np.asarray(d["uv"]).reshape(-1, d["F"].shape[1], 2)
        if n == "head":
            c = V[F].mean(1)                                                         # skull under the hair, neck stump inside the collar
            k = ~(((c[:, 1] > -.10) & (c[:, 2] > 4.28)) | (c[:, 2] > 4.56) | ((c[:, 1] > .08) & (c[:, 2] > 4.05)) | (c[:, 2] < 3.80))
            V, F, uv = compact_n(V, F, uv, k)
        out[n] = (V, F, uv)
    return out


LITE = 1.0


def budget(n):
    return int((1 if n in ("button", "eyes", "lids") else LITE) * (TRIS["vapor"] if n.startswith("vapor") else TRIS[n]))


def light(raw, cull=True):
    """-> name: dict(V, F, uv, N, W) in the sculpted pose + posed arrays."""
    mid, posed = {}, {}
    for n, (V, F, uv) in raw.items():
        v, f, u = decimate(V, F, uv, budget(n) * 3)
        mid[n] = (v, f, u)
        posed[n] = pose(settle(n, v), v, weights(n, v))[0]
    if cull:
        vs, fs, k = [], [], 0
        for n in mid:
            if n.startswith("vapor"):
                continue
            vs.append(posed[n])
            fs.append(mid[n][1] + k)
            k += len(posed[n])
        tree = BVHTree.FromPolygons(np.concatenate(vs).tolist(), np.concatenate(fs).tolist())
    out = {}
    for n, (v, f, u) in mid.items():
        if cull and not n.startswith("vapor"):
            ok = visible(posed[n], f, tree)
            ok = grow(f, ok, len(v), 2 if n.startswith(("leg", "arm", "body", "trousers", "sleeve")) else 1)
            v, f, u = compact(v, f, u, ok)
        v, f, u = decimate(v, f, u, budget(n))
        V0, F0, _ = raw[n]
        N0 = smooth_normals(n, V0, F0)
        _, j = cKDTree(V0).query(v)
        N = N0[j]
        # thin shells: make sure the normal is on the right side
        g = np.zeros_like(v)
        fn = tri_normals(v, f)
        for c in range(3):
            np.add.at(g, f[:, c], fn)
        bad = (N * g).sum(1) < 0
        N[bad] = norm(g[bad])
        W = weights(n, v)
        q, qn = pose(settle(n, v), N, W)
        out[n] = dict(V=q, F=f, uv=u, N=qn, W=W, P0=v)
    return out


def ink_shell(n, d):
    """inside-out shell: the ink outline."""
    v, f, u = decimate(d["V"], d["F"], d["uv"], max(60, int(len(d["F"]) * next((r for k, r in INK_RATIO.items() if n.startswith(k)), .50))))
    _, j = cKDTree(d["V"]).query(v)
    g = np.zeros_like(v)
    fn = tri_normals(v, f)
    for c in range(3):
        np.add.at(g, f[:, c], fn)
    g = norm(g + 1e-9)
    w = INK_W * np.clip(.80 + .30 * noise(v, 5.0, 11) + .25 * np.clip(-g[:, 2], -.5, 1), .45, 1.15)
    if n.startswith(("vapor", "fur", "brow", "strap", "hair")):
        w *= .80 if n.startswith("hair") else .62
    return dict(V=v + g * w[:, None], F=f[:, ::-1], N=-g, W=d["W"][j])


def assemble(L, separate=True):
    """split everything into the R15 parts -> group: dict(V, N, W, F, src, suv, ink)"""
    G = {}

    def push(grp, d, F, suv, src, ink):
        g = G.setdefault(grp, dict(V=[], N=[], W=[], F=[], suv=[], src=[], ink=[], n=0))
        u, inv = np.unique(F.ravel(), return_inverse=True)
        g["V"].append(d["V"][u])
        g["N"].append(d["N"][u])
        g["W"].append(d["W"][u])
        g["F"].append(inv.reshape(-1, 3) + g["n"])
        g["suv"].append(suv)
        g["src"] += [src] * len(F)
        g["ink"] += [ink] * len(F)
        g["n"] += len(u)

    for n, d in L.items():
        _, mat, ink, _w = look.rule(n)
        for shell in (False, True):
            if shell and (not ink or n.startswith(NO_INK + (("fur",) if LITE < 1 else ()))):
                continue
            e = ink_shell(n, d) if shell else d
            W = e["W"][e["F"]].sum(1)
            own = W.argmax(1)
            if n in ("hat", "band") and separate:
                grp = np.full(len(own), "Chapeau", object)
            elif n.startswith("vapor"):
                if not separate:
                    continue
                grp = np.full(len(own), "Vapeur", object)
            else:
                grp = np.array(BONES, object)[own]
                if n == "sash" and separate:
                    c = e["V"][e["F"]].mean(1)
                    grp[(c[:, 2] < 2.60) | (c[:, 0] > .47)] = "Echarpe"
            for g in np.unique(grp):
                m = grp == g
                push(g, e, e["F"][m], np.zeros((m.sum(), 3, 2)) if shell else d["uv"][m], mat, ink if shell else look.M["ink"][0] if mat == "ink" else "")
    for g in G.values():
        for k in ("V", "N", "W", "F", "suv"):
            g[k] = np.concatenate(g[k])
        g["src"], g["ink"] = np.array(g["src"]), np.array(g["ink"])
        del g["n"]
    return G


def stage_mesh(cache, work, what):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    P = {}
    for g in ("head", "body", "cloth", "hair"):
        P.update(pickle.load(open(f"{cache}/{g}.pkl", "rb")))
    if what == "base":
        L = light(parts_of(P))
        pickle.dump(L, open(f"{work}/light.pkl", "wb"))
        G = assemble(L, True)
    elif what == "lite":
        global LITE
        LITE = .52
        G = {"Lite_" + k: v for k, v in assemble(light({k: v for k, v in parts_of(P).items() if not k.startswith("vapor")}), False).items()}
    else:
        # other faces: the same head and hair, another expression
        G = {"Head_" + what: assemble(light(parts_of(P, EXPR[what], FACE + ("hair",))), True)["Head"]}
    for k, g in G.items():
        pickle.dump(g, open(f"{work}/g_{k}.pkl", "wb"))
        print(f"{k:22s} {len(g['F']):6d} tris ({(g['ink'] != '').sum()} ink)  {len(g['V'])} v", flush=True)


# ------------------------------------------------------------------ unwrap + bake
INKS = sorted({r[2] for r in look.OBJ if r[2]} | {look.M["ink"][0]})
H2 = lambda h: np.array([int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)], np.float32)


def unwrap(g, res):
    """reuse the sculpt's own islands, equalise their density, give the face more room, pack."""
    vis = np.where(g["ink"] == "")[0]
    F = g["F"][vis]
    me = bpy.data.meshes.new("u")
    me.from_pydata([tuple(v) for v in g["V"]], [], [tuple(int(i) for i in f) for f in F])
    lay = me.uv_layers.new(name="UV")
    lay.data.foreach_set("uv", g["suv"][vis].astype(np.float32).ravel())
    o = bpy.data.objects.new("u", me)
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.context.scene.tool_settings.use_uv_select_sync = True
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    u = np.empty(len(me.loops) * 2, np.float32)
    lay = me.uv_layers[0]
    lay.data.foreach_get("uv", u)
    u = u.reshape(-1, 3, 2)
    for s in np.unique(g["src"][vis]):
        m = g["src"][vis] == s
        tex = look.M[s][0]
        u[m] *= .30 if tex.startswith("#") and s != "teeth" else DENS.get(tex, 1.5 if s == "teeth" else 1.0)
    lay.data.foreach_set("uv", u.ravel())
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin_method="FRACTION", margin=3.0 / res, shape_method="CONCAVE" if len(F) < 7000 else "AABB")
    bpy.ops.object.mode_set(mode="OBJECT")
    lay = me.uv_layers[0]
    u = np.empty(len(me.loops) * 2, np.float32)
    lay.data.foreach_get("uv", u)
    bpy.data.objects.remove(o)
    u = u.reshape(-1, 3, 2)
    lo, hi = u.reshape(-1, 2).min(0), u.reshape(-1, 2).max(0)
    pad = 12 / res                                                                  # bottom strip: flat ink colours
    u = (u - lo) / (hi - lo).max() * (1 - pad - 4 / res) + [2 / res, pad + 1 / res]
    uv = np.zeros((len(g["F"]), 3, 2))
    uv[vis] = u
    for i, c in enumerate(INKS):
        uv[g["ink"] == c] = [(i * 12 + 6) / res, 5 / res]
    return uv


def raster(uv, res):
    """texel -> triangle index and barycentric weights (row 0 is v = 0)."""
    p = uv * res - .5
    lo, hi = np.floor(p.min(1)).astype(int), np.ceil(p.max(1)).astype(int)
    sz = (hi - lo).max(1) + 1
    tri = np.full(res * res, -1, np.int32)
    bar = np.zeros((res * res, 3), np.float32)
    prev = 0
    for k in (3, 6, 10, 16, 24, 40, 64, 128, 256, 512, 1024, 2048):
        sel = np.where((sz <= k) & (sz > prev))[0]
        prev = k
        gy, gx = np.mgrid[:k, :k]
        g = np.stack([gx.ravel(), gy.ravel()], 1)
        stp = max(1, int(2e6 // (k * k)))
        for a in range(0, len(sel), stp):
            s = sel[a:a + stp]
            q = lo[s][:, None] + g[None]
            A_, B, C = p[s, 0][:, None], p[s, 1][:, None], p[s, 2][:, None]
            cr = lambda x, y: x[..., 0] * y[..., 1] - x[..., 1] * y[..., 0]
            ar = cr(B - A_, C - A_)
            ar = np.where(np.abs(ar) < 1e-7, np.nan, ar)
            w1, w2 = cr(q - A_, C - A_) / ar, cr(B - A_, q - A_) / ar
            w0 = 1 - w1 - w2
            with np.errstate(invalid="ignore"):
                m = (w0 > -.01) & (w1 > -.01) & (w2 > -.01) & (q >= 0).all(-1) & (q < res).all(-1)
            i, j = np.where(m)
            ix = q[i, j, 1] * res + q[i, j, 0]
            tri[ix] = s[i]
            bar[ix] = np.stack([w0[i, j], w1[i, j], w2[i, j]], 1)
    return tri, bar


def sample(im, uv):
    """bilinear; row 0 of the file is v = 1."""
    h, w = im.shape[:2]
    x, y = np.clip(uv[:, 0] * w - .5, 0, w - 1.001), np.clip((1 - uv[:, 1]) * h - .5, 0, h - 1.001)
    i, j = x.astype(int), y.astype(int)
    a, b = (x - i)[:, None], (y - j)[:, None]
    f = lambda r, c: im[r, c].astype(np.float32)
    return ((f(j, i) * (1 - a) + f(j, np.minimum(i + 1, w - 1)) * a) * (1 - b) + (f(np.minimum(j + 1, h - 1), i) * (1 - a) + f(np.minimum(j + 1, h - 1), np.minimum(i + 1, w - 1)) * a) * b) / 255


def bake(work, tex, name):
    g = pickle.load(open(f"{work}/g_{name}.pkl", "rb"))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    base = name.replace("Lite_", "").split("_")[0].replace("Left", "").replace("Right", "")
    res = GROUP_RES[base] // (2 if name.startswith("Lite_") else 1)
    uv = unwrap(g, res)
    F = g["F"]
    f2 = 2 if res <= 1024 else 1
    R = res * f2
    vis = g["ink"] == ""
    tri, bar = raster(np.where(vis[:, None, None], uv, -9), R)
    hit = np.where(tri >= 0)[0]
    t, w = tri[hit], bar[hit][:, :, None]
    at = lambda X: (X[t] * w).sum(1)
    P, N, suv = at(g["V"][F].astype(np.float32)), norm(at(g["N"][F].astype(np.float32))), at(g["suv"].astype(np.float32))
    rgb, bias, lit_ = np.zeros((len(hit), 3), np.float32), np.full(len(hit), .5, np.float32), np.zeros(len(hit), np.float32)
    shade, off, cast = np.ones((len(hit), 3), np.float32), np.zeros(len(hit), np.float32), np.zeros(len(hit), np.int8)
    for s in np.unique(g["src"][vis]):
        m = g["src"][t] == s
        src, sh, _dp, o_, _gl = look.M[s]
        if src.startswith("#"):
            rgb[m] = H2(src)
        else:
            im = np.asarray(Image.open(f"{tex}/{src}.png").convert("RGBA"))
            c = sample(im, suv[m])
            rgb[m], bias[m] = c[:, :3], c[:, 3]
        if sh:
            shade[m], off[m] = H2(sh), o_
        else:
            off[m] = 9
        cast[m] = 1 if s == "skin_head" else 2 if s == "skin_body" else 3 if s == "trousers" else 4 if s.startswith("skin_leg") else 5 if s.startswith("skin_arm") else 0
    # painted light: a soft dome from above, cut into two hard tones, so the model reads from every side
    lum = .62 + .74 * N[:, 2] - .05 * N[:, 0] * np.sign(-N[:, 1] + .2) - .05 * np.maximum(N[:, 1], 0)
    lum += (bias - .5) * 1.5 + np.minimum(off, .2)
    # cast shadows that never change whatever the pose: hair on the face, chin and jacket on the chest, sash on the shorts, fur on the limbs
    OCC = {1: ("hair_fringe", "hair_crown"), 2: ("head", "jacket", "button"), 3: ("sash", "jacket"), 4: ("fur_leg",), 5: ("fur_arm",)}
    L = pickle.load(open(f"{work}/light.pkl", "rb")) if cast.any() else {}
    for z, occ in OCC.items():
        c = np.where((cast == z) & (lum > .28) & (off < 5))[0]
        if not len(c):
            continue
        vs, fs, k = [], [], 0
        for n, d in L.items():
            if n.startswith(occ):
                vs.append(d["V"])
                fs.append(d["F"] + k)
                k += len(d["V"])
        tree = BVHTree.FromPolygons(np.concatenate(vs).tolist(), np.concatenate(fs).tolist())
        y = np.where(N[c, 1] < .25, -.46, .46)
        D = norm(np.stack([np.full(len(c), -.20), y, np.full(len(c), .86)], 1))
        O = P[c] + N[c] * .006
        q = 2 if f2 == 2 else 1                                                     # one ray per final texel is enough
        block = np.array([tree.ray_cast(Vector(a), Vector(b), .20 if z == 1 else .60)[0] is not None for a, b in zip(O[::q].tolist(), D[::q].tolist())])
        lum[c] -= np.repeat(block, q)[:len(c)] * .9
    k = ss(.285, .315, lum)[:, None]
    col = rgb * (shade * (1 - k) + k)
    im = np.zeros((R * R, 3), np.float32)
    im[hit] = col
    mask = (tri >= 0).reshape(R, R)
    im = im.reshape(R, R, 3)
    ix = distance_transform_edt(~mask, return_distances=False, return_indices=True)
    im = im[ix[0], ix[1]]
    if f2 == 2:
        im = im.reshape(res, 2, res, 2, 3).mean((1, 3))
    for i, c_ in enumerate(INKS):
        im[:11, i * 12:i * 12 + 12] = H2(c_)
    Image.fromarray((np.clip(im[::-1], 0, 1) * 255 + .5).astype(np.uint8)).save(f"{work}/{name}.png", optimize=True)
    g["uv"] = uv
    pickle.dump(g, open(f"{work}/b_{name}.pkl", "wb"))
    print(f"baked {name} {res}  fill {mask.mean():.0%}", flush=True)


# ------------------------------------------------------------------ files
def new_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.unit_settings.system = "NONE"
    return s


def armature(names=None):
    """R15 joints, all axis-aligned: stock Roblox animations play as they are."""
    ar = bpy.data.armatures.new("Armature")
    o = bpy.data.objects.new("Armature", ar)
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode="EDIT")
    for b, p in PARENT.items():
        e = ar.edit_bones.new(b)
        h = (A(0, 0, 0) if b not in POSE else (POSE[b][2] - PELVIS) * STUD)
        e.head, e.tail, e.roll = h, h + A(0, 0, .25), 0
        if p:
            e.parent = ar.edit_bones[p]
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def mesh_object(name, g, png, arm, rigid=None):
    me = bpy.data.meshes.new(name)
    V = (g["V"] - PELVIS) * STUD
    me.from_pydata([tuple(v) for v in V], [], [tuple(int(i) for i in f) for f in g["F"]])
    me.uv_layers.new(name="UVMap").data.foreach_set("uv", g["uv"].astype(np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.ones(len(g["F"]), bool))
    me.normals_split_custom_set_from_vertices([tuple(v) for v in g["N"]])
    m = bpy.data.materials.new(name.replace("_Geo", "") + "_Mat")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Roughness"].default_value, b.inputs["Metallic"].default_value, b.inputs["Specular IOR Level"].default_value = .9, 0, .1
    t = m.node_tree.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(os.path.abspath(png), check_existing=True)
    m.node_tree.links.new(t.outputs[0], b.inputs["Base Color"])
    m.use_backface_culling = True
    me.materials.append(m)
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    if arm:
        o.parent = arm
        o.modifiers.new("Armature", "ARMATURE").object = arm
        W = g["W"]
        for bn, i in IX.items():
            w = np.round(W[:, i], 3)
            if w.max() > 0:
                vg = o.vertex_groups.new(name=bn)
                for val in np.unique(w[w > 0]):
                    vg.add(np.where(w == val)[0].tolist(), float(val), "REPLACE")
    return o


def fbx(path, rig=True):
    bpy.ops.export_scene.fbx(filepath=os.path.abspath(path), use_selection=False, object_types={"ARMATURE", "MESH"} if rig else {"MESH"}, global_scale=1.0, apply_scale_options="FBX_SCALE_UNITS", apply_unit_scale=True, axis_forward="-Z", axis_up="Y",
                             mesh_smooth_type="OFF", use_mesh_modifiers=True, use_tspace=False, add_leaf_bones=False, primary_bone_axis="Y", secondary_bone_axis="X", bake_anim=False, path_mode="COPY", embed_textures=True, use_custom_props=True)
    print(os.path.basename(path), f"{os.path.getsize(path) / 1e6:.1f} MB", flush=True)


def load(work, n):
    return pickle.load(open(f"{work}/b_{n}.pkl", "rb"))


def character(work, strict=False):
    arm = armature()
    for b in BONES:
        k = "Lite_" + b if strict else b
        mesh_object(b + "_Geo", load(work, k), f"{work}/{k}.png", arm)
    if not strict:
        for x in ("Chapeau", "Echarpe", "Vapeur"):
            mesh_object(x, load(work, x), f"{work}/{x}.png", arm)
    return arm


def installer(work, out):
    """fills the Studio script with the measured offsets (Roblox axes: X left of the character, Y up, Z front -> studs)."""
    rb = lambda p: A(p[0], p[2], -p[1])
    box = lambda n: (lambda V: (V.min(0), V.max(0)))((load(work, n)["V"] - PELVIS) * STUD)
    mid = lambda n: sum(box(n)) / 2
    v3 = lambda p: "Vector3.new({:.3f}, {:.3f}, {:.3f})".format(*(rb(p) + 0.0))
    rel = {n: mid(n) - mid(h) for n, h in [("Chapeau", "UpperTorso"), ("Echarpe", "LowerTorso"), ("Vapeur", "UpperTorso")] + [("Head_" + e, "Head") for e in EXPR]}
    at = lambda p: (A(*p) - PELVIS) * STUD
    hand = lambda s: POSE[s + "Hand"][2] + A(0, -.02, -.20)
    T = [("Head", "FaceCenterAttachment", at((0, -.10, 4.19))), ("Head", "FaceFrontAttachment", at((0, -.44, 4.17))), ("Head", "HatAttachment", at((0, -.05, 4.80))), ("Head", "HairAttachment", at((0, -.05, 4.72))),
         ("UpperTorso", "NeckAttachment", at(NECK)), ("UpperTorso", "LeftCollarAttachment", at((.24, 0, 3.78))), ("UpperTorso", "RightCollarAttachment", at((-.24, 0, 3.78))), ("UpperTorso", "BodyBackAttachment", at((0, .28, 3.38))), ("UpperTorso", "BodyFrontAttachment", at((0, -.34, 3.38))),
         ("LowerTorso", "RootAttachment", at(PELVIS)), ("LowerTorso", "WaistCenterAttachment", at((0, -.05, 2.66))), ("LowerTorso", "WaistFrontAttachment", at((0, -.40, 2.66))), ("LowerTorso", "WaistBackAttachment", at((0, .28, 2.66)))]
    for s in ("Left", "Right"):
        T += [(s + "UpperArm", s + "ShoulderAttachment", at(POSE[s + "UpperArm"][2] + A(0, 0, .10))), (s + "Hand", s + "GripAttachment", at(hand(s)), (-90, 0, 0)), (s + "Foot", s + "FootAttachment", at(POSE[s + "Foot"][2] + A(0, 0, -.30)))]
    att = ",\n\t".join('{{"{}", "{}", {}{}}}'.format(t[0], t[1], v3(t[2] - mid(t[0])), ", Vector3.new(%d, %d, %d)" % t[3] if len(t) > 3 else "") for t in T)
    lua = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "roblox_install.lua"), encoding="utf8").read()
    lua = lua.replace("{--@REL@--}", "{" + ", ".join(f"{k} = {v3(v)}" for k, v in rel.items()) + "}").replace("{--@ATT@--}", "{\n\t" + att + "\n}")
    open(f"{out}/Installer.lua", "w", encoding="utf8").write(lua)


def pool(args, n=4):
    todo, run, bad = list(args), [], 0
    env = dict(os.environ, OMP_NUM_THREADS="1", OPENBLAS_NUM_THREADS="1")
    while todo or run:
        while todo and len(run) < n:
            run.append(subprocess.Popen([sys.executable, os.path.abspath(__file__)] + todo.pop(0), env=env))
        time.sleep(.2)
        for p in [p for p in run if p.poll() is not None]:
            bad |= p.returncode != 0
            run.remove(p)
    return bad


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "mesh":
        cache, work = sys.argv[2:4]
        os.makedirs(work, exist_ok=True)
        if len(sys.argv) > 4:
            stage_mesh(cache, work, sys.argv[4])
        else:
            sys.exit(pool([["mesh", cache, work, w] for w in ["base", "lite"] + list(EXPR)]))
    elif cmd == "bake":
        work, tex = sys.argv[2:4]
        names = sys.argv[4:] or sorted((f[2:-4] for f in os.listdir(work) if f.startswith("g_")), key=lambda n: -os.path.getsize(f"{work}/g_{n}.pkl"))
        if len(names) == 1:
            bake(work, tex, names[0])
        else:
            sys.exit(pool([["bake", work, tex, n] for n in names]))
    elif cmd == "fbx":
        work, out = sys.argv[2:4]
        os.makedirs(out, exist_ok=True)
        for strict, name in ((False, "Perso_R15"), (True, "Perso_R15_leger")):
            new_scene()
            character(work, strict)
            fbx(f"{out}/{name}.fbx")
            if not strict:
                bpy.ops.file.pack_all()
                bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(f"{out}/{name}.blend"), compress=True)
        if not os.path.exists(f"{work}/b_Head_Rire.pkl"):
            sys.exit()
        new_scene()
        for x in EXPR:
            mesh_object("Head_" + x, load(work, "Head_" + x), f"{work}/Head_{x}.png", None)
        fbx(f"{out}/Perso_Expressions.fbx", rig=False)
        installer(work, out)
