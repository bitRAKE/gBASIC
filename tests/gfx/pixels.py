# pixels.py [-n scenes] [-s seed] [--no-layers] [backend[:gpu] ...] -- every pixel, against a software renderer
#	backends: opengl vulkan dx12 webgl	gpu: the number for GBASIC_GPU
#	FASM2 = directory of fasm2, EDGE = a Chromium browser, FONT = a TrueType font
#	VK_LAYER_PATH = directory of the Vulkan validation layer, found through VULKAN_SDK or
#	the registry otherwise
#
#	Random scenes are drawn by each back-end and here; POINT reads the result back. Nothing
#	is shown: without FLIP the window stays hidden.
#
#	The debug layers are on: validation and synchronization validation for Vulkan, the debug
#	layer of Direct3D 12, a debug context for OpenGL. Anything a program prints that is not
#	one of its pixels counts as a message, and a message is a failure. A layer that says
#	nothing proves nothing, so before anything else mistakes are planted for each back-end,
#	and they have to be reported.
import argparse, math, os, random, struct, subprocess, sys, tempfile, zlib
import numpy as np

W, H = 64, 48
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.abspath(os.path.join(here, "..", ".."))
fasm2 = os.environ.get("FASM2") or sys.exit("set FASM2 to the directory of fasm2")
if fasm2[0] == "/": fasm2 = fasm2[1] + ":" + fasm2[2:]
edge = os.environ.get("EDGE", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")
FONT = os.environ.get("FONT", r"C:\Windows\Fonts\arial.ttf")

# ---- the software renderer: linear light, premultiplied, doubles

def linear(v): return -linear(-v) if v < 0 else v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
def encode(v):
    v = np.clip(v, 0, 1)
    return np.where(v <= 0.0031308, v * 12.92, 1.055 * v ** (1 / 2.4) - 0.055)

def edge_distance(x, y, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = np.clip(((x - ax) * dx + (y - ay) * dy) / max(dx * dx + dy * dy, 1e-12), 0, 1)
    return np.hypot(x - ax - dx * t, y - ay - dy * t)

def box_distance(x, y, x0, y0, x1, y1, r):
    hx, hy = (x1 - x0) / 2, (y1 - y0) / 2; r = min(r, hx, hy)
    qx, qy = abs(x - x0 - hx) - hx + r, abs(y - y0 - hy) - hy + r
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r

def triangle_distance(x, y, ax, ay, bx, by, cx, cy):
    m = np.minimum(np.minimum(edge_distance(x, y, ax, ay, bx, by), edge_distance(x, y, bx, by, cx, cy)), edge_distance(x, y, cx, cy, ax, ay))
    s = [(bx - ax) * (y - ay) - (by - ay) * (x - ax), (cx - bx) * (y - by) - (cy - by) * (x - bx), (ax - cx) * (y - cy) - (ay - cy) * (x - cx)]
    inside = ((s[0] >= 0) & (s[1] >= 0) & (s[2] >= 0)) | ((s[0] <= 0) & (s[1] <= 0) & (s[2] <= 0))
    return np.where(inside, -m, m)

def crossings(p0, p1, p2, q0, q1, q2, scale):
    """curve with p across the ray and q along it -> sum of crossings, weight (arrays)"""
    code = 0x2E74 >> ((p0 > 0) * 2 + (p1 > 0) * 4 + (p2 > 0) * 8) & 3
    a, b = p0 - 2 * p1 + p2, p0 - p1
    with np.errstate(all="ignore"):
        d = np.sqrt(np.maximum(b * b - a * p0, 0)); flat = abs(a) < 0.25
        t1 = np.where(flat, p0 / (2 * b), (b - d) / a); t2 = np.where(flat, p0 / (2 * b), (b + d) / a)
        f = lambda t: (((q0 - 2 * q1 + q2) * t - 2 * (q0 - q1)) * t + q0) * scale
        x1, x2 = f(t1), f(t2)
    one, two = (code & 1) != 0, code > 1
    s = np.where(one, np.clip(x1 + 0.5, 0, 1), 0) - np.where(two, np.clip(x2 + 0.5, 0, 1), 0)
    w = np.maximum(np.where(one, np.clip(1 - abs(x1) * 2, 0, 1), 0), np.where(two, np.clip(1 - abs(x2) * 2, 0, 1), 0))
    return np.nan_to_num(s), np.nan_to_num(w)

class Font:
    """glyphs: character -> advance, box, list of segments or curves; y points down"""
    def __init__(s, kind, upem, ascent, descent, gap, pen): s.kind, s.upem, s.ascent, s.descent, s.gap, s.pen, s.glyphs = kind, upem, ascent, descent, gap, pen, {}

def builtin():
    d = open(os.path.join(root, "basic", "gfx", "fonts", "builtin.bin"), "rb").read()
    f = Font(*struct.unpack_from("<6i", d)); base = 32 + 352 * 16
    for i in range(352):
        first, n, adv, l, t, r, b = struct.unpack_from("<IHhhhhh", d, 32 + 16 * i)
        f.glyphs[32 + i] = adv, (l, t, r, b), [struct.unpack_from("<4h", d, base + 8 * (first + k)) for k in range(n)]
    return f

def truetype(path):
    """a reader of its own, so that the one in the assembler is tested too"""
    d = open(path, "rb").read(); u16 = lambda o: struct.unpack_from(">H", d, o)[0]; s16 = lambda o: struct.unpack_from(">h", d, o)[0]
    tab = {d[12 + 16 * i:16 + 16 * i]: struct.unpack_from(">I", d, 20 + 16 * i)[0] for i in range(u16(4))}
    head, hhea, loca, glyf, hmtx, cmap = (tab[k] for k in (b"head", b"hhea", b"loca", b"glyf", b"hmtx", b"cmap"))
    long, nh = u16(head + 50), u16(hhea + 34)
    f = Font(7, u16(head + 18), s16(hhea + 4), -s16(hhea + 6), s16(hhea + 8), 0)
    sub = [cmap + struct.unpack_from(">I", d, cmap + 8 + 8 * i)[0] for i in range(u16(cmap + 2))]
    c = [o for o in sub if u16(o) == 4][-1]; n = u16(c + 6) // 2; chars = {}
    for i in range(n):
        end, start, delta, ro = u16(c + 14 + 2 * i), u16(c + 16 + 2 * n + 2 * i), u16(c + 16 + 4 * n + 2 * i), u16(c + 16 + 6 * n + 2 * i)
        for ch in range(max(start, 32), min(end, 383) + 1):
            g = u16(c + 16 + 6 * n + 2 * i + ro + 2 * (ch - start)) if ro else ch
            chars[ch] = g + delta & 0xFFFF if g or not ro else 0
    where = lambda g: struct.unpack_from(">II", d, loca + 4 * g) if long else tuple(2 * v for v in struct.unpack_from(">HH", d, loca + 2 * g))
    def outline(g):
        a, b = where(g); o = glyf + a
        if a == b: return []
        k = s16(o)
        if k < 0:
            out, p, more = [], o + 10, True
            while more:
                fl, part = u16(p), u16(p + 2); p += 4; more = fl & 32
                if fl & 1: x, y = s16(p), s16(p + 2); p += 4
                else: x, y = struct.unpack_from(">bb", d, p); p += 2
                m = [1, 0, 0, 1]; q = lambda i: s16(p + 2 * i) / 16384
                if fl & 8: m = [q(0), 0, 0, q(0)]; p += 2
                elif fl & 64: m = [q(0), 0, 0, q(1)]; p += 4
                elif fl & 128: m = [q(0), q(1), q(2), q(3)]; p += 8
                out += [[(px * m[0] + py * m[2] + x, px * m[1] + py * m[3] + y, on) for px, py, on in cont] for cont in outline(part)]
            return out
        ends = [u16(o + 10 + 2 * i) for i in range(k)]; p = o + 10 + 2 * k; p += 2 + u16(p); n = ends[-1] + 1; flags = []
        while len(flags) < n:
            fl = d[p]; p += 1; flags.append(fl)
            if fl & 8: flags += [fl] * d[p]; p += 1
        axes = []
        for short, same in ((2, 16), (4, 32)):
            v, l = 0, []
            for fl in flags[:n]:
                if fl & short: v += d[p] if fl & same else -d[p]; p += 1
                elif not fl & same: v += s16(p); p += 2
                l.append(v)
            axes.append(l)
        pts = [(x, y, fl & 1) for x, y, fl in zip(*axes, flags)]
        return [pts[a:b + 1] for a, b in zip([0] + [e + 1 for e in ends], ends)]
    for ch in range(32, 384):
        g = chars.get(ch, 0); a, b = where(g); curves = []
        box = (s16(glyf + a + 2), -s16(glyf + a + 8), s16(glyf + a + 6), -s16(glyf + a + 4)) if a != b else (0, 0, 0, 0)
        for pts in outline(g):
            if len(pts) < 2: continue
            full = []
            for i, p in enumerate(pts):
                q = pts[(i + 1) % len(pts)]; full.append(p)
                if not p[2] and not q[2]: full.append(((p[0] + q[0]) / 2, (p[1] + q[1]) / 2, 1))
            s = next(i for i, p in enumerate(full) if p[2]); full = full[s:] + full[:s]; i = 0
            while i < len(full):
                p = full[i]; q = full[(i + 1) % len(full)]
                if q[2]: r, q, i = q, ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2, 0), i + 1
                else: r, i = full[(i + 2) % len(full)], i + 2
                if (p[0], p[1]) != (r[0], r[1]) or (q[0], q[1]) != (p[0], p[1]): curves.append((p[0], -p[1], q[0], -q[1], r[0], -r[1]))
        f.glyphs[ch] = u16(hmtx + 4 * min(g, nh - 1)), box, curves
    return f

# SHARP reads a texel or its neighbour; where the place lies on the border between them, a last
# bit decides. Such pixels are not compared, nor is what was drawn from them: Renderer.unsure
class State:
    def __init__(s): s.ink, s.m, s.t, s.clip, s.font, s.size, s.blend, s.smooth, s.target = (1, 1, 1, 1), (1, 0, 0, 1), (0, 0), (-1e9, -1e9, 1e9, 1e9), 0, 16, 0, True, 0
    def copy(s): c = State(); c.__dict__.update(s.__dict__); return c

class Renderer:
    def __init__(s, fonts):
        s.images = [np.zeros((H, W, 4))]; s.images[0][..., 3] = 1; s.S, s.stack, s.fonts = State(), [], fonts
        s.unsure = [np.zeros((H, W), bool)]
    def paint(s, cover, color=None, texture=None):
        """cover(x, y, scale, inverse) in local coordinates"""
        S = s.S; to = s.images[S.target]; h, w = to.shape[:2]
        fy, fx = np.mgrid[0:h, 0:w] + 0.5
        a, b, c, d = S.m; det = a * d - b * c
        if det == 0: return
        inv = (d / det, -b / det, -c / det, a / det); dx, dy = fx - S.t[0], fy - S.t[1]
        x, y = inv[0] * dx + inv[2] * dy, inv[1] * dx + inv[3] * dy; scale = math.sqrt(abs(det))
        k = cover(x, y, scale) * ((fx >= S.clip[0]) & (fy >= S.clip[1]) & (fx <= S.clip[2]) & (fy <= S.clip[3]))
        r, g, bl, al = color or S.ink
        s.doubt = np.zeros((h, w), bool)
        src = np.array([r * al, g * al, bl * al, al]) * np.ones((h, w, 4)) if texture is None else texture(x, y, inv) * al
        if texture: s.unsure[S.target] |= s.doubt & (k > 0)
        src = src * k[..., None]; sa = src[..., 3:4]; new = to.copy()
        if S.blend == 0: new = src + to * (1 - sa)
        elif S.blend == 1: new[..., :3] = src[..., :3] + to[..., :3]
        elif S.blend == 2: new[..., :3] = src[..., :3] * to[..., :3] + to[..., :3] * (1 - sa[..., :])
        elif S.blend == 3: new[..., :3] = src[..., :3] + to[..., :3] * (1 - src[..., :3]); new[..., 3:] = sa + to[..., 3:] * (1 - sa)
        else: new = to * (1 - sa)
        s.images[S.target] = new
    def shape(s, distance): s.paint(lambda x, y, k: np.clip(0.5 - distance(x, y) * k, 0, 1))
    # statements
    def color(s, r, g, b, a=1): s.S.ink = (linear(r), linear(g), linear(b), min(max(a, 0), 1))
    def clear(s, r, g, b, a=1): s.images[s.S.target][...] = (linear(r) * a, linear(g) * a, linear(b) * a, a)
    def erase(s): s.images[s.S.target][...] = (0, 0, 0, 0 if s.S.target else 1)
    def pset(s, x, y): x, y = math.floor(x), math.floor(y); s.shape(lambda X, Y: box_distance(X, Y, x, y, x + 1, y + 1, 0))
    def line(s, a, b, c, d, w): s.shape(lambda X, Y: edge_distance(X, Y, a + .5, b + .5, c + .5, d + .5) - w / 2)
    def rect(s, x, y, w, h, r): s.shape(lambda X, Y: box_distance(X, Y, x, y, x + w, y + h, r))
    def disc(s, a, b, r): s.shape(lambda X, Y: np.hypot(X - a - .5, Y - b - .5) - r - .5)
    def ring(s, a, b, r, w): s.shape(lambda X, Y: abs(np.hypot(X - a - .5, Y - b - .5) - r) - w / 2)
    def triangle(s, *p): s.shape(lambda X, Y: triangle_distance(X, Y, *p))
    def blend(s, n): s.S.blend = n
    def smooth(s, v): s.S.smooth = v
    def target(s, n): s.S.target = n
    def clip(s, x, y, w, h): c = s.S.clip; s.S.clip = (max(c[0], x), max(c[1], y), min(c[2], x + w), min(c[3], y + h))
    def noclip(s): s.S.clip = State().clip
    def push(s): s.stack.append(s.S.copy())
    def pop(s): s.S = s.stack.pop()
    def translate(s, x, y): m = s.S.m; s.S.t = (s.S.t[0] + m[0] * x + m[2] * y, s.S.t[1] + m[1] * x + m[3] * y)
    def rotate(s, a): m = s.S.m; c, n = math.cos(a), math.sin(a); s.S.m = (m[0] * c + m[2] * n, m[1] * c + m[3] * n, m[2] * c - m[0] * n, m[3] * c - m[1] * n)
    def scale(s, x, y): m = s.S.m; s.S.m = (m[0] * x, m[1] * x, m[2] * y, m[3] * y)
    def font(s, n, size): s.S.font, s.S.size = n, size
    def new(s, pixels): s.images.append(pixels); s.unsure.append(np.zeros(pixels.shape[:2], bool))
    def text(s, x, y, t):
        f = s.fonts[s.S.font]; k = s.S.size / f.upem; pen = max(f.pen * k, 0.55) if f.kind == 6 else 0
        px, py = x, y + f.ascent * k
        for ch in t:
            if ch == "\n": px = x; py += (f.ascent + f.descent + f.gap) * k; continue
            adv, _, parts = f.glyphs[ord(ch)]
            if parts and f.kind == 6:
                def d(X, Y):
                    m = np.full(X.shape, 1e9)
                    for p in parts: m = np.minimum(m, edge_distance((X - px) / k, (Y - py) / k, *p))
                    return m * k - pen
                s.shape(d)
            elif parts:
                def cover(X, Y, scale):
                    x, y = (X - px) / k, (Y - py) / k; h, v, hw, vw = 0, 0, np.zeros(X.shape), np.zeros(X.shape)
                    for x0, y0, x1, y1, x2, y2 in parts:
                        a, w = crossings(y0 - y, y1 - y, y2 - y, x0 - x, x1 - x, x2 - x, scale * k); h = h + a; hw = np.maximum(hw, w)
                        a, w = crossings(x0 - x, x1 - x, x2 - x, y0 - y, y1 - y, y2 - y, scale * k); v = v + a; vw = np.maximum(vw, w)
                    h, v = abs(h), abs(v)
                    inside = np.maximum((h * hw + v * vw) / np.maximum(hw + vw, 1 / 65536), np.minimum(h, v))
                    _, (l, t, r, b), _ = f.glyphs[ord(ch)]; g = 1 / (scale * k)      # nothing is drawn far outside the box
                    return np.clip(inside, 0, 1) * ((x >= l - g) & (x <= r + g) & (y >= t - g) & (y <= b + g))
                s.paint(cover)
            px += adv * k
    def width(s, t): f = s.fonts[s.S.font]; return max(sum(f.glyphs[ord(c)][0] for c in l) for l in t.split("\n")) * s.S.size / f.upem
    def draw(s, n, x, y, w=None, h=None, sx=0, sy=0, sw=None, sh=None):
        im = s.images[n]; ih, iw = im.shape[:2]
        if w is None: w, h = iw, ih
        if sw is None: sw, sh = iw, ih
        smooth = s.S.smooth; kx, ky = sw / w, sh / h
        lo = (math.floor(min(sx, sx + sw)), math.floor(min(sy, sy + sh))); hi = (math.ceil(max(sx, sx + sw)) - 1, math.ceil(max(sy, sy + sh)) - 1)
        def fetch(i, j):                                    # outside of the image there is nothing
            i, j = np.clip(i, lo[0], hi[0]).astype(int), np.clip(j, lo[1], hi[1]).astype(int)
            ok = (i >= 0) & (j >= 0) & (i < iw) & (j < ih)
            return im[np.clip(j, 0, ih - 1), np.clip(i, 0, iw - 1)] * ok[..., None]
        def bilinear(u, v):
            i, j = np.floor(u - .5), np.floor(v - .5); f, g = (u - .5 - i)[..., None], (v - .5 - j)[..., None]
            return (fetch(i, j) * (1 - f) + fetch(i + 1, j) * f) * (1 - g) + (fetch(i, j + 1) * (1 - f) + fetch(i + 1, j + 1) * f) * g
        def texture(X, Y, inv):
            u, v = sx + (X - x) * kx, sy + (Y - y) * ky
            near = (abs(u - np.round(u)) < 1e-3) | (abs(v - np.round(v)) < 1e-3)
            doubt = s.unsure[s.S.target]
            if s.unsure[n].any():                           # of the source: its place here, or everything
                plain = (w, h, sw, sh) == (iw, ih, iw, ih) and abs(np.array(inv) - (1, 0, 0, 1)).max() == 0 and x == y == s.S.t[0] == s.S.t[1] == 0
                s.doubt = s.unsure[n].copy() if plain and s.unsure[n].shape == doubt.shape else np.ones(doubt.shape, bool)
            if not smooth: s.doubt = s.doubt | near; return fetch(np.floor(u), np.floor(v))
            dx, dy = (inv[0] * kx, inv[1] * ky), (inv[2] * kx, inv[3] * ky)
            nx, ny = (int(min(max(math.ceil(math.hypot(*d) - 0.01), 1), 8)) for d in (dx, dy))
            return sum(bilinear(u + dx[0] * ((i + .5) / nx - .5) + dy[0] * ((j + .5) / ny - .5), v + dx[1] * ((i + .5) / nx - .5) + dy[1] * ((j + .5) / ny - .5))
                       for i in range(nx) for j in range(ny)) / (nx * ny)
        x0, x1, y0, y1 = min(x, x + w), max(x, x + w), min(y, y + h), max(y, y + h)
        s.paint(lambda X, Y, k: np.clip(0.5 - box_distance(X, Y, x0, y0, x1, y1, 0) * k, 0, 1), (1, 1, 1, s.S.ink[3]), texture)
    def result(s, n=0): return np.floor(encode(s.images[n][..., :3]) * 255 + 0.5).astype(int)

def png(path, rgba):
    h, w = rgba.shape[:2]; part = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    raw = b"".join(b"\0" + rgba[y].tobytes() for y in range(h))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + part(b"IDAT", zlib.compress(raw)) + part(b"IEND", b""))

