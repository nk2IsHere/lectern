# SP4 research: how the treehouse's logic runs in the shipped game (S1 Ep101 `adv_forestTreehouse`)

Saved by the session from the flow researcher's returned report (2026-10-12; the researcher's harness blocked report-file writes).

**Evidence tags**
- `[EXE 0x…]` is GameApp.exe (S1 GOG), an address in `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm`.
- `[LOCAL …]` is our files: the copies the Ep101 male-Jesse mount resolves, unless the tag says otherwise.
- `[SRC …]` is third-party reference.
- **PROVEN** means read directly from code or data. **INFERRED** means a strong reading that wasn't fully traced.

`$R` = `/Volumes/external/mcsm-data/research/2026-10-12/sp4/`.

## Summary

**What runs where**

1. **C++ executes the dialog graph** [EXE RTTI + vtables, PROVEN].
   - GameApp.exe holds Telltale's full dialog runtime: `DlgManager` → `DlgExecutor` → `DlgInstance` → one `DlgNodeInstance<Kind>` per node, each with its own state machine. Kinds: Exchange, Choices, Wait, Jump, Idle, Script, Logic, Conditional, Start, Text, Notes, Marker, Exit, Sequence, Parallel, Chore, CancelChoices.
   - Every frame the executor re-steps each running instance until a node "relinquishes control". After 25 steps it logs a warning and terminates the instance [EXE 0x7cb3d0, `push 0x19` at 0x7cb66b, string at 0x7cb673].
2. **Lua is the policy layer around the graph**; it does not walk the graph. It opens scenes and starts dialogs (`DlgRun`); receives engine callbacks (node begin/end per node type, dialog begin/end, choices available); runs the mode stack, choice UI and timer, choice selection (`DlgSelectChoice`), subtitles, notifications and checkpoints. The Lua text embedded in the data runs in the same VM: Script nodes, visibility expressions, and `Script - Command` keys in chores.
3. **Logic values are agent properties.** The main store is `logic_game`, an agent in `logic.scene` backed by `logic_game.prop` (parents act1–3 and locations). Logic nodes and visibility rules are engine `Rule`s over any agent's properties. `LogicGet`/`LogicSet` are one-line Lua wrappers over `logic_game`'s PropertySet [LOCAL Logic.lua].

**Flow from scene open to scene exit (new game, Ep101)**
1. The prologue `TheEnd.lua` plays `env_theEnd.dlog` from `cs_orderOfTheStone`. That start node's user prop `Game - Load Script On End` = `"ForestTreehouse"` makes `Game.lua` run `ThreadStart(Game_PreloadScene, …)`: it preloads `adv_forestTreehouse.scene`, waits for the dialog (`DlgWait`), then calls `Game_EndScene("ForestTreehouse")` → `LoadScript("ForestTreehouse.lua")`.
2. `SceneOpen("adv_forestTreehouse","ForestTreehouse")`, after which the engine calls `ForestTreehouse()` (INFERRED): `Game_NewScene`, then `Game_StartScene` → `Dialog_Run(env_forestTreehouse.dlog,"cs_treeHouse")` → `DlgRun`.
3. The executor runs `cs_treeHouse` (all in one frame until the Exchange blocks): Idle 'blocker' (slot 1, non-blocking); Script `Checkpoint(…)` (non-blocking Lua thread); Exchange `cs_treeHouse_1` (priority 9900, blocks 13.45 s); Script tutorial popup; **Choices** (registers its 4 choices and finishes in the same step); Exchange 'Idle' `cs_treeHouse_6` (7.00 s); Wait (indefinite).
4. Lua's `Dialog_OnChoicesAvailable` shows the UI. The timer is the remaining time of the 'Idle' exchange, measured after the 0.4 s UI-show chore. On timeout, the default choice ("…", `mbDelay`) fires once the idle exchange stops playing. A player pick first waits for the dialog's current subtitle line to end. Either way, Lua then calls `DlgSelectChoice`.
5. `DlgSelectChoice` satisfies that choice's `DlgConditionInput`; the instance **jumps** into the choice's chain and queues the post-choice chain (state keys `"jump to node id"`, `"jump to node dlg"`, `"pending nodes post jump"` [EXE 0x7c1490]). Post-choice: Idle 'Killer' (null chore, slot 1), then a Jump class 3 continuing at the node after the Wait (`cs_treeHouse_7`).
6. The rest: two more Choices nodes (Reuben — a Logic node writes `logic_game["1 - Reuben Choice"]` = 1/2/3 — and Olivia); Jump to `cs_dragonCostume` (2 Choices + a Conditional on the Reuben choice); Jump to `logic_freeWalk` (Background dialog); free walk with `use_*` nodes (both chests used → the trapdoor shows); `use_trapDoor` → `cs_letsRoll` → `cs_forestWalk` (3 Choices incl. `1 - Build Choice`) → `cs_resourceMontage`; a chain of struggle/QTE start nodes ending in the Script node `Game_EndScene("ForestStage")`.

**What the D1 driver hard-codes:** every value in `driver.dart` traces to the data (Q3). It differs in four places: the timer start (the game subtracts ≈1 frame plus the 0.4 s `ui_dialog_mouseShow` chore); the default choice (the game waits until the idle exchange *stops playing*, not until lines end); a pick (the game waits only for the current subtitle of *this* dialog, and not at all for `Choice - Interrupt`); and all Script, UI, mode, save and logic side effects are missing.

**Recommended shape for SP4:** convert every `.dlog` node-for-node into our flow format and reimplement the executor in Dart (the node semantics are engine C++ and reproducible exactly). The treehouse needs little Lua: 47 Script nodes (25 distinct texts, 15 distinct functions), 5 visibility expressions (4 the literal `false`), 2 chore `Script - Command` keys and 1 `Script - Dialog Node` key. Translate that into typed flow actions; port the `Game_*`/`Dialog_*` modules as Dart harness modules; keep a Lua interpreter as an option for widening only.

---

## Q1. Entry: how `adv_forestTreehouse` is entered

