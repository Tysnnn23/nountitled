"""Mesh pipeline: signed-distance sculpt -> marching cubes -> QuadriFlow quads -> subdivide + reproject.

Units: 1 unit = 100 px of one reference panel scaled to 1254 px. Ground z = 0, front = -Y, character's left = +X.
"""
import bpy, os, numpy as np
from sdf import *
from sdf import A, norm, project

S = 0.175                                   # units -> metres (about 2.1 m to the hair tips)
CACHE = os.environ.get("FIG_CACHE", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache"))


def sparse_grid(f, lo, hi, h, band=3.0):
    """field on a regular grid; exact only near the surface (coarse pass decides where)."""
    lo, hi = np.array(lo, float), np.array(hi, float)
    n = np.ceil((hi - lo) / h).astype(int) + 1
    c = 4
    nc = (n - 1) // c + 2
    ax = [lo[i] + np.arange(nc[i]) * h * c for i in range(3)]
    C = f(np.stack(np.meshgrid(*ax, indexing="ij"), -1).reshape(-1, 3)).reshape(nc)
    from scipy.ndimage import zoom, map_coordinates
    g = np.meshgrid(*[np.arange(k) / c for k in n], indexing="ij")
    D = map_coordinates(C, [q.ravel() for q in g], order=1).reshape(n)
    near = np.abs(D) < h * c * 1.3 + band * h
    idx = np.argwhere(near)
    P = lo + idx * h
    out = np.empty(len(P))
    for k in range(0, len(P), 400000):
        out[k:k + 400000] = f(P[k:k + 400000])
    D[near] = out
    return D, lo


def march(f, lo, hi, h):
    from skimage.measure import marching_cubes
    D, lo = sparse_grid(f, lo, hi, h)
    V, F, _, _ = marching_cubes(D, 0.0, spacing=(h,) * 3)
    V = V + lo
    return V, F[:, ::-1]


def new_mesh(name, V, F, uv=None, smooth=True):
    V = np.asarray(V, np.float32); me = bpy.data.meshes.new(name)
    if isinstance(F, np.ndarray):
        nf, k = F.shape; me.vertices.add(len(V)); me.vertices.foreach_set("co", V.ravel())
        me.loops.add(nf * k); me.loops.foreach_set("vertex_index", F.astype(np.int32).ravel())
        me.polygons.add(nf); me.polygons.foreach_set("loop_start", np.arange(0, nf * k, k, dtype=np.int32))
    else:
        me.from_pydata(V.tolist(), [], [tuple(int(i) for i in q) for q in F])
    if uv is not None:
        l = me.uv_layers.new(name="UVMap"); l.data.foreach_set("uv", np.asarray(uv, np.float32).ravel())
    me.update(calc_edges=True)
    me.polygons.foreach_set("use_smooth", np.full(len(me.polygons), smooth)); me.update()
    return me


def arrays(me):
    V = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", V)
    li = np.empty(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", li)
    lt = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("loop_total", lt)
    assert (lt == 4).all(), np.bincount(lt)
    uv = None
    if me.uv_layers:
        uv = np.empty(len(me.loops) * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2)
    return V.reshape(-1, 3).astype(float), li.reshape(-1, 4), uv


def _tmp(V, F, uv=None):
    me = new_mesh("tmp", V, F, uv); ob = bpy.data.objects.new("tmp", me)
    bpy.context.scene.collection.objects.link(ob)
    for o in bpy.context.selected_objects: o.select_set(False)
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    return ob


def _done(ob):
    me = ob.data; bpy.data.objects.remove(ob); bpy.data.meshes.remove(me)


def clean_tris(V, F, tol=1e-4):
    """weld marching-cubes slivers, keep the largest shell, drop anything non-manifold."""
    import bmesh
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    for t in (tol * 4, tol * 12, tol * 30):           # Blender rejects edges shorter than 1e-4
        me = new_mesh("c", V, F); bm = bmesh.new(); bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=t); bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=t)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bad = sum(len(e.link_faces) != 2 for e in bm.edges); bm.verts.index_update()
        W = np.array([v.co[:] for v in bm.verts]); G = np.array([[v.index for v in f.verts] for f in bm.faces]); bm.free(); bpy.data.meshes.remove(me)
        if not bad: break
    n, lab = connected_components(coo_matrix((np.ones(len(G)), (G[:, 0], G[:, 1])), shape=(len(W),) * 2) + coo_matrix((np.ones(len(G)), (G[:, 1], G[:, 2])), shape=(len(W),) * 2), directed=False)
    if n > 1:
        k = np.bincount(lab[G[:, 0]]).argmax(); G = G[lab[G[:, 0]] == k]; u = np.unique(G); rm = np.full(len(W), -1); rm[u] = np.arange(len(u)); W, G = W[u], rm[G]
    return W, G


