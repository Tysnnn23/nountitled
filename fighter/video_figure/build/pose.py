"""Where every part sits in the world.  Values come from fitting landmarks on the 65 s image (see cam.py)."""
import os
from cam import *
# torso: local space stands upright, z = 0 at the belt, front = -y, x > 0 = character's left
TR, TT, TA, TB, TC, TX = rot(18.5, 3.8, 2.0), A(-.13, 1.20, 3.57), .015, -.064, .224, 1.117
def torso(P, rigid=False):
    P = np.array(P, float); x, z = P[..., 0] * TX, P[..., 2].copy(); P[..., 0] = x + TA * (z - 2) + TB * (z - 2) ** 2; P[..., 2] = z + TC * x; return P @ TR.T + TT
def torso_inv(W):
    Q = (np.asarray(W, float) - TT) @ TR; P = Q.copy(); x = Q[..., 0].copy()
    for _ in range(40): z = Q[..., 2] - TC * x; x = Q[..., 0] - TA * (z - 2) - TB * (z - 2) ** 2
    P[..., 0] = x / TX; P[..., 2] = Q[..., 2] - TC * x; return P
# head: local origin between the ears
HEAD, HS = (rot(22.4, -16.1, -11.1), A(-.757, -.913, 8.554)), .952
def head(P): return put(np.asarray(P) * HS, HEAD)
def head_inv(W): return (np.asarray(W, float) - HEAD[1]) @ HEAD[0] / HS
# ------------------------------------------------------------------ second pose: the same figure standing up (VF_POSE=stand), used for the game rig
STAND = os.environ.get("VF_POSE") == "stand"; BELT = 5.53
torso_video, torso_video_inv, HEAD_VIDEO = torso, torso_inv, HEAD
def _lift(x, z): return .42 * step(.5, 1.9, x) * step(3.7, 4.6, z)                          # the raised-arm shoulder comes back down
def torso_stand(P):
    """torso space -> world, upright: no bend, no lean, the neck back in the middle"""
    P = np.array(P, float); x, y, z = P[..., 0].copy(), P[..., 1], P[..., 2].copy(); P[..., 0] = (x + .33 * step(3.85, 5.0, z)) * TX; P[..., 2] = z - _lift(x, z) + BELT; return P
def torso_stand_inv(W):
    P = np.array(W, float); X, Z = P[..., 0] / TX, P[..., 2] - BELT; x, z = X.copy(), Z.copy()
    for _ in range(60): z = Z + _lift(x, z); x = X - .33 * step(3.85, 5.0, z)
    P[..., 0], P[..., 2] = x, z; return P
# arm: turned as one piece around the shoulder, from the punch of the video to hanging beside the body
SHOULDER = A(-1.75, .35, 3.75); ARM_V = torso_video(SHOULDER); ARM_C = place(352, 187, -4.05)
def _frame(d, u): d = unit(d); u = unit(u - d * (u @ d)); return np.stack([np.cross(u, d), u, d])
ARM_OUT = np.radians(40); ARM_N = torso_stand(SHOULDER) + A(-.10, 0, 0)
ARM_TURN = _frame(ARM_C - ARM_V, A(.09, -.38, .92)).T @ _frame(A(-np.sin(ARM_OUT), -.12, -np.cos(ARM_OUT)), A(-1, -.30, .5))
def arm_stand(P, side=-1):
    """video world -> standing world for the right arm; side=+1: same thing for its mirrored copy"""
    m = A(1, 1, 1) if side < 0 else A(-1, 1, 1); return ((np.asarray(P, float) * m - ARM_V) @ ARM_TURN + ARM_N) * m
if STAND: torso, torso_inv, HEAD = torso_stand, torso_stand_inv, (np.eye(3), torso_stand(A(-.30, -.40, 5.40)))
if __name__ == "__main__":
    np.set_printoptions(precision=2, suppress=True)
    print("neck end in torso space", torso_inv(head(A([0, .05, -.45], [0, .25, -.2], [0, -.68, -.75], [-.62, 0, -.08]))))
    for n, p in dict(notch=(0, -.9, 3.95), shoulderR=(-1.9, .4, 3.95), shoulderL=(1.9, .4, 3.95), hipR=(-.8, .0, -.4), hipL=(.8, 0, -.4), belt=(0, 0, 0)).items(): w = torso(A(*p)); print(n, w, project(w))
    for n, q in dict(nearfist=(352, 187, -4.05), elbowR=(408, 160, -.9), farfist=(578, 90, .2), elbowL=(645, 52, 2.0), kneeR=(412, 332, -1.2), kneeL=(550, 328, -1.2), ankR=(446, 377, .2), ankL=(504, 372, .2), toeR=(450, 406, .1), toeL=(495, 396, .1)).items(): print(n, place(*q), scale(place(*q)))
