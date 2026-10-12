# REPORT-container: ContainerMetaTable and ContainerIteratorMetaTable (S1 GameApp.exe)

Scope: what Lua can see of container values (DCArray, List, Set, Map) pushed by `PropertyGet`, `ContainerGetElement` and the rest. All addresses are GameApp.exe VAs. Scratch notes are in `…/scratchpad/4d-container/` (`vt.py` is an RTTI vtable finder).

## 0. Representation and setup

- **Registration** at ScriptManager init 0x51cd82–0x51cece [PROVEN]:
  - The names come from String globals 0xdf5600 and 0xdf561c (copied from 0xc3d6f0 and 0xc3d704 at 0xc0b840 and 0xc0b900).
  - **ContainerMetaTable** has exactly three fields: `__index` = 0x51ab80, `__newindex` = 0x516850, `__tostring` = 0x516370. Its registry ref is kept in [0xd892c4].
  - **ContainerIteratorMetaTable** has exactly one field: `__gc` = 0x512410. Its ref is kept in [0xd892c8].
- **Missing metamethods** [PROVEN, by their absence]: there is no `__len`, `__eq`, `__call`, `__concat`, `__lt`/`__le`, `__pairs`, `__ipairs` or `__gc` on the container metatable. So, with stock Lua 5.2 semantics:
  - `#c` is 0.
  - `pairs(c)` yields only `"__ScriptObject", <userdata>`.
  - `ipairs(c)` yields nothing, because it uses rawgeti.
  - `c1 == c2` is raw table identity.
- **Which tables get the metatable:** SO_CreateLuaTable 0x4f13ad–0x4f13be gives ContainerMetaTable to every ScriptObject whose MCD is MCD_ContainerInterface (0x40fbf0) [PROVEN]. A HOI table that holds a container gets ScriptObjectMetaTable instead.
- **Push** (PushTypedValue 0x51938e–0x519420, MCD flag 0x100) [PROVEN]:
  1. The value is cast to `ContainerInterface*` (0x439220).
  2. An SO is created with MCD_ContainerInterface (0x51eac0 → 0x5129f0).
  3. The table is pushed (0x4f1410).
  4. SO_MakeGarbageCollected (0x4f0f80) sets the `__ScriptObject` userdata's metatable to the GC metatable [0xd892d0] (its `__gc` 0x512370 deletes the SO). It also erases the cache entry [0x4f1013–0x4f1019] and unrefs the registry ref [0x4f102d–0x4f1044].
  - Result: **every read creates a new table**, so two reads are never `==`.
  - The SO points at the container **in place**, with no copy. Mutations through `c:insert` therefore change the property's live value [INFERRED from the cast-to-pointer path; PatchManager's PropertyCreate → PropertyGet → insert → Save pattern relies on it]. If the key lives only in a parent set, the parent's container is the one mutated [INFERRED].
- **No property callbacks** [PROVEN for 0x51a6f0 + 0x6f8f80]: the insert path only calls container vfuncs, conversions and error stubs. It never calls PropKeyChanged, so `c:insert` fires no key callbacks.

**ContainerInterface vtable** (base 0xc31244; slots confirmed against the concrete vtables below):

| Slot | Meaning |
|---|---|
| +0x04 | element MCD |
| +0x08 | GetSize |
| +0x10 | GetElement(i) → ptr |
| +0x14 | CreateIterator |
| +0x18 | IterBegin(state) |
| +0x1c | IterIsEnd |
| +0x20 | IterAdvance |
| +0x28 | IterValue |
| +0x2c | IterKey |
| +0x30 | IsKeyed (base: false) |
| +0x34 | GetKey(i) → **raw pointer to the key object** (base: NULL) |
| +0x38 | key MCD (base: NULL) |
| +0x4c | AddElement(i, key*, value*, valueMCD) |
| +0x50 | SetElement(i, key*, value*, valueMCD) |

Concrete vtables used:

