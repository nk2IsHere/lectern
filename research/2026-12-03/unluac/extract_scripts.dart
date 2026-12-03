// Writes every distinct decrypted Lua bytecode chunk of an install's
// archives into <out>/<sha256>.luac, with <out>/names.txt listing the
// archive entry names of each chunk.
// dart run research/2026-12-03/unluac/extract_scripts.dart <install> <out>
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:telltale/telltale.dart';

void main(List<String> args) {
  final inst = GameInstall.open(args[0]);
  final out = Directory(args[1])..createSync(recursive: true);
  final names = <String, Set<String>>{};
  for (final path in inst.archivePaths()) {
    final Tta4Archive a;
    try {
      a = inst.openArchive(path);
    } on TelltaleFormatError {
      continue;
    }
    for (final e in a.entries) {
      if (!e.name.toLowerCase().endsWith('.lua')) continue;
      final DecodedLua d;
      try {
        d = decodeLua(a.open(e).read(0, e.size), inst.cipher, source: e.name);
      } on TelltaleFormatError {
        continue;
      }
      if (d.form != LuaForm.bytecode) continue;
      final sha = sha256.convert(d.bytes).toString();
      final f = File('${out.path}/$sha.luac');
      if (!f.existsSync()) f.writeAsBytesSync(d.bytes);
      (names[sha] ??= {}).add(e.name);
    }
  }
  final lines = [
    for (final e in names.entries)
      '${e.key} ${(e.value.toList()..sort()).join(' ')}',
  ]..sort();
  File('${out.path}/names.txt').writeAsStringSync('${lines.join('\n')}\n');
  stdout.writeln('${names.length} chunks');
}
