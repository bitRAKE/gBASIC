// core.glsl -- what the graphics add-on computes per vertex and per pixel, once for all
//	back-ends: prim.slang defines the GLSL names it needs, prim.glsl and gfx.js use it as
//	it is. The includer provides TEXEL(ivec2) and CURVE(int).
//
//	A primitive is an instance: six vertices cover its bounds, the fragment shader computes
//	how much of the pixel it covers. Coordinates in a record are local, (m, t) takes them to
//	the target. Colours are linear, and premultiplied when they leave.
//
//	kind	a		b			uv
//	0 box	corners		z radius
//	1 line	ends		z half width
//	2 disc	xy centre	z radius
//	3 ring	xy centre	z radius, w half width
//	4 tri	two corners	xy third one
//	5 image	corners		z radius		source rectangle, in texels
//	6 pen	corners		x first segment, y how many, z half width, w size of a font unit
//	7 glyph	corners		x first curve, ...	xy where the baseline starts (6, 7)
//	+256 smooth image, +512 encode as sRGB, +1024 opaque

struct Prim { vec4 a, b, ink, uv, m; vec2 t; uint kind, spare; vec4 clip; };

float cross2(vec2 a, vec2 b) { return a.x * b.y - a.y * b.x; }

float edge(vec2 p, vec2 a, vec2 b)
{
	vec2 pa = p - a, ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0.0, 1.0));
}

// vertex v of six -> position in the target
vec2 place(Prim s, int v)
{
	uint k = s.kind & 255u;
	vec2 lo = min(s.a.xy, s.a.zw), hi = max(s.a.xy, s.a.zw);
	float grow = 0.0;
	if (k == 1u) grow = s.b.z;
	if (k == 2u || k == 3u) { lo = s.a.xy; hi = s.a.xy; grow = s.b.z + s.b.w; }
	if (k == 4u) { lo = min(lo, s.b.xy); hi = max(hi, s.b.xy); }
	// one pixel more on every side: the smallest stretch of (m) tells how much that is here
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

// Outline glyphs: how often do rays from the pixel to the right and downwards cross the
// curves, with a crossing inside the pixel counted in part. Which of the two solutions of a
// quadratic counts follows from the signs of its three points alone, so that nothing is
// missed and nothing is counted twice where curves meet. (E. Lengyel, "GPU-Centered Font
// Rendering Directly from Glyph Outlines", 2017; the patent is in the public domain now.)
//	y0 y1 y2 across the ray, x0 x1 x2 along it -> crossings, weight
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

// texel coordinates; the source rectangle keeps its neighbours out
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
	// where a pixel covers several texels, average over it: up to 8 x 8 samples
	vec2 dx = vec2(inv.x, inv.y) * scale, dy = vec2(inv.z, inv.w) * scale;
	int nx = int(clamp(ceil(length(dx) - 0.01), 1.0, 8.0)), ny = int(clamp(ceil(length(dy) - 0.01), 1.0, 8.0));
	vec4 sum = vec4(0.0, 0.0, 0.0, 0.0);
	for (int j = 0; j < ny; j++)
		for (int i = 0; i < nx; i++)
			sum += linearTexel(at + dx * ((float(i) + 0.5) / float(nx) - 0.5) + dy * ((float(j) + 0.5) / float(ny) - 0.5), lo, hi);
	return sum / float(nx * ny);
}

float encode(float c) { return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1.0 / 2.4) - 0.055; }

// frag = centre of the pixel -> premultiplied colour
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
}
