---
name: status-perf
description: Performance sub-project — A (hot paths) and B (job pool + preloading) done: 25 → 60 fps median, in-play load spikes gone; TownFair chore phase 7.9 → 3.7 ms; TownFair render 22 → 34 fps (exact skinned culling), then D (per-draw cost, vendored flutter_scene) 34 → 40 fps, CPU 27.4 → 21.7 ms; C2 (the game on its own isolate, a replica runtime on the UI) 39 → 46 fps, UI tick 9.0 → 4.5 ms, captures byte-identical; pipeline prewarm at scene switches (first-use Metal compiles out of play); how to profile without disturbing the user; hitches at cuts: a dialog lookahead (every branch ahead, a choice's untaken outcomes freed), prop and lip-sync clips chained, the F1 graph per frame with "other" split; TownFairDestroyed: the graph's unaccounted now measures the loop held outside our timed work (it was mostly idle time), the panel's 4 Hz rebuild no longer sorts every chore, the look's overhead around the Wither's per-frame re-solve cut (look 6.5–9 → 4.8 ms); GC halved there (young-collection time 126 → 67 ms/s, survivors 5.5 → 2.8 MB: packed poses across the isolates, the binding's joints and the look's constants written in place, flutter_scene P10, fewer mixer temporaries); QTE starts (QuickTimeEvent.lua slows a scene for good when GetFrameTime > 34 ms): the binding matches the exe (0x5ab110), the timer chores and UI chores the preloader missed are prefetched (lookahead out of child chains, Logic-named nodes, UI scene chores), the rest is steady-state cost (Wilderness/magnusCourtyard look.apply); perf4 (2026-10-27, Dart side): sim allocation 3.8 → 2.25 MB/frame, the sim answers before its audio bridge, GC pacing (no idle-time marks; GPU-memory relief, shadow atlases reused), trigger/attachment-scan/struct-clock recomputation cut, lazy manifest; sim tick −11 to −47 % vs before; recaps still load-bound
type: project
---

As of 2026-10-15 (branch `sp4`). Spec: `docs/superpowers/specs/2026-10-13-performance-design.md`. Plan A: `docs/superpowers/plans/2026-10-13-perf-a-hot-paths.md`. User targets: the UI always responsive, ≥ 60 fps (16.7 ms), a job system with streaming and preloading.

## Phase A (hot paths): done

Release build, golden route with the autopilot. "tick" is the UI isolate's game, binding and look work per frame (p50).

| Stretch | Tick before → after (ms) | Median frame gap after (ms) |
|---|---|---|
| D1 0–60 | 31.5 → 9.5 | 16.6 |
| Free walk 170–260 | 34.1 → 11.4 | 17.3 |
| Montage 380–430 | 32.0 → 9.8 | 16.5 |

What fixed it:
- **Interned property keys.** `keyOf` compiled a RegExp and hashed and hex-round-tripped the name on every lookup; that was 30 % of UI time.
- **Versioned agent looks.** `PropSet.version`/`deepVersion` let the look re-read an agent only when its properties changed.
- **Lighting reuse.** `LookFrame.beginSolve` lets each object reuse its lighting: solve 9.2 → 0.7 ms, look apply 6.3 → 1.0 ms.
- **Change-only binding:** 5.5 → 0.7 ms.
- **Slice folders listed once** (`SliceIndex._find`). A name miss used to scan thousands of files on the data drive: chore loads 105 → 12 ms.

Fidelity: the D1 capture (10.53 s, 40 s) and its event log are byte-identical to the pre-plan build.

**Left for phase B:** every remaining in-play spike over 50 ms is a lazy load: clips 43–130 ms, chores up to 17 ms, startup scripts 61 ms and scenes 88 ms. The steady state is borderline (about 20 % of frames take 20–25 ms), so phase C (sim off the UI isolate) is what gives headroom.

## Phase B (job pool and preloading): done

Plan: `docs/superpowers/plans/2026-10-13-perf-b-jobs-preload.md`.

**What it added:**
- **`packages/mcsm_jobs`:** a pool of one-shot worker isolates with priorities, tokens, stats, a quiescent `idle`, and a cap on background workers.
- **`SliceIndex.prefetchChore`/`prefetchClip`:** parse on workers and fill the same caches; synchronous loads after warm-up are reported as hitches.
- **`Preloader`** (mcsm_game, opt-in `GameSession(preload:)`). Its signals:
  - S1's own `DlgPreload` (Preload.lua), which walks the node chain;
  - played and prefetched chores, which chain their nested chores and clips;
  - a budgeted background warm of the slice's dialogs.
- **The player** preloads in real time only (captures stay synchronous and byte-identical).

**Measured** (release, unattended):

| Stretch | Worst load | Gaps > 50 ms | Max gap |
|---|---|---|---|
| Free walk | 130 → 3.2 ms | 7 → 3 | 142 → 68 ms |
| Montage | ≤ 2.7 ms | 3 | 63 ms |
| D1 | (startup only) | 2 startup + 5 at the 60 s scene change | |

RSS is about 1.1 GB.

**Lesson:** worker isolates share the heap with the UI isolate (and `Isolate.spawnUri`, a separate heap, is unsupported in AOT Flutter).
- Six unthrottled parse workers caused 215 gaps over 50 ms, because their collections pause the whole group.
- Even one continuous background warm worker cost 54 gaps over 50 ms.
- So the pool is 4 workers with background limited to 1, and **there is no background warm in play** (budget 0). S1's own `DlgPreload`, plus chaining from played chores, covers play.
- After the review fixes: free walk p95 gap 20.1 ms, 9 gaps over 33 ms, 0 over 50 ms; the worst in-play load is a 16.6 ms chore hitch.
- The warm is meant for a future loading screen.

**Left for C:**
- In free walk, 9 gaps are over 33 ms; the other stretches still need measuring without the warm.
- The UI tick is about 10–11 ms p50, 12–17 ms p95, plus about 4 ms of paint, which is borderline at 16.7 ms.

## Phase C1 (GC pass): measured, closed

Plan: `docs/superpowers/plans/2026-10-13-perf-c1-gc.md`. Tools: `tools/profiler` and `tool/profile.sh` (CPU, GC pauses with heap samples, allocation; `PROFILE_TRACE` under JIT).

**Findings:**
- **The young-generation size isn't tunable.** Flutter's engine rejects `--new_gen_semi_max_size` and `--no-inline-alloc` in release, profile and debug builds (`[FATAL] switches.cc: disallowed Dart VM flag`).
- **The allocation rate is about 1 GB/s** (about 55 young collections/s × 16–32 MB).
  - The audio render isolate shares the heap and accounts for about 17 % of it.
  - The game side (chore mixer, clip sampling) is about 15 %.
  - The rest is spread across the binding, look, paint and flutter_scene.
- **GC isn't what causes the remaining frames over 33 ms:** young collections total 41 ms/s (about 0.7 ms per frame, 4 %), with max pauses young 6.2 ms, old 3.8 ms and stop-the-world 5.2 ms.

**Done:** parent walks no longer allocate a Set per lookup, and names are lowercased once. These are CPU savings only.

**Next:** C2, the sim isolate.

## TownFair chore phase (2026-10-15): done

The user's TownFair run (152 chores, a crowd of 27 fans with idle/face/eyes chores, 587 agents) spent most of the game tick in the chore phase. Profiled headless (`tool/route_bench.dart` under `dart --observe` + `tools/profiler`) and in the release player (`--profile`).

**Where it went (before):** `ChoreEngine.evaluate` was 70 % of the game tick. Per-frame allocation and lookups, not maths:
- the general mixer's stable sort (`List.sort` with a closure over `(index, entry)` records, 7.6 %) and its lists of lists, records and `weightedSum([(v, w)])` lists, also in the one-entry fast path;
- clip sampling building two key lists and a record per sample, plus a name lookup per joint (`sk.indexOf`, the layer map, `_index`, the mirror set);
- `_Layer` joints as `Map<int, List>`, `MixParts.entries()` lists, and `_finish` building two `Map<String, JointValue>` per agent per frame (rehashing) plus the name-keyed current map;
- `groupMask` rebuilt per binding per frame; the look-at host check hashing every joint name per frame;
- `SliceIndex.clip` building its `'$stem/${lowerName(anm)}'` key per call;
- outside the chores, `GameSession.choreLayer` walked every playing chore's agents with `toLowerCase` on each call, and Lua asks it through `GameScene.camera` many times a frame (10 % of the tick).

**What changed (behaviour-identical):**
- `mixParts`: `weighted1`/`weighted2` (the same float ops as `weightedSum` on one or two items, no list); live entries already in mixing order are used as they are, else a stable insertion sort (the same unique order); groups as index runs.
- `Clip.bind(skeleton)`: per clip and skeleton, each layer's joints in key order with their skeleton index, node and mirror flag; `sampleJoint`; the sampler reads key offsets (no lists).
- `_Layer.joints` is a list by joint index (presized to the skeleton); `MixParts.addEntriesTo`.
- `_finish`: the current values are a list per skeleton (names outside it kept by name, so the name → value mapping is the old map's); poses are `_JointMap` (a read-only map over the skeleton's names, joint order); an agent no layer drives reuses the state its last undriven frame made.
- Caches of immutable data: group masks (per include map and skeleton), look-at host presence, clip lookups, `ChoreData.hasAgentNamed` (the chore-layer names); `ChoreEngine.playingVersion` lets `choreLayer` cache its answer until a chore starts or stops.

**Equivalence:** `route_bench --fingerprint` hashes every agent's chore output (pose, absolute pose, properties, movers; exact bits) each frame, the runtime event log and every 5 s every live agent's world transform. Before and after are byte-identical over the user's TownFair route (60–210 s, 4,533 lines) a Wilderness route (0–369 s) and the treehouse opening (`seed`, 0–60 s). The treehouse capture (10.53 s, 40 s: frames, events, audio) is byte-identical to the same tree built with the old files. (It differs from `captures/m0b8` in the 40 s frame and one warning event before and after alike: later commits, not this change.) `test/perf_equivalence_test.dart` checks the mixer against the old code bit for bit (3,000 random entry sets, NaN weights included), bound sampling, the pose maps and the chore-layer depth bound.

**Measured** (ms, p50 / p95; player = release, `--audio=off`, unattended, the same build with and without the change):

| | Before | After |
|---|---|---|
| Player, TownFair 85–125 s (dump route): chores | 8.71 / 10.32 | 3.95 / 5.45 |
| Player, TownFair: postUpdate (Lua camera queries) | 1.34 / 2.33 | 0.69 / 0.81 |
| Player, TownFair: tick.total | 19.5 / 22.6 | 12.5 / 15.5 |
| Player, TownFair: frame gap | 57.8 / 67.1 | 50.9 / 60.9 |
| Player, Wilderness 150–190 s: chores | 2.66 / 4.60 | 1.19 / 2.58 |
| Player, Wilderness: tick.total | 10.4 / 13.2 | 8.1 / 9.9 |
| Headless TownFair 60–210 s: chores group | 7.43 / 10.23 | 2.44 / 3.91 |
| Headless Wilderness 0–369 s: chores group | 2.45 / 3.63 | 0.97 / 1.65 |
| Headless treehouse opening 0–60 s: chores group | 2.13 / 3.04 | 0.78 / 1.26 |
| `bench.dart` treehouse D1 / free walk / montage: chores p50 | 2.06 / 2.56 / 1.84 | 0.72 / 0.88 / 0.68 |

Wilderness runs in this session had bursts of ~60 ms gaps with an idle isolate (tick ≈ 9 ms, small `loop.lag`, raster < 1 ms) in both builds: frames the OS didn't deliver, not game work.

**TownFair's frame is now the render:** `paint.shadows` 22 ms (49 casters) and `paint.sceneRender` 11 ms of the ~51 ms gap. (The F1 graph's "other" group holds the paint sections.)

## TownFair render (2026-10-15): done

The user's TownFair ran at ~20 fps with the F1 panel hidden and ~10 with it open. Profiled in the release player (`--profile`, new sub-sections) and a profile build (`tools/profiler` CPU samples).

