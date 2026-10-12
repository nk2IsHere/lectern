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
- `research/2026-10-12/sp4c/REPORT-rules.md`: rules, choice IDs, the name map, dialog state, the node-callback text, the visibility script.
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
2. **Retire without callbacks.** A choice picked or a Jump taken while an Exchange or a Conditional's nested run is current retires it: Stop + Kill, no end callback, not marked executed. Nested runs are stopped first. Tested in Tasks 7 and 8. (Final review correction: during a jump-and-return run, the nested executor itself runs the jump, because the queue is shared and its flags are 1|4. That is faithful, and pinned in jumps_test.)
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

### Task 5: The rules engine (`mcsm_flow`)

**Files:**
- `packages/mcsm_flow/lib/src/exec/{host.dart, symbol.dart, values.dart, rules.dart}`;
- `lib/mcsm_flow.dart` (exports);
- `test/rules_test.dart`, `test/symbol_test.dart`, `test/support/fake_host.dart`.

**The rule** (REPORT-rules Q1):
- **`test(rule)`:**
  - false if the rule is inactive, or if `!properties.hasGameLogic`;
  - true if the conditions group is deep-empty;
  - else `evalGroup(conditions)`.
- **`evalGroup(g)`** starts at false:
  - With items, only the items are evaluated, in file order, combined by `g.operator`: 1 AND (a false result returns false), 2 OR (a true result returns true), any other value gives the last result.
  - Otherwise the nested groups are evaluated, combined by `g.groupOperator`.
  - A nested empty group is false.
- **`evalItem(item, op)`** starts at false and walks the item's own keys in ascending unsigned-CRC order:
  - Agent = `"Game Logic"` (case-sensitive) → the game-logic set; else the agent named `item.name`.
  - A missing agent → skip the key.
  - A missing key (own + parents) → return false.
  - Compare: code 0 equal; 1 agent < item; 2 >; 3 ≤; 4 ≥. Codes 1–4 work on numeric types only, else false. Negate gives 0 → ≠, 1↔4, 2↔3. Other codes → false.
  - Combine with `op` as above. No keys → false.
- **Values:**
  - Equality is typed-mirror JSON equality, ignoring the decorative names, in the agent's type.
  - If the item's type differs from the agent's, a 4-byte numeric pair (int32/uint32/float) reinterprets the item's bits as the agent's type. Any other mismatch is not equal and not ordered, with a warning (ledger ruling).
  - Floats compare as float32.
- **`perform(group)`** starts at true:
  - With items, every item is performed (no short-circuit), ANDing their results. Otherwise every nested group is.
  - Per own key (ascending CRC):
    - a missing agent or key → false, skip, no key created;
    - action 0 → the item's value; 1 → agent + item; 2 → agent − item, in the item's type (ints wrap to their width, floats round to float32); other codes → false and a warning;
    - equal to the agent's value → no write; else `properties.set(agent, FlowProp(key, itemType, new))`.
- **Execute-once:** `flags & 0x20` → after a perform or else that returned true, the runtime set named `runtimePropName` becomes inactive, for every rule sharing that name. `flags & 0x40` → no runtime set (always active). Other bits are ignored.
- **`execute(rule)`** = `test ? perform(actions) : perform(else)` (`RuleExecute`).

**Interfaces (Produces):**

```dart
int symbolOf(String name);          // CRC-64/ECMA of the ASCII-lowercased bytes (Symbol), 0x64a620
abstract interface class PropertyAccess { bool get hasGameLogic; bool hasAgent(String agent);
  FlowProp? get(String agent, int key); void set(String agent, FlowProp value); }  // "Game Logic" = the game-logic set
class RuleEngine {
  RuleEngine(PropertyAccess props, {void Function(String)? warn});
  final Set<String> inactive;       // runtime-prop names made inactive by execute-once rules
  bool test(FlowRule rule);
  bool perform(FlowRule rule);      // the actions
  bool performElse(FlowRule rule);
  bool execute(FlowRule rule);
}
bool typedEquals(String type, Object? a, Object? b);   // values.dart
int? typedCompare(String type, Object? a, Object? b);  // numeric types only: -1/0/1, null otherwise (or NaN)
Object? typedArith(String type, Object? a, Object? b, {required bool subtract}); // null if not arithmetic
```

