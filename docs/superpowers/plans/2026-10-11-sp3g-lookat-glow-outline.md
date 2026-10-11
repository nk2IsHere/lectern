# SP3g: Look-at, Glow, Outline (and the shadow fix) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the three S1 effects still missing from D1 — procedural head/eye look-at, the glow post chain and the toon outline — exactly as GameApp.exe draws them, plus the shadow first-depth fix.

**Architecture:**
- **Look-at:**
  - The exe's Procedural_LookAt is an additive animation layer whose two axis chores are timed by an angle solver.
  - It needs world positions of heads and targets from the previous frame. So the Mover anchor moves from the Flutter binding into a pure-Dart world model in `mcsm_runtime`, and the solver, the targets and the engine evaluation are all pure Dart and data-testable.
- **Glow:** a flutter_scene `CustomRenderPass` at `afterToneMapping` that runs the exe's mask → RGBM → three blur levels → additive composite.
- **Outline:** a converter-emitted hull primitive, with `_TOON_NORMAL` as its normal, drawn by an outline `.fmat` that offsets vertices in screen space by the exe's width formula.

**Tech Stack:**
- Dart 3 pure packages: `mcsm_chore`, `mcsm_runtime`, `mcsm_look`, `mcsm_convert`.
- Flutter: `mcsm_look_scene`, `apps/mcsm_player`, with flutter_scene 0.24.3 pinned and flutter_gpu.
- Python 3 (anaconda) for reference vectors.

**Spec:** `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md`. Its `mcsm_look` section names "glow" and "an outline hull (`_TOON_NORMAL` …, front culling)"; its lip-sync/look sections cover look-at. The research is the authority for each rule:
- `research/2026-10-11/sp3g/REPORT-lookat.txt` (LA)
- `research/2026-10-11/sp3g/REPORT-glow.txt` (GL)
- `research/2026-10-11/sp3g/REPORT-outline.txt` (OL)
- `research/2026-10-11/sp3g/REPORT-pig-shadow.txt` (PS)

## Global Constraints

- **Paths:**
  - Data output goes only under `/Volumes/external/mcsm-data/`. Never touch other files on that drive.
  - Never commit game files or anything extracted or converted from them (renders, captures, footage frames).
  - Stage files by explicit path.
- **Builds:**
  - Builds and Flutter tests run only on the APFS toolchain image. Mirror the repo with `apps/mcsm_player/tool/sync.sh`.
  - Set `PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache`.
  - GPU tests run as `flutter test integration_test/<f>.dart -d macos` in the app.
- **Package boundaries:**
  - `mcsm_chore`, `mcsm_runtime`, `mcsm_look` and `mcsm_convert` stay pure Dart.
  - Flutter is used only in `mcsm_look_scene`, `mcsm_slice_scene`, `mcsm_audio_out` and the apps.
  - Pins: flutter_scene 0.24.3; implementation imports of its internals are allowed, as `shadows.dart` already does.
- **Errors:** unsupported data produces a named warning or problem. Never fail silently, never crash.
- **Converter tags:** `3g-r1` (Task 2), `3g-r2` (Task 7). Re-slice with:

  ```
  cd /Users/nk2/Desktop/mcsm/tools/mcsm && dart run bin/mcsm.dart slice /Users/nk2/Desktop/mcsm/s1 adv_forestTreehouse.scene --out=/Volumes/external/mcsm-data/converted/s1
  ```
- **Commits:**
  - Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - Gate scripts live in the plan workspace, one command per line, with `set -e -o pipefail`.
  - Work on branch `sp3g`. Merge to main locally at the end; no pushes.
- **Frames:**
  - Telltale data frame inside the pure packages: right-handed; characters face +Z.
  - flutter_scene frame via F = diag(1, 1, −1): t → (x, y, −z), q → (−x, −y, z, w).

## Review Focus

1. **A look-at target that doesn't exist yet or was removed** (a chore keys `obj_lookAtX` for an agent without `Eye Look-At Properties`). The solver returns no solution and the axis chores keep their last times (LA §2.3c). No crash, a named problem once. → Task 4 test "a missing target keeps the last axis times".
2. **A look-at host without a `head` joint** (a skeleton-less agent, or a different rig). Named once and skipped. → Task 4 test "a host without the head node is skipped and named".
3. **The glow pass with no glow material in view, or After Effects Enabled false.** The pass must not run (zero cost) and the frame must be byte-identical to no pass, except for the RGBM round trip GL §5.1 names when the chain runs. → Task 6 test "disabled glow leaves the frame unchanged".
4. **Outline hull on a skinned mesh under animation** (a zombie walking). The hull must follow the skin exactly, because its normal is skinned as the normal. → Task 8 GPU test "the hull follows a skinned joint".
5. **World-model drift between the runtime anchor and the binding** after an attach or detach mid-chore (the sword). The binding must render the runtime anchor exactly, with no double application. → Task 3 test "attach then mover: one anchor, applied once".

