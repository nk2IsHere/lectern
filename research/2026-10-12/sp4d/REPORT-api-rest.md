# SP4d research: the remaining engine Lua bindings (S1 GameApp.exe) — agents, transforms, vector math, properties, chores, dialogs, saves, input, screen, pathing, platform

Researcher's report, 2026-10-12. I worked read-only; nothing in the repo was edited.
- Groups 1 and 2 (and the census extras) were traced by the lead researcher.
- Groups 3 and 4 were traced by two helpers and spot-checked by the lead: RenderIsRendering 0x72cd90 and CameraActivate's render-delay write 0x7724bb were re-read. Where the Group 3 helper modelled the agent property chain differently from the lead's trace, the lead's version is used (A, "Agent property chain").

**Scratch** (`/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/12269733-ffcf-4f0d-a421-993341074a32/scratchpad/4d-rest/`):
- `dis/<Binding>.asm`: every binding's listing, plus `dis/f_<addr>.asm` helpers;
- `d.py` (fn.py plus names), `rd.py` (dwords and floats at a VA), `euler_check.py` (numeric check of SetEuler/GetEuler), `addr.tsv` (binding → address);
- `g3/` and `g4/`: the helpers' extracts, including the `_agents.amap` JSON export.

**Tags.** `[EXE 0x…]` is an address in `full_text.asm`; `[LOCAL …]` is game data or an unluac view (`…/scripts/view/X.lua:line`). PROVEN means read in code; INFERRED means deduced.

**Conventions** (as in REPORT-api-engine)
- Every binding returns `lua_gettop` after `settop(0)` plus its pushes. "Returns nothing" means 0 values. Exceptions are called out: `EngineQuit`, `Vector(4 or more args)`, and `Quaternion(3 or ≥5 args)` return their own arguments.
- Errors only select the silent ScriptError channel.
- "Agent arg" means `LuaToAgent` 0x5225a0 (name, Symbol, agent table or HOI).
- All math is float32 (SSE) unless stated; "eps rule" is defined in B.

## Headlines (things that change current assumptions)

1. **`AgentCreate` sets the agent up synchronously** (A).
   - Inside the call it runs `AgentSetupPendingProcess` 0x4ee940: agent init, then the `EngineAddOnAgentSetupCallback` functions as main-state pcalls, then the Location Info attach, then **a full property-callback flush** (0x42d460). Lua key callbacks of any set run as nested threads before AgentCreate returns.
   - The same is true of `AgentDuplicate`. An agent created in an inactive scene stays pending until activation or frame step 9.
   - Defaults:
     - pos and rot are read **only from Vector3 userdata** (rot in degrees);
     - the scene defaults to `SceneGetBottomScene()`, also for an explicit nil;
     - "Scene: Transient" defaults to **true**;
     - with 8 or more arguments every optional is ignored.
   - A name already live in that scene returns the existing agent.
