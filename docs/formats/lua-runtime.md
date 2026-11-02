# The Lua runtime inside GameApp.exe (S1)

Tags as in [ttarch2.md](ttarch2.md). `[EXE 0x…]` is an address in S1's GameApp.exe (32-bit), read from the disassembly at `/Volumes/external/mcsm-data/research/2026-10-10/anim-translation/full_text.asm` with `research/2026-10-12/sp4/funcat.py`.

This page is the reference for `packages/mcsm_lua`'s `gameApp` profile. The bytecode format is in [lua-and-resdesc.md](lua-and-resdesc.md), and the engine API that scripts call is in [lua-api.md](lua-api.md).

## Build

- **PUC-Rio Lua 5.2.3** (`$LuaVersion: Lua 5.2.3`):
  - `lua_Number` is a 4-byte float;
  - `LUA_NUMBER_FMT` is `"%.14g"` (the only number format string in the exe);
  - chunks have a 4-byte `size_t`.

  [EXE strings; LOCAL: every shipped chunk's header]
- **No `LUA_COMPAT_ALL`.** The `luaL_Reg` tables in `.rdata` list exactly: [EXE, `research/2026-10-12/sp4/lua_libs.py`]

  | Library | Functions |
  |---|---|
  | base | `assert collectgarbage dofile error getmetatable ipairs loadfile load next pairs pcall print rawequal rawlen rawget rawset select setmetatable tonumber tostring type xpcall` |
  | string | `byte char dump find format gmatch gsub len lower match rep reverse sub upper` |
  | math | `abs acos asin atan2 atan ceil cosh cos deg exp floor fmod frexp ldexp log max min modf pow rad random randomseed sinh sin sqrt tanh tan` (no `log10`) |
  | coroutine | `create resume running status wrap yield` |
  | bit32 | stock 12 |
  | io, os, debug | stock |

  Base therefore has no `loadstring` or `unpack` of its own; the environment patches add them.
- **No conversion tricks: the build behaves as if `LUA_NUMBER_FLOAT` were defined instead of `LUA_NUMBER_DOUBLE`.** Stock `luaconf.h` with `LUA_NUMBER_DOUBLE` would enable `LUA_MSASMTRICK` + `LUA_NANTRICK` on x86 MSVC, or `LUA_IEEE754TRICK` elsewhere. Neither is in the exe:
  - **float→int truncates:** `lua_tointegerx` [EXE 0xa0c110] does `fld`, then the CRT's `_ftol2_sse` [EXE 0xb50580]. With SSE2 present that is `cvttsd2si`, which gives 0x80000000 out of range and for NaN. (The x87 fallback at 0xb505b6 isn't taken on any SSE2 machine; don't model it.);
  - **float→unsigned** is the generic `SUPUNSIGNED` formula: `lua_tounsignedx` [EXE 0xa0c1b0] computes d − floor(d · 2⁻³²) · 2³², then truncating `fistp` (control word 0xc00) to 64 bits and keeps the low 32;
  - **`luai_hashnum` is the generic frexp version** [EXE 0xa16f34 `hashnum`, 0xa1782b `luaH_getint`]: m = (float)frexp(n, &e); n = (float)(m · 2147482624.0) [double constant 0xc657d0 = (float)(INT_MAX − DBL_MAX_EXP)]; i = `_ftol2`(n) + e; if i < 0 then (i == −i ? 0 : −i); node = i % ((2^lsizenode − 1) | 1).
- **TValue** is 8 bytes: the value, then the type tag at +4 [EXE 0xa0c126, `lea eax, [eax + 8*ecx]`, tag compare at `[eax + 4]`]. There is no NaN-packing trick.
- **The FPU runs at 53-bit precision.** The D3D9 device is created with behaviour flags 0x56 or 0x26 [EXE 0x47dd3b, 0x47ddfa], both of which include `D3DCREATE_FPU_PRESERVE` (0x2), so Direct3D leaves the CRT's x87 control word alone. The VM's x87 code rounds intermediates to double and stores to float only at the end:
  - **`%`** (OP_MOD 0xa164f0, `luaO_arith` 0xa11f89): a/b in double (`fdiv`, `fstp qword`), `floor`, stored as float, then the product and difference in double, stored as float. So `1 % 0.1` = 0.099999986588955, where a C build with float a/b gives −1.49e−8;
  - **`tonumber(s, base)`** accumulates with `fild`/`fmul`/`fiadd`/`fstp dword` [EXE 0xa26f01]: one rounding per digit;
  - single operations (+ − × ÷) round the same as float arithmetic.
- **The old static MSVC CRT** (strings `1#INF`, `1#IND`, `1#QNAN`; no UCRT imports):
  - exponents have at least 3 digits: `_cftoe` [EXE 0xb63042] copies the template `"e+000"` [0xcc0408] and drops a digit only when `_outputformat & 1` [0xe23c88], a `.bss` global nothing sets. So `tostring(1e-5)` = `9.9999997473788e-006` and `1e15` = `9.999999869911e+014`;
  - `%.14g` prints infinity as `1.#INF` / `-1.#INF`, the x86 default NaN (negative) as `-1.#IND`, and a positive quiet NaN as `1.#QNAN`. With an explicit precision these strings act as digits [INF]: `%f` of inf is `1.#INF00`, `%e` is `1.#INF00e+000`, and `%.2f` is `1.#J` (half-up "rounding" of `#I`);
  - `string.format`'s `%d`/`%x` use 32-bit `long`;
  - `%p` prints 8 uppercase hex digits without `0x` [INF from the CRT];
  - decimal conversion (`%.14g`, `%f`, `%e`) works from 17 significant digits and rounds the requested digit half-up [INF: pre-VS2015 CRT behaviour, not traced]. A float32 whose exact expansion ties at the 15th digit, e.g. 12345·2⁻¹⁵ = 0.376739501953125, prints as `0.37673950195313` in the exe and `0.37673950195312` with macOS libc (half-even);
  - invalid operations (0/0, ∞−∞) produce the x86 default NaN, which has its sign bit set and prints `-1.#IND`;
  - the CRT's `strtod` has no hex support, so hex numerals go through Lua's own `lua_strx2number`.

## VM patch: mixed-type equality [EXE 0xa15590]
`luaV_equalobj_` (0xa15590) is called by OP_EQ (0xa16732) and by `lua_compare`'s EQ arm (0xa0c04e; its LT and LE arms call 0xa15370 and 0xa152d0) with **no** type pre-check.
- When the type tags differ (and L ≠ NULL), it takes operand 1's `__eq` (`luaT_gettmbyobj`, so a string uses the string metatable), else operand 2's. With neither, the operands are unequal. Otherwise the metamethod runs and the result is its truthiness. Same-tag comparisons are stock.
- So a Symbol userdata compares equal to a string naming it, in either operand order. Scripts rely on this: ToolDialog.lua compares a node's `Type` (a Symbol) with string literals [LOCAL; REPORT-api-dialog B].
- `rawequal` stays raw.
- A table `__eq` gets called for mixed types too: `table.find(t, tbl)` passes numbers to it, so it must be type-safe.
- `mcsm_lua` does this in the gameApp profile (`equalObj`); the stock profile and the oracle stay stock. [EXE; REPORT-engine headline 2]

## Environment patches at boot [EXE 0x51c13c–0x51c45e]

In order:
1. `string.gfind = string.gmatch`.
2. `math.mod = math.fmod`.
3. Global `unpack = table.unpack`.
4. Global `loadstring = load`.
5. **`package.searchers` is emptied** (each entry set to nil from 1 until the first nil) and then holds only the engine searcher at index 1 [EXE 0x51c26f–0x51c315]. `package.preload` is no longer consulted.
6. `debug.traceback` is replaced by 0x511900, which pushes `""` (`lua_pushlstring` of an empty constant) and returns 1.

Other engine replacements include `dofile` (0x514720), `loadfile` (0x514780), `print`, `error`, `math.random` and `math.randomseed` (below).

**Engine searcher** [EXE 0x5146e0 → loader 0x5139f0]:
- `name = luaL_checklstring(1)`. The name is looked up as given; every shipped `require` passes a full file name such as `"Game.lua"`, and the resource system is case-insensitive.
- On success the loaded chunk function is the searcher's one result. `require` stores the module under that full name in `package.loaded`.
- On failure the loader pushes `"Couldn't read file: %s"` [EXE 0xc3d0cc] with status 7 (`LUA_ERRFILE`), and **the searcher raises it** (`lua_error`). A missing module is therefore an error with that text, not Lua's stock `"module '%s' not found:"` list.
- The chunk name it loads with starts with `@` [EXE 0xc3d0c8]. Binary chunks carry their own source name in the debug info.

## Engine overrides of stock functions

- **`error` [EXE 0x511770]:**
  - for each argument i = 1..top whose type is string (`lua_type == 4`) and converts with `lua_tolstring`, it sets the console's channel to `"ScriptError"` (global 0xdeb7d4: +0x107c = 0, +0x1080 = 0xc3878c `"ScriptError"`);
  - it **returns 0 values and never raises.** Execution continues after the call;
  - the message text itself isn't printed by this function.
- **`print` [EXE 0x5117e0]:** `xor eax, eax; ret`, a no-op that returns 0 values.
- **`table.getn(t)` [EXE 0x78d7a0]:** `luaL_checktype(1, table)`, then `lua_pushinteger(lua_rawlen(1))`: the raw border, with no `__len`.
- **`table.find(t, v)` [EXE 0x78d690]:**
  - `luaL_checktype(1, table)`;
  - walks `lua_next` from nil, and for each pair tests `lua_compare(L, 2, -1, LUA_OPEQ)` (v == value, so `__eq` applies);
  - on a match it returns the key, otherwise nil.
- **`table.contains(t, v)` [EXE 0x78d710]:** the same walk, returning `true` on a match, otherwise `false`.

These three are registered into `table` by static initialisers [EXE 0xc1b565 `find`, 0xc1b585 `contains`, 0xc1b5a5 `getn`; strings 0xc556dc, 0xc556e4, 0xc556f0].

## Random numbers [EXE]

**Engine generator** (global object 0xdd58e8), Marsaglia's xorshift128 on four uint32s x, y, z, w:
- **Default state** [0x6409d0]: x = 123456789, y = 362436069, z = 521288629, w = 88675123.
- **Step** [0x640aa0]: t = x ^ (x << 11); x = y; y = z; z = w; w = w ^ (w >> 19) ^ t ^ (t >> 8); return w.
- **Seed(a, b, c, d)** [0x640a10]: x = a; y = b ≠ 0 ? b : a·a; z = c ≠ 0 ? c : y·a; w = d ≠ 0 ? d : z·a (all mod 2³²).

**`math.randomseed(n)`** [0x5117f0]: `n = luaL_checkunsigned(1)`. If n == 0 the generator is reset to the default state; otherwise Seed(n, 0, 0, 0).

**`RandomSeed(n)`** (the engine binding, 0x74e880; Project.lua calls `RandomSeed(0)` at every boot): the number is truncated to 64 bits (x87 `fistp qword` with the rounding control set to chop; out of range gives 0x8000000000000000) and only its **low 32 bits** are kept; if they are 0 the seed is `time(NULL)` (0xb53949, the CRT's `_time32`: seconds since 1970, −1 past 2038). Then Seed(n, 0, 0, 0) on 0xdd58e8 and `srand(n)` (0xb4fbec, the CRT's own `rand()` state, which nothing in the game's Lua reads). So `RandomSeed(2^32)` seeds from the clock like `RandomSeed(0)`, `RandomSeed(2.9)` is `RandomSeed(2)` and `RandomSeed(-1)` is Seed(0xFFFFFFFF). [EXE; ORACLE 2026-10-31, Wine oracle, `data/evidence/seed1/oracle/s1.txt`: six `math.random(1, 65536) − 1` after each seed match the port's xorshift draws for seeds 1793318400, 1, 65536, −1 and 2.9; after `RandomSeed(0)` they equal Seed(1793417331), the oracle's `time()` that second, and `RandomSeed(4294967296 + 5)` (float32 2^32) gave the next second's Seed(1793417332), the same as a `RandomSeed(0)` right before it.]

**S2 is different** [EXE; ORACLE s2b 2026-11-02, engine-api.md "S2 exe"]: Minecraft2.exe keeps stock Lua 5.2's `math.random`/`math.randomseed` (0x14097a2a0/0x14097a3f0: `rand() % RAND_MAX` scaled, with the MSVC CRT's per-thread LCG ×0x343fd + 0x269ec3, and `srand`), so S2's `math.random` draws from the CRT state that its `RandomSeed` (0x1404c11a0) seeds with `srand(n)` next to the engine generator (0x1410bcc28, which `RandomFloat`/`RandomInt` use). The S2 port's math.random therefore needs the CRT LCG, not the xorshift; S2's `_project.lua` calls `RandomSeed(0)` at boot as S1's Project.lua does.

