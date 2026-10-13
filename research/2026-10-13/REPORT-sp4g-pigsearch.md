# SP4g research: the pig search (Ep101 `adv_wilderness`) as the next slice

Scope: where Reuben's search lives, its interactive beats in order, the mechanics our port hasn't run, how to slice it and enter it faithfully, and what makes it big.

**Tags**
- `[LOCAL …]`: game data. Sources are the treehouse slice (`/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/`: `flows/*.flow.json`, `scripts/view/*.lua`, `json/prop`), files exported with `mcsm json`, the catalog, or our repo.
- `[SIM]`: throwaway headless probes of a trial wilderness slice on our `GameSession` (1/30 s ticks).
- `[INFERRED]`: deduced; the last step was not traced.
- No `[EXE]` claims are made here; nothing was disassembled for this report.

**Scratch** (off-repo): `/Volumes/external/mcsm-data/research/2026-10-13/sp4g/`
- `wild_all.txt`: every start-node chain of `env_wilderness`.
- `chain.py`, `flowdump_all.py`, `choredump.py`: the dumpers.
- `chore_keys.txt`, `ep101_qte.txt`: the QTE, struggle and combat keys of the wilderness chores and of all 57 Ep101 chores that key QTEs.
- `qte_chores.txt`, `timed_chores.txt`: which S1 chores key `QTE - Showing Next Prompt` (430) and `QTE - Timed Button Press Enabled` (3).
- `lua_syms.json`: CRC64 → names, built from Lua strings.
- `lang.json`: the English lines of `env_wilderness` and `env_forestStage`.
- `x/json/…`: the wilderness scene, chores, props and landb, exported with `mcsm json`.
- `slice/slices/adv_wilderness/`: a **trial slice** (3.1 GB; delete when done) and its log, `slice.log`.
- `probe/wild.dart`: the probe, run with `--packages=<repo>/.dart_tool/package_config.json`. Its outputs are in `probe/{plain,debugcombat}/`, and `probe/bound_names.txt` holds the 422 names bound at boot.

## Headlines

1. **The pig search is `adv_wilderness`, not the town fair.**
   - In `ForestStage`'s `cs_reubenFlees` Reuben runs off, and the player chooses "Come on, help me find Reuben!" or "Stay here, save the machine!".
   - That start node's `Game - Load Script On End` is `Wilderness`. The search is the night forest where Jesse calls and tracks Reuben, finds him, and fights zombies. It ends with a spider struggle and Petra's arrival, which load `WildernessMine`.
   - EnderCon (`adv_townFair`, chapter 3) comes later: after `WildernessMine`, whose `cs_credits` loads `TownFair` [LOCAL].
2. **Ep101 has no timed-button QTEs anywhere.**
   - Only three S1 chores key `QTE - Timed Button Press Enabled`, and every key in Ep101 sets it to `false`.
   - The `true` writes are only in Ep102's `env_sorenCourtyard.dlog` (`qte_soren`) and `env_ellieInterior.dlog` (`qte_ellieInterior`) [LOCAL].
3. **The wilderness has no agent-prompt QTEs.** Ep101's agent prompts are elsewhere [LOCAL]:
   - TownFair `amb_blockJump`: `obj_blockSlime` and `obj_logicalGlassChickenMachine`, each with a failure cutscene;
   - WildernessTile: `obj_logicalTentacle`, with `Death()` paths;
   - NetherTrainTile: `obj_logicalSwitch`.
4. **What the wilderness does add is a lot that our port hasn't run:**
   - **combat** (Combat.lua, CombatJesse.lua and CombatZombieAI.lua, with chored movement and health);
   - **real death and retry** (`cs_youDieNow` → `Death()` → `ui_death` → `SaveLoad_AutoLoad` → `LoadGame`);
   - a **QTE with a failure dialog** (the skeleton arrow);
   - **in-world QTE prompts**, a **marker-jump QTE**, and a **losable struggle**;
   - a **station** (the burning costume), **chored movement** through the water, and a free-walk **search** with a custom input (Call Reuben: Enter or RMB);
   - dialog **Sequence** nodes.
5. **The slice builds today; the scene does not play.**
   - The `mcsm slice` trial converted 10,660 assets with 0 failures in 63 s.
   - Booted with the present seed, the scene plays `cs_enterClearing`, shows the call-Reuben tutorial (28.1 s) and the ui_main button (33.1 s), then free-walks [SIM]. Combat starts in the probe through the game's own debug-menu path, but it doesn't work in our port:
     - Sequence nodes are unsupported, so `bg_backgroundZombies` is terminated, and so would be `cs_zombieDeathBlow2` and `amb_callReuben`.
     - `AgentTurnTowards`, `AgentFacePos` and `PathAgentFaceAgent` are unbound. They were called 240 + 2 + 3,981 times in 150 s.
     - No hit ever lands. The player's swings print "Player hit!" 1,754 times while Zombie01 stays at 3 health. The zombie attacks every 1.07 s from 1.3–1.5 m, but `AgentCollide(Zombie01_hurtBox, Jesse)` is always false, so Jesse stays at 10 [SIM].
   - Death can't be retried: `LoadGame` is unbound and our `SaveGameToBundle` saves nothing.
