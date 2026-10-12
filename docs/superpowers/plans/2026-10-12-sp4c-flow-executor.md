# SP4c — Flow format, dlog → flow converter, and the dialog executor (`mcsm_flow`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every S1 dlog converts losslessly into our flow format (`flows/<dlog>.flow.json`). A pure-Dart dialog executor (`mcsm_flow`) runs flows with GameApp.exe's traced semantics: frame order, the step loop and its command queue, visibility, choices, jumps, conditionals, rules, callbacks. `mcsm_runtime`'s idle slots follow the traced IdleManager. The treehouse dialog walks under a fake host, from `cs_treeHouse` through the three choice rounds and the dragon costume to `logic_freeWalk`.

**Architecture:**
- **`packages/mcsm_flow`** (new; pure Dart, depends on nothing of ours) has three parts:
  1. **Model** (`FlowDoc` and the 16 S1 node kinds) with a JSON codec.
  2. **Rules engine** (`Rule` / `LogicGroup` / `LogicItem`) over a `PropertyAccess` interface.
  3. **Executor** mirroring `DlgManager` / `DlgExecutor` / `DlgInstance` / `DlgNodeInstance<Kind>`. Lua, chores, idles, properties and dialogs reach it through a `FlowHost` interface, so a fake host tests it.
- **`packages/mcsm_convert`** gains `dlogToFlow` (typed dlog mirror → `FlowDoc`), its inverse `flowToDlogMirror` (which proves the format lossless) and `validateFlow`.
- **`tools/mcsm`**: the slice writes `flows/`, naming Symbols from the mount's Lua string constants.
- **`packages/mcsm_runtime`**: `IdleSlots` becomes the traced `IdleManager`.
- 4d puts the Lua bindings (`Dlg*`) and the real host over this executor.

**Tech Stack:** Dart 3.13, `package:test`.

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md`. Sections: "Flow format (`flows/<dlog>.flow.json`) and its converter", "`mcsm_flow`: the dialog executor", "`mcsm_runtime` extensions" (idle slots), "Testing", and the 4c rows of "Open questions".

**Research:**
- `research/2026-10-12/sp4c/REPORT-executor.md`: frame order, commands, jumps, visibility, idle slots, callbacks.
- `research/2026-10-12/sp4c/REPORT-rules.md` (saved in Task 4): rules, choice IDs, the name map, dialog state, the node-callback text, the visibility script.
- Background: `research/2026-10-12/sp4/REPORT-flow.md`.

## Global Constraints

- **`packages/mcsm_flow`:** pure Dart; `environment.sdk ^3.10.0`; `resolution: workspace`; no dependencies except dev `test`/`lints`. Add it to the root `pubspec.yaml` workspace.
- **Data rules:**
  - Converted data only under `/Volumes/external/mcsm-data/`; never touch other files on that drive.
  - Never commit game data or anything derived from it: no flows, dlog JSON or fixtures cut from game files. Tests that need the game or the slice are dev tests:
    - tag `gamedata` (needs `s1/`, `$MCSM_S1`);
    - tag `slicedata` (needs the converted treehouse slice, `$MCSM_SLICE`).

    They skip with a reason when the data is absent.
  - Synthetic flows and mirrors in tests are written by hand.
- **The executor's rules are the exe's.** Every behaviour cites `REPORT-executor.md` or `REPORT-rules.md`. Where neither proves it, a ledger `Ruling:` records the choice and its cost.
- **Determinism:** no wall clock, no `Random`. Time comes from the host (`FlowHost.clock`), so capture runs repeat exactly.
- **Commands:**
  - `cd packages/mcsm_flow && dart test`;
  - `cd packages/mcsm_convert && dart test`;
  - `cd tools/mcsm && dart test` (plus `-t gamedata`);
  - `cd packages/mcsm_runtime && dart test` (plus `-t slicedata`);
  - `dart analyze` clean in every touched package.
- **Commits:** stage explicit paths. Messages start `sp4c: …` and end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **The step cap.** A cycle of Jumps (for example a class-1 Jump back to its own chain head with nothing blocking) must give the exe's 25-step warning and terminate that instance, never hang the frame. Tested in Task 7.
2. **Retire without callbacks.** A choice picked or a Jump taken while an Exchange or a nested run (jump+return, Conditional) is current retires it: Stop + Kill, no end callback, not marked executed. Nested runs are stopped first. Tested in Tasks 7 and 8.
3. **Visibility side effects.** A script visibility condition runs exactly as often as the exe evaluates it (REPORT-rules Q9), including on nodes skipped as invisible. A Rule visibility test never short-circuits the script. Tested in Task 6.
4. **Lossless conversion of the kinds the treehouse doesn't use** (Sequence, Parallel, Chore, Exit, Rule conditions, Time class 1, nested LogicGroups, non-zero comparison and action codes). Proved by the inverse over all 121 S1 dlogs (Task 3). An unknown class or a `$rawString` / `$f32bits` value is a named conversion error.
5. **`DlgStop` during an update** (from a callback or a Script node) is deferred to the end of `DlgManager.update`, as the exe does. Stopping an unknown or finished instance is a no-op. Tested in Task 7.

---
### Task 1: `mcsm_flow` package; the flow model and its JSON codec

**Files:**
- `packages/mcsm_flow/{pubspec.yaml, analysis_options.yaml, dart_test.yaml, lib/mcsm_flow.dart}`.
- Model: `lib/src/model/{ids.dart, props.dart, rule.dart, conditions.dart, nodes.dart, flow.dart}`.
- Tests: `test/model_test.dart`, `test/support/builders.dart` (hand-built flows for every test).
- Root `pubspec.yaml` (workspace entry).

**The format (`mcsm.flow/1`), one JSON file per dlog.** Key order is as written. Ids are 16 lowercase hex digits; the null DlgObjID `988d0903f713877b` is JSON `null`.

```
FlowDoc   {format:"mcsm.flow/1", dlog, id, version, defaultFolder, projectId, resourceLocation:Sym, chronology,
           flags, hasToolOnlyData, toolFlag?, taskId, prodReportProps:PS, extra:{langDB, dependencies, jiraRecordManager},
           folders:[Folder], nodes:[Node]}                       // nodes in dlog order
