# SP4d research: dialog, subtitle and logic API dossiers (S1 GameApp.exe)

**Evidence tags**
- `[EXE 0x…]` is an address in `full_text.asm`. `[LOCAL …]` is our data or the Ep101 pseudo-Lua.
- **PROVEN** means read in code. **INFERRED** means deduced.
- Everything in REPORT-engine, REPORT-executor and REPORT-rules is taken as given; only additions and corrections appear here.
- Scratch helpers (`crc.py`, `notes.md`) are in `scratchpad/4d-api-a/`.

## Headlines (things that change assumptions)

1. **`DlgEvaluateToNode` is a synchronous throw-away run of the dialog.** [PROVEN 0x70edf0 → 0x7cb940 → 0x7cb010]
   - It runs inside the call, in "evaluation" run mode: **2** when the flag is false, **3** when it is true.
   - A node-finder visitor is attached; it stops on the first visible node of the requested class.
   - It returns **one value**: `nil`, or a table `{["Node ID"]="dlg_id: N", NodeID="dlg_id: N", Dlog=<Handle<Dlg> table>, Type=<Symbol userdata, e.g. Symbol("Exit")>}`.
   - It consumes **one instance id**, plus **one input id per input condition** when it starts from a choice.
   - Mode 2 is not side-effect free: visibility scripts run, and **Jump nodes (behaviours 1 and 3) still increment their execution count**.
   - Mode 3 increments every node's count, marks Conditional cases executed (diesOff), **fires the "conditional child" Lua begin callback**, and walks past Exit nodes.
2. **`SubtitleGetDlgInstanceID` returns `0` for every S1 dialog voice line, not the dialog instance id.** [PROVEN statically; behaviour INFERRED]
   - LanguageRes resources tag their controller's `"dialog_instance"` from the old Dialog System global `[0xdd5b10]`.
   - That global is BSS (0) and is only written by old-system code. S1 ships no `.dlg` files, so it stays 0.
   - Consequence: in `GameDialog.ActivateChoice`, `SubtitleGetDlgInstanceID(cur) == mDialogID` is never true. **The choice never waits for the current subtitle**; it only waits on `mbDelay` plus the timer controller.
3. **"First Line" is itself a mode-2 evaluation.** [PROVEN 0x7bf3f0 → 0x7c4400]
   - It runs from the choice to the first visible Exchange, using `DlgVisitorNodeFinder<DlgNodeExchange>` (factory 0xdac600; the factory REPORT-executor thought was never constructed is a static object).
   - It takes the Exchange's first line text, then applies the markup stripper: remove `[…]`, then `{…}`, with space collapsing, then trim.
   - `SubtitleGetText` uses the same stripper, gated by the preference "Strip director's comments".
4. **`DlgGetObjUserPropsValue` returns nothing (0 values)** when the object has no user props, is not found, or the key's CRC is 0. Otherwise it returns exactly 1 value, which is `nil` if the key is absent from the object's props and their parents.
5. **The `fire` argument of `DlgStop`:**
   - It defaults to true and is read only when exactly 2 arguments are passed (`DlgStop(id, false, x)` still fires).
   - SceneOpen's StopAll passes fire = false, so **DlgWait / DlgRunAndWait waiters on stopped dialogs never resume**.
6. **Subtitle callbacks:**
   - The setters **replace**: they clear the list, then add one function resolved at registration.
   - Create and destroy fire from the Subtitle Periodic on edges of the controller's contribution, and destroy also fires synchronously when the controller dies.
   - Both are suppressed when the stripped text is empty, when the line has "Hide Subtitles", or when it has "Is Silent" and the chore is not exchange-generated.
7. **`SubtitleGetLangResID` returns a decimal string**, not a number. `SubtitleGetText` returns `""` when the subtitle is missing.

---

## A. Dialog bindings

**DlgRun** (additions to REPORT-rules Q3) [PROVEN 0x70d0c0]
- **Child start:**
  - Builds `DlgContext(dlg, 1)` (consumes an id), then `0x7ca740(ctx, parentNodeId, childId, runNow 0)`.
  - Inside 0x7ca740:
    1. Finds the parent node, then the child in its child sets (0x6391a0).
    2. Creates the parent node instance, then the child instance via `vfunc[8]`. For a DlgChoice this builds a DlgConditionSetInstance, so **each input condition consumes an input id**.
    3. Gate `DlgManager.vfunc[4]` (0x55ad90) always returns true.
    4. Visits the child instance.
    5. If mode == 1, `NoteExecuted(child)` (diesOff).
    6. `Run(ctx, child+0x10 link head, 0, 1)`.
  - There is **no** type-22 callback and no pre-/post-choice.
  - An empty link makes Run return −1, but the id has already been consumed.
