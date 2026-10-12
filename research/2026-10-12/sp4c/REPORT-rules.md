# SP4c research: rules, choice IDs, name lookup, runtime state, callback strings, visibility scripts (S1 GameApp.exe)

Saved by the session from the second researcher's returned report (2026-10-12).

**Evidence tags**
- `[EXE 0x…]` is an address in `full_text.asm`. `[LOCAL]` is our data. `[SRC]` is third-party reference.
- **PROVEN** means read in code. **INFERRED** means a strong reading that was not fully traced.
- The researcher's scratch dumps stayed in the session scratchpad.

**Hashing used throughout (PROVEN)** [EXE 0x64a620, tables 0xc47cb0 (CRC) and 0xc484b0 (lower-case map)]
- `Symbol(s)`: CRC-64, non-reflected, step `c = (c<<8) ^ T[(c>>56) ^ lower(byte)]`, init 0, no final xor.
- `Symbol::Concat(str)` [0x43a710] continues the same CRC from the current value.
- Checks: `"_*_**_TheEnd_**_*_"` → `988d0903f713877b`; `"Choice Display Text"` → `bf8120cd40f4b410` (matches the JSON).

---

## Q1. Rules

### Layouts (MetaMemberDescriptions, PROVEN)
- **Rule** [descs 0xdff7xx]:
  - +0x00: Game Logic PropertySet handle (not serialized);
  - `mName` +0x04;
  - `mRuntimePropName` +0x20;
  - `mAgentCategory` +0x3c;
  - `mFlags` +0x58;
  - +0x60: runtime-props handle;
  - `mConditions` +0x64, `mActions` +0xb0, `mElse` +0xfc.
- **LogicGroup** (0x4c bytes): `mOperator` +0, `mItems` +4 (Map<String, LogicItem>), `mLogicGroups` +0x18 (DCArray), `mGroupOperator` +0x28, `mType` +0x2c, `mName` +0x30.
- **LogicItem**: PropertySet base +0, `mName` +0x50, `mKeyNegateList` +0x6c, `mKeyComparisonList` +0x80, `mKeyActionList` +0x94.

### 1. LogicGroup evaluation (PROVEN)

**`Rule::TestConditions`** (0x845c40):
1. If the rule is inactive, return false (see 4).
2. Call `0x8534b0(mConditions, rule+0)`. That function:
   - returns false if the Game Logic handle at rule+0 doesn't resolve;
   - returns true if the group is empty (0x852170: no items and every nested group empty, recursively);
   - otherwise evaluates the group (0x853210).

**Group evaluation** (0x853210), starting with result = false:
- **If `mItems` is non-empty, only the items are evaluated.** Nested `mLogicGroups` are ignored entirely.
  - Items go in map order. Each item is evaluated with `item.Evaluate(handle, mOperator)`.
  - After each item: result true and `mOperator == 2` → return true. Result false and `mOperator == 1` → return false.
  - Otherwise continue. The result is the last item's result.
- **Otherwise the nested groups are evaluated** in array order, recursively through 0x853210, with the same early-exit rule using `mGroupOperator`.
- So operator **1 = AND** and **2 = OR**. Any other value never short-circuits, and the result is the last evaluated element's.
- A nested group that is empty evaluates to **false**. Only the top level gets the "empty means true" rule.

**Item order** is the serialized map order. The map is Map<String, LogicItem>, and its comparator was not traced (INFERRED byte-wise `std::less<String>`). JSON order = file order = map order, so iterate in file order.

### 2. LogicItem evaluation (0x852c80, PROVEN)

**Keys**
- The keys are the item's **own** PropertySet keys only (GetKeys with includeParents = 0 [0x429a30]).
- They are iterated in a Set<Symbol> in **ascending unsigned 64-bit CRC** order [comparator 0x4304c0].

