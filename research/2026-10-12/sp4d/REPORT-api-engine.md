# SP4d research B: per-function dossiers for engine API bindings (S1 GameApp.exe)

I worked read-only. Scratch disassembly dumps are in `/private/tmp/claude-502/-Users-nk2-Desktop-mcsm/12269733-ffcf-4f0d-a421-993341074a32/scratchpad/4d-api-b/dis/`, and the helpers are `tools/d.py` (fn.py plus sp4d/names.tsv) and `tools/core.py`.

**Tags.** `[EXE 0x…]` is an address in full_text.asm and `[LOCAL]` is game data or pseudo101. PROVEN means read in the code; INFERRED means deduced.

**Common binding conventions** [PROVEN]
- Every binding below returns `lua_gettop` after `settop(0)` plus its pushes. "Returns nothing" means 0 values.
- The exception is WalkAnimatorUse*: it never calls settop, so it returns its own arguments.
- Errors only select the silent ScriptError channel (REPORT-engine).

## Headlines

1. **`ChorePlay(chore, nil, …)` plays at priority 0, not 100.**
   - The default 100 applies only when nargs == 1.
   - With nargs ≥ 2 the priority is `(int)lua_tonumberx(L, 2)`, and nil gives 0 [0x76be04–0x76be24].
   - GameDialog's `PlayDialogButtonChore` uses the `(chore, nil, "default", name)` form.
2. **Controller flag table resolved** (it settles REPORT-engine open item 6). See C0.
   - 0x4 is "fresh": the first UpdateAll after a Play only clears it and does not advance the controller. `mcsm_chore` already models this as `_fresh`.
   - 0x01000000 is the effective active state, propagated from the root.
3. **End-paused controllers do reach "finished".**
   - At the end they get 0x28 (paused + end). The next UpdateAll fires the +0x8c end callbacks and sets 0x1000 while the controller stays active and paused, so it keeps holding its pose [0x5fdc7f–0x5fdca0 → 0x5fdd68].
   - So an end-paused Exchange does complete (REPORT-executor open item 6).
   - REPORT-engine's "never finish" is wrong; its "+0x8c fires once" is right.
4. **`ControllerFadeOut(c, t[, eased])`: the third argument is the curve, not "kill".**
   - When the fade-out completes, the controller "reaches end" (0x8). The next UpdateAll fires the end callbacks, which release waiters, and finishes it.
   - With `t ≤ 0` or contribution ≤ 0 it finishes immediately: it fires only +0x90 and sets 0x1000. **ControllerWait/ChorePlayAndWait waiters are not released in that case.**
5. **InputMapper order** (settles REPORT-engine open item 2).
   - Activation appends the mapper to a pending list.
   - The pending list is merged at the **tail** of the active list at the start of the next input dispatch.
   - Dispatch walks the active list head to tail, so the oldest activation handles first.
   - Every activation-state change **drops the cached handler refs**, so handler names are re-resolved after a re-activation. This corrects REPORT-engine's "resolved once".
   - `InputMapperDeactivateAll` does not deactivate still-pending mappers.
6. **Camera bindings fire camera-change callbacks synchronously.** CameraPush, CameraPop and CameraActivate do the layer change and then `Scene_OnCameraChanged` 0x49adb0 inside the call.
7. **`AgentHide` on a scene's own scene agent hides the scene.** It sets scene+0x31, the same flag as SceneHide [0x4edc39–0x4edc50].
8. **`ChoreGetAgents` returns a 0-based table `{[0]=name, …}`** [0x76c80f–0x76c84e].
   - GameDialog searches it with `table.find`, an engine function that walks the table with `lua_next` and compares with `lua_compare(EQ)` [0x78d690]. Index 0 is therefore found.
9. **Container indices are 0-based.** Project.lua and _system.lua loop `0..n−1`.
10. **`RandomSeed(0)` seeds from `time()`** (already in REPORT-lua).

---

## A. Agents

**Agent fields used below:** +0x28 name String; +0x48 name Symbol; +0x50 node; +0x54 Scene*; +0x58 agent props handle (`AgentGetProperties`); +0xac runtime props handle (`AgentGetRuntimeProperties` 0x783d70); +0xb0 hidden byte.

**AgentFind** 0x77c410 (adds to REPORT-engine)
- Looks up `Agent::Find` 0x4ec9d0 in one global name-keyed tree 0xd894d4 (key agent+0x48). This covers every live agent in every scene; there is no scene filter.
- Symbol 0 → nil without a lookup. Not found → nil, silently.
- Duplicate names: lower_bound returns the first tree entry (INFERRED).
- An agent stays findable until it is destroyed, through scene close or the deferred deletes in frame step 8.

