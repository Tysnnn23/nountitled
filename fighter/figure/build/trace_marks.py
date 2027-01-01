"""Trace the chest markings from the front panel of the reference sheet into marks.npz (two soft masks in front projection).
python trace_marks.py <sheet.png> <out.npz>"""
import sys, numpy as np
from PIL import Image
from scipy import ndimage as ndi
X0, X1, Z0, Z1, W = -2.6, 2.6, 6.6, 10.6, 260                     # window in model units, px per unit of the output

if __name__ == "__main__":
    im = Image.open(sys.argv[1]).convert("RGB"); k = im.size[0] / 1254
    a = np.asarray(im.crop((0, 0, int(627 * k), int(627 * k))).resize((627 * 8, 627 * 8), Image.LANCZOS), float)       # 16 px per native unit px
    u = lambda x: (670 + 100 * x) * 4; v = lambda z: (1208 - 100 * z) * 4
    w, h = int((X1 - X0) * W), int((Z1 - Z0) * W); gx, gz = np.meshgrid(np.linspace(X0, X1, w), np.linspace(Z1, Z0, h))
    s = np.stack([ndi.map_coordinates(ndi.gaussian_filter(a[..., c], 2.5), [v(gz), u(gx)], order=1) for c in range(3)], -1); R, G, B = s[..., 0], s[..., 1], s[..., 2]
    red = (R > 60) & (R < 165) & (G < 62) & (B < 80) & (R - G > 42)
    scar = (R > 130) & (R < 226) & (G > 85) & (G - B < 24 - .08 * (R - 150)) & (R - G > 24) & (B > 75)
    Image.fromarray(np.stack([red * 255, scar * 255, 0 * red], -1).astype(np.uint8)).save(sys.argv[2] + ".raw.png"); Image.fromarray(s.clip(0, 255).astype(np.uint8)).save(sys.argv[2] + ".src.png")
    np.savez(sys.argv[2], red=red, scar=scar)
