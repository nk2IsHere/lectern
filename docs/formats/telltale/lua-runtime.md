# The Lua runtime inside GameApp.exe (S1)

This file covers how S1's GameApp.exe builds and patches Lua 5.2.3: number handling, the C runtime's text, the VM and environment patches, engine overrides of stock functions, the random number generators, and the stock reference build configured like the exe.
The bytecode format is in [lua.md](lua.md) and the scripts' engine API in [lua-api.md](lua-api.md).
Addresses were read from the exe's disassembly with `research/2026-10-12/sp4/funcat.py`.

## Build

- The exe links PUC-Rio Lua 5.2.3 (`$LuaVersion: Lua 5.2.3`). [EXE] [LOCAL every shipped chunk's header]
  - `lua_Number` is a 4-byte float.
  - `LUA_NUMBER_FMT` is `"%.14g"`, the only number format string in the exe.
  - Chunks have a 4-byte `size_t`.
- It is built without `LUA_COMPAT_ALL`; the `luaL_Reg` tables in `.rdata` list exactly these functions. [EXE] [LOCAL research/2026-10-12/sp4/lua_libs.py]

  | Library | Functions |
  |---|---|
  | base | `assert collectgarbage dofile error getmetatable ipairs loadfile load next pairs pcall print rawequal rawlen rawget rawset select setmetatable tonumber tostring type xpcall` |
  | string | `byte char dump find format gmatch gsub len lower match rep reverse sub upper` |
  | math | `abs acos asin atan2 atan ceil cosh cos deg exp floor fmod frexp ldexp log max min modf pow rad random randomseed sinh sin sqrt tanh tan` (no `log10`) |
  | coroutine | `create resume running status wrap yield` |
  | bit32 | stock 12 |
  | io, os, debug | stock |

  - Base therefore has no `loadstring` or `unpack` of its own; the environment patches add them.
- The C API's entry points (cdecl): `lua_gettop` 0xa0b860, `lua_settop` 0xa0b880, `lua_type` 0xa0bbd0, `lua_tolstring` 0xa0c310, `lua_pushlstring` 0xa0c740, `lua_getfield` 0xa0ca20, `lua_setfield` 0xa0ceb0, `lua_pcallk` 0xa0d3b0, `luaL_loadbufferx` 0xa0ebb0. [EXE 0xa0b860, 0xa0b880, 0xa0bbd0, 0xa0c310, 0xa0c740, 0xa0ca20, 0xa0ceb0, 0xa0d3b0, 0xa0ebb0]
- A Lua busy loop (`while true do end`) shows the main thread inside the VM around 0xa15ec6. [ORACLE harness hang backtrace]

### Number conversions [EXE]

The build behaves as if `LUA_NUMBER_FLOAT` were defined instead of `LUA_NUMBER_DOUBLE`.
Stock `luaconf.h` with `LUA_NUMBER_DOUBLE` would enable `LUA_MSASMTRICK` and `LUA_NANTRICK` on x86 MSVC, or `LUA_IEEE754TRICK` elsewhere; none of them is in the exe.

- Float to int truncates: `lua_tointegerx` does `fld`, then the CRT's `_ftol2_sse`. [EXE 0xa0c110, 0xb50580]
  - With SSE2 present that is `cvttsd2si`, which gives 0x80000000 out of range and for NaN.
  - The x87 fallback is never taken on an SSE2 machine. [EXE 0xb505b6]
- Float to unsigned is the generic `SUPUNSIGNED` formula: `lua_tounsignedx` computes d − floor(d · 2⁻³²) · 2³², then a truncating `fistp` (control word 0xc00) to 64 bits, and keeps the low 32. [EXE 0xa0c1b0]
- `luai_hashnum` is the generic frexp version. [EXE 0xa16f34, 0xa1782b]
  - `hashnum` and `luaH_getint` compute m = (float)frexp(n, &e); n = (float)(m · 2147482624.0); i = `_ftol2`(n) + e; if i < 0 then (i == −i ? 0 : −i); node = i % ((2^lsizenode − 1) | 1).
  - The constant is the double at [0xc657d0], (float)(INT_MAX − DBL_MAX_EXP).
- A TValue is 8 bytes: the value, then the type tag at +4, with no NaN packing. [EXE 0xa0c126]
  - The code indexes with `lea eax, [eax + 8*ecx]` and compares the tag at `[eax + 4]`.

### x87 precision [EXE]

- The FPU runs at 53-bit precision. [EXE 0x47dd3b, 0x47ddfa]
  - The D3D9 device is created with behaviour flags 0x56 or 0x26, both of which include `D3DCREATE_FPU_PRESERVE` (0x2), so Direct3D leaves the CRT's x87 control word alone.
- The VM's x87 code rounds intermediates to double and stores to float only at the end.
- `%` computes a/b in double (`fdiv`, `fstp qword`), takes `floor`, stores it as float, then computes the product and difference in double and stores them as float. [EXE 0xa164f0, 0xa11f89]
  - These are OP_MOD and `luaO_arith`.
  - So `1 % 0.1` = 0.099999986588955, where a C build with float a/b gives −1.49e−8.
- `tonumber(s, base)` accumulates with `fild`, `fmul`, `fiadd` and `fstp dword`: one rounding per digit. [EXE 0xa26f01]
- Single operations (+ − × ÷) round the same as float arithmetic.

### The C runtime's text [EXE]

The exe links the old static MSVC CRT (strings `1#INF`, `1#IND`, `1#QNAN`; no UCRT imports).

- Exponents have at least 3 digits. [EXE 0xb63042]
  - `_cftoe` copies the template `"e+000"` [0xcc0408] and drops a digit only when `_outputformat & 1` [0xe23c88], a `.bss` global nothing sets.
  - So `tostring(1e-5)` = `9.9999997473788e-006` and `tostring(1e15)` = `9.999999869911e+014`.
- `%.14g` prints infinity as `1.#INF` and `-1.#INF`, the x86 default NaN (negative) as `-1.#IND`, and a positive quiet NaN as `1.#QNAN`.
- With an explicit precision these strings act as digits: `%f` of inf is `1.#INF00`, `%e` is `1.#INF00e+000`, and `%.2f` is `1.#J` (half-up rounding of `#I`). [INF]
- `string.format`'s `%d` and `%x` use a 32-bit `long`.
- `%p` prints 8 uppercase hex digits without `0x`. [INF]
- Decimal conversion (`%.14g`, `%f`, `%e`) works from 17 significant digits and rounds the requested digit half-up. [INF]
  - A float32 whose exact expansion ties at the 15th digit, such as 12345·2⁻¹⁵ = 0.376739501953125, prints as `0.37673950195313` in the exe and `0.37673950195312` with macOS libc (half-even).
- Invalid operations (0/0, ∞−∞) produce the x86 default NaN, which has its sign bit set and prints `-1.#IND`.
- The CRT's `strtod` has no hex support, so hex numerals go through Lua's own `lua_strx2number`.

## VM patch: mixed-type equality [EXE 0xa15590]

- `luaV_equalobj_` is called by OP_EQ and by `lua_compare`'s EQ arm with no type pre-check. [EXE 0xa15590, 0xa16732, 0xa0c04e]
  - `lua_compare`'s LT and LE arms call 0xa15370 and 0xa152d0.
- When the type tags differ (and L ≠ NULL), it takes operand 1's `__eq` (through `luaT_gettmbyobj`, so a string uses the string metatable), else operand 2's.
- With neither metamethod, the operands are unequal; otherwise the metamethod runs and the result is its truthiness.
- Same-tag comparisons are stock.
- So a Symbol userdata compares equal to a string naming it, in either operand order.
  - ToolDialog.lua relies on this: it compares a node's `Type` (a Symbol) with string literals. [LOCAL ToolDialog.lua]
- `rawequal` stays raw.
- A table's `__eq` is called for mixed types too: `table.find(t, tbl)` passes numbers to it, so it must be type-safe.

## Environment patches at boot [EXE 0x51c13c–0x51c45e]

In order:

1. `string.gfind = string.gmatch`.
2. `math.mod = math.fmod`.
3. Global `unpack = table.unpack`.
4. Global `loadstring = load`.
5. `package.searchers` is emptied (each entry set to nil from 1 until the first nil) and then holds only the engine searcher at index 1. [EXE 0x51c26f–0x51c315]
   `package.preload` is therefore no longer consulted.
6. `debug.traceback` is replaced by 0x511900, which pushes `""` (`lua_pushlstring` of an empty constant) and returns 1.

Other engine replacements are `dofile` (0x514720), `loadfile` (0x514780), `print`, `error`, `math.random` and `math.randomseed` (below).

### Engine searcher [EXE 0x5146e0, 0x5139f0]

- The searcher calls `name = luaL_checklstring(1)` and looks the name up as given.
  - Every shipped `require` passes a full file name such as `"Game.lua"`, and the resource system is case-insensitive.
- On success the loaded chunk function is the searcher's one result, and `require` stores the module under that full name in `package.loaded`.
- On failure the loader pushes `"Couldn't read file: %s"` with status 7 (`LUA_ERRFILE`), and the searcher raises it with `lua_error`. [EXE 0xc3d0cc]
  - A missing module is therefore an error with that text, not Lua's stock `"module '%s' not found:"` list.
- The chunk name it loads with starts with `@`. [EXE 0xc3d0c8]
- Binary chunks carry their own source name in the debug info.

## Engine overrides of stock functions [EXE]

- `error` loops over arguments i = 1..top. [EXE 0x511770]
  - For each argument whose type is string (`lua_type == 4`) and that converts with `lua_tolstring`, it sets the console's channel to `"ScriptError"`: global 0xdeb7d4, +0x107c = 0, +0x1080 = 0xc3878c (`"ScriptError"`).
  - It returns 0 values and never raises; execution continues after the call.
  - It doesn't print the message text.
- `print` is `xor eax, eax; ret`, a no-op that returns 0 values. [EXE 0x5117e0]
- `table.getn(t)` does `luaL_checktype(1, table)`, then `lua_pushinteger(lua_rawlen(1))`: the raw border, with no `__len`. [EXE 0x78d7a0]
- `table.find(t, v)` does `luaL_checktype(1, table)`, then walks `lua_next` from nil and tests `lua_compare(L, 2, -1, LUA_OPEQ)` for each pair (v == value, so `__eq` applies). [EXE 0x78d690]
  - On a match it returns the key, otherwise nil.
- `table.contains(t, v)` does the same walk, returning `true` on a match, otherwise `false`. [EXE 0x78d710]
- Static initialisers register these three into `table`. [EXE 0xc1b565, 0xc1b585, 0xc1b5a5]
  - In that order they register `find`, `contains` and `getn`, with the name strings at 0xc556dc, 0xc556e4 and 0xc556f0.

## Random numbers [EXE]

### The engine generator [EXE 0xdd58e8]

The global object at 0xdd58e8 is Marsaglia's xorshift128 on four uint32s x, y, z, w.

- Default state: x = 123456789, y = 362436069, z = 521288629, w = 88675123. [EXE 0x6409d0]
- Step: t = x ^ (x << 11); x = y; y = z; z = w; w = w ^ (w >> 19) ^ t ^ (t >> 8); return w. [EXE 0x640aa0]
- Seed(a, b, c, d): x = a; y = b ≠ 0 ? b : a·a; z = c ≠ 0 ? c : y·a; w = d ≠ 0 ? d : z·a (all mod 2³²). [EXE 0x640a10]
- From the default state the first steps return 3701687786, 458299110, 2500872618, 3633119408, 516391518.
- `RandomFloat(lo, hi)` returns lo + (hi − lo) · u32 · 2⁻³² as a float, the u32 read unsigned. [EXE 0x74e900]
- `RandomInt(a, b)` truncates both (_ftol2), swaps them if a > b, and returns lo + u32 mod (hi − lo + 1), unsigned; a span of 0 (the full int32 range) divides by zero. [EXE 0x74fec0]

### Seeding

- `math.randomseed(n)` does `n = luaL_checkunsigned(1)`; if n == 0 the generator is reset to the default state, otherwise it is Seed(n, 0, 0, 0). [EXE 0x5117f0]
- `RandomSeed(n)` is the engine binding; Project.lua calls `RandomSeed(0)` at every boot. [EXE 0x74e880]
  - The number is truncated to 64 bits (x87 `fistp qword` with the rounding control set to chop; out of range gives 0x8000000000000000) and only its low 32 bits are kept.
  - If those bits are 0 the seed is `time(NULL)`, the CRT's `_time32`: seconds since 1970, −1 past 2038. [EXE 0xb53949]
  - Then it calls Seed(n, 0, 0, 0) on 0xdd58e8 and `srand(n)`, the CRT's own `rand()` state, which nothing in the game's Lua reads. [EXE 0xb4fbec]
- So `RandomSeed(2^32)` seeds from the clock like `RandomSeed(0)`, `RandomSeed(2.9)` is `RandomSeed(2)` and `RandomSeed(-1)` is Seed(0xFFFFFFFF).
- Six draws of `math.random(1, 65536) − 1` after each of the seeds 1793318400, 1, 65536, −1 and 2.9 match the xorshift128 above.
  [ORACLE harness RandomSeed]
- After `RandomSeed(0)` the draws equal Seed(t) with t the exe's `time()` that second, and `RandomSeed(4294967296 + 5)` (float32 2^32) seeds from the clock the same way.

### The all-zero state

- Seed(a) with a ≠ 0 always leaves x = a ≠ 0, and `time()` is never 0, so the exe never reaches the state x = y = z = w = 0.
- In that state Step returns 0 forever, so every `math.random()` would be 0. [INF]
- Seed(65536) gives (65536, 0, 0, 0), which still runs: its draws are 256, 1, 256, 1, 257, 2305 mod 65536.
  [ORACLE harness Seed(65536)]

### `math.random` [EXE 0x511f60]

By argument count:

- 0: r = Step(), result = float(r / 2³²).
  - The code is x87 `fild` (signed), `+ 4294967296.0f` when negative, `× 2.3283064e-10f` [0xc323b8, 0xc3ca38], and `fstp` to float, so r near 2³² can round to 1.0.
- 1: n = `luaL_checkinteger(1)`; if n < 1 it raises `luaL_argerror(1, "interval is empty")`; the result is r % n + 1, by unsigned 32-bit division.
- 2: m = checkinteger(1), n = checkinteger(2); if m > n it raises `luaL_argerror(2, "interval is empty")`; the result is m + r % (n − m + 1), by unsigned 32-bit division.
- 3 or more: `luaL_error("wrong number of arguments")`. [EXE 0xc3cf14]
- Results are pushed with `lua_pushinteger`.

### The engine's second generator [EXE 0xda3f94]

- The global object at 0xda3f94 uses the same Step (0x640aa0) and is never seeded: no call of Seed (0x640a10) or reset (0x6409d0) names it.
- So it runs from the default state from process start, and every engine-side draw advances it, from about 70 call sites.
  - The WalkAnimator's idle start draws a random time scale in "Idle Scale Range" and a random start time. [EXE 0x6dd513, 0x6dd53c, 0x6dd58f]
  - The particle emitters' spawns draw from it. [EXE 0x7f003b–0x7f2ce9, 0x7f1bd0]
  - So does the animation code. [EXE 0x95c25d–0x972e70, 0x48cac6–0x48d060]
  - So do the per-object seeds, two draws mixed with the performance counter. [EXE 0x7a943b]
- Lua's `math.random` and `RandomSeed` use only 0xdd58e8.
- Its values depend on everything drawn since launch, and two fresh launches that draw the same things give the same values.
- Two fresh launches gave the same idle phase on `cam_cutsceneChore`'s `adv_newWorld_dialogCams_drift`: 2.416 s at NTD 0.145 and 2.885 s at 0.592, the same start with scale ≈ 1.03.
  [ORACLE ep105 adv_newWorld]
- Ep105 adv_skylandTownDestroyed's lightning (`fx_lightningStrikeSkylandTownDestroyed_idle`) is four idle controllers whose keys flash the lightning lights and the skydome ambient.
  - 31 frames after the "Skyland Town Destroyed" debug start their times are 5.942, 10.538, 22.699 and one stopped at 29.474, in two fresh launches alike.
    [ORACLE ep105 adv_skylandTownDestroyed]
  - The flash moments follow from those controller times alone: with other times set into the exe, its frames match a run with those times.
    [ORACLE ep105 adv_skylandTownDestroyed lightning]
  - See [Q-ep105-lightning-idle-phase](../../quirks/Q-ep105-lightning-idle-phase.md).
- The stream advances only when something draws, not per frame.
  - Two fresh launches that reached Ep105's `amb_hideBehindTree_2` 47 frames apart drew the same sword streaks.
    [ORACLE ep105 JungleFortressNight amb_hideBehindTree_2]
  - A few extra particle spawns 2 s earlier moved both the sword's streaks and the later idle phases (the sword glow idle, Jesse's emotion idles).
    [ORACLE ep105 JungleFortressNight extra spawns]
  - See [particles](visual/particles.md) and [Q-vfx-particle-spawn-generator](../../quirks/Q-vfx-particle-spawn-generator.md).