- **Start node:** Run does not check the start node's visibility (vfunc[4] is always true). Visibility is checked at the first `Update`.

**DlgRunAndWait / DlgWait** — as in REPORT-engine Q2. Both return nothing.

**DlgStop(id [, fire])** [PROVEN 0x709b40, 0x55aa70, 0x7cab40]
- **Arguments:**
  - `id = trunc(tonumber(arg1))` (nil → 0).
  - `fire = true`; if `gettop == 2`, `fire = toboolean(arg2)`.
  - `settop(0)`; returns nothing.
- **Deferral:** inside `DlgManager::Update` (+0x48) the stop is queued as `(id, 1, fire)` for the flush 0x55a760. Otherwise it runs at once.
- **Stop:**
  1. Retire the current node (0x7cdd30 → `vfunc[9]` → Stop; an Exchange gets Stop + Kill with no fade). No end callback, no NoteExecuted.
  2. If `fire`, fire the +0x78 finished list (waiters resume, nested).
  3. Remove the instance (0x7ca010 → `OnInstanceRemoved`; mode 1 only): choices cleared, idle group cleared, dialog-end callbacks, retire scripts.
- An unknown id is a no-op.

**DlgStopAfterNodeCompletes(id [, b = true])** [PROVEN 0x709bb0 → 0x7cdf60]
- Same argument rule as DlgStop. Sets instance byte +0x70.
- `Update` sees the flag when the current node finishes (status 3, after its end callback) or is found invisible at status 1 [0x7cee64 / 0x7cedfb]. It then:
  1. posts a type-3 command (priority 1000);
  2. clears +0x70;
  3. sets the instance status to 4;
  4. releases the current node (**no advance, no NoteExecuted**).
- The executor's `ProcessCommands` then drops the (already null) node; the next `Update` finishes the instance and fires +0x78.

**DlgIsRunning(id)** → a boolean: the instance is in the DlgManager map (id truncated) [PROVEN 0x709ee0].

**DlgPause / DlgResume(id)** [PROVEN 0x709c20 → 0x7cac70 / 0x7cae40]
- Pause sets runtime key `is_paused`, so the executor skips the instance.
- It also pauses:
  - the current node: an Exchange pauses its controller (0x5fc2f0) and Resume plays it again if paused; a Wait pauses its Time conditions (0x9c62d0);
  - the time conditions of every registered choice.
- Both return nothing. This corrects dialog-runtime.md's "timers keep counting".

**DlgPreload(dlg, node, secs, extra, scene, skipAudio, block)** [PROVEN 0x7160c0]
- Resource preload only: no context, no id.
- `settop(0)`, returns nothing. A no-op for SP4.

**DlgSelectChoice** — REPORT-rules. Returns nothing.

**DlgGetChoices** (additions) [PROVEN 0x70c1b0]
- **"First Line"** (0x7bf3f0), per returned entry:
  - It builds `DlgContext(dlg, 1)` (consumes an instance id).
  - It runs a mode-2 evaluation from the choice child (0x7c4400 → 0x7cb010, via the child path, so **+1 input id per input condition**) looking for the first visible Exchange.
  - It takes that Exchange's first line (0x633a50(1) → [0] → `DlgLine+0x18` LanguageResProxy) and gets its localized text (0x55a2c0 → landb best-locale record +0x1c; `""` if missing).
  - It applies `Strip` (0x4375e0 → 0x64a840) and pushes the result.
  - No Exchange found → `""`.
- **Strip (0x64a840):** `StripPairs("[", "]")`, then `StripPairs("{", "}")` (0x434c70, collapse = 1), then trim `" \t\r\n"` (0x434370).
- **StripPairs:** loop until no pair remains:
  1. `a = find(open, 0)`; `b = find(close, a + 1)`; stop if either is missing or `a ≥ b`.
  2. `before` = spaces directly left of `a` (scanning down to index 0); `dot = (char at the first non-space left of a == '.')`. `after` = spaces directly right of `b`.
  3. `extra = before + after − (dot ? 2 : 1)`. If `extra > 0`: `rb = min(before, extra)`, `ra = min(after, extra − rb)`, `a −= rb`, `b += ra`.
  4. Erase `[a..b]`.
