# Episode 1 end to end: the scene chain, ForestStage, multi-scene slices, scene transitions and a milestone plan

**Tags**
- `[LOCAL]`: game data or our repo. Sources are the treehouse slice's `flows/`, `scripts/view/`, `json/prop/logic_game_locations.prop.json` and `json/prop/adv_*.prop.json`, plus the trial slices below.
- `[SIM]`: headless `GameSession` probes at 1/30 s ticks.
- `[EXE addr]`: only addresses already in `docs/formats/engine-api.md` or the research/2026-10-12/sp4d and 2026-10-13 reports. **Nothing new was disassembled.**
- `[INFERRED]`: deduced; the last step was not traced.

**Scratch:** `/Volumes/external/mcsm-data/research/2026-10-13/episode/`
- `mcsm_bin`: the current repo's `tools/mcsm`, compiled.
- **Trial slices:**
  - `fs/` (ForestStage alone, 3.1 GB);
  - `thfs/` (treehouse plus ForestStage, 3.6 GB);
  - `ep101/` (the whole episode, 5.0 GB, with 17 per-scene `.fscene` files written by the probe).
  - Their logs are `fs.log`, `thfs.log` and `ep101.log`.
  - **Delete these when done.**
- **The trial data was patched.** `strip_pose.py` removed the SkeletonPoseValue controls from 96 chore records in `fs/` and `thfs/`. The originals are kept as `*.json.orig`. Those two slices are no longer pristine.
- **Probes:**
  - `probe/transition.dart`: boots at the treehouse, or seeds the ForestStage entry, then runs the autopilot and default choices. Outputs: `probe/thfs/`, `probe/fs_direct/`.
  - `probe/route.dart`: the same, but reaches the signpost with real reticle input. Output: `probe/fs_route/`.
  - `probe/leak.dart`: compares shared agents' properties across the scene change.
  - `probe/perscene.dart`: writes per-scene `.fscene` files from a combined manifest.
  - `probe/chk.dart`: loads chores one by one.
- **Tables:**
  - `q1flows.py`, `q1owner.py`, `jumps.py` → `ep101_jumps.txt` (every jump, exit, checkpoint and Death node per dialog);
  - `q5sys.py`, `q5keys.py`: systems used per dialog;
  - `bound_names.txt`: the 422 names bound today.

## Headlines

1. **Ep101 has 17 scene scripts and 17 3D scenes**, plus three UI scenes the scene scripts add.
   - The authoritative script → scene map ships in `logic_game_locations.prop` ("Script to Scene Map"). Corrections to REPORT-sp4g:
     - the prologue scene is `adv_theEnd`;
     - the episode ends at NextTimeOn → `Game_EndEpisode("Menu","Menu_Main")`.
   - The TownFair block is a loop: Backstage → Hall → (optionally) Backstage redux → Hall again.
2. **Treehouse → ForestStage → SceneOpen(adv_wilderness) already plays continuously, headless, on the treehouse+ForestStage trial slice** [SIM].
   - The treehouse ends at 433.3 s. ForestStage is active in the same frame. The run ends at 814.97 s, taking 119 s of wall time.
   - No unbound engine name is called.
   - This took one scratch data patch, below.
3. **ForestStage has one hard blocker: a crash.**
   - `bg_forestStage_competition_blocker.chore` and `env_forestStage_cs_competition*` carry a `SkeletonPoseValue` control. `mcsm_chore` throws `control value type …` (`packages/mcsm_chore/lib/src/model.dart:55`), and the game then dies with "chore not in the slice".
   - **45 Ep101 chores** have this control. They are spread over 12 dialogs, including the prologue (`env_theEnd_cs_orderOfTheStone`).
   - Everything else in ForestStage already runs: six choice rounds, the free walk to signpost 5 by real reticle click, two building struggles, and the exit.
4. **The slicer can build the whole episode as one slice** [trial]:
   - **Result:** 19,595 assets, 0 failed, 479 unresolved, 111 s, 5.0 GB, 1.56 GB peak RSS.
   - **Per-scene `.fscene` files:** `buildSliceScene` writes all 17 from that one manifest in 40–160 ms each.
   - **Size versus single-scene slices:** each single-scene slice is already about 3.1 GB, because every `adv_*.prop` pulls in every Ep101 dialog, its chores and all 2,326 voice lines. Separate slices would come to roughly 17 × 3 GB.
