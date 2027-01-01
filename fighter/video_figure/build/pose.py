"""Where every part sits in the world.  Values come from fitting landmarks on the 65 s image (see cam.py)."""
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
if __name__ == "__main__":
    np.set_printoptions(precision=2, suppress=True)
    print("neck end in torso space", torso_inv(head(A([0, .05, -.45], [0, .25, -.2], [0, -.68, -.75], [-.62, 0, -.08]))))
    for n, p in dict(notch=(0, -.9, 3.95), shoulderR=(-1.9, .4, 3.95), shoulderL=(1.9, .4, 3.95), hipR=(-.8, .0, -.4), hipL=(.8, 0, -.4), belt=(0, 0, 0)).items(): w = torso(A(*p)); print(n, w, project(w))
    for n, q in dict(nearfist=(352, 187, -4.05), elbowR=(408, 160, -.9), farfist=(578, 90, .2), elbowL=(645, 52, 2.0), kneeR=(412, 332, -1.2), kneeL=(550, 328, -1.2), ankR=(446, 377, .2), ankL=(504, 372, .2), toeR=(450, 406, .1), toeL=(495, 396, .1)).items(): print(n, place(*q), scale(place(*q)))
