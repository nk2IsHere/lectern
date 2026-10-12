# SP4c research: how GameApp.exe's dialog executor runs (DlgManager / DlgExecutor / DlgInstance / DlgNodeInstance)

Saved by the session from the researcher's returned report (2026-10-12).

**Evidence tags**
- `[EXE 0x…]` is an address in `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm` (S1 GOG GameApp.exe).
- `[LOCAL]` is our data: `$R/dlog_flat101.json`, the decrypted Lua in `$R/pseudo101`, and the converted chores in `/Volumes/external/mcsm-data/converted/s1/json/chore`. `$R` = `/Volumes/external/mcsm-data/research/2026-10-12/sp4/`.
- **PROVEN** means read directly in code. **INFERRED** means a strong reading that wasn't fully traced.

Helper scripts are in this directory (`ctx.py`, `vt.py`, `members.py`, `strs.py`). Disassembly dumps stay in the session scratchpad.

## Summary

**How a frame runs**
- The GameLoop frame function is 0x655f90.
- Order: `PlaybackController::UpdateAll(dt)` → (only if dt > 0) ScriptManager update (Lua threads) → `ChoreInst::UpdateAll` → … → the `Periodic` list, which includes `DlgManager::Update` → render.
- `DlgManager::Update` (0x55aec0) does three things in order:
  1. A choice pass over every instance (0x55adf0 → 0x7c1490).
  2. The executor update (0x7cb3d0).
  3. A flush of `DlgStop` calls that were deferred during the update (0x55a760).

**The executor**
- Per instance it alternates `Update()` (0x7ceb50) and `ProcessCommands()` (0x7cf200), at most 25 times per frame.
- `Update()` runs the chain node after node in one call, until a node returns 2 (running) or the chain ends.
- `ProcessCommands` pops one command from a per-instance priority queue:
  - type 1: jump (priority 500);
  - type 2: return (priority 500);
  - type 3: stop after the current node (priority 1000);
  - type 4: a stop request (priority 2000; never consumed here).
- The top-level `DlgManager` processes types 1 and 3 only.

**Lua callbacks are synchronous**
- Node begin and end callbacks run as `DoString("fn(\"dlg\", \"<nodeId>\", inst, count);")`.
- Dialog-begin, dialog-end and choices-available go through `Callbacks::Call` → `LUAFunction`.
- In both cases a new ScriptThread is created and resumed immediately, then continues in later ScriptManager updates if it yields.
- The command queue is internal to the executor. It does not carry Lua callbacks.

**Choices and jumps**
- `DlgSelectChoice` only sets an input flag.
- The jump is posted by the next `DlgManager` choice pass, which runs in the same frame when Lua calls it.
- The jump is executed by the same frame's executor update. It calls `retire` on the current node, which stops it: for an Exchange that is `Stop` + `Kill` with no fade. Then it starts the target chain in the same frame.

**Idle slot mapping**
- `mIdleSlot` 1 maps to the "Idle Defaults: Background Slot" preferences. Project.lua sets its base priority to −500 and all its transitions to `immediate`.
- So the treehouse blocker idle plays at **−500**, not −499.
- "Idle Slot 1" is `mIdleSlot` 2, with default base priority **−998**.

---

## Q1. Choice selection and the running Exchange

**1. `DlgSelectChoice(inst, choiceID)`** (0x70a790) [PROVEN]
- It gathers the instance's input conditions (0x7c0550) and matches `choiceID` (0x9c6160).
- It calls `0x9c6fe0(id, 1)`. That writes `true` into the global input map 0xdd8e6c, but only if the id is already a key.
- Nothing else happens in the call.

**2. Choice pass** (0x7c1490, called from 0x55adf0 at the start of `DlgManager::Update`) [PROVEN]

For each entry of `"dlg active instance choices"` (key = the Choices node; list in registration order), the pass tests each choice's condition set (0x9c6890: AND of all conditions; an empty set is true). The input condition reads the map (0x9c6d70). For the first and every satisfied choice:
1. It fires the node-begin callback of type 22 `"choices child"` with `(dlg, choiceObjID, 0, 0)` [0x7c17b7]. The instance id and count passed are 0.
2. It marks the choice's visibility owner as executed (diesOff) [0x7c182d].
3. It posts a type-1 command at priority 500 [0x7c1864]. The jump target is the choice child's `mLink` first-node id.
4. **Pre-choice** (`mPreChoice`, +0x110 [EXE member desc 0xdf7660]): if its link isn't null and the pre-choice child is visible, the target becomes the pre-choice link, and the choice link is pushed onto the pending list [0x7c1a30–0x7c1bdd].
5. **Post-choice** (`mPostChoice`, +0x140): if its link isn't null and the child is visible, it is pushed onto the pending list [0x7c1df8–0x7c1f86].
6. The command's PropertySet gets `"jump to node id"`, `"jump to node dlg"` and, when non-empty, `"pending nodes post jump"` [0x7c2064–0x7c2094].
7. After the loop, the Choices node's key is removed from both the active and the pending choice maps [0x7c2296, 0x7c22d8]. All of that node's choices are unregistered.

