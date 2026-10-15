# Performance D: per-draw cost (TownFair) Implementation Plan

> Executed 2026-10-15 in one session (stages below); results in `docs/memory/status-perf.md`.

**Goal:** TownFair ("town square") at a steady 60 fps in real time. After 984581b it ran at ~34 fps: frame gap 29.6 ms p50, about 2,300 draws a frame. This plan cuts what one draw costs on the UI isolate. The game tick moving off that isolate is plan C2 (`2026-10-15-perf-c2-sim-isolate.md`).

**Architecture:** no new subsystem.
- flutter_scene 0.24.3 is vendored into `third_party/flutter_scene` (P0), with four patches (`PATCHES.md`): run-stable draw order (P1), `bindSampler` (P2), a shadow pass's own surface binder and vertex choice (P3), and joints computed and uploaded on demand (P4).
- `packages/mcsm_look_scene` binds lean depth surfaces in TtShadows, takes the occlusion pass's own samplers off the TtMesh materials, draws the depth and glow passes through the engine vertex shaders, and drops per-draw and per-frame allocations.

**Spec:** `docs/superpowers/specs/2026-10-13-performance-design.md`, R6 amended by R7 (phase D).

## Global Constraints

- **Exact equivalence for every stage:**
  - `route_bench --fingerprint` is byte-identical on the TownFair dump route (60 s on), the treehouse seed (0–60 s) and run 20261015-013210 (60–1028.6 s);
  - captures are byte-identical: frames, events and audio;
  - the suites pass.
- **Captures are compared against a deterministic baseline.** HEAD's captures vary run to run (equal-depth draw order follows `identityHashCode`). Stage 2 makes the order run-stable first (P1); every later stage is then compared byte for byte with the P1 build. P1 itself is checked against HEAD's variant set.
- **Builds** run only in the agent's mirror (`data/work/mcsm-perf3`), never in `data/work/mcsm-head` or `head-src`.
- **Measurement:** the release player, unattended (`--background=on`), `--audio=off`, `--profile`, in short windows.

## Profile evidence (HEAD 984581b, TownFair dump route 85–125 s)

