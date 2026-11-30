// prim.slang -- the one pipeline of the graphics add-on, for Vulkan (SPIR-V) and D3D12 (DXIL)
//	A primitive is an instance: six vertices cover its bounds, the fragment shader
//	computes the signed distance to the shape in pixels.   See build.cmd

struct Prim
{
	float2 p0, p1, p2;
	float  r;
	uint   kind;			// 0 box  1 segment  2 disc  3 ring  4 triangle
	uint   color;			// RGBA8, red in the low byte
	uint   pad;
};

#ifdef VULKAN
struct Push { Prim *prims; float2 size; };
[vk::push_constant] Push push;
#define PRIM(i) push.prims[i]
#define SIZE push.size
#define VERTEX SV_VulkanVertexID
#define INSTANCE SV_VulkanInstanceID
#define UP 1
#else
cbuffer Push : register(b0) { float2 size; };
StructuredBuffer<Prim> prims : register(t0);
#define PRIM(i) prims[i]
#define SIZE size
#define VERTEX SV_VertexID
#define INSTANCE SV_InstanceID
#define UP -1
#endif

struct Varying
{
	float4 position : SV_Position;
	nointerpolation uint index : INDEX;
};

[shader("vertex")]
Varying vertexMain(uint v : VERTEX, uint i : INSTANCE)
{
	Prim p = PRIM(i);
	float2 lo = p.p0, hi = p.p0;
	float grow = 1;
	if (p.kind == 0) hi = p.p1;
	else grow += p.r;
	if (p.kind == 1) { lo = min(p.p0, p.p1); hi = max(p.p0, p.p1); }
	if (p.kind == 3) grow += p.p1.x;
	if (p.kind == 4) { lo = min(p.p0, min(p.p1, p.p2)); hi = max(p.p0, max(p.p1, p.p2)); }
	float2 corner = float2(v == 1 || v == 2 || v == 4 ? 1 : 0, v == 2 || v == 4 || v == 5 ? 1 : 0);
	float2 at = lerp(lo - grow, hi + grow, corner);
	float2 ndc = at / SIZE * 2 - 1;
	Varying o;
	o.position = float4(ndc.x, ndc.y * UP, 0, 1);
	o.index = i;
	return o;
}

float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }

float edge(float2 p, float2 a, float2 b)
{
	float2 pa = p - a, ba = b - a;
	return length(pa - ba * saturate(dot(pa, ba) / max(dot(ba, ba), 1e-12)));
}

float distanceTo(Prim s, float2 p)
{
	switch (s.kind)
	{
	case 0:
		{
			float2 h = (s.p1 - s.p0) * 0.5;
			float r = min(s.r, min(h.x, h.y));
			float2 q = abs(p - s.p0 - h) - h + r;
			return length(max(q, 0)) + min(max(q.x, q.y), 0) - r;
		}
	case 1:
		return edge(p, s.p0, s.p1) - s.r;
	case 2:
		return length(p - s.p0) - s.r;
	case 3:
		return abs(length(p - s.p0) - s.r) - s.p1.x;
	default:
		{
			float d = min(edge(p, s.p0, s.p1), min(edge(p, s.p1, s.p2), edge(p, s.p2, s.p0)));
			float a = cross2(s.p1 - s.p0, p - s.p0), b = cross2(s.p2 - s.p1, p - s.p1), c = cross2(s.p0 - s.p2, p - s.p2);
			bool inside = (a >= 0 && b >= 0 && c >= 0) || (a <= 0 && b <= 0 && c <= 0);
			return inside ? -d : d;
		}
	}
}

[shader("fragment")]
float4 fragmentMain(Varying v) : SV_Target
{
	Prim s = PRIM(v.index);
	float coverage = saturate(0.5 - distanceTo(s, v.position.xy));
	float4 c = float4(s.color & 255, s.color >> 8 & 255, s.color >> 16 & 255, s.color >> 24) / 255;
	return float4(c.rgb, c.a * coverage);
}