# ---- scenes

def scene(seed, tmp, fonts):
    R = random.Random(seed); c = Renderer(fonts); L = ["SCREEN %d, %d" % (W, H)]
    X = lambda: R.choice([R.randint(-8, W + 8), R.randint(-32, 4 * W + 32) / 4])
    Y = lambda: R.choice([R.randint(-8, H + 8), R.randint(-32, 4 * H + 32) / 4])
    u = lambda: R.choice([0, 1, 0.25, R.randint(0, 255) / 255])
    def say(word, call, *a):
        L.append((word + " " + ", ".join('"%s"' % v if isinstance(v, str) else "%.9g" % v for v in a)).rstrip()); call(*a)
    # an image that is part of the program, an empty one to draw to
    iw, ih = R.randint(1, 24), R.randint(1, 24); raw = np.frombuffer(R.randbytes(iw * ih * 4), np.uint8).reshape(ih, iw, 4).copy()
    raw[..., 3] = [[R.choice([255, 255, 255, 0, v]) for v in row] for row in raw[..., 3]]
    png(os.path.join(tmp, "s%d.png" % seed), raw)
    L.append('pic%% = IMAGE("s%d.png") : layer%% = IMAGE(%d, %d) : face%% = FONT("%s")' % (seed, W, H, FONT))
    a = raw[..., 3:] / 255; c.new(np.concatenate([np.vectorize(linear)(raw[..., :3] / 255) * a, a], 2)); c.new(np.zeros((H, W, 4)))
    say("CLEAR", c.clear, u(), u(), u()); depth = 0
    for _ in range(R.randint(1, 25)):
        if R.random() < 0.7: say("COLOR", c.color, u(), u(), u(), R.choice([1, 1, 1, 0.5, 0.25]))
        k = R.randrange(26)
        if k < 2: say("PSET", c.pset, X(), Y())
        elif k < 4: say("LINE", c.line, X(), Y(), X(), Y(), R.choice([1, 1, 2, 3.5, 0.5]))
        elif k < 6: say("RECT", c.rect, X(), Y(), R.choice([1, 5, 12.5, 30]), R.choice([1, 4, 9.25, 20]), R.choice([0, 0, 2, 50]))
        elif k < 8: say("DISC", c.disc, X(), Y(), R.choice([0, 1, 3, 7.5, 20]))
        elif k < 10: say("CIRCLE", c.ring, X(), Y(), R.choice([1, 4, 9.5, 25]), R.choice([1, 1, 2.5, 6]))
        elif k < 11: say("TRIANGLE", c.triangle, X(), Y(), X(), Y(), X(), Y())
        elif k < 13:
            say("FONT", c.font, R.choice([0, 1]), R.choice([9, 16, 23.5, 40])); say("TEXT", c.text, X(), Y(), "".join(R.choice("gBASIC&%@Qéß 0(.") for _ in range(R.randint(1, 4))))
        elif k < 16:
            say(*R.choice([("SMOOTH", lambda: c.smooth(True)), ("SHARP", lambda: c.smooth(False))]))
            n = R.choice([1, 2]); n = 1 if n == c.S.target else n
            v = [R.choice([R.randint(-8, W), R.randint(-32, 4 * W) / 4 + 1 / 16]), R.choice([R.randint(-8, H), R.randint(-32, 4 * H) / 4 + 1 / 16])]
            if R.random() < 0.7: v += [R.choice([iw, 2 * iw, 7.5, 40, -20]), R.choice([ih, 3 * ih, 5, 30, -12])]
            if len(v) > 2 and R.random() < 0.6:
                mw, mh = (iw, ih) if n == 1 else (W, H); x0, y0 = R.randrange(mw), R.randrange(mh); v += [x0, y0, R.randint(1, mw - x0), R.randint(1, mh - y0)]
            L.append("DRAW %s, %s" % (["", "pic%", "layer%"][n], ", ".join("%.9g" % q for q in v))); c.draw(n, *v)
        elif k < 17: n = R.randrange(5); L.append("BLEND " + ["ALPHA", "ADD", "MULTIPLY", "SCREEN", "ERASE"][n]); c.blend(n)
        elif k < 18:
            n = R.choice([0, 2]); L.append("TARGET layer%" if n else "TARGET"); c.target(n)
        elif k < 19:
            if R.random() < 0.3: say("CLIP", c.noclip)
            for _ in range(R.choice([0, 1, 2, 2])):         # one inside the other
                say("CLIP", c.clip, R.randint(-4, W // 2), R.randint(-4, H // 2), R.randint(8, W), R.randint(8, H)); say("DISC", c.disc, X(), Y(), 30)
        elif k < 20 and depth < 5: say("PUSH", c.push); depth += 1
        elif k < 21 and depth: say("POP", c.pop); depth -= 1
        elif k < 22: say("TRANSLATE", c.translate, R.randint(-20, 20), R.choice([R.randint(-10, 10), R.randint(-40, 40) / 4 + 1 / 32]))
        elif k < 23: say("ROTATE", c.rotate, R.choice([math.pi / 2, R.random() * 6.28]))
        elif k < 24: s = R.choice([0.5, 2, 1.25, 0.8]); say("SCALE", c.scale, s, s * R.choice([1, 1, -1, 1.5]))
        elif R.random() < 0.3: say("CLEAR", c.clear, u(), u(), u(), *R.choice([[], [0.5]])) if R.random() < 0.6 else say("CLEAR", c.erase)
        else: L.append('IF POINT(1, 1) < 0 THEN PRINT "BAD"')           # a submission in between
    # the layer, over what is there; then the canvas
    L += ["TARGET : CLIP : BLEND ALPHA"]
    while depth: say("POP", c.pop); depth -= 1
    L += ["TARGET : CLIP : BLEND ALPHA"]; c.target(0); c.noclip(); c.blend(0)
    say("COLOR", c.color, 1, 1, 1); say("SHARP", lambda: c.smooth(False)); L.append("DRAW layer%, 0, 0"); c.draw(2, 0, 0)
    say("FONT", c.font, 1, 20); w1 = c.width("Width é"); say("FONT", c.font, 0, 20); w0 = c.width("Width é")
    L += ['IF ABS(TEXTWIDTH("Width é") - %.6f) > 0.001 THEN PRINT "BAD width"' % w0, 'FONT face%%, 20 : IF ABS(TEXTWIDTH("Width é") - %.6f) > 0.001 THEN PRINT "BAD width"' % w1,
          'IF IMAGEWIDTH(pic%%) <> %d OR IMAGEHEIGHT(pic%%) <> %d THEN PRINT "BAD size"' % (iw, ih)]
    L += ["FOR y%% = 0 TO %d" % (H - 1), "FOR x%% = 0 TO %d : PRINT POINT(x%%, y%%), \" \", : NEXT" % (W - 1), "PRINT", "NEXT", 'PRINT "@", GPU$']
    return "\n".join(L) + "\n", c.result(), c.unsure[0]

# ---- running

PLANTED = {     # what is wrong, the code that does it, a word of the message that has to come
    "vulkan": [("wrong structure type", "vk vkCreateSemaphore, [vk.device], addr vk.pool_info, 0, addr vk.result", "VUID-VkSemaphoreCreateInfo-sType"),
               ("two writes without a barrier", """call gfx.vk_begin_once
	vk vkCmdClearColorImage, [vk.cb], [vk.images], 1, addr vk.nothing, 1, addr vk.whole
	vk vkCmdClearColorImage, [vk.cb], [vk.images], 1, addr vk.nothing, 1, addr vk.whole
	call gfx.vk_end_once""", "SYNC-HAZARD-WRITE-AFTER-WRITE")],
    "dx12": [("a closed command list is closed", "com [dx.list], 9", "closed command list")],
    "opengl": [("no such capability", "api glEnable, 1234h", "GL_INVALID_ENUM")],
    "webgl": [],
}

def planted(code):
    return "SCREEN 16, 16\nASM\nnamespace BASIC.native\n	push rbp\n	mov rbp,rsp\n	and rsp,-16\n	sub rsp,128\n	%s\n	mov rsp,rbp\n	pop rbp\nend namespace\nEND ASM\nPRINT POINT(1, 1)\n" % code

def assemble(backend, src, out, layers):
    target = "wasm" if backend == "webgl" else "x64"
    debug = ["-i", "GFX_DEBUG = 1"] if layers and target == "x64" else []
    r = subprocess.run([fasm2 + "/fasmg.exe", "-e4", "-iInclude('fasm2.inc')", *debug, "-i", "include 'basic/%s.g'" % target,
                        "-i", "include 'basic/gfx/%s.g'" % backend, "-i", "include 'basic/basic.g'", src, out],
                       env=dict(os.environ, INCLUDE=fasm2 + "/include;" + root), capture_output=True, text=True)
    if r.returncode: sys.exit("%s does not assemble:\n%s" % (src, (r.stdout + r.stderr)[-900:]))

def layer_path():
    if "VK_LAYER_PATH" in os.environ: return os.environ["VK_LAYER_PATH"]
    if "VULKAN_SDK" in os.environ: return os.path.join(os.environ["VULKAN_SDK"], "Bin")
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Khronos\Vulkan\ExplicitLayers") as k:
            return os.path.dirname(winreg.EnumValue(k, 0)[0])
    except OSError: return None

def run(backend, gpu, exe, layers):
    cmd = [sys.executable, os.path.join(root, "tests", "wasmrun.py"), edge, exe, "/dev/null"] if backend == "webgl" else [exe]
    env = dict(os.environ)
    if gpu is not None: env["GBASIC_GPU"] = gpu
    if backend == "vulkan" and layers:
        path = layer_path()
        if path: env["VK_LAYER_PATH"] = path
        env.update(VK_INSTANCE_LAYERS="VK_LAYER_KHRONOS_validation", VK_LAYER_VALIDATE_SYNC="1")
    r = subprocess.run(cmd, env=env, capture_output=True, timeout=180)
    return r.returncode, (r.stdout + r.stderr).decode("utf-8", "replace").replace("\r", "")

def listening(tmp, which, backend, gpu):
    """are planted mistakes reported?"""
    bad = 0
    for i, (what, code, word) in enumerate(PLANTED[backend]):
        src, exe = os.path.join(tmp, "planted.gbas"), os.path.join(tmp, "planted_%s%d.exe" % (backend, i))
        open(src, "w", newline="\n").write(planted(code))
        if not os.path.exists(exe): assemble(backend, src, exe, True)
        rc, out = run(backend, gpu, exe, True)
        if word not in out: print("FAIL  %s: the debug layer did not report a planted mistake (%s): %s" % (which, what, out[-300:])); bad += 1
    return bad

def main():
    a = argparse.ArgumentParser(); a.add_argument("-n", type=int, default=10); a.add_argument("-s", type=int, default=1)
    a.add_argument("--no-layers", action="store_true"); a.add_argument("-k", metavar="DIR", help="keep the files there")
    a.add_argument("backends", nargs="*", default=["opengl", "vulkan", "dx12", "webgl"]); a = a.parse_args()
    bad = 0; doubts = 0; device = {}; worst = {}; inexact = {}; messages = {}; layers = not a.no_layers; fonts = [builtin(), truetype(FONT)]
    if a.k: os.makedirs(a.k, exist_ok=True)
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        tmp = a.k or tmp
        if layers:
            for which in a.backends: backend, _, gpu = which.partition(":"); bad += listening(tmp, which, backend, gpu or None)
            if not bad and any(PLANTED[w.partition(":")[0]] for w in a.backends): print("every planted mistake was reported: %s" % ", ".join(w for w in a.backends if PLANTED[w.partition(":")[0]]))
        for seed in range(a.s, a.s + a.n):
            text, want, unsure = scene(seed, tmp, fonts); src = os.path.join(tmp, "s%d.gbas" % seed)
            open(src, "w", newline="\n", encoding="utf-8").write(text); built = {}; doubts += int(unsure.sum())
            for which in a.backends:
                backend, _, gpu = which.partition(":")
                if backend not in built:
                    built[backend] = os.path.join(tmp, "%s%d.%s" % (backend, seed, "wasm" if backend == "webgl" else "exe"))
                    assemble(backend, src, built[backend], layers)
                rc, out = run(backend, gpu or None, built[backend], layers)
                lines = [l for l in out.split("\n") if l.strip()]
                rows = [l.split() for l in lines if l[0] in "-0123456789" and len(l.split()) == W]
                other = [l for l in lines if l[0] != "@" and not (l[0] in "-0123456789" and len(l.split()) == W)]
                if other:
                    messages[which] = messages.get(which, 0) + len(other); bad += 1
                    print("FAIL  %s  scene %d says: %s" % (which, seed, "\n\t".join(other[:4])[:900]))
                if rc or len(rows) != H or "@" not in out:
                    print("FAIL  %s  scene %d: rc %d, %s" % (which, seed, rc, out[-200:])); bad += 1; continue
                device[which] = [l for l in lines if l[0] == "@"][0][1:].strip()
                got = np.array(rows, dtype=np.int64); got = np.stack([got >> 16, got >> 8 & 255, got & 255], 2)
                d = abs(got - want).max(2) * ~unsure
                worst[which] = max(worst.get(which, 0), int(d.max())); inexact[which] = inexact.get(which, 0) + int((d > 0).sum())
                if (d > 3).any():
                    y, x = np.argwhere(d > 3)[0]
                    print("FAIL  %s  scene %d: %d pixels, first (%d, %d) is %s, not %s" % (which, seed, (d > 3).sum(), x, y, got[y, x], want[y, x])); bad += 1
    for which in a.backends:
        if which in device: print("%-9s %-60s largest difference %d, %d of %d pixels differ, %d messages" % (which, device[which][:60], worst[which], inexact[which], a.n * W * H, messages.get(which, 0)))
    print("%d scenes on %d back-ends, %d failures, %d pixels not compared" % (a.n, len(a.backends), bad, doubts))
    return bad != 0

if __name__ == "__main__": sys.exit(main())
