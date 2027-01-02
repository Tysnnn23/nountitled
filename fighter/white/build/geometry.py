"""Builds meshes and caches them per group:  python geometry.py <cache dir> [group ...]"""
import sys, os, time, pickle, importlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import *
import bpy

GROUPS = dict(head="head", body="body", hair="hair", cloth="cloth")

if __name__ == "__main__":
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for g in sys.argv[2:] or GROUPS:
        t = time.time()
        parts = importlib.import_module(GROUPS[g]).build()
        for n, d in parts.items():
            assert np.isfinite(d["V"]).all(), n
            for k, v in d["keys"].items():
                assert v.shape == d["V"].shape and np.isfinite(v).all(), (n, k, v.shape, d["V"].shape)
            print(f"  {n:14s} {len(d['V']):7d} v {len(d['F']):7d} q  keys {len(d['keys'])}")
        pickle.dump(parts, open(f"{out}/{g}.pkl", "wb"))
        print(g, f"{time.time() - t:.1f}s", flush=True)
