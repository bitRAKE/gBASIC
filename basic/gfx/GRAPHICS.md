# Graphics add-on

```
build prog.gbas x64 vulkan		or opengl, dx12
build prog.gbas wasm webgl		run it with basic/gbasic.html

fasm2 -i "include 'basic/x64.g'" -i "include 'basic/gfx/vulkan.g'" -i "include 'basic/basic.g'" prog.gbas
```

A back-end is included after its target. The same program draws the same picture with each of them. A program that does
not draw is not affected by the add-on.

## The first picture

```
SCREEN 400, 300
COLOR 1, 0.5, 0
DISC 200, 150, 80
DO : FLIP : LOOP UNTIL CLOSED
```

`SCREEN` makes a window, `COLOR` chooses a paint, `DISC` draws with it, `FLIP` shows what was drawn. Drawing goes to a
*canvas* that nobody sees until `FLIP`; that is how a picture can be changed piece by piece without flickering. The canvas
keeps its content: what is not drawn over, or removed with `CLEAR`, is still there in the next picture.

Positions are pixels. `0, 0` is the upper left corner, x grows to the right and y **downwards**. They need not be whole
numbers: half a pixel is drawn as half covered.

In the descriptions below, `[...]` may be left out.

## Window and time

| | |
|---|---|
| `SCREEN width, height [, title$]` | Opens the window with a black canvas of that size. Comes first, once. Nothing is visible before the first `FLIP`. |
| `FLIP` | Shows the canvas and waits for the display, so a loop with one `FLIP` runs once per picture of the monitor (60, 144, ... times a second). Also processes what happened to the window. |
| `CLOSED` | -1 after the window was asked to close, else 0. In the browser always 0. |
| `KEY(code)` | -1 while that key is down: `27` Escape, `32` space, `37 38 39 40` the arrows left, up, right, down, `65`..`90` the letters, `48`..`57` the digits. (Virtual key codes.) |
| `MOUSEX` `MOUSEY` | Where the mouse is, in pixels of the canvas. |
| `MOUSEB` | Buttons that are down, added up: 1 left, 2 right, 4 middle. `IF MOUSEB AND 2 THEN ...` |
| `GPU$` | Back-end and device, for showing. |
| `HEADROOM` | How bright the display can go, where 1 is white: 1 on an ordinary display, more in HDR. See *Colour*. |

When the window is resized, the canvas keeps its size and is shown scaled.

## Colour

| | |
|---|---|
| `COLOR red, green, blue [, alpha]` | The paint for everything that follows. 0 is none of it, 1 all of it: `COLOR 1, 0, 0` red, `COLOR 1, 1, 0` yellow, `COLOR 0.5, 0.5, 0.5` grey. Alpha is how opaque it is: 1 covers what is below, 0.5 mixes half and half, 0 is invisible. At the start: white. |
| `CLEAR` | Empties the canvas: everything black. (An image becomes transparent, see *Images*.) |
| `CLEAR red, green, blue [, alpha]` | Fills all of it with that colour. Does not change `COLOR`, and ignores `CLIP` and the transformation. |

A red, green or blue value above 1 is *brighter than white*. An HDR display shows it so, up to `HEADROOM` (in linear light),
others show white. Values are sRGB, as everywhere on computers: 0.5 *looks* half as bright as 1. Mixing happens in linear
light, as with real light, with half precision floating point numbers.

## Shapes

A shape is drawn in the present `COLOR`. Its edges are smooth.

| | draws | |
|---|---|---|
| `PSET x, y` | **one pixel** ("point set") | Fills the single pixel in column x, row y, with the present colour. `PSET 0, 0` is the one in the corner. This is the smallest thing that can be drawn; `POINT` reads it back. Fractions are cut off. |
| `LINE x1, y1, x2, y2 [, width]` | a straight line | From the middle of one pixel to the middle of another. 1 pixel wide if not said otherwise, round at the ends. |
| `RECT x, y, width, height [, radius]` | a filled rectangle | x, y is its upper left corner. With a radius the corners are round; half the height makes a pill. `RECT 10, 10, 5, 5` fills exactly 25 pixels. |
| `DISC x, y, radius` | a filled circle | x, y is the pixel in its middle. |
| `CIRCLE x, y, radius [, width]` | the outline of a circle | 1 pixel wide if not said otherwise. |
| `TRIANGLE x1, y1, x2, y2, x3, y3` | a filled triangle | The three corners, in any order. |
| `POINT(x, y)` | *reads* one pixel | Its colour as a number, `$RRGGBB`: `POINT(0, 0) = $FF0000` asks for red. -1 outside. Reads what was drawn so far, shown or not. |

