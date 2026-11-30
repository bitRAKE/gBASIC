// prim.glsl -- the pipeline of the graphics add-on for OpenGL 4.6, compiled to SPIR-V; what
//	it computes is in core.glsl. See build.cmd
#version 460 core
#extension GL_GOOGLE_include_directive : require

layout(std430, binding = 0) readonly buffer Prims { vec4 prims[]; };
layout(std430, binding = 1) readonly buffer Curves { ivec2 curves[]; };
layout(location = 0) uniform vec4 view;		// width, height, 1 or -1 for the window, first record
layout(location = 1, binding = 0) uniform sampler2D tex;

// four 16-bit numbers
vec4 curve(int i)
{
	ivec2 v = curves[i];
	return vec4(v.x << 16 >> 16, v.x >> 16, v.y << 16 >> 16, v.y >> 16);
}
#define CURVE(i) curve(i)
#define TEXEL(at) texelFetch(tex, at, 0)

#include "core.glsl"

Prim record(uint i)
{
	Prim s;
	i *= 7;
	s.a = prims[i]; s.b = prims[i + 1]; s.ink = prims[i + 2]; s.uv = prims[i + 3]; s.m = prims[i + 4];
	vec4 v = prims[i + 5];
	s.t = v.xy; s.kind = floatBitsToUint(v.z); s.spare = 0;
	s.clip = prims[i + 6];
	return s;
}

#ifdef VERTEX
layout(location = 0) flat out uint index;

void main()
{
	index = gl_InstanceID + uint(view.w);
	vec2 at = place(record(index), gl_VertexID) / view.xy * 2 - 1;
	gl_Position = vec4(at.x, at.y * view.z, 0, 1);
}
#else
layout(location = 0) flat in uint index;
layout(location = 0) out vec4 color;

void main()
{
	color = shade(record(index), vec2(gl_FragCoord.x, view.z < 0 ? view.y - gl_FragCoord.y : gl_FragCoord.y));
}
#endif
