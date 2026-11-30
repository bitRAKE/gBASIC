# wasmrun.py browser module input -- run a gBASIC module in a headless Chromium browser
#	the page is served locally and posts the output back, so it runs in real time:
#	FLIP waits for animation frames
import http.server, os, queue, subprocess, sys, tempfile, threading

browser, module, inp = sys.argv[1:4]
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
lines = "" if inp in ("/dev/null", "nul") else open(inp, encoding="utf-8").read()
page = """<!doctype html><meta charset=utf-8><canvas id=c></canvas>
<script src=gbasic.js></script><script src=gfx.js></script><script>
(async () => {
	const t = [], lines = %s;
	let rc;
	try {
		rc = await runBasic(await (await fetch("module")).arrayBuffer(),
			{ write: s => t.push(s), readLine: () => lines.length ? lines.shift() : null,
			  addons: [gfxWebGL(document.getElementById("c"))] });
	} catch (e) { t.push("HOST ERROR " + (e.stack || e)); rc = 99; }
	await fetch("done?" + rc, { method: "POST", body: t.join("") });
})();
</script>""" % repr(lines.splitlines())
files = {"/": ("text/html", page.encode()),
         "/gbasic.js": ("text/javascript", open(os.path.join(root, "basic", "gbasic.js"), "rb").read()),
         "/gfx.js": ("text/javascript", open(os.path.join(root, "basic", "gfx", "gfx.js"), "rb").read()),
         "/module": ("application/wasm", open(module, "rb").read())}
result = queue.Queue()

class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, code, kind, data):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path in files: self.reply(200, *files[self.path])
        else: self.reply(404, "text/plain", b"")

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        self.reply(200, "text/plain", b"")
        result.put((int(self.path.split("?")[1]), body))

    def log_message(self, *args): pass

# A new profile of Edge signs in to the Windows user's Microsoft account by itself. For a test
# that is wrong in itself, and a few hundred of them make Microsoft refuse the account with
# "This application made too many requests". So: a guest, who reaches nothing but this server.
ALONE = ["--guest", "--disable-sync", "--disable-background-networking", "--disable-component-update", "--no-default-browser-check",
         "--no-service-autorun", "--disable-features=msImplicitSignin,msEdgeIdentityFeatures,msSeamlessAuth",
         "--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1"]

server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
    p = subprocess.Popen([browser, "--headless", "--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--no-first-run",
                          "--disable-extensions", *ALONE, "--user-data-dir=" + d, "http://127.0.0.1:%d/" % server.server_port],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try: rc, body = result.get(timeout=60)
    except queue.Empty: rc, body = 98, b"no result from the browser\n"
    p.terminate()
    p.wait()
sys.stdout.buffer.write(body)
sys.stdout.flush()
os._exit(rc)
