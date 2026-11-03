# S2c: the Lua exe profile for Minecraft2.exe

Status: implemented on its branch; the facts are in [s2/lua.md](../../formats/s2/lua.md).
Part of the S2 roadmap's S2c row ([roadmap](2026-11-02-s2-roadmap-proposal.md)), which named the risk that "Lua number and text behaviour may differ from S1's x87/CRT build".

## Goal

S2's game Lua runs on `mcsm_lua` with the number, text and maths behaviour of Minecraft2.exe, proven equal to the exe on a broad probe, while S1 keeps GameApp.exe's behaviour byte for byte.

## What the trace found

- The engine's patches are S1's (non-raising `error`, silent `print`, the engine searcher, `table.getn/find/contains`, the xorshift `math.random`), so S2 is an engine profile like S1's.
- The build differs in three ways that reach scripts:
  - a 64-bit `lua_Integer` (with `luaL_checkint` keeping the low 32 bits);
  - float arithmetic everywhere: `%` in float steps, `^` and the whole math library through the UCRT's float functions (`l_mathop` names `sinf`, `floorf`, ...), `tonumber(s, base)` rounding twice per digit, NaN operands passing through;
  - the static VS2015 UCRT: exact decimal digits with ties away from zero, two-digit exponents, `inf`/`nan(ind)` words, `%a`, 16-digit `%p`, a wider `gmtime` range.
- The UCRT's float functions are AMD's libm, partly in single precision, with a second fused-multiply-add path picked at start-up on CPUs with FMA3 and AVX.
- The missing-script message is the loader's own (`Couldn't open Data Stream for file:`).

## Design

- `LuaProfile` becomes an enum with fields: `crt` (`libc`, `msvcrt`, `ucrt`), `engine` (the exe's patches) and `x64` (the x64 build's integers and float maths); the new value is `minecraft2`.
  Every former `profile == gameApp` test names the property it meant, so `stock` and `gameApp` take exactly their old paths.
- `mcsm_lua`:
  - `number.dart` keeps the decimal printf with the CRT as a parameter; `number_x64.dart` holds the x64 build's conversions (`numberToInteger`, `numberToCInt`, `int64ToF32`), its arithmetic (`arithX64`, `luaModF32`, `luaPowF32`), `tonumber`'s digit step and the UCRT's `%a`.
  - `LuaThread.checkInteger` returns the profile's `lua_Integer`; the new `checkInt` is `luaL_checkint`, used where Lua 5.2.3 uses it.
  - `lib/math_x64.dart` is the x64 math library over `mcsm_math/ucrt.dart`; `openMath` hands the x64 profile to it.
  - The VM keeps its S1 arithmetic and branches once per arithmetic opcode on a local `x64` flag.
- `mcsm_math/ucrt.dart` reimplements the CRT's float functions from the exe, operation for operation, with their tables by their bits, and reproduces the FMA paths through an exact `fma` (Dekker's product, TwoSum and the round-to-odd sum of Boldo and Melquiond).
  These are traced reimplementations on a fidelity path, not general maths, so they live beside the libm port rather than in it.
- `GameSeason.s2` names `LuaProfile.minecraft2`.

## Verification

- `test/s2/probe.lua` (in `mcsm_lua_native`) prints 38 sections: number text, `string.format` with every specifier over 60 float and 20 integer values, `tonumber`, arithmetic, the math library's edge cases, integer conversions, `math.random`, `os.date`, the engine's patches, and 3,000-input sweeps of every math function (including large arguments, near-1 and negative powers, subnormal logarithms).
- The same text runs in Minecraft2.exe through the S2 harness's `lua` command and in `mcsm_lua`; all 38 sections are equal line for line (`tool/s2_probe.dart --oracle`).
- `test/s2_profile_test.dart` keeps a fingerprint of each section of the exe's output; `mcsm_math/test/ucrt_test.dart` checks `fma` against exact rational arithmetic and pins values where the exe differs from the correctly rounded result; `mcsm_lua/test/minecraft2_profile_test.dart` pins the profile's parts.
- S1: the existing tests, the regression corpus gate and the D1 reference stay unchanged.

## Rulings

- The FMA path is the one reproduced: every machine the game runs on today has FMA3 and AVX, and the oracle's CPU takes it.
- The string-hash seed stays fixed as in S1, so a function's name in an argument error can differ from a given launch of the exe (`'_G.select'` or `'select'`), whose seed is random; the probe drops that prefix.
- Local time stays UTC, as in S1; the exe follows the machine's time zone.
- `table.contains/find/getn` keep S1's insertion order into `table`; only a `pairs` over `table` could see S2's.
- Text chunks are still compiled by the stock compiler configured like GameApp.exe, so a constant `%` or `^` folded at compile time follows S1's rules; none of the 1,464 script and visibility texts of S2's dialogs uses either (an open item).
