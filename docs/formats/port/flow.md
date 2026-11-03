# Flow format (`flows/<dlog>.flow.json`, `mcsm.flow/1`)

Our editable form of a Telltale dialog (`.dlog`, class `Dlg`), converted node for node from the typed-JSON mirror (`json/dlog/*.dlog.json`).
The converter is `dlogToFlow` in `packages/mcsm_convert/lib/src/flow/`; the model and codec are in `packages/mcsm_flow/lib/src/model/`.
How the exe runs a dialog is in [dialog-runtime](../telltale/dialog-runtime.md) and [dialog-choices](../telltale/dialog-choices.md); the source class layouts are in [dlg](../telltale/dlg.md).

## Lossless [LOCAL tools/mcsm/test/flow_gamedata_test.dart]

- `flowToDlogMirror` (`packages/mcsm_convert/lib/src/flow/flow_mirror.dart`) rebuilds the mirror from a flow.
- Over all 121 winning S1 dlogs and all 77 S2 dlogs, the rebuilt mirror equals the original apart from decorative names. [LOCAL tools/mcsm/test/flow_gamedata_test.dart]

## Conventions

- **Ids** (`DlgObjID`) are 16 lowercase hex digits.
  The null id `988d0903f713877b` (named `_*_**_TheEnd_**_*_`, the same in every S1 dlog) is JSON `null`. [LOCAL]
- **Symbols** keep the typed mirror's form, `{"$sym": hex, "name": text}`.
  `name` appears when known.
- **Handles** keep the mirror's form, `{"$handle": hex, "file": name}`.
  Crc 0 is the null handle.
- **Typed values** (property values, rule values, LogDB extras) are the typed mirror's JSON, verbatim.
- **Links** (`DlgNodeLink`) are `{to: id|null, cc}`, where `cc` is `mRequiredCCType`, 1–3.

### Name sources

Runtime lookups go by CRC; names are for people.
The slice names Symbols from:
- the records' names (archive entries plus exe strings);
- every string constant of the mount's Lua chunks;
- the `<node>` of every chore named `<dlog stem>_<node>[_<n>].chore` (the performance chores);
- the quoted literals of the dlog's own script and visibility texts.

In `env_forestTreehouse`, 23 of the 47 start nodes get names, including every start on the route; the 24 montage starts stay `#crc`. [LOCAL]

## Document

```
FlowDoc   {format:"mcsm.flow/1", dlog, id, version, defaultFolder, projectId, resourceLocation:Sym, chronology,
           flags, hasToolOnlyData, toolFlag?, taskId, prodReportProps:PS, extra:{langDB, dependencies, jiraRecordManager},
           folders:[Folder], nodes:[Node]}                         // nodes in dlog order
PS        {version, flags, parents:[Handle], props:[{type, key:Sym, value}], embedded?}
ObjProps  {flags, user?:PS, production?:PS, tool?:PS}               // DlgObjectProps; bits 1/2/4
Vis       {diesOff, flags, downstream:{nodeTypeFlags, maxNodeEvals}, script, rule?:Rule}   // rule iff flags&1
Rule      {name, runtimePropName, flags, conditions:Group, actions:Group, else:Group, agentCategory}
Group     {operator, items:[Item], groups:[Group], groupOperator, type, name}
Item      {agent, name, props:PS, negate:[[Sym,bool]], comparison:[[Sym,int]], action:[[Sym,int]]}
Cond      {kind:"input"|"time"|"rule", id, durationClass?, seconds?, rule?}
Child     {kind, id, link, name:Sym, visibility:Vis, props:ObjProps, parent:Link,
           conditions? (choice), repeat?, playPosition? (sequenceElement)}
Folder    {id, name:Sym, props:ObjProps, children:[Child], taskId, prodReportProps:PS}
Node      {id, kind, name:Sym, prev, next, flags, chainContext, visibility:Vis, props:ObjProps, taskId, …}
```

### Child kinds

| `kind` | Mirror class |
|---|---|
| `folder` | `DlgFolderChild` |
| `choice` | `DlgChoice` (has `conditions`) |
| `preChoice` | `DlgChoicesChildPre` |
| `postChoice` | `DlgChoicesChildPost` |
| `case` | `DlgConditionalCase` |
| `sequenceElement` | `DlgNodeSequence::Element` (has `repeat`: eIndefinitely 1, eOne 2 … eSix 7, eMaxPlusOne 8; and `playPosition`: eUnspecified 1, eFirst 2, eLast 3) |
| `parallelElement` | `DlgNodeParallel::PElement` |

### Node kinds [LOCAL]

