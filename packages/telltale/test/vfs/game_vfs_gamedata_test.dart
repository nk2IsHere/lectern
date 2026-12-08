@Tags(['gamedata'])
library;

import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import '../support/gamedata.dart';

void main() {
  for (final season in ['s1', 's2']) {
    final dir = gameDir(season);
    test('$season: mounts everything and resolves a known file', () {
      final v = GameVfs.mount(GameInstall.open(dir!, seasons: baseProfiles()));
      expect(v.mounts.length, greaterThan(100));
      expect(v.missingArchives, isEmpty);
      final anyLua = v
          .allCopies()
          .firstWhere((c) => c.first.name.toLowerCase().endsWith('.lua'))
          .first;
      expect(
        v.resolve(anyLua.name.toUpperCase())?.entry.nameCrc,
        anyLua.entry.nameCrc,
      );
      v.close();
    }, skip: dir == null ? 'no $season install' : false);
  }
}
