@Tags(['gamedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

/// Every distinct script chunk of the installs decompiles to unluac's text.
/// The fixture holds, for each chunk of both seasons, the first 16 hex digits
/// of the SHA-256 of the chunk and of unluac 1.2.2's view of it.
void main() {
  final expected = {
    for (final line in File(
      'test/fixtures/decompile/unluac_views.txt',
    ).readAsLinesSync())
      if (line.isNotEmpty) line.substring(0, 16): line.substring(17),
  };
  String short(List<int> bytes) =>
      sha256.convert(bytes).toString().substring(0, 16);

  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: every script decompiles to unluac\'s view', () {
      final inst = GameInstall.open(dir!, seasons: baseProfiles());
      final seen = <String>{};
      final differ = <String>[];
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
            d = decodeLua(
              a.open(e).read(0, e.size),
              inst.cipher,
              source: e.name,
            );
          } on TelltaleFormatError {
            continue;
          }
          if (d.form != LuaForm.bytecode) continue;
          final key = short(d.bytes);
          if (!seen.add(key)) continue;
          final view = short(latin1.encode(decompileLua(d.bytes)));
          if (expected[key] != view) differ.add('${e.name} ($key)');
        }
      }
      expect(seen, isNotEmpty);
      expect(differ, isEmpty);
    }, skip: dir == null ? 'no $season install' : false);
  }
}
