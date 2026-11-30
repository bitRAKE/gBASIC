// gfx.js -- WebGL 2 for gbasic.js
//	runBasic(bytes, { write, readLine, addons: [gfxWebGL(canvas)] })
//	FLIP suspends the program until the next frame, which needs JavaScript Promise
//	Integration (Chromium 137 and later).
"use strict";

function gfxWebGL(canvas) {
	const MAX = 16384, SIZE = 40;

	const VERTEX = `#version 300 es
	layout(location = 0) in vec4 a;
	layout(location = 1) in vec2 b;
	layout(location = 2) in float r;
	layout(location = 3) in uint kind;
	layout(location = 4) in vec4 color;
	uniform vec2 size;
	flat out vec4 p01; flat out vec2 p2; flat out float radius; flat out uint shape; flat out vec4 ink;
	void main() {
		vec2 lo = a.xy, hi = a.xy;
		float grow = 1.0;
		if (kind == 0u) hi = a.zw;
		else grow += r;
		if (kind == 1u) { lo = min(a.xy, a.zw); hi = max(a.xy, a.zw); }
		if (kind == 3u) grow += a.z;
		if (kind == 4u) { lo = min(a.xy, min(a.zw, b)); hi = max(a.xy, max(a.zw, b)); }
		int v = gl_VertexID;
		vec2 corner = vec2(v == 1 || v == 2 || v == 4, v == 2 || v == 4 || v == 5);
		vec2 at = mix(lo - grow, hi + grow, corner);
		gl_Position = vec4(at / size * 2.0 - 1.0, 0.0, 1.0);
		p01 = a; p2 = b; radius = r; shape = kind; ink = color;
	}`;

	const FRAGMENT = `#version 300 es
	precision highp float;
	precision highp int;
	flat in vec4 p01; flat in vec2 p2; flat in float radius; flat in uint shape; flat in vec4 ink;
	out vec4 color;
	float cross2(vec2 a, vec2 b) { return a.x * b.y - a.y * b.x; }
	float edge(vec2 p, vec2 a, vec2 b) {
		vec2 pa = p - a, ba = b - a;
		return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0.0, 1.0));
	}
	float distanceTo(vec2 p) {
		vec2 p0 = p01.xy, p1 = p01.zw;
		if (shape == 0u) {
			vec2 h = (p1 - p0) * 0.5;
			float r = min(radius, min(h.x, h.y));
			vec2 q = abs(p - p0 - h) - h + r;
			return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
		}
		if (shape == 1u) return edge(p, p0, p1) - radius;
		if (shape == 2u) return length(p - p0) - radius;
		if (shape == 3u) return abs(length(p - p0) - radius) - p1.x;
		float d = min(edge(p, p0, p1), min(edge(p, p1, p2), edge(p, p2, p0)));
		float a = cross2(p1 - p0, p - p0), b = cross2(p2 - p1, p - p1), c = cross2(p0 - p2, p - p2);
		bool inside = (a >= 0.0 && b >= 0.0 && c >= 0.0) || (a <= 0.0 && b <= 0.0 && c <= 0.0);
		return inside ? -d : d;
	}
	void main() {
		float coverage = clamp(0.5 - distanceTo(gl_FragCoord.xy), 0.0, 1.0);
		color = vec4(ink.rgb, ink.a * coverage);
	}`;

	return host => {
		const { make, take, fail, illegal } = host;
		let gl = null, w = 0, h = 0, fbo, buffer, count = 0, colour = 0xFFFFFFFF, pixels = null;
		const bytes = new ArrayBuffer(MAX * SIZE), F = new Float32Array(bytes), U = new Uint32Array(bytes);
		const keys = new Set();
		let mx = 0, my = 0, mb = 0;

		const f2i8 = v => {		// as CVTSD2SI does: to even
			const x = Math.min(Math.max(v, 0), 1) * 255, r = Math.floor(x), d = x - r;
			return d > 0.5 || (d === 0.5 && r % 2) ? r + 1 : r;
		};
		const pack = (r, g, b, a) => (f2i8(r) | f2i8(g) << 8 | f2i8(b) << 16 | f2i8(a) << 24) >>> 0;
		const need = () => { if (!gl) illegal(); };

		const flush = () => {
			if (!count) return;
			gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
			gl.bufferSubData(gl.ARRAY_BUFFER, 0, new Uint8Array(bytes, 0, count * SIZE));
			gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, count);
			count = 0;
		};
		const record = (kind, r, ...p) => {
			need();
			if (count === MAX) flush();
			const i = count++ * (SIZE / 4);
			for (let k = 0; k < 6; k++) F[i + k] = k < p.length ? p[k] : 0;
			F[i + 6] = r;
			U[i + 7] = kind;
			U[i + 8] = colour;
			pixels = null;
		};
		const cover = c => { const k = colour; colour = c; record(0, 0, 0, 0, w, h); colour = k; };

		const screen = (width, height, title) => {
			const text = take(title);
			if (gl || width < 1 || height < 1 || width > 16384 || height > 16384) illegal();
			w = canvas.width = width;
			h = canvas.height = height;
			if (text && canvas.ownerDocument) canvas.ownerDocument.title = text;
			gl = canvas.getContext("webgl2", { antialias: false, alpha: false, depth: false, preserveDrawingBuffer: true });
			if (!gl) fail("WebGL 2 is not available");
			const program = gl.createProgram();
			for (const [type, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
				const s = gl.createShader(type);
				gl.shaderSource(s, source);
				gl.compileShader(s);
				if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) fail("WebGL: " + gl.getShaderInfoLog(s));
				gl.attachShader(program, s);
			}
			gl.linkProgram(program);
			if (!gl.getProgramParameter(program, gl.LINK_STATUS)) fail("WebGL: " + gl.getProgramInfoLog(program));
			gl.useProgram(program);
			gl.uniform2f(gl.getUniformLocation(program, "size"), w, h);
			// the canvas of the program, its top row is row 0
			const texture = gl.createTexture();
			gl.bindTexture(gl.TEXTURE_2D, texture);
			gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, w, h);
			fbo = gl.createFramebuffer();
			gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
			gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
			gl.viewport(0, 0, w, h);
			buffer = gl.createBuffer();
			gl.bindVertexArray(gl.createVertexArray());
			gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
			gl.bufferData(gl.ARRAY_BUFFER, MAX * SIZE, gl.DYNAMIC_DRAW);
			const floats = (at, n, offset) => gl.vertexAttribPointer(at, n, gl.FLOAT, false, SIZE, offset);
			floats(0, 4, 0);
			floats(1, 2, 16);
			floats(2, 1, 24);
			gl.vertexAttribIPointer(3, 1, gl.UNSIGNED_INT, SIZE, 28);
			gl.vertexAttribPointer(4, 4, gl.UNSIGNED_BYTE, true, SIZE, 32);
			for (let k = 0; k < 5; k++) { gl.enableVertexAttribArray(k); gl.vertexAttribDivisor(k, 1); }
			gl.disable(gl.DITHER);
			gl.enable(gl.BLEND);
			gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
			if (canvas.addEventListener && canvas.ownerDocument) {
				const doc = canvas.ownerDocument;
				doc.addEventListener("keydown", e => keys.add(e.keyCode));
				doc.addEventListener("keyup", e => keys.delete(e.keyCode));
				doc.defaultView.addEventListener("blur", () => keys.clear());
				const mouse = e => {
					const r = canvas.getBoundingClientRect();
					mx = Math.floor((e.clientX - r.left) * w / r.width);
					my = Math.floor((e.clientY - r.top) * h / r.height);
					mb = e.buttons & 7;
				};
				for (const n of ["pointermove", "pointerdown", "pointerup"]) canvas.addEventListener(n, mouse);
			}
			colour = 0xFFFFFFFF;
			cover(0xFF000000);
		};

		const flip = async () => {
			need();
			flush();
			gl.bindFramebuffer(gl.READ_FRAMEBUFFER, fbo);
			gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, null);
			gl.blitFramebuffer(0, 0, w, h, 0, h, w, 0, gl.COLOR_BUFFER_BIT, gl.NEAREST);
			gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
			await new Promise(done => requestAnimationFrame(done));
		};

		const point = (x, y) => {
			need();
			if (x < 0 || y < 0 || x >= w || y >= h) return -1;
			flush();
			if (!pixels) {
				pixels = new Uint8Array(w * h * 4);
				gl.readPixels(0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
			}
			const i = (y * w + x) * 4;
			return pixels[i] << 16 | pixels[i + 1] << 8 | pixels[i + 2];
		};

		return {
			suspending: ["g_flip"],
			imports: {
				g_screen: screen,
				g_color: (r, g, b, a) => { need(); colour = pack(r, g, b, a); },
				g_cls: (r, g, b) => { need(); count = 0; cover(pack(r, g, b, 1)); },
				g_pset: (x, y) => { x = Math.floor(Math.fround(x)); y = Math.floor(Math.fround(y)); record(0, 0, x, y, x + 1, y + 1); },
				g_line: (x1, y1, x2, y2, t) => record(1, t / 2, x1 + 0.5, y1 + 0.5, x2 + 0.5, y2 + 0.5),
				g_rect: (x, y, dx, dy, r) => record(0, r, x, y, x + dx, y + dy),
				g_disc: (x, y, r) => record(2, r + 0.5, x + 0.5, y + 0.5),
				g_ring: (x, y, r, t) => record(3, r, x + 0.5, y + 0.5, t / 2),
				g_triangle: (...p) => record(4, 0, ...p),
				g_flip: flip,
				g_point: point,
				g_key: k => { need(); return keys.has(k) ? -1 : 0; },
				g_mousex: () => mx,
				g_mousey: () => my,
				g_mouseb: () => mb,
				g_closed: () => 0,
				g_gpu: () => {
					need();
					const x = gl.getExtension("WEBGL_debug_renderer_info");
					return make("WebGL 2, " + gl.getParameter(x ? x.UNMASKED_RENDERER_WEBGL : gl.RENDERER));
				},
			},
		};
	};
}

if (typeof module !== "undefined") module.exports = { gfxWebGL };
