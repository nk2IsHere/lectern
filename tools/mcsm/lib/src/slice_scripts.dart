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

/// Writes every winning `.lua` of [vfs] into `<dir>/scripts/`: bytecode
/// (decrypted) as `<name>.luac`, source as `<name>.lua`, plus `index.json`
/// (name → file, chunk name, archive, sha256 of what was written). With
/// [unluacJar], each bytecode chunk also gets a decompiled view in
/// `scripts/view/<name>.lua` (`java -jar unluac.jar`); a missing jar or java
/// is a warning.
ScriptsResult writeSliceScripts(
  GameVfs vfs,
  Blowfish cipher,
  String dir, {
  String? unluacJar,
}) {
  final warnings = <String>[];
  final index = <String, Object?>{};
  final out = Directory('$dir/scripts')..createSync(recursive: true);
  var viewsOk = unluacJar != null && File(unluacJar).existsSync();
  if (unluacJar != null && !viewsOk) {
    warnings.add('unluac not found at $unluacJar: no script views');
  }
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
      try {
        chunkName = LuaChunk.parse(
          Uint8List.fromList(d.bytes),
          source: c.name,
        ).main.sourceName;
      } on TelltaleFormatError catch (e) {
        warnings.add('${c.name}: ${e.message}');
      }
      if (viewsOk) {
        try {
          final r = Process.runSync('java', [
            '-jar',
            unluacJar!,
            '${out.path}/$file',
          ], stdoutEncoding: latin1);
          if (r.exitCode == 0) {
            File('${out.path}/view/$stem.lua')
              ..parent.createSync(recursive: true)
              ..writeAsStringSync(r.stdout as String, encoding: latin1);
          } else {
            warnings.add('${c.name}: unluac exit ${r.exitCode}');
          }
        } on ProcessException catch (e) {
          warnings.add('java not available: ${e.message}');
          viewsOk = false;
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
