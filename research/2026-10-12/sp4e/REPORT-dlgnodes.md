# SP4e research: DlgCollectNodesOfType, DlgNodeGetChildNodes, DlgChoicesGetDisplayProps (S1 GameApp.exe)

**Tags.** `[EXE 0x…]` means read in code in `full_text.asm`. `[LOCAL …]` means our data or the pseudo-Lua. `[INFERRED]` means deduced.

Raw dumps (off-repo): `/Volumes/external/mcsm-data/research/2026-10-12/sp4e/G/` (`collect.txt`, `7cbc60.txt`, `7cb010.txt`, `7ceb50.txt`, `7ce490.txt`, `641330.txt`, `children.txt`, `displayprops.txt`, `7cc950.txt`, `propcollector.txt`, `70bf90.txt`, `ToolDialog.disasm.txt`).

**Registration** [EXE 0xc128c0 / 0xc12820 / 0xc12ac0]:
- `DlgCollectNodesOfType` = **0x70fa90**
- `DlgNodeGetChildNodes` = **0x70df80**
- `DlgChoicesGetDisplayProps` = **0x7119a0**

The node-table builder is 0x70bf90, the same one `DlgEvaluateToNode` uses.

## Headlines

1. **`DlgCollectNodesOfType` is `DlgEvaluateToNode` with "stop on first" turned off.**
   - Same runner (0x7cb010), same `DlgVisitorNodeFinderCrit` factory (0xdd6704), same criteria.
   - Only change: visitor byte +0x44 cleared [EXE 0x7cbe19] (factory default 1 [EXE 0x64165a]). A match only records `{id, dlg}`: no `inst+0x58 = 1`, no type-4 command [EXE 0x641535].
   - The pre-update check 0x7bdb60 stops a node only when +0x58 is set [EXE 0x7bdb63], so matched nodes are not stopped; the walk carries on as a normal mode-2/3 evaluation and collects every visible match it passes.
2. **A Choices node in mode 2 finishes at once and the walk continues along its own `next`** [EXE 0x7c1290 → 0x7c146e: status 3]. The walk never enters choice children; the finder's child-visit slot (vtable 0xc477cc[20] = 0x978010) is the base no-op, so children are never matched.
3. **`DlgChoicesGetDisplayProps` is not a lookup.** Per linked, visible choice child it runs two throw-away mode-2 evaluations (Q3). It reads `DlgNodeJump::mChoiceTransparency` (+0x10c) through the criteria test [EXE 0x846f18] — correcting REPORT-executor / `dialog-runtime.md` ("never read at run time"); harmless in S1 (always 0).
4. **Treehouse:** no `use_*` start chain reaches a Choices node, so every `DlgCollectNodesOfType(..., "choices", false)` returns **nil** (one instance id each). None of the 8 treehouse Choices nodes has user props. ReticleVerb always takes `GetVerbFromAgent()`.

## Q1. `DlgCollectNodesOfType(dlg, startNameOrID, nodeType, update)` [EXE 0x70fa90]

**Arguments**
- arg1 → `LuaToHandle<Dlg>` (0x716d50); arg2 → 0x517d50 (`"dlg_id: N"` → id, other string → Symbol), then resolver 0x70a3f0 → node, else child (as DlgEvaluateToNode).
- arg4 → `lua_toboolean(4)` regardless of gettop [0x70fb36].
- arg3 → `lua_tolstring(3)`, NULL → `""` [0x70fb45–0x70fbbc]; type map 0x437c10 (case-insensitive, unknown → 20; "choices" → 1, "all" → 21).
- `settop(0)` [0x70fc62].

**Early exits (no context, no id)** [0x70fc6d–0x70fcbf]: dlg unresolved; neither node nor child found; type id 20 → `nil`.

**Context:** `DlgContext(dlg, mode = 2 + update)` [0x70fd17 → 0x7d0bc0], **one instance id**. Criteria (0x8470e0 defaults, then): TestType 1, FlagsThresh 1, CriteriaThresh 1, DefaultResult 2, Flags 0, ClassFlags = {typeId} [0x70fd53–0x70fd77]. `Test` (0x846d70) matches when the class id (`node.vfunc[4]`) is in the set, or 21 is.

**Start:** node: `0x7cbc60(out, ctx, emptyHandle, crit, nodeId, nullId, update)`; child: same with `(parentId from 0x543180, childId)` [0x70fe1b–0x70ff0a].