**3. Same `DlgManager::Update`, executor step** (0x7cb3d0)
- `Update()` runs first: the idle Exchange (or the Wait) just returns 2 again.
- `ProcessCommands`: the DlgManager's flags are `+0x24 |= 3` [0x55a93d], which gives computed flags 1|2, so type 1 is processed.

**4. `JumpTo`** (0x7cf010) [PROVEN]
1. It calls `cur->vfunc[9]` (base 0x7be4e0 → `vfunc[14]` Stop), then releases the node.
   - Exchange Stop (0x96e5f0): if the controller isn't finished (bit 0x1000), it sets flag 0x100000, calls `Stop` (0x5fc310) then `Kill` (0x5fd710). `Kill` fires the end and kill callbacks, deactivates the controller (it leaves the mixers) and sets 0x1000. There is **no fade**.
   - Wait Stop is base 0x7bdb80 = `ret` (a no-op).
   - Conditional, Sequence and Parallel retire is 0x969510: it first stops the nested executor (0x7c9d00).
2. It finds the target node and creates its instance as current, with no visibility check at this point.
3. It clears the pending deque (0x7cf3a0) and push_backs the command's list (0x7cfd50).
4. It returns true. The step loop then calls `Update()` again, so the chosen chain starts in the **same frame**.

**Notes**
- The stopped node gets **no end callback**: the end callback is only called from `Update` when a node returns 3 [0x7ced84]. It is also not marked executed.
- Only the current node (+0x4c) is retired. These survive a jump:
  - IdleManager slots;
  - Lua threads (Script nodes, callbacks);
  - other Choices nodes' registrations;
  - execution counts and diesOff state.
- The pending deque is replaced.
- Pending entries are first-node ids and are popped FIFO when a chain ends (0x7ce0b0; this pop does no visibility check, but `Update` checks visibility at status 1).
- So the order is pre-choice chain → choice chain → post-choice chain.
- For the treehouse: the pre-choice child is empty, so the jump goes to the choice chain and pending = [post-choice chain: Idle 'Killer' → Jump class 3].

## Q2. Frame timing

**a) `DlgRun`** (0x70d0c0 → 0x7ca2b0) [PROVEN]
- It is called with `runNow = 0` (`push 0x0` at 0x70d1dd).
- It creates the `DlgInstance` (status +0x74 = 3) with the start node instance as current.
- It inserts the instance into the map and calls `executor->vfunc[2]` = `DlgManager::OnInstanceStarted` (0x55aaa0). That fires the dialog-begin callbacks (Callbacks list 0xdd6710, argument = instance id) **synchronously inside DlgRun** [0x7ca66c].
- The first node is **not stepped** inside DlgRun. It runs at the next `DlgManager::Update`. That is the same frame when DlgRun is called from a Lua thread resumed by the ScriptManager, because the ScriptManager runs before the Periodic list.
- Only nested executors pass `runNow = 1` and step synchronously: the Parallel node (0x974f7f) and organizers (0x9f18ba).
- INFERRED: a DlgRun issued during the executor loop gets a higher id and is reached later in the same map iteration.

**b) When callbacks reach Lua** [PROVEN]

| Callback | When it fires |
|---|---|
| Node begin | `Update`, when `cur.status == 1` and the node is visible, before `node.update()` (0x7bdd90 → 0x7d3100 → 0x7d2e90). Only in run mode 1. |
| Node end | When the node returns 3 (0x7bdde0 → 0x7d31a0), before the chain advances. |
| Choices available | Inside the Choices node update, after registration, if at least one registered choice has an input condition [0x7c1150–0x7c11af, list 0xdd6708]. Argument = instance id. |
| Dialog end | In `OnInstanceRemoved` (0x55aef0, list 0xdd6714), at the end of the executor update in which the chain ended (or inside `DlgStop`). |

