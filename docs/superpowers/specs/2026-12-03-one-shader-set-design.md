# One shader set for both seasons

## Goal

Two goals of the engine work meet in S2's shaders, both done and recorded in [decisions](../../memory/decisions.md)
("One shader set", "Conversion in minutes"). "One set of shaders for both
seasons" folds S2's precompiled permutations back into effects written once with their features as flags, proven
against the translated permutations by differential tests and makes S1's hand-ported programs the S1 effect set of
the same framework. "Conversion in minutes, not hours" needs the same change: an S2 episode compiles about 35,000
program stages today and making the whole game took 8.5 hours on the workstation's Ryzen 7 5800X, most of it S2's
shader bundles ([production design](2026-12-03-production-design.md)).

The owner added a third part on 2026-12-03: each converted glTF material refers to its effect and its feature flags
and carries its parameters in glTF, with standard KHR extensions where they fit, one extension of ours for the rest
and textures as glTF textures. The renderer builds its pipelines from the glTF material and the effect, with no side
file of custom material data (decisions.md, "Graphics in native, editable formats").

This design measures what the packs and the slices hold, then sets the effect framework, the glTF material, the
tests, the costs at conversion and at run time, the migration of existing game folders and the order of work. The
steps are in [the plan](2026-12-03-one-shader-set-plan.md).

It continues the [native graphics design](2026-11-07-s2-native-graphics-design.md). Every S2 effect is our own GLSL
already (`packages/mcsm_convert/lib/effects/`), every material's surface is generated from its translated shader
(`surface_gen.dart`) and the main pass draws merged programs ([one-builder spec](2026-11-24-one-builder.md) G1).
The permutation structure is what remains: the slicer writes and compiles one program per key of the exe's packs.

## Measurements

The scripts are in `$MCSM_DATA/evidence/shaders/scripts/` and their results in `out/` there. They read the S2 install
and the live game folder of 2026-12-03 and write only into a scratch data root.

### The packs

The five packs hold 158,711 distinct program keys (effect, static and dynamic features, material CRC, quality) and
68,852 distinct shaders by DXBC checksum: 65,010 pixel, 3,715 vertex, 125 compute and 2 geometry shaders. 172 of the
exe's 186 effects have programs. At quality 0, the only quality the port ships, 41,973 keys remain
(`pack_census.dart`, `out/pack_census.json`).

| Effect | Programs | At quality 0 | Material CRCs | Shaders | Feature bits that vary |
|---|---|---|---|---|---|
| Mesh | 114,848 | 33,088 | 303 | 65,641 | static SKINNING_ON, SKINNING_COMPUTE, LGT_TEXTURE, ALLOW_HBAO; dynamic MESH_SPECULAR_ENVIRONMENT, ENV_LIGHTING, CIN_LIGHTING, ENV_KEY_LIGHT, ENV_KEY_LIGHT_SHADOW, ENV_LIGHT_2X, ENV_LIGHT_3X, ENL_TEXTURE, GLOW_OUTPUT, GBUFFER_OUTPUT, VAR_LINEAR_DEPTH_FETCH, VAR_LINE_DEPTH_ALPHA_TEST |
| Particle | 23,040 | 2,560 | 1 | 784 | static SOFT_DEPTH_TEST and 7 particle bits; dynamic ENV_LIGHTING, ENV_LIGHT_2X, ENV_LIGHT_3X, ALPHA_TEST, VAR_OUTPUT_DEPTH, VAR_LINEAR_DEPTH_FETCH, VAR_DEBUG |
| FX_PostColor | 9,600 | 3,200 | 1 | 1,474 | 17 static post bits (levels, radial blur, five tonemaps, vignette tint, eight depth of field forms, bokeh) |
| SceneForceLinearDepth | 2,720 | 680 | 74 | 66 | skinning; ALPHA_TEST, VAR_ALPHA, VAR_OUTPUT_DEPTH |
| SceneGBufferLines | 2,336 | 584 | 73 | 110 | ALPHA_TEST, VAR_ALPHA, VAR_OUTPUT_DEPTH |
| SceneShadowMap | 1,920 | 768 | 20 | 218 | skinning; VAR_CAMERA_CLIP_PLANES, MESH_SHADOW_CASCADE, MESH_SHADOW_DEPTH2, MESH_SHADOW_OUTPUT_COLOR, ALPHA_TEST |
| ParticleForceLinearDepth | 1,920 | 320 | 1 | 56 | 7 particle bits; ALPHA_TEST, VAR_OUTPUT_DEPTH, VAR_LINEAR_DEPTH_FETCH |
| SceneGBuffer | 768 | 192 | 20 | 116 | skinning; ALPHA_TEST, VAR_ALPHA, VAR_OUTPUT_DEPTH |
| The other 164 effects | 1 to 224 each | | 1 to 21 | | HBAO qualities, glow widths, EVSM blur forms, line options |

### What an episode compiles

An episode's `shaders/` holds every program its meshes can draw at quality 0 ([s2/shaders](../../formats/s2/shaders.md)
"What a slice ships"). A stage file is the translated declarations of its program, the defines of its key and an
include of its native body: the material's pre-shader values and surface with the whole Mesh framework
(`slice_census.dart`, `out/slice_census.json`). The cook adds the main pass's merged programs and the pulled depth
passes in `cooked/shaders/`.

| Overlay | Slice stage files | Distinct by text | Cook stage files | Distinct by text | Mesh CRCs | Metal and Vulkan bundles |
|---|---|---|---|---|---|---|
| Ep201 | 30,190 | 10,503 | 4,829 | 2,543 | 154 | 426 and 167 MB |
| Ep202 | 28,058 | 9,388 | 5,013 | 2,615 | 139 | 385 and 150 MB |
| Ep203 | 26,494 | 8,729 | 4,603 | 2,417 | 130 | 357 and 138 MB |
| Ep204 | 28,770 | 9,904 | 4,813 | 2,544 | 138 | 398 and 155 MB |
| Ep205 | 37,652 | 14,208 | 5,951 | 3,167 | 201 | 558 and 222 MB |
| The season | 151,164 | 20,626 | 25,209 | 7,864 | 301 | 2.96 GB |

- In Ep201 Mesh is 18,850 stage files (62 %), FX_PostColor 6,400 (21 %), Particle 2,560, ParticleForceLinearDepth
  640, SceneShadowMap 592 and the other 141 effects 1,148.
- FX_PostColor's 3,200 programs share one vertex stage and have 768 pixel stages. Particle's 1,280 programs have 164
  distinct stages.
- Each female overlay ships the same stage files as its episode, byte for byte. Its compiles come from the cache.
- The shard cache keeps a shard of 25 entries by their names and texts. Of the 6,657 shards the five episodes
  compiled, 4,299 differ: a material CRC that one episode adds moves every later shard of its effect. A cache by stage
  text would compile 20,626 stages for the season, a seventh of the 151,164.
- Mesh over the season: 301 CRCs and 240 feature keys. The bits that vary are SKINNING_COMPUTE, LGT_TEXTURE,
  MESH_SPECULAR_ENVIRONMENT, ENV_LIGHTING, CIN_LIGHTING, ENV_KEY_LIGHT, ENL_TEXTURE and VAR_LINE_DEPTH_ALPHA_TEST.
  ALLOW_HBAO is set in every key. The five light bits alone make 32 keys.
- The material's own code: 289 distinct texts of pre-shader values and surface over the season, 73 of them in every
  episode and 117 in one episode only, a median of 13 lines and at most 77 (`surface_census.dart`).
- The cook's main pass: Ep201's 9,425 Mesh programs map to 2,060 merged programs over 222 feature keys and 17 sets of
  compile-time surface flags, a median of 6 merged programs per key.

### Use at run time

