// Binary chunks in the exes' layout: GameApp.exe's 32-bit float build
// (docs/formats/lua-and-resdesc.md).

import 'dart:typed_data';

import 'package:prismarine_lua/prismarine_lua.dart';

/// `luaU_header` of the exe's build: "\x1bLua", 5.2, format 0, little-endian,
/// int/size_t/Instruction/lua_Number = 4/4/4/4, not integral, LUAC_TAIL.
final luaSignatureHeader = luaHeader(sizeT: 4, float32: true);

/// `luaU_undump` of a float chunk. [sizeT] is the chunk's `size_t` width: 4
/// for the exe's layout, 8 for dumps from the 64-bit native compiler.
LuaProto undumpChunk(Uint8List bytes, String chunkName, {int sizeT = 4}) =>
    undumpLua(bytes, chunkName, sizeT: sizeT, float32: true);

/// `luaU_dump` (strip = false) of a main function in the exe's layout.
Uint8List dumpChunk(LuaProto main) => dumpLua(main, sizeT: 4, float32: true);