The node kinds are the 16 classes S1's meta registry serializes, plus S2's CancelChoices and StoryBoard.
CancelChoices, StoryBoard and ChorePlayer have RTTI in S1's exe but no S1 meta class; ChorePlayer is in neither season's dlogs. [EXE] [LOCAL]

| `kind` | Fields | S1 count |
|---|---|---|
| `start` | `prodReportProps` | 4650 |
| `exchange` | `priority` (float), `chore`, `entries:[{id,type}]`, `lines?:{nextUid, lines:[{key, uid, id, langId}]}` | 9545 |
| `choices` | `choices`, `preChoice`, `postChoice` (child lists) | 959 |
| `wait` | `conditions` | 1059 |
| `jump` | `jumpToLink`, `jumpToName`, `targetClass`, `behavior`, `choiceTransparency`, `visibilityBehavior`, `jumpToDlg` | 2698 |
| `idle` | `idle`, `overrideOptionTime`, `overrideOptionStyle`, `transitionTimeOverride`, `transitionStyleOverride`, `slot` | 1714 |
| `script` | `script`, `blocking`, `executeOnRetire` | 2568 |
| `logic` | `rule` | 3703 |
| `conditional` | `cases` | 1406 |
| `text` | `langId` | 1482 |
| `notes` | `note` | 1140 |
| `marker`, `exit` | — | 552, 66 |
| `sequence` | `elements`, `playbackMode`, `lifetimeMode`, `criteria` | 181 |
| `parallel` | `elements`, `criteria` | 2 |
| `chore` | `chore`, `priority` (int), `looping` | 27 |
| `cancelChoices` | `cancelGroup` (int, `mCancelGroup`) | S2 only: 4 |
| `storyBoard` | `storyBoardImage` (Symbol) | S2 only: 1 |

How the exe runs the two S2 kinds is in [s2/dialog](../s2/dialog.md).

`criteria` is `{testType, flagsThreshold, criteriaThreshold, defaultResult, classFlags, classIds}` (`DlgNodeCriteria`, enum values unwrapped).

## Value ranges over all S1 dlogs [LOCAL]

| Field | Values (count) |
|---|---|
| `LogicGroup.operator` | 1 (17750), 2 (30) |
| `groupOperator` | 1 (17764), 2 (16) |
| `type` | 1 conditions (5483), 2 actions/else (12297) |
| Item comparison | 0 (12012), 2 (112), 1 (42), 4 (22), 3 (3) |
| Item negate | false (12147), true (44) |
| Item action | 0 (768), 1 (82), 2 (6) |
| `Rule.flags` | 3 (3788: Logic nodes, `runtimePropName` "template:  "), 5 (1632: visibility and condition rules, "<dlog stem>:  ") |
| Conditions | Input 3390, Time class 2 963, Time class 1 10, Rule 85 |
| Visibility (flags, diesOff) | (0, false) 42969, (1, false) 1587, (0, true) 488, (1, true) 45; downstream always (0, −999) |
| Exchange priority | 9900.0 in 9507, 38 others from 50 to 10000; 224 Exchanges have a null chore (an Exchange-generated chore) |
| Jump (class, behaviour, vis) | (1,1,2) 1953, (3,1,2) 294, (3,1,1) 196, (1,2,2) 146, (1,1,1) 62, (2,1,2) 18, (2,1,1) 7, (1,2,1) 1; 21 with `jumpToDlg`; transparency always 0 |
| Idle (optTime, optStyle, slot) | (1,1,1) 1711, (2,1,1) 3; 746 with a null idle (clears) |

- There are no `$rawString` or `$f32bits` values in S1 dlogs. [LOCAL]
- The converter rejects both with a named `ConversionError` (`packages/mcsm_convert/lib/src/flow/dlog_flow.dart`).

## Source-data quirks (kept as they are) [LOCAL]

`flowNotes` (`packages/mcsm_convert/lib/src/flow/validate_flow.dart`) lists them, and the slice manifest carries them under the flow asset's `notes`.
- **65 children with a stale `mParent`.** [LOCAL]
  Nodes copied in Telltale's tool keep the original's parent.
  The exe follows the stale link (Jump classes 2 and 3). [EXE 0x635440]
- **5 by-name Jumps to names no node has.** [LOCAL]
  The target was deleted; the exe finds no target and continues after the Jump. [EXE 0x96f880]
  They are in `env_creepyGraveyardTrap`, `env_creepyMansionBasement_pitTrap`, `env_creepyMansionGraveyard` (×2) and `env_farLandsMaze`.

- S2 has the same two quirks, more often: 1,461 children with a stale `mParent` and 4 by-name Jumps to missing names. [LOCAL research flow_sweep]

`validateFlow` (same file) checks integrity (duplicate ids, links to missing nodes, a `prev` that doesn't link back) and finds nothing in S1 or S2. [LOCAL]