def quadriflow(V, F, faces, seed=0):
    V, F = clean_tris(V, F)
    ob = _tmp(V, F)
    r = bpy.ops.object.quadriflow_remesh(use_mesh_symmetry=False, use_preserve_sharp=False, use_preserve_boundary=False, smooth_normals=False, mode="FACES", target_faces=faces, seed=seed)
    assert "FINISHED" in r, r
    lt = np.empty(len(ob.data.polygons), np.int32); ob.data.polygons.foreach_get("loop_total", lt)
    if (lt != 4).any():
        m = ob.modifiers.new("s", "SUBSURF"); m.levels = 1; m.subdivision_type = "SIMPLE"
        dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg)); out = arrays(me)[:2]; bpy.data.meshes.remove(me)
    else: out = arrays(ob.data)[:2]
    _done(ob)
    return out


def subdivide(V, F, uv=None, levels=1):
    ob = _tmp(V, F, uv); m = ob.modifiers.new("s", "SUBSURF"); m.levels = levels; m.uv_smooth = "NONE"; m.boundary_smooth = "ALL"
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg)); out = arrays(me)
    bpy.data.meshes.remove(me); _done(ob)
    return out


def smart_uv(V, F, angle=62, margin=0.004):
    ob = _tmp(V, F, np.zeros((len(F) * 4, 2)))
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=np.radians(angle), island_margin=margin, area_weight=.4)
    bpy.ops.object.mode_set(mode="OBJECT")
    uv = arrays(ob.data)[2]; _done(ob)
    return uv


def adjacency(F, n):
    import scipy.sparse as sp
    a = F.ravel(); b = np.roll(F, -1, 1).ravel()
    M = sp.coo_matrix((np.ones(len(a) * 2), (np.r_[a, b], np.r_[b, a])), shape=(n, n)).tocsr(); M.data[:] = 1
    return sp.diags(1 / np.maximum(np.asarray(M.sum(1)).ravel(), 1)) @ M


def relax(f, V, F, it=4, w=0.5, fixed=None):
    M = adjacency(F, len(V)); n = f.grad(V)
    for _ in range(it):
        D = M @ V - V; D -= n * (D * n).sum(1, keepdims=True)
        if fixed is not None: D[fixed] = 0
        V = project(f, V + D * w, 1)
    return project(f, V, 3)


def sculpt(f, lo, hi, h, faces, levels=1, uv=True, mirror=False, angle=62, base=None, seed=0):
    """field -> clean quads on the surface. base: optional smoother field used for the remesh.
    mirror: remesh the +x half only and mirror it, so the topology is exactly symmetric."""
    g = base or f
    if mirror:
        class H:                                                  # half field closed by the x = 0 plane
            def __call__(s, P): return np.maximum(g(P), -P[:, 0])
        V, F = march(g, lo, hi, h)
        V, F = half_quads(g, V, F, faces, seed)
    else:
        for k in (1, .93, 1.08, .86, 1.17):                                       # a slightly different grid when a sliver upsets the remesher
            try: V, F = march(g, lo, hi, h * k); V, F = quadriflow(V, F, faces, seed); break
            except AssertionError:
                if k == 1.17: raise
    fx = np.abs(V[:, 0]) < 1e-6 if mirror else None
    def pin(V):
        if mirror: V = V.copy(); V[fxx, 0] = 0
        return V
    fxx = fx
    V = pin(project(f, V, 10)); V = pin(relax(f, V, F, 4, fixed=fx))
    u = smart_uv(V, F, angle) if uv else None
    for l in range(levels):
        V, F, u = subdivide(V, F, u); fxx = np.abs(V[:, 0]) < 1e-5 if mirror else None
        V = pin(project(f, V, 6)); V = pin(relax(f, V, F, 2, fixed=fxx))
    return V, F, u