| Source | Finding |
|---|---|
| `--profile` | Frame 29.9 ms p50: tick 9.4 + `paint.shadows` 8.4 + `paint.sceneRender` 7.9 + `paint.sceneUpdate` 1.0 + overlay 0.4 + ~2.7 other. Draws per frame: ScenePass 753, TtGlow 702, occlusion 679, maps 199. |
| `sample` of the release app (native stacks symbolized by the engine's dSYM), main thread | Flutter GPU native calls are ~34 % of the thread. `RenderPass::Draw` 19 %, of which: pipeline descriptor copy, hash and lookup (with two string-keyed shader-function lookups) 32 %; re-sending every bound resource with a fresh `ShaderMetadata` copy 22 %; their new/delete 13 %; vertex buffers 11 %; the Metal encode itself 8 %. `BindTexture` 4.6 % and `BindUniformDevice` 4.3 % each convert the uniform name from a Dart string and look it up per call. |
| `tools/profiler` (profile build, `PROFILE_RAW`), under the paint | 41 % native leaf, 24 % Dart. The occlusion pass cost 7.7 µs a draw against the glow mask's 3.9: per draw it bound the material's 40-member block, all 7 samplers and a `ViewInfo` block (with `UniformSlot.sizeInBytes` and `getMemberOffsetInBytes` native calls). `Skin.getJointsTexture` and the joint uploads cost 4.8 % of samples, for every skin including the ~600 items culled off screen. |
| `mcsm_player --gpu-bench` (new), synthetic | A bare draw costs 0.87 µs; each binding re-sent at a draw +0.05 µs; a texture bind call 0.15 µs; a uniform bind 0.27 µs; `clearBindings` 0.18 µs; a pipeline switch 0.2 µs. |
| Instrumented runs | The glow mask can't be culled to the glowing items: 49 glow, 22 crossing the near plane. Non-receivers in the occlusion pass are few (28 of ~350). No two drawn static opaque items share transform, textures and constants, so nothing can be merged exactly. There is no depth prepass. |

**Consequence:** the per-draw native floor is fixed by the engine. What can be cut from our side is bindings per draw (and their Dart work), work for skins no pass draws, and allocations.

## Stages (each a reviewable unit)

### Stage 1: profiling tools
- `tools/profiler/bin/profile.dart`: `PROFILE_RAW=<dir>` writes every CPU sample's stack (call-tree breakdowns).
- `apps/mcsm_player/lib/src/app/debug/gpu_bench.dart` + `main.dart`: `--gpu-bench` prints the per-draw cost table and exits.

### Stage 2: vendored flutter_scene (P0) and run-stable draw order (P1)
- **P0:** `third_party/flutter_scene/**` (pristine 0.24.3 apart from `resolution: workspace`). `PATCHES.md`. The four pubspecs depend on it by path; `apps/*/tool/sync.sh` mirror it.
- **P1:** `draw_order_keys.dart`, `render_scene.dart`, `scene_encoder.dart`.
- **Check:** 3 runs each of TownFair (5 frames) and the treehouse (2 frames, events, audio) are byte-identical, and every frame is one of HEAD's variants.

### Stage 3: lean depth surfaces (P2, P3 binder)
- `tt_shadow_caster.frag` and `tt_shadow_occlusion.frag` take a 6-member `TtDepthParams` block (gathered per draw from the material's block by `TtShadows.depthParams` offsets) and only the samplers they read. They have no keep-alive.
- TtShadows binds them through `ShadowEncoder.surfaceBinder`:
  - the diffuse map via `bindSampler`;
  - for a receiver: the atlas, this frame's info and sRandomLookup;
  - for other materials: the placeholders their former default_white / default_black samplers bound. Non-receivers compute depth 0 from the black info; that HEAD behaviour is kept.
- `tt_mesh.fmat` and the outline fmats drop `tt_shadow_atlas`, `tt_shadow_info` and `random_lookup`. The colour pass binds 4 textures, not 7, and `_push` no longer re-binds the info texture on every receiver each frame.

### Stage 4: joints on demand (P4)
- **Files:** `skin.dart`, `render_scene.dart`, `mesh_component.dart`, `scene.dart`, `scene_encoder.dart`, `velocity_pass.dart`; TtShadows no longer flushes every pending skin.
- **Tests:**
  - `integration_test/fscene_patches_test.dart` (new);
  - `look_shadow_pass_test.dart` now asserts the drawn skin was uploaded before the pass, not that the pending set emptied.

### Stage 5: engine vertex shaders in the depth and glow passes (P3 vertex choice)
- The caster maps and the occlusion pass (`engineVertexFor`), and the glow mask (`renderGlowMask(engineVertex: isTtMeshMaterial)`), draw TtMesh items through the geometry's engine vertex shader.
- TtMesh's `Vertex()` only writes `v_tt_light`, which these passes don't read, and the engine body computes the same position. The vertex stage loses the 40-member MaterialParams block and VertexKeepAlive per draw.
- `materials.dart`: `isTtMeshMaterial`.

### Stage 6: allocations and small cuts
- `glow_mask.dart`: one scratch block per draw; bindings cleared only on a pipeline change, as the shadow encoder does.
- `shadows.dart`: a scratch corner in `_outOfView`.
- `agent_bounds.dart`: the corners' bone matrices and spheres in per-body scratch (the same products in the same order).
- `look_binding.dart`: `_bound` reuses per-object scratch (the same float32 steps).
- `mcsm_runtime/world.dart`: the scene's Location Info is read once per slice entry.

## Equivalence (all stages)

- **Fingerprints:** `route_bench --fingerprint`, HEAD vs final, is identical over the TownFair dump route (2,558 lines), the treehouse seed (4,107) and run 013210 60–1028.6 s (28,479).
- **Captures, P1 build vs every later stage:** byte-identical.
  - TownFair route: 90, 100, 107.9, 115 and 122 s, plus 86–124 s every 4 s;
  - treehouse: 3, 10.53, 20, 30, 40, 50 and 60 s, with events and audio;
  - run 013210 at 60, 160, 300, 880, 885, 890 and 1027 s.

## Not done here (why)

- **Glow-mask culling to the glowing items:** the glowing items cover the screen in TownFair.
- **Merging static draws:** no exact merge candidates.
- **A patched Flutter GPU:** the per-draw pipeline lookup and the metadata copies are the remaining native floor. It would need an engine build.
- **The sim isolate:** plan C2.
