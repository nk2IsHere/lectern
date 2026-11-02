# Dialog choices and evaluation runs (GameApp.exe's `DlgManager`)

How S1's exe registers and selects dialog choices, runs throw-away evaluation instances, answers child-node and display-prop queries, and numbers instances and choices.
The executor these build on is in [dialog-runtime](dialog-runtime.md).

## Choices [EXE]

### Selecting and the choice pass [EXE 0x70a790, 0x7c1490]

- `DlgSelectChoice(inst, id)` only sets that choice's input in the global input map at 0xdd8e6c, and only if the id is a key there. [EXE 0x70a790]
- The choice pass runs, for each registered Choices node in registration order, each choice's condition set (AND; an empty set is true). [EXE 0x7c1490]
- The first satisfied choice fires the type-22 callback with instance 0 and count 0, is `NoteExecuted`, and posts a jump to its chain.
- A visible pre-choice child with a link becomes the target, with the choice chain pending.
  A visible post-choice child with a link is pending after it.
  The order is pre → choice → post.
- That Choices node's registrations are then removed.

### Registration [EXE 0x7c0990]

- A Choices node's update removes its earlier registrations, registers its visible choices with their condition sets in child order, and fires choices-available if one has an input condition. [EXE 0x7c11d0, 0x7c0990]
- Registration builds one entry (0xd8 bytes) per visible choice and runs two mode-2 evaluations on the Choices instance's own context (+0x5c).
- Entry fields: +0x70 the Choices node id, +0x78 the child id ("Choice Object ID"). [EXE 0x7c0fc7–0x7c0fdb]
- A Choices node at status 1 makes a throw-away instance per child for the visibility pass, keeping the visible children. [EXE 0x7beb80]

#### Evaluation A [EXE 0x7cc950, 0x7cb940, 0x7c0e05]

- Evaluation A (criteria Flags 1, as `DlgChoicesGetDisplayProps`) goes from the link target to the first node whose class-flag word has bit 0. [EXE 0x7cc950, 0x7cb940]
- With no match the choice is not registered. [EXE 0x7c0e05]
- Class-flag words (vtable slot 3): Exchange 0x51, Choices 0x61, Logic/Chore/Exit/Idle/Script/Wait 0x01, Conditional 0x62, Jump 0x02, Start 0x42, Text 0x54, Notes 0x48. [EXE]
  So a Conditional link target is passed over, and its case chain is searched.
- Every S1 choice's link reaches a bit-0 node statically, but a Conditional whose diesOff cases have all died reaches none. [LOCAL]
  So Ep108 env_snowyVillage's Clutch talk (choice `94fe2aa6ccd806c2`, its two topic texts on the cases) drops out of the round once both topics are used. [EXE 0x7c0e05] [LOCAL]
- Start, Jump and Text have bit 0 of the class-flag word clear. [EXE 0x6339c0, 0x635810, 0x53b160]

#### Evaluation B [EXE 0x70c467, 0x6421d0, 0x642310]

- Evaluation B (DlgVisitorPropCollector, criteria class Jump) runs from the child and collects the presentation keys into the entry (+0x80).
- `DlgGetChoices`' "Choice Display Text" and "Choice Icon" come from that set, so a choice whose text sits on a Conditional case gets the case's text. [EXE 0x70c467]
- The collector has a node visit (the node's props at +0x1c) and a child visit (the child's props at +0x2c), so the cases and Sequence elements the evaluation enters give their keys too. [EXE 0x6421d0, 0x642310]
- Ep106 env_creepyMansionInterior_dinner's CassieSparklezChoices choice `b724e83763af556d` has no text of its own and links to the Sequence `td_inv_seq`, whose first element carries "Cassie, you got upset before."; the exe shows that text (DlgGetChoices and DlgChoicesGetDisplayProps both answer it), not Jesse's first line.
  [ORACLE ep106 Mansion Dinner Freewalk]
- S1's choices with their text on Sequence elements are the dinner's CassieSparklezChoices and ShadowDanChoices (`073c70715b0cf392`), and env_ellieCourtyard `f6d2ddc2ce849066`, a single sequence with one text per element, so the option's text changes after the first play. [LOCAL]
- No S1 shuffled Sequence holds presentation keys. [LOCAL]
- S1's choices with their text on Conditional cases include env_wildernessMine `b1dbcd3130cfacc1` and the Ep108 Clutch talk above (see [dialog](engine-api/dialog.md) "Dialog bindings"). [LOCAL]