What is where: pixel (x, y) is the little square from x to x+1 and from y to y+1. `RECT` and `TRIANGLE` count from the corners of
pixels, `PSET`, `LINE`, `DISC` and `CIRCLE` from their middles. So `RECT 5, 5, 1, 1`, `PSET 5, 5` and `LINE 5, 5, 5, 5` mark the same pixel.

```
FOR x% = 0 TO 255			; a ramp, pixel by pixel
	COLOR x% / 255, 0, 1 - x% / 255
	FOR y% = 0 TO 19 : PSET x%, y% : NEXT
NEXT
```

## Text

| | |
|---|---|
| `TEXT x, y, string$` | Writes it in the present colour. x, y is the **upper left corner** of the first line. `CHR$(10)` starts a new line. |
| `FONT number [, size]` | The font and its size in pixels for everything that follows. 0 is the built-in font. At the start: font 0, 16 pixels. |
| `FONT("file.ttf")` | A function: makes a TrueType font part of the program and gives its number. The name has to be a constant, the assembler reads the file. |
| `TEXTWIDTH(string$)` | How wide it would be, in pixels: of its longest line. |
| `TEXTHEIGHT` | Distance between two lines. |

```
sans% = FONT("c:\windows\fonts\arial.ttf")
FONT sans%, 48
s$ = "centred" : TEXT 200 - TEXTWIDTH(s$) / 2, 100, s$
```

There is no bitmap: the fragment shader draws the letters from the curves of the font, so they are sharp at any size and angle,
and the same everywhere. The characters are those with the codes 32 to 383 (Latin); others appear as a box. No kerning or hinting
yet. Think of the licence before giving away a program with somebody's font in it.

## Images

An image is a rectangle of pixels of its own, with a number. It can be drawn, and it can be drawn *to*.

| | |
|---|---|
| `IMAGE("file.png")` | A function: the file becomes part of the program. The name has to be a constant. Gives the number of the image. |
| `LOADIMAGE(file$)` | The same when the program runs; in the browser the name is a URL. PNG, JPEG, and what else Windows or the browser can read. |
| `IMAGE(width, height)` | A new one, transparent. |
| `IMAGEWIDTH(image)` `IMAGEHEIGHT(image)` | Its size. |
| `DRAW image, x, y` | Draws it as it is. x, y is where its upper left corner goes. |
| `DRAW image, x, y, width, height` | The same, stretched to that size. A negative one mirrors it. |
| `DRAW image, x, y, width, height, sx, sy, swidth, sheight` | Only the part of it that begins at sx, sy: one picture of a sprite sheet. |
| `SMOOTH` / `SHARP` | How the following `DRAW`s enlarge: blended (as at the start), or with hard pixels. `SMOOTH` also averages when it makes an image smaller. |
| `TARGET image` / `TARGET` | Everything that follows is drawn to that image / to the canvas again. `POINT` reads from it, and `CLEAR` makes it transparent. An image cannot be drawn to itself. |

Of the `COLOR`, only alpha counts for `DRAW`: `COLOR 1, 1, 1, 0.5` draws it half transparent.

```
logo% = IMAGE("logo.png")
DRAW logo%, 20, 20

stars% = IMAGE(400, 300)		; drawn once, shown often
TARGET stars% : FOR i% = 1 TO 500 : PSET RND * 400, RND * 300 : NEXT : TARGET
DO : CLEAR : DRAW stars%, 0, 0 : FLIP : LOOP UNTIL CLOSED
```

## Moving, turning, hiding

These change how the following statements draw, not what is there already.

| | |
|---|---|
| `TRANSLATE x, y` | Moves the origin: afterwards `0, 0` is there. |
| `ROTATE angle` | Turns everything around the origin, clockwise. In radians: a quarter turn is 1.5708. |
| `SCALE factor` / `SCALE x, y` | Makes everything larger or smaller, seen from the origin. |
| `CLIP x, y, width, height` / `CLIP` | Only this rectangle can still be drawn to / everything again. In pixels of the target, whatever the transformation is. A second `CLIP` lies inside the first. |
| `BLEND mode` | How paint meets what is below. `ALPHA` covers it (as at the start), `ADD` adds light, `MULTIPLY` darkens like a coloured glass, `SCREEN` lightens, `ERASE` makes transparent. |
| `PUSH` / `POP` | `PUSH` remembers all of this, and `COLOR`, `FONT`, `SMOOTH`, `TARGET`. `POP` puts it back. They nest, 64 deep. |

