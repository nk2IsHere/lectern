# S2d: S2's look from Minecraft2.exe's own shaders

Status: design done; L1–L6 built for the treasure room (see "L2–L6": state and next steps); [s2](../../areas/s2.md) carries the area's state.
The approved [S2 roadmap](2026-11-02-s2-roadmap-proposal.md) decided the bar (row S2d, Q6: an exact trace of S2's SM5 shaders and post, AA stays standard SMAA); this spec turns it into a route and lists the product questions it raises at the end, each with a default so work can go on.
Traced facts: [s2/shaders](../../formats/s2/shaders.md), [s2/lighting](../../formats/s2/lighting.md), [s2/frame](../../formats/s2/frame.md), [s2/materials](../../formats/s2/materials.md), [textures](../../formats/telltale/visual/textures.md).
Tools: [`research/2026-11-03/s2d1/`](../../../research/2026-11-03/s2d1/).

## What the exe does (summary of phase 1)

**Shaders.** Minecraft2.exe draws with D3D11 and 171,288 offline-compiled SM 5.0 shaders in five `t3fxpack` packs.
- A pack is a table of shaders (type, the parameter ids each binds, offset, size) and a table of programs keyed by effect, 52 static and 31 dynamic feature bits, a 64-bit material CRC and a quality level, each naming its vertex, pixel (or compute) shader.
- 186 effects (`Mesh`, `SceneGBuffer`, `SceneShadowMap`, the post chain, 25 compute effects) and 83 features come from tables the exe builds at start-up; 124 parameters (29 constant buffers with 411 named members, 15 structured buffers, 80 textures) from another.
- A material's `T3MaterialPassData.mMaterialCrc` is the program key's CRC; its pass type picks the effect (0 → Mesh, 1/2/5 → PreZ, ShadowMap, GBuffer, 3 → GBufferLines, 6 → outline, 7 → linear depth, 8–10 → NPR lines).
- All of S2 has 486 material CRCs; one CRC has hundreds of programs (every lighting combination × four qualities); the treasure-room intro compiles 129 shaders, all from `_mem`.
- Each shader blob carries a small binding table (parameter id → register and sampler); the DXBC itself has no reflection.

**The look of a lit surface.** For the treasure room's interior (program 7114: LGT_TEXTURE, ALLOW_HBAO, ENV_LIGHTING, ENV_KEY_LIGHT):
- lightmap: slice 0 RGBM `(rgb · a · 6)²`, slice 1 normalised L1 SH direction (`max(dot((N·2π/3, √π), s1·2−1), 0)`), slice 2's alpha the key light's baked visibility (used by ENV_KEY_LIGHT_SHADOW programs);
- the key light: a directional EnvLight with wrap lighting and a four-cascade moment shadow map (four moments in a 16-layer RGBA16 array, Hamburger's reconstruction);
- local lights: a clustered light grid (32 × 32-pixel tiles × log-depth slices 0–16, bit masks) over up to 128 lights with packed colours, falloffs, optional moment shadows and gobos;
- ambient: three per-channel lobes; HBAO multiplies the lightmap and ambient;
- then albedo, emissive, height fog, desaturation, exposure, a clamp at 4.0, into an R11G11B10 HDR target, with a glow mask in a second target.

**The frame** (RenderDoc on the oracle, every draw named by effect): compute skinning; local-light shadow maps and moment blurs; G-buffer; linear depth and a compute depth reduction; HBAO (deinterleaved 4 × 4, medium quality, blurs); cascade setup and culling in compute; the cascade atlas (4096 × 1024 D16, 2× MSAA), moment blurs and mips; light clustering; the main Mesh pass; glow (prepare, Gaussian chain, composite); motion blur; depth of field; FX_PostColor; SMAA 1x; the final resolve into a letterboxed back buffer.

## The six questions

1. **Materials and shaders.** Answered above and in [shaders](../../formats/s2/shaders.md).
   - Translating the exe's own DXBC works: a prototype translator (`dxbc_glsl.py`, instruction for instruction, typeless registers through bit casts, `precise` temps) turns the frame's FX_PostColor pair, the interior's lightmapped Mesh pair, the glow armour stand and a key-shadowed variant into GLSL that Flutter's impellerc compiles for Metal and Vulkan.
   - Two engine limits showed: impellerc caps a shader's uniform data at 6,208 bytes (the light data buffer is 12,288), and its GLES path needs GLSL ES 3.10 (`textureGather`) and fine derivatives in place of coarse ones.
   - The exactness route is mechanical translation of the shipped bytecode, not hand-ported `.fmat`s: 486 node-compiled materials cannot be hand-traced, and the translation is the shaders' own instruction stream.
2. **Lightmaps.** Slice 0 RGBM ×6 squared, slice 1 L1 SH direction, slice 2 alpha the key light's baked visibility; channels as stored (no swizzle); UV `uv5 · sLightmapTransform.zw + .xy` (BufferInstance offset 0, s2a1's `MeshSceneLightmapData`); the lightmap holds bounce and sky light (dim cyan in the treasure room), not the sun. [lighting](../../formats/s2/lighting.md) "Lightmaps".
3. **SH volumes and probes.** The type-36 "sv" volumes are static shadow volumes (key-light visibility for dynamic receivers, three scenes), not SH; `.probe` is a tetrahedral mesh of points with up to three L1 SH sets in `i16` (all 18 files read); the treasure room has neither, and its characters are lit by the light environment (key, clustered, ambient, cinematic lights). Which probe set and walk a probe-lit object uses is left to the phase that slices a probe scene (with S2h E4).
4. **Post and frame.** Forward rendering with a G-buffer pre-pass (normals for HBAO, depth), compute in six places, moment shadow maps, HBAO, glow, motion blur, depth of field (Bokeh when a camera asks for it), FX_PostColor, SMAA 1x. [frame](../../formats/s2/frame.md). From S1 carry over the structure (G-buffer pre-pass, glow on HDR, FX_PostColor, SMAA as the last 3D pass, the letterboxed composite) but none of S1's shaders: S2's are translated.
5. **Swizzle and format 11.** The exe binds textures as stored and bakes the swizzle into the material's compiled shader (the water normal map's (3, 2, 1, 0) is read as `.a`, `.b` by its shader); format 11 is R32_UINT. [shaders](../../formats/s2/shaders.md).
6. **Oracle captures.** Frame-exact acceptance frames, per-pass captures with every pass's targets, the exe's tables and DXVK's shader dumps; see "Acceptance".