Sym       {"$sym": hex, "name"?: text}                            // the typed mirror's Symbol form
Handle    {"$handle": hex, "file"?: name}                         // crc 0 = null handle
Link      {to: id|null, cc: 1..3}                                 // DlgNodeLink + mRequiredCCType
PS        {version, flags, parents:[Handle], props:[{type, key:Sym, value}], embedded?}   // values: typed-mirror JSON verbatim
ObjProps  {flags, user?:PS, production?:PS, tool?:PS}             // DlgObjectProps; bits 1/2/4
Vis       {diesOff, flags, downstream:{nodeTypeFlags, maxNodeEvals}, script, rule?:Rule}  // rule iff flags&1
Rule      {name, runtimePropName, flags, conditions:Group, actions:Group, else:Group, agentCategory}
Group     {operator, items:[Item], groups:[Group], groupOperator, type, name}
Item      {agent, name, props:PS, negate:[[Sym,bool]], comparison:[[Sym,int]], action:[[Sym,int]]}   // map order kept
Cond      {kind:"input"|"time"|"rule", id, durationClass?, seconds?, rule?}
Child     {kind, id, link:Link, name:Sym, visibility:Vis, props:ObjProps, parent:Link,
           conditions?:[Cond] (choice), repeat?, playPosition? (sequenceElement)}
           kind ∈ folder, choice, preChoice, postChoice, case, sequenceElement, parallelElement
Folder    {id, name:Sym, props:ObjProps, children:[Child], taskId, prodReportProps:PS}
Node      {id, kind, name:Sym, prev:Link, next:Link, flags, chainContext, visibility:Vis, props:ObjProps, taskId, …kind fields}
  start       prodReportProps:PS
  exchange    priority (float), chore:Handle, entries:[{id,type}], lines?:{nextUid, lines:[{key, uid, id, langId}]}
  choices     choices:[Child], preChoice:[Child], postChoice:[Child]
  wait        conditions:[Cond]
  jump        jumpToLink:Link, jumpToName:Sym, targetClass, behavior, choiceTransparency, visibilityBehavior, jumpToDlg:Handle
  idle        idle:Handle, overrideOptionTime, overrideOptionStyle, transitionTimeOverride, transitionStyleOverride, slot
  script      script, blocking, executeOnRetire
  logic       rule:Rule
  conditional cases:[Child]
  text        langId
  notes       note
  marker, exit  —
  chore       chore:Handle, priority (int), looping
  sequence    elements:[Child], playbackMode, lifetimeMode, criteria:Criteria
  parallel    elements:[Child], criteria:Criteria