**Agent lookup**, per key:
- If `mName == "Game Logic"` (exact, case-sensitive String compare; global 0xdd6458 set at 0xc07170), the props are the rule's +0 handle.
- Otherwise `Agent::Find(Symbol(mName))` [0x4ec9d0] looks the name up in the global agent tree 0xd894d4, which covers all loaded scenes. The lookup is case-insensitive through the Symbol. The props used are `agent+0x58` (mhAgentProps).
- The +0 handle is the Game Logic PropertySet captured when the dlg loaded (see 4).

**Value read**
- agentType = the key's type and agentVal = the key's value. Both searches cover the agent's own keys, then its parents depth-first in list order [0x42b490 flags 4, 0x42b3a0 recursion].
- itemVal is the item's own value.
- **The item's type is ignored. The agent's type is used for both values**, so a type mismatch reinterprets the item's bytes (INFERRED edge).

**Missing agent or key**
- Agent not found: that key is skipped and the result is unchanged. The result starts false, so an item whose agent is missing is false.
- Key absent from the agent and its parents: the item returns **false immediately**, whatever the operator.

**Comparison code** (`mKeyComparisonList[key]`, missing = 0):

| Code | Meaning | Negated becomes |
|---|---|---|
| 0 | equal: Equivalence op 9 (`agentType.Equivalence(itemVal, agentVal)`; the default is memberwise/memcmp [0x62fb00]) | not equal |
| 1 | agent < item | 4 |
| 2 | agent > item | 3 |
| 3 | agent ≤ item | 2 |
| 4 | agent ≥ item | 1 |

- Codes 1–4 use the Comparison op 41 with this = agentVal and other = itemVal. Its result bytes are [eq, gt, lt]; the int32 version is 0x9222c0 (signed), float is 0x922400 (NaN gives all false). Switch table 0x8531f0, negation table 0x8531e0.
- Any other code is false, whether negated or not.
- `mKeyNegateList[key] == true` gives `!equal` for code 0, or the swapped code for 1–4.
- Op 41 is registered for int8, uint8, int16, uint16, int32, uint32, float and double [0x922500–0x9228c0]. Other types (bool, String, Symbol) get the default, which logs "Need to implement MetaOperation_Comparison" and returns false (INFERRED: no other registration for them).

**Combining keys within an item** uses the **group's `mOperator`**, with the same early exit: true + op 2, or false + op 1. Otherwise the result is the last key's. An item with no keys is false.

### 3. Actions (`LogicGroup` perform 0x852b70 → `LogicItem` perform 0x852330, PROVEN)
- **Group:** result = true. If there are items, every item is performed (no operator, no early exit), ANDing the results. Otherwise every nested group is performed. With items present, nested groups are ignored. An empty group returns true.
- **Item, for each own key** (ascending CRC):
  1. Resolve the props as in 2. If the agent is missing, result = false and skip the key.
  2. agentVal = the key's value (own keys, then parents). If it is absent, result = false and skip the key; **no key is created**.
  3. **The item's type is used.** `mKeyActionList[key]` (missing = 0):
     - 0: new = itemVal;
     - 1: new = agent + item;
     - 2: new = agent − item. (Arithmetic op 42: int32 at 0x9217f0, float at 0x921ae0. Modes 0 add, 1 sub, 2 mul, 3 max, 4 min; only 0 and 1 are reachable.)
     - ≥ 3: the source is null (undefined; INFERRED crash). Never use it.
  4. If `Equivalence(agentVal, new)` → no write.
  5. Otherwise find the key with GetKeyInfo flags 2 [0x42b150] and write through `KeyInfo::SetValue` [0x42d160].
     - Own key: overwritten.
     - Key only in a parent: a local key is created in the agent's own set, unless the +0x4c redirect link exists (INFERRED null for agents). The parent .prop is never modified.
