# Season-neutral code

Status: design (2026-11-13). The coordinator builds it; no agents.
Owner, 2026-11-13: "we really should generify things as much as possible *now* so we don't have problems *later*"; "scan all packages".
Decisions: [fidelity to the shipped exe](../../memory/decisions.md); the renderer's naming rule (code by function, no season folders or prefixes) widened to every package.

## Why

S1's and S2's code grew one after the other, so S2's work landed beside S1's as add-ons: `season2_*.dart` Lua files, `s2_*` runtime parts, `*_s2` readers and converters, an `s2/` folder of particles.
Behaviour that differs between the two exes hangs off one flag, `ChoreEngine.minecraft2`, read in about fifty places across the chore engine, the audio bridge and the game. Some places ask `season == GameSeason.s2` instead.
Each new feature then asks "which season?" again, and anything shared is found only by reading both halves.
A third exe (or S1's own trace of a binding S2 traced first) would need every one of those places touched again.

## The rules

1. **Code is named by what it does.** File, class, function and option names say what the code does, not which season first needed it.
2. **Per-exe behaviour is data, chosen once.** Where the two exes behave differently, the difference is a named rule with its source tag, for example "controllers step their time in float [ORACLE2 …]". Each exe's rule set is picked in one place: the season table (`GameSeason`) and the engine's rule presets. Code reads the rule, never the season.
3. **A subsystem with two exe models has one host.** Each model is named by what it is: by its file format (a reader of D3DMesh v18 or of T3MeshData), or, where both exes use the same class names for different behaviour, by its exe (`GameExe.gameApp`, `EngineRules.minecraft2`, `mcsm_particles/gameapp.dart`). Both sit behind one interface that the rest of the code calls. Particles, the frame builders and the format readers are such subsystems.
4. **Season names stay only where the season is the subject.** That means:
   - the install and season tables (`GameProfile`, `GameSeason`, the slicer's `SliceSeason`);
   - tables generated from one exe (`s1_types.g.dart`, `fx_effects_s2.g.dart`, …);
   - the oracle's per-exe harnesses (`tools/oracle/**/season2`);
   - traced facts filed by the exe they come from (`docs/formats/s2/`);
   - data tests and their slice variables, named by the data they read (`s2_newgame_data_test.dart`, `MCSM_S2_SLICE`).

## Inventory and targets (scan of 2026-11-13)

### mcsm_game: Lua bindings

- Today, eight `api/season2*.dart` files (about 1,200 lines) bind 98 names, but only for S2 sessions (`bindSeason2Api`).
- Every slice carries its exe's own name list (`engine_api.json`: GameApp.exe 1,263 names, Minecraft2.exe 1,425).
  - Every name bound today is in Minecraft2.exe's list.
  - The 35 season2 names missing from S1's list are exactly the S2-only exe names.
  - 18 season2 names are in both lists; S1's scripts reference 8 of them (`OverlayShow`, `OverlayShowLoadingScreen`, `GameMode`, `ResourceSetGetAll`, `SceneGetAgentSceneProps`, `AgentIsAncestor`, `FileGetExtension`, `NetworkAPICloudCheckLocalSize`), and S1 stubs them today.
- **Target:**
  - Each binding moves to its domain file:
    - agents and transforms (`AgentFindInScene`, `AgentRotateToWorld`, `AgentIsAncestor`, …);
    - scenes (`SceneAddWithOptions`, `SceneGetAgentPriority`, …);
    - dialog (`DlgPreSelectChoice`, `DlgEvaluateGetNextChore`, …);
    - math (`VectorNegate`);
    - chores and sound (`ChoreGoToPauseAndKill`, `SoundPlayEventByGuid`, …);
    - new domain files for overlays (`overlays.dart`), localization (`localization.dart`), cursor queries (into `selectable.dart`) and the render switches (Enlighten's names into `engine_misc.dart` or a `render.dart`).
  - `EngineApi.bind` takes an optional `tracedIn` exe set.
  - A session binds a name only when its exe's list (`engine_api.json`) has it and, if the binding carries `tracedIn`, its exe is in that set.
  - The 18 shared names are tagged as traced in Minecraft2.exe only, so S1 keeps its stubs until GameApp.exe's versions are traced. Removing a tag later is that trace's whole change.
  - `bindSeason2Api` and the season test in `session_lua.dart` go away.

### mcsm_game, mcsm_chore, mcsm_audio: behaviour rules

- Today, `engine.minecraft2` is read in:
  - the chore engine: the float controller clock, the controller pass visiting added roots, lines ending with their chore, mirrored movers, exact joint slerp;
  - the audio bridge: per-frame source setup, gating a block by its contribution, fresh music, snapshot fields;
  - the session frame: path movers' order, the visibility step, the held-render rule;
  - walking: the WalkAnimator's hidden rule, the speed with no source, the path mover's place reads, footsteps;
  - UI styles, input dispatch, scene callbacks, the session snapshot.
- `season == GameSeason.s2` is tested in dialog, boot (forced aspect), Text2 shrink and the Lua bind.
- **Target:**
  - An `EngineRules` value in `mcsm_chore`, the lowest package all three share, with one named, documented field per rule and two presets, `EngineRules.gameApp` and `EngineRules.minecraft2`.
  - The chore engine, the audio bridge and the game read `runtime.engine.rules.<rule>`.
  - `GameSeason` names its preset, and the session sets it once.
  - Rules that are facts of the season's menus or data rather than its engine stay `GameSeason` fields, as `newGameSave` and `markupFonts` are now.
  - The open S1 question of slerp-weighted additive animations (state.md, "Open for the owner") becomes one rule's preset value.

### mcsm_game: runtime parts

- `look/s2_visibility.dart` (skeletons mix only for agents drawn last frame or in view this frame) becomes `look/drawn_agents.dart`. It runs when the rule `skeletonsMixWhenDrawn` holds.
- `look/s2_material_runtime.dart` (T3MaterialData runtime property sets) becomes `look/material_runtime_props.dart`. It runs wherever the slice's materials carry runtime sets, which is data, not season.
  - The session getters `drawnAgents`, `materialRuntime` and `skeletonMixed` lose their prefixes.
- `ui/style_s2.dart` (Use New Style Idles) becomes `ui/style_idles.dart`, chosen by the project's own `Use New Style Idles` key where the slice has it, otherwise by a rule.
- `session/session_boot_s2.dart` (the save-file creator's new game) becomes `session/session_save_creator.dart`, chosen by `GameSeason.newGameSave` (data) as it is now.

### Particles: one host, two models

- Today, S1's emitters (`mcsm_particles` `ParticleEmitter`, GameApp.exe's `module_particleemitter.prop` model) are stepped by `mcsm_game`'s `RuntimeParticles` and filled by `TtFrameBuilder`.
- S2's emitters (`mcsm_particles/src/s2/`, Minecraft2.exe's `.particle` file and key model) are stepped and filled inside `FrameBuilder` (`FrameParticles`, `particle_state.dart`).
  - Both models already step on every game frame, built or not (`TtPlanMaker`'s `onApplied`; `FrameBuilder.advanceParticles`).
- Both exes use the same classes (ParticleEmitter, ParticleProperties, ParticleSprite) with different behaviour, so the models are named by exe.
- **Target:**
  - `mcsm_particles` exports the shared files (`ParticleCurves`, `SpriteDef`, the stable merge sort) and one library per model: `gameapp.dart` and `minecraft2.dart`, each with the exe's own names (`Particle`, `Emitter`, `Bucket`, `Xorshift`, `CollisionPlane`).
  - One host (N3b): emitter discovery (`module_particleemitter.prop` agents, VFX group entries), liveness, param re-reads on key changes and the emitter's world are written twice today, once over `Runtime` (`RuntimeParticles`) and once over `FrameSource` (`FrameParticles`). They become one host over `FrameSource`, with per-model emitters behind one interface. What stays per model: the step's dt (GameApp.exe's per game frame, Minecraft2.exe's per render step with the frames it skipped carried), the bone-attached emitter's one-frame lag (traced in GameApp.exe), the fill (vertices against maps). Checked by D1 byte-identical and S2's particle data tests.

### mcsm_look and mcsm_look_scene

- The builders stay two, by procedure, until R1 merges the lit geometry. They are named by function: `FrameBuilder` (the exe's pass list) and the Telltale-effects builder (`Tt*`). Their shared parts are already season-free.
- **Target:**
  - The look maths' two halves (`lighting/` and `render/lighting/`, `materials/` and `render/materials/`) are named by model inside one folder each: the four-light forward model and the LightEnv probe model; the TtMaterial keys and T3MaterialData.
  - The one-line `S1`/`S2` comments in shared files are reworded to the model they mean.

### Pipeline: telltale, mcsm_convert, tools/mcsm

- Readers and converters are named by format version, not season:
  - `mesh_s1`/`mesh_s2` become `d3dmesh_v18` and `d3dmesh_t3` (T3MeshData);
  - `cspk_s1`/`cspk_s2` become `cspk` and `cspk2` (`CompressedSkeletonPoseKeys2`, the type's own name);
  - `texture_s2` becomes `t3texture_v9`;
  - `material_s2` becomes `t3_material_data`;
  - `fxpack_s2` becomes `fxpack`;
  - `animation_s1` becomes `keyframed_animation`;
  - the converters follow (`convertMeshS1` becomes `convertD3dMeshV18`, `MeshS2Format` becomes `T3VertexFormat`, …);
  - `_isS2Mesh` becomes a version test.
- The slicer's `*_s2` parts become function names: `shader_native`, `slice_drawable`, `slice_programs`.
  - `shader_frame_s2.g.dart` stays (generated from Minecraft2.exe).
  - The cook's `s1_programs` becomes `tt_programs`.
  - The `S2…Fragment`/`S2QuadVertex` shader classes are named by what they draw.
- `mcsm_game`'s `tool/s2_*` checks (camera, cull, draw, frame state, light, motion, plan check and diff, scene) are named by what they check, and `route_plan` dispatches by the slice's season.
  - A check that works only on one season's builder says so in its usage line and refuses the other season's slices.

### Player

- `Session` and `BuildIsolate` choose the plan maker from the slice's season in one place (`PlanMaker.open`). There is no `s1` flag through the call chain.

## Phases

Each phase lands through the gate. The checks are the ones that say "unchanged":
- S1's D1 reference, byte-identical;
- the S1 data tests;
- S2c's treasure-room reference and S2's data tests (new game, rest, particles, snapshots);
- the corpus at the end (a major change: [memory](../../memory/rules.md)).

1. **N1, rules and bindings.** `EngineRules` with its two presets replaces every `minecraft2` read and every season test in behaviour. The Lua bindings move to their domain files behind the exe's list and `tracedIn`, with a test that each season's bound-name set equals today's.
2. **N2, game runtime parts.** Drawn agents, material runtime props, style idles, the new game: renamed and chosen by rule or data.
3. **N3, particles.** The two models are renamed, `ParticleHost` is built over `FrameSource`, and both builders fill from it. The checks are S2's particle data tests, D1 (its particles), and Ep101 and Ep106 route frames against the last good build.
4. **N4, pipeline names.** Readers, converters, slicer parts and cook, identifiers only: no string a slice or a cooked file holds changes, so the analyzer and the tests check it. Two names live in data and change with the next reslice or recook: the `_S2_<SEMANTIC>` glTF attribute prefix of T3 meshes (slicer and `mesh_streams.dart`), and the `S1Object` uniform block of the cooked Telltale-effects programs (`tt_programs.dart` and the `tt_*` builder).
5. **N5, tools, look folders and the player's plan-maker choice.** Then the docs (`docs/areas/*` code lists) and a final scan that finds no season names outside rule 4.

The final scan is code_shape's ratcheted `season-name` check, which runs in the gate: `S1`/`S2`/`Season2` parts of code words and `s1`/`s2`/`season2` parts of file paths, counted per package against the baseline, which holds only what rule 4 keeps (and fdlibm's `pS1`/`qS2` constants).
