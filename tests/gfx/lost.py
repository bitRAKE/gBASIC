# lost.py -- a WebGL context that is lost is a runtime error, wherever the program is just then
#	FASM2 = directory of fasm2, EDGE = a Chromium browser
#
#	wasmrun.py is asked (LOSE=n) to take the context away at the n-th call that draws, reads or
#	makes a texture. Each program has to stop with the message, for every n up to the number of
#	calls it makes; and with nothing taken away it has to run to its end.
import os, struct, subprocess, sys, tempfile, zlib
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.abspath(os.path.join(here, "..", ".."))
fasm2 = os.environ.get("FASM2") or sys.exit("set FASM2 to the directory of fasm2")
if fasm2[0] == "/": fasm2 = fasm2[1] + ":" + fasm2[2:]
edge = os.environ.get("EDGE", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")
MESSAGE = "Runtime error: WebGL: the browser has lost the graphics context"

PROGRAMS = {    # each goes on long after the calls that are counted, and would print "end"
    "POINT": "SCREEN 32, 32\nFOR i% = 1 TO 4 : DISC i%, 5, 3 : s = s + POINT(i%, 5) : NEXT\nPRINT \"end\"\n",
    "FLIP": "SCREEN 32, 32\nFOR i% = 1 TO 4 : DISC i%, 5, 3 : FLIP : NEXT\nPRINT \"end\"\n",
    "TARGET": "SCREEN 32, 32\na% = IMAGE(16, 16) : b% = IMAGE(16, 16)\nTARGET a% : DISC 5, 5, 3 : TARGET b% : DRAW a%, 1, 1 : TARGET : DRAW b%, 0, 0\ns = POINT(1, 1)\nPRINT \"end\"\n",
    "IMAGE file": "SCREEN 32, 32\np% = IMAGE(\"dot.png\") : DRAW p%, 1, 1 : s = POINT(1, 1)\nPRINT \"end\"\n",
}

def png(path):
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 2, 2, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(b"\0" + b"\x80" * 8 + b"\0" + b"\xff" * 8)) + chunk(b"IEND", b""))

def run(module, lose):
    r = subprocess.run([sys.executable, os.path.join(root, "tests", "wasmrun.py"), edge, module, "/dev/null"], capture_output=True, text=True, env=dict(os.environ, LOSE=str(lose)))
    out = r.stdout.replace("\r", ""); counted = [l for l in out.split("\n") if l.startswith("calls ")]
    return r.returncode, "\n".join(l for l in out.split("\n") if not l.startswith("calls ")).strip(), int(counted[0][6:]) if counted else 0

bad = runs = 0
with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as tmp:
    png(os.path.join(tmp, "dot.png"))
    for name, text in PROGRAMS.items():
        src, module = os.path.join(tmp, "p.gbas"), os.path.join(tmp, "p.wasm"); open(src, "w", newline="\n").write(text)
        r = subprocess.run([fasm2 + "/fasmg.exe", "-e4", "-iInclude('fasm2.inc')", "-i", "include 'basic/wasm.g'", "-i", "include 'basic/gfx/webgl.g'", "-i", "include 'basic/basic.g'", src, module],
                           env=dict(os.environ, INCLUDE=fasm2 + "/include;" + root), capture_output=True, text=True)
        if r.returncode: sys.exit(r.stdout + r.stderr)
        rc, out, calls = run(module, 0); runs += 1
        if (rc, out) != (0, "end") or calls < 2: print("FAIL  %s, nothing taken away: rc %d, %s, %d calls" % (name, rc, out, calls)); bad += 1; continue
        for n in range(1, calls + 1):
            rc, out, _ = run(module, n); runs += 1
            if rc != 1 or out != MESSAGE: print("FAIL  %s, lost at call %d of %d: rc %d, %s" % (name, n, calls, rc, out[:120])); bad += 1
        print("      %s: %d places" % (name, calls))
print("%d runs, %d failures" % (runs, bad)); sys.exit(bad != 0)
