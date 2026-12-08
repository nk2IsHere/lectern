@Tags(['gamedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:telltale/telltale.dart' as tt;
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

/// Every shipped chunk of the player's installs (`$MCSM_S1`, `$MCSM_S2`, else
/// `s1` and `s2` in the repository), each copy in each archive and each loose
/// one, re-dumps byte-identically and agrees with telltale's read-only parser.
void main() {
  String? install(String season) {
    final path =
        Platform.environment['MCSM_${season.toUpperCase()}'] ?? '../../$season';
    return Directory('$path/Archives').existsSync() ? path : null;
  }

  /// The bytecode chunks of the install at [dir], decrypted, by where each is.
  Map<String, Uint8List> chunks(String dir) {
    final inst = tt.GameInstall.open(dir, seasons: baseProfiles());
    final out = <String, Uint8List>{};
    void add(String where, Uint8List file) {
      final d = tt.decodeLua(file, inst.cipher, source: where);
      if (d.form == tt.LuaForm.bytecode) out[where] = d.bytes;
    }

    for (final p in inst.luaPaths()) {
      add(p, File(p).readAsBytesSync());
    }
    for (final p in inst.archivePaths()) {
      final a = inst.openArchive(p);
      for (final e in a.entries) {
        if (e.name.toLowerCase().endsWith('.lua')) {
          add('$p:${e.name}', a.open(e).read(0, e.size));
        }
      }
      a.close();
    }
    return out;
  }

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
    final dir = install(season);
    test('$season chunks re-dump byte-identically', () {
      final files = chunks(dir!);
      // S2's one loose chunk is its gender patch's resource description.
      expect(files.length, season == 's1' ? 1021 : 554);
      var same = 0;
      for (final MapEntry(key: where, value: bytes) in files.entries) {
        final p = undumpChunk(bytes, '@$where');
        if (_eq(dumpChunk(p), bytes)) same++;
        if (season == 's1') {
          sameProto(p, tt.LuaChunk.parse(bytes, source: where).main, where);
        }
      }
      expect(same, files.length);
    }, skip: dir == null ? 'no $season install' : false);
  }
}

bool _eq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