Criteria  {testType, flagsThreshold, criteriaThreshold, defaultResult, classFlags, classIds:[int]}
```

These 16 kinds are every node class S1's meta registry can serialize. CancelChoices, StoryBoard and ChorePlayer have RTTI in the exe but no S1 meta class, so no S1 dlog can hold them. A later season adds them as new kinds without changing these.

**Interfaces (Produces):**

```dart
const int nullDlgObjId = 0x988d0903f713877b;
String hex64(int v);                       // 16 lowercase hex digits, unsigned
int parseHex64(String s);                  // FormatException unless 16 hex digits
final class FlowSym { const FlowSym(int crc, [String? name]); final int crc; final String? name;
  factory FlowSym.fromJson(Object? j); Map<String, Object?> toJson(); }          // == by crc
final class FlowHandle { const FlowHandle(int crc, [String? file]); bool get isNull; … }
final class FlowLink { const FlowLink(int id, int cc); bool get isNull; … }
final class FlowProp { const FlowProp(FlowSym key, String type, Object? value); }
final class FlowPropertySet { FlowProp? operator [](int crc); List<FlowProp> props; List<FlowHandle> parents; int version, flags; Object? embedded; }
final class FlowObjectProps { int flags; FlowPropertySet? user, production, tool; }
final class FlowVisibility { bool diesOff; int flags; int downstreamNodeTypeFlags; int downstreamMaxNodeEvals; String script; FlowRule? rule; }
final class FlowRule { String name, runtimePropName, agentCategory; int flags; LogicGroup conditions, actions, elseActions; }
final class LogicGroup { int operator, groupOperator, type; String name; List<LogicItem> items; List<LogicGroup> groups; }
final class LogicItem { String agent, name; FlowPropertySet props; List<(FlowSym, bool)> negate;
  List<(FlowSym, int)> comparison, action; }
sealed class FlowCondition { int id; }      // InputCondition, TimeCondition(durationClass, seconds), RuleCondition(rule)
enum ChildKind { folder, choice, preChoice, postChoice, conditionalCase, sequenceElement, parallelElement }  // json: 'case' for conditionalCase
final class FlowChild { ChildKind kind; int id; FlowLink link; FlowSym name; FlowVisibility visibility;
  FlowObjectProps props; FlowLink parent; List<FlowCondition> conditions; int? repeat, playPosition; }
enum NodeKind { start, exchange, choices, wait, jump, idle, script, logic, conditional, text, notes, marker,
  exit, sequence, parallel, chore }         // .mirrorClass ('DlgNodeStart', …)
sealed class FlowNode { int get id; NodeKind get kind; FlowSym name; FlowLink prev, next; int flags, chainContext,
  taskId; FlowVisibility visibility; FlowObjectProps props; }
// StartNode, ExchangeNode, ChoicesNode, WaitNode, JumpNode, IdleNode, ScriptNode, LogicNode, ConditionalNode,
// TextNode, NotesNode, MarkerNode, ExitNode, SequenceNode, ParallelNode, ChoreNode — fields as the format above
final class FlowFolder { … }
final class FlowDoc { static const format = 'mcsm.flow/1'; String dlog; int id; …; List<FlowFolder> folders;
  List<FlowNode> nodes; FlowNode? node(int id); List<FlowNode> nodesNamed(int crc);  // file order
  factory FlowDoc.fromJson(Map<String, Object?> j); Map<String, Object?> toJson(); }
