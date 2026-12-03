import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:telltale/telltale.dart';

/// What [writeSliceScripts] wrote.
class ScriptsResult {
  ScriptsResult(this.count, this.warnings);
  final int count;
  final List<String> warnings;
}

/// Writes every winning `.lua` of [vfs] into `<dir>/scripts/`. Bytecode is
/// written decrypted as `<name>.luac` and source as `<name>.lua`, and
/// `index.json` gives each name its file, chunk name, archive and the sha256
/// of what was written. With [views], each bytecode chunk also gets its
/// decompiled view in `scripts/view/<name>.lua`. A chunk that does not
/// decompile gives a warning.
ScriptsResult writeSliceScripts(
  GameVfs vfs,
  Blowfish cipher,
  String dir, {
  bool views = false,
}) {
  final warnings = <String>[];
  final index = <String, Object?>{};
  final out = Directory('$dir/scripts')..createSync(recursive: true);
  for (final copies in vfs.allCopies()) {
    final c = copies.first;
    if (!c.name.toLowerCase().endsWith('.lua')) continue;
    final DecodedLua d;
    try {
      d = decodeLua(c.open().read(0, c.entry.size), cipher, source: c.name);
    } on TelltaleFormatError catch (e) {
      warnings.add('${c.name}: ${e.message}');
      continue;
    }
    final stem = c.name.substring(0, c.name.length - 4);
    final bytecode = d.form == LuaForm.bytecode;
    final file = bytecode ? '$stem.luac' : '$stem.lua';
    File('${out.path}/$file').writeAsBytesSync(d.bytes);
    String? chunkName;
    if (bytecode) {
      final bytes = Uint8List.fromList(d.bytes);
      try {
        chunkName = LuaChunk.parse(bytes, source: c.name).main.sourceName;
      } on TelltaleFormatError catch (e) {
        warnings.add('${c.name}: ${e.message}');
      }
      if (views) {
        try {
          File('${out.path}/view/$stem.lua')
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(
              latin1.encode(decompileLua(bytes, source: c.name)),
            );
        } on Object catch (e) {
          warnings.add('${c.name}: no decompiled view ($e)');
        }
      }
    }
    index[c.name] = {
      'file': file,
      'chunkName': chunkName,
      'archive': c.mount.path.split(Platform.pathSeparator).last,
      'sha256': sha256.convert(d.bytes).toString(),
    };
  }
  File(
    '${out.path}/index.json',
  ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(index));
  return ScriptsResult(index.length, warnings);
}
