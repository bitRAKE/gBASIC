# make_art.py -- everything in art\ from the sheets in art\source: python tools\make_art.py
#	needs Pillow and numpy. Writes the pictures and frames.gbas, where they are in the atlas.
import os, sys
here = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, here)
from cut import *
import tween
ART = os.path.join(here, "..", "art"); SRC = os.path.join(ART, "source"); rng = np.random.default_rng(7)
load = lambda f: np.asarray(Image.open(os.path.join(SRC, f)).convert("RGB"))

def save(name, c, a=None):
    c = np.clip(c, 0, 255).astype(np.uint8)
    if a is not None: c = np.where(a[..., None] > 0.004, c, 0); c = np.dstack([c, np.clip(a * 255 + 0.5, 0, 255).astype(np.uint8)])
    Image.fromarray(c.astype(np.uint8)).save(os.path.join(ART, name), optimize=True)

# ---- frames of the sprite

def face(c, a):                                     # where the mask is: the largest piece of cream colour
    r, g, b = c[..., 0], c[..., 1], c[..., 2]; m = (a > 0.8) & (r > 225) & (g > 205) & (b > 140) & (r - b > 15) & (r - b < 85)
    lab, size = pieces(m); n = 1 + int(np.argmax(size[1:])); y, x = np.nonzero(lab == n); return x.mean(), y.mean()

def no_legs(c, a, y, x0, x1):
    """takes the legs away, they are drawn one by one: what is bark below the hips. Leaves stay."""
    h, w = a.shape; hi = c.max(2); lo = c.min(2); yy, xx = np.mgrid[:h, :w]
    bark = (yy > y) & (hi < 125) & (hi - lo < 66) & (c[..., 0] >= c[..., 1] - 5) & (c[..., 0] >= c[..., 2] - 5) & (xx > x0) & (xx < x1)
    a = np.where(grow(grow(bark, -1), 2) & (yy > y) & (hi - lo < 60), 0, a)
    lab, size = pieces(a > 0.15); big = int(np.argmax(size[1:])) + 1; loose = (lab > 0) & (lab != big) & (yy > y)
    return c, np.where(grow(loose, 1) & (lab != big), 0, a)

CLIPS = [   # name, sheet, row, columns, anchor: f face, c centre of mass, x given; dx dy
    ("IDLE", A, 0, range(0, 9), "f", 0, 114), ("WALK", A, 1, range(1, 10), "f", -7, 105), ("RUN", A, 2, range(1, 10), "f", -26, 93),
    ("CROUCH", A, 3, (0, 1), "c", 0, 0), ("RISE", A, 3, (2,), "c", 0, 0), ("AIR", A, 3, (3, 4, 5, 6), "c", 0, 0), ("LAND", A, 3, (7, 8, 9), "c", 0, 0),
    ("CAST", A, 4, (0, 1, 2, 8), "f", 0, 0), ("FLOAT", A, 4, (3, 4, 5, 6, 7), "f", 0, 0), ("JOY", A, 4, (9,), "f", 0, 0),
    ("CRAWL", B, 0, range(0, 9), "c", 0, 0), ("SLIDE", B, 1, range(0, 9), "c", 0, 0), ("ROLL", B, 2, range(0, 9), "c", 0, 0),
    ("FLIP", B, 3, range(0, 9), "c", 0, 0), ("CLIMB", B, 4, range(0, 9), "x", 108, 168)]

def frames():
    out = []
    for name, sheet, row, cols, how, dx, dy in CLIPS:
        for col in cols:
            up = 7 if sheet is A and row == 3 else 0; floor = (FLOOR_A if sheet is A else FLOOR_B)[row][col]
            c, a = key(cell(sheet, row, col, SRC, up))
            if up:                                  # what is left of the row above: pieces that do not reach further down
                lab, size = pieces(a > 0.1); deep = np.zeros(len(size), bool); deep[np.unique(lab[up + 8:])] = True
                a = np.where(deep[lab] & (np.arange(a.shape[0])[:, None] > 1), a, 0)
            if name in ("WALK", "RUN"): c, a = no_legs(c, a, 121 if name == "WALK" else 113, *((30, 175) if name == "WALK" else (0, 175)))
            if name == "WALK": a[152:] = 0
            elif name == "RUN": a[148:] = 0
            elif name == "CLIMB": c, a = no_trunk(c, a, 118 if col < 8 else 111, -0.11)
            elif name == "ROLL" and 1 <= col <= 5: c, a = no_floor_round(c, a, floor)
            elif floor: c, a = no_floor(c, a, floor)
            m = a > 0.5; m &= c.max(2) < 150; y, x = np.nonzero(m)
            fx, fy = face(c, a) if how == "f" else (0, 0)
            if how == "f": ax, ay = fx + dx, (fy + dy if dy else floor or 181)
            elif how == "c": ax, ay = x.mean(), floor or (180 if up else 150)
            else: ax, ay = dx, dy
            if name in ("RISE", "AIR"): ay = y.max() + 2               # in the air: the lowest foot
            if name == "FLIP" and col < 8: ay = y.mean() + 62; ax = x.mean()
            lab, size = pieces(a > 0.1); a = np.where((size[lab] < 4) & (lab > 0), 0, a)          # dust
            new = np.zeros((BOX, BOX, 4)); h, w = a.shape; X, Y = BOX // 2 - int(round(ax)), BOX - 60 - int(round(ay))     # aligned in a box
            new[Y:Y + h, X:X + w] = np.dstack([c / 255 * a[..., None], a])
            if name in TWEENED:
                f = np.array(face(c, a)) + (X, Y)
                if col != cols[0]: out.append((name, tween.between(last, new, f - lastf)))
                lastf = f
            out.append((name, new)); last = new
    return [crop(*f) for f in out]