---

## File Structure

| File | Task | Responsibility |
|---|---|---|
| `packages/mcsm_look/lib/src/shadows.dart`, `mcsm_look_scene/lib/src/shadows.dart` | 1 (done) | first-depth light NDC (`lightNdc`) |
| `packages/mcsm_convert/lib/src/slice/slice_walk.dart` | 2 | follow Procedural_LookAt X/Y Axis Chore handles with the owner remap |
| `tools/mcsm/lib/src/slice_job.dart` | 2, 7 | tags 3g-r1/3g-r2 |
| `packages/mcsm_runtime/lib/src/world.dart` (create) | 3 | `AgentWorld`: Mover anchors (0x7daf10), attachment chain, skeleton FK |
| `apps/mcsm_player/lib/src/binding/scene_binding.dart` | 3, 5 | apply the runtime's anchors; ignore runtime-only agents |
| `packages/mcsm_chore/lib/src/lookat.dart` (create) | 4 | `LookAtSpec`, `solveLookAt` (0x826c50) |
| `packages/mcsm_chore/lib/src/model.dart`, `chore_inst.dart`, `engine.dart` | 4 | look-at resources: axis chores on manual controllers, solver callback, `AgentState.absolutePose` |
| `packages/mcsm_runtime/lib/src/lookat_targets.dart` (create), `runtime.dart` | 5 | the targets (GenerateLookAtTargets), the eyes base layer at −598, the solver wiring |
| `packages/mcsm_look_scene/lib/src/glow.dart` (create), `assets/shaders/tt_glow*.frag`, `hook/build.dart` | 6 | the TtGlow custom pass |
| `packages/mcsm_convert/lib/src/mesh/mesh_convert.dart` | 7 | hull primitive per outlined triangle set |
| `packages/mcsm_look/lib/src/outline.dart` (create), `materials.dart`, `scene_look.dart` | 8 | outline fields, `outlineBuffer`, `outlineNdcOffset` reference maths |
| `packages/mcsm_look_scene/assets/materials/tt_outline*.fmat`, `lib/src/look_binding.dart` | 8 | outline materials and gating |
| `docs/formats/*.md`, `docs/reports/2026-10-11-sp3g-*.md`, `docs/memory/status-sp3g.md` | 9 | docs, acceptance, report |

---

### Task 1: Shadow maps hold the light-facing faces — DONE before the plan

Commit `ab1e530` on `sp3g`:
- `lightNdc(fit) = fit.viewProj · F` with no x mirror.
- Tests: `shadows_test` "the light NDC keeps flutter_scene's camera orientation (det > 0)…", RED (det −2.33) → GREEN; `look_shadow_pass_test` "the map holds the light-facing surfaces…", RED (127) → GREEN (66).
- Footage check at 312.6 s: the band is attached under the head.

The executor records it in the ledger as complete. Nothing to do.

---

### Task 2: Look-at axis chores in the slice (converter 3g-r1)

**Files:**
- Modify: `packages/mcsm_convert/lib/src/slice/slice_walk.dart` (`process`: Procedural_LookAt resources)
- Modify: `tools/mcsm/lib/src/slice_job.dart` (tag `3g-r1`)
- Test: `packages/mcsm_convert/test/slice_walk_test.dart`

**Interfaces:**
- Produces: in the slice, the axis chores' clips bound to the owner's skeleton:
  - `animations/skM1_jesse/jesse_eyes_lookRightLeft_add.{glb,json}`, `…/jesse_eyes_lookDownUp_add`;
  - the same for `skM1_olivia` (LookRightLeft is missing today);
  - `animations/skM5_reuben/reuben_eyes_look{RightLeft,DownUp}_add`.
- LA §4.3 lists these as "no player found".

**The rule (LA §2.1–2.2):**
- A chore resource whose handle typeCrc is `bc6b9f28cc33a947` (CRC64("Procedural_LookAt")) carries its settings in `mResourceProperties`.
- Its `X Axis Chore` / `Y Axis Chore` are AnimOrChore values, i.e. a chore or an animation handle.
- They play on the agent the resource is listed under. That agent goes through the current remap, which maps `default` to the owner when the chore was reached through a character prop.

