---
name: status-sp4a
description: SP4a done — packages/mcsm_lua is Lua 5.2.3 as GameApp.exe builds it (float32, x87 %/tonumber, MSVC CRT text, exe patches, threads, codec); corpus programs and shipped-code traces match the reference oracle; text loads through 4b's native compiler
type: project
---

As of 2026-10-12 (branch `sp4`; plan `docs/superpowers/plans/2026-10-12-sp4a-lua-runtime.md`):
- **`packages/mcsm_lua`**, pure Dart. It contains:
  - values and float32 numbers (C-exact `%.14g` per CRT);
  - an `ltable.c` port with the fixed hash seed 0;
  - the chunk codec, byte-identical on all 1,574 shipped chunks;
  - a VM with explicit frames and the 5.2.3 closure cache;
  - 5.2.3 error messages (`getobjname` variable info, call-site names, traceback);
  - threads (`LuaThread.resume`, natives yield with `return L.yield(n)`);
  - every stdlib in `luaL_openlibs` order, so the globals layout equals the oracle's.
- **Profiles:**
  - `LuaProfile.stock` mirrors the reference oracle;
  - `LuaProfile.gameApp` adds the exe's patches: non-raising `error`, no-op `print`, `debug.traceback` returning `""`, the engine `require` searcher (`Couldn't read file: %s`), `table.getn/find/contains`, `math.mod`, `string.gfind`, `unpack`/`loadstring`, xorshift `math.random` on `vm.rng`, 32-bit `%d`.
  - gameApp number text follows the exe's static MSVC CRT: 3-digit exponents (`1e-006`), `1.#INF`/`-1.#IND`/`1.#QNAN` (with a precision they act as digits: `%.2f` of inf is `1.#J`).
  - Both profiles do `%` and `tonumber(s, base)` as the exe's x87 code at 53-bit precision (D3D9 `FPU_PRESERVE`): `a - floor(a/b)*b` in double with the floor stored as float; `tonumber` rounds to float once per digit.
  - Facts with exe addresses are in `docs/formats/lua-runtime.md`.
- **Reference oracle:** PUC-Rio 5.2.3 from lua.org (checksummed), built by `research/2026-10-12/sp4/build_ref_lua.sh` into `/Volumes/external/mcsm-data/tools/lua52f/` with float numbers, `LUA_NUMBER_FLOAT` (no IEEE754 trick), 32-bit `lua_Integer`, the exe's `%` and `tonumber` arithmetic, `-ffp-contract=off`, no compat, and hash seed 0.
- **Exception safety:** a Dart exception thrown inside a native unwinds `protectedCall`/`pcall`/`resume` with the thread state restored (a resumed coroutine is marked dead) and rethrows.
- **Tests:** 76 in all.
  - The 24 corpus programs' output equals the oracle's, byte-exact (`tool/goldens.sh` regenerates).
  - `-t gamedata`: the codec round trip.
  - `-t oracle`: shipped-code traces (Ep101 boot 141 lines; all 313 S1 winner main chunks 906 lines) identical to the oracle, at 40–61 ms in-process.

**Why:** the SP4 decision runs all game Lua on our own runtime. 4a delivers the runtime half; 4b's compiler, 4c's flow executor and 4d's engine API build on it.

**How to apply:**
- **Rulings** (ledger in the plan's workspace; repeated here):
  - `pcall` and metamethods are not yieldable;
  - pointer keys hash by object id;
  - no GC introspection;
  - the stock `math.random` is a stand-in;
  - os local time is UTC; os/io don't touch the machine;
  - float→int out of int32 is 0x80000000, as the exe's `_ftol2` (both profiles; the oracle is built the same way);
  - gameApp decimal ties round half-up from 17 digits, and NaN results are x86's negative NaN (both INFERRED from the old MSVC CRT);
  - `TFORCALL` calls Lua iterators as reentry frames.
- **Text chunks:** SP4b supplies them. Build `LuaVm(compiler: const NativeLuaCompiler())` from `mcsm_lua_native` ([[status-sp4b]]).
- **For 4d:**
  - the engine API is natives on `LuaThread` (C-API style: `arg`, `push`, `check*`, `luaError`, `call`, `pcall`, `getGlobal`, `getField`);
  - script threads are `vm.newThread(fn)` plus `resume(args)`;
  - `MemoryLuaHost` is the test host; a real host implements `readResource`/`log`/`clock`/`time`.

Related: [[decision-sp4]], [[status-sp3g]].
