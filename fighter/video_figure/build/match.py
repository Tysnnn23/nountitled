"""Compares the FBX (read back) with the approved figure.  match.py <folder> <out prefix> [video | yaw,pitch | yaw,pitch:cx/cy/cz/size] [res]      video = the camera of the preview"""
import sys, json
from studio import *
from PIL import Image
f, out, view, res = (sys.argv[1:] + ["video", "1000"][len(sys.argv) - 3:])[:4]; r = json.load(open(f"{f}/report.json")); res = int(res); R = (res, res * 9 // 16)
def aim(sc):
    if view == "video": return look.video_camera(sc, R)
    a, _, b = view.partition(":"); y, p = map(float, a.split(",")); c = [float(q) for q in (b or "0/0/4.6/14.4").split("/")]; o = np.array(r["origin"]); look.ortho(sc, y, p, list(o + np.array(c[:3]) / r["scale"]), c[3] / r["scale"], res)
def shot(sc, name): scene.stage(sc, (.47, .55, .64), 24); aim(sc); look.shoot(name); return np.asarray(Image.open(name).convert("RGB")).astype(int)
a = shot(scene.assemble([p for p in scene.PARTS if p not in ("smoke", "backdrop")]), out + "_ok.png")
ao, ms = load_fbx(f"{f}/fighter_rig.fbx"); [bpy.data.objects.remove(m) for m in ms if m.name.endswith("_Bare")]; ao.scale /= r["scale"]; ao.location = r["origin"]; [one_sided(m, False, 4096) for m in bpy.data.materials if m.users and m.node_tree]; b = shot(bpy.context.scene, out + "_new.png"); bg = a[0, 0]; A_, B_ = (np.abs(a - bg).max(2) > 14), (np.abs(b - bg).max(2) > 14); d = np.abs(a - b).max(2)
print(f"{view:>9}  silhouette overlap {100 * (A_ & B_).sum() / (A_ | B_).sum():.2f} %   mean colour difference on the figure {d[A_ | B_].mean():.2f} / 255   pixels clearly different (>60) {100 * (d[A_ | B_] > 60).mean():.2f} %"); Image.fromarray(np.clip(d * 2, 0, 255).astype("uint8")).save(out + "_diff.png")
