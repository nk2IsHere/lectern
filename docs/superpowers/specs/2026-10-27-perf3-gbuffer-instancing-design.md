# Final perf round (perf3): one G-buffer pass everywhere, instanced draws

> Status 2026-10-27: the user's scope for the final round (docs/memory/feedback-perf-focus.md, decision-instance-everything.md): structural changes only, aimed at the crowd and mesh-heavy scenes, frames/events/audio byte-identical, every backend through the engine's feature bits.

## Where things stand (measured)

**The G-buffer pass.** On Metal the exe's structure is already there. Since flutter_scene P15 (perf, 2026-10-20) the shadow occlusion pass *is* the depth prepass: one pass of the opaque TtMesh surfaces writes the occlusion buffer (RGBA8), the linear depth (R32F), the filter's centre depth and the hardware depth; the prepass then adds the few other opaque items (hulls, non-TtMesh materials) over the same targets. Every bench entry logs "occlusion pass with the depth prepass: N frames; apart: {no occlusion pass this frame}" (the frames without casters, where only the prepass runs). The glow mask draws only the glow meshes over that depth, as the exe's Glow pass does (LESSEQUAL over the G-buffer depth), and the colour pass draws once. So the camera sees solid geometry in the G-buffer pass and the colour pass, as in the exe.
- On GLES (Linux, Windows) and Vulkan (mcsm8) `TtShadows` gates the exe layout and the merged pass on `Platform.isMacOS`. There the depth prepass, the occlusion pass and the colour pass each draw the solid geometry: the three draws the user objected to.
- No pass reads an encoded-normal *target*: the projectors (gobos) compute the exe's spheremap normal inside the occlusion shader, at the pixel they write. Writing it to a target would cost bandwidth with no reader.
- The glow could be written by the G-buffer pass as a further target, but where a glow set and a non-glow set meet at one depth the exe's Glow pass lets the glow through (LESSEQUAL, drawn after). A G-buffer target keeps whichever was drawn last. The separate Glow pass stays: it is the exe's, and it draws ~9 meshes a frame.

**Draws.** A draw census (`MCSM_DRAW_CENSUS`, every draw of one frame in 300 with its pass, item, geometry, material, textures and constants) over the heavy scenes, mean per frame, now → what instancing could merge:

| Scene | shadow maps | G-buffer, skinned | colour pass |
|---|---|---|---|
| TownFairHall | 371 → 77 | 136 → 49 | 257 → 218 |
| TownFair | 288 → 97 | 105 → 74 | 393 → 382 |
| WildernessTile | 57 → 55 | 87 → 83 | 308 → 207 (wide shot 712 → 299) |
| EllieWitherstorm | 63 → 51 | 84 → 71 | 375 → 336 (wide shot 840 → 731) |