**AgentExists(x)** 0x77b4a0
- Returns the boolean `Agent::Find(LuaToSymbol(arg1)) ≠ null`.
- An agent table → false.

**AgentGetName(a)** 0x77e920
- `LuaToAgent`, then the string at +0x28 as stored (original case).
- A missing agent → `""`, the global empty String 0xd89320.

**AgentGetPos(a [, nodeName])** 0x788bf0
- Returns a **new Vector3 userdata** holding the node's **local** translation (node+0x2c), read immediately. That value is whatever AgentSetPos or the chore Mover last wrote.
- With a non-empty `nodeName`, it returns that skeleton node's local position (+0x8c), or nil.
- A missing agent → nil.

**AgentSetPos(a, v)** 0x77dd70
- Converts v with `LuaToVector3Ptr` 0x5158a0, which accepts Vector3 userdata, `{x,y,z}` tables and `"x,y,z"` strings.
- **A conversion failure writes (0,0,0)**: the destination is pre-zeroed and the copy is skipped [0x77ddc1–0x77ddda].
- Writes node+0x2c..0x34 **immediately (local, parent space)**. If the node's world cache is valid, it clears bit 1 and notifies the node listeners (+0x74) and the children (0x493550).
- **No property write**: "Scene: Location Info" is not updated. Returns nothing.

**AgentGetProperties / AgentGetProperty / AgentSetProperty / AgentHasProperty**
- **AgentGetProperties(a)**: the +0x58 handle table, or nil. As REPORT-engine.
- **AgentGetProperty(a, k [, warn])** 0x7840d0
  - `PropHandle_PushKey(+0x58, LuaToSymbol(k))`; searches parents; nil if missing.
  - Argument 3 is a boolean that only controls a ScriptOutput warning when the key is missing.
- **AgentSetProperty(a, k, v)** 0x7842a0
  - `PropHandle_SetKeyFromLua(+0x58, key, idx 3)`, with REPORT-engine Q4 semantics: a missing key is a no-op; nil is a no-op; a local override is created; an equal value does nothing; callbacks are deferred.
  - Returns nothing.
- **AgentHasProperty(a, k)** 0x7841b0: boolean `ExistsKey(key, searchParents = 1)`; false if there is no agent.

**AgentIsParentProperty(a, prop)** 0x784e10
- Converts prop with `LuaToHandle_PropertySet`, which appends `.prop` (e.g. "ui_button" → "ui_button.prop").
- The prop must load; otherwise false.
- Returns `IsMyParent(handle, recursive = true)` 0x428c30: true if it is the agent props set itself or any ancestor.

**AgentHide(a, hide [, recursive])** 0x783860
- `hide = toboolean(arg2)`, so **a missing arg2 means show**. `recursive` is read only if nargs ≥ 3.
- If `a.hidden(+0xb0) ≠ hide`:
  1. `Agent::SetVisible(!hide)` 0x4edb90 runs **immediately**:
     - sets +0xb0;
     - toggles the render object (0x6dc5c0);
     - **if a is its scene's scene agent, sets scene+0x31 = hide** (the same flag as SceneHide and SceneIsHidden, which SceneGetBottomScene skips).
  2. Then it writes **"Runtime: Visible" = !hide into the runtime props (+0xac)**, creating the key if missing (`SetKeyValue<bool>(…, create = 1)` 0x4024b0). Key callbacks are deferred.
- If the hidden state already matches, nothing is written.
- `recursive` → 0x4edc90 walks the node hierarchy (+0x68 first child, +0x70 next sibling), applies the same to every attached descendant agent, and descends even when a child already matches.
- Returns nothing.
- Agent setup registers `SetVisible` as the "Runtime: Visible" key callback on the +0x58 props [0x4ee612–0x4ee683]. Agent init (0x4ec500) creates "Runtime: Visible" from "Scene: Start Visibility" (default true).

**AgentIsHidden(a)** 0x783a80: boolean +0xb0, or **nil** if there is no agent. It reflects AgentHide immediately.

