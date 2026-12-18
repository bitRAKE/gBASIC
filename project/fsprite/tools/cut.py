# cut.py -- paper becomes transparent: used by make_art.py
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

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
