# cut.py -- the frames of the sheets: paper becomes transparent, the painted floor goes away
#	used by make_art.py
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

A = dict(file="moves-a.png", cols=[8, 170, 332, 497, 658, 824, 992, 1159, 1324, 1489, 1665], rows=[6, 194, 371, 543, 732, 933])
B = dict(file="moves-b.png", cols=[8, 193, 381, 566, 750, 933, 1118, 1300, 1483, 1665], rows=[6, 186, 363, 540, 715, 933])

def grow(m, n):                                     # a mask, n pixels larger (smaller if negative)
    i = Image.fromarray(m.astype(np.uint8) * 255)
    for _ in range(abs(n)): i = i.filter(ImageFilter.MaxFilter(3) if n > 0 else ImageFilter.MinFilter(3))
    return np.asarray(i) > 127

def outside(solid):                                 # what can be reached from the border
    h, w = solid.shape
    i = Image.new("L", (w + 2, h + 2), 0); i.paste(Image.fromarray(solid.astype(np.uint8) * 255), (1, 1))
    ImageDraw.floodfill(i, (0, 0), 128); return np.asarray(i)[1:-1, 1:-1] == 128

def pieces(m):                                      # connected pieces: a number for each pixel, and their sizes
    lab = np.zeros(m.shape, np.int32); n = 0; todo = m.copy(); sizes = [0]; h, w = m.shape
    for y, x in np.argwhere(m):
        if not todo[y, x]: continue
        n += 1; st = [(y, x)]; todo[y, x] = False; k = 0
        while st:
            a, b = st.pop(); lab[a, b] = n; k += 1
            for c in range(max(a - 1, 0), min(a + 2, h)):
                for d in range(max(b - 1, 0), min(b + 2, w)):
                    if todo[c, d]: todo[c, d] = False; st.append((c, d))
        sizes.append(k)
    return lab, np.array(sizes)

def largest(v, n):                                  # the largest value within n pixels
    i = Image.fromarray(np.clip(v, 0, 255).astype(np.uint8))
    for _ in range(n): i = i.filter(ImageFilter.MaxFilter(3))
    return np.asarray(i).astype(np.float32)

def key(rgb, lo=14.0, hi=70.0, windows=True):
    """paper to alpha: straight colour 0..255 and alpha 0..1"""
    rgb = rgb.astype(np.float32); light = rgb.min(2) > 215
    paper = np.array([np.median(rgb[..., c][light]) if light.any() else 250 for c in range(3)], np.float32)
    d = np.maximum((paper - rgb).max(2), 0)
    a = np.clip((d - lo) / (np.maximum(largest(d, 2) * 0.9, hi) - lo), 0, 1)    # a pixel of an edge is compared with the paint next to it
    inside = ~grow(outside(np.clip((d - lo) / (hi - lo), 0, 1) > 0.3), 1)       # what lies within the outlines is opaque,
    hole, size = pieces(inside & (d < 24)); shows = np.isin(hole, np.flatnonzero(size > 3)) & (hole > 0)   # but not where paper shows through
    if not windows: shows[:] = False
    cream = np.zeros(d.shape, bool)
    for n in np.unique(hole[shows]):                                            # a highlight of the face is no window
        m = hole == n; ring = grow(m, 2) & ~m; cream |= m & (np.median(rgb[ring].min(1)) > 165)
    shows &= ~cream
    pale = windows & inside & (rgb.min(2) > 170) & (rgb.max(2) - rgb.min(2) < 24) & (255 - largest(255 - rgb.max(2), 2) < 105) & ~cream
    a = np.where(inside & ~grow(shows, 3) & ~pale, 1, np.where(pale, np.minimum(a, 0.25), a))
    c = np.where(a[..., None] > 0.02, paper + (rgb - paper) / np.maximum(a, 0.02)[..., None], 0)
    return np.clip(c, 0, 255), a

