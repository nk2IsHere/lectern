// The base declarations against the slice list and the season tables of the
// code they replace: each value must come out the same.

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/commands/game_command.dart' show gameSlices;
import 'package:mcsm_tool/src/game/game_declared.dart';
import 'package:mcsm_tool/src/game/game_migrate_work.dart' show femaleSlices;
import 'package:mcsm_tool/src/game/game_update.dart' show GameSlice;
import 'package:mcsm_tool/src/slice/slice_season.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  final d = Declarations.read(root: mcsmRepo()!);
  List<String> lines(List<GameSlice> slices) => [
    for (final s in slices) '${s.season} ${s.name} ${s.args.join(' ')}',
  ];

  test('the slices and their arguments are those of gameSlices', () {
    expect(lines(declaredSlices(d)), lines(gameSlices));
  });

  test('the female Jesse\'s overlays are those of femaleSlices', () {
    expect(lines(declaredOptionSlices(d)), lines(femaleSlices(gameSlices)));
  });

  for (final p in GameProfile.all) {
    group('season ${p.season}', () {
      final s = d.season(p.season)!;
      test('GameProfile', () {
        expect(
          (s.title, s.exe, s.archives, s.engine == 'Minecraft2.exe'),
          (p.title, p.exeName, p.archivePrefix, p.enlighten),
        );
        expect(d.episodesOf(s.id), hasLength(p.episodeCount));
        expect([
          for (var i = 0; i < s.key.length; i += 2)
            int.parse(s.key.substring(i, i + 2), radix: 16),
        ], p.key);
        expect(
          [for (final b in d.buildsOf(s.id)) (b.store, b.sha256, b.version)],
          [for (final b in p.builds) (b.store, b.sha256, b.version)],
        );
      });

      test('SliceSeason', () {
        final t = SliceSeason.of(p);
        for (final n in [null, for (var e = 1; e <= 8; e++) e]) {
          expect(s.jesseMaleSetsOf(n), t.jesseMaleSets(n), reason: 'ep $n');
        }
        expect(s.choiceLogs, t.choiceLogPrefix);
        expect(expandNamePatterns(s.extraRoots), t.extraRoots());
        expect(expandNamePatterns(s.previousGameSaves), t.previousGameSaves());
        expect(s.engine == 'Minecraft2.exe', t.shaders);
      });
    });
  }
}
