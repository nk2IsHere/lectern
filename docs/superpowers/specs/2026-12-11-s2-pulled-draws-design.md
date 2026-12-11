# S2's draws on the pulled path

S2 records 400 to 1,900 draws a frame outside its three pulled passes, the G-buffer, the key light's cascades and the
main pass, against 125 to 155 pulled buckets. This spec moves the mesh draws among them onto the pulled, GPU-culled
path of prismarine's runner. Kept draws already send almost all of them again from their records, yet each is still a
call into the engine. The spec follows prismarine's retained rendering and GPU-driven drawing designs
(`docs/specs/2026-12-10-retained-rendering-design.md` and `2026-12-11-gpu-driven-drawing-design.md` of prismarine).
The order is the owner's: speed through structural change, GPU-driven drawing after retained rendering. One draw path
for both seasons with our own shared programs, S2's main pass pulled and merged with its GPU cost accepted, the exe's
picture exactly and no path switch left off by default bind every step.

## Measured draws

`route_plan.dart --pull-census` builds S2's frames headless as the player builds them, the G-buffer's rows included,
at 3840 × 2160 over 12 s of each window. It classes every draw by its pass, programs, geometry, state, blocks and the
pulled form that the runner would give it. It also estimates the buckets of a pass in pulled form. The probe is in
`$MCSM_DATA/evidence/s2pull/` and is not part of a landing. The figures are draws a frame.

| Window | Outside the pulled passes | Local lights' shadow maps | Cinematic shadows | Atlas mips | HBAO | Post | UI | Left to records in pulled passes |
|---|---|---|---|---|---|---|---|---|
| Ep204 Fred Town, 1,605–1,617 s | 1,864 | 1,726 in 10.4 passes | 29 | 41 | 27 | 25 | 16 | 7 |
| Ep205 tower office, 1,605–1,617 s | 1,359 | 1,224 in 11.4 passes | 21 | 62 | 27 | 25 | 1 | 35 |
| Ep204 cliffs, 805–817 s | 1,104 | 966 in 9.5 passes | 31 | 54 | 27 | 25 | 2 | 63 |
| Ep202 damaged town, 405–417 s | 488 | 373 in 3.2 passes | 30 | 29 | 27 | 25 | 4 | 29 |
| Ep201 recap, 5–17 s | 417 | 314 in 5.6 passes | 10 | 37 | 27 | 25 | 3 | 13 |

- **Local lights' shadow maps** (`localShadow <light>`) are 76 to 93 % of the draws outside the pulled passes. A
  light's pass draws its casters into each face of its map, the four faces of a point light and the one of a spot
  light, each face with a camera role and a viewport of its own. The draws are `depth/shadow` without a pixel stage:
  static (62 to 100 %), skinned from the frame's skinning output (up to 36 %) and the depth library forms of materials
  with a vertex function (up to 5 %). Every one of them has a pulled form: `depth/shadow` with `PULLED` at 1, as the
  cascades' rows draw it. The library programs have the `.pulled` forms that the cooks already hold. Every batch is
  cooked. The pass is outside S2's pulled layout, which alone keeps them off the path. They also bind
  `BufferMeshBatch`, a block of each caster batch that only the cascade form reads. Their pulled form does not declare
  it, yet the bucket key holds it. 5 to 14 draws a frame are new objects. A pass's list of draws changes 0.5 to 0.6
  times a frame over the 9 to 11 passes of Fred Town and the cliffs and 0.09 times at the office.
- **Cinematic shadows** (`cinShadow <n>`), the rigs' self-shadows: 10 to 31 skinned draws of `depth/prez` in one to
  three passes, each pass with one camera. `depth/prez` has no pulled form. The cook writes no pulled form of the depth
  library's pre-Z programs (`library_cook.dart`).
- **The cascades' skinned casters**: 12 to 58 draws a frame of the pulled pass `cascadeShadows`, the characters, are
  left to their records. They draw with the indirect arguments that the casters' cull writes on the GPU, which the
  runner refuses. The pass's static casters are rows. Each row binds its own `BufferMeshBatch`, which splits them into
  44 buckets at the cliffs. Their pulled form reads the cascade from its cluster and does not declare the block.
- **Atlas mips, HBAO, post and UI** are one or a few draws of screen or inline geometry per pass, 29 to 62 mip passes
  a frame. They are not meshes and have no place on the pulled path. Their cost is the pass, below.
- The main pass leaves its particles (inline geometry) and a few draws without a pulled program to their records.

