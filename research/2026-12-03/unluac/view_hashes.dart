// Writes the fixture of the decompile install test: for each chunk of
// <dir>/luac/ (extract_scripts.dart), the first 16 hex digits of the SHA-256
// of the chunk and of unluac's view of it in <dir>/view/ (made by running
// unluac 1b2bfed on each chunk).
// dart run research/2026-12-03/unluac/view_hashes.dart <out> <dir>...
import 'dart:io';

import 'package:crypto/crypto.dart';

void main(List<String> args) {
  final lines = <String>{};
  for (final dir in args.skip(1)) {
    for (final f in Directory('$dir/luac').listSync().whereType<File>()) {
      if (!f.path.endsWith('.luac')) continue;
      final stem = f.uri.pathSegments.last.replaceAll('.luac', '');
      final view = File('$dir/view/$stem.lua').readAsBytesSync();
      lines.add(
        '${stem.substring(0, 16)} '
        '${sha256.convert(view).toString().substring(0, 16)}',
      );
    }
  }
  File(args[0]).writeAsStringSync('${(lines.toList()..sort()).join('\n')}\n');
  stdout.writeln('${lines.length} chunks');
}