**The interior view s2a3 compared** (cs_Enter_1 3.533 s; `data/evidence/s2a3/interior_exe_vs_slice_zoom.png`):
- The yellow, blown-out lit panel and the warm cast: the stored lightmap is cyan bounce light; the warmth is the key light and the room's warm point and spot lights (lamps, sun bounces, sun strikes), added in the shader and then exposed and tone mapped by FX_PostColor. Reading the atlas blue-first only happens to land near the result.
- The pinkish pedestal top: the same channel swap applied to the lightmap's neutral grey and the pedestal's albedo.
- The pedestal's blue shadow: the key light's real-time moment shadow; what lights the shadowed floor is the cyan ambient fill (`light_ENV_A_Fill`, a type-3 EnvLight), the other local lights and the lightmap. With the key light's intensity at 0 the shadow vanishes; with every other light at 0 the wall turns dark cyan and the shadows go nearly black (oracle runs at 3.567 s, `data/evidence/s2d1/view_light_decomposition.png` and `_zoom.png`).
- The glow at the base: the glow material's alpha is `sat((1 − vertex alpha) · materialBase[0]) · sObjectAlpha`, so vertex alpha 0 at the base is full opacity, alpha-blended (source alpha / one minus source alpha) into the scene colour and the glow mask; the glow mask carries `luminance(emissive) · sExposedColorToBuffer` into the glow chain; the scene's exposure and tone map then set its brightness.
- This view is acceptance frame A2.

## Goals

1. Draw S2 scenes as Minecraft2.exe does, from its own shaders, constants and passes, on our engine; first the treasure room to its first choice.
2. Fidelity: the exe's instruction stream for every shader; the exe's constant-buffer contents bit for bit from the CPU side; the exe's pass order and targets.
3. Judged per pass against the oracle's own pass outputs and per frame against frame-exact oracle frames (the D1 standard).

Not goals: re-authoring shaders, our own lighting model, porting S2's look back to S1.

## Rulings

### R1. Shaders are carried by translation, done once per slice

