# Graphics add-on

```
build prog.gbas x64 vulkan		or opengl, dx12
build prog.gbas wasm webgl		run it with gbasic.html

fasm2 -i "include 'basic/x64.g'" -i "include 'basic/gfx/vulkan.g'" -i "include 'basic/basic.g'" prog.gbas
```

A back-end is included after its target. A program that does not draw is not affected by it.

## Language

```
SCREEN width, height [, title$]		opens the window, once; clears it, colour white
CLS [r, g, b]
COLOR r, g, b [, alpha]			0..1, for everything that follows
PSET x, y
LINE x1, y1, x2, y2 [, width]		round ends
RECT x, y, width, height [, corner radius]
DISC x, y, radius
CIRCLE x, y, radius [, width]
TRIANGLE x1, y1, x2, y2, x3, y3
FLIP					show it, wait for the display, process events

POINT(x, y)				colour as $RRGGBB, -1 outside
KEY(code)				-1 while the key is down (virtual key codes)
MOUSEX  MOUSEY  MOUSEB			position on the canvas, buttons: 1 left, 2 right, 4 middle
CLOSED					-1 after the window was asked to close
GPU$					back-end and device
```

Coordinates are doubles, y points down. Pixel (x, y) covers x..x+1, y..y+1: `RECT 10, 10, 5, 5` fills exactly 25 pixels, and
`PSET`, `LINE`, `DISC` and `CIRCLE` refer to pixel centres. Edges are antialiased. The canvas keeps its content from frame
to frame and its size when the window is resized. The window appears at the first `FLIP`.

`GBASIC_GPU=n` in the environment selects an adapter (Vulkan, Direct3D).

## How it works

Every primitive is one 40-byte record in a mapped buffer. The vertex shader reads it there and places six vertices around
it, the fragment shader computes the signed distance to the shape. A frame is one draw call per 16384 records, into a
persistent RGBA8 canvas that `FLIP` copies to the window. Two frames are in flight.

| | device API | shaders | |
|---|---|---|---|
| `vulkan.g` | Vulkan 1.4 | SPIR-V 1.6 | dynamic rendering, synchronization2, timeline semaphore, buffer addresses instead of descriptors, maintenance5 |
| `opengl.g` | OpenGL 4.6 core | SPIR-V | direct state access, persistent mapping |
| `dx12.g` | Direct3D 12, `ID3D12Device10` | DXIL 6.6 | enhanced barriers, root descriptors only, flip model |
| `webgl.g`, `gfx.js` | WebGL 2 | GLSL ES 3.00 | `FLIP` suspends the module: JavaScript Promise Integration |

The compiled shaders are part of the repository; `shaders/build.cmd` makes them from `prim.slang` (Vulkan, Direct3D) and
`prim.glsl` (OpenGL). WebGL has its source in `gfx.js`.

`-i "GFX_DEBUG = 1"` in front turns on the Direct3D debug layer or the OpenGL debug context and prints what they report.
For Vulkan set `VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation`.

## Files

`table.g` the operations, class `g` of the IR · `gfx.g` statements and functions · `window.g` the part that the native
back-ends share; its header lists the five routines a back-end provides.

## Tests

`tests/gfx/pixels.py` draws random scenes with every back-end and compares each pixel with a software renderer of its own.
`tests/gfx/window.ps1` resizes, minimizes, maximizes and closes the window of a running program.

## Limits

x64 and wasm only. fasm2 is required for the native back-ends. No text, images, off-screen canvases or 3D yet. Blending
happens in the 8-bit canvas, without sRGB conversion. In the browser `CLOSED` is always 0.
