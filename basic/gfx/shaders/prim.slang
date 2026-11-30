// prim.slang -- the pipeline of the graphics add-on for Vulkan (SPIR-V) and Direct3D 12
//	(DXIL); what it computes is in core.glsl. See build.cmd
#define vec2 float2
#define vec3 float3
#define vec4 float4
#define ivec2 int2

#ifdef VULKAN
struct Push { float4 *prims; int2 *curves; float2 size; };
[vk::push_constant] Push push;
[vk::binding(0, 0)] Texture2D<float4> tex;
#define DATA(i) push.prims[i]
#define PAIR(i) push.curves[i]
#define SIZE push.size
#define VERTEX SV_VulkanVertexID
#define INSTANCE SV_VulkanInstanceID
#define UP 1
#else
cbuffer Push : register(b0) { float2 size; uint first; };
StructuredBuffer<float4> prims : register(t0);
StructuredBuffer<int2> curves : register(t1);
Texture2D<float4> tex : register(t2);
#define DATA(i) prims[i]
#define PAIR(i) curves[i]
#define SIZE size
#define VERTEX SV_VertexID
#define INSTANCE SV_InstanceID
#define UP -1
#endif

// four 16-bit numbers
float4 curve(int i)
{
	int2 v = PAIR(i);
	return float4(v.x << 16 >> 16, v.x >> 16, v.y << 16 >> 16, v.y >> 16);
}
#define CURVE(i) curve(i)
#define TEXEL(at) tex.Load(int3(at, 0))

#include "core.glsl"

Prim record(uint i)
{
	Prim s;
	i *= 7;
	s.a = DATA(i); s.b = DATA(i + 1); s.ink = DATA(i + 2); s.uv = DATA(i + 3); s.m = DATA(i + 4);
	float4 v = DATA(i + 5);
	s.t = v.xy; s.kind = asuint(v.z); s.spare = 0;
	s.clip = DATA(i + 6);
	return s;
}

struct Varying
{
	float4 position : SV_Position;
	nointerpolation uint index : INDEX;
};

[shader("vertex")]
Varying vertexMain(uint v : VERTEX, uint i : INSTANCE)
{
#ifndef VULKAN
	i += first;			// SV_InstanceID does not count it
#endif
	float2 at = place(record(i), int(v)) / SIZE * 2 - 1;
	Varying o;
	o.position = float4(at.x, at.y * UP, 0, 1);
	o.index = i;
	return o;
}

[shader("fragment")]
float4 fragmentMain(Varying v) : SV_Target
{
	return shade(record(v.index), v.position.xy);
}