The main pass draws the merged programs of `cooked/shaders/` and the depth passes draw the cooked SceneGBuffer,
ScenePreZ and SceneShadowMap forms. A mesh draw takes the slice's own program only when the runner gives it no pulled
form (prismarine's `runner_pulled.dart`: a skinned batch over several buffers, an indirect draw, a mesh the cook left
out, a material input without a texture array; Ep201's cook leaves 20 meshes without an editable form). The other
passes, the UI scenes' passes among them, draw the slice's own programs.

The count below is of the stage files that the draws and dispatches of a play took, against the stage files that the
overlay ships (`slice_census.json`). The plays are the owner's play-test routes on the live game folder of
2026-12-03, each from its start to its last dump: runs 20261111-014924 (Ep201), 20261120-110331 (Ep202),
20261121-184732 (Ep203), 20261121-214458 and 20261121-225338 (Ep204) and 20261122-122038 (Ep205). They were built
headless with `route_plan --build-from=0 --rows --forget --programs`, which makes the runner's choice of pulled forms
from the cooked folder (`CookedChoice`). Ep201 also ran in real time on the Mac with `MCSM_FRAME_LOG_PROGRAMS=1`,
where the runner itself reports each draw (`FrameRunner.onProgram`), to 2,100 s of the route's 2,198 s. The real-time
run drew the same 64 cooked program pairs as the headless one and 75 of its 77 own pairs. The two others are UI meshes
of the notification and the dialog in the last 98 s, which the real-time run did not reach. The tallies and the tables
of every effect are in `$MCSM_DATA/evidence/shaders/a1/`.

| Overlay | Frames | Slice stage files drawn | Mesh | Particle | FX_PostColor | Cook stage files drawn | MeshMerged | SceneGBuffer | ScenePreZ | SceneShadowMap | Slice effects drawn |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Ep201 | 205,701 | 102 of 30,190 (0.34 %) | 8 of 18,850 | 8 of 2,560 | 0 of 6,400 | 126 of 4,829 (2.6 %) | 106 of 4,120 | 12 of 80 | 1 of 35 | 7 of 592 | 39 of 151 |
| Ep201 in real time | 183,600 | 98 (0.32 %) | 4 | 8 | 0 | 126 (2.6 %) | 106 | 12 | 1 | 7 | 39 |
| Ep202 | 450,051 | 111 of 28,058 (0.40 %) | 12 of 16,650 | 14 | 0 | 172 of 5,013 (3.4 %) | 144 of 4,266 | 16 of 84 | 1 of 37 | 11 of 624 | 39 |
| Ep203 | 440,657 | 129 of 26,494 (0.49 %) | 12 of 15,112 | 12 | 0 | 209 of 4,603 (4.5 %) | 184 of 3,856 | 14 of 84 | 2 of 37 | 9 of 624 | 41 |
| Ep204 | 363,984 | 134 of 28,770 (0.47 %) | 12 of 17,380 | 14 | 0 | 223 of 4,813 (4.6 %) | 196 of 4,066 | 14 of 84 | 2 of 37 | 11 of 624 | 43 |
| Ep205 | 218,090 | 126 of 37,652 (0.33 %) | 12 of 26,212 | 12 | 0 | 253 of 5,951 (4.3 %) | 228 of 5,204 | 14 of 84 | 2 of 37 | 9 of 624 | 40 |

- No mesh draw of a pulled pass took a slice Mesh program. The 8 to 12 Mesh stage files drawn are 4 to 6 programs of
  the UI scenes' meshes, in the passes of the UI scenes (`ui <n> <camera>`, such as the health bar and the inventory)
  and the meshes of the post pass (`postColor`).
- The draws of pulled passes that took the slice's programs are the indirect draws of the key light's cascades, the
  casters that `CS_CullShadowCasters` culls (characters, levers, books): 292 to 434 meshes an episode, all with one
  slice SceneShadowMap program. Ep205's headless count adds 5 meshes of the G-buffer pass with a material input
  without a texture array (`obj_bedrockFlatTowerOfficeTwistedA` to `C`, `fx_bedrockReveal`,
  `obj_matteViewOfBeaconTownTwisted`), 19,341 draws with two SceneGBuffer programs.
- The local lights' shadows (`localShadow <light>`) and the cinematic shadows (`cinShadow <n>`) are not pulled
  passes. They draw 7 to 13 slice SceneShadowMap and 2 to 6 ScenePreZ stage files.
- None of FX_PostColor's 6,400 stage files is drawn: the post pass draws our own programs (`Frame/`, 7 to 9 stages).
  ParticleForceLinearDepth, SceneForceLinearDepth, SceneGBufferLines and the SceneSimple and SceneText effects drew
  nothing on these routes.
- A play therefore draws under 0.5 % of a slice's stage files and under 5 % of the cook's. The Mesh stage files that a
  slice compiles serve the UI scenes' few programs and the cook as its source; the routes took no other Mesh
  fallback.
- Loads are more than draws. The real-time run's log lists 39 Mesh shards that a frame's first use loaded in over the
  slow-load time, and only one of them holds a drawn Mesh stage. The path that loads the other 38 is not traced.
- Not measured: the choices of other branches, the female overlays, the real-time runs of Ep202 to Ep205 and Ep201's
  last 98 s in real time. Ep205's five G-buffer fallbacks come from the headless choice only.

### Times

The Mac (M2 Pro, 12 cores) under the measure lock, load 7 at the start and 49 while the bundles ran; times of the
compiler processes are their wall times with 12 running at once.

| Stage, Ep201 | Time |
|---|---|
| Opening the five packs | 2.9 s |
| Program selection (`selectDrawablePrograms`) | 9.4 s |
| Translating the 2,850 shaders the selection uses | 2.0 s |
| `writeEffectShaders`: translation, native bodies, 30,190 files | 26.5 s |
| The whole `mcsm slice --only=shaders --no-shader-bundle`, meshes and materials included | 233 s |
| Bundles, measured on every sixth shard (5,042 entries) | 180 s, about 18 min for all 1,330 shards |
| Of the bundles' process time: impellerc, impellerc again after dropped blocks, Apple's Metal compiler, split and gzip | 71 %, 1 %, 28 %, 1 % |
| Per Mesh entry: impellerc, Metal compiler | 0.33 s, 0.13 s |
| Per post or particle entry: impellerc, Metal compiler | 0.25 s, 0.10 s |
| `mcsm cook --programs` (female logs, 4,603 to 5,951 entries) | 383 to 585 s |

- The female slices of 2026-12-03 took 1,716 to 3,502 s each on the same Mac, mostly the shader bundles; Ep202's
  second try took 700 s with its shards cached.
- Ep201 on Windows took 69 min, 43 of them the shaders ([goals](../../memory/goals.md)).
- Shader work of one S2 episode on the Mac is therefore about 30 minutes: 0.7 minutes of sources, 18 of slice bundles
  and 9 of cooked programs. A season is about 2.5 hours.

## The effect framework

### Effects

An effect is one GLSL file of ours that draws one kind of thing for both seasons where their looks agree. Its name
says what it draws and no file has a season in its name (decisions.md, the renderer's rule for file and code names). Where S1's and
S2's looks differ the two are separate effects with the method in the file's name, such as `mesh_four_lights` for S1's forward
shading with four selected lights and SH ambient and `mesh_clustered` for S2's clustered lights, cinematic rig and
Enlighten. The effects move into one folder, `packages/mcsm_look_scene/shaders/effects/`, built by the player's
shader build hook into the app as `FramePrograms` are today. The slicer reads the same files for the programs it
compiles at conversion and for the differential tests.

An effect declares every feature in GLSL itself, in one of three tiers:

| Tier | GLSL form | Chosen | Cost |
|---|---|---|---|
| Static | `// static FEATURE`, then `#if FEATURE` or `FEATURE(X)` around code, one compiled program per combination | at build time | a program per combination |
| Specialized | `layout(constant_id = n) const float FEATURE = 0.0;` | when the pipeline is made | none at run time: the driver drops dead code; one pipeline per combination |
| Uniform | `// flag FEATURE`, a bit of the draw's flag word, `if (FLAG(Draw.flags, FEATURE))` | per draw | a branch and the registers of the larger side |

A macro `FEATURE(X)` reads a static or a specialized feature, so a feature moves between those two tiers by its
declaration line, not a rewrite, which the speed checks below need. The constants are floats, as the engine takes
them, with the default 0 for a feature that is off. The cook of a shader entry with `constants: defines` compiles every
specialized feature as a static one, a form per combination of its values, for an engine without the patch; the
runner then draws the form of a draw's constants. The cook's declarations and the ids of the forms are prismarine's
(`docs/areas/shaders.md` "Program forms"), the effects folder and the builder's lookup mcsm's (look.md "Code").

The rule for the tiers:

- Static: what changes the interface of a program, the pass (main, G-buffer, pre-Z, shadow, linear depth, lines,
  outline), the outputs (the glow target, G-buffer output, depth output), the vertex stage's form (skinned, animated
  vertices) and a custom surface library.
- Specialized: what changes the size or the registers of a program and holds for a pipeline. These are the light
  model of a draw (LGT_TEXTURE, ENV_LIGHTING, CIN_LIGHTING, ENV_KEY_LIGHT, ENV_KEY_LIGHT_SHADOW, ENV_LIGHT_2X,
  ENV_LIGHT_3X, ENL_TEXTURE), the material's lighting model (Phong, GGX, cloth sheen, water), unlit surfaces,
  FX_PostColor's tonemaps and depth of field forms, Particle's facing and rotation modes, HBAO's quality and the
  shadow resolutions of the EVSM blurs.
- Uniform: cheap choices per draw: ALPHA_TEST, VAR_ALPHA, MESH_SPECULAR_ENVIRONMENT, VAR_LINE_DEPTH_ALPHA_TEST, HBAO
  on or off, clip planes and the surface flags of the merged programs (specular, normal map, reflects, untinted).

A resource that only a disabled feature reads is still declared and the runner binds its zero stand-in there, as it
does for the merged programs today.

### Specialization constants in the engine

Impeller makes a pipeline with specialization constants on Metal (`pipeline_library_mtl.mm`, a fragment function
specialized from its library) and on Vulkan (`pipeline_vk.cc`, `VkSpecializationInfo`), with the constants as a list
of floats in id order. `flutter_gpu` of prismarine4 did not expose them [LOCAL engine source of prismarine4]. Engine
release prismarine5 has the patch (prismarine's engine patch 0039 and flutter_gpu G19): `createRenderPipeline` takes
the constants of both stages by id, a Metal stage that declares constants is always specialized and
`prismarineConstantsSupported` says whether the engine has them. A `DrawPlan` carries its pipeline's constants and the
runner makes a pipeline per combination. A build for an engine without the patch compiles the specialized tier as
static defines, which multiplies the programs by the light models used but keeps the framework the same. The patch
specializes render pipelines only: a compute kernel's features are static. The effects entry compiles with a slice's
bundle options (invariant positions, spirv-opt, fast math, prismarine's `entry-options`); with the defaults the SMAA
weights of the folded effect, the same text as the slice's program, moved up to 28 pixels of a frame by up to 26
levels.

### Pulled forms

The pulled passes, the key light's cascade rows, the G-buffer and the main pass, draw a mesh from the cooked pools
by its cluster and read its object and instance from the frame's rows. The cook makes the pulled form of each slice
program by a rewrite of its text (`tools/mcsm` `pulled_program.dart`). prismarine's pulled path drew no pipeline with
a draw's constants. An effect that a pulled pass draws therefore declares the static feature PULLED. Its form at 1
reads the vertex, the rows and a cascade pass's cascade through `bodies/pulled.glsl`, whose rows a test keeps
equal to the cook's. The pulled passes find that form by the id of its form at 0, which the builder gives the draw
(`FramePrograms.pulled`). prismarine's pulled path specializes it with the draw's constants as its recorded path
does, or draws the form of them that a build with `constants: defines` made. The other choice was the app's effects
entry cooking pulled forms by the cook's rewrite. It would have put mcsm's rewrite into prismarine's cook or a second
cook of the app's effects. The static feature keeps one effect file whose two forms share their maths. The only
prismarine change is the constants of a pulled draw (decided in step C5).

### Program counts

| Effect | Ep201 programs today | Static programs | Specialized combinations |
|---|---|---|---|
| Mesh, main pass | 9,425 | pixel: glow target (2) × standard or custom surface (2); vertex: animated (2) × standard or custom (2) | light model (32 used), lighting model (4), unlit |
| Depth passes (pre-Z, G-buffer, shadow, linear depth, lines, outline) | about 520 | 6 passes × skinned (2) × standard or custom alpha (2) and a custom vertex form for a material that moves its vertices | cascade, clip planes |
| FX_PostColor | 3,200 | 1 | the 17 post bits |
| Particle and its depth | 1,600 | 2 | facing, rotation, smooth animation, vertex texture, soft depth |
| Other post, HBAO, glow, depth of field, SMAA, resolves | about 150 | about 60, one per file and output form | quality, widths |
| Compute | about 260 | about 25 | blur widths, line kinds |
| S1 (mesh, outline, post, shadow) | 50 | about 30 | blend form |

The framework is about 150 to 250 programs for both seasons, compiled when the app is built. The custom-surface
programs are the only ones made at conversion (below).

The depth passes' census of step C4 changes their row in two places. A shadow map holds depth only and no shipped
SceneShadowMap pixel stage discards. The shadow effect therefore has no alpha form. It is two vertex forms, plain and
skinned, with the cascade and the clip planes specialized and its one pixel stage is the cascades' depth clamp. The
material's values also reach the vertex stage of every depth pass. 8 of SceneShadowMap's 20 shipped CRCs add an offset
of the material's to the world position or move it by a wave and ScenePreZ and SceneGBuffer read the same offset. Such
a material has a vertex function of its own in the description, `surfaces/<hash>.glsl#vertex_<hash>`, as its surface has
one. Its depth programs take the custom vertex form. The writer takes the function from the translated vertex stage of
the material's depth CRC, the steps that the world position reads, with the material's scalars as the members of its
block. A material without one reads its block in a depth vertex stage only for the base texture's transform, which the
standard block holds. The vertex function and the other fields that the folded Mesh effect and the depth passes' alpha
read, the vertex colour's alpha of the depth test, the cloth's lobe power and the members' conversions of an agent's
value, enter the description in format 2's refresh of the materials, which B4 made and no game folder has taken yet. A
game folder is migrated once for them. Until the effects draw the vertex function, such a material keeps the slice's
programs. Pre-Z and the G-buffer test the material's alpha in their pixel stages and fold with the alpha fields of the
standard block of the Mesh fold. The G-buffer of a material whose programs read none of its values is the effect
`depth/gbuffer`. Its form with ALPHA draws a standard material that tests its base texture's alpha. Pre-Z is
`depth/prez` with the same alpha form. The linear depth's pixel stages write the material's alpha beside the depth, such
as an opacity that follows the angle to the view. They fold after the standard surface of `mesh_clustered` (decided in
step C5). A UV transform that agents move is in the description as its thirteen parts and their runtime names, on
the texture info of a field whose coordinates read the transform's six scalars as the exe writes them (decided in step
C5). The builder makes the exe's transform from the parts with the agent's values into the standard block, as the
exe's buffers hold it. A material whose transform an agent moves without such a field keeps the slice's program. The
other choice, the transform's six scalars as computed fields of the values function, would have needed the exe's
composition of the parts in GLSL steps of the interpreter. A base input without a texture is the engine's black in
the alpha form, the black that the shipped stages sample there and its coordinates do not matter. The sweep of a
form that reads the standard block takes a harness form of the effect, which fills the block from the shipped blocks
at the words that each shipped stage reads, as the random buffers of the sweep bind the shipped layout by name.

### The clustered mesh effect

`mesh_clustered` is the main pass of S2's meshes, the slicer's Mesh effect (`packages/mcsm_convert/lib/effects/`
`mesh.glsl`, `mesh_vertex.glsl`, `standard_surface.glsl`) moved into the effects folder as `mesh/mesh_clustered.vert`
and `.frag`. Its features take the tiers of "Effects" as follows.

| Feature | Tier | Values |
|---|---|---|
| The surface | static, a define of the cook | `LIBRARY_SURFACE` in a library form of an episode for its custom surfaces |
| The glow target | static | `GLOW` 0 or 1, the second target of `glow` in the description |
| The vertex form | static | `SKINNED`, `PULLED` and the cook's `LIBRARY_ANIMATED` for a material with a vertex function |
| The mesh's streams | static | `TANGENT` where the mesh has tangents and the material a normal map, `UV1` where the mesh has a second UV set, in the vertex stage |
| The maps' inputs | static | `MAPS` 1 where the material has a normal, specular or emissive map: the form declares their inputs |
| The light model's parts with resources of their own | static | `LIGHTMAP` (LGT_TEXTURE), `ENLIGHTEN` (ENL_TEXTURE), `ENV_LIGHTING`, `CIN_LIGHTING` and `LINE_DEPTH` (VAR_LINE_DEPTH_ALPHA_TEST), from the program's key |
| The key light | specialized | `ENV_KEY_LIGHT` 0 or 1, from the program's key |
| The lighting model | specialized | `SHADING` 0 unlit, 1 diffuse, 2 specular lobes, 3 cloth, 4 water, from `shading` |
| The maps and the environment | specialized | `NORMAL_MAP`, `SPECULAR_MAP` (with a gloss from the specular map's red), `EMISSIVE_MAP` and `ENVIRONMENT`, from the description's fields |
| The surface flags | uniform | the standard block's other field bits (`bits.x`) and its draw word (`bits.z`) and for a custom surface its `flags` as the merged programs read them |

The parts of the light model that read a block, a texture or a vertex stream of their own are static: a pulled
pass binds every resource that a program declares once per bucket and with them specialized the 824 draws of the
effect at Ep201's 381 s recorded 1.1 ms more than the merged programs, which declare only what their key reads. The
effect's light reads only the key bits that the slicer's Mesh effect reads. ENV_KEY_LIGHT_SHADOW, ENV_LIGHT_2X
and ENV_LIGHT_3X change no shipped stage that a slice compiles at quality 0 and a key with MESH_SPECULAR_ENVIRONMENT
keeps the slice's program: no draw of ours asks for it and the environment's cube map has no binding. The vertex
stage declares only the streams that its form reads: a vertex input that the mesh lacks fails the draw's layout,
and impellerc's reflection fails on a gap between the inputs' locations. The ambient light is per vertex with
Enlighten (COLOR0 and COLOR1 for the reflection) and per pixel without it, as in every shipped stage of Ep201.

The maps and the environment change the registers of a program, as the merged programs' groups by surface flags
show: with the normal map's path behind a field bit, the main pass of Ep201's 381 s took 1.95 ms of GPU against
1.63 ms of the merged programs, though no draw of the effect there has a normal map. They are specialized, which
splits no bucket that the textures' arrays do not split already. The inputs of the normal, specular and emissive
maps are static (`MAPS`): a pulled pass binds every declared input once per bucket and the three unread inputs
and their samplers cost the 301 buckets of that main pass 0.25 ms of record. The forms of `MAPS` double the
effect's pixel forms and the app's effects grow from 7.8 to 13 MB of Metal source.

The standard surface reads every field from the standard block and its five textures by role, base, normal, specular,
emissive and the sphere map, `Sampler_sMaterialInput0` to `4`, which the builder binds from the inputs that hold the
description's textures in place of the exe's indices. A field that the material lacks has its bit clear. A texture
field reads one of two coordinate slots, TEXCOORD0's xy and zw as the shipped stages pass them: the block's draw
word marks the slot of each field and its last word the field whose UV set and transform fill each slot. The vertex
stage applies the transform, also where the slice's pixel stage applies it, which moves a coordinate by the
rounding of the interpolation alone. A material whose fields need a third slot keeps the slice's program. The
lighting model's switches, the sheen of cloth and the dielectric of water, follow `SHADING` and a cloth reads its
lobe power where the key has direct light, as the slice's programs define `LOBE_POWER`. Unlit drops the light model's
reads too, as `SURFACE_UNLIT` does in the slicer's file.

The shipped Mesh programs of a CRC share four interface choices of their stages over every key. In every Mesh CRC of
Ep201 and the treasure room, the programs of an alpha blend class (the blend modes 1, 2 and 8 to 10) do not clamp
the colour to 4, read no ambient occlusion and fade behind the transparent layer in front with LINE_DEPTH and the
others clamp and read it. The fourth, the flip of a back face's normal, follows no field of the description: it is
`twoSidedLighting`, a field of format 2's refresh of the materials, from the programs of the material's own blend
class (in Ep201 the 950 standard materials of light model `phong` with a diffuse surface, all of them with a vertex
function). The builder writes the four into the block's draw word.

A material with a vertex function keeps the slice's programs in the main pass, both stages, until the effect has the
form `ANIMATED`. Its vertex stage moves the world position by the material's offset or wave, which the plain vertex
form does not compute: in the sweep of Ep201 the vertex stages of its three such standard CRCs, `17d4c0022c3d9746`,
`19af7ca15f31a68f` and `21dcb12906bb0f62` (the foliage that sways), differ from the plain form as they must, while
their pixel stages pass.

A custom surface stays the episode's code. The cook compiles the effect's library forms per episode, behind
`MESH_LIBRARY`, a define that only the cook sets, so the app compiles none of them (`library_cook.dart`,
`library_mesh.dart`). An entry of a library is a material's custom surface file, its vertex function file or both.
The cook's defines choose the form's library parts: `LIBRARY_SURFACE` draws the entry's surface over the library's
texture inputs, one per sampler of the surface in its order, `LIBRARY_ANIMATED` moves the world position by the
entry's vertex function, `LIBRARY_COLOR` declares the mesh's vertex colour, `LIBRARY_DATA` passes the surface's
second UV function as TEXCOORD1 and `LIBRARY_SCENE` declares the scene's block in the vertex stage. The coordinates
of a custom surface are its file's UV functions, the Mesh vertex stage's own (decided in step C5: in 16 of Ep201's 27
surface files they are the material's own, such as UV set 1 in place of 0). The linear depth of a moved vertex is
that of the position before the move, as the shipped stages' surfaceDepth has it. The entry's index is the
standard block's draw word from bit 16 and the entry's blocks, the surface's and then the vertex function's, are
the material's main rows (`BufferMaterialMain`), std140 rows that a pulled form reads from the material table at the
instance's main offset. A stage declares that block only where its functions read it. The custom flags take the
standard block's bits, `reflects` the normalised normal and `untinted` the untinted colour and the constants,
`normal` the normal map and the lighting model's flags `SHADING` (decided in step C5). A form stands for the main
pass's CRC of the material's own blend class, whose programs the writer made the description's functions from. A
draw in another class keeps the merged programs, as does an entry whose UV function reads UV set 2 or whose vertex
function is drawn at a skinned key. The cook groups the entries by the form's statics, the key's and the entries'
streams and writes the forms recorded and pulled, `MeshLibrary/<name>.<stage>` and `<name>.pulled.<stage>`, with
`shaders/library.json`, each form's entries by their index.

The builder picks the program from the description: the effect, the surface, `glow`, the vertex form and the
draw's pass make the static form, the light group and `shading` the constants, the field bits and the custom flags
the flag word. The pass CRC stays only for the translated materials, whose programs are the slice's. The pulled form
reads the standard block from the material rows, as the G-buffer's alpha form reads it.

The check of the fold is the A/B sweep of the shipped Mesh programs: every shipped key with the most used standard
surface and every surface at one key per light model, against the slice's translated program with the shipped
buffers. A standard material's block takes the shipped words by the harness form of the G-buffer's alpha sweep. Then
the plan replays of the five acceptance moments within the D1 standard, A1 frames against the exe as good as `main`
and the replay bench (step C5's checks).

## Materials in glTF

### Today

A converted S2 material is a glTF material with base colour only (`pbrMetallicRoughness` with metallic 0 and
roughness 1, `alphaMode`, `doubleSided`) and three custom records ([s2/materials](../../formats/s2/materials.md) "In
a slice"):

- `extensions.MCSM_telltale_material`: the compiled material, per slot its `parameters` (key, value type, row,
  pre-shader input), `textures` (key, file, input), `transforms`, `preShaders` with their byte code, `passes` (pass
  type, blend, CRC), `channels`, `shaderInputs`, `rows` and `runtime` (the agent properties that override a value);
- `extras.material`: the material prop's mirror, its parents and every property, with the whole `T3MaterialData`
  (about 18 KB a material);
- `extras.telltale`: the `T3MeshMaterial` mirror (handle, base material name, bounds, flags).

The renderer fills the exe's material buffer layouts from these rows and picks a program by the pass CRC.

### The target

Each material is a glTF 2.0 material that a glTF viewer draws close to the game and the player draws as the game:

| Value | glTF |
|---|---|
| Diffuse texture and colour, object tint | `pbrMetallicRoughness.baseColorTexture`, `baseColorFactor` |
| Normal map | `normalTexture`, with the swizzle `wzy` of its channels in our extension on the texture info |
| Specular map and colour | `KHR_materials_specular` (`specularColorTexture`, `specularColorFactor`); a map read as its red channel with the swizzle `xxx` |
| Gloss | `roughnessFactor` as 1 − gloss for a viewer, the exact gloss or `specularRed` in our extension |
| Emissive | `emissiveTexture`, `emissiveFactor`, `KHR_materials_emissive_strength` |
| Unlit | `KHR_materials_unlit` |
| Cloth sheen | `KHR_materials_sheen` |
| Static UV transforms (T3MaterialTransform2D) | `KHR_texture_transform` on each texture info |
| Alpha, alpha test, two sides | `alphaMode`, `alphaCutoff`, `doubleSided` |
| Filter and wrap | glTF samplers, as today |

Our extension `MCSM_material` holds the rest, by name and never by the exe's keys or rows:

```json
"MCSM_material": {
  "effect": "mesh_clustered",
  "surface": "standard",
  "lightingModel": "phong",
  "lobePower": 24.0,
  "blend": "add",
  "glow": { "factor": 1.0, "texture": { "index": 4 } },
  "environment": { "texture": { "index": 5 }, "intensity": 0.6 },
  "outline": { "size": 0.02, "color": [0, 0, 0, 1] },
  "lines": { "crease": true, "boundary": true, "alphaFalloff": 0.5 },
  "parameters": { "scrollSpeed": [0.0, 0.25], "sway": 0.4 },
  "textures": { "mask": { "index": 6 } },
  "runtime": { "baseColorFactor": "Material - Diffuse Color", "sway": "Material - Sway Amount" },
  "lightGroup": "dd5e56abc9a67e2b"
}
```

| Field | Meaning |
|---|---|
| `effect` | the effect file that draws the material in the main pass, `mesh_clustered` for S2 and `mesh_four_lights` for S1; the depth passes follow from it |
| `surface` | `standard`, a custom surface as `<uri>#<function>`, such as `surfaces/9f5ea522a1b2c3d4.glsl#surface_9f5ea522a1b2c3d4`, or `translated` for a material with no generated surface |
| `lightingModel` | `unlit`, `vertexLit`, `diffuse`, `phong`, `phongGloss`, `toon`, `pbs`, `pbs2`, `cloth`, `hair`, `skin`, `hybridCloth` (the 12 light models of the exe); a specialized feature. The standard surface's switch, water's dielectric included, is `shading` |
| `lobePower` | the specular lobe's exponent over the cosine of the reflection's angle: S1's `mSpecularPower / 4`, S2's cloth the material scalar that the main pass's programs read as the sheen's power |
| `blend` | a blend mode that `alphaMode` lacks: `add`, `multiply`, `screen` and the rest of the exe's table; absent for opaque, mask and alpha |
| `glow` | the glow target's factor and texture; its presence selects the program with the glow target |
| `environment` | the environment map and its intensity (MESH_SPECULAR_ENVIRONMENT) |
| `outline`, `lines` | the toon outline and the NPR line passes with their values; their presence turns those passes on |
| `parameters` | the values a custom surface or a values function reads, by the member names of its GLSL parameter block |
| `values` | the values function of a standard material and the fields it sets ("Fields that agents override") |
| `vertex` | the vertex function of a material whose depth programs move its vertices ("Program counts") |
| `alphaFromVertexColor` | the depth passes' alpha test multiplies the base alpha by the vertex colour's alpha |
| `conversions` | per member that an agent overrides, the conversion of the agent's value: `gamma` or `power` |
| `textures` | the textures a custom surface reads beyond the standard fields, by the names of its GLSL samplers |
| `runtime` | per value, the agent property that overrides it at run time (today's `runtime`, with names where the symbol table knows them) |
| `lightGroup` | the light group key the exe's light selection reads |

A lightmap and Enlighten belong to a mesh in a scene, not to its material: the scene's lightmap data gives a mesh
its page and UV transform and an Enlighten system its UV transform. They go into a node extension `MCSM_lighting`
(`lightmap: {texture, uvSet, transform, scale}`, `enlighten: {system, transform}`) once scenes are glTF; until then
they stay in the scene records where the renderer reads them today. A material only says which UV set its lightmap
uses, as a texture info's `texCoord` would.

### Custom surfaces

A material whose surface the standard fields do not express gets a surface function of its own, generated by
`surface_gen.dart` from its translated shader as today. Each function is a small GLSL file with its content's hash
as its file name, `surfaces/<hash>.glsl`, with its own parameter block and samplers by role:

```glsl
uniform Material_9f5ea522 {
  vec2 scrollSpeed;
  float sway;
};
uniform sampler2D mask;
void surface_9f5ea522(in SurfaceIn s, inout SurfaceOut o) { ... }
```

The pre-shaders become expressions in that function and their byte code goes. A custom surface is code converted
from the game's shaders: it goes into the game folder, not into git or the app. The episode's custom-surface programs
are the framework with a switch over the episode's custom surfaces, as the merged programs are today, compiled at
conversion: one per static form, a few per episode.

### The standard surface

`packages/mcsm_convert/lib/effects/standard_surface.glsl` is the `surface()` of a material with no custom surface.
A program binds each field that the material has with a define before the file and leaves the others undefined. A
texture field is a read macro with its coordinates beside it, a UV set or an affine transform of one, which
`KHR_texture_transform` holds.

| Defines | Field | glTF |
|---|---|---|
| `STANDARD_BASE(uv)`, `STANDARD_BASE_UV`, `STANDARD_BASE_FACTOR` | base colour texture and factor | `baseColorTexture`, `baseColorFactor` |
| `STANDARD_OPACITY`, `STANDARD_ALPHA_BASE`, `STANDARD_ALPHA_BLEND` | the alpha as the base alpha times the opacity, blended by the object's alpha | `baseColorFactor`'s alpha, `alphaMode` |
| `STANDARD_ALPHA_TEST`, `STANDARD_ALPHA_REF` | the alpha test | `alphaMode` mask, `alphaCutoff` |
| `STANDARD_NORMAL(uv)`, `STANDARD_NORMAL_UV`, `STANDARD_NORMAL_SCALE` | the normal map, with the normal in its alpha, blue and green channels | `normalTexture` with its scale |
| `STANDARD_SPECULAR(uv)`, `STANDARD_SPECULAR_UV`, `STANDARD_SPECULAR_FACTOR`, `STANDARD_SPECULAR_RED` | the specular map, or its red channel as a mask, and the specular colour | `KHR_materials_specular` |
| `STANDARD_GLOSS` | the gloss, a value or the specular map's red channel | `roughnessFactor`, `lobePower` |
| `STANDARD_EMISSIVE(uv)`, `STANDARD_EMISSIVE_UV`, `STANDARD_EMISSIVE_FACTOR` | emissive texture and colour | `emissiveTexture`, `emissiveFactor` |
| `STANDARD_ENVIRONMENT(uv)`, `STANDARD_ENVIRONMENT_FACTOR`, `STANDARD_ENVIRONMENT_MASK`, `STANDARD_ENVIRONMENT_EMISSIVE` | the sphere map read at the reflection, its intensity and a mask in its alpha, added to the albedo or to the emissive colour | `environment` |
| `STANDARD_GLOW`, `STANDARD_GLOW_EMISSIVE`, `STANDARD_GLOW_ALPHA` | the glow, a factor, the emissive colour's luminance or both, and the glow target's alpha | `glow` |
| `STANDARD_UNTINTED`, `STANDARD_NORMALIZED` | no tint by the object's diffuse colour, a normalised normal | `MCSM_material` |
| `STANDARD_UNLIT`, `STANDARD_DIFFUSE`, `STANDARD_SPECULAR_LOBES`, `STANDARD_CLOTH`, `STANDARD_WATER` | the lighting model | `KHR_materials_unlit`, `lightingModel` |

The material's environment is the `Material - Environment Map` texture as a sphere map, not the cube map of
`MESH_SPECULAR_ENVIRONMENT`, which the effect reads from the scene. Three facts of the census matter to the writer
of step B2. The normal maps hold the normal in alpha, blue and green, which a glTF viewer reads as red, green and
blue only after a swizzle at conversion. The specular colour is often a number in the shader and not a parameter of
the record (`vec3(0.555, 0.760, 1.0)` in Ep201's `f2ad151f42512df4`). The gloss is often the specular map's red
channel, which glTF has no field for.

### The classifier

`standardFields` (`packages/mcsm_convert/lib/src/shader/standard_fields.dart`) parses a material's generated surface
back into a tree per component and maps it to the fields above. The record's texture keys give each texture its role
(`Material - Diffuse Texture` for the base, `Material - Environment Map`, `Material - Normal Map Texture` and the
normal maps by their texture type, the specular and emissive keys of the native graphics design's N0), and a texture
read for another role refuses. The scripts of `research/2026-12-03/standard_surface/` run each material's program
with its generated surface against the same program with the standard surface on the A/B harness, at one key per
light model that the episode's dump route draws the material with, else at its key with the most light and its
plainest key. A pair is within the bar when its worst relative difference is under 1e-3 with no NaN mismatch, the
tolerance of the A/B sweeps, over eight seeds of random inputs. With two seeds the alpha test of some materials
discards every pixel. A change to the code of each field fails the A/B on every pair of Ep201 that binds the field
and lights it (`$MCSM_DATA/evidence/shaders/b1/`).

Every material that the mapping takes passes the A/B, at a worst difference of 3.6e-7 over the five episodes. A
material is custom only where the mapping refuses it. The counts, of the CRCs with a material record in the overlay,
of the overlay's materials and of the Mesh draws of the owner's dump route built headless:

| Overlay | CRCs | Materials | Mesh draws of the route |
|---|---|---|---|
| Ep201 | 80 of 126 (63 %) | 14,700 of 16,461 (89.3 %) | 26,208,276 of 27,564,446 (95.1 %) |
| Ep202 | 73 of 118 (62 %) | 10,167 of 11,925 (85.3 %) | not counted |
| Ep203 | 68 of 113 (60 %) | 7,601 of 9,376 (81.1 %) | not counted |
| Ep204 | 67 of 115 (58 %) | 8,811 of 10,629 (82.9 %) | not counted |
| Ep205 | 88 of 150 (59 %) | 11,583 of 13,807 (83.9 %) | 24,969,841 of 28,834,550 (86.6 %) |

- The standard materials of Ep201 are 29 CRCs of the diffuse model with 14,354 materials, the interior's
  `6d31eeed94d31b31` (11,790) among them, 47 of the specular lobes with 318 and 4 of cloth with 28. No unlit or water
  material maps. The water's colour reads the view, one unlit surface reads the pixel's screen position and the other
  animates its coordinates with the material time.
- The custom materials of Ep201, by the mapping's reason: 12 CRCs with 1,540 materials whose colour blends a
  second texture by its alpha (the UI's materials, such as `ui_crafting_recipe` and `ui_inventory_icon`), 3 water
  CRCs with 52 materials whose colour reads the view, 4 with 33 that animate their coordinates with the material time
  (the lava of Ivor's house, the tunnels' terrain), 4 with 30 with two textures in the albedo (the sea temple), 3 with
  33 with a glow from a texture of its own, 4 with 16 with a second texture by a mask, and 16 CRCs with 57 materials
  with vertex colours, view-dependent terms, a screen position or a texture of another role.
- Ep201 has 28 more Mesh CRCs with programs and no material record in the overlay or the season, and its route
  draws none of them.
- Ep201's route (run 20261111-014924 to its last dump at 2,197.6 s, 205,657 frames, built with `route_plan
  --build-from=0 --rows --forget`) draws 48 CRCs at 8 light models: 38 of them standard. The interior alone takes
  15,693,161 draws, 57 % of the Mesh draws. The custom draws are the UI's blends and the water (648,354), the glows from a texture
  of their own (377,382), the sea temple's two textures (261,653), the animated coordinates (45,894) and 22,887
  others.
- Ep205's route (run 20261122-122038 to its last dump at 3,798.6 s, 218,356 frames) draws 85 CRCs at 13 light models:
  55 of them standard, the interior with 15,318,982 draws, 53 %. The largest custom shares are the glows from a
  texture of their own (1,591,407), the UI's blends and the water (829,960), two textures in the albedo (610,389) and animated
  coordinates (373,013). Ep205 has 51 Mesh CRCs with programs and no record, and its route draws none of them.
- Not checked are the cloth's specular colour, which the effect lights only at keys with a lobe power, and none of the
  checked cloth keys has one; the gloss and specular at keys without light; the A/B on Vulkan; frames.

### Building pipelines from the material

The builder reads a draw's glTF material and makes its program choice from it: the effect, the static form (glow
target, custom surface, vertex form), the specialized values (the draw's light model from the scene, the material's
lighting model, unlit) and the uniform flag word (alpha test, environment, surface flags). The material's values go
into a block of ours: the standard block, laid out once by the effect, or the custom surface's block, filled by
member name from `parameters` and the agent's `runtime` overrides. The pulled path packs the same values into its
material rows. Textures bind by sampler name from the glTF texture infos. Nothing reads a pass CRC, a row number or
the exe's buffer layout. The CRC stays only for the tests, in the oracle slice mode below.

### What leaves the custom records

| Today | Goes to |
|---|---|
| `parameters` with rows and value types | standard fields, or members of the custom surface's block with values in `parameters` |
| `textures` by key and input index | glTF textures in the standard fields, `glow`, `environment` or `textures` by sampler name |
| `transforms` | `KHR_texture_transform`; an animated transform as surface parameters and code |
| `preShaders`, `preShaderCode` | GLSL in the custom surface; constant results as plain values |
| `passes` (pass type, blend, CRC) | `effect`, `blend`, `outline`, `lines`; the CRC to the oracle mode |
| `channels`, `shaderInputs`, `flags`, `rows`, `inputs` | `glow`, `lightingModel`, `environment`; rows go with our own layout |
| `runtime` | `runtime`, keyed by our field names |
| `extras.material` | the values the renderer reads become fields above (light group, blend mode); the prop stays in the prop records that game logic reads |
| `extras.telltale` | the bounds as accessor bounds, the name as the material's `name`; the rest leaves |

### Writers and readers

- The slicer's glTF material stage (`writeGltfMaterials` in `slice_material_gltf.dart`, the writer
  `material_gltf.dart` and `material_surface.dart`) runs after the shaders, since a material's surface is the Mesh
  body of its CRC. It takes each material's chain and buffers as the renderer does (`SliceAssets`,
  `materialBuffers`), picks the main-pass CRC of the blend class of its `Material - Blend Mode`, and writes the
  standard fields where `standardFields` maps that body's surface, else a custom surface file. The schema is in
  [material extension](../../formats/port/material-extension.md).
- Three facts of the census are settled there. The normal map stays one texture and its texture info carries the
  swizzle `wzy`; a viewer that does not know the extension draws the normal wrong. A specular colour that is a number
  in the shader is `specularColorFactor` like a parameter's. A gloss from the specular map's red channel is `gloss`
  `specularRed` and a mask in a map's red channel the swizzle `xxx`.
- The slice part `--only=materials` writes the meshes, the materials-only glTFs and `surfaces/`; the stage rewrites
  the JSON chunk of each mesh's `.glb` and keeps its binary chunk. A refresh of the part needs the folders `meshes`,
  `materials` and `surfaces` (step B4).
- Ep201's part from the install has 14,936 materials with records, 14,313 standard, 579 custom with 27 surface
  files and 44 with no generated surface (`translated`); the stage over the game folder's overlay gives the same
  fields for every material. The 437 materials more than B1's count are custom because the CRC of their blend
  class reads a base colour factor that is not a constant. The Khronos glTF validator (2.0.0-dev.3.10) finds no
  error and no warning in the part's 9,651 files, and every `MCSM_material` passes the schema
  (`research/2026-12-04/material_gltf/`). Three.js draws the materials with their base colour, alpha and the
  swizzled normal maps.
- Not checked are the outline and line passes, the orientation of the normal map's green against glTF's bitangent
  and a material's values with an agent's runtime keys. The cloth's lobe power is the scalar that the main pass's
  programs read as `LOBE_POWER` (step C5).
- The cook reads the glTF materials for the pulled material rows and compiles the episode's custom-surface programs.
- The renderer of both seasons reads the glTF material through one reader. S1's material classification
  (`TtMaterial` of `mcsm_look/materials/`) gives the writer of a D3DMesh material its fields, in the meshes and the
  rigs: the diffuse colour as `baseColorFactor`, the alpha mode's `blend`, the normal map with the bump depth as its
  scale and the swizzle `zwy`, the specular colour and `mfReflectivity` with `lobePower` the lobe's exponent
  `mSpecularPower / 4`, the environment map with `mfReflectivity` as its intensity, the emissive map, the glow, the detail map in `textures`
  and the toon outline in `outline`. Its `effect` is `mesh_four_lights` and its surface `standard`. The lightmap stays
  in the mesh's records, as a lightmap belongs to the mesh in its scene. S1 draws from `TtMaterial` until its effects
  move into the framework (phase D).

### The reader

`readLookMaterial` (`mcsm_look`, `look_material.dart`) reads a glTF material of either season into a
`LookMaterial`: the standard fields, the KHR extensions and `MCSM_material`, with each texture field as its file stem,
UV set, transform and swizzle. `SliceAssets` gives each mesh batch a `SliceMaterial`, which holds the description
beside the compiled record and the property chain. S1's GLBs carry no `MCSM_material` yet. Their batches read no
description until S1's writer (step B4) gives them the fields.

The S2 builder takes the switches of a draw from the description: the blend mode with the legacy blend key, two sides,
the light model, the rim light, the glow target, `Material - Visible` and `Material - Shadow Cast Enable` with their
runtime names. These pick the program's dynamic features, the blend class with its passes, the draw state and the
casters. A material without the description reads the same switches from its record and chain. The writer gives
every material these switches from the chain and the compiled material ("Draw switches" in the
[material extension](../../formats/port/material-extension.md)). Over Ep201 and the treasure room, 14,937 and 1,375
materials, the description's switches equal the record's and the chain's for every material
(`research/2026-12-04/material_reader/`). The plans of the five acceptance moments are byte for byte `main`'s.

Today's programs take three things from the compiled record and the chain that the glTF material does not hold:

- The values. A generated Mesh program computes the pre-shaders on the GPU from their inputs, which the material
  buffers hold after their own rows. The standard fields are the pre-shaders' results. 14,922 of Ep201's 14,936
  materials have pre-shaders. The interior's emissive colour is the product of two inputs, a colour and an
  intensity. The inputs do not follow from the result.
- The agent's overrides. 14,903 of Ep201's materials list runtime names for their fields. The agents hold them:
  at the acceptance moments an agent gives its own value to a parameter of 206 to 209 materials in the treasure room
  and at Ep201 300 s and of 906 at Ep201 381 s, mostly the emissive colour and intensity and the sphere map's intensity
  (`c5bbbc6052a4ed7d`, `def06b8df797877c`, `e5be4ccc1ae16f5e`, `bd529b8761941559`). Such a value changes a field
  through its pre-shader.
- The program and its inputs: the pass CRCs of each blend class, the buffer fetches of the shader inputs and the
  `sMaterialInput` index of each texture, which today's programs read and the description gives by field.

The values, the texture inputs and the CRCs therefore stay on the compiled record and the chain until the folded Mesh
effect (step C5) draws from the description.

### Fields that agents override

A standard field that a parameter with a runtime name feeds is computed in the description, in the same form as a
custom surface's values (step B4). Such a material has a values function, `surfaces/<hash>.glsl#values_<hash>`, and
`MCSM_material.values` gives it with the list of the fields it sets. The file holds the parameter block
`Material_<hash>` with the members that those fields read, by the parameters' names, a global `<field>_<hash>` per
field and `void values_<hash>()`. The function computes the pre-shaders that the fields read from the members and
`Object.sObjectMaterialTime`, then sets each field's global:

```glsl
uniform Material_9a41c2d07be35f10 {
  vec4 emissiveColor;
  float emissiveIntensity;
};
vec3 emissiveFactor_9a41c2d07be35f10;
void values_9a41c2d07be35f10() {
  vec4 pre0 = (emissiveColor * vec4(emissiveIntensity));
  emissiveFactor_9a41c2d07be35f10 = pre0.xyz;
}
```

`parameters` holds the members' values from the material's own keys and `runtime` gives each member its agent
property, as for a custom surface. The renderer converts a parameter's value on its way to the buffers, a gamma
colour raised to 2.2 and a specular power scaled by log2 10. `parameters` holds the converted values.
`conversions` gives each overridden member's conversion. The builder converts an agent's value by it before the
function runs. A computed field has no `runtime` entry of its own. Its glTF field keeps the result
of the material's own values for a viewer. A field that no runtime parameter feeds is a plain value, the pre-shader's
result included. The field names in `values.fields` are those of the standard surface's values: `baseColorFactor`,
`opacity`, `alphaCutoff`, `normalScale`, `specularFactor`, `gloss`, `emissiveFactor`, `environmentFactor`, `glow`
and the cloth's `lobePower`.

The file's name is the hash of its text, as for a custom surface and the materials whose fields have the same
expressions over parameters of the same names share it. The pre-shader code is the Mesh body's, as the custom surfaces
take it, which is the code that today's program of the CRC runs. The builder runs the function on the CPU, as the exe
runs its pre-shaders, with each member the agent's value or the material's own from `parameters` and puts the
fields into the standard block (decided in step C5). Each GLSL step runs as the pre-shader interpreter's step of the
same form and the fields are the exe's bits. The depth passes read the exe's CPU results and a test over random byte
code gives the interpreter's results for every printed step. A standard material then needs no program of its own for
its values. The other choice, the function in the program once a pixel, would have made every material with a
function an episode's custom program, 14,295 of Ep201's 14,313 standard materials.

### Editing a material

A material is edited in any glTF tool: base colour, normal, specular, emissive, alpha and texture transforms are
standard fields that Blender, glTF-Transform and viewers read and write. `MCSM_material` is plain JSON in the same
file. Blender's importer drops extensions it does not know: a round trip through Blender needs an add-on for
`MCSM_material`. glTF-Transform keeps it once the extension is registered and a text editor works on a `.gltf`. A
runtime mod ships the edited `.glb` or `.gltf` in its overlay (decisions.md, "Code in mods, two tiers"). A mod with
its own surface ships its GLSL and the bundles our tool compiled from it, as runtime mods ship shaders. An editor
later shows the standard fields and the extension's fields as controls with their names.

## The differential test

The translated permutations stay the oracle: the translator's exact form of every program an episode ships,
written by an oracle slice mode (`mcsm slice --oracle-shaders`) into an agent's folder and not into the game folder.

- Program level. For each oracle program and its key the harness draws the folded effect with the same inputs and
  the key's features as static defines, specialization values and flag bits and compares every output value. It is
  the A/B sweep of `research/2026-11-10/s2native2/` (`ab_dump.dart`, `ab_sweep.py`, `diff.swift`, `cdiff.swift`)
  with a second side made from the framework: random inputs with integer members held small and lights within reach,
  forced branches where random inputs miss them, real texel sizes, every render target folded in and inputs read
  from real plans (the constant blocks and textures of `route_plan` plans at the acceptance moments). A mutation of
  each feature's code must fail it.
- Step C3's form of it (`$MCSM_DATA/evidence/shaders/c3/scripts/fold_sweep.py`) takes the oracle from the pack
  (`oracle_dump.dart`) and the folded side from the effects folder's forms with the specialized features as defines,
  over eight seeds. It sets the words of a block that random floats leave unlike a frame (`FLOAT_WORDS`: HBAO's texel
  sizes and pixel counts, FinalResolve's levels, the depth of field's radii), dispatches a kernel that writes one value
  as one group and passes a vertex stage only below 1e-6, so a quarter texel's shift fails.
- Coverage. Every effect at every shipped feature key with its most used surface; every surface at one key of each
  light model it is drawn with; the 289 material parts at least once. The routine set is about 1,000 programs on the
  Mac (about 20 minutes); the whole season's 20,626 distinct stages run once per phase as a long job split into runs
  of under an hour, agreed with the coordinator.
- The full sweep (plan step E2, `$MCSM_DATA/evidence/shaders/e2/` and `e2b/`). Over Ep201 to Ep205 the effects'
  3,322 distinct stages, 5,379 mesh_clustered pairs and 1,675 library pairs, each taken once by its contents, ran in
  eight runs on the Mac's GPU in 3,619 s. Every failure is in a recorded class: Particle's vertex outputs other than
  the position (C3's 584 stages, the fog by up to 2.5e-4), the residual of SMAA 2.7's weights, depth stages that the
  plain forms do not draw (`MESH_SHADOW_DEPTH2`, the CRCs drawn by depth library forms, the linear depth's CRCs that no
  draw takes and an alpha-test class that no agent selects) and the fast-math order of six custom surfaces
  ([KD-look-library-fast-math-order](../../known-differences/KD-look-library-fast-math-order.md)). One class was a
  real difference and is fixed: a library form drew a cloth surface without its sheen's colour. The harness of
  mesh_clustered gained two coordinate slots of one UV set and swept the 80 pairs it had skipped. The depth library
  forms and the vertex functions have no sweep side; the plan replays compare them in frames.
- Frame level. Plan replays at the S2 acceptance moments (the treasure room at 12, 30 and 50 s of its debug start,
  Ep201 at 300 and 381 s, one moment per episode of its dump route) against the build before the phase; the A1 frames
  against the exe at the phase's end. The D1 reference stays byte-identical for S1 unless the S1 step means to move
  it.
- The bar is the D1 standard, not bit-exactness: differences no one can see go in without asking and anything that
  may be visible goes to the owner with a side-by-side (decisions.md, the renderer's bar).

## S1 in the framework

S1's programs are ours already: 31 mesh and outline programs in flutter_scene's material form
(`packages/mcsm_look_scene/shaders/tt_mesh/`) and 19 post and shadow programs, 50 in an episode, the same in every
episode. They switch on a `mode` vector at run time, which is the uniform tier. They become effects of the framework:
`mesh_four_lights` and its outline and depth forms, the glow, depth of field, SMAA, shadow filter and occlusion
effects, with the skinned vertex form and the blend forms as static features: the opaque form writes the sample mask and
reads the occlusion, which the blended forms do not (decided in step D1). They are built into the app and an S1 episode
compiles no program. S1's materials get the same glTF fields from S1's material
classification. D1 stays byte-identical across the move.

## Costs

### Conversion

| | Today | Content cache (phase A) | Folded, estimated | Folded, measured (E3) |
|---|---|---|---|---|
| Ep201's compiled programs, cold | 35,019 stages | 13,137 stages measured (13,046 estimated) | a few custom-surface programs | 772 library forms (694 MeshLibrary, 78 DepthLibrary), 1,520 bundle entries |
| The season's compiled programs | 176,373 stages | 28,846 stages measured (28,490 estimated) | about 5 times a few, nothing for the female overlays | 652 to 834 library forms an episode, 524 in the treasure room; the female overlays from the cook's cache |
| S2 shader time per episode on the Mac | about 30 min | about 11 min cold, minutes warm | under 2 min | the library cook 18 to 89 s; the slice of Ep201 751 s whole, against main's 1,483 s, both cold |
| S1 programs per episode | 50 (cached) | 50 | none | none |
| Slice bundles per S2 episode | 0.49 to 0.78 GB with the cook's beside them | the same | a few MB | 87 to 117 MB of library forms and 1 MB of keys (Ep201 against main's 757 MB and 289 MB, unpacked) |

Measured in E3 (`$MCSM_DATA/evidence/shaders/e1/`): the library forms are more than "a few", as every material with
a surface or vertex function of its own takes forms per key and pass. On the workstation (8 CPUs of the player's
container) the slices of Ep201 to Ep205 took 807, 752, 550, 685 and 761 s with this branch against 898, 1,014, 671,
921 and 1,140 s with main, whose content cache was warm after its first Ep201, which took 1,721 s cold beside other
jobs; the archives are 2.0 to 2.8 GB against 2.3 to 3.2 GB. The macOS app is 59 MB with 13.0 MB of effect bundles
(12.7 MB before E1).

The migration of a whole game folder balances each season after its episodes and writes its archive again: on clones
of the live folder the S2 overlays fall to 425 to 467 MB for Ep201 and its female overlay (1,174 and 1,215 MB at
format 1) and to 65 MB for the treasure room (470 MB). The S1 overlays lose 13 to 27 MB. `s1.zip` and `s2.zip`
grow by 8 and 3 MB. An S2 episode's oracle programs (`--oracle-shaders`) take 177 to 303 s to slice on the Mac.

The folded framework compiles when the app is built: about 200 programs, about 15 MB of bundles in the app. The
conversion then needs impellerc for the custom-surface programs and Apple's Metal compiler only to precompile them; a
custom program without a Metal library compiles its source when the player first uses it, which lets a macOS
conversion run without Xcode.

The season's run of plan step A3 on the workstation's Linux (8 CPUs, cold at Ep201, [perf](../../areas/perf.md)
"Shader bundles at conversion") took 4,219 s for slices and cooks, 3,034 s of them the slices. The texts compiled
exceed the estimate by 356: the key of an entry also holds the uniform blocks of its file, and a few texts differ only
in those.

### Run time

- GPU. Static and specialized features cost what the per-key programs cost today: the driver removes dead code at
  pipeline creation. Uniform features cost a branch and the registers of their larger side. The merged main pass
  costs ~0.3 ms of GPU on the Mac today (perf.md), mostly its member switch's registers. A standard-surface draw has
  no member switch, which may win some of it back. The check is the replay bench at Ep201 300 s and 381 s and the
  treasure room at 30 s with Metal System Trace and the RTX under Vulkan. A phase keeps GPU p50 within 0.1 ms of the
  build before it, else the feature that costs moves up a tier.
- Pipelines. A specialized combination is a pipeline of its own. The count follows the light models and states a
  scene uses, not its materials: fewer than today's one per shader pair and mesh (2,700 to 4,200 after Ep203's
  first maze). On Metal a specialized function compiles when its pipeline is made: the prewarm of predicted scenes
  (`FrameRunner.warmSome`) covers it. The check is the switch holds of perf.md's routes. Vulkan makes them on
  first record as today.
- Loads. The app's programs load once at start; an episode's few custom programs load with its first scene.

Measured in E3 (`$MCSM_DATA/evidence/shaders/e1/` and `e2/`). The replay bench's GPU p50 is the base tree's within
0.02 ms on the Mac at Ep201's 300 and 381 s and the treasure room's 30 s and within 0.06 ms on the RTX, the record p50
within 0.06 ms (the plan's E1). A draw of the app's effects is made ready ahead of its frame as a slice's program was:
the switch holds of Ep205's owner run on the RTX load no mesh, texture or pipeline in the frame at the tower, the
tower prison and the tower office, as on main. The restore at 570 s, the tower and the prison hold as long as on
main or less, the office 80 to 180 ms longer (the plan's E3: the GC compacts the old space in that hold).
Run time has one cost of its own: a library form's pipeline takes 45 to 190 ms to make on the RTX's first use against
about 1 ms for a per-key program, which the warm-ups of a coming scene take off the switch.

## Migration of game folders

The change takes one format step for each part, registered in `game_migrations.dart`, each `breaks: true` (a player
of the format before cannot read what it makes; one draw path, no reader of both forms):

- S2, the materials and programs: a refresh of the parts `materials` and `shaders` from the install (the custom
  surfaces need the translated shaders), then a recook of `programs`. The episode's `shaders/` keeps only its custom
  surfaces and their programs; the shards of the per-key programs and their bundles go (0.49 to 0.78 GB an episode
  in the slice alone, about 6 GB for S2 with the female overlays, with the cook's on top). A female overlay
  refreshes as its episode with `--jesse=female` and its compiles come from the cache. The season is balanced after its episodes and takes the custom surfaces that
  most episodes share.
- S1, the programs: a recook of `programs` that removes `shaders/programs/S1` and the cooked S1 programs; the app
  holds them. S1's materials get their glTF fields by a refresh of `materials`.
- The content cache of phase A changes no format.
- A migration of the whole S2 season with the folded form takes the slices' material and shader parts only: minutes
  an episode, not a remake.

## Order of work

1. Phase A, measure and the content cache. The run-time census of drawn programs and a cache of compiled entries by
   their text in prismarine_shaders, which assembles a shard's bundle from cached entries. Conversion gains five to
   six times with no format change.
2. Phase B, materials in glTF. The extension's schema, the standard-surface classifier with its differential test,
   the writer, the reader in the builder, still drawing with today's programs through a mapping, then the migration
   of materials.
3. Phase C, the framework. The engine patch for specialization constants (an owner release); the effects folder;
   post, particle and compute effects folded first (FX_PostColor and Particle are 30 % of today's stages), then the
   depth passes, then Mesh with standard and custom surfaces; each folded effect replaces its per-key programs once
   its differential test and frames pass.
4. Phase D, S1's effects in the framework, D1 byte-identical.
5. Phase E, the migration of the shaders part, the oracle slice mode, removal of the per-key path and the speed
   checks on both machines.

Phases B and C run side by side; D after C's framework exists.

## Open product decisions

1. The engine patch for specialization constants in `flutter_gpu` (both stages on Metal), in an owner-published
   release. Recommended: yes. Without it the specialized tier compiles as defines: the programs then number about
   32 times more for Mesh (light models), still compiled with the app and not at conversion.
2. The framework's programs in the app, compiled when the app is built. Recommended: yes; the app grows by about
   15 MB and an S1 conversion compiles nothing.
3. Custom surfaces compiled at conversion, a few programs an episode, against a goal of none by turning every
   surface into data. Recommended: compile them; decide on surfaces as data after the classifier's count (step B1).
4. The fidelity bar of the folded effects: the D1 standard with the renderer's rule for invisible differences.
   Recommended: yes, as decisions.md says.
5. The pass CRC and the exe's material record leave the shipped files and live only in the oracle slice mode.
   Recommended: yes.
6. Quality levels: the packs hold four; the port ships quality 0. Recommended: quality 0 only; lower qualities could
   come later as specialized features if a low-end machine needs them.
7. Phase A's content cache before the fold, as an interim gain of about six times. Recommended: yes; it is
   prismarine work with no format change and it serves every later compile.
