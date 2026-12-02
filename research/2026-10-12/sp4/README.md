# Reference Lua 5.2.3-float and the shipped Lua corpus

**Question.** Which Lua does GameApp.exe embed, and can a stock build compiled the same way serve as the reference oracle for our Lua runtime and compiler?

**Answer.** Lua 5.2.3 with `float` numbers and no `LUA_COMPAT_ALL`; the stock build configured like the exe loads every shipped chunk (S1 and S2) and re-dumps each byte for byte.
It is the oracle for `packages/mcsm_lua` and `packages/mcsm_lua_native`.

**Docs.** docs/formats/lua-runtime.md (the build, the exe's library tables, addresses).

**Files.**
- `fetch_lua_src.sh`, `build_ref_lua.sh`: fetch the checked 5.2.3 source and build `lua52f`/`luac52f` into `$MCSM_DATA/tools/lua52f/` (the goldens scripts of both Lua packages use it).
- `fetch_lua_tests.sh`: fetches the Lua 5.2.2 test suite beside the oracle (`$MCSM_DATA/tools/lua52f/lua-5.2.2-tests/`), which `packages/mcsm_lua/test/native/large_corpus_test.dart` compiles with both compilers.
- `snippets_export.py`, `compile_snippets.lua`: the dlog snippet corpus as records and their reference compile; `packages/mcsm_lua/test/native/large_corpus_test.dart` runs `compile_snippets.lua` on the Lua of S1's dialogs in the game folder.
- `stubrun.lua`: the first differential runner (shipped bytecode under a logging stub API); `packages/mcsm_lua/test/support/trace_harness.lua` grew from it.
- `lua_libs.py`: dumps the exe's `luaL_Reg` library tables (uses `research/2026-10-10/visual/pe.py`).
- `funcat.py`: the function containing an address in an llvm-objdump listing.

**Run.** `sh fetch_lua_src.sh [dest]`, `sh build_ref_lua.sh [src] [out]` (defaults under `$MCSM_DATA`); `lua52f compile_snippets.lua <in.rec> <out.dumps>`; `python3 -I lua_libs.py <GameApp.exe>`; `python3 -I funcat.py <full.asm> <names.tsv|-> <hexaddr>…`.
Outputs derived from the exe stay under `$MCSM_DATA`.
