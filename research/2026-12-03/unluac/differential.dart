// Decompiles every <dir>/luac/<sha>.luac with the Dart port and compares the
// text with unluac's <dir>/view/<sha>.lua. Prints the counts and writes the
// port's differing texts to <dir>/port/.
// dart run research/2026-12-03/unluac/differential.dart <dir>...
import 'dart:convert';
import 'dart:io';

import 'package:telltale/telltale.dart';

void main(List<String> dirs) {
  var same = 0, differ = 0, failed = 0;
  for (final dir in dirs) {
    final port = Directory('$dir/port')..createSync(recursive: true);
    final files = Directory('$dir/luac').listSync().whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      if (!f.path.endsWith('.luac')) continue;
      final stem = f.uri.pathSegments.last.replaceAll('.luac', '');
      final ref = File('$dir/view/$stem.lua').readAsBytesSync();
      String text;
      try {
        text = decompileLua(f.readAsBytesSync(), source: stem);
      } catch (e, st) {
        failed++;
        File('${port.path}/$stem.err').writeAsStringSync('$e\n$st');
        continue;
      }
      final mine = latin1.encode(text);
      if (_eq(mine, ref)) {
        same++;
      } else {
        differ++;
        File('${port.path}/$stem.lua').writeAsBytesSync(mine);
      }
    }
  }
  stdout.writeln('identical $same, different $differ, failed $failed');
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
