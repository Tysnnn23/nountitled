"""bpy helpers: mesh creation, subdivision, UVs, projection sculpting."""
import bpy, numpy as np
from sdf import project

S = 0.35  # sheet units -> metres (about 1.85 m to the hair tips)


def new_mesh(name, V, F, uv=None, smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(map(float, v)) for v in V], [], [tuple(int(i) for i in f) for f in F])
    if uv is not None:
        l = me.uv_layers.new(name="UVMap")
        l.data.foreach_set("uv", np.asarray(uv, np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.full(len(me.polygons), smooth))
    me.update()
    return me


def arrays(me):
    V = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", V)
    F = [tuple(p.vertices) for p in me.polygons]
    uv = None
    if me.uv_layers:
        uv = np.empty(len(me.loops) * 2, np.float32)
        me.uv_layers[0].data.foreach_get("uv", uv)
        uv = uv.reshape(-1, 2)
    return V.reshape(-1, 3).astype(float), F, uv


def with_obj(me, fn):
    ob = bpy.data.objects.new("tmp", me)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    try:
        return fn(ob)
    finally:
        bpy.data.objects.remove(ob)


def subdivide(V, F, uv=None, levels=1, simple=False):
    me = new_mesh("tmp", V, F, uv)

    def go(ob):
        m = ob.modifiers.new("s", "SUBSURF")
        m.levels = levels
        m.subdivision_type = "SIMPLE" if simple else "CATMULL_CLARK"
        m.uv_smooth = "NONE"
        dg = bpy.context.evaluated_depsgraph_get()
        r = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
        out = arrays(r)
        bpy.data.meshes.remove(r)
        return out

    out = with_obj(me, go)
    bpy.data.meshes.remove(me)
    return out


def smart_uv(V, F, angle=66, margin=0.006):
    me = new_mesh("tmp", V, F, np.zeros((sum(map(len, F)), 2)))

    def go(ob):
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=np.radians(angle), island_margin=margin)
        bpy.ops.object.mode_set(mode="OBJECT")
        return arrays(ob.data)[2]

    uv = with_obj(me, go)
    bpy.data.meshes.remove(me)
    return uv


def adjacency(F, n):
    import scipy.sparse as sp
    a = np.concatenate([np.r_[f] for f in F])
    b = np.concatenate([np.roll(np.r_[f], -1) for f in F])
    M = sp.coo_matrix((np.ones(len(a) * 2), (np.r_[a, b], np.r_[b, a])), shape=(n, n)).tocsr()
    M.data[:] = 1
    return sp.diags(1 / np.maximum(np.asarray(M.sum(1)).ravel(), 1)) @ M


def relax(f, V, F, it=4, w=0.5, fixed=None):
    """Tangential smoothing followed by re-projection: evens the quads, keeps the form."""
    M = adjacency(F, len(V))
    n = f.grad(V)
    for _ in range(it):
        D = M @ V - V
        D -= n * (D * n).sum(1, keepdims=True)
        if fixed is not None:
            D[fixed] = 0
        V = V + D * w
        V = project(f, V, 1)
    return project(f, V, 3)


def sculpt(f, V, F, levels, uv_level=1, uv=None, relax_it=3, first=12, angle=66):
    """Cage -> projected subdivision surface on field f. All-quad result."""
    V = project(f, np.asarray(V, float), first)
    for l in range(levels):
        if l == uv_level and uv is None:
            uv = smart_uv(V, F, angle)
        V, F, uv = subdivide(V, F, uv)
        V = project(f, V, 6)
        if l < 3:
            V = relax(f, V, F, relax_it)
    return V, F, uv


def grid_faces(nu, nv, wrap=False, off=0):
    """verts index = j*nu + i ; i around, j along."""
    F = []
    for j in range(nv - 1):
        for i in range(nu if wrap else nu - 1):
            a, b = i, (i + 1) % nu
            F.append((off + j * nu + a, off + j * nu + b, off + (j + 1) * nu + b, off + (j + 1) * nu + a))
    return F


def grid_uv(nu, nv, wrap=False, box=(0, 0, 1, 1)):
    x0, y0, x1, y1 = box
    m = nu if wrap else nu - 1
    uv = []
    for j in range(nv - 1):
        for i in range(m):
            for a, b in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)):
                uv.append((x0 + (x1 - x0) * a / m, y0 + (y1 - y0) * b / (nv - 1)))
    return np.array(uv)


def merge(parts):
    """[(V,F,uv), ...] -> one."""
    Vs, Fs, us, o = [], [], [], 0
    for V, F, uv in parts:
        Vs.append(np.asarray(V, float))
        Fs += [tuple(i + o for i in f) for f in F]
        us.append(np.zeros((sum(map(len, F)), 2)) if uv is None else np.asarray(uv))
        o += len(V)
    return np.concatenate(Vs), Fs, np.concatenate(us)


def orient(V, F, uv, open_too=False):
    """flip every closed shell whose signed volume is negative, so all normals face out."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    F = np.asarray(F, int); n = len(V)
    a = F.ravel(); b = np.roll(F, -1, 1).ravel()
    _, lab = connected_components(coo_matrix((np.ones(len(a)), (a, b)), shape=(n, n)), directed=False)
    fl = lab[F[:, 0]]
    cen = np.zeros((lab.max() + 1, 3)); np.add.at(cen, lab, V); cen /= np.bincount(lab)[:, None]
    P = V[F] - cen[fl][:, None]
    vol = np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 1], P[:, 2])) + np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 2], P[:, 3]))
    tot = np.bincount(fl, vol, minlength=lab.max() + 1)
    k = np.sort(np.stack([a, b], 1), 1); _, inv, cnt = np.unique(k[:, 0] * n + k[:, 1], return_inverse=True, return_counts=True)
    opened = np.zeros(lab.max() + 1, bool); opened[fl[np.repeat(np.arange(len(F)), 4)[cnt[inv] != 2]]] = True
    if open_too: opened[:] = False
    bad = ((tot < 0) & ~opened)[fl]
    uv = np.asarray(uv).reshape(-1, 4, 2).copy(); F = F.copy()
    F[bad] = F[bad][:, ::-1]; uv[bad] = uv[bad][:, ::-1]
    return F, uv.reshape(-1, 2), int(((tot < 0) & ~opened).sum()), int(opened.sum())


def mirror(V, F, uv):
    """Mirror in x, keeping outward winding."""
    V = V.copy()
    V[:, 0] *= -1
    nF, nu, k = [], [], 0
    for f in F:
        n = len(f)
        nF.append(tuple(f[::-1]))
        nu.append(uv[k:k + n][::-1])
        k += n
    return V, nF, np.concatenate(nu)


def make_object(name, V, F, uv, mat, coll):
    me = new_mesh(name, V * S, F, uv)
    ob = bpy.data.objects.new(name, me)
    if mat:
        me.materials.append(mat)
    coll.objects.link(ob)
    return ob
