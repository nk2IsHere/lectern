# One shader set for both seasons: plan

The design is in [the one shader set design](2026-12-03-one-shader-set-design.md). Each step below fits one agent and
ends with its check. The steps of a letter run in order; the letters run side by side where their inputs allow. The
owner's answers to the design's open decisions come first: steps C1 and C2 wait for decision 1, the engine patch.
Every step that changes what a player draws ends with the D1 reference and the S2 acceptance plan
replays (the treasure room at 12, 30 and 50 s, Ep201 at 300 and 381 s) against `main`; one corpus run follows the
last phase.

## A: measure and the content cache

**A1. The programs a play draws.** A count of the programs each draw of a run takes (`Assets.loadShaders` and the
pulled forms, behind a flag of the frame log), over each S2 episode's dump route headless with `route_plan
--build-from=0` and over one real-time run of Ep201. Check: a table per episode and effect of shipped against drawn
programs and the mesh draws that took a slice Mesh program (the fallback), with their reasons, in the design's
"Use at run time".

**A2. A cache of compiled entries by text (prismarine).** `prismarine_shaders` keeps each entry's compiled outputs
(SPIR-V, MSL and the Metal library) by the hash of its text with every include, the entry options and the tools'
identity. A build compiles only the entries it lacks, in batches of 25 per impellerc run, then writes each shard's
bundle from its entries' cached outputs. The shard layout and the player's reads stay as they are. Check: a bundle
of Ep201's programs from the cache is byte for byte the bundle of today's build; a cold build of Ep201 compiles
10,503 entries and its cook 2,543; Ep202 after Ep201 compiles only its new texts; the timing script of the design
(`bundle_time.dart`) before and after.
Done: the entry cache (`ShaderEntryCache`, `impellercBundleOrder`) in prismarine_shaders. A text compiles once under
a file name of the same shape, impellerc's function name is put back and the shard is assembled in impellerc's own
order. Ep201's and Ep202's slices and cooks are byte for byte those of the shard cache on Linux. A cold Ep201 compiles
10,519 texts and its cook 2,618, and Ep202 after it 2,951 and 1,472. Ep201's slice and cook take 1,355 s against
2,405 s, and Ep202's after Ep201 713 s against 1,817 s ([perf](../../areas/perf.md) "Shader bundles at conversion").

**A3. The pin and the season's numbers.** The pin bump in mcsm, then `mcsm slice --only=shaders` of the five S2
episodes into a scratch folder with a cold cache, timed. Check: the season compiles 28,490 stages or fewer; the times
go into the design and pipeline.md.
Done in part: the season on the workstation's Linux compiles 28,846 texts in 4,219 s of slices and cooks, 356 over
the estimate (perf.md's table and the design's "Conversion"). mcsm pins prismarine 2933d88.
Not measured: the season on the Mac, with the Metal compiler.

## B: materials in glTF

**B1. The standard surface and its classifier.** The standard surface in GLSL (base colour, normal, specular,
emissive, environment, glow, the lighting models) and a classifier that runs each material's generated surface and
the standard surface on the A/B harness at one key per light model. Check: the count of materials and CRCs per
episode that the standard surface draws within the bar, weighted by use (A1), recorded in the design.
Done: `effects/standard_surface.glsl`, `standardFields` and the scripts of `research/2026-12-03/standard_surface/`;
the counts are in the design's "The classifier", in materials for all five episodes and in draws for Ep201 and
Ep205.

**B2. The extension's schema and the writer.** `MCSM_material` as a JSON schema in
`docs/formats/port/material-extension.md`; the writer in the slicer's material stage, KHR fields first, then the
extension, then the custom surface files under `surfaces/`; the slice part `--only=materials`, which rewrites the
JSON chunk of each `.glb` and keeps its binary chunk. Check: a validator run (the Khronos glTF validator with the
extension's schema) over every material of Ep201's slice; the materials open in a glTF viewer with their base
colour, normal and alpha; tests of the writer on the material census's kinds.
Done: the schema in `docs/formats/port/material-extension.md`, the writer and the stage in `tools/mcsm/lib/src/slice/`
(`material_gltf.dart`, `material_surface.dart`, `material_lanes.dart`, `slice_material_gltf.dart`), `--only=materials`
and the checks of `research/2026-12-04/material_gltf/`; the counts and what is not checked are in the design's
"Writers and readers".

**B3. The reader and the builder.** One glTF material reader for both seasons in `mcsm_look`; the builder takes its
program choice, its values and its textures from it and maps them to today's programs until the folded effects
exist; the pulled material rows from the same values. Check: plan replays at the acceptance moments byte-identical
to `main`; the alloc lint's counts do not grow.
Done in part: `readLookMaterial` and `LookMaterial` in `mcsm_look`, `SliceMaterial` from `SliceAssets` and the S2
builder's switches of a draw (blend mode and legacy key, two sides, light model, rim light, glow, visible, shadow
cast) from the description; the writer gives every material those switches. The values, the texture inputs and the
pass CRCs stay on the compiled record and the chain: today's programs compute the pre-shaders from their inputs, the
agents override those inputs at every acceptance moment and the glTF material holds the results (the design's "The
reader"). The plans of the five acceptance moments are byte for byte `main`'s and the alloc lint's counts are the
same. B4 therefore cannot remove the record's values, texture inputs and passes or the chain before C5 draws from
the description. The pre-shaders of the fields that agents override need a place in the description first.

**B4. The materials migration.** A format step `refresh` of `materials` for S2 and S1, `breaks: true`. B3 found that
a glTF field holds a pre-shader's result, while agents override its inputs at every acceptance moment (206 to 906
materials) and today's programs read the inputs. A field that is the result of parameters an agent can override
therefore carries those parameters in `MCSM_material.parameters` and its expression as GLSL in the material's values
function, as a custom surface carries them; the glTF field keeps the result of the defaults for viewers. The old
records and their reader stay until C5 draws from the description and leave in E1. The same rewrite of each
`.glb`'s JSON chunk renames S2's extra mesh streams from `_S2_<SEMANTIC>_<set>` to names by function, with their
readers changed in the same commit (the [one engine design](2026-12-04-one-engine-design.md) P3); S2 then needs no
migration step of its own for them. Check: `mcsm game update` on a copy of Ep201 and the treehouse; `game check`;
plan replays byte-identical; the player over the treasure room route without a warning.
Done: the values functions in the design's "Fields that agents override" and the extension's schema
(`tools/mcsm/lib/src/slice/material_values.dart`, `LookMaterial.values`). Over Ep201 14,295 of its 14,313 standard
materials have one, in 19 files and over the treasure room all 1,044, in 11 files; every field that a function sets
equals its glTF value (`research/2026-12-04/material_migration/check_values.py`) and no texture transform has a
runtime parameter. S2's stored streams are `_STORED_<SEMANTIC>_<set>`. S1's meshes and rigs carry the fields of
their D3DMesh materials from S1's classification (`d3dmesh_material_gltf.dart`), which reads the same values from the
new glbs. The format step is `gameFormat` 2, a refresh of the part `materials` (`meshes/`, `rigs/`, `materials/`,
`surfaces/`) for both seasons. Two fixes came out of the checks: a part without textures reads each texture's
sampler state, as a whole slice does and S1's classification reads a texture's sidecar through the overlays beneath
the glb's, which a refresh needs as it leaves an episode's meshes in the episode. The checks ran on a copy of the game
folder with the treehouse, the treasure room, Ep201 and their seasons (`$MCSM_DATA/evidence/shaders/b4/`):
`mcsm game update --migrations-only --slice=…` migrated the three episodes in 391 s; `game check --files` read every
file of the copy whole; Ep201's and the treasure room's MCSM_material pass the schema and every stored stream has the
new names; the plans of the five acceptance moments are byte for byte the line's plans before the step and their
replays equal them in all 509 targets; D1 on the copied treehouse is identical; the player over the treasure room's
route to 45 s logs no warning. Not checked: the seasons' balance after the migration, which writes `s1.zip` and
`s2.zip` again (5.8 and 9.6 GB) and was left out of the copy for the disk; Ep202 to Ep205 and the female overlays;
the Khronos validator over the new fields; Vulkan. The live game folder needs the migration (`mcsm game update`).

## C: the framework

**C1. Specialization constants in the engine.** A prismarine engine patch: `flutter_gpu` pipelines take constants by
id for both stages, Metal's specialized functions for the vertex stage too, impellerc's reflection keeps the
constant ids in a bundle. Check: the engine's own tests; a test program in each backend that draws two colours by a
constant; a release by the owner (decision 1).

**C2. The effects folder and the tiers.** `packages/mcsm_look_scene/shaders/effects/` with the `FEATURE()` macro, the
three tiers, the build hook that compiles the app's effects and the builder's lookup of a program by effect, static
form, specialized values and flag word. Check: one effect (FX_FinalResolve) moved and drawn from the app; plan
replays byte-identical; the app's bundle size reported.
Done: FX_FinalResolve is the effect `post/final_resolve` over `post/screen.vert`, drawn from the app, with the
extended range as its specialized feature EXTENDED_RANGE in place of `Frame/final_resolve.frag`; the cook's forms and
the runner's constants are prismarine's (`docs/areas/shaders.md` "Program forms"), the folder, the table and
`EffectForms` mcsm's (look.md "Code"). The plan replays at the five moments match `main` byte for byte in every target
(509 of them), in SDR and in the extended range, also with the effects cooked with `constants: defines`, and D1 is
identical. The app grows from 48,034,976 to 48,041,291 bytes: the effects' Metal bundle is 8.5 KB and the Frame
bundle lost the old resolve (`$MCSM_DATA/evidence/shaders/c2/`). Not checked: Vulkan, Linux and Windows.

**C3. Post, particle and compute effects folded.** FX_PostColor, Particle, ParticleForceLinearDepth, the HBAO,
glow, depth of field, SMAA, resolve and copy effects, the compute kernels. Check per effect: the A/B sweep of every
shipped key against its oracle program with no failure past the existing tolerance; mutations caught; plan replays
within the D1 standard; the replay bench's GPU p50 within 0.1 ms.
Done: the post chain, HBAO, particles and the frame's kernels draw the app's effects. A play drew none of
FX_PostColor's, FX_NewDepthOfFieldPrepareAndMerge's and FX_SMAA_EdgeDetect's programs: our `Frame/` grading, depth of
field prepare and SMAA edges stand for them, with the samplers of their records, and stay in `Frame/` for S1's step D1,
as S1 draws them too. Folded and drawn from the app, each checked on every shipped program of its exe effect against
the program translated from the pack (`$MCSM_DATA/evidence/shaders/c3/`: `scripts/fold_sweep.py`, `sweep.log`,
`mutations.log`): glow, the Gaussian blur, motion and radial blur, the depth of field's half-size copy and our blurs
(against FX_DepthOfFieldBlurH1x and V1x with real radii), SMAA's weights and final pass, FinalResolve, the linear depth,
the shadow atlas's mips, the five HBAO effects in all their keys, the depth reduction's next and last passes, the
lights' depth parameters and clustering, the cascade fit and the casters' cull; our reach map and our depth reduction's
first steps moved into the folder as they were. 130 of 131 shaders pass; SMAA's weights differ from the translation on
328 of 2,097,152 values, the residual of the slice's own program, which the folded effect equals value for value. All
36 mutations fail the sweep. The effects compile with a slice's bundle options (prismarine's `entry-options`); the plan
replays at the five moments then match the slice's programs byte for byte in every target (509). A player of this
tree replays this tree's plans as `main`'s plans in SDR and as C2's plans in the extended range, target for target, and
D1 is identical (`$MCSM_DATA/evidence/shaders/land/`). The replay bench at Ep201 300 s gives a GPU p50 of 5.32 and
5.37 ms against `main`'s plans' 5.33 and 7.54 ms in the same player, the second of those a noisy run. Not checked:
Vulkan and the weak inputs of the light clustering, depth parameters and cull kernels, which random buffers leave mostly
unwritten.
Particle is the effect `particle/particle`, drawn from the app: one program in place of the exe's 1,280 at quality 0
(208 distinct vertex and 12 distinct pixel shaders), with ten features specialized, the four facing and rotation bits,
smooth animation, soft depth, the strips' coordinate, vertex textures, lighting and alpha test. VAR_OUTPUT_DEPTH
changes neither stage. Alpha test is specialized and not a flag: an alpha-tested bucket draws unblended and takes a
pipeline of its own anyway. The builder's buckets take at most 160 combinations, with vertex textures always on. Where
a key has both facing bits, 3D facing takes the place of facing, as the exe's programs and the slice's have it. The
sweep (`$MCSM_DATA/evidence/shaders/particles/`: `sweep.log`, `native.log`, `mutations.log`) matches varyings and
vertex inputs by semantic, checks a vertex stage that fails as one fold an output at a time and gives the camera block
a 1280 x 720 viewport for the light grid's cells. All 1,280 pixel stages pass. In every vertex stage the position
passes at 1e-6. 584 vertex stages exceed 1e-6 in another output: the fog of 504 stages by up to 2.5e-4, where exp2
enlarges a rounding of the world position (most of them with 3D rotation, whose fog reads the world position itself
and not the one recomputed from the view), and the lit colour, the next frame's cell and the soft depth by up to
1.13e-6. These are the slice's own residuals: against the slice's programs all 2,560 stages pass. 27 of 27 mutations
fail the sweep against the slice's programs. The plan replays at the five moments match the land tree's byte for byte
in all 509 targets; only Ep201 at 381 s draws particles (six buckets: vertex textures with lighting or 3D facing). Not
checked: Vulkan, D1, the replay bench, a frame with rotated, smooth, soft, strip, alpha-tested or 2D-facing particles,
the fog's form for a height term under 1e-6, which random inputs do not reach, and a build with `constants: defines`,
which fails on `particle/particle.vert` (look.md "Code"). Strips read a TEXCOORD1 that the fill does not write.
ParticleForceLinearDepth is not folded: no draw of ours takes it (step A1 counted none and the builder does not pick
it).
The moment blurs are the kernels `compute/evsm_moments` (Blur0, with INPUT_2X and ARRAY), `evsm_rows` and
`evsm_columns` (Blur1 to Blur4, with RADIUS, SDSM, INPUT_2X or ARRAY and RESOLUTION), 100 forms in place of the exe's
160 programs. The exe's Blur0 reads the same textures with and without SDSM and its forms with both resolution bits
are its LOW forms. All 160 shipped programs pass the sweep exactly and 10 of 10 mutations fail it
(`$MCSM_DATA/evidence/shaders/c3r/`: `sweep-evsm.log`, `mutations-evsm.log`). Enlighten's dusters are
`compute/dusters` with SPOT, Directional being Point's text; the three programs pass, with 256 groups and the spot's
cone opened to every direction (`sweep-dusters.log`). 3 of 5 mutations fail it: the sweep's map has one mip, which
leaves the mip level untested, and its random dusters never take the point light's second face. The batched skinning
is the slice's `mcsm/skin_batch.comp` as `compute/skin_batch`, the same text, and the dispatch per mesh of
CS_ApplySkinning leaves the builder.
For step E1, the slice's programs that no draw takes any more: FX_PostColor, FX_NewDepthOfFieldPrepareAndMerge,
FX_SMAA_EdgeDetect and every effect above, with Particle, ParticleForceLinearDepth, CS_EnvLightMakeEVSM_Blur*,
CS_EnlightenMakeDusters_*, CS_ApplySkinning, FX_Copy, MakeMipLevel and FX_HBAO_Atlas (the occlusion draws straight into
its atlas), and the slice's `mcsm/dof_*`, `mcsm/depth_reduce*` and `mcsm/skin_batch.comp` programs; mcsm_convert's
bodies of these effects go with them, `effects/particle/` among them.

**C4. The depth passes folded.** Pre-Z, G-buffer, shadow, linear depth, G-buffer lines and the toon outline with the
standard alpha and the custom surfaces' alpha. Check: as C3, with the cascade and local shadows at Ep201 300 s.
Done in part: the shadow maps. `depth/shadow` is SceneShadowMap's vertex stage for a material whose position reads
none of its values, with SKINNED static and CASCADE and CLIP_PLANES specialized: two vertex programs and one pixel
program in the app, with 8 combinations of their constants, in place of Ep201's 320 vertex and 272 pixel stage files
of the slice. Its pixel stage is a cascade's depth clamp per pixel, the slice's
`mcsm/depth_clamp.frag`. The effect has no other pixel stage: the maps hold depth only and none of the 672 shipped
pixel stages discards. The sweep (`$MCSM_DATA/evidence/shaders/c4/`: `scripts/fold_sweep.py`, `sweep-all-crcs.log`)
takes the vertex stage of every shipped SceneShadowMap program at quality 0, 768 over the 20 CRCs of the five packs,
translated as the slicer translates it, a cascade's depth-clamped and compares the position, the clip distances and
the clamped depth. The 12 CRCs whose position reads no material value pass in all 224 stages of the keys without
MESH_SHADOW_DEPTH2, at a worst difference of 1.2e-7. The other 8 add an offset of the material's to the world
position or move it by a wave and their stages fail as they must. MESH_SHADOW_DEPTH2, a depth of the squared
distance, changes the depth of every key that has it and no draw of ours asks for it or for
MESH_SHADOW_OUTPUT_COLOR. 15 of 15 mutations fail the sweep (`mutations.log`). The builder draws the effect for the
shadow draws that no pass draws pulled, a local light's map and the cascades' culled casters (indirect), where the
slice's program has only the clip planes, the cascade and compute skinning and its vertex stage reads no material
block (`shadow_effect.dart`). Each of the 8 moving CRCs reads a material block there. 8 CRCs whose position is the
plain one also read a block there, for the pixel stage's coordinates and keep the slice's program.
The plans of the five acceptance moments from this tree, with the builder before and after the change, replay in a
player of this tree byte for byte alike in all 509 targets (`plans/`, `replays.log`, `replay_compare.txt`). The
effect takes 488 of the 492 draws of the local lights' maps at the treasure room's 30 s and 148 of 148 at Ep201's
381 s and 32 of the cascades' 63 draws at Ep201's 300 s and 380 of 453 at 381 s; the other cascade draws are the
pulled rows. Ep201's 300 s draws no local light's map. The replay bench at Ep201 300 s gives a GPU p50 of 5.31 and
5.33 ms against 5.29 and 5.31 ms before (`bench.log`). The cinematic shadows draw ScenePreZ, whose plain programs are
depth only like the shadows'; C5's pre-Z draws them. Not checked: Vulkan, D1 (no S1 code changed) and a
build with `constants: defines`.
The pulled passes, done in step C5 (decision of the design's "Pulled forms"): an effect that a pulled pass draws
declares the static feature PULLED, whose form reads the vertex, the rows and the cascade of its cluster
(`bodies/pulled.glsl`), the pulled passes find that form by the id of its form at 0 (`FramePrograms.pulled`) and
prismarine's pulled path specializes it with the draw's constants (prismarine `shadersC5`, af1cd55). The cascades'
rows draw `depth/shadow` in that form where the program is the effect's. The G-buffer is `depth/gbuffer`, SceneGBuffer
for a material whose programs read no value of the material, with SKINNED, OUTPUT_DEPTH and PULLED static: the view's
normal in the exe's spheremap form and the motion in the G-buffer's texel and the linear depth in a second target. The
builder takes it where neither stage of the slice's program reads a material block or a texture and its vertex stage
reads the position and the normal alone (`gbuffer_effect.dart`); such a program has no alpha to test, whatever its
key's ALPHA_TEST and VAR_ALPHA. The sweep (`$MCSM_DATA/evidence/shaders/c5/`: `scripts/fold_sweep.py` with nested
static features resolved, `sweep.log`) takes SceneGBuffer's 384 shipped stages at quality 0 over its 20 CRCs and
SceneShadowMap's 768 again. All 32 stages of the one CRC whose stages read no material, `bacd97ed15ee32ce`, pass
exactly, at a worst difference of 0. The others read the material's texture transform, its alpha or a vertex offset
and fail as they must. SceneShadowMap passes in the 224 stages of C4. 16 of 16 mutations of the G-buffer effect fail
the sweep (`mutations-gbuffer.log`). The pulled forms compile in all 12 combinations. The sweep cannot draw a pulled
form: its check is the replays. The plans of the five acceptance moments from this tree before the change, with the
rows and with the G-buffer, replay in a player of this tree byte for byte alike in all 509 targets
(`replaysA.log`, `replaysB.log`). The first form of the pulled shadow read `Instance.baseVertex` before the pull and
moved the cascades of four moments by whole tiles, which these replays caught. The effect takes 18 of the 31 rows at
every moment but Ep201's 381 s and 53 of 73 there. It takes 153 to 180 of the G-buffer's 166 to 193 draws in the treasure room
and 171 of 184 and 1,105 of 1,216 at Ep201's 300 and 381 s. The player of this tree over the treasure room's route to
45 s logs no warning (`route_tr.log`). The replay bench at Ep201 300 s ran on a loaded Mac (load 22 to 27) and gives a
GPU p50 of 6.91 and 6.49 ms against 5.71 and 7.24 ms before (`bench.log`), within its noise and no answer to the 0.1
ms bar. Not checked: Vulkan, D1 (no S1 code changed), a build with `constants: defines` and the bench on a quiet
machine or the RTX.
Left for the depth passes:
- The vertex form in the description. A material whose depth programs move its vertices needs its vertex function
  in `MCSM_material` (the design's "Program counts"). It enters the description with C5's other data changes in one
  format step with its migration. The rows that keep the slice's program, 13 to 20 a moment, read a material block
  in their vertex stage.
- Pre-Z, the G-buffer's alpha and the linear depth. Their pixel stages test the material's alpha: the base texture's
  alpha at its transformed coordinates, times the opacity and the vertex colour's alpha, less the cutoff, or the
  difference of two values alone. Their vertex stages add the same offset as the shadows. In Ep201's slice ScenePreZ
  has 21 vertex and 14 pixel stage files over 17 CRCs, all of whose pixel stages discard, SceneGBuffer 40 and 40
  over 16 CRCs, 28 discarding and SceneForceLinearDepth 57 and 57 over 47 CRCs, 24 discarding. Their fold needs the
  alpha fields of C5's standard block and the custom vertex form. It is done with C5, where the G-buffer's alpha and
  pre-Z are drawn and the linear depth is left. The G-buffer's discarding programs are the 13 to 111 draws of each
  moment that keep the slice's.
- G-buffer lines and the toon outline. No draw of ours takes SceneGBufferLines or SceneToonOutline2 (step A1 counted
  none and the S2 builder has no such pass). They are not folded, as ParticleForceLinearDepth in C3 is not.
- For step E1: the slice's SceneShadowMap and SceneGBuffer programs stay for the materials that read their block or a
  texture in those passes.

**C5. Mesh folded.** `mesh_clustered` with the light model and the lighting model specialized, the surface flags as
flag bits, standard and custom surfaces; the cook's custom-surface programs per episode in place of the merged
programs. Check: the A/B sweep at every shipped key with the most used surface and every surface at one key per light
model; plan replays within the D1 standard; A1 frames against the exe as good as `main`; the replay bench on the Mac
and the RTX (GPU p50 within 0.1 ms of `main` at Ep201 300 s and 381 s and the treasure room at 30 s); the switch
holds of perf.md's Ep205 route no longer than on `main`.
Done in part: the pulled forms of the app's effects and the depth passes that read no value of the material (C4's
text above), the standard block, the G-buffer's alpha form, the depth programs' data in format 2, the G-buffer's
alpha form drawn and pre-Z.
- The standard block. `bodies/standard_block.glsl` lays out the values that the standard surface and the depth
  passes' alpha read: the base colour with the opacity, the specular colour with the gloss, the emissive colour with
  the environment's intensity, the cutoff, normal scale and glow, the field bits and UV sets and an affine transform
  per texture field in the exe's order of terms. `standardBlock` (mcsm_look `standard_block.dart`) fills it from
  `LookMaterial` and a test keeps the two layouts equal. The block has the exe's name BufferMaterialBase, which the
  pulled passes pack into their material rows and a pulled form reads it from those rows. A values function runs on
  the CPU (`ValuesProgram`, the design's "Fields that agents override", decided here): each GLSL step as the
  pre-shader interpreter's step of the same form. A test over 3,000 random byte code programs printed by
  `preShaderGlsl` gives the interpreter's bits in every lane and 3 of 5 mutations of the evaluator fail it (the
  other two change nothing that the printed forms can reach). Over the migrated treasure room and Ep201
  (`$MCSM_DATA/evidence/shaders/c5b/`: `check_values.log`, `scripts/check_values.dart`) every one of the 1,044 and
  14,313 standard materials makes a block and the 2,725 and 29,317 fields that their values functions set equal
  their glTF values bit for bit. The reader takes `alphaFromBase` and a blended material's own cutoff.
- The G-buffer's alpha form. `depth/gbuffer` has the static ALPHA: the vertex stage passes the base texture's
  coordinates, TEXCOORD0 through the instance's and the material's transforms as the shipped stages order their
  terms and the opacity, the cutoff, the field bits and a pulled draw's texture layer. The pixel stage tests the base
  alpha times the opacity less the cutoff in one fused step, or the opacity less the cutoff, at or below zero, as the
  shipped stages do. The pixel stage declares PULLED for the pulled form's texture array. All 48 stage forms compile
  for Metal and Vulkan (`compile-gbuffer.log`). The sweep of SceneGBuffer's 384 shipped stages, with the sweep's
  static features resolved in `#if` expressions too (`scripts/fold_sweep.py`), gives the plain forms' results of
  before, 88 good and 296 bad (`sweep-gbuffer.log`) and the plans of the five acceptance moments from this tree are
  those of the tree before it (`plans/base`, `plans/alpha`). No draw takes the form yet.
