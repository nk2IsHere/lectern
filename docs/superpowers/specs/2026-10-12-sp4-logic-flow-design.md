# Logic, flow format and harness: design (sub-project 4)

**Status:** approved through the SP4 decisions (`docs/memory/decision-sp4.md`, 2026-10-12, including its update after SP4a: the compiler is stock Lua via FFI, and scripts are stored as decrypted bytecode with decompiled views). The process gates are delegated (`feedback-autonomy`), so the details below are executor rulings, recorded here.

**Inputs:**
- Research:
  - `research/2026-10-12/sp4/REPORT-flow.md`: how the treehouse's logic runs in GameApp.exe (C++ Dlg executor, Lua policy layer, logic props), the route to ForestStage, and the engine API on the path;
  - `REPORT-lua.md`: the Lua corpus (stock 5.2.3, float numbers), the exe's Lua build and patches, script threads, how the engine enters Lua, saves, and the verification strategy.
- SP3: the runtime API (`mcsm_runtime`), the chore engine, the player, and the D1 acceptance (`docs/reports/`).
- Formats: `docs/formats/narrative.md` (dlog, prop, scene, wbox), `docs/formats/*.md`.

## Goal

Play the whole S1 Ep101 treehouse scene from the game's own logic, from scene open to loading ForestStage:
1. the game's boot scripts and `ForestTreehouse.lua` run on our own Lua 5.2 runtime;
2. `env_forestTreehouse.dlog`, converted to our flow format, runs on our dialog executor: the three choice rounds, the dragon costume, `logic_freeWalk`;
3. the free walk: Jesse walks on the walk boxes, the player uses both chests, the trapdoor appears and is used;
4. `cs_letsRoll`, `cs_forestWalk` (with the Build choice) and the resource montage with its struggles and QTEs;
5. `Game_EndScene("ForestStage")` hands over to the ForestStage slice, whose `ForestStage()` entry runs and whose first dialog node begins.

Choices, timers, struggles and QTEs take player input in real time. Nothing in the scene's flow is hand-written in Dart: the game's Lua and dialog data decide every step, and Dart implements the engine underneath them.

**Success:**
1. **D1 regression.** The opening through the first choice plays from the real logic. Its event log matches SP3f's D1 log except where the traced game rules differ from the old driver (timer start, default-choice wait, pick wait; REPORT-flow Q3), and each difference follows the traced rule. The D1 footage registration still holds (20/22 frames at s = 1.000 ± 0.005).
2. **Scripted runs.** Deterministic capture-mode runs with scripted input reach `Game_EndScene("ForestStage")` and open ForestStage:
   - run A takes the timeout defaults;
   - run B picks the other choices, including the Reuben choices that select the dragon-costume Conditional cases;
   - both runs pass every struggle and QTE; a run with failures takes each failure path the game allows.
   The `logic_game`/`logic_inventory` values after each run equal what the dialog's Logic nodes write for those inputs.
3. **Real time.** The whole scene is playable with keyboard and mouse in the player, with sound.
4. **API coverage.** A per-run report lists every engine function the Lua called. Each is implemented, or is on a no-op allowlist with a reason (render-quality setters, platform services, achievements and so on).
5. **Stored form.** The slice holds every script as its decrypted shipped bytecode, plus a decompiled `.lua` view (unluac). The runtime also loads `.lua` source scripts through the stock compiler, so an edited script can replace a chunk ([[goal-editor]]).
6. **Lua conformance.**
   - All 1,574 shipped chunks (S1 1,021 + S2 553 copies) load and re-dump byte-identically.
   - The differential test corpus matches the reference oracle.
   - Shipped-code traces are identical to the oracle's.
   - The native compiler gives the oracle `luac`'s bytes for our corpus, the Lua 5.2 test suite and all 2,811 S1 dialog snippets.

### Non-goals