- A Dart translator (`packages/mcsm_convert`, pure Dart like every converter) turns each needed program's DXBC into GLSL 4.60, following the prototype's rules: typeless registers (`vec4` temps, integer ops through `floatBitsToInt`/`Uint` and back), comparisons as 0 or 0xffffffff, conditions on non-zero bits, `precise` temps so nothing is contracted beyond the shader's own order, constant buffers as uniform blocks named by parameter id, one combined sampler per (texture, sampler) pair the shader uses, signature registers as locations.
- The slicer runs the patched engine's impellerc (`MCSM_IMPELLERC`) on the GLSL and writes one shader bundle per slice; the player loads it with `ShaderLibrary.fromBytes` (our flutter_gpu has it).
- Nothing translated or extracted enters git; the translator's tests run on the shipped packs when present and skip otherwise, like the Enlighten tests.
- Which programs: those of the slice's materials (their pass CRCs) for the quality levels the port offers, filtered by each mesh's static features (skinning, LGT_TEXTURE, ENL_TEXTURE, vertex colour), with every dynamic feature combination, plus the engine effects of the frame graph. For the treasure room at quality 0 that is at most 3,398 shaders before the static-feature filter; the oracle's intro used 129.
- The translator is checked three ways: its GLSL compiles for every backend; translated passes reproduce the oracle's per-pass outputs within tolerance (R6); and for the frame's shaders, against DXVK's own SPIR-V of the same DXBC (the oracle's dumps), by running both on the same inputs on the workstation when a stage disagrees.

### R2. Slice format: the shipped bytecode, our tables, the built bundle

`shaders/` in each S2 slice:
- `programs.json`: per program the effect, static and dynamic features, CRC, quality, per pass the shader ids and states; per shader its type, pack, index and binding table (parameter id → slot, sampler slot, size); the effect, feature and parameter tables with member layouts (from the exe's tables, written by the converter from data in the repo's `GameSeason` S2 tables, not read from the exe at slice time).
- `dxbc/<pack>_<index>.dxbc`: the blobs as shipped (the editable source of truth, as with Lua bytecode).
- `glsl/<pack>_<index>.{vert,frag}`: the translation (a generated view, rebuilt by the slicer).
- `s2.shaderbundle`: impellerc's output for every backend.
- Lightmap atlases go into the slice as BC3 blocks per slice (`<stem>.layer<k>.bc3` beside the preview PNGs), uploaded as a 2D array without re-encoding; other S2 textures keep s2a1's form.

### R3. Architecture: S2 paths beside S1's in the look packages

- `packages/mcsm_look` gains `s2/` (pure Dart): program selection by the exe's key, the parameter-buffer packing from the exe's member tables (BufferCamera, BufferScene, BufferObject, BufferInstance, BufferLightEnv, BufferLightEnvData, BufferLightAmbient, BufferLightCin, BufferShadow, BufferHBAO, BufferPost and the material buffers with pre-shaders), the light-environment gather (key, ambient, local lights, cinematic lights, groups) and the cascade and cluster maths where they run on the CPU.
- `packages/mcsm_look_scene` gains `s2/` (Flutter): `BuildFrame`, the exe's pass list as render passes on flutter_gpu, with its targets and formats; material draws bind the translated programs directly (not flutter_scene's `.fmat` materials); flutter_scene keeps the scene graph, transforms, animation and culling.
- The runtime picks the S1 or S2 look by `GameSeason`; S1's code paths stay byte-identical (D1 reference, corpus).
- Constants that the exe computes on the CPU (camera, light structs, shadow matrices, exposure) are traced and reproduced in Dart through `mcsm_math`, exactly as S1's look does; constants a compute shader computes on the GPU are computed by the same shader, translated.

### R4. Compute passes, texture types and formats: engine patches first

- The frame needs what Flutter GPU lacks: 2D array and 3D textures, buffer textures, unsigned-integer textures, R11G11B10 float, RGBA16 UNorm and D16 formats, 2× MSAA depth with per-sample reads, more than 6,208 bytes of uniforms per shader, and compute.
- Default: patch the engine (`third_party/flutter_engine`, `third_party/flutter_gpu`, as earlier perf patches) for Metal and Vulkan: the texture types and formats, the uniform limit (16 KB, the GLES minimum), and compute pipelines with storage buffers and images.
- With compute, the exe's 25 compute effects run translated as they are (skinning, depth reduction, cascades, culling, moment blurs, light clustering, Bokeh sprites, Enlighten dusters for S2h).
- If compute were refused, each compute effect is rewritten as a fragment or vertex pass with the same arithmetic: skinning in the vertex stage, the reduction as a min/max mip chain, moment blurs as separable fragment passes, clustering per slice into a 3D target, cascades on the CPU after a one-frame readback (a known lag).

### R5. Lightmaps, Enlighten, probes, volumes