- [ ] **Step 1: Write the failing test.** In `slice_walk_test.dart`, add a world where:
  - Jesse's scene props name `eyes.chore` (as `Walk Animation - Eyes` does);
  - `eyes.chore` has agent `default` with one resource whose `mhObject` is a `MetaHandleBase(…, typeCrc: crc64OfName('Procedural_LookAt'))` and whose `mResourceProperties` hold `X Axis Chore` = an AnimOrChore `{mhAnim: 0, mhChore: h('axisX.chore')}` and `Y Axis Chore` = `{mhAnim: h('axisY.anm'), mhChore: 0}`;
  - `axisX.chore` has agent `default` playing `eyesX.anm`.

  Expect `g.animations` to contain `(eyesX.anm, skM1_jesse.skl, Jesse)` and `(axisY.anm, skM1_jesse.skl, Jesse)`, and no `no player found` for either. Follow the existing fixture helpers (`ps`, `h`, `MemSource`, `world`, `character`). Check how `MetaHandleBase` carries a type CRC and how AnimOrChore values look in `MetaObject` form, by reading `slice_walk.dart` `handleRefs` and an S1 resource in `/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/json/chore/jesse_eyes_default.chore.json`.
- [ ] **Step 2: Run it to watch it fail.**
  ```
  cd packages/mcsm_convert && dart test test/slice_walk_test.dart
  ```
  Expected: FAIL, because the axis clips are unbound.
- [ ] **Step 3: Implement.** In `process`, while walking a chore's resources:
  - if the resource handle's type is Procedural_LookAt, read `X Axis Chore` and `Y Axis Chore` from its `mResourceProperties` (by name or by Symbol);
  - for each chore handle, `process(chore, name, remapOfThatAgent, inScope)` with the same remap the resource's agent uses (so `default` → owner);
  - for each anm handle, `bind(anm, resolvedAgentName, 'lookat:<chore>#<res>@<agent>')`.
- [ ] **Step 4: Run it to watch it pass.** Then the package suite and `tools/mcsm` `dart analyze`.
- [ ] **Step 5: Bump the tag and re-slice.** Set the tag to `3g-r1` and re-slice. In `manifest.json`, the 4 eye clips above no longer appear in `unresolved` as `no player found`, and the files exist. Record the unresolved count before and after in the ledger.
- [ ] **Step 6: Commit** (`slice_walk.dart`, test, `slice_job.dart`).

---

### Task 3: The runtime world model (Mover anchors, attachments, FK)

**Files:**
- Create: `packages/mcsm_runtime/lib/src/world.dart` (export from `mcsm_runtime.dart`)
- Modify: `packages/mcsm_runtime/lib/src/runtime.dart` (`tick` updates the world after `evaluate`)
- Modify: `apps/mcsm_player/lib/src/binding/scene_binding.dart` (apply anchors from the runtime; keep re-parenting and render scale)
- Test: `packages/mcsm_runtime/test/world_test.dart`, `apps/mcsm_player/test/binding/binding_test.dart` (anchor tests move or adapt)

**Interfaces:**
- Produces:

```dart
/// Each agent's placement as GameApp.exe keeps it: the Mover anchor (the
/// node's local transform in its parent's space, 0x7daf10), its parent (scene
/// Location Info, then runtime attachments) and, for skeletal agents, the
/// joint chain. All in the Telltale frame.
class AgentWorld {
  AgentWorld(this.slice);
  final SliceIndex slice;

  /// The anchor after this frame's mover (null: never driven; the binding
  /// keeps the scene's own transform).
  JointValue? anchor(String agent);

  /// The agent's local transform: the anchor, else the scene's initial local.
  JointValue local(String agent);

  /// Updates anchors from this frame's states (lerp/slerp by mover weight,
  /// then the additive part; weight 0 keeps the anchor), then re-parents on
  /// `Scene: Location Info` changes (the anchor restarts at the info's
  /// transform).
  void update(Map<String, AgentState> states, PropertyLookup props);

  /// World transform of [agent]'s root, or of its [joint] under [pose]
  /// (the final pose by default; stage 0 passes the absolute pose).
  Matrix4 worldOf(String agent, {String? joint, Map<String, JointValue>? pose});
}
```

**Rules:**
- **Anchor.** The binding's current `_blend`/anchor code moves here unchanged in behaviour:
  - `next = anchor ?? sceneLocal`;
  - if mover: `next = w ≥ 0.99999 ? m : blend(next, m, w)`;
  - if additive: `next = applyAdditive(next, add)`.
  - The scene local is the manifest agent's `rotation`/`translation`, the scene Location Info's `mInitialLocalTransform`.