def half_quads(g, V, F, faces, seed=0):
    """cut at x = 0, remesh the half with its boundary kept, weld the mirrored copy."""
    import bmesh
    me = new_mesh("h", V, F); bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-5, plane_co=(0, 0, 0), plane_no=(-1, 0, 0), clear_outer=True)
    bmesh.ops.triangulate(bm, faces=bm.faces[:]); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-4)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS"); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new("h", me); bpy.context.scene.collection.objects.link(ob)
    for o in bpy.context.selected_objects: o.select_set(False)
    bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    r = bpy.ops.object.quadriflow_remesh(use_mesh_symmetry=False, use_preserve_sharp=False, use_preserve_boundary=True, smooth_normals=False, mode="FACES", target_faces=faces // 2, seed=seed)
    assert "FINISHED" in r, r
    V, F, _ = arrays(ob.data); _done(ob)
    # boundary verts -> x = 0
    a = F.ravel(); b = np.roll(F, -1, 1).ravel(); k = np.sort(np.stack([a, b], 1), 1); u, c = np.unique(k, axis=0, return_counts=True)
    bd = np.unique(u[c == 1]); V[bd, 0] = 0; V[:, 0] = np.maximum(V[:, 0], 0)
    n = len(V); mp = np.arange(n) + n; mp[bd] = bd
    W = V * [-1, 1, 1]; V2 = np.concatenate([V, W]); F2 = np.concatenate([F, mp[F][:, ::-1]])
    use = np.unique(F2); rm = np.full(len(V2), -1); rm[use] = np.arange(len(use))
    return V2[use], rm[F2]


def grid_faces(nu, nv, wrap=False):
    """verts index = j*nu + i"""
    i, j = np.meshgrid(np.arange(nu if wrap else nu - 1), np.arange(nv - 1)); i, j = i.ravel(), j.ravel(); b = (i + 1) % nu
    return np.stack([j * nu + i, j * nu + b, (j + 1) * nu + b, (j + 1) * nu + i], 1)


def grid_uv(nu, nv, wrap=False, box=(0, 0, 1, 1)):
    x0, y0, x1, y1 = box; m = nu if wrap else nu - 1
    i, j = np.meshgrid(np.arange(m), np.arange(nv - 1)); i, j = i.ravel(), j.ravel()
    U = np.stack([np.stack([x0 + (x1 - x0) * (i + a) / m, y0 + (y1 - y0) * (j + b) / (nv - 1)], 1) for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))], 1)
    return U.reshape(-1, 2)


def merge(parts):
    Vs, Fs, us, o = [], [], [], 0
    for V, F, uv in parts:
        Vs.append(np.asarray(V, float)); Fs.append(np.asarray(F, int) + o); us.append(np.zeros((len(F) * 4, 2)) if uv is None else uv); o += len(V)
    return np.concatenate(Vs), np.concatenate(Fs), np.concatenate(us)


def vnormals(V, F):
    n = np.cross(V[F[:, 2]] - V[F[:, 0]], V[F[:, 3]] - V[F[:, 1]]); N = np.zeros_like(V)
    for k in range(4): np.add.at(N, F[:, k], n)
    return norm(N)


def mirror_mesh(V, F, uv):
    return V * [-1, 1, 1], F[:, ::-1], uv.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)


def tube(C, r, nu=12, up=(0, 0, 1), caps=True, sq=None):
    """quad tube along polyline C with radius r (scalar / per point / (n,2) ellipse)."""
    C = np.asarray(C, float); n = len(C); r = np.asarray(r, float)
    if r.ndim < 2: r = np.stack([np.broadcast_to(r, (n,))] * 2, 1)
    T, N, B = transport(C, up); a = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    V = (C[:, None] + N[:, None] * (np.cos(a)[None, :, None] * r[:, :1, None]) + B[:, None] * (np.sin(a)[None, :, None] * r[:, 1:, None])).reshape(-1, 3)
    return V, grid_faces(nu, n, True), grid_uv(nu, n, True)


def save(name, V, F, uv, **kw):
    os.makedirs(CACHE, exist_ok=True)
    np.savez(f"{CACHE}/{name}.npz", V=np.asarray(V, np.float32), F=np.asarray(F, np.int32), uv=np.asarray(uv if uv is not None else np.zeros((len(F) * 4, 2)), np.float32), **kw)
    print(f"  {name}: {len(F)} quads  x[{V[:,0].min():.2f},{V[:,0].max():.2f}] y[{V[:,1].min():.2f},{V[:,1].max():.2f}] z[{V[:,2].min():.2f},{V[:,2].max():.2f}]", flush=True)


def load(name):
    d = np.load(f"{CACHE}/{name}.npz"); return d["V"].astype(float), d["F"].astype(int), d["uv"].astype(float)