- The census of the alpha. Of the 20 shipped SceneGBuffer CRCs, the alpha of the discarding stages is the opacity
  less the cutoff as one value (2 CRCs), the base alpha times the opacity less the cutoff in one fused step (5), the
  base alpha less the cutoff (3), the base alpha times the opacity and then the vertex colour's alpha (3), the base
  alpha at coordinates that move with the material time (2) and one pixel-art cut. A standard material never takes
  the vertex colour's alpha: the classifier makes a surface with vertex colours custom. Every standard material of the
  two overlays draws its base from UV set 0 without a rotation.

- The depth programs' data in format 2. The fields that the depth passes' fold reads go into the same refresh of
  the materials as B4's (decision of this step: the branch lands once and the owner's game folder, still at format 1,
  is migrated once). The writer takes them from the material's depth CRC of its blend class, the CRC that pre-Z, the
  G-buffer and the shadow share, at the plain key (`material_vertex.dart`). A material whose world position there reads
  a value of the material or a time has the vertex function `surfaces/<hash>.glsl#vertex_<hash>`: the steps of the
  translated stage that the position reads, with the material's scalars as the members of its block and the
  pre-shaders as local values. A material without one reads its block in a depth vertex stage only for the base
  texture's transform, which tells the two reads apart. `alphaFromVertexColor` marks a depth test that reads a varying
  filled from the vertex colour's alpha. The cloth's `lobePower` is the scalar that the main pass's programs read as
  `LOBE_POWER`. `conversions` gives each overridden member's conversion of an agent's value, `gamma` or `power`,
  which `standardValues` applies (`convertedParameter`). The schema doc and the design have the fields. The checks ran
  on APFS clones of the treehouse, the treasure room, Ep201 and the seasons (`$MCSM_DATA/evidence/shaders/c5c/`):
  `mcsm game update --migrations-only` migrated the three episodes (`game_update.log`), `game check --files` read
  every file whole (`game_check.log`), every `MCSM_material` passes the schema (`schema.log`), the values functions
  give their glTF fields bit for bit as before (`check_values.log`) and the plans of the five acceptance moments are
  byte for byte the base plans (`plans_format.log`). Every material of the 8 moving depth CRCs has a vertex function,
  261 in the treasure room and 860 in Ep201, in 3 files that compile with the effects' blocks (`compile_vertex.log`,
  `depth_census.log`). 7 of Ep201's 7 cloth materials have a lobe power. 1,313 and 14,400 materials have
  conversions, all `gamma`. No material of the two overlays has `alphaFromVertexColor`: CRC `9f6fcda45d7dab5c`, whose
  test reads the vertex colour's alpha and which the detection finds, is the alpha-test class of two QTE meshes whose
  own class is the blended one. Not checked: D1 (no S1 writer changed), Ep202 to Ep205, the female overlays, a
  vertex function against the shipped stages (its sweep comes with the custom vertex form), a skinned key's vertex
  stage (the function reads the bind pose's position) and a blend class that an instance's blend mode takes at run
  time, whose depth CRC can differ from the material's own class's.

- The G-buffer's alpha form drawn. `gBufferEffect`'s builder gives the form with ALPHA to a standard material that
  does not move its vertices and tests its base texture's alpha at the first UV set against its cutoff, where the
  slice's program reads the material's blocks, the position, the normal and the first UV set and tests one material
  input that holds the base texture (`gbuffer_effect.dart`, `mesh_draw_standard.dart`). The draw binds the standard
  block under BufferMaterialBase and that input, with its sampler and an agent's swap, as Sampler_sMaterialInput0. The
  block is made from the description and its values function over the agent's values of the members with runtime
  names, kept and dropped with the material's buffers and bound by role while they animate (`drawStandard`). The
  pulled G-buffer packs it into its material rows from the draw. The pulled form reads the rows at the instance
  row's offsets in words, which its first form read at four times their place. A material whose UV transform an agent
  moves keeps the slice's program (decision of this step): the description does not give a transform's runtime names
  and the block would hold the material's own transform. The sweep (`$MCSM_DATA/evidence/shaders/c5d/`:
  `scripts/fold_sweep.py`, `sweep-gbuffer.log`) takes a harness form of the effect for a shipped program whose pixel
  stage tests the base alpha times the opacity less the cutoff in one fused step or the base alpha less the cutoff and
  whose vertex stage takes the material's transform in the exe's order of terms or none. The harness form fills the
  standard block from the shipped blocks at the words that the stage reads, the opacity at 1 for the second test, maps
  the varyings by semantic and makes the pixel stage's `alphaValues` from the block by the vertex stage's own
  expression. All 112 stages of the 6 CRCs of that form pass, the pixel stages exactly and the vertex stages at a worst
  of 1.8e-7 in the base coordinates. SceneGBuffer gives 200 good and 184 bad. 13 of 13 mutations of the alpha form
  fail the sweep (`mutations-alpha.log`). Over the migrated Ep201 the blocks of the 19 materials that take the form,
  all of CRC `dffd5260dc26ccc6`, hold the words that the shipped stages read from the material's buffers bit for bit,
  with their own values and with an agent that gives every runtime parameter a value of its own
  (`check_alpha.log`). The treasure room has none: its two materials of `85d7d400a83bacd6` move their transform with
  an agent's value, which the same check found. Ten QTE prompts there have no base texture. The plans of the five
  acceptance moments are byte for byte `c5b/plans/base`, as no draw of those moments takes the form (the 19 materials
  are Beacon Town's outskirts, the sea temple's ocean and the mountain mattes, which the two routes do not open), and
  the player of this tree over the treasure room's route to 45 s logs the lines of C5's run and no other
  (`route_tr.log`). Not checked: a frame that draws the form, recorded or pulled, Vulkan, the bench and a build with
  `constants: defines`.