- **Callbacks:** 0x42d160 is the same setter the Lua `PropertySet` binding reaches [0x748450 → 0x51b190 → 0x51a240 → 0x42d160]. It also no-ops when old == new. So key callbacks fire exactly as for a Lua write (PROVEN same path; callback timing itself not traced).

### 4. Flags, runtime props, names
**`mFlags`**
- The ctor sets 3 [0x8464eb].
- Bits 0x1, 0x2 and 0x4 are **never read** by Test, Perform, Else, Execute or serialize (INFERRED editor-only). So 3 versus 5 has no runtime effect.
- **0x20 = execute once:** after a Perform or Else that **returned true**, `SetInactive` [0x845b10] runs.
- **0x40:** on load, skip binding the runtime props. rule+0x60 stays null and the rule is always active.

**Load** (Rule serialize-in 0x846010), unless 0x40 is set:
- rule+0x60 = the named runtime PropertySet `GetOrCreateRuntimeProps(Symbol(mRuntimePropName))` [0x55d910].
- If it has no `"Inactive"` key, a bool false is added.
- Always: rule+0 = the current Game Logic props handle (global 0xdf8890, set by `GameLogicSetAgent` = agent+0x58 [0x5667f0]), and it is pushed into "Game Logic" items as their parent [0x8536b0].
- **The rule keeps the handle captured when the dlg was loaded.**

**Active** = `!runtimeProps["Inactive"]`, read with parents [0x845ba0].
- An inactive rule makes Test return false and Perform/Else return true without doing anything.
- `"template:  "` (two trailing spaces) and `"env_forestTreehouse:  "` are **shared** sets for every rule with that name. In the treehouse nothing has 0x20, so all rules are always active.
- Edge: one 0x20 rule firing would deactivate every rule that shares its runtime-prop name.

**Other fields**
- `mName` is only copied into a compiled-out log.
- `mAgentCategory`, `LogicGroup.mType`/`mName` and the mItems map key are not read by any of these paths. The item's agent comes from `item.mName`.

**Logic node versus visibility versus Wait:** all call the same `Rule::TestConditions` with no dialog context [0x970131, 0x9e2ff8, 0x9c69e4]. They are identical.
- Visibility runs the Rule test only when `DlgVisibilityConditions.mFlags & 1` [0x7bae80 called with 0].
- `RuleTestCondition` → Test → pushboolean.
- `RuleExecute` → Test ? Perform : Else.
- `RulesExecute` goes through Rules 0x9c91e0.

### 5. Logic node (0x970020, PROVEN)
- Every update runs the vis prologue (Q9), then pre-update.
- **Run mode 1, status 1:** count++ (0x7d1760), status = 3, then `TestConditions ? PerformActions : PerformElse`, **all in one step**. Results are ignored.
- Mode 3 at status 1: count++ and status 3, no rule.
- Mode 2: status 3, no count.

## Q2. Choice IDs and `DlgGetChoices`
**Allocation (PROVEN)**
- `DlgConditionInstanceInput` ctor [0x9c6e20]: id = the global UID generator 0xdd8e60 `next++` [0x52f7b0].
  - The generator is initialized to 1 at static init [0xc0abc0 → 0x52f6f0].
  - It wraps to 1 at INT_MAX with a log. It is never otherwise reset.
- The id is stored at instance+0x10, and `inputMap[id] = false` is set in the global map<int, bool> 0xdd8e6c.
- The dtor [0x9c6f10] erases the map entry.
- The counter is **process-global**, not per instance or dialog. IDs are not reused while the process runs.

**When ids are consumed**
- Every `DlgConditionSetInstance` ctor [0x9c6710] instantiates **all** its conditions (`cond.vfunc[1]`, then enable).
- `DlgChoiceInstance` [0x7be6c0] derives from it.
- In the Choices update [0x7c11d0], two passes consume ids:
  1. The visibility collection 0x7beb80 creates a throw-away DlgChoiceInstance per `mChoices` child (+0xe0) in child order. The path is `vfunc[8]` 0x7bef50 → `DlgChoice` CreateInstance 0x53b870 → 0x7be6c0. These are released.
  2. Registration 0x7c0990 creates a **new** DlgChoiceInstance per visible choice [0x7c0efb].
