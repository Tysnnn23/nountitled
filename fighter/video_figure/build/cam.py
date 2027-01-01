"""Camera of the video at 65 s (854 x 480 image), worked out from the horizon and from the size ratio of the two fists."""
from field import *
W, H, FOC, PITCH, CAM = 854, 480, 396., np.radians(15.8), A(-2.25, -11., 1.5)
F_, U_ = A(0, np.cos(PITCH), np.sin(PITCH)), A(0, -np.sin(PITCH), np.cos(PITCH))
def project(P): d = np.asarray(P, float) - CAM; z = d @ F_; return np.stack([W / 2 + FOC * d[..., 0] / z, H / 2 - FOC * (d @ U_) / z], -1)
def place(px, py, y):
    """world point seen at pixel (px, py) lying at depth y"""
    r = F_ + A(1, 0, 0) * (px - W / 2) / FOC + U_ * (H / 2 - py) / FOC; return CAM + r * (y - CAM[1]) / r[1]
def scale(P): return FOC / ((np.asarray(P, float) - CAM) @ F_)
