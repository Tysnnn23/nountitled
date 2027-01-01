"""Field -> closed all-quad mesh, grids, tubes, UVs, part files."""
import bpy, bmesh, os, numpy as np
from field import *
CACHE = os.environ.get("VF_CACHE", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "cache")); FINE = int(os.environ.get("FINE", 1))


def surface(f, lo, hi, h):
    """marching cubes, the field is only evaluated densely near the surface"""
    from skimage.measure import marching_cubes
    from scipy.ndimage import map_coordinates
    lo, hi = np.array(lo, float), np.array(hi, float); n = np.ceil((hi - lo) / h).astype(int) + 1; m = (n - 1) // 4 + 2
    C = f(np.stack(np.meshgrid(*[lo[i] + np.arange(m[i]) * 4 * h for i in range(3)], indexing="ij"), -1).reshape(-1, 3)).reshape(m)
    D = map_coordinates(C, [g.ravel() for g in np.meshgrid(*[np.arange(k) / 4 for k in n], indexing="ij")], order=1).reshape(n); near = np.abs(D) < 8.5 * h; P = lo + np.argwhere(near) * h
    D[near] = np.concatenate([f(P[i:i + 300000]) for i in range(0, len(P), 300000)]); V, F, _, _ = marching_cubes(D, 0., spacing=(h,) * 3); return V + lo, F[:, ::-1]


def to_mesh(V, F, uv=None, name="m"):
    V = np.asarray(V, np.float32); F = np.asarray(F, np.int32); me = bpy.data.meshes.new(name); n, k = F.shape
    me.vertices.add(len(V)); me.vertices.foreach_set("co", V.ravel()); me.loops.add(n * k); me.loops.foreach_set("vertex_index", F.ravel()); me.polygons.add(n); me.polygons.foreach_set("loop_start", np.arange(0, n * k, k, dtype=np.int32))
    if uv is not None: me.uv_layers.new(name="UVMap").data.foreach_set("uv", np.asarray(uv, np.float32).ravel())
    me.update(calc_edges=True); me.polygons.foreach_set("use_smooth", np.ones(n, bool)); return me


def from_mesh(me):
    V = np.empty(len(me.vertices) * 3, np.float32); me.vertices.foreach_get("co", V); L = np.empty(len(me.loops), np.int32); me.loops.foreach_get("vertex_index", L); k = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("loop_total", k); assert (k == 4).all(), np.bincount(k)
    uv = None
    if me.uv_layers: uv = np.empty(len(L) * 2, np.float32); me.uv_layers[0].data.foreach_get("uv", uv); uv = uv.reshape(-1, 2).astype(float)
    return V.reshape(-1, 3).astype(float), L.reshape(-1, 4), uv


class scene_object:
    """temporary object that is active and selected"""
    def __init__(s, me): s.me = me
    def __enter__(s):
        s.ob = bpy.data.objects.new("t", s.me); bpy.context.scene.collection.objects.link(s.ob); [o.select_set(False) for o in bpy.context.selected_objects]; bpy.context.view_layer.objects.active = s.ob; s.ob.select_set(True); return s.ob
    def __exit__(s, *a): me = s.ob.data; bpy.data.objects.remove(s.ob); bpy.data.meshes.remove(me)


def weld(V, F):
    """Blender refuses edges under 1e-4: merge them, keep the biggest closed shell"""
    for t in (4e-4, 1.2e-3, 3e-3, 6e-3):
        me = to_mesh(V, F); bm = bmesh.new(); bm.from_mesh(me); bpy.data.meshes.remove(me); bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=t); bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=t); bmesh.ops.triangulate(bm, faces=bm.faces[:]); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        bad = sum(len(e.link_faces) != 2 for e in bm.edges); bm.verts.index_update(); W = np.array([v.co[:] for v in bm.verts]); G = np.array([[v.index for v in f.verts] for f in bm.faces]); bm.free()
        if not bad: break
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    _, lab = connected_components(coo_matrix((np.ones(2 * len(G)), (np.r_[G[:, 0], G[:, 1]], np.r_[G[:, 1], G[:, 2]])), shape=(len(W),) * 2), directed=False); G = G[lab[G[:, 0]] == np.bincount(lab[G[:, 0]]).argmax()]; u = np.unique(G); rm = np.full(len(W), -1); rm[u] = np.arange(len(u)); return W[u], rm[G]


