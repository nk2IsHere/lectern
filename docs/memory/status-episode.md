---
name: status-episode
description: Episode 1 — M0 done (episode slice, (name,scene) identity, player scene hosts, preload, music drift, prologue start); a new game plays TheEnd → treehouse → ForestStage → Wilderness in the player and headless; UI drawn from the game's assets; per-scene route agents work on Wilderness onward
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

## M0b/M0c and the overnight run (2026-10-14)

- **Player scene host (M0b):** `apps/mcsm_player/lib/src/app/scene_host.dart` (one flutter_scene Scene, look, binding, particles, world text per 3D scene, from that scene's entries) + `scene_hosts.dart` (preload on `ScenePreload`, show on the game's open, dispose closed; a preload survives one change). Capture of a new game renders TheEnd, treehouse, ForestStage and Wilderness (`captures/ep101-b`).
- **Game signals:** `ScenePreload` queues `GameSession.preloadRequests` (+ entry-dialog chores to the preloader); `SoundStartMusicDriftForSceneChange` → `musicDrift`; the audio bridge keys modules by entry and a drifting scene's music plays off the bottom.
- **Prologue start (R8):** `GameSession.bootEpisode(set)` = the menu's state, then ResetGame("<Episode - First Script>.lua") — TheEnd plays its 114 s exchange into the treehouse; the player starts episode slices there (`--start=episode|treehouse`). `bootDebugScene(set, script, logic:)` enters any scene as the shipped debug menu does (tools: `packages/mcsm_game/tool/episode_probe.dart --scene=`).
- **Episode route:** `apps/mcsm_player/tool/routes/ep101.json` (scene-relative steps: `{"scene": …, "at": …}`); `--start-at=scene:<adv_x>` fast-forwards to a scene's open (ruling: no persisted boundary snapshots yet).
- **Traced and implemented overnight** (reports in research/2026-10-14/): base-layer remap (Idle Agent Remap), animation-valued idles, CompressedPathBlockingValue walk paths, mirrored clips (slices carry skeleton mirror indices — ep101 resliced), FX Color + FX_PostColor post effects, combat/movement API, engine misc API (22 functions), save/load (death retry, checkpoints), dialog Sequence/Exit/Chore nodes, CameraGetScreenPosFromWorldPos.
- **UI from assets** (REPORT-ui-from-assets, REPORT-ui-traces): episode slices write a `.fscene` per UI scene; the player draws each active UI scene with its own camera over the 3D frame in exe order (layer, priority, activation), Screen-orientation Text2 in the game's fonts with the Text Background box; Render Layer → renderOrder (meshes and Text2), effDWA depth-writing alpha (ui_mask), S1's cursor (CursorSet), TextGetExtents measured (notification width), Lua-named chores' UI clips bound; Shader* texture overrides (button PC textures, inventory icons, keyboard prompts) with Lua-named .d3dtx sliced and A8 as black + alpha (reslice 3: 20,542 assets, 0 failed); empty "D3D Mesh" hides (no controller icons on PC); real-time GPU pacing at 2 frames in flight (was re-presenting 54 % of frames); the dialog sits above the subtitle (AgentRestore flushes its Location Info callbacks in the call). `--ui=overlay` keeps the placeholder. Not yet: Percent To Display/paging (long subtitles show page 0 only). `tool/play.sh` plays ep101 by default.
- **Play-test round 2 (2026-10-14):** pause menu works (AnimOrChore props reach Lua as handles, c741133; AgentDuplicate rewrites the copy's Location Info to its new parent; the player realizes runtime-created agents — SceneHost.syncRuntimeAgents, LookBinding.attachAgent, loadRuntimeAgent — and captures settle them); ui_overlay fade clears at scene change (0x497100 runtime-props release); WalkAnimator chore-valued forward (49b3e93) + slicer walks AnimOrChore key chores (reslice 5: 20,568 assets) — Petra's legs cycle; open: Petra's origin jump in cs_competition_21 (absoluteNode walk clip without targeted blocking), ui_overlay_textPaused box drawing in real time.
- **Perf (ForestStage):** gap p50 38.4 → 25.8 ms (deepVersion memo, per-entry set/view caches, own-agent binding filter, particle params version-gated, mixParts fast path); the rest needs phase C (sim isolate).
- **Captures** render every shot (no GPU pacing on capture hosts): multi-shot UI frames were stale before.
- **Treehouse capture reference:** `captures/m0b8` (2026-10-14: m0b7 plus the torch flicker and still-water idles, now that every agent with a WalkAnimator plays its base layers in the setup pass [EXE 0x6e0bd0]; earlier: `captures/m0b7` — frames identical to perfA-old/m0b6; events.jsonl = m0b6 plus the ui_subtitle_textScale chore at 0.03 s (the traced PropSet.set: a write equal to an inherited value creates the key and fires callbacks).
- **Routes:** chase merged (TownFairDestroyed → WildernessTile → NetherArrival, `routes/ep101_chase.json`; its data test needs DlgNodeGetChildNodes/DlgChoicesGetDisplayProps). The wilderness and townfair agents were stopped stuck (user, 2026-10-14); nether/temple not resumed.
- **Open:** the Wilderness free-walk stall (route + DlgNodeGetChildNodes/DlgChoicesGetDisplayProps), TownFair block, Nether/temple routes; real-time perf on the episode (median ~18.9 ms, ForestStage shadow pass ~11.6 ms); subtitle text sometimes stale in capture frames; Idle Face/Eyes randomisation (shifts the RNG); Talking/Talking Idle base layers.
- **Play-test round 3 (2026-10-14):**
  - **Idles:** base layers (idle/face/eyes) play for every agent whose props inherit `module_walk_animator.prop`, registered in setUpAgent with the WalkAnimator (0x6e0bd0 → SetAgent; no kind or skeleton test). This animates the fire/water/lava flipbooks, torch flicker, camera drifts and crowd idle managers, and the pig herd's group idle (pigs hold their herd, no snap or freeze).
  - **Pause menu:** a second pause no longer goes black. A chore binds to its remapped agent's scene (the menu clones), not the template scene the pause froze.
  - **Faithful, by trace:** Axel inside the creeper statue after a "Stay here" pick during reubenFlees_9's overhead shot (the cut's restore key never plays).
  - **God mode toggle** (panel).
  - **Reticle verbs:** DlgNodeGetChildNodes and DlgChoicesGetDisplayProps are bound (REPORT-dlgnodes Q2/Q3). The Wilderness `use_*` Choices give their verbs: the chicken bush "Search", the costume wing "Lift Wing", a progression gate. Still open: episode_chase's TownFairDestroyed route reopens WildernessTile (a death/reload on a route authored before the idle/RNG changes).
- **Combat round (2026-10-14 evening):**
  - **Released transient attach** keeps the world transform (first zombie, ad6171c; INFERRED, open trace in engine-api.md).
  - **Sequence eOne plays once** (the ElemInstance ctor's `dec eax`, 0x9712e2). The second wave's bg_backgroundZombies now plays bgZombieIdle_2, so Zombie02/03 fight instead of sliding along the far track and hiding. Saves made before this keep a Sequence `remaining` one too high.
  - **Hearts:** blended sets are drawn in set order, and Light Color Diffuse is applied.
  - **QTE arrow:** the `- Texture` swap is applied.