- Pre-Z. `depth/prez` is ScenePreZ for a material whose pre-Z programs read none of its values, the position alone
  without a pixel stage, with SKINNED static. Its form with ALPHA is the G-buffer's alpha form for pre-Z, whose
  target takes the alpha as the exe's. The builder takes it as the G-buffer's (`prez_effect.dart`, `_depthDraw`):
  the plain form for a program without a pixel stage whose vertex stage reads no block of the material and the
  position alone, the alpha form for the same materials and programs as the G-buffer's. The pre-Z stages of the
  alpha form's CRCs read the same words of the material's buffers as their G-buffer stages. The sweep
  (`sweep-prez.log`) gives the 8 vertex stages of ScenePreZ's 64 whose position reads no value of the material and
  the 28 stages of the 6 CRCs of the alpha form exact, the alpha form's base coordinates too. 10 of 10 mutations fail
  it (`mutations-prez.log`). The plans of the five acceptance moments (`plans/prez`) differ from the base plans in
  the pre-Z draws alone, every one of which the plain form takes: 39, 33 and 32 in the treasure room at 12, 30 and
  50 s and 19 and 3 at Ep201's 300 and 381 s, the cinematic shadows' draws and at 381 s one depth pre-draw of a
  mesh with `Render 3D Alpha` in the main pass. The base plans and these replay in a player of this tree byte for
  byte alike in all 509 targets (`replays_prez.log`). Not checked: Vulkan and the bench.
- The local lights' start instances. `depth/shadow` declares the cascades' start instances in every form and reads
  them in its cascade form alone. A local light's map has none and each caster's draw by the effect logged `no
  texture sBufferStartInstance`, 356, 488 and 275 lines in the treasure room's plans at 12, 30 and 50 s and 148 at
  Ep201's 381 s. Its draws now mark them not read (`local_shadow_passes.dart`). The plans of this tree log none
  and replay as `c5b/plans/base` in a player of this tree byte for byte in all 509 targets
  (`$MCSM_DATA/evidence/shaders/c5e/`: `plans/fix`, `replays_fix.log`). The player over the treasure room's route
  to 45 s with the snapshot shadow logs no such line and no warning (`route_tr.log`).