- **Stripper example** [LOCAL landb]: `"[pickup3]{SternA}{body-StandA}And if I did this {NormalA}right, …"` becomes `"And if I did this right, …"`.
- **`"Choice Display Text"`:** `PushTypedValue` → LanguageResProxy `ToString` (0x55a630 → 0x55a2c0) gives the **raw** localized text, not stripped.
- **The props loop** pushes only the keys `"Choice Display Text"` and `"Choice Icon"` (strings at 0xdf6d54 / 0xdf6d8c), with values searched through parents.

**DlgGetCurPlaybackController(id)** [PROVEN 0x70b740]
- Takes the instance's current node (+0x4c), then the leaf through `vfunc[7]` (a Conditional, Sequence or jump-and-return Jump gives its nested current node).
- Only an Exchange or Chore node instance (dynamic_cast) has a controller (+0x5c), returned as a PlaybackController table.
- Otherwise `nil`, including no instance, no current node, or a node of another kind.
- It is `nil` right after `DlgRun` (the Exchange creates its controller at its first update in `DlgManager::Update`).

**DlgGetCurrentDialog(id)** → a Handle<Dlg> table (identity-stable) of the leaf current node's context dlg (+0x1c; a jump into another dlg gives that dlg), else `nil` [PROVEN 0x70cb50].

**DlgGetCurrentNode(id)** → a **string** `"dlg_id: <u64>"` of the leaf current node, else `nil` [PROVEN 0x70a240]. Inside the dialog-begin callback (which fires within `DlgRun`) it is the start node, or the child chain's head for a child start. Inside the choices-available callback it is the Choices node.

**DlgGetObjUserPropsValue(dlg, obj, key)** [PROVEN 0x710b10 → 0x710960]
- **Arguments:** `LuaToHandle<Dlg>(1)`; obj via 0x517d50 plus resolver (node, else child); `key = LuaToSymbol(3)`; `settop(0)`.
- **Which set:** the object's DlgObjectProps (node +0x1c, child +0x2c), user-props flag (`mFlags & 1`), PropertySet (0x7bba20).
- **Lookup:** key type and value are searched in own keys, then parents depth-first (0x42b490 / 0x42b3a0 with parents). The parents are the module props (`module_dlg_choice_presentation.prop`, `module_dlgProps_*.prop` → `dialog_choice.prop`, …).
- **Return:**
  - `PushTypedValue` gives 1 value (`nil` if absent): ScriptEnum → string, LanguageResProxy → string, and so on.
  - It returns **0 values** if the dlg or object is unresolved, the key CRC is 0, or the object has no user props.
- **Treehouse data** [LOCAL]: "Choice - Default" = true is set locally on the default choices. `dialog_choice.prop` holds no typed keys (catalog classes: PropertySet, Flags and Symbol only), so other "Choice - …" keys read `nil` [INFERRED].

**DlgIsObjVisible(dlg, obj)** [PROVEN 0x710430]
- **Node:** `DlgContext(hDlg, 1)` (**consumes an instance id**; the id is otherwise unused), create the node instance (a Wait's or Choices' condition sets with Input conditions consume input ids), then `IsVisible(inst+0x44, node+0x2c)`.
- **Child:** a context, the parent node instance, then the child instance (consumes input ids), then the child's `IsVisible`.
- **Not found:** `false`.
- Always returns 1 boolean. Vis scripts run through DoString on the calling coroutine.

**DlgSetCallbackNodeBegin/End, DlgAddCallbackDialogBegin/End/ChoicesAvailable** — REPORT-rules Q6. All `settop(0)` and return nothing.

**DlgClearRuntimeState()** → clears the keys of `all_dlg_state` (0x55ab80). **Quirk:** it never calls settop, so it returns its own arguments [PROVEN 0x709cc0].

**DlgNodeGetChildNodes / DlgNodeGetNextNode** are not on the D1 path (only AutoPlay and ToolDialog wrappers use them). DlgNodeGetChildNodes consumes an id (REPORT-rules).

