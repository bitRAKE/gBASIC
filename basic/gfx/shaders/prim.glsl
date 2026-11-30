// prim.glsl -- the pipeline of prim.slang for OpenGL 4.6, compiled to SPIR-V. See build.cmd
#version 460 core

struct Prim { vec2 p0, p1, p2; float r; uint kind, color, pad; };
layout(std430, binding = 0) readonly buffer Prims { Prim prims[]; };

#ifdef VERTEX
layout(location = 0) uniform vec2 size;
layout(location = 0) flat out uint index;

void main()
{
	Prim p = prims[gl_InstanceID];
	vec2 lo = p.p0, hi = p.p0;
	float grow = 1;
	if (p.kind == 0) hi = p.p1;
	else grow += p.r;
	if (p.kind == 1) { lo = min(p.p0, p.p1); hi = max(p.p0, p.p1); }
	if (p.kind == 3) grow += p.p1.x;
	if (p.kind == 4) { lo = min(p.p0, min(p.p1, p.p2)); hi = max(p.p0, max(p.p1, p.p2)); }
	int v = gl_VertexID;
	vec2 corner = vec2(v == 1 || v == 2 || v == 4, v == 2 || v == 4 || v == 5);
	vec2 at = mix(lo - grow, hi + grow, corner);
	gl_Position = vec4(at / size * 2 - 1, 0, 1);
	index = gl_InstanceID;
}
#else
layout(location = 0) flat in uint index;
layout(location = 0) out vec4 color;

float cross2(vec2 a, vec2 b) { return a.x * b.y - a.y * b.x; }

float edge(vec2 p, vec2 a, vec2 b)
{
	vec2 pa = p - a, ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / max(dot(ba, ba), 1e-12), 0, 1));
}

float distanceTo(Prim s, vec2 p)
{
	if (s.kind == 0) {
		vec2 h = (s.p1 - s.p0) * 0.5;
		float r = min(s.r, min(h.x, h.y));
		vec2 q = abs(p - s.p0 - h) - h + r;
		return length(max(q, 0)) + min(max(q.x, q.y), 0) - r;
	}
	if (s.kind == 1) return edge(p, s.p0, s.p1) - s.r;
	if (s.kind == 2) return length(p - s.p0) - s.r;
	if (s.kind == 3) return abs(length(p - s.p0) - s.r) - s.p1.x;
	float d = min(edge(p, s.p0, s.p1), min(edge(p, s.p1, s.p2), edge(p, s.p2, s.p0)));
	float a = cross2(s.p1 - s.p0, p - s.p0), b = cross2(s.p2 - s.p1, p - s.p1), c = cross2(s.p0 - s.p2, p - s.p2);
	bool inside = (a >= 0 && b >= 0 && c >= 0) || (a <= 0 && b <= 0 && c <= 0);
	return inside ? -d : d;
}

void main()
{
	Prim s = prims[index];
	float coverage = clamp(0.5 - distanceTo(s, gl_FragCoord.xy), 0, 1);
	vec4 c = vec4(s.color & 255u, s.color >> 8 & 255u, s.color >> 16 & 255u, s.color >> 24) / 255;
	color = vec4(c.rgb, c.a * coverage);
}
#endif