- The snapshot shadow on the migrated clones. The player found its shadow in the repository of its working
  directory. Started from the main checkout, it ran that checkout's shadow, built from `main`, which reads the
  meshes' stored streams as `_S2_` and fails in `MeshStreams._header` on the format 2 names `_STORED_`. The shadow of
  this tree replays the treasure room's route on the clone and writes its snapshots and the main checkout's fails
  at the same place (`shadow_direct.log`, `shadow_direct_main_checkout.log`). The fix is format-free and is on the
  branch `fix-shadow-robust` from `main`: the player takes the shadow of the tree that holds its executable, the
  shadow refuses an overlay of a format it does not read and a shadow that fails or ends stops the run's snapshots
  with one log line while the sim goes on (runtime.md).
- The G-buffer's alpha for the materials that kept the slice's program. A texture field whose coordinates read the
  six scalars of a UV transform that agents move, as the exe writes them, gives the transform's parts and runtime
  names (`MCSM_material.transform` on the texture info, the schema doc's "Moved texture transforms"), a field of
  format 2's refresh of the materials. The standard block holds the exe's transform of the parts, each the agent's
  value under its runtime name or the material's own (`movedTransform`). A base input that holds no texture reads
  the engine's black (`LookMaterial.emptyBase`), whose one texel makes its coordinates irrelevant. Over the clones
  migrated with this writer (`game_update.log`), 124 texture fields of Ep201 and 63 of the treasure room give a
  moved transform, each within the schema (`moved_census.log`). All 12 of the treasure room's materials of the alpha
  form's CRCs take the form, 2 by their moved transform and 10 QTE prompts by their empty base and 41 of Ep201's
  45, the other 4 being custom surfaces. Their blocks hold the words that the shipped stages read from the
  material's buffers bit for bit, with their own values and with an agent that gives every runtime parameter and
  transform part a value of its own (`check_alpha.log`). The plans of the five acceptance moments (`plans/alpha`)
  are those of `plans/fix` but at Ep201's 381 s, which draws 35 recorded draws in the form, Beacon Town's mattes and
  the fire blocks. They replay in all 101 targets byte for byte as the slice's programs (`replays_alpha.log`,
  `e381_alpha_form_backbuffer.png`). The player over the treasure room's route to 45 s and over Ep201's route from
  361 s to 385 s logs no renderer line (`route_tr_alpha.log`, `route_e381.log`). Not checked: a pulled draw of the
  form, Vulkan, the bench, Ep202 to Ep205 and the coordinates that a parameter with a runtime name feeds through a
  pre-shader, which have no runtime form in the description (no material of the alpha form has them).