**The all-zero state.** Seed(a) with a ≠ 0 always leaves x = a ≠ 0, and `time()` is never 0, so the exe can't reach the state x = y = z = w = 0, in which Step returns 0 forever (Seed(65536) gives (65536, 0, 0, 0), which still runs: its draws are 256, 1, 256, 1, 257, 2305 mod 65536 [ORACLE]). The port reached it: a run's `time()` is its seed plus the game clock's whole seconds (so a recording replays the same randoms), and the corpus's new games were recorded with seed 0, so Project.lua's `RandomSeed(0)` at clock 0 seeded all zeros: every `math.random()` 0, every random idle at its start with speed 0.85 (the low end of "Idle Scale Range"). Since 2026-10-31 (fix-seed1) `episode_probe` takes `--seed` (default 1793318400, 2026-10-30 00:00 UTC, refusing 0) and the corpus records with it; the port's RandomSeed keeps the low 32 bits before its zero test as the exe does. The player's real-time runs always had a real `time()` seed (the start's epoch seconds), but its captures without a route still seeded `--seed`, default 0, with a `time()` that never moved, and so did route_bench's and dof_probe's `seed` boots, the headless tools (lua_probe, eval, census, debug_menu, unbound_census, saveload_probe, bench, episode_check's own sessions), the launcher's throw-away session and the tests. Since fix-seed2 (2026-10-31) no new run can seed 0 [LOCAL]: `GameSession.time()` is the constructor's `time`, else `timeSeed` plus the game clock's whole seconds, else the wall clock; a live player run seeds from the start's epoch seconds, as the exe; every deterministic run without a route (the captures, the treehouse D1 among them, the tools, the tests) takes `fixedTimeSeed` (mcsm_game `recording.dart`, 1793318400, the corpus's seed too) plus the clock; `--seed=0` is refused (player, episode_probe) and GameSession asserts against a `timeSeed` of 0. A replayed route keeps its header's seed, so a route recorded with seed 0 still replays its stuck generator exactly.