| Type | Vtable |
|---|---|
| DCArray\<String\> | 0xc2c684 |
| DCArray\<PropertySet\> | 0xc5b16c |
| List\<String\> | 0xc539fc |
| List\<Ptr\<PropertySet\>\> | 0xc2d90c |
| Set\<String\> | 0xc2dac4 |
| Set\<Symbol\> | 0xc2c94c |
| Map\<String,int\> | 0xc2c354 |
| Map\<String,PropertySet\> | 0xc4171c |
| Map\<Symbol,bool\> | 0xc445bc |
| Map\<int,String\> | 0xc2dcdc |

Only Map is keyed: +0x30 = 0x894280 (`mov al,1`). DCArray, List and Set use 0xa05c40 (false).

## 1. Metamethods

| Metatable | Metamethod | Behaviour |
|---|---|---|
| Container | `__index` 0x51ab80 | Method names, then key or positional lookup (§2) [PROVEN] |
| Container | `__newindex` 0x516850 | Calls the caller-location stub 0x514bd0 (returns ""), then returns 0. It is a **silent no-op**, nothing is stored and no rawset happens [PROVEN] |
| Container | `__tostring` 0x516370 | Looks up MetaOp 0x18 on the SO's MCD (MCD_ContainerInterface). That MCD registers only ops 0x12, 0x13, 0x1c and 0xf (0x40f610), and 0x43a500 adds none. So the default 0x6f82b0 is used, and the result is the string **`"T3 Object"` including the double quotes** (quote char at 0xc30e40). If the SO has a NULL object → `"unknown script object"` with quotes. Not a ScriptObject table → returns 0 values [PROVEN] |
| ContainerIterator | `__gc` 0x512410 | `state = *ud`; calls `state.dtor(state.data)` if set, then frees `state` to pool 0xdd3f38 [PROVEN]. The userdata exists only as upvalue 2 of the step closure, so Lua cannot reach it (except through `debug`) |

## 2. `c[k]` (`__index` 0x51ab80) [PROVEN unless tagged]

1. `LuaToScriptObject(arg1)`:
   - If it is not a container SO (SO.MCD ≠ MCD_ContainerInterface) → **return 0 values** (nil) [0x51aff5].
   - If SO.obj is NULL → **return 1 without pushing**, so Lua returns the key itself [0x51af44]. This is a quirk for dead containers.
2. A String `key` is built **only when `lua_type(2) == LUA_TSTRING`**, cut at the first NUL [0x51ac18–0x51ad16]. Numbers, booleans, tables and Symbols leave `key = ""`.
3. **Method names** are checked first, with exact case-sensitive compares (`memcmp` 0x402ba0 plus a length check):
   - `"size"` → light C function 0x516780
   - `"insert"` → 0x51a6f0
   - `"iterator"` → 0x51aa40
   - These win over a Map entry with the same name.
   - They have 0 upvalues, so `c.size == d.size`.
4. If `key ≠ ""` (compared with String::EmptyString 0xd89320, which is static-initialised empty and never written) **and** the container is keyed (+0x30):
   - Linear search over i in [0, size): GetKey(i) (+0x34) is treated as a `String*` and compared with `String::compare(0, len, key)` 0x402c50 → **exact, case-sensitive**.
   - Hit → push element i.
   - Miss → **nil**. A numeric-looking string never falls through to the index path.
5. Otherwise, the **positional path** [0x51af60]:
   - `i = __ftol2_sse(lua_tonumberx(L,2))` (0xb50580, `cvttsd2si`) → truncates toward zero; NaN or out of range → INT_MIN.
   - Non-convertible values (booleans, tables, Symbol userdata, "", "foo") give tonumberx = 0 → **i = 0**.
   - `i == −1` → nil. `i ≥ size` (signed) → nil.
   - Else `p = GetElement(i)`: NULL → nil; else `PushTypedValue(p, elementMCD)`.
6. What gets pushed, using the REPORT-engine Q4 rules:
   - String → Lua string; numbers, bools, Vector3 and so on as usual.
   - A nested container → **a new container table on every read**.
   - An embedded PropertySet → its handle table. PropertySet::GetHandle 0x428f20 makes an anonymous handle when the set has none [INFERRED].
   - Handle\<T\> → the HOI table (it loads).