### The jump [EXE]

- The choice jump retires the running node in the same frame: the idle Exchange gets Stop + Kill, with no end callback.
- GameDialog.lua calls `DlgSelectChoice` only once the running dialog's current line has ended (see [dialog](engine-api/dialog.md) "Subtitles"), so in play the Exchange is retired after its line. [LOCAL GameDialog.lua]
- The shared queue decides who runs it.
  While a jump-and-return Jump's nested run is current, its organizer (flags 1|4) pops the choice jump first.
  The nested current node is retired, the chosen and post chains run inside the nested instance, and the parent then continues after the Jump.
  A Conditional's organizer (flags 0) can't run jumps, so the top level does, retiring the Conditional and its nested run.

## Evaluation runs (modes 2 and 3) [EXE 0x70edf0, 0x7cb940]

`DlgEvaluateToNode(dlg, start, typeName, update)` and `DlgGetChoices`' "First Line" run a throw-away instance.
- The start is a node or a child (by name, `"dlg_id: N"` or Symbol); not found gives nil, with no id consumed.
  Otherwise the context takes a fresh instance id, mode 2 (3 with `update`).
- The type name maps case-insensitively to a class id (Choices 1, Conditional 2, Chore 3, Exchange 4, Exit 5, Idle 6, Jump 7, Logic 8, Script 9, Sequence 10, Start 11, Text 12, Wait 13, Notes 14, …; unknown → 20; "all" 21 matches any node).
  Children are never matched.
- The runner loops `Update` at most 3 times, following jumps, so at most 2 jump targets.
- A node finder visits each visible node in its update prologue; the first match is recorded, its node stopped (status 4) and a type-4 command posted, ending the walk.
  Invisible nodes are never found.
- **Per kind:** nothing runs in mode 2 — no chores, idles, scripts, rules, condition tests, choice registration or choices-available; mode 3 adds the execution counts.
  Exit halts mode 2 (status 2) and continues in mode 3.
  Jumps count in every mode.
  A Conditional picks its case (case scripts run) and runs the case chain nested; in mode 3 its type-23 begin callback fires and the case is `NoteExecuted`.
- Modes 2 and 3 fire no node or dialog callbacks, no `NoteExecuted` in `advance`, no idle-group clear and no retire scripts; visibility evaluates exactly as in mode 1.
- The result is the found node's table (`Dlog`, `Type` as a Symbol, …) or nil.
- On the treehouse every "exit" check returns nil, and a 4-choice round consumes 8 instance ids and 8 input ids after registration.
- How CancelChoices behaves in evaluation runs is untraced. [INF]
- The evaluation runner makes one context (one instance id) in mode 2, or 3 with update, and runs up to three update rounds; a start that isn't found takes no id. [EXE 0x7cb010]
- `DlgCollectNodesOfType` runs the same throw-away evaluation without stop-on-first, so it returns every visible object of the type it passes, in visit order. [EXE 0x70fa90, 0x7cbc60]
- `DlgGetChoices`' "First Line" is a mode-2 evaluation from the choice to the first visible Exchange, whose first line it answers. [EXE 0x7bf3f0]

## Child nodes and choice display props [EXE 0x70df80, 0x7119a0]

### `DlgNodeGetChildNodes(dlg, node [, visibleOnly])` [EXE 0x70df80]

- It returns a node's children (choices, pre-choice, post-choice; cases; elements) as node tables.
- Keys are `PreChoice` and `PostChoice`, else 1..n over the children included.
- `visibleOnly` is read only with exactly 3 arguments.
- Each child's visibility comes from its own instance: one context id, plus a choice's input ids.
- It returns nil for a child start, no node, or nothing included.

### `DlgChoicesGetDisplayProps(dlg, choicesNode)` [EXE 0x7119a0]

- Pre and post children are skipped.
- For each linked, visible choice, Evaluation A (mode 2, stop on first) runs from the link target to the first node whose class-flag word has bit 0.
  A choice with no match is left out.
- Evaluation B runs from the child start up to a Jump with `mChoiceTransparency` 0.
  It collects the presentation keys ("Choice Display Text", "Choice Icon") from the choice's own user props and from every visited node's and entered child's (a Conditional's case, a Sequence's element: the collector's child visit 0x642310); later ones win. [EXE 0x642310]