- `mesh_clustered` with the standard surface. `mesh/mesh_clustered.vert` and `.frag` are the slicer's Mesh effect over
  the standard block (`bodies/standard_surface.glsl`, `bodies/mesh_light.glsl`, the design's "The clustered mesh
  effect"): SKINNED, PULLED, GLOW and the mesh's streams TANGENT, UV1, LIGHTMAP and ENLIGHTEN static, the light model
  (LGT_TEXTURE, ENV_LIGHTING, CIN_LIGHTING, ENV_KEY_LIGHT, ENL_TEXTURE, LINE_DEPTH) and SHADING specialized, the
  field bits and the block's draw word read per draw. The block gains the coordinate slots, the draw word and the
  cloth's lobe power (`standard_block.dart`) and format 2's refresh of the materials gains `twoSidedLighting`, the
  flip of a back face's normal, which no other field gives. The builder's choice (`clustered_effect.dart`,
  `_clusteredDraw`) takes the key of the slice's program and the description, binds the material's inputs that hold
  the description's textures by role and, without a rig, the rig's block as zeros. All 1,920 forms compile for
  Metal. The sweep (`$MCSM_DATA/evidence/shaders/c5m/`: `scripts/mesh_dump.dart`, `scripts/mesh_sweep.py`,
  `sweep.log`, `sweep-rerun.log`, `sweep-summary.txt`) takes 2,977 pairs of Ep201's 80 standard CRCs, one key per
  light model, skinning and line depth and every key of the interior, against the slice's programs with a harness
  form that fills the block from the programs' material blocks through the material's binding: every stage passes
  but the vertex stages of the three CRCs with a vertex function, which keep the slice's programs and the 64 pairs
  of `3b3e62e86bdb7a80`, `74fe3aeb9772542f` and `aed1f73d0c7ea538`, whose two transforms of one slot the harness
  does not map. 31 of 33 mutations fail it
  (`mutations-mesh.log`); a normalised normal's mutation cannot, as the harness feeds unit normals and water's has no
  standard material in Ep201. The plans of the five acceptance moments (`plans/clustered`) draw 98, 39 and 93 draws
  of the treasure room at 12, 30 and 50 s and 42 and 824 of Ep201 at 300 and 381 s by the effect and 9, 7, 10, 6 and
  343 keep the slice's Mesh programs. Against `c5e`'s plans (`plans/base`), replayed in a player of this tree, they
  differ in the HDR target in 34, 13, 7, 16 and 9 isolated pixels by one unit of R11G11B10's last mantissa bit and in
  the backbuffer in 23, 12, 4, 4 and 6 pixels by at most 5 levels at one pixel and 1 or 2 elsewhere
  (`replays_clustered.log`, `tr12_backbuffer_1062_888.png`). They are the rounding of the clustered lights' sum, which
  the folded program's compile orders otherwise: in the sweep's interior pair at ENV_LIGHTING and ENV_KEY_LIGHT,
  whose worst is 3.4e-7, the stages are equal bit for bit with the environment lights' term at zero and keep the
  difference with the shadows or the key light at zero (`probe.sh`). One pixel of the treasure room at 12 s moves by 5
  levels, the others by 1 or 2: invisible. Neither the place of the UV transform (a replay with it in the pixel stage
  differs in the same 34 pixels) nor the alpha test (one fused step as the slice's compile takes it, the same
  targets, `replays_fused.log`, `sweep-alpha-test.log`) changes them. The player over the treasure room's route to
  45 s logs no warning (`route_tr.log`). The replay bench of Ep201 at 381 s on the Mac first gave a record p50 1.1 to
  1.3 ms longer than the base plans': a pulled pass binds every resource that a program declares once per bucket, and
  the effect declared the resources of every light model. With the lightmap, Enlighten, the environment lights, the
  rig and the line depth static, the light varyings only in the forms that read them and the pixel stage's block read
  without its transforms, the record p50 is 6.35 and 6.38 ms against 6.03 and 6.16 (`progs/bench3-*.log`) and the
  GPU p50 6.71 and 6.69 against 6.38 and 6.36: the main pass takes 1.95 ms against 1.63 (`progs/parts-*.log`,
  `MCSM_REPLAY_PARTS`), 0.15 ms of it the normal map's path that every standard draw carries behind its field bit
  (`progs/expA*.log`, the effect without it). The replays of these plans (`plans/static`) differ from the base as
  before (`replays_static.log`) and a sample of the sweep passes (`sweep-static-sample.log`).

- `mesh_clustered`'s cost. The normal, specular and emissive maps and the environment are specialized features
  (NORMAL_MAP, SPECULAR_MAP, EMISSIVE_MAP, ENVIRONMENT), the vertex stage reads the mesh's tangents only for a normal
  map and a pulled stage reads a transform's rows from the material row where it needs them in place of loading the
  ten rows per vertex. With these the main pass at Ep201's 381 s took the GPU time of the merged programs, though no
  draw of the effect there has a normal map and the record stayed 0.3 ms longer. A pulled pass binds every input
  that a form declares once per bucket and the unread inputs of the three maps with their samplers were 0.25 ms of
  it: the main pass has 301 buckets with the effect as with the merged programs (`PRISMARINE_RENDER_TRACE`,
  `trace-*.log`) and a form without those inputs recorded 0.05 ms over the base (`benchB.log`). The static MAPS
  declares them (decided in this step, the design's "The clustered mesh effect"). It doubles the effect's pixel
  forms to 256 and the app's effects grow from 7.8 to 13 MB. The replay bench on the Mac
  (`$MCSM_DATA/evidence/shaders/c5n/`: `bench2.log`, three rounds, load 7 to 14) gives at Ep201's 381 s a GPU p50 of
  6.28 ms against 6.31 to 6.33 and a record p50 of 5.95 to 6.03 against 6.17 to 6.21, at 300 s 5.22 to 5.23 against
  5.25 to 5.26 and 1.04 to 1.07 against 1.06 to 1.08 and in the treasure room at 30 s 6.04 to 6.08 against 6.00 to
  6.03 and 1.41 to 1.47 against 1.38 to 1.44. On the workstation's RTX under Vulkan (`rtx/logs/series.txt`) the GPU
  p50 is equal at the three moments, 2.62, 2.25 against 2.26 and 2.46 against 2.45. The record p50 there is 15.07
  against 14.61 at 381 s, in overlapping rounds and 3.26 against 3.12 at tr30, beside another agent's Wine oracle
  at 240 % of the CPU. Those runs replace the one draw of `post/depth_reduce`'s NEXT form in both plans, which the
  Linux player cannot draw (a crash in the NVIDIA driver, fixed on main apart). The full sweep of Ep201's 2,977 pairs
  with these forms passes in all 5,826 stages (`sweep-half1.log`, `sweep-half2.log`); the 64 pairs that the harness
  skips are those of `3b3e62e86bdb7a80`, `74fe3aeb9772542f` and `aed1f73d0c7ea538`, whose two transforms of one slot
  it does not map. The three foliage CRCs' vertex stages are the material's vertex function's and keep the slice's
  programs. 37 of 39 mutations fail it, five of them of the new features (`mutations-mesh.log`, and
  `mutations-extra.log` for the cloth's lobe power, Enlighten's occlusion, the clamp and the flip of a back face over
  pairs that reach them); the normalised normal's and water's cannot, as before. The plans of the five moments (`plans/maps`) replay as the effect's before, against the base in the same
  bytes of the same targets (`replays_maps.log`). The effect's choice of a draw allocates nothing on a kept frame's
  path, which the alloc lint had counted. Every form of the effect's vertex stage and the shadow's skinned form
  declare only the uniform blocks that they read: the Vulkan form of an unread block keeps a dynamic uniform buffer
  in the pipeline's layout that the draw does not bind, which crashed NVIDIA's driver in 66 forms of this step. The
  player's build hook fails on a cooked Vulkan form that declares a block it does not read
  (`hook/unread_blocks.dart`). The plans of the five moments from this tree (`plans/head`) replay on the Mac as the
  effect's before against the base (`after_routes.log`) and on the RTX without an error (`rtx/logs3/`).
- Ep202 to Ep205 and ep205_female on migrated clones. `mcsm game update --migrations-only` takes them to format 2 with
  this branch's writer (`game_update5.log`); the treehouse, the treasure room and Ep201 were migrated by the same
  writer. `game check --files` reads 750,002 files with none damaged (`game_check.log`), every `MCSM_material` of the
  five passes the schema (`schema.log`) and the values functions give their glTF fields bit for bit in 47,573
  standard materials, each with a block (`check_values.log`). The five have the same three vertex function files as
  Ep201. The player of this tree over a minute of an owner's route in each (`routes/`, `scripts/route_eps.sh`) runs
  to its end with no renderer line. Its first run stopped the sim in Ep202's beacon town rebuilt: the workers'
  cut mesh heads (`_headsJob` of `material_runtime_props.dart`) left out the documents' textures and images, which a
  format 2 description's texture infos index. Not checked: Ep205's switch holds against `main`.

- `mesh_clustered`'s record on the RTX. On a quiet workstation (no Windows VM, load 0.4 to 0.7), six rounds of the
  replay bench at Ep201's 381 s alternating the base plans and this tree's give a record p50 of 7.92 ms against 7.97
  and a GPU p50 of 3.65 against 3.63 (`$MCSM_DATA/evidence/shaders/c5o/rtx/logs4/series5.txt`). An earlier series
  with a build VM at load 2 to 5 gives 2.00 against 2.00 in the treasure room at 30 s and 1.50 against 1.48 at Ep201's
  300 s (`series.txt`). The run before, beside a Wine oracle at 240 % of the CPU, had given 0.47 ms more.
- The custom surfaces' UV functions in format 2. A custom surface file holds `uv_<hash>` and `uv1_<hash>`, the Mesh
  vertex stage's TEXCOORD0 and TEXCOORD1 from its `surfaceUv` and `surfaceUv1`, over the vertex's UV sets 0 to 2 and
  its colour with the material's scalars as members of the block (decided in this step, the extension doc). In 16
  of Ep201's 27 surface files they are the material's own, such as UV set 1 in place of 0 or a transform of its
  members, which the description did not hold. The treasure room and Ep201 were cloned again and migrated with this
  writer (`game_update_dev.log`): all 27 of Ep201's surface files have `uv_` and 8 have `uv1_` and the materials
  keep their classes, 14,313 standard and 623 custom.
- The library forms of `mesh_clustered`. `mesh_clustered.vert` and `.frag` have the library parts behind
  `MESH_LIBRARY` (the design's "The clustered mesh effect"). The 96 app forms compared, a quarter of them, compile to
  the same Metal source as before. The cook's generator (`library_mesh.dart`, `library_cook.dart`, `cook_programs.dart`)
  reads the episode's materials with a custom surface or a vertex function, groups their entries by the form's
  statics and streams at the keys of the main pass's CRC of the material's own class and writes the forms recorded
  and pulled with `shaders/library.json`. Over the migrated Ep201 the 331 forms of its 28 entries compile for Metal
  (`compile_library_ep201.log`). The SPIR-V of 5 forms of one unlit surface at skinned keys has an unread block,
  `LightAmbient` and `Object`, which the compile drops with the surface's zero albedo (`unread_library_ep201.log`):
  a Vulkan pipeline of such a form needs prismarine's patch 0040 or the cook's refusal of the form. The library sweep
  (`scripts/library_dump.dart`, `scripts/library_sweep.py`, `sweep-library.log`, `sweep-library-rerun.log`) takes the
  27 CRCs of Ep201's custom surfaces at one key per light model, skinning and line depth, 838 pairs, against the
  slice's programs with a harness form whose block takes the slice program's words by the members' scalars. The
  dump makes each surface again from the slice's body with unnamed members and all 27 equal their files but for the
  names. 1,552 of 1,676 stages pass, the vertex stages exactly. The others: the 16 vertex stages of the one surface
  whose UV function reads UV set 2, which the cook refuses; 2 pixel stages of an unlit surface at skinned keys at a
  worst of 1.1e-3; and 106 pixel stages of the three water surfaces (`dielectric`, `reflects`, `normal`; CRCs
  `5ccbdcd4b05bc2bb`, `a91206d772b6741a`, `f3fb37db983be86a`), which differ in about 400 of 2 million values by up to
  0.02. No standard material of Ep201 is water, so these are the first sweep of `SHADING` 4.

- Ep205's switch holds against `main` on the RTX. Both players built from their trees on prismarine7 and four
  rounds of the owner's route from 570 to 1000 s, the last two starting with this tree
  (`$MCSM_DATA/evidence/shaders/c5p/holds/split.txt`, a quiet workstation without a VM). In ms, this tree against
  main in rounds 3 and 4: the restore in Beacon Town 2,100 and 2,167 against 2,617 and 2,667, the tower 583 and 792
  against 602 and 583, the tower prison 466 and 483 against 428 and 433, the tower office 783 and 750 against 716 and
  633. The sum of the four holds is 3,932 and 4,192 against 4,363 and 4,316. Round 1's restore of 8,167 on main was the
  cold cache of its first run. The prison and the office hold 40 to 117 ms longer in every round: their record time is
  45 and 140 ms against 28 and 57, while this tree makes 8 and 24 pipeline states there and main none. The effect's
  forms, specialized per material, first appear in those scenes, while main made 2,410 states of its merged programs
  at the restore against this tree's 491. The runner makes pipeline states ahead on Metal only
  (prismarine_render's `_Warm.statesOn`), so on Vulkan a form's first draw makes its state in the frame. The fix is in
  prismarine: states made ahead on Vulkan, or the effect's forms of a scene's coming draws listed with the restore.
- The water surfaces' difference in the library sweep is the order of the compile's roundings
  ([KD-look-library-fast-math-order](../../known-differences/KD-look-library-fast-math-order.md)). Compiled without fast
  math (`$MCSM_DATA/evidence/shaders/c5p/`: `scripts/fold_diff_math.swift`, `scripts/safe_math_check.sh`,
  `safe-math.log`), the 106 water stages and the unlit surface's 2 are equal in 92 and within 3e-7 in the others. With
  the mapped normal held flat (`scripts/probe.sh`), the water pair `5ccbdcd4b05bc2bb/q0.s0000000000110.d10000220`
  falls from 130 values over 1e-4 to 7: the rounding of the normal map's coordinates, which move with the scene's
  time, reaches the specular lobe of a high gloss.
- UV set 2 in the library forms. The shipped vertex stages of `fd6dcc1e7f754026` read TEXCOORD2 as the vertex's third
  UV set into their second coordinates, so the cook takes it in place of refusing: the static `UV2` of the form key,
  `LIBRARY_UV2` with its input after the colour and `RawPoolUV2` in a pulled form. The surface's 32 stages pass the
  library sweep (`sweep-uv2.log`).
- The library index and the cooked forms. The form key is one function of mcsm_look (`libraryForm`,
  `libraryFormKey` of `library_form.dart`) for the cook and the builder. `shaders/library.json` holds every entry of
  the episode with its index, the layout of its rows, its custom surface's samplers and what it reads of the vertex
  and each form with its entries, the rows that its stages declare, its texture inputs and frame textures. A
  dispatcher switches on the entry's index in the episode. The cook writes each form flat (`glsl_flatten.dart`): the
  bodies and the library in place, the conditionals resolved and the colour and UV2 inputs literal, as the shader
  index reads a program's interface from its declarations as they stand. Before, a pulled form's record listed the
  standard surface's five inputs, which a library draw does not bind and the pulled passes refused every library
  draw. The library's samplers are `s11` on, after mesh_clustered's own. `mesh_clustered` includes the library as
  `bodies/library.glsl`, an empty body of the app, as the app's cook expands every include before it drops the lines
  of an `#ifdef`; the include of a missing file had failed the app's build. The writer gives a member or a sampler
  whose name would be a word of GLSL a `p` before it: Ep205's parameter `Texture` was the sampler `texture`, which
  hid GLSL's `texture()` and which the cook refused. Ep205 and its female overlay were migrated again for it. Over
  the clones the library stages bundle with none failed, 438 in the treasure room and 662, 566, 470 and 590 in Ep201
  to Ep204 and 620 in Ep205 and its female overlay (`cook3.log`, `cook4.log`). The six clones of the treehouse, Ep202 to
  Ep205 and Ep205's female overlay, cloned again from the live folder and migrated with this branch's writer
  (`game_update.log`, `game_update_ep205.log`), read every file with none damaged in `game check --files`
  (`game_check.log`, `game_check_2.log`), pass the schema with 0 errors (`schema.log`, `schema_2.log`) and give the
  values functions' fields bit for bit with every standard material's block (`check_values.log`,
  `check_values_2.log`).
- The builder's library draw. `libraryDraw` (`library_effect.dart`) finds the form for the draw's key and mesh from the
  cooked index with its records from the cooked programs, the draw word holds the entry's index from bit 16,
  `BufferMaterialMain` holds the entry's rows from `MCSM_material.parameters` with the agent's values by runtime name
  and conversion (`libraryBlock`), a custom surface's samplers bind the inputs that hold their textures and the player's
  assets find the forms in the cooked programs, unpulled and pulled. The first replays drew the clouds of Ep201 at 381 s
  black and the treasure room's light shafts at 30 s fainter. The cause was the forms' records: the shader index reads a
  cooked program's interface from its source (`shaderRecordFromSource`), which left out the specialization constants,
  the runner made each library pipeline without constants and every library draw took SHADING 0, unlit and without the
  key light. An unlit cloud is its emissive colour, zero, at its full alpha. The record now holds the constants. A
  second cause showed in a replay with the library's pulled forms switched off, a build of ours for the check: an
  unpulled form declared its rows as `data[LIBRARY_ROWS]`, the index took the exe's layout of the block and the draw
  bound too few rows. The cook writes the count literally and checks each unpulled form's rows and its colour and UV set
  2 inputs as the index reads them (`library_cook_test.dart`). The plans of the five moments
  (`$MCSM_DATA/evidence/shaders/c5q/`: `plans/library`, 9, 5, 9, 5 and 65 library draws) replay pulled and unpulled as
  the effect's plans before (`plans/head`) byte for byte in all 509 targets, but for two pixels of the HDR target at
  Ep201's 381 s, which differ by one unit of the last bit of red on the foliage (`sbs_e381_head_library_fixed.png`,
  `sbs_e381_pixel_1688_794.png`, `sbs_tr30_shafts_head_library_fixed.png`), the library forms' rounding
  ([KD-look-library-fast-math-order](../../known-differences/KD-look-library-fast-math-order.md)). 10 of 10 mutations of
  the block filler, the record's constants and the cook's literal declarations fail their tests
  (`mutations-library.log`). `mcsm cook --programs` lists every refused entry and every program that did not compile and
  fails on the latter. With prismarine7's patch 0040 a form whose Vulkan stage declares a block that it does not read
  draws as it should and the cook takes it. On the workstation's RTX under Vulkan, a player of this tree on prismarine7
  replays the library plans as the effect's plans byte for byte in all 509 targets, Ep201's 381 s too, with no error
  (`rtx/logs5/`). The replay bench of the library plans against the effect's plans before, three rounds on the Mac (load
  2.7 to 8.5, `bench/`, `bench.log`), gives a GPU p50 of 6.26 to 6.27 ms against 6.25 to 6.26 at Ep201's 381 s, 5.16 to
  5.17 against 5.16 to 5.17 at 300 s and 6.04 to 6.05 against 6.03 to 6.05 in the treasure room at 30 s and a record p50
  of 6.04 to 6.08 against 6.09 to 6.15, 1.01 to 1.03 against 1.02 to 1.05 and 1.40 to 1.45 against 1.42 to 1.44. On the
  RTX (a quiet workstation, load 0.4 to 2.8, no VM, `rtx/logs6/`, `rtx/logs6b.out`) the GPU p50 at 381 s is 3.78 to 4.02
  ms against 3.63 to 4.08 in five rounds, medians 3.81 and 3.75 and the record p50 7.76 to 8.09 against 7.84 to 8.14,
  medians 7.87 and 8.09; at 300 s and in the treasure room the two are equal to 0.03 ms. One run of 36 there failed to
  unpack the app's Frame bundle and exited, the runs around it with the same player did not. Every clone cooks again
  with this branch with no program failed (`cook5*.log`, `cook_fix_*.log`) and the player of this tree over a stretch of
  an owner's route in the treasure room, Ep201 to Ep205 and Ep205's female overlay runs to its end with no renderer line
  (`routes/`, `routes.log`).

- The linear depth. Three agents of S2 write it, the menu's beacon `obj_beaconBeaconTownMenu` (`adv_keyArt201`) and the
  window panes `obj_cabinWindowsAdminCabin` and `obj_cabinWindowsAdminCabinB` of Ep204's Admin Cabin, the only agents
  whose scene sets `Force Write Linear Depth`. Their materials' pass type 7 takes two CRCs, `56e5fc0c9859f6b6` and
  `83eea4363f40a1cb`, whose stages read one material input and the object's block: the base texture's alpha at the first
  UV set through the instance's transform, times the object's alpha. `depth/linear_depth` is that program with SKINNED
  static (`linear_depth_effect.dart`) and the builder takes it for a key with compute skinning and the dynamic bits
  ALPHA_TEST, VAR_ALPHA and VAR_OUTPUT_DEPTH alone whose stages read no more than that, binding the input as
  `Sampler_sMaterialInput0`. The sweep (`$MCSM_DATA/evidence/shaders/c5q/`: `scripts/fold_sweep.py`,
  `sweep-linear-data.log`) passes in all 48 stages of the two CRCs, the pixel stages exactly and the vertex stages at a
  worst of 2.4e-7 and over all 680 shipped keys (`sweep-linear.log`) the 40 keys of the four CRCs whose interface the
  builder takes pass and the others, which read the material's values, fail as they must. 9 of 10 mutations fail it
  (`mutations-linear.log`); a change of the depth's second byte's scale by 2e-5 stays under the sweep's bar of 1e-3 for
  a pixel stage. The Admin Cabin's plans from the owner's route 20261121-225338 at 1780, 1800 and 1850 s draw one, two
  and one window panes by the effect and replay byte for byte as the plans with the slice's programs in all 330 targets
  (`plans/cabin_linear`, `plans/cabin_base`, `replays_cabin.log`, `sbs_ac1800_alpha_mesh_depth_base_linear.png`). Not
  checked: the menu's beacon, which no route of ours shows, a skinned key and Vulkan.
  For step E1: no draw of S2 takes the slice's SceneForceLinearDepth programs any more.

Left: the prison's and the office's pipeline states on Vulkan (above), in prismarine. The material with a custom
surface and a vertex function at a skinned key, `9a5ac4db4d446c9a|5822aba46c949198`, takes the skinned form of its
vertex function in E1.

## D: S1

**D1. S1's effects in the framework.** `mesh_four_lights` with its outline and depth forms, S1's glow, depth of
field, SMAA, shadow filter and occlusion as effects of the folder, built into the app; S1's material classification
writing the glTF fields of B2. Check: D1 byte-identical; the S1 corpus moments' plan replays byte-identical; an S1
episode's cook compiles no program.
Done: S1's 50 programs are effects of the app's folder and an S1 episode's cook compiles none. `mesh/mesh_four_lights`
is the main pass, its vertex stage with SKINNED static and its pixel stage with the material's blend BLEND static (0
opaque, 1 add, 2 alpha blend); `mesh/outline_hull` is the toon outline with SKINNED. The view depth, the casters, the
occlusion and the three glow mask stages are effects whose pixel stages pair with mesh_four_lights' vertex stage, and
the post passes (the RGBM glow chain, the depth of field, SMAA 2.7, FXAA, the resolve and the occlusion's filter) draw
over `post/screen_ndc.vert` (look.md "Code"). The stages are written in pulled form, as S1's mesh draws draw only
pulled: no PULLED feature, the rows and pools read by `bodies/scene/pulled_vertex.glsl`. flutter_scene's GLSL moved
from `shaders/scene/` to `effects/bodies/scene/`, without its debug views, PBR and morph files, which no S1 program
reads. The pulled passes' culling kernels of both seasons are `compute/pulled_cull` and `pulled_cull_cascades`,
which `FramePrograms` gives under the runner's ids. `mcsm cook --programs` on an S1 slice removes the programs of
earlier cooks and format 2's step recooks the programs of both seasons for it and for S2's library forms. S1's
material classification already writes the glTF fields (B4).
Rulings: BLEND is static, not specialized. The opaque form writes the sample mask (alpha to coverage) and reads the
occlusion texture and the others do neither, an interface change, which the tier rule makes static; as a constant the
blended forms would declare a sample mask output that they do not write. The unused forms go: the
`UnskinnedDepthVertex` stages, the depth-normal and shadow surfaces and the blend-with-depth-write pixel stage, the
same text as the alpha blend's. A program's declaration under `#if BLEND == 0` is read by prismarine's record parser
as present in every form, which listed the occlusion texture in the blended forms; the effect guards declarations by
`#if !BLEND`. The debug views' DebugViewInfo block, under an `#ifdef` that the parser does not resolve, made the first
build's records list a block that no program binds and every pulled draw failed; the body leaves the views out.
Checks (`$MCSM_DATA/evidence/shaders/d1/`): the Metal source of every form equals the old cook's program of the
treehouse for 31 of 33 pairs with SSA names made the same (`scripts/compare_bundles.dart`, `compare_programs.log`);
`depth/view_depth` and `mesh/glow_mask` differ in a never-run keep-alive term and an unused declaration. The Vulkan
SPIR-V differs in ids and binding numbers, which the runner takes from reflection. D1 on the clone's treehouse is
identical, with the old programs in the slice and after the cook removed them (`d1run2`, `d1run3`). The plans of
Ep101's and Ep107's corpus routes A at 240 and 1200 s from this tree and from the base tree replay byte for byte alike
in all 31 or 32 targets (`plans/`, `replay_compare.txt`, `replay_compare_cooked.txt`,
`sbs_ep107_1200_backbuffer_base_d1.png`). The cook of the treehouse, Ep101 and Ep107 compiles no program and removes
65 files of each (`cook_*.log`). C5's plans of the S2 acceptance moments replay in a player of this tree as in the
base tree's player byte for byte in all 509 targets, with the culling kernels from the app (`replays_s2.log`). The
alloc lint's counts fell.
Not checked: Vulkan frames of S1 (the RTX), the speed of S1 on either machine, Ep102 to Ep108 and the female overlays.

## E: migration and clean-up

**E1. The shaders migration.** Format steps for S2 (`refresh` of `shaders`, `recook` of `programs`) and S1
(`recook` of `programs`), `breaks: true`; the per-key program path, the merged programs' cook, the pass-CRC
program choice and the old material records with their reader removed. Check: `mcsm game update` on copies of
Ep201, Ep201's female overlay and the treehouse; `game check`; the player over each S2 episode's dump route without
a warning; the freed space per episode recorded.

Done: every S2 draw takes an effect of the app or a library form of the episode's cook and no slice holds a program.
- The census. `route_plan --refusals=<file>` lists every mesh draw made anew that no effect draws, by pass type, CRC
  and the first test of the effects' choice that it fails (`mesh_draw_refusal.dart`). Over the long owner routes of the
  treasure room, Ep201 to Ep205 and Ep205's female overlay, with frames built a second before every 15 s
  (`$MCSM_DATA/evidence/shaders/e1/census/`, `summary_before.txt`), the draws made anew that took a slice program were
  the main pass of materials whose texture an agent swaps (9,350: the characters' outfits and mouths, CRC
  `6254f51fdbda0d47` and others), the shadow maps (4,725) and the G-buffer and pre-Z (1,348) of the materials with a
  vertex function (the foliage's wind, the menus' offsets), the main pass of custom surfaces whose UV transform agents
  move (3,134: water, lava, beams, the dialog's mouse), custom surfaces at skinned keys (1,611), the shadow maps of
  materials that read their block only for coordinates (899), materials left without a surface where a UV function read
  a pre-shader value (140), empty texture inputs past the base (133), custom surfaces that discard in the G-buffer and
  pre-Z (76) and standard materials with a moved transform that the old descriptions lacked (33).
- The folds. The shadow map takes `depth/shadow` for any material without a vertex function: the 12 shipped CRCs whose
  position reads no value of the material passed C4's sweep in all 224 stages and the stages that read a block do so
  for coordinates that no shipped pixel stage reads. A texture field binds the input whose texture an agent overrides
  under the field's runtime name, else the lowest input with its own texture (`_fieldInput`). An empty normal,
  specular or emissive input is a field that samples the empty input's black at the first UV set and an empty normal
  map keeps its scale (`normalScale`). A material with a vertex function draws its depth passes by library forms of
  `depth/shadow`, `depth/gbuffer` and `depth/prez` (`DepthLibrary/`, `bodies/depth_library.glsl`), unpulled and pulled
  and a custom surface that discards draws its G-buffer and pre-Z by such a form that runs the surface over its texture
  inputs (`bodies/depth_surface_vertex.glsl`, `depth_surface_pixel.glsl`). The description gains a custom surface's
  moved transforms (`MCSM_material.transforms`, each member's half of the transform made from its parts with the
  agents' values), UV functions that read pre-shader values (the values first) and a vertex function's skinned form
  (`vertexSkinned_<hash>`, from the depth programs at the skinned key), which takes the entry
  `9a5ac4db4d446c9a|5822aba46c949198` and every custom surface at a skinned key. The writer's moved transforms of
  standard materials already were in the writer: the clones migrated before it lacked them.
- The rulings. The G-buffer's, pre-Z's and the linear depth's forms are chosen by the description
  (`depthPlain`, `gBufferAlphaMaterial`): a material without a surface of its own (`translated`) draws the plain form
  in the opaque blend class and no form in the others, which no draw of the census asks for. The program key stays the
  exe's choice among the slice's keys (`shaders/keys.json`), its family fallback and the main pass's order by the
  key's program name included, which keeps every plan of the census byte for byte: the CRC stays in the keys and the
  material records, which the design's last step removes with a key choice of its own and its proof.
- The removal. The builder draws no slice program; a draw that no effect takes draws nothing and logs `no effect draws
  pass <type>` with its test. The slicer writes `shaders/keys.json` beside `buffers.glsl` and drops the translated
  programs after the materials stage; the cook writes the library forms alone and the merged and pulled slice
  programs, their generators, the slice's own programs and their tests went. The runner's empty pixel stage and
  stencil copies are the app's `Frame/` programs. S2's format step refreshes `materials` and `shaders` and recooks the
  programs, S1's refreshes `materials` and recooks; a refresh slices each part into a folder of its own (the shaders
  part had overwritten the materials part's meshes) and a shaders refresh replaces the folder whole.
- The checks. The plans of the five acceptance moments from the fold's tree draw no slice program at all
  (`plans/v2`) and in a player of the fold they replay as the base tree's plans on the same clones byte for byte in
  the treasure room at 30 s and Ep201 at 300 s and in the treasure room at 12 and 50 s and Ep201 at 381 s in up to
  8,519 bytes of the cascades' moments, by 9 to 12 units of 65,535 and in 1 to 3 pixels of the frame by one level
  (`plans/replay_*.log`, `sbs_e381_base_fold_crop.png`), the order of the library forms' roundings
  ([KD-look-library-fast-math-order](../../known-differences/KD-look-library-fast-math-order.md)). The plans of this
  tree with the slice's programs gone from the builder are byte for byte the fold's, JSON and blocks (`plans/v3`).
  The E1 tree's plans of the same moments on the clones that it migrated are the fold's but for the names of two
  depth library forms, whose key gained the surface's statics, with every block byte for byte
  (`plans/v4`, `plan_norm_v3_v4.txt`). In the E1 player they replay as the fold's plans in the fold's player on the
  fold's clones byte for byte in all 509 targets on the Mac (`compare_v2fold_v4e1.txt`) and on the RTX under Vulkan
  with this tree's player (`rtx/logs11/`; one of the ten runs failed to unpack the app's Frame bundle as in C5 and
  passed again).
- The census after E1 (`census/e1/`, `summary_after.txt`): over the same routes and frames (4, 149, 338, 422, 202, 255
  and 41) no draw takes no effect and no run logs `no effect draws`, against 69 to 4,819 draws made anew per route
  before.
- The gate of the migrated game folder (`$MCSM_DATA/evidence/refusals/`). The landing gate against a copy of the
  whole game folder migrated in a container without impellerc lost the dialog timer's bar and the struggle QTE's
  prompt. The cook wrote the library forms without their bundles and exited 0, so the cooked cache was not whole,
  `SliceAssets.library` was null and every library draw was refused, its reason given as `moved` for any material
  whose transform agents move. The cook now fails without impellerc and on a refused entry, and it reads a surface
  through the overlay's chain, as the season's balance moves the shared surfaces into the season (a recook after the
  balance refused every entry). The refusal names the missing index first. `tool/refusal_census.dart` lists every
  scene of an overlay whole (hidden agents and the UI scenes) through the warm-up and `route_plan --refusals` lists
  each scene as it opens. Before, on the copy: 177 to 4,696 refused draws per S2 overlay, all of them library draws
  without an index. After a recook of the eleven S2 overlays: none in 186 to 94,568 draws listed per overlay, once a
  standard material whose fields sample no texture of their own draws although an agent moves its transform (Ep201's
  and Ep202's miner mouth `skM1_miner201A_mouthSH`, 4 and 1 draws, its base input empty). `refusals_data_test`
  fails on a refused draw of the treasure room's and Ep201's scenes.
- The migration. All nine S2 overlays of the clones (the treasure room, Ep201 to Ep205, Ep201's and Ep205's female
  overlays) and the treehouse go from format 1 to 2 with this tree; each episode's cook writes 470 to 780 MeshLibrary
  and 54 to 78 DepthLibrary forms with none refused or failed, in 18 to 89 s on the Mac (`remigrate_e1.log`). The 15
  S1 overlays, Ep102 to Ep108 and the eight female overlays, migrate too (`remigrate_s1.log`) and so does Ep201's
  female overlay at format 1 with the fold's tools (`remigrate_fold.log`). `game check --files` reads every file of
  both sets whole with none damaged (448,573 and 391,389 files, `check_*.log`).
- The freed space of the overlays migrated without their season (`--slice`; `sizes_s2.txt`, `sizes_s1.txt`): an S2
  episode's two archives fall from 0.9 to 1.6 GB to 0.35 to 0.71 GB, 553 to 843 MB less (the treasure room 395 MB).
  Its shaders fall from 757 MB of slice programs and 289 MB of cooked ones (Ep201, unpacked) to 1 MB of keys and
  101 MB of library forms. A materials refresh writes every mesh of the episode into its overlay (4,692 in Ep101
  against 250, 8,492 in Ep201 against 346), which without the season's step stays there: an S1 overlay grew by 27 to
  50 MB.
- The base folders (`$MCSM_DATA/evidence/shaders/e2/`). A migration of the whole game folder ends with each season's
  step after its episodes, which balances the season (`game_balance.dart`): each unit goes to the season in the version
  most of its episodes hold and an episode keeps only what differs. The season's archive is then written again with
  the new versions in place of format 1's (`ToolWork.balance`). On APFS clones of the live `s1`, Ep101, its female
  overlay and Ep102, the step moved 8,309 units to the season and dropped 23,880 episodes' copies; the overlays end 25,
  27 and 13 MB smaller than at format 1 and `s1.zip` 8 MB larger (`sizes_base_s1.txt`). On clones of `s2`, Ep201,
  its female overlay and the treasure room it moved 10,008 units and dropped 21,062 copies: Ep201 falls from 1,174 to
  425 MB, its female overlay from 1,215 to 467 MB, the treasure room from 470 to 65 MB and `s2.zip` grows by 3 MB
  (`sizes_base_s2.txt`). Both seasons end packed, without a loose file. In both runs the balance wrote the season's
  archive itself, as a new version left a path out; the pack after it is for a migration where none does. The balance
  of a folder of three episodes also moves the units whose version those three share against the version of the live
  season, which counts its sixteen S1 and eleven S2 overlays (670 in S1 and 341 in S2 went back into an episode as its
  own copy); a migration of the whole folder counts every episode. A run stopped during Ep101's female refresh and again during the season's balance resumed from its
  journal and ended with the same files, entry for entry (`manifest_s1_once.txt.gz`, `manifest_s1_resumed.txt.gz`). The
  order holds: the episodes, then the season. `game check --files` reads all 207,876 and 153,286 files whole with none
  damaged (`check_s1.log`, `check_s2.log`). The values check and the schema of each `MCSM_material` pass with no
  difference and no error over S1's overlays and its season (14,968 standard materials in `s1`) and over the view of
  each S2 overlay, which takes the season's files too (14,313, 14,316 and 1,044 standard materials;
  `values_s2view.log`, `schema_s2view.log`). The player of this tree runs the stretches of the corpus routes A of
  Ep101, its female overlay and Ep102 (`routes_base_s1/`) and of the owner's routes of Ep201, its female overlay and
  the treasure room (`routes_base_s2/`) with no renderer line and the same game lines as e1's runs.
- The cooked batches. `route_plan --programs` follows the folded runner's choice of pulled forms (`CookedChoice`: an
  episode's library form by its `.pulled` form of the cooked folder, a program of the app by its form with `PULLED`
  at 1) and counts every draw whose vertex stage reads the lightmap or Enlighten coordinates (TEXCOORD4, TEXCOORD5),
  drawn pulled or by record with the reason. Over every frame of the owner's long routes of the eight S2 overlays of
  the clones (the treasure room, Ep201 to Ep205 and the female overlays of Ep201 and Ep205; Ep201's route for its
  female overlay), built from each route's start (`lit/`, `scripts/lit.sh`, `lit_summary.txt`), 1,776,763
  frames draw 157,322,045 such draws, every one pulled from a cooked batch and none by record. The tally's first form
  looked for a texture outside a scene's arrays in the episode's own files alone and counted 9,395 of Ep202's forest
  draws and 610,294 of Ep205's as record draws (`lit/*_before_texture_fix.*`); the runner's assets find such a texture
  through the overlays beneath, the season's among them. The tally does so now.
- The routes. The player of this tree over a stretch of an owner's route of each S2 overlay of the clones, Ep201's
  female overlay too (`routes_s2/`), over stretches of the corpus routes A of Ep102 to Ep108 and the eight S1 female
  overlays at 240 to 300 s and 1,200 to 1,230 s (`routes_s1/`) and over the RTX's stretches of the treasure room and
  Ep201 (`rtx/logs11/`) logs no renderer line but one: a font page drawn before its load ended, once at Ep101's female
  overlay at 1,200 s and not in two runs more, as main's player does with another font on the RTX.
- The record parser. prismarine 67c1f7f (main 084361e52, this branch rebased on it) resolves a program's conditionals as
  impellerc does. 44 records of the app's effects change, all unpulled `mesh/mesh_clustered` vertex forms
  (`records/records_diff.txt`): `BufferObject` leaves the SKINNED and TANGENT forms without ENLIGHTEN and the Enlighten
  and lightmap coordinates (TEXCOORD4, TEXCOORD5) of the ENLIGHTEN and LIGHTMAP forms take their real locations and
  names. A pulled pass draws the pulled forms, whose records did not change; the old records came through only in a draw
  that the pulled pass refuses (a skinned mesh, a batch not cooked) and there the engine refuses a layout whose
  attribute name the stage lacks, with a line that no run of this step logged (routes, replays, census). A census of the
  draws of the 44 forms over the long routes (`census/records2/`, `forms_summary.txt`) finds 18,239 draws of ten
  LIGHTMAP and ENLIGHTEN forms, all of static meshes and none of a skinned form; the census cannot tell a cooked batch,
  which the routes' stretches and replays only sample. The player with the new records replays the E1 plans as before
  byte for byte in all 509 targets (`compare_v4_records.txt`). The library forms' records are made from their text when
  the player loads them, with the parser of the player; the treasure room and Ep201 cooked again with the rebased tree
  give the same bundles and texts that differ only in the G-buffer's header comment (`records/cook_*.log`).
  prismarine's cook kept the old records as current (`effects_generated/cook.json`), until that file was removed.
- The speed (`bench.log`, `scripts/bench_e1.sh`, three rounds on the Mac under the measure lock, load 2.3 to 3.3): the
  E1 plans in the E1 player against the base tree's plans in the base player give a GPU p50 of 5.29 to 5.30 ms against
  5.29 at Ep201's 300 s, 6.34 to 6.36 against 6.34 to 6.37 at 381 s and 6.11 to 6.12 against 6.10 to 6.13 in the
  treasure room at 30 s and a record p50 of 1.01 to 1.03 against 1.00 to 1.02, 5.95 to 6.07 against 5.93 to 6.01 and
  1.38 to 1.41 against 1.37 to 1.39. S1's plans of D1 at Ep101's and Ep107's 1,200 s give a GPU p50 of 5.70 to 5.71
  against 5.72 and 7.10 to 7.11 against 7.09 to 7.11 and a record p50 of 0.79 to 0.80 against 0.80 to 0.81 and 2.93
  against 2.88 to 2.93. On the RTX under Vulkan (five rounds, a quiet workstation, load 0.4 to 1.3, no VM, the base
  tree's player against this tree's, `rtx/logs12/`, `rtx/bench_e1*.out`) the GPU p50 is 1.70 to 1.71 ms on both sides at
  300 s and 1.91 to 1.92 in the treasure room; at 381 s it moves between rounds on both sides (2.58 to 12.38 against
  2.89 to 12.64, medians 3.85 and 3.79, one round of about 12 ms on each side). The record p50 medians are 1.47 and
  1.48, 7.76 and 7.76 and 2.00 and 1.95.

**E2. The oracle slice mode.** `mcsm slice --oracle-shaders` writes the translated permutations of an episode into a
folder of its own for the A/B sweep; the full sweep of the season's 20,626 distinct stages in runs under an hour.
Check: the full sweep's report in the design; no shipped file reads a CRC.

Done. `mcsm slice --oracle-shaders=<dir>` moves the slice's programs and its list of the stages that are not
native into `<dir>/<slice>/shaders/` after the materials stage has read their bodies and the slice keeps `keys.json`
and `buffers.glsl` (`slice_materials.dart` `_translatedOut`). On the Mac `--only=shaders` with it ran in 177 to 303 s
for Ep201 to Ep205 and wrote 27,220 to 38,467 files each (`$MCSM_DATA/evidence/shaders/e2/oracle.out`).
The full sweep ran on the Mac's GPU (`$MCSM_DATA/evidence/shaders/e2/`, notes "The full sweep"; the classes, the
reruns and the fix in `e2b/`). Its harnesses (`fold_diff.swift`, `fold_cdiff.swift`) are Metal programs that bind by
the names of the Metal source impellerc makes. A form for the RTX's Vulkan would be a new harness that needs its own
proof before its verdicts count. The two sides:
- The effects (`fold_sweep.py` with `forms.dart`). Its oracle is the pack's translation of each program that a slice
  keeps (`oracle_pack.dart`). The oracle mode holds the slicer's native forms of some engine effects in place of
  their translation. Those fail against the folded kernels where the translation passes: EVSM Blur0's 32 and
  Blur1_V's 6 stages. Only the effects with a folded form are swept: an effect that no draw takes or that one of the
  app's `Frame/` programs stands for has none (`sweep_queue.py` asks `fold_sweep.py`'s `folded`).
