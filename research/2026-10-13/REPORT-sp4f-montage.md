# SP4f research: the resource montage (struggles, chore scrubbers, timed collectathons, QTEs) to `Game_EndScene("ForestStage")`

Scope: everything from `cs_resourceMontage` to the scene change. It covers what each interactive beat is, the Lua that runs it, the input it takes on PC, how it ends, what our engine lacks, the UI it shows, why a run with no input waits so long, and the end-of-slice boundary.

**Tags**
- `[EXE 0x…]`: S1 GOG `GameApp.exe`, read in the disassembly (`research/2026-10-12/sp4e/S/d.sh`).
- `[LOCAL …]`: game data in the slice (`/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/`: `scripts/view/*.lua`, `flows/env_forestTreehouse.flow.json`, `json/chore`, `json/scene`, `json/prop`) or in the catalog.
- `[SIM]`: our headless `GameSession` (1/30 s ticks, the free-walk route), run as throwaway probes. The probes are deleted.
- `[INFERRED]`: deduced; the last step was not traced.

**Scratch** (off-repo): `/Volumes/external/mcsm-data/research/2026-10-13/sp4f/`
- `flowdump.py`, `choredump.py`, `crc64.py`, `extra_syms.json`: the dumpers, with symbols resolved from Lua strings.
- `montage_flow_full.txt`, `unnamed_chains.txt`: the montage dialog graph.
- `chore_*.txt`: the chore dumps, master cuts included.
- `x/json/scene/ui_struggle.scene.json`, `x/json/scene/ui_action.scene.json`, `x/json/chore/ui_struggle_*`: the UI scenes and chores, exported with `mcsm json`.
- `probe/{nomash,mash,mashfake,mashfake2}.{log.txt,events.jsonl,probe.txt}` and `probe/bound.txt`: the probe outputs.

## Headlines

1. **The montage cannot fail.** It is one Ambient dialog chain of chores. Every struggle has `Struggle - Losing Allowed = false`. The QTEs have no failure dialog and `QTE - UI Show Failure = false`. With no input, each beat simply runs out its chore. Input only shortens beats, or adds push-up and sit-up actions.
2. **The long waits are in the data, not an engine bug.** Each struggle beat's exchange chore plays its master cut [EXE `Chore::Play` → `GetMasterCut` 0x6eda60/0x6ec000, SP3f], and that cut is the timeout:

   | Beat | Master cut | Length |
   |---|---|---|
   | `_11` | "(punching Sand)" | 60.0 s |
   | `timerCollectathon2-2` | — | 60.0 s |
   | `timerCollectathon2-4` | — | 30.0 s |
   | `_16` | "(punching Tree 02)" | 45.6 s |

   Our times (382.5→442.6, 468.0→528.1, 528.2→558.2, 558.3→603.9) equal these lengths plus one frame. The real game, with no input, waits just as long [LOCAL + EXE rule].
3. **Mashing can't end a struggle in our port, because `ui_struggle.scene` is not in the slice.**
   - `Struggle.lua`'s `Display()` spin-waits `while not AgentExists("ui_struggle_mashProgressFill") or AgentIsHidden(…) do Yield() end`. That agent lives only in `ui_struggle.scene`.
   - So `Update()` never reaches the line that copies the mash percentage into `Chore Scrubber - Percentage Desired`, or the completion test.
   - Scrubbing never moves, `Finish()` never runs, and the "skip ahead" dialog never starts.
   - [SIM, mash probe] `Button Mash - Current Percentage` rises to 1.01 while `Chore Scrubber - Percentage Current/Desired` stay 0.
   - [SIM, stand-in probe] With a visible stand-in `ui_struggle_mashProgressFill` in `ui_overlay`, every struggle completed and jumped to its `Struggle - Dialog End`, and the montage reached `Game_EndScene` at 476.3 s instead of 620.1 s.
   - `ui_action.scene` (the QTE prompts) is missing too. Our scene processor drops a `SceneAdd` of an unknown scene without a word (`packages/mcsm_game/lib/src/scenes.dart` `process`: `if (s == null) continue;`).
