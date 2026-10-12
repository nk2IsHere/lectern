---
name: status-sp4b
description: SP4b done — packages/mcsm_lua_native compiles Lua source with stock Lua 5.2.3 configured like the exe (FFI); LuaVm(compiler:) loads text everywhere; byte-identical to the oracle's luac on our corpus, the Lua 5.2 test suite and all 2,811 S1 dialog snippets
type: project
---

As of 2026-10-12 (branch `sp4`; plan `docs/superpowers/plans/2026-10-12-sp4b-lua-compiler.md`):
- **`packages/mcsm_lua_native`:**
  - vendors stock Lua 5.2.3 (`third_party/lua-5.2.3`, MIT, checksummed) with an exe-configured `src/luaconf.h`: float, `LUA_NUMBER_FLOAT`, `%.14g`, `lua_number2int` as `_ftol2`, 32-bit `LUA_INTEGER`, and the x87 `luai_nummod` (marked `mcsm:`);
  - a build hook builds only the core + lauxlib (21 files) with `src/mcsm_luac.c`, warning-free under `-Wall -Wextra`, exporting just `mcsm_luac_compile`/`mcsm_luac_free` (`mcsm_luac_compile`: fresh state, `luaL_loadbufferx` + `lua_dump`; no Lua errors cross into Dart);
  - `NativeLuaCompiler` implements `mcsm_lua`'s `LuaCompiler`;
  - `dart test` builds the native asset on Dart 3.13.
- **`mcsm_lua`:** `LuaVm(compiler: …)`. Text chunks go through it for `load` (string or reader), `loadstring`, `dofile`, `loadfile` and the require searchers, stock and gameApp. Without a compiler a text load is a clear `LuaLoadError`. `undumpChunk(sizeT: 8)` reads host-layout dumps.
- `compileRaw` rejects source or chunk names with code units above 0xFF (Lua text is bytes; pass Latin-1 strings).
- **Tests:**
  - `mcsm_lua_native` (12): every committed source compiles to `luac`'s bytes, and every corpus program runs from source with the oracle's output;
  - `load_text` and `err_syntax` match the oracle;
  - gameApp text resources;
  - `-t oracle`: the Lua 5.2.2 suite (27 files) and 2,811 snippets byte-identical, deterministic.
- **Found on the way:** stock C's `lua_number2int` is undefined out of int32. On arm64 it saturates, and `luac` then dedups constants ≥ 2³¹ depending on addresses. Both our native build and the oracle now define it as the exe's `_ftol2` (out of range → 0x80000000). The Dart VM's `numberToInt` does the same for both profiles. Regenerated goldens: only `lib_bit32.luac` changed.

**Why:** the user chose stock Lua's own compiler over a Dart port ("why reimplement what's already done"), and bytecode plus decompiled views over our own decompiler ([[decision-sp4]], [[goal-editor]]).

**How to apply:**
- Anything that loads Lua text (4c Script nodes and visibility conditions, 4d `DoString`, edited `.lua` scripts) needs a `LuaVm` built with `compiler: const NativeLuaCompiler()`.
- The player and tools depend on `mcsm_lua_native`. Pure-Dart contexts can still run bytecode.
- Decompiled views (unluac) belong with the slice's scripts (4d).

Related: [[status-sp4a]], [[decision-sp4]].