```

`FlowDoc.fromJson` throws `FormatException` naming the path (for example `nodes[12].kind`) on any shape error or unknown kind.

**Steps:**
- [ ] **Step 1: Write the failing tests** (`model_test.dart`), with builders in `test/support/builders.dart` (`node(kind, id, …)`, `child(…)`, `rule(…)`) that build `FlowDoc`s by hand:
  - `hex64`/`parseHex64` round-trip `0`, `1`, `0x7fffffffffffffff`, `nullDlgObjId` and `-1`; `parseHex64('12')` throws.
  - One doc holding every node kind, every child kind, all three condition kinds, a visibility with a rule, a nested LogicGroup with negate/comparison/action entries, user props with parents, and Exchange lines. `toJson` → `jsonEncode` → `jsonDecode` → `fromJson` → `toJson` is deep-equal to the first `toJson`.
  - The null id is written as JSON `null` in links and conditions.
  - `node(id)` finds every node; `nodesNamed(crc)` returns same-named nodes in file order; the zero name is not indexed.
  - `fromJson` of `{"format":"mcsm.flow/2"}` and of a node with kind `"bogus"` throws `FormatException` naming the problem.
- [ ] **Step 2: Watch them fail** (no package).
- [ ] **Step 3: Implement** the package and the model, one file per area as listed. Each class has a `fromJson` factory and a `toJson`; `toJson` omits the optional fields marked `?` when absent.
- [ ] **Step 4: Watch them pass;** `dart analyze` clean.
- [ ] **Step 5: Commit** (`sp4c: mcsm_flow — the flow model (16 S1 node kinds) and its JSON codec`).

### Task 2: `dlogToFlow`, its inverse, and `validateFlow` (`mcsm_convert`)

**Files:**
- `packages/mcsm_convert/lib/src/flow/{dlog_flow.dart, flow_mirror.dart, validate_flow.dart}`;
- `lib/mcsm_convert.dart` (exports);
- `pubspec.yaml` (dependency `mcsm_flow`);
- `test/flow/{dlog_flow_test.dart, support/mirror.dart}` (a hand-written typed-JSON dlog builder).

**Interfaces (Produces):**

```dart
/// The flow of a dlog's typed-JSON mirror root (`metaFileToJson(f)['root']`, `$type` "Dlg").
/// [names] adds names for Symbols and handles that the mirror left unnamed.
/// Throws ConversionError (path + reason) on an unknown class, a $rawString/$f32bits value, or a shape error.
FlowDoc dlogToFlow(Map<String, Object?> root, {String? Function(int crc)? names});

/// The inverse: the mirror root that [doc] came from, without the decorative names
/// (`name` on `$sym`, `file` on `$handle`). Exists to prove the format lossless.
Map<String, Object?> flowToDlogMirror(FlowDoc doc);

/// Removes the decorative names from a mirror tree (for comparing with flowToDlogMirror).
Object? stripMirrorNames(Object? json);

/// Structural problems:
/// - a link or chain head pointing at no node;
/// - a child whose parent is not its owner;
/// - a node whose prev doesn't link back;
/// - a Jump by name with no node of that name;
/// - duplicate ids.
List<String> validateFlow(FlowDoc doc);