5. **The real work for multi-scene is identity, not conversion.**
   - Many layers key agents by name only, first entry wins:
     - the slicer's chore and prop binding;
     - `SliceIndex.agent`;
     - the runtime property sets `agent-runtime:<name>` and `agent-scene:<name>`;
     - the look, particles, audio emitters and world text.
   - **Evidence [SIM]:** after the transition, ForestStage's `obj_headDragon` reads `Scene: Start Visibility` = false and `light_char_skyFill` reads `Light Intensity` 0.75. Those are the treehouse's values; ForestStage's own data says true and 0.70.
   - The exe keys runtime properties by `"<agent>:<scene>" Runtime Properties` [EXE 0x4985e0/0x55d910].
6. **The player needs a scene host.** Today it loads one `.fscene` at startup.
   - Loading the treehouse costs about 0.73–0.98 s to compose and 0.44–0.54 s to realize on the UI isolate (player logs).
   - The other scenes have 36–486 prefab GLBs (11–22 MB) and 0.2–6 MB of PNG each.
   - The game's own preload signal comes early: about 14 s before the treehouse's SceneOpen, and about 62 s before ForestStage's.

## Q1. The Ep101 scene chain

The script → scene map is `logic_game_locations.prop` "Script to Scene Map" [LOCAL]. Each scene's dialog and entry node come from `adv_<scene>.prop` (`Scene - Dialog`, `Scene - Dialog Node`) [LOCAL].

Exits work two ways [LOCAL, Game.lua]:
- **Start-node exit:** the start node's user prop `Game - Load Script On End` = X. `OnStartNode` (Game.lua:381) runs `ThreadStart(Game_PreloadScene, X, nil, id)`, which preloads, does `DlgWait`, then `Game_EndScene(X)`.
- **Script-node exit:** a script node calls `Game_EndScene("X")`, usually after an earlier `Game_PreloadScene("X")` node.

The step from the dialog's end to the next scene, in every row: `Game_EndScene` → `EndScene` → `LoadScript("X.lua")` → `SceneOpen(scene, X)`.

| # | Script | 3D scene | Dialog, entry node | Entry variations (script) | Chapter checkpoint | Exit → next |
|---|---|---|---|---|---|---|
| 0 | TheEnd | adv_theEnd | env_theEnd `cs_orderOfTheStone` | also `SceneAdd("ui_fryingPan")` | — | start-node exit `cs_orderOfTheStone` → ForestTreehouse |
| 1 | ForestTreehouse | adv_forestTreehouse | env_forestTreehouse `cs_treeHouse` | debug: Build Choice > 0 → `cs_resourceMontage` | `101_chapter1` | script node `Game_PreloadScene` then `Game_EndScene("ForestStage")` |
| 2 | ForestStage | adv_forestStage | env_forestStage `cs_teamChoice` | — | (`Checkpoint("cs_teamChoice")`) | start-node exit `cs_reubenFlees` → Wilderness |
| 3 | Wilderness | adv_wilderness | env_wilderness `cs_enterClearing` | debug: Told Reuben → `cs_combatBegins` | — | start-node exits `cs_petraArrives` and `cs_failSpiderStruggle` → WildernessMine |
| 4 | WildernessMine | adv_wildernessMine | env_wildernessMine `cs_tunnelPassage` | `SceneAdd("ui_openingCredits")`; `WildernessMine_EndDemo` if unlicensed | `101_chapter2` | start-node exit `cs_credits` → TownFair |
| 5 | TownFair | adv_townFair | env_townFair `cs_enderCon` | debug skip → `logic_stage` | `101_chapter3` | start-node exit `cs_chickenMayhem` → TownFairHallBackstage |
| 6 | TownFairHallBackstage | adv_townFairHallBackstage | env_townFairHallBackstage `cs_backstage` | — | — | `cs_escape` script node `Game_EndScene("TownFairHall")` |
| 7 | TownFairHall | adv_townFairHall | env_townFairHall `cs_kickedOut` | `OnLogicReady`: `2 - Went Back for Lukas` → `cs_returnWithLukas` | — | start-node exits: `cs_exitBackstage` (it writes `2 - Went Back for Lukas`) → Backstage again; `cs_theOrder` → TownFairDestroyed |
| 6b | TownFairHallBackstage, second visit | same scene | **env_townFairHallBackstage_redux** `cs_saveLukas` (set in `OnLogicReady`) | — | — | start-node exit `cs_escape` → TownFairHall (second visit, `cs_returnWithLukas`) |
| 8 | TownFairDestroyed | adv_townFairDestroyed | env_townFairDestroyed `cs_witherSucks` | — | — | start-node exit `cs_leaveTown` → WildernessTile |
| 9 | WildernessTile | adv_wildernessTile | env_wildernessTile `cs_theChase` | debug: Reached Tower → `cs_theTower`; sword texture from inventory | — | start-node exit `cs_bigChoice` → NetherArrival |
| 10 | NetherArrival | adv_theNetherArrival | env_theNetherArrival `cs_aboutPetra` | — | `101_chapter4` | script nodes `Game_PreloadScene` / `Game_EndScene("NetherTrain")` |
| 11 | NetherTrain | adv_theNetherTrainTile | env_theNetherTrainTile `cs_rollerCoaster` | — | — | start-node exit `cs_amblinMomentTM` → NetherStation |
| 12 | NetherStation | adv_theNetherStation | env_theNetherStation `cs_enterStation` | — | — | `cs_theOtherSide` preloads; `Game_EndScene("TempleHubNight")` |
| 13 | TempleHubNight | adv_templeHubNight | env_templeHubNight `cs_zombieAttack` | — | `101_chapter5` | start-node exit `cs_stayOrGo` → TempleHub |
| 14 | TempleHub | adv_templeHub | env_templeHub `cs_morning` | — | — | start-node exit `cs_templeEntrance` → TempleHubInterior |
| 15 | TempleHubInterior | adv_templeHubInterior | env_templeHubInterior `cs_enterTemple` | debug: Gave Lukas Cookie → `cs_mapRoom` | `101_chapter6` | start-node exit `cs_letsGo` → NextTimeOn |
| 16 | NextTimeOn | adv_nextTimeOnMC101 | env_nextTimeOn `cs_nextTimeOn` | plays `ui_nextTimeOn` and waits, then `SceneRemove` | — | `NextTimeOn_EndEpisode()` → `Menu_EndEpisode("Minecraft101")` + `Game_EndEpisode("Menu","Menu_Main")` → `SubProject_Switch` (menus, SP5) |