4. **Only two engine names used by the montage scripts are unbound:**
   - `ChoreGetPropertyKeysAsStrings` [EXE 0x76ced0]. QTE marker jumps and prompt indexing need it.
   - `SceneRestoreAllAgents` [EXE 0x73b000]. The QTE UI resets need it.

   Every other engine call made by `Struggle`, `ButtonMash`, `ChoreScrubber`, `QuickTimeEvent`, `QuickTimeEvent_UI` and `Swipe` is bound.
5. **The QTEs already work in our port**, apart from the marker jump. Push-ups (S/↓), one-handed push-ups (Q/E alternating) and sit-ups (W/↑) fire their action dialogs [SIM mash probe].
6. **The `Struggle_Exit()` key in the tree-punch scrub chore is disabled.** `choreScrubber_punchThatTree_2`'s master cut has a `logic_script` `Script - Command = 'Struggle_Exit()'` key at 2.963 s, but its value flag is `0x5100001`. Flag 0x1 means disabled (parked, 0x6b3710; `docs/formats/narrative.md`), so it never fires, in the exe or in ours [LOCAL + SIM]. The tree punch therefore always ends with the death blow (E) → `cs_punchIt`, or with the 45.6 s timeout.
7. **End of slice.** `Game_EndScene("ForestStage")` leads to `LoadScript("ForestStage.lua")`, a deferred full Lua reset. The new state then calls `SceneOpen("adv_forestStage")`, which is not in the slice. The faithful stop is to end the slice at the moment the ForestStage `SceneOpen` (or the `LoadScript`) is reached (Q6).

## Q1. Inventory of the montage beats, in order

The graph comes from `flows/env_forestTreehouse.flow.json`.
- Unnamed start nodes were named by CRC64 of guessed names: `timer_collectaton1`, `timer_pickingFlowers`, `timer_collectaton2-1/-2/-3/-4`, `cs_punchThatTree`, `cs_reubenGaze`, `logic_pickingFlowers`.
- When the running instance jumps into a start node with a different mode, `Dialog_OnStart` re-begins that instance in the new mode [LOCAL GameDialog.lua:1060]. The chain therefore runs as **Ambient** from `be5220` onward.

"t" is the runtime start time in our no-input run; "dur" is the time it takes with no input.