**Steps:**
- [ ] **Step 1: Write the failing tests.**
  - **`symbol_test`:** `symbolOf('_*_**_TheEnd_**_*_') == nullDlgObjId`; `symbolOf('Choice Display Text') == 0xbf8120cd40f4b410`; `symbolOf('CS_TREEHOUSE') == symbolOf('cs_treeHouse')`.
  - **`rules_test`** over `FakeProperties`:
    - an empty rule tests true, and false without game logic;
    - the Reuben cases: equal on int32 1/3 against stored 1, 2, 3;
    - AND/OR/other operators with early exit, proved by a missing-key item placed after the deciding one;
    - items over groups (groups ignored);
    - a nested empty group is false;
    - keys in ascending CRC: a later-CRC missing key under AND still returns false;
    - codes 1–4 and their negations on int32 and float, including NaN;
    - code 2 on bool and String → false;
    - an unknown code → false;
    - a missing agent → false;
    - int32 vs float bits reinterpreted;
    - perform:
      - set, add and subtract;
      - int32 wrap;
      - float32 rounding;
      - an equal value → no write;
      - a missing key → no write, result false;
      - nested groups only without items;
      - else actions;
      - execute-once making a second rule with the same runtime name inactive (its test false, its perform true without writes);
      - 0x40 ignoring execute-once;
    - `"Game Logic"` resolving to the game-logic set.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** `dart analyze` clean.
- [ ] **Step 5: Commit** (`sp4c: rules engine as traced (LogicGroup AND/OR with early exit, ascending-CRC keys, typed compare/arith, execute-once)`).

### Task 6: The executor core and the simple node kinds

**Files:**
- `packages/mcsm_flow/lib/src/exec/{state.dart, commands.dart, callbacks.dart, visibility.dart, conditions.dart, node_instances.dart, instance.dart, executor.dart, manager.dart}`;
- `test/executor_test.dart`, `test/nodes_test.dart`, `test/visibility_test.dart`.

**Behaviour** (REPORT-executor, REPORT-rules):
- **`DlgState`** (process-global `all_dlg_state`):
  - execution counts by node DlgObjID, global across dialogs;
  - died flags by owner DlgObjID;
  - the input-id generator (starts at 1) and the input map;
  - `clear()` = `DlgClearRuntimeState`, which clears the counts and died flags.