**AgentRestore(a [, which])** 0x784f40
- `which`: absent → mask 0x0fffffff (everything). n = `(int)tonumber(arg2)`: n ≤ 1 → 1, n ≥ 2 → 2.
- Calls `Scene::RestoreAgent(a.scene, a, mask)` 0x49ca00.
- The source is the scene file's AgentInfo props (AgentInfo+0x40), found by agent name in scene+0x60.
- **mask & 1:** copies "Scene: Location Info" (LocationInfo, default identity) into the agent's runtime props (+0xac, create), then **immediately processes that set's callbacks** (`PropProcessCallbacks(set, 1)`, 0x49cc0a).
  - The "Scene: Location Info" key callback 0x4ebfa0 re-attaches the node and writes its local rotation and translation.
  - Lua key callbacks dirty on that set also run here, as threads.
- **mask & 2:** "Runtime: Visible" = AgentInfo "Scene: Start Visibility" (deferred).
- Returns nothing.
- D1 use: `AgentRestore("ui_dialog_parent", 1)` before AgentGetPos/AgentSetPos in `SetParentPosition`. That is layout only.

**AgentSetSelectable(a, v)** 0x785050
- Sets **"Game Selectable"** (string at 0xc2eea0) on the agent props (+0x58) via `PropHandle_SetKeyFromLua(idx 2)`. Standard write: no-op if the key is absent or v is nil; a bool key needs a Lua boolean.
- Returns nothing.

**AgentGetSelectionSize** is **Lua** (Agent.lua:61).
- If the props have the global `module_selectable`: returns `PropertyGet(props, ExtentsMax)[axis] − PropertyGet(props, ExtentsMin)[axis]` for x/y/z (lower-cased).
- Otherwise returns 0.

## B. Scenes

**SceneGetCamera(scene)** 0x73dd50
- Takes `LuaToScene` (agents accepted).
- `Scene::GetCamera` 0x499cf0 returns the cached current camera (scene+0xc0) if it is alive. Otherwise it takes the first camera-layer list entry (scene+0xdc) whose top is alive (pruning dead fronts) and caches it.
- Returns the camera's agent table, or nil.

**SceneGetSceneAgent(scene)** 0x73dfb0
- `Scene::GetSceneAgent` 0x4995a0 finds the agent named the scene's name in scene+0x60. The name includes the extension: `adv_forestTreehouse.scene` [LOCAL scene json `mAgentName`].
- Returns the agent table, or nil. It is nil while the scene is inactive, because agents exist only after activation.

## C. Chores and controllers

**C0. PlaybackController** (0xa8 bytes, ctor 0x5fcca0, global list 0xdd5974)

Fields:

| Offset | Field |
|---|---|
| +0x18 | time |
| +0x1c | own contribution (1.0) |
| +0x20 | effective contribution |
| +0x28 | priority (int) |
| +0x2c | flags |
| +0x30 | name Symbol |
| +0x38 | refcount |
| +0x3c | length |
| +0x40 | clamped time |
| +0x44 | time scale (1.0) |
| +0x54 | loop count |
| +0x5c/+0x60/+0x64/+0x68/+0x6c | fade start / duration / from / to / mode |
| +0x7c | (root) weak Scene* for time scale |
| +0x80 | parent |
| +0x84 | first child |
| +0x88 | next sibling |
| +0x8c | **end** callbacks |
| +0x90 | kill/finish callbacks |
| +0x94 | activation callbacks |
| +0x98 | fade-done callbacks |
| +0xa0 | mixer list |

Flags (+0x2c) [PROVEN unless marked]:

| Flag | Meaning |
|---|---|
| 0x2 | manual time, not advanced (INFERRED) |
| 0x4 | **fresh**: set by Play, Pause and FadeIn; the next UpdateAll pass with dt > 0 only clears it, without advancing [0x5fdc61–0x5fdc6f] |
| 0x8 | reached end |
| 0x10 | own activation (`Activate(b)` 0x5fd750) |
| 0x20 | paused |
| 0x40 | looping |
| 0x100 | fade-in mode |
| 0x200 | fade-out mode |
| 0x400 | fading |
| 0x1000 | finished |
| 0x8000 | uses raw dt |
| 0x20000 | end-pause |
| 0x100000 | time set by ControllerSetTime |
| 0x400000 | Exchange-generated chore |
| 0x800000 | pause when the fade completes |
| **0x01000000** | **effective active (in the mixers)**: a root's `Activate` sets it on itself and on all descendants, and the effective contribution becomes contribution or 0 (0x5fc6a0) |

