# Lua in Minecraft2.exe (S2)

How S2's `Minecraft2.exe` builds and patches Lua 5.2.3: the x64 build's integers, its float arithmetic, the VS2015 UCRT's text and float maths, and the engine's patches.
S1's GameApp.exe is in [lua-runtime.md](../telltale/lua-runtime.md); the port's profile for S2 is `LuaProfile.minecraft2` ([runtime](../../areas/runtime.md)).
Unless a line says otherwise, every behaviour below was also checked against the running exe with a probe of about 95,000 cases, whose output our profile reproduces line for line. [ORACLE2 probe]

## Build [EXE2]

- The exe links PUC-Rio Lua 5.2.3 (`$LuaVersion: Lua 5.2.3`) and the static VS2015 UCRT; it imports no CRT DLL. [LOCAL]
- `lua_Number` is a 4-byte float, as in S1.
- `lua_Integer` is 64-bit (`ptrdiff_t`): `lua_tointegerx` truncates with `cvttss2si rax`, so NaN and values outside int64 give int64's minimum. [EXE2 0x14095c070]
- `luaL_checkint` casts that to `int`, keeping the low 32 bits: `string.rep("x", 2^32 + 2)` is `"xx"` and `string.char(2^32)` is `"\0"`, where S1 saturates to 0x80000000. [ORACLE2 probe int]
- `lua_Unsigned` is 32-bit, computed as d − floor(d · 2⁻³²) · 2³² in double and truncated to 64 bits, as in S1. [EXE2 0x14095c140]
- A TValue is 16 bytes: the value at +0 and the type tag at +8. [EXE2 0x14096a2a6]
- `luaL_argerror` finds a function's name in the globals table (`LUA_RIDX_GLOBALS`), as Lua 5.2.4 does, so the name it prints follows the globals' hash order, which the random string seed changes per launch (`'select'` or `'_G.select'`). [EXE2 0x140960c60]
- Every new state's string-hash seed is stock 5.2.3's `makeseed` (0x140961390, called by `lua_newstate`): `luaS_hash` over the state's address, a stack address, `&luaO_nilobject` (0x140d3bb80) and `&lua_newstate` (0x140960d70), started from `time()` (0x140b4ca40); `lua_newstate` stores it in the global state at 0x140960e23. [EXE2 0x140961390, 0x140960e23]
- So the hash layout of string keys, and with it `pairs`/`next` order over them, changes at every launch and with every new state (a new game made one at the menu and one at the episode's start, and none at the script changes from the recap to BeaconTown [ORACLE2 sched201 nav/oracle_s0, `lua_seed` and `lua_state` events]); the port hashes with seed 0 (`luaHashSeed`), and the oracle harness can pin the exe's seed to it (`luaseed`, [oracle](../../areas/oracle.md)).
- The library tables are those of S1 (no `math.log10`): base 0x140d3c950, string 0x140d3d650, math 0x140d3dc40, os 0x140d3d420. [EXE2 0x140d3c950, 0x140d3d650, 0x140d3dc40, 0x140d3d420]

## Arithmetic [EXE2]

- Every operation is single precision (`addss`, `mulss`, `divss`).
- `%` is `a - floorf(a / b) * b` with each step in float, in `luaO_arith` and in OP_MOD: `1 % 0.1` is 0, where S1's double intermediates give 0.099999986588955. [EXE2 0x140963840, 0x14096a2b4] [ORACLE2 probe arith]
- `^` is the CRT's `powf`. [EXE2 0x140963905]
- A NaN operand passes through quieted, the first operand's if both are NaN, so `-(0/0) + 1` prints `nan`; invalid operations (0/0, inf − inf) give the x86 default NaN, sign set. [ORACLE2 probe arith]
- Number keys hash as in S1: `frexp` in double, the mantissa as float times 2147482624, `cvttss2si` and the exponent added; `pairs` over number keys runs in S1's order. [EXE2 0x140967ed0] [ORACLE2 probe misc]
- `luaV_equalobj_` has S1's mixed-type patch: different tags take operand 1's `__eq`, else operand 2's. [EXE2 0x1409690e0]

## Strings to numbers [EXE2]

- `luaO_str2d` rejects strings with `n` or `N`, reads hex through Lua's own `lua_strx2number` (float accumulation) and decimal through the CRT's `strtod`, rounded to float. [EXE2 0x140963960, 0x140963ed0]
- `tonumber(s, base)` accumulates `n = (float)base * n + digit` as `mulss` then `addss`, two roundings per digit: `tonumber("167772157", 10)` is 167772144, where S1's x87 code gives 167772160. [EXE2 0x140973080] [ORACLE2 probe tonum]
- Its base goes through `luaL_checkint`.

## Number text (the UCRT) [EXE2]

- `lua_number2str` and `string.format` call the UCRT's `sprintf` (0x140122e50); start-up only sets the legacy wide-specifier option in its options word [0x14108f170], so exponents have two digits at least. [EXE2 0x140122e50, 0x140b31a20]
- Decimal conversion works from the exact value and rounds ties away from zero: `%.0f` of 2.5 is `3`, `%.2f` of 0.125 is `0.13`, `%.14g` of 12345·2⁻¹⁵ is `0.37673950195313`, `%.20f` of 0.1f is `0.10000000149011611938`. [ORACLE2 probe fmt]
- `tostring(1e-5)` is `9.9999997473788e-06` and `tostring(1e15)` is `9.999999869911e+14`. [ORACLE2 probe tostr]
- Infinity prints `inf` (`INF` for `%E`, `%G`, `%A`); the default NaN (sign set, quiet bit only) prints `-nan(ind)`, another negative NaN `-nan`, a positive one `nan`. [ORACLE2 probe tostr]
- Width, `+`, space and `0` apply to those words too: `%010.3f` of inf is `0000000inf`, `%+.3f` of a positive NaN `+nan`. [ORACLE2 probe fmt]
- The `#` flag at precision 0 puts a point after the first character and its digits, also in those words: `%#.0f` of inf is `i.nf`, of -inf `-.inf`; `%#.0a` of -inf is `-0x.inf`. [ORACLE2 probe fmt]
- `%#g` of zero keeps P digits after the point (`0.000000`), since the UCRT takes zero's decimal point as 0. [ORACLE2 probe fmt]
- `%a` and `%A` exist (the build defines `LUA_USE_AFORMAT`): the value as a double, `0x1.` and 13 hex digits by default, the exponent in decimal with its sign (`0x1.99999a0000000p-4` for 0.1f). [EXE2 0x140977b60] [ORACLE2 probe fmt]
- A shorter `%a` precision rounds up only when the first dropped hex digit is above 8, and a carry shows as a leading 2: `%.0a` of 1.5 is `0x1p+0`, `%.1a` of 0x1.fffffap-2 is `0x2.0p-2`. [ORACLE2 probe fmt]
- `%p` prints 16 uppercase hex digits, so `tostring({})` is 23 characters long. [ORACLE2 probe misc]

## string.format [EXE2 0x140977b60]

- `%d` and `%i` convert with `cvttss2si` to a 32-bit `long` (LLP64) and check that the difference to the number lies in (−1, 1), as in S1.
- `%o`, `%u`, `%x` and `%X` convert with a 64-bit `cvttss2si` and keep the low 32 bits, then make the same check.
- `%c` takes a 64-bit `luaL_checkinteger`; the floating conversions (`%e %E %f %g %G %a %A`) pass the float widened to double.
- `%s` of a string of 100 characters or more without a precision copies it whole.

## The math library [EXE2]

- `l_mathop` names the float functions, so each math function calls the UCRT's float function on the float argument: `floorf` 0x140b56a5c, `ceilf` 0x140b58b3c, `sqrtf` 0x140b59358, `sinf` 0x140b43c90, `cosf` 0x140b43790, `tanf` 0x140b4f9d0, `asinf` 0x140b524f8, `acosf` 0x140b4b76c, `atanf` 0x140b55c48, `atan2f` 0x140b50044, `sinhf` 0x140b58f88, `coshf` 0x140b58bcc, `tanhf` 0x140b59404, `expf` 0x140b54af0, `logf` 0x140b51e60, `log10f` 0x140b53970, `powf` 0x140b50f90, `fmodf` 0x140b4caac, `modff` 0x140b55b9c. [EXE2 0x140979ae0–0x14097a175]
- `abs` is `fabs` in double (a NaN loses its sign); `frexp` and `ldexp` are the double functions (0x140b4c318, 0x140b568e8). [EXE2 0x140979aa0, 0x14097a0d0, 0x14097a120]
- `frexp` of inf or NaN gives exponent −1; `modf` of a negative integral value or of −inf gives a fraction of −0. [ORACLE2 probe math]
- `deg` divides and `rad` multiplies by (float)(pi/180) in float. [EXE2 0x14097a050, 0x14097a090]
- `log(x, base)` is `log10f(x)` for base 10, else `logf(x) / logf(base)` in float. [EXE2 0x140979f60]
- A NaN argument comes back with its quiet bit set (sign kept); a domain error returns the NaN 0xffc00000. [EXE2 0x140b69f7c, 0x140b69e2c]

### The CRT's float functions [EXE2]

- `acosf` and `asinf` are single-precision rational approximations over r = x² or r = (1 − |x|)/2 with a hi/lo split of √r. [EXE2 0x140b4b76c, 0x140b524f8]
- `atanf` reduces against atan(1/2), pi/4 and atan(3/2) and evaluates a rational function in double. [EXE2 0x140b55c48]
- `atan2f` works in double with a table of atan(k/256), k = 16..256, at 0x140db5190 (not all correctly rounded). [EXE2 0x140b50044]
- `sinhf` and `coshf` work in double: below 36.12 from tables of sinh(i) and cosh(i) (0x140db8190, 0x140db82c0) and polynomials in the fraction, above it from a split exponential with 2^(j/32) tables (0x140db7f90, 0x140db8090); 89.416 overflows. [EXE2 0x140b58f88, 0x140b58bcc, 0x140b59230]
- `tanhf` works in float: a rational function up to 1, then 1 − 2/(e²ˣ + 1) with float 2^(j/32) tables (0x140db8400, 0x140db8480), and 1 above 10. [EXE2 0x140b59404]
- `sinf`, `cosf`, `tanf`, `expf`, `logf`, `log10f` and `powf` each have a second code path with fused multiply-adds, taken when the flag [0x14116a658] is set. [EXE2 0x14116a658]
  - Start-up sets it when CPUID shows FMA, OSXSAVE and AVX and XCR0 enables the XMM and YMM state, which every current x64 machine does. [EXE2 0x140b69960]
  - The port reproduces those FMA paths; the probe's sweeps (3,000 inputs per function, besides edge cases) match them bit for bit. [ORACLE2 probe sweeps]
- On that path `sinf`, `cosf` and `tanf` reduce |x| by a two-part pi/2 below 16779436 (`sinf`) or about 3.37e9 (`cosf`, `tanf`) and through 192 bits of 2/pi read at a byte offset of the table at 0x140dbbf40 above it; `cosf` uses a separate reduction helper that also carries the next 52 bits. [EXE2 0x140b44030, 0x140b43a70, 0x140b4fd40, 0x140b69490]
- `expf` and `powf`'s exponential use 64/ln2, a 2^(j/64) table at 0x140dbc300 and rounding to nearest (`cvtpd2dq`). [EXE2 0x140b54c60, 0x140b51747]
- `logf` and `log10f` work in float with fused float operations, a 1/F table at 0x140dbd140 and lead/tail tables (0x140dbcd20, 0x140dbcf30; 0x140dbd5e0, 0x140dbd7f0), and a series for |x − 1| < 1/16. [EXE2 0x140b52060, 0x140b53c00]
- `powf` takes ln|x| in double (a 1/F table at 0x140dbc500 and ln(2F) at 0x140db5bc0, or a series near 1 whose exponential continues in the plain code), checks y·ln|x| against 88.7228 and −103.279, and handles negative x by y's parity. [EXE2 0x140b516f6, 0x140b5108e]

## The engine's patches [EXE2 0x140158e10]

- Script manager init patches the fresh state as S1's does: `string.gfind = string.gmatch`, `math.mod = math.fmod`, global `unpack`, global `loadstring = load`, `package.searchers` emptied with the engine searcher at index 1, `debug.traceback` pushing `""` (0x140162290), and replacements of `dofile` (0x140161ac0), `loadfile` (0x140162050), `print` (0x14015b8b0, a no-op), `error` (0x14015b850), `math.random` (0x14015b8c0) and `math.randomseed` (0x14015ba10). [EXE2 0x140162100]
- `error` runs `lua_tolstring` on each string argument and returns 0 values; it never raises and sets no console channel. [EXE2 0x14015b850]
- `table.contains`, `table.find` and `table.getn` are registered by static-init stubs through the binding registration function. [EXE2 0x140019500, 0x14015b5e0]
- A missing script raises `Couldn't open Data Stream for file: <name>` (status 7) from the engine loader, where S1 says `Couldn't read file:`. [EXE2 0x14015a4d0] [ORACLE2 probe misc]

## Engine bindings [EXE2 0x14015b5e0] [LOCAL]

- Each engine binding has a static initialiser that tail-calls the registration function: `mov rdx, [rip+o]; lea r9, [rip+name]; lea r8, [rip+fn]; lea rcx, [rip+rec]; jmp 0x14015b5e0` (`48 8B 15 … 4C 8D 0D … 4C 8D 05 … 48 8D 0D … E9 …`).
- The slicer's scan reads the names by that pattern (`packages/telltale/lib/src/game/exe_registrations.dart`) into the slice's `engine_api.json`: 1,425 names, the same as the survey's table (`research/2026-11-02/s2survey`), where GameApp.exe's 32-bit pattern gives S1's 1,263.

## Random numbers [EXE2]

- The engine's `math.random` draws a u32 from the generator at [0x1410bcc28] (xorshift128, Step 0x14032bf10). [EXE2 0x14015b8c0]
  - With no argument it returns (float)u32 × 2⁻³² in float.
  - With one, n = `luaL_checkinteger` (64-bit) must be at least 1, and the result is u32 % n + 1 by signed 64-bit division.
  - With two, m ≤ n, and the result is m + u32 % (n − m + 1); `math.random(1, 3e9)` works, where S1's 32-bit integers refuse it.
- `math.randomseed(n)` takes `luaL_checkunsigned`; 0 resets the default state, else Seed(n, 0, 0, 0). [EXE2 0x14015ba10]
- Draws after `math.randomseed` of 1, 0, 65536, −1, 2.9, 2³², 12345 and 2³² + 7 match that generator. [ORACLE2 probe rand]
- The stock functions in the math table (0x14097a2a0 on the CRT's `rand()`, 0x14097a3f0 on `srand`) are replaced before any script runs.

## os [EXE2]

- `os.date` checks conversions against the ANSI list `aAbBcdHIjmMpSUwWxXyYz%`, as S1's. [EXE2 0x140d3d5d0]
- Its `time_t` is 64-bit, and the UCRT's `gmtime` refuses times before −43200 or after 32535291599 (3001-01-01 07:59:59 plus 13 hours), where `os.date` returns nil. [ORACLE2 probe misc]
- `%c` in the C locale is `Fri Jan  1 01:02:04 1971`. [ORACLE2 probe misc]
- Local time follows the machine's time zone (`!%z` printed `+0100` on the oracle). [ORACLE2 probe misc]
- String order (`l_strcmp` through `strcoll` in the C locale) is byte order. [ORACLE2 probe misc]