**Script copies.** Shared modules resolve to the constant patch set `PC_108_Proj` (`Game.lua`, `GameDialog.lua`, `Dialog.lua`, `SaveLoad.lua`, `Utilities.lua`, `PlayerChoice.lua`) or to `Project` (`Logic.lua`, `Notification.lua`, `EpisodeBoot.lua`). The scene scripts come from `Minecraft101`. [LOCAL `$R/lua101/_manifest.json`]

### 1.1 Boot to treehouse
1. `SubProject_StartEpisode` → `SubProject_Switch` → `ResetGame(firstScript, sets)`. In retail, `EpisodeBoot.lua` runs `LoadScript(SubProject_GetEpisodeFirstScript())`; for Ep101 the first script is `TheEnd` (`Minecraft101.prop`) [LOCAL SubProject.lua, EpisodeBoot.lua].
2. `TheEnd()`: `Game_NewScene`, `Navigate_Enable(false)`, `Game_StartScene`. Its dialog is the Ep101 copy of `env_theEnd.dlog` (from `PC_P_M101`). The start node `cs_orderOfTheStone` carries user prop key `47fc82e6e99dd55e` = `Game - Load Script On End`, value `"ForestTreehouse"` [LOCAL `$R/ep101json/env_theEnd.dlog.json`, PROVEN].
3. `Game_NewScene` registers `Callback_DialogOnStartNodeBegin:Add(OnStartNode)` [LOCAL Game.lua:918]. `OnStartNode` reads that prop and runs `ThreadStart(Game_PreloadScene, script, nil, instanceID)`. `Game_PreloadScene` looks the script up in `logic_game_locations.prop` `Script to Scene Map` (the Ep101 copy has `ForestTreehouse → adv_forestTreehouse.scene`, so `Preload_Scene` runs [LOCAL, PROVEN]), calls `DlgWait(instanceID)`, then `Game_EndScene("ForestTreehouse")`.
4. `Game_EndScene` → `EndScene(nil)`: `Game_PopMode(eModeNavigate)`, `UI_EnableInput(false)`, `Reticle_Enable(false)`, `CursorHide(true)`; `RenderDelay(1)`, `Yield`, a wait while paused (no fade); `SoundStartMusicDriftForSceneChange(scene)`, `SceneHide(scene,true)`, `RenderDelay(10)`; `logic_script["Script - Previous"]` = `Script - Current`; `LoadScript("ForestTreehouse.lua")` [LOCAL Game.lua 817–852, 1070–1081].

### 1.2 ForestTreehouse.lua (933 B bytecode, `minecraft101/scripts/foresttreehouse.lua`)
- The main chunk defines the global `ForestTreehouse` and calls `SceneOpen("adv_forestTreehouse","ForestTreehouse")`.
- `ForestTreehouse()` calls `Game_NewScene(kScene,kScript)` then `Game_StartScene()`, with debug-only branches between them (`Game_GetDebug()` is true only when `Script - Previous == "DebugMenu"`): `1 - Build Choice > 0` jumps to `cs_resourceMontage`; skip-enter-cutscenes runs `logic_freeWalk`.
- That `SceneOpen` calls the named global after the load is INFERRED (every scene script uses the pattern; nothing else calls `ForestTreehouse()`).

### 1.3 Game_NewScene [LOCAL Game.lua 860–987]
1. `mScene = SceneFind(scene)`; `SceneHide(mScene,true)`; `mSceneAgent = SceneGetSceneAgent`; `Callback_OnGameSceneOpen:Run(mScene)` (handlers: Notification, Navigate, Reticle, QuickTimeEvent, InteractiveTimer).
2. Camera: `Scene - Camera` is "" in `scene.prop`, so `SceneGetCamera(mScene)` is used and its name written back.
3. `Scene - FX Scene` is "" (nothing added). Loads `character.prop`, `speaker.prop`, `ui_scene.prop`, `useable.prop`; yields twice.
4. Removes `logic_script` `Script - Command` / `Script - Dialog Node`, then registers key callbacks: `logic_game["Game - Combat Mode"]` → `OnSetCombatMode`; the scene agent's `Scene - Dialog` → `OnSetSceneDialog`, `Scene - Player` → `OnSetPlayer`; `logic_script` `Script - Command` → `OnSetScriptCommand` (`DoString(value)`); `Script - Dialog Node` → `OnSetScriptDialogNode` (`Game_RunDialog(value)`); `Callback_DialogOnStartNodeBegin:Add(OnStartNode)`.
5. `mDialogScene` = the scene agent's `Scene - Dialog` = `env_forestTreehouse.dlog` (handle `447bca0207eae1c8` = crc64 of the name) [LOCAL `adv_forestTreehouse.prop`, PROVEN].
6. `mbLoadedGame = (logic_script["Script - Current"] == script)`; on a new game the property is removed.
7. `OnSetCombatMode(...)`, then `OnSetPlayer(... "Jesse")`: `AgentSetSelectable(Jesse,false)` and `Callback_OnSetPlayer:Run` (Camera, Navigate, Reticle, Episode, PlayerChoice, Health, Drag, Trigger, RichPresence, CombatJesse).
8. `Scene - Rules` is null (no `RulesExecute`).
9. If the dialog node is visible: `Preload_Dialog(env_forestTreehouse.dlog, "cs_treeHouse", 0, nil, 0, false, true)` → `DlgPreload`. `Scene - Dialog Node` = `cs_treeHouse` comes from `adv_forestTreehouse.prop` and overrides `scene.prop`'s `cs_enter`.

### 1.4 Game_StartScene [LOCAL Game.lua 991–1066]
1. `Scene - Chore` is null (nothing plays). `SceneHide(mScene,false)` (no fade on a new game), `Pause(false,true)`.
2. `Game_PushMode(eModeNavigate)`, `UI_EnableInput(true)`, `Reticle_Enable(true)`.
3. `Dialog_Run(mDialogScene, "cs_treeHouse", false)` [LOCAL Dialog.lua]: `DlgIsObjVisible`, then `DlgRun`. No `DlgWait` (`bWait` false).
4. `ThreadStart(SetLocationEntered)`: two yields later, `LogicSet("bEnteredForestTreehouse", true)`.