2. **Agent property chain, with a write target** (A): `agent.mProps` X (agent+0x58) → E (an embedded set at agent+0x5c, `AgentGetTransientProperties`) → R (runtime props agent+0xac, persistent `"<agent>:<scene>" Runtime Properties`) → S (the scene file's AgentInfo props, `AgentGetSceneProperties`) → class .prop files (`AgentGetClassProperties`, **multiple return values**).
   - **X's write target is R**, so `agent.mProps[k] = v`, `AgentSetProperty` and `PropertyMakeLocal(agent.mProps, …)` all land in R. `PropertyIsLocal(agent.mProps, k)` is effectively always false.
   - This settles REPORT-api-engine open item 1, and it is why logic survives scene changes.
3. **Destroy callbacks** (A).
   - `AgentAddOnDestroyCallback` accepts **functions only** and has no dedupe.
   - The callbacks run as new ScriptThreads with the **still-valid agent table**, then `__ScriptObject` and `mProps` are nil-ed.
   - They fire at the deferred-delete point (frame step 8, processor step 1) for `AgentDestroy`, and inside `Scene_Close` for every agent of a closing scene.
   - `AgentDestroy` is **deferred** and also deletes the AgentInfo. Scene close deletes AgentInfos whose "Scene: Transient" is true.
4. **Transforms.**
   - Setters write the node immediately (no property; listeners invalidated); getters lazily refresh the world cache.
   - `AgentGetRot`/`SetRot` are **local** and `AgentGet/SetWorldRot` are world. **`AgentGetForwardVec`/`RightVec` default to the local rotation.**
   - Attach and detach go **through the runtime-props "Scene: Location Info"**, with synchronous callback processing. Child lists are newest-first.
5. **Euler convention, exact** (B).
   - `SetEuler(X, Y, Z)` = qY ⊗ qZ ⊗ qX, products in double, then normalise.
   - `GetEuler` uses the 0.499 singularity test and **returns attitude +π/2 at both poles** (an exe quirk).
   - Degrees: ×57.2957763671875 and ×0.0174532924.
   - **Corrections to REPORT-engine Q3:**
     - `Quaternion(vec)` is a **look rotation**, not Euler;
     - `Quaternion(axis, angle)` takes **radians**;
     - `Quaternion(x,y,z,w)` **truncates to integers** (fractional quaternions become identity);
     - MathRotateAroundAxis, AgentIncRot and AgentIncYRot take degrees.
6. **Vector library** (B).
   - The eps rule (`n² − 1e‑20 < 0` → length 1).
   - **In-place functions only mutate Vector3 userdata**: a `{x,y,z}` table or string argument is replaced by a temporary.
   - `VectorNormalize(v, nil)` gives the zero vector; `VectorProject` onto zero gives NaN; `VectorGetYawDelta` is in radians (full 3D cross and dot).
7. **`IsScriptObject` is the scripts' liveness test**: false for a destroyed agent, true for a dead controller. `AgentIsValid` returns true or **nil**. `SceneFind` returns nil, not nothing.
8. **Properties** (C).
   - `PropertyMakeLocal` fires key callbacks with an unchanged value.
   - `PropertyClearKeys` deletes the set's callback records.
   - `PropertyImport*` **create** missing keys (unlike PropertySet).
   - Container tables alias the live KeyInfo value.
   - `ChoreSetLength` mutates the shared chore.
9. **Dialog helpers** (C): `DlgGetNodeName` is always `"?anonymous?"`. Speaker names are landb prefixes, mapped by `ActorToAgent` through `_agents.amap`, **which the slice does not carry yet**.
10. **Saves on the treehouse checkpoint path** (C, E).
    - `SetSaveFinishedCallback` stores a **code string**.
    - `SaveLoadPostSave` at depth 0 runs it **synchronously through DoString** and does not clear it.
    - `SaveGameToBundle` returns a boolean and `BundleCreateResource` is find-or-create.
11. **Screen and render** (D).
    - Screen and logical coordinates are the same normalized 0..1 render-area space (top-left origin).
    - **`RenderIsRendering` steers scripts** (`while not RenderIsRendering() do Yield() end`). The render-skip counter is raised by RenderDelay, **CameraActivate (1)**, camera-layer removal (1), LoadGame (3) and resume (4), and is consumed only on frames with dt > 0.
12. **Pathing** (D).
    - `PathAgentToAndWait` waits like ChorePlayAndWait.
    - The path controller is **Killed** on arrival (next frame, in the PathMover Periodic update), by `PathAgentStop`, or by a new `PathAgentTo`.
    - No walk boxes → nil, or no wait.
13. **Input** (D, corrections to REPORT-api-engine D).
    - `InputMapperIsActive` is true **while still pending**.
    - Merging a pending mapper synthesizes a **0x320 rollover event** for the agent under the cursor.
    - Events queued inside a handler are dispatched in the same frame.

**Corrections to earlier reports**
1. REPORT-engine Q3:
   - `Quaternion(vec) = Euler` is wrong (look rotation), and `Quaternion(axis, angle)` is in radians (B);
   - `SceneFind` → "or nothing" is wrong: it returns **nil** (A).
2. REPORT-engine Q4 and REPORT-api-engine:
   - a "local override" written through `agent.mProps` is created in the **runtime props**, through the write target (A);
   - REPORT-api-engine open item 1 is resolved by the chain X → E → R → S.
3. REPORT-engine Q1 step 9: pending agent setup also runs **synchronously inside AgentCreate/AgentDuplicate**, with a flush, besides `Scene_Activate` and step 9.
4. REPORT-engine Q1 step 21: the render-skip counter is also raised by CameraActivate and camera-layer removal, and is not consumed on dt ≤ 0 frames (D).
5. REPORT-api-engine D: InputMapper activation-merge synthesizes a rollover event (D).

## A. Group 1 (hit at boot)

**IsScriptObject(x)** 0x74f560 → `IsScriptObjectTable` 0x511b10 [PROVEN]
- Returns a boolean: true iff x is a **table** and `x.__ScriptObject` (read with `lua_gettable`, so `__index` is honoured; the key is the registry-ref'd string at 0xc3d5fc) is a userdata (full or light).
- A destroyed agent's table has `__ScriptObject = nil` → **false**. A dead controller's table keeps its userdata (only `SO.obj` is nulled) → **true**. Symbols, Vector3, strings, nil → false.
- Logic: AutoFocuser, CameraCutDetector, CameraLens, LightComposer* use it as the "agent still alive" test on cached agent tables [LOCAL AutoFocuser.lua:183…614, CameraCutDetector.lua:26…182].

**AgentGetScene(a)** 0x785380 [PROVEN]
- `LuaToAgent`; settop(0); missing agent → **nil**.
- Else `Scene::GetHandle` 0x4ad700 (handle built from the Scene's HOI at scene+0x144) → `PushHandleSO` 0x735ac0 → the scene's **Handle<Scene> table**, the same identity-stable table SceneFind returns. Scripts compare it with `~=` (CameraCutDetector.lua:26, LightComposerCommon.lua:87), which relies on that identity.

**SceneFind(x)** 0x73b8c0 [PROVEN]
- `LuaToScene` 0x51b8d0: a string/number/Symbol → `LuaToHandle_Scene` (".scene" appended) and **loaded synchronously** (0x40de10) if not resident; a HOI table → its handle (loaded); an agent table → the agent's scene (agent+0x54).
- Returns the Handle<Scene> table, or **nil** (one value; this corrects REPORT-engine's "or nothing"). The scene need not be active.

**SceneGetAgentNames(scene)** 0x73c250 [PROVEN]
- `LuaToScene` (loads). Collects every AgentInfo name (+0x18, as stored) of the scene's AgentInfo list (scene+0x58 → +0x4) into a `std::set<String>`: **sorted byte-wise (memcmp 0x402ba0, then length; case-sensitive) and de-duplicated**, then a **1-based** table of strings. Works on loaded but inactive scenes (AgentInfos come from the scene file). A missing scene → **0 values** (no push; PROVEN).

**ScenePreload(scene [, prio [, n=1 [, b]]])** 0x73c750 — render/resource only; returns nothing. One branch resolves the scene with `LuaToScene`, which loads it synchronously; no Lua-visible state changes [PROVEN].

**ShaderOverrideAllTextures(agent, texture)** 0x73a7c0 — render only; returns nothing [PROVEN: LuaToAgent, texture handle 0x724500, settop(0), override on the agent's render object].

**PropertyIsLocal(set, key)** 0x748ff0 [PROVEN]
- `LuaToHandle_PropertySet(1)`, `LuaToSymbol(2)`, settop(0).
- If the set loads: `PropertySet::GetKeyOwner(key, searchParents = true)` 0x42ab50 (own key map +0x38 first, then parents depth-first in list order), and the result is `owner == set` (Handle compare 0x490720).
- Returns a boolean. A missing key, a missing or unloadable set, or an agent table (not a HOI) → **false**.
- Logic: CombatEnemy AI `PropertyIsLocal(sceneProps, "Extents Max")`, `PropertyIsLocal(agent.mProps, …)`; Camera.lua:68/125; CombatJesse.lua:461 [LOCAL].

**AgentGetSceneProperties(a)** 0x783e30 [PROVEN]
- Missing agent → nil. Else `Agent::GetSceneProps` 0x4ecd40: loads the runtime props (agent+0xac), collects its **direct parents** into a `std::set<Handle>` (0x429fb0, non-recursive) and returns the first (smallest) one. The runtime props has exactly one parent, the **AgentInfo's embedded props (AgentInfo+0x40)**: the scene file's per-agent set holding "Scene: Location Info", "Scene: Start Visibility" and the scene-level overrides.
- Pushed with `PushHandleSO_transient` 0x4f1a30 (a handle table; GC-managed if the MCD has flag 0x800).
- Writes into it (`props[k] = v`, `PropertySet`, `AgentSetSceneProperty`) follow REPORT-engine Q4 and propagate to the children that inherit the key (runtime → transient → agent props), so callbacks registered on `agent.mProps` fire at the next flush.

**AgentSetSceneProperty(a, key, v)** 0x784350 [PROVEN] — `PropHandle_SetKeyFromLua(sceneProps, LuaToSymbol(2), idx 3)` with standard write semantics (a key absent from the scene props and its parents → no-op). Returns nothing.

**Agent property chain** (built by `Scene::CreateAgentFromInfo` 0x49cd40; PROVEN from the `this.AddParent(arg)` 0x42b910 calls at 0x49ce5c, 0x49d2c4 and 0x49d324, and from `Agent::SetProps` 0x4ec410) — this settles REPORT-api-engine open item 1:

| Set | Where | Name / lifetime | Lua accessor |
|---|---|---|---|
| **X** agent props | agent+0x58 | find-or-create (0x4ede60), named from `"`, name, `:`, `" Agent Properties` (field order INFERRED as `"<agent>:<scene>"`); a new set gets +4 flag 0x80. **Its write target (+0x4c) = R** [0x4ec4b8–0x4ec4d8] | `AgentGetProperties` 0x783bb0, `agent.mProps` |
| ↳ parent **E**: transient props | an **embedded PropertySet at agent+0x5c** (0x50 bytes; self-handle via 0x4a9660 → 0x428f20) | dies with the agent | `AgentGetTransientProperties` 0x783c90 |
| ↳ parent **R**: runtime props | agent+0xac = AgentInfo+0x90 | find-or-create `"<agent>:<scene>" Runtime Properties` (0x4985e0 + 0x55d910; REPORT-boot). Its parents are cleared (0x42cbd0) and then S is added; +4 flag 0x200 if the agent is transient or the scene has +0x94 bit 0 | `AgentGetRuntimeProperties` 0x783d50 |
| ↳ parent **S**: scene props | AgentInfo+0x40 (embedded) | lives as long as the AgentInfo | `AgentGetSceneProperties` |
| ↳ parents: class props | the .prop files | resources | `AgentGetClassProperties` |

- **Reads** through `agent.mProps` search X, E, R, S, then the class props (depth-first).
- **Writes:** `GetKeyInfo(create)` 0x42b150 follows the write target when the key is not in X's own map. So **`agent.mProps[k] = v`, `AgentSetProperty`, `PropertyMakeLocal(agent.mProps, k)` and the other create/override paths land in R**, the persistent runtime set (C0 item 1, C1).
  - Consequence (INFERRED from the PROVEN rules): `PropertyIsLocal(agent.mProps, k)` stays **false** for anything Lua writes, because X's own map stays empty. CombatZombie/EndermenAI.lua:49 depends on this.
  - A key that E holds locally would shadow a write that went to R. The engine is not seen writing E on the treehouse path.
- **Callbacks:** a write to R marks R's records and the inheriting children E and X, so callbacks registered on `agent.mProps` fire. AgentHide's "Runtime: Visible" write therefore reaches `SetVisible`.
- The Group 3 trace modelled X → R → S without E (flagged INFERRED there). The trace above shows E between X and R; the write-target behaviour stands.

**AgentGetClassProperties(a)** 0x783ef0 [PROVEN]
- 0x4ece70: the direct parents of the scene props, **minus** sets whose flags have bit 0x10000 (+4, tested at +6 bit 0), held in a `std::set<Handle>`.
- **Returns one value per class prop** (multiple returns, `lua_checkstack`), each a handle table, in set order. A missing agent → nil.
- Scripts use only the first value (`PropertyHasGlobal(classProps, …)`, `ResourceGetName(AgentGetClassProperties(a))`) [LOCAL LightComposerCharacter.lua:611, QuickTimeEvent_UI.lua:79].

**AgentGetTransientProperties(a)** 0x783c90 — the agent+0x5c handle table, or nil [PROVEN]. Used by QuickTimeEvent.lua:516 and SceneDelta.lua:115 (not on the treehouse path).

**AgentAddOnDestroyCallback(a, fn)** 0x788360 [PROVEN]
- `LuaToAgent(1)`. If `lua_type(2) ~= function` → ScriptError and **nothing is registered** (strings and function names are not accepted).
- Else `Callbacks::AddLua` 0x632720 creates a `LUAFunction` (registry ref) and appends it to the agent's destroy list (agent+0x24). There is **no de-duplication**: registering twice fires twice, in registration order (INFERRED from the circular-list append).
- Returns nothing. The census's 266 boot calls come from agent-setup callbacks (Button.lua:96, Constraint.lua:102, Camera.lua:114, CameraCutDetector, AutoFocuser, CameraLens).
- **When it fires** — inside `Agent::Destroy` 0x4ee7e0, in this order:
  1. detach the attached children (0x4ed9e0(0));
  2. the engine-global destroy list 0xdf5174;
  3. **the agent's +0x24 list**: each callback is `LUAFunction::Call` 0x442940 → one argument `PushTypedValue(agent, MCD_Agent)` (through the SO cache, so it is the **agent's own table, still alive**) → a **new ScriptThread on the main state, resumed immediately** (0x512b40);
  4. destroy the node and triggers;
  5. **nil the table's `__ScriptObject` and `mProps`** (0x511af0);
  6. drop the props handle and delete the agent.
- `Agent::Destroy` is reached from:
  - `Scene_FlushDeferredAgentDeletes` 0x499f80 (frame step 8, processor step 1; also at the start of `Scene_Close`), which serves `AgentDestroy`;
  - **`Scene_Close` 0x49bb10** for every agent of a closing scene (SceneOpen's RemoveAll, SceneRemove, ResetGame), which flushes property callbacks (0x42d460) after destroying the agents;
  - 0x49c1aa and 0x73b556 (not traced).

**AgentCreate(name, prop [, pos [, rotDeg [, scene [, hidden [, transient]]]]])** 0x77b740 [PROVEN unless marked]

*Arguments* (dispatch on nargs; **with 8 or more arguments, or fewer than 3, every optional is ignored**):

| Arg | Read when | Conversion | Default |
|---|---|---|---|
| 1 name | always | `lua_tolstring` (nil → `""`) | — |
| 2 prop | always | `LuaToHandle_PropertySet` (".prop" appended) | — |
| 3 pos | nargs 3..7 | **only a Vector3 userdata** (metatable identity 0x511da0); tables, strings and nil → default | (0,0,0) (0xdd3ef8, bss) |
| 4 rot | nargs 4..7 | only a Vector3 userdata = Euler **degrees**, ×0.0174532924 (float32) → `Quaternion::SetEuler` 0x675c90 | identity (0xd894c4) |
| 5 scene | nargs 5..7 | `LuaToScene` (loads) | **`SceneGetBottomScene()`** 0x4949e0, also when arg5 is **nil or unresolvable** (the test is on the resolved pointer; LightComposerCommon.lua:214 passes nil) |
| 6 hidden | nargs 6..7 | toboolean | false |
| 7 transient | nargs 7 | toboolean | **true** |

*Sequence:*
1. settop(0).
2. No scene (none given and no bottom scene), a prop that won't load, or a creation failure → ScriptError and **nil**.
3. `Scene::CreateAgent` 0x4a45f0 → `Scene::AddAgentInfo` 0x4a41a0 finds or creates the **AgentInfo** by `Symbol(name)` (lower-cased CRC) in scene+0x60.
   - **New AgentInfo:** appended to the tail of the scene's AgentInfo list (so `SceneGetAgents` and `SceneGetAgentNames` include it); its props (+0x40) get the prop as parent (or, if the prop's flags have bit 0x2, the prop's own parents) via 0x49a0f0. The props get "Scene: Location Info" = {attach "" / node 0, transform (rot, pos)}, **"Scene: Transient" = arg7**, and **"Scene: Start Visibility" = not arg6**.
   - **Existing AgentInfo:** if `transient` is false it is returned untouched; if true, its Location Info, Transient key and prop parents are rewritten.
4. **If that AgentInfo already has a live agent (+0x14), no agent is created and the existing one is returned** (silent).
5. Else `Scene::CreateAgentFromInfo` 0x49cd40:
   - `Agent::Create` 0x4ed070 builds the agent: name string +0x28 as given, Symbol +0x48; it is inserted into the global name tree 0xd894d4 (findable by `AgentFind` at once) and **appended to the pending-setup list** 0xdd5464 (Agent ctor 0x4ecc99).
   - The props chain above is built.
   - The node's local rotation and translation are set from "Scene: Location Info" read through the runtime props (+0x1c quat, +0x2c pos).
   - If the scene is inactive (scene+0x30 == 0), a warning is selected but creation continues.
6. **`AgentSetupPendingProcess` 0x4ee940 runs synchronously inside AgentCreate** (guarded by `[0xdf5170]` against re-entry):
   1. Every pending agent is initialised (0x4ec500: creates "Runtime: Visible" from "Scene: Start Visibility").
   2. Then, **for each pending agent whose scene is active**, in list order:
      - `Agent_Setup` 0x4ee590 registers the "Runtime: Visible" → SetVisible key callback and calls the agent-bound C++ key callbacks with current values (0x42b7d0);
      - module setup (0x56e950);
      - **every `EngineAddOnAgentSetupCallback` function runs as a main-state pcall with the agent table**;
      - the agent leaves the pending list.
   3. Every agent re-registers the "Scene: Location Info" key callback 0x4ebfa0, and set-up agents are attached to the agent/node named in their Location Info.
   4. Finally **`PropFlushPendingCallbacks` 0x42d460 runs**: every queued Lua key callback (for any set) runs now as nested ScriptThreads, before AgentCreate returns.
   - Agents created in an **inactive** scene stay pending; they are set up by `Scene_Activate` or by frame step 9.
   - An AgentCreate issued from inside a setup callback hits the re-entry guard; its agent is set up later in the same pass if it is not behind the current tail, otherwise at the next step 9 (INFERRED from the next-pointer walk).
7. Returns the **agent table** (`SO_ForAgent`, with `mProps`).

*Lifecycle afterwards:*
- **`AgentDestroy`** removes the agent and **its AgentInfo**, so it is not recreated.
- **Scene close** destroys every agent; **AgentInfos with "Scene: Transient" = true are deleted** at close (0x49bca5 → 0x65d4a0/0x499160), and non-transient ones stay in the cached scene and are re-created on the next activation.
- The runtime props (`"<agent>:<scene>" Runtime Properties`) are find-or-create, so their values survive the close (REPORT-boot headline 7).

*Uses on the boot path* [LOCAL]: UI.lua:54/71/72/163 (ui pins and overlay text, `PropertyGet(name, kButtonPosition)` as a Vector3 pos), ReticleSelection.lua:175/252 (dots, 5–6 args → transient), LightComposerCommon.lua:214 (rigs, scene nil → bottom scene), Emitter.lua:204–226, Station.lua:44, Assets.lua:358/439/441 (logic-scene agents and UI cameras/lights, transient false).

**AgentDestroy(a)** 0x77cc10 [PROVEN]
- `LuaToAgent`; settop(0). If found: `Scene::QueueDestroyAgent` 0x496c70 on the agent's scene. It is a no-op if the scene is closing (scene+0x33) or the agent is already queued; otherwise the agent is appended to scene+0xcc/0xd4.
- **Deferred**: the agent stays alive and findable until the next scene-processor pass (frame step 8, processor step 1), where `Agent::Destroy` runs (callbacks above) and **the AgentInfo is removed**.
- Returns nothing.

**AgentIsValid(a)** 0x787e20 [PROVEN] → **true or nil** (never false). A destroyed agent's table resolves to nothing → nil.

**AgentDuplicate(newName, src [, b3, b4, b5, b6, b7 = false…] [, scene] [, renamer])** 0x77c5b0 [PROVEN shape; flag meanings INFERRED]
- Reads arg1 with tolstring, `LuaToAgent(2)`, booleans 3..7 only if present, `LuaToScene(8)` (default: the source's scene), and arg 9 (a Lua function used to rename duplicated children; Clone.lua:73).
- `Scene::DuplicateAgent` 0x4a4790 creates a new AgentInfo with the source's class props and a copy of its scene-prop keys (0x42d9a0) and the "Scene: Transient" key. It builds the agent and **runs pending setup synchronously** (0x49cd40 + 0x4ee940, exactly as AgentCreate), and recurses over attached children (0x4a57b3).
- With b4 and the same scene, the copy is attached to the source's parent node.
- Returns the agent table, or nil with ScriptError.
- Uses: Look.lua:150/151 `AgentDuplicate(name, src)` (2 args: all flags false), MenuAudioBank, Clone, QuickTimeEvent_UI.

**AgentSetName(a, name)** 0x77e9b0 — `Agent::Rename` 0x4eba20 (a scene agent → scene rename 0x49ad70, else `Scene::RenameAgent` 0x499650); a missing agent → ScriptError; returns nothing. Only LightComposerCharacter.lua:629 (template rigs). Rename internals not traced.

## B. Group 2: transforms, attachments, vectors and quaternions

**Shared math** [PROVEN; all arithmetic is SSE float32 with this exact operation order; `+` is commutative, so only the grouping matters]

- **Quaternion layout** `{x, y, z, w}`. A quaternion-valued return is a **plain table** `{x=,y=,z=,w=}` (PushQuaternionTable 0x5130f0); a vector is a **new Vector3 userdata**.
- **`LuaToVector3` 0x518100 → 0x5158a0**:
  - a Vector3 userdata is used directly;
  - a string **or number** is parsed with Vector3 FromString;
  - a table is read as `t.x, t.y, t.z` (via `lua_gettable`, keys from the registry refs 0xd954a8/ac/b0; a missing field → 0);
  - **in both conversion cases the stack slot is replaced by a new Vector3 userdata**;
  - anything else → ScriptError and the caller's pre-zeroed destination stays (0,0,0).
- **`LuaToQuaternion` 0x5153e0**: a table → x, y, z, w (missing → 0, **no normalisation**); a string → FromString; anything else (including a Vector3) → ScriptError and the caller's identity default.
- **Length guard ("eps rule")**: `n2 = (y·y + x·x) + z·z` (vectors) or `((y·y + x·x) + z·z) + w·w` (quaternions). If `n2 − 1e‑20 ≥ 0` (float32 constant 0x1e3ce508), then `len = sqrt(n2)`; otherwise (also for NaN) `len = 1`. Normalising divides by len, so a zero vector stays (0,0,0). A quaternion normalise (0x675c90 tail and friends) uses `inv = 1/sqrt(n2)` and, when the guard fails, gives **(0,0,0,1)**.
- **`rotate(q, v)`** 0x675a00:
  - `t = 2·(q.xyz × v)` (each component `(q.y·v.z − q.z·v.y)·2`, …);
  - `v' = (v + q.w·t) + (q.xyz × t)`, per component `(v.x + w·t.x) + (q.y·t.z − q.z·t.y)`.
  - It does not normalise q.
- **Hamilton product `a⊗b`** (QuaternionComposite, parent⊗local):
  - `x = ((b.w·a.x + b.x·a.w) + b.z·a.y) − b.y·a.z`
  - `y = ((b.w·a.y + b.y·a.w) + a.z·b.x) − b.z·a.x`
  - `z = ((b.w·a.z + b.z·a.w) + b.y·a.x) − a.y·b.x`
  - `w = ((b.w·a.w − b.x·a.x) − b.y·a.y) − b.z·a.z`
- **`Quaternion::SetEuler(X, Y, Z)` 0x675c90** (radians):
  - half angles `hX = X·0.5`, … (float);
  - c/s from the CRT `cosf` 0xb5062b and `sinf` 0xb50782 (identification INFERRED from use; float in, float out), widened to double;
  - `x = cZ·cY·sX + sZ·sY·cX`, `y = sZ·cY·sX + cZ·sY·cX`, `z = sZ·cY·cX − cZ·sY·sX`, `w = cZ·cY·cX − sZ·sY·sX`, with the products in **double**, each rounded to float;
  - then the quaternion normalise (eps rule, (0,0,0,1) on failure).
  - This equals **q = qY(Y) ⊗ qZ(Z) ⊗ qX(X)** (verified numerically, scratch `euler_check.py`): heading about Y, attitude about Z, bank about X.
- **`Quaternion::GetEuler` 0x676030 → (X, Y, Z)** radians:
  - `ww, xx, yy, zz` = float squares widened to double; `unit = ((yy + xx) + zz) + ww` (double); `test = (double)(float)(y·x + z·w)`.
  - **`test > 0.499·unit`**: Y = `2·atan2(x, w)`, Z = +π/2 (float 1.5707964), X = 0.
  - **`test < −0.499·unit`**: Y = `−2·atan2(x, w)`, **Z = +π/2 as well** (an exe quirk: the jump reuses the north-pole store), X = 0.
  - **otherwise**:
    - Y = `atan2((double)(float)(2y·w − 2x·z), (double)(float)(xx − yy − zz + ww))`;
    - Z = `asinf((float)(test·2.0/unit))` (0xb56573);
    - X = `atan2((double)(float)(2x·w − 2y·z), (double)(float)(yy − xx − zz + ww))`.
  - The 2·a·b terms are float products `(a·2)·b`; atan2 is the CRT double `atan2` 0xb56930.
  - NaN falls to the general branch.
- **Degrees**: rad→deg multiplies by **57.2957763671875** (float 0xc4aa00); deg→rad by **0.0174532924** (0xc33c6c). Vector components are `(x = bank about X, y = heading about Y, z = attitude about Z)`.
- **Node** (agent+0x50):

  | Offset | Field |
  |---|---|
  | +0x18 | flags; bit 0 = world cache valid |
  | +0x1c | local quat |
  | +0x2c | local pos |
  | +0x3c | world quat |
  | +0x4c | world pos |
  | +0x64 | parent |
  | +0x68 | first child |
  | +0x70 | next sibling |
  | +0x74 | listeners |

  - **World update** (lazy, 0x4866c0 and inline copies): with a parent P (made valid first), `worldPos = P.worldPos + rotate(P.worldQuat, localPos)` (added as `P.pos.c + r.c`), `worldQuat = P.worldQuat ⊗ localQuat`. Without a parent, world = local. Then set bit 0. There is no scale.
  - **Invalidate** (every setter): if bit 0 is set, clear it, call each listener (+0x74) and invalidate the children recursively (0x493550). If it is already clear, nothing is notified.
- **All the transform setters below are immediate and write no property** (Location Info is untouched; compare AgentAttach). All the getters lazily refresh the world cache. A missing agent → **nil** for getters, nothing for setters.

**Agent transform bindings**

| Binding | Args | Behaviour | Returns |
|---|---|---|---|
| **AgentGetWorldPos** 0x78a2f0 | (a [, node]) | world pos; with a non-empty node name, the skeleton bone's world pos (bone cache +0x9c..); an unknown bone → ScriptError + nil | Vector3 / nil |
| **AgentSetWorldPos** 0x7817c0 | (a, v) | no parent → local = v; else `local = rotate(conj(P.worldQuat), v − P.worldPos)` with conj = (−x,−y,−z,w) and no division by \|q\|². A bad v → (0,0,0) | nothing |
| **AgentGetRot** 0x788ff0 | (a [, node]) | **local** quat → GetEuler → degrees; bone variant uses bone+0x7c; **an unknown bone → (0,0,0)** (ScriptError) | Vector3 |
| **AgentSetRot** 0x789860 | (a, eulerDeg [, node]) | `local = SetEuler(deg·k)`; bone variant writes bone+0x7c; a bad v → identity | nothing |
| **AgentGetQuat** 0x789470 | (a [, node]) | local quat; **an unknown bone → ScriptError and 0 values** | table / nil / nothing |
| **AgentSetRotFromQuat** 0x789dd0 | (a, q [, node]) | local = q **as given** (not normalised) | nothing |
| **AgentGetWorldRot** 0x780a50 | (a) | world quat → GetEuler → degrees (no node argument) | Vector3 |
| **AgentSetWorldRot** 0x780f40 | (a, eulerDeg) | `W = SetEuler`; no parent → local = W; else `local = conj(P.worldQuat) ⊗ W` (formula order as the Hamilton product with a = conj P, b = W) | nothing |
| **AgentGetWorldRotQuat** 0x780cf0 | (a) | world quat | table |
| **AgentSetWorldRotFromQuat** 0x7813b0 | (a, q) | as SetWorldRot with q raw | nothing |
| **AgentLocalToWorld** 0x786c60 | (a, v) | `worldPos + rotate(worldQuat, v)` | Vector3 |
| **AgentWorldToLocal** 0x786f10 | (a, v) | `rotate(conj(worldQuat), v − worldPos)` | Vector3 |
| **AgentGetForwardVec** 0x77e400 | (a [, world]) | rotate((0,0,1)) by the **local** quat by default; by the world quat only when **exactly 2 args** and arg2 is truthy | Vector3 |
| **AgentGetRightVec** 0x77e690 | (a [, world]) | same with **(−1,0,0)** | Vector3 |
| **AgentIncYRot** 0x77de90 | (a, deg) | `ang = (float)(tonumber·k)`; `I = normalize((0,sin(ang/2),0, cos(ang/2)))`; **local = local ⊗ I** (rotation about the agent's own Y) | nothing |
| **AgentIncRot** 0x77e140 | (a, axis, deg) | same with `I = normalize((axis·sin, cos))`; the axis is not pre-normalised | nothing |
| **AgentGetAnglesTo** 0x787790 | (a, target [, offset]) | `d = rotate(conj(worldQuat), target − (worldPos + offset))`; Polar 0x6f7c70: `r` = \|d\| (eps rule: r = 1), `n = d/r`, `yaw = atan2((double)n.x, (double)n.z)`, `pitch = −asinf(n.y)`; returns **(yaw·57.29…, pitch·57.29…)** | 2 numbers; a missing agent → (0, 0) |
| **AgentGetLookAtPosition** 0x756800 | (a) | world pos of the skeleton node named by prop "Look-at Target Node Name" (0xdd59d0), default **"LookHere"** | Vector3 / nil |
| **AgentHasNode** 0x78aab0 | (a, name) | true iff the agent's skeleton has a node `Symbol(name)` (0x68d8d0 index > −1) | boolean (false for a missing agent) |
| **AgentGetCamera** 0x785140 | (a) | `Scene::GetCamera(agent.scene)` → that camera's agent | agent table / nil |

**Attachments** [PROVEN]
- **AgentAttach(child, parent [, keepWorld = true])** 0x77d0f0 → `Agent::AttachTo(parentNode = parent+0x50, keepWorld)` 0x4ed470. A missing child or parent → no-op.
- **AgentAttachToNode(child, parent, nodeSym [, keepWorld = true])** 0x77d1e0 → finds the parent's node `LuaToSymbol(3)` (0x4eeed0); not found → no-op; else AttachTo.
- **AgentDetach(a [, keepWorld = true])** 0x77d310 → `AttachTo(null, keepWorld)` (0x4ed9c0).
- **`AttachTo`** works **through the property**:
  1. It reads "Scene: Location Info" from the **runtime props**.
  2. It sets mAttachedAgent = the parent node's agent name (or `""`) and mAttachedNode = the node's Symbol (or empty).
  3. If keepWorld: `mInitialLocalTransform = inverse(parentWorld) · childWorld` (parent world = identity 0xd89300 when detaching). If not keepWorld, the stored transform is kept, **so the node snaps to the Location Info transform, not to its current local** (INFERRED consequence).
  4. It writes the key into the runtime props (create) and immediately runs **`PropProcessCallbacks(runtimeProps, 1)`**, so the Location Info key callback 0x4ebfa0 on agent props re-parents the node (0x6b2aa0 / 0x6b1fd0) and sets the local transform **synchronously**. Lua callbacks on that key also run then, as threads.
  - The attachment is therefore persistent state in the runtime props.
- **AgentGetParent(a)** 0x77ed80 → the agent that owns the parent node (0x4ad680; a bone's owner for AttachToNode), as an agent table, or nil.
- **AgentGetParentNode(a)** 0x77eed0 → the parent node's name as a **Symbol userdata** (node+0x10), or nil.
- **AgentGetChildren(a)** 0x77f4e0 → if the first child node has an agent: a **1-based** table of the owners of each direct child node (+0x68 → +0x70 order); else nil.
- **AgentGetAttachments(a)** 0x77f1e0 → a breadth-first walk from the agent's node. A node owned by `a` itself (e.g. its bones) is descended; a node owned by another agent is **collected** and not descended. Returns a **1-based** table in BFS / child order (a `std::list`, no dedupe), or nil.
- **Child order is newest-first**: `Node::AttachTo` 0x6b1ff0 inserts at the **head** of the parent's child list (`node.next = P.first; P.first = node`, 0x6b23d9–0x6b23ec) [PROVEN]. AgentGetChildren and AgentGetAttachments therefore list the most recently attached child first.

**Scene agent-info bindings** [PROVEN]
- **SceneCaptureAgentInfo(scene, agent [, which])** 0x73e380:
  - `which` = trunc(tonumber); only 1 or 2 are honoured, otherwise the mask is 0x0fffffff.
  - `Scene::CaptureAgentInfo` 0x49c670 first makes the key local with `PropSet_MakeKeyLocal` 0x42d6b0, then writes into the **scene props (AgentInfo+0x40)**:
    - mask & 1 → "Scene: Location Info" = the runtime Location Info with its transform replaced by the node's **current local** transform;
    - mask & 2 → "Scene: Start Visibility" = the current visibility.
  - Standard (deferred) key callbacks. Returns nothing.
  - It is the inverse of AgentRestore. ChoreUtilities.lua:179 pairs it with `AgentSetSceneProperty(child, "Scene: Transient", false)`.
- **SceneRestoreAllAgents(scene)** 0x73b000 → `AgentRestore(agent, 0x0fffffff)` (REPORT-api-engine) for every live agent in AgentInfo order (0x49ccd0). Returns nothing.
- **SceneSetAgentStartPosition(scene, name, x, y, z)** 0x73bbf0 → AgentInfo by name (0x498990); its scene-props Location Info position = (x, y, z) via 0x6d8d20. **The agent does not move** until a restore. Returns nothing.
- **AgentRemovePropertyKeyValues(a, prop, key…)** 0x784420 — tool-side (LightComposerCharacter template rigs). It removes local values for the named keys when `prop` is a parent of the agent's props (IsMyParent 0x428c30). Details INFERRED; returns nothing.

**Vector bindings** [PROVEN]. Arguments convert with LuaToVector3 (a failed conversion → (0,0,0)); scalars use `lua_tonumberx` (nil or non-numeric → 0).

| Binding | Result (float32) | Returns |
|---|---|---|
| **Vector()** 0x721390 | (0,0,0) | Vector3 |
| **Vector(v)** | a copy of the converted v | Vector3 |
| **Vector(x, y)** | (x, y, 0) | Vector3 |
| **Vector(x, y, z)** | (x, y, z) | Vector3 |
| **Vector(4 or more args)** | — | **its arguments unchanged** |
| **VectorAdd(a, b)** 0x722200 | `(b.x + a.x, …)` | Vector3 |
| **VectorSubtract(a, b)** 0x721cb0 | `a − b` | Vector3 |
| **VectorScale(v, s)** 0x722640 | `v·s` | Vector3 |
| **VectorLength(v)** 0x7220f0 | `sqrt((x² + y²) + z²)` | number |
| **VectorLengthSq(v)** 0x722180 | `(x² + y²) + z²` | number |
| **VectorDistance(a, b)** 0x723700 | `sqrt((dy² + dx²) + dz²)`, d = a − b | number |
| **VectorDistanceSq(a, b)** 0x723320 | the same without sqrt | number |
| **VectorDot(a, b)** 0x722050 | `(a.y·b.y + a.x·b.x) + a.z·b.z` | number |
| **VectorCross(a, b)** 0x721e50 | `a × b` | Vector3 |
| **VectorNormalize(v [, len])** 0x722920 | `v·(target/len)` (eps rule); target = 1, or `tonumber(arg2)` **whenever nargs ≥ 2 (nil → 0 → zero vector)**; a zero v → (0,0,0) | Vector3 |
| **VectorSetLength(v, len)** 0x722b70 | as Normalize with target = tonumber(arg2) | Vector3 |
| **VectorProject(a, b)** 0x721bd0 | `((b·a)/(b·b))·b`; **b = 0 → NaN components** (no guard) | Vector3 |
| **VectorCompare(a, b)** 0x723640 | `\|a − b\|² < 1e‑8` (strict; NaN → false) | boolean |
| **VectorGetYawDelta(a, b)** 0x721810 | â, b̂ normalised (eps); `atan2((â × b̂).y, â·b̂)` in **radians** (full 3D cross and dot, not projected; atan2 in double) | number |

**In-place forms** write back with `lua_settable(L, 1)` (x, y, z) and return nothing. **Only a Vector3 userdata argument is modified**, because LuaToVector3 replaced a table or string argument with a temporary.

| Binding | Write-back |
|---|---|
| **VectorScaleInPlace** 0x7226d0 | `v·s` |
| **VectorNormalizeInPlace** 0x722a20 | `v·(1/len)` |
| **VectorSetLengthInPlace** 0x722c50 | `v·(len/\|v\|)` (len read first) |
| **VectorAddInPlace** 0x7222a0 | `a + b` |

**Quaternion bindings** [PROVEN]

| Binding | Result | Returns |
|---|---|---|
| **Quaternion()** 0x722f30 | (0,0,0,1) | table |
| **Quaternion(dir)** | **a look rotation, not Euler** (this corrects REPORT-engine Q3): dir normalised (eps), then 0x677d10: if 0.999999 ≤ \|dir\| ≤ 1.000001 → `SetEuler(X = −asinf(dir.y), Y = atan2(dir.x, dir.z), Z = 0)`. **Otherwise (e.g. a zero vector) the exe pushes an uninitialised stack quaternion**; use (0,0,0,1) as a deliberate deviation | table |
| **Quaternion(axis, angle)** | **angle in radians** (scripts pass `math.rad`); axis normalised (eps; zero axis → (0,0,0)); `q = (axis·sinf(a/2), cosf(a/2))`, normalised (eps → (0,0,0,1)). So `Quaternion(Vector(), 1)` = identity | table |
| **Quaternion(x, y, z, w)** | **each component truncated to an integer** (`_ftol2` 0xb50580), then normalised (eps → (0,0,0,1)). `Quaternion(0.1, 0.2, 0.3, 0.9)` → identity; ChoreUtilities.lua:429 hits this | table |
| **Quaternion(3 args)** or **(5 or more args)** | — | its arguments unchanged |
| **QuaternionGetForward(q)** 0x7210f0 | `rotate(q, (0,0,1))` | Vector3 |
| **QuaternionGetEuler(q)** 0x721060 | GetEuler in **radians** (no degree conversion) | Vector3 |
| **QuaternionComposite(a, b)** 0x721230 | `a ⊗ b` (formula above), not normalised | table |
| **MathRotateAroundAxis(v, axis, deg)** 0x722da0 | `h = deg·k·0.5`; `q = normalize((axis·sinf h, cosf h))` (eps → (0,0,0,1)); `rotate(q, v)` | Vector3 |

- Note the unit mismatch: **MathRotateAroundAxis, AgentIncRot and AgentIncYRot take degrees; `Quaternion(axis, angle)` takes radians.**
- The CRT `sinf`/`cosf`/`asinf` are the SSE2 libm versions (they compute in double internally). Dart `math.sin` on the widened value, rounded to float, should match except for rare 1-ulp cases (Open).

## C. Group 3: properties, containers, chores, dialogs, script helpers, saves

### C0. Key facts
1. **Agent property chain**: see A, "Agent property chain". X's write target is R (`GetKeyInfo(create)`, `MakeKeyLocal` and `ClearKeys` follow +0x4c), so keys created or made local through `agent.mProps` land in the runtime props. Camera.lua relies on this: `PropertyMakeLocal(cam.mProps, k)` … later `PropertyIsLocal(AgentGetRuntimeProperties(cam), k)` [PROVEN 0x42b150, 0x42d6b0, 0x4ec410].
2. **`PropertyMakeLocal` writes through `KeyInfo_SetValue` on a fresh KeyInfo. That KeyInfo has no type yet, so the equality guard is skipped. Key callbacks therefore fire (deferred) with the unchanged value**, on the target set and on inheriting children such as X. [PROVEN 0x42d818 → 0x42d160 → 0x42d43a]
3. **`PropertyClearKeys` also deletes every key-callback record on the set** (Lua and C++ alike) and fires no callbacks. [PROVEN 0x42e8e0 → 0x42fbc0]
4. **Container tables alias the live value inside the owning KeyInfo** (a parent's, if the key isn't local) [PROVEN 0x51a1c8 → 0x5193ab → 0x51eac0].
   - So `ContainerClear` and `ContainerInsert*` mutate shared data in place, with no callbacks.
   - Scripts call `PropertyMakeLocal` first.
5. **`ChoreSetLength` mutates the shared, cached Chore resource** (+0x20). Values ≤ 0 recompute the length from the contents, and −2 means "grow only".
   - `ControllerSetLength` touches only the controller (+0x3c).
6. **`DlgGetNodeName` always returns `"?anonymous?"`.**
   - `DlgGetExchangeNodeSpeakerNames` returns the lines' **landb `mPrefix`** strings (e.g. "OLIVIA"), sorted and unique.
   - `ActorToAgent` maps these case-insensitively through prefs "Agent Map" = `_agents.amap` ("OLIVIA" → "Olivia").
   - **The slice does not yet carry `_agents.amap`.**
7. Keyframe value strings use the type's ToString: **bool → "True"/"False"** (QuickTimeEvent compares `== "True"`), float → `"%f"`, int32 → `"%ld"`.
8. **`QueryEventLog` always returns a table** (possibly empty), so the scripts' `if not result` checks never fire. `ResourceGetURLAsLocal` always returns nil, and `IsEditorMode` always returns false.

PropertySet layout learned:
- +4 flags;
- +0xc/+0x10/+0x14: key-callback record list (count/head/tail; record: key +8, dirty +0x10, Callbacks +0x14);
- +0x1c: parent std::list (node+8 = HOI);
- +0x2c: children;
- +0x38: key tree (KeyInfo: key +0x10, type MCD +0x18, value +0x1c inline when the size is ≤ 0x1c);
- +0x44: HOI;
- +0x4c: write target.

Data census [LOCAL, all PropertySets in the treehouse slice JSON]: no set has flag 0x01000000 (synchronous callbacks) or 0x10000 (see Import).

---

### C1. Properties
**PropertyMakeLocal(set, key)** 0x749120
- **Arguments:** `LuaToHandle_PropertySet(1)`, `LuaToSymbol(2)`. A table key, such as ChoreUtilities passing a container, gives CRC 0 → false.
- **Owner:** `PropSet_FindKeyOwner(set,key,includeSelf=1)` 0x42ab50 searches the set itself, then its parents depth-first.
- **Returns 1 boolean** [PROVEN]:
  - false if the set is missing, the key is missing (ScriptError), or the owner == set ("already local");
  - otherwise it calls `PropSet_MakeKeyLocal` 0x42d6b0, sets set+4 |= 0x100 unless bit 0x200 is set, and returns **true**.
  - For `agent.mProps` the owner is never X itself, so the call returns **true even when the key is already local in R** (MakeKeyLocal is then a no-op).
- **MakeKeyLocal** [PROVEN 0x42d6b0]:
  - if +0x4c loads, recurse into it;
  - otherwise `GetKeyInfo(flags 4)`; do nothing if the key is missing or already own;
  - else create a KeyInfo (0x42af50) and:
    - **an ordinary or container type** → `KeyInfo_SetValue(copy of the parent's value)`, a deep copy through the type's copy op (INFERRED for containers such as prefs "DLC" Map);
    - **an embedded PropertySet** → a new empty embedded set, flags 0x800000/0x1000000 copied, then **`AddParent(original embedded set)`** (0x42b910): an inheriting copy, not a deep copy.
- **Callbacks:** deferred key callbacks fire once with the same value (headline 2).
- **Scripts** [LOCAL]:
  - Camera.lua:54 (camera-change hidden/disabled agent lists; this steers "Game Selectable" → logic-relevant);
  - Look.lua:152 ("Scene: Location Info" on look-at proxies; render);
  - prefs "DLC" (DLCStatus/ConnectedContentManager);
  - ButtonMash (QTE);
  - SubProject/Assets/Tools are tool-only.

**PropertyGetKeyType(set, key)** 0x7482e0
- `PropSet_GetKeyType` 0x42b490 returns the MCD with parents searched.
- `MCD_GetTypeName` 0x439ff0 cleans the name with 0x439ab0, which deletes "class ", "struct ", "enum " and "std::".
- Returns **a Symbol userdata** of that name (CRC64 of the lower-cased name), or **nil** when the set or key is missing [PROVEN].
- Names match the .prop type names (`Map<String,String,less<String>>`, `PropertySet`, `bool`, …), so return `Symbol(stored type name)`.
- **Scripts:** PersistentLogic `== "Map<String,String,less<String>>"` (Symbol `__eq`, tool path); PropertyPresets `SymbolStringCompare(…,"PropertySet")` (agent setup); `SymbolToString(...)` gives "" (tool).

**PropertyAddMultiKeyCallback(set, keySource, fn [, searchParents=true])** 0x74a290
- **Arguments:**
  - set = `LuaToHandle_PropertySet(1)`;
  - keySource: arg2 nil → none, else `LuaToHandle_PropertySet(2)`;
  - fn: `lua_isstring(3)` with a non-empty string → **global looked up at registration** (`LUAFunction_SetName` 0x4428d0: getglobal on main + ref; nil → ref −1, never called); otherwise a ref of the value (0x4426d0). An empty string takes the value path;
  - arg4 is read only if nargs > 3 (`toboolean`).
- **Keys:** `PropSet_GetKeys(keySource if it loads, else set, searchParents)` 0x429a30, the same collector as PropertyGetKeys (CRC order).
- **Per key:**
  - a new `LUAPropertyKeyCallback` (0x442a50) with its own ref;
  - +0x28 = the key's MCD (stored; `Call` 0x442e00 doesn't use it);
  - **registered on `set`** (arg1, not on keySource);
  - a duplicate (`HasKeyCallback`) → ScriptError, deleted.
- Returns nothing. Dispatch is as in REPORT-engine Q4 (deferred; ScriptThread; (Symbol key, current value)).
- **Scripts:** LightComposerCommon:170 (`agent.mProps, nil, fn`: lighting); Logic.lua `LogicAddCallback` (no callers).

**PropertyRemoveMultiKeyCallback** 0x74a8d0
- Same argument parsing and key enumeration. Builds a temporary callback per key and calls `PropSet_RemoveKeyCallback` 0x428a40, which matches on key, set and ref or `rawequal`.
- A miss is silent. Returns nothing [PROVEN].

**PropertyImportKeyValues(dst, src [, filter])** 0x749420 and **PropertyImportLocalKeyValues** 0x749620
- Both parse `LuaToHandle_PropertySet` 1, 2 and (if nargs ≥ 3) 3. Both return nothing. They do nothing if dst or src is missing.
- They call `PropSet_Import(src, recurseParents, addParents, filter, overwrite=1)` 0x42d9a0 with (1,1) for Import and (0,0) for ImportLocal [PROVEN]:
  1. **src's own keys**, skipped if src+4 & 0x10000 (never set in the data):
     - skip keys with no value;
     - if the filter **loads**, require `ExistsKey(filter, key, parents)`; an unloadable filter means no filter;
     - then `GetKeyInfo(dst, key, create)` + `KeyInfo_SetValue`.
     - This **creates missing keys**, unlike PropertySet. Values go to dst's own map or to its write target; the equality guard applies; **callbacks are deferred**.
  2. **Import only, for each src parent P in list order:**
     - recurse `Import(P, 1, 1, filter, overwrite=0)`: P's keys are added only if `!ExistsKey(dst,key,parents)` (0x401960 → SetValue);
     - then, unless dst already has P as a direct parent, `dst.AddParent(P)`. With a filter, only P == filter.
     - Net effect: dst gets local copies of all src keys plus src's parents.
- AddParent probably marks newly visible keys (0x42b910 calls PropKeyChanged, INFERRED).
- **Scripts:** PropertyPresets:36 (`Import(PropertyGet(runtimeProps,key), presetValue)`: writes into the embedded set wherever it lives); LightComposerCharacter (lighting); Tools (tool).

**PropertyClearKeys(set)** 0x747e40 → `PropSet_ClearKeys(clearCallbacks=1)` 0x42e8e0 [PROVEN]
1. Deletes **all key-callback records of `set`** (0x42fbc0).
2. Walks the +0x4c chain to its end and frees **every own key** of that last set. Parents and children are untouched. Nothing fires. Returns nothing.
- **Scripts:** ChoiceStats (menu), PersistentLogic/SceneDelta/AutoPlay (tool). Not on the treehouse path.

**PropertyGetValuePropertySet(set, key)** 0x74b220
- Returns the **Handle table of the set that owns the key's effective value**: itself or an ancestor, depth-first (`FindKeyOwner` 0x42ab50, pushed as Handle<PropertySet>).
- **nil** if the set or key is missing [PROVEN].
- **Scripts:** Constraint.lua compares it with a cached handle by identity, so the port must return the cached handle table.

### C2. Containers
**ContainerClear(c)** 0x6f8e50
- c = a ScriptObject container (or a HOI wrapping one).
- `while count(vfunc+8) > 0: RemoveElement(0)` (vfunc+0x48), **in place**: no callbacks, no override, no modified flag. Returns nothing [PROVEN].
- `PropSet_PushKey` sets KeyInfo+0xc |= 8 and SO+0x24 = owner when it pushes a container [0x51a1e6]; its effect is open.
- **Scripts:** Camera (camera lists), Group, ChoreUtilities (idle remap; its MakeLocal is broken, so it clears the shared value), Utilities.

**ContainerGetElementName(c, i)** 0x6f8c90
- i = `(int)tonumber` (trunc). Returns **1 string**:
  - for arrays, `sprintf("%d", i)` with no bounds check (DCArray vfunc+0xc 0x8cb7a0);
  - for Maps, the i-th key in key order (0-based; i ≤ 0 → the first; out of range → "") (0x4245e0);
  - a missing container → "" [PROVEN].
- **Scripts:** Utilities `ContainerReplace` (`tonumber(name)` decides array vs keyed); PropertyPresets/Crafting/Tools (tool).

### C3. Chores and controllers
**ChoreGetLength(chore)** 0x76c8f0
- Returns Chore+0x20 (`mLength`, float), or **0 (a number)** if the chore is missing [PROVEN].
- **Scripts:** Drag, ReticleCameraControl, SceneLoader (inactive in retail).

**ChoreSetLength(chore, len)** 0x76c9f0 → `Chore_SetLength` 0x6ebb00 [PROVEN]
- **len > 0:** mLength = len.
- **Otherwise (≤ 0 or NaN):** mLength = `Chore_ComputeLength` 0x6eba10, the max over resources with flag +0x9a of the last block end and the animation lengths. For **len == −2**: the old length is kept if it was larger.
- **Mutates the shared resource.** Later ChorePlays copy the new length; existing controllers keep theirs.
- Returns **true** iff the chore loaded.
- **Scripts:** mostly tool CreateResource paths; ListBoxWidget, Credits, BlockBuilding.

**ChoreGetMasterCut(chore)** 0x770820 → `Chore_GetMasterCut` 0x6ec000
- If flag 0x40 and +0xf0: recurse into the owner.
- Otherwise: the first resource with flags & 0x4000 → its embedded chore; else **the chore itself**.
- Returns that chore's Handle table (`Chore_GetHandle` 0x768390, chore+0xc0), or nil [PROVEN]. Matches `ChoreData.masterCut`.

**ChoreGetBaseChore(chore)** 0x770610 → 0x6eb9c0
- Flag 0x40 → +0xf0 (the owning chore), else itself. Returns the Handle table or nil [PROVEN].
- **Scripts:** LookAtUtilities/ReticleCameraControl (tool); QuickTimeEvent uses MasterCut.

**ChoreGetPropertyKeysAsStrings(chore, agentName, propName)** 0x76ced0 [PROVEN]
- Arguments 2 and 3 use `tolstring`; agent tables → "" → nil.
- **Lookup:**
  - chore agent by name (0x6eb6c0);
  - the resource **named after the agent** (0x6f4b60), whose Animation is 0x853b70;
  - the **first** value interface whose name Symbol == Symbol(propName), cast to KeyframedValueInterface.
- **Result:** one **flat 1-based table**: per key `time (number), tangentMode (integer, sample+0xc), valueString`.
  - valueString is MetaOp 0x17 ToString: bool "True"/"False" 0x43b3f0, float "%f" 0x43b500, int32 "%ld" 0x43bc00.
  - Types without the op skip that key.
- nil if nothing is found or the interface has no keys.
- **Edge:** keys exist but none converts → (table, nil).
- **Scripts:**
  - QuickTimeEvent: stride 3, `key == "True"/"False"`, `tonumber(keys[i])`;
  - ChoredMovement: `string.lower(v[3])=="true"`, `v[1]` = time.
  - Not on the treehouse path (QTE).

**ChoreGetBlockingKeysTable(chore, agentName)** 0x76d640 [PROVEN]
- Uses the resource **`"<agentName> blocking"`** (0x6f4e50).
- For every value interface with `flags & 0xff000000 == 0x04000000` (Transform):
  - it **creates a table**;
  - the index counter is shared across tables;
  - per key, 9 numbers: `time, tangentMode, pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w` (sample +0x0, +0xc, +0x20..0x28, +0x10..0x1c).
- nil if nothing is found. ChoredMovement uses stride 9 with `[i+2..i+4]` = position.
- LightComposerCharacter passes names from ChoreGetAgents (lighting only).

**ControllerSetLength(c, len)** 0x74c170 → 0x5fc260
- Controller+0x3c = (float)tonumber(len); nil → 0, which Kills at the next Update (< 1e‑4). No time change. Returns nothing [PROVEN].
- **Scripts:** Subtitle `OnSetSize` and Inventory scale (UI layout, render).

**ControllerSetSoundVolume(c, v)** 0x74c660 → 0x5fc8e0
- +0x50 = own volume (nil → 0).
- +0x24 = effective = own × parent's +0x24.
- If changed, propagate down the children (+0x84/+0x88) through 0x5fc5c0. Immediate. Returns nothing [PROVEN].
- Add to C0: +0x24 effective sound volume and +0x50 own sound volume.
- **Scripts:** GameDialog:591/609 mutes a cloned crossfade controller. The audio port must scale chore sound events by the controller's effective volume.

**AgentGetControllers(agent)** 0x7888f0
- Finds the agent node's **AnimationManager** component (MCD 0x6153d0; members mpAgent, mpControllers).
- Returns a **1-based table of controller tables** in tree order (INFERRED pointer order); `{}` when the agent or manager is missing [PROVEN].
- Only used under `IsToolBuild()` (dead).

**PlayAnimation(agent, anim [, prio=0 [, loop=false [, b5=false]]])** 0x77a8c0 [PROVEN]
- **Arguments:** `LuaToAgent`; anim via 0x735b50 (same template as LuaToHandle_Chore, so `.anm` is appended); later arguments are read only if present (prio is `trunc`).
- **Effect:**
  - get-or-create the AnimationManager (0x61f790);
  - new controller with length = anim+0x18, priority, 0x40 per loop, 0x08000000 per b5 (meaning open);
  - add the animation to the manager (0x95fae0), SetName(anim name), **Play** (fresh);
  - no scene binding.
- Returns the controller table, or nil if the agent or anim is missing.
- **Scripts:** QuickTimeEvent_UI only.

### C4. Dialog
All take `LuaToHandle_Dlg(1)`. The object argument goes through `DlgObjID_FromLua` 0x517d50 and the resolver 0x70a3f0 (node by name or id, else child), as in REPORT-api-dialog.

**DlgGetTextNodeText(dlg, obj)** 0x710c80
- `dynamic_cast<DlgNodeText>`, then node+0xe0 LanguageResProxy → `GetText` 0x55a2c0 → the **raw localized landb text** (`mText`, unstripped).
- Returns 1 string, **""** if not a Text node, not found, or missing [PROVEN].
- **Scripts:** Dialog_GetText → reticle verb/noun and inventory labels (display only; `== ""` picks a fallback dlog).

**DlgGetExchangeNodeSpeakerNames(dlg, obj)** 0x7116b0
- Applies only to a node whose type (vfunc+0x10) is **4 (Exchange)**.
- For each entry of type 1 (lines; 0x633a50(1)), the line's LanguageResProxy → `GetPrefix` 0x55a200 → `LanguageResLocal.mPrefix` (e.g. "OLIVIA" [LOCAL landb]), inserted into a `std::set<String>`.
- Returns a **1-based table, sorted and unique** (byte order, INFERRED). **Always a table**: `{}` when not found [PROVEN].
- **Scripts:** AutoFocuser speaker framing (camera, render) → ActorToAgent.

**DlgGetChainHeadNodes(dlg [, folderName])** 0x7100b0 [PROVEN]
- Filter = `Symbol(tolstring(2))` if nargs > 1; with no filter, **folders named "cut" are skipped**.
- Iterates folders in dlg order (0x541d90) and their children in order. Returns each child's **link target** (child+0x10 DlgNodeLink → id at +0x18, i.e. the chain's Start node) as `"dlg_id: N"` (0x513850). Null ids are skipped.
- 1-based table. **Dlg missing → returns nothing (0 values).**
- The exe dereferences a NULL name when arg2 is an explicit nil (crash); the port should treat that as no filter.
- **Scripts:** SceneLoader (inactive in retail), RichPresence/Tools (tool).

**DlgGetNodeName(dlg, obj)** 0x710350
- Resolves the object, then discards it and **always pushes `"?anonymous?"`** [PROVEN]. Tools.lua's `== ""` checks never hold.

### C5. Script, symbol and type helpers
**DoString(text)** 0x753220 (adds to Q7)
- `tolstring(1)`: a non-string or nil gives "", an empty chunk run as a thread, 0 results.
- The text is **cut at the first NUL** (strlen into String).
- Results: `settop(0)`, `checkstack(n)`, then n strings (["FAILED"] on a compile error) [PROVEN].
- No shipped script uses the results. Only `SaveLoadPostSave` and scene code call DoStringImpl internally.

**RenderDelay(n)** 0x72d630 [confirmed]
- `[0xdd3d80] = max(cur, trunc(tonumber(n)))` (nil → 0, signed). Returns nothing.
- While the counter is > 0 and rendering is enabled, each frame's render is skipped and decrements it; a real render resets it to 0 [0x655ab2–0x655b09].
- `RenderIsRendering` 0x72cd90 reads it. Logic: none. It **does matter for capture parity** (GameDialog uses 5, Game.lua uses 10).

**SymbolStringCompare(sym, str)** 0x707d40
- Returns the boolean `LuaToSymbol(1) == Symbol(tolstring(2) or "")` (CRC64 of lower-case, so case-insensitive). A Symbol as arg2 → "" → CRC 0 [PROVEN].

**TypeName(v)** 0x753e90 [PROVEN]
- By `lua_type`: "nil", "boolean", "lightuserdata", "number", "string", "function", "userdata", "thread"; no argument → "".
- A table that is not a ScriptObject → "table".
- A ScriptObject table (`IsScriptObjectTable` 0x511b10: `t.__ScriptObject` is userdata) → `SO_GetTypeName` 0x4f1100:
  - a HOI → `"Handle<" .. MCD name .. ">"` (e.g. "Handle<Chore>");
  - else the MCD name: "PlaybackController" (Drag.lua relies on this); an agent gives "Agent" and a container "ContainerInterface" (INFERRED).
- A dead agent table → "table".

**CRCToSymbol(s)** 0x753cd0 [PROVEN]
- `tolstring(1)` (numbers become "%.14g"; nil → "") → `_strtoui64(s, NULL, 10)` (0x64c660): leading spaces and sign allowed, stops at the first non-digit, overflow → 0xFFFFFFFFFFFFFFFF.
- Always returns a Symbol userdata.
- **Scripts:** GameDialog:1007 `CRCToSymbol(string.sub(choiceNode, 9))` on the **choice path** (logic-relevant).

**ActorToAgent(actorName)** 0x78bf70 → 0x7c8d20 [PROVEN]
1. AgentMap from prefs **"Agent Map"** (String, 0x9d4fb0; project_general.prop = `_agents.amap` [LOCAL]). If it has entries (0x9d3a90), iterate `maAgents` in key order and return the first entry whose **`mzActor` equals the name case-insensitively** (0x434e30) → **`mzName`**. Not found → "".
2. Otherwise fall back to prefs "Actor to Agent Map" (absent in S1) → ScriptError → "".
- Always 1 string. Data [LOCAL amap, 175 entries, unique actors]: `OLIVIA→Olivia`, `JESSE→Jesse`, `PETRA→Petra`, ….

### C6. Save, bundles and resources (emulate with the in-memory user store)
**SaveLoadPreSave()** 0x717ed0 → 0x55b690
- Depth `[0xdf835c]++`. On 0→1: show the save overlay (0x48bf40(0xdfa060,1)) and platform vfunc +0x14c. Returns nothing.

**SaveLoadPostSave()** 0x717f00 → 0x55bb40 [PROVEN]
- Depth `--`. On reaching 0:
  1. platform vfunc +0x150;
  2. **if the save-finished String `[0xd98e54]` is non-empty → `DoStringImpl(it)` synchronously** (a nested ScriptThread on the current coroutine or main). **The engine does not clear it**; Lua's `SaveLoad_CheckForCloudSync` clears it itself;
  3. hide the overlay.
- Returns nothing.

**SetSaveFinishedCallback(code)** 0x718530 → 0x55bc80
- `[0xd98e54] = tolstring(1)` or "" (nil clears). It is a **code string**, not a function name. Returns nothing.
- **Treehouse path:** `SaveLoad_Checkpoint` → `SaveMe` (full saving on PC) → Set…("SaveLoad_CheckForCloudSync('saveslot1.bundle', true)") → Pre → SaveBundle_* → `Save(bundle)` → Post → the callback runs (`IsPlatformWin10()` false; prefs cloud keys) [LOCAL SaveLoad.lua:171, 783].

**BundleCreateResource(bundle, name)** 0x717610 [PROVEN]
- bundle = `LuaToHandle_ResourceBundle` 0x7171e0 (`.bundle` appended); name = `tolstring(2)`; the type comes from the **name's extension** (0x436210 → `MCD_FromExtension` 0x439580).
- `ResourceBundle_FindOrCreate` 0x7d7b40:
  - **an existing name → its handle**;
  - otherwise append a new empty resource of that type;
  - bundle+0x28 == 0 → empty.
- Returns the Handle table, or **nil** (bundle missing, unknown extension, or empty).
- Used on the checkpoint path (`metadata_slot.prop`, `metadata_save.prop`, nested `*.bundle`).

**Unload(res)** 0x743dc0
- `LuaToResourceHandle` 0x516bd0 (string = address with no extension added, Symbol = CRC, HOI table).
- `HOI_Unload` 0x40e660 refuses silently if the resource is not loaded, its lock count +0x44 > 0, it was touched this frame (+0x2c == `[0xdd2834]`), or flags +0x24 & (0x2001 | 0x1000 | 0x4), i.e. **non-purgable**. Otherwise it destroys the object. Returns nothing.
- **Port:** drop the cached object unless non-purgable or locked; the next load re-reads the store.

**ResourceDelete(res)** 0x743ff0
- Same handle conversion. Returns **false** if there is no HOI, it is unloaded and flagged 0x2000, or it doesn't exist (0x40dd00). Otherwise `ObjCache_Delete` 0x4572b0. Returns a boolean.

**ResourceCopy(src, dst)** 0x745570
- Both arguments use `tolstring` and address parsing (`bundle!res` works, SaveBundles.lua:142).
- A known type → ObjCache copy (0x455f50 / 0x457a90). Otherwise a raw stream copy. Same location and name → true. Returns a boolean (details INFERRED).

**ResourceGetNames(mask)** 0x746720
- `[0xdf8290]` master location → vfunc+0x1c (names, StringMask(arg1)) into a `std::set<String>`.
- Returns **1-based names with extension, sorted, always a table** (mask case-folding and sort order INFERRED).
- Uses: `"saveSlot*.bundle"` (menus), tool globs.

**ResourceGetURLAsLocal(x)** 0x743cb0
- **Always nil** (ScriptError) [PROVEN]. `_resourcedescriptions_project.lua`'s `nil .. localDir` would raise; that file is tool-only.

**ResourceSetNonPurgable(res, b)** 0x743ea0
- b = `toboolean(2)`. **Loads the resource synchronously**, then `HOI_SetNonPurgable(b)` 0x40d430. Missing → ScriptError. Returns nothing.
- Port: a flag that only gates Unload.

**SavePrefs()** 0x743c10 → `GameEngine_SavePrefs` 0x408260
- Writes `prefs.prop` to the user location (skipped when the exe is "autorun.exe"). Returns a **boolean** (success).
- Port: persist the prefs store and return true.

**QueryEventLog(estore, query)** 0x777f00
- arg2 must be a table, else ScriptError. Query entries are `{tag=Symbol-able, data=number|Symbol}`.
- **Always returns a table**: `[i] = {id=int, tag=decimal-CRC string (Symbol c_str 0x43a6d0 = "%llu"), data=typed value | number | nil}`. Empty when nothing matches or no log [PROVEN shape; matching INFERRED].
- Uses: slot repair, menus, stats (off the treehouse path).

### C7. Stubs and one-liners
- **IsEditorMode()** 0x74f480 → `false` (constant) [PROVEN].
- **NewGame(script)** 0x718b60
  - Collects the **enabled (0x5ef310) and bootable (flags & 0x8) sets** and calls `ResetGame_Impl(script, thoseNames)` 0x55ba10, so the step-10 set diff changes nothing and the scripts are just reset.
  - Returns nothing. Used only in debug/AutoPlay [PROVEN; agrees with REPORT-boot].
- **Execute(op, file, params, dir, show)** 0x752940
  - `ShellExecuteW(NULL, op, file, params, dir, SW_* parsed from arg5)`.
  - Returns an **integer**: the result if > 32, else −1.
  - No shipped script calls the global. **Port: return −1 and never launch anything.**

---

### C8. Census extras (hit at boot, not in the assignment)
- **SaveGameToBundle(bundle)** 0x718960 [PROVEN shape]
  - The bundle handle comes from 0x7171e0 (a `.bundle` HOI or name) and is loaded.
  - `SaveGame` 0x55c660 serialises the game state into the **in-memory** bundle synchronously: a "Saving" overlay/timer, then the **Writeback Cache** resource set's modified sets and the scene agent state (0x498990/0x494240). Details INFERRED.
  - Returns a **boolean** (false if the bundle is missing or won't load). The file is written later by `Save(bundle)` (SaveBundles.lua:56–57, 111).
  - Port: snapshot the logic/runtime props into our user store and return true.
- **EventLogActive(name)** 0x775cf0 → a boolean: does the event-log manager (0x578210/0x578220) hold a log `name`.
- **EventLogCreate(name, tagsTable, resourceName, size)** 0x777620 → creates it (tags read with `lua_next`; an `.estore` under `<User>`) and returns nothing.
- These are the per-slot choice-statistics logs (EventLog.lua:40–44, gated by `IsLicensed()` = true). `QueryEventLog` reads them. They have no effect on treehouse logic; model them as an in-memory set of names (Active becomes true after Create).

## D. Group 4: input, cursor, picking, screen/camera, render, pathing, platform

Group 4 is terse where only rendering or platform state is involved. **EngineQuit** is the one binding here that returns its own arguments (it never calls settop).

### D0. Key facts
1. **There are three coordinate spaces, and a letterbox quirk.** [PROVEN 0x489720, 0x4897b0, 0x4897d0, 0x489820, 0x566fa0, 0x654a80, 0x654dc0]
   - **Window size** W_w × H_w is stored at `[0xdd3d60]`/`[0xdd3d64]`.
   - **Render size** W × H is stored at `[0xdd3d58]`/`[0xdd3d5c]`. It is the window letterboxed to the forced 16:9.
   - **Letterbox offset** is `((W_w−W)/2, (H_w−H)/2)`.
   - "Screen pos" and "logical screen pos" are the **same space**: normalized 0..1 over the render area, origin top-left, x right, y down. The z component is the view-space depth.
   - The quirk: `CursorGetPos` returns `(px − off)/W_w`, i.e. it divides by the *window* size, while the pick path maps back with the *render* size plus the offset.
   - These agree only when there is no letterbox. The `project_gamewindow.prop` default "Window Size" is 1024×768 [LOCAL], which is 4:3. **Run the port with a 16:9 render target equal to the window.**
2. **Projection formula** [PROVEN Camera::WorldToScreen 0x5f8430; same math in 0x5f87a0; inverse 0x5f8b20]:
   - `v = conj(camWorldQuat)·(p − camWorldPos)`; `z = v.z` (0 becomes −1e−6).
   - `f = (H/2) / tan(0.5 · FOV · 0.75·π/180)`, where FOV = `cam+0x16c × cam+0x168` (the same product CameraGetFOV returns).
   - `sx = (W/2 − v.x·f/z)/W`; `sy = (H/2 − v.y·f/z)/H`; the result is `(sx, sy, z)`.
   - The inverse at depth d is `view = ((W/2 − W·x)·d/f, (H/2 − H·y)·d/f, d)`, then `world = camPos + q·view`.
   - `cam+0x164` (aspect) is read but its value is discarded (`fstp st(0)`).
   - Check these against mcsm_runtime's exe projection.
3. **RenderIsRendering steers threads**, so the render-skip counter must be modelled.
   - It is `[0xd892f0]` (RenderEnable, data = 1) AND `[0xdd3d80] ≤ 0` [PROVEN 0x72cd90].
   - The render step (0x655d90 → 0x655a90) decrements the counter and skips the render while it is > 0. It is not consumed on frames with dt ≤ 0.
   - These raise it to at least the given value:

   | Setter | Value |
   |---|---|
   | RenderDelay | n |
   | **CameraActivate binding** | 1 [0x7724bb] |
   | **Scene camera-layer removal** | 1 [0x49b5c0, called from ChoreInst 0x7de9d0] |
   | ChoreInst render-delay field | [0x7dcf12] |
   | LoadGame | 3 |
   | resume from suspend | 4 [0x403f0f] |
   | NavCam | [0x80f97d] |

   - CameraLens.lua:351 and CameraCutDetector.lua:112 spin `while not RenderIsRendering() do Yield() end` [LOCAL].
4. **PathAgentToAndWait yields exactly like ChorePlayAndWait.** It waits on the path controller's +0x8c end list (0x6f7280 → 0x6f6e90).
   - The path controller is **Killed**, not finished: PathMover::SetPath(null) 0x9c7a70 Stops it, clears it, then calls `PlaybackController_Kill` (sync +0x8c).
   - The waiter therefore resumes nested, inside the PathMover Periodic update (step 19), in the frame after arrival. It also resumes inside PathAgentStop, and inside a new PathAgentTo, which first does SetPath(null).
   - No walk boxes, an unbuildable path, or a path of length 0 → PathAgentTo returns nil and AndWait returns at once without yielding.
5. **Input events queued during dispatch are handled in the same frame.**
   - The event loop re-reads the count `[0xdd8c9c]` after every event [0x5749f2].
   - When a pending mapper is merged, dispatch synthesizes a **0x320 rollover event** targeted at that mapper, for the agent under the cursor (`[0xdd8ca8]`), if any [0x5747ab–0x574811]. This adds to the REPORT-api-engine InputMapperActivate notes.
6. **Platform_PC slots used here** (vtable 0xc4291c, object `[0xdd3cc4]`):

   | Slot | Function | Address | PC behaviour |
   |---|---|---|---|
   | +0x04 | IsConnectedToInternet | 0x5a6100 | `WSAStartup` + `gethostbyname("www.google.com")` ≠ NULL. A real, blocking DNS lookup |
   | +0x20 | OpenURL | 0x5a6750 | Steam overlay, else `ShellExecuteExW` |
   | +0x98 | HasGamepad | 0x5a6560 | `[0xdf8fa2]`, set only by the DirectInput joystick enumeration at 0x577264 |
   | +0xa0 | IsVKeyPressed | 0x5a6570 | `GetAsyncKeyState(vk) ≠ 0` |
   | +0xd4 | OpenHelpUI | 0x69a080 | no-op |
   | +0xd8 | OpenAchievementUI | 0x837830 | Steam overlay "Achievements" only if Steam `[0xe10ab0]` |
   | +0xe4 | ReportProgress | 0x43e100 | no-op |
   | +0xe8 | ReportEpisodesCompleted | 0x43e100 | no-op |
   | +0xec | IncrementChoiceMade | 0x69a080 | no-op |
   | +0xf0 | IncrementTimesDied | 0x69a080 | no-op |
   | +0xf4 | SetUserContext | 0x5a6700 | Steam rich presence 0x8377a0 |

### D1. Input
**InputMapperIsActive(map)** 0x759620
- The handle comes from 0x75b780 (`.imap`); it loads synchronously if needed.
- Returns the boolean mapper+0x38. This is the SetActive flag, so it is **true from InputMapperActivate onward, even while the mapper is still pending**.
- An unloadable handle → false. [PROVEN]
- D1: Navigate.lua:138 stops path-and-use when the "Navigate" map is inactive. This steers logic.

**InputMapperQueueEvent(code, type [, agent [, n]])** 0x75a640
- Arguments: `code = (int)tonumber(1)`, `type = (int)tonumber(2)`. The agent is `LuaToAgent(3)` and is read only if nargs ≥ 3. Argument 4 is read with `tointeger` and **discarded**.
- The event is queued only if `1 ≤ code ≤ 0x402`, and the queue function 0x56f820 adds it only if input is enabled (`[0xdd3d3f]`).
- Event fields: x, y = cursor 0's logical position (0x5675a0, or (0,0) if there is no cursor); the agent; device field +0x10 = 4; no target list.
- In the handler's event table, `controller` = the mapping's controller if it is not −1, otherwise **4** [PROVEN 0x574413–0x57442a].
- Returns nothing.
- Called from a handler (step 6) → dispatched in the same frame. Called elsewhere → next frame's step 6.
- D1: only Input.lua:91/94, from the gamepad trigger handler. Dead without a pad.

**InputMapperClear(map)** 0x759bd0
- Destroys every mapping with 0x56f790: unrefs the cached handler (+0x24), clears the C++ callbacks (+0x28) and the handler string. Then sets count +0x40 to 0.
- Active and pending state is unchanged. Returns nothing.
- D1: only in Reticle.lua `CreateAssets` (inside `IsToolBuild`). Dead.

**InputMapperAddEvent** 0x759cd0 adds to REPORT-api-engine D. It parses by nargs through a jump table [0x759fe8]:

| nargs | Arguments parsed |
|---|---|
| 2 | (code), type = 0 |
| 3 | (code, type) |
| 4 | + handler = `tolstring(4)` |
| 5 | + controller = `(int)tonumber(5)` |
| other | appends a mapping (0, 0, "", −1) |

- Retail D1 callers are all tool-guarded `CreateAssets`. KeyboardInput.lua:56 calls it only if the `.imap` file is missing (menu text entry).

**InputPCIsVKeyPressed(vk)** 0x759040
- `vk = (int)tonumber`. It maps VK → engine code (0x838a20), then the platform vfunc +0xa0 maps code → VK (0x839090) and calls `GetAsyncKeyState(vk) ≠ 0`. Returns a boolean.
- The test also catches GetAsyncKeyState's "pressed since last call" bit. That is why Input.lua:170–171 calls it twice; the second call effectively means "down now".
- Dart: return the host key-down state for the VK.
- D1: Input_IsLeftMousePressed (Swipe, VirtualStick) and KeyboardInput (shift). Not on the treehouse path.

**InputPlatformSupportsEvent(code)** 0x759470 — boolean. [PROVEN, plus the table in 0x56faa0]
- `[0xdd8cac]` is null → false.
- The remap bitset is {0x200–0x20f, 0x300, 0x301, 0x330, 0x331}.

| Code | Result |
|---|---|
| 0x200–0x20f | HasGamepad |
| 0x300, 0x301, 0x330, 0x331 | true |
| 0x400–0x402 | HasGamepad |
| 0x310 | true |
| anything else | false |

- D1: Input.lua:121 `Input_HasLeftStick` = `(1024)` = **HasGamepad**, false on a PC without a pad. Navigate.lua:153 only consults it when not using the cursor.

**InputPCMouseButtonsAreSwapped()** 0x7590b0 → boolean `GetSystemMetrics(SM_SWAPBUTTON) ≠ 0`. Normally false.

**IsJoystickXbox()** 0x759010 → boolean `[0xdf8fa2] && [0xdf8fa0]` (a DirectInput pad was found and it is an Xbox pad). False without a pad. Button.lua:322 picks icons with it.

### D2. Cursor
**CursorGetPos([idx = 0])** 0x766270
- Returns a **Vector3 userdata** `((px − offX)/W_w, (py − offY)/H_w, 0)` from the cursor's stored window pixel position (+4/+8). It is (0,0) if there is no renderer `[0xe02d4c]`.
- No such cursor → silent error and **nil**.
- D1: Input.lua:186 (mode switch on mouse move); ReticleController.lua:93/125 (mouse reticle delta); Reticle and Swipe.

**CursorSetAtScreenCenter([idx])** 0x766450
- Sets the cursor to `(trunc(w·0.5), trunc(h·0.5))` of the renderer rect (vfunc +0x14).
- Cursor::SetPos 0x566ee0 stores position + letterbox offset immediately (so CursorGetPos sees it at once) and warps the OS cursor (renderer vfunc +0x18).
- Returns nothing. No cursor or no renderer → silent error.
- D1: ReticleController.lua:109, every update while reticle selection is enabled. "Enable Mouse Reticle" = true and "Use Cursor" = true in `project_settings.prop` [LOCAL].

**CursorGetAgent([idx = 0])** 0x7674b0 → agent table or nil. It picks at the cursor pixel with selectable-only = true and no scene filter (0x655120 → 0x654f10). Button.lua:90 uses it for hover.

### D3. Picking and collision
The pick core is 0x654f10(px, py, selectableOnly, scene) → 0x81e540 → 0x81cc30. [PROVEN in outline; internals INFERRED]
- It needs a renderer and renderer vfunc +0x10 to be true.
- It walks render objects. It skips:
  - objects with renderObj+0x30 = 0 when selectable-only is set;
  - hidden agents (+0xb0);
  - hidden scenes (scene+0x31);
  - objects not in the scene filter;
  - scenes with +0x32 = 0;
  - lower scene priority (0x4941c0; the best starts at −10000).
- It ray-tests from the camera through the pixel (0x5f39e0, 0x5f9040).
- It returns the agent of the frontmost hit (renderObj+0x28).

| Function | Arguments → returns | Notes |
|---|---|---|
| **AgentAtScreenPos(pos [, sel = true [, scene]])** 0x77bd20 | pos = LuaToVector2 0x517fd0 (`{x,y}` table or Vector3) → agent or nil | `px = trunc(W·x + offX)`, `py = trunc(H·y + offY)`, then the pick. ReticleSelection.lua:30–43 |
| **AgentAtLogicalScreenPos(pos [, sel = true [, scene]])** 0x77bf40 | → agent or nil | Float pick 0x655020 → 0x81a560 (a separate implementation; no renderer-ready check). Reticle.lua:407/932, ReticleSelection.lua:346 |
| **IsAgentAtLogicalScreenPos(agent, pos)** 0x77cee0 | → boolean | Finds the agent's render object, then hit-tests 0x81b9c0. No agent or no render object → false. Reticle.lua:855/859 |
| **AgentIsUnderCursor(agent)** 0x77ce00 | → boolean | Hit-tests that agent's render object at the cursor-0 pixel (0x6551f0 → 0x81af90). No occlusion or selectable test (INFERRED). No agent or no cursor → false. Combat only |
| **AgentCollide(a, b)** 0x77d3d0 | two LuaToAgent → boolean | See below |
| **AgentContaining(a, b)** 0x77d8a0 | → boolean | As AgentCollide but containment test 0x9b86f0(boxA, worldA, boxB, worldB): a's box contains b's (INFERRED direction). LightComposerCharacter.lua:153 picks the key light (render) |

**AgentCollide details** [PROVEN structure; test internals INFERRED]
- It uses each agent's **Selectable** component (MCD 0x6d5800, RTTI `.?AVSelectable@@`). The box is at +0x10 (min) and +0x1c (max). The source is the "Extents Min"/"Extents Max" props (INFERRED).
- Each box is placed in its node's world transform after refreshing the world cache.
- 0x9b9330 does a bounding-sphere reject, then an OBB separating-axis test.
- false if either agent or either Selectable is missing.
- **Steers logic:** Trigger.lua:261 (hidden-target loop in Trigger_OnExitCamera) and :306 (chore trigger re-entry), plus Chase and Combat.

### D4. Screen and camera queries
Shared rules:
- No agent → **nil**.
- The agent's scene has no camera (Agent::GetCamera 0x4ec240 = Scene_GetCamera(agent.scene)) → **Vector3(0,0,0)**. The constant 0xdd3ef8 is in BSS.
- No renderer → WorldToScreen gives zero.

| Function | Arguments → returns | Semantics |
|---|---|---|
| **AgentGetScreenPos(a)** 0x77f6b0 | → Vector3 / nil | WorldToScreen(agent world position, node+0x4c). CombatJesse, ReticleSelection |
| **AgentGetLogicalScreenPos(a [, camAgent])** 0x77f940 | → Vector3 / nil | Same math through 0x5f87a0. The camera is camAgent's Camera component (MCD 0x4d6800) if nargs ≥ 2, else the scene camera. A non-camera arg2 → null-camera deref in the exe; treat as zero. UI.lua:108 (ui_pin agents, `ui_inventory.scene` [LOCAL]); Reticle; Drag |
| **AgentGetSelectionScreenPos(a)** 0x780530 | → Vector3 / nil | WorldToScreen(world Selectable centre), else agent world position. Button.lua:124/235 (layout) |
| **AgentGetSelectionCenter(a [, world])** 0x786920 | → Vector3 / nil | Local `(min+max)/2` of the Selectable box. World (rotation + translation, no scale) **only if nargs == 2 and arg2 is truthy**. No Selectable → nil. **Logic:** Navigate.lua:142 (face target after the path), Look.lua:27, Menu |
| **AgentIsOnScreen(a)** 0x787af0 | → boolean | Camera frustum test of the Selectable OBB (0x5f7260). False if there is no agent, camera or Selectable. LightComposerCharacter.lua:166 (skip rig update) and AutoFocuser (render) |
| **AgentGetCorner(a, n)** 0x788440 | n = `(int)tonumber` → Vector3 | Local Selectable corner: bit0 ? min.x : max.x; bit1 for y; bit2 for z. No Selectable → (0,0,0). **A missing agent dereferences null** in the exe; Dart should return (0,0,0). AutoFocuser.lua:149 |
| **AgentDistanceToScreenPos(a, pos)** 0x785b30 | pos = LuaToVector3 → number | Minimum 2D distance from pos to the 12 projected edges of the Selectable box (0x5f87a0 per corner; edge list 0x77b1a0). **+inf** with no agent, camera or Selectable. ReticleSelection.lua:116 |
| **AgentGetPixelScale(a)** 0x785450 | → number | Default 1.0. With a camera: `0.2 · z · tan(0.5 · FOV · 0.75π/180 · aspect)` where aspect = cam+0x164 if > 0, else W/H (0x5f9380). Reticle dot size |
| **AgentRotateToLocal(a, v)** 0x7874b0 | v = LuaToVector3 → Vector3 / nil | `conj(worldQuat)·v`. **Logic:** DirectControl.lua:163 (move direction) |
| **AgentSetWorldPosFromLogicalScreenPos(a, pos [, depth [, camAgent]])** 0x77fc40 | → nothing | See below |
| **AgentSetWorldPosFromScreenPos(a, pos [, depth])** 0x781b50 | → nothing | Same, always with the scene camera. Reticle.lua:235, Crafting |
| **CameraGetLogicalScreenPos(cam, worldPos)** 0x773790 | → Vector3 | 0x5f87a0. No agent or no Camera → (0,0,0). Button.lua:148–183 (gamepad neighbour layout), Reticle |
| **CameraGetScreenPosFromWorldPos(cam, worldPos)** 0x7724d0 | → Vector3 / nil | Same math, but no Camera → silent error and **nil**. AutoFocuser, ClickText |
| **CameraGetWorldPosFromLogicalScreenPos(cam, pos, depth)** 0x7738d0 | → Vector3 | depth = `max(depth, near +0x174)` then 0x5f8b20. No camera → (0,0,0). Reticle.lua:746 |
| **CameraGetFOV(cam)** 0x7729c0 | → number | `cam+0x16c × cam+0x168` (float32). No agent → 0; no Camera → silent error and 0. CameraCutDetector.lua:40/68 (cut detection → Callback_OnCameraCut; render/camera) |
| **CameraSettle(cam [, b = true])** 0x7728c0 | → nothing | Arg 2 is read only if nargs == 2. NavCam component (0x772200, `.?AVNavCam@@`) +0xe2 = b; if b, snap with 0x8115f0. No NavCam → no-op. ReticleCameraControl |
| **ScreenToViewport(pos)** 0x74f7c0 | pos = LuaToVector2 → Vector3 / nil | No renderer → nil. Else `pix = trunc(pos·(W_w, H_w))`, then `((pix − off)/(W, H), 0)`. Identity (pixel-quantized) when there is no letterbox. Reticle, Crafting, Swipe |

**AgentSetWorldPosFromLogicalScreenPos details**
- depth comes from arg 3 (default 0). If depth < 0.001, the agent's current view-space z is used. The result is then clamped to at least near (cam+0x174).
- 0x5f8b20 gives the world point. The node world position is written **immediately** (converted to parent-local, listeners notified). No property write.
- No agent → no-op. No camera → null deref in the exe; Dart should no-op.
- D1: UI.lua:114 SetPinPos snaps ui_pin agents to x = 0 or 1. Reticle and Drag also use it.

### D5. Render, device, overlay, shader, light and audio
| Function | Returns | Notes |
|---|---|---|
| RenderGetScreenResolution() 0x72d2d0 | **plain table `{x = W, y = H}`** (PushVector2Table) | Render size (letterboxed). Input.lua:79/188 compares it to detect a resize |
| RenderGetAspectRatio() 0x72d3b0 | number float32(W/H); 16:9 → ≈1.7777778 | AspectRatio.lua:12 sets aspect-agent chore time `clamp((r − 4/3)/(4/9), 0, 1)` = 1. UI layout |
| RenderIsRendering() 0x72cd90 | boolean | Headline 3 |
| GetDeviceDimensions() 0x74fa30 | **Vector3(W, H, 0)** | VirtualStick only |
| GetDevicePhysicalSize() 0x74faa0 | **Vector3(0,0,0)** always | Read only on the Android path (Utilities.lua:110) |
| GetAverageFrameTime() 0x74eb40 | number `[0xdd3cf4]` | Mean of the positive slots of a 64-slot ring (index = frame number & 63) of the final game dt, updated only when dt > 0. The first such frame after `[0xd892a0]` (data 1; set by SetTimeScale) only clears the ring. Initial value 0 [0x5ab356–0x5ab418]. CameraCutDetector.lua:63, Chase |
| OverlayShow(overlay, show) 0x6fede0 | nothing | 0x48bf40(handle, show ? 0 : 2). SaveLoad save/cloud icons. Render only |
| ShaderOverrideTexture(a, texOld, texNew) 0x7386d0 | nothing | Render. Button, Inventory |
| ShaderRestoreAllTextures(a) 0x73a950 | nothing | Render |
| ShaderHideTexture(a, tex, hide) 0x7383c0 | nothing | Render. Button.lua:522 |
| ShaderSetLightGroup(a, group [, b]) 0x737950 | nothing | b is read only if nargs == 3. Sets "Render Lighting Groups". Render. LightComposerCharacter.lua:579, Emitter |
| LightAddGroup(a, group) / LightRemoveGroup 0x7374c0 / 0x737710 | nothing | Read-modify-write of the agent's "Light Groups" Set<Symbol> through KeyInfo_SetValue (deferred callbacks; equal value → no-op). Also logs to ScriptOutput. Render. LightComposerCharacter.lua:582/639–640 |
| MeshGetDiffuseTexture(mesh) 0x72b010 | Handle<T3Texture> HOI table or nil | Button.lua:498/515 |
| SoundStartMusicDriftForSceneChange(scene) 0x773a80 | nothing | LuaToScene → audio system `[0xdf5e30]` → 0x7935f0 sets drift flag +0x3c on that scene's music entries (they keep playing through the scene close). **On the path:** Game.lua:398 (Game_EndScene, at the ForestStage hand-off). Audio only |

### D6. Pathing and walk boxes (logic: freewalk, path-to-use, triggers)
**Components**
- **PathMover** (MCD 0x725560, `.?AVPathMover@@`). PathAgentTo, PathAgentToAndWait, PathAgentIsPathing, PathAgentSetSpeedScale and PathAgentStop all call get-or-create 0x7256e0, so **these calls create a PathMover as a side effect**. It is a Periodic (vtable 0xc4ff68, Update 0x9c7bc0), so it updates in step 19 ahead of DlgManager.
- **PathTo** component (MCD 0x725110): +0x10 radius, +0x14 use direction.
- **Walk boxes source:** agent props key **"Walk Animator - Walk Boxes"** (Symbol `[0xdd59e8]`) if that handle loads, else scene+0x134 (0x724ae0). The treehouse scene props set "Walk Boxes" = `adv_forestTreeHouse.wbox` [LOCAL `adv_forestTreehouse.prop`]; that this is what scene+0x134 holds is INFERRED.

**PathAgentTo(a, pos)** 0x7257f0
- pos = LuaToVector3 0x518100; unconvertible → (0,0,0).
- PathMover::PathTo 0x9c83d0 runs in this order:
  1. SetPath(null). This kills the previous path controller, so its waiters resume now.
  2. Resolve walk boxes; none → null.
  3. Build the path 0x6c65b0 from the agent world position; failure → null.
  4. Path length 0x6e8e40 ≤ 0 → null.
  5. Otherwise create a PlaybackController named `"<agent> - Path mover controller"`: flags 0x40000 | 0x40, scene time scale, priority `[0xd892dc]`, contribution 1, linked to the WalkAnimator (0x6153d0 / 0x95fae0), played.
- Returns the **controller table** or **nil**. No agent → nil.

**PathAgentToAndWait(a, pos)** 0x725970
- Same as PathAgentTo; if there is a controller: 0x6f7280 (wait flag 0x40 on +0x8c), then `lua_yieldk`. Returns nothing.
- Release is per headline 4: arrival → the next frame's PathMover update (`dist ≥ length`) → SetPath(null) → Stop + **Kill** → resume nested in step 19. Also released by PathAgentStop or a new PathAgentTo.
- On the main state it raises "attempt to yield…" (silent), like ChorePlayAndWait.

**PathMover::Update(dt)** 0x9c7bc0 [PROVEN outline]
- `dt·sceneTimeScale` (scene+0x20).
- `dist += walkSpeed(+0x2c, from the WalkAnimator forward mixer) · dt · speedScale(+0x70)`, clamped to [0, max].
- Then 0x9c7410 places and faces the agent along the path (INFERRED).

**PathAgentIsPathing(a)** 0x727470 → boolean: controller(+0x64) exists and has active flag 0x01000000 (byte +0x2f) [0x9c7400]. No agent → false. **Logic:** Navigate_IsPathing (Navigate.lua:252), Trigger.lua:460.

**PathAgentSetSpeedScale(a, s)** 0x7276c0 → nothing. PathMover+0x70 = (float)s **unless s == 0** (nil → 0 → ignored; NaN is stored). Navigate.lua:60/66 ("Player - Walk/Run Speed").

**PathAgentStop(a)** 0x727530 → nothing. SetPath(null): Stop + Kill, which releases waiters synchronously. Navigate StopPathing; combat AI.

**PathAgentFacePos(a, pos)** 0x725c60 → nothing. Target = the agent's local horizontal plane (`local = conj(q)·(pos − p)`, `local.y = 0`, back to world). Node::FacePoint 0x6b1c80 writes the local rotation **immediately**; there is no turn interpolation. DirectControl.lua:179, Navigate.lua:142.

**PathAgentGetWalkBoxes(a)** 0x727fe0 → Handle<WalkBoxes> HOI table (PushTypedValue) or nil (also nil with no agent). Agent.lua:86, DirectControl.lua:155, Game.lua:734.

**PathAgentGetUsePosition(a, target)** 0x727790 → **Vector3**
- `target.worldPos + normalize(target.worldQuat · (target.PathTo.dir or (0,0,1))) · (a.PathTo.radius + target.PathTo.radius)`. Missing radii count 0.
- Either agent missing → (0,0,0). Agent.lua:85, Game.lua:734.

**WalkBoxesPosOnWalkBoxes(pos, radius [, wbox [, height = −1]])** 0x72e9d0 → **Vector3**
- With nargs == 2 the bottom scene's walk boxes are used. With nargs ≥ 3, arg 3 is used even if it is nil.
- **No or unloadable walk boxes → (0,0,0).**
- 0x6c50b0 depends on height:
  - height ≠ −1 → raycast **down** from `pos + (0, height, 0)` (0x6c4bd0);
  - height = −1 → nearest legal point over the triangles (0x6c1c60). It skips tris with flag 0x60 and defaults to pos itself; zero triangles leaves (0,0,0).
- **Logic:** DirectControl.lua:155 (height 1 → legal step), Agent.lua path helpers, Game.lua:734.

**WalkBoxesGetClickPos([wbox | _, scene])** 0x72e500 → Vector3 or nil

| Call form | Walk boxes / scene used |
|---|---|
| nargs == 1 | arg 1 = walk boxes, bottom scene |
| **nargs == 2** | **arg 1 ignored**; scene = LuaToScene(arg 2) and its walk boxes |
| otherwise | the bottom scene |

- It casts a ray from the scene camera through the cursor-0 pixel onto the walk boxes. A miss → (0,0,0).
- No walk boxes or no scene → silent error and nil.
- Agent.lua:99 AgentPathToCursor has no caller in the views [LOCAL].

**AgentGetForwardAnimVelocity(a)** 0x7566e0 → number
- `|WalkAnimator::GetForwardVelocity|` 0x6db7c0. WalkAnimator MCD 0x4f05c0.
- It temporarily forces the forward controller (+0x60) to contribution 1 and active, samples the forward animation's (+0x64) root-motion velocity (anim vfunc +0x20) at the controller time, scales it by +0xa4, and restores the controller.
- Returns 0 with no agent, no WalkAnimator or no forward animation.
- **Logic:** DirectControl.lua:153 (move speed), Trigger.lua:355 and Game.lua:737 (preload timing; `dist / v` gives inf when v = 0).

### D7. Platform, network and engine (PC GOG retail)
| Function | Returns | PC answer |
|---|---|---|
| PlatformIsConnectedToInternet() 0x719800 | boolean | +0x04: true iff DNS resolves www.google.com (blocking). Not reached on the slice path |
| PlatformOpenURL(url) 0x71d300 | nothing | Event-log "Platform Open URL", then +0x20 (ShellExecuteExW on GOG). Menus and ClickText |
| PlatformReportProgress(f) 0x719530 | nothing | +0xe4 no-op |
| PlatformReportEpisodesCompleted(n) 0x719580 | nothing | +0xe8 no-op. SaveLoad.lua:762 |
| PlatformReportIncrementChoiceMade() 0x7195d0 | nothing | +0xec no-op. **GameDialog.lua:348 on every choice** |
| PlatformReportIncrementTimesDied() 0x719610 | nothing | +0xf0 no-op |
| PlatformStartVideoRecording() 0x719ff0 | nothing | Empty binding |
| PlatformVideoRecordingReady() 0x71a020 | **false** (constant) | |
| PlatformSetUserContext(ctx, value) 0x71be00 | nothing | +0xf4 Steam rich presence; no effect on GOG (INFERRED). Not even called on GOG: RichPresence.lua:70 sets no platform because IsRunningSteam is false |
| PlatformOpenAchievementUI() / PlatformOpenHelpUI() 0x71a0b0 / 0x71a050 | nothing | +0xd8 (Steam only) / +0xd4 no-op. Then they `yield` iff the current thread has wait flags & 0x7f0, which never happens on PC. Called on the main state they read a null thread |
| NetworkAPICloudSyncUserData(loc, fileSetTable, cbName, b4, b5) 0x7012b0 | boolean (request accepted) | See below |
| NetworkAPICloudSyncResolveLocationConflict(loc, bUseLocal, cbName) 0x700f20 | boolean | Same mechanism |
| NetworkAPICloudSyncContent(…4 args) 0x7018b0 | | Starts a ScriptThread; DownloadManager and PatchManager only |
| RegisterSuspendCallback(fn) 0x74fb10 | nothing | See below |
| ResourceAdvancePreloadBatch([n = 1]) 0x743c60 | nothing | `[0xd88a4c] += n` (preload batch counter). Death.lua:55 |
| EngineQuit() 0x74ed30 | **its own arguments** (no settop) | `PostQuitMessage(1)` |
| ResetEngine() 0x74ef60 | nothing | `[0xd8837c] = (f & ~0x70) | 0x20`, `[0xdd140c] = 1`: the main loop exits and the engine reboots. Menus only |

**NetworkAPICloudSync\* details** [mechanism PROVEN 0x700c10 → 0x6f8450]
- They return false if NetworkAPI `[0xdf54c4]` is null or the request is rejected.
- On completion the named global is queued as a thread-safe named call (step 11, ScriptThread) with `(bool, string, bool, bool, bool, bool)`.
- **Not reached on D1:**
  - "Menu - Enable Cloud Saves" = false [LOCAL `project_menu.prop`];
  - "TT User" = false [LOCAL `user.prop`]; SaveLoad.lua:850–856 returns before any network call.

**RegisterSuspendCallback details**
- Appends to list 0xdd1538.
- It fires only from the WndProc on **WM_POWERBROADCAST** (0x218): wParam 4 (PBT_APMSUSPEND) → 0x403d50(1); wParam 7 (PBT_APMRESUMESUSPEND) → 0x403d50(0) [0x4f5cc9, 0x4f52c0].
- Each callback runs as a ScriptThread (0x512b40) with one bool argument (true = suspend, INFERRED), outside the frame steps. Resume also sets render delay ≥ 4.
- UI.lua:214 registers it only `if IsPlatformAndroid()`, so it **never fires on PC**.

## Implementation checklist (Dart, `mcsm_game`)

**Group 1 and 2 (agents, scenes, math)**
- [ ] `IsScriptObject` = table and `t.__ScriptObject` (metamethod-aware) is userdata. Dead agent → false; dead controller → true.
- [ ] `AgentGetScene`, `SceneFind` → the identity-stable scene handle table (SceneFind loads by name, appending ".scene"); nil on failure. `SceneGetAgentNames` → sorted (byte order), deduplicated, 1-based name table, or 0 values. `ScenePreload` / `ShaderOverride*` → no-ops returning nothing.
- [ ] `PropertyIsLocal` = the key owner (own keys first, then parents depth-first) is the set itself.
- [ ] Agent prop chain: agent props → transient → runtime (persistent, find-or-create by `"<agent>:<scene>"`) → scene props (AgentInfo) → class props.
  - `AgentGetSceneProperties` = AgentInfo props; `AgentSetSceneProperty` writes there; `AgentGetClassProperties` returns **multiple values**; `AgentGetTransientProperties` = the transient set.
  - Write propagation reaches `agent.mProps` callbacks.
- [ ] `AgentCreate`:
  - nargs-gated optionals; pos/rot only from Vector3 userdata (rot in degrees via SetEuler); scene defaults to SceneGetBottomScene; hidden → "Scene: Start Visibility" = not hidden; transient default **true**.
  - AgentInfo find-or-create by name; an existing live agent is returned.
  - New agent: name tree, then the pending list, then **synchronous pending setup** (setup callbacks as main pcalls) and a **property flush** before returning.
  - In an inactive scene the agent stays pending until activation or step 9.
- [ ] `AgentDestroy` = queue; at processor step 1 (or scene close) run the destroy callbacks (ScriptThread, argument = the live agent table) → nil the table fields → remove the AgentInfo.
  - Scene close destroys agents in AgentInfo order, drops transient AgentInfos, then flushes.
- [ ] `AgentAddOnDestroyCallback`: functions only, appended, no dedupe.
- [ ] `AgentIsValid` → true or nil.
- [ ] Node model per agent: local quat/pos, lazy world cache with listener invalidation, parent⊗local, no scale. Setters write the node only (no property) and invalidate.
  - `AgentGetForwardVec`/`RightVec` default to the **local** quat; (0,0,1) and (−1,0,0).
- [ ] Euler: `SetEuler` (Y⊗Z⊗X, double products, then normalise) and `GetEuler` (the 0.499 singularities, **+π/2 for both poles**); degree constants 57.2957763671875 and 0.0174532924. AgentGet/SetRot are local, AgentGet/SetWorldRot are world.
- [ ] Attach/Detach through the runtime-props "Scene: Location Info", with synchronous `PropProcessCallbacks` on the runtime set. keepWorld default true; the false path uses the stored Location Info transform. Parent/Children/Attachments/ParentNode return shapes as given.
- [ ] `SceneCaptureAgentInfo` (mask 1/2/all) → scene props; `SceneRestoreAllAgents` = AgentRestore(all) per agent; `SceneSetAgentStartPosition` edits the scene props only.
- [ ] Vector library:
  - exact float32 op order; the eps rule (1e‑20) for normalise/setlength;
  - `VectorNormalize(v, nil)` → zero; `VectorProject` with a zero b → NaN; `VectorCompare` uses `< 1e‑8`;
  - in-place functions only mutate Vector3 userdata;
  - `Vector(4 or more args)` returns its arguments;
  - `VectorGetYawDelta` = atan2(cross.y, dot) of the normalised vectors, in radians.
- [ ] Quaternion library:
  - `Quaternion(dir)` = look rotation (identity on a degenerate vector, as a deliberate deviation);
  - `Quaternion(axis, rad)`; `Quaternion(4 numbers)` truncates to integers;
  - 3 or ≥5 args → returns its arguments;
  - `QuaternionGetEuler` in radians; `QuaternionComposite` = a⊗b; `MathRotateAroundAxis` in degrees.
- [ ] `AgentGetAnglesTo` → (yaw, pitch) in degrees from the Polar of the local direction (eps → r = 1; zero → (0, −0)).

**Group 3**
- [ ] **Property model:**
  - write-target link (agent.mProps → runtime → scene props): create-on-write and MakeLocal land in the runtime set;
  - FindKeyOwner (self, then parents depth-first).
- [ ] **PropertyMakeLocal:**
  - true/false rules (false if missing or already own; true otherwise, even as a no-op through the write target);
  - deep copy for ordinary and container values; embedded PropertySet = a new set + AddParent(original);
  - +4 |= 0x100;
  - **queue key callbacks** with the unchanged value.
- [ ] **PropertyClearKeys:** drop every key-callback record of the set and the keys at the end of the write-target chain; no callbacks.
- [ ] **Import / ImportLocal:**
  - own keys created or overwritten (filter by existence only if the filter loads), standard SetValue (equality guard, deferred callbacks);
  - Import also: per parent, recursively add missing keys and then add the parent to dst (filter → only the filter parent).
- [ ] **PropertyAdd/RemoveMultiKeyCallback:** per-key callbacks on arg1 with the keys of arg2 (or arg1); name resolved at registration; searchParents default true.
- [ ] **PropertyGetKeyType:** Symbol(type name) or nil. **PropertyGetValuePropertySet:** the owner's cached handle table or nil.
- [ ] **Containers:**
  - tables alias the owning KeyInfo's value;
  - Clear in place;
  - GetElementName: `"%d"` for arrays, i-th key for maps, "" if missing.
- [ ] **Chore:**
  - GetLength (0 if missing);
  - SetLength mutates the shared chore (≤ 0 recompute, −2 max), returns a boolean;
  - MasterCut/BaseChore through `ChoreData` (masterCut; a cut → its owner);
  - KeysAsStrings: flat stride-3 table with "True"/"False", "%f", "%ld";
  - BlockingKeys: stride 9 from the `"<agent> blocking"` Transform keys.
- [ ] **Controller:** SetLength (+0x3c only); SetSoundVolume (own × parent, propagated; mcsm_audio must apply it).
- [ ] **Dlg:**
  - TextNodeText = raw landb text or "";
  - SpeakerNames = sorted unique mPrefix (always a table);
  - ChainHeadNodes = link targets as "dlg_id: N", skip the "cut" folder when unfiltered, nothing if the dlg is missing;
  - NodeName = "?anonymous?".
- [ ] **ActorToAgent:** load `_agents.amap` (prefs "Agent Map"); case-insensitive mzActor → mzName; "" otherwise. **Add `_agents.amap` to the slice export.**
- [ ] CRCToSymbol (strtoui64 base 10), SymbolStringCompare, TypeName table above, RenderDelay counter (for captures).
- [ ] **Saves:**
  - Pre/Post depth counter; Post at depth 0 runs the stored code string synchronously via DoString and leaves it set;
  - BundleCreateResource find-or-create by extension type;
  - Unload honours non-purgable and locks;
  - ResourceDelete/Copy booleans; ResourceGetNames sorted table;
  - SavePrefs → true; QueryEventLog → a table; ResourceGetURLAsLocal → nil; IsEditorMode → false; Execute → −1; NewGame = ResetGame(script, enabled bootable sets).

**Group 4**
- [ ] **Coordinates.** Use one normalized render-area space. The port should run window = render = 16:9, so offset = 0 and W_w = W.
  - CursorGetPos → `Vector3(px/W, py/H, 0)`, or nil with no cursor.
  - ScreenToViewport → identity, pixel-truncated.
  - RenderGetScreenResolution → `{x = W, y = H}` plain table.
  - GetDeviceDimensions → `Vector3(W, H, 0)`.
  - RenderGetAspectRatio → float32(W/H).
- [ ] **Projection and unprojection** as in headline 2. The no-agent, no-camera and no-renderer defaults follow section D exactly: nil vs zero Vector3 vs +inf vs 1.0.
- [ ] **Pick service** `pick(px, py, selectableOnly, scene)` over render objects. It must honour agent hidden, scene hidden and scene priority; the hit shape is open.
  - Used by AgentAtScreenPos, AgentAtLogicalScreenPos and CursorGetAgent; plus a per-agent hit test for IsAgentAtLogicalScreenPos and AgentIsUnderCursor.
  - Without mouse input these only matter for reticle and hover state.
- [ ] **Selectable box** per agent (from "Extents Min/Max"), giving AgentCollide (sphere reject + OBB SAT), AgentContaining, AgentGetSelectionCenter (world only when nargs == 2), AgentGetCorner, AgentIsOnScreen (frustum) and AgentDistanceToScreenPos.
- [ ] **Render-skip counter** `[0xdd3d80]`:
  - max-raise from RenderDelay, CameraActivate (1), camera-layer removal (1), the ChoreInst field, LoadGame (3) and resume (4);
  - decrement in the render step only when dt > 0;
  - RenderIsRendering = enabled && counter ≤ 0.
- [ ] **GetAverageFrameTime:** 64-slot ring of positive dt; reset by SetTimeScale.
- [ ] **Input:**
  - IsActive = the activation flag (pending counts);
  - QueueEvent with code range 1..0x402, cursor x,y, controller 4 and same-frame dispatch when queued inside a handler;
  - Clear;
  - IsVKeyPressed = host key down;
  - PlatformSupportsEvent rule (1024 → hasGamepad = false);
  - MouseButtonsAreSwapped = false; IsJoystickXbox = false.
- [ ] **PathMover:**
  - get-or-create on every PathAgent* call;
  - PathTo = clear old path (Kill → waiters resume) → walk boxes → path → controller, or nil;
  - Update in the Periodic list: speed = walk-anim velocity × scale × scene dt;
  - arrival → next-frame Kill;
  - AndWait = ControllerWait on that controller;
  - IsPathing = controller active; SetSpeedScale ignores 0; Stop = Kill.
- [ ] **FacePos** = immediate yaw set. **RotateToLocal** = `conj(q)·v`.
- [ ] **Walk boxes:**
  - GetWalkBoxes = agent "Walk Animator - Walk Boxes", else scene "Walk Boxes";
  - PosOnWalkBoxes: zero vector when there are none, downward raycast when height is given, nearest point otherwise;
  - GetUsePosition formula;
  - GetClickPos argument quirk (nargs == 2 uses the scene's walk boxes).
- [ ] **AgentGetForwardAnimVelocity** = root-motion speed of the WalkAnimator forward animation at its time × scale; 0 if none.
- [ ] **Stubs:**
  - nothing: OverlayShow, Shader*, Light* (but Light*Group writes "Light Groups" if we model lighting via props), CameraSettle (NavCam), SoundStartMusicDrift (route to mcsm_audio drift flag), all PlatformReport*, StartVideoRecording, SetUserContext, OpenURL, OpenAchievementUI/HelpUI (no yield), RegisterSuspendCallback (store, never fire), ResourceAdvancePreloadBatch, ResetEngine (no-op or engine reboot);
  - PlatformVideoRecordingReady → false;
  - PlatformIsConnectedToInternet → false by default (deterministic; see Open 5);
  - NetworkAPICloudSync* → false with no callback;
  - EngineQuit → host quit, returning its arguments;
  - GetDevicePhysicalSize → `Vector3(0,0,0)`;
  - MeshGetDiffuseTexture → texture HOI table or nil.

## Open

**Groups 1 and 2 (lead)**
1. **AgentDuplicate** 0x4a4790: the meanings of booleans 3..7, the renamer call (pcall 0x5121e0 with the child name), and the child recursion. Not on the treehouse path: Look.lua is not among the loaded modules (REPORT-boot 6.3).
2. **"Agent Properties" (X)**:
   - the name's field order;
   - whether its find-or-create (0x5392a0 / 0x455fc0) reuses an older X for a re-created agent; if so, `agent.mProps` keeps its handle table identity across scene reloads (INFERRED);
   - whether the engine ever writes E (agent+0x5c) on the treehouse path, which would shadow R.
3. **Other agent-lifecycle steps**:
   - 0x55c170 (deferred-attachment resolution inside pending setup, INFERRED);
   - 0x497100 (called after Agent::Destroy in delete and close);
   - the other Agent::Destroy callers 0x49c1aa and 0x73b556;
   - AgentInfo+0x94 (a template/reference scene: AgentInfo copy plus agent+0xb1).
4. **CRT bit-exactness**: `sinf`/`cosf` 0xb50782/0xb5062b, `asinf` 0xb56573 and `atan2` 0xb56930 are the SSE2 libm routines. Dart's double `sin`/`atan2` rounded to float should match except for rare 1-ulp cases; a differential test against these routines is advisable before relying on bit-exact Euler round trips.
5. **Unnamed flags**: class-prop exclusion (set flags bit 0x10000); scene+0x94 bit 0 (forces runtime props flag 0x200); the AgentInfo-props parent rule when the prop has flag 0x2 (0x49a0f0 adds the prop's parents instead of the prop).
6. **AgentGetChildren**: the exe pushes an integer key with no value if a child node has no owning agent (stack imbalance). Whether skeleton bone nodes hang under the agent node (they would list the agent itself) was not checked.
7. **AgentRemovePropertyKeyValues** 0x784420: argument roles and its exact effect (tool-side only).
8. **Quaternion(dir)** with a degenerate direction pushes uninitialised stack memory in the exe; the port uses identity.

**Group 3**
1. KeyInfo+0xc |= 8 and SO+0x24 owner set when a container is pushed [0x51a1e6], and `KeyInfo_SetValue`'s HOI mark (0x40d430(1), +4 |= 0x400000): effects not traced.
2. Which keys AddParent's PropKeyChanged marks, and what its argument flags mean (PropertyAddGlobal passes (1,1,0,0), MakeLocal (0,1,0,0)).
3. ~~Whether the agent props X really is the 0x4a9660 set.~~ Resolved (A): 0x4a9660 is the self-handle of the embedded set E (agent+0x5c), X's parent. X is agent+0x58 and its write target is R.
4. Container deep copy on MakeLocal for Map<String,PropertySet> (prefs "DLC"): copy-op semantics INFERRED.
5. ResourceGetNames sort comparator and mask case; AgentGetControllers order; QueryEventLog matching rules (+0x21 == −1 test); ResourceCopy stream path.
6. ToString formats for Symbol, Vector and Handle values in ChoreGetPropertyKeysAsStrings (only bool, float and int32 verified).
7. PlayAnimation arg5 (controller flag 0x08000000); the PropertySet flag 0x10000 that skips own keys in Import.
8. TypeName for agents and containers ("Agent", "ContainerInterface") is INFERRED from the MCDs passed to SO_GetOrCreate.

**Group 4**
1. **Pick and hit-test internals:** 0x81cc30 (pixel), 0x81a560 (logical), 0x81af90 / 0x81b9c0 (single agent). Open questions: bounding box vs mesh; the meaning of renderObj+0x30, scene+0x32 and the priority rule 0x4941c0.
2. **Walk-box geometry:** nearest point 0x6c50b0 / 0x6c1c60 (meaning of radius; triangle flag 0x60), raycast 0x6c4bd0, path build 0x6c65b0 (graph search?), per-frame placement 0x9c7410, and the old-path branch of 0x9c7a70 (+0x68/+0x78 → 0x4097b0 writes something to agent props).
3. **WalkAnimator internals:** the forward-animation velocity vfunc +0x20 and offset terms (0x6db7c0); the path speed source 0x5fc620; WalkAnimator ↔ path controller linkage (0x95fae0).
4. **Unconfirmed sources:** scene+0x134 being the scene agent's "Walk Boxes"; the Selectable box coming from "Extents Min/Max" (0x6d7790 sets those as module defaults).
5. **PlatformIsConnectedToInternet:** faithful is "online iff DNS works". It is a product choice whether the port reports true; nothing on the treehouse path calls it.
6. **Camera-space conventions:** view-space sign (+z in front is INFERRED from the near clamp) and camera-local axes. Reconcile with the SP3f exe projection before relying on sx/sy handedness.
7. **Input-enable gate `[0xdd3d3f]`:** set by thunks 0x9f19f0 (0), 0x9f1a00 (1), 0x9f1a90 (1) and 0x9f1ab0 (0), data refs 0xc64910–0xc64954, probably focus handlers. It gates both QueueEvent and dispatch. Extends REPORT-api-engine Open 8.
8. **AgentDistanceToScreenPos:** edge clipping behind the camera, and whether a point inside the hull returns 0, are not traced.

## Helper addresses (for names.tsv)

**Groups 1 and 2 (lead)**

| Area | Name → address |
|---|---|
| Conversions | IsVector3UD 0x511da0 · LuaToVector3Copy 0x518100 · LuaToQuaternion 0x5153e0 |
| Constants | Vector3_Zero 0xdd3ef8 (bss) · Quat_Identity 0xd894c4 · Vec_Forward(0,0,1) 0xd893a4 · Vec_NegX(−1,0,0) 0xd8938c · Vec_Up(0,1,0) 0xd89374 · Eps_1e‑20 0xc2d460 · DegToRad 0xc33c6c · RadToDeg 0xc4aa00 · VecCompareEps_1e‑8 0xc3cf30 · Euler_Pole_0.499 0xc4a9e8 |
| Quaternion math | Quat_SetEuler 0x675c90 · Quat_GetEuler 0x676030 · Quat_RotateVec 0x675a00 · Quat_SetDirection 0x677d10 · Polar_FromVec 0x6f7c70 |
| CRT | sinf 0xb50782 · cosf 0xb5062b · asinf 0xb56573 · atan2 0xb56930 · ftol2 0xb50580 · memcmp 0x402ba0 |
| Nodes | Node_UpdateWorld 0x4866c0 · Node_GetValidWorld 0x4815a0 · Node_Invalidate 0x493550 · Node_AttachTo 0x6b1ff0 (wrapper 0x6b2aa0) · Node_Detach 0x6b1fd0 · Node_GetAgent 0x4ad680 |
| Scenes | Scene_GetHandle 0x4ad700 · Scene_CreateAgent 0x4a45f0 · Scene_AddAgentInfo 0x4a41a0 · Scene_CreateAgentFromInfo 0x49cd40 · AgentInfo_SetPropParents 0x49a0f0 · Scene_QueueDestroyAgent 0x496c70 · Scene_DuplicateAgent 0x4a4790 · Scene_CaptureAgentInfo 0x49c670 · Scene_RestoreAllAgents 0x49ccd0 · Scene_FindAgentInfo 0x498990 · Scene_GetAgentNameSet 0x499560 |
| Agents | Agent_Create 0x4ed070 · Agent_ctor 0x4ecbb0 · Agent_Destroy 0x4ee7e0 · Agent_DetachChildren 0x4ed9e0 · Agent_AttachTo 0x4ed470 · Agent_Detach 0x4ed9c0 · Agent_SetProps 0x4ec410 · Agent_Init 0x4ec500 · Agent_GetSceneProps 0x4ecd40 · Agent_GetClassProps 0x4ece70 · Agent_GetTransientPropsHandle 0x4a9660 · Agent_FindOrCreateAgentProps 0x4ede60 · Agent_GetCamera 0x4ec240 · Agent_Rename 0x4eba20 · Agent_LocationInfoKeyCallback 0x4ebfa0 · Agent_FindNode 0x4eeed0 · Agent_CallBoundKeyCallbacks 0x42b7d0 (via 0x42c6a0) · AgentModules_Setup 0x56e950 |
| Callbacks | Callbacks_AddLua 0x632720 · LUAFunction_ctor 0x442840 |
| Globals | pending-agent list count 0xdd5464 / head 0xdd5468 / tail 0xdd546c (link +0x14) · setup re-entry guard 0xdf5170 · global agent-destroy callbacks 0xdf5174 · agent setup callback refs 0xdd5934 (count 0xdd592c) |
| Symbols | "Scene: Start Position" 0xdd5850 · "Scene: Start Quaterion" 0xdd5858 · "Scene: Start Visibility" 0xdd5860 · "Scene: Transient" 0xdd5868 · "Scene: Attached" 0xdd5870 · "Scene: Attach Agent" 0xdd5878 · "Scene: Attach Node" 0xdd5880 · "Scene: Location Info" 0xdd5888 · "Idle Agent Remap" 0xdd5a70 · "Runtime: Visible" 0xdd5418 · "Look-at Target Node Name" 0xdd59d0 |
| Census extras | SaveGame 0x55c660 · LuaToHandle_ResourceBundle 0x7171e0 · EventLogMgr lookup 0x578210/0x578220 |

**Group 3**
- **PropertySet:** PropSet_FindKeyOwner 0x42ab50 · PropSet_MakeKeyLocal 0x42d6b0 · PropSet_ClearKeys 0x42e8e0 · PropSet_ClearKeyCallbackRecords 0x42fbc0 · PropSet_Import 0x42d9a0 · PropSet_SetKeyValueIfMissing 0x401960 · PropSet_AddParent 0x42b910 · PropSet_GetKeyType 0x42b490 · PropSet_GetKeys 0x429a30 · PropSet_GetSelfHandle 0x428f20 · PropSet_IsMyParent 0x428c30 · PropSet_CreateKeyInfo 0x42af50
- **Meta/types:** MCD_GetTypeName 0x439ff0 · TypeName_StripPrefixes 0x439ab0 · MCD_FromExtension 0x439580 · String_GetExtension 0x436210 · String_EqualsNoCase 0x434e30 · MetaToString_bool 0x43b3f0 · MetaToString_float 0x43b500 · MetaToString_int32 0x43bc00
- **Symbols and strings:** Symbol_FromCStr 0x43a660 · Symbol_FromString 0x43a850 · Symbol_CStrDecimal 0x43a6d0 · CRC64_Lower 0x64a620 · StrToU64_Base 0x64c660
- **Script objects:** IsScriptObjectTable 0x511b10 · SO_GetTypeName 0x4f1100 · SO_ForContainer 0x51eac0 · LuaToResourceHandle 0x516bd0 · PushHandleTable 0x515030 · LUAFunction_SetByIndex 0x4426d0 · LUAPropertyKeyCallback_ctor 0x442a50
- **Containers:** DCArray_GetElementName 0x8cb7a0 · MapStrStr_GetElementName 0x4245e0
- **Chores:** Chore_SetLength 0x6ebb00 · Chore_ComputeLength 0x6eba10 · Chore_GetMasterCut 0x6ec000 · Chore_GetBaseChore 0x6eb9c0 · Chore_GetHandle 0x768390 · Chore_FindAgentIndex 0x6eb6c0 · Chore_GetAgent 0x6eb750 · ChoreAgent_GetPropertyAnimResource 0x6f4b60 · ChoreAgent_GetBlockingResource 0x6f4e50 · Resource_GetAnimation 0x853b70 · KeyframedValue_SampleTime 0x9d3530 · KeyframedValue_SampleTangent 0x9d3550
- **Controllers and animation:** Controller_SetLength 0x5fc260 · Controller_SetSoundVolume 0x5fc8e0 · Controller_SetName 0x5fc2a0 · AnimationManager_GetOrCreate 0x61f790 · MCD_AnimationManager 0x6153d0 · AnimationManager_AddAnimation 0x95fae0 (INFERRED) · LuaToHandle_Animation 0x735b50 · LuaToHandle_ResourceBundle 0x7171e0
- **Language resources:** LanguageResProxy_GetText 0x55a2c0 · LanguageResProxy_GetPrefix 0x55a200 · LanguageRes_GetPrefix 0x625ab0 · LanguageRes_GetText 0x625b20
- **Dialog:** DlgObjID_FromLua 0x517d50 · Dlg_ResolveObj 0x70a3f0 · PushDlgObjIDString 0x513850 · DlgObjIDOwner_GetID 0x63b3b0 · Dlg_GetFolder 0x541d90 · Exchange_CollectEntries 0x633a50 · Exchange_GetLine 0x634260
- **Actor map:** ActorToAgent_Resolve 0x7c8d20 · GetAgentMap 0x9d4fb0 · AgentMap_HasEntries 0x9d3a90 · AgentMap_ActorToAgent 0x9d3da0 · ActorAgentMapper_Get 0x7c8b80 · ActorAgentMapper_Lookup 0x7c8880
- **Save/load:** SaveLoad_PreSave 0x55b690 · SaveLoad_PostSave 0x55bb40 · SaveLoad_SetSaveFinishedCallback 0x55bc80 · ResetGame_Impl 0x55ba10 · GameEngine_SavePrefs 0x408260 · ResourceBundle_FindOrCreateResource 0x7d7b40
- **Resource cache:** HOI_Unload 0x40e660 · HOI_SetNonPurgable 0x40d430 · ObjCache_Unload 0x456900 · ObjCache_Delete 0x4572b0
- **Globals:** save-finished String 0xd98e54 · PreSave depth 0xdf835c · RenderDelay counter 0xdd3d80 · "Agent Map" String 0xdd56e8 · "dlg_id: " prefix String 0xdd58cc

**Group 4**
| Area | Helpers |
|---|---|
| Render size | setter 0x489720(winW, winH); render 0x4897b0; window 0x4897d0; letterbox offset 0x489820; aspect 0x489ae0; logical→window pixel 0x654dc0; pixel→window-normalized 0x654a80 |
| Cursor | by index 0x567300 (list `[0xdd4cd4]`); GetLogicalPos 0x566fa0; GetPixel 0x566f60; SetPos 0x566ee0; cursor-0 logical 0x5675a0 |
| Picking | pixel 0x654f10 → 0x81e540 → 0x81cc30; logical 0x655020 → 0x81a560; agent hit 0x6551f0 / 0x6552b0; cursor agent 0x655120 |
| Camera | WorldToScreen 0x5f8430; WorldToLogical 0x5f87a0; LogicalToWorld 0x5f8b20; frustum OBB 0x5f7260; pixel scale 0x5f9380; pixel ray 0x5f9d10; Agent::GetCamera 0x4ec240 |
| Camera fields | +0x164 aspect, +0x168/+0x16c FOV×scale, +0x174 near |
| Components | lookup via node+0x8 list (+0x4 next, +0x8/+0xc name == `[0xdd47e8]`, +0x10 MCD, +0x14 object). MCDs: Selectable 0x6d5800, Camera 0x4d6800, NavCam 0x772200, PathMover 0x725560 (get-or-create 0x7256e0), PathTo 0x725110, WalkAnimator 0x4f05c0 |
| Geometry | LuaToVector2 0x517fd0; LuaToVector3 0x518100; OBB overlap 0x9b9330; OBB contain 0x9b86f0; Node::FacePoint 0x6b1c80; quaternion rotate 0x675a00 |
| Pathing | PathMover SetAgent 0x9c81f0, PathTo 0x9c83d0, SetPath 0x9c7a70, Update 0x9c7bc0, IsPathing 0x9c7400; thread waits on controller 0x6f7280 |
| Walk boxes | scene walk boxes 0x724ae0; GetPosOnWalkBoxes 0x6c50b0; raycast 0x6c4bd0; WalkAnimator forward velocity 0x6db7c0 |
| Input | enqueue 0x56f820; enable setter 0x56f4c0; remapper ctor 0x56faa0 (`[0xdd8cac]`); VK→code 0x838a20; code→VK 0x839090; HandleEvent 0x5742a0; dispatch 0x5746a0; mapping dtor 0x56f790; SetActive 0x570450 |
| Render and frame | render-skip consumer 0x655a90 (in render 0x655d90); render enable `[0xd892f0]` (RenderEnable 0x72cd50); average-frame ring 0xdfa548 → `[0xdd3cf4]` |
| Suspend | list 0xdd1538; fire 0x403d50; WM_POWERBROADCAST handler 0x4f52c0 |
| Network | NetworkAPI `[0xdf54c4]` (0x501070 / 0x501060); completion 0x700c10 → queued named call 0x6f8450 |
| Audio | music drift 0x7935f0 |
