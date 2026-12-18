# Forest Sprite

A larger gBASIC program: Forrest, a character from an animation atlas, in a forest that is a pencil drawing until colour
comes back to it. It is there to be played, and to see whether all targets and graphics back-ends do the same.

```
make.cmd					everything below, about ten seconds
python vet.py					compares the back-ends
python tools\make_art.py			the pictures of the forest, from the sheets in art\source
python tools\atlas.py				only Forrest: the tables of the atlas in art\forrest
```

| | |
|---|---|
| `fsprite-vulkan.exe` `-opengl.exe` `-dx12.exe`, `fsprite.html` | the program to play. The page is one file and needs Chrome or Edge 137, or later |
| `poses-*.exe`, `poses.html` | every movement side by side; space stops the time |
| `states-x64.exe` `-x86.exe`, `states.wasm`, `states.c` | the world without pictures, as text |
| `*.ir` | what the programs are before they become one of these |

Left and right walk, with shift run. Space or up jumps, and once more in the air with a twirl. Up takes hold of a trunk and climbs,
down crawls, or slides when running. X throws paint, upward while up is held. C dashes, once in the air too. Z summons colour.
F1 shows the device. Who presses nothing for eight seconds is shown around.

The new moves each have a place that asks for them. Thorns block the way, and only a dash breaks through. A bud hangs high
with an orb inside, and paint thrown up opens it. Where Forrest summons at a seed, a flower grows and carries it up.
Standing still, Forrest shows what it thinks of the place: curious at a seed, determined before thorns, pointing at a bud,
worried in water, glad after an orb.

## Parts

`world.gbas` is the simulation: ground, ledges, trunks, thorns, buds and seeds, Forrest, paint, drops, and the visitor who plays by itself.
It draws nothing and uses no function whose last digit may differ, so it is the same everywhere. `picture.gbas` draws it. `fsprite.gbas`,
`poses.gbas`, `states.gbas` and `pixels.gbas` are the programs; each is a page long and includes what it needs.
Each program begins with `OPTION EXPLICIT`, before its `INCLUDE`s, so the two parts are checked as well: every procedure declares its variables
in one `DIM`, after its `SHARED` lines. A misspelt name is then an error, not a new variable that is 0.

Three files are written from the atlas by `tools\atlas.py`. `art\clips.gbas` has constants that both parts use: a number for every frame,
clip and effect, how long an action lasts in ticks, when its events happen, and how far a step of walking or running carries.
`art\frames.gbas` has the frames and the steps of every clip, read by `picture.gbas`. `art\tracks.gbas` has the effects an action
starts, read by `world.gbas`: the world knows when an effect starts and where, the picture only draws it. An effect that stays
where it began goes on when Forrest has moved away.

Each picture is composed of layers. The forest is drawn twice, in pencil and in paint. A third layer is filled, the colour that has
spread so far is erased from it with a brush, and what is left of it is erased from the painted forest: so paint lies over pencil with ragged soft edges.
Trees are drawn branch by branch, from a seed of their own, with dabs of paint from the picture that inspired the sheets; they grow when colour reaches them.
Thrown paint stays, on a layer of 3840 x 220 pixels. Light is added, brighter than white where the display can. The water is the finished scene,
upside down in strips. At last the structure of the canvas is multiplied over everything.

## The pictures

`art\forrest` has `forrest-atlas.json`, a texture of 140 character frames and one of 16 effects frames.
Every frame has its pivot on the ground below the figure. A clip is a list of steps with their times, events such as a footstep or the moment
paint leaves the hand, and effects that start at given times. Walk, run, crawl, and climb play by distance. Their planted contact
points agree from one sample to the next. Actions are played by time. Forrest is drawn at 0.8 of the atlas.

The atlas has dedicated jump, landing, climb, crawl, and slide art. Grounded and airborne throws have forward and upward versions.
The second jump plays the airborne twirl. `art\forrest\WANTED.md` records the coverage and the art for possible future moves.

`art\source` has the sheets the forest is made from. `tools\cut.py` takes the paper away (a pixel of an edge is compared with the paint next to it,
what lies inside of outlines is opaque). `tools\make_art.py` cuts dabs, swatches, far forest, ground, bark, brush and canvas, and runs `tools\atlas.py`.

## Comparing

`vet.py` needs `FASM2`, Pillow and numpy. It runs `states.gbas` on x64, x86, wasm and (with `WSLGCC=1`) C and compares the text, then draws 20 pictures of 1280 x 720 with
each back-end, reads every pixel back with `POINT`, and compares with the first back-end and with what was accepted before. `vet\report.html` shows them side by side, and where they differ.
The debug layers are on, a message is a failure. After a change that is meant to look different: `python vet.py --accept`.

```
python vet.py opengl vulkan dx12 vulkan:1 dx12:1 dx12:2 webgl webgl:d3d11
```

The number is that of `GBASIC_GPU`; behind `webgl:` stands the name of an ANGLE back-end, `swiftshader` if nothing. `states.txt` is kept in the repository, the accepted pictures are not: they are large.

Used in the pictures: nine images from files, seven to draw to (one of 3840 x 220), all blend modes but `SCREEN`, text, images that are mirrored, stretched, turned, cut out and
made smaller, strips of 3 and 4 pixels side by side, and colours above white. Not yet: `CLIP`, `SHARP`, `LOADIMAGE`, `BLEND SCREEN`, TrueType fonts.

## What it met in gBASIC

- Fixed: a parameter that had the name of a `CONST` of the module was accepted, and then read as the constant. It hides the constant now, as it always hid variables. From this came one set of rules
  for all names, see [LANGUAGE.md](../../LANGUAGE.md#names-and-scopes).
- Fixed: when the browser lost the WebGL context, `gfx.js` did not notice, nothing was drawn and `POINT` gave 0. It is a runtime error now.
  (`vet.py webgl:gl` shows it where that ends at the Microsoft Basic Render Driver.)
- `DRAW` cannot tint. The thrown petals could take the colour of the last orb, and the paint on the ground could be one white picture instead of forty discs.
- There are no triangles with a texture. The mantle could move on its own, answering how fast Forrest goes, if a part of a frame could be bent.
- A program cannot write a file: the pixels are printed. Nor can it make a sound, though the atlas marks every footstep.
