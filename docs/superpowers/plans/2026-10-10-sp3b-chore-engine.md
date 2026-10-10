# SP3b — Chore Engine (`mcsm_chore`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pure-Dart package that plays Telltale chores from the converted slice exactly as `GameApp.exe` does. Each frame it outputs, per agent:
- a skeleton pose (joint → TRS);
- property values (Visible, Active Camera, Lens, Mouth Shape, Style, sound keys…);
- a mover transform (blocking tracks);
- the audio crossings (LanguageRes / SoundEventData starts and stops) that plans 3c and 3d consume.

**Architecture** (rules from `research/2026-10-10/sp3/REPORT-chores.md`; section numbers below refer to it):
- `curve.dart`: `KeyframedValue` evaluation.
- `model.dart`: typed chore/resource/agent loaded from the slice's typed JSON.
- `controller.dart`: the PlaybackController tree.
- `chore_inst.dart`: resource controllers driven by curves; nested chores; agent remap.
- `mixer.dart`: priority-group mixing with contribution weights, additive masks and bone masks.
- `clip.dart`: GLB clip and sidecar sampling.
- `engine.dart`: `ChoreEngine` ties them together and produces `AgentState`s and events.

No Flutter, no `telltale` at runtime; `telltale` is a dev dependency only for cross-checks.

**Spec:** `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md`, "`mcsm_chore`" and the data-flow steps 2–5.

## Global Constraints

- **Package:** `packages/mcsm_chore`, added to the root workspace. Dependencies: `vector_math`, `path`. Dev: `test`, `lints`, `telltale`.
- **Inputs are converted data only:**
  - `json/chore/*.json` (SP2a mirror);
  - `animations/<skeleton>/<clip>.glb` + `.json` sidecar (SP2c);
  - `skeletons/<rig>.json` (joints with `resourceGroups`, 3a);
  - `manifest.json` (agents → skeleton, rig).
- **Times are seconds (double).** Time 0 shows on the first frame after a play request (§1).
- Every rule traced in the exe is implemented as written. Inferred rules are marked `// INFERRED (§n)` in code and listed in the report.
- **Errors:** a malformed or missing input is a `FormatException` naming the file. A reference the manifest lists as unresolved is skipped and logged once.

## Review Focus

1. **Curve edge cases:** a single key; time before the first key or after the last (hold); equal key times; mixed tangent modes (Catmull-Rom with the linear-side control point `2v₀ − v₁`).
2. **Sawtooth `Time` curves** (looping baked into the curve) and curves that end before the block: resource time follows the curve, clamped to [0, mResLength].
3. **Contribution:** zero contribution parks an entry; weights normalise within a priority group; a group of weight ≥ 0.99999 hides everything lower.
4. **Nested chores and remap:** agent names resolve through the remap and up the parent chain, case-insensitively; `default` → the owning agent; embedded sub-chores play by name CRC.
5. **End of chore:** contribution drops and the pose releases on the frame after the end. End-pause holds the last frame.

---

### Task 1: Package and curves

**Files:** `packages/mcsm_chore/{pubspec.yaml, analysis_options.yaml, lib/mcsm_chore.dart, lib/src/curve.dart}`, `test/curve_test.dart`; root `pubspec.yaml` (workspace entry).

**Interfaces:**
- `class Key<T> { double time; T value; int tangent; }`
- `class Curve<T> { List<Key<T>> keys; T eval(double t, {required T Function(T a, T b, double s) lerp}) }`
- Floats use `evalFloat` with the full tangent rules. Non-float types step: the value of the last key with time ≤ t.

**Rules (§9, PROVEN):**
- Before the first key, the first value; after the last key, the last value.
- Tangent modes: 1 stepped; 2 linear; 3 smooth, Catmull-Rom from the neighbouring keys; 4 flat, a zero tangent.
- A segment's shape takes its start key's mode for the outgoing side and its end key's mode for the incoming side. In a mixed segment, a linear side's control point is `2v₀ − v₁`. Implement as a cubic Hermite between `v0` and `v1`, with tangents `m0`/`m1` from the modes:
  - flat → 0;
  - linear → `v1 − v0`;
  - smooth → `(v_next − v_prev)/2` over the time-normalised segment.
  - Stepped holds `v0`.