BOX = 320
TWEENED = ("AIR", "CAST", "FLOAT", "CRAWL", "SLIDE", "CLIMB", "LAND")       # what moves slowly gets a picture in between
def crop(name, p):
    a = p[..., 3]; yy, xx = np.nonzero(a > 0.03); x0, x1, y0, y1 = xx.min(), xx.max() + 1, yy.min(), yy.max() + 1
    c = np.where(a[..., None] > 0.004, p[..., :3] / np.maximum(a[..., None], 0.004), 0) * 255
    return name, c[y0:y1, x0:x1], a[y0:y1, x0:x1], BOX // 2 - x0, BOX - 60 - y0

def atlas(fr, width=1600, gap=2):
    x = y = gap; row = 0; pos = {}
    for i in sorted(range(len(fr)), key=lambda i: -fr[i][2].shape[0]):
        h, w = fr[i][2].shape
        if x + w + gap > width: x = gap; y += row + gap; row = 0
        pos[i] = (x, y); x += w + gap; row = max(row, h)
    C = np.zeros((y + row + gap, width, 3)); Al = np.zeros((y + row + gap, width))
    for i, (px, py) in pos.items(): h, w = fr[i][2].shape; C[py:py + h, px:px + w] = fr[i][1]; Al[py:py + h, px:px + w] = fr[i][2]
    save("sprite.png", C, Al); return pos

def write_table(fr, pos):
    first = {}; count = {}
    for i, f in enumerate(fr): first.setdefault(f[0], i); count[f[0]] = count.get(f[0], 0) + 1
    L = ["; frames.gbas -- made by tools\\make_art.py: the frames in art\\sprite.png", "frames_at:\t\t; x, y, width, height, anchor"]
    for i, f in enumerate(fr):
        h, w = f[2].shape; L.append("DATA %d, %d, %d, %d, %.1f, %.1f%s" % (*pos[i], w, h, f[3], f[4], "\t; " + f[0] if first[f[0]] == i else ""))
    L.append("clips_at:\t\t; first frame, number of frames"); L += ["DATA %d, %d\t; %s" % (first[c[0]], count[c[0]], c[0]) for c in CLIPS]
    open(os.path.join(ART, "frames.gbas"), "w", newline="\r\n").write("\n".join(L) + "\n")
    print("CONST FRAMES = %d, CLIPS = %d" % (len(fr), len(CLIPS))); print("CONST " + ", ".join("C_%s = %d" % (c[0], i) for i, c in enumerate(CLIPS)))

# ---- the legs, from the large figure of the reference sheet

def legs():
    s = load("reference.png")[480:640, 190:260]; c, a = key(s); hi = c.max(2); lo = c.min(2)
    bark = (a > 0.3) & ((hi < 150) & (hi - lo < 95) & (c[..., 2] < c[..., 0] + 26)); lab, size = pieces(bark); bark = (size[lab] > 300) & (lab > 0)
    m = grow(grow(bark, 2), -2); a = np.where(m, np.maximum(a, 0.9 * bark), np.where(grow(m, 1), a * 0.5, 0))
    yy, xx = np.mgrid[:160, :70]; a = np.where((yy > 146) | ((yy > 122) & (hi - lo > 70)), 0, a)
    parts = [(12, 22, 52, 78), (8, 56, 60, 124), (10, 112, 64, 148)]        # thigh, shin, foot: x0 y0 x1 y1
    C = np.zeros((72, 180, 3)); Al = np.zeros((72, 180))
    for i, (x0, y0, x1, y1) in enumerate(parts):
        p = a[y0:y1, x0:x1].copy(); h, w = p.shape; t = np.arange(h)[:, None] / h
        if i == 0: p = p * (np.abs(np.arange(w)[None, :] - 11) < 11)        # no leaves
        if i < 2: p = p * np.clip((1 - t) * 12, 0, 1)
        C[2:2 + h, 60 * i + 2:60 * i + 2 + w] = c[y0:y1, x0:x1]; Al[2:2 + h, 60 * i + 2:60 * i + 2 + w] = p
    save("legs.png", C, Al)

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
    # the portrait
    c, a = key(load("reference.png")[728:1062, 1216:1422]); h, w = a.shape; yy, xx = np.mgrid[:h, :w]
    save("portrait.png", c, a * np.clip(np.minimum(np.minimum(yy / 14, (h - 1 - yy) / 40), np.minimum(xx / 12, (w - 1 - xx) / 12)), 0, 1))

if __name__ == "__main__":
    fr = frames(); write_table(fr, atlas(fr)); legs(); dabs(); surroundings()
    for f in sorted(os.listdir(ART)): print("%9d %s" % (os.path.getsize(os.path.join(ART, f)), f))