How node callbacks are called:
- The callback string is `fn("<dlgName>", "<u64 node id as decimal>", <instId>, <execCount>);`, built at 0x7d2e90 and run by `DoString` (0x517390).
- `DoString` always loads the chunk and starts it as a ScriptThread (0x512ab0), which resumes it immediately.
- The type's function is called first, then the `"all"` (21) function unless the type is 22 or 23.
- `execCount` = executions before this one (0x7d1820 returns 0 if never run). The node's own update increments it at status 1 (0x7d1760), so the end callback sees N + 1.
- The Lua function is chosen per node type with `DlgSetCallbackNodeBegin` / `DlgSetCallbackNodeEnd` (maps 0xdd671c and 0xdd6730). Type ids from 0x437c10:

| Type | Id | Type | Id | Type | Id |
|---|---|---|---|---|---|
| choices | 1 | logic | 8 | wait | 13 |
| conditional | 2 | script | 9 | notes | 14 |
| chore | 3 | sequence | 10 | parallel | 16 |
| exchange | 4 | start | 11 | marker | 17 |
| exit | 5 | text | 12 | storyboard | 18 |
| idle | 6 | | | all | 21 |
| jump | 7 | | | choices child | 22 |
| | | | | conditional child | 23 |

- Child callbacks are begin-only: 22 fires at choice selection and 23 when a Conditional case is chosen. Both pass instance id 0 and count 0. No end dispatch exists for types 22 and 23, so Dialog.lua's end handlers for them never fire.
- `Callbacks::Call` → `LUAFunction::Call` (0x442940) → 0x512b40 → 0x512ab0 (a ScriptThread). The const byte 0xd892a3 = 1 is never written.

The type 1–3 commands are executor-internal (Q1/Q3). They don't carry Lua callbacks.

**c) Order within a frame** (0x655f90) [PROVEN for the call order, INFERRED for the subsystem names]
1. `PlaybackController::UpdateAll(dt)` [0x656175].
2. If dt ≤ 0 (`comiss 0.0`, 0x656182), skip to after the dialog update.
3. Misc, then SaveLoadManager (0x55e260).
4. **ScriptManager update** `0x51d0d0(dt)` [0x6561ee].
5. 0x607320.
6. **`ChoreInst::UpdateAll`** (0x7dcdc0) [0x65620a].
7. 0x960530(−2), 0x815a70, 0x7dba80(dt), 0x6d83a0.
8. **The `Periodic` list**, head → tail, calling `vfunc[1]`. `DlgManager::Update` is one entry. Each Periodic inserts itself at the head, so the order is reverse construction [0x656241, insertion at 0x55a8cc].
9. 0x658170, 0x6dc1c0(dt), …

**Consequences**
- An Exchange controller created in frame N is first advanced in frame N+1.
- A chore that reaches its end in frame N sets "reached end" (0x8). The UpdateAll of frame N+1 fires its end callbacks, deactivates it and sets 0x1000 [0x5fdc77–0x5fdd68]. So the Exchange completes in frame N+1's dialog update.
- `DlgManager` sets +0x48 during the update; `DlgStop` called then is deferred to the flush [0x55aa70].

## Q3. Jump node (0x96f880) [PROVEN]

**Fields and enums** (member descriptors at 0x5eae12–0x5eb0bd)
- `mJumpToLink` +0xe0 (never read at run time), `mJumpToName` +0xf8, `mJumpTargetClass` +0x100, `mJumpBehavior` +0x104, `mVisibilityBehavior` +0x108, `mChoiceTransparency` +0x10c, `mhJumpToDlg` +0x110.
- Target class: eToName 1, eToParent 2, eToNodeAfterParentWaitNode 3.
- Behaviour: eJumpAndExecute 1, eJumpExecuteAndReturn 2, eReturn 3.
- Visibility: eIgnoreVisibility 1, eObeyVisibility 2.

**Resolving the target** (`DlgNodeJump::GetTarget`, 0x635440)
- The dlg is `mhJumpToDlg` if loaded, else the current dlg.
- Class 1: the dlg's name map (+0x40) at `mJumpToName` → the first node in that list. A zero name gives no target.
- Class 2: walk `mPrev` (+0x88) to the chain head, then the owning child's `mParent` (0x635380 → 0x5429d0).
- Class 3: start from the parent. Repeatedly take `mNext` (+0xa0) and find that node; at the first node of type 13 (Wait), the target is **that Wait's `mNext`** [0x635570–0x6355d7].

**At status 1**
- It increments the execution count and marks the node executed (diesOff; 0x96fae9). Jumps don't go through advance, so they do this themselves.