- Every shadow-map draw in these scenes is a skinned character. Characters of one rig share the geometry (TownFairHall's 42 crowd agents are two rigs); their textures vary by variant.
- Static scenery is mostly unique per item, except WildernessTile's scrolling tiles (574 draws, 184 geometry+texture pairs, each with its own constants).
- Each draw costs ~3–5 µs of the UI thread (the binding, the material, the encoders; the engine's own part is ~0.6 µs since mcsm7).
- Slow frames (engine7's closing bench) in TownFair, WildernessTile and EllieWitherstorm are UI-bound (loop.lag 11–13.6 ms). In TownFairHall and the mansion lab they are sim-bound (sim.tick ~10–11 ms in the slow frames), which instancing can't help.

## Design

### 1. Joint pool (flutter_scene P36)

Skinned items can't share a draw while each skin has its own joints texture.
- A second copy of every skin's joint matrices for the frame goes into one RGBA32F texture (a ring of 3, square, a power of two, 256² to start: 16,384 matrices; TownFairHall has 5,890 joints).
- Each skin claims a matrix base when it takes its frame slot (`Skin.getJointsTexture`, the scene's pre-pass). Its matrices are still computed only when a pass first binds it (P4), once, and copied there.
- Before each submission the rows written since the last one go to the GPU: a slot's first upload by a direct write (mcsm7 bit 16, its readers done), else by a blit of those rows (P27's batch).
- Only the instanced passes read the pool; every other draw keeps the skin's own texture and the body's own lookup. (Built first as the only copy, with `FrameInfo.joint_base` in the lookup: under Metal's fast math even a base of 0 gave some vertex positions other bits, and frames changed.)
- A skin that doesn't fit this frame has no place (its draws stay single) and the pool grows for the next frame. `JointPool.enabled` (the player's `--instancing`).

### 2. Shadow maps: one instanced draw per mesh across tiles

Where the backend has viewport arrays (mcsm7 bit 256: Metal; Vulkan with multiViewport on mcsm8):
- Each caster's items are selected and culled per tile as now. Items whose draw only differs by tile and skeleton are grouped: the geometry, cull mode and winding, and, for an alpha-tested set, its diffuse texture and TtDepthParams. A set without the alpha test writes the same value whatever those hold.
- A group draws in chunks of up to 16 tiles: the chunk's viewports and scissors (`mcsmSetViewports`), its tiles' light matrices in a uniform array, and per instance the joint base and the viewport index.
- The vertex stage is flutter_scene's skinned body with the joint base and the camera matrix taken from the instance (`tt_skinned_tiled.vert`); the arithmetic is the body's.
- Unskinned or masked casters, and backends without viewport arrays (GLES), draw per tile as now.
- The caster writes min(z + slope, 1). Within one tile, two sets only meet at an equal z where a mesh overlaps itself, so the order inside a tile rarely matters; captures check it.

### 3. G-buffer pass: instanced skinned and static items

- Skinned TtMesh items with the same geometry, culling, winding, receiver data and TtDepthParams (plus the diffuse texture for alpha-tested sets) draw as one instance set (joint base per instance).
- Static items keep flutter_scene's instancing (an instance transform each). They merge by content: the same geometry and depth inputs, not the same material object. Retained replays stay for the rest.
- Items with glow stay single, so the Glow pass finds their depth from the vertex stage it uses.

### 4. Colour pass: per-instance constants

TtMesh's 41 vec4 constants differ per agent (light slots, SH, shadow terms). The instanced TtMesh stages read them from a uniform vec4 array holding up to 8 blocks end to end (within impellerc's 6,208-byte cap; its bundles take no struct members), by the instance: every `material_params.<member>` of the emitted stages becomes that member's vec4 in the instance's block. A generator writes them from tt_mesh.fmat (shaders/generated/, checked by a test). flutter_scene P38's `OpaqueInstancer` keys opaque records; a key's records sort together and draw as one run. Items merge when their geometry, textures and samplers, pipeline, culling and winding agree. The skinned variant takes the joint base per instance. On backends where large uniform arrays are emulated per member (Impeller GLES), the colour pass stays per item.

### 5. The merged G-buffer pass on every backend

`TtShadows` takes the exe layout and the merged pass wherever a pass binds several colour targets: Metal; GLES with mcsm7's bit 128; Vulkan. The caster rows go in a uniform block on Metal and Vulkan, and in the info texture on GLES (new `tt_shadow_occlusion8t*` variants). Without MRT (GLES on the stock engine) the passes run apart, as now.

## Checks

- Captures (frames, events, audio) byte-identical to main on the same engine: perf2's 11 sets (d1 recap tf wc lab valley chasm portal el tfh nto).
- `--instancing=off` and `--joint-pool=off` switches for in-build A/B checks.
- Linux (workstation RTX, GLES and Vulkan): captures of D1, TownFair and TownFairHall against main on the same backend. GLES/Vulkan frames may change once where the exe layout replaces the RGBA32F one (as mcsm6's change on Metal did); said in the report.
- One closing measurement (scene_bench under measure.sh) on the target scenes.