Consequences:

- **Indices are 0-based** on every container. On Map and Set they are positions in sorted order, and the element (value) comes back, not the key.
- **Map\<int,…\>**: `m[5]` is the 6th entry by position, **not key 5**.
- **Symbol keys never look up by key**: `m[sym]` → element 0.
- On a Map, `m[""]` → the first value, not the value stored under key "".
- On DCArray, List and Set:
  - `c.foo`, `c.remove`, `c[true]` → element 0 (nil if empty).
  - `c["3"]` → element 3.
  - A Set is never a membership test through indexing.
- **Negative i < −1** (also NaN and huge values → INT_MIN):
  - Map, Set, List: the GetElement walk starts at begin and loops while i > 0 (Map 0x87d410, Set 0x5d7050, List 0x4c6db0), so the result is **element 0**.
  - DCArray: GetElement 0x4093f0 is `&data[i]` with no bounds check → **out-of-bounds read (UB)**.
- **String keys on a Map whose key is not a String** (Map\<Symbol,…\> GetKey 0x4cbbd0 returns `&node.key` at +0x10; Map\<int,…\> likewise): the raw key is compared as a `std::string` → **UB, garbage compare** [INFERRED outcome; code PROVEN].

## 3. `c[k] = v`

Every container and every key is a **silent no-op** (§1). Nothing is converted or stored, and there is no error. Scripts can only change containers through `c:insert` or the global `ContainerSetElement`, `ContainerInsertElement`, `ContainerRemoveElement` and `ContainerClear`. [PROVEN]

## 4. `c:size()` (0x516780)

- `lua_pushinteger(GetSize())` [PROVEN].
- SO.obj NULL → nil.
- Self not a container (for example `c.size()` with no self) → no values.
- Self can be any container table: `c.size(d)` gives d's size.

## 5. `c:insert(...)` (0x51a6f0 → helper 0x6f8f80(L, cont=1, index=−1, value, key))

**Argument mapping** [PROVEN, 0x51a76c–0x51a77f]:
- Keyed container (Map): `m:insert(key, value)` → key = arg 2, value = arg 3.
- Not keyed: `c:insert(value)` → value = arg 2, and any extra arguments are ignored.

**Helper steps** [PROVEN]:
1. **Key:** the buffer is alloca'd and default-constructed, then `LuaToTypedValue(arg, keyMCD)`. String keys accept a string, or a number via `"%.14g"`. On failure the key pointer is NULL. A NULL key reaches Map SetElement → `operator[](NULL)` → **the exe crashes** (for example `m:insert()`, `m:insert(nil)`, `m:insert(true)`).
2. **Value:** if `lua_type(value)` is nil or none → value pointer is NULL, which means "default element". Otherwise `LuaToTypedValue(value, elementMCD)`.
   - On failure, **nothing is inserted** [0x6f91ca → 0x6f933d]. The only side effect is a silent ScriptError stub.
   - Conversions follow REPORT-engine Q4, plus one case it missed [PROVEN 0x519e18–0x519efd]: **a HOI table whose object has the target type → a copy of that object**. So `prefsMap:insert(name, parentPropTable)` on Map\<String,PropertySet\> stores a copy of the PropertySet.
3. **Add:** `AddElement(GetSize(), key|NULL, value|NULL, valueMCD|NULL)` (+0x4c) [0x6f9286].

AddElement per type:

| Type | AddElement semantics |
|---|---|
| DCArray (0x40b820) | Grows the capacity by max(4, cap), constructs a default element at the end, shifts elements up, then SetElement 0x40b5b0: `data[i] = *value` or `T()`. **Appends** [PROVEN] |
| List (0x41ed60) | Inserts before position min(i, size), i.e. **appends** a copy of `*value` or `T()` [PROVEN] |
| Set (0x421780 → 0x421570) | `std::set::insert(*value or String())`. **A duplicate is dropped** (the node is freed) [PROVEN] |
| Map (0x834840 → `jmp` SetElement) | `map[key] = *value`, or `V()` when there is no value. Map\<String,int\> 0xa00090 writes 0. Map\<String,PropertySet\> 0x58ce20 assigns a fresh `PropertySet()` via 0x42e050. So a **duplicate key overwrites the value, and `m:insert(existingKey)` with no value resets it to the default** (for a PropertySet value: assigns an empty set; the exact semantics of 0x42e050 are not traced) |