**`math.random(...)`** [0x511f60], by argument count:
- **0:** r = Step(), result = float(r / 2³²). The code is x87 `fild` (signed), `+ 4294967296.0f` when negative, `× 2.3283064e-10f` [0xc323b8, 0xc3ca38], `fstp` to float, so r near 2³² can round to 1.0.
- **1:** n = `luaL_checkinteger(1)`. If n < 1 → `luaL_argerror(1, "interval is empty")`. Result = r % n + 1, unsigned 32-bit division.
- **2:** m = checkinteger(1), n = checkinteger(2). If m > n → `luaL_argerror(2, "interval is empty")`. Result = m + r % (n − m + 1), unsigned 32-bit division.
- **3 or more:** `luaL_error("wrong number of arguments")` [0xc3cf14].

Results are pushed with `lua_pushinteger`.

From the default state the first steps return 3701687786, 458299110, 2500872618, 3633119408, 516391518.

**The engine's second generator** (global object 0xda3f94, same Step 0x640aa0) [EXE; ORACLE 2026-10-29]: never seeded (no call of Seed 0x640a10 or reset 0x6409d0 names it), so it runs from the default state from process start and every engine-side draw advances it — about 70 call sites: the WalkAnimator's idle start (0x6dd53c/0x6dd58f: a random time scale in "Idle Scale Range" and a random start time, 0x6dd513), the particle emitters' spawns (0x7f003b–0x7f2ce9, the spawn 0x7f1bd0), the animation code at 0x95c25d–0x972e70, 0x48cac6–0x48d060, and the per-object seeds at 0x7a943b (two draws mixed with the performance counter). Lua's `math.random`/`RandomSeed` use only 0xdd58e8. In the Wine oracle two fresh launches gave the same idle phase on `cam_cutsceneChore`'s `adv_newWorld_dialogCams_drift` (2.416 s at NTD 0.145 and 2.885 at 0.592: the same start, scale ≈ 1.03), so the values depend on everything drawn since launch. The port draws the idle start from the Lua generator (`GameSession._randomiseIdle`, `session.rng`) and the particles from a per-emitter generator, so idle phases and particle positions differ from the exe's by design; moving the idles to a generator of their own would change the Lua generator's stream (math.random results) and with it every recorded route's replay. Another case [ORACLE 2026-10-31, Wine]: Ep105 adv_skylandTownDestroyed's lightning (`fx_lightningStrikeSkylandTownDestroyed_idle`, four idle controllers whose keys flash the lightning lights and the skydome ambient) has, 31 frames after the "Skyland Town Destroyed" debug start, controller times 5.942, 10.538, 22.699 (and one stopped at 29.474) in two fresh launches alike, against the port's 0.12, 3.13, 8.00 (and one held at 4.28), so its flashes come at other moments; with the port's times set into the exe the frames match (status-ep105, mods row 59). Particles [ORACLE 2026-10-31, fx3p, Wine]: the stream advances only when something draws, not per frame (two fresh launches that reached Ep105's `amb_hideBehindTree_2` 47 frames apart drew the same sword streaks), and a few extra particle spawns 2 s earlier moved both the sword's streaks and the later idle phases (the sword glow idle, Jesse's emotion idles) (visual.md "Spawn randoms", mods row 63).