**UpdateAll** 0x5fdc00 (frame step 2). Nothing happens when dt ≤ 0. For each controller:
- **fresh** → clear 0x4.
- **else if 0x8** → fire +0x8c and clear 0x8. Then:
  - not paused → deactivate (clear 0x10, clear 0x01000000 down the tree, effective contribution → 0, fire +0x94) and fire +0x90;
  - paused or not, set 0x1000.
- **else** → `Update(dt or rawDt, rawDt)` 0x5fd790. It runs only if 0x10 is set and neither 0x20 nor 0x2 is set:
  - a length below 1e‑4 → **Kill**;
  - otherwise `t += timeScale × dt × (root-bound scene's time scale scene+0x20, else 1)`;
  - fade step (0x5fd520);
  - in range → SetTime;
  - looping → wrap;
  - past the length → end-pause ? `SetTime(len) | 0x28` : `SetTime(len) | 0x8`;
  - below 0 → `SetTime(0) | 0x8`.
- Controllers whose refcount (+0x38) is 0 are deleted at the end of UpdateAll; deletion then repeats with updates off. The Lua table's object then reads as missing, and getters return their fallbacks.
- Which owner keeps a ChorePlay controller alive (the ChoreInst) is INFERRED.

**ChorePlay(chore [, prio [, from1, to1, from2, to2 …]])** 0x76bd30
- `LuaToHandle_Chore` appends `.chore`. A chore that won't load → nil.
- Priority: 100 if nargs == 1, else `(int)tonumber(arg2)`, with nil → 0.
- **Agent-name remap** when nargs ≥ 4: for i = 3, 5, … while i < nargs, `map[tostring(arg i)] = tostring(arg i+1)`. Non-strings become `""`; an odd trailing argument is ignored.
- Then:
  1. new controller;
  2. `Chore::Play` 0x6eda60 sets the name, the ChoreInst with the remap (default empty map), `SetPriority`, the length = chore length, and end-pause = chore flags & 0x8;
  3. `Play` 0x5fc2d0: activate, |= 0x4, &= ~0x20;
  4. clear 0x40 (never looping).
- **There is no scene binding**: the controller is not scene-time-scaled until ControllerSetScene.
- Returns the controller table, cached per controller.
- Timing: played now. Frame N+1's UpdateAll only clears "fresh"; the first advance is in frame N+2. The pose evaluates at t = 0 meanwhile.

**ChorePlayAndWait(same arguments)** 0x76c230
- Same parsing and play.
- A missing chore → returns nothing with no yield.
- Otherwise it registers the thread wait on +0x8c (0x6f7280) and `lua_yieldk` with 0 values. It never returns the controller. On the main state it raises "attempt to yield from outside a coroutine".

**ChoreGetAgents(chore)** 0x76c720
- Returns a **0-based** table `{[0]=n0, [1]=n1, …}` of the chore's agent names as stored, in chore order, unremapped (0x6ec610).
- A missing chore → nil.

**Controller arguments.** Every binding resolves arg1 with `LuaToScriptObject` and requires a PlaybackController (or a HOI wrapping one); a dead or invalid one counts as missing.

| Binding | Arguments → effect | Returns |
|---|---|---|
| **ControllerGetChore** 0x74dee0 | finds the controller's ChoreInst | Handle<Chore> table, or **nil** |
| **ControllerGetLength** 0x74c050 | — | number +0x3c, or nil |
| **ControllerGetPriority** 0x74da60 | — | integer +0x28, or nil |
| **ControllerGetTime** 0x74cb10 | — | **seconds** (number +0x18); **0 if missing** (not nil) |
| **ControllerGetContribution** 0x74ce90 | — | +0x1c, or 0 |
| **ControllerIsPlaying** 0x74c2a0 | nil arg → false | **(flags & 0x01000000) or (flags & 0x4)**. Paused → true; ended, Stopped or Killed → false |
| **ControllerIsPaused** 0x74c400 | — | the parent's paused state if it has a parent, else flags & 0x20 |
| **ControllerKill** 0x74bf20 | `Kill` 0x5fd710: fires +0x8c **synchronously** (releasing waiters, nested resume), deactivates, fires +0x90, sets 0x1000. Not idempotent: a second Kill re-fires +0x8c. nil arg → no-op | nothing |
| **ControllerPause(c)** 0x74b630 | **one argument only, no unpause form**: activate if needed, flags \|= 0x24. Use ControllerPlay 0x74b520 to resume | nothing |
| **ControllerStop** 0x74b740 | clears 0x24 and deactivates (+0x94); no end callbacks; waiters stay stuck | nothing |
| **ControllerSetEndPause(c, b)** 0x74c9e0 | set or clear 0x20000; it takes effect at the next end | nothing |
| **ControllerSetPriority(c, n)** 0x74d930 | `(int)tonumber`; `SetPriority` 0x5fc660 stores it and re-sorts the mixer entries if changed. Immediate | nothing |
| **ControllerSetScene(c, scene)** 0x74db80 | `LuaToScene(arg2)`; if resolved, root controller+0x7c = weak Scene. **Effect: dt × scene time scale (scene+0x20) only.** No hiding or visibility effect; an unresolvable scene is a no-op (no unbind) | nothing |
| **ControllerSetTime(c, t)** 0x74cc30 | `SetTime(t)` 0x5fc7b0 (narrative.md rules) and \|= 0x100000 | nothing |
| **ControllerSetTimePercent(c, p)** 0x74cd60 | `SetTime(p × length)` (0x5fca50); no 0x100000 | nothing |
| **ControllerSetTimeScale(c, s)** 0x74be00 | +0x44 = (float)tonumber(s), immediately; negative values run backwards and end at 0 | nothing |
| **ControllerSetContribution(c, w)** 0x74cfb0 | `SetContribution` 0x5fce10 | nothing |
| **ControllerSetLooping(c, b)** 0x74c790 | 0x40 | nothing |

