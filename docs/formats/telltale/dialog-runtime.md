# Dialog runtime (GameApp.exe's `DlgManager`)

How S1's exe runs a dialog: the frame order, the step loop and its commands, each node kind, jumps, conditionals, visibility, idle slots, rules and the Lua callbacks.
Choices, evaluation runs and the ids are in [dialog-choices](dialog-choices.md); the dialog class itself is in [dlg](dlg.md) and our editable form of it in [flow](../port/flow.md).

## Frame order [EXE 0x655f90]

1. `PlaybackController::UpdateAll(dt)` runs first. [EXE 0x656175]
2. If dt ≤ 0, the frame skips to after the dialog update.
3. The SaveLoadManager runs, then the ScriptManager (Lua threads). [EXE 0x6561ee]
4. `ChoreInst::UpdateAll` runs. [EXE 0x65620a]
5. The `Periodic` list runs head to tail, and it includes `DlgManager::Update`. [EXE 0x656241]
   Periodics insert at the head, so the order is the reverse of construction.

Consequences:
- An Exchange's controller created in frame N first advances in frame N+1.
- A chore that reaches its end in frame N is finished (flag 0x1000) in frame N+1's UpdateAll.
  Its Exchange completes in frame N+1's dialog update.

## `DlgManager::Update` [EXE 0x55aec0]

1. It sets the in-update flag.
2. It runs the choice pass over every instance. [EXE 0x55adf0, 0x7c1490]
3. It runs the executor update. [EXE 0x7cb3d0]
4. It clears the flag and runs the `DlgStop`s deferred during the update. [EXE 0x55a760]

### Executor update [EXE 0x7cb3d0]

- For each instance in id order, unless its `is_paused` key is set, the executor alternates `Update()` and `ProcessCommands()`. [EXE 0x7ceb50, 0x7cf200]
- It does so up to 25 times, stopping when the instance finishes or no command was processed.
- The 25th step logs a warning and terminates the instance (`push 0x19`). [EXE 0x7cb66b]
- Finished instances are removed after the loop.
- A top-level removal runs `OnInstanceRemoved` (see "Instance removal").

### Commands [EXE 0x7cf200]

Commands go into one priority queue per top-level instance, shared by its nested runs, highest priority first.

| Type | Command | Priority | Run by |
|---|---|---|---|
| 1 | jump `{"jump to node id", "jump to node dlg", "pending nodes post jump"}` | 500 | executors with flag 1 |
| 2 | return | 500 | executors with flag 4 |
| 3 | stop after the current node: the executor releases its current node with no Stop and no end callback (0x7cdd80), and the next `Update` finds none, so the instance ends | 1000 | executors with flag 2 |
| 4 | stop request, posted only by an evaluation run's node finder | 2000 | — |

- The top-level `DlgManager` executor has flags 1|2. [EXE 0x55a93d]
- A jump-and-return organizer has flags 1|4. [EXE 0x96f5bb]
- A Conditional's and a Sequence's organizer and a Parallel's element executors have no flags. [EXE]
- A command an executor can't run stays queued. [EXE]

## The instance [EXE 0x7ceb50]

`Update()` loops over the current node:
- **Status 1 (new):** if the node is invisible, `advance`.
  Otherwise it fires the node-begin callback, with the count of executions before this one, then runs the node's update.
- **Status 2:** it returns "running".
- **Status 3:** it fires the node-end callback, then `advance`s and continues. [EXE 0x7ced84]
- **Status 4:** stopped.
- **No current node:** the instance is finished.
- At a node's completion, a set stop-after flag posts a stop-after command and releases the node with no advance. [EXE 0x7cee64, 0x7cedfb]

### `advance` [EXE 0x7ce490]

1. It `NoteExecuted`s the node it leaves (diesOff), then releases it.
2. It walks `mNext`: the first visible node becomes current, and invisible ones are skipped. [EXE 0x7ce6c3–0x7ce86d]
3. At the chain's end it pops the front of the pending deque, with no visibility check; `Update` checks it at status 1. [EXE 0x7ce0b0]

### `JumpTo` [EXE 0x7cf010]

1. It retires the current node with Stop (vfunc 14), with no end callback and no `NoteExecuted`:
   - an Exchange does Stop + Kill, with no fade;
   - a Conditional or Sequence stops its nested run first [EXE 0x969510];
   - a Parallel stops every element run [EXE 0x974860].
2. It makes the target current, with no visibility check here.
3. It replaces the pending deque with the command's list.

The step loop then calls `Update()` again in the same frame. [EXE]

### Run modes [EXE]

- The run mode sits at +0x18: 1 normal, 2 skip, 3 begin callback then done.
- Callbacks fire in mode 1 only.
- Modes 2 and 3 serve evaluation runs (see [dialog-choices](dialog-choices.md) "Evaluation runs (modes 2 and 3)"). [INF]

## Node kinds [EXE]

Every kind counts an execution at status 1, after the begin callback. [EXE 0x7d1760]