A probe of the runner (`runner_s2pull_probe.dart` in the same folder, `PRISMARINE_S2PULL_PROBE=1`) timed the record of
each pass on the UI thread of the M2 Pro with kept draws on, over Fred Town (1,602–1,620 s) and the cliffs (802–820 s)
at loads of 4 to 8. The figures are ms a frame by group of passes, one column per round of 240 frames.

| Group | Fred Town | Cliffs |
|---|---|---|
| The whole record | 5.08, 3.97 | 7.05, 5.99 |
| Local lights' shadow maps | 1.64, 1.35 | 0.96, 1.04 |
| Main pass (pulled) | 0.91, 0.63 | 1.56, 1.25 |
| Atlas mips | 0.69, 0.39 | 0.87, 0.89 |
| G-buffer (pulled) | 0.36, 0.29 | 1.26, 0.46 |
| Post and other screen passes | 0.36, 0.34 | 0.51, 0.48 |
| Cascades (pulled) | | 0.25, 0.24 |
| HBAO | 0.19, 0.18 | 0.28, 0.24 |
| Cinematic shadows | 0.10, 0.10 | 0.13, 0.12 |

Kept draws send 95 to 99 % of the local shadow draws again from their records. One costs 0.65 to 1.05 µs of the UI
thread on Metal. The 1,000 to 2,000 of them make the largest group of the record at Fred Town. A pass of one draw
costs 13 to 17 µs, which makes the atlas mips the second group with no mesh in them.

## Prototypes

Two prototypes (`S2PULL_PROTO=1` with `PRISMARINE_S2PULL_PROTO=1`, `runner-probe.patch` in the same folder) ran over
the same windows on the M2 Pro at loads of 6 to 15. The first put the local shadow passes into S2's layout by prefix,
culled none of their clusters and left out of the bucket key the blocks that the pulled stages do not declare:

| | Fred Town, main | Fred Town, pulled | Cliffs, main | Cliffs, pulled |
|---|---|---|---|---|
| Local shadow records a frame | 1,200 to 2,030 | 120 to 225 | 810 to 920 | 65 to 72 |
| Their buckets a frame | | 140 to 230 | | 65 to 80 |
| Their record ms, rounds | 1.39, 1.76, 1.43 | 2.15, 1.61, 1.09 | 0.87, 1.03 | 1.68, 0.99 |
| Of it the pulled prepare | | 0.88, 1.16, 0.80 | | 0.67, 0.69 |
| Cascades' buckets | | | 44 | 6 |

The records fell by a factor of 9 to 13 and the record ms did not. The pulled prepare of a pass cost about 0.6 µs a
draw, as much as the kept draws it replaced. 70 to 98 % of the passes were the same object at the same version as in
the last frame. The runner keeps such a pass's whole prepare (`_restoreWhole`) only while no pulled form was made
anywhere since. The main pass makes forms for its 4 to 7 new draws in every frame, which voided every kept prepare of
every pass.

The second prototype kept a whole prepare while no form was made in place of another and no cooked scene was let go.
90 % of the local shadow passes then restored their prepare, at about 30 µs a pass. Fred Town, main against the second
prototype, one pair back to back at loads of 6 to 9:

| | Main | Pulled, whole prepares kept |
|---|---|---|
| Local shadows' record ms, rounds | 1.55, 1.83, 1.24 | 1.54, 0.95, 0.52 |
| Record p50 / p90 | 3.9 / 6.1 | 3.1 / 4.8 |
| Frame gap p50 / p90 | 8.4 / 14.5 | 8.4 / 12.2 |
| GPU's own p50 / p90 | 9.3 / 15.9 | 8.7 / 11.8 |