**3D vs UI** [LOCAL]:
- Every `adv_*` scene is a 3D game scene.
- **UI scenes added by scene scripts:** `ui_fryingPan` (4 agents, priority 100), `ui_openingCredits` (4, priority 600), `ui_nextTimeOn` (6, priority 110).
- **UI scenes added by Lua modules,** beyond the treehouse set:
  - `ui_main` (UI_AddButton);
  - `ui_combat` (CombatJesse.lua:478);
  - `ui_health`, `ui_death`, `ui_station`, `ui_dialogBox`, `ui_peek`, `ui_panicMeter`;
  - `ui_crafting` (Crafting.lua:2).
- All of these are in the Ep101 boot. `ui_pressAndHold` (Drag.lua) and `ui_navHelp_button` are not.
- `logic.scene` is re-added by Logic.lua:72 on every reset.

**The Ep101 dialog chores also contain** `env_theEndMansion_*` and `env_theNetherTransition_*` QTE chores. No dialog in the boot uses them [LOCAL: sp4g `ep101_qte.txt` against `flows/`].

## Q2. ForestStage (adv_forestStage, ForestStage.lua, env_forestStage)

`ForestStage.lua` is just `Game_NewScene` plus `Game_StartScene` (7 lines). The dialog has 202 nodes: 63 exchanges, 6 choices, 10 text nodes, and **no Sequence, Exit or Chore nodes** [LOCAL].

Times are from the seeded direct run `probe/fs_direct` [SIM]; the continuous run differs by under 2 s.

| # | Beat | Kind | Detail |
|---|---|---|---|
| 1 | `cs_teamChoice` (entry; `Checkpoint("cs_teamChoice")`) | cutscene + **timed 4-way choice** | `_6` (master cut "Aggressive Pass", 21 lines), then the team-name choice at 51.2 s (Nether Maniacs / Dead Enders / Order of the Pig / silence → `logic_game #cc27…` = 1/2/3). `Notification_ShowChoice` brings up `ui_notification`. The dialog ends at about 79.6 s. |
| 2 | **Free walk** at the stage | free walk, useables, NavCam triggers | Walk Boxes `adv_forestStage.wbox`. 44 useables: signposts 1–4 (one-liners), the chest, two posters, two rabble NPCs, sign text nodes. `trigger_cam_nav*` / `trigger_chore_cam_nav_booth5*`. **Progress = use `obj_signPostTeam5`** (start node `use_signPostTeam5`, CRC `01ece100…`) → jump to `cs_competition`. |
| 3 | `cs_competition` | three timed 4-way choices | Choices at 93.7, 127.4 and 174.5 s. The first choice's child branches on `1 - Build Choice`. The last postChoice → `cs_building`. |
| 4 | `cs_building` | choice + background dialog + **struggles** | Announcer shown; `Game_RunSceneDialog("bg_announcer")` (Lydia). Handshake choice (5 options) at 220.0 s. Crowd idle managers via `Walk Animation - Idle` writes. `Struggle_Enter("struggle_buildFireworks")` at 265 s, then by `1 - Build Choice` one of `struggle_buildCreeper` / `Enderman` / `Zombie` at 281 s, each with a rule wait on `Struggle - Complete`. Launcher and beacon visibility rules. |
| 5 | `cs_reubenFlees` (start node, `Load Script On End` = Wilderness) | choice → exit | Starts at 317.5 s; Game_PreloadScene runs here. Choice at 348.2 s: "Come on, help me find Reuben!" / "Stay here, save the machine!" (→ `#b582…` = true) / silence. `AchievementManager_Unlock("achievement_01")` in the postChoice is a no-op on GOG PC (`getid` returns nil, AchievementManager.lua:52–71). The instance ends → `Game_EndScene("Wilderness")` → SceneOpen(adv_wilderness) at 379.8 s. |

