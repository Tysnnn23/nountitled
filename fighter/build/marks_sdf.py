"""python marks_sdf.py <out.bin>   1024 x 1024 half floats, 4 channels, bottom row first: ink distance, drawing order, scar distance, 1."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np, re, inspect, textures as T
from PIL import Image
from skimage.graph import MCP_Geometric
src = inspect.getsource(T.chest_marks); body = src[src.index("    X = lambda"):src.index("    H, W = st.shape")]
ns = dict(T.__dict__); exec("\n".join(l[4:] for l in body.split("\n")), ns)
st, sc = ns["st"], ns["sc"]; H, W = st.shape
cost = np.where(st < .004, 1.0, 14.0); mid = W // 2
seeds = [(H - 60, int(mid + s * 330)) for s in (1, -1)]                                   # grows from the top of the shoulders
d = MCP_Geometric(cost).find_costs(seeds)[0]; d = np.minimum(d, 4000); m = st < .004; o = np.zeros_like(d); r = np.argsort(np.argsort(d[m])); o[m] = r / r.max()
from scipy import ndimage as ndi
i = ndi.distance_transform_edt(~m, return_distances=False, return_indices=True); o = o[tuple(i)]
lo = lambda a: np.asarray(Image.fromarray(a.astype(np.float32)).resize((1024, 1024), Image.BICUBIC))
np.dstack([lo(st), lo(o), lo(sc), np.ones((1024, 1024))]).astype(np.float16).tofile(sys.argv[1])