**Return value** [PROVEN 0x51a784–0x51a7ed]:
- If the size did not change (duplicate in a Set or Map, value conversion failure) → **nil**.
- Otherwise → `PushTypedValue(GetElement(oldSize))`, **the element at the old size position**:
  - DCArray and List: the new element.
  - Set and Map: **the last element in sorted order**, which is the new one only if it sorts last. A Map returns the value, not the key.
- SO.obj NULL → nil.
- Self not a container → no values.

**Ordering:** `less<String>` uses byte-wise unsigned memcmp then length (lower_bound 0x9c5850 → 0x402ba0), so it is **case-sensitive** [PROVEN].

**Game scripts:**
- PatchManager, DownloadManager, PurchaseManager and DLCStatus do `dlcProp = dlcMap:insert(name)` after a `dlcMap[name] == nil` guard, then immediately re-read `dlcProp = dlcMap[name]`. The return value is never relied on.
- SceneDelta does the same with `agentMap:insert(agentName)`.

## 6. `c:iterator()` (0x51aa40) and its step (0x51a860)

**`iterator()`** [PROVEN]:
- Pushes a copy of self.
- Not a container, or obj NULL → returns 0 values, so `for … in c:iterator()` raises "attempt to call a nil value".
- Otherwise:
  - creates a 4-byte userdata with ContainerIteratorMetaTable;
  - allocates a pool cell `{data, dtor}` (8 bytes) and calls IterBegin(state) (+0x18);
  - returns **one value: the C closure 0x51a860**, whose upvalues are (1) the container table, which keeps it alive, and (2) the iterator userdata.

**Each call of the closure** ignores its arguments [PROVEN]:
1. Not a container → returns nothing.
2. IterIsEnd → returns nothing, so the generic `for` ends. Calling again after the end still returns nothing.
3. Keyed (Map): push `PushTypedValue(IterKey, keyMCD)`, or nil if the key pointer is NULL. Then push `PushTypedValue(IterValue, elementMCD)`.
4. **IterAdvance runs before returning**, so before the loop body runs.
5. Returns **2 values (key, value)** for a Map and **1 value (element)** for DCArray, List and Set.
   - `for k, v in list:iterator()` gives `v == nil`.
   - **A nil-pushed element ends a non-keyed loop early** (for example an empty Handle, or a PropertySet with no handle).

**Order and live-change behaviour:**

| Type | Iterator | Order | Change during the loop |
|---|---|---|---|
| DCArray, Set | Base, index-based: 0x43b1a0 (int index from 0, dtor 0x43af30), IsEnd 0x43af50 (`idx >= GetSize()`, size re-read every step), Advance 0x43af70, Value 0x43af90 = GetElement(idx) | DCArray: index order. Set: sorted (Set\<String\> byte-wise; Set\<Symbol\> presumably by CRC [INFERRED]) | Never dangles. Appends are visited, even after the last element has been yielded. A Set insert that sorts at or before the current position shifts elements, so one is **yielded twice**. Removals shrink the range, so elements are skipped |
| Map | Node pointer: Begin 0x80ccc0 (leftmost), IsEnd 0x6c9530 (`node == head`), Advance 0x57a510 / 0x58cb60 (in-order successor), Value 0x6e8000 (node+0x28 for String keys), Key 0x834850 (node+0xc) | Ascending key order, case-sensitive for `less<String>` | Inserts never invalidate. A new key is visited only if it sorts at or after the node already advanced to. Overwriting an existing key changes it in place. Removing the current or next node (ContainerRemoveElement/Clear) → dangling pointer (UB) |
| List | Node pointer: 0x8694a0 (`head->next`), 0x561500, 0x764340, 0x877d30 (node+8) | Insertion order | An append is visited **unless the last element has already been yielded** (the iterator then sits on the sentinel). Removal → UB |

