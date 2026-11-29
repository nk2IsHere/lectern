# One frame builder

Status: plan, rewritten 2026-11-26. Step B3 of the [prismarine project plan](2026-11-24-prismarine-project-plan.md),
after [S1's cook](2026-11-24-s1-cook.md). The coordinator does the work itself.

## Where it stands

There are still two frame builders, both in `packages/mcsm_look/lib/src/render/builder/`:

- S2's `FrameBuilder`: 52 files, about 16,000 lines. It runs Minecraft2.exe's groups in order: collect, skinning,
  local shadows, dusters, G-buffer, depth, HBAO, cascades, light grid, main, post, UI.
- S1's `TtFrameBuilder`: 16 `tt_*.dart` files, about 6,100 lines. Per scene it makes the render textures, the
  shadow atlas and occlusion, the main pass, the display chain (glow, depth of field, PostColor, SMAA or FXAA), and
  lays the UI scenes over the shown scene. Its input is the frame source and S1's `LookFrame` (lights, keys, probes).

The player has a plan maker per builder (`FramePlanMaker`, `LookPlanMaker`) and picks one by the slice (`PlanKind`:
`shaders/` in the episode means the exe's passes). Both plan makers already read the same `RuntimeFrameSource`.

What is already one:

- below the builders: prismarine's runner, plan types and codec, the frame context and kept slots (folds 1–3b,
  2026-11-25), and the pulled path: since 2026-11-26 every pass that draws S1's meshes pulls from the cooked pools and
  arrays as S2's do (the S1 cook spec, "Open");
- the cooked forms: geometry pools (gzipped), texture arrays, pulled programs, for both seasons.

What is not: everything that plans a frame. The survey ([research/2026-11-24/merge](../../../research/2026-11-24/merge/survey.md))
lists the parts side by side; its verdicts still hold. Twelve parts are the same function in two forms, eight are a
season's own procedure, two are gaps by design.

## The goal

One `FrameBuilder` and one plan maker. The builder owns what both exes do one way: targets and slots, the camera
block, kept draws, mesh draws over pools and arrays, skinning, particles' draws, text, UI views, screen overlays,
cursor, render scale. A pass set adds an exe's own passes in its order with its constants: the effect passes
(Minecraft2.exe's groups) and the look passes (S1's shadows, forward main pass, display chain, outlines, render
textures, stage duplicates). Files are named by function; no `tt_`, `s1`, `s2` (owner, 2026-11-13).

## The steps

Each step lands on its own through the gate and checks:

- D1 byte-identical, unless the step says why it moves: an invisible move (scattered edge pixels, a level or two) takes
  a new reference in the landing, its cause found first; one that may show goes to the owner as a before/after picture
  (owner, 2026-11-26);
- S2's plans byte-identical over a replay: `route_plan --digests` on the treasure room route and on Ep201's;
- S1's plan digests on D1's route (`tt_route_plan`, fold 1) where the step touches S1's planning;
- the allocation lint, and the release replay's allocation per frame where a hot path moves.

### M. Measure first

- **M1, the draw census.** `MCSM_DRAW_CENSUS` over D1 and the heavy scenes of both seasons (S1: the town fair,
  the temple hub, Ep105's fortress; S2: the treasure room, Beacon Town, Ep205's control center): draws per pass,
  kept and rebuilt, rows, skinned, by kind. The survey's missing half; it sets which parts carry the frame.
- **M2, the baseline.** Release replays of the same scenes: CPU build time, GPU time, allocation per frame. Every
  later step is measured against it.

### P. Our own programs for the shared parts (owner, 2026-11-26)

The parts both exes do one way draw with programs of our own design, the same for both seasons: S2 stops using
Minecraft2.exe's translated programs for them (`SceneSimple` for the overlays and the cursor, its text, particle and
post programs) and S1 its hand-written `tt_*` ones. A season's picture may move by little; S1 is checked by D1, S2
by captures against the exe, under the rule above for new references.

- **P1, the program set.** A program tree of our own (`packages/mcsm_look_scene/shaders/frame/`, effects by function)
  cooked by the player's `prismarine.yaml` as a shader entry, shipped in the app and loaded at start; the slices'
  assets find a program of the set by its id beside their own. A first program, the screen quad, proves the path in
  both seasons. Done (2026-11-26): `shaders/frame/Frame/quad.*`, the player's shader entry `frame` and its build hook
  (`cookHook`), `FramePrograms` loaded by the render host from the app's assets, `Assets` finding its ids; the shared
  draw is `screenQuadDraw` (`screen_quads.dart`).
- Each step of B then moves its part onto a program of the set, as it moves the part's code.

### A. One plan maker

Done with C (2026-11-26): the two plan makers differ by what each builder needs (S1's look per scene, its particles
and its scene layering; S2's Enlighten, dusters, cursor, warm-up and forgetting), so one plan maker before one builder
would only wrap the two behind an adapter that C replaces.


### B. The shared parts, one at a time

In this order, small first, each its own landing. S1's form goes, S2's file becomes the function's, renamed if its
name is a season's.

- **B1, targets.** In C: S1 already declares its targets into the shared frame context; only `FrameContext.target`'s
  check differs.
- **B2, the camera.** Done (2026-11-26). Both seasons' cameras are the exe camera maths of `camera_buffer.dart`
  (`viewMatrixOf`, `perspectiveInto`) from the camera agent's rotation and position; each exe's block keeps its own
  layout (S2's BufferCamera, S1's FrameInfo and ViewInfo). S1's camera (`MirroredCamera`, which replaces `tt_camera`'s
  flutter_scene arithmetic) is that maths in S1's mirrored frame: its depth not reversed, its z column negated, so a
  mirrored point's clip position is the exe camera's. Its numbers agree with the old camera's to float rounding, which
  moves D1's polygon edges by single pixels (a few hundred to a few thousand a frame); a new D1 reference is the
  owner's to approve.