def quads(V, F, n, seed=0):
    V, F = weld(V, F)
    with scene_object(to_mesh(V, F)) as o:
        r = bpy.ops.object.quadriflow_remesh(use_mesh_symmetry=False, use_preserve_sharp=False, use_preserve_boundary=False, smooth_normals=False, mode="FACES", target_faces=n, seed=seed)
        if "FINISHED" not in r: raise RuntimeError("remesh refused")
        k = np.empty(len(o.data.polygons), np.int32); o.data.polygons.foreach_get("loop_total", k)
        if (k != 4).any(): m = o.modifiers.new("s", "SUBSURF"); m.levels = 1; m.subdivision_type = "SIMPLE"; return evaluated(o)[:2]
        return from_mesh(o.data)[:2]


def evaluated(o): me = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get())); r = from_mesh(me); bpy.data.meshes.remove(me); return r


def refine(V, F, uv=None, levels=1):
    with scene_object(to_mesh(V, F, uv)) as o: m = o.modifiers.new("s", "SUBSURF"); m.levels = levels; m.uv_smooth = "NONE"; return evaluated(o)


def unwrap(V, F, angle=65, margin=.004):
    with scene_object(to_mesh(V, F, np.zeros((F.size, 2)))) as o:
        bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.smart_project(angle_limit=np.radians(angle), island_margin=margin, area_weight=.3); bpy.ops.object.mode_set(mode="OBJECT"); return from_mesh(o.data)[2]


def neighbours(F, n):
    import scipy.sparse as sp
    a, b = F.ravel(), np.roll(F, -1, 1).ravel(); M = sp.coo_matrix((np.ones(2 * len(a)), (np.r_[a, b], np.r_[b, a])), shape=(n, n)).tocsr(); M.data[:] = 1; return sp.diags(1 / np.maximum(np.asarray(M.sum(1)).ravel(), 1)) @ M


def snap(f, V, it=6):
    for _ in range(it): d = f(V); V = V - grad(f, V) * np.clip(d, -.1, .1)[:, None]
    return V


def sculpt(f, lo, hi, h, n, fine=None, uv=True):
    """closed quad mesh of the field, snapped on it and evened out"""
    for k in (1, .93, 1.08, .86, 1.15, .8):
        try: V, F = quads(*surface(f, lo, hi, h * k), n); break
        except RuntimeError:
            if k == .8: raise
    def even(V, F, it):
        M = neighbours(F, len(V)); N = grad(f, V)
        for _ in range(it): D = (M @ V - V) * .5; V = snap(f, V + D - N * (D * N).sum(1, keepdims=True), 1)
        return snap(f, V, 3)
    F = F if (normals(V, F) * grad(f, V)).sum(1).mean() > 0 else F[:, ::-1]                      # faces look outwards
    V = even(snap(f, V, 8), F, 4); u = unwrap(V, F) if uv else None
    for _ in range(FINE if fine is None else fine): V, F, u = refine(V, F, u); V = even(snap(f, V, 4), F, 2)
    return V, F, u


def grid(nu, nv, wrap=False):
    i, j = [q.ravel() for q in np.meshgrid(np.arange(nu if wrap else nu - 1), np.arange(nv - 1))]; b = (i + 1) % nu; return np.stack([j * nu + i, j * nu + b, (j + 1) * nu + b, (j + 1) * nu + i], 1)
def grid_uv(nu, nv, wrap=False, box=(0, 0, 1, 1)):
    x, y, X, Y = box; m = nu if wrap else nu - 1; i, j = [q.ravel() for q in np.meshgrid(np.arange(m), np.arange(nv - 1))]; return np.stack([np.stack([x + (X - x) * (i + a) / m, y + (Y - y) * (j + b) / (nv - 1)], 1) for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))], 1).reshape(-1, 2)
def normals(V, F):
    n = np.cross(V[F[:, 2]] - V[F[:, 0]], V[F[:, 3]] - V[F[:, 1]]); N = np.zeros_like(V); [np.add.at(N, F[:, k], n) for k in range(4)]; return unit(N)
def join(ps):
    V, F, U, o = [], [], [], 0
    for v, f, u in ps: V.append(v); F.append(f + o); U.append(u); o += len(v)
    return np.concatenate(V), np.concatenate(F), np.concatenate(U)