---

## B. `DlgEvaluateToNode(dlg, startObj, typeName, flag)` [PROVEN unless marked]

**Callers** [LOCAL]
- `ToolDialog.lua` is always required by `_engine.lua`. It wraps the binding: `DlgEvaluateToNode = function(...) return SetMeta(Old(...)) end`.
  - `SetMeta(nil) = nil`.
  - Otherwise it compares `t.Type` (a Symbol) with string literals (this relies on the patched mixed-type `__eq`) and sets the metatable `{__index = DlgNodeMetaTables[Type]}`.
- GameDialog `Dialog_OnChoicesAvailable` calls `(dialog = DlgGetCurrentDialog handle, choice["Choice Object ID"], "exit", false)` per choice, after a `Yield`.
- `Dialog_GetText` calls `(dialog, nodeName, "text", true)` (not on D1). Menu uses `"text", false`; SceneDelta uses `"text", true`.

**1. Arguments** (0x70edf0)
- arg1 → `LuaToHandle<Dlg>`.
- arg3 → `lua_tolstring` (nil → `""`) → type map 0x437c10 (case-insensitive; unknown → 20).
- arg4 → `toboolean`.
- arg2 → 0x517d50 (`"dlg_id: N"` → id; a 38-character GUID → nothing; other string → `Symbol`; a Symbol stays a Symbol) → resolver 0x70a3f0: node by name or id, else child.
- `settop(0)`.

**2. Not found:** dlg unresolved, or neither node nor child found → push `nil`, **no id consumed**.

**3. Context and criteria**
- `ctx = DlgContext(hDlg, mode = 2 + (flag ? 1 : 0))` (0x7d0bc0; **consumes an instance id**).
- Criteria (DlgNodeCriteria 0x8470e0): TestType 1 (required), thresholds 1 (any), DefaultResult 2, Flags 0, ClassFlags = {typeId}.
- `Test(node)` (0x846d70) = `node.vfunc[4]` class id ∈ set, **or 21 ∈ set** ("all" matches any node).
- Class ids (statics at 0x41xxxx):

| Class | Id | Class | Id | Class | Id |
|---|---|---|---|---|---|
| Choices | 1 | Script | 9 | Parallel | 16 |
| Conditional | 2 | Sequence | 10 | Marker | 17 |
| Chore | 3 | Start | 11 | StoryBoard | 18 |
| Exchange | 4 | Text | 12 | Choice (child) | 100 |
| Exit | 5 | Wait | 13 | Pre-Choice | 101 |
| Idle | 6 | Notes | 14 | Post-Choice | 102 |
| Jump | 7 | Cancel Choices | 15 | Element | 103 |
| Logic | 8 | | | Case | 104 |
| | | | | Folder Child | 105 |
| | | | | PElement | 106 |

  Children can never be matched, because the type map stops at 23 (except through "all").

**4. Runner (0x7cb940 on DlgManager `[0xdf8304]`)**
- Builds an inner context copy (0x7d0fd0 → 0x7d0a40: same id, `all_dlg_state` props, command queue, visitor map) and sets mode = 2 + flag again.
- Adds a DlgVisitorNodeFinderCrit (factory 0xdd6704, `stopOnFirst = 1`) and copies the criteria.
- 0x7cb010:
  1. DlgManager +0x24 |= 2 (restored afterwards); save the context state (0x7d0610).
  2. Start:
     - a node → `Run(ctx, node, runNow 0)` (0x7ca2b0: instance inserted in the DlgManager map; `OnInstanceStarted` fires dialog-begin callbacks only in mode 1, so none);
     - a child → 0x7ca740 (see A; there is no NoteExecuted because the mode is not 1).
  3. **Loop at most 3 times:** `r = inst.Update(); if r == 1 break; if !ProcessCommands(flags 1|2) break`.
  4. Restore (0x7d06c0, 0x7d02d0).
  5. Remove (0x7ca010 → `OnInstanceRemoved` does nothing because mode ≠ 1, then erase).
- **Result:** the visitor's first record → node id → node table (0x70bf90). An empty result gives `nil`.