| # | t / dur | Start node (mode) → setup → exchange chore | Beat type | Input (PC) | End: success / timeout |
|---|---|---|---|---|---|
| 0 | 361.6 / 5.8 | `cs_resourceMontage` (Cutscene): Combat Mode = true; Reuben, banners and armor stand not selectable; `_6` | cutscene | — | chore end → `be5220` |
| 1 | 367.4 / 5.3 | `be5220` (Ambient): `Navigate_Enable(false)`; `Struggle_Enter("struggle_punchFirstTree")`; `_7` (5.25 s) | **chore-scrubber struggle**. Rate 0.9, decay 0, damp+ 0, scrub `struggle_slowPunchTree_1` (8 s), no death blow, Dialog End `cs_reubenGaze` | mash Q / Enter / LMB | 0.95 × 8 s ≈ 7.6 s at 1× scrub is more than 5.25 s, so it **always times out**. → `cs_reubenGaze`: `Struggle_Exit`, `_8` |
| 2 | 374.8 / 5.6 | `a07592` (Ambient): QTE Prompt 1 = `down`, alt keys false, Marker Transition 0.8; `_9` | **repeatable QTE** (push-ups); Showing Next Prompt True −0.5…5.175; On Success Play Dialog `action_pushUp`; UI In-World | S or ↓ | Each hit runs `action_pushUp` (1.0 s); the prompt re-arms; throttled +0.5 s after a success. Timeout: chore end, then `Dialog_StopBackground()` |
| 3 | 380.4 / 2.1 | `c06ae1` (Cutscene): QTE Reset; `_10` | cutscene | — | → `timer_collectaton1` |
| 4 | 382.5 / **60.1** | `timer_collectaton1` (Ambient): `struggle_gatherResources` rate 2.0, decay 0, damp+ 5, scrub `choreScrubber_collectaton1_1` (3.59 s), Dialog End `timer_jesseStrugglesWithSquid`; `_11` (master **60 s**) | **timed collectathon** (punch sand) | mash | Success: scrub ≥ 0.95 → `Finish` → Dialog End (about 18 presses). Timeout: 60 s |
| 5 | 442.6 / 3.5 | `timer_jesseStrugglesWithSquid`: `Struggle_Exit`; `Struggle_Enter("struggle_squid")`; timer chore (3.37 s); decay keyed 1→2→1.7→1.4→10 | **cosmetic struggle** (rate 10.5, damp− 2, no Dialog End, scrubs `struggle.chore`) | mash | The flow always waits for the 3.37 s chore → `ab6fa4` |
| 6 | 446.1 / 10.1 | `ab6fa4`: Jesse idle = one-arm push-up ready; Prompt 1 = `x`, On Success `action_alternatingOneHandedPushUpRight`, alt keys **true**, transition 0.25; `_15` | **alternating repeatable QTE** | **Q** for x, then **E** for b, alternating | Each action chore swaps the prompt (x↔b) and On Success (Right↔Left). Timeout at `_15` end (10 s) |
| 7 | 456.2 / 6.6 | `timer_pickingFlowers`: QTE Reset; `_14` (6.565 s); at 0.353 s the master sets `Script - Dialog Node = 'logic_pickingFlowers'` → `struggle_punchTrees` (rate 0.75, damp+ 8, scrub `pickingUpFlowers_1` 10 s, Dialog End `timer_collectaton2-1`) | **timed collectathon** (flowers) | mash | Success: about 48 presses in about 6 s. Timeout: `_14` end |
| 8 | 462.9 / 5.1 | `timer_collectaton2-1`: `Struggle_Exit`; Prompt 1 = `up`, alt keys true; `cs_timerCollectathon2-1` (5 s), On Success `action_sitUp` | **repeatable QTE** (sit-ups) | W or ↑ | Each hit runs `action_sitUp` (0.95 s); prompt ends at the chore's Reset (4.061 s) |
| 9 | 468.0 / **60.1** | `timer_collectaton2-2`: rate 2.0, damp+ 5, scrub `collectaton2-2_1` (2.81 s), Dialog End `timer_collectaton2-4`; `cs_timerCollectathon2-2` (**60 s**) | **timed collectathon** (stone) | mash | Success: about 18 presses. Timeout: 60 s |
| 10 | 528.2 / **30.1** | `timer_collectaton2-4`: rate 2.0, **damp+ 0**, scrub `collectaton2-4_1` (4.25 s), Dialog End `cs_punchThatTree`; `cs_timerCollectathon2-4` (**30 s**) | **timed collectathon** (sheep) | mash | Success needs ≥ 0.95 × 4.25 ≈ 4.0 s (damp 0 = 1× scrub). Timeout: 30 s |
| 11 | 558.3 / **45.7** | `cs_punchThatTree`: punchTrees rate 2.0, damp+ 0, scrub `choreScrubber_punchThatTree_2` (4.158 s), **Death Blow Required**, Dialog End `cs_punchIt`; `_16` (**45.6 s**) | **struggle with a finishing move** | mash Q / Enter / LMB, then **E** within the 2 s death-blow window | E in the window → `ui_struggle_mashFinishKeyboardPress` → `Finish` → `cs_punchIt` (Cutscene, `cs_punchIt_2` 2 s). Lapsed window: the mash % resets, mashing is blocked 1 s, retry. Timeout: 45.6 s |
| 12 | 603.9 / 16.2 | `d2f156`: `Struggle_Exit`; Prompt 1 = `up`; `_1` (15 s): Showing True 5.71→9.536, Marker ID 1 at 9.547; music stops 9.547; `ui_overlay_fadeOut` 12.75→15 | **marker QTE** ("hands in, jump") | W or ↑ (any key if `PlayerSucks`) | Success: `JumpToNextMarker` → `Dialog_TransitionToTime(9.547, 0)` — **needs `ChoreGetPropertyKeysAsStrings`**. Then Shears = 0, Combat Mode = false, `Game_EndScene("ForestStage")` |