- **Rendering the game's UI scenes (SP5).** The Lua drives `ui_dialog`, `ui_notification`, the subtitles, the reticle and the QTE prompts for real: it adds the scenes, sets text and visibility, and plays their chores. SP4 shows that state through a plain functional overlay (choice texts, timer progress, subtitles, prompts, notifications). Font rendering, UI layout and UI-agent cursor picking are SP5.
- **Saves to disk, menus, choice tracking (SP5).** `Checkpoint` and `SaveMe` record an in-memory SaveGame snapshot and a log event. Restoring it is in scope only if a montage failure path needs it (4f).
- **Playing ForestStage beyond its first node.** Its slice is converted and opened; its fidelity is not checked.
- **Female Jesse, other episodes, S2.** The formats and the VM don't preclude them.
- **Reproducing randomness of the original run.** The RNG algorithm is the exe's; seeds are ours.

## Architecture

```
packages/mcsm_lua/      pure Dart: Lua 5.2.3 as GameApp.exe builds it (values, tables, VM with explicit frames,
                        threads, stdlib + the exe's patches, chunk codec); text chunks via a LuaCompiler
packages/mcsm_lua_native/  stock Lua 5.2.3 (configured like the exe) as a native library through a build
                        hook; NativeLuaCompiler (FFI) compiles source to protos
packages/mcsm_flow/     pure Dart: the flow format model, the dialog executor, conditions, visibility, rules
packages/mcsm_game/     pure Dart: the Telltale engine API for Lua, ScriptManager (threads, waits), boot,
                        scene lifecycle, input mapping, the overlay model, free walk and montage engine parts
packages/mcsm_runtime/  extended: several scenes, property sets (parents, symbols, key callbacks),
                        controller API additions, the idle-slot rule
packages/mcsm_convert/, tools/mcsm/   slice additions: scripts, flows, logic/UI scenes, input maps, symbols
apps/mcsm_player/       a game session instead of the D1 driver; input; overlay; scene switch; input scripts
```

**Dependencies:**
- `mcsm_lua` depends on nothing of ours. It owns the chunk codec (undump and dump); `telltale` keeps its read-only `lua52.dart` for verify, and a dev test cross-checks the two. Text chunks go through a `LuaCompiler` interface.
- `mcsm_lua_native` implements that interface with stock Lua's own parser and code generator (C, FFI). It is used by the player and by tools that load source; pure-Dart users without it can't load text.
- `mcsm_flow` depends on nothing of ours. Script nodes, visibility expressions, chores, idles and properties reach it through a `FlowHost` interface, so it is testable with a fake host.
- `mcsm_game` depends on `mcsm_lua`, `mcsm_flow`, `mcsm_runtime` and `mcsm_chore`.
- The rule from SP3 holds: runtime packages read only converted data, and `telltale` is a dev dependency for cross-checks only.
- `mcsm_lua` is a port of PUC-Rio Lua 5.2.3, the language implementation the exe embeds. `mcsm_lua_native` vendors its stock sources. Both are MIT-licensed, so the packages carry Lua's copyright notice. This is not the community Telltale prior art that `decision-prior-art-as-reference` covers.

### Per frame

The exe's order (ScriptManager versus DlgManager versus chores) is traced in 4d. Until then:
1. **Clock.** Audio-driven in real time, fixed step in capture.
2. **Input.** Device events → the active input maps → their named Lua handlers, run on the main state.
3. **ScriptManager.** Walk the thread list in order: release waits (sleep timer, next frame, callbacks counter, wait objects), then resume released threads.
4. **DlgManager.**
   - Run choice processing (selected inputs satisfied → jump into the chain).
   - Step each unpaused instance up to 25 times while it progresses.
   - Deliver node, dialog and choice callbacks to Lua.
5. **Chores.** Advance (SP3), with end callbacks (wait objects complete here).
6. **Evaluate, apply, audio.** As SP3, plus property key callbacks for chore-written keys such as `Script - Command`.

## Components

### `mcsm_lua`: Lua 5.2.3 as configured by the exe

**Values:**
- nil → `null`; boolean → `bool`; number → `double` that always holds a float32 value; table → `LuaTable`; function → `LuaClosure` (proto + upvalues) or `LuaNative`; thread → `LuaThread`; userdata → `LuaUserdata` (engine objects; their exact Lua shape is settled in 4d).
- **Strings** are byte strings, stored as Dart `String`s whose code units are bytes (0–255). Equality and hashing stay native and fast. The engine API converts to and from UTF-8 only for display text.

