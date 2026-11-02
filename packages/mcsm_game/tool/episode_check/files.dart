import 'dart:convert';
import 'dart:io';

String repoRoot() {
  var d = Directory.current.absolute;
  while (true) {
    if (File('${d.path}/tools/mcsm/bin/mcsm.dart').existsSync()) return d.path;
    final p = d.parent;
    if (p.path == d.path) {
      throw StateError('run inside the mcsm repo (a worktree is fine)');
    }
    d = p;
  }
}

Object? readJson(String p) => jsonDecode(File(p).readAsStringSync());

Object? readJsonOr(String p) => File(p).existsSync() ? readJson(p) : null;

int dirSize(Directory d) {
  var n = 0;
  for (final f in d.listSync(recursive: true, followLinks: false)) {
    if (f is File) n += f.lengthSync();
  }
  return n;
}
