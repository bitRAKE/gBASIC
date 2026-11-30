# pixels.py [-n scenes] [-s seed] [backend[:gpu] ...] -- every pixel, against a software renderer
#	backends: opengl vulkan dx12 webgl	gpu: the number for GBASIC_GPU
#	FASM2 = directory of fasm2, EDGE = a Chromium browser
#	Random scenes are drawn by each back-end and here; POINT reads the result back. Nothing
#	is shown: without FLIP the window stays hidden.
import argparse, math, os, random, subprocess, sys, tempfile

W, H = 48, 32
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.abspath(os.path.join(here, "..", ".."))
fasm2 = os.environ.get("FASM2") or sys.exit("set FASM2 to the directory of fasm2")
if fasm2[0] == "/": fasm2 = fasm2[1] + ":" + fasm2[2:]
edge = os.environ.get("EDGE", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")

def even(v):                                    # as CVTSD2SI
    v = min(max(v, 0.0), 1.0) * 255
    return round(v)

class Canvas:
    def __init__(self): self.p = [[(0, 0, 0)] * W for _ in range(H)]; self.c = (255, 255, 255, 255)
    def cls(self, r, g, b): self.p = [[(even(r), even(g), even(b))] * W for _ in range(H)]
    def color(self, r, g, b, a): self.c = tuple(map(even, (r, g, b, a)))
    def draw(self, distance):
        r, g, b, a = self.c
        for y in range(H):
            for x in range(W):
                cover = min(max(0.5 - distance(x + 0.5, y + 0.5), 0.0), 1.0)
                k = a / 255 * cover
                if k > 0: self.p[y][x] = tuple(int(s * k + d * (1 - k) + 0.5) for s, d in zip((r, g, b), self.p[y][x]))
    def box(self, x0, y0, x1, y1, r):
        hx, hy = (x1 - x0) / 2, (y1 - y0) / 2; r = min(r, hx, hy)
        def d(x, y):
            qx, qy = abs(x - x0 - hx) - hx + r, abs(y - y0 - hy) - hy + r
            return math.hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - r
        self.draw(d)
    @staticmethod
    def edge(x, y, ax, ay, bx, by):
        dx, dy = bx - ax, by - ay
        t = min(max(((x - ax) * dx + (y - ay) * dy) / max(dx * dx + dy * dy, 1e-12), 0), 1)
        return math.hypot(x - ax - dx * t, y - ay - dy * t)
    def pset(self, x, y): x, y = math.floor(x), math.floor(y); self.box(x, y, x + 1, y + 1, 0)
    def line(self, a, b, c, d, w): self.draw(lambda x, y: self.edge(x, y, a + .5, b + .5, c + .5, d + .5) - w / 2)
    def rect(self, x, y, w, h, r): self.box(x, y, x + w, y + h, r)
    def disc(self, a, b, r): self.draw(lambda x, y: math.hypot(x - a - .5, y - b - .5) - r - .5)
    def ring(self, a, b, r, w): self.draw(lambda x, y: abs(math.hypot(x - a - .5, y - b - .5) - r) - w / 2)
    def triangle(self, *p):
        (ax, ay, bx, by, cx, cy) = p
        def d(x, y):
            m = min(self.edge(x, y, ax, ay, bx, by), self.edge(x, y, bx, by, cx, cy), self.edge(x, y, cx, cy, ax, ay))
            s = [(bx - ax) * (y - ay) - (by - ay) * (x - ax), (cx - bx) * (y - by) - (cy - by) * (x - bx), (ax - cx) * (y - cy) - (ay - cy) * (x - cx)]
            return -m if all(v >= 0 for v in s) or all(v <= 0 for v in s) else m
        self.draw(d)

def scene(seed):
    R = random.Random(seed); c = Canvas(); L = ["SCREEN %d, %d" % (W, H)]
    X = lambda: R.choice([R.randint(-8, W + 8), R.randint(-32, 4 * W + 32) / 4])
    Y = lambda: R.choice([R.randint(-8, H + 8), R.randint(-32, 4 * H + 32) / 4])
    u = lambda: R.choice([0, 1, 0.5, R.randint(0, 255) / 255])
    def say(word, call, *a): L.append(word + " " + ", ".join(repr(v) for v in a)); call(*a)
    say("CLS", c.cls, u(), u(), u())
    for _ in range(R.randint(1, 25)):
        if R.random() < 0.8: say("COLOR", c.color, u(), u(), u(), R.choice([1, 1, 1, 0.5, 0.25]))
        k = R.randrange(12)
        if k < 2: say("PSET", c.pset, X(), Y())
        elif k < 4: say("LINE", c.line, X(), Y(), X(), Y(), R.choice([1, 1, 2, 3.5, 0.5]))
        elif k < 6: say("RECT", c.rect, X(), Y(), R.choice([1, 5, 12.5, 30]), R.choice([1, 4, 9.25, 20]), R.choice([0, 0, 2, 50]))
        elif k < 8: say("DISC", c.disc, X(), Y(), R.choice([0, 1, 3, 7.5, 20]))
        elif k < 10: say("CIRCLE", c.ring, X(), Y(), R.choice([1, 4, 9.5, 25]), R.choice([1, 1, 2.5, 6]))
        elif k < 11: say("TRIANGLE", c.triangle, X(), Y(), X(), Y(), X(), Y())
        elif R.random() < 0.3: say("CLS", c.cls, u(), u(), u())
        elif R.random() < 0.5: L.append("IF POINT(1, 1) < 0 THEN PRINT \"BAD\"")      # a flush in between
    L += ["FOR y%% = 0 TO %d" % (H - 1), "FOR x%% = 0 TO %d : PRINT POINT(x%%, y%%), \" \", : NEXT" % (W - 1), "PRINT", "NEXT", 'PRINT "@", GPU$']
    return "\n".join(L) + "\n", c.p

def assemble(backend, src, out):
    target = "wasm" if backend == "webgl" else "x64"
    r = subprocess.run([fasm2 + "/fasmg.exe", "-e4", "-iInclude('fasm2.inc')", "-i", "include 'basic/%s.g'" % target,
                        "-i", "include 'basic/gfx/%s.g'" % backend, "-i", "include 'basic/basic.g'", src, out],
                       env=dict(os.environ, INCLUDE=fasm2 + "/include;" + root), capture_output=True, text=True)
    if r.returncode: sys.exit("%s does not assemble:\n%s" % (src, (r.stdout + r.stderr)[-900:]))

def run(backend, gpu, exe):
    cmd = [sys.executable, os.path.join(root, "tests", "wasmrun.py"), edge, exe, "/dev/null"] if backend == "webgl" else [exe]
    env = dict(os.environ)
    if gpu is not None: env["GBASIC_GPU"] = gpu
    r = subprocess.run(cmd, env=env, capture_output=True, timeout=90)
    return r.returncode, r.stdout.decode("utf-8", "replace")

def main():
    a = argparse.ArgumentParser(); a.add_argument("-n", type=int, default=10); a.add_argument("-s", type=int, default=1)
    a.add_argument("backends", nargs="*", default=["opengl", "vulkan", "dx12", "webgl"]); a = a.parse_args()
    bad = 0; device = {}; worst = {}; inexact = {}
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
        for seed in range(a.s, a.s + a.n):
            text, want = scene(seed); src = os.path.join(tmp, "s%d.gbas" % seed)
            open(src, "w", newline="\n").write(text); built = {}
            for which in a.backends:
                backend, _, gpu = which.partition(":")
                if backend not in built:
                    built[backend] = os.path.join(tmp, "%s%d.%s" % (backend, seed, "wasm" if backend == "webgl" else "exe"))
                    assemble(backend, src, built[backend])
                rc, out = run(backend, gpu or None, built[backend])
                rows = [l.split() for l in out.replace("\r", "").split("\n") if l and l[0] in "-0123456789"]
                if rc or len(rows) != H or any(len(r) != W for r in rows):
                    print("FAIL  %s  scene %d: rc %d, %s" % (which, seed, rc, out[-200:])); bad += 1; continue
                device[which] = out[out.index("@") + 1:].strip()
                off = []
                for y in range(H):
                    for x in range(W):
                        v = int(rows[y][x]); got = (v >> 16, v >> 8 & 255, v & 255)
                        d = max(abs(g - w) for g, w in zip(got, want[y][x]))
                        worst[which] = max(worst.get(which, 0), d); inexact[which] = inexact.get(which, 0) + (d > 0)
                        if d > 3: off.append((x, y, got, want[y][x]))
                if off:
                    print("FAIL  %s  scene %d: %d pixels, first %s" % (which, seed, len(off), off[0])); bad += 1
    for which in a.backends:
        if which in device: print("%-9s %-60s largest difference %d, %d of %d pixels differ" % (which, device[which][:60], worst[which], inexact[which], a.n * W * H))
    print("%d scenes on %d back-ends, %d failures" % (a.n, len(a.backends), bad))
    return bad != 0

sys.exit(main())