- mesh_clustered (`mesh_sweep.py`) and the library forms (`library_sweep.py`). Their oracle is the slice's own Mesh
  program from the oracle mode, through an overlay of the oracle's programs on the migrated clone (`mesh_dump.dart`,
  `library_dump.dart`).
Over the five episodes the queue holds 3,322 distinct stages of the effects of 11,650 that the slices keep, 5,379
distinct mesh_clustered pairs of 14,250 and 1,675 library pairs of 4,258, an item taken once by its contents, in eight
chunks of at most 40 estimated minutes (`sweep_chunks.tsv`). `sweep_run.sh` runs the chunks one after another under the
heavy lock, waits while a player runs and keeps a result per chunk. The eight chunks took 3,619 s of the sweep's own
time, 234 to 835 s each. The verdicts (`slice-shaders-next/sweep/queue/<chunk>/sweep.log`, the tables in
`e2b/notes.md`):
- The effects: 2,401 of 3,322 stages pass. The 921 others are in classes that C3 to C5 recorded. Particle's 584 vertex
  stages differ over 1e-6 in an output other than the position, as C3 found against the pack: the fog of 504 by up
  to 2.5e-4, the 48 over 1e-4 all with 3D rotation. The lit colour, the next frame's cell and the soft depth of the
  others differ by up to 1.13e-6 and the position passes at 1e-6 in every stage. FX_SMAA_BlendWeight's pixel stage
  differs on 328 of 2,097,152 values (worst 0.136), the residual of the slice's own SMAA 2.7 program that C3 found and
  that the folded effect equals. 336 depth stages fail against the plain depth forms for reasons that keep the plain
  forms out of their draws (`classify_depth.py` over `depth_choice.dart`'s census of the builder's choice for every
  material of the nine S2 overlays of the clones): 128 SceneShadowMap keys with `MESH_SHADOW_DEPTH2`, which no draw
  sets; 56 SceneShadowMap, 28 G-buffer and 8 pre-Z stages of CRCs whose materials all have a vertex function and draw
  the depth library forms (4 of the G-buffer's are a pixel text that the alpha form's CRC `dffd5260dc26ccc6` shares,
  whose own program passes with the alpha form); 106 SceneForceLinearDepth stages of CRCs that no draw takes (the agents
  with `Force Write Linear Depth` are the menu's beacon and the Admin Cabin's two windows, `linear_depth_keys.txt`,
  whose CRC `56e5fc0c9859f6b6` passes); 10 G-buffer and pre-Z stages of the alpha-test class of three blended materials
  (`5f4dc1f60274fd1f`, `9f6fcda45d7dab5c`, `d05aee76a6afc2f8`: Ep202's aurora, the QTE circle, Ep203's maze tile), a
  class that only the material's blend key on an agent selects. No scene or prop sets one other than to the material's
  own mode (`runtime_blend_keys.txt`).
