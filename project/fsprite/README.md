# Forest Sprite

A larger gBASIC program: a character from painted reference sheets, in a forest that is a pencil drawing until colour
comes back to it. It is there to be played, and to see whether all targets and graphics back-ends do the same.

```
make.cmd					everything below, about ten seconds
python vet.py					compares the back-ends
python tools\make_art.py			the pictures, from the sheets in art\source
```

| | |
|---|---|
| `fsprite-vulkan.exe` `-opengl.exe` `-dx12.exe`, `fsprite.html` | the program to play. The page is one file and needs Chrome or Edge 137, or later |
| `poses-*.exe`, `poses.html` | every movement side by side; space stops the time |
| `states-x64.exe` `-x86.exe`, `states.wasm`, `states.c` | the world without pictures, as text |
| `*.ir` | what the programs are before they become one of these |

Left and right walk, with shift run. Space or up jumps, and once more in the air. Up takes hold of a trunk and climbs,
down crawls, or slides when running. X throws paint, C rolls. F1 shows the device. Who presses nothing for eight seconds is shown around.

## Parts

`world.gbas` is the simulation: ground, ledges, trunks, the sprite, paint, drops, and the visitor who plays by itself. It draws nothing and uses
no function whose last digit may differ, so it is the same everywhere. `picture.gbas` draws it. `fsprite.gbas`, `poses.gbas`, `states.gbas`
and `pixels.gbas` are the programs; each is a page long and includes what it needs.
Each program begins with `OPTION EXPLICIT`, before its `INCLUDE`s, so the two parts are checked as well: every procedure declares its variables
in one `DIM`, after its `SHARED` lines. A misspelt name is then an error, not a new variable that is 0.

Each picture is composed of layers. The forest is drawn twice, in pencil and in paint. A third layer is filled, the colour that has
spread so far is erased from it with a brush, and what is left of it is erased from the painted forest: so paint lies over pencil with ragged soft edges.
Trees are drawn branch by branch, from a seed of their own, with dabs of paint from the picture that inspired the sheets; they grow when colour reaches them.
Thrown paint stays, on a layer of 3840 x 220 pixels. Light is added, brighter than white where the display can. The water is the finished scene,
upside down in strips. At last the structure of the canvas is multiplied over everything.

## The pictures

`art\source` has the sheets as they were. `tools\cut.py` takes the paper away (a pixel of an edge is compared with the paint next to it, what lies
inside of outlines is opaque, windows between arm and body are found by their colour), the painted floor under the feet, and the tree in the climbing
frames. `tools\make_art.py` aligns the frames, packs them, and cuts the rest: dabs, swatches, legs, far forest, ground, bark, brush and canvas.
`art\frames.gbas` is written by it, and included.

What the sheets did not have:

- **Walking and running.** The rows repeat one pose, the legs never pass each other. The bodies are used without their legs, and the legs are drawn
  one by one: thigh, shin and foot from the large figure, the knee by inverse kinematics. A foot that stands stays where it is, at any speed and on any slope.
- **In-between frames** for jumping, throwing, landing, crawling, sliding and climbing: 36 of 128, by `tools\tween.py`. A frame is bent half way to the next
  along the coarse part of the optical flow, starting with the way of the face. Fine flow was tried and fails: the speckles of the paint belong to each frame alone.
- Idle, walk and run bodies differ little from frame to frame and are faded. Rolling and the somersault are fast and simply cut.

Not good yet: the floor is not removed cleanly under crawling and landing, some bark is left at the hands when climbing, front and back leg look the same,
and the row of cast frames in the air is only used for throwing while jumping.

## Comparing

`vet.py` needs `FASM2`, Pillow and numpy. It runs `states.gbas` on x64, x86, wasm and (with `WSLGCC=1`) C and compares the text, then draws 19 pictures of 1280 x 720 with
each back-end, reads every pixel back with `POINT`, and compares with the first back-end and with what was accepted before. `vet\report.html` shows them side by side, and where they differ.
The debug layers are on, a message is a failure. After a change that is meant to look different: `python vet.py --accept`.

```
python vet.py opengl vulkan dx12 vulkan:1 dx12:1 dx12:2 webgl webgl:d3d11
```

The number is that of `GBASIC_GPU`; behind `webgl:` stands the name of an ANGLE back-end, `swiftshader` if nothing. `states.txt` is kept in the repository, the accepted pictures are not: they are large.

Used in the pictures: ten images from files, seven to draw to (one of 3840 x 220), all blend modes but `SCREEN`, text, images that are mirrored, stretched, turned, cut out and
made smaller, strips of 3 and 4 pixels side by side, and colours above white. Not yet: `CLIP`, `SHARP`, `LOADIMAGE`, `BLEND SCREEN`, TrueType fonts.

## What it met in gBASIC

- Fixed: a parameter that had the name of a `CONST` of the module was accepted, and then read as the constant. It hides the constant now, as it always hid variables. From this came one set of rules
  for all names, see [LANGUAGE.md](../../LANGUAGE.md#names-and-scopes).
- Fixed: when the browser lost the WebGL context, `gfx.js` did not notice, nothing was drawn and `POINT` gave 0. It is a runtime error now.
  (`vet.py webgl:gl` shows it where that ends at the Microsoft Basic Render Driver.)
- `DRAW` cannot tint. The back leg could be darker, and the thrown paint one white picture instead of forty discs.
- There are no triangles with a texture. The frames in between could be bent by the program instead of by a tool.
- A program cannot write a file: the pixels are printed. Nor can it make a sound.
