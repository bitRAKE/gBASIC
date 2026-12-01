# vet.py [--accept] [--no-layers] [--states] [backend[:device] ...] -- do all back-ends do the same?
#	python vet.py		opengl vulkan dx12 webgl, every device that is listed below
#	FASM2 = directory of fasm2	EDGE = a Chromium browser	WSLGCC = 1: the C target too
#
#	states.gbas: the world without pictures is run by every target; the text has to be the same.
#	pixels.gbas: the walk of the visitor, SHOTS pictures of it, read back with POINT. Each back-end
#	is compared with the first one, and with the pictures that were accepted before (--accept keeps
#	the ones of the first back-end in vet\accepted): so differences between back-ends show, and
#	changes with time. The debug layers are on, anything they say is a failure.
#
#	Everything is written to vet\: the pictures, where they differ, and report.html.
#	Needs Pillow and numpy.
import argparse, http.server, os, queue, subprocess, sys, tempfile, threading, time
import numpy as np
from PIL import Image

here = os.path.dirname(os.path.abspath(__file__)); root = os.path.abspath(os.path.join(here, "..", "..")); out = os.path.join(here, "vet")
fasm2 = os.environ.get("FASM2") or sys.exit("set FASM2 to the directory of fasm2")
if fasm2[0] == "/": fasm2 = fasm2[1] + ":" + fasm2[2:]
EDGE = os.environ.get("EDGE", r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe")
DEFAULT = ["opengl", "vulkan", "dx12", "webgl"]
TOLERANCE = 3                                           # of 255, for one pixel

def assemble(src, dst, *targets, debug=False):
    t = []
    for x in (["i:GFX_DEBUG = 1"] if debug else []) + ["basic/%s.g" % x for x in targets] + ["basic/basic.g"]: t += ["-i", x[2:] if x[:2] == "i:" else "include '%s'" % x]
    r = subprocess.run([os.path.join(fasm2, "fasmg.exe"), "-e4", "-iInclude('fasm2.inc')", *t, src, dst], cwd=here, capture_output=True, text=True,
                       env=dict(os.environ, INCLUDE=os.path.join(fasm2, "include") + ";" + root))
    if r.returncode: sys.exit("%s for %s:\n%s" % (src, " ".join(targets), (r.stdout + r.stderr)[-1500:]))

def layer_path():
    if "VK_LAYER_PATH" in os.environ: return os.environ["VK_LAYER_PATH"]
    if "VULKAN_SDK" in os.environ: return os.path.join(os.environ["VULKAN_SDK"], "Bin")
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Khronos\Vulkan\ExplicitLayers") as k: return os.path.dirname(winreg.EnumValue(k, 0)[0])
    except OSError: return None

# ---- a module in the browser: output is sent in pieces, there can be a lot of it. The browser is a
# guest and reaches nothing but this server (see tests/wasmrun.py).
ALONE = ["--guest", "--disable-sync", "--disable-background-networking", "--disable-component-update", "--no-default-browser-check",
         "--no-service-autorun", "--disable-features=msImplicitSignin,msEdgeIdentityFeatures,msSeamlessAuth", "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"]
PAGE = """<!doctype html><meta charset=utf-8><canvas id=c></canvas><script src=gbasic.js></script><script src=gfx.js></script><script>
(async () => {
	let s = "", sent = Promise.resolve(), rc;
	const send = (to, body) => { sent = sent.then(() => fetch(to, { method: "POST", body })); };
	try {
		rc = await runBasic(await (await fetch("module")).arrayBuffer(), { readLine: () => null, addons: [gfxWebGL(document.getElementById("c"))],
			write: t => { s += t; if (s.length > 4000000) { send("part", s); s = ""; } } });
	} catch (e) { s += "HOST ERROR " + (e.stack || e); rc = 99; }
	const used = document.getElementById("c").getContext("webgl2");
	if (used) { const e = used.getError(); if (used.isContextLost()) s += "\\nthe WebGL context was lost\\n"; else if (e) s += "\\nWebGL error " + e + "\\n"; }
	const gl = document.createElement("canvas").getContext("webgl2"), x = gl && gl.getExtension("WEBGL_debug_renderer_info");
	s += "\\n@" + (x ? gl.getParameter(x.UNMASKED_RENDERER_WEBGL) : "") + "\\n";
	send("part", s); send("done?" + rc, "");
})();
</script>"""

def browse(module, angle, timeout=900):
    read = lambda *p: open(os.path.join(root, "basic", *p), "rb").read()
    files = {"/": ("text/html", PAGE.encode()), "/gbasic.js": ("text/javascript", read("gbasic.js")), "/gfx.js": ("text/javascript", read("gfx", "gfx.js")),
             "/module": ("application/wasm", open(module, "rb").read())}
    parts, done = [], queue.Queue()
    class Handler(http.server.BaseHTTPRequestHandler):
        def reply(self, code, kind, data): self.send_response(code); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
        def do_GET(self): self.reply(200, *files[self.path]) if self.path in files else self.reply(404, "text/plain", b"")
        def do_POST(self):
            body = self.rfile.read(int(self.headers["Content-Length"])); self.reply(200, "text/plain", b"")
            if self.path.startswith("/done"): done.put(int(self.path.split("?")[1]))
            else: parts.append(body)
        def log_message(self, *a): pass
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler); threading.Thread(target=server.serve_forever, daemon=True).start()
    how = ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"] if angle == "swiftshader" else ["--use-angle=" + angle, "--ignore-gpu-blocklist"]
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
        p = subprocess.Popen([EDGE, "--headless", *how, "--no-first-run", "--disable-extensions", *ALONE, "--user-data-dir=" + d, "http://127.0.0.1:%d/" % server.server_port], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try: rc = done.get(timeout=timeout)
        except queue.Empty: rc = 98
        finally: p.terminate(); p.wait(); server.shutdown()
    return rc, b"".join(parts).decode("utf-8", "replace")

# ---- the world without pictures

def states():
    bad = 0; texts = {}; tmp = os.path.join(out, "states"); os.makedirs(tmp, exist_ok=True)
    for t in ("x64", "x86", "wasm", "c"):
        dst = os.path.join(tmp, "states-%s.%s" % (t, {"wasm": "wasm", "c": "c"}.get(t, "exe"))); assemble("states.gbas", dst, t)
        if t == "wasm": rc, s = browse(dst, "swiftshader"); s = s[:s.rindex("\n@")]
        elif t == "c":
            if not os.environ.get("WSLGCC"): print("      c     assembled, not run (WSLGCC = 1)"); continue
            # everything goes in and out through pipes: WSL need not be able to read this folder
            h = open(os.path.join(root, "basic", "gbasic.h"), encoding="utf-8").read(); s = open(dst, encoding="utf-8").read().replace('#include "gbasic.h"', h)
            r = subprocess.run(["wsl", "--cd", "/", "-e", "sh", "-c", "d=$(mktemp -d) && gcc -O2 -w -x c -o $d/p - -lm && $d/p; e=$?; rm -r $d; exit $e"], input=s.encode(), capture_output=True); rc, s = r.returncode, (r.stdout + r.stderr).decode()
        else: r = subprocess.run([dst], capture_output=True, text=True); rc, s = r.returncode, r.stdout + r.stderr
        texts[t] = s.replace("\r", "").strip()
        if rc or "sum" not in s: print("FAIL  %s: rc %d, %s" % (t, rc, s[-200:])); bad += 1
    kept = os.path.join(here, "states.txt"); first = texts["x64"]
    for t, s in texts.items():
        same = s == first; bad += not same; n = next((i for i, (a, b) in enumerate(zip(s.split("\n"), first.split("\n"))) if a != b), None)
        print("%s  %-5s %d lines%s" % ("ok  " if same else "FAIL", t, s.count("\n") + 1, "" if same else ", differs from x64 in line %s" % n))
    if os.path.exists(kept) and not ARGS.accept:
        if open(kept).read().strip() != first: print("FAIL  the world is not the one of states.txt; --accept if that is right"); bad += 1
        else: print("ok    the same as in states.txt")
    else: open(kept, "w", newline="\n").write(first + "\n"); print("      states.txt written")
    return bad

# ---- pictures

def shots(text):
    lines = text.split("\n"); pictures, other, device, i = {}, [], "", 0
    while i < len(lines):
        l = lines[i].strip()
        if l.startswith("#") and len(l.split()) == 3:
            n, w, h = (int(v) for v in l[1:].split()); rows = lines[i + 1:i + 1 + h]; i += h + 1
            try: a = np.array([np.array(r.split(), np.int64) for r in rows]); assert a.shape == (h, w) and a.min() >= 0
            except (ValueError, AssertionError): other.append("picture %d is not complete" % n); continue
            pictures[n] = np.stack([a >> 16 & 255, a >> 8 & 255, a & 255], 2).astype(np.uint8); continue
        if l.startswith("@"): device = l[1:].strip() or device
        elif l: other.append(l)
        i += 1
    return pictures, other, device

def run(which, layers):
    backend, _, device = which.partition(":"); web = backend == "webgl"; tmp = os.path.join(out, "programs"); os.makedirs(tmp, exist_ok=True)
    dst = os.path.join(tmp, "pixels-%s.%s" % (backend, "wasm" if web else "exe"))
    if dst not in BUILT: assemble("pixels.gbas", dst, "wasm" if web else "x64", "gfx/" + backend, debug=layers and not web); BUILT.add(dst)
    start = time.time()
    if web: rc, text = browse(dst, device or "swiftshader")
    else:
        env = dict(os.environ, **({"GBASIC_GPU": device} if device else {}))
        if backend == "vulkan" and layers: env.update(VK_INSTANCE_LAYERS="VK_LAYER_KHRONOS_validation", VK_LAYER_VALIDATE_SYNC="1", **({"VK_LAYER_PATH": layer_path()} if layer_path() else {}))
        r = subprocess.run([dst], env=env, capture_output=True, timeout=900); rc, text = r.returncode, (r.stdout + r.stderr).decode("utf-8", "replace").replace("\r", "")
    p, other, name = shots(text); name = name or which
    if rc: other.insert(0, "exit code %d" % rc)
    return p, other, name, time.time() - start

def compare(a, b, file):
    d = np.abs(a.astype(int) - b.astype(int)).max(2); worst = int(d.max()); n = int((d > TOLERANCE).sum())
    if worst > 1:
        heat = np.zeros(a.shape, np.uint8); heat[..., 0] = np.clip(d * 40, 0, 255); heat[..., 1] = np.where(d > TOLERANCE, 255, 0); heat[..., 2] = (a.mean(2) * 0.25).astype(np.uint8)
        Image.fromarray(heat).save(file)
    return worst, n, int((d > 0).sum())

def main():
    bad = 0; os.makedirs(out, exist_ok=True)
    print("states"); bad += states()
    if ARGS.states: print("%d failures" % bad); return bad != 0
    print("pictures"); results = {}; table = []; accepted = os.path.join(out, "accepted")
    for which in ARGS.backends:
        folder = os.path.join(out, which.replace(":", "-")); os.makedirs(folder, exist_ok=True); [os.remove(os.path.join(folder, f)) for f in os.listdir(folder)]
        p, other, name, seconds = run(which, not ARGS.no_layers); results[which] = p
        for n, a in p.items(): Image.fromarray(a).save(os.path.join(folder, "%04d.png" % n))
        for l in other[:5]: print("FAIL  %s says: %s" % (which, l[:300]))
        bad += len(other) > 0; first = results[ARGS.backends[0]]
        if set(p) != set(first) or not p: print("FAIL  %s: %d pictures, not %d" % (which, len(p), len(first))); bad += 1
        r = {n: compare(a, first[n], os.path.join(folder, "%04d-differs.png" % n)) for n, a in p.items() if n in first}
        worst, over, some = (f(v[k] for v in r.values()) if r else 0 for k, f in ((0, max), (1, sum), (2, sum)))
        bad += over > 0; table.append((which, name, r, seconds, len(other)))
        print("%s  %-18s %d pictures, largest difference %d, %d pixels over %d, %.3f %% differ at all, %d messages, %.0f s, %s" %
              ("FAIL" if over or other else "ok  ", which, len(p), worst, over, TOLERANCE, 100 * some / max(1, sum(a[..., 0].size for a in p.values())), len(other), seconds, name[:70]))
    first = results[ARGS.backends[0]]; old = {}
    if ARGS.accept or not os.path.isdir(accepted):
        os.makedirs(accepted, exist_ok=True); [Image.fromarray(a).save(os.path.join(accepted, "%04d.png" % n)) for n, a in first.items()]; print("      %d pictures of %s accepted" % (len(first), ARGS.backends[0]))
    else:
        for n, a in first.items():
            f = os.path.join(accepted, "%04d.png" % n); b = np.asarray(Image.open(f)) if os.path.exists(f) else None
            old[n] = compare(a, b, os.path.join(out, ARGS.backends[0].replace(":", "-"), "%04d-changed.png" % n)) if b is not None and b.shape == a.shape else (255, a[..., 0].size, a[..., 0].size)
        changed = [n for n, v in old.items() if v[1]]; bad += len(changed)
        print("%s  since they were accepted %d of %d pictures changed%s" % ("FAIL" if changed else "ok  ", len(changed), len(old), ": %s; --accept if that is right" % changed if changed else ""))
    report(table, old); print("%d failures, see %s" % (bad, os.path.join("vet", "report.html"))); return bad != 0

def report(table, old):
    h = ["<!doctype html><meta charset=utf-8><title>Forest Sprite, compared</title><style>body{font:15px system-ui;margin:2em;background:#f4efe2;color:#222}table{border-collapse:collapse}td,th{padding:3px 12px;text-align:right;border-bottom:1px solid #ccc}"
         "th:first-child,td:first-child{text-align:left}img{width:100%;display:block}.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:8px}figure{margin:0}.bad{color:#b00;font-weight:bold}</style><h1>Forest Sprite, compared</h1><table><tr><th>back-end<th>device<th>largest<th>pixels over %d<th>messages<th>seconds".replace("%d", str(TOLERANCE))]
    for which, name, r, seconds, other in table:
        over = sum(v[1] for v in r.values()); h.append("<tr%s><td>%s<td>%s<td>%d<td>%d<td>%d<td>%.0f" % (" class=bad" if over or other else "", which, name, max([v[0] for v in r.values()] or [0]), over, other, seconds))
    h.append("</table>")
    for n in sorted(table[0][2]):
        h.append("<h2>tick %d%s</h2><div class=g>" % (n, ", changed: %d pixels" % old[n][1] if n in old and old[n][1] else ""))
        for which, name, r, s, o in table:
            d = which.replace(":", "-")
            if n in r: h.append("<figure><a href='%s/%04d.png'><img loading=lazy src='%s/%04d.png'></a>%s: %d, %d over%s</figure>" % (d, n, d, n, which, r[n][0], r[n][1], " <a href='%s/%04d-differs.png'>where</a>" % (d, n) if r[n][0] > 1 else ""))
        h.append("</div>")
    open(os.path.join(out, "report.html"), "w", encoding="utf-8").write("\n".join(h))

if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("--accept", action="store_true"); a.add_argument("--no-layers", action="store_true"); a.add_argument("--states", action="store_true")
    a.add_argument("backends", nargs="*", default=DEFAULT); ARGS = a.parse_args(); BUILT = set(); sys.exit(main())