def mirrored(V, F, u): return V * [-1, 1, 1], F[:, ::-1], u.reshape(-1, 4, 2)[:, ::-1].reshape(-1, 2)
def outward(V, F, u):
    """every closed piece gets outward normals"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    a, b = F.ravel(), np.roll(F, -1, 1).ravel(); _, lab = connected_components(coo_matrix((np.ones(len(a)), (a, b)), shape=(len(V),) * 2), directed=False); l = lab[F[:, 0]]; c = np.zeros((lab.max() + 1, 3)); np.add.at(c, lab, V); c /= np.bincount(lab)[:, None]; P = V[F] - c[l][:, None]
    v = np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 1], P[:, 2])) + np.einsum("ij,ij->i", P[:, 0], np.cross(P[:, 2], P[:, 3])); bad = np.bincount(l, v, minlength=lab.max() + 1)[l] < 0; F, u = F.copy(), np.array(u).reshape(-1, 4, 2); F[bad] = F[bad][:, ::-1]; u[bad] = u[bad][:, ::-1]; return V, F, u.reshape(-1, 2)
def end_caps(nu, nv):
    """quads that close both ends of a wrapped grid (nu even)"""
    k = np.arange(nu // 2 - 1); c = np.stack([k, k + 1, nu - 2 - k, nu - 1 - k], 1); return np.concatenate([c[:, ::-1], c + (nv - 1) * nu])
def tube(C, r, nu=12, up=(0, 0, 1), box=(0, 0, 1, 1)):
    """closed tube; r per point, or two columns (along the normal, along the side)"""
    C = np.asarray(C, float); r = np.asarray(r, float); r = np.broadcast_to(r, len(C)) if r.ndim < 2 else r; r = np.stack([r, r], 1) if r.ndim < 2 else r; T, N, B = frames(C, up); a = np.linspace(0, 2 * np.pi, nu, endpoint=False)
    V = (C[:, None] + N[:, None] * (np.cos(a)[None] * r[:, :1])[..., None] + B[:, None] * (np.sin(a)[None] * r[:, 1:])[..., None]).reshape(-1, 3); F = np.concatenate([grid(nu, len(C), True), end_caps(nu, len(C))]); e = np.tile([box[0], box[1]], ((nu // 2 - 1) * 8, 1)); return outward(V, F, np.concatenate([grid_uv(nu, len(C), True, box), e]))
def shell(V, nu, nv, t, wrap=False, box=(0, 0, 1, 1), out=None):
    """cloth: grid sheet with thickness t and a rounded rim; `out` = a point the cloth faces away from"""
    F, u = grid(nu, nv, wrap), grid_uv(nu, nv, wrap, box).reshape(-1, 4, 2)
    if out is not None and ((normals(V, F) * (V - out)).sum(1)).mean() < 0: F, u = F[:, ::-1], u[:, ::-1]
    N = normals(V, F); n = len(V); W = V - N * t; e = np.stack([F, np.roll(F, -1, 1)], -1).reshape(-1, 2); key = np.sort(e, 1); _, inv, cnt = np.unique(key, axis=0, return_inverse=True, return_counts=True); bd = np.flatnonzero(cnt[inv.ravel()] == 1); a, b = e[bd].T
    R = (V + W) / 2; d = np.zeros_like(V); o = np.cross(unit(V[b] - V[a]), N[a]); np.add.at(d, a, o); np.add.at(d, b, o); rim = np.unique(e[bd]); R[rim] += unit(d[rim]) * t * .45; fl = u.reshape(-1, 2); ua, ub = fl[bd], fl[bd // 4 * 4 + (bd + 1) % 4]; ru = np.stack([ub, ua, ua, ub], 1)
    G = np.concatenate([F, F[:, ::-1] + n, np.stack([b, a, a + 2 * n, b + 2 * n], 1), np.stack([b + 2 * n, a + 2 * n, a + n, b + n], 1)]); X = np.concatenate([V, W, R]); U = np.concatenate([u, u[:, ::-1], ru, ru]); k = np.unique(G); rm = np.full(len(X), -1); rm[k] = np.arange(len(k)); return X[k], rm[G], U.reshape(-1, 2)


def save(name, V, F, uv, Q=None, **k):
    """V: world positions, Q: the same vertices in the local space used for painting"""
    os.makedirs(CACHE, exist_ok=True); np.savez(f"{CACHE}/{name}.npz", V=V.astype(np.float32), F=F.astype(np.int32), uv=uv.astype(np.float32), Q=(V if Q is None else Q).astype(np.float32), **k); print(f"  {name}: {len(F)} quads, x {V[:,0].min():.2f} {V[:,0].max():.2f}  y {V[:,1].min():.2f} {V[:,1].max():.2f}  z {V[:,2].min():.2f} {V[:,2].max():.2f}", flush=True)
def load(name): d = np.load(f"{CACHE}/{name}.npz"); return d["V"].astype(float), d["F"].astype(int), d["uv"].astype(float), d["Q"].astype(float)