class ConversionError implements Exception { ConversionError(String path, String reason); }
```

**Mapping** (mirror → flow, from the S1 shapes in `/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/json/dlog/` and the all-S1 export `/Volumes/external/mcsm-data/research/2026-10-12/sp4c/s1dlog/json/dlog/`):
- `Baseclass_DlgObjIDOwner.mDlgObjID.mID.$sym` → id.
- `DlgNodeLink{Baseclass_DlgObjIDOwner, mRequiredCCType}` → `Link`.
- `Baseclass_DlgVisibilityConditionsOwner.mVisCond` (+ `$extra.rule`) → `Vis`.
- `Baseclass_DlgObjectPropsOwner.mDlgObjectProps` (+ `$extra.user`/`production`/`tool`) → `ObjProps`.
- `Baseclass_TaskOwner.mTaskID` → `taskId`.
- Child sets (`mChoices`, `mPreChoice`, `mPostChoice`, `mCases`, `mElements`, `mPElements`): `Baseclass_DlgChildSet` lists. Child kinds by `$type`: `DlgFolderChild`, `DlgChoice`, `DlgChoicesChildPre`, `DlgChoicesChildPost`, `DlgConditionalCase`, `DlgNodeSequence::Element`, `DlgNodeParallel::PElement`.
- Condition kinds: `DlgConditionInput`, `DlgConditionTime`, `DlgConditionRule`.
- Exchange `$extra.lines` (`DlgLineCollection`) → `lines`.
- Criteria enums: `{mVal, Baseclass_EnumBase: null}` → int.
- `Dlg.$extra.{folders, nodes, toolFlag}` → `folders`, `nodes`, `toolFlag`.
- `mLangDB`, `mDependencies`, `mJiraRecordManager` → `extra` verbatim.

**Steps:**
- [ ] **Step 1: Write the failing tests.** `support/mirror.dart` builds a mirror root by hand, in exactly the shapes above. Tests:
  - A dlog with one start chain (Start → Script → Exchange with lines → Choices with an input condition and a pre/post child → Idle → Wait time class 2 → Jump class 3), plus a second folder chain (Start → Logic with a nested-group rule and a negated comparison 2 → Conditional with a rule case and a script case → Text → Notes → Marker → Exit), plus a third (Start → Sequence with two elements → Parallel → Chore). Then:
    - `dlogToFlow` gives the expected kinds, ids, links (null → `null`) and fields;
    - `stripMirrorNames(flowToDlogMirror(doc))` deep-equals `stripMirrorNames(root)`;
    - `validateFlow` is empty.
  - `names` fills an unnamed `mName` Symbol (crc of `cs_test`) and a handle's file.
  - A node of `$type` `DlgNodeBogus` → `ConversionError` naming `$extra.nodes[3]`. A `{"$rawString": "x"}` script → `ConversionError`.
  - `validateFlow` reports a link to a missing id, a child whose parent is wrong, a broken prev, and a by-name Jump to a missing name, each as one problem line.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement** the three files. The converter is one function per mirror shape (`_id`, `_link`, `_sym`, `_handle`, `_ps`, `_objProps`, `_vis`, `_rule`, `_group`, `_item`, `_cond`, `_child`, `_base`, `_node`, `_folder`). The inverse mirrors them, rebuilding every `$type` and `Baseclass_*` wrapper.
- [ ] **Step 4: Watch them pass;** the `mcsm_convert` suite passes and analyze is clean.
- [ ] **Step 5: Commit** (`sp4c: dlog → flow converter, its inverse and validateFlow`).

### Task 3: Every S1 dlog round-trips; the slice writes `flows/`

**Files:**
- `tools/mcsm/test/flow_gamedata_test.dart` (tag `gamedata`);
- `tools/mcsm/lib/src/lua_names.dart` (names from Lua string constants);
- `tools/mcsm/lib/src/slice_job.dart`;
- `tools/mcsm/test/lua_names_test.dart`.

**Interfaces (Produces):**

```dart
/// Every string constant (all nested protos) of the mount's .lua chunks, decrypted.
Iterable<String> luaStringConstants(GameVfs vfs, Blowfish cipher);
```

Slice output: `flows/<dlog stem>.flow.json` for every dlog in the closure, one manifest asset each (kind `flow`, source the dlog). It runs after the typed records, with names = the record names + `luaStringConstants` of the mount. A dlog whose `validateFlow` reports problems is still written. Its manifest entry carries `problems` and the slice warns.

**Steps:**
- [ ] **Step 1: Write the failing tests.**
  - `lua_names_test`: a fake install whose archive holds one plain Lua 5.2 chunk (built with `telltale`'s `testing/lua_writer.dart`) with nested-proto string constants. `luaStringConstants` yields them all.
  - `flow_gamedata_test`: for every winning `*.dlog` of the S1 global mount:
    - parse, `metaFileToJson(names: record names)`;
    - `dlogToFlow`;
    - `jsonDecode(jsonEncode(doc.toJson()))` → `FlowDoc.fromJson` → `flowToDlogMirror` deep-equals the stripped root;
    - `validateFlow` is empty.

    Print the dlog count (121) and the node-kind census. The census must match `docs/formats/narrative.md`'s: Exchange 9545 … Parallel 2.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement** `luaStringConstants` and the slice step. Then re-run the slice: `dart run tools/mcsm/bin/mcsm.dart slice --out /Volumes/external/mcsm-data/converted/s1 s1 adv_forestTreehouse.scene`. The episode (`Minecraft101`) and male Jesse are the defaults.
  - Expected: `flows/env_forestTreehouse.flow.json` and `flows/ui_text.flow.json` exist with no problems.
  - Expected: `cs_treeHouse`, `logic_freeWalk` and `use_chestA` resolve as start names, and `Choice - Default` and `Dialog - Mode` as user-prop keys.
- [ ] **Step 4: Watch them pass** (`dart test`, `dart test -t gamedata` in `tools/mcsm`).
- [ ] **Step 5: Commit** (`sp4c: all 121 S1 dlogs round-trip through the flow format; the slice writes flows/ with Lua-constant names`).

### Task 4: The traced IdleManager in `mcsm_runtime`

**Files:**
- `packages/mcsm_runtime/lib/src/idle_slots.dart` (rewritten as `IdleManager`);
- `lib/src/runtime.dart` (`idle` is an `IdleManager`; `tick` steps it);
- `lib/src/d1/driver.dart` (Project.lua's prefs; group `DlgContext1`);
- `packages/mcsm_chore/lib/src/controller.dart` (a `fading` getter);
- tests `packages/mcsm_runtime/test/runtime_test.dart` (the idle group), `packages/mcsm_chore/test/controller_test.dart`.

**The rule** (REPORT-executor Q6):
- Groups are keyed by name. A dialog instance uses `DlgContext<instanceId>`.
- Each slot has its own settings ("use defaults": styles 1, times −1, base −99999) and resolves through `IdleSlotDefaults` for its `mIdleSlot`:
  - engine defaults for slots 1–11: base priority −998, every style 4 (ease), every time 0.25;
  - no entry → base priority 100.
- **`Set(chore, style, time)`:**
  1. A null chore → `Clear` with the "out" style and time.
  2. Style 1 resolves to the "transition" style if something plays or fades in the slot, else to the "in" style (the slot's own, then the defaults, then 4). Time −1 (±1e−6) resolves to that phase's default time; |time| ≤ 1e−6 forces style 2.
  3. The chore plays looping at priority `counter++`; the counter starts at the base.
  4. **Style 2 (immediate):** Activate now:
     - Stop + Kill the current idle and every idle still fading in;
     - set the new one's priority to the base, and the counter to base + 1.
  5. **Styles 3/4:** the new idle fades in from contribution 0 over `time`, the old one still playing; when the fade completes, Activate.
- **`Clear(style, time)`:** immediate = Stop + Kill the current and fading idles; linear/ease = fade them out over `time`.
- **`clearGroup(group)`:** Clear with style 1 and time −1 for every slot of the group (the instance-removed rule).
- **Project.lua's `SetIdleSlotPrefs`:** every slot's in/transition/out style is 2, and the Background slot (1) has base −500. So the treehouse blocker idle plays at −500, not SP3's −499.
- Ease uses the linear contribution ramp until its curve is traced. The treehouse never fades an idle, since every slot is immediate. Ledger it as a ruling.

**Interfaces (Produces):**

```dart
enum IdleStyle { useDefaults, immediate, linear, ease }        // codes 1–4: IdleStyle.of(int)
class IdleSlotDefaults { const IdleSlotDefaults({IdleStyle inStyle = IdleStyle.ease, double inTime = 0.25,
  IdleStyle transitionStyle = IdleStyle.ease, double transitionTime = 0.25, IdleStyle outStyle = IdleStyle.ease,
  double outTime = 0.25, int basePriority = -998}); }