- **B3, render scale.** Done (2026-11-26). Both seasons scale through our upscale programs
  (`shaders/frame/Frame/upscale_rows.frag` and `upscale_columns.frag` over one body and the screen quad's vertex
  stage, `upscaleDraws`), with S2's filter arithmetic in its order; S1's `@w` targets stay its own. Without our
  programs (a debug build) a render scale keeps the view's size (`ownPrograms`, set by the plan makers). S2's set A1
  at 70 % moves by one or two levels in about 700 scattered pixels a frame: the live S2 was cooked on Linux, whose
  Metal programs are source the Mac compiles on load, while our set is compiled ahead; the two compiles round a last
  bit apart. At 100 % the set is pixel-identical.
- **B4, screen overlays.** Done (2026-11-26) with P1: both seasons' overlays and S2's cursor draw `screenQuadDraw`,
  premultiplied for GameApp.exe's layers, straight for Minecraft2.exe's back buffer; D1, S1's save indicator and the
  treasure room's set A1 (its cursor and overlays) are pixel-identical to before.
- **B5, the cursor.** Done (2026-11-26): S1's frame draws its cursor as S2's does, from the frame source's
  `GameCursor` (`gameCursorOf`, shared by both plan makers) at `cursorRect` with `screenQuadDraw`, as GameApp.exe
  draws it (an engine overlay); the session no longer paints it. S1's captures now hold the cursor: D1's frames 19
  and 21 show it in the top-left corner, where a capture's mouse rests.
- **B6, world text.** Done (2026-11-26). Both seasons' texts draw through our sprite program
  (`shaders/frame/Frame/sprite.*`, `spriteDraw`), which does Minecraft2.exe's SceneSimple arithmetic in its vertex
  order, so S2's texts keep their bits. Its camera and object blocks are the first rows of the exe's BufferCamera and
  BufferObject, which S2 binds as they are (roles too); S1's FrameInfo begins with the camera transform, our camera
  rows, and its 72-byte vertices are read as they are (`meshVertexSprites`). The anchor (Text Offset and the Extents
  snap) is one function, `Text2Params.anchorOffset`; playback, pages and the box were already shared
  (`text_layout.dart`). What stays per season is a rule of its exe: S1 puts a Screen text on a plane at its anchor's
  view depth, S2 projects the anchor into an orthographic reference screen; their memos follow their sources (S1's
  keys version, S2's parameter objects). The treasure room's set A1, D1's title cards and the town fair are
  pixel-identical.
- **B7, particles' draws.** Done (2026-11-26). S1's buckets draw through the sprite program as its texts do (an
  additive bucket writes alpha 0), no longer through flutter_scene's plain stage and `TtParticle*`. S2's particles
  keep their own program (`mcsm_convert/lib/effects/particle/`), ours already: it builds the quads on the GPU from the
  particle maps and lights them from the light grid, so its vertex stage is S2's simulation output, not a shared part.
  The simulations stay per season. S1's soft particles (`Emitter - Soft Depth Test`) still draw without the fade.
- **B8, kept draws.** Done (2026-11-26). S1's draws keep through the keep S2's full-screen draws use
  (`draw_keep.dart`, `DrawKeep`, formerly `ScreenDrawKeep`), which now compares mesh geometry too; S1's mesh draws take
  a place key of their pass, its occurrence, their label and its occurrence, so a draw sorted elsewhere keeps, and
  `look_kept.dart` holds only those keys. S2's mesh draws keep by their inputs before they are made
  (`mesh_draw_kept.dart`), which S1's take over with B9. D1 identical; D1's route keeps 363 of 371 draws a frame as
  before, at the same build time.
- **B9, mesh draws.** Folded into G1 (owner, 2026-11-26). S2's mesh draws are built around its materials and the
  program choice over Minecraft2.exe's translated mesh programs; S1's carry their own materials, a lighting solve on
  the CPU, program families, outline hulls, glow sets and stage duplicates. Moving S1's under S2's would rebuild S1's
  materials in the form G1 then replaces, so the two meet once, in G1's one lit-geometry path on our own programs.
  What they share before that is thin and stays per season: mesh visibility and texture-swap hiding are a few lines
  over each season's material type, and the sort and culling are each exe's rule (S2's MSVC `std::sort` over a
  64-bit key, S1's layer and view depth packed in a double).
- **B10, UI views.** With B9 into G1 (2026-11-26). S1 draws each UI scene as a scene of its own (its mesh draws and
  the look's simple lighting) into a layer laid over the frame; S2 draws its UI meshes the exe's way, clustering their
  lights into the light grid and drawing over the post output against the 3D view's depth. Each rests on its season's
  mesh draws, so the views meet when those do. The order after B is D, F, then C, E going with G1 too: one builder has
  little to hold until G1 has one mesh path.

### C. One builder

- **C1.** `FrameBuilder` takes a pass set. S2's group list becomes the effect passes. What is left of S1's builder
  becomes the look passes: `tt_shadow_plan` and `tt_shadow_keep` (the shadow atlas and occlusion), the forward main
  pass, `tt_post_plan` (glow with its MAX pass, depth of field, PostColor, SMAA or FXAA), `tt_outline_plan`,
  `tt_render_textures`, `tt_duplicates`. `TtFrameBuilder` goes; every file is named by its function.
  Done (2026-11-27): `FrameBuilder` (`frame_builder.dart`) is the one builder, over a `PassSet` that holds what
  both share (the view's size, the run's render settings, whether our programs load, the warnings) and
  builds in its exe's order: `EffectPasses` (`effect_passes.dart`, S2's groups, its index, assets, kept
  memory and particles) or `LookPasses` (`look_passes.dart`, S1's, with the shown scene's look and the
  scenes laid over it set before each build). The files are named by function: `tt_*.dart` are `look_*.dart`,
  and so are the S1 plan maker, route tool, cook of programs and mesh packing; `TtView` is `LookView`. The
  plan makers stay two (A: each feeds its pass set what it needs).

### D. The plain path and one cooked layout

- **D1.** The plain mesh path goes: `look_meshes.dart`'s packing, the PNG and texture uploads of S1's meshes, the plain
  mesh programs. `look_glb.dart` stays: it is the builder reading S1's glTFs, the editable source of the materials,
  primitives, bounds and binds that the cooked data does not hold. Done (2026-11-29). Every pass that draws S1's meshes
  pulls: the main pass, occlusion, the shadow maps, the glow mask (its flat colour, `MaskFragment`, too), `glow_over`,
  the UI scenes' main passes (`main <scene>`), the render-texture views (`rtt <agent>|<stem>`, a view's target
  sampled through a material slot, prismarine 3d96434) and the depth of field's linear depth (`linear_depth`). A pulled
  draw loads no plain programs and no files of its material textures (prismarine 6deb83c). The checks: the town fair's
  plan at 10 s (33 targets, `glow_over` among them), Ep103's split screen built frame by frame (`--build-from=3`, with
  `--lua=1:LogicSet("2 - Found Soren", true)` and `--lua=3:DlgRun("env_theEndMansion_escape", "cs_getOuttaHere")`: 38
  targets, all 13 glow-mask draws pulled) and Ep102's previously-on at 40 s (33 targets, `linear_depth` among them),
  each replayed plain and pulled, byte-identical; D1 identical but for its edge noise. A census of S1's mesh draws by
  pass (`route_plan.dart --draw-census`) over each episode's corpus route A, every 20 s (Ep101 to 1,700 s, Ep103 to
  4,100, Ep104 to 2,500, the others whole), found mesh draws only in those passes; `linear_depth` (Ep102 and Ep105)
  was the one not yet pulled. Then the packing went (cbcbc6a8): an S1 primitive drawn from its records is dropped with
  a StateError, which a debug build (Flutter's own engine, no pulled bundles) meets for every S1 mesh, so a debug build
  draws no S1 meshes. The cook compiles S1's mesh stages in pulled form only (`ttMeshStage`; the plain bundle holds the
  14 full-screen programs, the 36 mesh stages none), and the nine S1 episodes were cooked again with it, their pulled
  programs byte-identical. Then the switches went (2026-11-29, the owner; prismarine 616e0d7): `MCSM_PULLED` and
  `PRISMARINE_PULLED` in every form, so the pulled passes draw the slice's own cook and nothing turns them off.