### S2's random numbers [EXE2] [ORACLE2 harness]

- Minecraft2.exe's math table still holds stock Lua 5.2's `math.random` and `math.randomseed` on the CRT's `rand()` (×0x343fd + 0x269ec3) and `srand`, but script manager init replaces both with engine functions on the xorshift generator, as S1 does. [EXE2 0x14097a2a0, 0x14097a3f0]
- S2's `RandomSeed` seeds that CRT state with `srand(n)` next to the engine generator. [EXE2 0x1404c11a0]
- The engine generator, which `RandomFloat`, `RandomInt` and `math.random` use, is the object at 0x1410bcc28. [EXE2 0x1410bcc28]
- S2's `math.random` takes 64-bit integers; see [s2/lua.md](../s2/lua.md) "Random numbers".
- S2's `_project.lua` calls `RandomSeed(0)` at boot, as S1's Project.lua does. [LOCAL]
- See [s2/exe.md](../s2/exe.md).

## Decompiled views [LOCAL research/2026-12-03/unluac]

- The views are the text of unluac 1.2.2 (MIT, github.com/HansWessels/unluac at `1b2bfed`), which reads the exe's
  float32 chunks as they are. `decompileLua` of `packages/telltale` gives that text without Java.
- The installs hold 1,256 distinct chunks (S1 750, S2 506), and the port's text of each is byte-identical to unluac's.
- Of the 227 scripts of the Ep101 mount, all 227 decompile and 223 of the outputs compile again with stock `luac`.
- The other 4 (`AutoPlay`, `GameDialog`, `Menu_DLC`, `_engine`) do not, as unluac puts a `break` outside its loop.
- unluac's text keeps its own slips: a float of 2^31 prints as `2147483647`, `- -a` prints as `--a` and a key named
  `goto` prints as a field name.