- **Treehouse first Choices** (4 visible, one input each): the registered "Choice ID"s are **n+4, n+5, n+6, n+7** in child order, where n is the generator's value at the start of that Choices update.
  - The absolute n depends on everything earlier in the process and cannot be fixed statically.
  - INFERRED: nothing between the two passes creates input instances.
- Lua only round-trips the value. GameDialog passes `choice["Choice ID"]` to `DlgSelectChoice` [LOCAL].

**Lua type:** `lua_pushinteger(id)`, a Lua number [0x70c340].
- `DlgSelectChoice(inst, id)` truncates both arguments (`_ftol2`).
- It sets `inputMap[id] = true` only if one of the instance's registered input choices has that id; otherwise it logs and does nothing. It returns nothing.

**DlgGetChoices(inst [, timed]) fields**
- It returns a 1-based array of tables.
- Order: the instance's registered choices (0x7c0550), which means registration order = child order. Entries without an input condition are skipped and numbering stays contiguous.

| Field | Value |
|---|---|
| `"Choice ID"` | number (input id) |
| `"Choice Object ID"` | **string `"dlg_id: " + ui64 decimal(DlgChoice DlgObjID)`** [0x513850: prefix global 0xdd58cc = `"dlg_id: "` set at 0xc04440; `_ui64toa` base 10] |
| `"First Line"` | string: the first line of the choice's chain (0x7bf3f0, after two global find/replace passes 0x64a840) |
| `"Dlog"` | the dlg handle pushed as a script object [0x735a30/0x4f1410] |

- Then every key of the choice instance's prop set (+0x80) is added. It is filled at registration by a `DlgVisitorPropCollector` and should only hold keys from `module_dlg_choice_presentation.prop` [0x545be0]:
  - `"Choice Display Text"` (LanguageResProxy → MetaOp 23 ToString → Lua string, INFERRED the localized text [0x55a630]);
  - `"Choice Icon"` (`Handle<T3Texture>`).
- It is only present when set on the choice itself. The default choice has none, so Lua shows "…" [LOCAL GameDialog GetChoiceText].
- **Timed** (`timed == true`): only choices with a Time condition are returned, plus `"Total"` and `"Remaining"` as numbers.
- **"First Line" side effect:** it builds a DlgContext, which **consumes an instance id** (Q8).

## Q3. Name lookup and `DlgRun`
**Name map** (Dlg+0x40; hash map with 11 buckets, Symbol → DCArray<DlgNode*>) (PROVEN)
- Filled only by `Dlg::RegisterNode` [0x5456f0]. That is called for **every DlgNode**, all types, in file (`mNodes`) order while the dlg is serialized in [0x5464e0 → 0x546918].
- The key is the node's `mName` Symbol (+0xd0) as stored, i.e. the CRC64 of the lower-cased authored name. Zero or empty names are inserted too, which is harmless.
- The id map (+0x60) is filled at the same time.
- Folders and DlgChild objects (choices, cases) are **not** in the name map; children go in +0x80.
- Each key's list is in file order. `FindNodeByName` [0x5436a0] returns **list[0]** and warns once when the list has more than one entry.

**DlgRun(dlg, node)** [0x70d0c0]
- Only arguments 1 and 2 are read, then `settop(0)`. Extra arguments are ignored.
- **arg1** → `Handle<Dlg>` [0x716d50] (resource name string or handle; INFERRED).
- **arg2** [0x517d50]:
  - string or number → `tostring`;
  - begins (case-sensitive) with `"dlg_id: "` → strip it and parse a base-10 u64 → DlgObjID;
  - a 38-character GUID string `{…-…}` → neither id nor name, so -1;
  - otherwise `Symbol(str)`, which is a case-insensitive name;
  - a Symbol userdata → that Symbol.
