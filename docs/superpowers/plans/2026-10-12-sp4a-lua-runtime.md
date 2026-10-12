# SP4a — Lua runtime (`mcsm_lua`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pure-Dart Lua 5.2.3 runtime that runs GameApp.exe's shipped bytecode exactly as the exe's embedded Lua does:
- float32 numbers printed with `%.14g`;
- the exe's library set, patches and overrides;
- threads that suspend at any Lua call depth;
- a chunk codec that re-dumps every shipped chunk byte-identically.

The compiler (4b) and decompiler (4e) come later and build on these types.

**Architecture:** a port of PUC-Rio Lua 5.2.3 (`lobject`, `ltable`, `lundump`/`ldump`, `ldo`/`lvm`/`ltm`, `ldebug`, `lfunc`, and the libraries) into Dart:
- Lua→Lua calls push `CallInfo` frames in one dispatch loop, with no Dart recursion.
- Natives get a C-API-like `LuaThread`.
- `LuaProfile.stock` mirrors the reference oracle exactly and is what the differential tests run.
- `LuaProfile.gameApp` adds the exe's differences, pinned by unit tests against the disassembly.

**Tech Stack:** Dart 3.13 (pure Dart, no Flutter, no FFI); `package:test`. The reference oracle is PUC-Rio 5.2.3 built like the exe, research-only, on the drive.

**Spec:** `docs/superpowers/specs/2026-10-12-sp4-logic-flow-design.md`, section "`mcsm_lua`" and Testing. Evidence:
- `research/2026-10-12/sp4/REPORT-lua.md`;
- the exe facts gathered for this plan, which Task 1 writes into `docs/formats/lua-runtime.md`.

## Global Constraints

- **Package:** `packages/mcsm_lua`, added to the root workspace.
  - Runtime dependencies: none.
  - Dev dependencies: `test`, `lints`, and `telltale` (only to cross-check the chunk parser).
- **Licence.** The package is pure Dart and ported from Lua 5.2.3, which is MIT. `packages/mcsm_lua/LICENSE-lua` carries Lua's copyright notice. Each ported file starts with `// Ported from Lua 5.2.3 <file>.c (MIT; see LICENSE-lua).`
- **Reference oracle:** `/Volumes/external/mcsm-data/tools/lua52f/{lua52f,luac52f}`, overridable with env `MCSM_LUA52F`. It is built from stock sources at `/Volumes/external/mcsm-data/reference/lua-5.2.3/`.
- **Test tags:**
  - `oracle`: tests that need the oracle;
  - `gamedata`: tests that need game chunks under `/Volumes/external/mcsm-data/research/`.
  Both skip with a reason when the path is absent. Plain `dart test` runs neither tag's dependencies, only committed fixtures.
- **Committed fixtures** are only our own Lua programs (`test/corpus/*.lua`) and the oracle's outputs for them (`test/corpus/golden/*.luac`, `*.out`). Nothing derived from game files is committed: no chunks, no traces, no names lists.
- **Numbers** are Dart `double`s that always hold float32 values. Every arithmetic result goes through `f32()`.
- **Strings** are Dart `String`s whose code units are bytes (0–255).
- **Exe-specific behaviour** cites `docs/formats/lua-runtime.md` (written in Task 1) with the exe address. Inferred behaviour is marked `// INFERRED` and listed in the status memory.
- **Commands:** `cd packages/mcsm_lua && dart test` (fixtures), `dart test -t oracle`, `dart test -t gamedata`, `dart analyze` (must be clean).
- **Commits:** stage explicit paths; messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Tables after deletions and rehash.** `#t` with holes, `next` order after shrinking and growing, and array↔hash migration must equal ltable.c's results, and so the oracle's outputs.
2. **float32 edges:**
   - integers above 2^24;
   - accumulation in numeric `for` (`for i = 0, 1, 0.1`);
   - string→number edges (`" 0x1p4 "`, `"1e"`, `".5"`, `"5."`, `"0x"`, `"1e39"` → inf);
   - `%` with negative operands;
   - number keys that collide after rounding (`t[16777217]` is `t[16777216]`).
3. **Threads:**
   - a native that yields and is resumed with values;
   - yield refused inside a native-called Lua function (error text as 5.2.3);
   - a coroutine resumed from inside another;
   - errors inside coroutines (status dead, message kept).
4. **Error messages:** variable info for globals, locals, upvalues, fields, methods and constants. Arithmetic, concat, compare, call, index and length errors name the right operand, with `chunk:line:` prefixes.
5. **`string.format`:**
   - `%d` range checks;
   - `%x` of negatives (error);
   - `%q` with control characters and `\0`;
   - `%5.2f`/`%g`/`%e` of float-widened values;
   - `%s` with precision and with embedded zeros.

---

### Task 1: Oracle, exe facts, format doc

**Files:**
- `research/2026-10-12/sp4/build_ref_lua.sh` (modify);
- `research/2026-10-12/sp4/fetch_lua_src.sh` (new);
- `docs/formats/lua-runtime.md` (new);
- `docs/formats/lua-api.md` (a link line).

**Steps:**
- [ ] **Step 1: Stock sources on the drive.**
  - `fetch_lua_src.sh` downloads `https://www.lua.org/ftp/lua-5.2.3.tar.gz` to `/Volumes/external/mcsm-data/reference/` and checks it against lua.org's published checksums (md5 `dc7f94ec6ff15c985d2d6ad0f1b35654`, sha1 `926b7907bc8d274e063d42804666b40a3f3c124c`). It then extracts to `/Volumes/external/mcsm-data/reference/lua-5.2.3/`.
  - **If there is no network:** copy the earlier research clone (`…/bc65cfaa…/scratchpad/repos/LUAforTelltaleGames/lua-5.2.3/`), and `diff -r` must show only RCS ids, one `llex` error call and the `loslib` mkstemp guard. Write a Ruling if so.
  - Expected: checksum OK, `src/lvm.c` present.
- [ ] **Step 2: Build the oracle like the exe.** In `build_ref_lua.sh`:
  - drop `-DLUA_COMPAT_ALL` (the exe has no compat functions: its base has no `loadstring`/`unpack`, and math has no `log10`);
  - add a `sub("lstate.c", …)` that replaces `g->seed = makeseed(L);` with `g->seed = 0;  /* fixed hash seed: mcsm differential tests */`;
  - make `$2` default to `/Volumes/external/mcsm-data/tools/lua52f`.

  Build it. Expected: the script's last line prints `Lua 5.2	0.10000000149012	367345664`.
- [ ] **Step 3: Re-dump check.**

  ```
  find /Volumes/external/mcsm-data/research/2026-10-10/narrative/lua-s1/_allcopies /Volumes/external/mcsm-data/research/2026-10-10/narrative/lua-s2/_allcopies -type f | /Volumes/external/mcsm-data/tools/lua52f/lua52f research/2026-10-12/sp4/redump.lua
  ```

  Expected: `loaded 1574, failed 0, byte-identical re-dump 1574`.