**Numbers (float32, REPORT-lua §2):**
- **Arithmetic:** compute in double, then round to float32 after every operation. This is exact for + − × ÷.
- **`%`:** as the exe's x87 code at 53-bit precision (the D3D9 device keeps the FPU control word): a/b in double, `floor` stored as float, the product and difference in double, rounded to float.
- **Math functions:** double libm, then cast to float.
- **`tostring` and `..`:** C `%.14g` of the widened float (`0.1` → `0.10000000149012`).
- **`tonumber` and constants:** `strtod` to double, then cast to float; hex as `lua_strx2number`.

**Tables:** a port of `ltable.c`: array part and node part, main positions, `lastfree`, rehash and `computesizes`, `luaH_getn` with its unbound search. `#` and `next` order then behave like 5.2.3 for every key type. String hashing uses `luaS_hash` with a fixed seed, and the oracle is built with the same seed, so `pairs` order is identical in differential tests. The original's order is random per launch, so any fixed seed is a valid run.

**VM:**
- `luaV_execute` semantics for all 40 opcodes (37 are used). Lua→Lua calls push `CallInfo` frames in one dispatch loop, with no Dart recursion, so a thread can suspend at any depth.
- Metamethods per `ltm.c`/`lvm.c`: index and newindex chains (MAXTAGLOOP 100), call, arithmetic, concat, len, eq, lt, le, unm, tostring. `__gc` and `__mode` are accepted and ignored: Dart's GC owns memory, and the corpus doesn't rely on either.
- Errors are a Dart `LuaError` carrying the Lua value. Messages match 5.2.3, including `ldebug.c`'s variable info ("attempt to index global 'x' (a nil value)") and `chunk:line:` prefixes, so error traces compare against the oracle.

**Threads:**
- `LuaThread` is a coroutine over its own frame stack: `resume(args)` returns ok, yield or error, with values.
- A native function may yield (`lua_yield` semantics: the values passed to the next resume become its results) only on a yieldable thread with no non-yieldable native frame in between. Otherwise the yield is refused as in 5.2.3.
- Natives can call back into Lua synchronously (a nested, non-yieldable call), as engine callbacks do.

**Stdlib, as the exe registers it (REPORT-lua §2):**
- **base:** `error` logs string arguments to the ScriptError channel and returns 0 values (it never raises). `print` goes to the log channel. `dofile`/`loadfile` read from the resource system. `loadstring = load` and `unpack = table.unpack` are globals. `load` takes text and binary chunks (mode `"bt"`).
- **package:** `require` with `package.loaded`, `preload` and the engine's resource searcher; the file searchers report not found.
- **string:** a port of `lstrlib.c`: patterns, `format` with C printf semantics (`%d` range check, `%q`, flags, width, precision), `dump`; `string.gfind = string.gmatch`.
- **table:** concat, insert, pack, unpack, remove, and `sort` (the exact `auxsort` quicksort, so comparator calls match); plus the exe's `getn`, `find` and `contains`.
- **math:** stock math, `math.mod = math.fmod`, and the exe's `random`/`randomseed`: xorshift128 with Marsaglia's state, `random(m,n)` = m + r % (n−m+1), `random(n)` = r % n + 1.
- **bit32** (stock) and **coroutine** (stock, over `LuaThread`).
- **os, io, debug:** clock and time injected (deterministic in capture), `date` formatting, io stubs, `debug.traceback` as the exe's, a minimal `debug.getinfo`.
- The exe-specific parts form a profile (`LuaProfile.gameApp`). The oracle comparisons use `LuaProfile.stock`, and unit tests pinned to the disassembly cover the profile's differences.

**Chunk codec:** undump and dump of the 5.2 binary format with the exe's header (4-byte `size_t`, 4-byte float numbers). Undump → dump is byte-identical for all 1,574 shipped chunks.

