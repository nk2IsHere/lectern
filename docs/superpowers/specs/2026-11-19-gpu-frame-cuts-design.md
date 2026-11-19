# GPU frame cuts at high resolutions

The owner, 2026-11-19: most scenes and the start of Ep202 play at 30–40 frames a second at the play window (3600 × 2070).
This is the design of the first cuts; the measurements and what is in place are kept in [perf](../../areas/perf.md).

## What holds the rate

A release replay of the owner's Ep202 run (`runs/20261119-010750`, the recap and the damaged Beacon Town) with `--profile`:
the sim's tick (3.6–7.4 ms), the plan's build (3.6–9.4 ms) and the record (3.1–7.7 ms) all fit a 60 Hz step; the frame's own time on the GPU does not.
`render.gpuOwn` is 11–13 ms at the median in the recap's lightest shots (958 draws) and 13–16 ms in the town, with a tenth of the frames over 21–27 ms.
Frame pacing then falls from a step every second display frame (60 a second) to every third or fourth (40, 30).

So the GPU has a floor of about 11 ms a frame at this size whatever the scene draws, the full-size work of the exe's post chain.
By pass (Metal System Trace of a replayed frame, ms; the recap's sea temple at 45 s | the damaged town at 125 s):

| Work | Temple | Town |
|---|---|---|
| HBAO (deinterleave, 16 layers, atlas, blurs) | 3.3 | 3.8 |
| Local lights' shadows (maps, moment blurs, atlas mips) | 3.2 | 1.4 |
| Cascades (maps, blurs) | – | 3.2 |
| Main pass | 2.8 | 2.6 |
| Depth of field | 2.1 | 2.5 |
| Depth reduction with its stencil copy | 1.8 | 1.5 |
| Post colour, SMAA, glow, G-buffer, linear depth, UI | 2.5 | 2.6 |

## The cuts

The picture is what must match, not the exe's passes ([decisions](../../memory/decisions.md), 2026-11-11), and settings may take lower notches at high resolutions where their cost buys little (2026-11-12).

1. **AO worked out at half the view's size from 1,800 lines up.**
   The exe's preset 5 already blurs the AO into a half-size picture; only the work before it runs per pixel of the view.
   With `RenderPrefs.hbaoWork` 2 the whole chain runs as for a view of half the size: the deinterleave takes every second pixel of every second row of the full-size linear depth and normals (its layer offsets moved a quarter pixel, so a tap is one texel's value whatever the sampler), and BufferCamera's `sHBAOBufferParams` halves so the main pass finds the smaller result.
   This is the AO the exe draws in a window of half the size, laid over the full-size picture.
   A setting of the player's own ("Render - HBAO Work Size": 1 full, 2 half; unset: by size), offered with the other graphics options.
2. **The depth reduction's first pass as two draws.**
   `CS_DepthReduction_Pass0` reads every pixel's depth and stencil in a dispatch whose threads wait on their fetches (1.3 ms).
   Two full-screen draws of our own (`effects/post/depth_reduce.frag`: 4 × 4 texels, then 4 × 4 of those) write the same texels into `depthReduce1`: minimum and maximum are exact in any order, and the 16-bit target rounds the same whichever is taken first.
   The runner makes the stencil copy before a one-draw pass that reads it, as it does before a dispatch.
3. **A local light's shadow kept while nothing it sees changes.**
   A plan stays whole, but names passes a runner may leave out: `FramePlan.retained` gives a pass a stamp of what it makes.
   The builder gives a light's map, blurs and its atlas layer's mips last frame's stamp while the light, its cell, the map's draws, the bytes of every frame role they bind and the blurs' blocks are last frame's objects, in consecutive frames of the same slots; a light with a skinned caster in a face gets none (its vertices are the frame's).
   The runner leaves out a pass whose stamp is the one it last ran with on targets not made again since.
   A plan that was never run leaves its stamps unrun, so nothing depends on every plan reaching the GPU; a written plan (`route_plan --out`) replays whole.

## Checks

- The depth reduction: the back buffer byte-identical with the dispatch's.
- Retained passes: a stretch captured with `MCSM_RETAIN=off` and on, the files the same bytes.
- The AO: side by side with the full-size work at the owner's window; the share of pixels more than 8 levels apart.
- GPU time per pass before and after (`replay_trace.sh`), and `render.gpuOwn` on the owner's route.

## Not in this step

- The atlas mips as one dispatch (24 passes of ~0.03 ms each, most of it the passes' own cost).
- A still skinned caster (a posed character standing still) holding its light's shadow.
- The cascades: their fit follows the camera, so they change in most frames.
- A render scale for the 3D view ([its own design](2026-11-19-render-scale-design.md)).
