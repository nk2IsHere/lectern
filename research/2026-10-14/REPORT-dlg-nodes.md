# Dialog Sequence, Exit and Chore nodes (2026-10-14)

## Summary
I traced DlgNodeSequence, DlgNodeExit and DlgNodeChore in GameApp.exe and implemented all three in `packages/mcsm_flow`. The converter needed no changes: the flow JSON already carries every field the runtime uses.

The patch is `/Volumes/external/mcsm-data/research/2026-10-14/dlgnodes/dlgnodes.patch`. It covers 15 files, +1143/−29, with no mode-bit noise. `git apply --check` passes on HEAD, and the worktree has been removed.

**Tests:**
- `mcsm_flow`: 131 pass, slicedata included (24 of them new).
- `mcsm_game`: 295 pass, all of them, in 3m43s.
- `dart analyze` is clean in both packages.

**Correction (2026-10-14, later):** eOne plays **once**. The ctor decrements the enum value (`dec eax` at 0x9712e2, between the range check and the store to +0x60), which this report missed. The second-wave zombies in the Wilderness exposed it. The original headline is kept below for the record.

**Headline finding (superseded):** an element set to repeat "eOne" plays on **two** visits. The serialized value of eOne is 2, and the runtime uses that value directly as the play count. S1 uses eOne for 436 of its 453 elements and eTwo for 13. I implemented what the exe does. This should be checked against footage: at the TownFair chicken machine, the first line should play on the first two uses.

## Instance vtables (RTTI)
- `DlgNodeInstanceSequence` 0xc62234. Its update 0x9716e0 has the same shape as the Conditional's: visibility prologue, node-finder check 0x7bdb60, then the organizer 0x9f1700.
- `DlgNodeInstanceExit` 0xc61efc, update 0x96e840.
- `DlgNodeInstanceChore` 0xc61cfc, update 0x969730. It reuses the ChorePlayer slots: tick 0x7d3fc0, Stop 0x7d4010, pause/resume 0x7d3f90/0x7d3fa0.

## (1) Sequence semantics [EXE]

**Fields.**
- Node: `mPlaybackMode` +0xe0 (eSequential 1, eShuffle 2); `mLifetimeMode` +0xe4 (eLooping 1, eSingleSequence 2, eSingleSequenceRepeatFinal 3); `mElements` +0xe8; `mElemUseCriteria` +0x118. Member descriptors are at 0x5e2370–0x5e24fb.
- Element: `mRepeat` +0xb0 (eIndefinitely 1, eOne 2 … eSix 7, eMaxPlusOne 8); `mPlayPosition` +0xb4 (eUnspecified 1, eFirst 2, eLast 3). Descriptors are at 0x5def6b–0x5df158.

**One visit.** The organizer 0x9f1700 does this:
1. It counts the execution in modes 1 and 3.
2. It calls `GetTarget` 0x973900, which returns at most one element.
3. It runs that element's chain as a nested instance (runNow, flags 0, like a Conditional's).

The Sequence is done when the nested run ends. With no target it is done at once and the chain continues along `mNext`. Elements fire no child callback.

**Persistent state.** It lives in the context's runtime PropertySet (`all_dlg_state` for a top-level run), under `crc64(nodeId, key)` (0x7c58f0; keys registered at 0x9719f0, literals at 0xc62288..). Save is 0x973a90 and load is 0x973d40.

| Key | Offset | Meaning |
|---|---|---|
| "complete cycles" | +0x8c | cycles completed |
| "cur elem index" | +0x88 | current element index |
| "finished" | +0x90 | a single sequence has run out |
| "final shuffle" | +0x98 | id of the last element drawn in the previous shuffle |
| "elem data" | — | per element `{id, remaining}`, in play order |
| "elem uses in cycle" | +0x94 | plays so far in this cycle |

So the state is global by node id, and `DlgClearRuntimeState` resets it.

**Init** (vfunc 4 = 0x9738b0, called from `CreateInstance` at 0x636ab5): it runs for *every* instance creation, including look-aheads and probes.
- With no saved state, it rebuilds and saves.
- Otherwise it loads, and rebuilds if the saved state is stale (0x971e10) or no longer matches the node's elements (0x971ee0).
- It then runs a mode-2 `GetTarget` (which never plays) and saves (0x973520).

