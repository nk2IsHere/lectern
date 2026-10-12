import 'package:telltale/telltale.dart';

/// Every string constant (main function and nested protos) of the winning
/// `.lua` chunks in [vfs], decrypted with [cipher]: names for the Symbols the
/// records leave as bare CRCs (dialog node names, property keys). Source-form
/// or unreadable files are skipped.
Iterable<String> luaStringConstants(GameVfs vfs, Blowfish cipher) sync* {
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    if (!c.name.toLowerCase().endsWith('.lua')) continue;
    final LuaChunk chunk;
    try {
      final d = decodeLua(
        c.open().read(0, c.entry.size),
        cipher,
        source: c.name,
      );
      if (d.form != LuaForm.bytecode) continue;
      chunk = LuaChunk.parse(d.bytes, source: c.name);
    } on TelltaleFormatError {
      continue;
    }
    yield* _strings(chunk.main);
  }
}

Iterable<String> _strings(LuaProto p) sync* {
  for (final k in p.constants) {
    if (k is String) yield k;
  }
  for (final q in p.protos) {
    yield* _strings(q);
  }
}