**Behaviour 1**
- A null target gives status 3: the chain continues after the Jump.
- With Obey: 0x96f290 creates a throwaway instance of the target and runs its visibility check. If the target is invisible, status 3 and no jump.
- Otherwise it posts a type-1 command (priority 500) with the jump id and dlg (no pending list), and returns status 2. The command is executed in the same step loop.
- With Ignore and an invisible target: `Update`'s status-1 check fails and the executor advances along the target's `mNext`.

**Behaviour 2 (jump+return): the return point is the Jump node itself**
- With Obey and an invisible target: status 3.
- Otherwise the node's own embedded organizer/executor (+0x5c/+0x60, flags +0x84 = 2, which gives computed flags {1, 4} [0x96f5bb]) runs the target chain as a **nested instance** started with `runNow = 1` (0x9f1700 → 0x7ca2b0).
- The Jump stays at status 2 while the nested instance runs. It is updated each frame inside the Jump's own update (0x7cb3d0 at 0x9f1952). When the nested instance finishes, status 3 and the parent chain continues after the Jump.
- The nested context copies the parent context [0x7d0a40]: the same instance id (+4), the runtime PropertySet (+0xc), the command queue (+0x14) and the mode.
- A base executor's hooks are no-ops [0x7c9cc0/0x7c9ce0], so the nested run gets no dialog begin/end callbacks and no post-exit scripts.
- Jumps inside the nested chain are handled by the nested executor. An eReturn ends the nested run.

**Behaviour 3 (eReturn)**
- It posts a type-2 command and returns status 2.
- Nested executors with flag 4 release the current node, which ends the nested instance.
- The top-level DlgManager can't process type 2 (no flag 4). The Jump then consumes its own type-2 command on its next update and returns 3 [0x96fc80–0x96fcca]. So at top level, eReturn is a one-frame no-op that continues after the Jump.

**`mChoiceTransparency`** is only set in the ctor and copy (0x6350fd, 0x5d9643). It is never read by the executor, so it is effectively editor-only. [INFERRED from absence]

**Treehouse data** [LOCAL]: 5× (class 3, beh 1, vis 1); 20× class 1 beh 1 (18 with vis 2, 2 with vis 1); 2× (class 1, beh 2, vis 2) for use_chestA/B; transparency is always 0; `mJumpToLink` is always null.

## Q4. Conditional node (0x9674f0 + organizer GetTarget 0x967960) [PROVEN]
- Cases are tested in **child order** (index 0…n−1, 0x53d800).
- A case is used if its visibility check passes (`caseInst+0x3c→vfunc[1]`) and the extra check 0x967830 passes (INFERRED: the case has a valid chain). **The first such case wins.**
- On a match it fires the type-23 begin callback, marks the case executed, and runs the case's chain in the Conditional's nested executor (`runNow = 1`). The Conditional stays at status 2 until the nested chain ends, then returns 3.
- **No visible case:** the target is null, so status 3 [0x9f1824] and the chain continues with the Conditional's `mNext`.
- The Conditional's nested executor has flags 0 (no write in the ctor at 0x967fcf/0x968165). Commands are posted to the **shared** queue, so a Jump inside a case jumps the top-level instance. The top-level `JumpTo` retires the Conditional (0x969510), which stops the nested instance first.

## Q5. Visibility (`DlgVisibilityConditionsOwnerInstance::IsVisible`, 0x9e2ea0) [PROVEN]

The result starts as true, and each step is ANDed in:
1. Load the "died" flag from the dialog runtime state (0x9e2d10/0x9e2bb0).
2. If the conditions have a Rule (flags & 1): `Rule::TestConditions` (0x845c40).
3. If `mbDiesOff` (+0x18): require not died.
4. If `mDownstreamVisCond.mNodeTypeFlags` (+0x10) ≠ 0: the downstream check `vfunc[2]` (not traced; always 0 in the treehouse).
5. If `mScriptVisCond` (+0x1c) is non-empty after trimming: prefix `"return "` unless the text contains it, run it with `DoString`, and treat a first result of `"false"` or `"nil"` as false.

The script is evaluated whatever the earlier steps returned (no short-circuit), so its side effects always run.