- **Resolution** [0x70a3f0]:
  - with a name: name map → first node; otherwise a child by name (0x5420f0);
  - otherwise, with a non-null id: id map → node; otherwise a child by id (0x543dc0).
- A node of **any type** starts the run (no Start-type check). A child takes another run path (0x7ca740).
- **Not found:** returns **-1**. No instance, no callbacks.
- **Found:** builds `DlgContext(dlg, mode 1)` (allocates the id, Q8), then `Run(ctx, nodeId, runNow = 0)` [0x7ca2b0], then `lua_pushinteger(instanceId)`.

## Q4. Execution counts and died flags (all in the context runtime PropertySet = `all_dlg_state.prop`)
**Which set (PROVEN)**
- Every `DlgContext(dlg, mode, gen = null, props = null)` [0x7d0bc0] takes the global `all_dlg_state.prop` named runtime set [0x55a720 → 0x55d910].
- That covers DlgRun, the evaluation bindings and nested runs (they copy it).

**Execution counts**
- Stored as **one** key, `Symbol("id_execution_count_map")` [string set at 0xc0e710].
- Its value is a `Map<DlgObjID, int, DlgObjIDLess>` [RTTI 0xdacf40], created on first use [0x7d1640].
- Increment [0x7d1760]: find the node DlgObjID; `++`, or insert 1.
- The read [0x7d16f0/0x7d1820] returns 0 when absent.
- It is keyed by node id only, so it is global across dlgs and instances.

**Died flags**
- Key = `Symbol(crc64_continue(init = owner's DlgObjID, "vis died off"))` [0x7c58f0, 0x43a710].
- It is registered per vis-owner as state code 0x100: node data+0x2c [0x7bdcd0] or child+0x3c [0x7bd8ee].
- The value is a bool.
  - Write: `SetKeyValue<bool>(key, true, create)` [0x9e2c60].
  - Read: `ExistsKey` (with parents) [0x9e2d10], then `GetKeyValue<bool>` [0x9e2bb0].
- Example: the treehouse checkpoint Script `ec2ba0a3c3d23870` has key `0xc4d63e5973146fba`.

**Lifetime**
- Both persist for the whole process, across instances and scenes.
- The only clear is `DlgClearRuntimeState()` [0x709cc0 → 0x55ab80: ClearKeys on all_dlg_state], which no Ep101 Lua calls [LOCAL grep].
- Save and load of this set is INFERRED (not traced).

## Q5. The null DlgObjID (PROVEN)
- `DlgObjID::msNULL` is set by a static initializer [0xc10900]: `Symbol("_*_**_TheEnd_**_*_")` → globals 0xe02a38/0xe02a3c = **`988d0903f713877b`** (CRC verified).
- Explicit null tests compare both dwords with these globals. Examples: 0x70a4d5 in the DlgRun resolver, 0x542412, 0x4377aa, and the `mPrev` getter 0x638958 returns `&msNULL`.
- The executor's link following is an id-map lookup [0x5424d0]. A null id (or any unknown id) finds no node, which means "no link" or end of chain.

## Q6. Node callback string and callback registries
**Node callback text** [0x7d2e90, then DoString], PROVEN:
```
<fn>("<Dlg::mName>", "dlg_id: <ui64 decimal node id>", <itoa instId>, <itoa count>);
```
- Exact separators:
  - `fn` + `("`;
  - the dlg name (Dlg+0xa0, which is `mName`, e.g. `"env_forestTreehouse.dlog"` with the extension [LOCAL]);
  - `", "` then `"dlg_id: "` then the `_ui64toa` digits;
  - `", ` then the instance id;
  - `, ` then the count;
  - `);`.
- No escaping. Both integers are signed decimal.
- **Correction:** the node id argument is the string `"dlg_id: N"`, not a bare decimal.

