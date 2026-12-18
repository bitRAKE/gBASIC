The three sprite sheets form a **48-sprite character animation library**. The following naming convention encodes animation groups, frame ordering, and pose semantics independently of the physical texture layout.

## **1. Sprite addressing convention**

Each sheet uses a 4×4 matrix, indexed from zero in row-major order.

Zero-based sprite index = Y × 4 + X

The names below use `group_phase` semantics rather than simply numbering frames. This allows an animation system to reason about transitions, synchronization, reversal, interpolation and pose reuse.

## **2. Sheet A — Locomotion**

[165-166: Walk Cycles](https://images.openai.com/static-rsc-4/UTp5tft3OwYKLzHk4jDG7SYrn5l3pxsimS7dxKDhc6TxxrvOj5QLLEC3PGq7hHBLDwv0i9J9dKS95_jevm-WBLYX5AkqBOh1H19xIg96OuXAD-dlzqQq-98-LQm3HuCrOe0J3uVlOHadq9wp68BhZS4Sl3XGxIAS8iNcWOHiNAU?purpose=inline)

**Animation characteristics**

Cyclic movement, weight transfer, alternating limb movement, crown inertia and secondary leaf-mantle motion.

| Index | Sprite name      | Pose description                                             |
| ----- | ---------------- | ------------------------------------------------------------ |
| 00    | `idle_neutral`   | Resting equilibrium; arms lowered and weight centered.       |
| 01    | `idle_inhale`    | Torso rises, arms expand slightly, mantle opens.             |
| 02    | `idle_exhale`    | Torso settles and limbs return inward.                       |
| 03    | `idle_sway`      | Lateral weight shift with head tilt and mantle displacement. |
| 04    | `walk_contact_a` | Initial forward step; body begins directional movement.      |
| 05    | `walk_down_a`    | Weight transfers onto the leading leg.                       |
| 06    | `walk_pass_a`    | Trailing leg advances past the supporting leg.               |
| 07    | `walk_up_a`      | Body rises as the supporting leg pushes forward.             |
| 08    | `walk_contact_b` | Opposite step begins; arms counterbalance.                   |
| 09    | `walk_down_b`    | Opposite leg accepts weight; mantle follows.                 |
| 10    | `walk_pass_b`    | Former supporting leg advances.                              |
| 11    | `walk_up_b`      | Body rises toward the next contact phase.                    |
| 12    | `run_push`       | Forward lean, bent limbs and acceleration posture.           |
| 13    | `run_flight`     | Airborne extension with trailing mantle.                     |
| 14    | `run_contact`    | Leading foot reaches the ground.                             |
| 15    | `run_recovery`   | Weight absorption and preparation for another push.          |

### **Playback ordering**

| Animation | Sequence                              | Playback          |
| --------- | ------------------------------------- | ----------------- |
| Breathing | 00 → 01 → 02 → 00                     | Loop              |
| Idle sway | 00 → 03 → 00                          | Interpolated loop |
| Walk      | 04 → 05 → 06 → 07 → 08 → 09 → 10 → 11 | Loop              |
| Run       | 12 → 13 → 14 → 15                     | Loop candidate    |

The walk phase names describe the intended animation mechanics. The generated images do not consistently depict precise alternating foot contacts; corrective tweening or redrawing will be necessary to establish a mechanically accurate gait.

## **3. Sheet B — Expressions and gestures**

These sprites are primarily **pose targets**, rather than consecutive frames of one animation. Transitions generally originate from a neutral or mechanically compatible pose.

| Index | Sprite name          | Pose description                                           |
| ----- | -------------------- | ---------------------------------------------------------- |
| 00    | `emotion_neutral`    | Relaxed, attentive baseline.                               |
| 01    | `emotion_curious`    | Head tilted, inquisitive hand near face.                   |
| 02    | `emotion_surprised`  | Arms spread, posture opens abruptly.                       |
| 03    | `emotion_worried`    | Hands gathered near chest, shoulders drawn inward.         |
| 04    | `emotion_afraid`     | Defensive recoil, raised hands and backward weight shift.  |
| 05    | `emotion_sad`        | Lowered head, drooping shoulders and hanging arms.         |
| 06    | `emotion_determined` | Forward stance, tightened hands and focused gaze.          |
| 07    | `emotion_relieved`   | Closed eyes, hand against chest, relaxed posture.          |
| 08    | `stance_relaxed`     | Casual asymmetric weight distribution.                     |
| 09    | `stance_tense`       | Lowered center of gravity, flexed limbs and alert posture. |
| 10    | `stance_confident`   | Hands on hips, open chest and elevated head.               |
| 11    | `stance_joyful`      | Raised arms, lifted leg and celebratory extension.         |
| 12    | `gesture_point`      | Directional extension of one arm and finger.               |
| 13    | `gesture_present`    | Both palms open in an inviting or explanatory pose.        |
| 14    | `gesture_ready`      | Clenched hands held near torso.                            |
| 15    | `gesture_shy`        | Hands near face with inward posture and head tilt.         |

### **Suggested expression transitions**

Example pose relationships, not mandatory playback ordering. Intermediate poses should preserve anatomical continuity.

## **4. Sheet C — Actions and magic**

Each row represents a separate four-keyframe action. Unlike locomotion, these are primarily non-cyclic sequences with anticipation, execution and follow-through.

| Index | Sprite name          | Pose description                                      |
| ----- | -------------------- | ----------------------------------------------------- |
| 00    | `summon_prepare`     | Neutral stance, hands lowered, no active energy.      |
| 01    | `summon_gather`      | Hands rise as separate energy concentrations appear.  |
| 02    | `summon_form`        | Energy converges into a luminous floral structure.    |
| 03    | `summon_bloom`       | Fully developed blossom with radiating energy.        |
| 04    | `cast_anticipate`    | Directional stance with arm preparing to release.     |
| 05    | `cast_charge`        | Energy concentrates at the extended palm.             |
| 06    | `cast_release`       | Floral projectile emerges and accelerates outward.    |
| 07    | `cast_followthrough` | Projectile separates; body remains extended.          |
| 08    | `twirl_compress`     | Crouched anticipation with lowered center of gravity. |
| 09    | `twirl_launch`       | Upward extension initiates rotational movement.       |
| 10    | `twirl_apex`         | Airborne rotation with maximum mantle expansion.      |
| 11    | `twirl_land`         | Ground contact and residual rotational motion.        |
| 12    | `dash_anticipate`    | Forward crouch and directional weight loading.        |
| 13    | `dash_accelerate`    | Explosive forward extension with trailing leaves.     |
| 14    | `dash_travel`        | Maximum horizontal extension and motion streaking.    |
| 15    | `dash_recover`       | Deceleration, upright posture and settling mantle.    |

### **Playback ordering and suggested timing**

#### **Action timing**

0.5×1×2×

**Summon**

1060 ms

00

01

02

03

160 ms

220 ms

280 ms

400 ms

**Cast**

590 ms

04

05

06

07

140 ms

200 ms

70 ms

180 ms

**Twirl**

540 ms

08

09

10

11

120 ms

90 ms

150 ms

180 ms

**Dash**

410 ms

12

13

14

15

100 ms

65 ms

85 ms

160 ms

Anticipation

Development

Execution

Follow-through

These durations are proposed starting values, not measurements derived from the images.

## **5. Tweening semantics**

For this particular character, treating the sprite as a single interpolated image would discard much of the expressive potential of its construction. The original rendering composition suggests a natural hierarchy of independently animated components.

| Component       | Interpolation method               | Constraint                         |
| --------------- | ---------------------------------- | ---------------------------------- |
| Root position   | Linear or cubic spline             | Respect ground contact             |
| Twig structure  | Skeletal rotation                  | Preserve branch lengths            |
| Hands           | Joint rotation, shape morph        | Preserve finger connectivity       |
| Face            | Rigid transform, local morph       | Preserve mask identity             |
| Eyes            | Shape interpolation                | Independent blinking               |
| Chest medallion | Rigid attachment                   | Fixed to torso                     |
| Leaf mantle     | Damped secondary motion            | Delayed response to acceleration   |
| Color crown     | Cluster deformation                | Preserve individual bloom identity |
| Paint droplets  | Particle simulation                | Independent birth and decay        |
| Magic effects   | Procedural expansion and advection | Independent of skeletal motion     |
| Ground accents  | Separate texture animation         | Remain world-aligned               |

The leaf mantle should respond to **acceleration**, rather than merely position. The crown should exhibit slight inertia, while the relatively rigid mask follows the head pivot directly.

## **6. Animation metadata**

A reusable metadata vocabulary would allow the engine or an offline tweening tool to resolve ordering without relying exclusively on hard-coded frame sequences.

| Property        | Purpose                                            |
| --------------- | -------------------------------------------------- |
| `name`          | Unique semantic sprite identifier                  |
| `sheet`         | Texture atlas identifier                           |
| `cell`          | Physical sprite index                              |
| `group`         | Animation family                                   |
| `phase`         | Semantic position within an action                 |
| `time`          | Normalized temporal position                       |
| `duration`      | Display duration in milliseconds                   |
| `pivot`         | Character-local origin                             |
| `contact_mask`  | Grounded limbs                                     |
| `facing`        | Orientation of character                           |
| `root_delta`    | Displacement contributed by frame                  |
| `next`          | Valid successor poses                              |
| `loop`          | Whether the sequence is cyclic                     |
| `events`        | Footsteps, projectile releases, particle emissions |
| `tween_mask`    | Components permitted to interpolate                |
| `interpolation` | Component interpolation policy                     |

Example manifest entry:

```
{
    "name": "cast_release",
    "sheet": "C",
    "cell": 6,
    "group": "cast",
    "phase": "execution",
    "time": 0.5,
    "duration": 70,
    "facing": "right",
    "contact_mask": ["left_foot", "right_foot"],
    "next": ["cast_followthrough"],
    "loop": false,
    "events": ["projectile_spawn"],
    "tween_mask": ["body", "crown", "mantle"],
    "interpolation": "component"
}
```

## **7. Required corrections before production**

The generated sheets are useful as visual keyframe specifications, but they are not yet mechanically validated animation atlases.

| Issue                            | Required correction                                          |
| -------------------------------- | ------------------------------------------------------------ |
| Inconsistent limb positioning    | Establish anatomical landmark correspondence across frames.  |
| Variable character proportions   | Normalize branch lengths, mask size and crown volume.        |
| Uneven sprite registration       | Establish common root pivots and foot baselines.             |
| Incomplete gait cycles           | Correct alternating contact, passing and flight phases.      |
| Effects crossing cell boundaries | Extract effects into independent textures.                   |
| Baked ground accents             | Separate from character for world-space rendering.           |
| Insufficient cell padding        | Repack with transparent gutters to prevent texture bleeding. |
| Baked secondary motion           | Separate crown and mantle for procedural animation.          |

The important architectural distinction is that **sprite identity, physical storage order, animation order and interpolation policy should be independent**. This allows the same pose to participate in multiple animation sequences, permits context-dependent transitions, and avoids duplicating artwork solely to represent different routes through the character's state space.