**What the probes showed** [SIM]:
- **Continuous run** (`probe/thfs`, golden route plus autopilot):
  - treehouse SceneOpen(adv_forestStage) at 433.30 s: all nine scenes closed, ForestStage activated, logic and UI re-added;
  - the four competition and handshake choices, the two struggles, and the end at 814.97 s, SceneOpen(adv_wilderness);
  - autopilot totals: 331 mashes, 14 QTE presses, 3 finishing moves.
- **Real input for the free walk** (`probe/fs_route`):
  - aim at `obj_signPostTeam5`, aim at `ui_reticle_icon1`, then LMB, posted at 81.4 s;
  - Jesse paths there, and `cs_competition_1` starts at 89.1 s (versus 79.6 s with a direct `Game_UseAgent`);
  - the route needs only those three steps (on top of the treehouse golden route).
- **Unbound names called on this path: none** (`api.coverage()`).
- **Log:** only the known boot ScriptErrors (connectedcontent `Create`, `ResourceSetEnabled CrowdPlay`).

**Systems this is the first scene to use:**
- 88 particle emitters (firework trails and explosions), not yet viewed;
- the announcer background dialog;
- choice notifications (`Notification_ShowChoice`, 18 calls);
- crowd idle-manager dummies.

The struggles, choices, free walk and triggers reuse what the treehouse already proved.

**Blockers and defects:**
1. **SkeletonPoseValue (crash).** Chore resources carry an embedded `Animation` whose values include `SkeletonPoseValue` (`mName` "SkeletonPose", `mBones` [{mName crc, mFlags 512}], samples of Transform with tangents). `Control.fromKeyframed` accepts only `KeyframedValue<T>`.
   - **Affected:** 45 Ep101 chores in theEnd, forestStage (2), wilderness (2), wildernessMine (2), townFair (2), the Backstage dialogs (13 plus 5 redux), townFairHall (2), wildernessTile (8), templeHub (1) and templeHubInterior (11).
   - The format and the exe's application of it still need tracing.
2. **Prop base-layer chores whose agent isn't `default`** (`runtime.dart:295` remaps only `default`).
   - The fair NPCs' `genericFemale_face_default.chore` addresses `GenericFemale`; the eyes chores are the same.
   - Fanboy and Fangirl's body idle `skM1_idle_genericMaleFair.chore` / `…FemaleFair.chore` likewise.
   - Result: 46 "drives no agent" warnings, with no idle or face on those NPCs.
   - [INFERRED] The exe remaps the chore's single agent to the owner. Not traced.
3. **Multi-scene identity** (Headline 5): ForestStage agents that share a treehouse name read the treehouse's scene props.
   - 50 names are shared; 31 have different scene keys: lights' colours and intensities, Location Info, dragon head/wings visibility and attachment to Reuben, Walk Animation idles.
4. **The player** never loads `adv_forestStage.fscene` (Q4).

## Q3. Slicing the episode

**How it works today:**
- `runSlice` (`tools/mcsm/lib/src/slice_job.dart:139`) walks one main scene plus `overlayScenes` and `addedScenes`.
- Added scenes' agents are tagged `scene` and are left out of the `.fscene` (`slice_scene.dart:41`).
- One `.fscene` is written, for the main scene (`slice_job.dart:972–981`).
- `SceneManager` (`packages/mcsm_game/lib/src/scenes.dart:205–236`) builds every scene from the manifest's `scenes` (with render priority) and the agents' `scene` tags. So an `adv_*` passed as an add-scene already opens correctly in the game (the continuous probe).

**Trials** [SIM]:

| Slice | Assets converted | Failed | Unresolved | Time | Disk | Agents |
|---|---|---|---|---|---|---|
| treehouse (current) | 10,768 | 0 | 17,421 (17,163 agents "runtime-only") | — | 3.1 GB | 287 own |
| ForestStage alone | 12,289 | 0 | 6,914 | 57 s | 3.1 GB | 358 own |
| treehouse + ForestStage (add-scene) | 13,309 | 0 | 6,492 | 62 s | 3.6 GB | 287 + 358 |
| **all 17 Ep101 scenes** + boot + 38 UI/logic scenes | **19,595** | **0** | **479** | **111 s** | **5.0 GB** | 5,110 3D + 314 UI/logic |

**The whole-episode slice:**
- **By kind:** 7,106 animations, 5,161 records, 2,862 meshes, 2,326 voice lines, 1,845 textures, 102 skeletons, 101 rigs, 37 particles, 23 flows, 13 probes.
- **On disk:** animations 1.7 GB, json 1.2 GB, audio 1.0 GB, textures 0.53 GB, meshes 0.5 GB.

**Per-scene `.fscene` from the combined manifest** (`probe/perscene.dart`: each scene's agents passed to the unchanged `buildSliceScene`) [SIM]:

| Scene | Nodes | Prefab GLBs | GLB size | PNG size | `.fscene` size |
|---|---|---|---|---|---|
| treehouse | 3,213 | 878 | 15.5 MB | 4.9 MB | 4.5 MB |
| ForestStage | 791 | 423 | 15.8 MB | 3.0 MB | 3.6 MB |
| WildernessTile | 1,148 | 162 | 18.9 MB | 1.8 MB | 4.9 MB |
| TownFairDestroyed | 895 | 295 | 21.5 MB | 5.0 MB | 5.3 MB |

The other scenes have 90–709 nodes and 36–486 prefab GLBs (11–21 MB).

**Defects the add-scene approximation exposes** (each needs a change):
1. **Prop-named bindings use only the main scene's agents.** The loop at `slice_walk.dart:510–555` iterates `rawAgents`, the main scene's agents only (`slice_walk.dart:325`). The thfs slice therefore lacks 160 outputs (80 clips) that the ForestStage slice has: generic NPC walks and idles, look-at additives, face moods. All added 3D scenes have this gap.
2. **`bind()` resolves chore agents with `byName`** (`slice_walk.dart:343`, first wins across all scenes). 21 agent names have different skeletons across Ep101 scenes: `GenericFemaleFair01…` is `skM1_genericFemale` in ForestStage but `skM1_genericFemaleFair` elsewhere, and `Narrator` has none in some scenes. Bindings should be scoped to the chore's scene: the chore's `mChoreSceneFile`, or the dialog → scene map in `logic_game_locations` "Dialog to Scene Map" [INFERRED as the right key].
3. `_clipsByAgent` (`slice_scene.dart:252`) keys clips by agent name only (`…@agent`).
4. **Closure roots:** dialog script and visibility literals are still not roots (sp4g gap 5: the wilderness lightswitch chore).

**Changes needed:**

`tools/mcsm` (`slice_command.dart`, `slice_job.dart`):
- A multi-scene mode, e.g. `--episode-scenes`, that takes the 3D scenes from "Script to Scene Map" rather than `--add-scenes`. Every 3D scene's agents are tagged (the main scene's too).
- Write `scenes/<scene>.fscene` per 3D scene: loop `buildSliceScene` over each scene's agents with `scene` = that scene (exactly what the probe did). Each manifest `scenes[]` entry gains `kind` (`3d` / `ui` / `logic`) and `fscene`.
- Add dialog literals to the roots.

`mcsm_convert` (`slice_walk.dart`, `slice_scene.dart`):
- per-scene prop bindings;
- scene-scoped `bind`;
- `via` carries the scene;
- the record path per scene (`slice_scene.dart:89` already uses `sceneName`).

Runtime (needed in any case):
- `SliceIndex` keeps per-scene agent tables (`slice_index.dart:129`, `agent()` at :283 is first-wins);
- `Runtime.agentSet` / `agentRuntimeSet` / `agentSceneSet` (`runtime.dart:111–134`) key by `<agent>:<scene>` and fill S from that scene's entry;
- `SceneManager._agentsOf` (`scenes.dart:235`) reads `Scene: Transient` from the scene's own entry;
- the `ChoreEngine` `slice.agent(n)` lookups (`engine.dart:213, 381–599`) go through the live agent (`SceneManager.findAgent`).

**How SceneOpen and SceneAdd find a scene's agents and `.fscene`:**
- **The game** looks the scene up by file name in the manifest's `scenes` and takes the agents tagged with it (the main scene's are untagged). Missing → `sliceEnded` (`session.dart:1623–1631`).
- **The player** (proposed) maps `scene_open` / `scene_close` events of a `kind: 3d` scene to `scenes/<stem>.fscene` from the manifest entry.