**diesOff**
- `NoteExecuted` (0x9e2dc0) does something only for diesOff conditions: it sets the died flag and saves it into the context runtime PropertySet (+0xc) [0x9e2c60].
- For a top-level `DlgRun` that PropertySet is the global **`all_dlg_state.prop`** [0x7d0c66–0x7d0d27, 0x55a720, key name at 0xc0f4a0]. The flag therefore persists across instances; saving it with the game is INFERRED.
- Execution counts live in the same PropertySet (0x7d16f0).
- `NoteExecuted` is called:
  - by `advance` (0x7ce490) for the node being left, whether it completed or was invisible (a quirk: a diesOff node skipped by a false Rule is marked died too);
  - at the start of Jump nodes;
  - for the chosen choice and pre/post children, and for the chosen Conditional case.
- It is not called for a node stopped by a jump.

**An invisible node in a chain is skipped, and the chain continues.**
- Inside `advance`, each next node's visibility is checked before it becomes current; invisible ones are skipped along `mNext` [0x7ce6c3–0x7ce86d].
- A node made current by `JumpTo` or a pending pop is checked at status 1 in `Update`. If invisible, `advance` runs from it [0x7ceb84–0x7cec68].
- Invisible nodes get no begin/end callback and no execution count.

## Q6. Idle slots [PROVEN unless marked]

**The Idle node** (0x96ed00) runs in one step, at status 1:
- It increments the execution count.
- The key is the symbol `"DlgContext" + itoa(instanceId)` (0x7d0270), so there is one idle group per dialog instance, shared by its nested runs.
- `IdleManager` (0xdd8cf0): find-or-create the group (0x645470), then the slot `mIdleSlot` (0x7d3920).
- `slot.Set(&mhIdle, style, time)` (0x9e43e0):
  - style = `mTransitionStyleOverride` if `mOverrideOptionStyle == 2`, else 1;
  - time = `mTransitionTimeOverride` if `mOverrideOptionTime == 2`, else −1.0.
- It returns status 3.

**Slot defaults**
- A slot is created with its own settings reset to "use defaults": styles 1, times −1, base −99999 [0x847bb0].
- Effective values come from the preferences `IdleSlotDefaults` (0x847d10, switched on `mIdleSlot`):

| `mIdleSlot` | Preferences key |
|---|---|
| 1 | "Idle Defaults: Background Slot" |
| 2 | "Idle Defaults: Idle Slot 1" |
| 3 | "Idle Defaults: Idle Slot 2" |
| … | … |
| 11 | "Idle Defaults: Idle Slot 10" |

  The keys are initialised at 0xc0a2f0–0xc0a78e; the jump table is at 0x8480f4.
- `IdleSlotDefaults` layout: +0x00 "in" time, +0x04 "in" style, +0x0c/+0x10 "transition", +0x18/+0x1c "out", +0x24 base priority, +0x28 name (setters 0x708bc0 and 0x708870).
- Transition styles: immediate 2, linear 3, ease 4 (string compares at 0x709303–0x7094d4). 1 means "use defaults".
- Engine defaults, registered in `project_idle.prop` (0x644960): base priority **−998** ([0xc2d444]) for Background and Idle Slot 1–10; style 4 (ease) and time 0.25 from the ctor (0x847b70). If no preferences entry exists, the slot falls back to 100.
- Project.lua `SetIdleSlotPrefs` [LOCAL Project.pseudo.lua]: all 11 slots get in/out/transition = `"immediate"`, and the Background slot gets base priority −500.
- Result: treehouse `mIdleSlot` 1 has base priority **−500**; "Idle Slot 1" (`mIdleSlot` 2) has **−998**.

**Priority and transitions** (`Set`, 0x9e43e0)
- Style resolution: a style of 1 becomes the "transition" style if something is already playing or fading in the slot, otherwise the "in" style. The slot's own value is used first, then the preferences, then 4.
- Time: if |time| ≤ 1e−6 the style is forced to immediate. A time of −1 (±1e−6) becomes the resolved default time.
- A new PlaybackController plays the chore at **priority = counter++** (the counter at slot+0x54 starts at the base priority) [0x9e4628, 0x9e46f7].
- **Immediate (2):** `Activate` at once (0x9e3af0).
  - It Stops and Kills the previous current idle and every idle still fading in (a cut, no fade).
  - It sets the new controller's priority to the **base** (`SetPriority` 0x5fc660 re-sorts the mixers) and sets counter = base + 1.
  - So a playing idle always ends up at the base priority.
- **Linear (3) / ease (4):** the new controller fades in over `time` (0x5fd080) at counter++, while the old idle keeps playing underneath. When the fade completes, a callback runs `Activate`, which kills the old idles and resets the new one to base.
- **Null idle → Clear** (0x9e3ed0) with the "out" style and time: immediate means Stop + Kill now; linear/ease fade out.
- **When a top-level instance ends**, `OnInstanceRemoved` clears every slot in group "DlgContext<id>" with style 1 and time −1 (out defaults) [0x55afcc–0x55affb].

