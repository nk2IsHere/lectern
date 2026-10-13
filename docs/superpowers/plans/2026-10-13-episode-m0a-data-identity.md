# Episode M0a: episode slice and scene-qualified identity Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One Ep101 slice holds every 3D scene with its own data, agents resolve per scene as in the exe, and the game plays treehouse → ForestStage → `SceneOpen(adv_wilderness)` headless on unpatched data.

**Architecture:**
- **The slicer's episode mode** walks every 3D scene of "Script to Scene Map" like a main scene, with every agent tagged with its scene, and writes `scenes/<scene>.fscene` per 3D scene.
- **Bindings** (chores, props, clips) resolve within the referencing scene.
- **At run time,** `SliceIndex.agent(name)` answers from a live-agent resolver (the game's active scenes) before its first-wins table.
- **Runtime property sets** are keyed `<agent>:<scene>` [EXE 0x4985e0, 0x55d910].
- **`SkeletonPoseValue`** comes in from its trace (`research/2026-10-13/REPORT-skeleton-pose-value.md`).

**Tech Stack:** `tools/mcsm`, `packages/mcsm_convert`, `mcsm_chore`, `mcsm_runtime`, `mcsm_game`.

**Spec:** `docs/superpowers/specs/2026-10-13-episode-m0-design.md` (R1–R3, R9).

## Global Constraints

- **Single-scene behaviour unchanged.** The treehouse slice and every existing suite stay green. The treehouse capture stays byte-identical to `captures/perfA-old` (10.53 s, 40 s, `events.jsonl`), and `recording_data_test.dart` passes.
- **Data** goes to `/Volumes/external/mcsm-data/converted/s1/slices/ep101` (an episode slice is about 5 GB). Never commit data.
- **Scene keys:** a 3D scene's agents carry `scene` in the episode slice. In single-scene slices the main scene's agents carry none, as today; "no scene" means the main scene.
- Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A name that exists in two scenes and in neither active scene** (e.g. read while a scene is loading) resolves to the requested scene's entry when the caller knows the scene, otherwise to the first entry, as today. `SceneManager._agentsOf` reads the entry it activates directly, never by name.
2. **Runtime-created agents** (`AgentCreate`) take the creating scene, or the main scene, and their property sets key the same way.
3. **Shared agents re-entered on a revisit** (TownFairHall → Backstage → Hall) find their scene's persistent runtime props again: the `<agent>:<scene>` keys persist across scene changes.
4. **The `logic` and UI scenes' agents** (`logic_game`, `logic_inventory`) exist once. Their key is unaffected by which 3D scene is open, so inventory and choices carry over.
5. **A chore with agents from two scenes** (none expected, but possible in data): each agent binds within the chore's scene; anything else is reported as unresolved, not silently bound across scenes.

---

### Task 1: the slicer's episode mode

**Files:** `tools/mcsm/lib/src/slice_job.dart` (`runSlice`: an `episodeScenes` list), `tools/mcsm/lib/src/commands/slice_command.dart` (`--episode=<set>`), `packages/mcsm_convert/lib/src/slice/slice_walk.dart` (`walk(scene, …, sceneSet:)`). Test: `tools/mcsm/test/slice_episode_test.dart` (a synthetic two-scene install via the existing slice-walk fixtures; mirror `tools/mcsm/test/` patterns).

- [ ] **Step 1: Read the script → scene map** from the episode's `logic_game_locations.prop` "Script to Scene Map" (a `$map` of script → scene). The 3D scenes are its values in order.
  - The UI and logic scenes are every `ui_*.scene` and `logic*.scene` the episode boot holds (the trial took 38).
  - `--episode=Minecraft101` sets `scene` = the first 3D scene (TheEnd's) and `episodeScenes` = all of them.
- [ ] **Step 2:** `SliceWalk.walk` takes `sceneSet` (the 3D scenes). Each one is walked like the main scene (its `rawAgents`), and each agent is tagged with its scene. The overlay and added scenes stay as today.
- [ ] **Step 3: Manifest.** `scenes[]` entries gain `kind` (`3d` for the scene set, `ui`, `logic`) and `fscene` (`scenes/<stem>.fscene` for 3D).
- [ ] **Step 4: Write one `.fscene` per 3D scene:** `buildSliceScene(manifest, scene: sc, …)` with only that scene's agents (Task 3).
- [ ] **Step 5: Tests:**
  - two 3D scenes, each with an agent `A` with different keys → two tagged entries and two `.fscene` files;
  - a single-scene run's manifest is unchanged (snapshot of its `scenes[]` without `kind`/`fscene`, as today).
- [ ] **Step 6: Commit.**

### Task 2: per-scene bindings and closure roots

**Files:** `slice_walk.dart` (the `bind` at ~343; the prop-binding loop at ~510–555), and the dialog literal roots in `tools/mcsm/lib/src/slice_job.dart` / `lua_names.dart`.

- [ ] **Step 1: Failing test** (in `slice_episode_test.dart`): a chore owned by scene 2's dialog addresses `A`, and its clip binds to scene 2's `A` skeleton, not scene 1's.
- [ ] **Step 2: Implement.**
  - `byName` becomes `byScene[scene][name]`.
  - `bind(anm, agent, via, {scene})` resolves within `scene`. The scene is the chore's dialog → scene ("Dialog to Scene Map" in `logic_game_locations.prop`), else the chore's `mChoreSceneFile`, else the referencing scene, else every scene in turn, reporting ambiguity as unresolved.
  - The prop-binding loop runs over every 3D scene's raw agents.
- [ ] **Step 3: Failing test:** a dialog script literal `ChorePlay("x.chore")` makes `x.chore` a root. Then implement it by extending the closure roots with `luaStringConstants` over the flows' script and visibility text.
- [ ] **Step 4: Run** the `mcsm_convert` and `tools/mcsm` suites; commit.

### Task 3: per-scene `.fscene`

**Files:** `packages/mcsm_convert/lib/src/slice/slice_scene.dart` (`buildSliceScene(…, {String? scene})`; `_clipsByAgent` keyed `agent@scene`).

- [ ] **Step 1: Failing test:** `buildSliceScene(manifest, scene: 's2')` holds only `s2`'s agents, with their own clips.
- [ ] **Step 2: Implement.** The filter is `(a['scene'] ?? main) == scene`, and clips are keyed per scene.
- [ ] **Step 3: Run the tests;** commit.

### Task 4: `SliceIndex` per scene

**Files:** `packages/mcsm_chore/lib/src/slice_index.dart`. Test: `slice_index_test.dart`.

**Interfaces:**
- Produces:
  - `SliceAgent.scene: String?` (from `json['scene']`; null = main);
  - `SliceAgent? agent(String name, {String? scene})`;
  - `SliceAgent? Function(String lowerName)? liveAgent`: the resolver the game sets;
  - `Object? agentValueOf(SliceAgent a, String key)`: reads that entry's keys and props;
  - `List<SliceScene> sceneList` (`name`, `kind`, `fscene`, `renderPriority`).

- [ ] **Step 1: Failing test:**
  - two entries named `A` in scenes `s1` and `s2`;
  - `agent('A', scene: 's2')` gives `s2`'s;
  - with `liveAgent` returning `s2`'s, `agent('A')` gives `s2`'s;
  - with no resolver, the first (as today);
  - `agentValue('A', k)` follows the same rule.
- [ ] **Step 2: Implement.** Use a `Map<String, Map<String, SliceAgent>>` by scene. `agent()` order: an explicit scene, then `liveAgent`, then first-wins. `agentValue` uses `agent()`.
- [ ] **Step 3: Run** the chore suite; commit.

### Task 5: runtime property sets by `<agent>:<scene>`

**Files:** `packages/mcsm_runtime/lib/src/runtime.dart` (`agentSet`, `agentRuntimeSet`, `agentSceneSet`, `agentTransientSet`, `properties`, `_views`). Test: `runtime_test.dart`.

- [ ] **Step 1: Failing test:**
  - entries `A`@s1 (`k` = 1) and `A`@s2 (`k` = 2);
  - with the live agent in s1, `properties('A')['k']` = 1 and a write sets 5;
  - switching the live agent to s2 reads 2;
  - switching back to s1 reads 5 (persistence, Review Focus 3).
- [ ] **Step 2: Implement.**
  - Set names become `agent-runtime:<name>:<scene>` (and the same for scene and transient), where scene = the resolved `SliceAgent.scene ?? sceneName`.
  - The `_views` cache keys the same way.
  - `logic_*` and UI agents have one entry, so they are unaffected (Review Focus 4).
- [ ] **Step 3: Run** the runtime and game suites; commit.

### Task 6: the game wires the resolver

**Files:**
- `packages/mcsm_game/lib/src/session.dart`: `slice.liveAgent = (n) => scenes.findAgent(n)?.data`;
- `packages/mcsm_game/lib/src/scenes.dart`: `_agentsOf` reads `slice.agentValueOf(a, 'Scene: Transient')`, and `findAgent` uses `lowerName`;
- runtime `AgentCreate` entries carry the creating scene (Review Focus 2).

- [ ] **Step 1: Failing test** (`scenes_test.dart`, a fixture with two scenes sharing `A`):
  - open s1, then `SceneOpen(s2)`;
  - `AgentGetProperty("A", k)` returns s2's value;
  - s2's `A` is built from s2's entry.
- [ ] **Step 2: Implement; run** the game suite; commit.

### Task 7: `SkeletonPoseValue`

Implement exactly as `research/2026-10-13/REPORT-skeleton-pose-value.md` specifies: model parsing, evaluation, and its tests (synthetic plus slice data). If the report is not in yet, do Task 8's slicing first and come back. Run the chore suite; commit.

### Task 8: the episode slice and the headless acceptance

- [ ] **Step 1: Slice:**

```bash
dart run tools/mcsm/bin/mcsm.dart slice s1 --episode=Minecraft101 \
  --out=/Volumes/external/mcsm-data/converted/s1 --views
```

Expected: about 19.6k assets, 0 failed, 17 `.fscene` files; record the counts. Save the command in `RESLICE_COMMAND.txt`.

- [ ] **Step 2: Headless test** `packages/mcsm_game/test/episode_m0_data_test.dart` (slicedata, slice `ep101`). From the treehouse seed (`boot(script: 'ForestTreehouse.lua')`), with the golden route, the ForestStage route steps (aim at `obj_signPostTeam5`, then at the reticle icon, then LMB) and the autopilot:
  - reaches `sliceEnded == 'adv_wilderness.scene'`, or the `SceneOpen` of it;
  - `api.coverage()` lists no unbound name called;
  - no `unsupported` log lines;
  - no chore-load problems;
  - after the transition, `obj_headDragon`'s `Scene: Start Visibility` is true and `light_char_skyFill`'s `Light Intensity` is 0.70.
- [ ] **Step 3: Fidelity:** the treehouse slice's capture is byte-identical, and `recording_data_test` passes.
- [ ] **Step 4: Memory:** `docs/memory/status-episode.md` plus its `CLAUDE.md` index line; commit.