## The reference oracle

`research/2026-10-12/sp4/build_ref_lua.sh` builds stock 5.2.3, from `fetch_lua_src.sh`'s checked copy on the drive (`reference/lua-5.2.3/`), into `/Volumes/external/mcsm-data/tools/lua52f/`. It is configured like the exe:
- float numbers, `%.14g`, 32-bit chunk layout, no compat;
- `LUA_NUMBER_FLOAT` in place of `LUA_NUMBER_DOUBLE`;
- `lua_number2int` and `lua_number2integer` defined as the exe's `_ftol2` (out of range → 0x80000000), with a 32-bit `lua_Integer`;
- `luai_nummod` and `tonumber(s, base)` computed in double as the exe's x87 code does, and `-ffp-contract=off` (the exe never fuses).

 C leaves that last case undefined: arm64 saturates, and stock `luac` then dedups constants ≥ 2³¹ differently from run to run (seen on the Lua 5.2.2 test suite's `attrib.lua`). `LUA_NUMBER_FLOAT` matters too: with stock `LUA_NUMBER_DOUBLE` a macOS build uses `LUA_IEEE754TRICK`, which rounds float→int to nearest (`("abcdef"):sub(1.5)` starts at 2) and hashes number keys from double bits (a different `pairs` order). It also fixes the string-hash seed at 0, so `pairs` order over string keys is reproducible. `mcsm_lua` uses the same seed.

It differs from the exe as follows (`mcsm_lua`'s `stock` profile mirrors the oracle; `gameApp` mirrors the exe):

| | Oracle (macOS arm64 libc) | Exe |
|---|---|---|
| inf / NaN text | `inf`, `-inf`, `nan`, `-nan` | `1.#INF`, `-1.#INF`, `1.#QNAN`, `-1.#IND` |
| `%d` / `%x` width | 64-bit `long` | 32-bit `long` |
| `math.random` | libc `rand()` | engine xorshift128 (above) |
| `error`, `print`, searchers, `table.getn/find/contains`, `gfind`, `mod`, `unpack`, `loadstring` | stock | engine (above) |
| `math.modf` | broken: a float build writes a double through a `float*` | as compiled by Telltale (not traced) |
| string hash seed | 0 (patched) | random per launch (time and addresses) |

**Verified 2026-10-12:** the oracle loads all 1,574 shipped chunks (S1 1,021 + S2 553 copies) and re-dumps every one byte-identically (`redump.lua`). With the fixed seed, inserting `alpha beta gamma delta x y z` into an empty table gives the `pairs` order `y beta z x delta gamma alpha`, and inserting the number keys `3.5 -1 100 2^40 0.25 -7.75 1e10` gives `-7.75 3.5 10000000000 100 0.25 -1 1099511627776`.

**mcsm_lua against the oracle (2026-10-12, plan sp4a):**
- 23 corpus programs (language, errors, coroutines, every library) print byte-identical output.
- The codec re-dumps all 1,574 shipped chunks byte-identically.
- Shipped game bytecode under a recording stub API traces identically in both VMs: the Ep101 boot scripts (141 lines, 25 modules) and the main chunks of all 313 S1 winner scripts (906 lines). This is `packages/mcsm_lua/test/boot_trace_test.dart`.
- **Compiler** (`packages/mcsm_lua_native`, SP4b): stock 5.2.3 with the same configuration. Its output equals the oracle `luac`'s bytes for our corpus, the 27 files of the Lua 5.2.2 test suite and all 2,811 S1 dialog snippets.

## Readable views (dev tool)

unluac (MIT; github.com/HansWessels/unluac at `1b2bfed`, built with the local JDK into `/Volumes/external/mcsm-data/tools/unluac.jar`) reads the exe's float32 chunks as they are.

On the 227 Ep101-mount scripts (2026-10-12):
- all 227 decompile;
- 223 of the outputs compile again with stock `luac`;
- 4 don't (`AutoPlay`, `GameDialog`, `Menu_DLC`, `_engine`), because unluac puts a `break` outside its loop.

The views are for reading, and a starting point for edits ([goal-editor](../memory/goal-editor.md)). The runtime runs the shipped bytecode.