Notes
- **Why a completed struggle skips ahead.** A struggle's Dialog End node starts a new dialog instance whose `Dialog_OnBegin` calls `Dialog_StopAmbient()`, stopping the montage instance that was waiting on its timer chore [LOCAL GameDialog.lua:789–819]. In every case the Dialog End node is the node the timeout path jumps to anyway.
- **Never reached:** `choreScrubber_*` start nodes, `timer_collectaton2-3`, logic nodes `a39163`, `839d37`, script `d6e418` (visibility false or unreferenced).
- **No death in the montage; no timed-button QTEs.**
- **QTE failures are counted** (`QTE - Failure Count`, capped at 5; a success subtracts 1). With no input, beats 2, 6 and 8 each count one failure, so `PlayerSucks()` is true by beat 12: the scene slows to time scale 0.9 (ramping 0.17/s) and any action key satisfies a single non-agent prompt. A frame time over 0.034 s (below about 29.4 fps) also makes `PlayerSucks()` true [LOCAL QuickTimeEvent.lua:90–101, 461–468].

## Q2. The mechanics (Lua rules)

### Struggle (`Struggle.lua`)

- **`Struggle_Enter(agent)`:** `Game_PushMode(eModeStruggle)` (reticle off, cursor hidden, navigation off); removes the local mash %, Complete and Won; plays up to 3 `Struggle - Chores`; sets `Button Mash - Enabled`, `Chore Scrubber - Chore = Struggle - Scrubbable Chore`, `Chore Scrubber - Enabled = true`; `ThreadStart(AddScene)`; `ButtonMash_DoTheMash` once.
- **`AddScene`:** `SceneAdd("ui_struggle")`, `RenderDelay(1)`, `Yield`; `ThreadStart(Monitor)`; `ButtonMash_Init` (mash % 0); `ChoreScrubber_Init`; `ChorePlay("ui_struggle_mashShowKeyboard")` (PC path); `InputMapperActivate("Struggle.imap")`.
- **`Monitor`** calls `Update()` every frame while `Struggle - Complete` is false. `Update`:
  - **Death-blow window** (open while `now − mDeathBlowReadyStart < 2.0`): mashing disabled; no death blow required (or God Mode) → `Finish()`; otherwise `Display()` and return.
  - **Window lapsed:** `PropertyRemove(mash %)`, mashing on, one free mash, mashing blocked for 1 s, `mashShowKeyboard` again, finish icons hidden, fill shown, `mDeathBlowForbiddenStart = now`.
  - **Rest rule** (decay > 0 only): more than 0.6 s since the last mash and mash % above 0.25 → mash % = 0.25, mashing blocked until a 0.75 s sleep loop clears it (that thread never exits — a quirk to keep).
  - `Display()` — where our port hangs (headline 3).
  - Unless paused: `Chore Scrubber - Percentage Desired = Button Mash - Current Percentage`.
  - `completion = Chore Scrubber - Percentage Current`: ≤ 0.01 for over 1.5 s with Losing Allowed → complete (lost); ≥ 0.95 and more than 1 s after `mDeathBlowForbiddenStart` → `mDeathBlowReadyStart = now`.
- **`Finish()`:** Won = true, Complete = true, Paused = false; non-empty `Struggle - Dialog End` → `Game_RunDialog(it, false)`; `Deactivate(true)` (waits for the finishing-move chore, kills the UI controllers, `SceneRemove("ui_struggle")`); `Struggle_Exit()`.
- **`Struggle_Exit(delay)`:** multiplier 1; `InputMapperDeactivate`; mash disabled, Complete = true; a thread disables the scrubber (fade out, kill) and kills the struggle chores; `Deactivate()`; `Game_PopMode(eModeStruggle)`.
- **Death blow:** E → `Struggle_OnDeathBlowB`; with `Input_UseCursor()` any death-blow key → `DoDeathBlow`: `RenderDelay(1)`; window open → kill the UI chores, `ChorePlay("ui_struggle_mashFinishKeyboardPress")`, `Finish()`.
- **Mash handlers:** `Struggle_OnMash` is ignored while `mbPreventMash` or Paused; otherwise `ButtonMash_DoTheMash(agent, 0.5 if Input_UseCursor() else 1)`. `Struggle_OnMouseL` mashes unless the click hit a Game-Selectable agent in another scene.