| Kind | At status 1 | Later |
|---|---|---|
| Start, Text, Notes, Marker | done | — |
| Exchange (0x96e0c0) | plays its chore; status 2 (see "Exchange") | done when the controller's finished flag (0x1000) is set, then Stop |
| Idle (0x96ed00) | sets slot `mIdleSlot` of group `"DlgContext" + id` (0x7d0270); style = the override if `mOverrideOptionStyle == 2`, else 1; time = the override if `mOverrideOptionTime == 2`, else −1; done in the same step | — |
| Script (0x9708c0) | see "Script" | blocking: done when the thread finishes |
| Logic (0x970020) | `Rule::TestConditions` → `PerformActions`, else `PerformElse`; done in the same step | — |
| Choices (0x7c11d0) | registers its visible choices; done in the same step (see [dialog-choices](dialog-choices.md) "Choices") | — |
| Wait (0x976e50) | status 2; tests its conditions in the same call | done when all are satisfied, tested once per `Update` |
| Jump (0x96f880) | `NoteExecuted`s itself, then by behaviour: 1 posts a jump, 2 runs the target nested, 3 posts a return | see "Jumps" |
| Conditional (0x9674f0) | the first visible case in child order runs in a nested run (flags 0), with the type-23 callback and `NoteExecuted` of the case; with no case it is done | done when the nested run ends |
| Sequence (0x9716e0) | one element per visit, run nested (flags 0) | done when the nested run ends |
| Chore (0x969730) | plays `mChore` at `mPriority` | done on the controller's finished flag, as an Exchange |
| Exit (0x96e840) | posts a stop-after; status 2 for good | the instance ends in the same step loop |
| Parallel (0x974d80) | every element visible when the instance was made runs its chain nested (flags 0), all at once; status 2 | done when every element run has ended |

- A Wait's Time condition of duration class 2 never passes, so such a Wait holds until a jump retires it. [EXE 0x9c6aed]
- A Choices node's chain runs on along `mNext` in the same step: in S1 that is the round's idle Exchange, then an indefinite Wait that only the choice jump retires. [EXE] [LOCAL]
- `self` in node scripts is the context's user-table ref (`DlgGetUserTable`), which no S1 code sets, so `self` is nil. [EXE 0x443120] [INF]

## Exchange [EXE 0x96e0c0]

- An Exchange plays its chore through a new PlaybackController at `cvttss2si(mPriority)`, so 9900.0 becomes 9900. [EXE 0x96e329]
- It sets that controller as the instance's current playback controller and sets `DlgManager+0x40` to the instance id. [EXE 0x7d4220]
- The node is set done (status 3) before the chore is looked for. [EXE 0x96e1e3]
- A null chore builds an "Exchange-generated chore" at priority 9900 with controller flag 0x400000. [EXE 0x96e425]
- The generator counts the exchange's line elements and returns nothing when there are none, so an exchange with neither a chore nor a line plays nothing and is done at once. [EXE 0x96ddc0, 0x633a50]
- The generator's per-line step, which would handle a line with a recording, is untraced. [EXE 0x7c9140] [INF]
- Stop is Stop + Kill, with no fade. [EXE 0x96e5f0]
- A "Chore Crossfade" value would end the chore early with a fade; no S1 chore has one. [EXE] [LOCAL]
- `DlgExchangeGetChore(dlg, node)` returns an Exchange node's chore name; the binding is described in [dialog](engine-api/dialog.md) "Dialog bindings". [EXE 0x710de0]

### Chore-less exchanges with lines in S1 [LOCAL]

- Three are reached from a named start: Ep101 `env_wilderness` amb_callReuben, `env_wildernessMine` logic_checkPreCrafting, and Ep106 `env_creepyMansionExterior` cs_toTheWindow (IVOR's "Hoo. Hoooo.").
  Their lines have no voice and no lipsync.
- 31 more sit in chains with no named start: Ep101 `env_wildernessTile`, Ep102 `env_sorenInterior`, Ep104 `env_forestCave_*`, `env_forestChasm`, `env_sorenCourtyard104Destroyed` and Ep105 `env_newWorld_return`.
  Some of Ep104's forestChasm lines have recordings.
- For Ep106's cs_toTheWindow exchange the exe starts an unnamed chore at priority 9900, shows no subtitle (no line_start) and kills it two frames later, when its length-0 controller has finished and the exchange is done.
  [ORACLE ep106 env_creepyMansionExterior cs_toTheWindow]

### A chore that fails to load

- An exchange whose chore fails to load plays as one with no chore.
- Ep107 `env_labMesaUnderground` cs_portalNetwork's exchange `19243a1214cf6cc6` names `env_labMesaUnderground_cs_portalNetwork_16.chore`, which the exe can't load (it holds a class the exe has no description for; see [archives](archives.md)).
- After `_15`'s lines the exe starts an unnamed chore at priority 9900, kills it two frames later and goes on to `cs_walkAndTalkHarper_1`, with no line_start for the exchange's two lines, though both have recordings.
  [ORACLE ep107 env_labMesaUnderground cs_portalNetwork]

### Consecutive exchanges

- Consecutive exchanges snap: the exe holds the last frame of one exchange between them and nothing blends one exchange into the next.
  [ORACLE ep105 JungleFortressNight use_Olivia]
- When `use_Olivia_1` ends, the Choices node takes its only choice the next frame and `use_Olivia_4` starts a frame later; the exe draws `use_Olivia_1`'s last pose (Jesse's arms out) for the frames between, then `_4`'s pose from its 0.03 s.
  The pose jump is in the data.