- **Parent.**
  - The current `Scene: Location Info` (runtime property, else the scene value): agent root (node `0000…`, or the agent's own Symbol) or bone (Symbol of a joint name).
  - Unattached: the scene root (identity).
- **FK.** joint world = parent joint world · M(pose[joint]), with M(v) = T(v.t)·R(v.q) (unit scale; the GLB rig joint nodes carry unit scale: verify in Step 1 by reading a rig's node scales and ledger it). The root joint's parent is the agent world.
- **Binding.**
  - `SceneBinding.apply` writes `_mirrored(world.local(agent), s)` for driven agents.
  - `_reparent` no longer sets `_anchors`; the runtime does.
  - Delete the binding's `_anchors` and `_blend`.

- [ ] **Step 1: Write the failing tests** (`world_test.dart`, synthetic slice via `SliceFixture`):
  - **Anchor.** A partial mover (w 0.5) moves the anchor halfway toward (4, 0, 4) on each call: (2, 0, 2), then (3, 0, 3). This moves the binding's "partial mover" test.
  - **Additive.** The additive part is composed onto the anchor and kept (moves the binding's additive test).
  - **Weight 0.** It keeps the anchor.
  - **Attach then mover** (Review Focus 5):
    - a `Scene: Location Info` to Jesse's root with t (1, 2, 3) sets `local` = that transform;
    - a later mover at w 1 to (0.1, 0, 0) replaces it;
    - `worldOf('sword')` = Jesse's world · T(0.1, 0, 0).
  - **FK.** A two-joint skeleton (root at (0, 1, 0), head at (0, 0.5, 0)) with pose head rotated 90° about Y. `worldOf('Jesse', joint: 'head')` translation = agent world · (0, 1.5, 0), and rotation = the 90° about Y.

  Binding test change: the binding receives anchors from the runtime and applies them once. A test applies the same `AgentState` twice with an unchanged world and gets the same local transform, not a doubled move.
- [ ] **Step 2: Run them to watch them fail.** `cd packages/mcsm_runtime && dart test test/world_test.dart`. Expected: FAIL to load, because `AgentWorld` is undefined.
- [ ] **Step 3: Implement** `world.dart` per the rules.
  - `Runtime` gets `late final world = AgentWorld(slice)`. `tick` calls `world.update(states, (a, k) => properties(a)[k])` after the property overlay is applied.
  - Rewire `SceneBinding` (keep its mirror, joints, visibility, mouths, render scale and re-parent code) to take a `JointValue Function(String agent)? localOf`, which `session.dart` passes as `runtime.world.local`.
- [ ] **Step 4: Run them to watch them pass, plus the runtime, app and D1 data suites.** D1 positions must be unchanged: the 3f data tests (Jesse at 19.267 = (1.596, −0.814), Olivia at 7.267) still pass.
- [ ] **Step 5: Commit.**

---

### Task 4: The look-at solver and the engine's look-at resources

**Files:**
- Create: `packages/mcsm_chore/lib/src/lookat.dart` (export)
- Modify: `packages/mcsm_chore/lib/src/model.dart` (resource property parents kept), `chore_inst.dart` (look-at bindings), `engine.dart` (evaluation; `absolutePose`)
- Test: `packages/mcsm_chore/test/lookat_test.dart`, `engine_test.dart`

**Interfaces:**

```dart
/// A Procedural_LookAt resource's settings (LA §2.1): the resource's own
/// properties, then its parent props (module_procedual_look_at.prop defaults).
class LookAtSpec {
  final String hostNode;        // "Host Agent Node", default "head"
  final String targetAgent;     // "Target Agent", default ""
  final String targetNode;      // "Target Agent Node", default "LookHere"
  final Vector3 targetOffset;   // "Target Agent Node Offset"
  final int stage;              // "Compute Stage": 0 idle, 1 dialog, 2 final (default 1)
  final List<LookAtConstraint> constraints; // MaxLR, MinLR, MaxUp, MinUp, LR/UD fixed offsets
  final double maxPerSecond;    // "Maximum Per Second Angle Increment", default 300; 0 = off
  final bool rotateHostNode;    // default true; S1 D1 data: false (animated variant only)
  final AxisSource? xAxis, yAxis; // chore file or anim file
}

/// 0x826c50 on the animated path: host-local direction d → (yawC, pitchC, x, y).
LookAtSolution solveLookAt(Vector3 d, LookAtSpec spec, {LookAtSolution? previous, double dt = 0});
```

The engine API:
- `ChoreEngine.lookAtInput`: a `Vector3? Function(String agent, LookAtSpec spec)`. It returns the target point in the host node's local frame from the previous frame (null means no solution). The runtime supplies it (Task 5).
- `AgentState.absolutePose`: the joint mix without additive entries (LA §2.4, stage 0).

**Solver rules (LA §2.4, verbatim):**
- `h = sqrt(dx²+dz²)` (1 if `h² − 1e-20 < 0`); `c = dz/h`, with c = 1 if `1 − c < 0`.
- `yaw = sign(dx)·acos(c)·57.2957764` (sign(0) = 0).
- `l = |d|` (1 if `l² − 1e-20 < 0`); `pitch = asin(dy/l)·57.2957764`. Wrap yaw to [−180, 180].
- **Constraints:** per constraint, skip the LR part if Min == Max. Inside [Min, Max]: distance 0. Else: distance to the nearer bound, and the value is clamped. The smallest distance wins, and the winner's fixed offsets are added. No winner: 0, 0 with bounds ±90.
- **Rate limit** only when Max/s ≠ 0: clamp to `prev ± Max/s·dt`.
- **Normalise:** `x = yawC < 0 ? (MinLR == 0 ? 0 : (yawC − MinLR)/(−MinLR) − 1) : (MaxLR == 0 ? 1 : yawC/MaxLR)`, the same for y, both clamped to [−1, 1].
- **Axis time:** `(x + 1)/2 · length` for a chore (`SetTime`); `SetTimePercent((x + 1)/2)` for an anim.

**Engine rules (LA §2.3, §2.5):**
- A `ResourceKind.lookAt` binding instances its X and Y axis sources under the resource's controller:
  - a chore → a nested `ChoreInst` (agent `default` → the owner), each on its own manual `Controller`;
  - an anim → a clip on the owner's skeleton (the existing animation path, with its time set directly).
- Each frame in `_gather`:
  - `d = lookAtInput(agent, spec)`;
  - if d is non-null: `sol = solveLookAt(d, spec, previous: last, dt)`, set the axis times, store `last = sol`;
  - else keep the last times;
  - then gather the axis instances' parts like a nested chore at the resource's priority, weight and group mask (`addParts`).
- **Masks:** `*_lookAtsOff` and moods mask these additive entries through the existing `mixParts` rule; nothing new is needed.

- [ ] **Step 1: Write the failing tests.**
  - **`lookat_test.dart`.** Every row of LA §2.7 as a table test:
    - (0,0,1) → yaw 0, x 0, head t 1.3333;
    - (1,0,1) → 45, x 0.2647 (limits ±170), eye x 1 (±45);
    - (−1,0,1) → −0.2647;
    - (0,1,1) → pitch 45, y 0.5625 (±80);
    - (0,−0.5774,1) → −30, y −0.375;
    - (0,0,−1) → yaw 0 (the sign(0) quirk);
    - (−0.001,0,−1) → −179.94, x −1;
    - (sin10°, tan5°, cos10°) → x 0.0588, y 0.0625.

    Also:
    - **Reuben's rate limit:** 300°/s, dt 1/30, previous 0, 45° left → yawC 10, x 0.1667 (LR ±60).
    - **Asymmetric UD [−50, 70]:** pitch −25 → y −0.5; +35 → +0.5.
    - **Olivia:** UD ±25, up 10 → 0.4.
    - **Two constraints:** the nearer one wins.
  - **`engine_test.dart`.** A synthetic slice where:
    - Jesse's `eyes.chore` has a lookAt resource (properties: Target Agent `T`, stage 2, LR ±45, UD ±20, X Axis Chore `x.chore`);
    - `x.chore` plays a Jesse additive clip moving `head` +X by 1 at t = 0 → +X by 0 at t = 1 (length 1);
    - the engine's `lookAtInput` returns d = (1, 0, 1).

    Expect the `head` additive translation = clip(t = (1+1)/2·1 = 1) = 0. With d = (−1, 0, 1), expect clip(0) = 1.

    "A missing target keeps the last axis times": the input returns null after one solved frame, and the head additive is unchanged (Review Focus 1).

    "A host without the head node is skipped and named" (Review Focus 2).

    `absolutePose`: an additive clip doesn't change `absolutePose` but does change `pose`.
- [ ] **Step 2: Run them to watch them fail.** Expected: load failures, because `solveLookAt`, `LookAtSpec` and `lookAtInput` are undefined.
- [ ] **Step 3: Implement.**
  - `model.dart`: keep each resource's `mResourceProperties.parents` (prop file names) so `LookAtSpec.read(resource, slice.prop)` can resolve the module defaults (`module_procedual_look_at.prop`; Reuben relies on them).
  - Read the AnimOrChore values as `{mhAnim: {file}, mhChore: {file}}` from the typed JSON. Check the exact shape in `json/chore/jesse_eyes_default.chore.json` and `reuben_eyes_default.chore.json`.
- [ ] **Step 4: Run them to watch them pass, plus the chore suite.**
- [ ] **Step 5: Commit.**

---

### Task 5: Look-at targets, the eyes layer and the solver wiring (runtime)

**Files:**
- Create: `packages/mcsm_runtime/lib/src/lookat_targets.dart`
- Modify: `packages/mcsm_runtime/lib/src/runtime.dart` (targets at scene open; `Walk Animation - Eyes` at −598; `engine.lookAtInput`)
- Modify: `packages/mcsm_chore/lib/src/slice_index.dart` (runtime agents: `addRuntimeAgent(name, json)` so `agent(name)` resolves and `ChoreInst` keeps their tracks)
- Modify: `apps/mcsm_player/lib/src/binding/scene_binding.dart` (runtime-only agents: no node, not logged)
- Test: `packages/mcsm_runtime/test/lookat_data_test.dart` (slicedata)

**Interfaces:**
- Consumes: `AgentWorld` (Task 3), `LookAtSpec`, `solveLookAt`, `lookAtInput` and `absolutePose` (Task 4).
- Produces:
  - `Runtime.startLookAt()`, called from `runD1` with the base layers;
  - runtime agents `obj_lookAt<Name>` (parent `<Name>` root, local (0, 1.5, 1.5)) and `obj_lookAt<Name>Eyes` (parent `obj_lookAt<Name>`, local 0), for each character with `Eye Look-At Properties` (LA §1.1). The prefs `Project Generates Procedural Look At Targets` and `Animated Lookats Active` are hard-wired true; Project.lua sets them (ruling).

**Rules:**
- **Priorities.** `Walk Animation - Eyes` plays at **−598** (WalkAnimator 0x6de4ec). Idle and Idle Face stay at −1000.
- **`lookAtInput(agent, spec)`:**
  - the target agent resolves by name (a `cam…` prefix means the current camera agent);
  - P = target world · (0, 0, 0) + target rotation · offset, from `world.worldOf(target)` (previous frame);
  - the host world is `world.worldOf(agent, joint: spec.hostNode, pose: stage == 0 ? lastAbsolutePose[agent] : lastPose[agent])`; stage 1 uses the absolute pose (ruling: 0x825ed0 untraced);
  - `d = hostWorld⁻¹ · P`;
  - null when the target or host is missing.
- **Reuben:** his look-at is stage 1 with the module defaults, so it is rate-limited at 300°/s with `dt` = the frame step.

- [ ] **Step 1: Write the failing data tests** (D1 footage path `D1Pick(1, 19.0)`; LA §3, §4.5):
  - Jesse eye x = −1.000 at runtime 26, 29 and 37 s (±0.02), and his eye_L additive T.x ≈ −0.0450 (±0.003) at those times;
  - at 17.5 s, Jesse eye x = −0.453 (±0.05);
  - Jesse's head look-at layer is masked through 2.5–40 s: his head joint pose equals the no-look-at pose. Compare against a run with `startLookAt` disabled, within 1e-4;
  - Olivia's stage-0 x satisfies |x| < 0.02 at 15.25 and 16.0 s;
  - the targets exist: `slice.agent('obj_lookAtJesse')` resolves after scene open, and `world.worldOf('obj_lookAtJesse')` translation = Jesse's root world · (0, 1.5, 1.5) before any chore keys it.

  Expose solver results for the tests via a debug map, `runtime.debugLookAt[agent][stage] = (x, y)`.
- [ ] **Step 2: Run them to watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run them to watch them pass, plus the runtime, chore and app suites.**
- [ ] **Step 5: Render check.** Capture the pick path at 17.5, 26, 29, 37 and 53 s. Crop Jesse's eyes in our frame and in the footage at 253.59 + t, then compare: the pupils hard screen-left at 26/29/37. Ledger the result.
- [ ] **Step 6: Commit.**

---

### Task 6: Glow (TtGlow custom pass)

**Files:**
- Create: `packages/mcsm_look_scene/lib/src/glow.dart`, `packages/mcsm_look_scene/shaders/tt_glow_{rgbm,prepare,blur,composite}.frag` (bundle in `hook/build.dart`)
- Create: `packages/mcsm_look/lib/src/glow.dart` (pure: `glowEnabled(scene look, materials)`, `rgbmEncode`/`rgbmDecode` reference maths)
- Modify: `packages/mcsm_look_scene/lib/src/look_binding.dart` (register the pass; the glow mask colour per node)
- Test: `packages/mcsm_look/test/glow_test.dart`, `apps/mcsm_player/integration_test/look_glow_test.dart`, fixture `research/2026-10-11/sp3g/glow_testvec_64x32.json` (copy it from `/Volumes/external/mcsm-data/research/2026-10-11/sp3g/glow/testvec_64x32.json`; it is synthetic input, not game data)

**The rules** are GL §2 and §5.1, verbatim:
- **S0** mask: glow meshes write g with MAX against the scene depth.
- **S1** T2 = E(√C·0.25).
- **S2** L1 = E(c·m·0.5) at W/2, with m = max(sat(lum − thr)·inten, G).
- **S3–S5** separable 5-tap blurs of the raw RGBM channels: weights 1/16, 1/4, 3/8 at ±1.5/±3.5 destination texels, RGBA16F at W/4, W/8, W/16.
- **S6** out = sat(D(E(√(D(T2) + Σ 2·Lk.rgb·Lk.a)·0.25))).
- **Gating:** scene `After Effects Enabled` and at least one visible material with glow > 0. Otherwise the pass is not added.
- The stage is `afterToneMapping`, and the mask is drawn with `ctx.drawObjects` (GL §5.4a). Rule on the MAX-vs-nearest tie and ledger it.

- [ ] **Step 1: Write the failing tests.**
  - **`glow_test.dart` (pure).** The GL §6.1 stage vectors:
    - CreateBufferRGBM C = (1, 1, 1) → bytes (254, 254, 254, 64);
    - (1, .843, .29) → (254, 233, 137, 64);
    - (4, 2, .5) → (254, 180, 90, 128);
    - C = 0 → (0, 0, 0, 1);
    - GlowPrepare (1, .843, .29) at G = .25 → (255, 215, 74, 32);
    - G = 0 → (0, 0, 0, 1).
  - **`look_glow_test.dart` (GPU).** Render the GL §6.2 64×32 case A and case B as a synthetic scene: unlit quads with the given C and a glow mask g. Expect:
    - out(22, 14) = (255, 255, 94) ±1;
    - out(22, 11) = (5, 5, 2) ±1;
    - case B out(22, 11) = (188, 169, 255) ±1;
    - "disabled glow leaves the frame unchanged" (Review Focus 3).
- [ ] **Step 2: Run them to watch them fail.**
- [ ] **Step 3: Implement.** Use flutter_gpu textures through the same implementation imports as `shadows.dart`, the `CustomRenderPass` API in flutter_scene 0.24.3 (`scene.addRenderPass`, `RenderPassContext.drawObjects`/`applyShader`), and bundle the shaders in the hook. Read `/Volumes/mcsm-toolchain/pub-cache/hosted/pub.dev/flutter_scene-0.24.3/lib/src/render/custom_render_pass.dart` first.
- [ ] **Step 4: Run them to watch them pass, plus all integration tests.**
- [ ] **Step 5: Sun check.** Find a D1 camera that sees `obj_sunForestStage`, if any. Otherwise add a capture with a debug camera aimed at the sun. Compare the halo profile with GL §4.3, rendered at 2560×1440 and area-downscaled to 1080p. Ledger the result.
- [ ] **Step 6: Commit.**

---

### Task 7: Outline hull primitives (converter 3g-r2)

**Files:**
- Modify: `packages/mcsm_convert/lib/src/mesh/mesh_convert.dart`
- Modify: `tools/mcsm/lib/src/slice_job.dart` (tag `3g-r2`)
- Test: `packages/mcsm_convert/test/mesh_convert_test.dart` (or the existing mesh test)

**The rule (OL §4.1):**
- For every triangle set with `mFlags & 0x300000 == 0x300000`, emit one extra glTF primitive. It reuses the set's index range and its POSITION, JOINTS_0 and WEIGHTS_0 accessors, with NORMAL := the set's `_TOON_NORMAL` accessor.
- Add TEXCOORD_0 when the material alpha-tests.
- Its material is a copy of the set's material, with `extras.telltale.outlineHull = true`.
- Sets that lack `_TOON_NORMAL` get no hull, and a named warning.

- [ ] **Step 1: Write the failing test.** A synthetic D3DMesh fixture with one set flagged 0x3001c0 and a `_TOON_NORMAL` stream:
  - the GLB has 2 primitives;
  - the second's NORMAL accessor is the toon normal accessor;
  - its material extras carry `outlineHull: true`;
  - it shares the POSITION accessor index.

  A set with 0x1001c0 (bit 21 only) gets no hull.
- [ ] **Step 2: Run it to watch it fail. Step 3: Implement. Step 4: Run it to watch it pass, plus the convert suite.**
- [ ] **Step 5: Bump the tag and re-slice** (`3g-r2`). The creeper rig GLB gains 5 hull primitives. Verify with a GLB JSON check.
- [ ] **Step 6: Commit.**

---

### Task 8: The outline pass (look + scene)

**Files:**
- Create: `packages/mcsm_look/lib/src/outline.dart` (`OutlineSpec.fromMaterial`, `outlineBuffer`, `outlineNdcOffset`, the OL §2.4 reference maths)
- Modify: `packages/mcsm_look/lib/src/materials.dart` (outline fields; drop `outline` from `unsupported`), `scene_look.dart` (`AgentLook` outline keys re-read per frame)
- Create: `packages/mcsm_look_scene/assets/materials/tt_outline.fmat` (`culling: front`), `tt_outline_2s.fmat` (`culling: none`), `tt_outline_blend.fmat` (translucent)
- Modify: `packages/mcsm_look_scene/lib/src/look_binding.dart` (hull primitives get the outline material; per-frame visibility and colour; camera parameters to the material)
- Test: `packages/mcsm_look/test/outline_test.dart`, `apps/mcsm_player/integration_test/look_outline_test.dart`

**The rules (OL §2.2–2.6):**
- **Draw condition:** `Render Color Write && Render Toon Outline` and material bits 20 and 21.
- **Colour:** `Override Toon Outline Color` ? `Toon Outline Color` : mToonOutlineColor. Invert colour = mToonOutlineInvertColor.
- **Params:** (MinZ, MaxZ, size·0.5); COLOR1.x = 1.
- **Vertex:**
  - d = view depth;
  - dc = clamp(d, MinZ, MaxZ);
  - NDC offset = normalize(P00·nv.x, P11·nv.y) · (k/(0.606693·aspect·dc), k/(0.606693·dc)), with k = size·0.5·0.05;
  - z push +|P22·nv.z|·0.001 (clip-relative, never past far);
  - write the moved world position (OL §4.3).
- **Fragment:** SilColor (VAR_SHADOW lerp with the invert colour; fog; colour correction) × exposure, with the same output transfer as `tt_mesh`.
- **State:** opaque `culling: front`, depth write = Render Depth Write; double-sided materials (flag 0x10) `culling: none`; alpha-blend materials go through the translucent variant without depth write.

- [ ] **Step 1: Write the failing tests.**
  - **`outline_test.dart` (pure).** The OL §5 vectors:
    - T1 band px at 1080p, size 0.8: d = 1 → 8.9007, 3 → 5.9338, 3.5 → 5.0861, 5 → 3.5603, 10 → 3.5603;
    - T1, size 0.4: d ≤ 2 → 4.4504, ≥ 5 → 1.7801;
    - T2 BufferOutline: A → SilColor (0.5, 0.5, 0.5, 1), Params (2, 5, 0.4); with an override red → (1, 0, 0, 1); override false → the material colour;
    - T3 V1–V5 NDC offsets: V1 (0.0037086, 0); V2 (0, 0.0109885); V3 (0.0092716, 0) with dz 0.0008008; V4 (0.0009091, 0.0028732); V5 px (−1.7455, −3.1031) with dz 0.0003332;
    - T4 PS (V6): fog → (0.67375, 0.03625, 0.10875, 1); with VAR_SHADOW → (0.29125, 0.03625, 0.10875, 1); colour correction → (0.65, 0.15, 0.15, 1);
    - T5 gating truth table.
  - **`look_outline_test.dart` (GPU).** A unit cube hull (toon normals = face normals) at view depths 10 and 3, rendered at 1920×1080: the measured band width beyond the cube's silhouette is 3.56 ±0.5 px and 5.93 ±0.5 px. Also: the hull follows a skinned joint (Review Focus 4), and Render Toon Outline false draws no band.
  - **D1 data check:** 0 outline draws in the treehouse (creepers off by prop; OL §1.4).
- [ ] **Step 2: Run them to watch them fail. Step 3: Implement. Step 4: Run them to watch them pass, plus all suites.**
- [ ] **Step 5: Correct the docs saying "zero width":** `docs/formats/visual.md`, and the `look_binding.dart` comment.
- [ ] **Step 6: Commit.**

---

### Task 9: Docs, acceptance, report

- [ ] **Format docs:**
  - `docs/formats/narrative.md`: Procedural_LookAt (typeCrc, members, the solver, stages, the target generator).
  - `docs/formats/visual.md`: the glow pipeline (GL §1–2), the outline (OL §2–3), and the shadow first-depth note (already done).
- [ ] **Acceptance on the D1 pick path:**
  - capture the 3f acceptance times plus 26/29/37 for the eyes;
  - re-run `research/2026-10-11/sp3f/accept.py`; registration must stay at s = 1.000 ± 0.005 on the frames that registered in 3f;
  - check the eyes against the footage crops;
  - real time for 55 s, recording frame gaps (look-at cost) and underruns.
- [ ] **Report and memory:**
  - `docs/reports/2026-10-11-sp3g-lookat-glow-outline.md`, with every number and the ledger rulings verbatim;
  - `docs/memory/status-sp3g.md` and its CLAUDE.md index line.
- [ ] **Commit.** The final review and merge follow the executing-plans skill.

## Self-review

- **Coverage:** the four reports' "what our code must add" sections map to Tasks 2–8, and the shadow fix is Task 1.
- **Interfaces:** `AgentWorld` (3) feeds `lookAtInput` (5). `LookAtSpec`, `solveLookAt` and `absolutePose` (4) feed Task 5. The hull primitives (7) feed Task 8.
- **Review Focus:** items 1–5 each have a test in Tasks 4, 4, 6, 8 and 3.