**ControllerFadeOut(c, t [, eased])** 0x74bb20 → 0x5fd110(t, eased ? 1 : 0)
- If contribution ≤ 0 or t ≤ 0: clear 0x24, deactivate, fire +0x90 only, set 0x1000, immediately.
- Otherwise set fade-out mode 0x200 plus fading 0x400 from the current contribution to 0.
- Per Update (only while 0x10 is set and not paused):
  - mode 0 (linear): `c += (to − from)/dur × dt`;
  - mode 1 (eased): u = clamp((t_ctrl − t_start)/dur, 0, 1), c = from + (to − from)·(1.5u² − u³ + 0.5u), with constants 1.5 at 0xc306f8 and 0.5 at 0xc2c67c;
  - c is clamped to [0, 1].
- On completion: fire +0x98; in fade-out mode **set 0x8**, which the next UpdateAll turns into end callbacks + deactivate + finished.
- **A paused or end-paused controller doesn't fade** (Update is skipped).

**ControllerFadeTo(c, t, target [, pauseAtEnd])** 0x74bc70 → 0x5fcfe0(t, cur, target, b, mode 0)
- Linear.
- If from == to or t ≤ 0: set immediately, and pause if b.
- When done: pause if 0x800000. It never ends the controller.

**ControllerWait** as in REPORT-engine. Its gate equals IsPlaying (active or fresh).

## D. Camera, input and UI

**CameraPush / CameraPop / CameraActivate** (engine 0x772640 / 0x772780 / 0x772380)
- **Lua wraps all three** (Camera.lua:450–524). The wrapper calls the engine function first, then keeps `mSceneCameraStack[scene]` and the scene agent's "Scene - Camera" property.
- Each engine binding needs `LuaToAgent` with a Camera component; otherwise it is a silent no-op.
- The scene is the camera agent's scene; the layer is scene+0xe0.

| Function | Engine behaviour |
|---|---|
| **Push** 0x49b8c0 | if the camera ≠ the layer top (list front): **push_front**, then `Scene_OnCameraChanged` synchronously |
| **Pop** 0x49b9e0 | removes the camera from the layer at any position; fires OnCameraChanged only if it was the scene's current camera |
| **Activate** 0x49be60 | no-op if the layer is exactly [cam]; else clear the layer and Push (which fires). With nil: clear and fire |

`Scene_OnCameraChanged` 0x49adb0 runs in this order:
1. deactivates the old current camera (0x5f3990(scene, 0));
2. clears the +0xc0 cache;
3. recomputes the camera and activates it;
4. runs SceneAddOnCameraChangeCallback names as main-state pcalls (REPORT-engine).

Other entry points:
- The camera agent's **"Camera Push"** property callback 0x5f8300 also calls Scene::PushCamera [0x5fa605/0x5fa65e]. The key name is INFERRED from adjacency.
- D1: Game_NewScene `CameraPush(AgentFind(sceneAgent.mProps["Scene - Camera"]))`.