6. **The faithful entry is a seed of ForestStage's exit state**, in the same form as the treehouse seed (REPORT-boot §7.4), then `LoadScript("Wilderness.lua")`.
   - The game's own **debug menu** (`Episode_Init` buttons "Wilderness" and "Wilderness Combat", which set `Script - Previous = "DebugMenu"`) is a second, shipped way in. It is good for tests: it starts combat directly.
   - Chapter select can't land here. There is no chapter checkpoint in the wilderness (chapter 2 is `WildernessMine` `cs_tunnelPassage`).

## Q1. Where

| Order | Script (scripts/view) | Scene | Dialog, default node | Exit (start-node `Game - Load Script On End`) |
|---|---|---|---|---|
| prologue | TheEnd.lua | adv_theEndMansion… | env_theEnd `cs_orderOfTheStone` | → ForestTreehouse |
| ch. 1 | ForestTreehouse.lua | adv_forestTreehouse | env_forestTreehouse (`Checkpoint("cs_treeHouse","101_chapter1")`) | `Game_EndScene("ForestStage")` (script node) |
| | ForestStage.lua | adv_forestStage | env_forestStage `cs_teamChoice` | `cs_reubenFlees` → **Wilderness** |
| **pig search** | **Wilderness.lua** | **adv_wilderness** (376 agents) | **env_wilderness.dlog**, `Scene - Dialog Node` = **`cs_enterClearing`** (adv_wilderness.prop) | `cs_petraArrives` / `cs_failSpiderStruggle` → **WildernessMine** |
| ch. 2 | WildernessMine.lua | adv_wildernessMine | env_wildernessMine (`Checkpoint("cs_tunnelPassage","101_chapter2")`) | `cs_credits` → TownFair |
| ch. 3 | TownFair.lua … | adv_townFair, Hall, Backstage, Destroyed | … | … → WildernessTile → NetherArrival (ch. 4) … |

The table is [LOCAL]. The mechanism comes from Game.lua:
- `OnStartNode` reads a start node's `Game - Load Script On End` and runs `Game_PreloadScene(script, nil, instanceID)`.
- That waits for the instance (`DlgWait`), then calls `Game_EndScene(script)` → `LoadScript`.

**Wilderness.lua** [LOCAL]:
- It runs `Game_NewScene("adv_wilderness","Wilderness")`. In debug only (`Game_GetDebug()` and `1 - Told Reuben to Run`), it clears that flag and calls `Game_SetSceneDialogNode("cs_combatBegins")`. Then it runs `Game_StartScene()`.
- It defines:
  - `Wilderness_AddCallReubenButton`: `UI_AddButton("ui_main_buttonCallReuben")` and `InputMapperActivate("Wilderness")`;
  - Hide and Remove versions of that;
  - `Wilderness_CallReuben`: runs `amb_callReuben` in play mode, one at a time.
- `Wilderness.imap` maps Enter, code 523 and **RMB** (on release) to Call Reuben.
- `Wilderness_CreeperChaseJesse` and `Wilderness_creepersNotice` have no caller in the flow or in the wilderness chores, so they are cut content.

## Q2. Beats, in order

**Inputs on PC** [LOCAL QuickTimeEvent.lua, Combat.lua, Struggle.lua]
- Arrow prompts take W/A/S/D or the arrow keys.
- Face prompts depend on `QTE - UI Enable Alt Keyboard Keys`:
  - with it (the prop default, **true**): x/y → **Q**, a/b → **E**;
  - with it false: y = W/↑, a = S/↓, x = A/←, b = D/→.
- A `QTE - Reset` removes every local key, so the alt keys return to their default of **true**.

Times are chore lengths [LOCAL chore exports]. QTE windows are the `Showing Next Prompt` True→False keys.