### 1.5 Dialog begin
`Dialog_OnBegin` is registered through `DlgAddCallbackDialogBegin` in `Dialog_Init` (when `ui_dialog` is added) [LOCAL GameDialog.lua]. `cs_treeHouse` has no `Dialog - Mode`, so it falls to the cutscene branch: `Dialog_StopAmbient`, `Game_PushMode(eModeCutscene)` (`SetMode` leaves Navigate: navigate, stick and UI input off, reticle selection off, `Inventory_Hide`, `Drag_Enable(false)`), sets `mDialogID`, runs `Callback_CutsceneOnBegin` and `Callback_DialogOnBegin`. `Dialog_OnStart` restarts begin/end bookkeeping when a node's mode differs from the instance's role. `OnDialogChore` (every Exchange or Chore node begin) binds the playing controller to the game scene with `ControllerSetScene`.

### 1.6 What each module does on this path

| Module | Role |
|---|---|
| `Game.lua` | Scene lifecycle, mode stack (`eMode*` tables; push/pop toggling input, reticle, saves and pause), player, scene-dialog bookkeeping, `Script - Command`/`Script - Dialog Node` key hooks, preload, scene change |
| `Dialog.lua` | `Dialog_Run`/`Dialog_GetController`/`Dialog_GetText`; registers the per-node-type engine callbacks |
| `GameDialog.lua` | Dialog modes (Cutscene/Ambient/Background/None), the choice UI (`ui_dialog`), timer, default choice, `ActivateChoice` rules, ambient/background stop |
| `Logic.lua` | `logic_game` binding (`GameLogicSetAgent`), `LogicGet`/`LogicSet`, key callbacks |
| `GameOverrides.lua` + `SaveLoad.lua` | `Checkpoint(node, chapter)`: a thread that yields, then `SaveLoad_Checkpoint` writes `logic_saveload` chapter/checkpoint props and calls `SaveMe("checkpoint")` |
| `Subtitle.lua` | Engine subtitle create/destroy callbacks; binds `ui_subtitle_text`; colour from `Speaker - Subtitle Color` |
| `Notification.lua` | Tutorial and choice popups: `ui_notification` scene, text from `ui_text.dlog` nodes |
| `Utilities`/`Table`/`Callback` | Helpers: `InRange`, `IsString`, `ContainerToTable`, `Wait`, `TableCopy`/`TableRemove`, the `Callback()` objects |
| `Preload.lua` | `Preload_Dialog` → `DlgPreload`; `Preload_Scene` → `ScenePreload` |

---

## Q2. Dialog execution

### 2.1 Who walks the graph [EXE, PROVEN]
- **RTTI:** `DlgManager`, `DlgExecutor`, `DlgInstance`, `DlgContext`, `DlgNodeInstance{Start,Exchange,Choices,Wait,Jump,Idle,Script,Logic,Conditional,Text,Notes,Marker,Exit,Sequence,Parallel,Chore,CancelChoices,StoryBoard,ChorePlayer}`, `DlgChoiceInstance`, `DlgConditionInstance{Input,Time,Rule}`, `DlgConditionalCaseInstance`, `DlgVisibilityConditionsOwnerInstance` (vtables in `$R/vtables_dlg.txt`).
- **Executor update (0x7cb3d0):** for each instance, unless its `is_paused` key is set, re-step up to 25 times per frame while steps make progress. Finished or terminated instances are removed (0x7ca010).
- **Instance runtime state** is a PropertySet with Symbol keys [EXE 0xc1c620, 0xc208f0, 0xc0c8c0]: `"dlg active instance choices"`, `"dlg pending instance choices"`, `"jump to node id"`, `"jump to node dlg"`, `"pending nodes post jump"`, `"is_paused"`.
- **Engine-side Lua bindings:** 1,263 registered in the exe (79 `Dlg*`, plus 57 legacy `Dialog*` "1.0" functions), in `$R/lua_bindings.tsv`. The exe errors with "Calls to lua functions that target language 1.0 should not be made when Dialog 2.0 is enabled".

### 2.2 Node instance state machine [EXE, PROVEN unless marked]
**Common fields:** `+0x54` status (1 new, 2 running — relinquishes control, 3 done — the chain advances, 4 stopped); `+0x18` run mode (1 normal; 2 skip — status 3 at once; 3 begin-callback then done; INFERRED: modes 2/3 serve evaluation and fast-forward); `+0x58` stop request (the base pre-update 0x7bdb60 calls vtable slot 14 (stop) and sets status 4). Visibility is checked first (0x7d0930). On status 1 every kind fires the node-begin dispatch (0x7d1760), which reaches the Lua functions registered with `DlgSetCallbackNodeBegin(fn, "<type>")`.