def cell(sheet, r, c, src, up=0):
    i = sheet["img"] if "img" in sheet else np.asarray(Image.open(src + "/" + sheet["file"]).convert("RGB")); sheet["img"] = i
    x0, x1, y0, y1 = sheet["cols"][c] + 2, sheet["cols"][c + 1] - 1, sheet["rows"][r] + 2 - up, sheet["rows"][r + 1] - 1
    s = i[y0:y1, x0:x1].copy()
    if up: s[up - 3:up + 1] = np.linspace(s[up - 4].astype(float), s[up + 1].astype(float), 4).astype(np.uint8)      # the grid line
    return s

# the row the feet stand on, in pixels of the cell; 0: in the air, nothing to take away
FLOOR_A = [[178] * 10, [161] * 10, [158] * 10, [180] * 10, [181] * 10]
FLOOR_B = [[143, 143, 144, 144, 145, 146, 146, 148, 151], [130, 132, 135, 137, 137, 138, 139, 140, 142], [140, 138, 138, 139, 138, 137, 138, 139, 149], [0] * 8 + [155], [0] * 9]

def no_floor(c, a, y, above=9, below=4):
    """takes the strokes of the painted floor away and leaves the feet"""
    h, w = a.shape; r, g, b = c[..., 0], c[..., 1], c[..., 2]; hi = c.max(2); lo = c.min(2)
    band = np.zeros((h, w), bool); band[max(y - above, 0):] = True
    bark = (a > 0.45) & (hi < 125) & (b < r + 14) & (hi - lo < 62)
    feet = bark & band; feet[y + below:] = False
    # only what hangs together with a leg above the band
    legs = bark & ~band; legs[:max(y - above - 14, 0)] = False
    lab, size = pieces(feet | legs); keep = np.unique(lab[legs & (lab > 0)]); feet = np.isin(lab, keep) & (lab > 0) & band
    tall = np.ones((h, w), bool); both = feet | legs                        # a stroke is not as tall as a foot: it is
    for k in range(6): tall &= np.roll(both, -k, 0)                         # part of no column of six pixels
    feet &= np.any([np.roll(tall, k, 0) for k in range(6)], 0)
    feet |= grow(feet, 1) & (a > 0.2) & (hi - lo < 80) & (np.arange(h)[:, None] < y + below)
    over = (a[y - above - 6:y - above] > 0.6).mean(0) > 0.5                  # where a body lies above, it lies on the floor
    under = band & over[None, :] & (np.arange(h)[:, None] < y + 2) & (hi - lo < 120) & (a > 0.3)
    a = np.where(band & ~feet & ~under, 0, a); lab, size = pieces(a > 0.1); loose = (lab > 0) & (size[lab] < 30) & band
    return c, np.where(loose, 0, a)

def no_floor_round(c, a, y):                        # somebody who rolls touches the floor with everything
    h, w = a.shape; yy, xx = np.mgrid[:h, :w]; n = (a[max(y - 40, 0):y - 12] > 0.6).sum(0); cols = np.flatnonzero(n > 12)
    mid, half = (cols[0] + cols[-1]) / 2, max((cols[-1] - cols[0]) / 2, 1)
    low = y + 3 - 26 * np.clip(abs(xx - mid) / half, 0, 2) ** 3             # a rounded underside
    return c, a * np.clip((low - yy) / 2, 0, 1)

def no_trunk(c, a, left, slope):
    """takes the tree away that is climbed on: everything right of a line but what is as dark as the sprite"""
    h, w = a.shape; hi = c.max(2); right = np.arange(w)[None, :] > left + slope * np.arange(h)[:, None]
    limb = (a > 0.5) & (hi < 105) & (~right | (c[..., 0] > c[..., 2] + 5)); lab, size = pieces(limb)
    body = np.unique(lab[limb & ~right]); keep = np.isin(lab, body[body > 0]) & (lab > 0)
    keep = grow(keep & ~(right & (hi > 90)), 1) & (hi < 150)
    a = np.where(right & ~keep, 0, a); lab, size = pieces(a > 0.1)          # and leaves of it that stand alone
    near = np.arange(w)[None, :] > left - 22 + slope * np.arange(h)[:, None]
    loose = np.array([False] + [size[i] < 60 for i in range(1, len(size))])[lab] & near
    return c, np.where(grow(loose, 1) & ~(size[lab] >= 60), 0, a)