| # | Node chain (flow) | Beat type | Chores, timings | PC input | Success / failure |
|---|---|---|---|---|---|
| 1 | `cs_enterClearing`: `Checkpoint("cs_enterClearing")`; pig tracks 1, smoke trail and tree01 shown; `ChorePlay("lightswitch_wilderness_duskToNightMaster.chore")`; branch on **#b582** (the machine choice) | cutscene | b582 true (Jesse alone): `_1` 11.55 s. Else (friends came): `_2` 18.96 s + `_1a` 8.85 s. Then `tut_callReubenButton`, `Sleep(5)`, `Wilderness_AddCallReubenButton()` | — | → free walk. [SIM] friends branch: tutorial 28.1 s, button 33.1 s |
| 2 | Free-walk **search** | **free walk + triggers + useables** | Trigger nodes: `cs_enterHoofPrintTile` / `cs_enterSmokeTile` (#47e8 = 1; burning-tree background), `cs_enterPigHerdTile` (2), the burning-costume chain (3), `cs_smallCave` (4), `cs_throughWater` (4). Useables: `use_pigTracks1/2/3`, smoke trail, `use_tree01/02`, `use_well`, `use_carrot` ("Pick Up" → Carrot 1), `use_chicken`, `use_pigHerd`. NavCam and chorebox triggers. | walk (WASD/mouse), LMB use, **Enter/RMB = Call Reuben** | Call Reuben → `amb_callReuben`: hides the button, plays a Sequence of Jesse's calls, then Reuben's answer chore by #47e8 (`_10/_17/_15/_16`, 0.9–2.3 s), waits 4 s and for navigate mode, re-shows the button |
| 2a | `cs_seeBurningCostume` → station `cam_station_burningCostume` | **station** (pan camera) | `_1` 4.67 s. In the station: "Lift Wing" (`use_costume_2`) and "Stamp Out" (`use_costume_3`); Station - Dialog Exit `cs_burningCostumeExit` 4.6 s | mouse pan, LMB | Exit allowed after Lift Wing. Pig prints B01 then shown |
| 3 | `cs_throughWater` → `ChoredMovement_Start()` with Dialog End `cs_enterReubenArea`; **or** `cs_smallCave` → `use_spiderHole` → `cs_exitCave` → `cs_enterReubenArea` | **chored movement** | `move_throughWater_1` 15.1 s (no reverse, stop allowed); `cs_exitCave_1` 8.87 s; `cs_enterReubenArea_1` 2.9 s (call button removed, bush selectable) | hold **W** (forward along the chore) | Chore end → Dialog End |
| 4 | `use_wildernessBushReuben` ("Search") → `cs_findReuben` | cutscene + **4-way choice** | `_1` 6.6. With the carrot: `_8` 6.39 (Carrot → 0). Choice "I'm glad to see you!" / "You're in big trouble!" / "Let's get out of here." / silence (`_2..5`). Then `_6` (idle) 7.0, `_7` 1.7, `_9` 10.12 | choice keys / mouse | → jump (visibility script is only the comment `--false --for now…`, which returns nothing, so it is **visible**) → `cs_skeletonArrow` |
| 5 | `cs_skeletonArrow_1` (7.6 s); `QTE - Reset`; `Game - Combat Mode` = true; Prompt 1 = **right**, On Failure Play Dialog **`cs_failSkeletonArrow`**, Jump To Next Marker = false; `cs_mobSneak_2` (9.5 s) | **QTE with a failure dialog** | Window **6.287–7.284 s** (≈1.0 s); Reset at 7.484 | **D / →** | Success: the chore plays out. Failure: `cs_failSkeletonArrow_1` (2.06 s, Jesse hit), failure count +1. **Both → `cs_combatBegins`** (not lethal) |
| 6 | `cs_combatBegins` (`Checkpoint`): Combat Mode false; `_3` 9.75 s; Jesse `Combat Player - Enabled`; `bg_backgroundZombies` (Sequence); `tut_combat1`; chored movement `choredMovement_combatFirstWave_1` (10 s, Start Time 5.0, reverse allowed); Zombie01 enabled (Health 3, Damage Function ZombieHit, Damage Dialog `cs_firstHit`, Death Dialog `cs_zombieDeathBlow1`); Jesse Death Dialog **`cs_youDieNow`**; Look at Zombie01 | **combat, wave 1** | Zombie: attack range 2.1 m, throttle 1.0 s, damage **2.0**; attack chore `cs_zombieHitJesse_1` 0.94 s (Currently Attacking 0.138–0.482). Jesse: Health 10 (health.prop), post-hit invincibility 1.5 s, knockback 3.75, damage 1, attack throttle 0.45 s; hurt box `obj_swordWooden` | **W/S** forward/back along the chore; **E/Q/Enter/LMB** attack; A/D retarget | First hit → `cs_firstHit_1` (4.86 s), then the damage dialog is cleared. At health 0 → `cs_zombieDeathBlow1`. **Jesse at 0 (5 hits) → `cs_youDieNow` → `Death()`** |
| 6a | `cs_zombieDeathBlow1`: rule Timed false, Prompt 1 = **y**, Prompt 2 = **b**, Alt Keys **false**; `_2` 4.9 s with In-World on | **in-world QTE pair, marker jumps** | Windows 0.14–1.155 (marker 1 at 1.155) and 1.325–2.34 (marker 2 at 2.34) | **W/↑**, then **D/→** | No failure dialog: plays out either way → `cs_combatSecondWave` |
| 7 | `cs_combatSecondWave` (`Checkpoint`): QTE Reset; `_1` 2.5 s (Active Target Zombie02); Reuben hidden; Zombie02 and Zombie03 (Health 3 each), Death Dialog **`cs_zombieDeathBlow2`**, Move Left Dialog `combat_secondWaveToLeftSide` (that node doesn't exist; only `…Alt` does) | **combat, wave 2 (two enemies)** | as wave 1; `choredMovement_combatSecondWave_1` 10 s | as 6; **A/D** switch target (CombatJesseLeft/Right → targetNewEnemy) | `cs_zombieDeathBlow2` is a **Sequence**. First kill: kill cam (2 s), the other zombie becomes the target. Second kill: `_2_1` (2 s), **wooden sword breaks** (Sword Wooden 0), Reuben shown, QTE Reset → `cs_reubenChoice`. Death as in 6 |
| 8 | `cs_reubenChoice`: `_8` 16.4 s → **choice** "Run! I'll distract them." (→ `1 - Told Reuben to Run` = true, `_2`) / "Stay close, I'll protect you." (`_3`) / silence (`_4`); `_5` idle 8.5 | choice + **marker QTE** | Not told: Prompt 1 = **b**, Jump To Next Marker true; `_6` 13.1 s, window **3.235–4.511**, marker 1 at 4.503. Told: `_7` 3.55 s, Reuben hidden | **E** (b with the default alt keys, after the Reset) | Success jumps to the marker; no failure dialog |
| 9 | `cs_spiderAttack`: `_1` 5.1 s; `Struggle_Enter("struggle_spiderAttack")` + `amb_timerSpiderStruggle` (`bg_timerSpiderStruggle_1` **9.0 s** → `Struggle_Exit()`); wait for `Struggle - Complete`; branch on Won | **losable struggle with a finishing move** | struggle.prop defaults: rate 3.0 (0.075 per PC press → about 12 presses past 0.9), decay 0.1, Losing Allowed **true**, Death Blow Required **true**, initial scrub 0.25, damp+ 1.5; scrub `struggle_spiderScrubbable_1` 3.0 s | mash **Q/Enter/LMB**, finishing move **E** (2 s window) | Won → `struggle_spiderSuccess_1` 3.72 → `cs_petraArrives`. Lost (≤ 0.01 for more than 1.5 s, or the 9 s timer) → **`cs_failSpiderStruggle`** (21.2 s; master cut "Fail Spider Struggler Version (PAX)" 10.78 s), which **also loads WildernessMine** (not lethal) |
| 10 | `cs_petraArrives`: rule Prompt 1 = x, Alt false; `_1` (21.37 s; master "PAX Cut 8/24" 12.9 s); QTE Reset; String = 2 | cutscene (its QTE was cut: no Showing keys) | 12.9 s | — | → `Game_EndScene("WildernessMine")` → **end of slice** at `SceneOpen(adv_wildernessMine)` |

**Cut or unreachable** [LOCAL]:
- the tall-grass / creeper-sneak / Peek / panic-meter chain: `cs_mobSneak_1`, `amb_followingZombies_*`, `use_tallGrassStation`, `move_tallGrass`, `cs_zombiesCatchUp` (visibility `false`), `bg_peekRightCreeper` → `cs_failPeekCreeper`;
  - it is reached only through jumps whose visibility is `false`, and `obj_logicalTallGrass` starts hidden and is never shown;
- `cs_EndermanHitJesse_1`;
- `trigger_dialog_cs_threeRoads*`: they name a node `cs_threeRoads` that doesn't exist;
- the `combat_secondWaveTo*SideAlt` nodes, which end in Exit nodes; nothing names them.

**Deaths and retries** [LOCAL Death.lua, SaveLoad.lua, QuickTimeEvent.lua]
- The only death in the scene is Jesse at 0 health in either combat wave → `cs_youDieNow` (`Death()` first, then `cs_youDieNow_1` 4.33 s). `Death()` runs:
  1. `Preload_Scene("ui_death")`;
  2. `Callback_OnDeath`. QTE's handler sets **`QTE - Failure Count` = 10**, so `PlayerSucks()` holds after the reload;
  3. the current dialog controller is end-paused;
  4. `SceneAdd("ui_death","Death_ShowUI")`, which pushes `eModeDialogBox` (pauses the game), plays the open chore and activates `Death.imap` (Confirm/Cancel/**Enter**);
  5. on the button: the close chore, pop, `SaveLoad_AutoLoad()` → the latest save → `SaveBundle_Load` → **`LoadGame`**.
- The reload is the last `Checkpoint`: `cs_combatBegins` or `cs_combatSecondWave`.
  - `Game_NewScene` sees `Script - Current == "Wilderness"` (`mbLoadedGame`) and preloads `SaveLoad_GetCheckpointDialog()`.
  - `Game_StartScene` then runs `SaveLoad_RestoreCheckpoint()` → `Dialog_Run(file, node)`.
- The skeleton arrow, the death-blow pair, Reuben's QTE and the spider struggle **don't kill**. Their failures play a cutscene or continue.

## Q3. Mechanics we haven't run, the autopilot's rules, and engine gaps

### Rules an autopilot must follow [LOCAL Lua]

- **Arrow and face QTEs:** as SP4f, with the alt-key mapping above. The alt-key flag must be read **per agent after Resets** (`_keyFor(action, alt)` already does).
  - Wrong keys don't fail an arrow or face prompt. Only a lapse fails it (Showing → false with no success).
- **QTE with a failure dialog** (skeleton arrow): press D/→ inside 6.287–7.284 s of `cs_mobSneak_2`. On a lapse `ExecuteFailure` runs `Game_RunDialog("cs_failSkeletonArrow")`.
- **Marker QTE** (Reuben, `_6`): E inside the window; success → `JumpToNextMarker` → `Dialog_TransitionToTime(4.503, 0.5)`. This uses `ChoreGetPropertyKeysAsStrings` (bound in SP4f).
- **Agent prompts** (not here; TownFair, WildernessTile, NetherTrainTile):
  - The prompt names an agent that has `Game Selectable`. `ShowNextPrompt` makes it selectable and visible, then runs `Reticle_EnableSelection(true)`, `ReticleSelection_HideDots(false)` and `ReticleSelection_Update()`.
  - Success needs `QTE_Trigger`: **LMB** (or codes 520/521) with `Reticle_GetSelectedAgent()` equal to that agent → `ExecuteAction(agentName)`.
  - So the autopilot must put the reticle or cursor on the agent before clicking. Posting an LMB "on" the agent is not enough unless our input makes it the reticle's selection.
  - `PlayerSucks` never auto-succeeds an agent prompt (`not AgentExists(prompt)`).
- **Timed button presses** (Ep102 only):
  - Only a/b/x/y prompts with `QTE - Timed Button Press Enabled` are timed.
  - The target is the time of that prompt's Showing=False key, minus `Timed Button Press Window` (0.5). It reads the agent's `promptKeys`, so it needs `actionController` from `GetAssociatedChoreProperties`.
  - It is "ready" once `target − controllerTime ≤ 0.3` (×1.5 = 0.45 in touch mode; `PlayerSucks()` is false whenever a timed button exists). Ready stays true until Showing turns false.
  - **Success window = the last W + 0.3 = 0.8 s of the prompt.** A press **before** ready is an immediate failure, and the agent is locked, so there is only one try.
  - UI: `ui_action_promptShowTimedKeyboard{Up,Down,Left,Right|q|e}` (paused, `ControllerSetTimePercent(1 − promptTime/totalTime)`), then `ui_action_promptSucceedTimed` or `ui_action_promptFailTimed`.
  - A 0.3 s-reaction autopilot would fail these. It must wait for ready.
- **Combat** (Combat.lua and CombatJesse.lua):
  1. In `eModeCombat`, hold **W** to scrub the chored movement toward the enemy.
  2. Press an attack key (E/Q/Enter/LMB) at ≥ 0.45 s intervals. `CombatJesseAttack` swings within 3.3 × 1.25 m of an on-screen enemy and plays a random `swingSwordFast{A,B,C}Combat` (lunge beyond 3.25 m).
  3. The hit lands when the swing chore keys `Combat Player - Currently Attacking` and `EvalHit` passes: angle to target ≤ 55° and `AgentCollide(sword, enemy)`.
  4. Three hits kill a zombie.
  5. Keep the zombie's swings off Jesse: back off with S (`CombatJesseReverse`), or out-hit it. Jesse survives four hits; post-hit invincibility is 1.5 s.
  6. In wave 2, A/D switches target.
- **Losable struggle** (spider): mash from the start (decay 0.1, rest rule after 0.6 s idle), then **E** in the 2 s death-blow window, all inside the 9 s timer. The SP4f autopilot already does this.
- **Chored movement** (water): hold W until the chore's end runs Dialog End.
- **Free walk:** a route (an input script like `apps/mcsm_player/tool/routes/adv_forestTreehouse.json`):
  1. clearing → water trigger (or cave → spider hole);
  2. the bush ("Search");
  3. optional detours for the carrot, tracks and costume.
- **Swipe** (Swipe.lua) only runs in touch / AppleTV mode (`QTE_IsTouchMode`), so not on PC.
- **Chase** (`Chase_InitializeFreerun` in TownFairDestroyed and WildernessTile) is a QTE `Player Movement Script` free-run with A/D lateral movement. It is not in the wilderness.

### Engine gaps

Coverage: every engine name these scripts call, checked against the 422 names bound at boot (`probe/bound_names.txt`, the `session.apiBound` of a booted session).

**Unbound names** (logged "X not implemented"):

| Name | Called from | Effect |
|---|---|---|
| `AgentTurnTowards` | CombatJesse `update` (rotation node), ZombieHit, CreeperChase | **called in combat** [SIM] |
| `AgentFacePos` | CombatJesse (rotation and orientation nodes); flow script `AgentFacePos("Zombie02","Jesse")` | **called in combat** [SIM] |
| `PathAgentFaceAgent` | ZombieAttack | **called in combat**, 3,981 calls in 150 s [SIM] |
| `PhysicsMoveAgentToByTime` | ZombieHit (knock-back) | on every zombie hit |
| `ChoreGetBlockingKeysTable` | `ChoredMovement_SetTimeAtAgentPosition` ← `CombatJesseDamaged` | on every hit Jesse takes |
| `ControllerFadeIn` | `CombatJesseReverse` | when backing off |
| `LoadGame`, `BundleGetResources` | SaveBundles (death → reload) | death retry |
| `ResourceCopy`, `ResourceDelete`, `ResourceGetNames`, `Unload`, `SymbolToString`, `ChoreSetLength`, `AgentIsUnderCursor` (touch only), `AgentDistanceToAgent` (creeper AI, unused here), `InputMapperAddEvent` (tool build only) | elsewhere | not on this path |

**Non-name gaps:**
1. **Dialog Sequence nodes** are unsupported in `mcsm_flow`: "unsupported node kind sequence … terminating instance" [SIM]. The wilderness has 7:
   - `amb_callReuben` (two of them);
   - `bg_backgroundZombies`, `bg_zombieMoans`;
   - **`cs_zombieDeathBlow2`**: the wave-2 kill logic, the only path to `cs_reubenChoice`;
   - two more.

   Exit nodes in mode 1 are also unsupported (two). Sequence needs the exe's DlgNodeSequence semantics traced: `playbackMode`, `lifetimeMode`, element `repeat` / `playPosition`, and `criteria`.
2. **Combat doesn't connect** [SIM, cause INFERRED]:
   - Collision checks: `AgentCollide` with runtime-created dummies (`Zombie01_hurtBox` from `AgentCreate("dummy")`, extents set through `AgentGetSceneProperties` after creation, `AgentAttachToNode(…,"wrist_R")`), and the sword hurt box `obj_swordWooden`.
   - The angle test: `AgentGetAnglesTo` against a rotation node that never turns, because AgentTurnTowards and AgentFacePos are unbound.
   - Also, holding W moved Jesse from 1.30 m to 1.51 m from the zombie instead of closer. Check the chored-movement direction.
3. **Save and reload:** `SaveGameToBundle` is a stub, and `LoadGame` is missing. Death can't retry. What a bundle holds, and how `LoadGame` resets with `loaded`, need tracing (SP5 scope per decision-sp4, but death needs it now).
4. **Idle `.anm`s:** walk-animator base layers given as an animation (`AnimOrChore.mhAnim`) are skipped: "Walk Animation - Idle is an animation (…anm), not played". 31 warnings: zombies, pigs, creepers, skeleton, the chicken's face [SIM].
5. **Slice closure misses flow-script literals.** `lightswitch_wilderness_duskToNightMaster.chore` (the dusk-to-night lighting) is missing from the trial slice.
   - `luaStringConstants` reads only `.lua` chunks (`tools/mcsm/lib/src/lua_names.dart`). Literals in dlog Script and visibility text are used for naming but are not roots.
   - It is the only file-named literal in `env_wilderness` scripts that is missing [LOCAL trial manifest].
6. **Systems first exercised here** (bound, but no test has run them):
   - **ChoredMovement** (`Callback_OnPostUpdate`, joystick direction);
   - **Station** (`cam_station_burningCostume`, pan-cam chores, `Station.imap`, `ui_station`);
   - **Health UI** (`ui_health`);
   - **combat UI** (`ui_combat`: arrows, weapon icon via `ShaderOverrideAllTextures`, enemy toon-outline colours);
   - **`UI_AddButton`** (ui_main; worked [SIM]);
   - **Notification tutorials** (worked [SIM]);
   - **in-world QTE icons** (`ui_actionInWorld_y_icon` / `_b_icon`, agents of adv_wilderness).

## Q4. Slicing and booting

### Slice command

The trial ran this, minus `--views` and with the output in scratch [SIM: 10,660 converted, 0 failed, 63 s, 3.1 GB, 664 agents]:

```
dart run tools/mcsm/bin/mcsm.dart slice s1 adv_wilderness.scene --out=/Volumes/external/mcsm-data/converted/s1 --views --add-scenes=logic.scene,ui_overlay.scene,ui_dialog.scene,ui_inventory.scene,ui_subtitle.scene,ui_reticle.scene,ui_menuPause.scene,ui_bgMusic_menuPause.scene,ui_header.scene,ui_headerBig.scene,ui_listButton.scene,ui_listButtonBig.scene,ui_listSlider.scene,ui_listSliderBig.scene,ui_listToggle.scene,ui_listToggleBig.scene,ui_navHelp_button.scene,ui_popup.scene,ui_popupBig.scene,ui_popupButton.scene,ui_popupButtonBig.scene,ui_tooltipDisplay.scene,ui_notification.scene,ui_struggle.scene,ui_action.scene,ui_main.scene,ui_combat.scene,ui_health.scene,ui_death.scene,ui_station.scene,ui_dialogBox.scene
```

**Added scenes beyond the treehouse set:**

| Scene | Added by | Why it's needed |
|---|---|---|
| `ui_main` | `UI_AddButton` | the call-Reuben button |
| `ui_combat` | CombatJesse | the combat UI |
| `ui_health` | Health.lua | the hearts |
| `ui_death` | Death.lua | the death screen |
| `ui_station` | Station.lua | the burning-costume station |
| `ui_dialogBox` | DialogBox | dialog boxes |

`ui_peek` and `ui_panicMeter` (used only by the cut sneak) are optional; the trial included them.

**Two follow-ups:**
- Add dlog script literals to the closure roots (gap 5), or until then add the lightswitch chore by hand.
- `ui_navHelp_button.scene is not in the boot`: the same warning as the treehouse.

**What the trial slice already holds** [LOCAL]: `ui_main_buttonCallReuben.prop`, `Wilderness.imap`, `Combat.imap`, `Death.imap`, `Station.imap`, `adv_wildernessCombatEnemy.wbox`, every timed-prompt chore family, and the WildernessMine dlog.

### What the scene reads on entry [LOCAL]

- **`logic_script`:**
  - `Script - Current`: equal to "Wilderness" means the loaded-game path (checkpoint restore, no enter cutscene).
  - `Script - Previous`: "DebugMenu" means `Game_GetDebug()`, which allows the Told-Reuben jump to `cs_combatBegins` and the "Skip Enter Cutscenes" pref.
- **`logic_game`:**
  - **#b582ad64bc5167de**: true if "Stay here, save the machine!" was chosen in ForestStage `cs_reubenFlees`. It picks the `cs_enterClearing` branch.
  - `#47e825f8d889bb0b`: the search area 0–4, written in the scene.
  - `#d31b8bd52e57ba3b` (`amb_callReuben`) and `#104155fc78d867cf` (a start node's visibility): no Ep101 flow writes them, so they are false [INFERRED].
  - `1 - Told Reuben to Run`: written in the scene, and read later by the Ep101 scripts (Episode.lua's Reuben black eye, TownFair).
  - `Game - Combat Mode`: removed on a fresh entry.
  - `bEnteredWilderness`: written on start.
  - `act`: 1.
- **`logic_inventory`:**
  - Carrot (in the scene);
  - Sword Wooden (shown; broken in wave 2);
  - Flint and Steel (shown);
  - `Inventory - Sword Gold` (Episode.lua).
- **Prefs:**
  - `QTE - Failure Count` (reset to 0 on a fresh scene open);
  - `Skip Enter Cutscenes` (debug only).
- **Jesse's gender:** the JesseMale/Female sets (`--jesse`) and `logic_genderSFX`.
- **Not read:** `1 - Build Choice` and the other treehouse/ForestStage choices (`#5c2f…`, `#cc27…`). They matter only for later scenes (TownFair's launcher reads Build Choice).

### Entry methods, most faithful first

1. **Seed ForestStage's exit, as for the treehouse (recommended).** This is what `Game_EndScene("Wilderness")` leaves: REPORT-boot §7.4's seed plus the scenes in between. In `seedSliceEntry(script: 'Wilderness.lua')` with a preset:
   - **prefs:** Current SubProject "Minecraft101", Saved Game Bundle "saveslot1.bundle", slot `Player Choice` 4 (male);
   - **`logic_script`:** Current "ForestStage", Previous "ForestStage" (EndScene copies Current into Previous);
   - **`logic_game`:**
     - bEnteredTheEnd, bEnteredForestTreehouse and bEnteredForestStage true;
     - `logic_genderSFX` 1;
     - `1 - Build Choice` n and `#5c2f…` n (treehouse choices);
     - `#cc27…` n (ForestStage);
     - **`#b582…`** per the preset (choice 1 = false, choice 2 = true);
   - **`logic_inventory`:** Flint and Steel 1, Sword Wooden 1, Shears 0 (the treehouse writes these; the montage ends with Shears 0);
   - **`logic_saveload`:** Checkpoint Dialog File "env_forestStage.dlog", Node "cs_teamChoice", `SaveLoad - Chapter ID` "101_chapter1" [INFERRED: the chapter ID carries over];
   - **pending:** `LoadScript("Wilderness.lua")`, loaded = false.

   Keep the choice values as a named preset: "friends" (b582 false) and "alone" (b582 true).
2. **The game's own debug menu** (shipped; `IsDebugBuild()` is true in GOG and F1 opens it from the main menu). It's for tests. `DebugMenu_OnPressButton` runs:
   1. the button's command, e.g. `LogicSet("1 - Told Reuben to Run", true)` for "Wilderness Combat";
   2. `Callback_DebugMenuLoadScript`, which writes `Script - Previous = "DebugMenu"` (GameOverrides);
   3. `LoadScript("Wilderness.lua")`.

   Side effects: Episode.lua's `OnSetPlayer` adds Flint and Steel plus Wooden Sword (act 1), and Wilderness.lua jumps to `cs_combatBegins`.

   The probe seeded these two props directly, because `LogicSet` doesn't exist before `_system.lua`: write `logic_script` / `logic_game` props in the seed.
3. **Checkpoint entry** (`cs_combatBegins` / `cs_combatSecondWave`), once LoadGame exists:
   - `Script - Current` "Wilderness", `logic_saveload` Checkpoint File/Node, `LoadScript` with loaded = true;
   - then `Game_NewScene` preloads the checkpoint dialog and `Game_StartScene` → `SaveLoad_RestoreCheckpoint()`.

   A real save also restores the scene agents' runtime props, so this is only partial without a bundle format.
4. **Chapter select doesn't apply.**
   - The menu chapter picker (`Menu_Rewind`) loads a save made at a `Checkpoint(node, "101_chapterN")`. `chapters.dlog` only supplies names and thumbnails.
   - The wilderness has no chapter checkpoint; chapter 2 starts in WildernessMine.

## Q5. Size and risk

- **Size** [SIM trial]:

  | Slice | Assets | On disk | Agents (total) | Agents (own scene) | Animations | Meshes | Textures |
  |---|---|---|---|---|---|---|---|
  | wilderness | 10,660 | 3.1 GB | 664 | 376 | 3,831 | 349 | 413 |
  | treehouse | 10,768 | 3.1 GB | 500 | 287 | 3,232 | 1,109 | 468 |

  The wilderness also has 23 rigs, 30 skeletons and 10 particle sets. Conversion is not the risk.
- **Cast:**
  - Jesse, Reuben, Petra, Olivia, Axel;
  - 6 zombies (3 fight), 9 creepers (background), 3 spiders, a skeleton, 5 pigs, a chicken.
  - Most of the mobs idle on `.anm`s our walk animator skips (gap 4).
- **New systems** (largest first):
  1. **Combat**: three Lua modules over collision, attach-to-node, facing, knock-back physics and chored movement; currently broken.
  2. **Dialog Sequence nodes**, which need exe tracing.
  3. **Save/load for the death retry**, which needs exe tracing.
  4. **Station**.
  5. **Chored movement**.
  6. The **free-walk route**: a large map with tiles, triggers and NavCams.
  7. The **night look**: fog, LightEnv, the dusk-to-night lightswitch master chore, fire and smoke particles (burning tree and costume), torches, water splashes, foliage grass covers.
- **Choice permutations:** the machine choice, the carrot (two tiles; "whichever tile is visited first"), the Reuben choices, and Told Reuben to Run (which changes the QTE in beat 8 and later scenes).
- **If the goal is specifically timed presses and agent prompts:**
  - agent prompts: TownFair (`amb_blockJump`: up, then `obj_blockSlime`, then `obj_logicalGlassChickenMachine`, with failure cutscenes `cs_failBlockJump` / `cs_failBreakGlass`, all → `cs_chickenMayhem`) or WildernessTile (`obj_logicalTentacle` plus `Death()`);
  - timed presses: Ep102 (`env_sorenCourtyard`, `env_ellieInterior`).

## Confidence

**High:**
- the scene order and exits;
- the beat inventory, keys, windows and chore lengths (from data);
- the alt-key reset behaviour;
- the death and reload Lua path;
- no timed presses in Ep101 (a scan of every S1 chore, scene, dlog and prop);
- the unbound names;
- the Sequence gap and the missing lightswitch chore [SIM/LOCAL].

**Medium:**
- the cause of the combat no-hit (seen [SIM]; cause INFERRED);
- the spider struggle's no-input loss time;
- `#d31b` and `#104155` defaulting to false.

## Open

- Names of the logic keys `#b582`, `#47e8`, `#5c2f`, `#cc27`, `#d31b`, `#104155`, `#14a16`. The CRC64 search over Lua and flow strings found none; the semantics above come from where they are written.
- Exe semantics of DlgNodeSequence, and of Exit in a mode-1 run.
- The contents of `SaveGameToBundle` / `LoadGame`; what a checkpoint reload restores.
- Why `AgentCollide` fails for the zombie wrist hurt box and the sword, and the chored-movement direction under W.
- The Ep102 timed-press nodes (`env_sorenCourtyard`, `env_ellieInterior`): which start nodes and chores, if timed presses are to be tested.
- Whether retail players can reach the debug menu in an episode (it is wired from Menu_Main via DebugLoader, F1); not needed for our entry.