**Rebuild** (0x9723e0):
- `remaining` comes from the ElemInstance ctor 0x9711c0: eIndefinitely gives −1; eOne..eSix give **the enum value − 1** (`dec eax` at 0x9712e2, so eOne = 1 play; corrected).
- Order is eFirst elements, then the unspecified ones, then eLast ones. Unspecified elements keep child order when Sequential. When Shuffled they are drawn with `random() % n` from the global xorshift128 at 0xda3f94 (step 0x640aa0; default state in .data; no seeding call found). A draw that would put the previous "final shuffle" element first is redrawn. Any other playback value drops the unspecified elements.
- In a RepeatFinal sequence the last element gets −1 (plays forever). The index resets to 0.

**`GetTarget(mode)`:**
- If finished, there is no target.
- If the current element isn't playable, it picks the next one (0x9735a0) and saves. Playable (0x971520) means the element is visible (evaluated every time) and `remaining > 0` or −1.
- In modes 1 and 3 it **consumes** the element (0x971cc0): `remaining−1` unless −1, `NoteExecuted(element)` when remaining reaches 0, uses+1. It then picks the next element if the current one is no longer playable, and saves.

**Picking the next element:**
- If there is no current element, it rebuilds.
- Otherwise it moves the index forward and scans for a playable element.
- At the end of the list, complete cycles goes up (if anything played). A single sequence then sets finished; the other lifetimes rebuild and rescan, at most twice per call.

**Resulting patterns:**
- Sequential RepeatFinal: e0, e0, e1, e1, …, last, last, last …
- Single: the same, then nothing.
- Looping: the cycle restarts.
- Evaluations: mode 2 never consumes but can rebuild (and draw); mode 3 consumes.

## (2) Exit [EXE 0x96e840]
- Exit has no visibility prologue.
- **Mode 1:** it counts, posts a **type-3 command** (stop-after, priority 1000 [0xc626c8], via 0x7d03c0) and stays at status 2.
- ProcessCommands 0x7cf200 handles types 3 and 2 through 0x7cdd80, which **releases the current node with no Stop and no end callback**. The next Update finds no node, so the instance finishes in the same step loop. The usual teardown follows: finished callbacks, then removal (dialog-end callbacks, retire scripts). The pending deque is never popped.
- Nested executors have flags 0 or 1|4, so they can't take a type 3. An Exit inside a case, element or jump-and-return chain therefore ends the whole top-level instance.
- **Mode 2:** status 2, which halts the evaluation walk without counting. **Mode 3:** counts and walks past.
- There is no "mode 0": your "mode 1" is the run mode.

This also corrected the existing Dart stop-after handling, which set a flag but kept the current node (an Exit would have hung). It now releases the current node.

## (3) Chore [EXE 0x969730]
- **Fields:** `mChore` +0xe0, `mPriority` +0xe4 (an int), `mLooping` +0xe8.
- **Mode 2:** done, uncounted. **Mode 3:** counted, done.
- **Mode 1, status 1:** in order —
  1. count, and set status 3 first, so a chore that doesn't load is simply done;
  2. set `DlgManager+0x40` to the instance id;
  3. create a new controller bound to the scene's time scale;
  4. call `Chore::Play(prio = mPriority)` (third argument 0, where an Exchange passes 0xdd824c);
  5. set `+0x40` back to −1;
  6. set controller flag 0x40 to `mLooping`;
  7. fade in over 0.25 s (0x6eb480) if the chore has `mFlags & 2`, else play at once;
  8. register the controller as current (0x7d4220), status 2.
- **Completion:** done when the controller's finished flag 0x1000 is set, as with an Exchange. A looping chore therefore holds the chain until it is retired, and retiring does Stop + Kill.
- **`DlgGetCurPlaybackController`** casts the leaf to a Chore instance first (0x70b824), then to an Exchange (0x70b883).

## Census

**Ep101 flows:**

| Kind | Where | Modes / details |
|---|---|---|
| Sequence (19) | Template 1, templeHubInterior 1 (`use_pedestal`), townFair 5, townFairDestroyed 1, townFairHall 1 (`struggle_saveGabriel`), wilderness 7, wildernessTile 2, ui_episode 1 | (playback/lifetime) 1/3 ×13, 1/2 ×4, 2/1 ×2; all 52 elements eOne/unspecified |
| Exit (5) | Template 1; wilderness 2 (`combat_secondWaveTo{Left,Right}SideAlt`); wildernessTile 2 (`cs_veer{Left,Right}`) | each ends its chain |
| Chore (6) | Template 1; townFair 5 | townFair: `bg_townFair_choreplay_freeWalk01–05`, priority 100, not looping, chore `mFlags` 4 (no fade); they are the 5 elements of townFair Sequence 567cc28ea9ddfc8b (RepeatFinal) |
| Parallel (1) | Template only | still unsupported |

