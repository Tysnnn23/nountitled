"""Standing version of the figure: same meshes and same drawings as the video pose, carried part by part.
   VF_POSE=stand VF_CACHE=<out> python stand.py <video cache> <cache of the parts sculpted standing> [<video textures>]   (with the last one, also fills VF_TEX)"""
import sys, shutil
from mesh import *
import pose
from pose import *
KEEP, NEW = sys.argv[1:3]
def get(d, n): z = np.load(f"{d}/{n}.npz"); return z["V"].astype(float), z["F"].astype(int), z["uv"].astype(float), z["Q"].astype(float)
def head_from_video(V): return put((V - HEAD_VIDEO[1]) @ HEAD_VIDEO[0], HEAD)
def hat_from_video(V):
    c = np.load(f"{KEEP}/hat.npz")["V"].mean(0); t = np.radians(-9); R = np.array([[np.cos(t), 0, np.sin(t)], [0, 1, 0], [-np.sin(t), 0, np.cos(t)]]); return (V - c) @ TR @ R.T + A(.0, 1.66, 10.72)
if __name__ == "__main__":
    assert STAND; bpy.ops.wm.read_factory_settings(use_empty=True)
    V, F, u, Q = get(KEEP, "torso"); W = torso(Q); W[:, :2] *= 1 - .12 * (1 - step(-.16, .06, Q[:, 2]))[:, None]; save("torso", W, F, u, Q)          # the bottom of the trunk stays inside the shorts
    for n in ("head", "eyes", "teeth", "tongue", "hair"): V, F, u, Q = get(KEEP, n); save(n, head_from_video(V), F, u)
    for n in ("hat", "band"): V, F, u, Q = get(KEEP, n); save(n, hat_from_video(V), F, u)
    V, F, u, Q = get(KEEP, "armR"); save("armR", arm_stand(V), F, u); V, F, u, Q = get(NEW, "armL"); save("armL", arm_stand(V, 1), F, u)
    for n in ("legR", "legL", "shorts", "fur", "jacket", "sash", "rope"): V, F, u, Q = get(NEW, n); save(n, V, F, u)
    if len(sys.argv) > 3:
        from PIL import Image
        Image.MAX_IMAGE_PIXELS = None; T, O = sys.argv[3], os.environ["VF_TEX"]; os.makedirs(O, exist_ok=True); [shutil.copy(f"{T}/{n}.png", O) for n in ("head", "eyes", "teeth", "tongue", "hair", "hat", "band")]
        a = Image.open(f"{T}/torso.png").convert("RGBA"); a.alpha_composite(Image.open(f"{T}/markings.png").convert("RGBA")); a.convert("RGB").save(f"{O}/torso.png")          # markings and scar become part of the skin