- CassieSparklezChoices' second entry is its Sequence element's "Cassie, you got upset before.".
  [ORACLE ep106 env_creepyMansionInterior_dinner]
- The result is keyed `"dlg_id: <child>"` with typed values, or nil when empty.
- Ids: per linked child, 1 plus the input ids; +1 if visible (A); +1 if A matched (B), plus the input ids again.
- ReticleVerb.lua builds the reticle's verbs from these (the Wilderness `use_*` Choices with "Choices - Reticle"). [LOCAL ReticleVerb.lua]
  Without them the reticle falls back to the agent's "Look At", whose missing Node ID makes `Reticle_OnChoicesAvailable` stop the dialog.

## Ids and state [EXE]
- `NoteExecuted` of a diesOff visibility owner marks it died in the dialog state. [EXE 0x9e2c60]
- `DlgClearRuntimeState` clears the execution counts, the died flags and the Sequence states. [EXE 0x709cc0]

### Instance ids

- Instance ids come from `DlgManager+0x28`, from 1, wrapping at INT_MAX.
- Every `DlgContext` built without a generator takes one: `DlgRun`, `DlgIsObjVisible` (so `Dialog_Run`'s run gets k+1), the evaluators (`DlgEvaluateToNode`, …) and `DlgGetChoices`' "First Line".
- Nested runs share their parent's id.
- `DlgRun` returns −1 when the node isn't found.

### `DlgRun(dlg, node)` names

- `"dlg_id: N"` names an id.
- A 38-character `{…}` GUID is neither an id nor a name.
- Anything else is `Symbol(name)`.
- It resolves a node by name (the first in file order of the name map, which holds every node), else a child; or by id, else a child.
- Any node type can start a run.

### Choice ids [EXE 0xdd8e60, 0xdd8e6c]

- Choice ids come from a process-global generator at 0xdd8e60, from 1.
- Every input condition takes one when its condition set is instantiated, and the input map at 0xdd8e6c gets `id → false`; the destructor removes it.
- A Choices update instantiates every child twice: a throw-away for the visibility pass, then a registration.
  So the cs_treeHouse round-1 ids are n+4…n+7.
- `DlgSelectChoice` sets `true` only for an id the instance has registered.

### `DlgGetChoices`

- It returns the registered choices with an input, in child order: `"Choice ID"` (number), `"Choice Object ID"` (`"dlg_id: N"`), `"First Line"`, `"Dlog"`, and the choice's own `Choice Display Text` and `Choice Icon`.
- Timed: choices with a Time condition, plus `"Total"` and `"Remaining"`.

### `all_dlg_state.prop` [EXE 0x55a720, 0x55d910, 0x55bd20]

- `"id_execution_count_map"` is a Map<DlgObjID, int>, keyed by node id only, so global across dialogs.
- Died flags sit under `Symbol(crc64_continue(ownerId, "vis died off"))`.
- Both persist for the process; only `DlgClearRuntimeState` clears them.
- It is a runtime set like the agents' (0x55a720 → 0x55d910 creates it in the runtime location with PropertySet +0x4 bit 4), so SaveGame's per-set job saves it with the game and LoadGame restores it; ResetGame clears it first. [EXE 0x55a720, 0x55d910, 0x55bd20]
- Sequence states, counts and died flags therefore come back with a checkpoint.
  Ep104's maze vines (`use_vinesEntrance`, a repeat-final sequence: look at, then climb) climb on the first use after a Continue from the checkpoint the look-at reached.

## Node finders

- An evaluation's node finder (`DlgVisitorNodeFinderCrit`) records a visited object whose class id is in its set (21 matches any). [EXE 0x641330]
- With stop-on-first (+0x44, the factory default) it records the first match and posts a type-4 command; `DlgCollectNodesOfType` clears the flag, so every match is only recorded, in visit order. [EXE 0x641330, 0x7cbe19]
- Its child-visit slot is the base no-op, so children are never matched. [EXE 0x978010]
- A match stops these kinds before they update: Choices, Conditional, Chore, Exchange, Idle, Jump, Logic, Script, Sequence, Parallel, Wait. [EXE 0x7bdb60]
- `advance` returns without walking on when a finder's match (type 4) is at the queue head. [EXE 0x7d0420]
