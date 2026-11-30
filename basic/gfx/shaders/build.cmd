@echo off
rem build.cmd -- compile the shaders; needs slangc, dxc, glslang and spirv-val (Vulkan SDK),
rem	and python to copy core.glsl into gfx.js
setlocal
cd /d "%~dp0"
slangc prim.slang -DVULKAN -profile spirv_1_6 -target spirv -O2 -fvk-use-entrypoint-name -entry vertexMain -entry fragmentMain -o prim.vk.spv || exit /b 1
slangc prim.slang -profile sm_6_6 -target dxil -O2 -entry vertexMain -stage vertex -o prim.vs.dxil || exit /b 1
slangc prim.slang -profile sm_6_6 -target dxil -O2 -entry fragmentMain -stage fragment -o prim.ps.dxil || exit /b 1
glslang -G100 --target-env opengl -S vert -DVERTEX prim.glsl -o prim.vert.spv || exit /b 1
glslang -G100 --target-env opengl -S frag prim.glsl -o prim.frag.spv || exit /b 1
spirv-val --target-env vulkan1.4 --scalar-block-layout prim.vk.spv || exit /b 1
spirv-val --target-env opengl4.5 prim.vert.spv || exit /b 1
spirv-val --target-env opengl4.5 prim.frag.spv || exit /b 1
python embed.py || exit /b 1
