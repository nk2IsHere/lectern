import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/setup/setup_checks.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_setup/mcsm_setup.dart' show CheckState;

/// The fast checks of the Ready tab over the data folder's game folder,
/// which they only read.
void main() {
  final game = gameDir();
  test(
    'the game folder passes every fast check',
    () async {
      final seasons = [
        for (final s in const [1, 2])
          if (episodeOverlays(game, s).isNotEmpty) s,
      ];
      final got = <ReadyCheck, CheckState>{};
      final faults = <String>[];
      await runFastChecks(
        game,
        seasons,
        onResult: (c, s) => got[c] = s,
        log: faults.add,
      );
      expect(faults, isEmpty);
      expect(got.values, everyElement(CheckState.passed));
      expect(got, hasLength(seasons.length + 3));
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: !Directory(game).existsSync(),
  );
}