| Kind | Update behaviour |
|---|---|
| **Start** | Begin callback (`"start"`), then done. Lua reads its user props (`Dialog - Mode`, `Game - Load Script On End`). |
| **Exchange** (0x96e0c0) | Begin callback (`"exchange"`). Resolves `mhChore`, creates a `PlaybackController`, plays the chore with priority = the node's float at +0xfc (`mPriority` = 9900) truncated by `cvttss2si` [0x96e2dc–0x96e336]. Status 2 until the controller's finished flag (bit 12 of +0x2c); then slot 14 and status 3 [0x96e5a2–0x96e5bd]. With no chore it builds an "Exchange-generated chore" [0x96e42f]. Stopped: slot 14 (0x96e5f0) calls Stop (0x5fc310) and Kill (0x5fd710): immediate, no fade. |
| **Idle** (0x96ed00) | Non-blocking (done in the same step). IdleManager (global 0xdd8cf0) slot `mIdleSlot` (+0xec). Transition style +0xe8 if `mOverrideOptionStyle==2`, else 1; time +0xe4 if `mOverrideOptionTime==2`, else −1.0 (slot default) [0x96eea6–0x96eee0, float at 0xc64824]. The treehouse's options are 1 (slot defaults, Project.lua "immediate"). `mhIdle` null clears the slot. The slot's chore priority is a per-slot counter at slot+0x54, incremented per new idle [0x9e4628–0x9e4685]. |
| **Script** (0x9708c0) | Begin callback. If `mbExecuteOnInstanceRetire`, deferred to instance retire (0x7d11f0). Otherwise compiled (0x512460), given a new environment `{self=<node>}` with a metatable `__index`/`__newindex` → globals, started as a **Lua thread** (0x512ab0). `mbBlocking`: status 2 until the thread ends; non-blocking: status 3 at once while the thread runs [0x970a15–0x970b70]. |
| **Logic** (0x970020) | `Rule::TestConditions` (0x845c40, the `RuleTestCondition` binding), then `PerformActions` (0x845cd0), else `PerformElse` (0x845e20). Done in the same step [0x970116–0x970143]. |
| **Choices** (0x7c11d0) | Begin callback (`"choices"`). Clears this node's entries in active/pending instance choices, collects its DlgChoice children with their condition sets (0x7beb80), registers them (0x7c0990), **status 3 in the same step** [0x7c1415]. |
| **Wait** (0x976e50) | Begin callback; status 2 until its condition set (+0x5c) is satisfied (0x9c6890), then 3. `DlgConditionTime` class 2 = "indefinitely" [SRC TTL `Dialog.h`]: only a jump leaves it. |
| **Jump** (0x96f880) | Writes `"jump to node id"`/`"jump to node dlg"` for the instance step [0x96fc32/0x96fc49]. Classes: 1 by name, 2 parent, 3 after-parent-wait. Behaviours: 1 jump, 2 jump+return, 3 return [SRC TTL]. |
| **Conditional** (0x9674f0) | Child organizer (0x9f1700) + `DlgConditionalCaseInstance`. Visible-case order INFERRED to be child order. |
| **Text / Notes / Marker** | Begin callback, then done. Text nodes are data, read through `DlgEvaluateToNode(..., "text")`/`DlgGetTextNodeText`. |

**Visibility** [EXE, PROVEN]: `mScriptVisCond` gets `"return "` prepended when it doesn't already contain it [0x9e3098–0x9e3116], then runs as a Lua chunk. A vis `Rule` is tested with `Rule::TestConditions` [0x9e2ff8]. `mbDiesOff`: the string `"vis died off"` (0xc645d8) sits beside this code; INFERRED meaning: the node goes invisible after it runs once.

### 2.3 Choices, end to end
**Engine side:** the Choices node registers the choices and finishes; *choices available* reaches Lua `Dialog_OnChoicesAvailable` (`DlgAddCallbackChoicesAvailable`). `DlgSelectChoice(instanceID, choiceID)` [EXE 0x70a790] gathers the instance's input-condition instances (0x7c0550), matches the choice id (0x9c6160), sets that input (`0x9c6fe0(id, 1)`). A per-frame DlgManager pass (0x55adf0 → 0x7c1490) tests the active/pending choices' condition sets (0x9c6890); the first satisfied one makes the instance jump into that choice's chain with the post-choice children queued in `"pending nodes post jump"` [0x7c2064–0x7c2094]. Whether that jump retires the running idle Exchange (stop + kill) is INFERRED (a retire/stop path exists: 0x7cf010, flag +0x58; not traced from the jump).

**Lua side** [LOCAL GameDialog.lua]: `Dialog_OnChoicesNode` reads `Choices - Delay`, `Choices - Disable Dialog Idle`, `Choices - Timer` (none set in this dlog). `Dialog_OnChoicesAvailable(id)`:
1. `DlgGetChoices`, `Yield()`, `newDialogIdleController = DlgGetCurPlaybackController(id)` (the chain has already moved on to the 'Idle' exchange).
2. Classifies each choice: `DlgEvaluateToNode(...,"exit")` → exit; `Choice - Default` → default; `Choice - Delayed` → `mbDelay`; `Choice - Interrupt` → `mbInterrupt`; `Choice - Skip UI Chores`, `Choice - Hidden`, `Choice - Index`.
3. If one choice is left and it is the default or exit, it is activated at once.
4. Otherwise: `Game_PushMode(eModeDialog)`, `SetupButtons`, `SetChoices` (display text; the default has none, shows `"..."` and gets `mbDelay = true`; the default moves to slot 4, so the on-screen order is the dlog order with the default last).
5. `mTimerControllerExchange = DlgGetCurPlaybackController(id)`.
6. `ChorePlayAndWait(ui_dialog_mouseShow)` (0.4 s) [LOCAL `PC_108_UI` copy].
7. `mTimerLength = ControllerGetLength − ControllerGetTime` of the idle exchange (no idle exchange: `Choices - Timer`).
8. `ChorePlay(ui_dialog_timerShow)` (0.3 s). A `Timer` thread plays `ui_dialog_timer` (15.5 s) time-scaled by 15.5/`mTimerLength`, waits for it, then `Dialog_ActivateDefaultChoice(false, true)`.

`ActivateChoice(choice, bSkipChore, bTimedOut)`: input off; kill the timer thread and controllers; `ThreadStart(DeactivateChoices)` (press or out-of-time chore, 1.5 s; hides `ui_dialog`; pops `eModeDialog`). Unless `mbInterrupt`, it yields while the current subtitle is still the one that belonged to this dialog instance when the choice was made, or while the choice has `mbDelay` and the idle exchange controller is still playing. Then `Dialog_StopAmbient()` and `DlgSelectChoice(mDialogID, choice["Choice ID"])`.

**After the pick:** the choice chain runs (e.g. Exchange `cs_treeHouse_2`), then the post-choice chain: Idle 'Killer' (null, slot 1) and a Jump class 3 resuming after the parent's Wait.

### 2.4 Lua callbacks and threads
`Dialog.lua` registers the engine callbacks by node type: `DlgSetCallbackNodeBegin` for `"start"`, `"choices"`, `"cancel choices"`, `"exchange"`, `"chore"`, `"choices child"`, `"conditional child"`; `DlgSetCallbackNodeEnd` for `"exchange"`, `"chore"`, `"choices child"`, `"conditional child"`. Each receives `(dlg, nodeID, instanceID, executionCount)` and fans out to `Callback_DialogOn*` objects. The callbacks yield, so they run as Lua threads (INFERRED). The instance step also processes queued commands of types 1–3 [EXE 0x7cf200].