## The reference oracle [LOCAL research/2026-10-12/sp4/build_ref_lua.sh]

The reference oracle is stock Lua 5.2.3 (from `research/2026-10-12/sp4/fetch_lua_src.sh`'s checked copy) built and configured like the exe.

- Float numbers, `%.14g`, the 32-bit chunk layout, and no compat.
- `LUA_NUMBER_FLOAT` in place of `LUA_NUMBER_DOUBLE`.
- `lua_number2int` and `lua_number2integer` defined as the exe's `_ftol2` (out of range → 0x80000000), with a 32-bit `lua_Integer`.
  - C leaves the out-of-range case undefined: arm64 saturates, and stock `luac` then dedups constants ≥ 2³¹ differently from run to run (seen on the Lua 5.2.2 test suite's `attrib.lua`).
- `luai_nummod` and `tonumber(s, base)` computed in double as the exe's x87 code does, and `-ffp-contract=off`, since the exe never fuses.
- `LUA_NUMBER_FLOAT` matters: with stock `LUA_NUMBER_DOUBLE` a macOS build uses `LUA_IEEE754TRICK`, which rounds float to int to nearest (`("abcdef"):sub(1.5)` starts at 2) and hashes number keys from double bits (a different `pairs` order).
- The string-hash seed is fixed at 0, so `pairs` order over string keys is reproducible.
  - With that seed, inserting `alpha beta gamma delta x y z` into an empty table gives the `pairs` order `y beta z x delta gamma alpha`.
  - Inserting the number keys `3.5 -1 100 2^40 0.25 -7.75 1e10` gives `-7.75 3.5 10000000000 100 0.25 -1 1099511627776`.
- The oracle loads all 1,574 shipped chunks (S1 1,021 + S2 553 copies) and re-dumps every one byte-identically. [LOCAL redump.lua]

It differs from the exe as follows.

| | Oracle (macOS arm64 libc) | Exe |
|---|---|---|
| inf / NaN text | `inf`, `-inf`, `nan`, `-nan` | `1.#INF`, `-1.#INF`, `1.#QNAN`, `-1.#IND` |
| `%d` / `%x` width | 64-bit `long` | 32-bit `long` |
| `math.random` | libc `rand()` | engine xorshift128 (above) |
| `error`, `print`, searchers, `table.getn/find/contains`, `gfind`, `mod`, `unpack`, `loadstring` | stock | engine (above) |
| `math.modf` | broken: a float build writes a double through a `float*` | as compiled by Telltale (not traced) |
| string hash seed | 0 (patched) | random per launch (time and addresses) |
