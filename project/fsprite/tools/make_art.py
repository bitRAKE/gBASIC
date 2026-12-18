# make_art.py -- everything in art\ from the sheets in art\source: python tools\make_art.py
#	needs Pillow and numpy. Writes the pictures of the forest; Forrest comes from art\forrest, see atlas.py.
import os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from cut import *
import atlas
ART = os.path.join(here, "..", "art"); SRC = os.path.join(ART, "source"); rng = np.random.default_rng(7)
load = lambda f: np.asarray(Image.open(os.path.join(SRC, f)).convert("RGB"))

def save(name, c, a=None):
    c = np.clip(c, 0, 255).astype(np.uint8)
    if a is not None: c = np.where(a[..., None] > 0.004, c, 0); c = np.dstack([c, np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8)])
    Image.fromarray(c.astype(np.uint8)).save(os.path.join(ART, name), optimize=True)

# ---- dabs of paint: the crowns of the trees and what the sprite collects

DABS = [(243, 392, 79), (133, 484, 51), (250, 262, 48), (305, 517, 31), (362, 119, 58), (266, 172, 37), (334, 216, 34), (498, 140, 70),
        (419, 258, 30), (600, 673, 30), (571, 260, 43), (635, 598, 35), (588, 346, 29), (667, 396, 45), (684, 504, 33), (927, 571, 41)]
SWATCHES = [(825, 112), (900, 112), (978, 112), (1055, 112), (1132, 112), (1212, 112), (1291, 112), (1371, 112)]

def dabs():
    s = load("inspiration.jpg"); r = load("reference.png"); C = np.zeros((576, 512, 3)); Al = np.zeros((576, 512))
    for i, (x, y, rad) in enumerate(DABS):
        k = rad + 5; q = min(124, 2 * k); p = np.asarray(Image.fromarray(s[y - k:y + k, x - k:x + k]).resize((q, q), Image.LANCZOS))
        yy, xx = np.mgrid[:q, :q] - q / 2 + 0.5; an = np.arctan2(yy, xx)
        edge = rad * q / (2 * k) * (1.0 + 0.018 * np.sin(5 * an + i) + 0.012 * np.sin(11 * an + 2 * i)); al = np.clip((edge - np.hypot(xx, yy)) / 1.6 + 0.5, 0, 1)
        X, Y = i % 4 * 128 + 64 - q // 2, i // 4 * 128 + 64 - q // 2; C[Y:Y + q, X:X + q] = p; Al[Y:Y + q, X:X + q] = al
    for i, (x, y) in enumerate(SWATCHES):
        c, a = key(r[y - 36:y + 36, x - 36:x + 36]); p = np.asarray(Image.fromarray(np.dstack([c, a * 255]).astype(np.uint8)).resize((62, 62), Image.LANCZOS))
        X = i * 64 + 1; C[513:575, X:X + 62] = p[..., :3]; Al[513:575, X:X + 62] = p[..., 3] / 255
    save("paint.png", C, Al)

# ---- surroundings

def wrap(p, n):                                     # makes it repeat to the right: the end fades into the beginning
    t = (np.arange(n) / n)[None, :, None]; q = p[:, n:].copy(); q[:, -n:] = p[:, -n:] * (1 - t) + p[:, :n] * t; return q

def noise(w, step, amount):                         # smooth noise along a line, repeats
    g = rng.uniform(-1, 1, w // step); x = np.arange(w) / step; i = x.astype(int); t = x - i; t = t * t * (3 - 2 * t)
    return amount * (g[i % len(g)] * (1 - t) + g[(i + 1) % len(g)] * t)

def small(c, a, size):
    p = np.dstack([c * a[..., None], a * 255]).clip(0, 255).astype(np.uint8); p = np.asarray(Image.fromarray(p).resize(size, Image.LANCZOS)).astype(float)
    al = p[..., 3] / 255; return p[..., :3] / np.maximum(al, 0.01)[..., None], al

def surroundings():
    global rng; rng = np.random.default_rng(7)      # whatever was made before
    s = load("inspiration.jpg"); g = wrap(s[996:1084].astype(float), 128); h, w = g.shape[:2]; yy = np.mgrid[:h, :w][0]
    save("ground.png", g, np.clip((yy - 5 - noise(w, 16, 3) - noise(w, 32, 2)) / 1.5, 0, 1))
    # the forest far away, without its paper; and as it was before there was colour
    f = s[0:992, 0:1024]; c, a = key(f, 40, 150, False); ink = c @ np.array([0.3, 0.59, 0.11]); yy, xx = np.mgrid[:992, :1024]
    a = a * np.clip((992 - yy) / 40, 0, 1) * np.clip(xx / 60, 0, 1) * np.clip((1023 - xx) / 40, 0, 1)
    p, q = small(c, a, (640, 620)); save("far.png", p, q)
    grey = np.where((ink < 70)[..., None], 92 + 0.4 * ink[..., None], np.dstack([150 + 0.36 * ink, 140 + 0.36 * ink, 124 + 0.36 * ink]))
    p, q = small(grey, a * np.where(ink < 70, 0.8, 0.5), (640, 620)); save("farink.png", p, q)
    # bark of the tree that is climbed on
    m = load("moves-b.png"); b = np.array([m[722 + y, int(1066 - 0.055 * y):int(1066 - 0.055 * y) + 44] for y in range(204)]).astype(float)
    b = np.vstack([b, b[::-1]]); X = np.arange(44)[None, :]; t = np.clip(np.minimum(X, 43 - X) / 9, 0, 1)[..., None]
    e = noise(408, 8, 1.6); save("bark.png", b * (0.45 + 0.55 * t) * np.array([0.74, 0.66, 0.58]), np.clip(np.minimum(X - 1.6 - e[:, None], 42 - X - e[::-1][:, None]), 0, 1))
    # the structure of the canvas, to multiply with
    p = load("layers.png")[332:457, 642:852].astype(float).mean(2); blur = np.asarray(Image.fromarray(p.astype(np.uint8)).filter(ImageFilter.GaussianBlur(5))).astype(float)
    p = np.clip(0.97 + (p / blur - 1) * 1.1, 0.6, 1); p = np.hstack([p, p[:, ::-1]]); p = np.vstack([p, p[::-1]]); save("paper.png", np.dstack([p * 255] * 3))
    # a brush: soft, with a ragged rim, as colour runs in wet paper
    yy, xx = np.mgrid[:256, :256] - 127.5; an = (np.arctan2(yy, xx) / (2 * np.pi) % 1 * 256).astype(int) % 256
    rim = 92 + noise(256, 16, 16)[an] + noise(256, 8, 9)[an]; a = np.clip((rim - np.hypot(yy, xx)) / 26 + 0.5, 0, 1); save("brush.png", np.full((256, 256, 3), 255.0), a * a * (3 - 2 * a))

if __name__ == "__main__":
    dabs(); surroundings(); atlas.main()
    for f in sorted(os.listdir(ART)): print("%9d %s" % (os.path.getsize(os.path.join(ART, f)), f))
