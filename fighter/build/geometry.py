"""Builds every mesh and caches it: python geometry.py <cache dir> [part ...]"""
import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy, numpy as np
import torso, limbs, head, wear, meshkit, boundman


def parts():
    def hd():
        V0, F, uv, V1, _ = head.head_mesh(3)
        return dict(head=(V0, F, uv), head_snarl=(V1, F, uv), ear=head.ear_mesh(), eye=head.eye_mesh())
    def face():
        t, g = head.teeth_mesh()
        return dict(teeth=t, gums=g)
    def hat():
        a, b = wear.hat_mesh()
        return dict(hat=a, hatband=b)
    one = lambda k, fn: (lambda: {k: fn()})
    lv = int(os.environ.get("LIMB_LEVEL", 3))
    return dict(torso=one("torso", torso.torso_mesh), shorts=one("shorts", torso.shorts_mesh), sash=one("sash", torso.sash_parts), arm=one("arm", lambda: limbs.arm_mesh(lv)), leg=one("leg", lambda: limbs.leg_mesh(lv)),
                head=hd, face=face, hair=one("hair", head.hair_mesh), jacket=one("jacket", wear.jacket_mesh), hat=hat, rope=one("rope", wear.rope_mesh), fur=one("fur", wear.fur_mesh),
                sandal=one("sandal", wear.sandal_mesh), smoke=one("smoke", boundman.scarf_mesh), wisps=one("wisps", boundman.loops_mesh))


if __name__ == "__main__":
    out = sys.argv[1]; os.makedirs(out, exist_ok=True)
    P = parts()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for k in sys.argv[2:] or P:
        t = time.time()
        for n, g in P[k]().items():
            V, F, uv = g[:3]
            bad = [q for q in F if len(q) != 4]
            assert not bad, (n, len(bad))
            assert np.isfinite(V).all(), n
            F, uv, nflip, nopen = meshkit.orient(np.asarray(V, float), F, uv, n == "fur")
            np.savez(f"{out}/{n}.npz", V=V.astype(np.float32), F=np.array(F, np.int32), uv=np.asarray(uv, np.float32))
            print(f"{n:11s} {len(V):7d} v {len(F):7d} quads  flipped {nflip} open {nopen}  {time.time() - t:.1f}s", flush=True)
