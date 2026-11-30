# hdr.py [backend[:gpu][=sdr] ...] -- what really reaches each display
#	backends: opengl vulkan dx12	gpu: the number for GBASIC_GPU
#	=sdr: this combination is known to have no HDR surface and to end at white
#	FASM2 = directory of fasm2
#
#	A program shows strips of known COLORs. Its window is moved to every monitor and back, and
#	the composed desktop is read by Desktop Duplication in FP16, where 1.0 is 80 nits. White has
#	to be exactly as bright as the white of an ordinary window (drawn with GDI, next to it), and
#	on a display in HDR mode a COLOR above 1 as much brighter as it should be. Opens windows.
import ctypes as c, os, struct, subprocess, sys, tempfile, time, uuid

here = os.path.dirname(os.path.abspath(__file__)); root = os.path.abspath(os.path.join(here, "..", ".."))
fasm2 = os.environ.get("FASM2") or sys.exit("set FASM2 to the directory of fasm2")
if fasm2[0] == "/": fasm2 = fasm2[1] + ":" + fasm2[2:]
u, g = c.windll.user32, c.windll.gdi32
u.SetProcessDpiAwarenessContext(c.c_void_p(-4))                 # what Desktop Duplication in FP16 requires
for f in (u.GetDC, u.FindWindowW, u.CreateWindowExW): f.restype = c.c_void_p
VALUES, STRIP = (0, 0.25, 0.5, 1, 1.25, 1.5, 2), 60
linear = lambda v: v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4

# ---- COM by number of the method
kept = []
def at(x):
    if not isinstance(x, c.c_void_p): kept.append(x)
    return c.c_void_p(c.addressof(x))
def guid(s): return at((c.c_ubyte * 16)(*uuid.UUID(s).bytes_le))
def call(o, i, *a):
    table = c.cast(o, c.POINTER(c.POINTER(c.c_void_p))).contents
    return c.WINFUNCTYPE(c.c_long, c.c_void_p, *[c.c_uint if isinstance(x, int) else type(x) for x in a])(table[i])(o, *a)
def need(hr, what): assert hr >= 0, "%s: %08X" % (what, hr & 0xFFFFFFFF)

class Display:
    """duplication of the monitor that shows the point"""
    def __init__(s, x, y):
        factory = c.c_void_p(); s.dup = None; a = 0
        need(c.windll.dxgi.CreateDXGIFactory1(guid("770aae78-f26f-4dba-a829-253c83d1b387"), at(factory)), "DXGI")
        while s.dup is None:
            adapter, o = c.c_void_p(), 0; need(call(factory, 12, a, at(adapter)), "no display there"); a += 1
            while s.dup is None:
                output, desc = c.c_void_p(), (c.c_ubyte * 96)()
                if call(adapter, 7, o, at(output)) < 0: break
                o += 1; call(output, 7, at(desc)); l, t, r, b = struct.unpack_from("<4i", desc, 64)
                if not (l <= x < r and t <= y < b): continue
                s.x, s.y, s.dev, s.ctx, o5, o6, d1 = l, t, c.c_void_p(), c.c_void_p(), c.c_void_p(), c.c_void_p(), (c.c_ubyte * 160)()
                need(c.windll.d3d11.D3D11CreateDevice(adapter, 0, None, 0, None, 0, 7, at(s.dev), None, at(s.ctx)), "Direct3D 11")
                need(call(output, 0, guid("80a07424-ab52-42eb-833c-0c42fd282d98"), at(o5)), "IDXGIOutput5")
                need(call(output, 0, guid("068346e8-aaec-4b84-add7-137f513f77a1"), at(o6)), "IDXGIOutput6")
                call(o6, 27, at(d1)); s.hdr = struct.unpack_from("<I", d1, 100)[0] == 12; s.peak = struct.unpack_from("<f", d1, 140)[0]
                dup, fp16 = c.c_void_p(), c.c_uint(10); need(call(o5, 26, s.dev, 0, 1, at(fp16), at(dup)), "Desktop Duplication"); s.dup = dup
    def read(s, points, wait=0.4):
        got, end = None, time.time() + wait
        while time.time() < end or got is None:
            info, res, tex, st, m, d = (c.c_ubyte * 64)(), c.c_void_p(), c.c_void_p(), c.c_void_p(), (c.c_uint64 * 2)(), (c.c_uint * 11)()
            hr = call(s.dup, 8, 100, at(info), at(res))
            if hr & 0xFFFFFFFF == 0x887A0027 and time.time() < end + 5: continue
            need(hr, "AcquireNextFrame"); call(res, 0, guid("6f15aaf2-d208-4e89-9ab4-489535d34f9c"), at(tex)); call(tex, 10, at(d))
            d[7], d[8], d[9], d[10] = 3, 0, 0x20000, 0      # a staging copy that can be read
            need(call(s.dev, 5, at(d), c.c_void_p(), at(st)), "CreateTexture2D"); call(s.ctx, 47, st, tex); need(call(s.ctx, 14, st, 0, 1, 0, at(m)), "Map")
            got = [struct.unpack("<3e", c.string_at(m[0] + (y - s.y) * (m[1] & 0xFFFFFFFF) + (x - s.x) * 8, 6)) for x, y in points]
            call(s.ctx, 15, st, 0); [call(o, 2) for o in (st, tex, res)]; call(s.dup, 14)
        return got
    def close(s): call(s.dup, 2)

