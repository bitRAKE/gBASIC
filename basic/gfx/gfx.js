// gfx.js -- WebGL 2 for gbasic.js
//	runBasic(bytes, { write, readLine, addons: [gfxWebGL(canvas)] })
//	FLIP suspends the program until the next frame, IMAGE and LOADIMAGE until the picture is
//	decoded: that needs JavaScript Promise Integration (Chromium 137 and later).
//	See window.g for what images, runs and records are.
"use strict";

function gfxWebGL(canvas) {
	const MAX = 16384, WORDS = 28, SIZE = WORDS * 4, CURVES = 1024, SMOOTH = 256, ENCODE = 512, OPAQUE = 1024;

	// ---- core.glsl, copied by shaders/embed.py
	const CORE = `
struct Prim { vec4 a, b, ink, uv, m; vec2 t; uint kind, spare; vec4 clip; };
float cross2(vec2 a, vec2 b) { return a.x * b.y - a.y * b.x; }
float edge(vec2 p, vec2 a, vec2 b)
{
	vec2 pa = p - a, ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0.0, 1.0));
}
vec2 place(Prim s, int v)
{
	uint k = s.kind & 255u;
	vec2 lo = min(s.a.xy, s.a.zw), hi = max(s.a.xy, s.a.zw);
	float grow = 0.0;
	if (k == 1u) grow = s.b.z;
	if (k == 2u || k == 3u) { lo = s.a.xy; hi = s.a.xy; grow = s.b.z + s.b.w; }
	if (k == 4u) { lo = min(lo, s.b.xy); hi = max(hi, s.b.xy); }
	float e = (s.m.x + s.m.w) * 0.5, f = (s.m.x - s.m.w) * 0.5, g = (s.m.z + s.m.y) * 0.5, h = (s.m.z - s.m.y) * 0.5;
	grow += min(1.0 / max(abs(sqrt(e * e + h * h) - sqrt(f * f + g * g)), 1e-6), 65536.0);
	lo -= vec2(grow, grow);
	hi += vec2(grow, grow);
	vec2 p = vec2(v == 1 || v == 2 || v == 4 ? hi.x : lo.x, v == 2 || v == 4 || v == 5 ? hi.y : lo.y);
	return vec2(s.m.x * p.x + s.m.z * p.y, s.m.y * p.x + s.m.w * p.y) + s.t;
}
float box(vec2 p, vec2 lo, vec2 hi, float radius)
{
	vec2 h = (hi - lo) * 0.5;
	float r = min(radius, min(h.x, h.y));
	vec2 q = abs(p - lo - h) - h + vec2(r, r);
	return length(max(q, vec2(0.0, 0.0))) + min(max(q.x, q.y), 0.0) - r;
}
float distanceTo(Prim s, vec2 p, uint k)
{
	vec2 p0 = s.a.xy, p1 = s.a.zw, p2 = s.b.xy;
	if (k == 1u) return edge(p, p0, p1) - s.b.z;
	if (k == 2u) return length(p - p0) - s.b.z;
	if (k == 3u) return abs(length(p - p0) - s.b.z) - s.b.w;
	if (k == 4u) {
		float d = min(edge(p, p0, p1), min(edge(p, p1, p2), edge(p, p2, p0)));
		float a = cross2(p1 - p0, p - p0), b = cross2(p2 - p1, p - p1), c = cross2(p0 - p2, p - p2);
		bool inside = (a >= 0.0 && b >= 0.0 && c >= 0.0) || (a <= 0.0 && b <= 0.0 && c <= 0.0);
		return inside ? -d : d;
	}
	if (k == 6u) {
		float d = 1e9;
		int first = int(s.b.x), count = int(s.b.y);
		vec2 q = (p - s.uv.xy) / s.b.w;
		for (int i = 0; i < count; i++) {
			vec4 c = CURVE(first + i);
			d = min(d, edge(q, c.xy, c.zw));
		}
		return d * s.b.w - s.b.z;
	}
	return box(p, min(p0, p1), max(p0, p1), s.b.z);
}
vec2 crossings(float y0, float y1, float y2, float x0, float x1, float x2, float scale)
{
	uint code = (0x2E74u >> ((y0 > 0.0 ? 2u : 0u) + (y1 > 0.0 ? 4u : 0u) + (y2 > 0.0 ? 8u : 0u))) & 3u;
	vec2 sum = vec2(0.0, 0.0);
	if (code == 0u) return sum;
	float a = y0 - y1 * 2.0 + y2, b = y0 - y1;
	float ax = x0 - x1 * 2.0 + x2, bx = x0 - x1;
	float t1, t2;
	if (abs(a) < 0.25) { t1 = y0 / (2.0 * b); t2 = t1; }
	else { float d = sqrt(max(b * b - a * y0, 0.0)); t1 = (b - d) / a; t2 = (b + d) / a; }
	if ((code & 1u) != 0u) {
		float x = ((ax * t1 - bx * 2.0) * t1 + x0) * scale;
		sum.x += clamp(x + 0.5, 0.0, 1.0);
		sum.y = max(sum.y, clamp(1.0 - abs(x) * 2.0, 0.0, 1.0));
	}
	if (code > 1u) {
		float x = ((ax * t2 - bx * 2.0) * t2 + x0) * scale;
		sum.x -= clamp(x + 0.5, 0.0, 1.0);
		sum.y = max(sum.y, clamp(1.0 - abs(x) * 2.0, 0.0, 1.0));
	}
	return sum;
}
float glyph(Prim s, vec2 p, float scale)
{
	vec2 q = (p - s.uv.xy) / s.b.w;
	float unit = scale * s.b.w;
	int first = int(s.b.x), count = int(s.b.y);
	vec2 h = vec2(0.0, 0.0), v = vec2(0.0, 0.0);
	for (int i = 0; i < count; i++) {
		vec4 c = CURVE(first + i * 2) - vec4(q, q);
		vec2 c2 = CURVE(first + i * 2 + 1).xy - q;
		vec2 r = crossings(c.y, c.w, c2.y, c.x, c.z, c2.x, unit);
		h = vec2(h.x + r.x, max(h.y, r.y));
		r = crossings(c.x, c.z, c2.x, c.y, c.w, c2.y, unit);
		v = vec2(v.x + r.x, max(v.y, r.y));
	}
	float x = abs(h.x), y = abs(v.x);
	return clamp(max((x * h.y + y * v.y) / max(h.y + v.y, 1.0 / 65536.0), min(x, y)), 0.0, 1.0);
}
vec4 linearTexel(vec2 at, vec2 lo, vec2 hi)
{
	vec2 q = at - vec2(0.5, 0.5), f = floor(q), w = q - f;
	vec2 a = clamp(f, lo, hi), b = clamp(f + vec2(1.0, 1.0), lo, hi);
	vec4 top = TEXEL(ivec2(int(a.x), int(a.y))) * (1.0 - w.x) + TEXEL(ivec2(int(b.x), int(a.y))) * w.x;
	vec4 bottom = TEXEL(ivec2(int(a.x), int(b.y))) * (1.0 - w.x) + TEXEL(ivec2(int(b.x), int(b.y))) * w.x;
	return top * (1.0 - w.y) + bottom * w.y;
}
vec4 image(Prim s, vec2 p, vec4 inv)
{
	vec2 size = s.a.zw - s.a.xy, scale = (s.uv.zw - s.uv.xy) / size;
	vec2 at = s.uv.xy + (p - s.a.xy) * scale;
	vec2 lo = floor(min(s.uv.xy, s.uv.zw)), hi = ceil(max(s.uv.xy, s.uv.zw)) - vec2(1.0, 1.0);
	if ((s.kind & 256u) == 0u) {
		vec2 c = clamp(floor(at), lo, hi);
		return TEXEL(ivec2(int(c.x), int(c.y)));
	}
	vec2 dx = vec2(inv.x, inv.y) * scale, dy = vec2(inv.z, inv.w) * scale;
	int nx = int(clamp(ceil(length(dx) - 0.01), 1.0, 8.0)), ny = int(clamp(ceil(length(dy) - 0.01), 1.0, 8.0));
	vec4 sum = vec4(0.0, 0.0, 0.0, 0.0);
	for (int j = 0; j < ny; j++)
		for (int i = 0; i < nx; i++)
			sum += linearTexel(at + dx * ((float(i) + 0.5) / float(nx) - 0.5) + dy * ((float(j) + 0.5) / float(ny) - 0.5), lo, hi);
	return sum / float(nx * ny);
}
float encode(float c) { return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1.0 / 2.4) - 0.055; }
vec4 shade(Prim s, vec2 frag)
{
	if (frag.x < s.clip.x || frag.y < s.clip.y || frag.x > s.clip.z || frag.y > s.clip.w) return vec4(0.0, 0.0, 0.0, 0.0);
	float det = s.m.x * s.m.w - s.m.y * s.m.z;
	if (det == 0.0) return vec4(0.0, 0.0, 0.0, 0.0);
	vec4 inv = vec4(s.m.w, -s.m.y, -s.m.z, s.m.x) / det;
	vec2 d = frag - s.t;
	vec2 p = vec2(inv.x * d.x + inv.z * d.y, inv.y * d.x + inv.w * d.y);
	float scale = sqrt(abs(det));
	uint k = s.kind & 255u;
	float cover = k == 7u ? glyph(s, p, scale) : clamp(0.5 - distanceTo(s, p, k) * scale, 0.0, 1.0);
	vec4 c = vec4(s.ink.rgb * s.ink.a, s.ink.a);
	if (k == 5u) {
		vec4 t = image(s, p, inv);
		c = vec4(t.rgb * c.rgb, t.a * c.a);
	}
	c *= cover;
	if ((s.kind & 512u) != 0u)
		c = vec4(encode(clamp(c.r, 0.0, 1.0)), encode(clamp(c.g, 0.0, 1.0)), encode(clamp(c.b, 0.0, 1.0)), c.a);
	if ((s.kind & 1024u) != 0u) c.a = 1.0;
	return c;
}`;
	// ---- end of core.glsl

	const HEAD = `#version 300 es
	precision highp float;
	precision highp int;
	precision highp sampler2D;
	precision highp isampler2D;
	uniform sampler2D tex;
	uniform isampler2D curves;
	uniform vec4 view;
	#define TEXEL(at) texelFetch(tex, at, 0)
	#define CURVE(i) vec4(texelFetch(curves, ivec2((i) & ${CURVES - 1}, (i) / ${CURVES}), 0))
	`;
	const VERTEX = HEAD + CORE + `
	layout(location = 0) in vec4 a; layout(location = 1) in vec4 b; layout(location = 2) in vec4 ink;
	layout(location = 3) in vec4 uv; layout(location = 4) in vec4 m; layout(location = 5) in vec2 t;
	layout(location = 6) in uint kind; layout(location = 7) in vec4 clip;
	flat out vec4 a_, b_, ink_, uv_, m_, clip_; flat out vec2 t_; flat out uint kind_;
	void main() {
		vec2 at = place(Prim(a, b, ink, uv, m, t, kind, 0u, clip), gl_VertexID) / view.xy * 2.0 - 1.0;
		gl_Position = vec4(at.x, at.y * view.z, 0.0, 1.0);
		a_ = a; b_ = b; ink_ = ink; uv_ = uv; m_ = m; t_ = t; kind_ = kind; clip_ = clip;
	}`;
	const FRAGMENT = HEAD + CORE + `
	flat in vec4 a_, b_, ink_, uv_, m_, clip_; flat in vec2 t_; flat in uint kind_;
	out vec4 color;
	void main() {
		color = shade(Prim(a_, b_, ink_, uv_, m_, t_, kind_, 0u, clip_),
			vec2(gl_FragCoord.x, view.z < 0.0 ? view.y - gl_FragCoord.y : gl_FragCoord.y));
	}`;

	const linear = v => v < 0 ? -linear(-v) : v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
	const encoded = v => v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055;

	return host => {
		const { make, take, fail, illegal } = host;
		let gl = null, w = 0, h = 0, program, view, buffer, fonts = null, count = 0, runs = [];
		const bytes = new ArrayBuffer(MAX * SIZE), F = new Float32Array(bytes), U = new Uint32Array(bytes);
		const images = [];				// 0 is the canvas: texture, fbo, w, h
		let nothing, pixels = null, pixelsOf = -1;
		const keys = new Set();
		let mx = 0, my = 0, mb = 0;

		// what PUSH keeps
		const fresh = () => ({ ink: [1, 1, 1, 1], m: [1, 0, 0, 1], t: [0, 0], clip: [-1e9, -1e9, 1e9, 1e9],
			font: 0, size: 16, blend: 0, smooth: SMOOTH, target: 0 });
		const copy = s => ({ ...s, ink: s.ink.slice(), m: s.m.slice(), t: s.t.slice(), clip: s.clip.slice() });
		let S = fresh();
		const stack = [];

		const need = () => { if (!gl) illegal(); };
		// the browser may take the context away (the driver was reset, the memory is full, the tab
		// slept). WebGL then goes on doing nothing, and all images are gone: that has to be said.
		const alive = () => { if (gl.isContextLost()) fail("WebGL: the browser has lost the graphics context"); };
		const picture = n => { need(); if (n < 1 || n >= images.length) illegal(); return images[n]; };

		const newImage = (width, height, data) => {
			const texture = gl.createTexture(), fbo = gl.createFramebuffer();
			gl.activeTexture(gl.TEXTURE0);
			gl.bindTexture(gl.TEXTURE_2D, texture);
			gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA16F, width, height);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
			if (data) gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, width, height, gl.RGBA, gl.FLOAT, data);
			gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
			gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
			alive();
			return { texture, fbo, w: width, h: height };
		};

		const BLENDS = () => [
			[gl.ONE, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA],
			[gl.ONE, gl.ONE, gl.ZERO, gl.ONE],
			[gl.DST_COLOR, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE],
			[gl.ONE, gl.ONE_MINUS_SRC_COLOR, gl.ONE, gl.ONE_MINUS_SRC_ALPHA],
			[gl.ZERO, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE_MINUS_SRC_ALPHA]];
		let blends;

		const flush = () => {
			if (!count) return;
			alive();
			gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
			gl.bufferSubData(gl.ARRAY_BUFFER, 0, new Uint8Array(bytes, 0, count * SIZE));
			gl.activeTexture(gl.TEXTURE0);
			runs.forEach((run, i) => {
				const n = (i + 1 < runs.length ? runs[i + 1].first : count) - run.first;
				if (!n) return;
				const to = run.target < 0 ? { fbo: null, w, h } : images[run.target];
				gl.bindTexture(gl.TEXTURE_2D, (run.texture < 0 ? nothing : images[run.texture]).texture);
				gl.bindFramebuffer(gl.FRAMEBUFFER, to.fbo);
				gl.viewport(0, 0, to.w, to.h);
				gl.uniform4f(view, to.w, to.h, run.target < 0 ? -1 : 1, 0);
				gl.blendFuncSeparate(...blends[run.blend]);
				attributes(run.first);
				gl.drawArraysInstanced(gl.TRIANGLES, 0, 6, n);
			});
			count = 0;
			runs = [];
		};
		const attributes = first => {
			const at = first * SIZE;
			[[0, 4, 0], [1, 4, 16], [2, 4, 32], [3, 4, 48], [4, 4, 64], [5, 2, 80], [7, 4, 96]].forEach(([k, n, o]) =>
				gl.vertexAttribPointer(k, n, gl.FLOAT, false, SIZE, at + o));
			gl.vertexAttribIPointer(6, 1, gl.UNSIGNED_INT, SIZE, at + 88);
		};

		const newRun = () => { const r = { first: count, target: S.target, texture: -1, blend: S.blend }; runs.push(r); return r; };
		const record = (kind, a, b = [0, 0, 0, 0], texture = -1, uv = [0, 0, 0, 0], ink = S.ink) => {
			need();
			if (count === MAX) flush();
			let run = runs[runs.length - 1];
			if (!run || run.target !== S.target || run.blend !== S.blend) run = newRun();
			if (texture >= 0 && run.texture !== texture) {
				if (run.texture >= 0) run = newRun();
				run.texture = texture;
			}
			const i = count++ * WORDS;
			F.set(a, i); F.set(b, i + 4); F.set(ink, i + 8); F.set(uv, i + 12); F.set(S.m, i + 16); F.set(S.t, i + 20);
			U[i + 22] = kind; U[i + 23] = 0;
			F.set(S.clip, i + 24);
			if (pixelsOf === S.target) pixels = null;
		};
		const cover = (ink, blend) => {
			const keep = S, to = images[S.target];
			S = { ...fresh(), target: keep.target, blend };
			if (runs.every(r => r.target === S.target) && blend !== 0 || ink[3] === 1 && runs.every(r => r.target === S.target)) { count = 0; runs = []; }
			record(0, [0, 0, to.w, to.h], [0, 0, 0, 0], -1, [0, 0, 0, 0], ink);
			S = keep;
		};

		const screen = (width, height, title) => {
			const text = take(title);
			if (gl || width < 1 || height < 1 || width > 16384 || height > 16384) illegal();
			w = canvas.width = width;
			h = canvas.height = height;
			if (text && canvas.ownerDocument) canvas.ownerDocument.title = text;
			gl = canvas.getContext("webgl2", { antialias: false, alpha: false, depth: false, preserveDrawingBuffer: true });
			if (!gl) fail("WebGL 2 is not available");
			alive();
			if (!gl.getExtension("EXT_color_buffer_float")) fail("WebGL: floating point images are not available");
			program = gl.createProgram();
			for (const [type, source] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
				const s = gl.createShader(type);
				gl.shaderSource(s, source);
				gl.compileShader(s);
				alive();
				if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) fail("WebGL: " + gl.getShaderInfoLog(s));
				gl.attachShader(program, s);
			}
			gl.linkProgram(program);
			if (!gl.getProgramParameter(program, gl.LINK_STATUS)) fail("WebGL: " + gl.getProgramInfoLog(program));
			gl.useProgram(program);
			view = gl.getUniformLocation(program, "view");
			gl.uniform1i(gl.getUniformLocation(program, "tex"), 0);
			gl.uniform1i(gl.getUniformLocation(program, "curves"), 1);
			blends = BLENDS();
			buffer = gl.createBuffer();
			gl.bindVertexArray(gl.createVertexArray());
			gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
			gl.bufferData(gl.ARRAY_BUFFER, MAX * SIZE, gl.DYNAMIC_DRAW);
			for (let k = 0; k < 8; k++) { gl.enableVertexAttribArray(k); gl.vertexAttribDivisor(k, 1); }
			gl.disable(gl.DITHER);
			gl.enable(gl.BLEND);
			// the curves of the fonts
			const n = Math.ceil(fonts.entries / CURVES), data = new Int16Array(n * CURVES * 4);
			data.set(fonts.curves);
			gl.activeTexture(gl.TEXTURE1);
			gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
			gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA16I, CURVES, n);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
			gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
			gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, CURVES, n, gl.RGBA_INTEGER, gl.SHORT, data);
			nothing = newImage(1, 1);
			images.push(newImage(w, h));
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
			cover([0, 0, 0, 1], 0);
		};

		const flip = async () => {
			need();
			const keep = S;
			S = { ...fresh(), target: -1 };
			record(5 | ENCODE | OPAQUE, [0, 0, w, h], [0, 0, 0, 0], 0, [0, 0, w, h], [1, 1, 1, 1]);
			S = keep;
			flush();
			await new Promise(done => requestAnimationFrame(done));
			alive();
		};

		const point = (x, y) => {
			need();
			const from = images[S.target];
			if (x < 0 || y < 0 || x >= from.w || y >= from.h) return -1;
			flush();
			if (!pixels || pixelsOf !== S.target) {
				pixels = new Float32Array(from.w * from.h * 4);
				pixelsOf = S.target;
				gl.bindFramebuffer(gl.FRAMEBUFFER, from.fbo);
				gl.readPixels(0, 0, from.w, from.h, gl.RGBA, gl.FLOAT, pixels);
				alive();
			}
			const i = (y * from.w + x) * 4, a = S.target ? pixels[i + 3] : 1, k = a > 0 && a < 1 ? 1 / a : 1;
			const byte = v => Math.round(255 * encoded(Math.min(Math.max(v * k, 0), 1)));
			return byte(pixels[i]) << 16 | byte(pixels[i + 1]) << 8 | byte(pixels[i + 2]);
		};

		const color = (r, g, b, a) => [linear(r), linear(g), linear(b), Math.min(Math.max(a, 0), 1)];

		// ---- text
		const font = () => {
			const f = fonts.list[S.font], k = S.size / f.upem;
			return { f, k, pen: f.kind === 6 ? Math.max(f.pen * k, 0.55) : 0, line: (f.ascent + f.descent + f.gap) * k };
		};
		const glyph = (f, c) => { c -= 32; return f.table + 16 * (c >= 0 && c < 352 ? c : 127 - 32); };
		const text = (x, y, handle) => {
			need();
			const s = take(handle), { f, k, pen, line } = font();
			let px = x, py = y + f.ascent * k;
			for (let i = 0; i < s.length; i++) {
				const c = s.charCodeAt(i);
				if (c === 10) { px = x; py += line; continue; }
				if (c === 13) continue;
				const e = glyph(f, c), D = fonts.data, n = D.getUint16(e + 4, true), v = o => D.getInt16(e + o, true) * k;
				if (n) record(f.kind, [px + v(8) - pen, py + v(10) - pen, px + v(12) + pen, py + v(14) + pen],
					[D.getUint32(e, true), n, pen, k], -1, [px, py, 0, 0]);
				px += v(6);
			}
		};
		const textWidth = handle => {
			need();
			const s = take(handle), { f, k } = font();
			let x = 0, most = 0;
			for (let i = 0; i < s.length; i++) {
				const c = s.charCodeAt(i);
				if (c === 10) { x = 0; continue; }
				if (c === 13) continue;
				x += fonts.data.getInt16(glyph(f, c) + 6, true) * k;
				most = Math.max(most, x);
			}
			return most;
		};

		// ---- images
		const decode = async blob => {
			need();
			let bitmap;
			try { bitmap = await createImageBitmap(blob, { premultiplyAlpha: "none", colorSpaceConversion: "none" }); }
			catch (e) { fail("cannot read this file as an image"); }
			// read back through WebGL: a 2D canvas would premultiply in 8 bits
			const width = bitmap.width, height = bitmap.height, t = gl.createTexture(), fbo = gl.createFramebuffer(), raw = new Uint8Array(width * height * 4);
			gl.activeTexture(gl.TEXTURE0);
			gl.bindTexture(gl.TEXTURE_2D, t);
			gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, bitmap);
			gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
			gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
			gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, raw);
			alive();
			gl.deleteFramebuffer(fbo);
			gl.deleteTexture(t);
			const data = new Float32Array(raw.length), lut = Array.from({ length: 256 }, (_, i) => linear(i / 255));
			for (let i = 0; i < raw.length; i += 4) {
				const a = raw[i + 3] / 255;
				data[i] = lut[raw[i]] * a; data[i + 1] = lut[raw[i + 1]] * a; data[i + 2] = lut[raw[i + 2]] * a; data[i + 3] = a;
			}
			images.push(newImage(width, height, data));
			return images.length - 1;
		};
		const drawImage = (n, x, y, dx, dy, sx, sy, sw, sh) => {
			picture(n);
			if (n === S.target) illegal();
			if (dx === 0 || dy === 0) return;
			record(5 | S.smooth, [x, y, x + dx, y + dy], [0, 0, 0, 0], n, [sx, sy, sx + sw, sy + sh], [1, 1, 1, S.ink[3]]);
		};

		return {
			suspending: ["g_flip", "g_embed", "g_load"],
			imports: {
				g_fonts: (p, n) => {
					const data = new DataView(host.memory().buffer.slice(p, p + n)), count = data.getInt32(0, true), at = data.getInt32(4, true), entries = data.getInt32(8, true);
					const list = [];
					for (let i = 0; i < count; i++) {
						const o = 16 + i * (32 + 352 * 16), v = k => data.getInt32(o + 4 * k, true);
						list.push({ kind: v(0), upem: v(1), ascent: v(2), descent: v(3), gap: v(4), pen: v(5), table: o + 32 });
					}
					fonts = { data, list, entries, curves: new Int16Array(data.buffer, at, entries * 4) };
				},
				g_screen: screen,
				g_color: (r, g, b, a) => { need(); S.ink = color(r, g, b, a); },
				g_clear: (r, g, b, a) => { need(); const c = color(r, g, b, a); if (c[3] < 1) cover([0, 0, 0, 1], 4); cover(c, 0); },
				g_erase: () => { need(); if (S.target) cover([0, 0, 0, 1], 4); else cover([0, 0, 0, 1], 0); },
				g_blend: n => { need(); S.blend = n; },
				g_smooth: n => { need(); S.smooth = n ? SMOOTH : 0; },
				g_font: (n, size) => { need(); if (n < 0 || n >= fonts.list.length) illegal(); S.font = n; if (size > 0) S.size = size; },
				g_target: n => { need(); if (n === -1) n = 0; if (n < 0 || n >= images.length) illegal(); S.target = n; },
				g_clip: (x, y, dx, dy) => { need(); const c = S.clip; S.clip = [Math.max(c[0], x), Math.max(c[1], y), Math.min(c[2], x + dx), Math.min(c[3], y + dy)]; },
				g_noclip: () => { need(); S.clip = fresh().clip; },
				g_push: () => { need(); if (stack.length === 64) illegal(); stack.push(copy(S)); },
				g_pop: () => { need(); if (!stack.length) illegal(); S = stack.pop(); },
				g_translate: (x, y) => { need(); S.t[0] += S.m[0] * x + S.m[2] * y; S.t[1] += S.m[1] * x + S.m[3] * y; },
				g_rotate: a => {
					need();
					const c = Math.cos(a), s = Math.sin(a), [p, q, u, v] = S.m;
					S.m = [p * c + u * s, q * c + v * s, u * c - p * s, v * c - q * s];
				},
				g_scale: (x, y) => { need(); S.m = [S.m[0] * x, S.m[1] * x, S.m[2] * y, S.m[3] * y]; },
				g_pset: (x, y) => { x = Math.floor(x); y = Math.floor(y); record(0, [x, y, x + 1, y + 1]); },
				g_line: (x1, y1, x2, y2, t) => record(1, [x1 + 0.5, y1 + 0.5, x2 + 0.5, y2 + 0.5], [0, 0, t / 2, 0]),
				g_rect: (x, y, dx, dy, r) => record(0, [x, y, x + dx, y + dy], [0, 0, r, 0]),
				g_disc: (x, y, r) => record(2, [x + 0.5, y + 0.5, 0, 0], [0, 0, r + 0.5, 0]),
				g_ring: (x, y, r, t) => record(3, [x + 0.5, y + 0.5, 0, 0], [0, 0, r, t / 2]),
				g_triangle: (x1, y1, x2, y2, x3, y3) => record(4, [x1, y1, x2, y2], [x3, y3, 0, 0]),
				g_text: text,
				g_textw: textWidth,
				g_texth: () => { need(); return font().line; },
				g_draw: (n, x, y) => { const i = picture(n); drawImage(n, x, y, i.w, i.h, 0, 0, i.w, i.h); },
				g_drawto: (n, x, y, dx, dy) => { const i = picture(n); drawImage(n, x, y, dx, dy, 0, 0, i.w, i.h); },
				g_drawfrom: drawImage,
				g_image: (dx, dy) => {
					need();
					if (dx < 1 || dy < 1 || dx > 16384 || dy > 16384) illegal();
					images.push(newImage(dx, dy));
					return images.length - 1;
				},
				g_embed: (p, n) => decode(new Blob([host.memory().buffer.slice(p, p + n)])),
				g_load: async handle => {
					const response = await fetch(take(handle)).catch(() => fail("LOADIMAGE: cannot read this file as an image"));
					return decode(await response.blob());
				},
				g_imagew: n => picture(n).w,
				g_imageh: n => picture(n).h,
				g_flip: flip,
				g_point: point,
				g_key: k => { need(); return keys.has(k) ? -1 : 0; },
				g_mousex: () => mx,
				g_mousey: () => my,
				g_mouseb: () => mb,
				g_closed: () => 0,
				g_headroom: () => 1,			// an SDR canvas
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