**5. Visiting**
- Every node-kind update prologue calls 0x7d0930, which visits every visitor of the context (guarded by byte +0x20, which the visit does not set).
- Exchange, Script, Wait, Jump, Idle, Choices, Logic and Conditional visit only if they have no node data or `IsVisible` passes. Text, Exit, Start, Notes, Marker and StoryBoard visit unconditionally.
- Invisible nodes are skipped by `Update` and `advance` before any visit, so they are **never found**. An invisible start node is skipped and the walk continues along `mNext`.
- **On a match** (0x641330):
  1. record `{id, dlg}`;
  2. node instance +0x58 = 1;
  3. post a **type-4 command** (priority 2000).
- Kinds with the pre-update check 0x7bdb60 then Stop the node and return status 4: Choices, CancelChoices, Conditional, Chore, Exchange, Idle, Jump, Logic, Script, Sequence, Parallel, Wait. `Update` drops the node (no end callback, no advance) → no current node → finished.
- Text, Exit and the other simple kinds finish normally. Then `advance` sees the type-4 command at the queue head (0x7d0420) and stops without choosing a next node.

**6. What each node does in mode 2 / 3** (at status 1, after the visit)

| Kind | Mode 2 | Mode 3 |
|---|---|---|
| Start, Text, Notes, Marker, StoryBoard | status 3, no count | count++, status 3 (Start's mode-1 `vfunc[19]` is not called) |
| Exchange | status 3: no chore, DlgManager+0x40 untouched | count++, status 3 |
| Idle, Script, Wait, Choices | status 3: no idle, no script, conditions not tested, no registration and no choices-available | count++, status 3 |
| Logic | status 3, no rule (REPORT-rules) | count++, no rule |
| **Exit** | **status 2: the walk halts here** (the loop's `ProcessCommands` has nothing to process) | count++, **status 3: the walk continues** |
| **Jump, behaviours 1 and 3** | **count++ in every mode** [0x96fa8f]; NoteExecuted only in mode 1. Behaviour 1: target resolution, Obey pre-check (throw-away instance, vis script), post type-1, which the runner follows | same |
| Jump, behaviour 3 | the type-2 command it posts can't be processed with flags 1\|2, so the loop ends | same |
| Jump, behaviour 2 | nested organizer run in the same mode; count only in modes 1 and 3 [0x9f1740] | same |
| Conditional | `GetTarget(update = false)`: case visibility (scripts run), case visited, no callback, no NoteExecuted. The case chain runs nested (`runNow = 1`, same mode, visitors copied) | count++, **type-23 begin callback `DoString` fires** [0x967bd2], **NoteExecuted(case)**, then as in mode 2 |
| Sequence, Parallel, Chore, CancelChoices | not traced | not traced |

Global rules in modes 2 and 3:
- No node begin or end callbacks (0x7bdd90 / 0x7bdde0 gated on mode 1).
- No NoteExecuted in `advance`.
- No dialog begin or end callbacks, no idle-group clear, no retire scripts.
- Visibility is evaluated exactly as in mode 1, including scripts that run several times per node.
- Jumps are followed while the loop lasts: at most 3 `Update` calls, so at most 2 jump targets are evaluated.

**7. Return value:** always exactly 1 value. The table fields are as in headline 1:
- `Dlog` is the found node's dlg;
- `Type` comes from `PushTypedValue(Symbol)` of the type static: node statics hold the Symbol at +0, child statics at +8.

**8. D1 effect** [LOCAL]
- The treehouse has no Exit nodes, so every call returns `nil`.
- Each call still costs 1 instance id and +1 input id per choice; the round-1 chains are single Exchanges, so no counts change.
- With `DlgGetChoices`' First Line, a 4-choice round consumes 8 instance ids and 8 input ids after registration.

---

## C. Subtitles

**Creation** [PROVEN 0x62f640, 0x6d9600]
- `ChoreResource.mhObject` of type LanguageRes (typeCrc `3be17704e64cebda`) → LanguageRes MetaOp 3 (AddToChoreInst) inside `Chore::Play` (0x6eda60, e.g. from the Exchange's status-1 update):
  1. sets the controller priority and flag 0x2000;
  2. if `[0xdd5b10] != −1`, tags the controller `"dialog_instance"` (`Symbol` `e06faea27d171255`) = `[0xdd5b10]`, which is 0 in S1;
  3. allocates `new Subtitle`:
     - a Periodic, inserted at the head, so first updated next frame and ahead of DlgManager;
     - id = global counter `[0xd892ec]` (starts at **1**, +1 each, skips ids in use, wraps at INT_MAX → 1);
     - added to list 0xdd8f30;
     - flag bits +0x4c from the resource flags (bit 8 → begin-sequence, bit 9 → end-sequence);
     - speaker name at +0x30;
  4. binds the controller (`dlgInst +0x28` = the tag, else −1);
  5. starts voice playback unless suppressed by flags.
- The other creator, 0x626e20 (class with ext `"lang"`), does read DlgManager+0x40, but S1 chores use LanguageRes [LOCAL narrative.md type CRCs].

**Subtitle::Update** (0x6d9fe0, Periodic step 19)
- `c` = controller +0x1c (contribution); `p` = the previous value (+0x50).
- `p ≤ 0 < c` (rise): begin-sequence if flagged (0x6d9ed0), then **create callbacks** if the text is non-empty after Strip (0x6d9ac0).
- `p > 0 ≥ c` (fall): **destroy callbacks** (same gate), then end-sequence if flagged.
- Store `c`. Also handles `SubtitleAdvanceToEnd` (jumps the root controller's time).
- **Controller death:** the +0x90 callback 0x6d93f0 → `ClearController` 0x6da4d0 fires destroy (and end-sequence) **synchronously** if the subtitle was active. Example: a choice jump Stop+Kills the Exchange inside `DlgManager::Update`.
- Contribution semantics (the active block window) are INFERRED.

**Dispatch gates**
- 0x6d9960 (create) and 0x6d9a10 (destroy) skip the callback when the hidden check 0x6d9710 says hidden.
- Hidden = LanguageRes `mFlags` "Hide Subtitles" (4), **or** ("Is Silent" (0x10) and the root controller lacks 0x400000), **or** the old-system dialog check passes. That check looks up `+0x28` in 0xdd5a88 and finds nothing in S1.
- **Call:** `Callbacks::Call(list, int32 id)` → LUAFunction → **new ScriptThread resumed immediately**, with argument = the subtitle id as a Lua number.

**Setters**
- `SubtitleSetCreateCallback`, `SetDestroyCallback`, `SetBeginSequenceCallback` and `SetEndSequenceCallback` (lists 0xdd8f34 / 38 / 3c / 40):
  1. `name = tolstring(arg1)` (nil → `""`);
  2. `settop(0)`;
  3. `list.Clear()`;
  4. `AddByName` (LUAFunction `getglobal` + ref at registration; a nil global is never called).
- They return nothing. Subtitle_Init registers `Subtitle_OnCreate`, `_OnDestroy`, `_OnBeginSequence` and `_OnEndSequence` [LOCAL].
- **Begin-sequence** fires only when the active-speaker set 0xdd8f44 is empty and the subtitle isn't hidden; the speaker is then added to the set (0x6d9ed0).

**Getters** — each truncates the id, calls `settop(0)` and returns 1 value:

| Binding | Returns |
|---|---|
| **SubtitleGetDlgInstanceID** (0x72b1f0) | the integer `+0x28`, or `nil` if not found or −1. **0 for S1 voice lines.** |
| **SubtitleGetText** (0x72bbe0) | `""` if not found. Otherwise the LanguageRes localized text (landb best-locale record). If the pref **"Strip director's comments"** (bool, default true when missing) is set → Strip (`[…]`, `{…}`, trim). |
| **SubtitleGetAgentName** (0x72bef0) | the line's speaker prefix, mapped through the preference maps "Agent Map" (0x9d4fb0) then "Actor to Agent Map" (0x7c8b80) when they have an entry, else the prefix as-is (precedence INFERRED). A string. |
| **SubtitleGetLangResID** (0x72ba80) | **a decimal string** of LanguageRes `mID` (itoa base 10), `""` if not found. On D1 it is only called when `mSuppressedLangResID` is set, which it never is. |

**SubtitleBindDisplayAgent / SubtitleUnbindDisplayAgent(id, agent)** [0x72c900 / 0x72c9f0]
- `LuaToAgent(arg2)`; both the subtitle and the agent must resolve.
- Display hookup only (0x6da180 / 0x6db190): no property writes, no Lua (reach depth 3).
- Returns nothing. The text itself is set by Lua: `mProps[kText] = SubtitleGetText(id)`.

**GameDialog ActivateChoice** [LOCAL]
- `blocking = (SubtitleGetDlgInstanceID(Subtitle_GetCurrentID()) == mDialogID) and cur or nil`.
- If not `mbInterrupt`, it Yield-loops while `Subtitle_GetCurrentID() == blocking`, or while `mbDelay and ControllerIsPlaying(mTimerControllerExchange)`.
- Then `Dialog_StopAmbient(); DlgSelectChoice(...); PlatformReportIncrementChoiceMade()`.
- With headline 2, `blocking` is always `nil`. `Subtitle_GetCurrentID()` returns the Lua `mSubtitleID` (−1 when none), and `SubtitleGetDlgInstanceID(-1)` is `nil`.

**Text from a LanguageRes id, as Lua sees it**
- Proxy → LanguageRes (landb) → localized record text.
- Raw through `PushTypedValue` (`"Choice Display Text"`).
- Stripped through `"First Line"` and `SubtitleGetText`.

---

## D. Logic, save and misc

| Binding | Behaviour | Returns |
|---|---|---|
| **GameLogicGet()** (0x72a640) | `settop(0)`; pushes the global Game Logic `Handle<PropertySet>` (0xdf8890) | 1 value: the props handle table, or `nil` if unset |
| **GameLogicSetAgent(agent)** (0x72a6a0) | `LuaToAgent`; global = agent+0x58 (props handle); a missing agent leaves it unchanged. LogicInit calls it with `logic_game`. Rules capture the handle when their file loads (REPORT-rules) | nothing |
| **RulesExecute(rules)** (0x728cc0) | `LuaToHandle<Rules>` (0x729fc0: name / Symbol / HOI) loads synchronously → `Rules::Execute` 0x9c91e0: for each rule in map (name) order, `Test ? Perform : Else`. Game_NewScene passes `mSceneAgent.mProps["Scene - Rules"]` (`nil` → skipped in Lua) | nothing |
| **Load(res)** (0x744ad0) | resource handle (0x516bd0), loaded synchronously | 1 value: the HOI table (identity-stable), or `nil` |
| **Save(res)** (0x745b00) | `HandleObjectInfo::Save` | a boolean (`false` if no handle) |
| **BundleGetResource(bundle, name)** (0x7179e0) | `Handle<ResourceBundle>`, `LuaToSymbol(name)` | 1 value: the handle table, or `nil` |
| **CreateEventLogEvent(name, value [, b])** (0x775860) | telemetry event log (gated by `[0xe00610]`) → a no-op | nothing |
| **PlatformReportIncrementChoiceMade()** (0x7195d0) | Platform `vfunc[59]` (stats) → a no-op | nothing |
| **IsToolBuild()** (0x74e290) | — | `false` |
| **Print** | — | no-op (REPORT-engine) |

- **Save on D1:** called only under `IsToolBuild` / `CreateResource` paths and in SaveMe's full-saving branch. The port must never write game data.
- **SaveMe** is a SaveLoad.lua local:
  - Not full saving: `SaveLoadPreSave`, `ResourceExists` / `Create` / `Load(cache bundle)`, `SaveBundle_Save`, `SaveLoadPostSave`.
  - Full saving: prefs bundle, `SetSaveFinishedCallback`, `SaveBundle_*`, `Save(bundle)`.
- **SaveLoad_Checkpoint on D1** (via GameOverrides `CheckpointHack`):
  1. `SaveLoad_GetLatestSave()` → (`FullSavingAllowed` → `IsLicensed` / `IsPlatformWin10` / `PlatformIsUserSignedIn`) → `Load(cache)` or slot metadata via `BundleGetResource` / `BundleCreateResource`.
  2. If a save exists: `BundleGetResource(latest, '"logic_saveload:logic.scene" Runtime Properties')` and compare.
  3. Otherwise: 3× `AgentSetProperty`, `Yield`, `SaveMe("autosave")`.

---

## Implementation checklist (Dart)

**Evaluator**
- [ ] `evaluate(dlg, start, typeId, update)`:
  - context id++ (only when dlg and start resolve);
  - mode = 2 + update;
  - finder with the class-set criteria (21 = any), stop on first;
  - start by node or by child (child path: create the child instance so input ids are consumed; no NoteExecuted; visit the child; run its link head);
  - ≤ 3 × (`update`, then `processCommands({jump, stopAfter})`);
  - remove the instance with no mode-1 hooks.
- [ ] Visit in each node prologue (gated by visibility for the 8 kinds). On a match: record, set the stop flag, post type-4 (priority 2000).
- [ ] Pre-update stop (status 4) for the 12 kinds listed in B.5. `advance` aborts on a type-4 at the queue head.
- [ ] The mode table in B.6:
  - Exit mode 2 holds at status 2; mode 3 passes;
  - Jump behaviours 1 and 3 count in every mode;
  - Conditional mode 3 fires the type-23 callback and NoteExecuted;
  - no node, dialog or remove callbacks outside mode 1.
- [ ] Return `{"Node ID", NodeID, Dlog, Type = Symbol(typeName)}` or `nil`. Keep ToolDialog.lua's `SetMeta` working: Symbol `__eq` with strings.

**Choices**
- [ ] First Line = mode-2 evaluation to the first Exchange (+1 instance id, + input ids), then line[0] text → Strip.
- [ ] Display Text raw.
- [ ] Implement `Strip` (StripPairs with the space rules, `[]` then `{}`, trim) as a shared utility.

**Bindings**
- [ ] `DlgGetObjUserPropsValue`: 0 vs 1 return values exactly; own keys, then parents.
- [ ] `DlgIsObjVisible`: id++ and input-id side effects; `false` if unresolved.
- [ ] `DlgGetCurrentNode` (string), `DlgGetCurrentDialog` (handle table), `DlgGetCurPlaybackController` (Exchange or Chore leaf only), each `nil` otherwise.
- [ ] `DlgStop`: the `gettop == 2` rule; deferral inside the update; fire → +0x78; StopAll uses fire = false.
- [ ] `DlgStopAfterNodeCompletes`, `DlgPause` / `DlgResume` (controller and time conditions), `DlgPreload` no-op, `DlgClearRuntimeState` returns its arguments.

**Subtitles**
- [ ] One Subtitle per LanguageRes chore resource at play time:
  - id counter from 1 (skip in-use);
  - `dlgInstanceId` = 0 (S1) or −1;
  - edge-triggered create/destroy on the resource's active window;
  - destroy on controller kill;
  - the hidden and empty-text gates;
  - begin/end sequence with the speaker set.
- [ ] Setters replace; callbacks are ScriptThreads with `(id)`.
- [ ] Getters as in the C table (`GetLangResID` is a string; `GetText` is stripped when the pref is set).

**Logic and misc**
- [ ] `GameLogicGet` handle or `nil`; `GameLogicSetAgent`; `RulesExecute` in name order.
- [ ] `Load` / `BundleGetResource` handle or `nil`; `Save` returns a boolean and never writes game data.
- [ ] `CreateEventLogEvent`, `PlatformReport*` and `Print` are no-ops; `IsToolBuild` is `false`.

## Open
1. **Behavioural confirmation of SubtitleGetDlgInstanceID = 0** (headline 2). Verify with an oracle (CrossOver bottle plus a Lua dump through a file write) that `[0xdd5b10]` is never written in S1. Also check the contribution timing of LanguageRes controllers (which frame create fires relative to Exchange start), and LanguageRes resources with two blocks.
2. The guard byte +0x20 in 0x7d0930 (assumed to be a "no visitors" flag, never set), and what 0x7d0610 / 0x7d06c0 / 0x7d02d0 save and restore around evaluations.
3. Sequence, Parallel, Chore and CancelChoices in modes 2 and 3 (not in the treehouse).
4. The exact precedence and format of the "Agent Map" and "Actor to Agent Map" preferences, and the default of "Strip director's comments" in the shipped prefs.
5. The meaning of 0x633a50's flag 1 (which lines count as "first": silent lines included?).
6. Whether `dialog_choice.prop` and the related props have any typed keys (the catalog says no). Read them with our prop reader to confirm `nil` defaults.
7. The full save-path stub plan for SaveLoad_Checkpoint (`IsLicensed`, `PlatformIsUserSignedIn`, `SaveBundle_*`) is outside this dossier. Recommendation: deterministic "no prior save" plus no-op saving.
8. LuaToHandle<Rules> (0x729fc0) accepted forms, and whether "Scene - Rules" is set on the treehouse scene agent.