**Compiler (`mcsm_lua_native`):** stock `llex.c`/`lparser.c`/`lcode.c`, built with the exe's `luaconf.h` settings (float numbers, `LUA_NUMBER_FLOAT`, `%.14g`). A small C entry point compiles a buffer and returns the dumped chunk or the 5.2.3 error message, so no Lua error or `longjmp` ever crosses into Dart. `mcsm_lua` undumps it into a `LuaProto`. It compiles Script nodes, visibility conditions, `DoString` text and `.lua` source scripts.

**Readable views:** unluac (Java, a dev-time tool on the drive) decompiles each shipped chunk into a `.lua` view. It is for reading and as the starting point for edits. An edited or decompiled script is checked for equivalence with differential traces (the same engine calls and results), not for byte-identity.

### Flow format (`flows/<dlog>.flow.json`) and its converter

One file per dialog, converted node-for-node from the typed dlog mirror. Scripts address the graph through 50 Dlg* functions, so identity and structure are kept:
- **Header:** format `mcsm.flow/1`, the dlog name, its `DlgObjID`, the default folder, chronology, the language ids used.
- **Nodes:** `id` (DlgObjID, hex), `name` (resolved, or `#crc`), `kind` (the 16 node classes S1's meta registry serializes; see R4), `prev`/`next` links, folder, user props, the visibility block, plus the per-kind payload:
  - **exchange:** chore, float priority, lines (lang ids, speaker), flags;
  - **idle:** chore or null, slot, override style and time;
  - **script:** the Lua text verbatim, blocking, execute-on-retire;
  - **logic:** the rule;
  - **choices:** pre-choice, choices and post-choice child sets, each child with its condition set (input, time, rule) and user props;
  - **wait:** its condition set;
  - **jump:** target by name or id plus dlg, class, behaviour, visibility behaviour, choice transparency;
  - **conditional:** ordered cases, each with a visibility block;
  - **text:** lang ids;
  - the remaining kinds (sequence, parallel, chore, exit, cancel choices, story board, chore player) keep their fields in typed form.
- **User props** resolve through their prop chain to named keys (`Dialog - Mode`, `Choice Display Text`, `Choice - Default/Delayed/Interrupt/Hidden/Index/Skip UI Chores`, `Choices - Timer/Delay/Disable Dialog Idle`, `Game - Load Script On End`, …). Unknown keys stay `#crc` and keep their typed values.
- **Visibility block:** the rule, the script condition text verbatim (the `return ` wrapping is the executor's job), `diesOff`, and the behaviour fields.
- **Rules** (Logic nodes, visibility rules, condition rules): the `Rule` with conditions, actions and else as `LogicGroup`/`LogicItem` data: agent, key (named or `#crc`), typed value, comparison operator, negation, group operator.
- **Unknown fields** (Exchange `mFlags` bits, `mRequiredCCType`, `executionCount` uses) are kept under `extra` with their raw values.
- **Validation:** every dlog in the slice converts; every link resolves; and a re-read of the flow's typed fields equals the dlog mirror's (a dev test through `telltale`).

### `mcsm_flow`: the dialog executor

It mirrors `DlgManager`/`DlgExecutor`/`DlgInstance`/`DlgNodeInstance<Kind>` (REPORT-flow Q2).

**Instances:**
- `run(flow, start, …)` returns an instance id. Each instance has run, stop, pause, wait and preload.
- **Per-instance state:** current node, current playback controller, active and pending choices, jump target (node and dlg), pending nodes after a jump, the return stack for jump+return, and execution counts per node.

**Stepping:**
- The node state machine: status 1 new, 2 running, 3 done, 4 stopped; run modes 1–3; stop requests.
- Visibility is checked first. On status 1 the node-begin callback fires for its type. Up to 25 steps per frame while steps progress; past that, a warning and the instance is terminated, as the exe does.

**Node kinds for the treehouse:**
- **Start:** begin callback, done.
- **Exchange:** plays its chore through the host at `int(priority)`, running until the controller finishes; a stop is an immediate stop and kill.
- **Idle:** sets the slot through the host, non-blocking.
- **Script:** handed to the host as a thread with `{self}`; blocking nodes wait for the thread, non-blocking ones finish at once; execute-on-retire is deferred to retire.
- **Logic:** test the rule, then perform its actions or its else; done.
- **Choices:** register the children with their condition sets, then finish in the same step.
- **Wait:** runs until its condition set is satisfied (time class 2 = never).
- **Jump:** classes 1, 2 and 3; behaviours jump, jump+return and return.
- **Conditional:** the first visible case, in child order.
- **Text, Notes, Marker:** begin callback, done.

The other kinds parse but raise a named "unsupported node kind" error when reached; they come with widening.

**Choices:**
- `selectChoice(instance, choiceId)` sets that choice's input condition.
- Choice processing then jumps into the chosen chain, queues the post-choice nodes, and retires the running Exchange if the trace confirms it does (4c research).

**Visibility:** the rule test and the diesOff flag, then the script condition through the host, which always runs. The condition is trimmed, and `return ` + text + `\n` is used when the text lacks `return `. It is hidden when **any** result is "false" or "nil" (case-insensitive); errors and no results are visible. It runs at the look-ahead, at status 1, and in every update prologue (traced in 4c: `docs/formats/dialog-runtime.md`).

**Rules:** `Rule.test`/`perform`/`performElse` over a `PropertyAccess` interface: get and set an agent's property by name or symbol, typed. These are the same rules that `RulesExecute` and `Scene - Rules` use.

### `mcsm_runtime` extensions

- **Several scenes:**
  - the game scene, `logic.scene` and the UI scenes, each with its agents, scene agent, cameras and hidden flag;
  - `AgentFind` across scenes;
  - agents created at runtime (look-at targets already are).
  The binding renders only the game scene in SP4.
- **Property sets:**
  - keyed by Symbol = CRC-64 of the lowercased name (as in `telltale`), so a script's name finds a key the data stores as `#crc`;
  - typed values;
  - the parent chain from `.prop` files, with local overrides on the agent's set and writes through global handles;
  - runtime props; create, remove and exists;
  - key callbacks (`PropertyAddKeyCallback`) fired on every change, including writes from chores.
  `PropertyView` becomes a view over this store.
- **Controllers:** `SetPriority`, `SetEndPause`, a wait-object completion hook, and the fade-out variants.
- **Idle slots:** done in 4c as the traced IdleManager: groups per dialog instance, IdleSlotDefaults base priority (Project.lua: Background −500, the rest −998), a counter priority, Activate, and fades. This replaces SP3's −500 + slot assumption.
- **Selection state** for the free walk: `Game Selectable`, `Runtime: Visible`.

### `mcsm_game`: the engine under the game's Lua

**ScriptManager** (REPORT-lua §2):
- **ScriptThreads** in list order. `ThreadStart` checks for a function (otherwise ScriptError, returns 0), creates a thread and resumes it immediately; it returns a handle. There are also `ThreadKill` and `ThreadIsRunning`.
- **Wait states:** wait object, sleep (timer −= dt in float, released at ≤ 0), next frame, callbacks counter. A plain `Yield` resumes on the next update.
- **Outside a ScriptThread,** `Yield` and `Sleep` are no-ops and `WaitForCallbacks` is a ScriptError. Engine-invoked callbacks run on the main state; 4d confirms this.
- **The 36 blocking engine functions** yield with a wait state, for example ChorePlayAndWait, ControllerWait, DlgWait, PathAgentToAndWait.
- **Errors** end the thread with a logged ScriptError and traceback; the game continues.

**Engine API:**
- All 1,263 registered names exist as ordinary global functions, since scripts wrap and reassign them.
- Implemented functions are grouped by area: scene, agent, property, chore, controller, dialog (the 50 Dlg* the scripts read, over the flow model), thread, camera, subtitle, sound, input, text, logic, platform, misc, then walk and QTE in 4e/4f.
- Unimplemented functions log `ScriptError: <name> not implemented` once per run and return no values. The coverage report lists what was called.
- Engine objects (agents, scenes, controllers, chores, dialog nodes) cross into Lua as the exe passes them, and property values marshal per type as the exe does. Both are traced in 4d.

**Callbacks into Lua:**
- names called after a load (`SceneOpen`/`SceneAdd` with a function name);
- `DlgSetCallbackNodeBegin/End` by node type;
- `DlgAddCallback{DialogBegin,DialogEnd,ChoicesAvailable}`;
- property key callbacks; agent setup callbacks; `EnginePostUpdate` once enabled; input-map handlers by name; `GenerateLookAtTargets`.

**The executor's host:**
- Script nodes compile with the `mcsm_lua` compiler in mode `"bt"`, get a fresh `_ENV` table `{self = <node>}` whose metatable sends `__index`/`__newindex` to the globals, and start as ScriptThreads.
- Visibility conditions run synchronously.
- Chores and idles go to `mcsm_runtime`; rules go to the property store.

**Boot:**
- The exe's sequence: the engine searcher, the environment patches, `_system.lua`, `_engine.lua`, `Project.lua`, `EpisodeSystem.lua`, then the Ep101 episode start (male Jesse) as `SubProject_StartEpisode` performs it.
- The slice entry is the prologue's exit: `Game_EndScene("ForestTreehouse")` from a ScriptThread, with `Script - Previous` = `TheEnd`. Any logic writes the prologue's dialog makes are applied from its data (listed by 4d research).
- A debug entry uses the game's own debug branches (`Script - Previous` = `DebugMenu`, plus the skip-cutscene or `1 - Build Choice` logic) to start at `logic_freeWalk` or `cs_resourceMontage`.

**Scene lifecycle:**
- `SceneOpen` loads a scene from the slice set, makes it the game scene and calls the named global after the load.
- `SceneAdd` adds the logic and UI scenes.
- Opening a scene from another slice (ForestStage) tears down the game scene and opens that slice, keeping the Lua state, the logic scene and the UI scenes.

**Input:**
- Converted input maps (`.imap`): events → Lua handler names, on an activation stack with priorities.
- Flutter keyboard, mouse and gamepad events map to the exe's key and button codes (traced in 4d/4e).
- In capture mode an input script feeds the same path: time-triggered and event-triggered actions such as "on the n-th choices-available, press 2 after 1.5 s".

**Overlay model:** read-only state for the player's overlay: choice texts and slots, timer progress (from the `ui_dialog_timer` controller), the current subtitle (via `SubtitleGetText`), notifications, the reticle target, QTE and struggle prompts and meters. It decides nothing.

**Saves:** `SaveMe` builds the SaveGame structure (`mLuaDoFile`, agent transforms, runtime prop names, enabled sets) in memory and logs it.

**Free walk (4e) and montage (4f):** these are engine parts under the game's own `Navigate`/`DirectControl`/`Use`/`Struggle`/`QTE`/`ButtonMash`/`ChoreScrubber` Lua: walk-box queries and pathing, the walk animator (walk and run blending from the character's `Walk Animation - *` props), selection and use, nav cameras, chore scrubbing and timers. Their exact behaviour comes from research at the start of each plan.

### Slice additions (`mcsm slice`)

- **`scripts/`:** every `.lua` the episode mount resolves (227 for Ep101), as decrypted shipped chunks (`.luac`) plus unluac's decompiled views (`.lua`, under `scripts/view/`), and `scripts/index.json` (name → file, chunk name, winning archive, the original chunk's hash). The runtime loads `.luac`. A `.lua` in `scripts/` itself (an edited script) takes precedence and is compiled at load.
- **`flows/`:** every dlog in the slice closure (`env_forestTreehouse`, `ui_text`, and any others the scripts name).
- **Scenes:** `logic.scene` and every `ui_*.scene` in the mount, with their props and chores (the dialog UI chores: `mouseShow` 0.4 s, `timer` 15.5 s, and so on).
- **Input maps:** `.imap` → JSON (4d/4e).
- **`symbols.json`:** the names known for the slice's CRCs, from Lua string constants, dlog and prop names, and exe strings. These are for `CRCToSymbol`, logs and readability; runtime lookups go by CRC.
- **Font metrics,** only if 4d finds `TextGetExtents` results steer the Lua.
- **ForestStage:** `mcsm slice adv_forestStage` with the same additions.
- Everything lives under `/Volumes/external/mcsm-data/converted/`; none of it is committed.