Notable Sequences:
- **townFair:** chicken machine, booth slime, booth DJ (inside a pre-choice), `bg_gabrielAppears` (single).
- **wilderness:** `amb_callReuben` (two Shuffle/Looping sequences plus a single one in a Conditional case), `bg_zombieMoans`, `cs_zombieDeathBlow2`, `bg_backgroundZombies`.

**All of S1:** element repeat is eOne 436, eTwo 13, eThree–eSix 1 each, never eIndefinitely; every position is unspecified. Sequence modes are 1/3 ×137, 1/2 ×27, 1/1 ×11, 2/1 ×5, 2/3 ×1. Chore looping is false ×20, true ×7.

## Implementation
**`mcsm_flow`:**
- `node_instances.dart`:
  - `_Sequence`: Init/load/save, validation, rebuild, playable, pick-next, consume and `GetTarget`, faithful to the call order so visibility scripts run the same number of times; nested run via `Organizer(flags 0)`.
  - `ChoreInstance`.
  - `_Exit` in mode 1.
  - Parallel stays `_Unsupported`.
- `instance.dart`: stop-after releases the current node.
- `state.dart`: `SequenceState` in `DlgState`, cleared by `clear()`.
- `random.dart`: `XorShift128`, default state.
- `manager.dart`: `DlgManager(random:)` takes an injectable uint32 generator; `currentPlaybackController` includes Chore.
- `host.dart`: new `FlowHost.playChore(ChoreNode, int priority)`.

**`mcsm_game`:** `SessionFlowHost.playChore` sets `looping` from the node and calls `fadeIn(0.25)` when the chore has `mFlags & 2`.

**Docs:** `docs/formats/dialog-runtime.md` gains Sequence, Exit and Chore sections, and its command table and not-reproduced list are updated. `docs/formats/flow.md` now lists the element enums.

## Tests
- **`test/dlgnodes_test.dart` (20, synthetic):**
  - Sequence: each lifetime mode; eIndefinitely and eTwo; play positions; diesOff elements; invisible elements; a Shuffle with injected draws including the redraw; state shared across managers, cleared, and rebuilt when elements change; evaluations in modes 2 and 3; the nested leaf and controller; a Jump out of an element.
  - Exit: same-frame end with no end callback; inside a Conditional case and inside an element; evaluations.
  - Chore: priority and completion; looping until stopped (killed); evaluations.
- **`test/ep101_dlgnodes_data_test.dart` (slicedata, 6):**
  - Exact census.
  - townFair freeWalk 01,01,02,02,…,05,05,05,05.
  - `bg_zombieMoans` 1,1,2,2 then none.
  - `amb_callReuben` Shuffle: pairs, a full permutation per cycle, no repeat at cycle boundaries.
  - The four Exit chains end, with the Exit counted once and no end callback.
  - All 1,277 Ep101 starts run without an "unsupported" warning.
- **`nodes_test`:** the existing unsupported-node tests now use Parallel.

## Open items
- **eOne = 2 plays:** strongly read in the exe; footage should confirm it (chicken machine, crowd chores).
- **Shuffle RNG:** 0xda3f94 is shared with other engine systems, so exact draws only match if the host passes one shared generator into `DlgManager(random:)`. The game currently uses the executor's own default.
- Not reproduced, all inert in S1:
  - the snapshot array +0xb0 (written, never read);
  - the global counters reset at a Sequence's first rebuild (`[0xdeb7d4]+0x107c/0x1080`);
  - the Chore node's handle lock (vfunc 19, 0x7be2c0);
  - `Chore::Play` argument 3 (0 vs 0xdd824c);
  - `remaining` for repeat values outside 1..7 (I used 0, [INFERRED]);
  - the flags of the Sequence's nested executor (0, [INFERRED]: the ctor 0x972100 doesn't write +0x84).
- **Existing Exchange:** it doesn't reset `lastExchangeInstance` to −1 after play, which the exe does at 0x96e33e. Left unchanged.
- **Parallel nodes:** still not traced (Template only in Ep101).