### Button mash (`ButtonMash.lua`)

- **Per press:** `inc = max(1, GetFrameTime() × 20.191177) × Rate × 0.05 × multiplier` (PC multiplier 0.5 → `rate × 0.025` at about 20 fps or better); clamped to Max Percentage when above 0; with `Cap Percentage at 1` any value above 0.9 becomes **1.01**; ignored when the scene time scale is ≤ 0.

  | Rate | Gain per press | Presses to pass 0.9 |
  |---|---|---|
  | 0.9 | 0.0225 | 40 |
  | 2.0 | 0.05 | 18 |
  | 0.75 | 0.01875 | 48 |
  | 10.5 (squid) | 0.2625 | 4 |

- **Decay:** `MonitorThread` on a fixed 0.04 s accumulator; each step with no mash does `% −= decay × 0.04` (floor 0); the thread exits when the scene time scale is ≤ 0 and restarts on the next mash. Key auto-repeat is dropped [EXE 0x9f1b72], so **only distinct presses count**.

### Chore scrubber (`ChoreScrubber.lua`)

- **On enable** (`Update` thread): `RenderDelay(1)`; `ChorePlayOnAgent(chore, agentName, Priority = 10000)` = `ChorePlay(chore, prio, "default", agentName)` (master cut); `FadeIn` (no-op at fade 0); `ControllerPause`; Current = Desired = Initial; `ControllerSetTime(initial × length)`; then every frame while Current ≠ Desired: `p = GetPercent()`, `ControllerSetTimePercent(p)`, `Current = p`.
- **`GetPercent`** (Desired clamped 0..1): **damp = 0** → `cur ± frameTime / ControllerGetLength` (real-time playback toward the target, no stop at it, so it jitters); **damp > 0** → `factor = Δ × min(damp × dt, 1)`, magnitude clamped to `[Speed Min × dt, Speed Max × dt]` (0, 5 × dt); |Δ| ≤ 0.001 snaps.
- **Disable:** `FadeOut` (0), `ControllerKill`; transient chore values restore.

### QTE (`QuickTimeEvent.lua`, `QuickTimeEvent_UI.lua`)

- **Setup:** `qte_montage` (`quickTimeEvent.prop`) through `EngineAddOnAgentSetupCallback(QTE_SetupAgent)` → `QTE_UI_Init` (creates in-world dummies `ui_actionInWorld_*` and their `_arrow`/`_icon` children in the bottom scene; `SceneAdd("ui_action.scene")`); key callbacks on Showing Next Prompt, Reset, Pause Dialog Controller, Player Movement Enabled.
- **Showing → true** (`ShowNextPrompt`): push `eModeQTE` (activates `QuickTimeEvent.imap`); unlock; `GetAssociatedChoreProperties` (finds the controller whose master cut keys Showing or Marker ID on this agent, via `ChoreGetPropertyKeysAsStrings`); force Combat Mode; `PlayerSucks` slowdown; `promptIndex`; `promptsCurrent = split("QTE Prompt - <i>")`; preload dialogs; per prompt: agent prompt → selectable + reticle, timed button → timed prompt, else `QTE_UI_ShowPrompt`.
- **Keys** (`QuickTimeEvent.imap`, PC):

  | Key | Handler | Actions |
  |---|---|---|
  | W / ↑ | `QTE_KeyUp` | "up", then the alt "y" |
  | S / ↓ | `QTE_KeyDown` | "down", then the alt "a" |
  | A / ← | `QTE_KeyLeft` | "left", then the alt "x" |
  | D / → | `QTE_KeyRight` | "right", then the alt "b" |
  | Q | `QTE_KeyQ` | alt "q" |
  | E | `QTE_KeyE` | alt "e" |
  | Enter | `QTE_EnterKey` | y, b, x, a (cursor mode only) |
  | LMB | `QTE_Trigger` | the reticle's selected agent |

  With `UI Enable Alt Keyboard Keys`, x/y match only Q, and a/b only E.