At the cliffs the local shadows went from 0.87 and 1.03 ms to 1.25 (with the first frames' forms) and 0.74, the record
from 4.7 / 6.7 to 4.6 / 5.9 and the GPU's own time stayed at 12.1 / 18.8 against 12.6 / 19.6. Captures at three moments
each of Fred Town and the cliffs are main's byte for byte with each prototype (`caps-prepass.log` and `caps.log`).

## Goals

- The local lights' shadow maps and the cinematic shadows in pulled buckets, the cascades' rows in 2 to 6 buckets.
- The record's 50th and 90th percentiles fall at Fred Town, the office and the cliffs. The frame gap's 90th
  percentile does not grow, on the M2 Pro and the RTX 4060 Ti.
- The GPU's own time stays within its budget (below).
- Frames byte-identical: D1, the capture sets of S2's windows on Metal and on Vulkan, the plan digests.
- The Vulkan validation layer stays clean and the check mode of kept draws finds no record that differs.
- Every step goes into main alone and is measured alone. No step needs an engine release.

## Design

### Bucket keys by what the pulled stages read

A pulled bucket binds what its stages declare: the stage plan of each pulled program lists its blocks, textures and
samplers from its shader record (`runner_pulled_binds.dart`). The bucket key of a draw holds every block of the draw
that is not a row block and every texture that is not a material input, declared or not. The key then holds only the
blocks and textures that the draw's pulled stages declare. A block that no pulled stage reads no longer splits a
bucket. No binding changes: the stage plan binds the first draw's blocks by its declarations, as it does now. The
cascades' rows go from 44 buckets to 6 at the cliffs and a local light's draws no longer split by caster batch. The
pulled form of a draw is made once. The lookup of the declarations costs nothing in a later frame.

### Whole prepares past new draws

A pulled pass that is the same object at the same version with the same rows as in the last two frames takes the last
frame's prepare whole. Its check holds the count of pulled forms made (`_pulledFormsEpoch`), which every new draw of
any pass raises. The check takes a count of its own in place of it: the forms made in place of another for a draw
whose cooked scene was let go, with the cooked scenes let go. A form of a new draw changes no draw of a held pass. The
draws of a held pass are the same objects with the same forms. A form changes only when its scene goes. The kept
draws' stamps keep `_pulledFormsEpoch` as they read it now.

### The local lights' shadow maps

S2's pulled layout (`slicePulledLayout`) takes the passes `localShadow <light>` by the prefix `localShadow `, as
S1's takes `main <scene>`. The faces of a light have cameras of their own. One view's planes would cull them wrongly,
and the builder has culled each caster against each face already (`meshDrawInShadowFaceAt`). These passes are therefore
unculled: their buckets draw every cluster of their draws. `PulledLayout.unculled` takes passes by name. It gets
`unculledPrefixes` for passes that an application makes per light.

A bucket binds its first draw's camera role and viewport, both in its key. The buckets of a pass then follow its faces
and programs: static, skinned (one skinning output for all), each library form and each cooked pool. The census and the
prototype agree on 140 to 230 buckets a frame at Fred Town for 1,726 draws, 65 to 80 at the cliffs for 966 and 138 at
the office for 1,224. A local shadow draw is opaque and writes depth only with less-equal. The depth that a sample keeps
is the nearest of the draws whatever their order. Buckets that reorder the draws of a pass therefore give the same map.

### The cinematic shadows

`depth/prez` gets the static feature `PULLED`, as `depth/shadow` has it: its vertex stage reads the vertex, the rows and
the skinning output through `bodies/pulled.glsl`, with the position terms of its plain form. S2's layout takes
`cinShadow ` as a prefix of pulled and unculled passes. The builder gave a rig's draws their one camera. The cook's
`writeDepthLibraryPrograms` writes the pulled forms of the pre-Z library programs as it writes those of
`depth/shadow` and `depth/gbuffer`. A draw whose pulled form a cook lacks stays with its record ("no pulled vertex").
A slice that is not cooked again then still draws right.

### Not in this design

- **One prepare for all the local shadow passes of a frame.** A held pass's prepare costs about 30 µs and its buckets
  about 2 µs each, about 0.5 ms a frame at Fred Town. One prepare and one cull dispatch for a group of passes would
  take part of it. It is measured again after the steps below.
- **Faces as per-draw data.** A face's camera could be a row of the draw and its viewport part of its projection. The
  viewport of each face would then move into the vertex stage's arithmetic and change the bits of the map. A viewport
  array needs `gl_ViewportIndex` from the vertex stage, an engine change. It would take the office from 138 to 57
  buckets a frame and Fred Town from about 200 to 80.
- **The cascades' skinned casters as rows.** The runner culls rows per cascade with the bounds of a static batch.
  Skinned casters need their bounds of the frame and the exe's caster cull (`CS_CullShadowCasters`) for them. 12 to 58
  draws a frame at 0.2 ms for the whole pass do not pay for it now.
- **The passes of one draw.** The atlas mips (29 to 62 passes, 0.4 to 0.9 ms on the M2 Pro), HBAO (12) and the post
  chain (25) cost a pass each. They are not mesh draws and need a design of their own, such as the mips of a layer from
  fewer passes where the targets allow it.
- **Texture tables for S2's main pass.** They were measured and not taken (GPU-driven drawing, step 4).
- **Multi-draw indirect and counts from the GPU**, for the reasons of the GPU-driven drawing design.

## GPU cost

A pulled pass culls on the GPU before it draws. Each pass dispatches `compute/pulled_cull` in a compute pass of its
own, also when it is unculled, where the cull writes every cluster: 8 to 13 more dispatches a frame for the local
lights and 1 to 3 for the cinematic shadows. The pulled vertex stage reads its vertices from the pools in storage
buffers in place of vertex buffers, as the cascades' rows and S1's shadow maps do. Both prototypes kept the GPU's own
time within the noise of the loads on the M2 Pro (above). S2's step 4 of the GPU-driven drawing design added 2 ms to
Fred Town's 90th percentile of the GPU's own time on the RTX with a switch over 8 texture tables in every main pass
pixel program. The shadow maps have no pixel stage.

The budget of each step: the GPU's own time grows by at most 0.3 ms at the median and does not grow at the 90th
percentile beyond the spread of back-to-back pairs, at Fred Town, the office, the cliffs and the damaged town, on the
M2 Pro and the RTX 4060 Ti. A step over its budget does not go into main.

## Cooks and reslices

The bucket keys, the whole prepares and the local lights' shadow maps change no converted file. Their pulled programs
are the app's and the cooks' library forms that exist now. The cinematic shadows change the app's `depth/prez` and the
cook's library forms. A slice keeps drawing its pre-Z library draws by record until its programs are cooked again. A
census sweep of every S2 episode counts those draws first. A recook is done only where they occur. It is
`mcsm cook --programs` of the overlay, which rewrites `cooked.zip` alone: first on a clone (`mcsm game copy`, the cook,
`mcsm game take` into the clone) with its captures, then by the coordinator on the live folder.

## Exactness

The pulled form of `depth/shadow` is the same program file as its plain form with `PULLED` at 1. It computes the
world position and the clip planes with the same terms in the same order. The cascades' rows already draw it with
captures byte for byte. The prototypes' local shadows did too. The same holds for `depth/prez` once it has the
feature. The depth-only draws make the same map in any order. A whole prepare that is kept holds the rows and buckets
that a new prepare of the same draws makes. Each step therefore has the frames of main byte for byte:

- D1 through the build isolate on the M2 Pro.
- Captures at three moments each of Fred Town, the office, the cliffs, the damaged town and the recap, against main, on
  the M2 Pro and the RTX 4060 Ti.
- The plan digests of those windows (`route_plan --digests`) do not change, but for the program form of `depth/prez`,
  whose changed ids are listed.
- The check mode of kept draws (`PRISMARINE_KEPT_DRAWS=check`) and the Khronos validation layer over Fred Town and the
  cliffs on the RTX.

No step replaces a cooked program with one of ours. The look-match against the exe does not apply.

## Expected gains

The figures are ms of the record a frame. The M2 Pro's are from the prototypes. The RTX records the same frames in about
1.5 to 2 times the M2 Pro's time (5.7 / 9.2 ms at Fred Town against 3.9 / 6.1). Its gains are expected to scale
with it.

| Step | Fred Town | Cliffs | Office |
|---|---|---|---|
| Bucket keys | none | cascades 44 → 6 buckets, 0.21 to 0.24 → 0.18 to 0.19 ms | cascades about 40 → 9 buckets |
| Whole prepares past new draws | none until the local shadows are pulled | | |
| Local shadows pulled | 1.24 to 1.83 → 0.52 to 0.95 ms, record 3.9 / 6.1 → 3.1 / 4.8 | 0.87 to 1.03 → 0.74 ms, record 4.7 / 6.7 → 4.6 / 5.9 | 1,224 draws → 138 buckets |
| Cinematic shadows | 0.10 → about 0.03 ms | 0.13 → about 0.04 ms | 21 draws → 2 buckets |

On the RTX the local shadows are expected to save 1 to 1.5 ms of the record at Fred Town and 0.5 to 0.8 ms at the cliffs,
at the median and at the 90th percentile alike. The frames that change a pass's list prepare that pass anew at about
0.6 µs a draw, which is the cost of its kept draws today. The slow frames do not get slower.

## Steps

1. Bucket keys by what the pulled stages read (prismarine), with the pin in mcsm.
2. Whole prepares past new draws (prismarine), with the pin.
3. The local lights' shadow maps: `unculledPrefixes` (prismarine) and S2's layout (mcsm).
4. The cinematic shadows: `depth/prez` with `PULLED`, the layout and the cook's pulled pre-Z library forms after the
   census sweep.
5. Docs and the measurements of the steps.

The [plan](2026-12-11-s2-pulled-draws-plan.md) gives each step's work and checks. The building starts after the frame
codec's change of the passes that it sends anew is in main: a pulled pass keeps its prepare only while the codec keeps
its pass object.