**Where it went (before, TownFair dump route 90–125 s, panel hidden, ms p50):** frame gap 45.7 (21.9 fps); tick 11.2; `paint.shadows` 19.5 = select 1.2 + maps 11.1 (1,854 draws) + push 0.5 + occlusion 6.7 (875 draws) + filter 0.05; `paint.sceneRender` 9.6 = ScenePass 6.1 (950 draws) + TtGlow 3.4 (898 draws). About 4,600 draws a frame at 6–8 µs each, CPU-bound (Flutter GPU's per-draw `drawIndexed`, bind calls and our encoders): a 1414×796-point window measured the same as the 480×270 one, no GPU pacing.
- **The cause:** flutter_scene draws every skinned item in every pass (`unculledSkinned`: it can't bound a posed mesh), so each of the 9 shadow tiles drew all 49 visible casters' items, and the occlusion pass, glow mask and colour pass drew every character, on screen or not.
- **The look** spent 1.9 ms in `look.apply`, re-reading every set's texture keys (substrings, string hashing) per draw per frame; the world parsed every agent's `Scene: Location Info` map per frame.
- **The panel** rebuilt its whole tree (game state, tracer, frame graph) and repainted with the scene every frame.

**What changed:**
- **`AgentBounds` (mcsm_look_scene) + `SkinnedMeshBounds` (mcsm_look):** an exact, conservative box per skinned agent: each mesh's per-joint box of `inverseBind · v` over the vertices that joint skins (read from the GLBs at load), placed by the joints' world transforms each frame. A linear-blend vertex lies in their hull, so an agent outside a frustum by it draws no pixel there. It is skipped in each shadow tile (the tile's light frustum, near/far included), the occlusion pass, the glow mask and the colour pass (item layers 0 between `LookBinding.beforeRender` and `afterRender`). The exe's palette-sphere box still fits the maps (bit-identical; per-bone matrices now computed once per frame), but it isn't conservative (docs/formats/visual.md). `--cull=off|ab|aa`.
- **Look:** each set memoizes its texture keys per `AgentLook` instance (an `AgentLook` is rebuilt when the agent's properties change and caches each key itself, so the values are the same); `LocationInfo.parse` caches per property map (values are never changed in place).
- **Panel:** rebuilt at most every 250 ms (each frame while paused, at once after a panel action), behind a `RepaintBoundary`, and the scene paints into its own layer; game-state lists are plain `Text` in a `SelectionArea` with a fixed height (no shrink-wrap).
- **Profiling:** `paint.shadows` sub-sections (`shadows.select/maps/push/occlusion/filter`), per-pass render-graph CPU and draw counts (`r.*`, `draws.*`), `look.viewCull`; `--panel=on` opens the panel at start; `--window=WxH` sizes the unattended window (MainFlutterWindow.swift).

**Measured** (release, `--audio=off`, unattended; HEAD 04f1216 vs after, ms p50/p95 unless noted):

| | Before | After |
|---|---|---|
| TownFair dump route 90–125 s: frame gap | 45.7 / 50.0 (21.9 fps) | 29.6 / 35.3 (33.8 fps) |
| tick.total | 11.2 / 12.4 | 9.4 / 10.3 |
| look (apply) | 3.07 (1.87) | 1.60 (0.40) |
| chores group | 3.42 | 2.77 |
| paint.shadows | 19.5 / 21.6 | 8.3 / 10.1 |
| shadows.maps (draws) | 11.1 (1,854) | 1.25 (199) |
| shadows.occlusion (draws) | 6.7 (875) | 5.3 (679) |
| paint.sceneRender: ScenePass / TtGlow (draws) | 9.6: 6.1 (950) / 3.4 (898) | 7.8: 4.8 (753) / 2.8 (702) |
| TownFair, panel open: frame gap | 50.5 / 55.0 (19.8 fps) | 30.0 / 38.8 (33.4 fps) |
| TownFair 1414×796 window: hidden / panel open | 46.9 / 50.8 | 33.9 / 35.3 |
| TownFair late (run 20261015-013210, 875–905 s): gap | 57.6 (17.4 fps) | 33.9 (29.5 fps) |
| WildernessMine (same run, 155–190 s): gap / tick | 11.9 / 7.0 | 10.2 / 6.2 |
| Treehouse D1 5–60 s: gap / tick | 14.3 / 8.8 | 10.7 / 6.2 |

("Before" for the panel rows is HEAD plus the profiling hooks and `--panel`, culling off.) With the sections of the game state open the uncached panel cost +6 ms a frame; cached it costs +1.7 ms p50 (4 Hz rebuilds show in p95). The user's halving wasn't reproduced unattended.

**Equivalence:**
- `route_bench --fingerprint`, HEAD vs after: identical over the TownFair dump route (2,558 lines), run 20261015-013210 to t 1028.6 (WildernessMine → TownFair; 28,695 lines) and the treehouse seed 0–60 s (4,107 lines).
- **Captures are nondeterministic in HEAD itself** (visual.md): 11 HEAD runs of the TownFair route gave 4/4/2 variants at 107.9/115/122 s (≤ 16 pixels), the treehouse 40 s frame two (3 pixels ±1). flutter_scene sorts draws by `identityHashCode`, so equal-depth draws change order per run (INFERRED). After: the treehouse 10.53 s frame, events and audio are byte-identical to HEAD; its 40 s frame takes exactly HEAD's two variants; TownFair frames are HEAD variants, one a new combination of two HEAD flake sites (pixels 395,218 and 422–523,267–272).
- In-process `--cull=ab` (the same state drawn with and without the culling; the `aa` control is identical too): 0 pixels differ at TownFair 88–122 s (10 frames), along run 20261015-013210 (60, 160, 300, 880, 885, 890 and 1027 s: WildernessMine to TownFair) and the treehouse 10.53/40 s.
- Tests: `skinned_bounds_test` (the hull argument under 50 random poses with scaled joints, the importer's mirrored frame, every ep101 rig mesh bounded), `look_agent_bounds_test` (integration), args.

**Left (why not 60 fps yet):** ~2,300 draws a frame cost ~6 µs each on the UI isolate (Flutter GPU builds a pipeline descriptor and copies every binding's metadata per draw), about 15 ms of render CPU, plus a 9.4 ms tick on the same isolate. Next: the sim isolate (C2) to overlap the tick with the render; a lean occlusion encoder (the occlusion pass costs 7.7 µs a draw vs the glow mask's 3.9: per-draw rebinding of 7 textures and two material blocks; ~2 ms); fewer bindings per TtMesh draw.

## TownFair per-draw cost, phase D (2026-10-15): done

Plan: `docs/superpowers/plans/2026-10-15-perf-d-draw-cost.md` (spec R7). The goal was TownFair at a steady 60 fps.

**Where a draw's time went** (HEAD 984581b; `sample` of the release app symbolized with the engine dSYM, `tools/profiler` with `PROFILE_RAW`, `--gpu-bench`):
- Flutter GPU native calls are ~34 % of the main thread. Per draw it copies, hashes and looks up a pipeline descriptor (two string-keyed shader lookups), and re-sends every bound resource with a fresh `ShaderMetadata` copy. Each bind converts the uniform name from a Dart string.
- A bare draw is 0.87 µs, a texture bind 0.15, a uniform bind 0.27, `clearBindings` 0.18.
- Our occlusion pass bound TtMesh's 40-member block, all 7 samplers and a `ViewInfo` block (three native reflection calls) per draw: 7.7 µs against the glow mask's 3.9.
- Every skin computed and uploaded its joints each frame, including ~600 off-screen items.

**What changed** (all exact):
- **flutter_scene vendored** (`third_party/flutter_scene`, `PATCHES.md`):
  - P1: run-stable draw order (first-use keys, not `identityHashCode`). Captures are now deterministic run to run.
  - P2: `bindSampler`.
  - P3: `ShadowEncoder.surfaceBinder` and `engineVertexFor`.
  - P4: joints computed and uploaded when a pass first binds them.
- **Lean depth surfaces:** the caster and occlusion shaders take `TtDepthParams` (6 vec4s gathered from the material's block) and only their samplers. The atlas, info and random lookup left the TtMesh and outline materials, so the colour pass binds 4 textures, not 7, and `_push` no longer rebinds every receiver each frame.
- **Engine vertex shaders:** the maps, the occlusion pass and the glow mask draw TtMesh through the geometry's engine vertex shader (the same position body; `Vertex()` only lights). That drops the material block and keep-alive per draw.
- **Glow mask:** scratch blocks; bindings cleared only on a pipeline change.
- **Allocations removed:** AgentBounds corners, `_outOfView`, `LookBinding._bound`.
- **Runtime:** `AgentWorld` reads the scene's Location Info once per slice entry.

**Measured** (release, `--audio=off`, unattended; HEAD vs after, ms p50/p95; "CPU" = tick + paint sections):

| | HEAD 984581b | After D |
|---|---|---|
| TownFair dump route 90–125 s, panel hidden: gap | 29.6 / 34.2 (33.7 fps) | 25.6 / 28.5 (39.7 fps) |
| CPU | 27.4 / 30.0 | 21.7 / 24.0 |
| tick.total | 9.35 | 8.95 |
| paint.shadows | 8.27 | 5.3 (maps 1.04, occlusion 3.6, select 0.38) |
| paint.sceneRender | 7.86 (ScenePass 4.9, TtGlow 2.8) | 6.6 (ScenePass 4.2, TtGlow 2.2) |
| paint.sceneUpdate | 0.99 | 0.37 |
| TownFair, panel open: gap | 29.9 / 38.6 (32.5 fps) | 26.9 / 32.6 (38.5 fps) |
| TownFair late (run 013210, 875–905 s): gap / CPU | 33.9 / 31.5 (29.1 fps) | 29.3 / 25.8 (34.0 fps) |
| WildernessMine (013210, 155–190 s): gap / CPU | 10.2 / 9.6 (86 fps mean) | 9.35 / 8.8 (100 fps mean) |
| Treehouse D1 5–60 s: gap / CPU | 10.9 / 10.3 (80 fps mean) | 9.3 / 8.8 (101 fps mean) |

**Pacing:** with the 120 Hz display the gaps alternate (22/28 ms at a constant CPU cost); the gap is about the CPU + 4 ms.

**Equivalence:**
- **Fingerprints:** `route_bench --fingerprint`, HEAD vs after, is identical: TownFair dump route (2,558 lines), treehouse seed 0–60 s (4,107), run 013210 60–1028.6 s (28,479).
- **P1 vs HEAD:** 3 runs each (TownFair 5 frames, treehouse 2 frames with events and audio) are byte-identical, and every frame is one of HEAD's variants.
- **Every later stage vs the P1 build:** byte-identical. TownFair at 90/100/107.9/115/122 and 86–124 s every 4 s; treehouse at 3/10.53/20/30/40/50/60 s with events and audio; run 013210 at 60/160/300/880/885/890/1027 s.
- **`--cull=ab`:** 0 pixels differ at TownFair 88–122 s.
- **Tests:**
  - suites pass: mcsm_look, mcsm_look_scene, mcsm_chore, mcsm_runtime, mcsm_audio, mcsm_game (only the known episode_chase_data_test failure), and the player's unit tests;
  - every integration test passes, one at a time;
  - new: `fscene_patches_test` (P4) and `third_party/flutter_scene/test/draw_order_keys_test.dart`;
  - `shadow_caster_layout_test` and `look_shadow_pass_test` were updated to the new contracts.

**Ruled out (measured):**
- Glow-mask culling to the glowing items: 49 glow, 22 crossing the near plane, together covering the screen.
- Skipping occlusion non-receivers: 28 of ~350.
- Merging static draws: no two drawn static opaque items share transform, textures and constants.
- There is no depth prepass to drop.

**Left (why TownFair isn't at 60):**
- The UI isolate does ~21.7 ms of CPU: tick 8.9, paint 12.5. 60 fps needs ≲ 13 ms.
- Phase C2 (sim isolate) is assessed and planned in `docs/superpowers/plans/2026-10-15-perf-c2-sim-isolate.md`. It moves ~5–7 ms but leaves ~14–16 ms on the UI. (Done since: next section.)
- The paint's floor is Flutter GPU's per-draw native cost. Candidates: a patched engine (estimated −3 to −5 ms), or a TtMesh colour-pass vertex stage without the 40-member block (fmat emitter).

## Phase C2 (the game on its own isolate, 2026-10-15): done

Plan: `docs/superpowers/plans/2026-10-15-perf-c2-sim-isolate.md` ("Execution"). Stages C2-1 (the boundary, one isolate) and C2-2 (the isolate); C2-3 (the look's CPU side) not done.

**How:** the UI isolate keeps a replica of what it reads; the binding, look, particles and world text run unchanged on it.
- `Runtime.replica` over the player's own `SliceIndex`: the property store fed by coalesced set/key deltas (`PropertyStore.startTracking`, `takeDelta`, `applyDelta`), agent states, placement (`AgentWorld.takeDelta`), the event log.
- `GameView` (mcsm_game `sim/`): scenes, live agents (`SliceAgent.index`), texture overrides, and the draw answers (cameras, world texts, cursor, overlay) the `FrameExtractor` takes for the hosts the player has.
- `SimHost` (player) owns the GameSession, input, recorder, autopilot and the audio bridge; `InlineSim` (capture, `--sim=inline`) or `IsolateSim` (real time: `Isolate.spawn`, one frame ahead of the paint). `RemoteAudioSink`: the sim's bridge sends to the render isolate itself.
- Reads with game side effects keep HEAD's order: the replica's new property views and agent sets are touches the game repeats; scene cameras (`GetCamera` caches) and text resolves are taken at the player's apply / layout (inline).

**Equivalence:** `route_bench --fingerprint` identical (TownFair dump route, treehouse seed, run 013210 to 1028.6 s); captures byte-identical to HEAD (TownFair, treehouse with events and audio, run 013210), inline and with `--sim=isolate`; `sim_mirror_data_test`, `route_bench --mirror`; a real-time route recorded with the isolate replays headless as HEAD's does.

**Measured** (release, `--audio=off`, unattended; HEAD 3e06ffe vs isolate in one session; gap ms p50 / p95 (fps mean); UI CPU = tick − sim wait + paint):

| Stretch | HEAD | Isolate | UI CPU | UI tick |
|---|---|---|---|---|
| TownFair 90–125 s | 25.5 / 31.5 (39.2) | 21.3 / 28.4 (45.9) | 22.7 → 19.4 | 9.0 → 4.5 |
| TownFair, panel open | 26.0 / 34.8 (37.9) | 21.7 / 30.0 (44.6) | 22.8 → 19.3 | 9.1 → 4.5 |
| TownFair late (013210 875–905 s) | 29.8 / 37.6 (32.9) | 23.9 / 29.7 (40.7) | 27.4 → 22.0 | 12.9 → 8.1 |
| WildernessMine (013210 155–190 s) | 9.8 / 16.8 (92) | 8.3 / 10.2 (118) | 9.1 → 7.4 | 6.2 → 4.4 |
| Treehouse D1 5–60 s | 10.2 / 17.8 (87) | 8.3 / 10.7 (115) | 9.6 → 7.7 | 6.1 → 4.1 |

- The sim's TownFair frame: tick 4.8 + extraction 0.3 ms; the UI waits ~0.01 ms for it. `--sim=inline` costs +0.5 ms of tick.
- Pipelining adds one presented frame between input and display (spec C-e); `--sim=inline` keeps HEAD's latency. The sim's audio commands land one frame later so they stay against the picture.
- This session's machine was slower than the D session's (HEAD TownFair 25.5 vs 25.6 ms then; an earlier, busier run today 29.5).

**Left for 60 fps in TownFair** (isolate, ms p50): paint 13.8 (shadows 5.9, scene render 7.2) + UI tick 4.5 (look 1.6, binding 1.25, particles 1.2) = 19.4; 60 fps needs ≲ 14.5. Next: C2-3 (the look's constants on the sim, ~1.6 ms), particles' simulation on the sim (~0.6), D2 on the paint (a patched Flutter GPU, est. 3–5 ms).

**Caution for real-time measuring:** a real-time treehouse run without `--saves=off` writes checkpoints into the user store (`data/saves/default`); a route with a recorded start reopens its snapshot read-only.

## Audio preload (2026-10-16): done

Spec `docs/superpowers/specs/2026-10-15-audio-preload-design.md`, plan (with results) `docs/superpowers/plans/2026-10-15-audio-preload.md`.

- **What:** a native, process-wide decoded-audio cache (`mcsm_audio_out` `src/mcsm_pcm_cache.c`, `PcmCache`, `CachedPcmSource`): whole-file float32 decodes in native memory on two utility-QoS threads, a 512 MB budget, scene generations. The sim asks for what the game's preload signals reach (`Preloader.onAudio`, `AudioPrefetch`, `SimAudioPreload`: DlgPreload/ScenePreload chains, played and nested chores, the scene's sound modules); the render isolate plays from it and asks for a start's files when its command arrives (~85 ms early). `--preload=on|off` (real time; captures never preload). The Preloader's dialog walk follows jumps by name.
- **Measured:** every in-memory sound and voice line in the treehouse, TownFair, Wilderness and TownFairHall windows was decoded before it played (they used to start 18–37 ms late; lines decoded on the render isolate for up to 8 ms). Cache ≤ 213 MB in those windows. TownFairHall chore hitches 32 (max 36 ms) → 5 (max 17 ms).
- **Not fixed:** audio underruns come from whole-isolate-group stalls (render blocks > 20 ms coincide with long UI frames with `loop.lag`), not from loading; the render lead at a block's start is ~23 ms. Fixed by the native mixer ([[status-native-mixer]]): the mix renders in Rust in the output device's callback.
- **Tools:** `--profile` writes the render isolate's `audio.jsonl` (blocks with their lead, loads with preload hits, the cache's state) and a `wall` stamp per frame; `--audio=mute` measures the audio path silently.

## Pipeline prewarm (2026-10-16): done

**The problem:** Metal compiles a pipeline the first time it is used, on the UI thread, in two steps (flutter_scene PATCHES.md P5): `createRenderPipeline` compiles its two shaders (`Shader::RegisterSync`, 50–140 ms each on a cold cache), and the first draw with a new pass state waits on `newRenderPipelineState` (3–30 ms). macOS caches the results per app on disk (`$(getconf DARWIN_USER_CACHE_DIR)/<bundle id>/com.apple.metal`), but **every rebuild of the player starts cold** (measured: the same shaders after a rebuild took 2.9 s again). So the user's first run of each build paid ~2 s of compiles on a scene's first frames and then 70–160 ms hitches whenever a new material variant first drew (TownFair t ≈ 97.9: a TtMesh blend variant, 134 ms; the engine agent's 269 ms `RegisterSync` sample).

**What changed** (player `--prewarm=on|off`, on in real time, off in captures):
- When a 3D or UI scene host is first shown (the switch, under the game's black-out), `SceneHost.prewarm` runs one offscreen warm-up frame that is thrown away (`LookBinding.prewarm`, flutter_scene P6 `Scene.warmUp` with `beforeRender`):
  - every item, culled or not;
  - each TtMesh set also in the other variants its alpha mode can switch it to (opaque, blend, blend with depth write, add), once per vertex shader and culling;
  - the shadow caster maps (one opaque item per vertex stage and culling), the occlusion buffer and its filter;
  - the glow mask (every included item, plus the emissive fragment once per vertex stage and phase);
  - FX_PostColor (enabled for the frame);
  - a degenerate quad in each particle and text material.
- **The warm-up doesn't reach a shown frame.** Its 64 × 64 region never matches a view, so GPU pacing never re-presents it. The targets it touches (atlas, occlusion, glow) are cleared by every frame. Its draw-order keys are scratch keys (P1 numbering unchanged). Its kit nodes are removed last-first, so the scene's items keep their order.
- `--profile` now writes `stalls.jsonl` (each pipeline build and each draw over 1.5 ms, with where the pipeline was built) and the `load.pipe.build`, `load.pipe.draw` and `load.prewarm` sections.

**Measured** (release, `--audio=off`, unattended, a private bundle id whose Metal cache is cleared before each run; same build, `--prewarm=off` vs `on`; "play" excludes the start-at handoff frame; compile = stalls ≥ 5 ms):

| Window | Off: max gap / > 50 ms / compile | On: max gap / > 50 ms / compile |
|---|---|---|
| Treehouse 0–60 s (`--start=treehouse`) | 1529 ms / 4 / 1766 ms | 36 ms / 0 / 0 |
| TownFair 90–125 s (dump route) | 2097 / 3 / 2234 | 60 / 1 / 5 |
| Wither (run 185315, 1300–1340 s; TownFairDestroyed opens at 1307) | 1995 / 22 / 2140 | 367 / 10 / 0 |
| Wilderness (run 185315, 1445–1490 s; wildernessTile at 1453) | 1901 / 38 / 2039 | 1262 / 20 / 5 |

- **What's left in the wither and Wilderness windows isn't compiling.** The switch frames are scene loads: 1307 s at 350–400 ms and 1453 s at 1.3–1.4 s, the same with prewarm off. The other frames over 50 ms carry `loop.lag` with no compile.
- **The cost moves to the switch.** On a cold cache that is 2.4–3.0 s for a scene's first warm-up (treehouse, TownFair, TownFairHall, TownFairDestroyed). On a warm cache it is 45–55 ms (TownFair) and 0.3–24 ms for UI scenes. A later scene that shares the shaders costs 55–80 ms (wildernessTile, TownFairDestroyed after TownFairHall).
- **The steady state is unchanged** (TownFair, warm cache): gap p50 16.3 → 16.1 ms, p95 23.9 → 22.1 ms.
- **Equivalence:** captures with `--prewarm=on` and `off` are byte-identical: treehouse 10.53/40 s with events and audio, and the TownFair route at 90/100/107.9/115 s with 7 hosts warmed.

**Left:**
- A cold first scene still blocks 2–3 s at its switch. That is under the black-out, as S1 blocks on loading, but it is long. A shader cache that survives rebuilds (Metal binary archives) would need an engine change.
- The UI hosts loaded and warmed up when the game first activated them, mid-play (fixed: they load at startup, see "Scene loads off the frame").

## Hitches at cuts and the frame graph (2026-10-16): done

The user finished Ep101 (run `20261016-105005`) and felt hiccups when chores and cameras change; the F1 graph showed blocks of ~80 ms frames in `adv_nextTimeOnMC101` with "other" 78.8 ms, which told nothing.

**The frame graph** (`debug_state.dart`, `debug_panel.dart`):
- It repaints every frame on `DebugState.graph` (a CustomPainter behind its own RepaintBoundary, one path per group); the rest of the panel still rebuilds at most every 250 ms. Cost with the panel open (TownFair 90–125 s): the painter 0.55 / 0.74 ms p50 / p95 (`panel.graph`), UI CPU +0.5 ms p50, raster 1.9 → 0.7 ms.
- A frame stays open until the next tick, so its paint lands in it. "Other" is split into sim wait, loads (the sim's `load.*`, taken out of the phase they ran in through the new `phase.loads.<phase>` timing, and `load.host`), ui other, scene update, shadows, scene render, glow (`r.TtGlow`), overlay, pipelines (P5's build and slow-draw totals, taken out of the pass they stalled, and `load.prewarm`) and unaccounted (the loop's lag, at most the gap the tick and paint don't cover). Each frame's wall gap is a white tick; hovering a bar lists its groups and sections.
- **Why "other" was 78.8 ms:** it held `sim.tick` (the sum of the game phases, counted twice) and `sim.wait`. Both balloon when other processes load the CPU (agent builds: in this session's runs the chores phase took 20–70 ms instead of 4). Unattended NextTimeOn replays showed no 80 ms blocks without that load; with the panel open in an 1800×1040 window there were blocks of 58–67 ms gaps with an idle isolate (frames not delivered, not our work).

**Where the cut hitches came from** (the user's own trace of run 105005: frames within 0.3 s after a cutscene/camera chore start were > 50 ms 2.1 % of the time vs 0.1 % elsewhere):
- **Lazy chore and clip loads on the sim** (the main cause): cutscene chores S1's DlgPreload never reached (Lua asks for a preload where a script starts a chain, so `env_*_cs_*_7`, `_10`, … loaded in the frame they played, 5–36 ms each in run 185315), prop clips and lip-sync clips no chain prefetched, and the chores Logic nodes set.
- **Not** pipeline builds (a cold-cache replay of 1590–1750 s built none in play) nor agents first shown: every agent's meshes, textures and skin come with its host's load and its prewarm, and a camera cut's look work (re-solving the lighting for the new light composition) is 3–6 ms, the normal per-frame work, not a load.
- **Left:** a UI scene host loaded (and warmed up) the first time the game activated it, in the tick (fixed: UI scenes at startup, below). And dialogs Lua starts at a node no signal reached (`cs_returnWithLukas_1`, the free-run tiles, `amb_map_2`) still load their first chore in place.

**What changed** (real time only; captures and headless runs load as before):
- **Dialog lookahead** (`Preloader.lookAhead`, from `GameSession` after the DlgManager's update): when a dialog instance's leaf node changes, the chores of every branch ahead (next links, choice outcomes, conditional cases, sequence/parallel elements, jumps by name; 32 nodes, nearest first, at most 64 MB of chore files per instance) are prefetched.
- **Freeing the outcomes not taken:** when the choice pass takes a choice (`DlgManager.onChoiceTaken` → `Preloader.choiceTaken`), it frees its other outcomes' chores (first 32 nodes) and what they chained, unless the taken branch reaches them within 256 nodes, the game used them, another signal (DlgPreload, ScenePreload, played chores and their chains) pinned them, or a live lookahead wants them. `SliceIndex` tracks prefetched entries the game never asked for (`unusedBytes`, `isUnused`); `evict` drops only those (in flight too), so a freed chore asked for later is parsed again from the same file. An ended instance's chores stay: dialogs run again, and freeing them cost ~150 more misses over run 185315 for 15 MB.
- **Chains** also prefetch prop clips (`prefetchPropClip`) and voice lines' lip-sync clips; the walk takes Logic-node chores (`Walk Animation - Idle`).

**Measured.** Headless coverage (`tool/preload_check.dart`; every prefetch lands before the next frame, so a miss is a load no signal reached a frame ahead):

| Route (whole run) | Misses (ms) | Frames with ≥ 4 ms of misses | Prefetched, never used (peak, file bytes) |
|---|---|---|---|
| 185315 (TownFair → temple), base | 2,860 (2,092) | 63 | — |
| 185315, new chains, no lookahead (budget 0) | 2,178 (1,359) | — | 112 MB |
| 185315, after (lookahead, chains, freeing) | 1,955 (952) | 29 | 123 MB (117 entries freed; 133 MB without freeing) |
| 105005 (temple → end), base | 739 (415) | 7 | — |
| 105005, after | 568 (211) | 4 | 33 MB |

The ms are headless parse times (the player's are ~1.5–3× on a loaded machine). Most misses left are scene switches (under the black-out) and dialogs Lua starts at a node no signal reached.

Real time (release, `--audio=mute`, unattended; base sp4 dcdb43d and the branch back to back on a loaded machine; the max gaps are the scene switches and the end-of-episode menu's UI loads):

| Stretch | Base: gaps > 33 / > 50 ms, p95, sim load hitches | After |
|---|---|---|
| TownFair dialogs (185315, 85–200 s) | 273 / 149, 43.8 ms, 176 ms in 12 frames ≥ 4 ms | 241 / 102, 37.4 ms, 42 ms in 2 |
| Wither (185315, 1305–1345 s) | 344 / 157, 65.1 ms, 77 ms in 4 | 221 / 57, 47.8 ms, 68 ms in 5 |
| Nether ride (185315, 1940–2085 s) | 506 / 85, 35.8 ms, 161 ms in 8 | 357 / 61, 33.5 ms, 85 ms in 6 |
| Next time on (105005, 1705–1750 s) | 11 / 5, 15.1 ms, 28 ms in 1 | 3 / 3, 10.7 ms, 14 ms in 1 |

- The machine was shared with other agents' builds and runs (TownFair p50 23–24 ms against 21 on a quiet machine), so gap counts move by ±20 % run to run; the sim's load hitches are the direct measure.
- **Equivalence:** the treehouse D1 capture (10.53 and 40 s frames, events, audio) is byte-identical to base.

## Scene loads off the frame, UI scenes at startup (2026-10-16): done

The user felt "a very laggy cut transition" (run `20261016-170934`, dump 3, adv_wildernessMine): when `env_wildernessMine_cs_bridgeEscape_26` starts (378.57 s) the frames froze for 1–3 s in pieces, and again ~2 s later.

**Cause.** That chore's Lua calls `ScenePreload("adv_townFair")`, and the player built the whole TownFair host ahead of time on the UI isolate (`SceneHosts.preload`). It is a `Future`, but almost all of it is synchronous: parsing the 4.8 MB `.fscene` and its 129 prefab GLBs (`composeSceneAsync` → `glbDocument` → `importGlbToSceneDocument`, ~60 % of the UI samples in a 2.8 s window), the look's three GLB reads per file (`TtMaterial/MeshBounds/SkinnedMeshBounds.readGlb`, ~10 %), then the GPU side: reading every texture file in place, one `compute` isolate spawned per texture's mip chain (the UI isolate sat on the isolate group's locks for 100–300 ms), and all geometry uploads in one pass. Not the sim (its loads there were prefetched: `preload_check` 376–382 s, 7 misses, 6 ms), not pipelines, not the hold.

The stall at the dump itself (392.9 s) is the user's pause: the game clock stands still because the game was paused (F1), and the slow frames in it are the panel and the F12 dump.

**What changed** (player, `mcsm_slice_scene`, `mcsm_look_scene`, flutter_scene P7):
- `loadSlice` parses the document and composes its prefabs on a worker isolate (`Isolate.run`); `LookBinding.attach` reads its GLBs on another. Same data (ids are seeded from it).
- The UI-isolate part is paced (`loadPace`, 4 ms turns, then a zero timer lets a due frame through): the geometry uploads one resource at a time, the look's walk per node, the host's steps. Pacing changes when the work runs, not what it builds.
- `FileAssetBundle.load` reads asynchronously.
- flutter_scene P7: mip chains build on four long-lived worker isolates instead of a `compute` isolate per texture (same function, same pixels; `test/mipmap_async_test.dart`).
- **UI scenes at startup** (the user's decision, see [[status-playtest]]): `Session.preloadUi` loads and warms up every UI scene host of the slice (72 for Ep101: every one its resource sets mount) after the session opens and before play, under the loading screen; `--ui-preload=on|off` (real time on, captures off).

**Measured** (release, `--audio=mute`, unattended, base = sp4 486503c and the branch back to back on a shared, busy machine; "> 50 ms" counts play frames, the start-at handoff frame excluded):

| Window | Base: > 50 ms, worst frames | After |
|---|---|---|
| 170934 bridgeEscape_26 cut (370–392 s) | 18; 1919, 3019, 417, 394, 391, 370, 366 ms… (2.8 s of stalls in 378.6–379.5) | 3; 85, 54, 52 ms |
| 170934 TownFair switch (455–475 s) | switch frame 833 ms (host built ahead; sim 356 ms, prewarm 110) | 511 ms (sim 386, prewarm 39) |
| 105005 pause menu + temple entrance (75–95 s) | 3; 818, 354, 51 ms (UI hosts loading) | 1; 65 ms |
| 105005 templeHub → Interior (115–135 s) | 2; 484, 692 ms | 2; 227, 714 ms |
| 105005 next time on → end menu (1695–1752 s) | 5; 652 ms (end menu, credits, splash hosts), 140, 77… | 3; 116, 115, 99 ms |

- **UI hosts in play:** base loaded 7–15 per window mid-play; after, none (logged loads after `ui preload:` = 0 in every window).
- **Startup cost:** 72 UI hosts in 2.0–2.6 s (load 1.9–2.5 s, warm-up 85–150 ms with a warm Metal cache; a cold cache after a rebuild adds the UI shaders' compiles once).
- **Memory:** RSS within run-to-run noise (medians 0.8–2.2 GB either way on this machine).
- **Left:** the TownFair host's GPU side still takes ~4 frames of 50–85 ms about 2 s after the cut (geometry and texture uploads, paced; a frame is late by more than a turn, so something else holds it: GPU or allocation, INFERRED). The templeHubInterior switch's 714 ms frame has no UI-isolate work and no Flutter frame (the engine delivered none: base and after alike).
- **Equivalence:** captures are byte-identical to base: the treehouse D1 (10.53/40 s frames, events, audio) and run 170934's TownFair switch (466/470/478 s, events, audio). A capture awaits a `ScenePreload`'s host in the frame that asked (the load is no longer all synchronous, and its look warnings landed three seconds later in the event log). Route replays are unaffected (UI-isolate work only).
- **Tools:** `tools/profiler` raw samples now carry their timestamps (`PROFILE_RAW`: `times`), to find one long synchronous chunk; the host load logs its phases (`loaded …: realize (textures, geometry, nodes)`, `look …: (ms)`).

### Picture and sound in step at scene switches (2026-10-17): done

The user heard the destroyed town hall before it showed (run `20261017-103705`, debug entry TownFairDestroyed). **Cause:** with the sim on its own isolate (C2), one `frame` request ran the tick and then the audio bridge, so the frame that opened a scene started its emitters, ambience and music in the native mixer at once, while the player then spent 4.6–5.1 s loading that scene's host (the run trace's `audible` jumps 2.9 → 9.0 s across that frame, `t` stays at 0.083). In one isolate (and in the exe, whose scene load blocks its frame) the bridge runs only after the host sync. The same happened on the first frame after every `--start-at` fast-forward (all of the scene's sounds started under its load).

**Fix** (`isolate_sim.dart`, `session.dart`, `FrameExtractor.switchesShown`): a frame whose first active 3D scene isn't the host the player showed when it asked comes back without its bridge and draw answers; the player syncs its hosts (load, warm-up) and then asks `present` for them, before the next frame (the sim serves in order). The game doesn't tick meanwhile (as before: the next frame is asked for after the sync). Background `ScenePreload`s stay paced. The player logs `scene switch at <t>: <scene> shown after <ms>; the game's sounds start now`.

**Follow-up (2026-10-20, fix-sweep102):** the user still heard each next scene's first sounds before its picture at every recap swap (run `20261020-002116` dump 1). The bridge ran in `present` right after the host sync, but the new host's first paint can block the UI isolate for most of a second (the user's trace: the audio clock ran 0.73–0.79 s ahead in the frame after each swap, game dt capped at 0.1). The switch frame is now drawn with its new host from a `draw` answer, without the bridge; `present` (the sounds) runs at the next step, once that picture was painted. The game doesn't tick in that step.

**Checked** (release, `--audio=mute`): TownFairDestroyed debug start (held 4.6 s), Continue (4.8 s), a new game's TheEnd (1.8 s) and TheEnd → treehouse (preloaded, 73 ms), run 170934 from 368 s (wildernessMine after the fast-forward 2.5 s; the preloaded TownFair 63 ms). The hitch wins stay: 170934's bridge cut 370–392 s has 3 frames > 50 ms (82, 62, 52 ms). Captures run the sim inline (unchanged path).

## Patched Flutter engine, perf E (2026-10-17): done, opt-in

Spec `docs/superpowers/specs/2026-10-16-perf-e-engine-design.md`; plan and full numbers in `docs/superpowers/plans/2026-10-16-perf-e-engine.md`. Tooling: `third_party/flutter_engine/` (`build.sh`, `README.md`, `patches/0001–0003`) and `third_party/flutter_gpu/` (Dart side, `PATCHES.md` G1–G3).

**Why:** per draw, Flutter GPU did the following. Measured on sp4 with `sample`, it was ~2.4 µs native per draw.
- It copied, hashed and looked up a whole pipeline descriptor, with two string-keyed shader lookups.
- It re-sent every bound resource with a `ShaderMetadata` copy that Metal never reads.
- It converted every bind's uniform name from a Dart string.

**What changed:**
- **E1:** the pipeline is cached per pass and pipeline state.
- **E2 (Metal):** bindings go by metadata pointer, and only changed ones are sent.
- **E3:** binds use a resolved slot index; a cached draw can't block.
- **G1–G3:** the vendored flutter_gpu uses E3 through leaf FFI calls. It detects the exports and falls back to the stock calls on the prebuilt engine.
- **Build:** patch 0001 links with Xcode's `ld`, because lld can't read the macOS 27 SDK's `.tbd` files.

**Measured** (TownFair dump route 92–125 s, ~1,050 draws, p50; prebuilt → E1–E4):
- gap 17.5 → 15.7–16.1 ms;
- shadows + scene render 7.7 → 5.7 ms;
- all-in CPU per draw 6.7 → 4.6 µs;
- `--gpu-bench` bare draw 0.89 → 0.12 µs; a texture bind 0.17 → 0.10 µs.

**Equivalence:** treehouse D1 (frames, events, `audio.wav`) and the TownFair route's frames and events are byte-identical across:
- the prebuilt engine;
- the local stock build;
- E1+E2 with the vendored package's fallback;
- E1–E4.

**Using it:**
- `third_party/flutter_engine/build.sh all` puts ~12 GB in `$MCSM_DATA/engine`. It needs the Metal Toolchain, and `.env` gets `MCSM_LOCAL_ENGINE=$MCSM_DATA/engine/flutter/engine/src`.
- `play.sh`'s release build then adds `mcsm_engine_args` (`--local-engine=host_release_arm64`). The app becomes arm64-only.
- Unset, everything stays on the prebuilt engine. Profile and debug builds always do.
- Each Flutter upgrade needs the patches re-applied and a rebuild.

**Stage 5 (2026-10-17): shaders compiled at build time.** flutter_scene P8 compiles every bundle's Metal shaders with `xcrun metal` into a new bundle field. Engine patch 0004 loads them, and compiles the source only if there are none or they don't load.
- Cold Metal cache (a fresh build), all compile stalls from launch: treehouse start 2,935 → 485 ms, TownFair 3,126 → 537 ms. Shader registration went from 284–429 ms to 0; the scene's prewarm from 426–628 to 114–177 ms.
- Captures are byte-identical to the prebuilt engine compiling the source.
- **Left:** a Metal binary archive for the ~0.5 s of pipeline-state compiles.

**Cross-platform (2026-10-17):** the patched engine builds for macOS arm64/x86_64, Linux x64/arm64 (workstation) and Windows x64/arm64 (the Windows VM). Patch 0005 persists ANGLE's programs on Windows. No desktop embedder uses Vulkan, so there is no `VkPipelineCache`.
- `tools/gpu_smoke` runs on macOS, Linux and Windows: draws 4–7× cheaper than the stock engine.
- `impeller_unittests` (Vulkan/SwiftShader): 711 passed.
- `MCSM_LOCAL_ENGINE_NAME` picks the x86_64 engine; `universal_app.sh` makes a universal player.
- What's left before it becomes the default: plan, "Cross-platform".

**Default and release (2026-10-17, user: "yes", "release to github assets").** `play.sh` builds on the patched engine whenever one is in `$MCSM_DATA/engine`: fetched at `engine/macos-arm64|macos-x64/src`, or built at `engine/flutter/engine/src`. `.env` `MCSM_LOCAL_ENGINE=off` (or empty) means stock; a path means that engine. `MCSM_LOCAL_ENGINE_NAME` picks `host_release_arm64` or `host_release`.
- **Release:** the private repo's GitHub release `engine-deb287481e3c-mcsm5` holds all six targets as `.tar.xz` (14–21 MB each), with SHA-256 files and `SHA256SUMS`. mcsm6 (2026-10-22, `RELEASE`) supersedes it once published (see below).

### mcsm6 (2026-10-22, engine agent; branch fix-engine)

Patches 0006–0008 (third_party/flutter_engine/README.md "mcsm6 results" has the numbers):
- 0006: a pipeline's colour attachments take their own formats; a colour write mask; `InternalFlutterGpu_McsmFeatures` (bits 1/2/4/8), found by flutter_scene P23 and the runners. The occlusion buffer is RGBA8 + R32F as the exe's (WildernessTile render targets −364 MB); on Metal both engines run the same `tt_shadow_*8` shaders, so frames are byte-identical either way (vs mcsm5: 8 px over 19 frames, max 2 levels: the filter's taps are now the hardware bilinear done in the shader with an 8-bit weight).
- 0007: release builds take `--new_gen_semi_max_size`/`--new_gen_semi_initial_size`/`--verbose_gc` from `FLUTTER_ENGINE_SWITCHES` (dart-flags only; on Windows read with GetEnvironmentVariableA, since flutter_windows.dll's static CRT copies the environment at load); profile builds also `--no-inline-alloc`, `--profile_vm` (`build.sh` with `MCSM_ENGINE_MODE=profile`, used by profile.sh when present). The runners set the new generation to 64 MB (`--new-gen=<MB>`, `MCSM_DART_FLAGS`): scavenge pauses ~41 → ~19 ms/s in five big scenes.
- 0008: retained draws (DrawList record/replay). The occlusion pass replays each static TtMesh item's draw (mcsm_look_scene `retained_occlusion.dart`, flutter_scene P24, `--retained=on|off`, on by default): byte-identical, −0.22..−0.29 ms a frame. The floor left is Metal's per-draw encoding (~0.9 µs) plus per-item culling/checks (~0.8 µs); bigger wins need indirect command buffers or fewer draws. The scene pass and shadow maps are not retained yet.
- The glow mask over the depth prepass (`--glow-mask=prepass`, the default since 2026-10-24 on the user's 10-22 yes; refs data/reference/oracle/mcsm6-glow) saves ~0.8 ms of TtGlow; it lets glow through where a glow set and a non-glow set of one mesh share a depth, as the exe's Glow pass does.
- Tools: `data/work/coordinator/agents/engine/` (capset.sh/capcmp.sh, abx.sh A/B with env/args, gcab.sh + gcstat.py for --verbose_gc).
- **Fetching:** `third_party/flutter_engine/fetch.sh` or `fetch.ps1` downloads, checks and unpacks a target and links its dart-sdk; `package.sh` and `package.ps1` make the archives.
- **Checks:** the macOS packages built the player (arm64 and x86_64), and the Linux and Windows x64 ones built gpu_smoke, each from the unpacked archive. A fresh fetch followed by `play.sh` played on it.
- **The guide** for every OS is `third_party/flutter_engine/README.md`; README.md has "Faster engine (optional)"

### mcsm7 (2026-10-25/26, engine7 agent; branch fix-engine7)

Patches 0009–0012 (third_party/flutter_engine/README.md has each), Dart flutter_gpu G6/G7, flutter_scene P32–P34, look PassRun. Feature bits 16, 64, 128, 256, 512 (`InternalFlutterGpu_McsmFeatures` returns fixed bits; flutter_scene's getters for 16 and 256 are Metal-only).
- **Per draw (0009/0010, G6, P32):** pipelines cached on each RenderPipeline across passes plus a recent-pipeline cache, bind-order binding arrays, a sampler cache, Metal re-arms an unchanged pipeline, flat binding cache; Dart leaf setters with memos. gpu_smoke scene-like draw (2 VBs, 2 uniform blocks, 3 textures, cull + winding per draw; M2 Pro): stock 2.0 µs, mcsm6 0.74, mcsm7 ~0.6; bare draw 0.13 → 0.07. A batched command stream was built, measured no cheaper, and dropped. User 10-26: per-draw work is done; no more µs tuning.
- **Passes and uploads:** several passes on one command buffer (bit 64; glow 8→1, DOF 6→1, SMAA 2→1, occlusion prepass 2→1, filter 2→1 command buffers), direct host-visible texture writes (bit 16, Metal; P33 joint textures: JointUploads.flush 2.0 → 0.48 % of TownFairHall's UI thread).
- **Instancing support (user 10-25: in mcsm7 before the release):** draws from a first instance on every backend (0012, G7 `draw/drawIndexed(firstInstance:)`, a Dart fallback on other engines); per-instance attributes + instance count were already stock; viewport arrays on Metal (0011 + P34 `flat out uint mcsm_viewport_index` → `[[viewport_array_index]]`, `mcsmSetViewports`); MRT on Metal (mcsm6) and GLES (0010). gpu_smoke checks each: one instanced draw into 4 tiles == 4 per-tile draws (0 px), first-instance draws == offset bindings (0 px, plain and indexed), a G-buffer pass (RGBA8 + R32F + depth, depth test, instanced). **GLES has no viewport arrays** (user 10-26: no emulation; casters draw per tile there; Vulkan's multiViewport comes with mcsm8, [[decision-vulkan-desktop]]).
- **Checks:** captures (11 sets: frames, events, audio) byte-identical vs main d28622fb on mcsm6 for the branch on the stock, mcsm6 and mcsm7 engines (and on the player built from the unpacked macos-arm64 archive). Linux x64 (GLES on the RTX 4060 Ti, headless GNOME Shell): stock vs mcsm7 treehouse D1, TownFair, TownFairHall captures identical; gpu_smoke all ok there (MRT and the G-buffer pass run on GLES; viewport arrays and direct writes report "not on this backend").
- **Closing measurement** (scene_bench, b1 = main on mcsm6 vs a7 = branch on the mcsm7 archive, interleaved, one measure.sh per scene, 2026-10-26, M2 Pro at load 3–10; pairs, not absolutes):

| Scene | p50/p95/p99 ms b1 → a7 | > 16.7 ms | paint.shadows p50 | paint.sceneRender p50 |
|---|---|---|---|---|
| TownFair | 11.9/18.4/22.7 → 11.3/17.7/20.7 | 7.8 → 5.4 % | 2.27 → 2.09 | 3.97 → 3.52 |
| TownFairHall | 13.2/20.2/27.0 → 12.9/19.5/23.4 | 12.3 → 10.4 % | 2.98 → 2.70 | 3.14 → 2.75 |
| WildernessTile | 11.8/18.8/22.3 → 11.3/19.0/22.0 | 8.7 → 7.7 % | 0.83 → 0.73 | 3.66 → 3.11 |
| EllieWitherstorm | 11.8/22.4/27.5 → 10.8/18.6/24.7 | 13.7 → 7.6 % | 1.31 → 1.19 | 4.18 → 3.68 |
| TheEndMansionLab | 11.6/16.9/20.2 → 12.1/17.0/20.3 | 3.7 → 3.9 % | 1.04 → 0.97 | 2.37 → 1.99 |

  The UI thread's scene render is ~0.4–0.5 ms cheaper a frame everywhere; the heavy scenes are still over 16.7 ms at p99. The rest is the final perf round's: one MRT G-buffer pass, instanced casters/crowds ([[decision-instance-everything]]).
- **Release:** `RELEASE` = engine-deb287481e3c-mcsm7; archives in `data/engine-mcsm7/` (six targets, SHA256SUMS, release-notes.md); the coordinator publishes. Tools: `data/work/coordinator/agents/engine7/` (verify7.sh, capset.sh/capcmp.sh, ab.sh + close7.py, smoke.sh; workstation `agents/engine7/` build7.sh, players7.sh, lcap.sh, smoke7-linux.sh).

### mcsm8 (2026-10-26/27, engine7 agent; branch fix-engine7): Vulkan on Windows and Linux

Patches 0013–0018 (third_party/flutter_engine/README.md, "Vulkan on Windows and Linux"). Impeller runs on Vulkan on both desktop embedders wherever a device works; GLES stays the fallback and `MCSM_RENDERER=gles`; the choice is logged. Feature bit 1024 = the bits are the running backend's; Vulkan has 256 (viewport arrays) where the device has multiViewport + a vertex viewport index (RTX 4060 Ti, UHD 620, lavapipe).
- **CPU cost found with a temporary per-call profiler** (MCSM_VK_PROF, dropped):

  | Per call, µs | RTX | UHD 620 |
  |---|---|---|
  | Command buffer | 3.6 | 12–20 |
  | Pass begin | 3.8 | 13 |
  | Submit (`vkQueueSubmit`) | 8.7 | 28 |
  | Draw | 0.8 | 3 |
  | Replayed draw | 1.6 | 9 |

  Fixes:
  - per-thread pools disposed at most every 16 ms (submits and texture overwrites alike);
  - fences reused (`vkCreateFence` cost ~300 µs on NVIDIA);
  - bindings without ShaderMetadata copies, recorded and replayed;
  - unchanged pipeline, vertex, index and descriptor binds skipped;
  - dynamic uniform buffers;
  - descriptor sets reused within a pass.

  gpu_smoke per draw on the RTX: from 0.74 to 0.16 µs.
- **Correctness found on the way:**
  - the render pass/framebuffer cache was keyed on colour 0 only: a load after another pass's clear cleared again, and a second depth target was ignored. gpu_smoke "pass reuse" checks it.
  - loaded depth started UNDEFINED.
  - colour textures were sampled while still UNDEFINED. Validation flagged this in four Ep101 scenes. Fixed by clearing each new texture at creation. The first attempt, a bare UNDEFINED → read-only transition, put garbage blocks in the UHD 620's frames (the user saw them on the tablet 10-27 00:16). A bisect build with per-change switches pinned it, and the clear fixed it.
  - the staging-pool out-of-memory on the RTX's 256 MB BAR heap.
- **Checks:**
  - Khronos validation: every Ep101 route for 40 s on the RTX, plus gpu_smoke: 0 errors.
  - Treehouse D1 at 9 times (2–40 s), TownFair and TownFairHall: events and audio bit-identical between Vulkan and GLES. Frames differ only by GPU rounding: RTX 0–4 px over 16 levels per frame; UHD 620 101–662 px of 921,600. The one exception is the timed choice's UI text fade at 20 s (909 px on the RTX), which is wall-clock timed, not a render difference.
  - Mac: 11 capture sets byte-identical to mcsm7's.
  - Windows minimize/resize stress run on the UHD 620: survived. A GPU-less VM falls back to ANGLE.
- **Frame time, Vulkan vs GLES** (p50, 12–30 s real-time runs; the workstation was shared, so read these as pairs):

  | Machine | Scene | Frame gap | UI build + raster |
  |---|---|---|---|
  | RTX | Treehouse | 16.7 vs 16.7 ms (60 fps on both) | 10.2 vs 11.1 ms |
  | RTX | TownFairHall | 17.6 vs 28.8 ms | |
  | UHD 620 | Treehouse | 33.3 vs 32.7 ms (both GPU-bound at 30 fps) | 19.2 vs 27.8 ms |

  On the UHD 620, Vulkan has p95 34.7 vs 41.9 ms. Its UI thread is about 1.5 ms over GLES's: GLES only records on the UI thread and replays on the raster thread, while Vulkan encodes as it goes. shadows.occlusion is 2.2 vs 1.2 ms: Intel's per-draw driver cost.
- **Release:**
  - `RELEASE` = engine-deb287481e3c-mcsm8 on the branch;
  - archives (six targets, SHA256SUMS, release-notes.md) in `data/engine-mcsm8/`;
  - tools are in `data/work/coordinator/agents/engine7/` (NOTES.md) and on the workstation in `agents/engine7/` (build8.sh, build8a.sh, lcmp8.sh, stab8.sh, smoke8.sh, pkgtool/).

### perf3: the final round (2026-10-27, branch fix-perf3)

Spec `docs/superpowers/specs/2026-10-27-perf3-gbuffer-instancing-design.md`, plan `docs/superpowers/plans/2026-10-27-perf3-gbuffer-instancing.md`; notes and tools in `data/work/coordinator/agents/perf3/` (NOTES.md; build.sh, capset.sh/capcmp.sh, ab.sh + abtable.py, census.sh + census.py/census2.py; workstation `agents/perf3/` player.sh, lcap.sh, lbench.sh).
- **One G-buffer pass:** on Metal it already was (the occlusion pass is the depth prepass since P15). On GLES/Vulkan the exe layout and the merged pass were gated on macOS; they now follow the engine's bits (`mcsmMultipleColorAttachments`: Metal, GLES bit 128, Vulkan; caster rows from the info texture on GLES, `tt_shadow_occlusion8t*.frag`), and the glow mask over it with them. Linux RTX, real time, UI loop p50: TownFair 16.0 → 14.0 ms (Vulkan), 15.6 → 13.3 (GLES); TownFairHall 14.3 → 12.0, 14.2 → 10.8. No encoded-normal target (no reader: the gobos encode the normal in the occlusion shader); the glow stays the exe's separate Glow pass (LESSEQUAL over the G-buffer depth lets glow win ties).
- **Instancing** (decision-instance-everything): a joint pool (P36, a second copy of every skin's matrices in one texture), instanced skinned vertex stages (P37), shadow maps across atlas tiles with viewport arrays, the G-buffer pass's skinned sets, the colour pass's TtMesh draws with per-instance constant blocks (P38 OpaqueInstancer, generated stages). Byte-identical captures with every part on. Only the maps' instancing is on by default: the G-buffer's and colour pass's measured slower than the draws they replace on every backend (draws ~0.6 µs since mcsm7). `--instancing=on|all|off|<maps,gbuffer,colour>`.
- **Draw census** (`MCSM_DRAW_CENSUS`, P35): every draw of one frame in n with its pass and keys.
- **Found:** Metal's fast math turns a changed expression in a shared shader body (even a 0 read from FrameInfo) into other vertex bits; mcsm8 Vulkan replays of retained draws into the merged pass (three colour targets) give wrong pixels (worked around: no replays there on Vulkan; reported to engine7).
- **Closing measurement** (scene_bench under measure.sh, main acf4fa51 vs fix-perf3 b032013b, interleaved per entry, 2026-10-27 03:00–03:35, load 4.3–15: the machine wasn't quiet, so read pairs, not absolutes):

  | Scene | p50/p95/p99 ms main → perf3 | > 16.7 ms | UI loop p50 | shadow maps ms (draws) | sim tick p50 |
  |---|---|---|---|---|---|
  | TownFair | 9.3/16.1/19.1 → 9.5/15.8/18.7 | 3.8 → 3.2 % | 6.23 → 6.44 | 1.22 (388) → 1.00 (116) | 4.3 |
  | TownFairHall | 10.7/16.5/21.0 → 10.7/16.6/20.8 | 3.6 → 4.4 % | 5.36 → 5.35 | 1.43 (473) → 1.14 (117) | 6.2 |
  | TownFairHallRedux | 10.1/16.7/19.6 → 9.9/16.6/19.3 | 4.9 → 4.3 % | 5.66 → 5.59 | 1.71 (584) → 1.36 (154) | 5.5 |
  | TownFairDestroyed | 8.4/14.9/21.4 → 8.4/15.1/21.5 | 2.8 → 2.7 % | 5.39 → 5.36 | 0.25 (174) → 0.26 (108) | 3.6 |
  | WildernessTile | 10.0/17.3/19.9 → 9.9/17.1/19.3 | 7.1 → 5.9 % | 5.93 → 5.91 | 0.27 → 0.28 | 4.5 |
  | WildernessTileTower | 9.2/16.8/19.2 → 9.1/16.7/18.8 | 6.0 → 4.8 % | 5.93 → 5.73 | 0.30 → 0.32 | 4.0 |
  | EllieWitherstorm | 9.8/17.6/21.4 → 9.7/17.8/20.5 | 7.7 → 8.6 % | 7.08 → 7.34 | 0.25 → 0.26 | 4.1 |
  | EllieInterior | 8.4/16.3/19.0 → 8.4/15.4/18.6 | 3.2 → 3.1 % | 5.96 → 6.08 | 0.18 → 0.20 | 2.6 |
  | EllieCourtyard | 8.4/13.4/16.4 → 8.4/13.2/15.9 | 0.6 → 0.4 % | 4.11 → 5.20 | 0.23 → 0.23 | 4.2 |
  | MeetEllie | 8.3/9.5/12.7 → 8.3/10.1/14.0 | 0.2 → 0.4 % | 4.75 → 4.84 | 0.19 → 0.20 | 2.6 |
  | SorenCourtyard (102) | 8.3/8.5/10.2 → 8.3/8.5/10.5 | 0.1 → 0.1 % | 3.65 → 3.75 | 0.25 → 0.27 | 2.5 |
  | SorenCourtyard (104) | 13.3/20.1/23.8 → 13.3/19.1/22.9 | 22.6 → 18.9 % | 7.63 → 6.76 | 0.37 → 0.39 | 7.5 |
  | TheEndMansion | 8.3/14.2/17.2 → 8.4/13.8/17.5 | 1.3 → 1.7 % | 3.85 → 3.68 | 0.18 | 5.3 |
  | TheEndMansionLab | 9.6/15.8/18.3 → 10.0/16.4/18.8 | 2.4 → 3.6 % | 4.19 → 4.35 | 0.28 → 0.29 | 6.3 |
  | SorenPortalRoom | 10.7/17.5/21.4 → 10.9/17.9/21.0 | 5.9 → 6.2 % | 5.13 → 5.04 | 0.15 | 6.4 |
  | PortalRoomRedux | 11.4/18.9/22.2 → 11.4/18.8/21.3 | 7.9 → 7.6 % | 5.35 → 5.33 | 0.33 → 0.34 | 7.0 |
  | PreviouslyOn 102 / 103 / 104 | p99 31.7 → 34.1 / 22.9 → 25.1 / 36.8 → 35.1 | ≈ | ≈ | ≈ | 5–7 |

  On the Mac the maps' instancing takes 0.2–0.35 ms off the crowd scenes' shadow pass; nothing else moved beyond the noise (the G-buffer was already one pass there). Linux RTX (real time, main → perf3): UI loop TownFair 16.0 → 14.1 ms (Vulkan) / 15.6 → 13.7 (GLES), TownFairHall 14.3 → 9.9 / 14.2 → 12.1, WildernessTile 15.3 → 13.0 / 14.8 → 12.7; frames over 16.7 ms −13 to −21 points.
- **Still over 16.7 ms at p99 on the Mac** (all the heavy scenes, 18–23 ms; the recaps 23–37 ms):
  - TownFairHall(+Redux), the lab, the portal rooms, SorenCourtyard 104: the slow frames wait for the sim isolate (sim tick ~6–7.5 ms p50, ~10–11 ms in the slow frames; engine7's 10-26 bench). Rendering doesn't touch that.
  - TownFair, WildernessTile, the Ellie scenes: the UI isolate (loop ~6–7 ms p50, 11–13.6 ms in slow frames): the look, the binding and each pass's per-item Dart work. Draws cost ~0.6 µs in the engine since mcsm7, so fewer draws no longer buy much; what's left is per-item work in Dart, not draw count.
  - The recaps: scene switches (loads), not steady frames.
  - The machine ran at load 4–15 during the measurement; earlier quiet runs put these scenes ~1–2 ms lower at p99.

## perf4: the Dart side (2026-10-27): done

Spec `docs/superpowers/specs/2026-10-27-perf4-dart-side-design.md`; notes and tools in `data/work/coordinator/agents/perf4/` (NOTES.md; build.sh/buildprof.sh, capset.sh/capcmp.sh, fpset.sh (route_bench fingerprints, 9 routes), evcmp.sh (isolate-mode event logs), ab.sh + memtab.py/simtab.py, rbgc.sh (headless MB/frame), gcrate.py/gctypes.py/gcpromo.py (`--verbose_gc` logs), slowcls.py (slow frames by cause), treeall.py (`sample` trees merged over the DartWorker threads), accprof.dart/allocdelta.dart/alltrace.dart (VM-service allocation views)). Two batches: e8f6483f..bb8c07ad (landed as 97d41582) and fix-perf4 on main 2c533504.
- **Allocation, sim isolate:** headless TownFairHall 3.80 → 2.25 MB a frame (chore engine objects, `forEach` instead of `.entries`, no boxed doubles from `?.`/`??`, no capturing closures per item, the extractor's anchors compared in place, the bridge's indexed walk and parameter memo). Ground truth is `--verbose_gc` bytes: AOT allocation tracing samples only ~1/10.
- **The sim's critical path (isolate mode):** the sim answers as soon as the snapshot and draw answers exist and runs the audio bridge after; the UI asks for the next frame before its particles step.
- **Binding:** share-skip (~60 % of TownFairHall's joint writes were overwritten by the shared-skeleton copy), placements in place; flutter_scene P40.
- **Lazy manifest:** agent entries stay bytes until read (`JsonScan`), ScenePreload decodes a scene's entries on a worker ahead (headless recap RSS 268 → 186 MB).
- **Sim per-frame recomputation:** the triggers make each placed box's oriented box once per placement; the world's attachment scan reads only views added since its last pass, and a new leaf property set (every new view) no longer forces a rescan of every agent's Location Info (`PropertyStore.sharedStructClock` + `takeStructLeaves`). Recap sim samples: world updates ~17 → ~2 % of the tick. The extractor sends new property agents from the growing list instead of copying every view each frame (~1.6 % of a recap's tick).
- **Loads:** each GLB a scene's look reads is read once (one JSON decode for materials, caster bounds and skinned bounds; the binary only for skinned GLBs; it was read whole three times).
- **GC pacing** (`--gc=paced`, the default; `--gc=vm` is the VM's own policy; `apps/mcsm_player/lib/src/app/gc_pacing.dart`): the engine calls `Dart_NotifyIdle` after every frame, and the VM's idle policy starts a concurrent mark of all of old space once it has grown by two pages (vm/heap/pages.cc), which meant a full mark of 580–770 MB about every 0.6 s, plus idle scavenges, each mark ending in a stop-the-world finalize. Each frame now runs balanced (the VM's own thresholds, back-pressure marking and sweeping); from a post-frame callback until the next frame the mode is latency, so the engine skips the idle notification (runtime_controller.cc). Holding latency all the time let a recap's marks fall behind (finalizes 30–110 ms). TownFairHall, last 20 s: 34 marks + 126 idle scavenges, 506 ms of pauses → 1 mark, 278 ms.
- **GPU memory under pacing:** Flutter GPU textures and buffers are freed only when the GC finalizes their Dart objects, and the VM doesn't count that memory. Without idle marks, TtShadows' atlas (150–200 MB, made again at every layout change) piled up: TownFairHall footprint 3.3 → 4.6 GB. Two fixes: (1) relief: flutter_gpu G8 `GpuMemory.totalBytes`; when it has grown by 256 MB since the last relief, the frames let the idle notification through (≤ 90 frames, or until it falls back by half); (2) the atlases of the last two layouts are kept for 600 frames and taken again (every frame that reads the atlas clears it first). TownFairHall end footprint b0 3.3 GB, main 4.6, branch 3.5–3.7. Relief vs none (F2 A/B): frame times the same within the noise, ~1 GB less at the end.
- **Checks:** 11 capture sets (d1 recap tf wc lab valley chasm portal el tfh nto) byte-identical against main for every commit (frames, events, audio); route_bench fingerprints identical on 9 routes (TFH, lab, portal, SorenCourtyard 104, Ep102 recap, TownFair, EllieWitherstorm, treehouse seed, Ep102 run 20261020; `--all-props` on 3); `--mirror=1` with pose poison clean; isolate-mode event logs identical (hitch timings aside).
- **Closing measurement** (scene_bench under measure.sh, interleaved per entry; b0 = main before perf4 f08471d3, main = 2c533504 with the first batch, branch = fix-perf4; 2026-10-27 19:35–20:20; load 5–21, other agents running: read pairs and trends, not absolutes; gap p50 8.3 ms = the 120 Hz display):

  | Scene | p50/p95/p99 ms b0 → main → branch | > 16.7 ms | sim tick p50 | footprint end GB |
  |---|---|---|---|---|
  | TownFairHall | 14.0/21.7/26.5 → 9.0/14.4/17.8 → 9.0/15.1/19.7 | 20.3 → 1.6 → 2.6 % | 8.52 → 6.00 → 5.72 | 3.3 → 4.6 → 3.7 |
  | TownFairHallRedux | 13.6/22.4/66.7 → 10.0/16.7/66.7 → 9.9/19.2/66.7 | 23.0 → 5.0 → 8.3 % | 7.78 → 5.94 → 5.67 | 3.6 → 4.6 → 4.5 |
  | TheEndMansionLab | 12.1/17.1/23.0 → 8.3/13.0/18.1 → 8.3/14.5/19.1 | 6.4 → 1.6 → 1.9 % | 7.19 → 5.93 → 6.01 | 3.0 → 3.1 → 3.2 |
  | SorenPortalRoom | 11.1/18.4/22.1 → 8.3/11.0/66.6 → 8.3/10.1/14.6 | 8.9 → 2.6 → 0.4 % | 6.62 → 4.96 → 4.78 | 3.1 → 3.1 → 3.1 |
  | PortalRoomRedux | 12.6/22.2/27.5 → 8.3/10.1/12.1 → 8.3/12.1/58.3 | 27.5 → 0.2 → 1.8 % | 7.75 → 5.28 → 5.29 | 3.4 → 3.5 → 3.3 |
  | SorenCourtyard (104) | 14.1/22.0/27.1 → 12.7/22.4/62.5 → 13.2/19.8/25.0 | 24.1 → 21.4 → 24.0 % | 8.05 → 7.11 → 7.18 | 3.3 → 3.5 → 3.7 |
  | TownFair | 12.1/26.4/66.7 → 8.9/13.3/18.5 → 8.8/16.2/19.2 | 18.9 → 2.3 → 3.1 % | 5.11 → 4.11 → 3.96 | 3.5 → 3.8 → 4.0 |
  | WildernessTile | 11.4/18.1/21.5 → 9.4/18.6/19.9 → 10.6/19.0/20.2 | 9.0 → 9.7 → 13.8 % | 5.18 → 4.24 → 4.60 | 3.0 → 3.2 → 3.5 |
  | EllieWitherstorm | 10.6/18.1/22.2 → 8.4/17.2/19.8 → 8.4/17.4/19.6 | 9.4 → 6.7 → 7.3 % | 4.35 → 3.57 → 3.50 | 3.5 → 3.7 → 4.0 |
  | EllieInterior | 8.4/14.6/17.5 → 8.3/9.7/29.5 → 8.3/9.7/15.4 | 1.7 → 1.3 → 0.4 % | 3.01 → 2.25 → 2.20 | 3.3 → 3.2 → 3.2 |
  | PreviouslyOn 102 | 12.8/27.9/39.6 → 8.3/16.6/29.6 → 8.4/19.4/66.7 | 25.8 → 4.6 → 7.2 % | 8.58 → 5.19 → 4.57 | 3.7 → 4.5 → 3.8 |
  | PreviouslyOn 103 | 10.2/18.9/25.4 → 8.4/20.2/66.7 → 8.4/17.2/20.0 | 9.1 → 12.1 → 6.2 % | 5.06 → 4.13 → 3.66 | 3.6 → 3.8 → 3.8 |
  | PreviouslyOn 104 | 11.6/25.3/38.1 → 8.4/17.2/31.3 → 8.7/18.3/29.1 | 17.4 → 5.3 → 7.8 % | 6.35 → 4.58 → 4.22 | 4.1 → 4.6 → 4.2 |
  | MeetEllie / SorenCourtyard 102 / TheEndMansion (light) | p99 14.6 / 10.5 / 66.7 → 11.2 / 8.4 / 9.4 → 9.3 / 10.2 / 10.7 | ≤ 0.3 % (b0 TheEndMansion 6.5) | 3.0 / 2.9 / 5.8 → 2.5 / 2.3 / 4.7 → 2.4 / 2.3 / 4.6 | ≈ |

  b0 → branch: frames over 16.7 ms −3 to −26 points in the sim-bound scenes and the recaps (SorenCourtyard 104 unchanged in this run), the sim tick −11 to −47 %. Main → branch (the second batch): sim tick ≈ or lower everywhere but WildernessTile (load); frame percentages moved both ways by more than the second batch can explain (a second interleaved run, F2, had main at 11.1 % in TownFair and the branch at 3.5–3.9 %). The 58–67 ms p99s are single external stalls (a 60 ms gap with no Dart work in it: the machine).
- **Still over 16.7 ms at p99:**
  - TownFairHall(+Redux), the lab, the portal rooms, SorenCourtyard 104: the sim tick (5.3–7.2 ms p50, 8–10 ms p95) on a machine at load 5–21, where its IPC falls; SorenCourtyard 104 is the heaviest sim (7.2 ms p50) and the only sim-bound scene still over target at p95. Next structural item there: the Lua stack boxes every number (`List<Object?>`; EnginePostUpdate ~390 KB a frame), a VM change.
  - TownFair, WildernessTile, the Ellie scenes: the UI isolate's per-item work (look, binding, passes), not touched by perf4 beyond the binding's share-skip; the items left are 0.2–0.8 ms each, spread thin (event-driven placement in SceneBinding, LookFrame.refresh's per-agent version poll).
  - The recaps load almost all the time: paced GPU builds in 163 of 600 frames even in the Ep102 recap's quietest stretch, worker parses (agent values, clips, GLBs) in the same isolate group. Old space grows by 150–700 MB/s at loads, then marks with ~15 ms finalizes; scavenges ~5 ms at ~8/s (survivors ~3 MB). Slow frames in an Ep102 recap run: 48 of 115 GC, 28 late starts, 21 idle/GPU, 8 UI tick, 5 sim, 5 loads. And the isolate split costs allocation there: ~700 MB/s in isolate mode vs ~400 inline (TownFairHall 350 vs 290): the snapshot and replica of many scenes' agent states, ~5 MB a frame. Shrinking that (sending only what changed in value, or states of drawn scenes only) and a load format that doesn't churn the Dart heap are the structural items left.
- **Found, not mine:** TownFairHall's debug start restarts the crowd applause loop (WLA_HallCrowd_applause_4) every frame from t = 20.88 s (1577 sound events in 34 s), on main too.

## TownFairDestroyed and the graph's "unaccounted" (2026-10-17): done

The user, in run `20261017-103705` (debug entry TownFairDestroyed): "unaccounted takes 12 ms", the scene dips to 15 fps and averages ~30.

**What "unaccounted" was.** It was `min(loop.lag, gap − tick − paint)`. `loop.lag` is a timer's worst lateness in the frame, which is about the longest synchronous block, and that is usually one of our own sections (the look, the paint). So the figure mostly reported the frame's idle time, capped by our longest section, and not work outside our sections. In bad frames it showed the frame's slack (waiting for the display's refresh, for the GPU, or for the OS on a machine shared with agents' builds).

**What it is now.** `LoopMonitor` (player `debug/profiler.dart`) runs a 1 ms timer and sums its lateness less the UI isolate's own timed work since the last tick (`UiWork`):
- the tick's wall time less its wait for the sim;
- the paint's sections;
- the panel's build and graph paint.

Lateness under 0.5 ms a tick counts as jitter. What's left is the loop held outside our sections: a GC pause of the isolate group, Flutter's own build, layout and compositing, timers, port messages, or the OS not running the thread while work was due. `--profile` writes it as `loop.untimed`; the graph's unaccounted is that, capped at the gap. The rest of a gap past the bars is idle.

Other changes:
- `sim.wait` no longer counts a Flutter frame painted while the tick waits; it used to count the paint twice.
- New sections: `ui.apply` (the UI scenes' state, which was inside `particles`, ~0.7 ms), `worldText` (was untimed) and `panel.build`.

**Where the 12 ms came from (panel open, as the user had it).** The untimed time came in pairs of frames every ~250 ms: the panel's rebuild.
- Each rebuild filtered and sorted the slice's thousands of chore names (lowercasing, substring tests, compares), 7–10 ms per rebuild over two frames, even with the chore section closed.
- The list is now kept until its filter changes. Its untimed time per second went 60–72 → 29–30 ms; frames with more than 4 ms of it went 7.6 → 2.0 a second; p95 per frame 7–9 → 3.2–3.5 ms.
- What's left: the panel's layout and paint (Flutter's), the save lists' rescan every 2 s (synchronous directory listing, ~2–3 ms), and GC.

**The rest of the frame** (TownFairDestroyed, release, profile build CPU samples of the UI isolate over 25–35 s, panel open):
- look 28 %;
- paint 22 % plus the shadow maps 20 %;
- binding 11 %;
- the tick's apply and particles 7 %;
- the panel ~7 %.

The look was the outlier: 6.5–9 ms against TownFair's 4. The Wither's four spotlights (`light_spotlightWither*`, `light_char_witherstorm_colorsuck`) move every frame and sit in nearly every light group, so every object re-solves every frame (the F6 recorder: 0 of 28 visible objects reused while the Wither moves). That is the exe's work too. The overhead around it was ours, and it is cut, exactly:
- a light is re-read only when its property version moved;
- each light group's lights are gathered once a frame, not 56 set lookups per object;
- a light's final colour is kept until its inputs change (it allocated five vectors per call);
- an object whose `AgentLook` instance and the frame's fog, exposure and FX Color plane are unchanged skips building its 30-entry inputs list.

**GC** (profile build, `tools/profiler` GC stream, 25–35 s and 45–55 s):
- 43 young collections a second at 3.1 ms each, ~13 % of wall time, stopping both isolates.
- 32 MB of new space per collection with 5 MB surviving (15 %). Survival that high makes them slow: C1 measured 0.75 ms per scavenge.
- Old space 1.14 GB; concurrent marking 0.45–0.96 s per 10 s; old-generation pauses up to 14.5 ms.

Most pauses land inside our sections, because the UI is busy most of the frame; the untimed time outside the panel's rebuilds is ~0.1 ms a frame. The likely survivors are per-frame data kept across a collection: the sim's snapshot (changed agent states with their pose maps, copied by `SendPort.send`) and the look's per-object packed maps. Not changed here; next step: a heap snapshot or a JIT allocation trace (`PROFILE_TRACE`) of the survivors.

**Measured** (release, `--audio=mute`, unattended, base = sp4 a54ea27, the same session; the machine was shared with other agents' builds, so fps moves ±15 % between runs of one build):

| | Base | After |
|---|---|---|
| TownFairDestroyed route 5–66 s, panel open, 1414×1041: fps mean | 49.7 (other rounds 33.6, 47.1) | 55.0, 54.2 |
| gap p50 / p95 / max (ms) | 18.5 / 31.2 / 221 | 17.2 / 26.2 / 207; 17.5 / 27.5 / 233 |
| frames > 33 / > 50 ms | 108 / 19 | 68 / 6; 66 / 3 |
| unaccounted mean (old definition / new) | 2.0 (old) | 0.53, 0.56 (new) |
| look (ms, mean) | 6.5–9.0 | 4.8–5.5 |
| TownFair dump route 92–125 s: fps mean, gap p50 / p95; look | 51.3, 46.6; 18.4–18.8 / 30.5–34.1; 4.1–4.3 | 46.9, 49.4; 17.9–18.4 / 34.2–35.2; 3.3–3.4 |
| Treehouse D1 5–60 s: fps mean, gap p50 / p95; look | 84.2, 90.2; 10.1–10.6 / 16.8–17.5; 3.7–3.8 | 80.7, 94.6; 9.7–10.4 / 16.7–18.4; 3.2–3.3 |

The controls' fps is within the run-to-run noise; their look time dropped 0.5–1 ms.

**Equivalence:** captures are byte-identical to base:
- the treehouse D1 at 10.53 and 40 s, with events and `audio.wav`;
- the TownFairDestroyed route at 8, 20, 29.1, 30, 45 and 60 s, with events and audio.

Tests: mcsm_look passes. `look_frame_test` gives the lights a moving version where it swaps a group by hand, and has a new test for the light re-read.

**Left (why TownFairDestroyed isn't at 60):**
- The UI isolate's CPU is ~17 ms a frame: look 4.8, paint ~7, binding ~2, particles ~1, UI scenes ~0.7, and the panel ~1.3 when open.
- Plus the GC pauses above.
- Next steps:
  - the GC survivors;
  - C2-3 (the look's constants on the sim);
  - the patched engine (perf E: −1.7 ms of paint in TownFair).

## GC in TownFairDestroyed (2026-10-17): done

Follows the section above (its three look/panel commits from `fix-tfdperf` are under these). The young collections pause both isolates (one heap per isolate group), so the sim's and the UI's survivors cost both.

**How it was found:**
- `packages/mcsm_game/tool/sim_gc_bench.dart`: the sim on its own isolate sends each frame's snapshot to a GameView on the main isolate, headless, like `IsolateSim`. Run under `dart --verbose_gc` it gives allocation per frame, survivors and pauses for the sim and the replica, without the look and the paint (`--inline` for one isolate, `--stats` for the snapshot's contents).
- Allocation sites: `tools/profiler` with `PROFILE_TRACE` works on a JIT `dart --observe` run (route_bench), not on the player's profile (AOT) or debug builds (0 samples). (Later: traces do work on a stock-engine profile build; see Tools.) The sites now skip the pub cache: it lives under `data/`, so vector_math's constructors used to show as the site.
- In the player (profile build, GC stream): **IterateStoreBuffers was 55 % of each young pause** (old objects written with new ones), and 5.5 MB survived each collection. So the cost was per-frame objects that long-lived objects hold for a frame, not garbage.

**What survived, and the cuts** (all bit-identical):
- **The snapshot's poses.** The engine's pose map holds its `SkeletonData` (joints, rest values, ops, index maps); `SendPort` copied it and a 5-object `JointValue` per joint for every changed agent each frame (171 states, 4,236 joints in TownFairDestroyed), and the UI kept the copy a frame. The copy was also 13 % of the sim isolate's CPU (`_SendPort._sendInternal`). Now a `PackedPose` (mcsm_game `sim/packed_pose.dart`): one Float32List (the values are float32 already) and a skeleton id; the replica binds it to the joint names, sent once per skeleton, and reads it as the same map. Only across isolates (`FrameExtractor` without `shareLog`; `packPoses` overrides); one isolate and captures keep the engine's maps. `mirrorDiff` compares packed states bit for bit.
- **The binding's joints** (player `scene_binding.dart`): a new Matrix4, a JointValue copy and a matrix clone per changed joint each frame, held by nodes and two expandos. Now the node's own matrix is rewritten in place while the node still holds it, and one record per node keeps the last value and matrix.
- **The look's lighting constants**: every object re-solves while the Wither's lights move, and each made a 25-entry map of new Vector4s. Now packed once per object, then rewritten in place (`packLightingInto`).
- **flutter_scene P10**: `setVec4` (and vec2/vec3/mat4) kept a fresh copy per call in its record; now rewritten in place.
- **Mixer temporaries** (sim, allocation rather than survivors): the single-entry path makes one value, not two (`weighted1Twice`); `lerp` and `rotate` use scratch vectors with the same float32 rounding steps; one shared additive identity. Headless allocation 10.6 → 9.9 MB a frame.

**Old space** is ~1.11 GB in TownFairDestroyed (1.21 GB in TownFair, 0.86 GB in the treehouse) and does not grow inside a scene: it is the loaded slice. Promotion per young collection dropped from ~0.5–1 MB to ~0.05 MB. Old-generation pauses (the stop at the end of concurrent marking) stay a few per 10 s, max 4–7 ms before and after; the marking itself is concurrent.

**Measured** (base = sp4 d322115 + the three tfdperf commits; both builds the same session):

GC, profile build (stock engine), `tools/profiler` GC stream:

| Window | young/s | pause mean / p95 / max (ms) | ms/s | store buffers per pause | survivors | new space |
|---|---|---|---|---|---|---|
| TFD 25–35 s, base → after | 43.1 → 34.7 | 2.95 / 3.95 / 4.9 → 1.94 / 2.98 / 3.9 | 127 → 67 | 1.60 → 0.95 ms | 5.4 → 2.7 MB | 32 MB |
| TFD 45–55 s | 42.9 → 32.9 | 2.91 / 3.70 / 9.9 → 2.03 / 2.75 / 11.2 | 125 → 67 | 1.61 → 0.87 | 5.5 → 2.9 | 32 |
| TownFair 95–115 s | 26.8 → 38.5 | 2.92 / 5.40 / 9.0 → 1.64 / 2.86 / 3.7 | 78 → 63 | 1.18 → 0.60 | 3.9 → 2.4 | 32 |
| Treehouse 10–35 s | 26.3 → 37.1 | 1.56 / 2.20 / 4.2 → 0.92 / 1.19 / 3.3 | 41 → 34 | 0.85 → 1.17 | 2.2 → 1.0 | 32 → 16 |

More collections a second in TownFair and the treehouse: more frames a second (TownFair profile 46 → 58 fps), and in the treehouse the VM shrank new space to 16 MB with the lower survival. GC time per frame fell everywhere (TownFair 1.7 → 1.1 ms).

Frame gaps, release (patched engine), `--audio=mute`, unattended, two rounds (base, after):

| Stretch | fps mean | gap p50 / p95 / max (ms) | frames > 33 / > 50 ms |
|---|---|---|---|
| TFD route 5–66 s, panel open, 1414×1041 | 53.8, 46.0 → 60.2, 55.6 | 17.3 / 28.1 / 255, 18.7 / 39.9 / 290 → 15.8 / 25.0 / 204, 16.6 / 27.3 / 217 | 40 / 5, 264 / 64 → 14 / 4, 48 / 26 |
| TownFair dump route 92–125 s | 43.1, 48.4 → 61.6, 64.6 | 20.5 / 36.7 / 62, 17.9 / 34.3 / 89 → 14.9 / 24.2 / 242, 14.7 / 23.2 / 32 | 125 / 1, 79 / 5 → 17 / 5, 0 / 0 |
| Treehouse D1 5–60 s | 101.1, 90.6 → 90.1, 88.8 | 9.2 / 16.7 / 44, 10.2 / 16.8 / 75 → 9.8 / 16.7 / 154, 10.2 / 17.8 / 42 | 2 / 0, 3 / 1 → 16 / 3, 9 / 0 |

The machine was shared (round 1 ran beside a test suite), so fps moves ±10–15 % between rounds. The treehouse is within that noise; its round-1 max (154 ms) is a single hitch.

**Equivalence:**
- Captures byte-identical to base (release): treehouse D1 10.53/40 s with events and `audio.wav`; the TownFairDestroyed route at 8/20/29.1/30/45/60 s with events and audio; and with `--sim=isolate` (the packed path) at 20/45 s.
- `route_bench --fingerprint` identical before/after the mixer change: TownFairDestroyed route 0–40 s, treehouse seed 0–40 s, TownFair dump route 90–110 s.
- `route_bench --mirror=1` over the TownFairDestroyed route 0–30 s: no difference.
- Tests: mcsm_chore, mcsm_runtime, mcsm_look, mcsm_look_scene, mcsm_game `sim_mirror_data_test` (its replica-log case packs), the player's binding and sim tests.

**Left:**
- Survivors are now mostly the sim's own per-frame state: the engine's poses are new JointValues every frame (two per driven joint), held a frame by the states and the SklNode current values (headless: 1.7 of the player's ~2.7 MB). Storing poses flat inside the chore engine would cut them; it is a larger change to its hot path.
- The sim allocates ~10 MB a frame, mostly short-lived mixer and clip values; the UI side's allocation sites can't be traced in an AOT or Flutter debug build (above).
- The look's solve still keeps a new `_SolveKey` and `ObjectLighting` per re-solved object each frame.

## QTE starts and `GetFrameTime` (2026-10-18): preload gaps fixed; steady-state cost left

**Why it matters:** QuickTimeEvent.lua slows the scene toward 0.9 when a QTE prompt starts on a frame whose `GetFrameTime()` is over 34 ms, and never restores it for the rest of the scene (engine-api.md "QTE slow motion"). So a long frame at a QTE start makes the rest of that scene play about 5 % slow.

**The binding is faithful.** The exe's `GetFrameTime` (0x74eb00) pushes the frame tick's dt (0x5ab110): the wall gap since the last frame, 0 above 5 s, at most 0.1 s. Its one-frame override and fixed dt are never written, and S1 never calls the engine-wide `SetTimeScale`. Our `frameDt` is the same rule, so nothing to change there (engine-api.md "The frame dt").

**Probe:** `MCSM_TRACE_QTE=1` (`qteProbe`, through `GameSession.onFrameTime`) logs each `GetFrameTime` call made by PlayerSucks: game time, dt, caller, scenes. route_bench also logs each scene time-scale change; the player logs `qte:` lines. The prompt-start calls come `from=null:719`; `ExecuteAction:572` calls are button checks that never change the scale. The frame the test measures is the one *before* the prompt, usually the frame that started the QTE's timer exchange. Match the start's `t` against `--profile` frames.jsonl: the last frame with `t` below it has the `gap`, and the frame before that did the work.

**What made the frames long:**
- **Ep102:** the QTE timer chores loaded in place (8.8 / 7.7 ms in our real time, inside a 54 / 51 ms frame).
  - `timer_runJesseRun_1` sits after the end of a Conditional case: cs_arrival's case → Wait → Jump. The lookahead only walked forward from the leaf node.
  - `timer_shootBow_1` sits in `cs_killedGhastWithArrow`, which CombatGhastAI.lua runs by name. A Logic node in cs_startCombat names it in "Combat Enemy - Dialog On Death By Damage".
- **QTE UI chores** (`ui_action_promptShowKeyboard*`, `ui_action_arrowCurvedShow`) load on the prompt's first frame (up to 11 ms headless).
- **Steady state, not spikes.** In wildernessTile and magnusCourtyard, frames run 30–40 ms with `look.apply` at 12–20 ms (it is 1–2 ms in TownFair). In TownFairHall, the sim's chore phase has bursts of about 5 frames at 25–30 ms every ~0.5 s, at different game times run to run, plus a few 50–80 ms bursts.

**What changed** (real time only; captures and headless runs never preload):
- **The lookahead climbs out of child chains** (`Preloader.lookAhead`). It also walks the `next` of each node that owns the leaf's chain (`parentOf`, now exported from mcsm_flow).
- **Logic nodes that name a dialog node** (a String value equal to a node name of the same dialog): the lookahead walks to that node, and when the Logic node runs (`DlgManager.onLogicRan` → `Preloader.logicRan`) its first 8 nodes are preloaded as a DlgPreload would. This covers "Combat … Dialog", "QTE - On … Play Dialog" and "Script - Dialog Node".
- **An added UI scene prefetches its own chores** (`Preloader.uiScene`: the slice's `<stem>_*.chore`, at most 64; `SliceIndex.choresWithPrefix`). ui_action is 31 chores, 608 KB.
- **Diagnostics:** the look reports `count.look.rebuilt` (objects whose material inputs changed) and `count.look.frameChanged` (the frame-wide fog, exposure or FX plane changed) to `--profile`.

**Measured.**

Headless `preload_check`, misses within 0.15 s before a QTE start:
- Ep102 (144809): 2 timer chores (8.7 + 12.0 ms) → none.
- Ep101 (185315 to 2300 s): ui_action chores at 244.97, 1446.19 and 1468.28 s (up to 10.9 ms) → none. Left: the `ui_action_arrowCurved` skeleton, 0.3–1 ms.
- Unused prefetches are about the same: Ep102 peak 50.0 → 52.8 MB.

Real time (release, `--audio=mute`, unattended, exact replays). The machine was shared: load average 8–27, other agents' players at 100 % CPU, and the user playing during the "before" Ep102 run. Columns are ms at each prompt start: the user's own run → ours before → ours after.

| Ep102 144809 | User | Before | After |
|---|---|---|---|
| NetherTransition 119.21 | 18 | 54.5 | 12.0 |
| NetherTransition 119.97 | 16 | 10.6 | 13.3 |
| NetherTransition 149.46 | 24 | 15.5 | 12.4 |
| NetherTransition 161.29 | 19 | 51.2 | 38.9 (no load left: the chore start and the ui_combat close) |
| magnusCourtyard 262.41 | 19 | 57.5 | 33.4 |
| magnusCourtyard 265.42 | 24 | 32.7 | 34.0 |
| magnusCourtyard 271.07 | 31 | 34.4 | 37.5 |

- In the before run, magnusCourtyard's median gap was 64 ms while the user played alongside; in the after run it was 35 ms.
- `count.look.frameChanged` is set on **every** magnusCourtyard frame (264 objects rebuilt each frame, `look.apply` 17 ms). One of the frame-wide inputs (fog, exposure or FX plane) changes every frame there. Which one, and whether it really changes (or is NaN or a new object each frame), is the next lead for the look.

| Ep101 185315 | User | Before | After |
|---|---|---|---|
| TownFair 244.97 / 245.87 / 249.36 | 29 / 30 / 26 | 23 / 32 / 18 | (unchanged path) |
| TownFairHall 1126.55 | 43 | 79 | 63 |
| TownFairHall 1131.24 | 38 | 65 | 42 |
| TownFairHall 1173.82 | 33 | 22 | 25 |
| TownFairDestroyed 1367.76 | 47 | 33 | 33 |
| TownFairDestroyed 1446.19 | 33 | 27 | 48 |
| wildernessTile 1468.28 – 1687.50 (14 starts) | 28–58, 10 over 34 | 27–61, 10 over 34 | 27–58, 7 over 34 |

- Not in the windows: TownFairHallBackstage (771–989 s: 13–18 ms in the user's run), NetherArrival, the train, the temple (13–28 ms).
- **Scene time scale after each QTE scene**, from the replays of the user's runs:
  - 185315: TownFairHall closed at 0.9512 and wildernessTile at 0.9492. Every other scene stayed at 1, including TownFairDestroyed: its slow start at 1367.76 happened with no scale change, since the scene was already eased or the agent has timed buttons.
  - 144809: every scene stayed at 1.
- In our real time, the first slow start of a scene would ease it the same way. After the fix those are: TownFairHall, TownFairDestroyed and wildernessTile (Ep101), and NetherTransition and magnusCourtyard (Ep102), all from steady-state cost.

**Left (not loads):**
- **wildernessTile and magnusCourtyard `look.apply`:**
  - per-object work over every draw each frame, about 15 ms with only ~77 rebuilt in the Wilderness;
  - magnusCourtyard's frame-wide input changes every frame.
- **TownFairHall's chore-phase bursts.** They look like GC or contention: they don't repeat at the same game times.
- **The cost of a dialog's chore-start frame:** a new exchange, the agents' idle chores, a UI scene closing; 18 ms of sim at NetherTransition 161.29.

Until these are under ~30 ms on this Mac, QTE starts in those scenes will still trip the 34 ms test on some runs.

## Look inputs, triggers and the recap (2026-10-18): done

Follows "QTE starts" (its "Left" list). Branch `fix-lookperf`.

**magnusCourtyard: the FX Color plane.** `MCSM_TRACE_LOOK=1` (route_bench) shows the frame-wide input that changes is the plane's opacity: the camera's FX Color is keyed by a chore and pulses on every frame (4,834 of 4,836 frames). Elsewhere only the recap's `adv_templeHubInterior101` copy fades it (199 frames); fog and exposure never move per frame in either run, the camera only at cuts. It is a real change, not NaN or a fresh object. In the exe the plane is one scene constant (BufferScene `sColorPlaneColor`); the port made it one of the frame-wide inputs, so all 257 objects rebuilt every frame. Now a plane change only rewrites `color_plane` where it differs.

**wildernessTile: UV keys.** ~77 objects rebuilt every frame: the burning trees and fire blocks key `fx_mcFireLarge - Move V` and `fx_mcFireLargeBottom - Move V` (the fire flipbooks; found with `MCSM_TRACE_PROPS=wilderness`, names from the CRCs). Those keys only feed `uv_xform`, now written alone. Objects without LightEnv no longer decompose their node's transform each frame (the solve reads that point only with probes and LightEnv on).

**The recap: triggers.** In the Ep102 recap the sim's trigger step took 80–90 ms in the slow frames (17 ms headless): the recap loads whole Ep101 scenes, and every trigger with no target name tests every Selectable of its scene each frame (72 % of agents are Selectables). The port re-hashed the key names, walked each agent's property chain twice per pair and built both oriented boxes for every pair. Now the symbols are hashed once, an agent's box is kept while its chain's deep version holds, its placement is kept for the step (recomputed after any trigger callback runs Lua), and the exe's sphere reject (0x9b9330) skips pairs whose spheres are apart by more than a rounding margin. Headless recap 20–33 s: 17.4 → 1.5 ms. `route_bench --fingerprint` is identical over run 185315 to 1700 s, run 144809 and run 153222. The empty `adv_previouslyOnMC102` base scene costs under 1 ms (`paint.overlay` 0.65 ms), so it is left as is.

**TownFairHall's chore bursts: not our work.** Headless, the same frames run a steady 6–7 ms `g.chores` (JIT) with no bursts. In unattended player runs the bursts (4 Hz, ~50 % of frames) slow every section of both isolates at once (chores 2.5–3×, look and binding 1.3–1.5×, `loop.untimed` 4×) and grow with the machine's load (chores p50 13.8 ms at load ~11, 21 ms at ~14). The user's own run (185315) shows steady ~28 ms frames there with an occasional 45–60 ms one, not the 4 Hz pattern. So it is CPU contention (other agents' jobs; an unattended window may also get lower scheduling priority), not a code path. Not changed.

**Measured** (release, patched engine, `--audio=mute`, unattended, exact replays, the same session; load average 9–14 throughout, the VS Code ripgrep gone after the first round). fps, gap p50 / p95 (ms), frames over 34 ms, `look` and `look.apply` p50 (ms), objects rebuilt a frame (base → after look fix → all fixes):

| Window | fps | gap p50 / p95 | > 34 ms | look / apply | rebuilt |
|---|---|---|---|---|---|
| magnusCourtyard 252–275 s (run 144809) | 18.6 → 18.7 → 28.3 | 41 / 105 → 41 / 125 → 28 / 66 | 83 % → 60 % → 39 % | 20.8 / 18.7 → 5.6 / 2.6 → 4.4 / 2.2 | 257 → 1 |
| wildernessTile 1604–1640 s (run 185315) | 22.6 → 40.4 → 18.9* | 40 / 71 → 22 / 38 → 34 / 154* | 72 % → 8 % → 49 %* | 20.5 / 16.4 → 8.0 / 4.3 → 11.0 / 6.5* | 77 → 1 |
| TownFairHall 1122–1180 s (185315) | 30.0 → 25.2 → 34.0 | 28 / 64 → 35 / 84 → 24 / 50 | 37 % → 51 % → 32 % | 5.0 / 1.9 → 6.2 / 2.5 → 4.6 / 1.8 | 2.6 → 1 |
| Ep102 recap 5–75 s (run 153222) | 24.4 → 38.2 → 58.3 | 26 / 131 → 18 / 64 → 14 / 32 | 35 % → 18 % → 4 % | 2.6 / 0.8 → 2.4 / 0.8 → 1.9 / 0.6 | 30 → 1.4 |

On the merged branch (sp4 45745c5 merged in), at a quieter load of 5–8: wildernessTile 42.9 fps, gap p50 / p95 22.0 / 33.7 ms, 5 % over 34 ms, look 7.8 ms; magnusCourtyard 40.3 fps, 21.0 / 33.2 ms, 3 % over 34 ms, look 3.7 ms.

\* that round ran at load 17 (its `sim.tick` p50 21 ms against 10 in the round before); the look's sections there are noise, the rebuilt count is not. The sim's `sim.tick` p50 is 10–30 ms in these runs and dominates what is left: it moves with the machine's load far more than with our changes.

QTE prompt starts in magnusCourtyard (the frame before each): 262.41 / 265.42 / 271.07 s: 32.5 / 47.7 / 55.6 ms → 29.1 / 22.2 / 17.2 ms.

**Equivalence:** captures byte-identical to base (sp4 dbe0a8b) — the treehouse D1 at 10.53/40 s with events and `audio.wav`, magnusCourtyard at 258/262.3 s, the recap at 24/31 s, wildernessTile at 1607/1611.5 s; fingerprints as above; mcsm_game trigger and Selectable tests pass.

**Left:** the sim's frame under load (chore phase, render step); the look's outline hulls rebuild their constants map every frame.

## magnusCourtyard at the user's 15 fps (2026-10-18): mostly machine load; the chore apply's sort

Branch `fix-magnus`. The user's Ep102 run 20261018-205331 dropped from 36 fps (260–280 s) to 15 fps (300–333 s, free walk) while the landing gate and two agents ran (load average ~18).
- **Our replay of the same frames** (exact route, real time, the user's 1800×1040 window with the F1 panel open, `--audio=mute`, load average 5–11): 300–333 s runs 40–46 fps (gap p50 20–21 ms), 250–270 s 38–42 fps. So most of the user's drop was the machine, not the game.
- **What bounds a frame there now:** the UI isolate (`tick.total` ~13 ms: binding 2.2, look 3.7, ui.apply 1.7, particles 2.2, the rest the snapshot's apply; then the paint ~8 ms: sceneRender 3.3, shadows 1.8). The sim isolate's tick (~11 ms) overlaps it.
- **Fixed: the chore apply's sort.** `Runtime.applyChoreProperties` sorted the ~800 agent states by creation rank every frame (records and a closure: 2.4 ms headless, 3–4 ms in the player's sim isolate). It now keeps last frame's permutation while the agents and their ranks are the same: `g.apply` 3.4 → 0.5 ms in the player, `sim.tick` 15 → 11 ms. `route_bench --fingerprint` identical (Ep102 run 20261018-205331 0–342 s, Ep101 run 20261015-185315 0–1700 s).
- **Left: the world's attachment scan.** `AgentWorld.update` reads `Scene: Location Info` of every agent with a property view each frame. The player has ~5,500 (every agent of every hosted and preloaded scene gets a view through the extraction) against ~1,900 headless, so `g.render` is ~4 ms in the player against 0.5 ms headless. Most of it is name resolution (`SliceIndex.agent`: the live resolver, `_isThreeD`) and prop-chain walks for agents that have no Location Info (80 %). A memo on the set's deep version was slower (the walk is the cost). An exact fix needs change tracking for that key (the exe handles it with a key callback, 0x4ebfa0). `route_bench --preload --all-props` reproduces the player's agent count headless.

## Tools

- `--profile=<dir>`: writes `stalls.jsonl` (first-use pipeline compiles, P5), `frames.jsonl` (each section, `load.*`, the raw `gap`, `loop.lag` (the longest the loop was held, our sections included) and `loop.untimed` (held outside our timed work, `LoopMonitor`) per frame; the paint's `shadows.*`, `r.<pass>` and `draws.*` counts), `timings.jsonl` and `summary.txt`. `--panel=on` profiles with the F1 panel open; `--window=WxH` (points) sizes an unattended window.
- `packages/mcsm_game/tool/bench.dart`: headless game phases.
- `packages/mcsm_game/tool/sim_gc_bench.dart <route.jsonl> [--from= --until= --inline --stats]`: the sim on its own isolate sending snapshots to a GameView, headless; run under `dart --verbose_gc` for allocation, survivors and pauses without the UI.
- `packages/mcsm_game/tool/preload_check.dart <route.jsonl> [--from= --until= --min=<ms> --keep --budget-mb=<n>]`: preload coverage along a route (each load no preload signal reached a frame ahead), the prefetched-but-unused peak and what the lookahead freed. Build it AOT (`dart build cli`).
- route_bench `MCSM_TRACE_LOOK=1` (each 3D scene's frame-wide look inputs whenever one changes, a per-scene count at the end; `MCSM_TRACE_LOOK_QUIET=1` only the counts), `MCSM_TRACE_PROPS=<scene substring>` (frames each agent's chore-driven property changed, by key), `MCSM_BENCH_PERFRAME=1` (each frame's phases).
- `MCSM_TRACE_QTE=1` (route_bench, preload_check, the player): each QTE prompt start's `GetFrameTime` and, in route_bench, every scene time-scale change ("QTE starts" above).
- `packages/mcsm_game/tool/route_bench.dart <route.jsonl> [--from= --until= --fingerprint=<file>]`: replays a run's or dump's route headless and times the phases (`group.chores` = controllers + chores + apply, as the F1 graph groups them). `--fingerprint` writes the per-frame chore-output hash, the event log and agent placement: `cmp` two builds' files to prove an optimisation changes nothing. Build it AOT with `dart build cli -t tool/route_bench.dart` (the native Lua compiler is a code asset); `BENCH_FRAMES=<file>` lets `tools/profiler` window a `dart --observe` run on game time.
- **Unattended runs** (`tool/run.sh`, which adds `--background=on`) need nothing from the user:
  - no focus, no Dock icon, no pointer warps;
  - a 1 %-alpha click-through floating window;
  - App Nap is off;
  - a watchdog forces frames when the OS stops sending them.
- `mcsm_player --sim=inline|isolate`: where the game runs (real time `isolate`, capture `inline`); `--profile` adds `sim.tick`, `sim.extract`, `sim.wait`.
- `route_bench --mirror=<n>`: feeds each frame's snapshot into a GameView and checks it against the game every n frames.
- `mcsm_player --gpu-bench`: Flutter GPU's CPU cost per draw, per bind and per pipeline switch (synthetic, offscreen), then exit.
- `PROFILE_RAW=<dir>` (`tools/profiler`, used by `tool/profile.sh`): every CPU sample's stack, for call-tree breakdowns.
- **The VM's allocation profile is the heap, not allocation** (2026-10-21): on Dart 3.13, `getAllocationProfile`'s `accumulatedSize`/`instancesAccumulated` equal `bytesCurrent`/`instancesCurrent`, and `reset: true` does not clear them. A window's "MB" from it (`tools/profiler` `alloc`, its `mbPerSecond`) is what the heap holds, whatever the window's length. That is how EllieWitherstorm's "442 MB of Uint8List per 600 frames" came about: it is 442 MB held (419 MB of it scene payloads, below). Allocation rates come from GC stats (`--verbose_gc` headless, the timeline's GC events) or allocation traces.
- `tools/profiler/bin/heap_report.dart` (attach to a profile build): `heap <ws> <frames.jsonl> <t> [--classes= --min= --max= --depth= --top=]` takes a heap snapshot at game time t and sums the chosen classes' objects by the path that retains them; `live <ws> <frames.jsonl> <class,…> <t>…` prints the classes' heap bytes (and the profile's "accumulated", equal) over game time.
- **Allocation traces work on a profile build** of the stock engine (`MCSM_LOCAL_ENGINE=off`: the patched engine is release-only, so a `--profile` build with it has no VM service). `setTraceClassAllocation` records every allocation of the class, large typed data included (the 256 KB transient blocks show), per isolate: query the sim isolate (`mcsm sim`) as well as `main`; `tools/profiler` traces `main` only. `--no-inline-alloc` and `--profile_vm` are refused as engine `dart-flags` (debug builds too) and can't be set at run time.
- **What the player holds** (EllieWitherstorm, Ep102, 24 s): 442 MB of live Uint8List in 15,700 objects. 419 MB in 1,415 of them are scene payloads: `Isolate._origins` (Expando) → `ResourceOrigin.document` → `SceneDocument.payloads` → `PayloadSpec.bytes`, the CPU copy of every loaded scene's payloads, kept after the GPU upload. With `--ui-preload` the 72 UI scenes' documents add about half; `--ui-preload=off` and `--ui=overlay` halve it. Also 16.8 MB of transient staging (64 × 256 KB pooled blocks), 3.5 MB of material parameter blocks, 2.8 MB of probes. Per frame, nothing large is allocated: the traced allocations are small (world text `latin1.encode`, the profiler's and the run trace's lines, `Paint`, the shadow passes' uniform packing; on the sim, the route line and the overlay's text).
- **Native stacks:** `sample <pid> 10 -file out.txt` on the release player. The engine's symbols come from `data/flutter/bin/cache/artifacts/engine/darwin-x64-release/FlutterMacOS.xcframework/.../dSYMs` (it matches the bundled framework's UUID).
- **Profile in short windows** with `--start-at=t:<s> --until=<s>` (fast-forward runs at about 8× real time), not the full 430 s run. The user asked not to have to babysit long runs.

## UI, GPU and memory pass (perf agent, 2026-10-20/21; sim side was perfsim's)

Every change kept captures byte-identical. The capture sets: D1, the recap, TownFair, WildernessTile, EllieWitherstorm and MagnusCourtyard.

**GPU**
- The occlusion pass skips a caster whose taps all fall in the tile gutter.
- The depth prepass and the occlusion pass are one merged pass (flutter_scene P15).
- Display passthrough (P16; the intended pixel change was 1.33 %).
- Hidden outline hulls and the lazy atlas pass draw nothing.
- At load ~8, EllieWitherstorm's GPU work is ~10 ms a frame. The big scenes are bound by the UI thread, not the GPU.
- Per-pass GPU durations inflate when the GPU has slack (DVFS). Check how busy the GPU is before trusting a pass's ms.
- Tool: `MCSM_GPU_PASS_LOG` plus `tools/profiler/gpu_trace.sh` and `gpu_passes.py`.

**Scene switches**
- Warm-ups are skipped or partial; a preloaded host does its look's first update ahead (`preApply`, 0.8 ms per frame).
- Lighting is re-solved per light group.
- A look is kept when the values it read haven't changed. The host's valueOf records each read; flipbook UV keys alone drop only the UVs.
- Recap switch frames: looks re-read went from 200–340 to 3–4, and look time from 49–102 ms to 18–35 ms.
- MagnusCourtyard: re-reads per frame 29 → 5. WildernessTile: 46 → 1, look 5.3 → 3.6 ms.

**Steady UI**
- Particles are filled in place, each emitter samples its curve once, and an emitter outside the view isn't filled.
- AgentBounds re-collects only the bodies whose own items changed. EllieWitherstorm's moving signposts rebuild their world-text meshes every frame, and the full re-collect was 9 % of UI time.
- The world-text rebuild key is compared as bits.
- Packed poses go through one scratch JointValue.

**Memory**
- A loaded scene drops its payloads' CPU bytes once everything is realized. The 72 preloaded UI scenes kept ~420 MB alive this way.
- Recap run to 75 s: footprint peak 5.7 → 4.4 GB, at the end 5.2 → 3.4 GB.
- The render targets are ~430 MB at 3600×2014. RGBA32F occlusion and linear depth need the engine patch (per-attachment formats).

**Linux**
- The runner gives the Dart UI isolate its own thread. Before, GTK's main thread ran Dart's frame work after GTK's own work: ~73 % busy, frames at 33–42 ms. Now frames are 16.7 or 33.3 ms.
- Real-GPU A/B runs on the workstation are described in [[status-players-linux-windows]].

**Measurement**
- Allocation profile (Dart 3.13.5): getAllocationProfile's accumulated equals current, and reset does nothing. Its numbers are heap contents, not allocation rates.
- Allocation traces (`PROFILE_TRACE`, every isolate) are real, but they miss large typed data, and the sample ring keeps only about the last 2 s.

**Engine-side list for the mcsm6 release** (approved; done after this pass):
1. **Per-attachment colour formats in Flutter GPU pipelines.** `lib/gpu/render_pass.cc` GetOrCreatePipeline takes attachment 0's format for every target.
   - Today the merged occlusion and linear-depth targets are both RGBA32F.
   - With the patch, the exe's RGBA8 occlusion buffer and an R32F linear depth save ~280 MB of render targets and occlusion/filter bandwidth.
2. **Release builds accept `--new_gen_semi_max_size`.** Today `switches.cc` allows only `--(no-)enable-isolate-groups` under FLUTTER_RELEASE.
   - Scavenges stop the whole isolate group: EllieWitherstorm runs 22 a second of a 16 MB new space, about 1 ms each.
3. **Optional tooling:** `--no-inline-alloc` and `--profile_vm` in profile builds, for complete allocation and native-stack profiles.
4. **The glow mask drawn by the scene pass as a second target** (needs item 1). The glow mask is ~6 % of the UI thread in WildernessTile: ~350 draws that re-encode every opaque item only to write its glow value (0 for most) over its own depth. The exe writes glow in its G-buffer pass. Expected: one encode pass fewer, ~1–1.5 ms UI and 0.5–2 ms GPU.
5. **Retained/indirect command encoding for static items** (Metal indirect command buffers or render bundles through Flutter GPU).
   - Draw encode is ~42 % of the UI thread in the big scenes, at ~5 µs per draw. Dart is ~65 % of the thread; the native draw is ~9 %.
   - Every item has its own material instance, so instancing can't merge draws.
   - ~60 % of items are static (WildernessTile: 404 items, 155 skinned).
   - Expected: 2–3 ms UI.

**Release profiling:** build with `--split-debug-info=<dir>`, run `sample <pid>`, and map each `kDartSnapshotText + offset` to `0x4000 + offset` in `xcrun llvm-nm -n <dir>/app.darwin-arm64.symbols`. The perf agent's scratch scripts samp2/3/4.py (self/callers/callees) do this.

## Diagnosing a long frame gap

| Signal | Cause |
|---|---|
| `loop.lag` ≈ the gap | the isolate was busy: look at the frame's sections |
| no lag and no Flutter frame | the OS or engine stopped frames (window visibility) |
| `load.*` | a lazy load |
| F1 graph: sim wait high, game phases high, no load | the sim's own frame (or a CPU-loaded machine) |
| F1 graph: unaccounted (`loop.untimed`) | the UI isolate held outside our timed work: GC pauses, Flutter's build/layout (the panel), timers, the OS; pairs every 250 ms with the panel open are its rebuilds |
| gap well above the bars, no unaccounted | idle: the display's refresh, the GPU, or the OS (a busy machine) |

**Why:** the user's goal is a responsive UI and ≥ 60 fps; the play-tests were at about 25 fps with lags.

**How to apply:** measure before and after with `--profile` in short windows. Keep captures byte-identical. Phase B (`mcsm_jobs`, async assets, preloading) is next.

Related: [[status-debug-tools]], [[status-sp4f]].

## Frames in flight on macOS (2026-11-01, tri1)

- **The bug:** Impeller composites each Flutter frame into the window. It keeps that frame's vertices and uniforms in a ring of four arenas (HostBuffer, `kHostBufferArenaSize`) and reuses one without waiting for the GPU. On macOS nothing holds the raster thread back: the embedder's present only waits until its command buffer is scheduled. When our UI-thread GPU work fell behind, flutter_scene's pacing kept producing a frame per refresh that re-presented the last image. Composites piled up more than four deep behind the scene, and a queued composite drew with a later frame's arena: glyph quads over wrong vertices (white streaked triangles), text in wrong colours (the F1 panel violet), solid white blocks.
- **The fix:** `apps/mcsm_player/lib/src/app/metal_frames.dart`. At the start of each frame a marker command buffer goes on the engine's own Metal queue (`FlutterViewController.engine.renderer.commandQueue`, through FFI), and the frame waits for the marker from two frames before. Flutter's two-deep layer-tree pipeline makes that marker complete only after composite k − 4, whose arena frame k reuses. No engine change: it works on the stock engine and every mcsm release.
- **Checked:** back-to-back runs of the Ep106 route (t 3060–3084, F1 panel open, the user's own GPU load, similar pacing in both, 591 and 536 paced frames). Before: 23 of 1,448 window frames corrupt. After: 0 of 1,516. Images: `data/evidence/tri1/evidence/`.
- **Cost:** none while the GPU keeps up. Under load the game steps at the rate the GPU draws, as the exe's loop does, instead of re-presenting at 120 Hz. The number of new images per second was about the same (~50 fps in both runs).
- **Engine fix for a future release (optional):** bound frames in flight in `FlutterSurfaceManager presentSurfaces` (wait for completion of the present three frames back instead of `waitUntilScheduled`). The Dart limiter makes it unneeded for the player.