- Lightmap atlases are 2D arrays sampled exactly as shipped; the slicer picks the atlas set (hq, mq, lq) the exe picks for the Texture/Render Quality prefs (traced in L3).
- Enlighten (S2h E6) plugs in through the ENL_TEXTURE programs: `Sampler_sEnlightenMap` (parameter 123) and `sEnlightenUVTransform` (BufferObject offset 40), fed from `mcsm_enlighten`'s output texture.
- `.probe` and the static shadow volumes get readers in `packages/telltale` when the first scene that uses them is sliced; their consumers are traced then.

### R6. Acceptance against the oracle

| Test | What | Pass |
|---|---|---|
| T1 translate | every shader of `_mem` translates and compiles for Metal and Vulkan | 100 % |
| T2 per pass | our pass outputs against the oracle's (RenderDoc replay of `look2.sh`'s capture, same frame, same inputs dumped from the exe where needed) | post passes within 1 level on 99.9 % of pixels; scene passes within 2 levels on 99 %; no structural difference |
| T3 frames | acceptance set A1 (cs_Enter_1 from 1.0 s, every 30th frame at 1/30 s, Ellie's banner hidden, to the first choice) and A2 (3.533 s) | the D1 standard: registration s = 1.000 ± 0.005 on most frames, and a side-by-side looked at per frame; residuals recorded as known differences |
| T4 unchanged | S1's D1 reference and corpus | byte-identical |
| T5 cost | the treasure room in real time on the reference Mac and the tablet | the 60 fps goal on the Mac at the oracle's prefs; the tablet at the prefs the owner picks (question 4) |

Frames after the first choice in A1 are the timer's default branch and serve as extra frames, not as the slice's acceptance.

## Phases

| Phase | Work | Size |
|---|---|---|
| **L0 engine** | flutter_gpu and Impeller patches: 2D array and 3D textures, buffer and integer textures, R11G11B10F, RGBA16 UNorm, D16, MSAA depth reads, the uniform limit, compute (R4); gpu_smoke cases; a new engine release | L |
| **L1 shaders** | the Dart DXBC translator, its tests (all packs compile for Metal and Vulkan), the slicer's `shaders/` (R2), the bundle build, the player's loader; the program-selection function and its check against the oracle's 129 | L |
| **L2 frame skeleton** | `BuildFrame` with the exe's targets and pass order; BufferCamera, BufferObject, BufferInstance, the material buffers and pre-shaders; G-buffer and main pass for lightmapped static meshes with the lightmap only; FX_PostColor, SMAA, final resolve; T2 on those passes | L |
| **L3 lighting** | the light-environment gather (key, ambient, clustered local lights, light groups), the moment shadows (cascades, local lights, blurs, mips), HBAO, fog; the atlas-set choice; T2 on every pass | XL |
| **L4 post** | glow chain, motion blur, depth of field and Bokeh, the remaining post effects the treasure room's cameras use | M |
| **L5 characters and the rest** | skinning, cinematic lights, NPR lines and outlines, the alpha and glow materials, particles and text in S2's effects | L |
| **L6 acceptance** | T3 on A1/A2, real-time verification, T5, known differences; E6 with S2h | M |

Order: L0 ∥ L1 → L2 → L3 → L4 ∥ L5 → L6. Total XL, above the roadmap's L–XL because the engine work (L0) was not in it.

## L1: shaders (plan and rulings)

- **Where.** The pack reader (`FxPack`, program keys, each blob's binding table) and the exe's effect, feature, parameter and member tables are in `packages/telltale` (`assets/fxpack_s2.dart`, `fx_tables_s2.dart`): the pack is a Telltale format and both the slicer and the look need the tables. The DXBC decoder, the translator, the geometry fusion and the program selection are in `packages/mcsm_convert/lib/src/shader/` (R1): DXBC is not Telltale's, and the translator is a converter like the others. The tables are generated from the oracle's dump by `research/2026-11-03/s2d2/fx_tables_dart.py` and checked in, so nothing reads the exe at slice time.
- **Translation rules.** Every register is a `uvec4` read through bit casts in the type its instruction computes in, so moves keep bits; temps are `precise`; `mad` is `fma`, `dp#` the `fma` chain from the x product, `min`/`max`/`_sat` NaN-aware helpers that test bits, `ftoi`/`ftou`/`udiv`/bit fields/`firstbit_*` D3D's rules as helpers, `ne` unordered (formats/s2/shaders.md "Translating DXBC"). A `mov`/`movc`/`swapc` operand modifier is a float sign flip. Inputs and outputs are copied through `uvec4` shadows around the body function, so `ret` anywhere keeps D3D's semantics; vertex attributes are numbered 0..n−1 in register order (impellerc reflects no others) and the map is kept per shader. Textures and samplers are separate objects as D3D binds them: a `texture2D`/`texture2DArray`/`texture3D`/`utexture3D`… named by its parameter (with its `t` register in a comment) and a `sampler` (or `samplerShadow`) `s<n>` per D3D sampler register, at most sixteen, combined only at the sampling call; loads and size queries are samplerless; texel buffers are `textureBuffer` (owner decision on item I). SV_InstanceID and SV_VertexID leave out the base instance and vertex, the position is `invariant`, and a pixel shader's `SV_Position.w` is 1/`gl_FragCoord.w`. `precise` stays: without it NVIDIA's driver fuses some `mul`+`add` pairs as it does for DXVK's SPIR-V, which matches one more SMAA pass on the RTX but differs elsewhere and from Metal; with it Metal and Vulkan compute the same bits.
- **Geometry stages.** The packs' ten geometry shaders are FX_BokehRaster's (`BOKEH_GS`), each expanding a point into one four-vertex strip. They are fused into their vertex stage (`glsl_geometry.dart`): the draw becomes an instanced triangle strip, one instance per point, and each vertex runs the vertex stage for its point and the geometry stage up to the emit it keeps; the arithmetic is both stages', in order. A standalone geometry form exists only for checking against the exe on Vulkan.
- **impellerc and its options.** The patched engine's impellerc (`$MCSM_IMPELLERC`, else the newest engine build; `--metal-version=2.3`) builds every bundle; the SDK's refuses S2's shaders. Each entry names its backends (`metal_desktop`, `vulkan`) and carries `s2EntryOptions` (`tools/mcsm/lib/src/slice/shader_bundle.dart`): Metal preserves invariance (the main pass tests depth for equality with a depth pass drawn by other vertex shaders), Metal's fast math and spirv-opt stay on, and the GLSL leaves out Vulkan's float controls (the translator's `floatControls` adds them per shader if one ever needs them). The backend check chose these: on the treasure-room frame neither spirv-opt nor the float controls changes a pixel on Vulkan, fast math moves at most a level on a few dozen pixels on Metal, and no setting costs measurable GPU time on either (formats/s2/shaders.md "Backend settings").
- **GLES.** impellerc's bundles always carry GLES; the GLSL stands in plain derivatives and constant texture queries under `IMPELLER_TARGET_OPENGLES` and the bundle builds at GLSL ES 3.20; the split below drops GLES, which S2 does not use.
- **Programs.** A slice takes every program at quality 0 of its materials' pass CRCs (from the first pack holding the CRC, `_mem` first) with all static and dynamic feature combinations, plus every engine program of the `_mem` pack: a scene's camera picks its post features, and the intro's set left the recap's and BeaconTown's FX_PostColor variants out (FX_PostColor has 3,200 combinations, Particle 1,280; 5,247 engine programs in all). Which static features a mesh draws with and the frame's own engine-program choice are traced in L2/L3; that cut is also what shrinks the bundle most (the oracle's intro compiled 129 of the slice's 3,648 shaders).
- **Slice layout** (R2, as built): `shaders/programs.json` (format `mcsm.shaders/1`: programs keyed by effect, static and dynamic bits, CRC, quality and pack record, passes naming shader ids `<pack>_<index>`; per shader its stage, pack, index and DXBC checksum, binding table, uniform blocks, samplers, attributes and engine needs; the exe's tables) and `bundle/<metal|vulkan>/<k>.shaderbundle.gz` with `build.json` (per shader its bundle entry and shard, or why it waits). The shipped blobs stay in the packs (the editable source, referenced by pack, index and checksum) and the GLSL is a build intermediate removed after bundling (`mcsm shaders find` regenerates any of it); this replaces R2's copied `dxbc/` and kept `glsl/`. Each distinct translation is bundled once (`g<hash>`), impellerc runs on shards of 200 four at a time for Metal and Vulkan only, and each shard is split into a Metal-only and a Vulkan-only bundle, gzip-compressed: the player opens its own backend's, as it would pick that backend out of a whole bundle. On macOS each entry's MSL is also compiled with Apple's compiler, as the engine compiles it at run time, and a refusal is recorded per shader.
- **The player's loader** moves to L2, its first consumer; it gunzips a shard before `ShaderLibrary.fromBytes`.
- **Checks.** A unit test per opcode (an assembler in the test writes the DXBC; the GLSL line is checked and compiled for Metal and Vulkan); every vertex, pixel and compute shader of the five packs translates (gamedata test) and is compiled for Metal and Vulkan by `mcsm shaders compile`, with failures by cause; and the oracle comparison: in RenderDoc's replay of an oracle capture, each vertex, geometry, pixel and compute shader the frame uses is replaced by our GLSL rebound to DXVK's descriptors, and the targets (colour, depth, or a dispatch's buffers and images) are compared with the exe's, with a stand-in that writes constants measuring what the draws cover (`research/2026-11-03/s2d2/oracle/`, `mcsm shaders coverage` for which opcodes the checks prove). The backend check runs impellerc's own output: its Vulkan SPIR-V per setting rebound to DXVK's descriptors in the same replay (`spv_variants.py`), and its MSL on this Mac's Metal with each recorded call's buffers, textures, samplers and targets written out of the capture (`rdc_dump.py`, `metal_plan.py`, `metal_replay.swift`), with GPU times on both.

## L2–L6: the renderer (plan and rulings)

L2 to L6 are one piece of work, built in this order and checked as below.
- **CPU and GPU apart.** The frame is plain data (`FramePlan` in `mcsm_look/lib/src/render/`: targets, frame buffers, render passes with their draws, compute dispatches, each with its constant blocks, textures, samplers and storage). `FrameBuilder` builds it each frame from an `FrameSource`; `mcsm_look_scene`'s `FrameRunner` runs any plan on flutter_gpu. A plan made from an oracle capture (`research/2026-11-03/s2r/replay_plan.py`, the exe's own buffers) checks the GPU side alone; `s2_plan_check` compares our plan with that one member by member, which checks the CPU side alone.
- **One source for checks and play.** `RuntimeFrameSource` (`mcsm_game`) reads the camera, the scene's and agents' keys, placements, meshes, skeleton poses and UI scenes off a `Runtime`: the headless session's in the check tools and the player's replica in play, so what the checks compare with the oracle is what the player draws.
- **The pass groups** follow the exe's order (formats/s2/frame.md): skinning; local-light shadow maps, moment blurs and atlas mips; the G-buffer; linear depth and the depth range; HBAO; the key light's cascades (fit, cull, draw, blur, mips); the light grid; the main pass; glow; motion blur; depth of field; FX_PostColor; SMAA; the UI scene views; FinalResolve and the cursor. Programs are picked as the exe picks them (material programs by request and the exe's trimming rules, engine programs by effect and features); every constant buffer is filled as the exe fills it, in float32 where the exe computes in float32.
- **The player.** An S2 slice draws with `RenderHost`: each applied frame is built and submitted (two may be on the GPU), the painter shows the last finished frame's back buffer; a capture waits for each frame. The S1 host keeps loading the scene for particles and what S2 does not draw yet.
- **Checks.** T2 per pass: `s2_plan_check` against the A2 and first-choice captures, and our plan replayed on Metal against the capture's targets (`compare_targets.py`). T3: set A1 captured in the player along a route and registered with the D1 method (`research/2026-11-04/s2r/acceptance.sh`, `.py`), the treasure room's random idles pinned to the exe's (`idle_pins`). T4: D1 byte-identical and the S1 corpus. T5: the realtime player under the measure lock.
- **Known differences** are recorded where the exe's state is not reproducible (heap-address bits in the opaque draw order) or not yet traced; the engine's gaps are listed below with their workarounds.
- **Speed over bit-exactness** (owner decision 6). Slices carry the translator's fast form (plain temporaries, GLSL min/max, NaN-safe saturate): `precise` made impellerc's MSL call an unoptimised helper per multiply and add, and the fast form takes the treasure room's GPU time per frame from 18.4 to 5.9 ms at p50 for under 0.25 % of pixels a level or two off ([shaders](../../formats/s2/shaders.md) "Backend settings", KD-ep201-fast-shader-form). `MCSM_S2_EXACT_SHADERS=1` slices the exact form, and `translateDxbc(exact: true)` stays the default for the oracle checks.
- **What a slice ships.** The material programs its meshes can draw (`selectS2DrawablePrograms` over `s2DrawablePasses`: each material mirror's compiled passes, skinning from the mesh streams, lightmapping counted both ways for meshes the scenes' lightmap data lists; material props both ways), for either HBAO preference, plus the frame's engine programs; a draw that still misses takes its family's nearest program.

### State (the treasure room)

- The whole frame draws in the player from the replica: the plan check against the A2 capture stands at 3,313 same and 594 differing members (the camera's last bits, the scene clock, stale exe bytes, session state), against the first-choice capture at 4,334 and 1,103.
- Set A1, recaptured on the oracle with the idle phases pinned (`research/2026-11-04/s2r/oracle/acc_pins.txt`): 87 of 90 frames at s = 1.000 ± 0.005 on the current slice (fast form, program cut); the three others are the choice's appearance (f1020) and two frames where ours plays the next shot (f1680, f1770: the harness then ran the dialog waits on the wall clock; main's harness steps the counter and turns subtitles on, and A1 is to be recaptured with it).
- Real time on the reference Mac at the oracle's preset (release player, measure lock, a loaded machine): the frame build takes about 7 ms of CPU at p50 (10 at p95) and command recording about 5 ms; the GPU is busy about 6 ms a frame (Metal System Trace) and almost no frame is skipped; the frame gap is 15.8 ms at p50 and 22.5 ms at p95, with 7 % of frames over 20 ms: the UI thread, not the GPU, is what is left.
- The treasure room's slice: 3,465 shaders (3,651 before the program cut), bundles 63 MB for Metal and 102 MB for Vulkan (78 and 128 MB before the cut and the fast form), `programs.json` 11 MB.

### Next steps

- The player's window: the picture is stretched wide in a window that isn't 16:9; FinalResolve must letterbox to the real window size as the exe's resolve does (owner's first run, 2026-11-04).
- Scenes beyond the treasure room: in the owner's New Game run on the full Ep201 slice the recap and every scene after the treasure room draw nothing; find what the frame builder or runner assumes from the treasure room, make every scene draw, and add an acceptance frame per scene. The UI notification also draws without its background.
1. Live slice: reslice the treasure room with the current slicer (`mcsm slice … --views`, `tools/toolchain/env.sh` sourced so impellerc is found); then recapture A1 and the first-choice frame with main's S2 harness (deployed) and the idle pins, and rerun the acceptance.
2. The face's program (`mem_7578`, CRC d7ce24312bea55a8): the exe draws Jesse's head and eyes with a material of that CRC, which no copy of his meshes holds; the install's other holders are the Ep203 ghast's and Ep201's elder guardian's meshes. Find with the oracle which material the exe binds there, then make the slicer reach it.
3. The armour stands' `Sampler_sMaterialInput3` (mem_3798) is unbound at some views: the material's fourth input is not resolved.
4. Motion blur against a capture (the oracle's frame at cs_Enter_1 1.0 s is dumped in `data/evidence/s2r/oracle/mb.zip`, not yet compared), Bokeh where a camera uses it, the HBAO 1× and 2× paths.
5. The local shadow atlas's placements from earlier frames (the exe's allocator is ported; its history before the capture is not).
6. Enlighten E6 in adv_rivalTown and Cave Wonders ([enlighten](../../formats/s2/enlighten.md) "The renderer's contract"; slices in `data/work/slice-s2h3`, `slice-s2h4`).
7. The UI thread's remaining cost (p95 frame gap about 18.6 ms: the sim tick plus about 4 ms of command recording, mostly per-draw binds), the tablet preset from measurement, Vulkan on the workstation.
8. The opaque draw order (the exe's sort key holds heap-address bits) stays a known difference.

## Risks

1. **Engine work.** L0 touches Impeller on two backends; the GLES fallback would need GLSL ES 3.10+ and has no compute. Mitigation: Metal and Vulkan first (question 2).
2. **Shader count.** A slice may carry thousands of shaders; impellerc time and bundle size grow with them. Mitigation: the static-feature filter, one quality set by default, the bundle cached per slice.
3. **GPU arithmetic.** Translation keeps the instruction order, but Metal's fast math and drivers' transcendental precision differ from the RTX under DXVK; per-pass tolerances (T2) absorb this, as S1's look did.
4. **Pre-shaders.** `T3MaterialData.mPreShaders` (CPU-side expressions filling material constants) are not traced yet; they gate every material's constants (L2).
5. **Program selection.** The exe's choice of dynamic features per draw (which lights count as ENV_LIGHTING, CIN_LIGHTING, ENV_KEY_LIGHT_SHADOW) is traced in L2/L3; until then the oracle's 129 shaders are the check.
6. **RenderDoc replay** needs DXVK's descriptor heap and buffers off; the frames are the same, but a DXVK update could change that.
7. **Cost on the tablet.** The exe's high preset (HBAO medium, 4096 × 1024 MSAA cascades, a 16-layer moment array, clustered lights) is far heavier than S1's frame.

## Engine gaps for the next release

The renderer works around these without patching the engine; one engine release closes them at the end of S2d. Each names what it affects, the workaround in place and the flutter_gpu API that would close it.

| Gap | Affects | Workaround now | API needed |
|---|---|---|---|
| Depth clamp | The key light's cascade shadow maps, which the exe draws with depth clamp on, so occluders in front of a cascade's near plane land at depth 0 (pancaked) instead of being clipped | The cascade programs' vertex shaders clamp depth to [0, w] per vertex so nothing is clipped and hand the unclamped depth to the slice's `mcsm/depth_clamp.frag`, which clamps it per pixel (`GlslTranslator.clampDepth`); it costs the cascade pass its early depth test | `RenderPass.setDepthClampEnabled(bool)` (Metal `setDepthClipMode(.clamp)`, Vulkan `depthClampEnable`) |
| Colour write masks | The main pass's second target (glow mask): opaque draws without glow write it with mask 0, translucent glowing draws with mask 7 | The runner folds the mask into the blend state: a masked-out half (RGB or alpha) blends as (zero, one, add), which keeps the target's value exactly; masks that split the colour channels would still write all three (none in the treasure room) | `RenderPass.setColorWriteMask(int attachment, int mask)` |
| Stencil views | CS_DepthReduction's first pass reads the G-buffer's stencil (3 where a key-lit batch drew, 1 elsewhere drawn) through a uint view of the D32S8 depth target | Before a dispatch reads such a view the runner copies the stencil into an R32G32_UINT texture: one full-screen draw per value the stencil can hold, each testing for its value and writing it in `.y` (the slice's `mcsm/stencil_copy.vert` and `.frag`); a slice without them reads a stand-in that counts no pixel | `Texture.makeView(aspect: stencil)`, sampled as an unsigned integer texture |
| Mip chains one level short | Impeller caps a texture's mips at the bit length of its smaller side minus one, so 209 treasure-room textures lose their 1 × 1 level | Uploads stop one level early; only the smallest level differs | `createTexture` accepting floor(log2(max side)) + 1 levels |
| Format views (sRGB) | The exe draws and samples some 8-bit RGBA targets through sRGB views (PostColor's output, SMAA's final pass, FinalResolve) and others through UNORM views of the same bytes (SMAA's edge pass) | The runner keeps an sRGB twin of such a target: a pass drawing through an sRGB view draws into the twin and its bytes are copied back through a buffer after the pass; an sRGB read samples the twin refreshed the same way (two 3.7 MB copies per view per frame) | `Texture.makeView(format:)` for formats of one class (UNORM ↔ sRGB), usable as attachment and sampled texture |
| HostBuffer overflow | flutter_gpu's `HostBuffer.emplace` checks an emplacement's start against its block's end, not its end, so a 12 KB light block near a block's end writes past it and the frame fails; each overflow also grows the frame's block list for good | The S2 runner uses its own uniform ring (`UniformRing`: 4 MB host-visible blocks, four frames in turn) | `HostBuffer` fixed to move to the next block when `offset + length` passes the block's end, reusing a frame's blocks after `reset` |
| No depth bias setter | Draws whose state carries a depth bias (constant, slope-scaled, clamp) | The runner ignores the bias | `RenderPass.setDepthBias(constant, slopeScale, clamp)` |

## Owner decisions (2026-11-03)

1. **Engine scope:** Impeller and Flutter GPU are patched for texture arrays, 3D and buffer textures, the missing formats, a larger uniform limit and compute shaders (R4), on Metal and Vulkan; the compute fallbacks in R4 are not needed.
2. **GLES:** S2 requires Metal or Vulkan; S1 keeps its GLES path, and an S2 GLES path is later work only if a device needs it.
3. **Translator:** our own pure-Dart DXBC→GLSL translator, cross-checked against DXVK's SPIR-V dumps.
4. **Presets:** the exe's own graphics prefs in the F1 panel, the oracle's values on desktops, the tablet's default chosen from T5's measurement among the exe's own levels.
5. **impellerc at slice time:** yes; the slicer uses the patched engine's impellerc (`MCSM_IMPELLERC`, or the newest engine build under the data root), since the SDK's refuses S2's shaders.
6. **Exactness against speed (2026-11-04):** performance is not given up for one-pixel correctness; the bar is the D1 standard (s = 1.000 ± 0.005 on most frames, no visible failures), each trade measured per shader class, recorded in shaders.md and as a known difference, and the exact form kept behind a switch for the oracle checks.