## Script [EXE 0x9708c0]

- A script whose text is exactly `""` does nothing.
- An execute-on-retire script is appended to `"post_exit_script_calls"`. [EXE 0x7d11f0]
- Otherwise the text is loaded with `_ENV` = `{self = <user table>}`, whose metatable sends `__index` and `__newindex` to the old `_ENV`. [EXE 0x512460]
- It starts as a ScriptThread, resumed at once. [EXE 0x512ab0]
- The status is 2 when `mbBlocking`, else 3.
- A blocking script is done when the thread finishes (+0x14 & 4).
- The dialog never kills the thread; Stop is a no-op.

## Sequence [EXE 0xc62234]

`DlgNodeInstanceSequence` (vtable 0xc62234) runs one element per visit.

### Fields [EXE 0x5e2370–0x5e24fb, 0x5def6b–0x5df158]

- Node: `mPlaybackMode` +0xe0 (eSequential 1, eShuffle 2), `mLifetimeMode` +0xe4 (eLooping 1, eSingleSequence 2, eSingleSequenceRepeatFinal 3), `mElements` +0xe8, `mElemUseCriteria` +0x118. [EXE 0x5e2370–0x5e24fb]
- Element: `mRepeat` +0xb0 (eIndefinitely 1, eOne 2 … eSix 7, eMaxPlusOne 8), `mPlayPosition` +0xb4 (eUnspecified 1, eFirst 2, eLast 3). [EXE 0x5def6b–0x5df158]

### A visit [EXE 0x9716e0]

- The update is the Conditional's: the visibility prologue, the finder, then the organizer. [EXE 0x9f1700]
- It counts (modes 1 and 3), asks `GetTarget` for one element, and runs that element's chain nested (`runNow`, flags 0). [EXE 0x973900]
- With no element it is done at once, and the chain goes on along `mNext`.
- Elements get no child callback.

### State [EXE 0x7c58f0, 0x9719f0]

