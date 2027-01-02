"""Open hands for the film:  python mains.py <cache> <tex> <work>   adds LeftHand_Open / RightHand_Open to a roblox.py "film" folder"""
import sys, os, pickle
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build"))
import roblox as R
import bpy
cache, tex, work = sys.argv[1:4]
bpy.ops.wm.read_factory_settings(use_empty=True)
P = pickle.load(open(f"{cache}/body.pkl", "rb"))
P = {n: dict(P[n], V=P[n]["keys"]["Hand_Open"]) for n in ("arm_L", "arm_R")}
R.LITE = 3
G = R.assemble(R.light(R.parts_of(P), False), True)
for s in ("Left", "Right"):
    pickle.dump(G[s + "Hand"], open(f"{work}/g_{s}Hand_Open.pkl", "wb"))
    R.bake(work, tex, s + "Hand_Open")