**InputMapperActivate(map [, b = true])** 0x759710
- Resolves the handle with 0x75b780 (the same template as LuaToHandle_Chore, so `.imap` is appended; INFERRED).
- `InputMapper::SetActive(b)` 0x570450:
  - same state → no-op;
  - **any change releases every mapping's cached handler ref** (mapping+0x24, luaL_unref);
  - true → lock the resource, remove it from the active list, append it to **pending** 0xdd8c8c (tail);
  - false → unlock, remove it from both lists, clear its event state.
- **`InputMapperActivate(m, false)` deactivates.** GameDialog `EnableInput(b)` relies on this.

**Input dispatch merge** [0x57475e]
- At the start of each dispatch (step 6, only if `[0xdd3d3f]` ≠ 0, otherwise all queued events are dropped), pending mappers are popped FIFO and **appended at the tail of the active list**.
- For each event, for each active mapper head → tail, `HandleEvent` runs.
- Every active mapper sees every event; there is no consumption.
- A mapper activated during a handler first receives events in the next frame.

**InputMapperDeactivate(map)** 0x759810: `SetActive(false)`.

**InputMapperDeactivateAll()** 0x7593a0: `SetActive(false)` on the **active list only**; pending ones survive.

**InputMapperAddEvent(map, code [, type [, handler [, controller]]])** 0x759cd0
- Defaults: controller −1, handler `""`.
- Appends a mapping (0x573c60) to the in-memory resource; duplicates are kept and dispatched in add order.
- On D1 it is only reached in tool-build `CreateAssets`, so it is dead in retail.

**CursorHide(hide [, idx])** 0x7666c0
- `idx = tointeger(arg2)` if present (a string → 0); sets cursor idx visibility = !hide.
- Rendering and input only; nothing is returned.
- Lua wraps it (Cursor.lua:51/82) with a refcounted map and calls the engine with one argument.

**RolloverResetStatus()** 0x73f200: drops the current rollover target (`[0xdd8ca8]`) and resets rollover state (0x567460). With no mouse it is a no-op (INFERRED).

**SoundPlay(sound [, vol = 1 [, x = 0 [, scene = bottom [, bool [, string]]]]])** 0x775640 → 0x7750d0
- Plays a SoundData one-shot on a new controller.
- Returns the **controller table**, or **nil** if the sound doesn't load.
- D1 calls `SoundPlay("ios_click.wav")` only under `Input_UseTouch()`, and the file isn't in S1 [LOCAL catalog]. So it is dead; returning nil is fine.

