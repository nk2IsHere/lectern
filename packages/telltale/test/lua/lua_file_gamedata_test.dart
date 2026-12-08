@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    group(season, () {
      test(
        'every loose Archives/*.lua decodes; resdescs are source except the gender patch',
        () {
          final inst = GameInstall.open(dir!, seasons: baseProfiles());
          for (final p in inst.luaPaths()) {
            final d = decodeLua(
              File(p).readAsBytesSync(),
              inst.cipher,
              source: p,
            );
            final expectBytecode =
                baseName(p).toLowerCase() ==
                '_resdesc_50_project_loc_gender_patch.lua';
            expect(
              d.form,
              expectBytecode ? LuaForm.bytecode : LuaForm.source,
              reason: p,
            );
          }
        },
      );

      test(
        'every script in the Engine_Lua archive is Lua 5.2 float bytecode',
        () {
          final inst = GameInstall.open(dir!, seasons: baseProfiles());
          final path = inst.archivePaths().firstWhere(
            (p) => p.endsWith('_Engine_Lua_data.ttarch2'),
          );
          final a = inst.openArchive(path);
          final luas = a.entries
              .where((e) => e.name.toLowerCase().endsWith('.lua'))
              .toList();
          expect(luas, isNotEmpty);
          for (final e in luas) {
            final d = decodeLua(
              a.open(e).read(0, e.size),
              inst.cipher,
              source: e.name,
            );
            expect(d.encryption, LuaEncryption.len, reason: e.name);
            expect(
              d.bytes.sublist(0, lua52Header.length),
              lua52Header,
              reason: e.name,
            );
          }
          a.close();
        },
      );
    }, skip: dir == null ? 'no $season install' : false);
  }
}
