@Tags(['gamedata'])
library;

import 'dart:io';

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  final dir = gameDir('s2');
  test('s2 bytecode resdesc evaluates to the gender patch set', () {
    final inst = GameInstall.open(dir!, seasons: baseProfiles());
    final p = inst.resdescPaths().firstWhere(
      (p) => p.toLowerCase().endsWith('_project_loc_gender_patch.lua'),
    );
    final d = decodeLua(File(p).readAsBytesSync(), inst.cipher, source: p);
    final registered = <LuaTable>[];
    final env = LuaTable()
      ..['_currentDirectory'] = ''
      ..['RegisterSetDescription'] = (List<Object?> a) {
        registered.add(a.single as LuaTable);
        return const <Object?>[];
      };
    runStraightLine(LuaChunk.parse(d.bytes, source: p).main, env, source: p);
    final set = registered.single;
    expect(set['name'], 'Project_patchLocGender');
    expect(set['logicalDestination'], '<Project>');
    expect(set['version'], 'patch');
    expect((set['gameDataArchives'] as LuaTable).toList(), [
      'mc2_patch_loc_male_enc.ttarch2',
    ]);
    expect(set['priority'], isA<double>());
  }, skip: dir == null ? 'no s2 install' : false);

  for (final season in ['s1', 's2']) {
    final sdir = gameDir(season);
    test('$season: every Engine_Lua script loads as a 5.2 chunk', () {
      final inst = GameInstall.open(sdir!, seasons: baseProfiles());
      final a = inst.openArchive(
        inst.archivePaths().firstWhere(
          (p) => p.endsWith('_Engine_Lua_data.ttarch2'),
        ),
      );
      for (final e in a.entries.where(
        (e) => e.name.toLowerCase().endsWith('.lua'),
      )) {
        final d = decodeLua(
          a.open(e).read(0, e.size),
          inst.cipher,
          source: e.name,
        );
        final c = LuaChunk.parse(d.bytes, source: e.name);
        expect(c.main.code, isNotEmpty, reason: e.name);
      }
      a.close();
    }, skip: sdir == null ? 'no $season install' : false);
  }
}
