import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_metadata.dart';
import 'package:mcsm_tool/src/game/game_migrate.dart';
import 'package:test/test.dart';

/// The game folders of the published versions among the player's fixtures
/// (`apps/mcsm_player/test/app/upgrade_test.dart`), as `mcsm game update` of
/// this version plans them.
void main() {
  final fixtures = Directory('../../apps/mcsm_player/test/fixtures');
  final versions = [
    for (final d in fixtures.listSync().whereType<Directory>())
      if (baseNameOf(slashed(d.path)).startsWith('data_')) slashed(d.path),
  ]..sort();

  test('there is a game folder of a published version', () {
    expect(versions, isNotEmpty);
  });

  for (final from in versions) {
    test('${baseNameOf(from)}: an older overlay has its migration', () {
      final game = '$from/converted/game';
      final planned = {for (final (t, _) in migrationPlans(game)) t.name};
      final targets = migrationTargets(game);
      expect(targets, isNotEmpty);
      for (final t in targets) {
        final format = overlayFormat(overlayMetadata(t.dir));
        expect(format, lessThanOrEqualTo(gameFormat), reason: t.name);
        expect(planned.contains(t.name), format < gameFormat, reason: t.name);
      }
    });
  }
}