- The cooks drop the programs our set replaced: S1's (`TtText*`, `TtParticle*`, `TtUpscaleFragment`,
  `TtPostColorFragment`, `TtDofPrepareFragment`, `TtSmaaEdgesFragment`) went from its cook with D2 and F1; S2's
  slices still carry `mcsm/upscale_rows` and `mcsm/upscale_columns`, unread, until its next remake.
- **D2.** S1's cooked layout becomes S2's: scenes in `cooked/<scene>`, the pulled programs in `cooked/shaders`, the
  plain programs in the episode's `shaders/`, so a debug build (Flutter's own engine, which cannot parse pulled
  bundles) still parses what it loads. The S1 episodes are cooked again. First (2026-11-26) the cook writes that
  layout, moving an episode's cooked scenes up as they are (the treehouse's programs in 10 s), and the player reads it
  and the old one, its builder chosen by the manifest's season (an S1 episode now has `shaders/` too); the programs
  our set replaced (S1's text, particle and upscale programs, the particles' plain vertex stage) go from the cook.
  D1 identical on the treehouse in both layouts. Then the nine S1 episodes were cooked into it at f404ea0d (their
  scenes moved, their programs cooked again, eight minutes in all) and the old layout's reading went: both seasons
  find their cooked cache with `pulledDir` and their plain programs in `shaders/`. D1 and Ep101's town fair
  pixel-identical on the live folder. Done.

### E. Skinning in one dispatch