**Type map** [0x437c10] (names compared case-insensitively):

| Name | Id | Name | Id | Name | Id |
|---|---|---|---|---|---|
| choices | 1 | logic | 8 | wait | 13 |
| conditional | 2 | script | 9 | notes | 14 |
| chore | 3 | sequence | 10 | cancel choices | 15 |
| exchange | 4 | start | 11 | parallel | 16 |
| exit | 5 | text | 12 | marker | 17 |
| idle | 6 | | | storyboard | 18 |
| jump | 7 | | | all | 21 |
| | | | | choices child | 22 |
| | | | | conditional child | 23 |

- Any other name maps to 20.

**`DlgSetCallbackNodeBegin/End(fnName, typeName)`** [0x70af80, 0x70b360]
- Map: begin 0xdd671c, end 0xdd6730. Unknown type (20) → silently ignored.
- **One function name per type; a new call replaces the old** [0x7d32e0].
- Dispatch [0x7d3100, 0x7d31a0]: the type's function, then the "all" (21) function unless the type is 22 or 23.
- A nil name stores `""`, which yields a chunk that fails to compile, so it never runs.

**`DlgAddCallbackDialogBegin/DialogEnd/ChoicesAvailable(fnName)`** [0x70ac80, 0x70ae00, 0x70a980]; lists 0xdd6710, 0xdd6714, 0xdd6708
- The function is resolved **at registration** with `lua_getglobal(name)` + `luaL_ref` [0x4428d0].
- A nil global gives ref -1, so it is never called. Redefining the global later has no effect.
- **Appended** to a circular list with no duplicate check [0x6326a0].
- Called in **insertion order** [0x6323c0]. Each call runs as a new ScriptThread with one argument: **the instance id as a Lua number** (int32 pushed with `lua_pushinteger`) [0x55aaa0, 0x55b000, 0x7c11a6].
- Dialog-begin fires only for run mode 1.
- No removal binding exists. Both GameDialog and Reticle add choices-available handlers [LOCAL].

## Q7. Visibility script [0x9e3044–0x9e35c3], PROVEN
1. S = copy of `mScriptVisCond`, trimmed of `" \t\r\n"` at both ends [0x434370]. If S is empty, there is no script step.
2. If S does **not** contain `"return "` anywhere (case-sensitive find, trailing space included) [0x436db0], S = `"return " + S + "\n"`. Otherwise S runs unchanged.
3. **DoString(S)** [0x517390]:
   - The state is the current Lua thread (0xdd3d34) if one is running, else the main state.
   - The source is loaded with `lua_load`; **chunk name = S itself** (luaL_loadstring semantics) [0xa0ebf0].
   - It runs as a ScriptThread resumed immediately. All return values, or the yielded values if it yields, are moved back [0x512220].
   - Each value is converted [0x516d70]: string/number → `lua_tolstring`; anything else → `luaL_tolstring` (nil → "nil", bool → "true"/"false", tables "table: …", `__tostring` honoured).
4. **Hidden if ANY result equals "false" or "nil" case-insensitively** [0x434030]. This is not just the first result, so `return true, nil` is hidden.
5. Failure cases:
   - Compile failure: the result list is `["FAILED"]`, so **visible**.
   - Runtime error: no results, so **visible** (logged as "ScriptError").
   - No return values: **visible**.
6. The script always runs, whatever the earlier steps returned.

## Q8. Instance ids and `DlgStop`/`DlgWait`/`DlgIsRunning` (PROVEN)
**Instance ids**
- Instance id = `DlgManager+0x28` generator `next++`. It starts at 1 in the DlgManager ctor [0x55a8b8] and wraps at INT_MAX.
- It is consumed by **every** `DlgContext` built through 0x7d0bc0 without an explicit generator:
  - DlgRun and DlgRunAndWait;
  - **DlgIsObjVisible**;
  - DlgEvaluateToNode (and its MultiType variant), DlgCollectNodesOfType, DlgNodeGetChildNodes;
  - DlgChoice/ObjectLeadsToUnplayedNode, DlgChoicesGetDisplayProps;
  - **DlgGetChoices' "First Line"**;
  - internal callers 0x6866a0, 0x7b4220, 0x7baad0, 0x9ba7c0.