## Q7. Exchange node (0x96e0c0) [PROVEN]
- **Status 1:** increment the execution count. If `mhChore` (+0xe0) loads:
  - set `DlgManager+0x40` = instance id (INFERRED: subtitle and instance attribution);
  - create a PlaybackController and bind it to the active scene's time-scale object (0x4949e0 → 0x5fcec0);
  - call `Chore::Play(&out, prio = cvttss2si(mPriority +0xfc), 0xdd824c, controller, 0, 0, 0)`. The float is truncated toward zero, so 9900.0 → 9900 [0x96e329];
  - clear controller flag 0x40, call `Play` (0x5fc2d0), register the controller as the current playback controller (0x7d4220);
  - return status 2.
- **Status 2:** the ChorePlayer per-frame tick (0x7d3fc0), then if the controller has 0x1000 (finished): Stop, status 3.
- **Early completion.** If the chore has a "Chore Crossfade" value (read into +0x60 at 0x7d44d8), then when the controller time reaches it:
  - status becomes 3 right away;
  - the controller's priority is raised by 1;
  - the chore fades out over the remaining length (0x5fd110).

  No S1 chore JSON contains "Chore Crossfade" or its crc64 `af81e614e1444c5f` [LOCAL search], so this is dormant in S1.
- **No chore:** an "Exchange-generated chore" is built by 0x96ddc0 (INFERRED: from the node's lines). It plays at the int constant 9900 ([0xc2d440]; `mPriority` is ignored) with controller flag 0x400000 [0x96e425–0x96e4bf]. All 89 treehouse Exchanges have chores [LOCAL].
- **The "mFlags 0/2/6" is `DlgNode::mFlags`** (+0xd8, member desc 0xdf737c). These are serialisation and structure flags, not Exchange behaviour:
  - bit 0: +0xe4 object present (set and cleared at 0x633e34/0x6343a0);
  - bit 1: has a `DlgLineCollection`, the `$extra.lines` in our JSON [0x633ec4/0x6343f0];
  - bit 2: `mPrev` links to a parent `DlgChild`, i.e. the node heads a child chain. 0x638940 returns `mPrev`'s id only when it is set. [LOCAL: 100% correlated over the 289 treehouse nodes]

## Q8. Wait node (0x976e50) and conditions [PROVEN]
- Status 1: increment the execution count, set status 2, and test the condition set **in the same call**. Status 2: test the set once per `Update` call, which is about once per frame. All satisfied → 3.
- The `DlgConditionSetInstance` (+0x5c) is built with the node instance (0x9c6710), and every condition is enabled then (`vfunc[2](1)`).
- **Time** (0x9c6a90):
  - Class 2 is never satisfied.
  - Class 1 accumulates real time: QueryPerformanceCounter deltas × seconds per tick (0x522d50) × 1.0 ([0xd892e4]) × the active scene object's +0x20 time scale (0x4949e0). The scene identity is INFERRED.
  - The timer starts at enable, when the instance is created. Satisfied when accumulated ≥ `mSeconds` (+0x18).
  - Pause and resume (`DlgPause`, 0x9c62d0 / 0x9c6310) freeze it.
- **Input:** the global map value (0x9c6d70). **Rule:** `Rule::TestConditions` (0x9c69a0).
- Choice condition sets are tested in the choice pass (Q1), not by Wait nodes.

## Q9. Script node (0x9708c0) [PROVEN]
- Status 1: increment the execution count. If `mScriptText` (+0xe0) is not exactly `""` (0x402c50 compare):
  - If `mbExecuteOnInstanceRetire` (+0xfd): append the text to the context property `"post_exit_script_calls"` [0x7d11f0].
  - Otherwise:
    1. Load it with 0x512460.
    2. Take upvalue 1 (`_ENV`).
    3. Build `env = {self = <user table>}` with a metatable whose `__index` and `__newindex` are the original `_ENV`.
    4. Set `_ENV` = env.
    5. Start a ScriptThread with 0x512ab0, which resumes it immediately.
- Status = `mbBlocking` (+0xfc) ? 2 : 3.
- Blocking: status 2 until the thread's finished bit (+0x14 & 4), checked in the same call and then once per `Update`. A thread that completes without yielding returns 3 in the same step.
- **`self`** is the DlgContext+0x38 Lua-registry ref, the same value `DlgGetUserTable` returns (0x443130).
  - It is initialised empty (0x443120) and only ever copied (0x4432b0). No S1 code path stores a table into it.
  - So `self` is **nil** (INFERRED from the absence of writers).
  - No treehouse snippet uses `self` [LOCAL].
- **Threads are never killed by the dialog.**
  - The node's Stop is a no-op (0x7bdb80), and its destructor (0x970cd0) only drops a weak handle.
  - A non-blocking thread keeps running after the node, after jumps, and after the instance ends.
  - A blocking script that is jumped away from keeps running too.
- **Retire scripts.** At top-level instance removal, `OnInstanceRemoved` (0x55aef0) runs, in this order:
  1. clear the instance's choice registrations;
  2. 0x7d41f0;
  3. clear the idle group;
  4. **dialog-end callbacks**;
  5. every stored retire script, through `DoString` in insertion order (0x7d14c0 → 0x517390).

  Nested runs don't execute retire scripts.

## Q10. Choices node and `DlgGetChoices`

**Choices update** (0x7c11d0) [PROVEN]
- Status 1:
  1. begin callback;
  2. increment the execution count;
  3. remove this node's entries from the active and pending choice maps (0x7c02c0 ×2);
  4. collect **visible** `DlgChoice` children in child order (0x7beb80 checks `childInst+0x3c→vfunc[1]`);
  5. register them with their condition sets (0x7c0990) under the active map;
  6. fire choices-available if any registered choice has an input condition.
- Status 3 in the same step.
- Pre- and post-choice sets are **not** run here. They run only after a pick (Q1).
- Member offsets: `mChoices` +0xe0, `mPreChoice` +0x110, `mPostChoice` +0x140 [member descs 0xdf767c, 0xdf7660, 0xdf7644].

**`DlgGetChoices(inst [, timed])`** (0x70c1b0) [PROVEN keys, INFERRED value encodings]
- Returns a 1-based array.
- Without `timed`: one entry per registered choice with an **input** condition. Fields:
  - `"Choice ID"`: the input id to pass to `DlgSelectChoice`;
  - `"Choice Object ID"`: the DlgChoice `DlgObjID` as a decimal string (0x513850 → `_ui64toa` base 10);
  - `"First Line"`: the text of the choice chain's first line (0x7bf3f0);
  - `"Dlog"`: the dlg handle;
  - the choice props `"Choice Display Text"` (the text) and `"Choice Icon"`, when present.
- With `timed` = true: choices with a **Time** condition, plus `"Total"` (duration, −1 for indefinite) and `"Remaining"` (10000 for indefinite).

---

## What the Dart executor must do (checklist)

**Frame and update order**
- [ ] `DlgManager.update()` runs after Lua threads and chore evaluation in the frame, and only when dt > 0. Its steps:
  1. set `inUpdate = true`;
  2. run `processChoices(inst)` for each instance in ascending id;
  3. run `executor.update()`;
  4. set `inUpdate = false`;
  5. run the deferred `DlgStop`s.
- [ ] `executor.update()`, for each instance by id: skip it if `is_paused`. Otherwise loop up to 25 times:
  - `r = inst.update()`; if r == 1, mark it finished and stop;
  - if `!processCommands(flags)`, stop.

  Hitting 25 warns and removes the instance. Remove finished instances after the loop (end callbacks, idle clear, retire scripts).
- [ ] Executor flags: top level {jump, stopAfter}; jump+return nested {jump, return}; Conditional nested {}. One command queue per top-level instance, shared by its nested runs, ordered by priority descending and FIFO among equals: jump 500, return 500, stopAfter 1000, stopRequest 2000.

**`inst.update()`**
- [ ] Loop: at status 1, if the node is invisible, `advance()`. Otherwise fire the begin callback (count = executions so far), then run `node.update()`:
  - 2: return 2;
  - 3: end callback, then `advance()`;
  - 4: drop the node.
- [ ] When the chain is empty, set status 1 and fire the per-instance finish callbacks.
- [ ] `stopAfterNode` (`DlgStopAfterNodeCompletes`) posts a type-3 command and ends the instance at the next node boundary.

**`advance()`, `JumpTo` and the pending deque**
- [ ] `advance()`: `markExecuted(cur)` (diesOff), drop `cur`, then return if a type-4 command is at the head. Walk `mNext` and make the first visible node current; if none, pop the pending deque front (no visibility check there).
- [ ] `JumpTo(id, dlg, pending)`: retire `cur` (Stop; Exchange = Stop + Kill, no end callback; Conditional/Sequence stop their nested runs), make the target node current, and replace the pending deque.

**Callbacks**
- [ ] Callbacks are synchronous and each starts a new Lua thread resumed immediately. Node callback arguments: `(dlgName, nodeIdDecimalString, instanceId, execCount)`.
- [ ] Choices-child and conditional-child callbacks are begin-only, with instance 0 and count 0.
- [ ] Dialog-begin fires inside `DlgRun`. The first step happens at the next `DlgManager.update()`.

**Choices and conditions**
- [ ] Choice pass: test the registered choices' condition sets (AND; inputs read the input map), fire type 22, `markExecuted`, then post the jump (pre-choice → choice → post-choice). Unregister that Choices node's choices.
- [ ] `DlgSelectChoice` only sets the input flag.

**Jump**
- [ ] Jump class 1 by name, 2 to the parent, 3 to the node after the first Wait reached from the parent's `mNext`.
- [ ] Behaviour 1 posts a jump; behaviour 2 runs the target in a nested run sharing the instance id, then continues; behaviour 3 posts a return (a one-frame no-op at top level).
- [ ] Visibility 2 pre-checks the target's visibility and skips the jump if it is invisible. `mChoiceTransparency` is ignored.

**Visibility and persistence**
- [ ] Visibility = Rule ∧ ¬died (if diesOff) ∧ downstream ∧ script. The script always runs; `"return "` is prefixed; a result of "false" or "nil" means hidden.
- [ ] Died flags and execution counts persist in a global dialog-state store (`all_dlg_state`).

**Node kinds**
- [ ] Exchange: priority = trunc(`mPriority`); complete on the controller's finished flag (one frame after the chore ends); generated-chore fallback at 9900; "Chore Crossfade" early-out (dormant in S1).
- [ ] Idle: group "DlgContext<id>"; `mIdleSlot` 1 = Background (−500), N ≥ 2 = "Idle Slot N−1" (−998); plays at counter++ then Activate → base; immediate = cut; linear/ease fade; null clears; the group is cleared when the instance ends.
- [ ] Wait: Time class 1 (real time × scene time scale), class 2 never; Input; Rule.
- [ ] Script: blocking or not; `self` = nil; threads never killed; retire scripts run after the dialog-end callbacks.
- [ ] Conditional: first visible case in child order; no match continues with `mNext`.

---

## Corrections to REPORT-flow.md
1. 0x7d1760 increments the execution count. The node-begin dispatch is 0x7bdd90 → 0x7d3100 → 0x7d2e90 (`DoString`).
2. The idle priority is −500 for `mIdleSlot` 1 ("Background Slot"). It is not "−500 + slot", and SP3's −499 for the blocker is off by one. "Idle Slot 1" is `mIdleSlot` 2, at −998.
3. The Exchange "mFlags" is `DlgNode::mFlags` (serialisation and chain-head bits).
4. Pre-choice runs after a pick, before the choice chain.
5. Dialog callbacks run as ScriptThreads (resumed immediately, so `Yield` works). This also refines REPORT-lua's "[INF] callbacks run on the calling state" for these Callbacks/DoString paths.

## Open questions
1. Where `DlgManager` sits in the `Periodic` list relative to other Periodics, and what 0x607320, 0x7dba80, 0x6d83a0 and 0x6dc1c0 are.
2. Type-4 stop requests: `DlgVisitorNodeFinder<DlgNodeExchange>` (0x7c3110) sets an Exchange's stop flag and posts type 4, but no code constructs its factory (vtable 0xc56290). Probably unused in S1.
3. The meaning of the `"dlg pending instance choices"` map, and the evaluation context (mode 2) built in 0x7c0990.
4. The extra Conditional case check 0x967830, and the downstream-visibility check (0x9e2af0); `mNodeTypeFlags` is 0 everywhere in the treehouse.
5. Not traced: Sequence, Parallel, Chore, Exit and CancelChoices nodes (CancelChoices fires the choices-changed callback 0xdd670c at 0x966fc9). Whether `all_dlg_state.prop` is saved and loaded.
6. Exchange completion for end-paused chores (chore `mFlags & 8`). The identity of the time-scale object 0x4949e0 (taken to be the active scene).
7. Name collisions in jump-by-name: the first entry of the name map's list is used. Its order is assumed to be dlog load order (INFERRED).
8. The ScriptThread "resume immediately" detail (0x512220) is taken from REPORT-lua.
