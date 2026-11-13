# One renderer for S1 and S2

Status: design (2026-11-12). The coordinator builds it; no agents.
This is phase R2 of [our own renderer](2026-11-11-own-renderer-design.md), designed in detail, with the carry-overs from R0–R3 placed in it.
Decisions: [the same picture, our own way](../../memory/decisions.md), [graphics in native, editable formats](../../memory/decisions.md), [quality settings](../../memory/decisions.md), Metal and Vulkan only.

## Why

- S1 draws on flutter_scene's scene graph: the player binds agents to nodes (`apps/mcsm_player/lib/src/binding/`), `LookBinding` writes each node's TtMesh constants every frame on the UI isolate, and flutter_scene's encoder, patched 30-odd times, records S1's passes (TtShadows, glow, depth of field, FX_PostColor, SMAA; [look](../../areas/look.md)). That is ~13,000 lines in `mcsm_look_scene` and the player, plus the vendored engine.
- S2 draws through its own frame builder (build isolate), plan codec and runner over the slice's GLSL effects, cooked pools and arrays (~23,600 lines).
- So there are two ways to draw a mesh, two shadow systems, two post chains and two particle and text paths. Each speed or quality gain lands in one season only, and S1 keeps a GLES fallback that the renderer's design drops.

## The shape

S1 moves onto S2's machinery. S2's half is the newer one, proven against the exe and already shaped like the design: build isolate, kept draws, rows, GPU culling, cook. S1's half shrinks to an effect set and a pass list. The shared parts lose their `S2` names before S1's code uses them (M2's first step, owner 2026-11-13: no "s2" left in the look's shared code): `FramePlan`, `FrameRunner`, `ShaderIndex`, `ConstantBlock`, …, out of the `s2/` folders. Only what belongs to one season keeps its name, in a folder per season: its pass list, its constants from that game's keys, the tables generated from its exe.

- **One frame source.** `FrameSource` and its runtime implementation (`mcsm_game` `RuntimeFrameSource`) already read the shared runtime: agents with keys, world, visibility, meshes, bone palettes, text and texture swaps. S1 reads the same source.
  - S1's meshes come from its agents' keys, as its scene binding finds them today (render scales, alternate meshes, Location Info re-parenting).
  - Its bones come from its skeletons, in the palette order its rig GLBs name.
  - Where S1's binding does something the source lacks, the source gains it for both seasons.
- **One build isolate, one codec, one runner.** S1's frames are built on the build isolate from a replica, as S2's are. The plan types, the codec, the runner, the block stores and the pulled tables are shared unchanged.
- **Two builders over shared parts.** Each season has a frame builder: S2's is today's; S1's is new.
  - S1's builder emits S1's pass list as plan passes: the G-buffer; the per-caster shadow atlas (instanced across tiles); the occlusion filter; the main passes with S1's four-light forward shading; outlines; glow; depth of field; FX_PostColor; SMAA; particles; world text; UI scenes.
  - Its constants come from `mcsm_look`'s S1 maths, which is pure Dart already: `LookFrame`, light selection with fade and hysteresis, `materialParams`, the shadow fits, the occlusion filter, glow and post keys.
  - The two builders share what is not the exe's per-season procedure: kept draws and rows by agent keys, mesh resources, skinning in one dispatch, UI views, the targets' allocation.
- **S1's effects as GLSL programs.** The 14 `.fmat` materials and the `tt_*` shaders become an S1 effect set beside S2's `effects/`, readable GLSL in the same framework: named blocks, `TEX(n)` and the `PULLED` vertex form from the start.
  - S1's surfaces are few (TtMesh's opaque, additive, blended and blended-with-depth forms, outlines, particles, text), so S1 has a handful of programs with materials as data. That is the model R1 wants for S2's Mesh.
  - The cook compiles them per slice into `cooked/`, as it compiles S2's pulled programs; no app rebuild is needed for an effect edit.
