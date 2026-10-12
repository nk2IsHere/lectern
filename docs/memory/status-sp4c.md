---
name: status-sp4c
description: SP4c done — every S1 dlog converts losslessly to our flow format (mcsm.flow/1); packages/mcsm_flow runs flows with the exe's traced dialog semantics (step loop, commands, jumps, conditionals, choices, rules, visibility, callbacks); the runtime's idle slots are the traced IdleManager; the treehouse dialog walks to logic_freeWalk under a fake host
type: project
---

As of 2026-10-12 (branch `sp4`; plan `docs/superpowers/plans/2026-10-12-sp4c-flow-executor.md`). The research is `research/2026-10-12/sp4c/REPORT-executor.md` and `REPORT-rules.md`. The facts are in `docs/formats/dialog-runtime.md` and `docs/formats/flow.md`.

- **Flow format** (`packages/mcsm_flow/lib/src/model`): one JSON file per dlog with all 16 node kinds S1 serializes.
  - `dlogToFlow` / `flowToDlogMirror` / `validateFlow` / `flowNotes` are in `mcsm_convert`.
  - All 121 S1 dlogs round-trip to their typed mirror (names aside), and the node census equals `narrative.md`'s. This is the `gamedata` test in `tools/mcsm`.
  - There are 70 source-data quirks: 65 stale child `mParent` links and 5 by-name Jumps to deleted names. They are notes, not errors.
- **Slice:** `mcsm slice` writes `flows/<dlog>.flow.json` with names from four sources: the records, the mount's Lua string constants, the performance-chore file names and the script literals. 23 of 47 treehouse starts are named, including every route start.
- **Executor** (`DlgManager` over a `FlowHost`):
  - **Frame:** a choice pass, then the step loop (≤ 25, then the exe's infinite-loop warning), then deferred stops.
  - **Commands:** jump 500, return 500, stop-after 1000, with per-executor flags.
  - **Jumps:** classes 1–3; behaviours jump, return, jump-and-return (nested organizer).
  - **Conditionals:** the first visible case.
  - **Choices:** process-global input ids, a throw-away visibility pass, pre → choice → post.
  - **Visibility:** rule, diesOff, script; any "false"/"nil" hides; evaluated at the look-ahead, at status 1 and in every prologue.
  - **Rules:** AND/OR with early exit, ascending-CRC keys, typed compare and arith, execute-once.
  - **Callbacks:** `fn("<dlg>.dlog", "dlg_id: N", inst, count);`.
  - **State:** global counts and died flags, context ids from 1.
- **Runtime:** `IdleSlots` became `IdleManager` (groups `DlgContext<id>`; IdleSlotDefaults with Project.lua's prefs, so the Background slot is at −500; counter priority; Activate; fades). The D1 blocker now plays at −500, not −499.
- **Tests:**
  - `mcsm_flow` 82: model, rules, executor, nodes, visibility, jumps, choices, plus the `slicedata` treehouse walk. Run A defaults reach logic_freeWalk. Run B's Reuben picks drive the dragon Conditional (`_17`/`_18`/fallthrough). The chests reveal the trapdoor through jump-and-return. All 47 starts run to their end with no warnings.
  - `mcsm_convert` 102; `tools/mcsm` 54 (with gamedata); `mcsm_runtime` 33 (with slicedata).

**Why:** SP4 runs the scene from the game's own data. Dialogs run on our executor, and Lua (4d) sits on top through the `Dlg*` bindings.

**How to apply (4d):**
- The real `FlowHost`:
  - `doString` / `callFunction` / `startScript` / `visibilityResults` on `mcsm_lua` ScriptThreads;
  - `playExchange` → `mcsm_runtime` chores (finished = the end-callback frame);
  - `setIdle` → `IdleManager`;
  - `properties` → the 4d property store (null agent = Game Logic).
- The `Dlg*` bindings call `DlgManager`. `DlgIsObjVisible`, "First Line" and the evaluators must take `newContextId()`.
- `DlgManager.update()` goes at its traced place in the frame (after ScriptManager and `ChoreInst::UpdateAll`).
- **Rulings** (in the ledger): ease fades are linear; idles loop; type mismatches in rules; stop-after semantics; a child as a `DlgRun` start; and the unsupported kinds (Sequence, Parallel, Chore, Exit), which warn and terminate the top-level instance.
- **4d must add the evaluation run modes 2/3 and child starts**, after research. `DlgEvaluateToNode` (GameDialog's per-choice `"exit"` check by `"Choice Object ID"`; `Dialog_GetText`'s `"text"`) needs a mode passed through `NodeInstance.step`, `advance` and the callbacks. Also `DlgPause`'s timer freeze, and `DlgIsObjVisible` taking a context id.

Related: [[status-sp4a]], [[status-sp4b]], [[decision-sp4]].