**GetTotalTime()** 0x74eb80
- Returns the float32 `[0xdd3cf8]` += the final frame dt `[0xdd3cec]` in the frame timer [0x5ab420–0x5ab42c].
- So it is the sum of game dt (clamped at 0.1, 0 on >5 s hitches, global time scale), not wall time.
- It is never reset (LoadScript doesn't touch it).

## E. Resources, symbols and containers

**FileStripExtension(s)** 0x706dc0: erases from the **last '.'** (0x434850). No dot → unchanged; returns a string.

**FileSetExtension(s, ext)** 0x706760
- `String_SetExtension` 0x436370 skips a leading '.' in ext and replaces everything after the last '.'.
- With no dot it appends `.ext` (INFERRED branch).

**ResourceGetName(x)** 0x744440
- Converts x with 0x516bd0: a string/number is a resource address (no extension appended), a Symbol is a CRC, a HOI table is the handle.
- **The resource must load**; it returns the stored file name **with extension** via its location (vfunc +0x44). Otherwise nil.
- This matches scene agents' names (`adv_forestTreehouse.scene` [LOCAL]), which Callback.lua uses as keys.

**ResourceExists(x)** 0x744ef0
- A **table → true iff it carries a ScriptObject**; the resource itself is not checked.
- A string → exact address lookup in the locations; **no extension added**.
- A Symbol → by CRC. Anything else → false.

**CRCToSymbol**: as REPORT-engine.

**Containers.** Arguments are container tables (or a HOI holding a container).

| Function | Behaviour |
|---|---|
| **ContainerGetNumElements(c)** 0x6f8860 | integer count; 0 if not a container |
| **ContainerGetElement(c, k)** 0x6f8980 | a string k on a keyed container (vfunc +0x30) → linear, case-sensitive key-name search; otherwise `(int)tonumber(k)` as a **0-based** index. Out of range or not found → nil; else `PushTypedValue(element)` |
| **ContainerInsertElement(c, value [, key])** 0x6f9390 | helper 0x6f8f80(cont = 1, index = none, value = 2, key = 3 only when nargs == 3): append, or insert under the key. Returns nothing |
| **ContainerSetElement(c, k, value)** 0x6f97d0 | string k on a keyed container → set by key; else 0-based index k. A 4-argument property-set form exists (not traced) |

- D1: ContainerGetNumElements/GetElement run at boot (Project.lua "Platforms", _system.lua "Languages", indices 0..n−1).
- Game.lua's Insert/Set/Get are inside `IsToolBuild()` guards, so they are dead in retail.

## F. Boot-time setters

| Function | Exact behaviour | Logic effect for SP4 |
|---|---|---|
| **IdleGetSlotDefaults(name)** 0x708610 | looks up `Symbol(name)` in the preferences (parents searched) for an IdleSlotDefaults value; returns a **generic ScriptObject table aliasing that value in place**, or nil | yes: see note 1 below |
| **IdleSetSlotDefaultsTransitionStyle(slot, "in"/"transition"/"out", "immediate"/"linear"/"ease")** 0x708bc0 | writes the style (2/3/4) at +0x04 / +0x10 / +0x1c (REPORT-executor) | yes (idle transitions) |
| **IdleSetSlotDefaultsBasePriority(slot, n)** 0x708870 | +0x24 = `lua_tointegerx(arg2)` | yes (Background slot −500) |
| **RandomSeed(n)** 0x74e880 | n is truncated to an integer; **0 → `time(NULL)`**; seeds the engine RNG 0xdd58e8 and `srand` | yes: see note 3 below |
| ProjectSetID(n) 0x74f400 | `[0xdd3cd8]` = int(n) (175) | none |
| GameSetName(s) 0x751f90 | stores a global String; `GameGetName` 0x74ea60 reads it | none |
| NoteAddCategory(name, Color) 0x751df0 | tool note categories (StoryBoardTracker) | none |
| StartExternalPlatforms() 0x719370 | platform vfunc +0xcc | none |
| OverlayShowLoadingScreen(b) 0x6febb0 | shows or hides the loading overlay (0x48bf40 / 0x48bfa0) | render only |
| GetUserSystemLanguage() 0x750070 | platform vfunc +0x80 → a lower-case language name (PC: a table of 12 names, 0x597dd0), or nil if empty | return `"english"`: Project.lua otherwise sets "Enable Subtitles" = true; _system.lua passes it to LangSetCurLanguage |
| RenderForce_16_by_9_AspectRatio(b) 0x72d280 | argument ignored; forces 16:9 (0x489ac0(1), 0x489a90(1.777…)) | render only |
| RenderUseLightsRadiusForDistances(b) 0x72d050 | **reads the argument and does nothing** | none |
| TextRenderEmptyChars(b) 0x72ffa0 | `[0xdd3cdd]` = `[0xdd3cde]` = b | render only |
| StyleIdleUsePersistentBehavior() 0x78beb0 | 0x7fec20(1, −1): sets all 5 bytes at 0xe0fcdc = 1 | style-idle behaviour (outside the dialog executor; not on the SP4 logic path) |
| WalkAnimatorUsePrioritiesVer2() / UseCurrentPriorities() 0x74ea10 / 0x74e9f0 | `[0xdd5a84]` \|= flag bits (UseCurrent sets 3; Ver2 via 0x6db470); **returns its own arguments** (no settop) | WalkAnimator priority mode; matters only when a WalkAnimator exists |
| IsRunningFromMaya() / IsToolBuild() | always **false** | gates many tool paths off |
| **Create(path)** 0x747030 | creates a **new empty resource** of the type implied by the extension at that address (e.g. `logical:<User>/x.bundle`), stores it via its location, returns **true**. If it already exists → ScriptError and **false**. Argument 2 is ignored | D1: `SaveLoad_Checkpoint → SaveMe → SaveBundle_Create`. Emulate with an in-memory user store |
| EngineAddOnAgentSetupCallback, PropertyAddGlobal, GetPreferences, Color, GetFrameTime | REPORT-engine | — |

**Notes on the Idle rows**
1. **IdleGetSlotDefaults:** the setters mutate the live preference value, which may live in the parent `project_idle.prop`. There is no override and no callbacks; IdleManager reads it at Set time (0x847d10).
   - Slot mapping (REPORT-executor): "Idle Defaults: Background Slot" = mIdleSlot 1, and "Idle Defaults: Idle Slot N" = mIdleSlot N+1.
2. **Project.lua's loop is genuine.** It sets all 10 "Idle Slot N" entries: the bytecode uses the FORLOOP variable R7; pseudo101's `local i = 1` is a decompiler artifact [LOCAL luac52f -l].
3. **RandomSeed:** use a fixed seed in tests as a deliberate deviation.

## Implementation checklist

- [ ] **Controller model** (`mcsm_chore` Controller ↔ exe):
  - the flag set and UpdateAll order above (fresh skip; end → +0x8c → deactivate unless paused → 0x1000; dt ≤ 0 skips everything; Kill below 1e‑4 length);
  - IsPlaying = active || fresh;
  - Pause = activate + paused + fresh; Play; Stop (no end callbacks); Kill (synchronous +0x8c, re-fires);
  - FadeOut (linear/eased; completion ⇒ end; immediate path fires only +0x90);
  - FadeTo (linear, optional pause-at-end);
  - SetTime / SetTimePercent / SetTimeScale;
  - SetScene → dt × scene time scale on the root;
  - dead controllers → GetTime 0, GetLength nil, GetPriority nil, GetChore nil, IsPlaying false, setters no-op.
- [ ] **ChorePlay/ChorePlayAndWait argument parsing:** default priority only when nargs == 1; nil → 0; remap pairs while i < nargs; force non-looping; no scene binding; returns the controller (or nil); AndWait returns nothing.
- [ ] **ChoreGetAgents** → a 0-based name table; **`table.find`** = `next` + `__eq`-aware compare (check `mcsm_lua`).
- [ ] **Agents:**
  - AgentGetPos/SetPos are local and immediate (bad vector → origin, no property write);
  - AgentHide: immediate flag + render, scene-agent → scene hidden, "Runtime: Visible" written into the runtime props (deferred), recursive over attachments, nil arg2 = show;
  - AgentIsHidden: nil for a missing agent;
  - AgentRestore(a, 1): reset the local transform from the scene-file LocationInfo synchronously;
  - AgentSetSelectable → "Game Selectable";
  - AgentIsParentProperty → recursive parent test with `.prop`.
- [ ] **Scene camera layers per scene:** push_front / remove / clear+push; synchronous change callbacks; SceneGetCamera = cached or first non-empty layer top; the Camera.lua wrappers run on top.
- [ ] **InputMapper:** pending → tail merge at dispatch start; head-to-tail dispatch; handler-ref cache cleared on every activation change; Activate(m, false) deactivates; DeactivateAll ignores pending.
- [ ] **Resources:** ResourceGetName = file name with extension, only if loadable; ResourceExists (a table → true); FileStripExtension / FileSetExtension; Create → in-memory user resource (false if it exists).
- [ ] **Containers:** 0-based indices; keyed string lookup; Insert(value[, key]).
- [ ] **Boot setters:** Idle slot setters mutate the prefs IdleSlotDefaults in place; GetUserSystemLanguage → "english"; everything else is a stub returning nothing (WalkAnimatorUse* return their args); IsToolBuild/IsRunningFromMaya → false; GetTotalTime = Σ dt.

## Open

1. **AgentRestore equality path.** Whether writing a LocationInfo equal to the runtime props' (override or parent) value fires the Location Info callback, and how the runtime props (+0xac) relate to the agent props (+0x58) as parent or child. The runtime set links via agentProps+0x4c (0x4ec4c6).
   - The same question decides whether AgentHide's runtime-props write reaches Lua "Runtime: Visible" key callbacks registered on `agent.mProps`.
   - Intent (the dialog parent must not drift) says it moves; footage can confirm.
2. **ChoreInst lifetime.** Who holds a ChorePlay controller until it finishes, and when its Lua table becomes dead.
3. Flag 0x2 (manual) and 0x800 meanings are INFERRED. **"Camera Push"** is INFERRED as the key name for callback 0x5f8300; Camera::Activate 0x5f8290's key was not identified.
4. Which camera the engine places on a scene's layers at activation, so that `SceneGetCamera` is non-nil when "Scene - Camera" is "". Also the order of scene+0xdc layers relative to chore camera layers.
5. ContainerSetElement's 4-argument property form and helper 0x6f8f80 internals (type conversion failures) were not traced; they are tool-only on D1.
6. The PC GetUserSystemLanguage table's exact strings and default (0x597dd0; strings are initialised at runtime).
7. SoundPlay arguments 5 and 6 (bool and string) and the 3D/agent semantics; not used on D1.
8. `[0xdd3d3f]`, the input-enabled gate on the dispatch merge, and which code sets it.
