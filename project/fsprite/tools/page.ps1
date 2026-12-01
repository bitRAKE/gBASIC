# page.ps1 name basic-directory -- name.html from name.wasm: one file that needs nothing else
param($name, $basic)
$ErrorActionPreference = 'Stop'
$module = [Convert]::ToBase64String([IO.File]::ReadAllBytes("$PWD\$name.wasm"))
$script = [IO.File]::ReadAllText("$basic\gbasic.js") + "`n" + [IO.File]::ReadAllText("$basic\gfx\gfx.js")
$page = @"
<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Forest Sprite</title>
<style>html, body { margin: 0; height: 100%; background: #d8d0bc; overflow: hidden } body { display: grid; place-items: center }
canvas { max-width: 100vw; max-height: 100vh } pre { position: fixed; bottom: 0; left: 1em; font: 15px system-ui; color: #222; white-space: pre-wrap }</style>
<canvas id="c" width="0" height="0"></canvas><pre id="out"></pre><script>
$script
(async () => {
	addEventListener("keydown", e => { if (e.keyCode >= 32 && e.keyCode <= 40) e.preventDefault(); });
	const out = document.getElementById("out");
	if (!WebAssembly.Suspending) { out.textContent = "This page needs JavaScript Promise Integration: Chrome or Edge 137, or later."; return; }
	try {
		const bytes = Uint8Array.from(atob("$module"), c => c.charCodeAt(0)).buffer;
		await runBasic(bytes, { write: s => { out.textContent += s; }, readLine: () => null, addons: [gfxWebGL(document.getElementById("c"))] });
	} catch (e) { out.textContent += e; }
})();
</script>
"@
[IO.File]::WriteAllText("$PWD\$name.html", $page, [Text.UTF8Encoding]::new($false))
