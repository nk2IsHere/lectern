# Dialog runtime (GameApp.exe's `DlgManager`, as `mcsm_flow` reproduces it)

How S1's engine runs a dialog: the frame order, the step loop and its commands, each node kind, choices, jumps, conditionals, visibility, idle slots and the Lua callbacks. The flows it runs are in `flow.md`.

Evidence:
- `research/2026-10-12/sp4c/REPORT-executor.md` and `REPORT-rules.md`;
- `research/2026-10-12/sp4/REPORT-flow.md`.

Tags: `[EXE 0x…]` is an address in S1 GOG GameApp.exe; [LOCAL] is our data; [INF] is a strong reading that wasn't fully traced.

## Frame order [EXE 0x655f90]
1. `PlaybackController::UpdateAll(dt)` [0x656175].
2. If dt ≤ 0, skip to after the dialog update.
3. SaveLoadManager, then the **ScriptManager** (Lua threads) [0x6561ee].
4. **`ChoreInst::UpdateAll`** [0x65620a].
5. The `Periodic` list, head to tail, which includes **`DlgManager::Update`** [0x656241]. Periodics insert at the head, so the order is reverse construction.

Consequences:
- An Exchange's controller created in frame N first advances in frame N+1.
- A chore that reaches its end in frame N is finished (flag 0x1000) in frame N+1's UpdateAll. Its Exchange completes in frame N+1's dialog update.

## `DlgManager::Update` [EXE 0x55aec0]
1. Sets the in-update flag.
2. Runs the **choice pass** over every instance (0x55adf0 → 0x7c1490).
3. Runs the **executor update** (0x7cb3d0).
4. Clears the flag and runs the `DlgStop`s deferred during the update (0x55a760).

**Executor update:** for each instance in id order, unless its `is_paused` key is set, it alternates `Update()` (0x7ceb50) and `ProcessCommands()` (0x7cf200):
- up to **25 times**;
- stopping when the instance finishes or no command was processed.

The 25th step logs a warning and terminates the instance [`push 0x19` at 0x7cb66b]. Finished instances are removed after the loop. A top-level removal runs `OnInstanceRemoved` (below).

**Commands** go into one priority queue per top-level instance, shared by its nested runs, highest priority first [0x7cf200]:

| Type | Command | Priority | Run by |
|---|---|---|---|
| 1 | jump `{"jump to node id", "jump to node dlg", "pending nodes post jump"}` | 500 | executors with flag 1 |
| 2 | return | 500 | executors with flag 4 |
| 3 | stop after the current node: the executor releases its current node, with no Stop and no end callback (0x7cdd80), and the next `Update` finds none, so the instance ends | 1000 | executors with flag 2 |
| 4 | stop request (posted only by an evaluation run's node finder, REPORT-api-dialog B5) | 2000 | — |

- The top-level `DlgManager` has flags 1|2 [0x55a93d].
- A jump-and-return organizer has flags 1|4 [0x96f5bb].
- A Conditional's and a Sequence's organizer and a Parallel's element executors have no flags.
- A command an executor can't run stays queued.

## The instance [EXE]
**`Update()` (0x7ceb50)** loops over the current node:
- **Status 1 (new):**
  - If the node is invisible, `advance`.
  - Otherwise fire the node-begin callback, with the count of executions before this one, then run the node's update.
- **Status 2:** return "running".
- **Status 3:** fire the node-end callback (0x7ced84), then `advance` and continue.
- **Status 4:** stopped.
- **No current node:** the instance is finished.

**`advance` (0x7ce490):**
1. `NoteExecuted` the node it leaves (diesOff), then release it.
2. Walk `mNext`: the first *visible* node becomes current; invisible ones are skipped [0x7ce6c3–0x7ce86d].
3. At the chain's end, pop the front of the pending deque (no visibility check; `Update` checks it at status 1) (0x7ce0b0).

**`JumpTo` (0x7cf010):**
1. Retire the current node with Stop (vfunc 14):
   - an Exchange does Stop + Kill, no fade;
   - a Conditional or Sequence stops its nested run first (0x969510); a Parallel stops every element run (0x974860).

   There is no end callback and no `NoteExecuted`.
2. Make the target current, with no visibility check here.
3. Replace the pending deque with the command's list.

The step loop then calls `Update()` again in the same frame.

**Run modes** (+0x18): 1 normal; 2 skip; 3 begin callback then done. Callbacks fire in mode 1 only. [INF: modes 2/3 serve evaluation]

## Node kinds [EXE]

| Kind | At status 1 (after the begin callback; every kind counts an execution, 0x7d1760) | Later |
|---|---|---|
| Start, Text, Notes, Marker | done | — |
| Exchange (0x96e0c0) | Plays its chore through a new PlaybackController at `cvttss2si(mPriority)`, so 9900.0 → 9900 [0x96e329]. Sets it as the instance's current playback controller (0x7d4220) and `DlgManager+0x40` = the instance id. Status 2. A null chore builds an "Exchange-generated chore" at 9900 with controller flag 0x400000 [0x96e425]. The node is set done (status 3) before the chore is looked for [0x96e1e3]; the generator (0x96ddc0) counts the exchange's line elements (0x633a50) and returns nothing when there are none, so an exchange with neither a chore nor a line plays nothing and is done at once [EXE]. Chore-less exchanges with lines in S1 [LOCAL 2026-10-27]: the three a named start reaches have lines with no voice and no lipsync (Ep101 `env_wilderness` amb_callReuben, `env_wildernessMine` logic_checkPreCrafting, Ep106 `env_creepyMansionExterior` cs_toTheWindow's IVOR "Hoo. Hoooo."); 31 more (Ep101 `env_wildernessTile`, Ep102 `env_sorenInterior`, Ep104 `env_forestCave_*`, `env_forestChasm`, `env_sorenCourtyard104Destroyed`, Ep105 `env_newWorld_return`) sit in chains with no named start, which no probe reaches; some of Ep104's forestChasm lines have recordings. For Ep106's the exe starts an unnamed chore at 9900 (frame 763), shows no subtitle (no line_start) and kills it at frame 765, when its length-0 controller has finished and the exchange is done [ORACLE 2026-10-27, data/reference/oracle/ep106-bringup]. The port plays an empty "Exchange-generated chore" (no resources, length 0) the same way; a line with a recording would need the generator's per-line step (0x7c9140) traced, so the port warns (a ScriptError in the episode check). **A chore that fails to load goes the same way:** Ep107 `env_labMesaUnderground` cs_portalNetwork's exchange 19243a1214cf6cc6 names `env_labMesaUnderground_cs_portalNetwork_16.chore`, which the exe can't load (a class it has no description for, metastream-and-files.md); after `_15`'s lines the exe starts an unnamed chore at 9900 (frame 4172), kills it at 4174 and goes on to `cs_walkAndTalkHarper_1`, with no line_start for the exchange's two lines, though both have recordings [ORACLE 2026-10-27, `data/reference/oracle/ep107-bringup/portalNetwork_events.jsonl`]. The port plays its empty generated chore for such an exchange (slice manifest reason "exe cannot load") and doesn't warn about the recordings. | Done when the controller's finished flag (0x1000) is set; then Stop. A "Chore Crossfade" value would end it early with a fade; no S1 chore has one. Stop = Stop + Kill, no fade (0x96e5f0). |
| Idle (0x96ed00) | Sets slot `mIdleSlot` of group `"DlgContext" + id` (0x7d0270). Style = the override if `mOverrideOptionStyle == 2`, else 1; time = the override if `mOverrideOptionTime == 2`, else −1. Done in the same step. | — |
| Script (0x9708c0) | Text exactly `""`: nothing. On-retire: appended to `"post_exit_script_calls"` [0x7d11f0]. Otherwise loaded (0x512460) with `_ENV` = `{self = <user table>}`, whose metatable sends `__index`/`__newindex` to the old `_ENV`, and started as a ScriptThread, resumed at once (0x512ab0). Status = `mbBlocking` ? 2 : 3. | Blocking: done when the thread finishes (+0x14 & 4). The thread is never killed by the dialog; Stop is a no-op. |
| Logic (0x970020) | `Rule::TestConditions` → `PerformActions`, else `PerformElse`; done in the same step. | — |
| Choices (0x7c11d0) | Removes its earlier registrations, registers its **visible** choices with their condition sets in child order (0x7c0990, below), and fires choices-available if one has an input condition. Done in the same step, so the chain runs on along `mNext`: in S1 that is the round's idle Exchange, then an indefinite Wait that only the choice jump retires. | — |
| Wait (0x976e50) | Status 2; tests its conditions in the same call. | Done when all are satisfied, tested once per `Update`. A Time condition of duration class 2 never passes [0x9c6aed], so such a Wait holds until a jump retires it. |
| Jump (0x96f880) | `NoteExecuted` itself. Then: behaviour 1 posts a jump; behaviour 2 runs the target in a nested run; behaviour 3 posts a return. | Below. |
| Conditional (0x9674f0) | The first visible case in child order runs in a nested run (flags 0): type-23 callback, `NoteExecuted` the case. With no case it is done. | Done when the nested run ends. |
| Sequence (0x9716e0) | Below: one element per visit, run nested (flags 0). | Done when the nested run ends. |
| Chore (0x969730) | Below: plays `mChore` at `mPriority`. | Done on the controller's finished flag, as an Exchange. |
| Exit (0x96e840) | Below: posts a stop-after; status 2 for good. | The instance ends in the same step loop. |
| Parallel (0x974d80) | Below: every element visible when the instance was made runs its chain nested (flags 0), all at once. Status 2. | Done when every element run has ended. |

**`self`** is the context's user-table ref (`DlgGetUserTable`), which no S1 code sets, so `self` is nil [0x443120, INF].

## Sequence [EXE `DlgNodeInstanceSequence`, vtable 0xc62234; research 2026-10-14 dlgnodes]
**Fields.** Node: `mPlaybackMode` +0xe0 (eSequential 1, eShuffle 2), `mLifetimeMode` +0xe4 (eLooping 1, eSingleSequence 2, eSingleSequenceRepeatFinal 3), `mElements` +0xe8, `mElemUseCriteria` +0x118 [member descs 0x5e2370–0x5e24fb]. Element: `mRepeat` +0xb0 (eIndefinitely 1, eOne 2 … eSix 7, eMaxPlusOne 8), `mPlayPosition` +0xb4 (eUnspecified 1, eFirst 2, eLast 3) [0x5def6b–0x5df158].

**A visit.** The update (0x9716e0) is the Conditional's: visibility prologue, finder, then the organizer (0x9f1700). It counts (modes 1, 3), asks `GetTarget` (0x973900) for one element, and runs that element's chain nested (`runNow`, flags 0). No element → done at once, and the chain goes on along `mNext`. There is no child callback for elements.

**State.** Kept in the context's runtime PropertySet (`all_dlg_state` for a top-level run) under `crc64(nodeId, key)` (0x7c58f0, keys registered by 0x9719f0): "complete cycles" (+0x8c), "cur elem index" (+0x88), "finished" (+0x90), "final shuffle" (+0x98, the last shuffled element's id), "elem data" (+0xa0, `{id, remaining}` per element in play order), "elem uses in cycle" (+0x94). So it is global by node id and `DlgClearRuntimeState` resets it.
- **Init** (vfunc 4 = 0x9738b0, called by `CreateInstance` 0x636ab5, so for every instance, look-aheads and probes included): no saved state → rebuild and save; else load (0x973d40), rebuilding when the saved list is stale (0x971e10: an element gone, or a −1 on a non-indefinite element other than a repeat-final sequence's last) or no longer matches the node's elements (0x971ee0). Then a mode-2 `GetTarget` settles the current element, and the state is saved (0x973520).
- **Rebuild** (0x9723e0): every element gets `remaining` = −1 for eIndefinitely, and the enum value − 1 for eOne..eSix (`dec eax` at 0x9712e2 in the ElemInstance ctor 0x9711c0), so **eOne plays once**. This corrects the earlier "two visits", which missed the `dec` (REPORT-dlg-nodes): the Wilderness `bg_backgroundZombies` replayed `bgZombieIdle_1` in the second wave. Order: eFirst elements, then the unspecified ones (Sequential: child order; Shuffle: drawn with `random() % n` from the engine's global xorshift128 0xda3f94 (0x640aa0), redrawing when the first draw is the last cycle's final shuffle; "final shuffle" = the last drawn; any other playback mode drops them), then eLast ones. A repeat-final sequence's last element gets −1. Index 0, uses 0.
- **Playable** (0x971520): the element is visible (its own visibility, evaluated each time) and `remaining > 0` or −1.
- **`GetTarget(mode)`**: finished → none. If the current element isn't playable, pick the next (0x9735a0) and save. The target is the current element's link. In modes 1 and 3, **consume** it (0x971cc0: `remaining−1` unless −1; when it reaches 0 the element is `NoteExecuted`; uses+1), pick the next if it is no longer playable, and save.
- **Pick next** (0x9735a0): no current element → rebuild; take it if playable. Otherwise index+1 and scan for a playable element. Off the end: complete cycles+1 if uses > 0; a single sequence sets finished (index 0, no target from then on); the others rebuild and rescan, at most twice per call.

**Consequences.** Sequential repeat-final with eOne elements: e0, e1, …, last, last, last … Single: the same, then nothing. Looping: the cycle restarts. Evaluations (modes 2/3) run Init and `GetTarget` too: mode 2 never consumes but may rebuild (and draw); mode 3 consumes.

## Parallel [EXE `DlgNodeInstanceParallel`, vtable 0xc623dc]
Used once in S1 outside Template.dlog: Ep106 `env_creepyMansionInterior` d0f13a128f5c182e (chain `cs_tippedArrows`), where one element plays an exchange and the other waits 12.8 s, then gives the player an item [LOCAL].

**Fields.** Node: `mPElements` +0xe0, `mElemUseCriteria` +0x110 [member desc 0x5e25b5]. The instance never reads the criteria. Element (`PElement`): no fields of its own.

**Init** (vfunc 4 = 0x975d60 → 0x975610; `CreateInstance` runs it for every instance, look-aheads and probes included): status 1, then one `ElemInstance` per element in child order (vfunc 8 = 0x975050). An element is kept only if it is visible at that moment (0x974be0, its own `IsVisible`). Each kept element gets a `DlgExecutor` of its own (0x7cc920, flags 0). So element visibility is tested once, when the node's instance is made, before the node's own visibility.

**Update** (0x974d80):
- The visibility prologue and the finder's stop check, as the other kinds.
- **Status 1:** count (modes 1 and 3). Then, in every mode, each kept element's chain starts in its executor (`RunDlg` 0x7ca2b0 with `runNow` 1 [0x974f7f]), in element order. The run's context is the `ElemInstance` (an organizer passes its node instance the same way), built from the Parallel instance (0x974900 → 0x7bd740), so it shares the instance id, runtime props and command queue [INF: the copy itself not traced field by field]. It is stepped at once. Status 2, even when every chain ended at once or no element was kept, so the node always takes at least one more update.
- **Later updates:** each executor's update (0x7cb3d0, the same 25-step loop as the top level) in element order. The node is done (3) when the executors hold no instance between them [0x97501c].
- Flags 0: an element run takes no jump, return or stop-after. A Jump or a choice in an element posts a command that the top level takes after the Parallel's update, retiring the Parallel; an Exit in an element ends the whole instance.

**Elements** get no child callback and no `NoteExecuted`. The node itself gets the usual begin/end callbacks (type 16) and `advance`'s `NoteExecuted`.

**Retire** (vfunc 9 = 0x974860): every element executor is stopped (0x7c9d00), then the base Stop, which does nothing. A jump or `DlgStop` therefore cuts the element exchanges (Stop + Kill).

**Leaf and pause.** The leaf (vfunc 7) is the base 0x7bde30, the Parallel itself. `DlgGetCurrentNode` returns the Parallel and `DlgGetCurPlaybackController` returns nil while it runs. Pause and resume (vfuncs 10/11) are the base no-ops. The leaf *instance* (vfunc 12 = 0x9748b0, used by `DlgPause`/`DlgResume`/`DlgStopAfterNodeCompletes` through 0x7cdda0) is the first kept element's nested instance, while its executor holds exactly one.

**Evaluations** (modes 2 and 3) start the element runs too, so the node finder searches every element chain in element order. Only mode 3 counts the node.

## Exit [EXE 0x96e840]
No visibility prologue. Mode 1: count, post a stop-after command (type 3, priority 1000 [0xc626c8], 0x7d03c0), status 2 (and 2 on every later update). The top-level executor takes it in the same step loop and releases its current node (0x7cdd80); the next `Update` finds no node, so the instance ends: finished callbacks, then removal (choice registrations, idle group, dialog-end callbacks, retire scripts). The Exit gets no end callback and no `NoteExecuted`; the pending deque is never popped. Nested executors can't take a type 3 (flags 0 or 1|4), so an Exit inside a case, element or jump-and-return chain holds there and ends the whole top-level instance. Mode 2: status 2 (the walk halts, uncounted). Mode 3: counted, done.

## Chore [EXE 0x969730]
Fields: `mChore` +0xe0, `mPriority` +0xe4 (int), `mLooping` +0xe8 [0x5e88ac–0x5e8995]. Visibility prologue as the other kinds. Mode 2: done, uncounted; mode 3: counted, done. Mode 1, status 1: count; status 3 is set first, so a chore that doesn't load is done. Otherwise `DlgManager+0x40` = the instance id, a new PlaybackController bound to the active scene's time scale, `Chore::Play(prio = mPriority)` (the third argument 0, where an Exchange passes 0xdd824c), `DlgManager+0x40` = −1 (0x52f6e0), controller flag 0x40 = `mLooping`, then a 0.25 s fade-in (0x6eb480 → 0x5fd080) when the chore's `mFlags & 2`, else Play (0x5fc2d0); registered as the current playback controller (0x7d4220); status 2. Later: the ChorePlayer tick (0x7d3fc0) and, once the controller's finished flag (0x1000) is set, Stop (0x7d4010: Stop + Kill if not finished) and done. A looping chore never finishes, so its node holds the chain until it is retired. `DlgGetCurPlaybackController` takes the leaf Chore's controller before an Exchange's (casts at 0x70b824, 0x70b883). The five Ep101 Chore nodes (townFair `bg_townFair_choreplay_freeWalk01–05`, chore `mFlags` 4) play at once at priority 100.

## Jumps [EXE 0x96f880, `GetTarget` 0x635440]

**Target:**
- **Class 1** — by name: the dlg's name map (+0x40), the first node in that name's list. The dlg is `mhJumpToDlg` if loaded, else the current one.
- **Class 2** — the parent: walk `mPrev` to the chain head, then the owning child's `mParent`.
- **Class 3** — from the parent, follow `mNext` to the first Wait; the target is that Wait's `mNext`.

`mJumpToLink` is never read at run time. `mChoiceTransparency` (+0x10c) is read by the node-finder criteria test [EXE 0x846f18] (`DlgChoicesGetDisplayProps`); it is 0 in every S1 dialog (this corrects REPORT-executor; research/2026-10-12/sp4e/REPORT-dlgnodes.md).

**Behaviour:**
- **1, jump:**
  - a null target → done (continue after the Jump);
  - with `mVisibilityBehavior` 2 (obey) and an invisible target → done;
  - otherwise post a jump and stay running. The jump runs in the same step loop.
- **2, jump and return:** same null/visibility rules. Otherwise the target runs in the Jump's own organizer (flags 1|4), as a nested instance sharing the context (instance id, runtime props, command queue). It starts with `runNow = 1` (stepped at once) and is updated inside the Jump's update each frame. When it ends the Jump is done. Nested runs fire no dialog begin/end callbacks and run no retire scripts.
- **3, return:** post a return. Nested executors with flag 4 end the nested instance. At top level nobody can run it, so the Jump consumes its own command on its next update and is done: a one-frame no-op [0x96fc80].

## Choices [EXE]
- **`DlgSelectChoice(inst, id)`** (0x70a790) only sets that choice's input in the global input map (0xdd8e6c), and only if the id is a key there.
- **Choice pass** (0x7c1490): for each registered Choices node, in registration order, test each choice's condition set (AND; an empty set is true). The first satisfied choice:
  1. fires the type-22 callback with instance 0 and count 0;
  2. `NoteExecuted`s the choice;
  3. posts a jump to its chain.

  A visible pre-choice child with a link becomes the target, with the choice chain pending. A visible post-choice child with a link is pending after it. The order is pre → choice → post. That Choices node's registrations are then removed.
- **Registration (0x7c0990)** builds one entry (0xd8 bytes) per visible choice and runs two mode-2 evaluations on the Choices instance's own context (+0x5c):
  - **Evaluation A** (0x7cc950 → 0x7cb940, criteria Flags 1, as `DlgChoicesGetDisplayProps`) goes from the link target to the first node whose class-flag word has bit 0. With no match the choice is **not registered** [0x7c0e05]. Class-flag words [EXE vtable slot 3]: Exchange 0x51, Choices 0x61, Logic/Chore/Exit/Idle/Script/Wait 0x01, Conditional 0x62, Jump 0x02, Start 0x42, Text 0x54, Notes 0x48. So a Conditional link target is passed over, and its case chain is searched.
  - **Evaluation B** (DlgVisitorPropCollector, crit class Jump) runs from the child and collects the presentation keys into the entry (+0x80). `DlgGetChoices`' "Choice Display Text" / "Choice Icon" come from that set [0x70c467], so a choice whose text sits on a Conditional case gets the case's text. The collector has a node visit (0x6421d0, the node's props at +0x1c) and a child visit (0x642310, the child's props at +0x2c), so the cases and Sequence elements the evaluation enters give their keys too [EXE]: Ep106 env_creepyMansionInterior_dinner's CassieSparklezChoices choice `b724e83763af556d` has no text of its own and links to the Sequence `td_inv_seq`, whose first element carries "Cassie, you got upset before."; the exe shows that text (DlgGetChoices and DlgChoicesGetDisplayProps both answer it), not Jesse's first line [ORACLE 2026-11-01, Wine, "Mansion Dinner Freewalk" + the reticle's Talk To on `obj_logicalCassieSparklez`]. `mcsm_flow` models B at registration (`presentationProps`) as a walk: the choice, then the visible nodes along its chain, a Conditional's first visible case and that case's chain, a visible Sequence's current element (what Init's mode-2 GetTarget settles on, read from the saved state without saving: `sequencePeekTarget`) and that element's chain, up to a Jump with transparency 0. Unlike the exe's evaluation, the walk takes no context or input ids and creates no instances, so a fresh shuffled Sequence (whose Init would draw) gives no element [INFERRED; no S1 shuffled Sequence holds presentation keys]. S1's choices with their text on Sequence elements: the dinner's CassieSparklezChoices and ShadowDanChoices (`073c70715b0cf392`), and env_ellieCourtyard `f6d2ddc2ce849066` (a single sequence with one text per element, so the option's text changes after the first play) [LOCAL survey of every S1 flow, fix-ep106e]. A is modelled at registration too (`reachesRegistrable`, a walk like B's; a visible Jump, Sequence, Parallel or Marker counts as a match since their words are untraced). Every S1 choice's link reaches a bit-0 node statically, but a Conditional whose diesOff cases have all died reaches none: Ep108 env_snowyVillage's Clutch talk (choice `94fe2aa6ccd806c2`, its two topic texts on the cases) drops out of the round once both topics are used, instead of staying as a blank option that loops back to the same round [LOCAL fix-ep108]. In S1, B changes only env_wildernessMine `b1dbcd3130cfacc1`, whose text sits on its cases (engine-api.md, Dialog bindings).
  - Entry fields: +0x70 the Choices node id, +0x78 the child id ("Choice Object ID") [0x7c0fc7–0x7c0fdb].
- The jump retires the running node in the same frame: the idle Exchange is Stop + Kill, with no end callback. GameDialog.lua calls `DlgSelectChoice` only once the running dialog's current line has ended (engine-api.md "Subtitles", dialog instance), so in play the Exchange is retired after its line.
- **The shared queue decides who runs it.** While a jump-and-return Jump's nested run is current, its organizer (flags 1|4) pops the choice jump first. The nested current node is retired, the chosen and post chains run inside the nested instance, and the parent then continues after the Jump. A Conditional's organizer (flags 0) can't run jumps, so the top level does, retiring the Conditional and its nested run. [EXE, REPORT-executor Q3; `mcsm_flow` jumps_test]

## Visibility (`IsVisible`, 0x9e2ea0) [EXE]
The result is the AND of four tests, and the script always runs:
1. the Rule's conditions (when `flags & 1`);
2. not died (when diesOff);
3. downstream (when `mNodeTypeFlags` ≠ 0; never in S1);
4. the script condition: trimmed, with `return ` prefixed unless the text contains it, run by `DoString`. **Any** result of `"false"` or `"nil"` (case-insensitive) hides (details below).

**`NoteExecuted`** (0x9e2dc0) sets the died flag of a diesOff owner in the context's runtime PropertySet. For a top-level run that is the global `all_dlg_state.prop` [0x7d0c66], which also holds the execution counts (0x7d16f0).

## Instance removal (`OnInstanceRemoved`, 0x55aef0) [EXE]
In order:
1. clear the instance's choice registrations;
2. 0x7d41f0;
3. clear idle group `DlgContext<id>` with the out defaults;
4. the **dialog-end callbacks**;
5. every retire script, by `DoString`, in insertion order.

**`DlgRun`** (0x70d0c0 → 0x7ca2b0) creates the instance with the start node current. It fires the dialog-begin callbacks **synchronously** [0x7ca66c], but doesn't step: the first node runs at the next `DlgManager::Update`. That is the same frame when `DlgRun` is called from a ScriptManager thread.

## Callbacks into Lua [EXE]
- **Node begin/end:** `DoString` of the text built at 0x7d2e90, for the function registered for the node's type, then for `"all"` unless the type is 22 or 23:
  ```
  <fn>("<Dlg::mName, with .dlog>", "dlg_id: <u64 decimal node id>", <instance id>, <count>);
  ```
  - There is no escaping. The count is the executions before this one at begin, and including it at end.
  - Child callbacks (22 choices child, 23 conditional child) are begin-only, with instance 0 and count 0.
  - One function per type, a later `DlgSetCallbackNode*` replacing the earlier. A nil name stores `""`, so the chunk fails to compile. Unknown type names (id 20) are ignored.

  Type ids (0x437c10):

  | Type | Id | Type | Id | Type | Id |
  |---|---|---|---|---|---|
  | choices | 1 | logic | 8 | wait | 13 |
  | conditional | 2 | script | 9 | notes | 14 |
  | chore | 3 | sequence | 10 | parallel | 16 |
  | exchange | 4 | start | 11 | marker | 17 |
  | exit | 5 | text | 12 | storyboard | 18 |
  | idle | 6 | | | all | 21 |
  | jump | 7 | | | choices child | 22 |
  | | | cancel choices | 15 | conditional child | 23 |

  Any other name is 20 and ignored.
- **Dialog begin, dialog end, choices available:** `Callbacks::Call` → `LUAFunction`, with the instance id as a Lua number.
  - The global is resolved when it is registered (`lua_getglobal` + `luaL_ref`); a nil global is never called.
  - The lists are append-only, called in insertion order.
  - Dialog-begin fires only for run mode 1.
- Every callback starts a new ScriptThread that is resumed at once (0x512ab0). It continues in later ScriptManager updates if it yields.

## Idle slots (IdleManager, 0xdd8cf0) [EXE]
Groups are keyed by name. A slot's own settings default to "use defaults". It resolves through `IdleSlotDefaults` by `mIdleSlot`:

| `mIdleSlot` | Defaults |
|---|---|
| 1 | "Idle Defaults: Background Slot" |
| n ≥ 2 | "Idle Defaults: Idle Slot n−1" |

- **Engine defaults:** base priority −998; styles 4 (ease); times 0.25. A slot with no entry has base 100.
- **Project.lua `SetIdleSlotPrefs`:** every style 2 (immediate); the Background slot's base −500.

**`Set`** (0x9e43e0):
1. Style 1 resolves to the transition style if the slot is busy, else to the in style.
2. Time −1 resolves to the default time; a time of 0 forces immediate.
3. The chore plays at `counter++`, the counter starting at the base.

**Activate** (immediately, or when a fade-in completes, 0x9e3af0):
- Stop + Kill the old idles;
- set the new one's priority to the base;
- set the counter to base + 1.

**Null idle:** `Clear` with the out style and time.

So the treehouse blocker plays at **−500**. SP3's −499 was off by one.

- **Consecutive exchanges snap; the exe holds the frame between them** [ORACLE 2026-10-28, VM 3, Ep105 Jungle Fortress Night `use_Olivia`, frames at 1/120 s]: when `use_Olivia_1` ends (8.290) the choices node takes its only choice the next frame and `use_Olivia_4` starts a frame later; the exe draws `use_Olivia_1`'s last pose (Jesse's arms out), holds that image for the five frames between (no exchange chore, then `_4` at 0), and draws `_4`'s pose (arms down, mouth open) from its 0.03 s. The pose jump is the data's; nothing blends one exchange into the next. The port holds the same frames (run 20261027-213511 dump 3, "snap"; `data/work/coordinator/agents/anim5/oracle/oli`).
- **The blocker runs under the exchange** [ORACLE 2026-10-26, harness, Ep105 `cs_jungleTemple`]: an idle node right before an exchange starts its chore in the same frame (`bg_jungleFortress_jungleTemple_blocker02` and `env_jungleFortressNight_cs_jungleTemple_8` both at 3.702 when caught), so the blocker's own resources play under the cutscene. Its Petra walk (`skM1_minecraftGMWalk_toStandA`, priority 15, contribution 1 → 0 at 5.4492) shows through while the cutscene's `skM1_petraStandA_toHandsUp` fades out (5.133–5.533), and when it ends her arms snap from its last pose to the HandsUp style idle in one frame: the exe does the same at the same chore time (frames 5.433 → 5.450 at 1/60 s; run 20261025-104612 dump 5, "So much for treasure"). [ORACLE]

## Rules [EXE, REPORT-rules Q1]
`Rule::TestConditions` (0x845c40), `PerformActions` (0x845cd0) and `PerformElse` (0x845e20) are the same for Logic nodes, visibility rules, rule conditions and `RuleExecute`.

**Test**
- An inactive rule tests false. Without a Game Logic set, every test is false. Deep-empty conditions test true.
- **A group** (0x853210): with items, only the items are tested, in file order; otherwise the nested groups. Operator 1 is AND (a false result returns false), 2 is OR (a true result returns true), and any other value gives the last result. A nested empty group is false.
- **An item** (0x852c80): its own keys in ascending unsigned CRC order, combined by the group's operator.
  - The agent is `"Game Logic"` (case-sensitive), meaning the Game Logic set, or else `Agent::Find(Symbol(mName))` over all loaded scenes.
  - A missing agent skips the key. A key missing from the agent (own keys, then its parents depth first) fails the item at once.
- **Comparison codes:** 0 equal (Equivalence); 1 agent < item; 2 >; 3 ≤; 4 ≥.
  - Negation gives ≠, and swaps 1↔4 and 2↔3. Other codes are false.
  - Codes 1–4 exist only for int8–uint32, float and double; other types are false.
  - The agent's type reads the item's value.

**Perform** (0x852b70)
- With items, every item runs, ANDed, with no early exit; otherwise the nested groups.
- Per own key in ascending CRC:
  - a missing agent or key → false, and no key is created;
  - the value: action 0 is the item's value, 1 agent + item, 2 agent − item, in the item's type (≥ 3 has no source);
  - an equal value is not written. Otherwise it goes to the agent's own set (overriding a parent's key), through the same setter as a Lua write, so key callbacks fire.

**Flags**
- 0x20 is execute-once: a perform or else that returned true sets `"Inactive"` in the runtime set named `mRuntimePropName`. That set is shared, so every rule of that name goes inactive: tests false, perform/else true with no effect.
- 0x40 binds no runtime set.
- 1, 2 and 4 are never read, so 3 versus 5 doesn't matter.

**Logic node:** at status 1, count, done, then `test ? perform : else`, all in one step.

## Ids and state [EXE, REPORT-rules Q2–Q4, Q8]
- **Instance ids** come from `DlgManager+0x28` (from 1, wrapping at INT_MAX). Every `DlgContext` built without a generator takes one:
  - `DlgRun`, `DlgIsObjVisible` (so `Dialog_Run`'s run gets k+1);
  - the evaluators (`DlgEvaluateToNode`, …);
  - `DlgGetChoices`' "First Line".

  Nested runs share their parent's id. `DlgRun` returns −1 when the node isn't found.
- **`DlgRun(dlg, node)`:**
  - `"dlg_id: N"` names an id;
  - a 38-character `{…}` GUID is neither;
  - anything else is `Symbol(name)`.

  It resolves a node by name (the first in file order of the name map, which holds every node), else a child; or by id, else a child. Any node type can start a run.
- **Choice ids** come from a process-global generator (0xdd8e60, from 1). Every input condition takes one when its condition set is instantiated, and the input map (0xdd8e6c) gets `id → false`; the destructor removes it.
  - A Choices update instantiates every child twice: a throw-away for the visibility pass, then a registration. So the cs_treeHouse round-1 ids are n+4…n+7.
  - `DlgSelectChoice` sets `true` only for an id the instance has registered.
- **`DlgGetChoices`** returns the registered choices with an input, in child order:
  - `"Choice ID"` (number);
  - `"Choice Object ID"` (`"dlg_id: N"`);
  - `"First Line"`;
  - `"Dlog"`;
  - the choice's own `Choice Display Text` and `Choice Icon`.

  Timed: choices with a Time condition, plus `"Total"` and `"Remaining"`.
- **`all_dlg_state.prop`:**
  - `"id_execution_count_map"`: Map<DlgObjID, int>, keyed by node id only, so global across dialogs;
  - died flags under `Symbol(crc64_continue(ownerId, "vis died off"))`.

  Both persist for the process; only `DlgClearRuntimeState` clears them. It is a runtime set like the agents' (`0x55a720` → `0x55d910` creates it in the runtime location with PropertySet +0x4 bit 4), so **SaveGame's per-set job (0x55bd20) saves it with the game and LoadGame restores it** (ResetGame clears it first) [EXE]. Sequence states, counts and died flags therefore come back with a checkpoint: Ep104's maze vines (`use_vinesEntrance`, a repeat-final sequence: look at, then climb) climb on the first use after a Continue from the checkpoint the look-at reached. Port: the bundle entry `all_dlg_state.prop` keeps `id_execution_count_map` and, in our JSON container, the died owners and the sequence states under one key each (the exe keys them by `crc64(id, "<key>")`); saves written before fix-vines have none.

## Visibility details [EXE, REPORT-rules Q7, Q9, Q10]
- **The script:** trim `" \t\r\n"`. If it lacks `"return "` (case-sensitive), it becomes `"return " + S + "\n"`. `DoString` with chunk name = S, on the current thread or the main state.
  - Hidden iff **any** result is "false" or "nil", case-insensitively.
  - A compile failure (`["FAILED"]`), a runtime error (no results) or no results are visible.
- **No cache.** It is evaluated:
  - at `advance`'s look-ahead;
  - again at the status-1 check;
  - in the update prologue of Exchange, Script, Wait, Jump, Idle, Choices, Logic and Conditional on every update call, even while running.

  The Jump obey check adds one. A node reached by `advance` runs its script at least 3 times in its first step.
- **Skipped nodes:** nodes skipped in `advance`'s walk get no `NoteExecuted`, count or callbacks. A jumped-to or popped node found invisible at status 1 is `NoteExecuted` (as the node left), with no count.

## Evaluation runs (modes 2 and 3) [EXE 0x70edf0, 0x7cb940; REPORT-api-dialog B]
`DlgEvaluateToNode(dlg, start, typeName, update)` and `DlgGetChoices`' "First Line" run a **throw-away instance**:
- The start is a node or a child (by name, `"dlg_id: N"` or Symbol); not found → nil with no id consumed. Otherwise the context takes a fresh instance id, mode 2 (3 with `update`).
- The type name maps case-insensitively to a class id (Choices 1, Conditional 2, Chore 3, Exchange 4, Exit 5, Idle 6, Jump 7, Logic 8, Script 9, Sequence 10, Start 11, Text 12, Wait 13, Notes 14, …; unknown → 20; "all" 21 matches any node). Children are never matched.
- The runner loops `Update` at most 3 times, following jumps (so at most 2 jump targets). A node finder visits each visible node in its update prologue; the first match is recorded, its node stopped (status 4) and a type-4 command posted, ending the walk. Invisible nodes are never found.
- **Per kind:** nothing runs in mode 2 — no chores, idles, scripts, rules, condition tests, choice registration or choices-available; mode 3 adds the execution counts. **Exit halts mode 2** (status 2) and continues in mode 3. Jumps count in every mode. A Conditional picks its case (case scripts run) and runs the case chain nested; in mode 3 its type-23 begin callback fires and the case is NoteExecuted.
- Modes 2 and 3 fire no node or dialog callbacks, no NoteExecuted in `advance`, no idle-group clear and no retire scripts; visibility evaluates exactly as in mode 1.
- The result is the found node's table (`Dlog`, `Type` as a Symbol, …) or nil. On the treehouse every "exit" check returns nil, and a 4-choice round consumes 8 instance ids and 8 input ids after registration.

## Child nodes and choice display props [EXE 0x70df80, 0x7119a0; REPORT-dlgnodes Q2–Q3]

- **`DlgNodeGetChildNodes(dlg, node [, visibleOnly])`:**
  - Returns a node's children (choices, pre-choice, post-choice; cases; elements) as node tables.
  - Keys are `PreChoice` / `PostChoice`, else 1..n over the children included.
  - `visibleOnly` is read only with exactly 3 arguments. Each child's visibility comes from its own instance: one context id, plus a choice's input ids.
  - Returns nil for a child start, no node, or nothing included.
- **`DlgChoicesGetDisplayProps(dlg, choicesNode)`:** pre/post children are skipped. For each linked, visible choice:
  - **Evaluation A** (mode 2, stop on first) runs from the link target to the first node whose class-flag word has bit 0. Exchange 0x51, Logic 0x01 and Choices 0x61 have it; Start, Jump and Text don't. The other kinds are untraced and taken as clear. A choice with no match is left out.
  - **Evaluation B** runs from the child start up to a Jump with `mChoiceTransparency` 0. It collects the presentation keys ("Choice Display Text", "Choice Icon") from the choice's own user props and from every visited node's and entered child's (a Conditional's case, a Sequence's element: the collector's child visit 0x642310); later ones win [ORACLE 2026-11-01: CassieSparklezChoices' second entry is its Sequence element's "Cassie, you got upset before."].
  - The result is keyed `"dlg_id: <child>"` with typed values, or nil when empty.
  - Ids: per linked child, 1 plus the input ids; +1 if visible (A); +1 if A matched (B), plus the input ids again.
- ReticleVerb.lua builds the reticle's verbs from these (the Wilderness `use_*` Choices with "Choices - Reticle"). Without them the reticle falls back to the agent's "Look At", whose missing Node ID makes `Reticle_OnChoicesAvailable` stop the dialog.

## Child starts and pausing [EXE; REPORT-api-dialog A]
- **`DlgRun` with a child** (a choice or case) starts the child's chain; the child's input conditions take input ids like a registration.
- **`DlgPause(id)`** skips the instance in the update and pauses its current Exchange's controller and its Time conditions (their elapsed time freezes); `DlgResume` undoes it.
- **`DlgStop(id[, fire])`**: deferred while the manager updates; the current node is retired, the finished callbacks fire unless `fire` is false, then the instance is removed. `DlgStopAll` and a scene RemoveAll don't fire them.
- **Leaf queries** (`DlgGetCurrentNode/Dialog/CurPlaybackController`) follow nested runs to the innermost node through vfunc 7 (a Conditional's, Sequence's or jump-and-return Jump's run, not a Parallel's); the controller only for an Exchange or Chore once played.
- **The leaf instance** (0x7cdda0) is a different walk, through vfunc 12: a Conditional's or Sequence's nested instance, a Parallel's first element instance, never a Jump's (base 0x7be4f0). `DlgPause`/`DlgResume` pause or resume that instance's current node (0x7cdd60 → vfunc 10/11), and `DlgStopAfterNodeCompletes` sets that instance's flags (+0x70, +0x71) [EXE 0x7cace1, 0x7cae8b, 0x7cdf6b].

## Not reproduced yet
**Warned by name:**
- Downstream visibility (counted visible).

**Silent differences:**
- CancelChoices (no S1 meta class).
- The ease curve of idle fades (linear for now).
- `0x7d41f0` in instance removal.
- CancelChoices in evaluation runs (untraced).
- `DlgPause`/`DlgResume` and `DlgStopAfterNodeCompletes` act on the top-level instance's current node, not on the leaf instance (0x7cdda0, above): a nested Exchange (in a Conditional case or Sequence element, or a Parallel's first element) keeps playing under `DlgPause`.
- The Shuffle draws come from a generator of the executor's own (default xorshift128 state) unless the host passes the engine's shared one; the exe's 0xda3f94 is drawn by other systems too.
- The Chore node's handle lock (vfunc 19, 0x7be2c0) and the global counters reset by a Sequence's first rebuild ([0xdeb7d4]+0x107c/0x1080).