**Steps:**
- [ ] **Step 1: Failing tests.**
  - hold before and after;
  - linear midpoint;
  - stepped holds;
  - flat-flat eases (value at 0.25 < linear's value);
  - one key → constant;
  - two keys at equal time → the later value at and after that time;
  - smooth with neighbours: a symmetric case equals the hand-computed Catmull-Rom value;
  - a mixed linear-to-flat segment matches the hand-computed Hermite.
- [ ] **Step 2:** Run them → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run them → PASS; analyzer clean.
- [ ] **Step 5:** Commit.

### Task 2: The chore model from the slice JSON

**Files:** `lib/src/model.dart`, `test/model_test.dart`, `test/model_data_test.dart` (tagged `slicedata`; reads `$MCSM_SLICE` or the default treehouse path, and skips when it's absent).

**Interfaces:**
- `class ChoreData`: `name`, `length`, `flags` (`endPause = flags & 8`), `resources: List<ResourceData>`, `agents: List<AgentData>`. Built with `ChoreData.fromJson(Map)` and `ChoreData.load(String path)`.
- `class ResourceData`:
  - `nameCrc`, `name?`, `resLength`, `priority`, `flags` (mirror 0x10000, relativeNode 0x20000);
  - `kind`: animation | chore | languageRes | soundEvent | soundSnapshot | lookAt | agentProperties | blocking | other, chosen by the handle `typeCrc` or `mbIsAgentResource` + flags 0x8/0x10;
  - `file?` (the handle's file name), `handleCrc`;
  - `enabled`, `embedded`, `embeddedChore?: ChoreData` (from the `$extra` tail);
  - `groupInclude: Map<String,double>`;
  - `controls: Map<String, Curve>`: keyed by value name (or 16-hex when unresolved), typed as float / String / bool / Transform / Vector3 / Quaternion / Symbol;
  - `properties: Map<String,Object?>` (the resource PropertySet's own keys, e.g. the remap key `0xd3f307f7bc0feea8` / `Chore- Agent Name Remap`).
- `class AgentData { name, resources (indices), attachment? }`

**Steps:**
- [ ] **Step 1: Failing tests.**
  - A synthetic JSON (built in `test/support/chore_json.dart`) with an animation resource, a nested chore, an agent property track with a `String` curve, a blocking track with a `Transform` curve, and an embedded chore → typed fields as above.
  - Data test: all 288 treehouse chore JSONs load. Resource-kind counts per chore sum to the file's `mNumResources`. For `env_forestTreehouse_cs_treeHouse_1`: 139 resources, 25 agents, 3 LanguageRes, 9 SoundEventData.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** Implement. Mirror access helpers: `$sym` → name or hex; `$handle` → crc and file; `$map` → entries.
- [ ] **Step 4:** PASS.
- [ ] **Step 5:** Commit.

### Task 3: Controllers

**Files:** `lib/src/controller.dart`, `test/controller_test.dart`.

**Interfaces:**
- `class Controller`:
  - fields: `time`, `length`, `timeScale = 1`, `priority`, `ownContribution = 1`, `additiveMix = 1`, `looping`, `endPause`, `paused`, `manualTime`, `parent`, `children`;
  - `double get contribution`: own × parent's;
  - `bool get active`;
  - `play()`, `advance(double dt)`, `stop()`, `fadeTo(double c, double seconds)`;
  - `onEnded` and `onStopped` callbacks.

**Rules (§1, §8, PROVEN):**
- A play request doesn't advance on its first frame.
- Looping wraps with fmod.
- End-pause clamps, pauses and keeps contributing.
- Otherwise: clamp, mark ended; on the next `advance`, fire `onEnded`, then stop (inactive, contribution 0, children stopped).
- Manual-time controllers (resources) never self-advance.

**Steps:**
- [ ] **Step 1: Failing tests.**
  - first frame at t = 0;
  - advancing past the length, non-looping → ended, then stopped one frame later, with callbacks in order;
  - looping wraps;
  - end-pause holds at the length, active;
  - contribution propagates parent × child;
  - a fade reaches its target linearly over the time given;
  - a paused controller doesn't advance;
  - a manual controller ignores `advance`.
- [ ] **Steps 2–5:** FAIL → implement → PASS → commit.

### Task 4: Chore instances

**Files:** `lib/src/chore_inst.dart`, `test/chore_inst_test.dart`.

**Interfaces:**
- `class ChoreInst`:
  - `ChoreInst(ChoreData, {Controller? controller, Map<String,String> remap, ChoreInst? parent, String? owner})`;
  - `List<ResourceBinding> bindings`: each binding is resource, manual child controller, curves;
  - `void update()`: evaluates the curves at `controller.time`;
  - `String resolveAgent(String name)`: remap, then the parent chain, case-insensitive; `default` → `owner`.
- `ResourceBinding.time` = `Time(choreT) × resLength`, clamped to [0, resLength]. A resource without a `Time` curve is time-synced to the chore (`time = choreT`) (§2–3).
- `ResourceBinding.contribution` = `contribution(choreT)`, defaulting to 1. The effective value multiplies through the parent (§4).
- `ResourceBinding.additiveMix` = `1 − additive(choreT)`, defaulting to 1 (§5).
- **Nested chores:** a resource of kind `chore` gets a child `ChoreInst` whose controller *is* the resource controller.
  - It loads the file (`json/chore/<name>.json` via a loader callback) or uses the embedded data.
  - Its remap is `Chore- Agent Name Remap` / the `d3f307…` map, inverted (INFERRED §11).
- Disabled resources get no binding.

**Steps:**
- [ ] **Step 1: Failing tests** on synthetic chores:
  - a resource's time follows a sawtooth `Time` curve (a loop);
  - resource time clamps when the curve exceeds 1;
  - a missing `Time` curve → chore seconds;
  - contribution fades with the chore controller's fade;
  - a nested chore's resource time follows the nested chore's own curves, driven by the parent's resource time;
  - remap `{Sheep05: Sheep01}` with parent agent `Sheep05` → the nested chore's `Sheep01` resolves to the parent's `Sheep05`;
  - `default` → owner;
  - a disabled resource has no binding.
- [ ] **Steps 2–5:** FAIL → implement → PASS → commit.

### Task 5: The mixer

**Files:** `lib/src/mixer.dart`, `test/mixer_test.dart`.

**Interfaces:**
- `class MixEntry<T> { T value; int priority; double weight; double additiveMix; bool additive; List<double>? boneMask; }`
- `T mixValues<T>(List<MixEntry<T>> entries, T base, MixOps<T> ops)`. `MixOps` has `weightedSum` (floats, vectors; quaternions with sign alignment + normalise), `lerp`, `addAdditive`.
- `Pose mixPose(List<PoseEntry> entries, Pose rest)`: per joint, using the entry's per-bone weight = weight × mask[j].

**Rules (§6 PROVEN for float; skeleton INFERRED to follow it):**
1. Drop entries with weight < 1e-5.
2. Group by priority, highest first.
3. Per group: g = Σ(wᵢ/Σw)·vᵢ; W = min(1, max wᵢ).
4. Combine top-down: `result += remaining·W·g`, `remaining *= (1 − W)`. Stop when `remaining < 1e-5`, then `result += remaining·base`. This equals the exe's bottom-up lerp chain with its early-out.
5. Additive entries (§5) accumulate after the pose: `result = addAdditive(result, Σ aᵢ·wᵢ·remA)`. `remA` starts at 1 and is multiplied, per higher priority group, by `min(1 − aMaskᵢ·cᵢ)`.
6. Non-numeric values (String, bool, Symbol): the highest-priority non-zero-weight entry wins (INFERRED §12).

**Steps:**
- [ ] **Step 1: Failing tests.**
  - two equal-priority floats with weights 1 and 1 → their mean;
  - priority 10 at w 1 over priority 1 → only the high value;
  - high at w 0.25 → 0.25·high + 0.75·low;
  - a zero-weight entry is ignored;
  - additive: base pose + an additive layer at weight 0.5 → half the delta;
  - an additive blocker with mask 1 at weight 1 above an additive layer → no delta;
  - bone mask: weight 0 on joint 0 leaves it at the lower layer's value;
  - quaternion blend of q and −q at equal weights → q, not zero (sign alignment);
  - strings: the highest priority wins.
- [ ] **Steps 2–5:** FAIL → implement → PASS → commit.

### Task 6: Clips

**Files:** `lib/src/clip.dart` (a minimal GLB reader: JSON + BIN chunks, accessors of FLOAT VEC3/VEC4/SCALAR, LINEAR and STEP samplers), `test/clip_test.dart` (a synthetic GLB built in the test), and a data test.

**Interfaces:**
- `class Clip`:
  - `String name; double length; Map<String,JointTrack> pose; Map<String,JointTrack> additive; Map<String, Curve> properties` (from the sidecar `values`, e.g. `adabdb16901a7989` → the `Speaker - Mouth Shape` String curve);
  - `List<double> boneScale; List<Quaternion> boneRotationAdjust` (from the extras);
  - `JointTRS sample(String joint, double t)`.
- `#root` animations are not loaded (pose layer only, §10).
- Additive composition (`visual.md` "Animation → bone transforms"): `T' = T + R·(S·(Q·Ta))`, `Q' = Q ⊗ Qa`, with R = `boneRotationAdjust[j]` and S = `boneScale[j]`. INFERRED order, flagged.

**Steps:**
- [ ] **Step 1: Failing tests.**
  - A synthetic GLB with a 2-key translation and rotation track: samples at the ends and midpoint (LINEAR → lerp/slerp); STEP holds.
  - Data test: Jesse's `skM1_idle_jesseHoldSword.glb` loads with 42 joints in the pose layer and no `#root` track.
  - Olivia's `367345665` sidecar gives a String curve whose value at t = 0 is `U` and at t = 0.2 is `Default`.
- [ ] **Steps 2–5:** FAIL → implement → PASS → commit.

### Task 7: The engine and agent states

**Files:** `lib/src/engine.dart`, `test/engine_test.dart`, `test/engine_data_test.dart` (`slicedata`).

**Interfaces:**
- `class ChoreEngine`:
  - `ChoreEngine(SliceIndex slice)`. `SliceIndex` loads the manifest, answers agent → skeleton/rig, and finds chores and clips (with a cache).
  - `Controller play(String chore, {int priority = 100, String? owner, Map<String,String> remap})`.
  - `void advance(double dt)`.
  - `Map<String, AgentState> evaluate()`.
  - `Stream<ChoreEvent> events`: `ResourceStarted`/`ResourceEnded` for LanguageRes, SoundEventData and SoundEventSnapshotData resources whose contribution crosses 0 or whose time window begins and ends. Each event carries the resource `nameCrc`, the agent, the chore time and the resource time, so 3c/3d can map voice and events.
- `class AgentState { Map<String, JointTRS> pose; Map<String, Object?> properties; Transform? mover; }`
- **Evaluation per frame (§ "Per frame"):**
  1. Advance the root controllers.
  2. Update every `ChoreInst`, recursively.
  3. Per agent, gather entries:
     - animation resources → clip samples at the resource time, weighted by effective contribution × bone mask (from `groupInclude` against the agent's skeleton `resourceGroups`, clamp(Σ include·membership, 0, 1) per joint, §7);
     - property tracks (`agentProperties` controls, chore-time synced) → property entries at priority 100000;
     - blocking tracks → mover entries.
  4. Mix (Task 5).
  5. Joints with no entries stay at rest.

**Steps:**
- [ ] **Step 1: Failing tests.**
  - **Synthetic:** a chore with two animations on one agent at priorities 25 and 85, weights 1 → the 85 pose wins.
  - **Synthetic:** a property track with `Runtime: Visible` false at 1 s → `properties['Runtime: Visible'] == false` at 1.5 s.
  - **Synthetic:** a chore end releases the pose (rest) the frame after the end.
  - **Data (`env_forestTreehouse_cs_treeHouse_1`), played from 0:**

    | Time | Expected |
    |---|---|
    | 8.4 s | the scene agent's `Active Camera` ends in `cam_olivia_OTS` (case-insensitive) |
    | 9.2 s | Reuben's `Runtime: Visible` = false |
    | 6.1 s | the event stream has a `ResourceStarted` for Olivia's line `367345665` |
    | 7 s | Olivia's pose differs from her rest pose on at least 20 joints |
    | 7 s | Olivia's `Speaker - Mouth Shape` is one of the 10 visemes |
- [ ] **Steps 2–5:** FAIL → implement → PASS → commit.
- [ ] **Step 6: Report and memory.**
  - `docs/reports/2026-10-10-sp3b-chore-engine.md`: what's PROVEN vs INFERRED, the data-test results, and open items.
  - `docs/memory/status-sp3b.md` plus its index line.
  - Commit.