- **S1's slices cooked.** `mcsm cook` takes S1 slices: their glTF meshes into pools (S1's GLBs are float glTF already), PNG textures into arrays, S1's material keys (from the agents' props through `AgentLook`) into material records. S1's slices keep their editable form unchanged.
- **Fidelity.** S1's picture must stay S1's: D1 and the capture sets, old | new.
  - The arithmetic of S1's shaders is kept where it can be, so many frames stay byte-identical.
  - Where vertex pulling or float order moves bits, the new frames are compared within the S2 compare tolerance, and then D1 is re-taken once with the new renderer, as the parent design says.
  - Game state is untouched: the corpus, D1's events and audio, and the route fingerprints stay as they are.

## Phases

Each phase lands through the gate. The old S1 path stays the default and selectable until M4 removes it.

1. **M0, inventory.** For D1's frames and the heavy S1 scenes (TownFair, the recap, WildernessTile, EllieWitherstorm, MagnusCourtyard), list each frame's passes, draws, programs, constant blocks and targets (`MCSM_DRAW_CENSUS`), plus S1's per-object constants and where each comes from. Output goes in `research/2026-11-12/merge/`. It fixes the pass list and the effect set's blocks.
2. **M1, S1's effects and cook.** The S1 effect set in GLSL; `mcsm cook` on S1 slices (pools, arrays, material records, the compiled programs). This is checked by the cook's own checks (meshes' triangles and the arrays' layers as the slice has them) and by a differential render of each program against its `.fmat` form on the same inputs.
3. **M2, S1's builder and source.** The frame source over S1's runtime, S1's builder and `s1_route_plan` (the headless plan, as `s2_route_plan`). Each pass is checked as it lands, in the player behind `--renderer=new`, by captures of its targets against the old path's (G-buffer first, then shadows and occlusion, then the main passes, then post).
4. **M3, the whole frame.** Particles, world text, UI scenes, the cursor and overlays, held frames (RenderDelay), captures (`--record-frames`, the capture sets), the F-key debug views the old path has. D1 and the capture sets old | new on Metal and on Vulkan (the workstation's RTX, and the UHD 620 laptop as the low end).
5. **M4, the switch.**
   - The new path becomes S1's default, and D1 is re-taken if it moved (said in the landing).
   - Removed: S1's old path (scene binding nodes for drawing, `LookBinding`, TtShadows, TtGlow, post, instancing, the `.fmat` materials) and the GLES fallback.
   - flutter_scene stays only for what the player still uses outside 3D drawing, if anything.
   - The docs' areas merge: look and s2's renderer sections become one renderer page (the shared types lost their `S2` prefix in M2's first step).

## Carried in from R0–R3

- **Quality settings, the rest.**
  - HBAO off becomes a setting with no program variants. The Mesh effect's AO term is `min(1 − texel, 1)`, so leaving HBAO's passes out and binding the HBAO target cleared to zero gives the same arithmetic as the programs without the HBAO bit. HBAO's lower presets (1–2 at full size, 4 at quarter size with 2 × 2 layers) are passes of our own, checked against the exe where the oracle can set the pref.
  - The renderer reads the game's own prefs each frame (the ones S2's Options menu sets); the F1 panel offers the graphics options live through them.
  - S1's Render Quality joins the same options with M3.
  - Done before M0 (small, independent).
- **The NVIDIA baseline.** The free walk's replayed plan on the workstation's RTX under Vulkan, per-pass GPU times (timestamp queries in the runner, Nsight for counters), beside the Mac's. Done before M2, so S1's passes are measured on both from the start.
- **R1, our own lit geometry for S2.** One Mesh program per lighting key with materials as data, then the lighting split from the material (the parent design's R1 and texture model). It comes after M3: S1's effect set proves the materials-as-data form and the runner's texture model first, and R1 then has one renderer to land in.
- **The skinned cascade rows** (as rows their maps differed): traced when the cascades are next touched (R1 or S1's shadows in M2).

## Risks

- **S1's frame on the build isolate.** S1's look runs today on the UI isolate's replica. On the build isolate, its inputs (Lua's light composer results, LightEnv probes, chore texture values) must be in the replica the build isolate keeps. M0 lists them, and anything missing becomes part of the snapshot both replicas apply.
- **flutter_scene behaviours S1's picture depends on.** These include P1's draw order among equal-depth surfaces, its blend and depth state defaults, and the joint texture's precision. The M2 captures find them per pass, and each is written down where the new path reproduces it.
- **The GLES-only machines.** They lose S1 at M4, as decided. The player says so at start.

## Plan (M0, M1)

Work in the coordinator's worktree `data/work/src-render` (branch `render`); each step lands through the gate.

1. **M0 inventory.**
   - Run the draw census (`MCSM_DRAW_CENSUS=<file>,90`) on D1's treehouse capture and Ep101's TownFair.
   - Read S1's pass order and inputs from `LookBinding`, `TtShadows`, `TtGlow` and the post classes.
   - Write `research/2026-11-12/merge/s1_frame.md`: per pass its targets, programs, blocks and draw counts; per TtMesh parameter its source in `mcsm_look`.
   - Map each S1 post shader against S2's effects that do the same arithmetic. S1's GlowPrepare is S2's `post/glow_prepare.glsl` up to the input decode (RGBM against exposure).
2. **M1a, the S1 effect set's frame.**
   - `effects/s1/` beside S2's: TtMesh as one GLSL program family (its four blend forms as defines), its 40 parameters as the block `BufferTtMesh`, the lights, fog and SH as the `.fmat` has them.
   - Outlines, shadow caster, occlusion and filter, particles and text.
   - S1's post programs as S1 has them first (exact); folded into S2's effects where M0 finds the same arithmetic once M2's captures hold.
   - Done (2026-11-13) as a cook step rather than hand-kept files: `mcsm cook --programs` on an S1 slice converts the GLSL flutter_scene's build emits from the `.fmat` sources (`cook/s1_programs.dart`: includes inlined, conditionals resolved but the backend's, textures paired with samplers, indexed vertex inputs, the instance attributes from a block `S1Object`), so the arithmetic is the emitted text's and the `.fmat` files stay the editable source until M4; the treehouse's 38 programs (TtMesh in its four forms with skinned, unskinned and depth vertex stages, its depth and shadow surfaces, outlines, particles, text) compile for Metal and Vulkan and the shader index reflects them (blocks with the instance name on the next line, std140 matrices: `shader_source.dart`). S1's own shaders convert the same way, from their bundles' manifests (`mcsm_look_scene/tt_*.shaderbundle.json`: glow, depth of field, post colour, SMAA, the shadow casters, occlusion and filters, the instanced stages) with flutter_scene's full-screen vertex stage; every other vertex input takes the indexed form too (`vsi<n>_INSTANCE<k>`). All 67 compile.
   - Where they live: the shader index indexes every file under `shaders/programs/<folder>/<shard>/` as a shader by id and reflects its blocks, textures and samplers from the GLSL (`shaderRecordFromSource`); only the exe's programs need the hashed key names. So S1's programs are complete GLSL files in folders of their own (`S1Mesh/0/opaque.vert` …), named by the builder by id, with std140 blocks of their own (sized as R3's own blocks are, `shader_source.dart`), not entries in the exe's buffer tables.
3. **M1b, the cook on S1 slices.**
   - `mcsm cook` reads an S1 slice: pools from its float glTF meshes, arrays from its PNGs.
   - S1 material records from the agents' props (`AgentLook`, `TtMaterial`).
   - The S1 programs compiled into `cooked/` with the slice's shader index, so `ShaderIndex` (to become `ShaderIndex`) finds them.
   - Checked by `check_cooked.py`'s mesh and layer checks on the treehouse and Ep101.
   - Found (2026-11-13): S1's float glTF meshes cook into pools as they are (the treehouse: 992 meshes in 11 pools, 13 left without an editable form). Its textures are PNGs with per-level `mip<n>.png` files and a JSON sidecar, no KTX2, so they make no arrays yet. M2 draws S1 through the plan's records first (a texture bound per draw, as S2 did before its rows), so S1's arrays come with its rows: KTX2 layers from the decoded levels.
4. **M1c, differential checks.**
   - Each S1 program, drawn by the runner from a hand-made plan of one draw, against the old path's `.fmat` output on the same constants (a capture of one mesh in the treehouse).
   - Byte-identical where the arithmetic is kept; within tolerance where vertex pulling changes it.

M2 to M4 get their own plan once M1 lands, from what M0 and M1 find.

## M0 findings

- **S1's frames are small.** Census by `research/2026-11-12/merge/census_summary.py` (2026-11-12, in real time on the reference Mac).
  - D1's treehouse frames hold 145–252 draws. The heaviest has 167 opaque, 34 G-buffer (DepthPrepass), 25 shadow-map, 6 translucent and 13 post draws, over 6 pipelines, 173 materials, 87 textures and 23 agents.
  - Ep101's route from 900 s (the forest stage, the treehouse, the wilderness) peaks at 1,409 draws, of which 1,119 are per-caster shadow-map draws (1,148 skinned in all), with 190 opaque and 20 translucent, over 9 pipelines and 444 materials.
  - No draw is instanced (the instanced colour pass is off, as perf.md records).
  - So S1's cost is its shadow casters, drawn once per light and caster. That is the work S2's rows and GPU culling already take off the CPU for the cascades, and it is M2's first target after the picture holds.
- **S1's post is S2's old post with another storage.**
  - S1's GlowPrepare (ps 4054) is S2's `post/glow_prepare.glsl`: threshold and intensity against the glow mask, × 0.5, the peak kept in alpha.
  - Its GaussianBlur (ps 4061) is `post/gaussian_blur.glsl`'s 1 4 6 4 1.
  - Its combine (ps 4056) adds the four levels at twice their stored peak as `post/glow.glsl` does.
  - What differs is S1's RGBM storage of the HDR colour (`tt_glow.glsl`'s encode and decode) and the √ · 0.25 display step where S2 has the exposure scale. So once M2's captures hold, S1's post folds into S2's effects with an `S1_RGBM` define for those reads and writes, instead of staying a second set; M1 converts S1's own as they are, so the pictures hold exactly first.

## Plan (M2)

0. **The renderer's code without season names** (owner, 2026-11-13). Done: `mcsm_look/lib/src/render/` holds it all by function (the frame plan, JSON, codec, shader index and reflection, constant blocks, frame source; `builder/` the frame builder and its passes, `buffers/` the constant buffer fills, `materials/`, `lighting/`, `tables/` the exe's generated tables), `mcsm_look_scene/lib/src/render/` the runner and its parts; no `s2/` folder is left in the look, as S1's code has no `s1/` one, and every S2/s2 prefix of mcsm_look, mcsm_look_scene and mcsm_render is gone (369 names, descriptive where a bare one would clash: `keyBool`, `T3Material`, `CameraBufferView`, `BoundingSphere` …); the free walk's plan byte-identical. Kept for now: the plan JSON's format tag `mcsm.s2frame/1` (stored plans), the command-line flags and environment variables (`--s2-replay`, `MCSM_S2_PULLED`), and mcsm_game's and the player's S2 classes, renamed as S1 starts using them.
1. **The frame source.** S1 reads the runtime frame source (`RuntimeFrameSource`, mcsm_game `look/runtime_frame_source.dart`). Found (2026-11-13, `mcsm_game/tool/frame_source_probe.dart`): it reads S1's treehouse as it is: the shown camera (`cam_cutsceneChore`, `cam_olivia_OTS`), 58–60 drawn agents with 231–278 meshes, the skinned agents' skeletons. Its agents, keys, meshes (`D3D Mesh List`, `D3D Mesh`, the manifest's), visibility, shared skeletons and text are generic Telltale. S1's additions (render scales, alternate meshes, Location Info re-parenting, as `scene_binding.dart` does them) go into the source for both seasons where S2's own data has them too.
2. **Skinning: one for both seasons.** S1's skinned meshes are posed by S2's batched compute skinning (`mesh_skin_batch.dart`, from the source's bone palettes) and drawn by S1's unskinned vertex stages. The old path's joint-texture skinning in the vertex stage is not ported. Its float order differs (joint × inverse bind in Dart, against the palette's 3 × 4 rows), so skinned meshes compare within tolerance, not byte for byte.
3. **The builder.** `mcsm_look/lib/src/render/builder/` (`TtFrameBuilder`, S1's effect names, no season folder): an S1 frame builder emitting the shared plan types (`FramePlan`, `RenderPassPlan`, `DrawPlan`) on the build isolate, from `mcsm_look`'s S1 maths (`LookFrame`, `AgentLook`, `packLighting`, `materialParams`, the shadow fits, the occlusion filter, glow and post keys). It reuses the shared parts (frame context and targets, full-screen draws, kept draws by agent keys, mesh resources, UI views) and adds S1's passes in its order (the M0 census): the casters' shadow atlas, the G-buffer (DepthPrepass), the main opaque and translucent passes, glow, depth of field, PostColor, SMAA, the resolve.
   - Its inputs, from the code (2026-11-13): each draw's `MaterialParams` comes from pure `mcsm_look` functions (`LookFrame.solve`, `packLighting`, `materialParams`, `surfaceMapParams`, `detailParams`, `specularOn`) wrapped by `LookBinding`'s node-bound caching and a few helpers of its own (`_constantsFor`, `_spec`, `_modeOf`, the alpha path). Those helpers move into `mcsm_look` first, so the old path and the builder compute a draw's block through the same code: equal blocks by construction, the captures then checking matrices, state and passes.
   - S1's meshes reach the runner as the look's import packs them (`tt_meshes.dart`: `packGltfPrimitive` in flutter_scene's native frame, each primitive a `<glb stem>#<k>` mesh): the old path's vertex and index bytes.
4. **Compared pass by pass.**
   - First the main passes and the resolve, against the old path with its post off on both sides (`--glow=off --aa=off`, frames without depth of field).
   - Then the shadows (atlas, occlusion, filter), then each post pass turned back on.
   - On D1's treehouse frames and Ep101's route frames, through `--renderer=new` on S1 slices (`s1_route_plan` writes the plans headless, as `s2_route_plan` does).
   - Byte-identical where nothing but the source of constants changed; within tolerance for skinned meshes and anything vertex pulling touches later.
   - The main opaque pass, first (2026-11-13; `tt_frame_builder.dart`, `mcsm_game/tool/tt_route_plan.dart`, the plan replayed with `--s2-replay` over the slice's meshes and textures and the cooked S1 programs). D1's treehouse at 5.5 s, against the old path's capture with glow and AA off: the same camera (TtCamera is flutter_scene's camera bit for bit, `tt_camera_test.dart`), geometry, materials, textures and lighting.
     - 53 % of the pixels identical, 84 % within 8 levels; most of the rest are one level, whole texels (float order: the builder places agents from the source's float32 world, the old path from float64 node matrices; the first frame's lights have no fade history).
     - Not drawn yet: the UI (the subtitle), the shadows' receivers, translucent sets, and the meshes placed by local-transform palettes (the banners: `mLocalTransformPaletteIndex`, LookBinding's LocalTransformEntry).
     - The back buffer is flutter_scene's own resolve in its display mode (mcsm P16: un-premultiplied, clamped, no sRGB encode), cooked with S1's programs; S1's display decode is the old path's off-by-default alternative.
     - The old path computes its constants through the moved helpers: D1 identical (frames, events, audio, fingerprint).
   - The meshes whole (2026-11-13): skinned meshes (each agent's rig, `outputs.rig`, packed with joints; S1's skinned vertex stage and its joint texture, mirrored(agent world × posed joint × the rig's inverse bind) as the look's joint nodes give it, the side a power of two so no joint straddles a row; the frame source's `joints`, the posed chain without the rest inverse; not S2's compute skinning, which the plan had: S1's own stage keeps the old arithmetic), translucent sets (blend, add, blend with depth; premultiplied "over" or the material's multiply and subtract; after the opaque draws in the look's sort order), local-transform palette sets, render scales, and each mesh's `Mesh <stem> - Visible` key over the scene's loaded visibility. D1's treehouse at 21 s (Jesse, Olivia, Axel, Reuben in the treehouse): 52 % identical, 80 % within 8 levels; what differs is the UI (choices, subtitles), particles (Olivia's redstone), shadows and a few banners hung from a group's named node.
   - The shadows (2026-11-13, `tt_shadow_plan.dart`): from `mcsm_look`'s pure fits, not TtShadows' flutter_scene machinery (merged prepass, retained draws, instancing).
     - Type 3: a 1024² map per caster (the look's cast test, `castsFor`; boxes from the bone-palette spheres under the pose, else the stored bounds; `fitCaster`) in a tile of the R32F atlas, the info rows as a uniform block, the occlusion pass over every opaque TtMesh set (`tt_shadow_occlusion8`), FX_OcclusionFilter both ways, the receivers' `shadow*` constants reading the filtered buffer. D1 at 21 s: the shadowed pixels (Jesse's collar, Olivia's shoulder) average 90.0 against the old path's 88.7.
     - Type 9: each cascade fitted over the camera's split (`cascadeSplits`, `fitCascade`), after the type-3 maps. Ep101's ForestStage at 45 s (entered as the debug menu does: `tt_route_plan --scene=Minecraft101:ForestStage`): four cascades of the fair's crowd, their shadows on the grass. No old-path capture of it yet.
     - Type 5 projectors: their rows, masks and map. Not seen on screen yet (TownFairDestroyed's bridge shots).
     - Not ported: the screen tiles (the maps apply wherever they reach, as `MCSM_SHADOW_TILES=off`): a speed-up, no pixel.
   - The display steps (2026-11-13, `tt_post_plan.dart`): the glow (its mask over its own depth with flutter_scene's flat mask and SceneGlow's emissive variants, CreateBufferRGBM, GlowPrepare, the three RGBM blurs, the composite), the depth of field over the opaque prepass's linear depth (TtMesh's depth surface), FX_PostColor (the steps float when the glow carries its colour into it). The old path's `--glow=off` turns its whole post chain off, DOF included: against its capture with them on (AA off), D1 at 5.5 s is 92 % within 8 levels (mean 3.4), at 21 s 81 % (the UI and an undrawn object on the left).
     - The cook keeps every resource an S1 program's source declares (the keep-alive terms a test that never passes): the runner binds by the source's reflection.
   - SMAA (the prefs' choice where the scene takes the frame's anti-aliasing; the slice's lookups as their exact bytes) and the particles (`ParticleSource`: the player's emitters moved into mcsm_game as `RuntimeParticles`, D1 identical; TtParticle over flutter_scene's plain unskinned stage, now in S1's cook) (2026-11-13). An agent's render scale now applies on its local side: the redstone in Olivia's hand had been drawn at half its place.
   - M3's first step (2026-11-13): `--renderer=new` draws an S1 slice's 3D frame through this renderer in the player (`S1PlanMaker` behind S2's look host, built on the UI isolate over the replica; the programs from the slice's `cooked/`), S1's UI scenes and cursor then still drawn over it by their old hosts. D1 (24 frames, against the old path's run of the same build): the first frames byte-identical, every frame at least 98.6 % within 8 levels, 99.85 % on average; what differs is one or two levels on the skinned characters. Real time: 9.6 ms of GPU work a frame (p50, M2 Pro), 3.6 ms to record. A held frame (RenderDelay) shows the last drawn, as S2's does (the exe's way; `MCSM_CAPTURE_HELD=state` for the old path's).
   - S1's plans on the build isolate with an isolate sim (`S2BuildIsolate` with S1's maker): D1 in real time at a median frame gap of 8.5 ms. Ep101 along its corpus route (60, 150, 300, 500, 800 s, against the old path): every frame at least 98.4 % within 8 levels (150 s 99.4 % identical) once the agents read through their scene's entries, every scene's emitters are taken and the light probes are sampled at the agent's LightEnv node (the head) for agents with LightEnv on, as the look samples them; D1 then 99.95 % within 8 levels, 99.8 % of its pixels identical.
   - Toon outlines (the hulls of sets with bit 21 when `Render Toon Outline` holds: combat's enemies) are in the builder, not yet seen on screen. No S1 slice turns `Emitter - Soft Depth Test` on or gives a type-6 light a spot texture, so soft particles and Gobo Color have no data to draw.
   - The 3D scene's texts (2026-11-13, `tt_text_plan.dart`): Text2 agents laid out through `Text2Params` and the page playback, WorldXYZ and Screen, shadows then glyphs per font page over the background box, at their render layer among the blended draws (Ep101's booth signs).
   - Ep104 and Ep108 along their corpus routes (100–1300 s, 2026-11-13): after the look's texture overrides (`<stem> - Texture`, the Shader* swaps and hides; a swap missing from the slice keeps the set's own, else Ep108's Jesse drew black) every frame 99.1–100 % within 8 levels of the old path; D1 then 99.98 %, Ep101 98.1–100 %. The emitters step on the game's time a 60 Hz frame at a time, and a capture draws only its shots (Ep104's run in minutes). The rain's streaks fall elsewhere than the old path's (the emitters' random sequence over the substeps), their width the same. Ep105 (150–1300 s) 99.5–100 %.
   - FXAA where the prefs pick it (type 1, or render quality level 1): flutter_scene's stands in for S1's level-1 pass, as in the look.
   - The whole frame (2026-11-13, `tt_views.dart`): each UI scene and each other drawn 3D scene (the episode recaps' frame over their flashbacks) is drawn after the shown one as its own layer, in the game's scene order: its own look (`LookFrame` per scene), camera and depth, cleared transparent, its display chain (a UI scene without glow or depth of field, as the look's simple path), then laid over the back buffer premultiplied. The frame's anti-aliasing takes the first unbroken run of scenes that take it. The shown scene is the player's (`firstDrawn3dScene`), and each scene's emitters draw in its own frame only. The scene hosts load no meshes; the session paints the cursor and the overlay model over the frame as for the old look. The shadow atlas and the display targets are named by their size and format, so the layers reuse the frame's targets.
   - The emitters step on each snapshot's own dt (`FrameSnapshot.dt`), paused or not, as the look's binding steps them: Ep106's sky at 500 s (its fog emitters) went from 85 % to 100 % within 8 levels. A capture builds the frames of the second before each shot, so a shot a RenderDelay holds shows the frame drawn last.
   - The emissive and detail maps sample with their texture's own address modes (the sidecar's wrap, as the exe's sampler apply sets them). The old look samples the emissive map clamped: Ep106's glowstone lamps at 1300 s are brighter than the old path's there (95 % of that frame within 8 levels), the new path being the exe's. The fireplace's flames take other shapes than the old path's (their random sequence; the same mean).
   - With the UI in the plan, against the old path: D1 every frame at least 99.98 % within 8 levels (with `MCSM_CAPTURE_HELD=state`: the old path's capture draws a held frame's state, the new one the frame drawn before it, as the exe's captures), and along the corpus routes (A, five times each) Ep101 98.1–99.8 %, Ep102 99.4–100 %, Ep103 99.2–100 %, Ep104 99.7–100 %, Ep105 99.6–100 %, Ep106 99.9 % (500 s) and 95 % (1300 s, the lamps), Ep107 99.5–100 %, Ep108 99.7–100 %.
   - The live S1 slices carry their programs (`cooked/shaders`; an S1 cook writes no pools).
   - Left: Vulkan (the workstation); then M4 (`--renderer=new` the default, the old path and GLES removed).