They add up: each one works in the space the ones before have made. So to turn something around its own middle, first move
the origin there, and put a `PUSH` and a `POP` around it:

```
PUSH
TRANSLATE 200, 150 : ROTATE TIMER
RECT -40, -10, 80, 20			; turns around 200, 150
POP
```

With an uneven `SCALE` the soft edges of shapes become uneven too. `examples/compose.gbas` uses everything on this page.

## How it works

Every primitive, a letter too, is one 112-byte record in a mapped buffer: shape, colour, transformation, clip. The vertex shader reads it
there and places six vertices around it, the fragment shader computes how much of the pixel the shape covers. All images, the
canvas among them, are FP16, linear, premultiplied. Records with the same target, image and blend mode are one draw call. Four
pieces of record memory take turns; a full one is submitted without waiting.

`FLIP` draws the canvas into the window's image. On a display in HDR mode that is FP16 scRGB, with white exactly as bright as
Windows shows it in other windows (SDR content brightness); elsewhere, and where the driver has no such surface, 8 bits,
encoded as sRGB. Direct3D 12 and Vulkan change the surface when the window is moved to another kind of display. OpenGL has one FP16 window
for all of them (`WGL_ARB_pixel_format_float`), which the desktop converts itself. WebGL here is SDR. `HEADROOM` counts only what reaches the display.

| | device API | shaders | |
|---|---|---|---|
| `vulkan.g` | Vulkan 1.4 | SPIR-V 1.6 | dynamic rendering, synchronization2, timeline semaphore, buffer addresses, push descriptors, maintenance5 |
| `opengl.g` | OpenGL 4.6 core | SPIR-V | direct state access, persistent mapping, FP16 window |
| `dx12.g` | Direct3D 12, `ID3D12Device10` | DXIL 6.6 | enhanced barriers, root descriptors, flip model |
| `webgl.g`, `gfx.js` | WebGL 2 | GLSL ES 3.00 | `FLIP`, `IMAGE` and `LOADIMAGE` suspend the module: JavaScript Promise Integration |

What the shaders compute is in `shaders/core.glsl`, once for all four. The compiled shaders are part of the repository;
`shaders/build.cmd` makes them. The built-in font is a pen drawing made for this, `fonts/builtin.py`; TrueType fonts are read by the assembler, `font.g`.

`GBASIC_GPU=n` in the environment selects an adapter (Vulkan, Direct3D). Set `GBASIC_GL_SDR=1` to use the conventional 8-bit OpenGL
window, for drivers with trouble presenting an FP16 window. The canvas and images still use FP16. `HEADROOM` is 1 with this setting.
`-i "GFX_DEBUG = 1"` in front turns on the Direct3D debug layer or the OpenGL debug context and prints what they report.
For Vulkan set `VK_INSTANCE_LAYERS=VK_LAYER_KHRONOS_validation`.

The native back-ends require their respective device and shader features. A Vulkan loader that runs on a system with an older GPU
driver may still have no Vulkan 1.4 device. Direct3D 12 enhanced barriers are an optional driver feature, queried at startup.

## Files

`table.g` the operations, class `g` of the IR · `gfx.g` statements and functions · `font.g` fonts · `window.g` the part that the native
back-ends share; its header lists the routines a back-end provides.

## Tests

`tests/gfx/pixels.py` draws random scenes of everything above with every back-end and compares each pixel with a software renderer of its own.
The debug layers are on, any message is a failure, and mistakes are planted first to see that the layers report them.
`tests/gfx/hdr.py` moves a window over all monitors and measures, by Desktop Duplication in FP16, the light that arrives there.
`tests/gfx/gl_present.gbas` reports the OpenGL presentation format, reads back two known canvas colours and reports mouse input.
`tests/gfx/lost.py` takes the WebGL context away at every place a program can be in and expects that error.
`tests/gfx/window.ps1` resizes, minimizes, maximizes and closes the window of a running program.

## Limits

x64 and wasm only. fasm2 is required for the native back-ends. No 3D yet. At most 1021 images. WebGL needs
`EXT_color_buffer_float`; a context that the browser takes away is a runtime error. It needs, for `FLIP`, `IMAGE("...")` and `LOADIMAGE`, Chrome or Edge 137 or later.
