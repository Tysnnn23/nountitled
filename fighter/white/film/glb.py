"""Turns a roblox.py work folder into one skinned GLB for the film:  python glb.py <work dir> <out.glb>
COLOR_0 = (jacket, trousers, skin, ink)   _KIND = 1 hair, 2 eye, 3 teeth, 4 steam, 5 rest of the face, 0 anything else"""
import sys, os, io, json, glob, struct, pickle
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build"))
import roblox as R
work, out = sys.argv[1:3]
FLOOR = .11
gl = lambda p: np.stack([p[..., 0], p[..., 2], -p[..., 1]], -1)
blob, views, accs, meshes, nodes, mats, texs, imgs = bytearray(), [], [], [], [], [], [], []


def put(a, target=None):
    while len(blob) % 4:
        blob.append(0)
    b = a if isinstance(a, (bytes, bytearray)) else a.tobytes()
    views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(b), **({"target": target} if target else {})))
    blob.extend(b)
    return len(views) - 1


def acc(a, kind, ct, target=None, box=False):
    accs.append(dict(bufferView=put(a, target), componentType=ct, count=len(a), type=kind, **(dict(min=a.min(0).tolist(), max=a.max(0).tolist()) if box else {})))
    return len(accs) - 1


at = {b: gl(np.asarray(R.POSE[b][2], float)) + [0, FLOOR, 0] for b in R.BONES}
for b in R.BONES:
    p = R.PARENT[b]
    base = at[p] if p in at else np.zeros(3)
    nodes.append(dict(name=b, translation=(at[b] - base).tolist()))
for i, b in enumerate(R.BONES):
    kids = [R.IX[c] for c in R.BONES if R.PARENT[c] == b]
    if kids:
        nodes[i]["children"] = kids
inv = np.tile(np.eye(4, dtype=np.float32), (len(R.BONES), 1, 1))
for i, b in enumerate(R.BONES):
    inv[i, 3, :3] = -at[b]
skin = dict(joints=list(range(len(R.BONES))), inverseBindMatrices=acc(inv.reshape(-1, 16), "MAT4", 5126))
roots, tris = [0], 0
for f in sorted(glob.glob(f"{work}/b_*.pkl")):
    n = os.path.basename(f)[2:-4]
    if n.startswith(("Lite_", "Head_")):
        continue
    d = pickle.load(open(f, "rb"))
    F, src, ink = d["F"], d["src"].astype(str), d["ink"].astype(str)
    has = lambda *k: np.array([s.startswith(k) for s in src])
    sk = has("skin")
    col = np.stack([has("jacket", "sleeve"), has("trousers"), sk, (ink != "") | (src == "ink")], 1).astype(np.float32)
    kind = np.zeros(len(F), np.float32)
    if n.startswith("Head") or has("hair").any():
        kind[:] = 5
    for k, v in ((("hair",), 1), (("eye",), 2), (("teeth",), 3), (("vapor",), 4)):
        kind[has(*k)] = v
    vi, uv = F.reshape(-1), d["uv"].reshape(-1, 2)
    key = np.c_[vi, np.round(uv * 8192), np.repeat(np.c_[col, kind], 3, 0)].astype(np.int64)
    _, first, back = np.unique(key, axis=0, return_index=True, return_inverse=True)
    v = vi[first]
    W = d["W"][v]
    j = np.argsort(-W, 1)[:, :4]
    w = np.take_along_axis(W, j, 1)
    w /= w.sum(1, keepdims=True)
    N = d["N"][v] / np.maximum(np.linalg.norm(d["N"][v], axis=1, keepdims=True), 1e-9)
    f32 = lambda a: np.ascontiguousarray(a, np.float32)
    t = uv[first].copy()
    t[:, 1] = 1 - t[:, 1]
    a = dict(POSITION=acc(f32(gl(d["V"][v]) + [0, FLOOR, 0]), "VEC3", 5126, 34962, True), NORMAL=acc(f32(gl(N)), "VEC3", 5126, 34962), TEXCOORD_0=acc(f32(t), "VEC2", 5126, 34962),
             COLOR_0=acc(f32(np.repeat(col, 3, 0)[first]), "VEC4", 5126, 34962), _KIND=acc(f32(np.repeat(kind, 3)[first]), "SCALAR", 5126, 34962),
             JOINTS_0=acc(np.ascontiguousarray(j, np.uint16), "VEC4", 5123, 34962), WEIGHTS_0=acc(f32(w), "VEC4", 5126, 34962))
    b = io.BytesIO()
    Image.open(f"{work}/{n}.png").convert("RGB").save(b, "JPEG", quality=93, subsampling=0)
    imgs.append(dict(bufferView=put(b.getvalue()), mimeType="image/jpeg"))
    texs.append(dict(source=len(imgs) - 1))
    mats.append(dict(name=n, pbrMetallicRoughness=dict(baseColorTexture=dict(index=len(texs) - 1), metallicFactor=0)))
    meshes.append(dict(name=n, primitives=[dict(attributes=a, indices=acc(np.ascontiguousarray(back.reshape(-1), np.uint32), "SCALAR", 5125, 34963), material=len(mats) - 1)]))
    nodes.append(dict(name="m_" + n, mesh=len(meshes) - 1, skin=0))
    roots.append(len(nodes) - 1)
    tris += len(F)
js = json.dumps(dict(asset=dict(version="2.0"), scene=0, scenes=[dict(nodes=roots)], nodes=nodes, meshes=meshes, skins=[skin], materials=mats, textures=texs, images=imgs, accessors=accs, bufferViews=views, buffers=[dict(byteLength=len(blob))])).encode()
js += b" " * (-len(js) % 4)
blob.extend(b"\0" * (-len(blob) % 4))
with open(out, "wb") as h:
    h.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(blob)) + struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
print(out, f"{os.path.getsize(out) / 1e6:.1f} MB", tris, "triangles", [m["name"] for m in meshes])