class IdleManager {
  IdleManager(ChoreHandle Function(String file, int priority, bool loop) play);
  final Map<int, IdleSlotDefaults> defaults;                   // engine defaults, slots 1–11
  static Map<int, IdleSlotDefaults> projectDefaults();          // Project.lua SetIdleSlotPrefs
  ChoreHandle? current(String group, int slot);
  ChoreHandle? set(String group, int slot, String? chore, {IdleStyle style = IdleStyle.useDefaults, double time = -1});
  void clearGroup(String group);
  void step(double dt);                                        // completes fade-ins (Activate)
}
// mcsm_chore Controller: bool get fading
```

**Steps:**
- [ ] **Step 1: Write the failing tests.**
  - `controller_test`: `fading` is true during `fadeTo(1, 0.5)` and false once complete.
  - `runtime_test` idle group (replacing "priority −500 + slot"):
    - **(a) Project defaults.** `set('DlgContext1', 1, 'a.chore')` plays `a` at −500, looping. Setting `b` logs `chore_start` at −499 and then holds −500, with `a` killed in that call. `set(…, null)` kills `b`, and `current` is null.
    - **(b) Engine defaults (ease 0.25).** Slot 2 plays `a` at −998 with contribution 0 rising; after 0.25 s `a` is active at −998. Setting `b` fades `b` in at −997 while `a` plays. After the fade, `a` is killed and `b` is at −998.
    - **(c)** `clearGroup('DlgContext1')` with project defaults kills slot 1 and slot 3 at once; another group is untouched.
    - **(d)** Slot 12 has no defaults entry → base 100.
  - The D1 slicedata test still passes. Its blocker `chore_start` is at −500.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement** `IdleManager`, the `fading` getter, `Runtime.idle`/`tick`, and the D1 driver's `rt.idle.defaults.addAll(IdleManager.projectDefaults())` plus `set('DlgContext1', 1, …)`.
- [ ] **Step 4: Watch them pass:**
  - `mcsm_chore` and `mcsm_runtime` `dart test`;
  - `dart test -t slicedata` in `mcsm_runtime`;
  - `apps/mcsm_player` analyze, run on the toolchain image only if it references `IdleSlots`. Run `grep -r IdleSlots apps packages` first.
- [ ] **Step 5: Commit** (`sp4c: IdleManager as traced (IdleSlotDefaults, counter priority, Activate, fades); the blocker idle at −500`).

