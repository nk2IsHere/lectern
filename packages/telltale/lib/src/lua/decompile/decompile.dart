import 'dart:typed_data';

import '../lua52.dart';
import 'code.dart';
import 'decompiler.dart';
import 'output.dart';

/// Decompiles the Lua 5.2 chunk [bytes] into Lua text in the layout of
/// unluac 1.2.2 (MIT, github.com/HansWessels/unluac). The text's characters
/// are the bytes of the chunk's strings, to be written as Latin-1.
String decompileLua(Uint8List bytes, {String source = '?'}) {
  final chunk = LuaChunk.parse(bytes, source: source, latin1: true);
  final h = chunk.header;
  final numbers = h.integralNumbers
      ? (h.numberSize == 4 ? NumberForm.int4 : NumberForm.int8)
      : (h.numberSize == 4 ? NumberForm.float4 : NumberForm.double8);
  final main = LuaFn(chunk.main, null, numbers);
  if (main.numUpvalues >= 1 && main.upvalueNames[0].isEmpty) {
    main.upvalueNames[0] = '_ENV';
  }
  final out = LuaOut();
  Decompiler(main)
    ..decompile()
    ..print(out);
  return out.toString();
}
