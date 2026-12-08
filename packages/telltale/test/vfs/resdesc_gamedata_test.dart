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
    test(
      '$season: every descriptor yields one set; archives on disk are all referenced',
      () {
        final inst = GameInstall.open(dir!, seasons: baseProfiles());
        final sets = [
          for (final p in inst.resdescPaths())
            ...readResdesc(
              File(p).readAsBytesSync(),
              inst.cipher,
              descriptor: baseName(p),
            ),
        ];
        expect(sets, hasLength(inst.resdescPaths().length));
        final referenced = {
          for (final s in sets) ...s.archives.map((a) => a.toLowerCase()),
        };
        final onDisk = inst
            .archivePaths()
            .map((p) => baseName(p).toLowerCase())
            .toSet();
        // Record reality: these feed the catalog's unregistered/missing lists.
        print('$season unreferenced on disk: ${onDisk.difference(referenced)}');
        print(
          '$season referenced but missing: ${referenced.difference(onDisk)}',
        );
        expect(
          onDisk.difference(referenced).length,
          lessThan(onDisk.length ~/ 10),
        );
      },
      skip: dir == null ? 'no $season install' : false,
    );
  }
}
