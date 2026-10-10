# SP3 scenario research: what happens when the treehouse plays (S1 Ep101 `adv_forestTreehouse`)

Research subagent report, saved by the executor (subagents can't write report files). Game-derived dumps are off-repo in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/scenario/`.

## Summary

- **How the treehouse is entered [LOCAL].** This was an open item in `lua-api.md` and is now traced:
  - EpisodeBoot runs `LoadScript(SubProject_GetEpisodeFirstScript())`. The Ep101 config prop `Minecraft101.prop` sets `Episode - First Script` = **"TheEnd"**, the narrated Order of the Stone prologue.
  - The prologue dialog's start node `cs_orderOfTheStone` has the user prop `Game - Load Script On End` = **"ForestTreehouse"**.
  - `Game.OnStartNode` sees that prop and calls `ThreadStart(Game_PreloadScene, ...)`. That thread waits for the prologue dialog with `DlgWait`, then calls `Game_EndScene("ForestTreehouse")`.
  - `Game_EndScene` loads `ForestTreehouse.lua`, which calls `SceneOpen("adv_forestTreehouse", "ForestTreehouse")`.
- **The treehouse:** `Game_NewScene` and then `Game_StartScene` lead to `Dialog_Run(env_forestTreehouse.dlog, "cs_treeHouse")`.
- **The opening, up to the first player choice:**
  1. a slot-1 "blocker" idle chore;
  2. a non-blocking checkpoint;
  3. one 13.45 s performance chore, `env_forestTreehouse_cs_treeHouse_1.chore`;
  4. a tutorial popup;
  5. the first **Choices** node: 3 choices plus the timeout default "...".
- **After a Choices node [LOCAL data + script evidence; engine scheduling INF]:**
  - The dialog goes on: it plays an "Idle" Exchange (7.00 s), then blocks on `Wait(indefinitely)`.
  - `GameDialog.lua` sets the **choice timer = the time left on that Exchange's controller**.
  - A choice runs its own chain, then the post-choice chain: an `Idle 'Killer'` node, then `Jump` with class 3 ("to node after parent wait node").
- **Engine calls:** the opening calls about **97 engine C functions** from script. The heavy lifting happens inside the engine, and that is what SP3/SP4 must rebuild: the dialog executor (DlgRun), chore playback, voice and lipsync, subtitles, and the sound event model.
- **A big fidelity risk for SP3's input [LOCAL evidence + INF model]:** SP1/SP2 resolve file names to the **global winner across all episodes**, but Ep101 boots with only its own episode sets.
  - Under an Ep101-only mount model, **957 of the slice's 2,742 files come from a different archive**.
  - **561** of those differ in size. Examples: `skM1_jesse.prop` is 1,581 B (Ep108) vs 1,319 B (Ep101), and `OLIVIA.style` differs too.
  - **74** slice files have no Ep101-active copy at all; 42 of them exist only in later episodes.
  - Proof that it matters: `env_theEnd.dlog` exists in Ep101 (2,194 B, start `cs_orderOfTheStone`) and in Ep103 (60,827 B, other content). The global winner is Ep103's, which would break Ep101's entry.
- **Other gaps:**
  - `.style` StyleGuide data (93 files; ActingPalette classes) isn't converted. Chores drive `Style Idle` / `Style Guide` tracks: 49 each across the opening chores.
  - Look-at targets and lighting tracks aren't handled yet.

## Scene flow and opening sequence

### Entry chain (Ep101 new game) [LOCAL unless marked]

1. **EpisodeBoot.lua.** In a non-debug build it calls `LoadScript(SubProject_GetEpisodeFirstScript() .. ".lua")`. `Minecraft101.prop` (parent `Episode.prop`) sets `Episode - First Script` = "TheEnd"; the key CRC `da2e90ab4ce2f0c6` is verified.
2. **TheEnd.lua, Ep101 copy** (`minecraft101/scripts/theend.lua`).
   - It calls `SceneOpen("adv_theEnd","TheEnd")` and `SceneAdd("ui_fryingPan")`.
   - `TheEnd()` then runs `Game_NewScene` → `Navigate_Enable(false)` → `Game_StartScene`.
   - Note: the global winner `TheEnd.lua` is the Ep103 copy (`adv_theEnd103`).
3. **The prologue dialog.** `adv_theEnd.prop` sets `Scene - Dialog Node` = `cs_orderOfTheStone`, so the dialog is the Ep101 copy of `env_theEnd.dlog`, starting at `cs_orderOfTheStone`.
   - The chain: a Script node `Checkpoint("cs_orderOfTheStone")`, then one Exchange, `env_theEnd_cs_orderOfTheStone_2.chore` (114.1 s, NARRATOR lines).
   - The Start node's user prop `Game - Load Script On End` = "ForestTreehouse".
4. **`Game.OnStartNode`** is registered on `Callback_DialogOnStartNodeBegin`. It reads that prop and calls `ThreadStart(Game_PreloadScene, script, nil, instanceID)`. That thread:
   - looks the scene up in the "Script to Scene Map" and, if it's there, calls `Preload_Scene` (`ScenePreload`);
   - calls `DlgWait(instanceID)`;
   - calls `Game_EndScene("ForestTreehouse")`.
5. **`Game_EndScene` → `EndScene(nil)`**, in order:
   - `Game_PopMode(eModeNavigate)`, `UI_EnableInput(false)`, `Reticle_Enable(false)`, `CursorHide(true)`, `RenderDelay(1)`, `Yield`, then waits while paused;
   - `SoundStartMusicDriftForSceneChange(scene)`, `SceneHide(oldScene,true)`, `RenderDelay(10)`;
   - sets `logic_script["Script - Previous"]` to `Script - Current`;
   - `LoadScript("ForestTreehouse.lua")`.

   There's no fade-out (`bFadeOut` is nil).
6. **ForestTreehouse.lua, main chunk:** defines the global `ForestTreehouse()` and calls `SceneOpen("adv_forestTreehouse","ForestTreehouse")`.
   - [INF, strong] The engine loads the scene, then calls the global function named in argument 2. No script calls `ForestTreehouse()`, and `GameDialog.lua` uses the same pattern (`SceneAdd("ui_dialog","Dialog_Init")`).
7. **`ForestTreehouse()`** calls `Game_NewScene(kScene,kScript)`, then `Game_StartScene()`. In between, debug-only branches (`Game_GetDebug`) can jump to `cs_resourceMontage` or run `logic_freeWalk`.
8. **`Game_NewScene`.** The treehouse's prop values come from `adv_forestTreehouse.prop` → `scene.prop`; the key CRCs are verified.
   - `SceneHide(scene,true)`, then `Callback_OnGameSceneOpen:Run`. Its handlers:
     - Notification preloads `ui_notification`;
     - Navigate calls `DirectControl_Init`;
     - Reticle, QTE and InteractiveTimer also run.
   - **Camera:** `Scene - Camera` is "" in `scene.prop`, so `mSceneCam = SceneGetCamera(scene)`, and the camera's name is written back to the prop.
   - **Unset props:** `Scene - FX Scene` is "", and `Scene - Chore` and `Scene - Rules` are null, so none of those run.
   - Loads `character.prop`, `speaker.prop`, `ui_scene.prop` and `useable.prop`, yields twice, then registers key callbacks.
   - `mbLoadedGame = (logic_script["Script - Current"] == "ForestTreehouse")`, which is false on a new game.
   - **`OnSetPlayer("Jesse")`** (`Scene - Player` = "Jesse" in `scene.prop`): calls `AgentSetSelectable(Jesse,false)`, then `Callback_OnSetPlayer`. Its handlers:
     - Camera.lua: `SceneAddOnCameraChangeCallback`, `Camera_OnChange(initial cam)`, `Camera_SetDefaultTarget`;
     - Navigate: `Navigate_Enable(true)`, `DirectControl_SetAgent`;
     - Episode101: nothing here.
   - `Preload_Dialog(env_forestTreehouse.dlog, "cs_treeHouse", 0, nil, 0, false, true)` → `DlgPreload`, which blocks.
9. **`Game_StartScene`**, in order:
   - `SceneHide(scene,false)` (no fade-in), `Pause(false,true)`;
   - `Game_PushMode(eModeNavigate)`, `UI_EnableInput(true)`, `Reticle_Enable(true)`;
   - `Dialog_Run(dlog,"cs_treeHouse",false)` → `DlgIsObjVisible` + `DlgRun`;
   - `ThreadStart(SetLocationEntered)`, which after 2 yields calls `LogicSet("bEnteredForestTreehouse", true)`.
10. **Dialog begin:** an engine callback runs `Dialog_OnBegin`.
    - `Dialog - Mode` isn't set on `cs_treeHouse`, so it's `eDialogMode.None`, which takes the **cutscene** branch.
    - `Dialog_StopAmbient` → `Game_PushMode(eModeCutscene)`.
    - `SetMode` leaves Navigate: navigate and virtual-stick input off, `UI_Activate(false)`, reticle selection off, `Inventory_Hide`, `Drag_Enable(false)`.
    - Then `Callback_CutsceneOnBegin`.
    - Each Exchange begin calls `OnDialogChore`, which binds the chore controller to the game scene (`ControllerSetScene`). The `cs_*` chores declare `mChoreSceneFile` = `logic.scene`.

### Opening node chain `cs_treeHouse`, up to the first choice [LOCAL: dlog/chore JSON]

1. **Idle 'blocker'** → `bg_forestTreehouse_treeHouse_blocker.chore` in idle slot 1 (21.97 s).
   - `mOverrideOptionTime`/`Style` = 1, meaning "use defaults", so the 0.25 s / style-4 override isn't used.
   - It places Olivia and Jesse with absoluteNode transforms.
   - It places all the conversation cameras, `cam_{jesse,olivia}_{CU,MED,OTS}`, with their lenses.
   - It also plays `*_lookAtsOff` and Jesse's idle anim.
2. **Script 'checkpoint':** `Checkpoint("cs_treeHouse","101_chapter1")`, non-blocking, diesOff. It runs in a thread: `Yield` → `SaveLoad_Checkpoint` → sets the chapter and the checkpoint dialog/node on `logic_saveload` → `SaveMe("checkpoint", true)`.
3. **Exchange** → `env_forestTreehouse_cs_treeHouse_1.chore`: 13.45 s, priority 9900, 25 agents, 139 resources (62 anm, 39 nested chores, 3 LanguageRes, 35 agent-property tracks, 9 SoundEventData). Timeline, in seconds:

   | Time | What happens |
   |---|---|
   | 0.0–3.8 | Jesse's `hitArmorStandA`/`B` chores (armor stand and sword react). |
   | from −0.228 | Camera `cam_cutsceneChore` is animated by an absoluteNode track. |
   | 0.05–0.38 | Ambience comes on via `obj_pumpkinForestTreehouseA`: `Sound Ambience - Definition` = `forestStage.ambience`, plus volume keys. |
   | 2.0 | `Active Camera` key. Style tracks start: Jesse `HappyA`/`StandA`, Olivia `ConfusedA`/`StandA`. The idle chore `skM1_idle_mineCraftGMHoldSwordOpen` runs 2.0–13.97. |
   | 2.25–8.26 | Snapshot "SFX Mix EQ High" is active. |
   | from 2.34 | Sword/wood-hit SFX and Jesse's attack grunts (one-shots, resolved through `event_symbols.json`). |
   | 3.03 | `obj_redstonePile` becomes visible. |
   | 3.54–4.10 | Music starts (`event:/Music/101/mus_autoChickenFarm`, looping), along with the reverb snapshot `snapshot:/101 Reverbs/jesseTreehouse`. |
   | 4.10 | Lens to 70 mm. |
   | 6.0 / 10.3 / 10.6 | Light color/intensity/dimmer keys on the character light rig. |
   | 6.03–13.45 | Olivia's line **367345665** (the "would you rather…" question), with voice and lipsync (`animations/skM1_olivia/367345665.glb`) and `LangRes Volume` 1.4. Alongside it: body anims (walk-to-stand, hand-on-hip, turnR90) and mood chores (`toSternA`, `toHappyA`, `toConfusedA`, `toSarcasticA`). |
   | 6.39 | Wooden sword becomes visible. |
   | 8.27 | Cut to `cam_olivia_OTS`, lens to 85 mm. |
   | 8.68–9.06 | Ambience emitter `AMB_IntJesseTreehouse` on. |
   | 9.06 | Reuben `Runtime: Visible` = false. The key that shows him again, at 15.98, lies past the chore's end. |

   **Disabled resources the runtime must skip:**
   - two NARRATOR lines (367346012, 367346032): the Exchange lists them, but their chore LanguageRes have `mbEnabled=false`;
   - `ui_overlay_fadeIn`;
   - three Jesse sword chores/anims.
4. **Script:** `Notification_ShowTutorial("tut_dialogTimer", 1.0, 6)`, non-blocking. It adds `ui_notification`, waits 1 s, points the text agent at the dialog text node `tut_dialogTimer`, plays the show chore, and hides after 6 s.
5. **Choices (the first player choice).**
   - The node has no timer or delay user props. `Dialog_OnChoicesNode` → engine "choices available" → `Dialog_OnChoicesAvailable`. `DlgGetChoices` returns 4:

     | Choice | Line (landb) | Leads to |
     |---|---|---|
     | 0 | 367345863 ("Huh?") | `cs_treeHouse_4` |
     | 1 | 367345860 | `cs_treeHouse_2` |
     | 2 | 367345862 | `cs_treeHouse_3` |
     | 3, `Choice - Default` = true, shown as "..." | — | `cs_treeHouse_5` |

   - **UI:** it pushes `eModeDialog` and plays the `ui_dialog_*Show` chores, then the timer chores.
   - **Meanwhile the main chain continues:** **Exchange 'Idle'** → `cs_treeHouse_6` (7.00 s; Olivia's lines 367345666 at 0.75 s and 367345667 at 4.59 s), then **Wait** (`DlgConditionTime`, `mDurationClass` 2 = indefinitely).
   - **Timer:** `mTimerLength = ControllerGetLength(c) − ControllerGetTime(c)` of that Exchange. The `ui_dialog_timer` chore is time-scaled to that length; when it ends, `Dialog_ActivateDefaultChoice(false, true)` fires.
   - **`ActivateChoice` on a pick:**
     - kills the timer;
     - if the current subtitle belongs to this dialog and the choice isn't `Choice - Interrupt`, waits for that line to end;
     - the default choice gets `mbDelay`, so it waits while the idle Exchange is still playing;
     - then `Dialog_StopAmbient` → `DlgSelectChoice(id, choice["Choice ID"])`.
   - **After the pick:** the choice chain plays (e.g. `cs_treeHouse_2`, 16.09 s). Then the post-choice chain: Idle 'Killer' (a null chore in slot 1, which clears the blocker) → Jump (class 3, behaviour 1). Execution resumes after the Wait, at Exchange `cs_treeHouse_7` (26.10 s).

### Rest of the scene (structure)

- **Choices 2 and 3:**
  - Idle `blocker02`, tutorial `tut_silence`, then the second Choices node: the Reuben choice.
  - Its choice chains end in Logic nodes that set `logic_game["1 - Reuben Choice"]` = 1/2/3. The key name is resolved: CRC `5c2f62fae7369974`.
  - One branch has a Conditional with `vis-lua: not PlayerChoice_IsFemale()`.
  - Then the 'Idle' exchange, Wait, `cs_treeHouse_9`, and the third Choices node, with pre-choice Idle `blocker03` and `Notification_ShowChoice("choice_olivia", …)`. Its post-choice chain jumps by name to `cs_dragonCostume`.
- **`cs_dragonCostume`:** two Choices nodes, a Conditional on `1 - Reuben Choice` (==1 / ==3), then a Jump to `logic_freeWalk`.
- **`logic_freeWalk`** (`Dialog - Mode` = Background):
  - A Logic node sets `Game Selectable` = true on the chests, armor stand, banners and Reuben, and sets an inventory key.
  - Tutorials `tut_navigation` and `tut_walkFast` show.
  - Free walk starts here (walkboxes, navigation). The `use_*` start nodes are the interactions.
- **Later:** struggle/montage start nodes (`Struggle_Enter`/`Struggle_Exit`, `CameraActivate`, `Game_PreloadScene("ForestStage")`) lead to the Script node 'End Scene', `Game_EndScene("ForestStage")`.

## Dialog graph census (`env_forestTreehouse.dlog`, 289 nodes)

| Kind | Count | Notes |
|---|---|---|
| Exchange | 89 | 61 with lines (222 line entries, all `mType` 1), 28 chore-only; all have `mhChore`; base flags 0/2/6 (meaning of flag 4 unknown) |
| Start | 47 | 25 have `Dialog - Mode` (Ambient/Background/Cutscene; unset = None = cutscene); 1 has a vis-rule |
| Script | 47 | 39 non-blocking, 8 blocking, 0 onRetire. Calls: `Struggle_Exit` 13, `Notification_ShowChoice` 12, `Struggle_Enter` 9, `CameraActivate` 8, `RenderDelay` 7, `Yield` 7, `Notification_ShowTutorial` 3, `Dialog_StopBackground` 3, `Navigate_Enable` 2; `Checkpoint`, `Wait`, `Game_PreloadScene`, `Game_EndScene`, `PlayerChoice_SetSFXGender` 1 each |
| Logic | 38 | Actions set props on `logic_game` (8), `qte_montage` (8), `logic_inventory` (4), Reuben/objects (`Game Selectable`), `cam_nav_treeHouse` and UI icons; 3 have vis-lua |
| Jump | 27 | By name: class 1 / behaviour 1 (20) and class 1 / behaviour 2, jump+return (2). Class 3 / behaviour 1, after parent Wait (5) |
| Idle | 13 | All slot 1: 7 with a chore (`blocker*`), 6 null ("Killer") |
| Choices | 8 | Children: 32 `DlgChoice` (all `DlgConditionInput`; 24 `Choice Display Text`, 8 `Choice - Default`), 8 pre, 8 post |
| Wait | 8 | All `DlgConditionTime` class 2 (indefinitely) |
| Text | 5 | Chain context 3 (data) |
| Marker / Notes / Conditional | 3 / 2 / 2 | 4 conditional cases: 2 vis-rule on `logic_game`, 1 vis-lua |
| Folders | 6 | Holding 50 children |

**Enums** [SRC TTL `Dialog.h`]:

| Enum | Values |
|---|---|
| JumpTargetClass | 1 name, 2 parent, 3 after-parent-wait |
| JumpBehaviour | 1 jump, 2 jump+return, 3 return |
| DurationClass | 1 timed, 2 indefinitely |
| Idle OverrideOption | 1 defaults, 2 override |
| ChainContext | 1 unspecified, 2 action, 3 data |

**What the opening uses:**
- Up to the first choice: Start, Idle (with a chore), 2 Script nodes, an Exchange, Choices (Input conditions, Display Text, Default), and the concurrent 'Idle' Exchange plus Wait.
- Resolving that choice adds the choice's Exchange, the post-choice Idle-null and a class-3 Jump.

**How things attach [LOCAL]:**

| Item | Where it comes from |
|---|---|
| Lines | Exchange `mEntries` → DlgLineCollection langid; timing and voice come from the chore's LanguageRes resources |
| Chores | `Exchange.mhChore`, `Idle.mhIdle` |
| Choices | Child sets with `DlgConditionInput` plus user props |
| Conditions | Case/vis Rules (`LogicGroup` items on `logic_*` agents), or `mScriptVisCond` Lua |
| Consequences | Logic-node Rule actions; Lua lives in Script nodes |

## Engine calls by layer

These are the direct callees of the 56 script functions executed from the prologue's end to the first choice's resolution: 97 engine C functions in all, listed in `opening_path_calls.csv`.

**SP3, runtime core:**

| Area | Engine functions |
|---|---|
| Scene | `SceneOpen`, `SceneHide`, `SceneFind`, `SceneGetSceneAgent`, `SceneGetAgents`, `SceneGetCamera`, `SceneAdd`, `SceneIsActive`, `ScenePreload`, `SceneGetBottomScene`, `SceneGetActiveSceneNames`, `SceneAddOnCameraChangeCallback` |
| Agent and property | `AgentFind`/`Exists`/`GetName`, `AgentGetProperty`/`SetProperty`/`GetProperties`/`HasProperty`, `AgentHide`/`IsHidden`, `AgentGetPos`/`SetPos`/`Restore`, `AgentSetSelectable`, `AgentIsParentProperty`, `PropertyGet`/`Exists`/`Create`/`Remove`/`HasGlobal`, `PropertyAddKeyCallback`, `Load` (props), `Container*Element` |
| Chore and controller | `ChorePlay`, `ChorePlayAndWait`, `ChoreGetAgents`; `ControllerGetChore`/`GetLength`/`GetTime`/`SetTimePercent`/`SetTimeScale`/`SetScene`/`Pause`/`Kill`/`FadeOut`/`IsPlaying`/`Wait`/`GetPriority`/`SetPriority`/`SetEndPause` |
| Camera | `CameraPush` (and `CameraActivate` in later dlog scripts); the active camera follows the scene agent's `Active Camera` prop |
| Audio | `SoundStartMusicDriftForSceneChange`, `SoundPlay`, plus the chore-driven emitter, music, ambience, reverb and snapshot props |
| Subtitles and voice | `SubtitleGetDlgInstanceID`, plus `Subtitle.lua`'s `SubtitleSetCreate`/`Destroy`/`Begin-`/`EndSequenceCallback`, `SubtitleGetText`/`AgentName`/`LangResID`, `SubtitleBind`/`UnbindDisplayAgent` |
| Thread and time | `ThreadStart`/`Kill`/`IsRunning`, `Yield`, `GetFrameTime`, `GetTotalTime`, `RenderDelay` |

**Chore features the opening needs inside the engine:**
- animation layers: priority, blocks, time/contribution curves, additive;
- nested and embedded chores;
- absoluteNode transform tracks;
- property tracks: `Active Camera`, `Lens - *`, `Runtime: Visible`, `Light *`, `Style *`, `Sound *`, `Footsteps2 - Volume`, `Phoneme Override`, `Scene: Location Info`;
- LanguageRes (voice, lipsync, subtitle);
- SoundEventData and SoundEventSnapshotData one-shots.

**SP4, flow and harness:**
- **Dialog:** `DlgRun`, `DlgWait`, `DlgStop`, `DlgIsRunning`, `DlgIsObjVisible`, `DlgGetChoices`, `DlgSelectChoice`, `DlgGetCurrentDialog`/`Node`, `DlgGetCurPlaybackController`, `DlgGetObjUserPropsValue`, `DlgEvaluateToNode`, `DlgPreload`.
- **Dialog callbacks:** `DlgAddCallbackDialogBegin`/`End`/`ChoicesAvailable`, `DlgSetCallbackNodeBegin`/`End`.
- **Logic and scripts:** `GameLogicGet`, `RulesExecute`, Rule evaluation; `LoadScript`, `ResetGame`, `File*Extension`, `ResourceExists`/`GetName`, `CRCToSymbol`.
- **Script layer to translate:** the mode stack, `LogicGet`/`LogicSet`, `Game_*`, `Dialog_*`.

**SP5, UI and saves:**
- `SaveLoad_Checkpoint` (`BundleGetResource`, `Save`/`SaveMe`);
- the `ui_dialog`/`ui_notification` scenes and chores, `TextGetExtents`, `InputMapperActivate`, `CursorHide`, `RolloverResetStatus`;
- stubs or drops: `GetPreferences`, `CreateEventLogEvent`, `PlatformReportIncrementChoiceMade`, `IsToolBuild`, `Print`.

## Proposed SP3 target and runtime API

**Target, the smallest faithful slice: the treehouse opening plays from scene open through the first choice's timeout branch.**
1. Open `adv_forestTreehouse` hidden, then show it.
2. Set the slot-1 idle `bg_…_treeHouse_blocker`.
3. Play `cs_treeHouse_1` in full: animation layers and nested chores, transforms, camera cuts and lens FOV, visibility, voice with lipsync, SFX, music, ambience and reverb start.
4. Reach "choices available", with an event that lists the 4 choices and their landb text.
5. Play `cs_treeHouse_6` concurrently, with a timer taken from its controller.
6. On timeout, take the default choice: wait for the current line to end, stop the idle Exchange, play `cs_treeHouse_5`, clear slot 1, then play `cs_treeHouse_7`.

That is about 50 s of continuous cutscene.
- **Driver:** a hand-written Dart driver stands in for SP4. It is a step list that mirrors the dlog outline and uses only the API below.
- **Stretch:** explicitly pick choice 1, interrupted at a line boundary.
- **Acceptance:** an offscreen frame sequence plus a timestamped event log that matches the chore data. For example: the cut to `cam_olivia_OTS` at 8.266 s, line 367345665's voice and lipsync at 6.03 s, music starting at about 4.1 s, Reuben hidden at 9.061 s, and a timer of about 7.0 s.

**The runtime API SP3 must expose, so SP4's flow format can drive it:**

| Capability | Replaces | Notes |
|---|---|---|
| `Scene.open(slice, scene)`, `hidden`, `agent(name)`, `sceneAgent`, agents | SceneOpen/Hide/Find/GetAgents | Agent lookup is case-insensitive: the symbol is crc64 lowercased, and chores use `cam_Olivia_OTS` where the scene has `cam_olivia_OTS` |
| `PropertyView` per agent: get/set/onChange; a runtime overlay over scene props + the `.prop` chain; logic agents too | Agent*Property, PropertyAddKeyCallback | Chores write props (`Runtime: Visible`, `Active Camera`…); SP4 writes logic keys |
| `playChore(name, {priority, scene, loop, timeScale})` → `Controller {time, length, setTime/Percent, timeScale, pause, priority, fadeOut, kill, isPlaying, done}` | ChorePlay*, Controller* | Exchange priority is 9900. Honour disabled resources, blocks, and keys before the start or past the end |
| Idle slots: `setIdle(slot, chore?, transition)` | DlgNodeIdle | The slot-1 blocker / Killer |
| Cameras: the active camera from `Active Camera` (strip the `"<chore>:"` prefix [INF]), `push/activate`, `onCameraChange`, lens props → FOV | CameraPush/Activate | |
| Voice line playback (alias handles resolved) + lipsync clip + `LangRes Volume`; subtitle events `{id, langResId, speakerAgent, text, dlgInstance, begin/end}` | Subtitle* callbacks | Strip `[...]` and `{...}` direction markup from text [INF] |
| Audio: scene banks, one-shot events, emitter/music/ambience/reverb/snapshot props, music drift on scene change | Sound* | The `events.json` model from SP2g |
| Scheduler: frame tick, `wait(s)`, `nextFrame`, start/kill cooperative tasks | Thread*, Yield, GetFrameTime | The choice timer and ActivateChoice rely on it |
| Preload hooks (`preloadScene/Dialog`) | ScenePreload, DlgPreload | Can prefetch, or be a no-op |

## Beyond-SP3 dependencies in the opening

- **SP5 (UI and saves):**
  - the choice UI and timer bar (`ui_dialog`);
  - tutorial and choice notifications (`ui_notification`, with text from dialog text nodes);
  - subtitle display (the speaker's `Speaker - Subtitle Color`, no name prefix);
  - checkpoint saves;
  - cursor, reticle, inventory.
- **SP4 (flow and harness):**
  - dialog executor semantics: the concurrent post-Choices chain, Wait, Jump classes, pre/post-choice chains, Conditional/Logic and Script nodes;
  - the mode stack;
  - the logic store (`1 - Reuben Choice`, `bEntered…`);
  - `PlayerChoice_IsFemale`.
- **Not needed for the opening:** walking, WalkBoxes and DirectControl start at `logic_freeWalk`; struggle/QTE comes later.
- **Fidelity gaps to schedule into SP3, or a mini-SP2 pass:**
  - a `.style` StyleGuide converter and runtime (the `Style Idle/Guide` tracks; `OLIVIA.style` differs between Ep101 and Ep108);
  - the look-at system (`obj_lookAt*` targets, `lookAtsOff` chores, the engine hook `GenerateLookAtTargets`);
  - light-rig property tracks;
  - `.ambience` definitions.

## Open questions

1. **Per-episode mounting [INF].**
   - **Evidence:** episode sets are `enableMode="bootable"`. `SubProject_Boot` enables only the booted project, and `SubProject_Switch` calls `ResetGame(firstScript, sets)`. Localization and patch sets declare `logicalDestination="<Minecraft10x>"`.
   - **Consequence:** SP1's global-winner VFS likely feeds SP3 the wrong copies (957/561/74 above).
   - **Recommendation:** first confirm the engine's rule (constant vs bootable vs localization sets). Then add an episode-scoped VFS and re-slice before SP3 relies on prop, animation and style content.
2. **Engine scheduling of a Choices node:** confirm that the chain continues, and find out what DlgSelectChoice does to the running 'Idle' Exchange (kill or fade).
3. **Subtitles:** do they come only from enabled chore LanguageRes, so that the disabled narrator lines also show no text?
4. **Chore property values:** do they persist after the chore ends (Reuben's re-show key lies past the end)? And how do keys before the first sample evaluate (clamping is assumed)?
5. **Idle and Exchange settings:** the idle defaults when the override option is 1; the meaning of Exchange flag 4 and of `mRequiredCCType`.
6. **Cameras:** the engine defaults behind `"<chore>:<agent>"` camera names and `SceneGetCamera`.
7. **Preload:** does the Ep101 copy of the "Script to Scene Map" have a ForestTreehouse entry? The winner copy has none, so with that copy the preload is skipped.

## Files saved

- **In the repo (research scripts, no game data),** under `research/2026-10-10/sp3/scenario/`:
  - `pseudo.py`: a Lua 5.2 pseudo-decompiler;
  - `dlgflat.py`, `dlgwalk.py`, `census.py`: dlog flattening, outline and census;
  - `chore_summary.py`: chore timelines;
  - `path_calls.py` + `opening_path.spec`: engine-call classification;
  - `ep_sets.py`: the Ep101 resource-set model;
  - `meta_copy_json.dart`: exports a non-winner copy. Run it with `dart --packages=.dart_tool/package_config.json`.
- **Off-repo (game-derived),** under `/Volumes/external/mcsm-data/research/2026-10-10/sp3/scenario/`:
  - `pseudo/` (313 S1 scripts) and `pseudo101/` (the Ep101 copies);
  - `dlog_outline_all.txt`, `dlog_census.txt`, `dlog_flat.json`, `names.txt`;
  - `chore_cs_treeHouse_1.txt`, `chore_theEnd_orderOfTheStone_2.txt`, `theend101_outline.txt`;
  - `opening_path_calls.csv`;
  - `ep101/` (the Ep101 `env_theEnd.dlog`, landb and prologue chore JSON), `json/` (logic props, `Minecraft101.prop`, `adv_theEnd.prop`).