- **`ExecuteAction` on a match:** `ThrottleInput` (0.1 s, 0.5 s after a success); `QTE_UI_ShowSuccess`; lock; Previously Won; restore the time scale; failure count −1; `On Success Jump To Next Marker` (default true) → `JumpToNextMarker` → `Dialog_TransitionToTime(markerTime, Marker Transition Time)`; `On Success Execute Script`; `Game_RunDialog(On Success Play Dialog, false)`.
- **Showing → false:** restore Combat Mode; deselect agent prompts; not successful and more than 0.06 s after activation → `ExecuteFailure` (failure count +1; no failure UI/dialog here); pop `eModeQTE` when no QTE agent is still showing.
- **`QTE - Reset = true`** (`ResetQTE`): clears prompt and marker state and **removes every local key** except `QTE - UI Enable In-World`, `QTE - UI In-World Result`, `QTE - Previous` (the Lua also means to spare "Previously Won/Failed Prompt" but compares without the `QTE - ` prefix, so those are removed too — shipped bug); hides `ui_action.scene`, resets the UI, and runs `SceneRestoreAllAgents("ui_action.scene")` after 0.75 s.

## Q3. Engine API

Every engine name these scripts call is bound in `mcsm_game` except the two below. `InputMapperAddEvent` appears only in tool-build `CreateAssets`, which never runs. Registration addresses: `/Volumes/external/mcsm-data/research/2026-10-12/sp4/s1_lua_reg_table.tsv`.

### `ChoreGetPropertyKeysAsStrings(chore, agentName, propertyName)` [EXE 0x76ced0, PROVEN except where marked]

- Arguments: `Handle<Chore>` (0x765130); agent name; property name.
- The chore agent is found by name (index 0x6eb6c0, agent 0x6eb750). Its **property resource** is the chore resource whose `mResName` equals the agent's name (0x6f4b60 → 0x6eb8b0; [INFERRED] first match wins). Its control Animation (0x853b70) is walked (count `+0x24`, values `+0x2c`).
- The first value whose `mName` equals `Symbol(propertyName)` is dynamic-cast to `KeyframedValueInterface` (0xb4ff34).
- **Result:** N keys > 0 → a new table with three entries per key i at 3i+1 … 3i+3: `mTime` (number), `mTangentMode` (integer, `+0xc`), `ToString(value)` (MetaOperation 0x17 or the default 0x43b390). A key whose ToString fails is skipped without a slot. **No keys, or no agent/resource/value → nil.** Bools stringify as `"True"`/`"False"` [INFERRED from the shipped Lua]; ints as decimal.
- The Lua always passes `ChoreGetMasterCut(chore)`.
- **Use:** marker keys parse as `{keys[i], keys[i+2]}` with stride 3 (time, ID); prompt keys use `keys[i−2]` as the time of each `"True"`/`"False"`.

### `SceneRestoreAllAgents(scene)` [EXE 0x73b000, PROVEN]

The scene from 0x51b8d0; `Scene::RestoreAllAgents(0x0fffffff)` (0x49ccd0) walks the scene's agent list (head `+0x58`, `next +4`, agent `+0x14`) and calls `Scene::RestoreAgent(agent, mask)` (0x49ca00) for each — the same per-agent call as `AgentRestore` (0x784f40) with no second argument. **Implementation:** our `AgentRestore` (mask 0x0fffffff) over every agent of the named scene, including runtime-created ones [INFERRED]. No return value.

### Chore-scrubbing calls (bound)

- **`ControllerSetTimePercent(c, p)`** = `PlaybackController::SetTime(length@+0x3c × p)` in float32 [EXE 0x74cd60 → 0x5fca50 → 0x5fc7b0]; ours computes in double — use `f32(p × length)`.
- **Paused controllers still drive property values** (step 16, 0x960530/0x95ed30): scrubbing a paused chore applies its keys; ours does too. Disabled values (flag 0x1) are skipped in both.
- **No timer API**: the "timers" are the master-cut lengths.

## Q4. The UI

### `ui_struggle.scene` (PC_108_UI; mesh agents only)