- The library forms: 3,162 of 3,350 stages pass. 162 pixel stages of four water and two unlit surfaces are the order of
  fast math ([KD-look-library-fast-math-order](../../known-differences/KD-look-library-fast-math-order.md)): compiled
  without it, 150 are equal bit for bit and 12 within 3.2e-7 (`safe_summary.txt`). The other 26 were a real
  difference. The sheen of Ep203's and Ep204's cloth surface `3b25c5d2861d1b57` sets its colour only in the programs
  that read its lobe power, those with direct light, which the surface file keeps as `#ifdef LOBE_POWER`. No form
  defined it and the library drew that cloth without specular light. The cook now turns the guard into a test of the
  form's `LIBRARY_LOBE`, which mesh_clustered sets for the ENV_LIGHTING, ENV_KEY_LIGHT and CIN_LIGHTING forms
  (eaa73ff6c). All 32 of its pairs pass after it (`fix_3b25_ep203.log`) and the dump of Ep203's other 683 pairs is
  the same as before. Cooked again with it, Ep201's Metal and Vulkan bundles are the same byte for byte and Ep203's
  differ only in the 23 bundles of each backend that hold a form with that surface (`cook_diff_*.txt`).
- mesh_clustered: 10,598 stages pass and none fails. The harness skipped 80 pairs of three CRCs (`3b3e62e86bdb7a80`,
  `74fe3aeb9772542f`, `aed1f73d0c7ea538`), whose base and emissive textures read the first UV set through two
  transforms of the pixel stage. Its block filled one coordinate slot per UV set. The effect gives such fields two
  slots (`standardBlock`), and the harness now does too (`e2b/scripts/mesh_sweep2.py`). The 160 stages pass, a
  mutation that samples every field at the first slot fails all 80 pixel stages and chunk 5's other pairs give the
  same verdicts as before.