- The state is kept in the context's runtime PropertySet (`all_dlg_state` for a top-level run) under `crc64(nodeId, key)`, with the keys registered by 0x9719f0. [EXE 0x7c58f0, 0x9719f0]
- The keys: "complete cycles" (+0x8c), "cur elem index" (+0x88), "finished" (+0x90), "final shuffle" (+0x98, the last shuffled element's id), "elem data" (+0xa0, `{id, remaining}` per element in play order), "elem uses in cycle" (+0x94).
- So the state is global by node id, and `DlgClearRuntimeState` resets it.
- **Init** (vfunc 4 = 0x9738b0) is called by `CreateInstance`, so for every instance, look-aheads and probes included. [EXE 0x9738b0, 0x636ab5]
  With no saved state it rebuilds and saves; else it loads. [EXE 0x973d40]
  It rebuilds when the saved list is stale (an element gone, or a −1 on a non-indefinite element other than a repeat-final sequence's last) or no longer matches the node's elements. [EXE 0x971e10, 0x971ee0]
  Then a mode-2 `GetTarget` settles the current element, and the state is saved. [EXE 0x973520]
- **Rebuild** gives every element `remaining` = −1 for eIndefinitely, and the enum value − 1 for eOne..eSix (`dec eax` in the ElemInstance constructor), so eOne plays once. [EXE 0x9723e0, 0x9711c0, 0x9712e2]
  The order is the eFirst elements, then the unspecified ones, then the eLast ones.
  Sequential takes the unspecified ones in child order; any playback mode other than Sequential or Shuffle drops them.
  Shuffle draws them with `random() % n` from the engine's global xorshift128 at 0xda3f94, redrawing when the first draw is the last cycle's final shuffle; "final shuffle" is set to the last drawn. [EXE 0x640aa0]
  The same generator at 0xda3f94 is drawn by other systems too. [EXE]
  A repeat-final sequence's last element gets −1.
  The index and the uses start at 0.
  A Sequence's first rebuild resets two global counters, [0xdeb7d4]+0x107c and [0xdeb7d4]+0x1080. [EXE]
- **Playable:** the element is visible (its own visibility, evaluated each time) and `remaining` is > 0 or −1. [EXE 0x971520]
- **`GetTarget(mode)`:** when finished, none.
  If the current element isn't playable, it picks the next and saves.
  The target is the current element's link.
  In modes 1 and 3 it consumes the element (`remaining − 1` unless −1; at 0 the element is `NoteExecuted`; uses + 1), picks the next if it is no longer playable, and saves. [EXE 0x971cc0]
- **Pick next:** with no current element it rebuilds and takes it if playable. [EXE 0x9735a0]
  Otherwise it takes index + 1 and scans for a playable element.
  Off the end, complete cycles + 1 if uses > 0; a single sequence sets finished (index 0, no target from then on); the others rebuild and rescan, at most twice per call.
- Save is vfunc 16. [EXE 0x973a90]
- Reset takes a write-only snapshot, clears the element list, rebuilds, sets the uses to 0 and saves. [EXE 0x970f10, 0x972090, 0x9723e0]
- The ElemInstance constructor's repeat mapping (eIndefinitely → −1, eOne..eSix → value − 1) is at 0x9712c8–0x9712e3; other values leave `remaining` at 0. [EXE 0x9712c8, 0x9712e3] [INF]
- An element's child is a cast of the instance's child. [EXE 0x971060]
- The current element is none once the sequence is finished or the index is off the list. [EXE 0x971af0]
- "Current playable" tests the current element with the playable rule. [EXE 0x971c20]
- Pick next evaluates the current element's playability and ignores the result. [EXE 0x973739]
- A visit plays while the element's `remaining` is above 0. [EXE 0x971d1e]

### Consequences [EXE]

- Sequential repeat-final with eOne elements plays e0, e1, …, last, last, last ….
- Single plays the same, then nothing.
- Looping restarts the cycle.
- Evaluations (modes 2 and 3) run Init and `GetTarget` too: mode 2 never consumes but may rebuild (and draw); mode 3 consumes.

## Parallel [EXE 0xc623dc]

`DlgNodeInstanceParallel` (vtable 0xc623dc) runs all its elements at once.
S1 uses it once outside Template.dlog: Ep106 `env_creepyMansionInterior` node `d0f13a128f5c182e` (chain `cs_tippedArrows`), where one element plays an exchange and the other waits 12.8 s, then gives the player an item. [LOCAL]

- **Fields:** node `mPElements` +0xe0, `mElemUseCriteria` +0x110; the instance never reads the criteria. [EXE 0x5e25b5]
  The element (`PElement`) has no fields of its own.
- **Init** (vfunc 4 = 0x975d60 → 0x975610) runs in `CreateInstance` for every instance, look-aheads and probes included. [EXE 0x975d60, 0x975610]
  It sets status 1, then makes one `ElemInstance` per element in child order. [EXE 0x975050]
  An element is kept only if it is visible at that moment, by its own `IsVisible`. [EXE 0x974be0]
  Each kept element gets a `DlgExecutor` of its own, with flags 0. [EXE 0x7cc920]
  So element visibility is tested once, when the node's instance is made, before the node's own visibility.

### Update [EXE 0x974d80]

- It runs the visibility prologue and the finder's stop check, as the other kinds.
- **Status 1:** it counts (modes 1 and 3).
  Then, in every mode, each kept element's chain starts in its executor (`RunDlg` with `runNow` 1), in element order. [EXE 0x7ca2b0, 0x974f7f]
  The run's context is the `ElemInstance`, built from the Parallel instance, so it shares the instance id, runtime props and command queue. [EXE 0x974900, 0x7bd740]
  The copy itself is not traced field by field. [INF]
  It is stepped at once.
  The status becomes 2, even when every chain ended at once or no element was kept, so the node always takes at least one more update.
- **Later updates:** each executor's update (the same 25-step loop as the top level) runs in element order. [EXE 0x7cb3d0]
  The node is done (3) when the executors hold no instance between them. [EXE 0x97501c]
- With flags 0 an element run takes no jump, return or stop-after.
  A Jump or a choice in an element posts a command that the top level takes after the Parallel's update, retiring the Parallel.
  An Exit in an element ends the whole instance.
- An element whose chain start is missing gets no instance: `RunDlg` makes none. [EXE 0x7ca324]

### Elements, retire, leaf [EXE]

- Elements get no child callback and no `NoteExecuted`.
  The node itself gets the usual begin and end callbacks (type 16) and `advance`'s `NoteExecuted`.
- **Retire** (vfunc 9) stops every element executor, then runs the base Stop, which does nothing. [EXE 0x974860, 0x7c9d00]
  A jump or `DlgStop` therefore cuts the element exchanges (Stop + Kill).
- The leaf (vfunc 7) is the base one, the Parallel itself. [EXE 0x7bde30]
  `DlgGetCurrentNode` returns the Parallel and `DlgGetCurPlaybackController` returns nil while it runs.
- Pause and resume (vfuncs 10 and 11) are the base no-ops.
- The leaf instance (vfunc 12, used by `DlgPause`, `DlgResume` and `DlgStopAfterNodeCompletes` through 0x7cdda0) is the first kept element's nested instance, while its executor holds exactly one. [EXE 0x9748b0, 0x7cdda0]
- Evaluations (modes 2 and 3) start the element runs too, so the node finder searches every element chain in element order.
  Only mode 3 counts the node.

## Exit [EXE 0x96e840]

- An Exit has no visibility prologue.
- Mode 1: it counts, posts a stop-after command (type 3, priority 1000), and sets status 2, which it keeps on every later update. [EXE 0x7d03c0] [0xc626c8]
- The top-level executor takes the command in the same step loop and releases its current node. [EXE 0x7cdd80]
  The next `Update` finds no node, so the instance ends: finished callbacks, then removal (choice registrations, idle group, dialog-end callbacks, retire scripts).
- The Exit gets no end callback and no `NoteExecuted`; the pending deque is never popped.
- Nested executors can't take a type 3 (flags 0 or 1|4), so an Exit inside a case, element or jump-and-return chain holds there and ends the whole top-level instance.
- Mode 2: status 2, and the walk halts, uncounted.
- Mode 3: counted, done.

## Chore [EXE 0x969730]

- Fields: `mChore` +0xe0, `mPriority` +0xe4 (int), `mLooping` +0xe8. [EXE 0x5e88ac–0x5e8995]
- It has the visibility prologue, as the other kinds.
- Mode 2: done, uncounted; mode 3: counted, done.
- Mode 1, status 1: it counts, and sets status 3 first, so a chore that doesn't load is done.
- Otherwise it sets `DlgManager+0x40` to the instance id, makes a new PlaybackController bound to the active scene's time scale, and calls `Chore::Play(prio = mPriority)` with a third argument of 0, where an Exchange passes 0xdd824c. [EXE]
- It then sets `DlgManager+0x40` to −1 and controller flag 0x40 to `mLooping`. [EXE 0x52f6e0]
- It fades in over 0.25 s when the chore's `mFlags & 2`, else it plays. [EXE 0x6eb480, 0x5fd080, 0x5fc2d0]
- It registers the controller as the current playback controller and sets status 2. [EXE 0x7d4220]
- Later it runs the ChorePlayer tick and, once the controller's finished flag (0x1000) is set, Stop (Stop + Kill if not finished), and it is done. [EXE 0x7d3fc0, 0x7d4010]
- A looping chore never finishes, so its node holds the chain until it is retired.
- `DlgGetCurPlaybackController` takes the leaf Chore's controller before an Exchange's. [EXE 0x70b824, 0x70b883]
- The node takes a handle lock on its chore (vfunc 19). [EXE 0x7be2c0]
- The five Ep101 Chore nodes (townFair `bg_townFair_choreplay_freeWalk01–05`, chore `mFlags` 4) play at once at priority 100. [LOCAL]
- A Chore node whose chore doesn't load is done: status 3 is set before the play is tried. [EXE 0x96985e]
- Its ChorePlayer pause and resume slots are 0x7d3f90 and 0x7d3fa0. [EXE 0x7d3f90, 0x7d3fa0]

## Jumps [EXE 0x96f880, 0x635440]

### Target [EXE 0x635440]

- **Class 1**, by name: the dlg's name map (+0x40), the first node in that name's list.
  The dlg is `mhJumpToDlg` if loaded, else the current one.
- **Class 2**, the parent: walk `mPrev` to the chain head, then take the owning child's `mParent`.
- **Class 3:** from the parent, follow `mNext` to the first Wait; the target is that Wait's `mNext`.
- `mJumpToLink` is never read at run time.
- `mChoiceTransparency` (+0x10c) is read by the node-finder criteria test (`DlgChoicesGetDisplayProps`). [EXE 0x846f18]
  It is 0 in every S1 dialog. [LOCAL]

### Behaviour [EXE 0x96f880]

- **1, jump:** a null target makes the Jump done (the chain continues after it).
  With `mVisibilityBehavior` 2 (obey) and an invisible target, it is done.
  Otherwise it posts a jump and stays running; the jump runs in the same step loop.
- **2, jump and return:** the same null and visibility rules apply.
  Otherwise the target runs in the Jump's own organizer (flags 1|4), as a nested instance sharing the context (instance id, runtime props, command queue).
  It starts with `runNow = 1` (stepped at once) and is updated inside the Jump's update each frame.
  When it ends, the Jump is done.
  Nested runs fire no dialog begin or end callbacks and run no retire scripts.
- **3, return:** it posts a return.
  Nested executors with flag 4 end the nested instance.
  At top level no executor can run it, so the Jump consumes its own command on its next update and is done: a one-frame no-op. [EXE 0x96fc80]
- A Jump counts its execution in every mode for behaviours 1 and 3, and in modes 1 and 3 for behaviour 2. [EXE 0x96fa8f]
- With visibility behaviour 2 the Jump makes a throw-away instance of the target, then tests the target's visibility; an invisible target ends the Jump. [EXE 0x96f290]

## Visibility [EXE 0x9e2ea0]

`IsVisible` is the AND of four tests, and the script always runs:
1. the Rule's conditions (when `flags & 1`);
2. not died (when diesOff);
3. downstream (when `mNodeTypeFlags` ≠ 0; see "Downstream visibility");
4. the script condition (see "Visibility details").

`NoteExecuted` sets the died flag of a diesOff owner in the context's runtime PropertySet. [EXE 0x9e2dc0]
For a top-level run that is the global `all_dlg_state.prop`, which also holds the execution counts. [EXE 0x7d0c66, 0x7d16f0]

## Downstream visibility [EXE2 0x140939730, 0x140660330, 0x1406512f0, 0x14113c7b0]

- `IsVisible` calls the owner instance's downstream test (vtable slot 2) whenever `mNodeTypeFlags` ≠ 0, after the rule and died tests, and ANDs its answer in. [EXE2 0x140939884]
- A child's test (choice, Conditional case and the other `DlgChildInstance`s share it) evaluates from the child: a throw-away `DlgInstance` in mode 2 (it takes a fresh id from the global generator), criteria required, any class, default not pass, over the type ids the flags name; the child is visible iff the evaluation finds a node. [EXE2 0x140660330, 0x1406512f0, 0x14064c220]
- The flags name type ids through a table of 32 words that holds `1 << (t − 1)` at index t for t = 1 … 19 and 0 elsewhere: bit t − 1 is type id t (the class ids of "Evaluation runs"), so 8 is Exchange. [EXE2 0x14113c7b0] [ORACLE ep205b vis: `mem.read` after the Control Center's debug start]
- `mMaxNumNodeEvals` bounds the evaluation's node evaluations (set on the instance before the run, the rest read back after); −999 is the only value in the games' data. [EXE2 0x14064d1e0, 0x14064d290] [LOCAL]
- A node owner's test is another function (untraced). [EXE2 0x140660ac0]
- The games' only owner with downstream flags is Ep205 env_terminalControlCenter's "Look At" choice `345312f510515186` on the grid (flags 8, bound −999), whose chain runs Start → Conditional → an Exchange on either case: the exe answers `DlgIsObjVisible` true for it, as for its "Use" sibling. [LOCAL] [ORACLE ep205b vis]

## Visibility details [EXE]

- **The script:** trimmed of `" \t\r\n"`.
  If it lacks `"return "` (case-sensitive), it becomes `"return " + S + "\n"`.
  It runs by `DoString` with chunk name S, on the current thread or the main state.
  It hides iff any result is "false" or "nil", case-insensitively.
  A compile failure (`["FAILED"]`), a runtime error (no results) or no results leave the node visible.
- **No cache.** It is evaluated at `advance`'s look-ahead, again at the status-1 check, and in the update prologue of Exchange, Script, Wait, Jump, Idle, Choices, Logic and Conditional on every update call, even while running.
  The Jump obey check adds one.
  A node reached by `advance` runs its script at least 3 times in its first step.
- **Skipped nodes:** nodes skipped in `advance`'s walk get no `NoteExecuted`, count or callbacks.
  A jumped-to or popped node found invisible at status 1 is `NoteExecuted` (as the node left), with no count.

## Instance removal [EXE 0x55aef0]

`OnInstanceRemoved` runs, in order:
1. clear the instance's choice registrations;
2. 0x7d41f0 (untraced) [EXE 0x7d41f0];
3. clear idle group `DlgContext<id>` with the out defaults;
4. the dialog-end callbacks;
5. every retire script, by `DoString`, in insertion order.

`DlgRun` creates the instance with the start node current. [EXE 0x70d0c0, 0x7ca2b0]
It fires the dialog-begin callbacks synchronously, but doesn't step: the first node runs at the next `DlgManager::Update`. [EXE 0x7ca66c]
That is the same frame when `DlgRun` is called from a ScriptManager thread.
- In Minecraft2.exe a run made during the update, by a node's script (`Game_RunSceneDialog`, a scene swap's `Game_StartScene`), mostly first steps at the next update: five of six traced runs do (Ep202's hub `bg_radarRambles`, Ep201's new game `cs_Enter2`, the alley's `cs_atTheDoor`, the night treasure room's `cs_enter`, and the tunnels' `bg_spiderFight2`, run by `Game_RunDialog` from a script node of `success_spiderFight1` after its exchange, whose chore starts a frame after `cs_helpPetra_2`, which plays beside that exchange, ends, where the port starts it in that frame), while the night treasure room's `bg_radarRamble`, run by `Game_RunDialog` from its `cs_enter` instance's script node, steps in the same update.
  What decides is the instance's heap address: the executor pass (0x1406537b0) walks a `std::set` of instance pointers in address order in place, taking each one's successor after stepping it, so a new instance above the stepping one is stepped in that pass and one below it at the next update; the insert (0x1406554b0) compares the pointers unsigned, and a Lua `DlgRun` allocates its 0x108-byte instance from the engine's `HeapCreate` heap (0x14003fa00, 0x14004e740) and passes the run's step-now flag 0 (0x1404f60f6), which only a Parallel's elements (vtable slot 0x1407a9930) and 0x1409403f0's nested runs set ([Q-dialog-run-heap-order](../../quirks/Q-dialog-run-heap-order.md)). [EXE2 0x1406537b0, 0x1406554b0, 0x140651960, 0x140651e7b] [ORACLE2 ep202 Wonderland Hub, ep201 new game and Beacon Town Alley debug starts: a `DlgRun` wrapper and an `"all"` node-begin callback, `$MCSM_DATA/evidence/ep202x/oracle/dlghub2`, `dlgng2`, `alh`] [ORACLE2 ep201 Cave Wonders Tunnels debug start, the event logs `$MCSM_DATA/evidence/ep201b/oracle/tuA`, `tuB`]

## Callbacks into Lua [EXE]

### Node begin and end [EXE 0x7d2e90, 0x437c10]

- A node callback is a `DoString` of the text built at 0x7d2e90, for the function registered for the node's type, then for `"all"` unless the type is 22 or 23: [EXE 0x7d2e90]
  ```
  <fn>("<Dlg::mName, with .dlog>", "dlg_id: <u64 decimal node id>", <instance id>, <count>);
  ```
- There is no escaping.
- The count is the executions before this one at begin, and including it at end.
- Child callbacks (22 choices child, 23 conditional child) are begin-only, with instance 0 and count 0.
- There is one function per type; a later `DlgSetCallbackNode*` replaces the earlier.
- A nil name stores `""`, so the chunk fails to compile.
- Unknown type names (id 20) are ignored.

Type ids [EXE 0x437c10]:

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
- The node callbacks fire the type's function, then the `all` function unless the type is a child type (22 or 23), each as a `DoString` of the callback text. [EXE 0x7d3100, 0x7d31a0]

### Dialog begin, dialog end, choices available [EXE]

- These go through `Callbacks::Call` → `LUAFunction`, with the instance id as a Lua number.
- The global is resolved when it is registered (`lua_getglobal` + `luaL_ref`); a nil global is never called.
- The lists are append-only, called in insertion order.
- Dialog-begin fires only for run mode 1.
- Every callback starts a new ScriptThread that is resumed at once and continues in later ScriptManager updates if it yields. [EXE 0x512ab0]

## Idle slots [EXE 0xdd8cf0]

The IdleManager (0xdd8cf0) keys groups by name.
A slot's own settings default to "use defaults" and resolve through `IdleSlotDefaults` by `mIdleSlot`:

| `mIdleSlot` | Defaults |
|---|---|
| 1 | "Idle Defaults: Background Slot" |
| n ≥ 2 | "Idle Defaults: Idle Slot n−1" |

- **Engine defaults:** base priority −998; styles 4 (ease); times 0.25. [EXE]
  A slot with no entry has base 100.
- **Project.lua `SetIdleSlotPrefs`** sets every style to 2 (immediate) and the Background slot's base to −500. [LOCAL Project.lua]
  So the treehouse blocker plays at priority −500.
- `IdleSlotDefaults` (0x847d10) holds a slot's in, transition and out styles and times; its constructor (0x847b70) sets the engine defaults, and the base priority −998 is the constant at [0xc2d444]. [EXE 0x847d10, 0x847b70, 0xc2d444]
- The style names of `IdleSlotDefaults` are matched by string compares (0x709303–0x7094d4); style 1 means "use the slot defaults". [EXE 0x709303–0x7094d4]
- `Clear` (0x9e3ed0) ends the slot's current idle and every idle still fading in with the out style and time. [EXE 0x9e3ed0]
- A dialog instance's removal clears every slot of its idle group with the out defaults (0x55afcc). [EXE 0x55afcc]

### Set [EXE 0x9e43e0]

1. Style 1 resolves to the transition style if the slot is busy, else to the in style.
2. Time −1 resolves to the default time; a time of 0 forces immediate.
3. The chore plays at `counter++`, the counter starting at the base.

### Activate [EXE 0x9e3af0]

Activation happens immediately, or when a fade-in completes:
- Stop + Kill the old idles;
- set the new one's priority to the base;
- set the counter to base + 1.

A null idle runs `Clear` with the out style and time.

### Blockers under exchanges

- An idle node right before an exchange starts its chore in the same frame as the exchange, so the blocker's own resources play under the cutscene.
  [ORACLE ep105 cs_jungleTemple]
- In Ep105 `cs_jungleTemple`, `bg_jungleFortress_jungleTemple_blocker02` and `env_jungleFortressNight_cs_jungleTemple_8` start together; the blocker's Petra walk (`skM1_minecraftGMWalk_toStandA`, priority 15, contribution 1 → 0 at 5.4492) shows through while the cutscene's `skM1_petraStandA_toHandsUp` fades out (5.133–5.533), and when it ends her arms snap from its last pose to the HandsUp style idle in one frame, at the same chore time (5.433 → 5.450).
  [ORACLE ep105 cs_jungleTemple So much for treasure]

## Rules [EXE 0x845c40, 0x845cd0, 0x845e20]

`Rule::TestConditions` (0x845c40), `PerformActions` (0x845cd0) and `PerformElse` (0x845e20) are the same for Logic nodes, visibility rules, rule conditions and `RuleExecute`.

### Test [EXE 0x853210, 0x852c80]

- An inactive rule tests false.
- Without a Game Logic set, every test is false.
- Deep-empty conditions test true.
- **A group:** with items, only the items are tested, in file order; otherwise the nested groups. [EXE 0x853210]
  Operator 1 is AND (a false result returns false), 2 is OR (a true result returns true), and any other value gives the last result.
  A nested empty group is false.
- **An item:** its own keys in ascending unsigned CRC order, combined by the group's operator. [EXE 0x852c80]
  The agent `"Game Logic"` (case-sensitive) means the Game Logic set; any other name is `Agent::Find(Symbol(mName))` over all loaded scenes.
  A missing agent skips the key.
  A key missing from the agent (its own keys, then its parents depth first) fails the item at once.
- **Comparison codes:** 0 equal (Equivalence); 1 agent < item; 2 >; 3 ≤; 4 ≥.
  Negation gives ≠, and swaps 1↔4 and 2↔3.
  Other codes are false.
  Codes 1–4 exist only for int8–uint32, float and double; other types are false.
  The agent's type reads the item's value.
- An item's keys are taken in the `Set<Symbol>` comparator's order, unsigned 64-bit. [EXE 0x4304c0]

### Dialog-node items [EXE2 0x1405c2560, 0x1403234d0, 0x14064c020]

- In Minecraft2.exe an item whose name passes a GUID test is a dialog node's: 38 characters, `{` first, `}` last, `-` at 9, 14, 19 and 24 (0x1403234d0). [EXE2 0x1403234d0]
- Such an item needs no agent; its key `Execution Count` reads, as an int, the global dialog state's execution count of the node whose DlgObjID is Symbol(name), 0 when it has none (0x14064c020); any other key of it is missing, which fails the item. [EXE2 0x1405c2560, 0x14064c020]
- The editor names a node by its GUID: Symbol("{b7050f99-0e7f-454a-aa18-3383457670ca}") is the id of Ep201 caves' exchange after the first choice's "It has been awhile.", and Symbol of the GUIDs of the other cases of that choice's later Conditional (`Execution Count` ≥ 1) are the exchanges after "I am NOT rusty." and "I've missed you!". [LOCAL env_caveWondersTunnels.dlog]
  After that pick the exe takes that GUID's case, the second in file order (`cs_petraIntro_13`, "Look alive- …"), where no agent has that name (`AgentExists` of each GUID is false all through the tunnels). [ORACLE s2g1 cw6, cw22]
- The item's props are `module_logicGroup_logicItem_dlgNode.prop`'s (one key, `Execution Count`, int 0), made at start-up (0x1405c1240); GameApp.exe has neither string. [EXE2 0x1405c1240]

### Perform [EXE 0x852b70]

- With items, every item runs, ANDed, with no early exit; otherwise the nested groups.
- Per own key in ascending CRC order: a missing agent or key gives false, and no key is created.
- The value: action 0 is the item's value, 1 agent + item, 2 agent − item, in the item's type; ≥ 3 has no source.
- An equal value is not written.
  Otherwise it goes to the agent's own set (overriding a parent's key), through the same setter as a Lua write, so key callbacks fire.
- A perform item computes per own key the new value (0 set, 1 add, 2 subtract) in the item's type and writes it to the agent's own set unless equal. [EXE 0x852330]

### Flags [EXE]

- 0x20 is execute-once: a perform or else that returned true sets `"Inactive"` in the runtime set named `mRuntimePropName`.
  That set is shared, so every rule of that name goes inactive: it tests false, and perform and else return true with no effect.
- 0x40 binds no runtime set.
- 1, 2 and 4 are never read, so 3 versus 5 doesn't matter.

A Logic node, at status 1, counts, is done, then runs `test ? perform : else`, all in one step.

## Child starts and pausing [EXE]

- **`DlgRun` with a child** (a choice or case) starts the child's chain; the child's input conditions take input ids like a registration.
- **`DlgPause(id)`** skips the instance in the update and pauses its current Exchange's controller and its Time conditions (their elapsed time freezes); `DlgResume` undoes it.
- **`DlgStop(id[, fire])`** is deferred while the manager updates; the current node is retired, the finished callbacks fire unless `fire` is false, then the instance is removed.
  `DlgStopAll` and a scene RemoveAll don't fire them.
- **Leaf queries** (`DlgGetCurrentNode`, `DlgGetCurrentDialog`, `DlgGetCurPlaybackController`) follow nested runs to the innermost node through vfunc 7 (a Conditional's, Sequence's or jump-and-return Jump's run, not a Parallel's).
  The controller is returned only for an Exchange or Chore once played.
- **The leaf instance** is a different walk, through vfunc 12: a Conditional's or Sequence's nested instance, a Parallel's first element instance, never a Jump's (base 0x7be4f0). [EXE 0x7cdda0, 0x7be4f0]
  `DlgPause` and `DlgResume` pause or resume that instance's current node (0x7cdd60 → vfunc 10/11), so a nested Exchange (in a Conditional case, a Sequence element or a Parallel's first element) pauses too. [EXE 0x7cdd60]
  `DlgStopAfterNodeCompletes` sets that instance's flags (+0x70, +0x71). [EXE 0x7cace1, 0x7cae8b, 0x7cdf6b]
- CancelChoices has RTTI in the exe but no S1 meta class. [EXE] [LOCAL]
- A child start makes the parent's and the child's instances (a choice's input conditions take ids), executes the child in mode 1 (finders never see children), then runs its chain; an empty link starts nothing. [EXE 0x7ca740]
- `DlgIsObjVisible` makes the object's instance (a context id and its input ids are taken), then tests its visibility; an object not found is not visible. [EXE 0x710430]
- `DlgStop` is deferred while the manager updates; otherwise the current node is retired, the finished callbacks fire, and the instance is removed. [EXE 0x7cab40]
- `DlgPause` and `DlgResume` set the instance's paused flag, which the executor skips; the running node (an Exchange's controller, a Wait's Time conditions) and the registered choices' Time conditions pause with it. [EXE 0x7cac70, 0x7cae40]
- `DlgStopAfterNodeCompletes(id, b)` sets the instance's stop-after flag. [EXE 0x7cdf60]
- The current node a query sees is the leaf through nested runs (vfunc 7). [EXE 0x70a240]
- `DlgGetCurPlaybackController` answers the leaf Chore node's controller, else the leaf Exchange's, once played. [EXE 0x70b740]

## Condition sets

- A condition set is instanced as a `DlgConditionSetInstance`. [EXE 0x9c6710]
- Its test is true when every condition is satisfied (an empty set is); every condition is tested, none short-circuits. [EXE 0x9c6890]
- A Time condition counts real-time deltas times the active scene's time scale; duration class 2 never completes. [EXE 0x9c6a90]
- `DlgPause` of a condition set counts the time so far, then counts nothing until resumed. [EXE 0x9c62d0]
- An input condition's instance (`DlgConditionInstanceInput`) takes a fresh input id, unselected; its destructor removes the id from the input map. [EXE 0x9c6e20, 0x9c6f10]