- **`DlgManager`:**
  - **Context ids** come from `newContextId()` (from 1). `run` uses one. 4d's `DlgIsObjVisible`, "First Line" and the evaluators use it too.
  - **`run(dlg, start)`** (start = `DlgStart.parse(arg)`):
    - Resolution: a name → the first node with that name, else a child with that name; `"dlg_id: N"` → the node with that id, else the child with that id.
    - A child start → a warning and −1 (untraced run path; ruling). Not found or a GUID → −1, with no id consumed.
    - Found: an instance with the node current (status 1). The dialog-begin callbacks fire synchronously with the instance id. No step happens until `update()`.
  - **`update()`**, the frame order:
    1. Set in-update.
    2. Run the choice pass for each instance in ascending id (Task 8).
    3. Run the executor update.
    4. Clear in-update.
    5. Run the deferred stops.
  - **Executor update:** each unpaused instance in ascending id, live (an instance added during the loop is reached in it). Up to 25 iterations of `instance.update()` (finished → stop) then `processCommands` (nothing run → stop). The 25th gives a `warn` and terminates the instance. Finished instances are removed after the loop.
  - **Removal** (`OnInstanceRemoved`), top level only:
    1. release the choice registrations;
    2. `host.clearIdleGroup('DlgContext<id>')`;
    3. the dialog-end callbacks (instance id);
    4. the retire scripts by `doString`, in insertion order.
  - **`stop(id)`:** deferred to the end of the update when called during it. Otherwise it retires the current node and removes the instance with the hooks. An unknown id is a no-op.
  - **`setPaused(id, bool)`; `isRunning(id)`; `currentNode(id)`, `currentDialog(id)`; `currentPlaybackController(id)`** (the latest Exchange's).
  - **`stopAfterNodeCompletes(id)`** posts a type-3 command (priority 1000). When run, the instance ends at its next `advance` (ruling: the trace names the command, not its effect).
- **Commands:**
  - a priority queue, highest priority first, FIFO among equals;
  - one per top-level instance, shared by its nested runs;
  - `processCommands(flags)` runs the head only if the executor's flags allow its type (1 jump → flag 1, 2 return → flag 4, 3 stop-after → flag 2); otherwise it stays queued.
- **`Update()`** (instance):
  - **Status 1:**
    - invisible → `advance`, with this node as the one left: `NoteExecuted` (run mode 1), no count;
    - else fire node-begin(type, count before), then the node's update.
  - The result: 2 → return running; 3 → node-end callback, then `advance`; no current node → finished.
- **`advance`:**
  1. `NoteExecuted` the node left (mode 1), then release it.
  2. Walk `next`: each candidate is created (its condition timers start) and checked for visibility. The first visible one becomes current; invisible ones get nothing.
  3. At the chain's end, pop the pending deque with no check.
  4. With stop-after set, the instance ends instead.
- **Visibility** (`IsVisible`): the AND of rule-test (when `flags & 1`), ¬died (when diesOff), and the downstream test (`nodeTypeFlags` ≠ 0 → a warning, treated as true; never in S1).
  - The script always runs: trim `" \t\r\n"`; if it doesn't contain `"return "` → `"return " + S + "\n"`; then `host.visibilityResults(S)`.
  - Hidden iff any result equals "false" or "nil" case-insensitively. Errors give no results or `["FAILED"]`, which is visible.
  - It runs at the advance look-ahead, at the status-1 check, and in the update prologue of Exchange, Script, Wait, Jump, Idle, Choices, Logic and Conditional, on every update call. The prologue's result is discarded (ruling).
- **`NoteExecuted`** sets died for a diesOff owner.
- **Node callbacks:**
  - The text: `<fn>("<dlg.dlog>", "dlg_id: <u64 decimal id>", <instanceId>, <count>);`, through `host.doString`.
  - One function per type, a new one replacing the old; null stores `""`, whose chunk then fails in the host.
  - Dispatch is the type's function, then `all` (21) unless the type is 22/23.
  - The type map is case-insensitive: choices 1, conditional 2, chore 3, exchange 4, exit 5, idle 6, jump 7, logic 8, script 9, sequence 10, start 11, text 12, wait 13, notes 14, cancel choices 15, parallel 16, marker 17, storyboard 18, all 21, choices child 22, conditional child 23. Anything else → 20, ignored.
  - Dialog begin/end and choices-available keep append-only lists of opaque function refs; a null ref is kept but never called. Each call is `host.callFunction(ref, [instanceId])`, in insertion order.
- **Node kinds:**
  - Every update call first runs the prologue visibility (for the kinds listed above).
  - **Status 1:**
    - Start, Text, Notes, Marker: count++, done.
    - Logic: count++, done, `execute(rule)`.
    - Script: count++. Text `""` → done. On-retire → appended to the retire scripts, done. Else `host.startScript(text)`; blocking → status 2 unless the thread already finished; else done.
    - Idle: count++, `host.setIdle('DlgContext<id>', slot, idle, style: optStyle == 2 ? styleOverride : 1, time: optTime == 2 ? timeOverride : -1)`, done.
    - Exchange: count++, `host.playExchange(node, priority.truncate())`. Null → a warning and done. Else it is the current playback controller, status 2.
    - Wait: count++, status 2, test in the same call.
  - **Status 2:**
    - Exchange: done when `finished`.
    - Script: done when the thread `finished`.
    - Wait: all conditions satisfied → done. Time class 1 accumulates `(clock − last) × timeScale` from the instance's creation, until ≥ seconds; class 2 never. Input = `inputMap[id] == true`. Rule = `test`.
  - **Retire (Stop):** Exchange → `stopAndKill` unless finished; the others → nothing.
  - **Sequence, Parallel, Chore, Exit:** a warning (`unsupported node kind <kind> at <id>`) and the instance terminates.

**Interfaces (Produces):**

```dart
class DlgState { int nextInputId; Map<int, bool> inputs; int executions(int nodeId); bool died(int ownerId); void clear(); }
sealed class DlgStart { static DlgStart? parse(String arg); }   // DlgStartName(crc) | DlgStartId(id); null = GUID
class DlgManager {
  DlgManager(FlowHost host, {DlgState? state});
  final DlgState state; final RuleEngine rules;
  int newContextId();
  int run(FlowDoc dlg, DlgStart start);                       // instance id or -1
  void update();
  void stop(int id); void setPaused(int id, bool paused); bool isRunning(int id);
  void stopAfterNodeCompletes(int id);
  FlowNode? currentNode(int id); FlowDoc? currentDialog(int id); FlowController? currentPlaybackController(int id);
  void setNodeCallback({required bool begin, required String type, String? function});
  void addDialogBeginCallback(Object? function); void addDialogEndCallback(Object? function);
  void addChoicesAvailableCallback(Object? function);
  bool isVisible(FlowVisibility v, int ownerId);              // IsVisible, with the script step
}
// FlowHost changes: List<String> visibilityResults(String chunk); void callFunction(Object function, List<Object?> args)
```

**Steps:**
- [ ] **Step 1: Write the failing tests** (`FakeHost`; flows from `builders.dart`):
  - **`executor_test`:**
    - `run` returns 1 and fires dialog-begin at once; nothing is stepped before `update`.
    - Start → Text → Marker → end in one `update`: begin/end texts exactly (`f("test.dlog", "dlg_id: 1", 1, 0);`, end count 1), then removal in order (idle clear, dialog-end, retire scripts). `isRunning` is false.
    - `run` of an unknown name → −1 and no context id used; `dlg_id: 3` starts at node 3; a child id → −1 and a warning.
    - A paused instance doesn't step.
    - `stop` during a callback (the fake host calls `stop` from `doString`) is deferred until after the update. `stop` of an unknown id is a no-op.
    - Callbacks: one function per type (replaced), `all` after the type except 22/23, unknown type names ignored, case-insensitive type names.
    - Two instances step in id order.
    - `newContextId` advances the id `run` gets.
  - **`nodes_test`:**
    - Exchange plays at `9900.7 → 9900` and `−0.5 → 0`, stays running while the controller plays, and completes the update after its end. Its end callback has count 1.
    - Exchange retire = `stopAndKill`.
    - A null-chore Exchange host result → a warning, continue.
    - Idle passes group `DlgContext<id>`, slot and the resolved style/time for options 1 and 2.
    - Script: non-blocking continues at once; blocking waits for `finished`; empty text runs nothing; on-retire runs after dialog-end.
    - Logic `execute`s its rule.
    - Wait: time class 1 at timeScale 0.5 takes twice as long; class 2 never finishes; a rule condition finishes when the property changes.
    - Sequence → the unsupported warning, and the instance ends.
    - Execution counts are global by node id across two runs.
  - **`visibility_test`:**
    - An invisible Script (script `false`) is skipped: no begin callback, no count, no thread.
    - `return x` is run unchanged; `false` becomes `return false\n`.
    - `["true", "NIL"]` hides; `["FAILED"]` shows; `[]` shows.
    - A rule-hidden node still runs its script (logged).
    - diesOff: a Script with diesOff runs once; a second instance skips it; `state.clear()` revives it.
    - A Jump-free chain: the visibility script count matches the trace: look-ahead + status-1 + prologue for a Script reached by `advance`, 3 in all; plus 1 per extra update while a blocking Script waits.
    - 25-step cap: built in Task 7 (it needs Jumps).
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** analyze clean.
- [ ] **Step 5: Commit** (`sp4c: dialog executor core — manager, step loop, commands, visibility, callbacks, state; Start/Text/Notes/Marker/Logic/Script/Idle/Exchange/Wait`).

### Task 7: Jumps, nested runs, Conditionals, and the step cap

**Files:** `packages/mcsm_flow/lib/src/exec/{node_instances.dart, instance.dart, executor.dart}`, `test/jumps_test.dart`.

**Behaviour** (REPORT-executor Q3, Q4):
- **Jump at status 1:** count++ and `NoteExecuted` itself. Then the target:
  - class 1: the first node named `jumpToName` in `host.dialog(jumpToDlg) ?? current dlg`;
  - class 2: walk `prev` from the Jump through nodes to the chain head (a child id), then that child's `parent`;
  - class 3: from the class-2 parent, follow `next` to the first Wait; the target is its `next`.

  A child lookup covers every node child and folder child.
- **Behaviour 1:** a null target → done. Obey (2) with an invisible target (a throw-away visibility check) → done. Else post jump (priority 500, the target and dlg, no pending) and stay running.
- **Behaviour 2:** the same null/obey rules. Else an organizer (flags 1|4) runs the target as a nested instance sharing the context, stepped at once. Each later update steps it inside the Jump's update. When it ends, the Jump is done. Nested runs fire no dialog begin/end callbacks and run no retire scripts.
- **Behaviour 3:** post return (priority 500) and stay running. On a later update, if the head command is its own return, the Jump consumes it and is done. Under a flag-4 executor the return releases the current node and ends that nested instance.
- **`JumpTo`:**
  1. retire the current node (Stop: an Exchange `stopAndKill`s; a Conditional or a jump-and-return Jump stops its nested run first, retiring the nested current node);
  2. make the target current (status 1, no visibility check);
  3. replace the pending deque.

  No end callback.
- **Conditional at status 1:** count++. The first case in child order that is visible and has a non-null link:
  1. fires the type-23 begin callback (the case id, instance 0, count 0);
  2. `NoteExecuted`s the case;
  3. runs the case chain in an organizer with flags 0, stepped at once.

  It stays running until that ends; no case → done.
- **The step cap:** a class-1 Jump back to its own chain's start node, with nothing blocking, loops. The 25th iteration warns and terminates the instance; the frame returns.

**Steps:**
- [ ] **Step 1: Write the failing tests** (`jumps_test`):
  - class 1 by name (first of two same-named nodes);
  - class 1 into another dlog via `jumpToDlg`, and back to the current dlg when that isn't loaded;
  - class 2 to the parent Choices node;
  - class 3 to the node after the parent's first Wait;
  - a null target → continue after the Jump;
  - Obey with a target hidden by a script → continue, and the visibility script ran once more for the throw-away check;
  - Ignore with an invisible target → the instance advances from the target along `next`;
  - jump-and-return: the nested chain plays an Exchange to its end, then the chain continues after the Jump. No dialog-end callback fires for the nested run;
  - a return inside a jump-and-return chain ends the nested run early;
  - a top-level return → a one-update no-op, then continue;
  - a Jump inside a Conditional case → the top-level jump retires the Conditional, and the case's running Exchange is `stopAndKill`ed;
  - a Conditional with no visible case continues;
  - the first visible case wins (the female/male case by visibility script);
  - the type-23 callback text has instance 0 and count 0;
  - the 25-step cap warns, terminates, and the next `update` has no instance.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** all `mcsm_flow` tests pass and analyze is clean.
- [ ] **Step 5: Commit** (`sp4c: jumps (classes 1–3, jump/return/jump+return, obey), nested organizers, Conditionals, the 25-step cap`).

### Task 8: Choices

**Files:** `packages/mcsm_flow/lib/src/exec/{choices.dart, manager.dart, node_instances.dart}`, `test/choices_test.dart`.

**Behaviour** (REPORT-executor Q1, Q10; REPORT-rules Q2):
- **Choices at status 1:**
  1. count++;
  2. release this node's registrations (their input ids leave the map);
  3. the visibility pass: a throw-away choice instance per child in child order, allocating input ids, then checking visibility, then releasing;
  4. register a new choice instance per visible child, allocating fresh ids. Every condition of the set is instantiated: an input gets `inputs[id] = false`, a time condition starts its timer;
  5. fire choices-available `(instanceId)` if any registered choice has an input condition;
  6. done.
- **The choice pass** (per instance, in `update`, before the executor): for each registered Choices node in registration order, test each choice's set in order (AND; empty = true). The first satisfied choice:
  1. fires type-22 begin `(choice id, 0, 0)`;
  2. `NoteExecuted`s the choice;
  3. sets the target: the first pre-choice child with a link that is visible becomes the target, with the choice link pending; otherwise the choice link is the target. Then each post-choice child with a link that is visible is pending, after the choice link. The pre and post children are `NoteExecuted` too;
  4. posts a jump (priority 500) with the pending list;
  5. unregisters that node's choices.

  Ruling: only the first satisfied choice per node.
- **`selectChoice(instance, id)`** sets `inputs[id] = true` only if a registered input of that instance has that id; otherwise a warning.
- **`choices(instance, {timed})`:**
  - Untimed: the registered choices with an input condition, in registration order.
  - Each entry has: `choiceId` (its first input's id); `objectId` (`"dlg_id: N"`); the dlg; the choice's own user props (`Choice Display Text`, `Choice Icon`) when set on the choice itself; and the first line's landb id, which 4d turns into text.
  - Timed: choices with a time condition plus `total`/`remaining` (−1 / 10000 when indefinite).
- **Removal** releases the instance's registrations.

**Steps:**
- [ ] **Step 1: Write the failing tests** (`choices_test`), on a hand-built copy of the `cs_treeHouse` first round:
  1. The Choices node finishes in the same step, and the chain continues to the idle Exchange and then the Wait.
  2. choices-available fires once, with the instance id.
  3. `choices()` lists 4 entries with ids n+4…n+7, where n is `state.nextInputId` before the step. The default choice has no display text.
  4. `selectChoice` with a wrong id → a warning and nothing else.
  5. `selectChoice(id of choice 1)` → the next `update`: the type-22 text, then the idle Exchange `stopAndKill`ed without an end callback, then the choice chain, then the post chain (Idle null, class-3 Jump), then the node after the Wait.
  6. With a pre-choice Idle: pre, choice, post, in order.
  7. A choice hidden by a script is not registered, but its throw-away ids are still consumed.
  8. A choice with no conditions is taken on the next update.
  9. The inputs map has no entries left after the pick and after instance removal.
  10. Timed `choices()` reports total/remaining for a class-1 time condition.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** all `mcsm_flow` tests pass and analyze is clean.
- [ ] **Step 5: Commit** (`sp4c: choices — registration with input ids, the choice pass (pre/choice/post), selectChoice, choices()`).

### Task 9: The treehouse dialog walks (slicedata)

**Files:** `packages/mcsm_flow/test/treehouse_data_test.dart` (tag `slicedata`), `test/support/treehouse_host.dart`.

**The host** (a `FakeHost` extension):
- reads chore lengths from the slice's `json/chore/*.chore.json` (`root.mLength`);
- frames at 1/30 s;
- answers `not PlayerChoice_IsFemale()` per run (male: true);
- holds properties seeded from the scene's logic values: `logic_game` `1 - Reuben Choice` = 0, the inventory keys, the objects' `Game Selectable` = false and the trapdoor's `Runtime: Visible` = false;
- implements `hasGameLogic` (logic_game);
- records every chore, idle, script and callback with its frame time.

**Steps:**
- [ ] **Step 1: Write the tests.**
  - **D1 opening** (default choices on timeout; the test calls `selectChoice` on the default choice's id when the idle Exchange's controller finishes, as `Dialog_ActivateDefaultChoice` does with `mbDelay`):
    - `run(flow, DlgStart.parse('cs_treeHouse'))` gives, in order: idle slot 1 blocker (style 1, time −1), Checkpoint script, `cs_treeHouse_1` @9900, the tutorial script, choices-available, `cs_treeHouse_6`, then on the pick `cs_treeHouse_5`, idle slot 1 null, `cs_treeHouse_7`, idle blocker02, …
    - The chore sequence equals SP3f's D1 event log (`chore_start` lines with priority 9900, from `/Volumes/external/mcsm-data/` if the baseline exists; else the listed sequence).
  - **Run A** (all defaults): reaches `cs_dragonCostume`, then `logic_freeWalk`:
    - `logic_game` `1 - Reuben Choice` stays 0;
    - the dragon Conditional falls through (no case for 0) to `_19`;
    - logic_freeWalk's Logic writes `Game Selectable` = true on the six objects and `Inventory - Sword Wooden` = 1;
    - its script starts;
    - the instance ends: idle group cleared, dialog-end callback.
  - **Run B** (choice 0 in round 2 → Reuben 1; choice 1 → 3, with the Female-Jesse Conditional's male case `_13`; the female variant `_19`): the dragon Conditional plays `_17` for 1 and `_18` for 3.
  - **`use_chestA` then `use_chestB`** (two `run`s on one manager and host):
    - the first run's Obey jump-and-return is skipped (the trapdoor start is hidden by its rule);
    - the second runs the nested trapdoor chain (`Runtime: Visible` = true and the nav-camera chores) before `use_chestB_1`.
  - **Every start node** (47) walks under defaults until it ends, or until no node progressed for 60 s of frames (an indefinite Wait, a pending choice, a montage struggle Wait):
    - no warnings other than the listed unsupported kinds (none in this dlog);
    - no exceptions;
    - every reached Exchange's chore exists in the slice.
- [ ] **Step 2: Run them;** fix the executor where the walk shows a fault, each fault with a unit test first in the owning test file.
- [ ] **Step 3: Commit** (`sp4c: the treehouse dialog walks under a fake host — D1 opening, runs A/B to logic_freeWalk, chests and trapdoor, every start node`).

### Task 10: Docs, status and spec

**Files:**
- `docs/formats/dialog-runtime.md` (completed with rules, choice ids, callbacks, visibility counts);
- `docs/formats/narrative.md` (open items closed, with links);
- `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md` (the 4c open questions answered; R4's "19 kinds" corrected to 16 serializable);
- `docs/memory/status-sp4c.md` (new);
- `CLAUDE.md` (index line).

- [ ] **Step 1:** Write them; every fact tagged.
- [ ] **Step 2:** All suites (`mcsm_flow`, `mcsm_convert`, `tools/mcsm` with gamedata, `mcsm_runtime` with slicedata, `mcsm_chore`) green; analyze clean.
- [ ] **Step 3: Commit** (`memory: SP4c done (flow format, converter, dialog executor)`).