- **E1.** With B9 into G1 (2026-11-27). S2's dispatch is built on its mesh draws: Minecraft2.exe's CS_ApplySkinning,
  its mesh blocks, its signed-byte normals, the skinned streams its MeshDraws read. S1's skinned draws carry their
  joints in a JointInfo block per draw and draw pulled that way. One dispatch for both needs one mesh path first, so
  it goes with G1's. What G1 takes from here: a census of non-uniform scale in S1's palettes (the rigs' binds, the
  chores' scale keys), since positions and normals written per vertex keep S1's inverse transpose only without it.

### F. Shared post programs

- **F1.** Our own post programs for both seasons (owner, 2026-11-26), judged on the picture, not the bits. First the
  grading, `shaders/frame/Frame/post_color.frag` (`postColorDraw`, block `FramePost`): the per-channel tonemap,
  one curve (linear, intensity or filmic), the vignette and the levels in Minecraft2.exe's order and fma forms, with
  GameApp.exe's premultiplied layers and 8-bit store and Minecraft2.exe's input scale and luminance-root alpha as
  flags. S1 grades through it (2026-11-26; `tt_post_color.frag` goes): its shoulders are packed as the exe's deltas
  over the toe; D1 identical, the town fair within one or two levels in a few pixels a frame. S2's FX_PostColor
  draws through it too (2026-11-26): its block read from the BufferPost bytes the exe's fill makes
  (`framePostOfExe`), the new depth of field's composite (bicubic at medium quality) and the radial blur as stages,
  each input with the sampler the exe program's records give; the treasure room's set A1 within a few levels in about
  20 pixels a frame (the worst 18 pixels by up to 16 levels). Left out: POST_TONEMAP_DOF's far curves, which blend in
  by BufferBrush's far plane and FX_PostColor's draw binds no BufferBrush (their weight was 0 before), and the bokeh,
  not built. The depth of field's prepare is one program too (2026-11-26, `shaders/frame/Frame/dof_prepare.frag` over
  `fullScreenDraw`): the circle of confusion from the view depth against the four planes, the depth decoded per season
  (GameApp.exe's planar view depth, Minecraft2.exe's linear depth over its clip range), Minecraft2.exe's transparent
  layer merged in; D1, the town fair and the set A1 pixel-identical. SMAA's edge detection likewise
  (`shaders/frame/Frame/smaa_edges.frag`, the 2.7 form both exes run, its offsets worked out in the pixel stage);
  pixel-identical in all three. The blurs, composites, weights and blend stay per season (two versions of the
  exe's).

### G. Afterwards (not the merge itself)

- **G1, R1: materials as data** (owner, 2026-11-27: go on with G1). The design is the own-renderer spec's "The Mesh
  effect, one program per lighting key (R1)": per lighting key one program holding the framework once and every
  material's `materialValues` and `surface`, chosen per instance by a surface index in the material table, the
  `SURFACE_*` flags read at run time, and a texture model where a scene's material arrays sit at fixed slots and the
  material row names each input's array and layer. Today (2026-11-27) Ep201 has 9,425 Mesh fragment variants over 222
  lighting keys and 154 materials, Ep205 13,106 over 240 and 201, the treasure room 3,662 over 222 and 65. The steps:
  - **G1.1, the census** (2026-11-27). The treasure room: 3,662 Mesh pixel stages over 176 lighting keys (feature
    set and pass), 65 bodies, up to 62 materials and 7 surface flag sets in a key; the materials of a key differ in
    their interface too (up to 6 sets of `TWO_SIDED`, `NO_CLAMP`, `HAS_HBAO`, `HAS_O1`, `LOBE_POWER`, up to 8 sets
    of varyings among `IN_COLOR0..1` and `IN_TEXCOORD0..6`), and a material has up to 12 texture inputs. A stage
    today binds at most 14 textures and 11 samplers. The scenes' material arrays: up to 29 (Ep201's previously-on
    Beacon Town; Beacon Town 27, the treasure room 14) in three or four formats; merged across mip counts where
    size and format agree, the largest falls to 22. Impeller's Vulkan pass takes 128 bindings; Metal's per-stage
    texture and sampler limits on the reference Mac are measured with G1.4 (not checked yet). A merged program
    shares a few samplers among its arrays either way, and a scene past the limit splits its materials over two
    array sets.
  - **G1.2, the flags at run time** (2026-11-27). `effects/mesh.glsl` keeps its `#ifdef` blocks, which now say a
    material of the program may have the flag, and tests `SURF(X)` inside each: `true` in a program of one
    material, so the compiler keeps the arithmetic; in a merged program a read of the material's flag bits. It
    covers the surface flags (SPECULAR, DIELECTRIC, SHEEN, REFLECTS, NORMAL, UNTINTED), the varyings that change
    the result (`IN_TEXCOORD5`, `IN_COLOR0`, `IN_COLOR1`) and the interface flags `TWO_SIDED`, `NO_CLAMP` and
    `HAS_HBAO`, and the transparent layer's depth (`ALPHA_LAYER`, a member with `Sampler_sAlphaMeshLinearDepth`).
    `UNLIT` (no light at all), `ANIMATED` (its own vertex stage) and `HAS_O1` (a second target) stay
    compile-time: their materials get programs of their own. Checked by compiling 390 of the slices' programs
    with their bodies before and after (all 130 of the treasure room's bodies at their most and fewest
    features, Ep205's sheen, unlit and water bodies, and 209 of its programs with HBAO, vertex light,
    two sides or no clamp): impellerc's Metal code is the same but for its value numbers; with `ALPHA_LAYER`, 709
    of 716 programs that read the layer the same, 7 the same operations in another order. A slice takes the
    new form when its shaders are made again (`mcsm slice --only=shaders`).
  - **G1.3, the merged programs, cooked** (2026-11-27). `mcsm cook --programs --merged-mesh` writes per group one
    pulled program, `MeshMerged/<group>.<stage>`, and `shaders/merged.json`, which gives each slice program its
    merged program, surface index, flag bits and sampler slots (`cook/merged_mesh.dart`). A group is the key
    (features and pass), the compile-time flags, the vertex inputs (a bucket binds one pool's streams) and the
    frame textures (`#ifdef <name>_S` picks framework code) but those a flag stands for (HBAO, the transparent
    layer's depth) or that only specular materials read (the environment map). Each member's material part comes from its slice
    body (its pre-shader values, flags and functions, read up to the framework's tail or refused) and is renamed
    to `materialValues_<n>`, `surface_<n>` and so on, its material buffer registers to the merged blocks; the
    framework is the checkout's `mesh.glsl` and `mesh_vertex.glsl`; the varyings sit at canonical locations; the
    stages then take the pulled transforms in their merged mode (`mergedBegin` reads the layer block's header,
    each block copies its member's rows, the layers start one row later). The treasure room's 3,662 Mesh
    programs make 1,120 (from its old bodies and its new alike, none refused; 5 s), Ep205's 13,106 make 1,642;
    the treasure room's merged stages compile for Metal and Vulkan (66.5 and 32.1 MB of bundles for its 1,543 then,
    5 minutes with the shard cache cold). Grouping by key and compile-time flags alone would make 567 and 630: the
    runner then needs zero streams for a pool's missing inputs and the remaining frame textures' presence as flags.
  - **G1.4, the texture model.** The runner binds a scene's material arrays at fixed slots for the pass; a material
    row names each input's array and layer; the program picks the array by index.
  - **G1.5, S2 draws them** (first part, 2026-11-27). prismarine's pulled runner takes merged forms
    (`Pulled.merged`, `MergedForm` by the draw's pixel program): such a draw is keyed, loaded, warmed and drawn with
    the merged programs, its layer block starts with the header (surface index, flags), a merged input it lacks
    binds the zero stand-in, and the merged sampler slots take its own slots' samplers. The player reads
    `cooked/shaders/merged.json` with `MCSM_MERGED=1` (`pulledFrom`). Checked by plan replays of the treasure room
    (`route_plan` at 12, 30 and 50 s of its debug start, the main pass pulled with `PRISMARINE_PULLED_MAIN=1`): the
    merged programs' targets against the programs of one material, 93, 91 and 94 of ~104 identical, the rest a few
    bytes of rounding, but at 30 s one object (the diamond blocks behind the doorway, 4,774 pixels) that the
    programs of one material draw black and the merged ones as the plan's records do. The pulled main pass drew
    skinned characters black in both forms: a skinned draw's vertex stage binds no object block (its positions are
    skinned into the world), so its object row was empty and the pixel stage's diffuse colour 0; prismarine
    896c917 takes the pixel stage's block then. With it, the merged main pass against the records: 17, 710 and 403
    of the frame's 921,600 pixels, the edges of the glass cases (blended draws keep their records and draw after
    the buckets), 264 of them over 5 % at 30 s. Its cost in the treasure room (the player over its debug start to
    60 s, release, 1920 × 1080, `--pace=display`, two runs each, the Mac at load 4–6): record 2.04–2.06 ms a frame
    at p50 against 1.75–1.78 from the records, GPU 5.84–5.89 against 5.67–5.71, the frame gaps the same (8.33 ms,
    every display frame): its main pass is ~47 draws, which the records draw cheaply, and the pulled pass adds its
    cull and bucketing. In Ep201 (the owner's route 20261109-075026, plans at 300 s and in the title shot at 381 s,
    1920 × 1080, the replay bench of 300 records, two rounds; the Mac at load 16–22): record and GPU p50 4.53 and
    5.72 ms by the records against 5.92–6.34 and 6.27–6.29 merged at 381 s, 0.82–0.87 and 5.11–5.16 against
    0.89–0.91 and 5.42–5.43 at 300 s. Why:
    - The GPU: the main pass 0.75 ms by the records and 1.50 merged at 300 s (Metal System Trace), 0.16 with the
      merged pixel stages constant, so the merged pixel programs, whose registers are their heaviest member's
      (the treasure room's at 30 s: 0.62 records, 0.79 with one material a program, 1.28 merged by key, 0.88
      merged by key and surface flags). Groups now split by surface flags as well (the treasure room's 1,120
      programs → 1,416, Ep201's 1,442 → 2,060); and each block's copy has a constant bound (a bound of the
      draw's rows kept the rows in memory, not registers).
    - The CPU: the main pass doesn't bucket. 1,124 pulled draws make 725 buckets (the G-buffer's 1,123 make 53),
      as the key holds each draw's own light blocks (ambient light, light environment, its high data, the rig)
      and constant textures (the gobo map, a constant object per draw; the transparent layer's depth) by object.
      By content the title shot's opaque draws make 34 keys of program and state; the rest is material arrays,
      light blocks and lightmap pages.
    Measured again on a quiet machine (load 2–7; the replay bench, 300 records, two rounds): at 300 s GPU 5.04–5.12
    ms by the records, 5.33–5.41 merged; the merged pixel stages without their material copies 5.29, without their
    layers' reads 5.38; the copies one statement a row (constant indices) 5.40, so the rows' loads cost, not the
    loop. The rest, ~0.2 ms at 300 s and ~0.5 in the title shot, is the merged programs' own (size, dispatch).
    So the main pass stays on its records by default; its speed is an open item of [perf](../../areas/perf.md) for
    later (the owner, 2026-11-27), and G1 goes on with G1.6. Next, the main pass's own data as rows: the light blocks
    Then (2026-11-28) the owner chose one lit-geometry path at that price: `mcsm cook --programs` makes the merged
    programs by default, and S2's main pass draws pulled with them (`pulledFrom`). All six S2 slices were cooked again by copy and take (2,832 to
    5,204 merged programs each, none refused). Checked by plan replays over the copies, merged against records:
    the treasure room at 12, 30 and 50 s 12, 2,054 and 14 pixels of 2,073,600 (the glass cases' edges, at most
    15 levels), Ep201 at 300 s identical and in the title shot 214 (at most 20 levels, by the lava and torches),
    the distant buildings the one-material programs draw black right; the player over the treasure room route to
    60 s without a warning. Its cost is in perf.md, accepted by the owner and not measured again (2026-11-29).
    Then (2026-11-29) the merge was finished: the merged programs are the main pass's only form (a slice without
    `merged.json` is refused), `MCSM_MERGED` and the cook's `--merged-mesh` went, and the cook writes no pulled
    Mesh program of a material of its own (Ep201's 23,679 programs bundled fall to 4,829, its plans at 300 and
    381 s byte-identical over both cooks). S2's blended draws, its glass and alpha, which kept their records,
    are pulled too (prismarine 927a6ad: a pass keeps the plan's order from its first blended draw, which in S2's
    main pass follows every opaque one): the treasure room at 12, 30 and 50 s and Ep201 at 300 s byte-identical
    to them drawn from their records, Ep201 at 381 s 75 pixels of 2,073,600 apart (at most 20 levels); only
    draws that are not meshes keep their records. With them went the other switches of a path: prismarine's
    `PULLED_MAIN` and the layout's `mainPass`, `PULLED_ONLY`, `RETAIN` and `FIRST_FRAME`; mcsm's
    `MCSM_SKIN_ONCE`, `MCSM_FIRST_FRAME`, `MCSM_ONE_RECORD` and `MCSM_GPU_FRAMES`; the slicer's
    `MCSM_TRANSLATED_MESH`, `MCSM_EXACT_SHADERS` and `MCSM_NATIVE_SKIP`.
    in the material table with offsets in the instance row as the material blocks have, constant textures keyed
    by content, the lightmap pages as one array and the material arrays at fixed slots (G1.4); then measure again.
    Found on the way: `mcsm cook` of an overlay in a game folder made arrays of the textures in the overlay only
    (Ep201's Beacon Town 4 textures in 2 arrays, 362 in 27 cooked whole): it now links the base's for the
    arrays' cook. The pulled main pass with one material a program fails Ep201's first scene (a pixel stage's
    row varying at location 13 that its vertex stage doesn't write: the plan pairs stages of different keys).
    Fixed (2026-11-28): the cook hands over one set of Object and Instance members per effect, the union of its
    pixel stages' reads, as the program choice pairs a vertex stage with another file's pixel stage (Ep201's
    Mesh pixel stages read two sets, `sObjectAlpha` in 3,424 of 9,425). Ep201 at 381 s then draws, but some
    distant buildings black (23,028 pixels, 1.1 %, against the main pass from its records): found later
    (2026-11-28) to be no fault of those programs. In that mode the runner leaves the main pass to its records,
    and a pulled G-buffer under a recorded main pass draws the rival town's matte black. The
    merged form draws them right.
  - **G1.6, S1 joins** (design, 2026-11-27). S1's surfaces are materials as data already: a handful of program
    families (`TtMesh`, `TtMeshAdd`, `TtMeshBlend`, `TtMeshBlendDepth`, the depth, shadow and outline stages; 31
    files in `mcsm_look_scene/shaders/tt_mesh`) whose material is each set's `MaterialParams`, its CPU-solved four
    lights included, pulled since 2026-11-26. Its family is its lighting key. What joins is the walk that makes the
    draws, in three steps, each through the gate with D1 (a new reference where the change is invisible), the
    town fair's captures and S2's frames unchanged:
    - **E, S1's skinning in the frame's compute dispatch.** Each pass that draws a skinned S1 mesh (its shadow
      tiles, the main pass, outlines, glow) skins it again in its vertex stage from a JointInfo block of up to 192
      matrices, and that block keeps each agent's draws in buckets of their own. One dispatch a frame writes the
      skinned vertices as S2's CS_ApplySkinning does, and the draws read them. The census (2026-11-27,
      `route_plan --draw-census`, which now counts the draws that skin in their vertex stage): D1's treehouse at
      10, 33 and 53 s skins 27, 45 and 37 batches, drawn 79, 71 and ~62 times, 12,504–19,680 indices a frame, so
      little GPU work to spare; E's worth is the one path and the skinned draws' buckets. The non-uniform scale
      E1 asked after (a written skinned normal keeps S1's inverse transpose only without it): none. No S1 clip
      has a scale channel (the base's 46,670 and the episodes' 9,733), no rig a scaled joint node (314 and 148),
      and D1's 3,755 joint matrices at 33 s, their binds in them, scale evenly (column lengths equal to 0.1 %).
      The design: our compute program (`Frame/skin.comp`, the program set) applies the skin alone, S1's
      formula (weights normalised, the first joint when all are zero), and writes each vertex's position, normal
      and tangent in the mesh's own space in S2's output layout (12 bytes and 4 a normal); a skinned draw then
      draws as an unskinned one, its unskinned vertex program reading those streams where the pool has them
      (the runner's skinning output, as S2's pulled draws read it), its model transform and normal matrix its
      own. So S1's skinned program variants and its JointInfo blocks go, and skinned draws share buckets with
      the rest. New in prismarine: a dispatch that reads a cooked pool's streams (S2's reads the meshes' plain
      buffers, which S1's pulled draws no longer load). Checks: D1 a new reference where invisible (the normal's
      8 bits, the arithmetic's order), the town fair's captures, S2's frames unchanged.
      Done (2026-11-27): `Frame/skin.comp` in our program set (floats for the normal and tangent, 10 a vertex,
      the tangent's sign by the skin's handedness as the body had it); the builder's `skin_once.dart` rewrites
      each draw that skinned in its vertex stage as it enters a pass, its sources each primitive's
      `fsceneVertices` once (the pools' packing), its FrameInfo a twin with the skinned body's depth offsets,
      the dispatch first in the frame; the cook's unskinned pulled stages read the output where the instance
      has a skin stride, and write `cooked/shaders/features.json` (`skinOnce`), without which a slice keeps the
      vertex stage's skinning; prismarine f2bff86 binds a stand-in skinning output for unskinned draws. D1's
      treehouse at 33 s: all 71 skinned draws read the dispatch's output (45 shadow tiles, 13 occlusion, 13
      main); its pulled and record replays are byte-identical; against the vertex stage's skinning 129 pixels
      of the back buffer differ, on silhouette edges, by 2 levels at the median and 27 at most. The replay
      bench is the same within noise (record 0.85–0.97 ms, GPU 2.43–2.49), as the census said. Its first gate
      failed the allocation lint (an `alloc-cold` mark counts above a function only): the batch now allocates
      nothing a frame (a place object per (joints, mesh), byte copies, views kept per length) and writes its
      tables and FrameInfo roles into rings of three, as the runner keeps three frames in flight, where the first
      form wrote a role twin's one block in place. Landed 3e96d652; all nine S1 slices' programs cooked again by
      copy and take; D1's new reference 3e96d652: 0.001–0.48 % of a frame's pixels, 1 level at the median (the
      skinned sleeves' shading), over 8 levels only on silhouette edges, at most 76 pixels a frame. Then (2026-11-28) the
      next gate's D1 differed from it on frame 19, and two D1 runs of one build differ (frames 19 and 26, 21–23
      pixels, at most 76 levels, on Jesse's hair and collar edges), where two runs with the slice's
      `features.json` taken away are identical and equal fd398fe2. Plan replays of a skin-once plan repeat
      exactly, and the codec, the runner's per-frame buffers and Metal's hazard tracking were read and found
      sound for it; the cause is not found. Shown the two runs' frames, the owner could not notice it
      (2026-11-28): skinning once stays on, D1's reference is 3e96d652 and its
      compare passes a frame of at most 64 differing pixels as noise. The town fair at 10 s
      (`--scene=Minecraft101:TownFair`, 145 batches drawn 575 times that skinned in their vertex stage, one
      dispatch now), skinned once against a copy of ep101 without `features.json`: 470 pixels of the back buffer,
      38 levels at most; the depth and shadow targets differ by float rounding (relative 5 × 10⁻⁷ at the median),
      over 10⁻³ at 5 texels of the depth and 248 of the shadow atlas's 37.7 million, on silhouettes. S2's frames:
      no S2 code changed with E.
    - **Kept draws in one form**, first, for S1's CPU: S1 plans every draw each frame (no rows; its build
      1.80 ms a frame on D1's route), where S2 keeps its opaque batches as rows. `look_kept.dart` takes
      `mesh_draw_kept.dart`'s shape (a draw kept while its agent's inputs hold, roles for the bytes that change
      each frame) and S1's opaque draws go to rows. Done for the rows (2026-11-27): S1's pulled passes take their
      draws as rows in plan order through the shared `kept_rows.dart` (S2's `keptRowSet`, moved), so the runner
      keeps their pulled forms while the set holds. It does not speed S1 up: D1's record 1.98 ms a frame at p50
      against 1.93 (release, unpaced, two runs), since S1's pulled preparation is ~0.12 ms a pass and its record's
      time is in its other passes (glow, depth of field, SMAA), and ~11 pulled forms a frame are made anew.
    - **One agent walk.** Agent, meshes, batches, material and passes in one module with a season's material
      adapter: S2's T3Material, program choice and light blocks; S1's TtMaterial, families and MaterialParams.
      Outline hulls, glow sets, stage duplicates and render textures stay S1's pass procedures over its draws;
      the sort stays each exe's rule over one sort.
      Done (2026-11-27) as far as the walks share a rule: S2's walk kept an agent's batches while every key it
      read reads the same; S1's made its sets (the meshes shown, their primitives and materials, the hulls) anew
      each frame for every skinned or moving agent. Now S1's keeps them (`look_agent_sets.dart`) while the
      look, the swaps and their version, the mesh list, the rig, each set's texture instance epoch (its alpha
      mode, read again with the look kept) and the Visible keys read hold, through the reads check S2's used,
      moved to `agent_reads.dart` for both; the unmoved agent's memo holds only with the same sets. S1's plan
      digests are the same on D1's route (20–45 s, built frame by frame) and at the town fair; its build on
      D1's route 1.74–1.81 ms a frame against 1.80–1.82 (few agents there). What stays each season's, as B9
      found: the materials, the light blocks or the CPU solve, the hulls, glow sets and duplicates, the sort.
  - **G1.7, the rest of the merge.** B9's mesh draws, B10's UI views, C's one builder and E's skinning dispatch over the
    one path.
    E over the one path (2026-11-27): both seasons' skinning batches keep their books through `skin_batch.dart`:
    the source vertices once per mesh in one buffer (`SkinSources`), each mesh's 64-thread groups (`SkinGroups`,
    its table's bytes a view kept while its length holds), and the dispatch kept while its shape holds
    (`SkinDispatch`); each season keeps its program (S2's `mcsm/skin_batch.comp` with CS_ApplySkinning's
    arithmetic and S2's vertex layouts, S1's `Frame/skin.comp` with its skinned body's), its rows and its
    palettes. Plan digests of both seasons the same (D1's route, the town fair, the treasure room's route,
    Ep201's at five moments and built frame by frame with the codec).
    C's one builder: done (C1 above). B9's mesh draws and B10's UI views meet in the one lit-geometry path, which
    both seasons' main passes now take (2026-11-28): pulled, their materials rows of the material table, one
    program per lighting key (S1's families, S2's merged Mesh programs), each UI scene's main pass pulled too.
    What stays each season's is its exe's: the materials' arithmetic and light blocks, the walks that make the
    draws (on the shared reads check), and how a UI view is laid over the frame (S1's scene layers, S2's UI
    against the 3D view's depth with its lights in the light grid).
- **G2, generic parts to prismarine.** Kept draws, rows, the skinning batch and target allocation into prismarine's
  frame and render packages next to `prismarine_pbr` (plan step B5). Done (2026-11-28, prismarine 933407b):
  `prismarine_frame`'s `lib/src/keep/` holds `DrawKeep`, `keptRowSet`, the skinning batch's books (`SkinSources`,
  `SkinGroups`, `SkinDispatch`) and `FrameSlots` with its role rings (`BlockRing`, now over bytes: the plans are the
  same, both seasons' digests checked), with their tests. What stays mcsm's: `FrameContext`, which holds the
  slice's program index and the exe programs' full-screen draws (`Program`), and the target names.

## Effort

Coordinator time, each step with its checks and landing: M half a day (done 2026-11-26); P1 a day; B about six days,
each part moved onto our programs with its captures (B9 alone one and a half); C with A a day and a half; D a day with
the S1 cook again; E a day; F, now part of B's post programs, a day. The merge is about two and a half to three weeks
of work. G1 is a project of its own.

## Open

Not checked yet (each step's checks list what was; these were left out and are owed):

- `mcsm slice --only=shaders`: checked on the treasure room only.
- G1.3's merged programs, with G1.2's `SURF(X)` form and the shared flags as constants (82be382d), are drawn in
  Ep201's route in the player (to 390 s) and in plan replays against the records: the treasure room's and Ep201's on
  Metal, Ep201's at 300 and 381 s on Vulkan (the workstation's RTX: byte-identical and nine bytes one level apart),
  and two moments of each of Ep202–205 off the owner's playtest routes on Metal (2026-11-29: Ep202 at 900 and 2,400 s,
  Ep203 at 600 and 2,000, Ep204 at 900 and 2,000, Ep205 at 900 and 2,500; 0 to 612 pixels of 1,024,000 apart, none
  over 5 levels), and in the player over the owner's routes after a fast-forward (Ep202 2,000–2,200 s, Ep204
  1,500–1,700, Ep205 2,000–2,300: no draw skipped, no renderer warning). Not checked: Ep203 in the player, Vulkan
  beyond Ep201.
- S1's additive particles (B7) in pixels: 35 of S1's emitters are additive (`Emitter - Alpha Mode` 5 or 8: the
  enchantments, the wither storm, lava bubbles, dust motes), and the plans of Ep101's Nether Station carry them with
  the sprite block's alpha-zero flag; no build from before B7 reads today's cooked layout, so they were not compared
  in pixels. The arithmetic is TtParticleAdd's with the alpha written 0.
- Plan digests across B4 to F: the steps change the plans by design (programs, blocks), so they were checked by
  captures (D1, the town fair, the treasure room's set A1), not digests.
- S2's texts past the treasure room after B6's anchor change, checked against Minecraft2.exe (2026-11-29,
  `$MCSM_DATA/evidence/exechk`): the pause menu, the settings, Audio/Display (its Text Offset −5.25 labels) and the
  credits list draw their labels on the exe's pixels; the legend buttons' labels sit about 1.5 pixels low (their
  text's height, not the anchor) and the settings' legend button 18 pixels right (the Selectable box), both open in
  [s2](../../areas/s2.md); Audio/Display drew nothing until `RenderGetDisplayResolutions` was bound. Episode 1's
  closing credits were not captured: the exe drew none from the pause menu.
- The build's cost after B4 to F, measured with the release replays of the baseline (M2): S1's D1 route 1.80 ms a
  frame (363 of 371 draws kept; 1.82 before), S2's treasure room 1.54 ms (660 of 664; 1.73 before). The allocation per
  frame was checked by the allocation lint only.
- S1's grading was checked on 2026-11-27 against GameApp.exe's program's formula on the CPU over each frame's own
  input (`--plan-replay` on Metal): every stage within one level (Ep102's Magnus interior: the per-channel curve and
  the 8-bit store; Ep105's jungle fortress at night: the intensity curve and the levels; Ep106's swamp: the filmic
  curve; the vignette in all three).
- S1's cursor beyond D1's frames 19 and 21, checked against GameApp.exe (2026-11-29): at four places of a moving
  mouse and over a choice button the port's cross is the exe's, pixel for pixel, with the highlight's colour from the
  hover's first frame; with bars the exe's cursor coordinates span the whole window (open in
  [look](../../areas/look.md)).
- A debug build loads no program of the set and no pulled bundle: its S1 meshes, texts, particles, overlays and
  cursor do not draw, and a render scale keeps the view's size (the integration tests check keys and timing).
- D1's census of S1's passes covered each episode's corpus route A only, by pass and kind; its B routes, and render
  texture views beyond Ep103's split screen, were not censused. `linear_depth` was compared in Ep102's plan only.
- S1 at a render scale with B3 alone: the town fair at 70 % was compared with B2's camera change in it.
- `glow_over` in the player: no player capture reached a frame with it (the headless session at the town fair's 10 s
  has it and nine UI meshes, the player at the same time neither); it was checked by the plan replay only.
- S2's grading on our program beyond the treasure room's set A1: the filmic curve, the levels and the radial blur.
  S2's content rarely sets them (their keys are in 1 to 14 of its scene and prop files, the modules' defaults among
  them; Ep202's play route at 60 and 240 s grades with the vignette and depth of field only), so no frame with them
  was found to replay. Nor the far curves' missing BufferBrush, found then.
- Our program set on Vulkan was drawn on 2026-11-27: today's main built for Linux in the fresh computer's tree
  replayed the town fair's plan at 10 s on the workstation's RTX 4060 Ti (headless GNOME Shell, Vulkan 1.4); its back
  buffer matches the Mac's Metal replay to the eye (5 levels on average, the most on the near characters, where the
  depth of field's linear depth and circle of confusion differ in their low bits; the main pass's `hdr` differs in
  0.5 % of texels). Not checked there: texts (the scratch folder lacked two font pages).
- B2's camera beyond D1, checked against GameApp.exe (2026-11-29): Ep101's night cross-fade, whose frame is
  cam_crossFadeB's render texture alone, matches the exe's but for a shift of about a pixel (the End mansion's split
  screen shows no camera picture in the exe); Ep104's launcher with both stage duplicates shown is byte-identical to
  the Blocks agent alone, as in the exe ([look](../../areas/look.md)).

- E's run-to-run difference in the player (above): find why the frames of a skin-once run differ on a few
  silhouette pixels from run to run while its plans replay exactly (not a blocker: on by default, D1 passing such
  noise, the owner 2026-11-28). Narrowed (2026-11-28, while S1 still had its plain path): with `MCSM_PULLED=off` two
  skin-once D1 runs were identical (the skinned draws then read the dispatch's output as plain vertex streams), so the
  difference is in the pulled path's skinned-once draws (their bindings of `skin:once`, kept across the buffer's
  growth as places are added, are the first suspect).
- G1's sort (from B9), closed (2026-11-29): one sort with season keys. Both seasons' render lists sort with
  `msvc_sort.dart` (MSVC's std::sort, so equal keys end as the exes leave them): S2's by `mesh_order.dart`'s keys, S1's
  alpha list by its look's key, which orders as GameApp.exe's kind · (layer + 0x8000) · depth · set does
  (formats/telltale/visual/materials.md "Alpha draw order within a mesh"). A list of up to 32 draws sorts the same as
  before (insertion sort in both); D1 identical. S1's opaque draws keep the listing's order, as before.
- E1's world normal, closed (2026-11-29): GameApp.exe takes a skinned normal by the blended bones' 3 × 3 times the
  world's and a plain mesh's by the world's 3 × 3, with no inverse-transpose (formats/telltale/visual/shading.md
  "Vertex-lit and skinned sets", from an apitrace of the town fair hall), as the skinning dispatch writes it. The
  unskinned and skinned bodies now take it so too (they took the inverse-transpose, flutter_scene's): a prop under a
  non-uniform Render Axis Scale ((2, 1, 2) on some of S1's) lights as the exe's; D1 identical, as its treehouse has
  none in view. Not compared in a scene that has one.
- S1's `LookFrame`, closed (2026-11-29): the look passes keep each scene's look, made from the frame source
  (`LookSource`, which the runtime frame source gives), as S2's builder keeps its scenes' state; the player's plan maker
  and the route tool name the shown scene and the views only. D1 identical.
- G1.4, the texture model, closed without doing it (2026-11-29): its gain is the merged main pass's speed, whose cost
  the owner accepted and does not want measured again; the main pass is on one path without it.
- A debug build draws no pulled passes, so it shows no S1 meshes (D1); the integration tests check keys and timing,
  not the picture. This is the design: a debug build runs Flutter's own engine, which cannot load the cooked programs.
