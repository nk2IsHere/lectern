# Encrypted Lua and script bytecode

This file covers how S1 and S2 store their Lua scripts: the encryption headers, what the files decrypt to, the bytecode format, and how S2's `Minecraft2.exe` holds Lua.
How the S1 exe configures and patches its Lua VM is in [lua-runtime.md](lua-runtime.md); resource descriptors are in [resdesc.md](resdesc.md).

## Encryption headers [SRC ttarchext L1674-1683] [LOCAL]

| Header | Decode | Output |
|---|---|---|
| `\x1bLEn` | Blowfish-decrypt bytes [4..end) with the season key, replace the first 4 bytes with `\x1bLua` | same size |
| `\x1bLEo` | Blowfish-decrypt bytes [4..end) and drop the 4-byte magic | 4 bytes shorter |
| `\x1bLua` | none (already a plain chunk) | |
| anything else | treat as plain source | |

The Blowfish is the same modified variant the archives use, with the same tail rule (see [archives.md](archives.md)).

## What the files decrypt to [LOCAL]

- All 340 loose `Archives/_resdesc_50_*.lua` files (150 S1 + 190 S2) are `LEo` and decrypt to plain Lua source with CRLF line endings.
- The exception is S2's `_resdesc_50_Project_loc_gender_patch.lua`, which is `LEn` and decrypts to bytecode.
- `_rescdesc_50_version_*.lua` (spelled `rescdesc`) are unencrypted source: `GameEngine_AddBuildVersionInfo("101 2015-RC 2016.05.17 15:35")`.
- In-archive scripts (231 sampled) are all `LEn`.

## Bytecode format [LOCAL]

- Every in-archive script decrypts to the header `1B 4C 75 61 52 00 01 04 04 04 04 00 19 93 0D 0A 1A 0A`.
  - It is Lua 5.2, format 0, little-endian.
  - int, size_t and Instruction are each 4 bytes.
  - lua_Number is a 4-byte float (the integral flag is 0).
- Standard Lua 5.2 tools assume an 8-byte double, so they must be patched to read these files.
- S1's scripts are Lua 5.2, not Lua 5.1.2 as TTK claims. [SRC TTK]
- Every script parses exactly to its end: S1 has 313 winners in 1,021 copies, S2 322 winners in 553 copies.
- Every script carries debug info: source paths, line numbers and local and upvalue names.
- All 322 S2 winning scripts have the same header as S1's. [LOCAL research/2026-11-02/s2survey/lua_scan.dart]
  - Every one undumps and re-dumps byte for byte, and unluac decompiles all 322.
  - EngineTypes and MenuSyncFSOverrides are empty chunks (a bare RETURN).

## Lua in Minecraft2.exe (S2)

- Lua 5.2.3 (`$LuaVersion: Lua 5.2.3`) is statically linked into the x64 exe. [LOCAL]
- Since the chunk header has a 4-byte size_t on a 64-bit exe, its undump is patched. [INF]
- The C runtime is the static MSVC 2015 x64 UCRT; its integers, float arithmetic, number text and float maths differ from S1's, as [s2/lua.md](../s2/lua.md) lists. [EXE2] [ORACLE2 probe]
- Every engine Lua function is registered through one function, called from small static-init stubs. [EXE2 0x14015b5e0]
  - A scan of those stubs lists 1,425 binding names with their C addresses. [LOCAL]
  - The same scan finds nothing in S1's 32-bit exe. [LOCAL]
- S2's `math.random` is the engine generator as in S1, with 64-bit integer bounds: see [s2/lua.md](../s2/lua.md) "Random numbers".
