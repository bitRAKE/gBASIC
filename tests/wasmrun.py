# wasmrun.py browser module input -- run a gBASIC module in a headless Chromium browser
import base64, html, os, re, subprocess, sys, tempfile

browser, module, inp = sys.argv[1:4]
here = os.path.dirname(os.path.abspath(__file__))
js = open(os.path.join(here, "..", "gbasic.js"), encoding="utf-8").read()
code = base64.b64encode(open(module, "rb").read()).decode()
lines = "" if inp in ("/dev/null", "nul") else open(inp, encoding="utf-8").read()
page = """<!doctype html><meta charset=utf-8><pre id=o>@@running</pre><script>%s</script><script>
(async () => {
	const t = [], lines = %s;
	let rc;
	try {
		rc = await runBasic(Uint8Array.from(atob("%s"), c => c.charCodeAt(0)),
			{ write: s => t.push(s), readLine: () => lines.length ? lines.shift() : null });
	} catch (e) { t.push("HOST ERROR " + (e.stack || e)); rc = 99; }
	const b = new TextEncoder().encode(t.join(""));
	let s = ""; for (const c of b) s += c.toString(16).padStart(2, "0");
	document.getElementById("o").textContent = "@@" + rc + ":" + s + "@@";
})();
</script>""" % (js, repr(lines.splitlines()), code)
with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
    f = os.path.join(d, "t.html")
    open(f, "w", encoding="utf-8").write(page)
    r = subprocess.run([browser, "--headless", "--disable-gpu", "--no-first-run", "--disable-extensions",
                        "--user-data-dir=" + os.path.join(d, "p"), "--virtual-time-budget=20000", "--dump-dom",
                        "file:///" + f.replace("\\", "/")], capture_output=True, timeout=90)
m = re.search(rb"@@(\d+):([0-9a-f]*)@@", r.stdout)
if not m:
    sys.stderr.write("no result from the browser\n" + r.stdout.decode("utf-8", "replace")[-400:])
    sys.exit(98)
sys.stdout.buffer.write(bytes.fromhex(m.group(2).decode()))
sys.exit(int(m.group(1)))
