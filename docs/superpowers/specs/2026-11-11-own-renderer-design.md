# Our own renderer

Status: design (2026-11-11). The coordinator builds it; no agents.
Decisions: [the same picture, our own way](../../memory/decisions.md), [graphics in native, editable formats](../../memory/decisions.md), [engine releases come in batches](../../memory/decisions.md).
Owner's brief: one renderer for both seasons that (a) fits our performance profile and limits (Dart, Flutter GPU, Impeller) and (b) lets S1's look move onto it, so the two merge; the game's formats are compiled for Telltale's engine, so we convert them once into what suits us ("make it easy for us").

## Why

- S2 draws a frame the way Minecraft2.exe does: every frame a build isolate walks every agent and batch, makes a plan of ~3,000 draws (BeaconTown's title shot: G-buffer 1,114, main 1,165, cascades 452, local shadows 170) and 855 skinning dispatches, sends it through a codec, and the UI isolate records each draw ([perf](../../areas/perf.md)).
  Each stage costs 11–14 ms at that size; the build allocates ~12 MB a plan, the isolate group's scavenges stop every isolate (~70 ms a second), and Impeller resends every binding each draw. At the owner's window the heavy shots hold 55–59 pictures a second and the free walk 41–50.
- The draws are mostly unique meshes (746 static main-pass draws, 718 distinct meshes), so classic instancing buys ~4 %. But they share very little state: the title shot's 1,114 G-buffer draws use 10 pipelines, its 1,165 main draws 45, its 452 cascade draws 9; its 360 material textures fall in 31 (size, format, mip count) groups, 159 of them 16 × 16.
- S1 draws on flutter_scene's scene graph with our own `.fmat` shaders and passes (`mcsm_look_scene`); S2 has a second, separate renderer (`mcsm_look/lib/src/s2`, `mcsm_look_scene/lib/src/s2`). Two renderers, ~40,000 lines, two ways to draw a mesh.

The cost is per draw and per object per frame, on the CPU, in Dart. The design moves both to the GPU and to a cook step over the editable slice.

## Principles

1. **The picture is the contract, not the procedure.** Frames match the exe's (byte-identical where the maths is unchanged; within the S2 compare tolerance where float order moves). Game state, timing and logic stay the exe's: what the game asks of the renderer (visibility for skeleton mixing, Enlighten's material queue, RenderDelay holds) is answered as now, separately from how we draw.
2. **Work scales with change, not with the scene.** A still prop costs nothing per frame on the CPU. Per-frame CPU work is proportional to what moved or changed keys.
3. **Few draws, few bindings.** A pass is a handful of indirect draws, one per pipeline bucket; the GPU culls and writes the arguments. The Dart side records tens of commands a frame, not thousands.
4. **Assets stay editable; a cook step shapes them for us.** The slice stays the editable source: one glTF per mesh with its materials, one image per texture, readable GLSL effects ([no custom graphics data](../../memory/decisions.md)). A separate cook step derives what this renderer wants (merged geometry pools, texture arrays, material tables, the bucket list) from the slice into a cache beside it, keyed by the inputs' hashes; editing an asset and cooking again is all a change needs, and the cooked cache is never edited or shipped as source.
5. **Nothing waits on an engine release.** Built on the engine we have (mcsm9: indirect draws and dispatches, storage buffers in render and compute passes, compute, 2D array and 3D textures, layered passes, first-instance draws, texel buffers); engine changes it would like went into the mcsm10 release (vertex stages without inputs, unused resources binding as no-ops, more bindings, the binding resend cut, leaf indirect draws, sRGB views; [engine](../../areas/engine.md)).
6. **One renderer, two effect sets.** S1 and S2 share the scene, the GPU structures, the culling, the submission and the frame graph; they differ in their effects (shaders) and their pass lists.

## The shape

### Data: editable slice, cooked cache

The slice is unchanged in kind (per-mesh glTF, per-texture KTX2/PNG, materials in glTF with our extension, GLSL effects). `mcsm cook <slice>` derives the following into `<slice>/cooked/` (a cache: rebuilt from the slice whenever an input's hash changes, also on demand at load when missing):

- **Geometry pools.** Per scene and vertex layout, every static mesh's vertices and indices are concatenated into one buffer (a pool); a mesh is a (pool, first index, index count, base vertex) range, and a material batch a sub-range. Skinned meshes keep their bind-pose streams in a pool too; compute skinning writes posed vertices into a shared per-frame pool, not a buffer per mesh.
- **Texture arrays.** Material textures are grouped by (width, height, format, mip count) and packed as KTX2 2D arrays; the cooked material names (array, layer) while the slice's material still names its own image. Shipped data is not resampled or padded: a texture whose group is too small for an array stays a single-layer array. Lightmap atlases and generated per-agent textures (the LightEnv gobo map, 1,159 distinct per frame in the title shot) become rows in storage buffers where a shader can read them that way, since the shaders are ours.
- **Material table.** Each material's constants (from its glTF material and our extension: the values, pre-shader results that don't change at run time, texture (array, layer) pairs, sampler state index) are packed into a material record by the cook; run-time changes (chore texture swaps, tint, alpha) write that record's row.
- **Programs: generated and compiled by the cook** (owner, 2026-11-11). The slice keeps the editable shader sources only: the effect framework (`effects/`), each material's surface function and its feature key; generating a program's GLSL from those and compiling it (impellerc into the engine's bundles, Metal libraries on a Mac) is cooking, cached by its inputs' hashes like the pools. The slicer's compiled bundles (~30,000 programs, ~590 MB for Ep201) move into the cook and leave the slice once the old renderer no longer reads them.
- **Effects in pulled form.** Our GLSL ([S2 native graphics](2026-11-07-s2-native-graphics-design.md)) gains a `PULLED` form that leaves the framework and surfaces as written: `Object` and `Instance` name the instance's rows in storage buffers (the rows mirror BufferObject's and BufferInstance's members, so their member names hold), `MATERIAL_BASE(i)`/`MATERIAL_MAIN(i)` read the material table, `TEX(n)` samples input n's texture array at the material row's layer, and the vertex inputs are read from the pools by `gl_VertexIndex` with the instance's base vertex. A pipeline bucket is (program, raster state, stencil reference, the array bound to each texture input); the cook lists the buckets the slice's scenes use and compiles each program once.

### The GPU scene, at run time

- **Instances.** One instance per (agent, mesh batch): a row in an instance buffer holding its world matrix (or a skinning output range), material row, bucket id, light-set row, bounds, flags (pass masks, culling, Render Cull off, layer, alpha mode). Rows are added when an agent's meshes are first shown and freed when they go.
- **Change feed.** The renderer subscribes to what the game snapshot already says changed: agents moved, posed, shown or hidden, keys changed (materials, lights, texture swaps, render layers). For each, it rewrites only that agent's rows (host-visible buffers written in place, double- or triple-buffered by frame in flight). No walk over unchanged agents.
- **Lights.** Light environments, rigs and groups resolve to light-set rows (what a draw's BufferLightEnv/BufferLightCin carried); an instance points at its set. A set is recomputed when its lights' keys or rotations change, as the builder's kept rig blocks do now.
- **Skinning.** One dispatch per frame over all posed meshes (a table of (palette range, source range, output range)); palettes are written by the sim's packed poses into one buffer.

### Views and culling

- A view is a camera (the main camera, each cascade, each local light face, the cinematic shadow, UI cameras), a set of pass masks and a target.
- Per frame one compute pass culls every instance against every view (the exe's rule: an agent's render object as a whole, its union box; deformables skip batch spheres; Render Cull off is never culled), sorts survivors into per-(view, bucket) runs and writes indexed indirect arguments: one indirect draw per bucket with instance count = survivors, first instance = the run's start, each instance reading its row through a compacted index list.
- Opaque order within a bucket doesn't change the picture (depth test). Alpha-blended draws keep a back-to-front order: those instances are few; they are sorted on the CPU from their (cheap, cached) view depth and drawn per instance, or by a GPU sort if they grow.
- Game-facing visibility (which skeletons mix, which materials Enlighten queues, footstep audibility) stays on the CPU with today's tests ([frame](../../formats/s2/frame.md) "Skeletons mix only for drawn agents"), fed from the same instance bounds; it is game state and must match the exe's frame by frame.

### Frame graph

- Passes are declared once per effect set as a small graph: targets (sizes relative to the view, formats), reads and writes, and per geometry pass the view and pass mask. The runner allocates targets, orders barriers, merges compute work and records.
- Freed from the exe's procedure where the picture allows: HBAO's 24 small passes become a few layered passes, the depth reduction does more per thread, sRGB twins are copied once (until the engine batch brings sRGB views), FinalResolve writes the presented image.
- S2's pass list is [frame.md](../../formats/s2/frame.md)'s, expressed in the graph; S1's is [look](../../areas/look.md)'s (G-buffer, per-caster shadow atlas, occlusion filter, main passes with S1's four-light forward shading, glow, depth of field, FX_PostColor, SMAA, particles, world text).

### Threads and memory

- The GPU scene lives on the UI isolate (Flutter GPU objects do). With per-frame work proportional to change, the S2 build isolate and its codec are no longer needed; they are removed once the new path carries every S2 pass, which also gives back their ~0.3–0.8 GB.
- Per-frame Dart allocation is zero in steady state: typed views over preallocated buffers, rows by index, no per-draw objects. The test is `--verbose_gc` on the title shot: scavenges a second near zero while the camera holds.

### Backends

- Metal on macOS, Vulkan on Windows and Linux; no GLES path (owner, 2026-11-11). The renderer uses indirect submission everywhere; S1's GLES fallback ends when S1's old path is removed in R2.

## Fidelity and checks

- S2: the frame plan checks (`s2_plan_check`, `s2_route_plan`) become frame captures; acceptance is the existing S2 compare (exe | ours) at the treasure room's acceptance frames and the playtest moments, plus old-path | new-path captures on the owner's routes within tolerance.
- S1: D1 and the capture sets old | new; where float order moves, the D1 reference is re-taken once with the new renderer after an old | new compare within tolerance, and that is said in the landing.
- Game state: the corpus, the S2 data tests and route fingerprints stay unchanged (the renderer's change feed doesn't touch game state; the game-facing visibility keeps its own path).
- Speed: the owner's route at 3600 × 2074 on the reference Mac, title shot, dump 5's shot and the free walk, through the measure lock; the goal is a steady 60 in all three, and per-frame CPU (UI isolate) under 4 ms in a still shot.

## Phases

1. **R0 Core.** GPU scene (instances, change feed, material rows, light-set rows), the cook step (geometry pools, texture arrays, material records) for S2, one-dispatch skinning, the culling compute and indirect submission, the frame graph runner. S2's G-buffer and cascade passes on it behind `--renderer=new`, compared with the old path's targets.
2. **R1 S2 whole.** Main passes, local and cinematic shadows, HBAO, post, particles, UI and text passes on the new path; old | new captures over the playtest moments; then the old S2 builder, codec, build isolate and runner are deleted.
3. **R2 S1.** S1's effects as an effect set (from the `.fmat` sources), S1's slices cooked into pools and arrays, S1's pass list in the graph; D1 and capture sets compared (on Metal and on Vulkan); then S1's old path and its GLES fallback are removed; flutter_scene stays for what isn't 3D game drawing until that moves too.
4. **R3 Speed.** Measure, then the passes freed from the exe's shape (HBAO layered, depth reduction, copies), alpha sorting on the GPU if needed.

Each phase lands through the gate on its own, with the old path still selectable until its phase removes it.

## Risks

- Vertex pulling changes vertex shaders: Metal fast math can move bits; byte-identical holds only where the arithmetic is unchanged, otherwise the tolerance applies.
- Per-instance divergent texture arrays inside one draw: sampling from arrays chosen per instance is uniform within a triangle, so derivatives hold; a sampler-array index must be dynamically uniform per draw on some drivers, so a bucket carries its array set and the cook keeps the per-bucket set small.
- Change tracking must be complete: a key the feed misses leaves a stale row. Each row type gets a debug mode that recomputes everything every frame and compares (`MCSM_RENDER_VERIFY`).
- Large slices: pools and arrays are made per scene; their memory against today's per-mesh buffers is measured in R0.
- A machine whose Vulkan driver lacks what the renderer uses (indirect draws, storage buffers in the vertex stage) can't run the game; the player says so at start instead of falling back. The UHD 620 laptop is the low end to check in R2.

## Plan (R0)

Work in the coordinator's worktree `data/work/src-render` (branch `render`), new code in a new package `packages/mcsm_render` (pure Dart: scene rows, change feed, frame graph description, culling inputs) and `packages/mcsm_render_gpu` (Flutter: buffers, pipelines, the runner); S2's old path stays default until R1 ends.

1. **Measure the slice side.** A tool over Ep201's slice: per scene, the vertex layouts, the mesh count and bytes a pool would hold, the texture groups and the array memory, the buckets (effect permutation × surface × raster state) its materials need. Output in `research/2026-11-11/render/`; it settles the open questions on granularity.
2. **The change feed.** The UI replica already applies, each frame, the sim's `WorldDelta` (anchors, poses, attachments by agent; `mcsm_runtime` world.dart) and `PropDelta` (the property sets that changed; prop_value.dart). The renderer reads the same deltas: an agent is dirty when its anchor, pose or attachment changed, when an agent it is attached to moved (followed down the attachment graph), or when one of its property sets changed (`deepVersion`); only dirty agents are placed and have their rows rewritten. The old frame source and builder are untouched.
3. **Rows.** `mcsm_render`: instance, material, light-set and skin rows as packed `ByteData` layouts with one writer each; the change feed turns an agent's counters into row writes; `MCSM_RENDER_VERIFY` rebuilds every row and diffs.
4. **The cook step.** `mcsm cook <slice>` reads the editable slice and writes `cooked/`: per-scene pools with their range tables, texture arrays (KTX2), material records and the bucket list, each file stamped with its inputs' hashes so a changed asset re-cooks only what depends on it; the player cooks a missing or stale cache at load. The slice itself is not changed. Proof on the treasure room and Ep201.
5. **Effects and their cook.** The `PULLED` form in `effects/` (buffers, mesh vertex, `TEX`), the rows redefined to mirror BufferObject and BufferInstance member for member; the cook generates the G-buffer, pre-Z and shadow-map programs a scene's buckets need in pulled form and compiles them with the engine's impellerc into `cooked/<scene>/` bundles; a differential test runs pulled and current programs on the same captured inputs.
6. **Culling and submission.** The cull compute (instances × views → per-bucket runs, indexed indirect arguments, compacted instance lists); the runner's indirect draws per bucket; one-dispatch skinning.
7. **Frame graph.** Target and pass declarations, the runner's allocation and barriers; the G-buffer, linear depth and cascade passes declared, the rest still recorded by the old runner into the same targets.
8. **Compare and measure.** `--renderer=new` captures of the G-buffer and cascade atlas against the old path at the treasure room's acceptance frames and the playtest's BeaconTown moments; the title shot's record and GC numbers with the two passes on the new path.

## R0 findings

- **Slice measurement** (`research/2026-11-11/render/measure_cook.py` over the Ep201 slice of 743b0de6; `$MCSM_DATA/evidence/render/cook_measure_ep201.json`): per scene at most 51 MB of static geometry in the editable form (BeaconTown 46 MB, 2,606 batches over 2,363 meshes), 27 MB skinned, 149 MB of material textures, 15 vertex layouts and 26 texture groups (about 10 of them one texture each); the whole slice has 8,388 meshes, 1,123 material textures in 78 groups and 36 layouts. Pools and arrays are made per scene: the memory is small next to the player's footprint, and a scene add cooks or loads only its own.
- **Two mesh forms.** A static mesh's GLB holds the editable glTF mesh (float position, normal, tangent, UVs, colours) and a `<name> streams` copy of the shipped packed streams, which today's S2 renderer draws. The cook reads the editable form; our effects take its float attributes, so the packed decode moves out of the shaders (within tolerance where the decode's rounding differs).
- **Skinned meshes' editable form is their rig's GLB** (`rigs/<key>.glb`, the manifest's `outputs.rig`: one glTF mesh per Telltale mesh, `JOINTS_0`/`WEIGHTS_0`, the rig's skin); `meshes/<stem>.glb` holds only their streams copy. The cook reads the rig. Once nothing reads the streams copies they leave the slice ([no custom graphics data](../../memory/decisions.md)).
- **The cook** (`mcsm cook`, step 4): Ep201's 100 scenes cook with no mesh left (BeaconTown 2,363 meshes in 16 pools and 362 textures in 27 arrays in 5 s; the treasure room 260 meshes in 11 pools); `check_cooked.py` finds 40 sampled meshes' triangles per scene and the arrays' layers exactly as the slice has them. The whole Ep201 cache is 1.4 GB because scenes that share textures each have their own arrays; sharing arrays across scenes (by content hash) is for later.

- **R0a: the G-buffer pass in pulled form, byte-identical.** The S2 runner draws a plan's `gbuffer` pass through the cooked data (`MCSM_S2_PULLED=<cooked dir>`, `s2_runner_pulled.dart`): each draw's BufferObject and BufferInstance bytes become its rows, its material blocks go into the frame's material table, its textures map to array layers, its batch to the cooked batch by the shipped start index; draws sharing programs, pool, state, stencil reference, arrays and samplers form a bucket, drawn as one instanced draw of 64-triangle clusters. On the playtest's BeaconTown frame at 359.9 s (`s2_route_plan --out`, replayed with `--s2-replay`) 218 of the pass's 224 draws go through 14 pulled draws (the 6 skinned ones keep their records), and all 114 targets of the frame are byte-identical with the plan's own records (the glow mask differs between two plain runs too). Found on the way: a vertex stage can read its material (foliage's sway), so material blocks are rewritten in both stages; storage blocks are named `Raw…` as the shader index lists them; Metal wants each bucket's storage range on a 256-byte boundary; the engine gaps are in [engine](../../areas/engine.md) "Open items".

## Plan (R0, after R0a)

R0a showed the pulled form draws the G-buffer pass exactly and records it no slower; it saves nothing yet, because the builder still visits, culls and plans every draw each frame. The order that turns it into savings:

1. **R0b: culling on the GPU** (done: the 359.9 s frame's 114 targets stay byte-identical; `PulledCull/cull.comp`, generated from the row layouts and cooked with the programs, tests each batch's sphere (cook version 4) against the builder's own frustum planes). A compute pass culls each instance's object (its render object's union box, as the exe does; Render Cull off never culled; deformables skip batch spheres) against the camera's planes and writes the visible clusters and one indirect draw's arguments per bucket; the pulled pass draws with `drawIndirect`. Rows then no longer depend on the camera.
   In real time (`MCSM_S2_PULLED` in the player; the playtest route's title-shot window 330–337 s, unattended window, two interleaved pairs, load 3.6–5.9) the pulled G-buffer pass alone takes the record from 4.09–4.10 ms to 3.01–3.16 ms at p50 (p90 8.66–9.06 against 9.35–9.57: the per-frame prepare), the build unchanged (8.0–8.2 ms), pictures a second level (84–86) as that window isn't bound by the record.
   The main pass in pulled form (Mesh's 18,151 pulled programs cook and compile in 26 min; pixel stages get their Object and Instance members from the vertex stage as flat varyings; buckets also keyed by the identity of each draw's light and frame blocks and what its frame textures name): on the 359.9 s frame 199 of the pass's 241 draws go through 46 pulled draws (19 keep their records for a texture the scene's cook lacks, 16 blended ones keep theirs, 6 skinned), the G-buffer stays byte-identical, and the back buffer differs in 4 bytes by one step: the editable mesh's normalized normals (98.8 % of vertices equal the shipped streams' decode, the rest within 3.3e-5) light one batch a hair differently, within the S2 compare tolerance.
   Timed in real time the pulled main pass did not pay (record p50 3.6–4.7 ms against 2.8–3.0 for the plan's own records, title-shot window, but at machine load 12–33, so to be measured again): unlike the G-buffer (218 draws into 14 buckets) the main pass splits into 46 buckets by its 45 shipped Mesh programs, and each bucket binds a dozen frame textures and blocks anew, which the engine resends per draw. The main pass needs fewer programs before its pulled form pays: one Mesh effect of our own whose feature flags are uniform branches where measured cheap (the S2 native graphics design's "flags compile as defines … a flag becomes a uniform branch only where measured cheap"), so a pass is a handful of buckets; until then `_pulledPasses` should hold only the G-buffer for play.
   Measured again at load 4–6 (title-shot window, plan's records | pulled G-buffer | pulled G-buffer and main, interleaved twice): pictures a second 88.2/85.2 | 83.0/79.6 | 79.3/81.2, record p50 4.18/2.95 | 3.23/3.32 | 3.33/3.27 ms, record p90 8.83/9.21 | 10.83/10.94 | 10.92/10.46 ms, the render section's p90 5.5–5.7 | 7.5–7.6 ms, GPU room waits more often. In play the adapter costs what it saves: each frame some hundreds of draws are new objects and get their pulled form made anew (keys, rows, cache entries, allocation for the isolate group's GC) on top of everything the builder still does; the replay bench, where every draw is kept, shows level. Measured in play with `MCSM_S2_PULLED_STATS=1`, though, the pulled prepare costs 0.07–0.2 ms at p50 and at most 0.37 ms at p90 (spikes of 5–35 ms where an array texture loads on first use), and 4–20 draws a frame get a pulled form made: the conversion is not what costs the pictures. The replay bench's GPU time is no worse either (p50 4.95 against 5.20 ms). What remains is the frame's GPU timeline in play: the cull's compute pass between the frame's earlier passes and the G-buffer, its buffers read by the next render pass, can make the GPU wait between encoders. That is measured next (a Metal System Trace of both forms over the title shot), before R0c or the texture model.
2. **R0c: rows from the builder, kept.** For the pulled passes the builder emits each potential draw's rows (no camera cull, no sort, no per-draw plan object) only when the draw's inputs change; the plan carries the changed rows, the UI side keeps the rest. The builder's walk shrinks to the agents whose world, pose, visibility or keys changed (the change feed, step 2 above).
3. **R0d: the cascades** (SceneShadowMap, instanced across the four cascades as the exe draws them) in the same form, the skinned meshes through one skinning dispatch into a shared output, then the timed comparison on the owner's route (step 8).

## The Mesh effect, one program per lighting key (R1)

Ep201's slice has 9,398 Mesh programs: 222 lighting feature keys (the exe's static and dynamic bits) times ~150 materials. A material's own code is small and separate in every body (`shaders/programs/Mesh/bodies/`): its pre-shader values (`materialValues`), its `SURFACE_*` flags (9 distinct sets in Ep201: REFLECTS, SPECULAR, NORMAL, ANIMATED, SHEEN, DIELECTRIC, UNLIT, UNTINTED …) and its `surface()`; the framework around them is the same text in every body.

- **One program per lighting key.** The cook writes, per key, one program holding the framework once and every material's `materialValues_<n>` and `surface_<n>`, chosen per instance by a surface index in the material table; the main pass then splits by lighting key and render state only.
- **Surface flags at run time.** `effects/mesh.glsl` and `mesh_vertex.glsl` test the flags through `SURF(X)`: in a program cooked for one material `SURF(X)` is a constant (`#define SURF_X 1/0`, the compiler drops the dead path, the arithmetic and bits are today's); in the merged form it reads the instance's material flag bits. Declarations under a flag become unconditional.
- **Checks.** Old | merged captures on the playtest frames within tolerance (byte-identical where the compiler keeps the arithmetic); the cook time and bundle size against today's 26 min and ~590 MB; the main pass's buckets and record time against the plan's records.

- **Measured first: textures split the main pass more than programs do.** On the 359.9 s frame's 241 opaque main draws (estimated from the plan): 74 buckets as keyed today; 69 with programs merged per lighting key (7 keys in the frame) but each material input bound to one array per bucket; 39 with every material array bound at once; the rest split by per-draw textures (lightmap atlas pages, the alpha-mesh depth constant) and state. So the merged effect comes with a texture model of its own:
  - every material array of a scene bound at fixed slots for the whole pass, the material row naming each input's (array, layer), the shader choosing the array by index (uniform within a triangle);
  - the scene's lightmap pages cooked into one array, the instance row naming its page; per-draw constant textures as rows;
  - the per-stage texture limit checked per backend (Metal on the reference Mac, Vulkan on the UHD 620) against the scenes' array counts (BeaconTown 27), arrays of the same size and format merged across mip counts if a scene needs fewer slots (each layer's levels clamped to its own count).
  Then the main pass is a handful of buckets (lighting key × state) and pays as the G-buffer does.

## Open questions (answered in R0 by measurement)

- Whether the alpha-blended set stays small enough for CPU sorting in every Ep201 scene.
- Which S2 passes need the exe's draw order for the picture (decals, equal-depth geometry) beyond alpha.
