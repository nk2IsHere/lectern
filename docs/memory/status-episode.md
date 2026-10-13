---
name: status-episode
description: Episode 1 M0a done — one Ep101 episode slice (17 3D scenes), agents are (name, scene) as in the exe, SkeletonPoseValue, headless treehouse → ForestStage → SceneOpen(adv_wilderness); M0b (player scene host, preload, music drift) next
type: project
---

As of 2026-10-14 (branch `sp4`). Spec: `docs/superpowers/specs/2026-10-13-episode-m0-design.md`. Plan: `docs/superpowers/plans/2026-10-13-episode-m0a-data-identity.md`. The user asked: "after the montage and last qte we should load next scene really and start working towards running the whole episode".

## M0a: done

- **Episode slice:** `mcsm slice s1 --episode=Minecraft101` (no `<scene>`) writes `slices/ep101`.
  - The 3D scenes come from `logic_game_locations.prop` "Script to Scene Map". The main scene comes from the set config's "Episode - First Script" (TheEnd → `adv_theEnd.scene`).
  - Every `ui_*`/`logic*` scene of the boot is added (72 UI, 1 logic).
  - `scenes[]` entries carry `kind` (`3d`/`ui`/`logic`) and `fscene`. There is one `scenes/<scene>.fscene` per 3D scene.
  - Result: 20,383 assets, 0 failed, 743 unresolved, 5.2 GB, 152 s. The command is in the slice's `RESLICE_COMMAND.txt`.
- **Per-scene bindings:**
  - Chores bind within their scene: the dialog's ("Dialog to Scene Map"), else `mChoreSceneFile` when it names a scene of the set, else the agent's own scene for prop-named chores.
  - An unknown scene binds every scene's agent of the name, and reports it when their skeletons differ.
  - Vias read `…@<agent>@<scene>`. Rigs key by (agent, scene).
  - Dialog script and visibility literals are closure roots.
- **Identity:**
  - `SliceIndex.agent(name, scene:)` resolves through `liveAgent` (the game's live agents) before first-wins.
  - Runtime property sets key `<agent>:<scene>` [EXE 0x4985e0, 0x55d910].
  - `AgentCreate` agents take their creating scene.
  - With the resolver set, a 3D agent whose scene isn't open is **nothing** by name (`Agent::Find` sees live agents only). Code that holds a `GameAgent` uses `session.propsOf(a)` / `entry:`, so two live agents of one name keep their own sets.
  - Single-scene slices are unchanged: the treehouse capture is byte-identical to `captures/perfA-old`.
- **SkeletonPoseValue** (chore bone poses: chest lids, levers, tentacles): `mcsm_chore` `SkeletonPoseControl`, an absolute kind-8 pose at the resource priority. Traced in `research/2026-10-13/REPORT-skeleton-pose-value.md`.
- **`CameraGetScreenPosFromWorldPos`** (0x7724d0) is bound; ForestStage's reticle occlusion test calls it.
- **Acceptance:** `packages/mcsm_game/test/episode_m0_data_test.dart` (slicedata, `$MCSM_EP101_SLICE`). From the treehouse seed, with the golden route, the signpost reticle steps and the autopilot:
  - adv_forestStage opens at 433 s and adv_wilderness at 826 s;
  - no unbound or unimplemented calls, no chore-load errors;
  - ForestStage reads its own keys (`obj_headDragon` visible, `light_char_skyFill` 0.70).

**Why:** the treehouse slice ended at SceneOpen(adv_forestStage); the episode needs every scene, each with its own data.

**How to apply:**
- Use the `ep101` slice for multi-scene work. Keep the treehouse slice for single-scene tests and captures.
- Open in the data:
  - 19 chores with `CompressedPathBlockingValue` still fail to load (the next blocker of this kind);
  - the `Usher` chores in the hall dialog name an agent that exists only in `adv_townFair` (reported, not bound across scenes).
  - Crowd idles the Lua remaps onto agents at run time (the announcer, generic fans) have no clips for those skeletons. They are pinned as known problems in the acceptance test.
  - The final review's deferred minors are listed below.
- **Deferred minors:**
  - name-keyed `AgentWorld`/`ChoreEngine` location and pose state is never forgotten;
  - each revisit adds key callbacks;
  - the `_qualified` key isn't cached;
  - `AgentCreate` tags the main scene in single-scene slices;
  - walk `bind()` treats menu scenes as always live.
- **Next: M0b** (player scene host per 3D scene, `ScenePreload` on the job pool, music drift), then **M0c** (base-layer remap, prologue start, boundary snapshots). See the spec's Plans section.