def monitors():
    l = []; P = c.WINFUNCTYPE(c.c_int, c.c_void_p, c.c_void_p, c.POINTER(c.c_long * 4), c.c_void_p)
    u.EnumDisplayMonitors(None, None, P(lambda m, dc, r, p: l.append(tuple(r.contents)) or 1), None); return l

PROGRAM = """SCREEN %d, 100, "gBASIC strips"
DIM v(%d)
DATA %s
FOR i%% = 0 TO %d : READ v(i%%) : NEXT
DO
	FOR i%% = 0 TO %d : COLOR v(i%%), v(i%%), v(i%%) : RECT i%% * %d, 0, %d, 100 : NEXT
	h = HEADROOM : IF h <> o THEN PRINT "HEADROOM ", h, "; ", : o = h
	FLIP
LOOP UNTIL CLOSED
PRINT GPU$
""" % (STRIP * len(VALUES), len(VALUES) - 1, ", ".join(map(str, VALUES)), len(VALUES) - 1, len(VALUES) - 1, STRIP, STRIP)

def pump():
    msg = (c.c_ubyte * 64)()
    while u.PeekMessageW(at(msg), None, 0, 0, 1): u.DispatchMessageW(at(msg))

def check(which, tmp, reference):
    which, _, plain = which.partition("="); backend, _, gpu = which.partition(":"); exe = os.path.join(tmp, backend + ".exe"); src = os.path.join(tmp, "strips.gbas"); bad = 0
    open(src, "w", newline="\n").write(PROGRAM)
    r = subprocess.run([fasm2 + "/fasmg.exe", "-e3", "-iInclude('fasm2.inc')", "-i", "GFX_DEBUG = 1", "-i", "include 'basic/x64.g'", "-i", "include 'basic/gfx/%s.g'" % backend,
                        "-i", "include 'basic/basic.g'", src, exe], env=dict(os.environ, INCLUDE=fasm2 + "/include;" + root), capture_output=True, text=True)
    if r.returncode: sys.exit(r.stdout + r.stderr)
    p = subprocess.Popen([exe], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=dict(os.environ, **({"GBASIC_GPU": gpu} if gpu else {})))
    for _ in range(300):
        h = u.FindWindowW("gBASIC", "gBASIC strips")
        if h and u.IsWindowVisible(c.c_void_p(h)): break
        time.sleep(0.05)
    h = c.c_void_p(h); places = monitors()
    for l, t, r, b in places + places[:1]:
        u.SetWindowPos(h, c.c_void_p(-1), l + 150, t + 150, 0, 0, 0x11); u.SetWindowPos(reference, c.c_void_p(-1), l + 150, t + 400, 60, 60, 0x50)
        pump(); dc = c.c_void_p(u.GetDC(reference)); g.PatBlt(dc, 0, 0, 60, 60, 0xFF0062); u.ReleaseDC(reference, dc); time.sleep(0.8)
        o = (c.c_long * 2)(); u.ClientToScreen(h, at(o)); s = Display(l + 160, t + 160)
        got = [v[0] for v in s.read([(o[0] + STRIP // 2 + STRIP * i, o[1] + 50) for i in range(len(VALUES))] + [(l + 180, t + 430)])]; white = got.pop(); s.close()
        # an 8-bit surface, or a display in SDR mode, ends at white
        want = [linear(v) * white for v in VALUES]; clipped = [min(v, white) for v in want]
        error = lambda want: max(abs(a - b) / max(b, white / 20) for a, b in zip(got, want))
        above = s.hdr and error(want) < 0.02; ok = above if s.hdr and not plain else error(clipped) < 0.02
        bad += not ok
        print("%s  %-9s %dx%d %s, white %.3f: %s  %s" % ("ok  " if ok else "FAIL", which, r - l, b - t, "HDR" if s.hdr else "SDR", white, "  ".join("%g>%.3f" % v for v in zip(VALUES, got)), "brighter than white" if above else "ends at white"))
    u.PostMessageW(h, 0x10, None, None)
    out = p.communicate(timeout=15)[0].decode(errors="replace").strip()
    print("      " + out); bad += p.returncode != 0 or "\n" in out
    return bad

def main():
    reference = c.c_void_p(u.CreateWindowExW(0x88, "STATIC", "reference", 0x80000000, 0, 0, 60, 60, None, None, None, None))
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp: bad = sum(check(b, tmp, reference) for b in sys.argv[1:] or ["opengl", "vulkan", "dx12"])
    print("%d failures" % bad); return bad != 0

if __name__ == "__main__": sys.exit(main())