| Agent | Placement and role |
|---|---|
| `cam_ui_struggle` | FOV 60, z = 11.575, facing the origin |
| `ui_struggle_parent` | y = −3 (lower middle of the screen) |
| `ui_struggle_buttonFinishParent` | child of the parent, tilted |
| `ui_struggle_buttonMash` | the mash key icon (`ui_action_promptFacebuttonDown.prop`, scale 4) |
| `ui_struggle_pointer` | y = +0.85 |
| `ui_struggle_mashProgressFill` | layer 2, alpha 0.5, scale 1.25, hidden at start |
| `ui_struggle_buttonFinish{X,Y,B}` | the finish key icons |
| `ui_struggle_swipe` | touch only |

| Chore | What it does |
|---|---|
| `ui_struggle_mashShowKeyboard` (0.1 s) | Shows pointer, buttonMash and fill; buttonMash `D3D Mesh = ui_action_promptKeyboardQ.d3dmesh` → **the prompt is "Q"** |
| `ui_struggle_mash` (0.771 s, looped) | Pulses buttonMash and pointer |
| `ui_struggle_mashProgressFillKeyboard` (1 s, paused) | Lua `ControllerSetTimePercent(progress)`; `… - Move U` 0 → 0.5 (UV scroll fill), green. **Progress = `Chore Scrubber - Percentage Current`** (× multiplier; `1 − …` when Reverse); 1 while the death blow is ready |
| `ui_struggle_mashFinishKeyboard` (0.2 s) | Hides mash icon, fill, pointer; shows `ui_struggle_buttonFinishX` with `ui_action_promptKeyboardE.d3dmesh` → **the finish prompt is "E"** |
| `ui_struggle_mashFinishKeyboardPress` (0.5 s) | The E icon flashes and fades |

### `ui_action.scene` (UI set)

| Agent | Placement and role |
|---|---|
| `cam_ui_action` | FOV 55, z = 3 |
| `ui_action_arrow{Up,Down,Left,Right}` | curved arrows (`ui_action_arrowCurved.prop`, skinned, `ui_action_arrowCurved.anm`) near (0, −0.3, 1) |
| `ui_action_prompt{Up,Down,Left,Right}Parent` | y = −0.725, holding `ui_action_prompt{Dir}` key icons |

- Arrow prompts show **a curved arrow** (`ui_action_arrowCurvedShow`, `…Succeed`); the PC key is implied (W/S/A/D or arrows).
- Face prompts with alt keys show the **Q or E** key mesh (`ui_action_promptKeyboardq/e.d3dmesh` via `ui_action_promptShowKeyboard{Dir}`); without alt keys `ui_action_promptKeyboard{Up,Down,Left,Right}`.
- **In-world prompts** (beats 2 and 6): `ui_actionInWorld_<a>_icon`/`_arrow`, attached to `ui_actionInWorld_<a>` in the game scene, moved by the montage chore; screen position = projection through the scene camera.

### What the overlay needs (placeholder level)

1. **Slice:** add `ui_struggle.scene` and `ui_action.scene` to `--add-scenes`, plus the Lua-built `ui_action_promptShowKeyboard{Up,Down,Left,Right,Q,E}.chore` and `ui_action_promptKeyboard{Up,Down,Left,Right}.d3dmesh`.
2. **Marks with a key label** for visible mesh agents of `ui_struggle`/`ui_action`, labelled from `D3D Mesh` (`promptKeyboardQ` → "Q", `…E` → "E", `promptKeyboard{Dir}` → arrows) or the agent name for curved arrows; in-world agents projected through the game camera.
3. **Progress:** read `time/length` of the controller playing `ui_struggle_mashProgressFill*.chore`; draw a bar under the "Q" mark; when `ui_struggle_buttonFinishX` is visible, draw "E" emphasised (2 s window).

## Q5. Why the headless run waits about 60 s at collectaton1 and similar