**Runner 0x7cbc60:** inner context copy (0x7d0fd0), mode 2 + update [0x7cbdee]; adds NodeFinderCrit (0xdd6704), copies criteria (0x7cd880), `stopOnFirst = 0` [0x7cbe19]; runs 0x7cb010 (≤ 3 rounds of Update then ProcessCommands(1|2) [0x7cb1c0–0x7cb1df]); appends every visitor record (id + Handle<Dlg>) in visit order [0x7cbe62–0x7cbffa].

**Traversal** (REPORT-api-dialog §B5–6 minus the stop-on-match):
- Update (0x7ceb50): invisible node at status 1 → advance; else the node's update: 2 → return; 3 → advance along `next` (+0xa8, 0x7ce490); 4 → drop.
- Visits happen in each kind's update prologue, only for visible nodes (Choices: 0x7c1259–0x7c1262).
- Mode 2: Start, Text, Exchange, Logic (no rule), Script, Wait, Idle, Choices finish at once and continue along `next`; Exit halts; Jump behaviour 1 posts a type-1 command (≤ 2 jumps in 3 rounds); behaviour 2 runs the target chain nested; behaviour 3 ends; Conditional runs its visible case nested; vis scripts run; Jump beh-1/3 counts increment even in mode 2.
- Mode 3: counts increment, the walk passes Exit, Conditional fires its begin callback and NoteExecuted(case).
- No dedupe: a node visited twice is recorded twice [INFERRED: 0x641330 appends unconditionally].

**Return:** no matches → `nil` [0x70ffda]; else `{[1..n] = nodeTable(id, dlg)}` in visit order [0x70ff4a–0x70ffd6].

**Ids:** 1 instance id when the start resolves and the type is known; a child start also takes the Choice child's input ids (0x7ca740 → 0x7be6c0 → 0x9c6710); plus whatever nodes on the walk take.

## Q2. `DlgNodeGetChildNodes(dlg, nodeNameOrID [, visibleOnly])` [EXE 0x70df80]

- `visibleOnly = (gettop == 3) ? toboolean(3) : false` [0x70dfda–0x70dfeb].
- Nil (no id): dlg unresolved, start is a child, no node [0x70e038–0x70e094 → 0x70e4a8].
- Children: every child set of the node (0x639740; node +0xbc/+0xc0): Choices → choices, pre-, post-choice; Conditional → cases; Sequence/Parallel → elements; index order within a set (0x53d800).
- Visibility filter (only with visibleOnly), per child [0x70e113–0x70e2ea]: `DlgContext(dlg, 1)` (one instance id per child); the child instance through `DlgChild.vfunc[6]` (DlgChoice: 0x53b870 → 0x7be6c0 → 0x9c6710, an input id per input condition; pre-choice 0x53bac0 none); `inst+0x3c.vfunc[1](child+0x3c)` (IsVisible as DlgIsObjVisible's child path). Links are not checked. Without visibleOnly no ids.
- Keys [0x70e368–0x70e3c7]: DlgChoicesChildPre (0x541240) → `"PreChoice"`, DlgChoicesChildPost (0x5412e0) → `"PostChoice"`, else `++k` from 1 over included children (no gaps; repeated pre/post overwrite).
- Return: the table, or nil when nothing was included [0x70e4a0–0x70e4b0]. ToolDialog's wrapper also returns nil when `#children == 0`.

## Q3. `DlgChoicesGetDisplayProps(dlg, choicesNodeID)` [EXE 0x7119a0]

- Handle + resolver; `settop(0)` [0x711a33]; child, unknown node or unresolved dlg → nil. The node is not checked to be Choices.
- Pre/post sets skipped [0x711a90–0x711ac6].
- Per child:
  1. Skip if `child.link` (+0x10) is null, before any id [0x711b05–0x711b2a].
  2. Visibility as Q2 (1 instance id + input ids) [0x711b30–0x711d45].
  3. Evaluation A: `DlgContext(dlg, 2)` (1 id) [0x711dfa], `0x7cc950 → 0x7cb940` from the link's target node, mode 2, stop on first; criteria TestType 1, thresholds 1/1, DefaultResult 2, Flags = 1, no class [0x711d84–0x711db4]: the first node whose class-flag word (`vfunc[3]`) has bit 0 (Exchange 0x51, Logic 0x01, Choices 0x61 match; Start 0x42, Jump 0x02, Text 0x54 don't [EXE 0x6339c0, 0x635810, 0x53b160, 0x637640, 0x635000, 0x637af0]). No match → child left out [0x711f21].
  4. Evaluation B: `DlgContext(dlg, 2)` (1 id) [0x711fa0] with a `DlgVisitorPropCollector` (0x7d09c0; RTTI 0xda417c; +0xb0 = 1 user props; filter = keys of `module_dlg_choice_presentation.prop` [0x712060–0x7120d9, 0x53c260]: "Choice Icon", "Choice Display Text"); `0x7cb940(ctx, crit2, choicesNodeId, childId, 0)` — child start (input ids again), mode 2, stop on first; crit2 class {7 = Jump}, DefaultResult 3: a Jump matches only if `mChoiceTransparency` (+0x10c) == 0 [EXE 0x846eed–0x846f21]. The collector visits the child (0x642310, child props +0x2c) and every visited node (0x6421d0, node props +0x1c); each object's own filtered user-prop keys merge with overwrite (later wins) [EXE 0x6420a0 → 0x42d9a0, 0x42daa4]; parent defaults not imported.
  5. Outer key `"dlg_id: <childId>"` (0x513850); value = a table of the collected keys (values looked up with parents, 0x42b490 / 0x42b3a0 → 0x518af0) [0x7121e7–0x71237b]; may be `{}`.