## Q4. Scene transitions

**What the exe does** (`docs/formats/engine-api.md` "Scenes" and "Boot and resets"; research/2026-10-12/sp4d REPORT-engine Q5, REPORT-boot):
- **`SceneOpen(name, fn, arg)`** fills a single pending slot; the last call wins [EXE 0x4a3590 / 0x73ccc0]. The processor (frame step 5) then:
  1. runs **`Scene_RemoveAll` 0x49bf00**: every active scene closes (UI and logic included) and every dialog stops without finished callbacks (`DlgExecutor_StopAll` 0x7c9d00);
  2. loads the new scene **synchronously**;
  3. `Scene_Activate` 0x4a32a0: agents created, inserted by render priority, then agent setup;
  4. runs the code `X()` as a thread, then `EngineOnSceneOpenFinished`.

  So the previous scene is unloaded completely.
- **`SceneAdd`** queues; the first code for a scene wins; re-adding an active scene re-runs its code. **`SceneRemove`** closes the scene but doesn't stop dialogs.
- **What a close does:** clears camera-change callbacks, runs `UpdateAll(0,0)`, destroys the agents and deletes transient AgentInfos [EXE 0x49bb10].
- **What a close leaves alone:**
  - ScriptThreads and input maps;
  - controllers (no explicit kill found: open);
  - the scene's hidden flag, which persists on the cached Scene.
- **`Game_EndScene` → `EndScene`** (Game.lua:385–402): pop navigate, UI input and reticle off, `RenderDelay(1)`, wait while paused, optional fade, **`SoundStartMusicDriftForSceneChange(scene)`**, `SceneHide(scene)`, `RenderDelay(10)`, `Script - Previous` = Current, then `LoadScript`.
  - The drift call sets flag +0x3c on that scene's music so it keeps playing through the close [EXE 0x773a80 → 0x7935f0; REPORT-pause-audio]. **We bind it as a no-op** (`api/rest.dart:677`).
- **`LoadScript`** pends a reset at the next ScriptManager update [EXE 0x7527d0, 0x51bfd0]:
  - `InputMapperDeactivateAll()`, every thread killed, `lua_close`;
  - a new state: `_engine.lua`, `_system.lua`, `loaded` = false;
  - then the script, which calls SceneOpen.
- **`Game_NewScene`** (Game.lua:403–479):
  1. hides the scene; pushes the camera; adds the FX scene if any; two yields;
  2. **`mbLoadedGame = (script == Script - Current)`**, which picks the checkpoint path;
  3. does `Preload_Dialog(entry dialog, node, …, block = true)` → `DlgPreload` [EXE 0x7160c0, resource-only].
- **`Game_StartScene`** (Game.lua:480–516): un-hides, pushes navigate, runs the entry dialog, and sets `bEntered<Script>`.
- **The preload signals:**
  - **`Game_PreloadScene(next, timeNeeded, instanceID)`** (Game.lua:749–764): checks `ResourceExists(next.lua)`, looks up "Script to Scene Map", then calls `Preload_Scene(scene, timeNeeded)`. With an instance ID it then does `DlgWait` → `Game_EndScene`.
  - **`Preload_Scene`** (Preload.lua:46–64): with `timeNeeded` nil it uses the current dialog controller's remaining time, then calls `ScenePreload(scene, t, sceneNeeded, block)`.
  - **`ScenePreload`** [EXE 0x73c750] is resource-only and returns nothing; one branch loads the scene synchronously.
  - The exe's preload package also queues FMOD event sample data with a time window [EXE 0x5817a0 → `QueueSoundEventDataForPreload`; REPORT-audio-loading §2].
  - Every `adv_*` scene agent has `Scene Preloadable` = true [LOCAL; semantics not traced].
  - **Lead times measured** [SIM]: treehouse about 14 s (the script node after `cs_resourceMontage_16` → SceneOpen at 433.3 s); ForestStage about 62 s (`cs_reubenFlees` start at 317.5 s → 379.8 s).

**What persists across a scene change:**

| State | Exe | Ours today |
|---|---|---|
| Lua state, threads, input maps | reset by LoadScript | same (`session.dart:1193–1260`) |
| Agents' runtime property sets (logic, inventory = `logic_inventory`, `Script - Current/Previous`, `bEntered*`) | persist, keyed **`"<agent>:<scene>"`** [EXE 0x55d910]; cleared only by ResetGame | persist, but **keyed by name**, so same-named agents in different scenes share R and S (Q2, defect 3) |
| Dialog runtime state (instance ids, node execution counts) | reset only by ResetGame [EXE 0x55a710] | persists (only `_processResetGame` clears it); this matters for the TownFairHall and Backstage revisits |
| Prefs, save bundles, QTE failure count | process-level | same (save is a stub) |
| Scene hidden flags | persist on the cached Scene | persist (`GameScene.hidden`) |
| Transient AgentInfos | deleted at close | same |
| Music across the change | drift flag keeps it playing | not modelled (no-op) |
| Controllers | not killed on close (open item) | not killed |

