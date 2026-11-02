# Logic, flow format and harness (sub-project 4)

Status: decided 2026-10-12 (compiler and stored form revised the same day, after SP4a); built 2026-10-12/13 (plans 4a–4f): the whole Ep101 treehouse scene plays from the game's own logic to `Game_EndScene("ForestStage")`.
The same design has since carried every S1 episode end to end.
Superseded parts: the plain functional overlay (SP5's UI scenes now render from the game's assets), in-memory-only saves (the user store is written to disk), and the frame-order guess (traced).

## Decision

- **All game Lua runs on our own pure-Dart Lua 5.2 VM** that keeps GameApp.exe's behaviour: archive scripts, dialog Script nodes, visibility conditions and `DoString` text alike.
  Why: the most faithful option; game logic is produced from the original data, never hand-ported into Dart.
  Rejected: hand-porting the scripts to Dart; translating Lua to another language.
- **Source text is compiled by stock PUC-Rio Lua 5.2.3,** configured like the exe and shipped as a native library behind a compiler interface (revised 2026-10-12).
  Why: compiled code is luac's by construction, with no Dart port of the lexer, parser and code generator.
- **Scripts are stored as the decrypted shipped bytecode,** with unluac's decompiled `.lua` beside them as the readable view and starting point for edits; a `.lua` source script in the slice replaces its chunk (revised 2026-10-12; the own decompiler and the byte-identical-source requirement were dropped).
  Edited code is checked by differential traces, not byte identity.
- **Dialogs convert node-for-node into our flow format** (ids, names, user props and links kept, since scripts address the graph through 50 Dlg* functions), run by a Dart executor that reproduces the exe's DlgManager, DlgInstance and node state machines.
- **Scope: the whole treehouse scene to ForestStage,** which pulls input, free walk, struggles and QTEs into this sub-project.
- Rulings recorded with the decisions:
  - one bytecode VM with explicit frames serves everything, so evaluation order stays as shipped and threads suspend at any depth without Dart `async`;
  - a fixed string-hash seed (the original's `pairs` order is random per launch, so any fixed seed is faithful, and the oracle uses the same seed);
  - the flow format covers all 16 node kinds S1's meta registry serializes;
  - property keys are Symbols (CRC-64 of the lower-cased name), so script names and `#crc` data keys meet without a complete name table;
  - capture mode is deterministic (fixed dt, seed and clock, scripted input).

## Current design

Packages:

- `packages/mcsm_lua` (pure Dart): Lua 5.2.3 as the exe builds it.
  - Numbers are float32 (rounded after every operation, x87-style `%`, `%.14g` text, `strtod` then float).
  - Tables port `ltable.c`, so `#` and `next` order match 5.2.3.
  - The VM covers all 40 opcodes with 5.2.3's metamethods and error messages; threads are coroutines over their own frame stacks.
  - The stdlib carries the exe's patches (non-raising `error`, `table.getn/find/contains`, the xorshift `math.random`, resource-system `require`) as `LuaProfile.gameApp`; oracle comparisons use `LuaProfile.stock`.
  - The chunk codec undumps and dumps every shipped chunk byte-identically.
- `packages/mcsm_lua_native`: the vendored stock Lua 5.2.3 compiler built with the exe's `luaconf.h`, wrapped by a small Rust library (`native/src/lib.rs`, built by `mcsm_cargo`) that returns the dumped chunk or the error text; no Lua error or `longjmp` crosses into Rust or Dart.
- `packages/mcsm_flow` (pure Dart): the flow model and the dialog executor (instances, node state machine, the 25-step cap, choices, visibility, rules), reaching scripts, chores, idles and properties through a `FlowHost` interface.
- `packages/mcsm_game` (pure Dart plus the native compiler): ScriptManager (threads, wait states, the blocking engine functions), the engine API under the game's Lua (every registered name exists as a global; unimplemented ones log once), engine objects, several scenes, boot, scene lifecycle, input maps, free walk, montage parts, saves.
- `packages/mcsm_runtime` (extended): several scenes, the property store with parent chains, Symbols and key callbacks, controller additions, the traced IdleManager.
- `tools/mcsm` slice additions: `scripts/` (`.luac` plus `scripts/view/*.lua` from unluac, `index.json`), `flows/`, logic and UI scenes, input maps, `symbols.json`.
- `apps/mcsm_player`: a game session in place of the D1 driver, with keyboard, mouse and pad input, scene switches, routes and scripted input in capture mode.

The flow format (`flows/<dlog>.flow.json`, header `mcsm.flow/1`): nodes keep their DlgObjID, name, kind, links, folder, user props (resolved to named keys, unknown ones as `#crc`), visibility block and per-kind payload; rules keep their logic groups and items; unknown fields are kept under `extra`.
All 121 S1 dialogs convert losslessly.
The format and the executor's traced semantics: docs/formats/port/flow.md, docs/formats/telltale/dialog-runtime.md.

Boot and entry:

- The exe's sequence: the engine searcher, environment patches, `_system.lua`, `_engine.lua`, `Project.lua`, `EpisodeSystem.lua`, then the episode start.
- Debug entries use the game's own debug branches.

Errors: Lua errors end the thread, `DoString` or callback that raised them and log the 5.2.3 message and traceback, as in the exe; missing converted data is an error naming it; unsupported node kinds terminate their instance with a named error; nothing fails silently.

Verification:

- `mcsm_lua`: unit tests per rule; differential tests against the reference oracle, PUC-Rio 5.2.3 built like the exe (research/2026-10-12/sp4/build_ref_lua.sh, sources fetched by fetch_lua_src.sh; binaries under `$MCSM_DATA`), with our test programs' outputs committed as goldens; shipped boot chunks traced under a recording stub API in both VMs (the stub's origin is research/2026-10-12/sp4/stubrun.lua); the codec over all shipped chunks.
- `mcsm_lua_native`: byte-identical to the oracle's `luac` on our corpus, the Lua 5.2 test suite and every S1 dialog snippet (exported by research/2026-10-12/sp4/snippets_export.py, compiled by compile_snippets.lua).
- `mcsm_flow`: unit tests per node kind and rule operator; the treehouse flow under a fake host.
- `mcsm_game`: API tests, headless boot, scripted runs headless; the D1 event log as a regression.
- Tests that need the oracle or game data skip with a reason when it is absent.

## Links

- Area overviews: docs/areas/runtime.md, docs/areas/player.md, docs/areas/testing.md
- Formats: docs/formats/telltale/lua-runtime.md, docs/formats/telltale/lua-api.md, docs/formats/telltale/resdesc.md, docs/formats/port/flow.md, docs/formats/telltale/dialog-runtime.md, docs/formats/telltale/engine-api/
- Research scripts: research/2026-10-12/sp4/
- Code: packages/mcsm_lua, packages/mcsm_lua_native, packages/mcsm_flow, packages/mcsm_game, packages/mcsm_runtime, tools/mcsm, apps/mcsm_player