- [ ] **Step 4: Fixed seed check.** Run this twice with `lua52f -e`:

  ```lua
  local t={} for _,k in ipairs{"alpha","beta","gamma","delta","x","y","z"} do t[k]=1 end local s="" for k in pairs(t) do s=s..k.." " end print(s)
  ```

  Expected: the same line both times. Record it; Task 3's table test asserts it.
- [ ] **Step 5: Trace the engine searcher.** Use `funcat.py` at `0x5146e0` and `0x5139f0`: how `require`/`dofile` names become resource names (suffix, case) and where the searcher sits in `package.searchers`. Disassembly excerpts go to the session scratchpad only.
- [ ] **Step 6: Write `docs/formats/lua-runtime.md`.** These facts were traced for this plan; tag each `[EXE addr]`:
  - **Build:**
    - Lua 5.2.3, `lua_Number` = float, `LUA_NUMBER_FMT` `"%.14g"`, 32-bit chunks;
    - no `LUA_COMPAT_ALL`: the library tables at `.rdata` list base `assert collectgarbage dofile error getmetatable ipairs loadfile load next pairs pcall print rawequal rawlen rawget rawset select setmetatable tonumber tostring type xpcall`, stock string/table/coroutine/bit32/io/os/debug, and math `abs … tanh` with `pow frexp ldexp cosh sinh tanh` and without `log10`.
  - **`lua_number2int` truncates:** `lua_tointegerx` at `0xa0c110` does `fld` then calls the CRT's `_ftol2` (`0xb50580`). There is no `MS_ASM` `fistp` rounding, so float→int conversions and `luai_hashnum` match a stock build.
  - **TValue** is 8 bytes (value, tag at +4); no NaN trick.
  - **Environment patches** (`0x51c13c`–`0x51c45e`): `string.gfind = string.gmatch`, `math.mod = math.fmod`, `unpack = table.unpack`, `loadstring = load`, and the engine searcher (Step 5).
  - **`error` (`0x511770`):** for each argument that is a string, it sets the console channel to `"ScriptError"` (global `0xdeb7d4` +0x1080 = `"ScriptError"`, +0x107c = 0). It returns 0 values and never raises.
  - **`print` (`0x5117e0`):** `xor eax,eax; ret`, a no-op returning 0 values.
  - **`table.getn` (`0x78d7a0`):** `luaL_checktype(1, table)`, then `lua_pushinteger(lua_rawlen(t))`. That is the raw border, with no `__len`.
  - **`table.find(t, v)` (`0x78d690`):** checks for a table, then walks `lua_next` from nil and returns the first key whose value satisfies `lua_compare(v, value, LUA_OPEQ)` (so `__eq` applies), or nil.
  - **`table.contains(t, v)` (`0x78d710`):** the same walk, returning `true`/`false`. The names are registered at `0xc1b565`–`0xc1b5a5` (strings `find`, `contains`, `getn`).
  - **RNG** (global object `0xdd58e8`):
    - state x, y, z, w; the constructor `0x6409d0` sets Marsaglia's 123456789, 362436069, 521288629, 88675123;
    - step `0x640aa0`: t = x ^ (x << 11); x = y; y = z; z = w; w = w ^ (w >> 19) ^ t ^ (t >> 8); returns w;
    - seed `0x640a10`(a, b, c, d): x = a; y = b ? b : a·a; z = c ? c : y·a; w = d ? d : z·a (mod 2³²).
  - **`math.randomseed(n)` (`0x5117f0`):** n = `luaL_checkunsigned(1)`; n == 0 → reset to the default state; otherwise seed(n, 0, 0, 0).
  - **`math.random` (`0x511f60`):**
    - 0 arguments: r = step; push float(r / 2³²), computed as x87 `fild`, `+2³²` if negative, `× 2.3283064e-10`, `fstp` float;
    - 1 argument: n = checkinteger(1); n < 1 → argerror(1, `"interval is empty"`); push r % n + 1 (unsigned);
    - 2 arguments: m, n; m > n → argerror(2, `"interval is empty"`); push m + r % (n − m + 1) (unsigned div);
    - more → `luaL_error("wrong number of arguments")`.
  - **CRT (old static MSVC):**
    - `%.14g` of inf/NaN prints `1.#INF`, `-1.#INF`, `-1.#IND` (x86's default NaN is negative) and `1.#QNAN` (exe strings `1#INF`, `1#IND`, `1#QNAN`);
    - `%d` and `%x` use 32-bit `long`;
    - `%p` prints 8 uppercase hex digits [INF];
    - `strtod` has no hex, so hex numbers go through Lua's `lua_strx2number`.
  - **The oracle's differences from the exe,** so tests know which profile applies:
    - macOS libc prints `inf`/`-inf`/`nan`/`-nan`;
    - `%d` uses 64-bit `long`;
    - `rand()` drives `math.random`;
    - the hash seed is fixed at 0 in both builds;
    - `math.modf` is broken in a float build (it writes a double into a float), so corpus tests avoid it.
- [ ] **Step 7: Commit.**

  ```
  git add research/2026-10-12/sp4/build_ref_lua.sh research/2026-10-12/sp4/fetch_lua_src.sh docs/formats/lua-runtime.md docs/formats/lua-api.md
  git commit -m "sp4a: reference oracle like the exe (no compat, fixed hash seed) + the exe's Lua runtime facts"
  ```

### Task 2: Package and numbers

**Files:** `packages/mcsm_lua/{pubspec.yaml, analysis_options.yaml, dart_test.yaml, LICENSE-lua, lib/mcsm_lua.dart, lib/src/number.dart, lib/src/profile.dart}`, `test/number_test.dart`; root `pubspec.yaml` (workspace entry).

**Interfaces (Produces):**

```dart
enum LuaProfile { stock, gameApp }
double f32(double x);                       // round to float32 via a Float32List(1)
double luaMod(double a, double b);          // luai_nummod: a - floor(f32(a/b)) * b, then f32
double luaPow(double a, double b);          // pow in double, then f32
String numberToString(double n, LuaProfile p); // C "%.14g" of the widened float; inf/NaN per profile
double? stringToNumber(String s);           // luaO_str2d: null unless the whole string (spaces allowed) is a number
int numberToInt(double n, LuaProfile p);    // (int)n truncation; out of int32: gameApp -2^31 (cvttss2si), stock saturates (arm64)
int numberToUnsigned(double n);             // lua_number2unsigned: n - floor(n/2^32)*2^32
```

**Rules:**
- **`%.14g`:**
  - Take the exponent X from the rounded `toStringAsExponential(13)`.
  - If −4 ≤ X < 14, use `toStringAsFixed(13 − X)`; otherwise use the exponential form with at least two exponent digits (`e+15`, `e-06`).
  - Strip trailing zeros and then a trailing `.`; `-0.0` → `-0`.
  - inf/NaN: gameApp `1.#INF`/`-1.#INF`/`-1.#IND` (NaN sign bit set) or `1.#QNAN` (clear); stock `inf`/`-inf`/`-nan`/`nan`.
- **`stringToNumber`:**
  - Reject any string containing `n` or `N`.
  - If it contains `x` or `X`, parse with the port of `lua_strx2number`: skip leading spaces, sign, `0x`, hex digits accumulated in float32 (`r = f32(r*16 + d)`), optional `.` fraction, optional `p` exponent, then `ldexp`.
  - Otherwise scan C `strtod` decimal syntax: spaces, sign, digits, optional `.` and digits, then `e` and an exponent only if digits follow. `double.parse` the token, then `f32`.
  - Trailing spaces are allowed (C locale space chars `\t\n\v\f\r `); anything else → null.

**Steps:**
- [ ] **Step 1: Write the failing tests.** The values were computed with Python's float32 `struct` round trip and C `%.14g`, which match a float build of Lua:

  ```dart
  test('%.14g of float32 values', () {
    String s(num v) => numberToString(f32(v.toDouble()), LuaProfile.stock);
    expect(s(0.1), '0.10000000149012');
    expect(s(1 / 3), '0.33333334326744');
    expect(s(367345665), '367345664');
    expect(s(1e12), '999999995904');
    expect(s(-0.0), '-0');
    expect(s(1e15), '9.999999869911e+14');
    expect(s(1e-5), '9.9999997473788e-06');
    expect(s(123456789012), '123456790528');
    expect(s(3.14159), '3.1415901184082');
    expect(s(16777217), '16777216');
    expect(s(1e38), '9.9999996802857e+37');
    expect(s(2147483648), '2147483648');
    expect(s(0.7), '0.69999998807907');
    expect(s(100), '100');
    expect(s(-7.25), '-7.25');
  });
  test('float32 arithmetic', () {
    expect(numberToString(f32(f32(0.1) + f32(0.2)), LuaProfile.stock), '0.30000001192093');
    expect(f32(16777216 + 1.0), 16777216);
    expect(luaMod(5.5, 2), 1.5);
    expect(luaMod(-5.5, 2), 0.5);
    expect(numberToString(luaMod(f32(0.3), f32(0.1)), LuaProfile.stock), '7.4505805969238e-09');
    expect(f32(f32(3e38) * 10), double.infinity);
  });
  test('inf and NaN text per profile', () {
    expect(numberToString(double.infinity, LuaProfile.gameApp), '1.#INF');
    expect(numberToString(double.negativeInfinity, LuaProfile.gameApp), '-1.#INF');
    expect(numberToString(double.infinity, LuaProfile.stock), 'inf');
    // NaN sign is read from the bits (ByteData).
  });
  test('string to number', () {
    expect(stringToNumber('10'), 10);
    expect(stringToNumber('  10  '), 10);
    expect(stringToNumber('0x10'), 16);
    expect(stringToNumber('0X1p4'), 16);
    expect(stringToNumber('1e2'), 100);
    expect(stringToNumber('.5'), 0.5);
    expect(stringToNumber('5.'), 5);
    expect(stringToNumber('-0x.8'), -0.5);
    expect(stringToNumber('1e39'), double.infinity);
    for (final bad in ['', '  ', '1e', 'inf', 'nan', '0x', 'abc', '1 2', '0x1p']) {
      expect(stringToNumber(bad), isNull, reason: bad);
    }
  });
  test('integer conversions', () {
    expect(numberToInt(2.9, LuaProfile.gameApp), 2);
    expect(numberToInt(-2.9, LuaProfile.gameApp), -2);
    expect(numberToInt(3e9, LuaProfile.gameApp), -2147483648);
    expect(numberToUnsigned(-1), 4294967295);
  });
  ```

  Note: `'0x1p'` is a valid prefix in `lua_strx2number`, since the `p` without digits is not consumed, so the trailing `p` makes it invalid. That gives null.
- [ ] **Step 2: Run them to watch them fail.** `cd packages/mcsm_lua && dart test test/number_test.dart`. Expected: compile failure, because `number.dart` is missing.
- [ ] **Step 3: Implement** `number.dart`/`profile.dart`, the pubspec and the workspace entry. `dart_test.yaml` declares the tags `oracle` and `gamedata` (timeout 10m).
- [ ] **Step 4: Run them to watch them pass,** then `dart analyze`.
- [ ] **Step 5: Commit** (`sp4a: mcsm_lua package, float32 numbers`).

### Task 3: Values and tables (ltable.c)

**Files:** `lib/src/value.dart`, `lib/src/table.dart`, `test/table_test.dart`.

**Interfaces (Produces):**

```dart
abstract class LuaObject { final int id; }            // collectable; id = global counter (pointer hash)
class LuaUserdata extends LuaObject { Object? payload; LuaTable? metatable; }
String luaTypeName(Object? v);                          // nil boolean number string table function thread userdata
const int luaHashSeed = 0;
int luaStringHash(String s, int seed);                  // luaS_hash: h = seed ^ l; step = (l >> 5) + 1; for l1 = l; l1 >= step; l1 -= step: h ^= ((h<<5) + (h>>2) + byte[l1-1])  (uint32)
class LuaTable extends LuaObject {
  LuaTable([int narray = 0, int nhash = 0]);            // luaH_new + luaH_resize
  LuaTable? metatable; int flags;                       // flags: absent-metamethod cache (ltm fasttm)
  Object? get(Object? key);                             // luaH_get (raw)
  Object? getInt(int key); Object? getStr(String key);
  void set(Object? key, Object? value);                 // luaH_set/newkey; throws LuaTableKeyError('table index is nil'|'table index is NaN')
  void setInt(int key, Object? value);                  // luaH_setint
  int length();                                         // luaH_getn with unbound_search
  (Object?, Object?)? next(Object? key);                // luaH_next; throws LuaTableKeyError('invalid key to \'next\'')
  void resize(int nasize, int nhsize);                  // luaH_resize (SETLIST/lua_createtable)
  int get sizeArray;                                    // for SETLIST
}
```

**Rules:** port `ltable.c` 5.2.3 line for line:
- **Layout:** array part `List<Object?>` sized `sizearray`. Node part as parallel arrays (`keys`, `vals`, `next` offsets) of size 2^lsizenode, with a shared dummy node when empty. `lastfree` starts at the node size.
- **`mainposition`:**
  - number: `hashnum` (`frexp`, `× −(float)INT_MIN`, truncate, add the exponent, `i < 0` → negate with the INT_MIN guard, `hashmod`);
  - string: `luaStringHash(s, luaHashSeed)` and `hashpow2`;
  - boolean: `hashpow2(b ? 1 : 0)`;
  - objects: `hashmod(id)`.
- **`luaH_newkey`:** the colliding-node move and `getfreepos` walking `lastfree` down; when no free position, `rehash` (`numusearray`, `numusehash`, `countint`, `computesizes`) and `luaH_resize`, which reinserts the shrunk array tail first, then the old nodes from the last to the first.
- **Keys:** a float key with an integer value inside `1..sizearray` goes to the array part (`arrayindex`), so `1` and `1.0` are one key.
- **`next` order:** array part 1..n with non-nil values, then nodes in index order.

**Steps:**
- [ ] **Step 1: Write the failing tests.**
  - **The fixed-seed order:** insert `alpha beta gamma delta x y z` into `LuaTable()` with value `1`, then walk `next`. It must equal the line recorded in Task 1 Step 4.
  - **`luaStringHash`** for `""`, `"a"` and a 45-byte string, against Python values computed from the formula above (write them into the test).
  - **Length and order checks,** mirrored in `test/corpus/tbl_len.lua` and `tbl_next.lua` (their goldens are produced here with the oracle and checked again in Task 5):
    - `t={}; for i=1,10 do t[i]=i end; t[5]=nil` → `#t` = 10;
    - `t={}; t[1]=1; t[2]=2; t[4]=4` → `#t` = 4;
    - `{1, 2, nil, 4}` (constructor: NEWTABLE B=4, then SETLIST) → 4;
    - `t={}; for i=1,20 do t[i]=i end; for i=1,19 do t[i]=nil end` → 20;
    - number-key order for `t={}; t[3.5]=1; t[-1]=1; t[100]=1; t[2^40]=1; t[1]=1; t[0]=1; t[true]=1; t[false]=1`.

    In Dart the scenarios use `LuaTable()`/`set`/`setInt`/`resize(4,0)` exactly as the bytecode would.
  - **Key errors:** `set(null, 1)` → `table index is nil`; `set(double.nan, 1)` → `table index is NaN`.
  - **`next`** from a key that isn't in the table throws `invalid key to 'next'`.
- [ ] **Step 2: Watch them fail.** Expected: `table.dart` missing.
- [ ] **Step 3: Implement** `value.dart`/`table.dart`. Generate the corpus goldens for `tbl_len.lua`/`tbl_next.lua` with `tool/goldens.sh` (it compiles with `luac52f` and runs with `lua52f` in `test/corpus/`, output to `test/corpus/golden/<name>.{luac,out}`). Add both names to `test/corpus/programs.txt`.
- [ ] **Step 4: Watch them pass** (the Dart scenarios must print the same lines as the goldens).
- [ ] **Step 5: Commit** (`sp4a: ltable port (array/node parts, rehash, getn, next) with the fixed hash seed`).

### Task 4: Protos, opcodes and the chunk codec

**Files:** `lib/src/proto.dart`, `lib/src/opcodes.dart`, `lib/src/undump.dart`, `lib/src/dump.dart`, `test/codec_test.dart`, `test/codec_gamedata_test.dart`.

**Interfaces (Produces):**

```dart
class LuaProto {
  int lineDefined, lastLineDefined, numParams; bool isVararg; int maxStackSize;
  Uint32List code; List<Object?> constants; List<LuaProto> protos;
  List<UpvalDesc> upvalues;          // {bool inStack; int index; String? name}
  String? source; Int32List lineInfo; List<LocVar> locVars;   // LocVar {String? name; int startPc, endPc}
  Object? cache;                     // closure cache (lvm.c getcached/pushclosure), set by the VM
}
abstract final class Op { static const MOVE = 0, LOADK = 1, … EXTRAARG = 39; }   // lopcodes.h order
int opOf(int i) => i & 0x3F; int argA(int i) => (i >> 6) & 0xFF; int argC(int i) => (i >> 14) & 0x1FF;
int argB(int i) => (i >> 23) & 0x1FF; int argBx(int i) => (i >> 14) & 0x3FFFF; int argSBx(int i) => argBx(i) - 131071;
int argAx(int i) => i >> 6; bool isK(int x) => x & 0x100 != 0; int indexK(int x) => x & 0xFF;
LuaProto undumpChunk(Uint8List bytes, String chunkName);  // lundump.c; errors "<name>: bad header in precompiled chunk" etc.
Uint8List dumpChunk(LuaProto main);                      // ldump.c, strip = false
const luaSignatureHeader = [0x1B,0x4C,0x75,0x61,0x52,0x00,0x01,0x04,0x04,0x04,0x04,0x00,0x19,0x93,0x0D,0x0A,0x1A,0x0A];
```

**Rules (lundump.c/ldump.c 5.2.3 with the exe's header):**
- **Header:** `\x1bLua`, version 0x52, format 0, little-endian 1, sizeof int/size_t/Instruction/lua_Number = 4/4/4/4, integral 0, then `LUAC_TAIL` `19 93 0D 0A 1A 0A`. A mismatch gives `"%s: %s precompiled chunk"` (`not a`, `version mismatch in`, `incompatible`) and truncation gives `truncated`, with the chunk name processed like `luaO_chunkid`.
- **Function:**
  - linedefined, lastlinedefined (int32), numparams, is_vararg, maxstacksize (bytes);
  - code: count, then instructions;
  - constants: count, then tag byte (0 nil, 1 boolean byte, 3 float32, 4 string);
  - protos: count, then recursive;
  - upvalues: count, then (instack, idx) bytes;
  - debug: source string, lineinfo count + ints, locvars count + (string, startpc, endpc), upvalue-name count + strings.
- **Strings:** a size_t length including the trailing NUL; 0 means a NULL string. Bytes map 1:1 to code units.
- **Dump** writes `source` for every function, as 5.2.3 does.

**Steps:**
- [ ] **Step 1: Write the failing tests.**
  - `codec_test`: every `test/corpus/golden/*.luac` undumps and re-dumps to identical bytes; a truncated chunk and a bad header give the stock messages.
  - `codec_gamedata_test` (tag `gamedata`):
    - all files under `…/narrative/lua-s1/_allcopies` (1,021) and `lua-s2/_allcopies` (553) round-trip byte-identically;
    - for every S1 file, `telltale`'s `LuaChunk` agrees on each proto's `numParams`, `maxStackSize`, code, constants count and lineInfo.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass:** `dart test test/codec_test.dart` and `dart test -t gamedata test/codec_gamedata_test.dart`. Expected: `1574/1574 byte-identical`.
- [ ] **Step 5: Commit** (`sp4a: Lua 5.2 chunk codec (exe header), byte-identical on all 1,574 shipped chunks`).

### Task 5: The VM: state, calls, opcodes, metamethods

**Files:** `lib/src/state.dart` (`LuaVm`, `LuaThread`, `CallInfo`, `UpVal`, `LuaClosure`, `LuaNative`, `LuaError`, `LuaHost`), `lib/src/vm.dart`, `lib/src/tm.dart`, `lib/src/api.dart`, `test/vm_test.dart`, `test/corpus_test.dart`, `test/corpus/vm_*.lua` + goldens, `tool/goldens.sh`.

**Interfaces (Produces):**

```dart
typedef LuaCFunction = int Function(LuaThread L);
class LuaNative extends LuaObject { LuaNative(this.fn, [this.name]); final LuaCFunction fn; final String? name; }
class LuaClosure extends LuaObject { final LuaProto p; final List<UpVal> upvals; }
class LuaError implements Exception { LuaError(this.value, [this.traceback]); final Object? value; String? traceback; }
abstract class LuaHost {
  void write(String s);                       // stdout (stock print / io.write)
  void log(String channel, String message);   // 'ScriptError', 'print' diagnostics
  Uint8List? readResource(String name);       // engine searcher / dofile / loadfile (Task 8)
  double clock(); int time();                 // os.clock / os.time (deterministic in tests)
}
class LuaVm {
  LuaVm({this.profile = LuaProfile.stock, LuaHost? host});
  final LuaProfile profile; final LuaHost host;
  LuaTable get globals; LuaTable get registry; LuaThread get mainThread;
  LuaTable? stringMetatable;
  LuaClosure load(Uint8List chunk, String chunkName, {LuaTable? env});  // binary only in 4a; text → LuaError("source chunks need the compiler (sp4b)")  // INTERIM
  List<Object?> call(Object? fn, List<Object?> args);                    // on mainThread, nested and non-yieldable
}
class LuaThread extends LuaObject {           // lua_State: the API natives use, 1-based from the native's base
  LuaVm get vm;
  int get top; void setTop(int idx);           // lua_gettop / lua_settop
  Object? arg(int idx);                        // index2addr; out of range → null
  void push(Object? v);
  void call(int nargs, int nresults);          // lua_call: nested, non-yieldable (nny++)
  Never error(Object? value);                  // lua_error (throws LuaError)
  Never runError(String msg);                  // luaG_runerror: adds "chunk:line:" of the current Lua frame
  int yield(int nresults);                     // lua_yield (Task 7)
  bool get isYieldable;
  double checkNumber(int i); int checkInteger(int i); String checkString(int i); LuaTable checkTable(int i);
  double? optNumber(int i, double? d); int optInteger(int i, int d); String? optString(int i, String? d);
  Never argError(int i, String extramsg);      // luaL_argerror with the call-site name (getfuncname)
  Never typeError(int i, String tname);        // "%s expected, got %s"
}
```

**Rules (ldo.c/lvm.c/ltm.c/lfunc.c 5.2.3):**
- **Stack and frames:**
  - Each thread has a growable `List<Object?>` stack, with `luaD_checkstack` growth and `"stack overflow"` past `LUAI_MAXSTACK` = 1,000,000.
  - `CallInfo`: func, base, top, nresults, savedPc, callStatus (LUA, TAIL, FRESH).
  - `nCcalls` counts nested native→Lua entries; past 200 → `"C stack overflow"`.
- **Calls:**
  - `precall` for a Lua closure pushes a frame in the running loop. Vararg functions move their fixed parameters above the varargs (`adjust_varargs`).
  - A native is called directly; `poscall` moves its results.
  - A non-function goes through `__call` (`tryfuncTM` inserts the handler below the arguments); otherwise `"attempt to call a %s value"` with variable info (Task 6).
  - `TAILCALL` reuses the frame and marks TAIL. `TFORCALL` calls the iterator with C results and resumes at `TFORLOOP`: a Lua iterator gets a frame too, so loops over Lua iterators can yield.
- **Opcodes:** all 40, as `luaV_execute`.
  - `LOADNIL A B`; `LOADBOOL` with skip; `GETTABUP`/`SETTABUP` through `luaV_gettable`/`settable` (MAXTAGLOOP 100: `"loop in gettable"`/`"loop in settable"`).
  - `SELF`; arithmetic with string coercion (`luaV_tonumber` via `stringToNumber`) and `f32` results; `UNM`; `NOT`; `LEN` (string length, table `__len` or `length()`).
  - `CONCAT` as `luaV_concat` (numbers via `numberToString`, merging runs of strings, `__concat` on pairs from the top).
  - `JMP` with `A > 0` closing upvalues; `EQ`/`LT`/`LE` (`l_strcmp` = byte compare; `__eq` only when both operands share the handler per `get_equalTM`; `__le` falls back to `not __lt(b, a)`).
  - `TEST`/`TESTSET`; `CALL` (B = 0: arguments to top; C = 0: multiple results); `RETURN` (closes upvalues).
  - `FORPREP`/`FORLOOP` in float32: `idx = f32(idx + step)`, with string coercion and the three `'for' … must be a number` errors.
  - `SETLIST` (C = 0 reads `EXTRAARG`; `resize` the array to `last` when larger; set from the highest index down); `CLOSURE` with the 5.2.3 cache (`getcached`: an in-stack upvalue matches an open `UpVal` at `base + idx`, otherwise identity with the enclosing closure's `UpVal`; the new closure is stored in `p.cache`); `VARARG`.
- **Metamethods** (`__index`/`__newindex`/arithmetic/`__concat`/`__eq`/`__lt`/`__le`/`__unm`/`__len`) run as nested non-yieldable calls. **Ruling to ledger:** 5.2.3 can yield inside them through `luaV_finishOp`; no shipped script does, and a yield there raises the stock `"attempt to yield across a C-call boundary"`.
- **`fasttm`** caches absent metamethods in `LuaTable.flags`; any raw set to a metatable clears its flags (`invalidateTMcache`).
- **Strings** have a shared metatable (`vm.stringMetatable`), set by the string library in Task 9.
- **The main chunk's first upvalue** is `_ENV` = `globals` (or `env`), as `lua_load` sets it.

**Steps:**
- [ ] **Step 1: Write the corpus programs** `vm_basic.lua`, `vm_calls.lua`, `vm_closures.lua`, `vm_varargs.lua`, `vm_loops.lua`, `vm_meta.lua`, `vm_concat.lua`, `vm_compare.lua`. They use only language features and `print`, plus `tbl_len.lua`/`tbl_next.lua` from Task 3. Cover:
  - multiple assignment and evaluation order;
  - nested closures sharing upvalues (counters); closures in loops (fresh upvalue per iteration); closure cache identity (`local function mk() return function() end end; print(mk() == mk())` → `true`);
  - tail-call depth 10,000; varargs with `select`-free counting via `{...}` and `#`;
  - numeric `for` with float steps (`for i = 0, 1, 0.1 do print(i) end`); generic `for` with a Lua iterator;
  - `__index` chains (tables and functions); `__newindex`; `__call`; arithmetic and concat metamethods; `__eq` on tables with the same and different handlers; `__lt`/`__le` fallback; `__len`;
  - string coercions in arithmetic (`"10" + 1`) and in concat (`1 .. ""` → `1`, `0.1 .. ""` → `0.10000000149012`).

  Generate goldens with `tool/goldens.sh` and list them in `programs.txt`. `corpus_test.dart` runs each listed `golden/<name>.luac` in `LuaVm(profile: stock)` with a test host. Until Task 8 brings the base library, the test installs a minimal `print`: `numberToString` for numbers, raw strings, `nil`/`true`/`false`, `table: …` never printed. It compares stdout with `golden/<name>.out`.
- [ ] **Step 2: Watch them fail** (no VM).
- [ ] **Step 3: Implement** `state`/`vm`/`tm`/`api`.
- [ ] **Step 4: Watch them pass:** `dart test test/corpus_test.dart test/vm_test.dart`. `vm_test` holds Dart-level checks: `vm.call` of a closure returning several values; `"C stack overflow"` for 300 nested native→Lua→native calls; `"stack overflow"` for runaway non-tail recursion.
- [ ] **Step 5: Commit** (`sp4a: Lua 5.2.3 VM with explicit frames (calls, varargs, closures + cache, metamethods, float32 arithmetic)`).

### Task 6: Errors, messages, `pcall`

**Files:** `lib/src/debug.dart`, `lib/src/lib/base.dart` (created here with `error`/`pcall`/`xpcall`/`assert`), `test/corpus/err_*.lua` + goldens, `test/error_test.dart`.

**Interfaces (Produces):**
- `String chunkId(String source)`: `luaO_chunkid` with `LUA_IDSIZE` 60.
- `String? varInfo(LuaThread L, int stackIndex)`: `getobjname`/`isEnv` → `" (global 'x')"`, `" (local 'x')"`, `" (upvalue 'x')"`, `" (field 'x')"`, `" (method 'x')"`, `" (constant 'x')"`.
- `(String name, String what)? funcNameFromCall(LuaThread L, CallInfo ci)`: `funcnamefromcode`: global, local, method, upvalue, constant, field, `for iterator`, metamethod.
- `String traceback(LuaThread L, String? msg, int level)`: the `luaL_traceback` format.

**Rules:**
- Messages follow `ldebug.c`: `luaG_typeerror` (`"attempt to %s a %s value%s"`), `luaG_concaterror` (blames the non-string operand), `luaG_aritherror` (the one that isn't a number), and `luaG_ordererror` (`"attempt to compare two %s values"` / `"attempt to compare %s with %s"`).
- `luaG_runerror` prefixes `"<chunkid>:<line>:"` from the current Lua frame.
- **`error(msg, level)`** (stock) adds position info for level 1 and 2 when msg is a string. **`pcall`** returns `false, value` and restores the stack and `CallInfo` depth, closing upvalues above the saved top. **`xpcall`** calls the handler with the error value; an error in the handler gives `"error in error handling"`.
- **`assert(v, msg)`** raises msg, or `"assertion failed!"`.
- An error thrown in a native without a Lua frame has no position prefix.

**Steps:**
- [ ] **Step 1: Write the corpus** `err_messages.lua` (each case in `pcall`, printing the message):
  - indexing a nil global, local, upvalue and field; calling nil through a global, a method and a field;
  - arithmetic on a table local; concat of a nil field; comparisons of number with nil and two tables; `#` of nil;
  - `error("x")`, `error("x", 2)`, `error({})`, `error()`; `assert(false)`, `assert(nil, "m")`;
  - `xpcall` with a traceback-free handler; an error inside a handler.

  Chunk-name formatting cases need `string.dump`, so they are in Task 9's `str_dump.lua`. Goldens; `programs.txt`.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement** `debug.dart` and the `base.dart` error functions.
- [ ] **Step 4: Watch them pass;** the whole suite stays green.
- [ ] **Step 5: Commit** (`sp4a: 5.2.3 error messages (varinfo, chunkid), error/pcall/xpcall/assert`).

### Task 7: Threads and the coroutine library

**Files:** `lib/src/thread.dart` (resume and yield machinery; `LuaThread` status), `lib/src/lib/coroutine.dart`, `test/thread_test.dart`, `test/corpus/co_*.lua` + goldens.

**Interfaces (Produces):**

```dart
enum LuaThreadStatus { suspended, running, normal, dead }
class LuaResume { final bool ok; final bool yielded; final List<Object?> values; final LuaError? error; }
extension on LuaVm { LuaThread newThread(Object? fn); }
extension on LuaThread {
  LuaResume resume(List<Object?> args);   // lua_resume: start or continue; errors make it dead
  LuaThreadStatus get status;
}
```

**Rules (ldo.c `lua_resume`/`lua_yieldk`, lcorolib.c):**
- **Resume:**
  - Resuming a dead or running thread gives `"cannot resume dead coroutine"` / `"cannot resume non-suspended coroutine"` (5.2.3 texts).
  - A first resume calls the function with the args.
  - A later resume makes the args the results of the native that yielded (no continuation), then continues the frame loop.
- **Yield:** `L.yield(n)` is valid only when `isYieldable` (nny == 0 and not the main thread). Otherwise `"attempt to yield across a C-call boundary"`, or `"attempt to yield from outside a coroutine"` on the main thread.
  - The yield unwinds to `resume` with the top n values.
  - Natives call it only as `return L.yield(n);`, and only natives called directly from the dispatch loop can yield. `L.call` from a native increments nny.
- **An error in a thread** marks it dead and returns `ok: false` with the `LuaError`. The thread's stack is kept for tracebacks.
- **The coroutine library:** `create` (`luaL_checktype` function), `resume` (`true, …` / `false, msg`), `yield`, `status`, `running` (thread, isMain), `wrap` (errors propagate with position info, as `auxwrap` does).

**Steps:**
- [ ] **Step 1: Write the tests.**
  - Corpus `co_basic.lua`: a generator; passing values both ways; status in each state; `wrap`; an error inside a coroutine; resuming a dead coroutine; yield from main (pcall'd); a coroutine resuming another; yield inside a `for … in` over a Lua iterator.
  - `thread_test.dart`:
    - a native `wait(x)` that does `return L.yield(1)` is resumed from Dart with `[42]`, and Lua sees `42` as `wait`'s result;
    - `vm.call` of a function that calls `wait` throws `attempt to yield across a C-call boundary`, with the main-thread text where applicable;
    - a yield from a `__index` function gives the boundary error (the Task 5 ruling).
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** the suite stays green.
- [ ] **Step 5: Commit** (`sp4a: threads (resume/yield from natives, nny), coroutine library`).

### Task 8: Base library, package, load, and the gameApp profile

**Files:** `lib/src/lib/base.dart` (complete), `lib/src/lib/package.dart`, `lib/src/libs.dart` (`openLibs(LuaVm)` per profile), `test/base_test.dart`, `test/gameapp_profile_test.dart`, `test/corpus/base_*.lua` + goldens.

**Interfaces (Produces):** `void openLibs(LuaVm vm)` installs `_G`, `_VERSION` (`"Lua 5.2"`), the libraries for `vm.profile`, then the profile's patches. `LuaVm(...)` calls it unless `openStd: false`.

**Rules:**
- **Stock base:**
  - `ipairs` honours `__ipairs`; `pairs` honours `__pairs`;
  - `next`; `select` (negative indices, `'#'`, `"index out of range"`);
  - `rawequal`/`rawlen`/`rawget`/`rawset`; `type`;
  - `getmetatable` honours `__metatable`; `setmetatable` gives `"cannot change a protected metatable"` and requires a nil or table second argument;
  - `tonumber(v, base)`: bases 2–36, digits case-insensitive, float result, `"base out of range"`;
  - `tostring` honours `__tostring` (which must return a string: `"'__tostring' must return a string"`). Tables, functions, threads and userdata print `"<type>: <id>"`: stock `0x%08x`, gameApp `%08X`;
  - `collectgarbage("count")` returns `0, 0` and the other options return 0. **Ruling to ledger:** no GC introspection;
  - `load(chunk, name, mode, env)`: a string or a reader function; mode checks (`"attempt to load a %s chunk (mode is '%s')"`). Binary chunks go through `undumpChunk`; text gives the interim error (4b). `loadfile`/`dofile` go to `host.readResource`;
  - `print` writes `tostring` of each argument, tab-separated, with a newline, to `host.write`.
- **package:**
  - `package.loaded`, `package.preload`, `package.path`/`cpath` strings, `package.config`;
  - `require` walks `package.searchers`. Stock searchers: preload, then a Lua searcher that asks `host.readResource("<name>.lua")` (the oracle's file searchers cannot run in tests; the corpus doesn't use `require`);
  - the not-found message is `"module '%s' not found:"` plus each searcher's text;
  - a loader's result is stored in `loaded[name]`, or `true` if it returns nil.
- **gameApp profile** (`lua-runtime.md`):
  - `error` → `host.log('ScriptError', <string args joined>)` and return 0 values;
  - `print` → `host.log('print', …)` (diagnostic only) and return 0 values;
  - `string.gfind = string.gmatch`; `math.mod = math.fmod`; `unpack = table.unpack`; `loadstring = load`;
  - `table.getn`/`find`/`contains` per `lua-runtime.md`;
  - `math.random`/`randomseed` on the engine xorshift (Task 10 implements the RNG; the profile wires it);
  - the engine searcher as traced in Task 1 Step 5.

**Steps:**
- [ ] **Step 1: Write the tests.**
  - Corpus `base_lib.lua`: every stock base function on normal and error paths (the errors via `pcall`).
  - `gameapp_profile_test`:
    - `error("boom")` returns, and the next statement runs, with `host.log` receiving `ScriptError: boom`;
    - `print` writes nothing to `host.write`;
    - `table.getn({1,2,nil,4})` equals rawlen;
    - `table.find` with an `__eq` table returns the key; `table.contains` returns `true`/`false`;
    - `unpack`/`loadstring` exist; `math.log10` is nil.

    These programs are compiled by the oracle into committed fixtures under `test/fixtures/` (our programs; source next to them).
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** the corpus test now uses the real `print`.
- [ ] **Step 5: Commit** (`sp4a: base and package libraries; the gameApp profile (non-raising error, no-op print, patches)`).

### Task 9: String library

**Files:** `lib/src/lib/string.dart`, `lib/src/lib/strformat.dart`, `lib/src/lib/lpattern.dart`, `test/corpus/str_*.lua` + goldens, `test/string_test.dart`.

**Rules (lstrlib.c 5.2.3):**
- `byte`/`char`/`len`/`lower`/`upper` (C locale: ASCII only)/`rep` (with separator)/`reverse`/`sub` (posrelat)/`dump` (`dumpChunk` of a Lua function; `"unable to dump given function"` for natives).
- **Patterns:**
  - classes `%a %c %d %g %l %p %s %u %w %x` with C-locale ctype on bytes, uppercase negation, sets with ranges and `%`, `^` anchor, `$`;
  - quantifiers `* + - ?`, captures with position captures `()`, back-references `%1`–`%9`, `%b`, `%f`;
  - `MAXCCALLS` 200 → `"pattern too complex"`;
  - errors `"malformed pattern (ends with '%')"`, `"malformed pattern (missing ']')"`, `"invalid capture index"`, `"invalid pattern capture"`, `"unfinished capture"`.
- **`find`/`match`/`gmatch`/`gsub`:**
  - `find` with `init` and `plain`, and the special-character check that takes the plain fast path;
  - `gsub` replacement as a string (`%0`–`%9`, `%%`, `"invalid use of '%' in replacement string"`), a table or a function; false or nil keeps the match; anything else must be a string or number (`"invalid replacement value (a %s)"`); max n;
  - `gmatch` iterates with an anchor-free state.
- **`format`:**
  - `%d`/`%i`: number → `long` (profile: gameApp 32-bit, stock 64-bit) with the `-1 < diff < 1` check (`"not a number in proper range"`);
  - `%o %u %x %X`: unsigned with `"not a non-negative number in proper range"`;
  - `%c`; `%e %E %f %g %G` with flags `-+ #0`, width and precision (`"invalid format (repeated flags)"`, `"invalid format (width or precision too long)"`), inf/NaN per profile;
  - `%q` (`addquoted`: `"` `\\` `\n` → `\` newline, `\r` → `\r`, `\0` → `\0`, other control bytes → `\ddd`, three digits if the next char is a digit);
  - `%s` (with precision; when there is no `.` and the string is ≥ 100 bytes, it is added whole);
  - `%a %A` → `"invalid option '%a' to 'format'"` (neither build defines `LUA_USE_AFORMAT`);
  - `%%`.
- **String metatable:** `__index = string`, installed on `vm.stringMetatable`.

**Steps:**
- [ ] **Step 1: Write the corpus:**
  - `str_basic.lua`, `str_patterns.lua` (each pattern feature and each error via `pcall`);
  - `str_gsub.lua`, `str_format.lua` (the Review Focus cases; NaN excluded);
  - `str_dump.lua` (dump a closure, `load` it back in mode `"b"`, call it; also the `err_chunkid` cases moved here: a dumped chunk loaded under names `"=lit"`, `"@file.lua"` and a 100-char name, then errors inside it);
  - unit tests for `%d` with 3e9 per profile.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** the suite stays green.
- [ ] **Step 5: Commit** (`sp4a: string library (patterns, gsub, format with C printf semantics, dump)`).

### Task 10: table, math, bit32, os, io and debug libraries; the engine RNG

**Files:** `lib/src/lib/table.dart`, `lib/src/lib/math.dart`, `lib/src/rng.dart`, `lib/src/lib/bit32.dart`, `lib/src/lib/os.dart`, `lib/src/lib/io.dart`, `lib/src/lib/debug.dart`, `test/corpus/lib_*.lua` + goldens, `test/rng_test.dart`.

**Rules:**
- **table (ltablib.c):**
  - `concat` (`"invalid value (at index %d) in table for 'concat'"`);
  - `insert` (`aux_getn` = `luaL_len`, so `__len` applies; `"wrong number of arguments to 'insert'"`; `"position out of bounds"`);
  - `pack` (`n` field, created with `lua_createtable(n, 1)`); `unpack` (`"too many results to unpack"`);
  - `remove` (the 5.2.3 bounds rule);
  - `sort`: an exact port of `auxsort` (median of three, the `"invalid order function for sorting"` checks, comparator through `L.call`).
- **math:**
  - all functions through double libm, then `f32`; `log(x, base)` takes the 2 / 10 special cases; `floor`/`ceil`; `fmod`; `modf`; `frexp`/`ldexp`; `max`/`min` (`"number expected"`); `huge`, `pi`;
  - stock `random` uses a simple LCG stand-in. **Ruling to ledger:** the oracle uses libc `rand()`, which can't be matched, so corpus tests avoid it;
  - gameApp `random`/`randomseed` per `lua-runtime.md` on `LuaRng` (x, y, z, w uint32).
- **bit32:** stock (`lua_tounsigned` → `numberToUnsigned`; results through `pushunsigned`, i.e. `f32` of the uint32, so `bit32.bnot(0)` prints `4294967296`).
- **os:** `clock`/`time` from the host; `date` (formats `%Y %m %d %H %M %S %p %A %a %B %b %c %x %X %y %j %%`, `*t`/`!*t`, `!` = UTC); `difftime`. `getenv` returns nil; `execute`, `exit`, `remove`, `rename`, `setlocale` and `tmpname` return nil plus a host log line.
- **io:** `write` → `host.write`. `open`/`lines`/`read`/`popen`/`tmpfile` → nil, `"io is not available"`. `io.stdout:write` works (a userdata with a `write` method).
- **debug:**
  - `traceback`; `getinfo` (`S l n u f` fields: source, short_src, linedefined, lastlinedefined, what, currentline, name, namewhat, nups, nparams, isvararg, func);
  - `getlocal`/`setlocal` by locvar ranges; `getupvalue`/`setupvalue`/`upvalueid`/`upvaluejoin`;
  - `getregistry`, `getmetatable`/`setmetatable`, `getuservalue`/`setuservalue`;
  - `sethook`/`gethook` are no-ops.

**Steps:**
- [ ] **Step 1: Write the tests.**
  - Corpus: `lib_table.lua` (sort with and without a comparator on 50 shuffled numbers, also counting comparator calls; insert/remove edges; concat errors); `lib_math.lua` (no `random`, no `modf`); `lib_bit32.lua`; `lib_os.lua` (`os.date("!%Y-%m-%d %H:%M:%S", 31536000)` and `os.date("!*t", 0)` fields); `lib_debug.lua` (getinfo of a Lua function and a native; getlocal names in a frame).
  - `rng_test` (values from the traced algorithm):
    - from the default state the steps return `3701687786, 458299110, 2500872618, 3633119408, 516391518`;
    - `math.random(10)` ×5 → `7 1 9 9 9`; `math.random(3,7)` ×5 → `4 3 6 6 6`;
    - `math.random()` ×3 prints `0.86186635494232 0.10670607537031 0.58227980136871`;
    - `math.randomseed(12345)` gives state `(12345, 152399025, 170287977, 1966068321)` and the next steps `1957668101, 3598532549, 4017697608`;
    - `math.randomseed(0)` restores the default sequence;
    - `math.random(0)` → `"bad argument #1 to 'random' (interval is empty)"`; three arguments → `"wrong number of arguments"`.
- [ ] **Step 2: Watch them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Watch them pass;** the suite stays green.
- [ ] **Step 5: Commit** (`sp4a: table/math/bit32/os/io/debug libraries; the exe's xorshift RNG`).

### Task 11: Differential traces on shipped game code

**Files:** `test/support/trace_harness.lua` (our harness, from `research/…/stubrun.lua`), its oracle prelude `test/support/trace_prelude_oracle.lua`, `test/support/trace_harness.luac` (oracle-compiled, committed: it is our code), `test/boot_trace_test.dart` (tags `oracle`, `gamedata`).

**Rules:**
- **The harness** runs in both VMs on the stock profile. It applies the exe's patches in Lua, as `stubrun.lua` does, and gets its I/O from four host globals:
  - `host_list()`: the chunk names;
  - `host_read(name)`: the chunk bytes as a string, or nil;
  - `host_engine()`: the registered engine names from `s1_lua_reg_table.tsv`, read by the Dart test or the prelude;
  - `host_out(line)`.

  In the oracle these come from the prelude (`io`). In our VM the test installs them as natives.
- **Engine names** resolve to stubs through an `__index` on `_G`. A stub logs `name(args)` with stubrun's formatting and returns nil.
- **Trace 1 (boot):** the roots `_system.lua`, `_engine.lua`, `Project.lua`, `EpisodeSystem.lua` over the Ep101 mount chunks (`/Volumes/external/mcsm-data/research/2026-10-12/sp4/lua101/`), with `require`/`dofile`/`LoadScript` through the harness loader.
- **Trace 2 (every S1 winner):** each `.lua` in `…/narrative/lua-s1/` (top level, 313 winners) runs its main chunk in a fresh VM under the stubs. Each file's trace or error line goes to the trace.
- **Each trace** is written by both VMs to the scratchpad and compared line by line. The test fails on the first difference and prints both lines and the file. It also prints both VMs' wall times.

**Steps:**
- [ ] **Step 1: Write the harness and the test.**
- [ ] **Step 2: Run them:** `dart test -t oracle test/boot_trace_test.dart`. Expected the first time: differences that expose VM bugs. Fix each in the owning task's module with a corpus test that reproduces it (RED → GREEN), never in the harness.
- [ ] **Step 3: Re-run until identical.** Expected:
  - Trace 1 equals the oracle (about 25 modules and 136 engine calls, as the research run found);
  - Trace 2 equals it for all 313 files.

  Record the timings in the ledger.
- [ ] **Step 4: Commit** (`sp4a: differential traces on shipped game code (boot + all S1 winner main chunks) identical to the reference oracle`).

### Task 12: Docs and status

**Files:** `docs/formats/lua-runtime.md` (add confirmed results: the codec round trip, trace identity, timings), `docs/memory/status-sp4a.md` (new), `CLAUDE.md` (index line), `docs/memory/decision-sp4.md` (link).

- [ ] **Step 1:** Write the status memory:
  - what exists (package, profiles, test counts);
  - the rulings (metamethod yields, no GC introspection, the stock RNG stand-in, `pcall` not yieldable);
  - the INFERRED items (`%p` text, the traceback format of the exe's replacement);
  - what 4b needs (the `load` text path).
- [ ] **Step 2:** Run the full suite: `dart test`, `dart test -t oracle`, `dart test -t gamedata`, `dart analyze`. All green.
- [ ] **Step 3: Commit** (`memory: SP4a done (mcsm_lua runtime)`).

## Rulings recorded in this plan

- **`pcall`/`xpcall` aren't yieldable** (5.2.3 makes them yieldable with `lua_pcallk`). The corpus has 0 `pcall`/`xpcall`; revisit if 4d needs it.
- **Metamethod calls are nested and non-yieldable** (5.2.3 yields through `luaV_finishOp`). No shipped script yields inside one.
- **Pointer hashing uses object ids.** `next` order over table, function or userdata keys therefore differs from any C build. Differential tests don't print such orders.
- **GC is Dart's.** `__gc`/`__mode` are accepted and ignored; `collectgarbage` returns 0.