**What our GameSession does today:** a SceneOpen of a scene that is in the slice runs exactly the processor above:
- `SceneManager.process` (`scenes.dart:313–347`): `removeAll` → `_activate` → scene code → `EngineOnSceneOpenFinished`;
- then Logic.lua, UI.lua and the others re-add `logic` and the UI scenes.

The continuous probe proves this end to end. The gaps:
- `ScenePreload` is a no-op (`api/misc.dart:68`), although perf plan B wanted it to feed the preloader;
- `DlgPreload` feeds `Preloader.dialog`;
- the music drift is a no-op.

**What the player must do:**
1. **A scene host that replaces the one-shot `loadSlice(a.scenePath)`** (`apps/mcsm_player/lib/src/app/session.dart:114`):
   - per 3D scene, a root `Node`, `SceneBinding`, `LookBinding`, `ParticleBinding`, `WorldTextBinding`, and its audio emitters;
   - on the game's `scene_close` of a 3D scene: remove the root and dispose its bindings;
   - on `scene_open`: mount the preloaded root and bind it.
   - Each binding today enumerates `runtime.slice.agents` once:
     - `session.dart:204`;
     - `particles.dart:29`;
     - `world_text.dart:29`;
     - audio `bridge.dart:41`;
     - `SceneLook.read`, which takes the first scene agent (`scene_look.dart:76`), and `readLights`, which filters on `scene == null` (`scene_look.dart:277`).

     All of these become per-scene. The probe set is per scene too: `ProbeSet.load` with that scene's `LightEnv Probe Data`.
2. **Preload on the game's own signal:** a `ScenePreload(scene)` binding feeds a scene loader that:
   - composes the `.fscene` (GLB parse; `composeSceneAsync` / `glbDocument` in `mcsm_slice_scene/lib/src/load.dart:105–165`) on the `mcsm_jobs` pool, at most one background worker per the perf-B lesson;
   - realizes on the UI isolate in budgeted slices across frames (realize is about 0.45–0.54 s for the treehouse);
   - prefetches the entry dialog's chores (`Preloader.dialog` on `Scene - Dialog` / `Node`) and its audio sample data.