- Nested runs copy the parent's id [0x7d0a40].
- So successive DlgRun ids are increasing but **not consecutive**. `Dialog_Run` calls DlgIsObjVisible first, so it uses k and DlgRun gets k+1.
- DlgRun returns a number, or -1 when the node isn't found.

**Other bindings**
- **DlgStop(id [, flag = true])** [0x709b40]: id truncated, then the manager's stop(id, 1, flag).
- **DlgWait(id)** [0x709e40]: if the instance exists, the calling thread waits for it [0x6f73c0]; otherwise it returns at once.
- **DlgIsRunning(id)** [0x709ee0]: pushes a boolean.
- **DlgStopAfterNodeCompletes(id [, bool])**, **DlgPause(id)**, **DlgResume(id)**: same id handling.

## Q9. Visibility evaluation count (PROVEN): no cache
`IsVisible` (vfunc[1] = 0x9e2ea0) has no cached result. The only per-instance state is the died flag (+4), refreshed from the store on every call. It is evaluated:
1. in `advance`'s look-ahead on the fresh instance [0x7ce83c];
2. again on the **same** instance at status 1 in `Update` [0x7cec17];
3. **in every node kind's update prologue on every update call** (`if (nodeData && !IsVisible(...)) skip lazy-init`):
   - Exchange 0x96e14d, Script 0x970946, Wait 0x976eb7, Jump 0x96f906, Idle 0x96ed86, Choices 0x7c1258, Logic 0x9700a4, Conditional 0x967555.
   - This includes every frame a node stays at status 2.

**Totals**
- A node reached by `advance` runs ≥ 3 times in its first step.
- A node reached by JumpTo or a pending pop runs ≥ 2.
- The Jump Obey pre-check adds 1 more (throw-away instance).
- Treehouse vis scripts are pure, so this is harmless there. The Dart executor must still run them the same number of times to be faithful to side effects.

## Q10. Skipped nodes in `advance` (PROVEN) [0x7ce5ab–0x7ce86d]
- `NoteExecuted` runs **only for the node being left**, and only in run mode 1.
- Nodes skipped during the `mNext` walk are created, found invisible, and released [0x7ce857]. They get **no NoteExecuted, no count, and no callbacks**.
- A node made current by JumpTo or a pending pop that is invisible at status 1 goes through `advance` with itself as the node being left [0x7cec68]. It **is** NoteExecuted (diesOff), but still gets no count.

---

## Corrections to the earlier reports
1. Node callbacks pass the node id as `"dlg_id: <decimal>"` and the dlg as `Dlg::mName` (with ".dlog").
2. A vis script hides the node when **any** result is "false" or "nil" (case-insensitive), not only the first.
3. The vis Rule/script is not evaluated once: it runs in every update prologue (Q9).
4. Instance ids are a shared counter consumed by many bindings (Q8).
5. The type map adds `cancel choices` = 15; unknown names = 20.

## Implementation checklist (Dart)
**Rules**
- [ ] `test(rule)`: inactive → false. Game Logic store missing → false. Empty conditions (deep) → true. Otherwise `evalGroup`.
- [ ] `evalGroup`: if there are items, use items only (op 1 AND, 2 OR, other = last). Otherwise use nested groups with `groupOp`. Start at false.
- [ ] `evalItem(op)`: iterate own keys in ascending u64 CRC order.
  - Agent = "Game Logic" ? gameLogicStore : global agent by `Symbol(mName)`.
  - Agent missing → skip the key.
  - Key missing (own + parents depth-first) → return false.
  - Compare with the agent's type: code 0 equal; 1 <, 2 >, 3 ≤, 4 ≥ (agent vs item; numeric types only, else false). Negate: 0 → !=, 1↔4, 2↔3. Other codes → false.
  - Combine keys with the group op. No keys → false.
