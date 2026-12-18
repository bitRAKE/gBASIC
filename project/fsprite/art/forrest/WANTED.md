# What Forrest still needs

The game takes `forrest-atlas.json` and the two textures in this folder as delivered. `tools\atlas.py` turns them into
gBASIC tables. The current moves below use dedicated clips. The later sections keep the art brief for possible new moves.

Every frame uses a ground-relative pivot. Walk, run, crawl and climb include `rootDelta` for distance-based playback.
Effects use a separate texture and start through `effectTracks`.

## How the game uses a clip

- Forrest is drawn at 0.8 of the atlas size, about 190 pixels tall on a 1280 × 720 screen. The world runs at 60 ticks a second.
- Frames face right; the game mirrors them for left. Side views read best while moving, front three-quarter views while standing.
- A clip that repeats (`loop`) and carries Forrest (`rootDelta`) is played by distance, not by time. A one-shot is played by time
  from the moment it starts, and its events and tracks fire at their `atMs`.
- Poses that the game picks by state, such as rising or falling in a jump, can be single-step clips. A clip of several held poses works
  just as well; then the game needs to know which step is which, so name the frames clearly.
- Keep the figure the same size from frame to frame: the crown, mask and branch lengths of the existing frames.

## Current move coverage

| Move | Atlas art used by the game |
| --- | --- |
| Jump | `jump_takeoff`, `jump_rise`, `jump_top`, and `jump_fall`. Vertical speed selects the held flight pose. |
| Landing | Three steps each for `land` and `land_hard`, with a ground scuff on impact. |
| Climbing a trunk | An eight-step rear-view `climb` loop by vertical distance, a stationary `climb_hold`, and a four-step `climb_over` exit. |
| Crawling | An eight-step side-view `crawl` loop by horizontal distance, with planted palms and knees. |
| Sliding | `slide_drop`, `slide_hold`, and `slide_rise`, with a scuff at the drop. |
| Throwing upward | Four-step `cast_up`. The projectile starts from the raised hand. |
| Throwing in the air | Two-step `air_cast` and `air_cast_up`, each with its own hand position and release time. |
| Twirl in the air | `air_twirl` starts at launch, turns in the air, and rejoins the normal jump poses. |

## Moves and places: what the game has now

Each new move has a place in the forest that asks for it. The attract mode (the visitor who plays alone) shows every one.

- **Dash** (C) through **thorns**: two thickets block the way and only a dash breaks through. The dash also works in the air, once per
  jump, and carries Forrest over a gap without falling. Before thorns, Forrest stands with `emotion_determined`.
- **Throw paint upward** (X with up) at a **bud**: a closed bud hangs high on a vine with an orb inside. Paint opens it, and the orb falls
  to where it can be reached. Standing with the bud ahead, Forrest shows `gesture_point`.
- **Summon** (Z): colour spreads around Forrest wherever it is used. At a **seed**, a flower grows and carries Forrest up on its blossom.
  Near a seed that is still asleep, Forrest shows `emotion_curious`.
- **Twirl** is the second jump, with `twirl_leaves`.
- **Standing still** chooses a pose from what is near: `stance_joyful` after an orb and at the end, `emotion_worried` in water,
  `stance_relaxed` after a long wait, `idle_sway` after seven seconds.

## Moves and places: what could come next

Each of these would add a move and a place for it. They are listed with the art they would need.

### Updrafts
Whirls of leaves rise from the ground in a few places. A twirl inside one carries Forrest high, and holding jump there glides.
- `glide`: a loop of 4–8 steps, arms out, the mantle spread like a wing, slowly falling.
- Effect `updraft_leaves`: a loop of 6–8 steps in world space, a column about 120 × 400 pixels, leaves spiralling up.

### Vines to swing on
Hanging vines over water or gaps: Forrest catches one in the air, swings, and lets go at the right moment.
- `hang` (held), `swing` (a loop for the pendulum, the game sets its speed), `let_go` (one-shot into a jump).

### Water
The forest has two valleys of shallow water that slow Forrest down.
- `wade`: a walk loop with the mantle lifted, worried.
- `shake_off`: one-shot after leaving water, with an effect `drops_off` (water drops flung outward, root space).
- Effect `splash` (world space) for falling into water.

### Stones and streams
A stone to push, which then rolls and dams a stream, or makes a step to a high branch.
- `push`: a loop of 8 steps leaning into something on the right, `rootDelta` slow.

### Reactions
Poses that make the world feel noticed. Each is a one-shot or a held pose.
- `bump`: recoil after running into thorns without a dash.
- `fall_scared`: falling from very high, arms up, mantle up.
- `look_up`: under a bud, or under a high orb.
- `wave`: after a long time without input, toward the player.
- `sit` and `sleep`: after a still longer time; sits down, closes its eyes. `wake` to get up.
- `catch`: the orb falling from a bud, caught with both hands.

### Effects for the places
- `seed_wake`: the seed cracks and a sprout comes out (world space, 4 steps).
- `flower_open`: a large blossom opening, 4–6 steps, which the game would use as the head of the grown flower (it now uses `bloom_3`).
- `bud_open`: the bud opening, 4 steps.
- `thorns_break`: thorny pieces and leaves bursting outward (world space).
- `paint_splat`: thrown paint hitting the ground, 3–4 steps.

### Secondary motion
The manifest of the reference sheets describes the mantle and crown moving on their own: the mantle answering acceleration, the crown
with a little inertia. That needs the mantle (and possibly the crown) as separate frames that the game places and turns on its own,
on top of a body without them. If the author can deliver a body layer and a mantle layer for the locomotion clips, the game could try it.