### 2.5 Logic storage
- `logic.scene` (Ep101) holds `logic_game`, `logic_script`, `logic_dialog`, `logic_inventory`, `logic_saveload`, `logic_subtitles`, `logic_peek`, `logic_panicMeter`, `logic_richPresence`. `LogicInit` calls `GameLogicSetAgent(logic_game)` [LOCAL].
- `logic_game.prop` (Minecraft101): `Act`=1, `logic_genderSFX`, `Game - Combat Mode`. Parents: `logic_game_locations.prop` (`Script to Scene Map`, `Dialog to Scene Map`, 17 location bools not yet named); `logic_game_act1.prop` (`1 - Build Choice`=0, `#5c2f…` = `1 - Reuben Choice`=0, `1 - Told Reuben to Run`, `1 - Hidden In Tall Grass`, and 8 more); `act2`, `act3`.
- Rules address any agent: the logic agents, scene objects (`Game Selectable`, `Runtime: Visible`), `qte_montage`/`struggle_*` agents, cameras and triggers.

### 2.6 Scene exit
The Script node `Game_EndScene("ForestStage")` (non-blocking) is the last node of start `#f4692ddb6d86a81d`, reached by Jump from `cs_punchThatTree` (which first runs `Game_PreloadScene("ForestStage")`) and from `cs_punchIt` (the struggle's `Struggle - Dialog End`). `EndScene` steps as in Q1, then `LoadScript("ForestStage.lua")`.

---

## Q3. The treehouse graph and the D1 driver
Full outline: `$R/outline101_all.txt` (47 start nodes). The slice dlog is the `PC_P_M101` copy, identical to `dlog_flat.json`.

### 3.1 `cs_treeHouse`, from start to the first choice [LOCAL]
1. **Idle 'blocker'**: `bg_forestTreehouse_treeHouse_blocker.chore` (21.97 s), slot 1, options 1/1 (slot defaults).
2. **Script 'checkpoint'**: `Checkpoint("cs_treeHouse","101_chapter1")`. Non-blocking, `diesOff` (the only node with it).
3. **Exchange** `cs_treeHouse_1` (13.45 s), priority 9900, flags 2. Lines: 367346012 and 367346032 (NARRATOR, disabled in the chore) and 367345665 (OLIVIA).
4. **Script** `Notification_ShowTutorial("tut_dialogTimer", 1.0, 6)`, non-blocking.
5. **Choices**: four children, each with a `DlgConditionInput`; one empty pre-choice; one post-choice.

   | Child | Display text | Chain | Length |
   |---|---|---|---|
   | 0 | 367345863 "Huh?" | `cs_treeHouse_4` | 5.15 s |
   | 1 | 367345860 "Chicken-sized zombies." | `cs_treeHouse_2` | 16.09 s |
   | 2 | 367345862 "Zombie-sized chickens." | `cs_treeHouse_3` | 11.37 s |
   | 3 | `Choice - Default`=true, shown as "…" | `cs_treeHouse_5` | 3.70 s |

   Post-choice: Idle 'Killer' (`mhIdle` null, slot 1), then Jump (class 3, behaviour 1, visibility behaviour 1).
6. **Exchange 'Idle'** `cs_treeHouse_6` (7.00 s): lines 367345666 and 367345667.
7. **Wait**: `DlgConditionTime` class 2.
8. **Exchange** `cs_treeHouse_7` (26.10 s): 9 lines.

### 3.2 The rest of the route to the exit
1. **Second choice** (Reuben), same chain: Idle `blocker02` (36 s) and `Notification_ShowTutorial("tut_silence",1,5)`. Choices: 0 `cs_treeHouse_11` then Logic `logic_game[1 - Reuben Choice]=1`; 1 (Notes, then a Conditional 'Female Jesse?': case 'No' has vis-lua `not PlayerChoice_IsFemale()` → `cs_treeHouse_13`; case 'yes' → `_19`) then Logic `=3`; 2 `cs_treeHouse_12` then Logic `=2`; default `cs_treeHouse_14`. Post-choice Killer and a class-3 Jump; 'Idle' `cs_treeHouse_8`; Wait; `cs_treeHouse_9`.
2. **Third choice** (Olivia): pre-choice Idle `blocker03`; each choice runs `Notification_ShowChoice("choice_olivia",1,4)` then its Exchange (`_16`/`_17`/`_15`); default `_18`. Post-choice Killer, then Jump **by name** to `cs_dragonCostume`. 'Idle' `_10`, then Wait.
3. **`cs_dragonCostume`**: Idle blocker, `_1`. Choices: `Notification_ShowChoice("choice_axel",…)` + `_4`/`_2`/`_3`; default `_5`; post-choice class-3 Jump; 'Idle' `_6`, Wait, `_7`. Choices `_10`/`_8`/`_9`; default `_11`; post-choice Killer, `_12`, then a Conditional: case vis-rule `logic_game[1 - Reuben Choice]==1` → `_17`; case `==3` → `_18`; no case for 2 or 0 (falls through). Then `_19`, Jump `logic_freeWalk`.
4. **`logic_freeWalk`** (`Dialog - Mode`=Background): Logic `Game Selectable`=true on Reuben, the chests, the armour stand and the banners; `logic_inventory[#844c…]`=1. Script: `Notification_ShowTutorial("tut_navigation",1,6); Wait(8); Notification_ShowTutorial("tut_walkFast",0,6)`.
5. **Player-driven `use_*` nodes** (`Game_UseAgent` → `use_<name>` → `Dialog_Run`): `use_chestA`/`B`: a Logic node sets `Inventory - Flint and Steel`/`Shears`=1 and `Selectable`=false, then a Jump (class 1, **behaviour 2 = jump+return**) to `#6766e5d0…`, which has a vis-rule (both items ==1); when visible it sets the trapdoor `Runtime: Visible`=true plus the nav-camera chores. `use_trapDoor` → `cs_letsRoll` → `cs_forestWalk`.
6. **`cs_forestWalk`**: 3 Choices; the last writes `logic_game[1 - Build Choice]`=3/2/1 and the post-choice jumps to `cs_resourceMontage`.
7. **`cs_resourceMontage`** (Cutscene): `Game - Combat Mode`=true, Jump `#8b5a…`. The montage chains Ambient/Background starts pairing struggle and QTE setup Logic nodes with `Struggle_Enter`/`Exit` scripts and montage chores: `#8b5a…` (`struggle_punchFirstTree`) → `cs_reubenGaze` → `#71c2…` → `#c3c0…` → `#3ba9…` → `timer_jesseStrugglesWithSquid` → `#f423…` → `#2913…` → `timer_collectaton2-1` → `#6acc…` → `timer_collectaton2-4` → `cs_punchThatTree` → `#f469…` (`logic_inventory[Shears]=0`, `Combat Mode`=false, `Game_EndScene("ForestStage")`). Struggles and QTEs also start dialogs (`Struggle - Dialog End`, `QTE - On Success/Failure Play Dialog`, and the chore key `Script - Dialog Node`=`logic_pickingFlowers` in `cs_resourceMontage_14` at 0.35 s).

### 3.3 Each driver.dart value, explained

| `driver.dart` | Data origin |
|---|---|
| `d1Choices` (0 `367345863`→`_4`, 1 `367345860`→`_2`, 2 `367345862`→`_3`, 3 null→`_5`) | The Choices node's child order, each child's `Choice Display Text` langid, each child chain's first Exchange `mhChore`. Child 3 has `Choice - Default`; Lua shows it as "…", sets `mbDelay`, places it in slot 4. |
| `exchangePriority = 9900` | `mPriority` = 9900.0 on all 89 Exchange nodes, truncated to int [EXE 0x96e329]. |
| `idle.set(1, 'bg_…_treeHouse_blocker.chore')` | Idle 'blocker' `mhIdle`, `mIdleSlot`=1, non-blocking [EXE 0x96ed00]; immediate transition (options 1, Project.lua). |
| `scene.hidden = true/false` | `Game_NewScene` `SceneHide(true)` / `Game_StartScene` `SceneHide(false)`. |
| `playChore(cs_treeHouse_1).done` | The Exchange blocks until its controller finishes. |
| `'choices'` event, then `playChore(cs_treeHouse_6)` | The Choices node finishes at once and the chain continues to Exchange 'Idle' [EXE 0x7c1415; Lua `Yield` + `DlgGetCurPlaybackController`]. |
| `timer = idle.length − idle.time` | `mTimerLength` in `Dialog_OnChoicesAvailable`, measured **after** `Yield` + `ChorePlayAndWait(ui_dialog_mouseShow, 0.4 s)`: the bar runs ≈6.57 s; the timeout still lands at the idle exchange's end. |
| Pick: `while activeLines ≠ ∅`, then `idle.kill()` | `ActivateChoice`: wait for the *current subtitle of this dialog instance* (none for `Choice - Interrupt`), then `DlgSelectChoice`, which jumps; the engine stops and kills the idle Exchange [EXE 0x96e5f0, INFERRED trigger]. |
| Default on timeout | `Timer` → `Dialog_ActivateDefaultChoice(false,true)`; with `mbDelay` it waits while the idle exchange plays. |
| `idle.set(1, null)` after the choice chore | Post-choice Idle 'Killer' (null `mhIdle`, slot 1). |
| `playChore(cs_treeHouse_7)` | Jump class 3 resumes at the node after the parent's Wait. |
| `priority −500 + slot` (idle_slots.dart) | **Not from data.** Project.lua sets base priority −500 only for `"Idle Defaults: Background Slot"`; `"Idle Slot 1..10"` keep the default. The exe uses a per-slot counter seeded from `IdleSlotDefaults.basePriority` (+0x24) [EXE 0x708960, 0x9e4628]. **Open.** |
| `startLookAt`, `startBaseLayers` | Engine-side (WalkAnimator, look-at), not dialog. Stay as they are. |

**Missing from the driver (D1-scope side effects):** `Checkpoint` (save); `Notification_ShowTutorial(tut_dialogTimer)` (shows 1 s after the Choices node, for 6 s); the `ui_dialog` UI and timer chores; the mode stack (Navigate → Cutscene → Dialog); `LogicSet("bEnteredForestTreehouse")`; `Callback_*` handlers and subtitle display.

---

## Q4. Engine API surface on this path
**Measured:** the dynamic D1 path (scene open through the first choice) calls **99 engine C functions** (95 confirmed bindings, 4 wrapped) [`$R/closure/d1_dynamic_calls.tsv`]. A static transitive closure from the same roots reaches 315 script functions and 180 engine functions [`$R/closure/closure_d1.tsv`] (an upper bound). The whole scene incl. the montage reaches 497 script functions and 207 engine functions [`closure_treehouse.tsv`].

| Area | Functions on the D1 path | Our runtime today |
|---|---|---|
| Scene/agents | SceneOpen, SceneAdd, SceneFind, SceneHide, SceneGetSceneAgent, SceneGetAgents, SceneGetCamera, SceneGetBottomScene, SceneIsActive, SceneGetActiveSceneNames, SceneAddOnCameraChangeCallback; AgentFind/Exists/GetName/GetPos/SetPos/Restore/Hide/IsHidden/SetSelectable/IsParentProperty | **Partial.** `SceneView` covers one static slice. Missing: SceneAdd of other scenes (`ui_dialog`, `ui_notification`, `logic`), AgentSetSelectable, position API. |
| Properties | AgentGet/SetProperty, AgentGetProperties, AgentHasProperty, PropertyGet/Set/Exists/Create/Remove/HasGlobal, PropertyAddKeyCallback, Load | **Partial.** `PropertyView`. No key-callback API, no logic agents/store, no prop-chain writes. |
| Chores/controllers | ChorePlay, ChorePlayAndWait, ChoreGetAgents; ControllerGetLength/GetTime/SetTimePercent/SetTimeScale/Pause/Kill/FadeOut/IsPlaying/Wait/GetChore/GetPriority/SetPriority/SetEndPause/SetScene | **Mostly.** `playChore` + `ChoreHandle`. Missing: SetPriority, SetEndPause, SetScene (n/a). |
| Idle | IdleManager slots | **Yes**, `IdleSlots` (priority assumption, see Q3). |
| Dialog | DlgRun, DlgWait, DlgStop, DlgIsRunning, DlgIsObjVisible, DlgPreload, DlgGetChoices, DlgSelectChoice, DlgGetCurrentDialog/Node, DlgGetCurPlaybackController, DlgGetObjUserPropsValue, DlgEvaluateToNode; callbacks DlgAddCallbackDialogBegin/End/ChoicesAvailable, DlgSetCallbackNodeBegin/End | **None.** SP4's core. |
| Logic/rules | GameLogicGet, RulesExecute, Rule test/perform; `LogicGet`/`LogicSet` (Lua) | **None.** |
| Threads/time | ThreadStart/Kill/IsRunning, Yield, WaitForNextFrame, Wait (Lua), GetFrameTime, GetTotalTime, RenderDelay | **Yes**, `Scheduler`. RenderDelay n/a. |
| Camera | Active Camera via chores; CameraPush (Lua wrapper); CameraActivate (dlog scripts, later) | **Partial.** `CameraDirector`. No push/activate stack. |
| Subtitles | SubtitleGetDlgInstanceID, SubtitleGetText/AgentName/LangResID, SubtitleBind/UnbindDisplayAgent; create/destroy callbacks | **Partial.** `activeLines` + events. No subtitle IDs, no dialog-instance link, no display. |
| Audio | SoundPlay (UI click), SoundStartMusicDriftForSceneChange (exit); chore-driven voice, SFX, music | **Chore-driven: yes.** One-shot SoundPlay and music drift: no. |
| Input/UI | InputMapperActivate/Deactivate, CursorHide, RolloverResetStatus, TextGetExtents, EnableInput / UI chores | **None** (SP5). |
| Save | BundleGetResource, Save/SaveMe (`Checkpoint`) | **None** (SP5). |
| Misc | GetPreferences, IsToolBuild, Print, CreateEventLogEvent, PlatformReportIncrementChoiceMade, CRCToSymbol, Container*, FileStripExtension, ResourceGetName, Color | Stub or drop. CRCToSymbol needs the symbol table. |

The full montage (out of D1 scope) adds Struggle and QTE (`Struggle_Enter`/`Exit`, `QTE_*`, ButtonMash and ChoreScrubber props), `CameraActivate`, Combat/Reticle/Navigate/DirectControl (free walk), WalkBoxes/pathing, and `Inventory_*`.

---

## Q5. Lua embedded in the treehouse's data [LOCAL `$R/lua_embedded.tsv`, `lua_census.py`]

| Where | Count | What it does |
|---|---|---|
| Script nodes `mScriptText` (`env_forestTreehouse.dlog`) | **47 nodes, 25 distinct texts**; 39 non-blocking, 8 blocking, 0 execute-on-retire, 1 diesOff | Calls (17 names incl. the Lua builtins `RenderDelay`/`Yield`/`Wait`): `Struggle_Exit` 13, `Notification_ShowChoice` 12, `Struggle_Enter` 9, `CameraActivate` 8, `RenderDelay` 7, `Yield` 7, `Notification_ShowTutorial` 4, `Dialog_StopBackground` 3, `Navigate_Enable` 2 (one commented out), and one each of `Checkpoint`, `Wait`, `Game_PreloadScene`, `Game_EndScene`, `PlayerChoice_SetSFXGender` |
| `mScriptVisCond` (treehouse dlog) | **5**: 1 `not PlayerChoice_IsFemale()` (a Conditional case); 4 literal `false` (disabled dead nodes after Jumps) | `return ` prepended, evaluated |
| `mScriptVisCond` (`ui_text.dlog`, notifications) | **11**: `Input_UseCursor()`, `not Input_UseTouch()`, `IsPlatformWiiU()`, `IsPlatformAppleTV()`, combinations | Picks the platform/input variant of tutorial text |
| Rules (data, not Lua) | 41 in the dlog: 38 Logic nodes (unconditional actions, flags 3; targets `struggle_*`, `qte_montage`, `logic_game`, `logic_inventory`, objects, UI icons, the nav camera) and 3 vis-rules (2 cases on `1 - Reuben Choice`, 1 start node on both inventory items). Chores have 2,609 `mAgentEnabledRule`s, **all empty**. | Property writes and tests |
| Chore string tracks on `logic_script` keys | 2 chores with `Script - Command`=`"Struggle_Exit()"` at 2.96 s (`cs_punchIt_2`, `choreScrubber_punchThatTree_2`); 1 with `Script - Dialog Node`=`"logic_pickingFlowers"` at 0.35 s (`cs_resourceMontage_14`) | `Game.lua` key callbacks: `DoString(value)` and `Game_RunDialog(value)` |
| Scene script | `ForestTreehouse.lua` | Entry (Q1) |
| `.lua` resources named in chores, props or scene | 0 | — |

---

## What SP4 must implement

### Engine pieces (Dart)
1. **Dialog executor** mirroring `DlgExecutor`/`DlgInstance`: instance IDs and node-instance state (1/2/3/4, stop flag), a per-frame step loop (cap 25), pause/resume/stop/wait; per-instance state (current node, current playback controller, active/pending choices, jump target, pending post-jump nodes, execution counts); preload hooks.
2. **Node kinds the treehouse uses:** Start, Exchange, Idle, Script, Logic, Choices (pre-choice, choice and post-choice child sets, `DlgConditionInput`), Wait (Time class 2), Jump (class 1 behaviours 1/2; class 3), Conditional (cases with vis-rule or vis-expression), Text, Notes and Marker (no-ops). Later dlogs also need Sequence, Parallel, Chore, Exit and CancelChoices, plus Time conditions class 1 and Rule conditions.
3. **Visibility evaluation:** Rule test plus expression, and diesOff.
4. **Rules engine:** `LogicGroup`/`LogicItem` operators, negate, comparison and actions over agent properties; logic agents from `logic.scene` with prop-chain initial values (`logic_game`, `logic_script`, `logic_inventory`, `logic_dialog`, `logic_saveload`, …).
5. **Callback bus:** node begin/end by type, dialog begin/end, choices available, property key callbacks (`Script - Command`/`Script - Dialog Node`).
6. **Ported harness modules:** `Game` (scene open/start/end, mode stack, player, scene-dialog props, preload, scene-to-script map); `GameDialog` (dialog modes and their stop rules; choice classification, ordering, timer, default and delay, interrupt, `ActivateChoice` waits); `Dialog`, `Subtitle`, `Notification`; `Checkpoint`/`SaveLoad` hooks (SP5 persistence). Later: `Struggle`, `QTE`, `Inventory`, `Navigate`/`Use`.
7. **Script actions:** typed equivalents of the 17 functions above, or a Lua 5.2 VM over a small API (decision for SP4).

### Data conversions
- **dlog → flow JSON:** stable node ids, resolved names, kind, `next`/`prev`, child sets with condition sets, per-kind payload (Exchange: chore, int priority, line ids, flags; Idle: chore, slot, override options; Script: text, blocking, onRetire, plus the translated action; Logic: rule; Jump: target name/link, class, behaviour, visibility behaviour, transparency; Wait: conditions; Choices: children, display langid, user props; vis-conditions).
- **User props**, resolved through the prop chain: `Dialog - Mode`, `Choice Display Text`, `Choice - Default/Delayed/Interrupt/Hidden/Index/Skip UI Chores`, `Choices - Timer/Delay/Disable Dialog Idle`, `Game - Load Script On End`, `Dialog - Ambient Fade Time`.
- **Logic store seed:** `logic_game.prop` and its parents with **names** (many keys are still bare CRCs — `#844c…`, location bools, `#47e8…` — so the converter needs name sources: Lua constants, dlog rules, the exe).
- **Scene config:** `Scene - Dialog`, `Scene - Dialog Node`, `Scene - Player`, `Scene - Camera`, `Scene - Chore`, `Scene - Rules`; `Script to Scene Map`, `Dialog to Scene Map`.
- **UI data for SP5:** the `ui_dialog` and `ui_notification` scenes and chores (`mouseShow` 0.4 s, `timer` 15.5 s, `timerShow`/`Hide` 0.3 s, `outOfTime` 1.5 s), and the `ui_text.dlog` text nodes with their vis variants.
- **Chore string keys:** expose `logic_script` key tracks as flow events.

### Flow-format node kinds (minimum)
`start` (mode, props); `exchange` (chore, priority, lines); `idle` (slot, chore or clear, transition); `script` (blocking, onRetire, action list or Lua); `logic` (rule actions); `choices` (pre, choices [cond: input/time/rule, display, default/delay/interrupt…], post); `wait` (time/indefinite/rule); `jump` (by name / parent / after-parent-wait; jump / jump+return / return); `conditional` (ordered cases with conditions); `text` (data); `notes`, `marker`. Edge attributes for chain context and `mRequiredCCType`, kept although their meaning is unknown.

---

## Open questions
1. **Idle slot priority:** the default `basePriority` of `"Idle Defaults: Idle Slot 1"` (only the Background slot is set to −500). The −500 + slot rule in `idle_slots.dart` is unproven. Leads: IdleSlotDefaults +0x24 [EXE 0x708960]; slot counter [EXE 0x9e4628]; IdleManager [EXE 0xdd8cf0].
2. **Does a choice jump retire the idle Exchange?** The stop path (Stop + Kill, no fade) is PROVEN; that the jump triggers it is INFERRED. Leads: 0x7c1490 → 0x7cf200 → 0x7cf010, and the +0x58 setters (0x641545, 0x7c3194).
3. **Frame timing:** does `DlgRun` execute the first node in the same frame? Latency of begin callbacks and *choices available* (queued command types in 0x7cf200)?
4. **Unknown fields:** Exchange `mFlags` (0/2/6; bit 4 set on choice-chain Exchanges), `mRequiredCCType`, Jump `mVisibilityBehavior` (1 on class-3 jumps, 2 on by-name jumps), `mChoiceTransparency`, exact `mbDiesOff` semantics, `executionCount` uses.
5. **Conditional rules:** case order, first-match behaviour, and the no-match case (the dragon-costume Conditional has no case for values 2 and 0).
6. **Scene lifecycle:** that `SceneOpen` calls the named global is INFERRED; which call closes `adv_forestTreehouse` when `ForestStage.lua` opens is unknown.
7. **UI copies:** the `ui_dialog` chore lengths come from `PC_108_UI`/`UI`; the mount order is assumed correct.
8. **Unnamed symbols:** about 20 montage start nodes, most logic and location keys, and `QTE Prompt - N` (now named).
9. **Lua VM:** translate versus embed a Lua 5.2 VM (float-number bytecode) for widening. The treehouse alone doesn't force a VM.

---

## Files
**Repo (scripts, `research/2026-10-12/sp4/`):** `ep101_lua_dump.dart` (Ep101-mount `.lua` dump + manifest), `ep101_json.dart` (Ep101-mount typed JSON by regex), `lua_bindings.py` (exe Lua binding map), `fn.py` (annotated function dump; `--start` finds the containing function), `range_strings.py` (string refs in an address range), `names_extra.py` (symbol-name candidates), `lua_census.py` (embedded-Lua census), `api_closure.py` (call closure with `--exclude`/`--callbacks`).

**Off-repo (`$R`):** `lua101/` (227 decrypted scripts + `_manifest.json`), `pseudo101/` (pseudo-decompiled), `lua_bindings.tsv`, `vtables_dlg.txt`, `*.asm` (executor and node-update dumps), `strings_*.txt`, `dlog_flat101.json`, `outline101_all.txt`, `names_sp4.txt`, `ep101json/`, `uijson/`, `lua_embedded.tsv`, `dlog_lua_snippets.txt`, `closure/`.
