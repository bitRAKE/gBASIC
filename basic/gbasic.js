// gbasic.js -- host of the WebAssembly projection
//	runBasic(bytes, { write(text), readLine() -> string or null, addons }) -> exit code
//	an add-on is a function(host) -> { imports, suspending }, see gfx/gfx.js; functions
//	listed as suspending return promises, for which the program waits
"use strict";

async function runBasic(bytes, io) {
	class Stop { constructor(code) { this.code = code; } }
	let memory, seed = 327680;
	const utf8 = new TextDecoder();
	const fail = m => { io.write("Runtime error: " + m + "\n"); throw new Stop(1); };
	const illegal = () => fail("Illegal function call");

	// strings: handles with one owner each, 0 is the empty string
	const heap = [""], free = [];
	const make = s => {
		if (!s) return 0;
		const h = free.length ? free.pop() : heap.length;
		heap[h] = s;
		return h;
	};
	const drop = h => { if (h) { heap[h] = null; free.push(h); } };
	const take = h => { const s = heap[h]; drop(h); return s; };
	const bytesAt = (p, n) => utf8.decode(new Uint8Array(memory.buffer, p, n));

	// numbers the way VarBstrFromR8 and VarBstrFromR4 write them, with 15 and 7 digits
	const fmt = (v, digits = 15) => {
		if (!isFinite(v)) fail("Overflow");
		if (v === 0) return "0";
		const [m, e] = Math.abs(v).toExponential(digits - 1).split("e");
		const x = +e, d = (m[0] + m.slice(2)).replace(/0+$/, ""), n = d.length;
		let s;
		if (x >= digits || (x < 0 && n - 1 - x > digits))
			s = d[0] + (n > 1 ? "." + d.slice(1) : "") + "E" + (x < 0 ? "-" : "+") + String(Math.abs(x)).padStart(2, "0");
		else if (x < 0) s = "0." + "0".repeat(-x - 1) + d;
		else if (n <= x + 1) s = d + "0".repeat(x + 1 - n);
		else s = d.slice(0, x + 1) + "." + d.slice(x + 1);
		return v < 0 ? "-" + s : s;
	};
	const val = s => {
		const m = /^[ \t]*([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)/.exec(s);
		return m ? Number(m[1]) : 0;
	};
	const d2i = a => {
		let r = Math.floor(a);
		const d = a - r;
		if (d > 0.5 || (d === 0.5 && r % 2)) r++;
		if (!(r >= -2147483648 && r <= 2147483647)) fail("Overflow");
		return r | 0;
	};
	const line = () => { const s = io.readLine(); if (s === null) fail("Input past end"); return s; };
	const far = a => { if (!(Math.abs(a) < 9223372036854775808)) illegal(); return a; };
	const upper = s => s.replace(/[a-z]/g, c => c.toUpperCase());
	const lower = s => s.replace(/[A-Z]/g, c => c.toLowerCase());
	const truth = c => c ? -1 : 0;
	const entry = (p, want) => {
		const view = new DataView(memory.buffer), tag = view.getInt32(p, true);
		if (tag !== want) fail(tag === 2 ? "Out of DATA" : "Type mismatch in DATA");
		return view;
	};
	const start = performance.now();
	const next = () => seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;

	const g = {
		// strings
		s_const: (p, n) => make(bytesAt(p, n)),
		s_dup: h => make(heap[h]),
		s_drop: drop,
		s_add: (a, b) => { const x = take(a), y = take(b); return make(x + y); },
		s_len: a => take(a).length,
		s_asc: a => { const s = take(a); return s ? s.charCodeAt(0) : illegal(); },
		s_val: a => val(take(a)),
		s_ucase: a => make(upper(take(a))),
		s_lcase: a => make(lower(take(a))),
		s_left: (a, n) => n < 0 ? illegal() : make(take(a).slice(0, n)),
		s_right: (a, n) => { if (n < 0) illegal(); const s = take(a); return make(s.slice(Math.max(0, s.length - n))); },
		s_mid: (a, at, n) => n < 0 || at < 1 ? illegal() : make(take(a).substr(at - 1, n)),
		s_instr: (a, b) => { const x = take(a), y = take(b); return x.indexOf(y) + 1; },
		i_chr: n => n < 0 || n > 65535 ? illegal() : make(String.fromCharCode(n)),
		i_str: n => make(String(n)),
		f_str: v => make(fmt(v, 7)),
		d_str: v => make(fmt(v)),
		// input, output, data
		i_print: n => io.write(String(n)),
		f_print: v => io.write(fmt(v, 7)),
		d_print: v => io.write(fmt(v)),
		s_print: a => io.write(take(a)),
		x_nl: () => io.write("\n"),
		s_input: () => make(line()),
		d_input: () => val(line()),
		i_input: () => d2i(val(line())),
		d_read: p => entry(p, 0).getFloat64(p + 8, true),
		s_read: p => { const v = entry(p, 1); return make(bytesAt(v.getInt32(p + 8, true), v.getInt32(p + 12, true))); },
		i_drop: () => {},
		f_drop: () => {},
		d_drop: () => {},
		// integers
		i_idiv: (a, b) => b ? (a / b) | 0 : fail("Division by zero"),
		i_mod: (a, b) => b ? (a % b) | 0 : fail("Division by zero"),
		i_abs: a => Math.abs(a) | 0,
		i_sgn: a => Math.sign(a),
		// floating point
		d_sgn: a => Math.sign(a),
		d_pow: (a, b) => {
			if (a === 0 && b < 0) fail("Division by zero");
			if (a < 0 && b !== Math.floor(b)) illegal();
			return Math.pow(a, b);
		},
		d_atn: Math.atn || Math.atan,
		d_exp: Math.exp,
		d_log: a => a > 0 ? Math.log(a) : illegal(),
		d_sqr: a => a < 0 ? illegal() : Math.sqrt(a),
		d_sin: a => Math.sin(far(a)),
		d_cos: a => Math.cos(far(a)),
		d_tan: a => Math.tan(far(a)),
		x_d2i: d2i,
		d_rnd: () => (next() >>> 1) / 2147483648,
		f_rnd: () => (next() >>> 8) / 16777216,
		x_randomize: n => { seed = n >>> 0; },
		x_timer: () => (performance.now() - start) / 1000,
		x_clock: () => Date.now() | 0,
		x_end: () => { throw new Stop(0); },
		x_error: n => fail(["Subscript out of range", "Division by zero", "RETURN without GOSUB"][n]),
	};
	for (const [op, f] of Object.entries({
		eq: (a, b) => a === b, ne: (a, b) => a !== b, lt: (a, b) => a < b,
		le: (a, b) => a <= b, gt: (a, b) => a > b, ge: (a, b) => a >= b }))
		g["s_" + op] = (a, b) => { const x = take(a), y = take(b); return truth(f(x, y)); };

	let waits = false;
	for (const addon of io.addons || []) {
		const { imports, suspending = [] } = addon({ make, take, fail, illegal, memory: () => memory });
		Object.assign(g, imports);
		for (const name of suspending) {
			if (WebAssembly.Suspending) { g[name] = new WebAssembly.Suspending(imports[name]); waits = true; }
			else g[name] = () => fail("this needs a browser with JavaScript Promise Integration");
		}
	}

	// the module imports the whole table; operations it encodes itself are never called
	const module = await WebAssembly.compile(bytes);
	for (const i of WebAssembly.Module.imports(module))
		if (!g[i.name]) g[i.name] = () => { throw new Error("gbasic.js: no " + i.name); };
	const instance = await WebAssembly.instantiate(module, { g });
	memory = instance.exports.memory;
	const main = waits ? WebAssembly.promising(instance.exports.main) : instance.exports.main;
	try { await main(); } catch (e) {
		if (e instanceof Stop) return e.code;
		throw e;
	}
	return 0;
}

if (typeof module !== "undefined") module.exports = { runBasic };