- [ ] `perform(group)`: items (all, no short-circuit), else nested groups.
  - Per key: agent missing or key missing → skip, no create.
  - New value: action 0 = item value, 1 = agent + item, 2 = agent − item, computed in the item's type.
  - Skip if equal. Otherwise write to the agent's **own** PropertySet (override), firing the normal key callbacks.
- [ ] `Rule.flags & 0x20`: after a successful perform, set the shared runtime set `[mRuntimePropName]["Inactive"] = true`. Ignore bits 1, 2 and 4.
- [ ] Logic node: at status 1, count++, status 3, `test ? perform : else`, all in the same step.

**Choices**
- [ ] Global `inputIdCounter` starting at 1 (process). +1 per Input-condition instance: the vis-check DlgChoiceInstances and again at registration.
- [ ] `DlgGetChoices` entries: ID number, `"dlg_id: N"` object id, First Line, Dlog, and Display Text/Icon only when set on the choice.

**Name map and DlgRun**
- [ ] Name map: every node, keyed by its `mName` CRC, in file order; lookup = first.
- [ ] `DlgRun(dlg, node)`: `"dlg_id: N"` → id; otherwise `Symbol(lowercase)` → name (node, then child). Return the instance id or -1.
- [ ] Instance ids: one counter starting at 1, bumped by every context-creating binding (DlgIsObjVisible, DlgEvaluateToNode, First Line, DlgRun, …).

**Runtime state**
- [ ] Global `all_dlg_state`:
  - `"id_execution_count_map"`: Map<DlgObjID, int>;
  - died keys `crc64(init = objId, "vis died off")` → bool;
  - cleared only by `DlgClearRuntimeState`.
- [ ] Null DlgObjID = `0x988d0903f713877b`. Unknown or null link = no node.

**Callbacks**
- [ ] Node callback string exactly as in Q6. One function per type (replace). Dispatch type, then "all" (except 22/23).
- [ ] Dialog callbacks: append-only list, functions resolved at registration time, insertion order, argument = instance id.

**Visibility**
- [ ] Vis script: trim; prefix `"return "` + suffix `"\n"` unless the text contains `"return "`.
- [ ] Hidden iff any result stringifies case-insensitively to "false" or "nil". Compile or runtime errors → visible.
- [ ] Evaluate visibility at advance look-ahead, at the status-1 check, and in each update prologue (every frame while running).
- [ ] advance: NoteExecuted only for the node being left. Skipped nodes get nothing.

## Open
1. `Map<String, LogicItem>` comparator (assumed byte-wise; file order is safe). Exact equality semantics for String, Handle and float (whether float has its own op 9 or uses a bitwise compare).
2. PropertySet +0x4c (the write-redirect link used by GetKeyInfo flags 2): assumed null for agents. Callback timing inside `KeyInfo::SetValue` (0x42ca00) is not traced.
3. That registration creates no other input-condition instances between the two Choices passes (the "+4" offset). The absolute choice-id values depend on process history.
4. `DlgVisitorPropCollector`'s exact key filter (presentation-module keys only, own values only) is inferred from 0x545be0 and the default-choice behaviour. The content of LanguageResProxy ToString and the two "First Line" replace strings (0xe1d4a4–0xe1d4f8) are not identified.
5. Whether `all_dlg_state.prop` and the rule runtime sets are saved and loaded with the game.
6. The 0x7d0520 check inside `advance`'s walk (compared with [0xc56ab0], likely chain-context) is not traced. GUID-string start arguments to DlgRun (assumed to return -1).
7. One more op-41 registration at 0x66d5d1 is for an unidentified class.