### `apps/mcsm_player`

- `GameSession` (mcsm_game) replaces the D1 driver. The D1 driver is removed once 4d's regression passes; its event log stays on the drive as the baseline.
- **Input:** keyboard, mouse and gamepad into the session; `--input=<script.json>` in capture mode.
- **Overlay:** choices with the timer bar, subtitles, notifications, prompts and meters, drawn as plain widgets from the overlay model.
- **Scene switch:** rebinds the scene binding to the new game scene.
- **Flags:** `--entry=boot|freewalk|montage` (the game's debug paths), a fixed RNG seed and clock in capture mode, and the API coverage report written with the event log.

## Error handling

- **Lua runtime errors** end the thread, `DoString` or callback that raised them. The ScriptError log line has the 5.2.3 message and traceback, and the run continues, as in the exe.
- **Missing converted data** that the runtime needs (scene, flow, script) is an error naming it. A missing module in `require` is the stock Lua error with the searcher's message.
- **Unimplemented engine functions** are logged once and return nothing. **Unsupported node kinds** reached by the executor are named errors, and that instance terminates.
- **The 25-step cap** gives the exe's warning and terminates the instance.
- **Nothing fails silently.** Every unsupported path is a named log line.

## Testing

- **`mcsm_lua`:**
  - unit tests per rule (float32, `%.14g`, tables, metamethods, threads, the profile's differences);
  - differential tests against the **reference oracle**: PUC-Rio 5.2.3 built like the exe (float, `%.14g`, 32-bit chunks, fixed hash seed) by `build_ref_lua.sh`. Its sources and binaries live on the drive (`reference/lua-5.2.3/`, `tools/lua52f/`). Our own test programs' oracle outputs are committed as goldens, and a script regenerates them;
  - game-chunk differential traces: the boot scripts under a recording stub API, run in both VMs, must log the same calls and values;
  - the codec over all 1,574 chunks;
  - the native compiler against the oracle's `luac` over our corpus, the Lua 5.2 test suite and the 2,811 snippets.
  Tests that need the oracle or game data are dev tests that skip with a reason when it is absent.
- **`mcsm_flow`:**
  - unit tests per node kind and rule operator on synthetic flows;
  - the treehouse flow under a fake host that replays the D1 timeline;
  - every start node in the treehouse walks to an end, Wait or blocking point without errors.
- **`mcsm_game`:**
  - API unit tests;
  - headless boot over the slice (the 66 load-time engine calls in order, against the oracle stub trace);
  - the scripted runs A and B headless (event log, logic values, coverage report).
- **End to end:** the SP3 event-log and footage pipeline for D1, capture runs for the whole scene, and real-time play. Where practical, the CrossOver bottle running the original game is the behavioural reference for logic values after the same choices.

## Plans (executed in order; each gets its own plan file, opening with its research where needed)

| Plan | Covers |
|---|---|
| 4a | `mcsm_lua` runtime: values, float32, ltable port, VM with explicit frames and threads, errors and messages, stdlib + `gameApp` profile, chunk codec; the oracle on the drive; differential tests; boot-chunk traces under stubs |
| 4b | `mcsm_lua_native`: stock Lua 5.2.3 built like the exe through a build hook; `NativeLuaCompiler` behind `mcsm_lua`'s `LuaCompiler`; byte-identical against the oracle's `luac` on our corpus, the Lua 5.2 test suite and the 2,811 snippets; `load`/`DoString` from source |
| 4c | Flow format, the dlog → flow converter, and `mcsm_flow` (executor, the treehouse node kinds, choices, visibility, rules). Research first: the choice jump and Exchange retire, DlgRun and callback timing, Conditional with no match, the jump+return stack, `diesOff`, the idle-slot priority |
| 4d | `mcsm_game`: ScriptManager, the engine API for the path to `logic_freeWalk`, boot, scene lifecycle, several scenes, the property store with key callbacks; the slice gains scripts (`.luac` + unluac views), flows, logic and UI scenes, symbols; the player runs the real logic with keyboard choices and the overlay; the D1 regression. Research first: frame order, wait objects, engine-object and property marshalling, the callbacks' thread context, `SceneOpen`, the input path, `TextGetExtents` |
| 4e | Free walk: input maps, walk boxes and pathing, the walk animator, selection and use, nav cameras, `use_*` flows; through the trapdoor to `cs_forestWalk`. Research first |
| 4f | Montage: struggles, QTEs, the chore scrubber, timers, and failure paths (in-memory checkpoint restore if needed); `Game_EndScene("ForestStage")`; the ForestStage slice opens; scripted runs A/B and real-time acceptance; report. Research first |

## Rulings (executor)

- **R1.** One VM serves everything: archive scripts, Script nodes, visibility conditions, `DoString`. It is a bytecode VM (not a tree-walker), so evaluation order stays exactly as shipped and threads suspend anywhere without Dart `async`. Source is compiled by stock Lua itself (the user's decision after SP4a), so compiled code is luac's by construction.
- **R2.** Fixed hash seed: the original's `pairs` order over string keys is random per launch, so any fixed seed is faithful. Using the same seed in the oracle makes the differential traces exact.
- **R3.** The slice stores the shipped bytecode (decrypted `.luac`). Decompiled views are for people; editing workflows come with the editor ([[goal-editor]]).
- **R4.** The flow format covers every node kind S1's meta registry serializes (16; the exe's RTTI has 19, but CancelChoices, StoryBoard and ChorePlayer have no S1 meta class), so widening S1 doesn't change it. The executor implements the treehouse's kinds in SP4.
- **R5.** UI scenes run (agents, props, chores, text state) but aren't rendered; the overlay shows their state. Rendering is SP5, as in the roadmap.
- **R6.** Property keys are Symbols (CRC-64), so script names and `#crc` data keys meet without a complete name table.
- **R7.** Until 4d traces the frame order, it is input → threads → dialogs → chores → evaluate/apply/audio.
- **R8.** Capture mode is deterministic: fixed dt, fixed RNG seed and clock, scripted input.

## Open questions, and the plan that settles each

| Question | Plan |
|---|---|
| Does the choice jump retire the idle Exchange (stop + kill)? | 4c: yes, at once, with no end callback (`dialog-runtime.md`) |
| Does `DlgRun` execute the first node in the same frame? What is the latency of node, dialog and choices-available callbacks? | 4c: no, at the next `DlgManager::Update`; dialog-begin fires inside `DlgRun`; all callbacks are synchronous ScriptThreads |
| Conditional case order, first match, and the no-match case | 4c: child order, the first visible case, and no match continues |
| The jump+return stack; `diesOff`; `mVisibilityBehavior`; `mChoiceTransparency` | 4c: a nested organizer run; died after `NoteExecuted`; obey pre-checks the target; transparency is never read |
| The idle-slot base priority and per-slot counter | 4c: IdleSlotDefaults base (−500 Background, −998 others), counter++ then Activate → base |
| ScriptManager order in the main loop; whether new threads link at the head or the tail | 4d |
| Wait-object completion per blocking function (controller end versus after fade) | 4d |
| How agents, controllers, scenes and dialog nodes look in Lua (`type`, equality, table keys); property marshalling per type | 4d |
| Whether `SceneOpen` calls the named global after load; which call closes the old scene | 4d |
| The callbacks' thread context and error reporting | 4d |
| Exe key and button codes; how input maps reach Lua | 4d / 4e |
| Whether `table.getn/find/contains` and `#` differ on tables with holes | 4a |
| Telltale changes to `lvm.c` beyond configuration (the differential tests settle it) | 4a |
| Walk animator, pathing, selection, nav cameras | 4e |
| Struggle, QTE and scrubber engine parts; montage failure paths | 4f |