- Return: the outer table, or nil when empty [0x712532].
- Ids per linked child: 1 + input ids (visibility); if visible +1 (A); if A matched +1 (B) + input ids.

## Q4. Node table (builder 0x70bf90)

Exactly four keys [EXE 0x70bfca–0x70c17c]: `"Node ID"` and `"NodeID"` = `"dlg_id: <u64>"` (0x513850); `"Dlog"` = the Handle<Dlg> table (0x735a30 / 0x4f1410); `"Type"` = a Symbol (PushTypedValue 0x518af0): a node's class static Symbol (+0, `node.vfunc[5]`), a child's static Symbol (+8, 0x543dc0 path, 0x70c0f3–0x70c154). Names [LOCAL ToolDialog SetMeta; INFERRED]: "Choices", "Exchange", "Jump", …; children "Choice", "Pre-Choice", "Post-Choice", "Case", "Element", "PElement". ToolDialog compares `t.Type` with string literals through the exe's mixed-type `__eq` patch.

## Q5. Treehouse [LOCAL env_forestTreehouse.flow.json]

`kChoicesReticle = "Choices - Reticle"`; node names are `"use_" .. GetUseableName(agent)`.

| Start | Mode-2 walk | Choices | Result |
|---|---|---|---|
| use_chestA | Start → Logic → Jump (beh 2 → a Logic chain, nested) → Exchange → end | none | nil |
| use_chestB | same shape | none | nil |
| use_bannerBuilder | Start → Logic → Exchange → end | none | nil |
| use_armorStand | Start → Logic → Exchange → end | none | nil |
| use_reuben | Start → Logic → Exchange → end | none | nil |
| use_bannerGabriel, use_trapDoor | no such node in the S1 slice flows; ReticleVerb returns nil before the call (`Game_GetDialog` nil, no Speaker) | — | not reached |

Each nil call costs 1 instance id, changes no counts, runs no vis scripts. The 8 treehouse Choices nodes have no user props. Real reticle data elsewhere: `env_wilderness` (`use_chicken`, … → Choices with "Choices - Reticle" = true, children with "Choice - Verb Preset" and "Choice Display Text", one Input condition each); `env_townFair` (`use_boothDJ`, Verb Preset only → DisplayProps `{}`).

## Implementation checklist (Dart)

- DlgCollectNodesOfType: resolve as `evaluate`; nil without an id for an unresolved start or type id 20; run the evaluation with a collecting finder (every visible match, visit order, no stop, no dedupe); nil when empty, else `{[1..n] = nodeTable}`.
- Shared nodeTable: exactly the four keys; a child id takes the child kind's Symbol.
- DlgNodeGetChildNodes and DlgChoicesGetDisplayProps as Q2/Q3 (needed for the wilderness reticle path, not the treehouse).
- The finder never records children (slot 20 no-op), even for "all".
- Docs: `mChoiceTransparency` is read by DlgChoicesGetDisplayProps' Jump criteria.
- `DlgGetObjUserPropsValue` with no user props: the exe returns 0 values (Dart pushes nil; equivalent for `if not r`).
