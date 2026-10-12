# SP4 research: how the game's Lua logic reaches our runtime (REPORT-lua)

2026-10-12. Saved by the session from the Lua researcher's returned report (its harness blocked report-file writes). Scope: the language and execution question only; the treehouse flow trace is in REPORT-flow.md.

Evidence tags: [LOCAL] = game data, [EXE] = GameApp.exe disassembly (addresses given), [SRC] = third-party reference, [INF] = inference.

## Summary and recommendation

**Recommendation: (d), a hybrid with one Lua runtime.**
- **Dialogs.** Dlg graphs become our own flow-graph format; a Dart flow executor runs it and replaces the engine's C++ Dlg runtime.
- **All Lua runs on one pure-Dart Lua 5.2 implementation:** the archive scripts; the Lua text embedded in dialogs (Script nodes and visibility conditions); the Lua text the engine runs from props (`DoString`). The implementation is a register VM with float32 numbers, explicit frames (so script threads are coroutines), the exe's environment patches, and a Lua source compiler.
- **Stored form.** Archive scripts are stored in our data as decompiled Lua 5.2 source (option (b)'s IR); each file must recompile byte-identically to the shipped chunk.
- **Order.** Build the VM first, running the shipped bytecode, so the slice runs real logic early; the VM is also the oracle for the decompiler. Switch the stored form to decompiled source once round-trip passes.
- **Option (c) is rejected.** Hand- or auto-porting the logic into flow nodes would rewrite ~150k instructions of game logic per season, lose engine semantics, and break the "produced from original data, not by hand" rule.

**Why, in short:**
1. **The corpus is stock Lua 5.2.3 compiler output**, so a faithful VM is a bounded, well-specified job. All 1,574 shipped chunks (S1 1,021 + S2 553 copies) load in PUC-Rio Lua 5.2.3 configured like the exe (float `lua_Number`, `"%.14g"`, 32-bit chunk layout) and re-dump byte-identically [LOCAL + oracle build]. 37 of 40 opcodes used; no coroutine library, no `loadstring`, no `_ENV`/`setfenv` tricks, no `pcall`/`error`; metatables in only 2 modules.
2. **Lua text is compiled at runtime from game data, so every option needs a Lua compiler anyway:** 2,568 Script nodes, 243 visibility conditions, `DoString` on prop values, `SetSaveFinishedCallback` strings. All 2,811 S1 dialog snippets compile under 5.2.3; 98.5% of Script nodes are only calls. With a compiler, a "no general Lua" design (c) saves nothing.
3. **Scripts depend on engine-specific semantics that a port must keep** (and hand-porting would silently "fix"): `error()` never raises; numbers are float32 (`tostring(0.1)` = `0.10000000149012`; `367345665` is stored as `367345664`); `math.mod`, `gfind`, `table.getn/find/contains` are engine additions; the RNG is xorshift128; Script nodes run as threads with a proxy `_ENV` holding `self`; vis conditions run as `return <text>` and the result is compared as a string against `"false"`/`"nil"`.
4. **Scripts read and drive the dialog graph** through 50 Dlg* engine functions, and wrap the returned node tables in metatables (ToolDialog.lua). The flow format must keep node identity, names, props and links addressable from Lua: a translated graph *plus* Lua.
5. **Saves hold no Lua heap or thread state:** SaveGame = {mLuaDoFile, agent transforms, runtime prop-set names, enabled sets}. The interpreter never needs serialisable state.
6. **Verification is strong for (a), (b), (d):** a reference VM/compiler built from stock 5.2.3 configured like the exe; byte-exact recompile of decompiled source (debug info complete: line per instruction, local names and scopes); differential call traces on real game bytecode (a proof of concept already runs the boot scripts in the reference VM).

## 1. Corpus (bytecode)
Sources: decrypted chunks in `/Volumes/external/mcsm-data/research/2026-10-10/narrative/lua-s{1,2}/`, scanned with `corpus_scan.py` and `cfg_check.py`.

| | S1 winners | S1 all copies | S2 winners | S2 all copies |
|---|---|---|---|---|
| Scripts | 313 (3.04 MB) | 1,021 | 322 (4.78 MB) | 553 |
| Functions (main + nested) | 3,842 (313 + 3,529) | 19,441 | 5,514 | 12,432 |
| Instructions | 150,563 | 819,065 | 244,487 | 579,840 |
| Largest function / max stack / nesting depth | 1,212 / 98 / 3 | same | 1,135 / 107 / 5 | |

- **Debug info is 100% present** [LOCAL]: line info for every instruction, 15,967 named locals with pc ranges (S1 winners), upvalue names. Source paths look like `file:///c:/telltale/projects/minecraft/...`.
- **The exe embeds `$LuaVersion: Lua 5.2.3`**; its number format string is `"%.14g"` (no `"%.7g"`) [EXE strings].

**Opcodes (S1 winners):** GETTABUP 26,038; CALL 24,440; LOADK 15,374; MOVE 14,401; JMP 13,715; GETUPVAL 9,996; TEST 7,844; GETTABLE 6,632; RETURN 6,389; LOADBOOL 4,382; CLOSURE 3,529; SETTABLE 2,936; SETTABUP 2,254; EQ 1,957; SETUPVAL 1,614; LOADNIL 1,196; SELF 1,055; CONCAT 1,021; NEWTABLE 1,019; LT 641; TFORCALL/TFORLOOP 596; SUB 437; ADD 410; TAILCALL 309; MUL 301; SETLIST 288; LE 227; NOT 184; FORPREP/FORLOOP 169; DIV 143; TESTSET 111; LEN 97; UNM 60; VARARG 20; MOD 13. **Never used in any copy of either season:** POW, LOADKX, EXTRAARG (37 of 40 used).

**Language features** (S1 winners / S2 winners)

| Feature | Use |
|---|---|
| Closures capturing locals | 2,391 / 3,467 functions (~68% of nested functions); SETUPVAL 1,614 / 2,339; JMPs closing upvalues 58 / 80 |
| Varargs | 15 / 38 nested vararg functions; VARARG op 20 / 44 |
| Loops | generic for 596 / 987 (ipairs 365 / 641, pairs 144 / 239, string.gmatch 3 / 11, other iterators 103 / 121); numeric for 169 / 343; while 247 / 385 plus 21 / 23 `while true` thread loops; repeat 42 / 60 |
| goto | None in S1 (all 19,441 functions in all copies have properly nested loops; no jump enters a loop body). S2: one function (`CombatMagmaGolemBossAI.lua` main/12, 2 copies) has crossing loop ranges, a possible `goto`. |
| Metatables | `setmetatable` in 2 modules, 26 sites: Class.lua (UI OOP: `__index`, `__call`, `__tostring`) and ToolDialog.lua (wraps Dlg node tables with `__index`; loaded at boot by `_engine.lua`). No `getmetatable`. `rawget` 35 / 78, mostly `rawget(_G, name)` existence checks. |
| Coroutine library | 0 uses in all copies; threads are engine-managed (§2) |
| pcall / xpcall / error | 0 / 0 / 0; `assert` 7 / 15 |
| Loading code | `require` 335 / 556 (all constant names); `LoadScript` 9 / 7; `dofile` 2 / 5 (boot); `load` 1; `loadfile` 1; `loadstring` 0; `DoString` 20 / 27 sites (S1 all copies: 127) |
| Environment | No local/upvalue `_ENV`; no `_ENV` writes; `getfenv`/`setfenv` unused (only shimmed in `_engine.lua`); dynamic `_G[name]` reads 2 / 4; dynamic global writes 0 |
| String library | lower 78, format 74, gsub 65, sub 64, find 42, match 36, len 18, upper 17, byte 5, char 4, gmatch 3, reverse 1, plus method forms (~53). Lua patterns and C-printf `format` required. |
| Table library | insert 209, **getn 161**, **find 44**, remove 37, **contains 35**, sort 14, concat 5 (bold = engine additions) |
| Math library | abs 86, max 34, **random 25** (engine RNG), min 24, floor 17, rad 12, deg 11, atan2 9, pi 8, **mod 5** (engine alias), pow 4, acos 4, … |
| io / os / debug | io.open 8, os.date 2, os.execute 1, debug.getinfo/traceback 1 each (dev/tool paths only) |
| Number constants | 2,209 small integers, 732 non-integers, 5 integers ≥ 2^24; `1e12` is stored as 999999995904 (float32 visible in the data) |

**Prior-art claims, settled:** TTK's "S1 = Lua 5.1.2" is wrong (Lua 5.2.3). `ttFixupLua51Script` (embedded in the exe) is a *source* fixup for 5.1-style `arg` and 5.0 `for … in t`, irrelevant to shipped bytecode.

## 1b. Lua text embedded in data
**S1 dialogs** (121 global-winner dlogs exported with `mcsm json`, analysed with `dlog_lua.py` and its Lua 5.2 parser `luasrc.py`, compiled with the reference `luac`):
- 112 dlogs carry Lua: 2,811 snippets — 2,568 `DlgNodeScript.mScriptText` (1,704 distinct) and 243 non-empty `mScriptVisCond` (114 distinct). No other Lua-bearing dlog fields.
- **Script node shapes:** 1,973 single call with literal arguments (77%); 160 single call with expression arguments; 396 several calls (2,529 / 2,568 = 98.5% call-only); 34 use more (`if` 11, numeric `for` 7, generic `for` 6, `while` 3, `local` 15, assignment 4, one function definition); 5 empty. Statements per node: 1 in 2,151; ≤ 3 in 2,494; max 12.
- **Flags:** 190 blocking, 2,376 non-blocking, 2 executeOnRetire. 192 scripts call a waiting function (Yield, WaitForNextFrame, RenderDelay…), 62 in *non-blocking* nodes — they only work because the engine always runs Script nodes as threads (§2).
- **186 distinct callees**, mostly script-defined game logic: Notification_ShowChoice 725, Vector 228, Checkpoint 227, Death 149, WaitForNextFrame 124, AgentSetWorldPos 101, Struggle_Enter 94, ControllerPause 78, Station_Exit 77, Inventory_AddItem 74, …
- **Vis conditions:** calls 119, `and`/`or` 40, `not call` 24, literal `false` 20, parenthesised arithmetic compares 13, call-compare 12, `not (...)` 4; 8 odd ones (trailing `;`, comment-only, bare call with `;`). Callees: Crafting_IsItemBuilt 65, AgentGetProperty 34, IsPlatform* ~100, PlayerChoice_IsFemale 18, DlgNodeGetChildNodes 16, Input_* 26, `table.getn` 10.
- **All 2,811 compile under 5.2.3** with the engine's `return ` wrapping for conditions. Bytecode: median 5 instructions; p95 17 (scripts) / 38 (conditions); max 92 / 106; 18,395 total; opcodes a subset of the 37; no integer literals ≥ 2^24; 669 non-integer literals.
- **S2 dlogs not re-parsed** (the typed reader covers S1); the 2026-10-10 raw-string scan found Lua in all 77 S2 dlogs with 197 distinct callees.

**Other Lua text the engine runs** [LOCAL scripts]: `DoString(text)` from prop values (`Button - Command`, `QTE - On Success/Failure Execute Script`, `QTE - Player Movement Script`, `Logic Listener - On Logic Change Function`, `Tab Panel - On Open/Close Function`) and from the logic key `Script - Command` (`Game.lua` `OnSetScriptCommand` → `DoString(value)`, so a chore or dialog setting it executes Lua); `SetSaveFinishedCallback("SaveLoad_CheckForCloudSync(\"…\", true)")`. Not yet counted: how many `.prop`/`.scene`/`.chore` values carry Lua text (open question 6).

## 2. Engine coupling
**Embedded Lua build** [EXE]: PUC-Rio 5.2.3, 32-bit; `lua_Number` = float; `LUA_NUMBER_FMT` = `"%.14g"`. Effects: `tostring` prints the float widened to double (e.g. `0.10000000149012`); integers above 2^24 lose precision, including as table keys and in IDs crossing the API boundary. Stdlib tables dumped from `.rdata` by `lua_libs.py`: base without `loadstring`/`unpack` in its table; stock string, table (concat insert pack unpack remove sort), coroutine, os, io, debug, bit32; math with cosh/sinh/tanh/pow/frexp/ldexp.

**Environment patches at boot** [EXE 0x51c13c–0x51c45e]: `string.gfind = string.gmatch`; `math.mod = math.fmod`; global `unpack = table.unpack`; `loadstring = load`. An engine searcher in `package.searchers` (0x5146e0 → resource script loader 0x5139f0), so `require`/`LoadScript` read from the resource system. Engine replacements: `debug.traceback`, `dofile` (0x514720), `loadfile` (0x514780), `print` (0x5117e0); **`error` (0x511770) logs string arguments to the ScriptError channel and returns 0 — it never raises**; **`math.random`/`math.randomseed` (0x511f60 / 0x5117f0)**. `table.getn/contains/find` registered separately (0xc1b565–0xc1b5a5). **RNG:** engine xorshift128 with Marsaglia's default state (0x6409d0, step 0x640aa0); `random(m,n)` = m + r % (n−m+1); `random(n)` = r % n + 1; `RandomSeed(0)` (Project.lua) seeds from `time()`.

**C functions** [EXE]: 1,263 names registered by static initialisers (`push name; push fn; call 0x511850`), table in `s1_lua_reg_table.tsv`; S1 scripts read 582. Scripts *wrap* engine functions by reassigning globals (SceneOpen, CameraPush/Pop/Activate, CursorHide, nine Dlg* functions, RenderSetAspectRatio), so engine functions must be ordinary first-class values in the globals table.

**Threads and waits** [EXE]:
- **`ThreadStart(fn, …)`** (0x72f8b0): checks `fn` is a function (else logs a ScriptError, returns 0); 0x512ab0 creates a ScriptThread (its own Lua coroutine) and **resumes it immediately** (runs synchronously until its first yield); returns a thread handle.
- **Resume helper (0x512220):** `lua_resume`, then moves results; on a status other than OK/YIELD it logs a ScriptError and the thread ends.
- **Per frame**, ScriptManager update (0x51d3b3) → 0x6f6030 walks the thread list in list order; each thread's update (0x6f5c40) checks its wait state: flag 0x100 wait object polled (pushes results when done); 0x20 `Sleep` (timer −= frame dt in float, released at ≤ 0); 0x200 `WaitForNextFrame` (frame counter changed); 0x400 `WaitForCallbacks` (callback counter changed). With no blocking flags left it resumes the thread in the same pass. A plain `Yield` sets nothing (resumes at the next update). Finished threads (flag 4) are unlinked.
- **Outside a ScriptThread:** `Yield`/`Sleep` are no-ops (current thread from a registry lookup, 0x6f5840, null → no yield); `WaitForCallbacks` logs a ScriptError.
- **38 `lua_yieldk` sites in 36 engine functions = the blocking API:** Yield, Sleep, WaitForNextFrame, WaitForCallbacks; DlgWait, DlgRunAndWait, DialogWait, DialogRunAndWait, DialogContinueAndWait; ChorePlayAndWait, ControllerWait, PathAgentToAndWait, PathAgentWait, SoundPlayEventByGuid/ByNameAndWait, SoundPlayAndWait, AudioPlayAndWait, VoicePlayAndWait, PlayAnimationAndWait; ResourceArchiveWaitForCaching, Http(Signed)Get/PostAndWait; platform UI/achievement/sign-in waits. Each sets a wait state and yields (no busy-looping).

**How the engine enters Lua:**
- **(a) A global function named by a string:** `SceneOpen(scene, "ForestTreehouse")` / `SceneAdd(scene, fn)` (87 / 13 S1 sites) call the named global after loading; hooks `EngineOnSceneAddFinished`, `GenerateLookAtTargets`, `EnginePostUpdate` (per frame once `SetDoPostUpdateScriptCall(true)`); handlers by name: `InputMapperAddEvent` (435 handler names in S1), `DlgSetCallbackNodeBegin/End`, `DlgAddCallback{DialogBegin, DialogEnd, ChoicesAvailable}`, `SceneAddOnCameraChangeCallback`, `PhysicsSetDoneMovingCallback`, store and network callbacks.
- **(b) Function values:** `PropertyAddKeyCallback` (88 closures plus named functions), `ThreadStart` (87 closures), `EngineAddOnAgentSetupCallback`, `AgentAddOnDestroyCallback`, (S2) `Game_SetSceneInitFunction` (22). [INF] Engine-invoked callbacks run on the calling state, not in a ScriptThread (a `Yield` inside them is a no-op).
- **(c) Lua source compiled at runtime:** **Script node** [EXE 0x970a2b–0x970b24]: `luaL_loadbufferx(text, mode "bt")`; the chunk's `_ENV` upvalue is replaced by a fresh table `{self = <node instance>}` whose metatable has `__index` = `__newindex` = the globals; started as a ScriptThread (0x512ab0), handle kept on the node instance (blocking nodes wait on it [INF]). **Visibility condition** [EXE 0x9e2ea0]: trim; empty = visible; no `"return "` → prefix it; execute via 0x517390; results to strings; hidden if `"false"` or `"nil"`; no result (comment-only) = visible. **`DoString`** (0x753220 → 0x517390) runs synchronously.
- **(d) Dialog introspection:** S1 scripts read 50 of the exe's 136 Dlg*/Dialog* functions (177 reads), e.g. DlgGetObjUserPropsValue, DlgIsObjVisible, DlgGetCurPlaybackController, DlgNodeGetNextNode/ChildNodes, DlgEvaluateToNode, DlgGetChoices/SelectChoice; ToolDialog.lua wraps the returned node tables with metatables.

**Save games:** SaveGame = {`String mLuaDoFile`, `DCArray<AgentInfo>` (name, scene, position, rotation, attachment), `Set<Symbol> mRuntimePropNames`, `Set<Symbol> mEnabledDynamicSets`} [SRC TelltaleToolLib `EventStorage.h`; LOCAL exe strings `mLuaDoFile`, `" Runtime Properties`, `PropertyDontSaveInSaveGames`]. **No Lua tables, closures or threads are saved**; scripts rebuild their state from logic props on load (`Script - Current`, the checkpoint dialog and node, the `logic_*` runtime properties; SaveLoad.lua). Save fidelity is a property-store concern (SP5).

## 3. Options
Effort is a rough size class in pure-Dart LOC. The Telltale API layer is common to all options and the largest item: ~100–150 functions for the treehouse opening; 461 referenced by the Ep101 boot closure; 582 used by S1.

| | Fidelity | Effort | Risk | Fit with "our flow format" |
|---|---|---|---|---|
| **(a) Dart Lua 5.2 VM over the shipped bytecode, plus the API** | Highest by construction: runs the exact shipped code incl. bugs, float32, error tolerance and thread timing (if VM semantics match 5.2.3 + patches) | Medium: VM core 2.5–3.5k LOC (37 opcodes, calls, varargs, tail calls, upvalues, metatables, float32, explicit frames for threads); stdlib as in the exe 1.5–2.5k (Lua patterns, `%g`-exact format, xorshift); **plus a source compiler anyway** (2,811 snippets, DoString, conditions) 3–4k | Low–medium (fixed spec; the reference oracle exists and loads every chunk) | Poor alone: bytecode is neither editable nor ours |
| **(b) Decompile to an owned IR (Lua 5.2 source), run in our interpreter** | Same as (a) when every file recompiles byte-identically (provable) | (a)'s runtime + a decompiler 3–5k LOC (debug info and stock compiler output make it tractable; short-circuit expressions and if/elseif chains are the hard part) | Medium (decompiler bugs caught by the byte-exact round trip; `goto` is a valid fallback; one S2 candidate) | Good: readable, editable scripts produced from the original data, same language as the embedded snippets |
| **(c) Dlg → flow nodes, hand-/auto-port script logic, no general Lua** | Low: 1,647 S1 script globals and 150k instructions (2,710 functions just to boot an episode) re-expressed; engine quirks lost (non-raising `error`, float32, thread/yield rules, Lua text in props); per-episode script variants multiply the work (1,021 copies of 313 names) | Very large, repeated per scene and episode; an automatic port is a decompiler plus a new language (strictly more than (b)) | High (divergence, untestable equivalence) | Looks cleanest but violates "produced from original data, not written by hand"; can't serve scripts calling the Dlg* API on the graph |
| **(d) Hybrid (recommended): Dlg → our flow graph; all Lua on one Dart 5.2 runtime; scripts stored as (b) source; (a) first milestone and oracle** | Highest | (b) + the flow executor (needed in every option) | Medium, front-loaded on the VM and compiler (verifiable) | Best: graph and logic data both ours, editable, produced from the original |

**Design notes for (d):**
- **One execution engine:** our VM executes Lua 5.2 register bytecode and our compiler emits it, targeting luac-identical output (keeps evaluation order exactly as shipped; checkable against the reference `luac`/`lua`). A separate tree-walking interpreter would need Dart `async` to suspend threads, breaking synchronous engine → Lua callbacks (microtask ordering); explicit frames are the right model.
- **Float32 emulation:** compute in double and round to float32 after every arithmetic op (exact for + − × ÷); `%` mirrors C's mixed typing in `luai_nummod` (a/b in float, `floor` in double, result rounded to float); math functions via double libm then cast; `tostring` = exact C `%.14g` of the widened float; `tonumber` = `strtod` then cast.
- **Flow format:** keep Dlg node IDs, names, user props, chain links and children so the Dlg* API works against it. Script node and condition payloads stay Lua text with the engine's wrapping rules (thread + `{self}` environment; `return ` + string test). Logic and Rule nodes stay declarative data.
- **Unknown API calls** log a ScriptError and return nil (the engine is tolerant).

## 4. Verification strategy
1. **Reference oracle (research-only, not vendored):** PUC-Rio Lua 5.2.3 with three number macros (`LUA_NUMBER float`, `"%.14g"`, `strtod`) and a 4-byte `size_t` in dump/undump; `build_ref_lua.sh` builds it from a local stock `lua-5.2.3/src` (source used: the local clone of LUAforTelltaleGames, equal to Telltale-Editor's `lua523` apart from RCS ids, one `llex` error call and a `loslib` mkstemp guard). Proven: it loads all 1,574 shipped chunks and **re-dumps every one byte-identically** (`redump.lua`).
2. **Loader and writer:** `packages/telltale` LuaChunk parses every chunk; add a writer and require a byte-identical re-dump, matching the oracle.
3. **VM conformance:** differential tests against `lua52f` (generated programs for arithmetic and float32, `%.14g`, string patterns, `#`, tables, metatables, varargs, closures, threads); **game-code differential traces** (same shipped bytecode in `lua52f` and the Dart VM under the same recording stub API; compare engine-call traces and return values). Proof of concept: `stubrun.lua` runs `_system.lua`, `_engine.lua`, `Project.lua`, `EpisodeSystem.lua` in the reference VM; with nil-returning stubs it loads 25 modules and logs 136 engine calls before stopping where real engine values are needed.
4. **Compiler:** compile all 2,811 snippets (later every decompiled source) in Dart and with `luac52f`; target byte-identical output; differential execution as fallback.
5. **Decompiler:** each statement on its original line with original local names; recompile with `luac52f` (and ours); require byte-identical chunks *including debug info*, per file, for S1 (1,021 copies) then S2; per-function pass rate; failures get goto-style output plus differential traces.
6. **End to end:** the SP3 event-log and footage pipeline, and the CrossOver bottle running the original game (decision-sp3-runtime) as the behavioural oracle; compare logic and save props after scripted choices. The exe registers `LuaSetTrace`/`LuaNotTrace`/`DebugPrintLuaMemoryStats` (in-game tracing? unverified).

## 5. Slice minimum (Ep101 treehouse)
- **Modules:** episode boot statically loads **150 modules: 2,710 functions, 106,981 instructions** (71% of S1's winner instructions) — closure from `_system.lua`, `_engine.lua`, `Project.lua`, `EpisodeSystem.lua`, `EpisodeBoot.lua`, `ForestTreehouse.lua` (`module_closure.py`). The 6 missing requires (CrowdPlay*, MinecraftTools, AutoNotification, GameSpecificScriptRequires, Menu_CrowdPlayMessaging) are guarded by `ResourceSetEnabled`/`ResourceExists`. Load the Ep101-active copies through the SP2h episode mount (some scripts differ per episode, e.g. TheEnd.lua).
- **The language subset is effectively all of it:** the same 37 opcodes; closures in 1,790 functions; varargs in 13; metatables (Class.lua and ToolDialog.lua load at boot); string patterns and format; table getn/find/contains; math.random/mod; float32. Not needed: the coroutine library, goto, POW/LOADKX/EXTRAARG, real io/os/debug (stub them).
- **Engine API:** 461 engine functions referenced in the closure, **66 at load time** (property, config, platform and render-quality setters, ResourceSet*, ThreadStart, DlgSetCallbackNode*, PropertyAddKeyCallback, EngineAddOnAgentSetupCallback, SetDoPostUpdateScriptCall, RandomSeed, …; list in `api_surface.py` output). The opening path to the first choice executes ~56 script functions and ~97 engine functions (SP3 `opening_path_calls.csv`); everything else can be log-and-nil stubs.
- **Threads in the closure:** ThreadStart 164, Yield 219, Sleep 40, ChorePlayAndWait 74, ControllerWait 20, WaitForNextFrame 14, DlgWait 2, ThreadKill 63 references; DoString 16 (Game.lua's `Script - Command` among them).
- **The dialog (`env_forestTreehouse.dlog`):** 47 Script nodes, all calls with literal arguments (33 single, 14 multi; 8 blocking). Callees: Notification_ShowChoice 12, RenderDelay 7, Struggle_Enter/Exit 6+6, CameraActivate 4, Notification_ShowTutorial 3, Dialog_StopBackground 3, Checkpoint, Game_PreloadScene, Game_EndScene, PlayerChoice_SetSFXGender, Navigate_Enable. 5 conditions: 4 literal `false`, 1 `not PlayerChoice_IsFemale()`.
- **Engine semantics the slice needs:** the vis-condition and Script-node rules; the ScriptThread scheduler rules; SceneOpen calling the named function; per-frame EnginePostUpdate; non-raising `error`; the engine searcher for `require`.
- **What changes for the D1 driver:** the scripted Dart driver is replaced by `ForestTreehouse()` → `Game_NewScene`/`Game_StartScene` → `Dialog_Run`, running for real on the runtime API D1 already uses.

## 6. Open questions
1. **Frame order:** where ScriptManager update (0x51d3b3 → 0x6f6030) runs relative to chore, dialog and audio updates; whether new threads link at the head or tail (same-frame resume order).
2. **Wait objects (flag 0x100):** the exact completion condition per blocking function (e.g. does ChorePlayAndWait finish at controller end or after fade-out?).
3. **Engine `table.getn/find/contains`** (0x78d7xx): semantics on tables with holes; whether `#` must emulate Lua 5.2's array/hash border exactly.
4. **pairs order:** string-key order is random per launch in the original (5.2.3 seeds its hash from time and addresses); we may choose insertion order but must confirm no visible logic depends on it.
5. **Engine-invoked callbacks:** confirm they run on the main state (Yield a no-op) and how their errors are reported.
6. **Lua text in props, scenes and chores:** a census of `Script - Command`, `Button - Command`, QTE script keys, etc. across all data.
7. **S2:** the `Minecraft2.exe` (x64) registration table and patches; S2 dlog snippets once the MSV6 reader exists; the crossing-loop function (possible `goto`).
8. **Telltale VM changes:** whether `lvm.c` has changes beyond configuration (the stock format and `$LuaVersion` suggest not [INF]; differential tests settle it).

## Files
**Repo (code only), `research/2026-10-12/sp4/`:** `corpus_scan.py` (opcode and feature census), `cfg_check.py` (loop and jump structure), `luasrc.py` (Lua 5.2 source parser), `dlog_lua.py` (dialog snippet census), `snippets_export.py` / `compile_snippets.lua` / `snippet_stats.py` (compile and size the snippets), `lua_reg_table.py` (exe registration table), `lua_libs.py` (stdlib `luaL_Reg` dump), `funcat.py` (function-at-address disassembly), `module_closure.py` / `api_surface.py` (slice sizing), `redump.lua` (oracle round-trip check), `stubrun.lua` (differential-trace proof of concept), `build_ref_lua.sh` (reference oracle build).

**Drive (`/Volumes/external/mcsm-data/research/2026-10-12/sp4/`):** `s1/json/dlog/` (121 dlog JSON), `corpus_*.json`, `cfg_*.json`, `dlog_lua_summary.json`, `dlog_lua_snippets.tsv`, `dlog_snippets.{rec,dumps}`, `s1_lua_reg_table.tsv` (1,263 names → C addresses), `s1_lua_stdlib.tsv`, `s1_names.tsv`, `yield_sites.txt`, disassembly excerpts `*_dis*.txt`, `closure_*.txt`, `stubrun_trace.txt`, `full_text.asm.idx`. The reference binaries were built in the session scratchpad only.