- **No input** (our run matches the data): the exchange chores' master cuts are 60 / 60 / 30 / 45.6 s; the flow waits for them. No engine piece is missing for the no-input path.
- **With input** (our port is broken here): the early exit needs `Update()` past `Display()`, which needs `ui_struggle_mashProgressFill` to exist and be visible. Without `ui_struggle.scene` it yields forever. With a stand-in agent: collectaton1 ended in 2.6 s, flowers in 4.9 s, stone in 2.1 s, sheep in 4.2 s; the tree reached the death-blow window repeatedly [SIM].
- **Smaller gaps:** `ChoreGetPropertyKeysAsStrings` (beat 12's marker jump, prompt-index bookkeeping); `SceneRestoreAllAgents` (QTE UI resets); `ui_action.scene` (QTE visuals). The scene processor drops `SceneAdd`/`SceneOpen` of an unknown scene without a word.

## Q6. The end: `Game_EndScene("ForestStage")`

**What the exe runs** [LOCAL Game.lua:385–405, 517–523 + REPORT-engine Q5]
1. `EndScene(nil)`: pop navigate mode, UI input off, reticle off, `CursorHide(true)`; `RenderDelay(1)`, `Yield`; wait while paused; (the screen is already black from `ui_overlay_fadeOut` in `_1`); `SoundStartMusicDriftForSceneChange(mScene)`; `SceneHide(mScene, true)`, `RenderDelay(10)`; `Script - Previous = Script - Current`.
2. `LoadScript("ForestStage.lua")`: a deferred full Lua reset at the next frame's step 11 (kills all threads, closes the state, re-runs `_engine.lua` → `_system.lua` → `ForestStage.lua`).
3. `ForestStage.lua` calls `SceneOpen("adv_forestStage", "ForestStage")`; the scene processor closes every scene and stops every dialog; `Game_NewScene`, `Game_StartScene`.

**Between `_1` and the change, nothing is missing**: Shears = 0, Combat Mode = false, then the call; our run reaches it at 620.0 and resets at 620.1. The ScriptErrors after the reset come from the re-run boot scripts.

**Suggested faithful stop:** keep everything through the `LoadScript` reset; **end the slice at the first `SceneOpen` of a scene the slice lacks** (here `adv_forestStage` after `LoadScript("ForestStage.lua")`): log a `slice_end` event (`{scene, t}`); stop ticking in capture/headless runs; in real time hold the (already black) frame with an "End of slice" card.

## Checklist

1. **Slice:** `ui_struggle.scene,ui_action.scene` in `--add-scenes`; the Lua-built `ui_action_promptShowKeyboard*.chore`, `ui_action_promptKeyboard*.d3dmesh`; optionally the closure walk follows `SceneAdd("<name>")` strings.
2. **Engine:** `ChoreGetPropertyKeysAsStrings`; `SceneRestoreAllAgents`; `ControllerSetTimePercent` in f32.
3. **Scenes:** warn on `SceneAdd`/`SceneOpen` of an unsliced scene; the end-of-slice stop.
4. **Overlay:** key-labelled marks, the progress bar, in-world projection.
5. **Input:** nothing new; auto-repeat stays dropped.
6. **Tests:** no input reproduces 620.1; Q mashing through each struggle plus E in the death-blow window reaches `cs_punchIt` and `Game_EndScene` at about 470–480 s; W in `_1`'s window jumps `_1` to 9.547 s.

## Confidence

- **High:** the flow and beat inventory; the Lua rules; the timeout cause; the `ui_struggle.scene` cause (reproduced and fixed with a stand-in); the two unbound names (`SceneRestoreAllAgents` fully; `ChoreGetPropertyKeysAsStrings` except the bool string and first-match rule).
- **Medium:** UI placement and appearance (from scene data, not rendered); `PlayerSucks` effects in real time; in-world prompt projection.

## Open

- Bool/Symbol/float `ToString` text in `ChoreGetPropertyKeysAsStrings` (bool MetaOp 0x17 not traced).
- `Dialog - Ambient Fade Time` flags on the Ambient starts (assumed module default 0).
- `ui_action_promptKeyboard{Dir}` vs the alt "q"/"e" lower-case mesh names (lookup by lower-cased CRC64 should resolve) [INFERRED].
- A real-time oracle check of one struggle's feel, and whether the `_15` prompt shows from the chore's start.