3. **If the scene isn't ready at SceneOpen,** hold the last frame inside the existing black window (the fade, `SceneHide` + `RenderDelay(10)`, hidden until `Game_StartScene`). The exe itself loads synchronously there when it hasn't preloaded.
4. **Model the music drift** (orphan the closing scene's music tracks) in `mcsm_audio`.

## Q5. Milestones and test strategy

**Order** (fidelity first; each milestone ends at a SceneOpen):

**M0 — multi-scene foundation.** Accept: treehouse → ForestStage → `slice_end` at adv_wilderness, continuous in the player in real time and in capture, plus a TheEnd → treehouse run from the menu path.
- **SkeletonPoseValue** in `mcsm_chore`; the exe's pose-control application needs tracing. 45 chores; it crashes ForestStage and TheEnd.
- **Scene-qualified agent identity** across SliceIndex, Runtime props, ChoreEngine, `_agentsOf`, look, particles, audio and world text.
- **Slicer:** multi-scene mode, per-scene `.fscene` files and bindings, dialog literal roots.
- **Player scene host:** preload via `ScenePreload`, the music drift.
- **The non-`default` base-layer remap** (fair NPCs).
- **TheEnd prologue first.** It is the simplest transition: one 114 s exchange plus `ui_fryingPan`. It gives a faithful episode start through `SubProject_Switch` / `ResetGame("TheEnd.lua")`.
- **ForestStage polish:** fireworks particles, crowd idles, the signpost route.

**M1 — Wilderness** (REPORT-sp4g):
- combat (`AgentTurnTowards`, `AgentFacePos`, `PathAgentFaceAgent`, `PhysicsMoveAgentToByTime`, `ChoreGetBlockingKeysTable`, `ControllerFadeIn` unbound; `AgentCollide` with runtime hurt boxes);
- **dialog Sequence nodes** (7) and **Exit in mode 1** (2): both unsupported in `mcsm_flow` (`node_instances.dart:71, 107`);
- chored movement, the station, Peek;
- **Death → LoadGame**: `LoadGame`, `BundleGetResources`, `ResourceCopy/Delete/GetNames`, `Unload` and `SymbolToString` are unbound; `SaveGameToBundle` is a stub.

**M2 — WildernessMine:** crafting (`Crafting_*` ×40; `MeshGetDiffuseTexture` unbound; `ui_crafting`), Peek ×3, stations ×2, light combat, opening credits (`ui_openingCredits`; `ChoreSetLength` unbound, Credits.lua:38). Chapter 2.

**M3 — the TownFair block:**
- TownFair: 517 nodes, 23 choices, 5 Sequence and 5 **Chore** nodes (unsupported), Direct Control, agent-prompt QTEs (`amb_blockJump`: `obj_blockSlime`, the glass chicken machine; the reticle must select the agent), 20 triggers, crafting.
- Backstage and redux: QTE failure dialogs, Peek.
- Hall: a struggle, chored movement, a Sequence.
- **Revisits** test persistent per-scene runtime props and dialog execution counts.

**M4 — TownFairDestroyed and WildernessTile:**
- **chase / free-run** (`Chase_InitializeFreerun`, `QTE - Player Movement Script`, the `*_ChorePlayFreerun` scrollers);
- 7 `Death()` paths;
- marker QTEs ×18, agent prompts (`obj_logicalTentacle`), 3 Sequence nodes, 2 Exit nodes.

**M5 — the Nether:**
- NetherArrival: QTE failure dialogs. Chapter 4.
- NetherTrain: ghast fireball combat (CombatGhastAI; `PhysicsMoveAgentToBySpeed` and `PhysicsStopMovingAgent` unbound), `Dialog_TransitionToTime` deflects, deaths, the `obj_logicalSwitch` agent prompt.
- NetherStation: chored movement.

**M6 — the temple:**
- TempleHubNight: zombie combat, struggles, death. Chapter 5.
- TempleHub: chored-movement climb.
- TempleHubInterior: crafting, Peek, the switch puzzle, death, a Sequence, 11 pose chores. Chapter 6.
- NextTimeOn → `Menu_EndEpisode`: four unbound log and render calls (`ForceEventLogFlushPage`, `GetSessionEventLogName`, `ProcessLogsForUpload`, `RenderGetDeviceResolution`), then the menu (SP5).

**Cross-cutting:**
- **Save/LoadGame** (from M1 on: death retry and chapter checkpoints);
- the **agent-prompt autopilot**: aim the reticle at the agent, then LMB;
- **timed presses are Ep102 only.**

**Test and entry strategy:**
1. **Boundary snapshots instead of hand seeds.**
   - A LoadScript rebuilds the whole Lua state, so the complete entry state of scene N is what crosses the boundary:
     - all runtime property sets (by `<agent>:<scene>`);
     - prefs, bundles, dialog runtime state, the RNG and the clock.
   - Record these from one continuous golden run at each `SceneOpen`, and add `--start-at=scene:<adv_x>`. The entry state is produced by the game's own Lua, not hand-written like `seedSliceEntry` (`session.dart:1330`).
   - Keep presets for choice permutations: friends/alone (`#b582`), Told Reuben to Run, Went Back for Lukas.
2. **The shipped debug-menu entries** (`Script - Previous` = "DebugMenu", e.g. Wilderness Combat, Reached Tower, Gave Lukas Cookie), for unit-style tests of the hard beats.
3. **Golden routes per scene:** input scripts with `on: choices` and `aim` / click steps, plus the autopilot, run in fast-forward. ForestStage's route is three steps. One continuous episode route chains them.
4. **Checkpoint and chapter entry** (`Checkpoint(node, "101_chapterN")` in treehouse, WildernessMine, TownFair, NetherArrival, TempleHubNight, TempleHubInterior) once LoadGame exists.
5. **Acceptance per scene:**
   - `slice_end` / SceneOpen of the next scene;
   - no unbound-called names;
   - no "unsupported node" lines;
   - the event log matches a CrossOver oracle trace where available.

## Confidence and open items

**High:**
- the scene chain and exits (shipped map plus dialogs);
- ForestStage plays through, and continuously after the treehouse [SIM];
- the trial slice numbers;
- the SkeletonPoseValue crash and its 45 chores;
- the name-keyed identity leak [SIM, values compared].

**Open:**
- SkeletonPoseValue semantics in the exe;
- the base-layer chore remap rule for non-`default` agents;
- whether controllers survive a scene close;
- `ScenePreload`'s `sceneNeeded` / `block` arguments and `Scene Preloadable`;
- the per-scene clip count once bindings are fixed (the ep101 trial under-counts; thfs alone lost 80 clips);
- the music drift with our audio graph.
