@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart' as tt;
import 'package:test/test.dart';

/// Every shipped chunk (decrypted copies on the drive, never in the repo)
/// re-dumps byte-identically, and agrees with telltale's read-only parser.
void main() {
  final root = mcsmPath('research/2026-10-10/narrative');
  final skip = Directory(root).existsSync()
      ? false
      : 'no chunk corpus at $root';

  List<File> chunks(String season) => Directory(
    '$root/lua-$season/_allcopies',
  ).listSync(recursive: true).whereType<File>().toList();

  void sameProto(LuaProto a, tt.LuaProto b, String where) {
    expect(a.numParams, b.numParams, reason: where);
    expect(a.maxStackSize, b.maxStackSize, reason: where);
    expect(a.code, b.code, reason: where);
    expect(a.constants.length, b.constants.length, reason: where);
    expect(a.lineInfo, b.lineInfo, reason: where);
    expect(a.protos.length, b.protos.length, reason: where);
    for (var i = 0; i < a.protos.length; i++) {
      sameProto(a.protos[i], b.protos[i], '$where/$i');
    }
  }

  for (final season in ['s1', 's2']) {
    test('$season chunks re-dump byte-identically', () {
      final files = chunks(season);
      expect(files.length, season == 's1' ? 1021 : 553);
      var same = 0;
      for (final f in files) {
        final bytes = f.readAsBytesSync();
        final p = undumpChunk(bytes, '@${f.path}');
        if (_eq(dumpChunk(p), bytes)) same++;
        if (season == 's1') {
          sameProto(p, tt.LuaChunk.parse(bytes, source: f.path).main, f.path);
        }
      }
      expect(same, files.length);
    }, skip: skip);
  }
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