Cross-check: AutoPlay.lua calls `ContainerRemoveElement(mNodePath, i)` inside `for node in mNodePath:iterator()`. It is a debug tool; the outcome depends on whether mNodePath is a DCArray (safe) or a List (UB).

## 7. Other names

- **No other methods exist** [PROVEN].
  - `remove`, `clear`, `find`, `keys`, `Size` and so on go through §2's lookup: positional element 0 on a non-keyed container, a key lookup on a Map.
  - So `c:remove(x)` raises "attempt to call a <element type> value" (or a nil value).
- The iterator is a plain C function, so `it.key` and `it.value` raise "attempt to index a function value".
- Removing and clearing elements is only possible through the globals ContainerRemoveElement 0x6f93d0 and ContainerClear 0x6f8e50 (not traced here).
- The other container globals are ContainerGetElementName 0x6f8c90, ContainerGetElement, ContainerSetElement, ContainerInsertElement and ContainerGetNumElements (see REPORT-api-engine §E).

## Implementation checklist (mcsm_lua / runtime bridge)

- [ ] Container push: a new table `{__ScriptObject = ud}` with ContainerMetaTable on every read. It references the live container in place (no copy) and fires no callbacks on mutation.
- [ ] Metatable has exactly `__index`, `__newindex` (no-op that returns nothing) and `__tostring` → `"\"T3 Object\""`. Do not add `__len`, `__eq` or `__pairs`.
- [ ] `__index`:
  - method names first (exact match), as shared light functions;
  - a non-empty string key on a Map → linear exact match on String keys, miss → nil;
  - everything else → `trunc(tonumber(k) or 0)`;
  - −1 or ≥ size → nil;
  - < −1 → element 0 for Map, Set and List; DCArray → treat as nil (exe UB; log it);
  - push the element with the Q4 rules.
- [ ] Map\<non-String,…\> with a string key → return nil (exe UB); log it.
- [ ] `size()` → integer count. Wrong self → no values.
- [ ] `insert`:
  - Map takes (key, value); others take (value);
  - no value means a default element;
  - a value conversion failure is a silent no-op;
  - Set and Map duplicates: Set drops it; Map overwrites (a missing value resets to default);
  - a NULL or invalid Map key: the exe crashes, so raise a Lua error;
  - return `element[oldSize]` after the insert if the size grew, else nil;
  - add the "HOI of the same type → copy the object" conversion.
- [ ] `iterator()` → closure with upvalues (container table, state):
  - yields (key, value) for Map and (value) otherwise, then advances before returning; returns nothing at the end;
  - index-based for DCArray and Set (size re-read each step); node-based for List and Map, with the live-change rules above.
- [ ] Map and Set ordering: `less<String>` = byte-wise unsigned compare then length; keep insertion order for List.
  - This matters at boot: Project.lua's `propSets:iterator()` produces the ScriptEnum value order for `PropPreset*`.

## Open

1. Which Lua-reachable S1 properties are Map\<Symbol,…\> or Map\<int,…\>, and does any script index them by string? Those paths are UB in the exe; the plan is to return nil.
2. PropertySet::operator= (0x42e050) semantics when `m:insert(existingKey)` resets a Map\<String,PropertySet\> value: are keys, parents and callbacks cleared? The call sequence is proven; its effect is not traced.
3. Identity and lifetime of the anonymous handle that PropertySet::GetHandle 0x428f20 creates for embedded sets (are map values identity-stable across reads?).
4. When SO.obj of a container becomes NULL (owner set at SO+0x24): in that state `c[k]` returns k, `size` and `insert` return nil, and `iterator` returns nothing.
5. The ordering comparator for Set\<Symbol\> and Map\<Symbol,…\> (CRC64 numeric order is inferred) and for the `StringCompareCaseInsensitive` Map and Set variants (lookup through `__index` stays case-sensitive in any case).
6. Vtable slots +0x0c, +0x24, +0x3c, +0x40, +0x44 and +0x48 are unused by these metatables (+0x48 is probably RemoveElement); they matter for the global Container* functions.