Not checked: a sweep side for the depth library forms and the vertex functions; the plan replays of E1 drew them
against the slice's translated programs at the five moments, equal byte for byte but in the cascades' 9 to 12 units
of 65,535. Vulkan has no harness. Ruling: the CRC stays in `shaders/keys.json` and the material records (E1's
rulings). "No shipped file reads a CRC" is not met; it goes with the key choice of our own and its proof.
**E3. The numbers.** S2's conversion of one episode and of the season timed on the Mac and the workstation, the
app's size, the GPU and switch-hold checks of C5 again. Check: the design's cost table filled with measured values;
goals.md's two goals closed into decisions.md and the area docs; one corpus run for the whole effort.

Done but for the corpus run, which follows the landing. The design's cost table holds the measured conversion, the
migration of a whole folder and the run time (E1's bench, this step's holds). goals.md's two shader goals are in
decisions.md ("One shader set", "Conversion in minutes") and the area docs.
- Ep205's switch holds on the RTX (`$MCSM_DATA/evidence/shaders/e2/`, workstation `holds3/` to `holds6/`; the owner's
  run 20261122-174522 from 570 to 1,000 s; main 084361e52 on its format 1 folder against this tree, alternating with
  this tree first, both on prismarine 67c1f7f with its Vulkan states made ahead). Before the fix, in three rounds this
  tree held the restore at 570 s 2,233 to 2,276 ms against main's 2,617 to 2,717, the tower 600 to 666 against 516 to
  583, the tower prison 433 to 450 against 400 to 433 and the tower office 683 to 1,066 against 616 to 633. It loaded
  34 meshes, 6 textures and 54 pipelines in the tower's frame and 5, 3 and 24 in the office's, where main loads one
  texture and one pipeline. The cause: prismarine's runner makes a draw ready ahead of its frame (`FrameRunner.prepare`
  and the warm-ups of a coming scene) only when both its stages have a library in their records. The records of the
  app's programs had no build. Every draw of an effect skipped the prepare and loaded its pipeline, mesh and
  textures in the frame that first recorded it, such as the tower's lightmapped meshes and its lightmap atlases. The
  records now carry a bundled build (`FramePrograms.builtIn`). With it no switch loads more in its frame than main's:
  the tower one texture and one pipeline, the prison and the office nothing. On a folder that the season's step
  balanced as the live migration does (`holds6/`, the first round cold after the folder's copy) the warm rounds hold
  the restore 2,650 to 2,683 ms against 2,650 to 2,717, the tower 551 to 583 against 583 to 676 and the prison 403 to
  416 against 383 to 466. The office stayed slower, 816 ms against 633 to 733, and 750 to 916 against 600 to 650 on
  e1's clones (`holds4/`, `holds5/`; the tables in `rtx_holds.txt`). Its frames load nothing. The cause was a listing
  in its hold (`$MCSM_DATA/evidence/officehold/`): the office's open predicts Beacon Town, and the quiet after a switch,
  in which no background warm-up lists, began only when the hold's warm-up started after the hosts synced. The frames
  in between listed Beacon Town on the build isolate, one message of 140 to 373 ms about 210 ms into the hold, on
  main too and longer on this tree. Its collections stopped the sim's open ticks and fell inside the first plan's
  build (14 to 71 ms of pauses there on this tree, 0 to 6 on main), and when the sim reached the drawable frame
  early the first plan waited for it. Headless, the builders cost the same (AOT `route_plan`: the office's first
  plan 41 to 81 ms against 50 to 70), and neither the old space's state before the switch nor the hold's young
  allocation orders the holds. The quiet now starts when the game's frame with the switch is applied
  (`RenderHost.switchAsked`): the office holds 633 ms against main's 666 to 683 at a load of about 2,
  and 1,150 to 1,165 against 1,116 to 2,024 at a load of 4 to 16, the pairs run back to back on the RTX. On the Mac
  (two rounds under the measure lock, a busy machine at a load of 4 to 11, `mac_holds.txt`) this tree holds the restore 2,076 to 2,240 ms against 2,202 to
  2,890, the tower 418 to 423 against 444 to 894, the prison 352 to 383 against 335 to 474 and the office 535 to 582
  against 557 to 624. The D1 reference stays identical with this tree's player, as with E1's (`d1_*.log`).
- The corpus run follows the landing.

**Landing.** The branch lands as one range with the one live migration at 0.2.0 (the owner, 2026-12-04). The
coordinator gates the range, then migrates an APFS clone of the live game folder with `mcsm game update` without
`--slice`. Each season's step then follows its episodes: S2's materials and shaders and S1's materials are refreshed
in every overlay, the programs recooked, each season balanced and its archive written again. The writes of `s1.zip`
and `s2.zip` (5.8 and 9.6 GB) need that much free disk while they run. `game check --files` and a route stretch of a
few overlays of each season check the clone before it takes the live folder's place. The folder before it stays
until the owner has played on the new one. The corpus run of the whole effort follows the landing.
