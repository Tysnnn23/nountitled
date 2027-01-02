"""The Gear 5 skin as one skinned GLB for the film:  python glb.py <texture dir> <out.glb>    _KIND = 1 for the ink outline"""
import sys, os, io, json, struct
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build"))
import geo
tex, out = sys.argv[1:3]
blob, views, accs, meshes, nodes, mats, texs, imgs = bytearray(), [], [], [], [], [], [], []


def put(b, target=None):
    while len(blob) % 4:
        blob.append(0)
    b = b if isinstance(b, bytes) else b.tobytes()
    views.append(dict(buffer=0, byteOffset=len(blob), byteLength=len(b), **({"target": target} if target else {})))
    blob.extend(b)
    return len(views) - 1


def acc(a, kind, ct, target=None, box=False):
    a = np.ascontiguousarray(a, {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[ct])
    accs.append(dict(bufferView=put(a, target), componentType=ct, count=len(a), type=kind, **(dict(min=a.min(0).tolist(), max=a.max(0).tolist()) if box else {})))
    return len(accs) - 1


for n in geo.NAMES:
    p = geo.JOINTS[n][0]
    nodes.append(dict(name=n, translation=(geo.JP[n] - (geo.JP[p] if p else 0)).tolist()))
    kids = [geo.IX[c] for c in geo.NAMES if geo.JOINTS[c][0] == n]
    if kids:
        nodes[-1]["children"] = kids
inv = np.tile(np.eye(4), (len(nodes), 1, 1))
for i, n in enumerate(geo.NAMES):
    inv[i, 3, :3] = -geo.JP[n]
skin = dict(joints=list(range(len(nodes))), inverseBindMatrices=acc(inv.reshape(-1, 16), "MAT4", 5126))
roots, tris = [0], 0
for n in list(geo.PARTS) + ["Tete_Rire", "Tete_Choc"]:
    b = io.BytesIO()
    Image.open(f"{tex}/{n}.png").convert("RGB").save(b, "JPEG", quality=93, subsampling=0)
    imgs.append(dict(bufferView=put(b.getvalue()), mimeType="image/jpeg"))
    texs.append(dict(source=len(imgs) - 1))
    mats.append(dict(name=n, pbrMetallicRoughness=dict(baseColorTexture=dict(index=len(texs) - 1), metallicFactor=0)))
    g = geo.PARTS[n.split("_")[0]][0]()
    j = np.argsort(-g["W"], 1)[:, :4]
    w = np.take_along_axis(g["W"], j, 1)
    w /= w.sum(1, keepdims=True)
    a = dict(POSITION=acc(g["V"], "VEC3", 5126, 34962, True), NORMAL=acc(g["N"], "VEC3", 5126, 34962), TEXCOORD_0=acc(g["uv"], "VEC2", 5126, 34962), _KIND=acc(g["ink"], "SCALAR", 5126, 34962), JOINTS_0=acc(j, "VEC4", 5123, 34962), WEIGHTS_0=acc(w, "VEC4", 5126, 34962))
    meshes.append(dict(name=n, primitives=[dict(attributes=a, indices=acc(g["F"].reshape(-1), "SCALAR", 5125, 34963), material=len(mats) - 1)]))
    nodes.append(dict(name="m_" + n, mesh=len(meshes) - 1, skin=0))
    roots.append(len(nodes) - 1)
    tris += len(g["F"])
js = json.dumps(dict(asset=dict(version="2.0"), scene=0, scenes=[dict(nodes=roots)], nodes=nodes, meshes=meshes, skins=[skin], materials=mats, textures=texs, images=imgs, accessors=accs, bufferViews=views, buffers=[dict(byteLength=len(blob))])).encode()
js += b" " * (-len(js) % 4)
blob.extend(b"\0" * (-len(blob) % 4))
with open(out, "wb") as h:
    h.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(blob)) + struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
print(out, f"{os.path.getsize(out) / 1e6:.1f} MB", tris, "triangles")
