# tween.py -- a picture between two frames: both are bent along the optical flow and mixed
#	Horn and Schunck, from coarse to fine. Used by make_art.py
import numpy as np
from PIL import Image

def smooth(f): p = np.pad(f, ((1, 1), (1, 1)) + ((0, 0),) * (f.ndim - 2), "edge"); return (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) / 4

def sample(f, x, y):                                # bilinear
    h, w = f.shape[:2]; x = np.clip(x, 0, w - 1.001); y = np.clip(y, 0, h - 1.001); i, j = x.astype(int), y.astype(int); a, b = (x - i)[..., None], (y - j)[..., None]
    return (f[j, i] * (1 - a) + f[j, i + 1] * a) * (1 - b) + (f[j + 1, i] * (1 - a) + f[j + 1, i + 1] * a) * b

def half(f): h, w = f.shape[0] // 2 * 2, f.shape[1] // 2 * 2; return (f[:h:2, :w:2] + f[1:h:2, :w:2] + f[:h:2, 1:w:2] + f[1:h:2, 1:w:2]) / 4

def flow(a, b, start, levels=6, finest=3, rigid=0.02):
    """where the pixels of a go in b: only what is coarse, the speckles of the paint belong to each frame alone"""
    A, B = [a], [b]
    for _ in range(levels - 1): A.append(half(smooth(smooth(A[-1])))); B.append(half(smooth(smooth(B[-1]))))
    u = np.zeros(A[-1].shape[:2] + (2,)) + np.array(start) / 2 ** (levels - 1)
    for n in range(levels - 1, finest - 1, -1):
        a, b = A[n], B[n]; h, w = a.shape[:2]
        if u.shape[:2] != (h, w): u = grown(u, w, h) * 2
        yy, xx = np.mgrid[:h, :w].astype(float)
        for _ in range(6):
            m = sample(b, xx + u[..., 0], yy + u[..., 1]); gx = np.gradient(m, axis=1); gy = np.gradient(m, axis=0); d = m - a
            J = [smooth(smooth(v)) for v in ((gx * gx).sum(2), (gx * gy).sum(2), (gy * gy).sum(2), (gx * d).sum(2), (gy * d).sum(2))]; u0 = u.copy()
            for _ in range(30):
                q = smooth(u); e = q - u0; rx = J[0] * e[..., 0] + J[1] * e[..., 1] + J[3]; ry = J[1] * e[..., 0] + J[2] * e[..., 1] + J[4]
                det = (J[0] + rigid) * (J[2] + rigid) - J[1] ** 2
                u = q - np.dstack([((J[2] + rigid) * rx - J[1] * ry) / det, ((J[0] + rigid) * ry - J[1] * rx) / det])
            for _ in range(2): u = smooth(u)
    return grown(u, *a0(A)) * 2 ** finest

def a0(A): return A[0].shape[1], A[0].shape[0]
def grown(u, w, h): return np.dstack([np.asarray(Image.fromarray(u[..., k].astype(np.float32)).resize((w, h), Image.BICUBIC)) for k in (0, 1)])

def between(p, q, move):
    """p half way to q; premultiplied RGBA, 0..1, aligned; move: how far the face goes"""
    u = flow(p, q, move); h, w = p.shape[:2]; yy, xx = np.mgrid[:h, :w].astype(float)
    u *= np.minimum(1, 24 / np.maximum(np.hypot(u[..., 0], u[..., 1]), 1e-6))[..., None]        # nothing flies away
    return sample(p, xx - 0.5 * u[..., 0], yy - 0.5 * u[..., 1])
