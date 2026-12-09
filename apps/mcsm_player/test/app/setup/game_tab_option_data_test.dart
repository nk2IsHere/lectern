@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/setup/game_tab.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// Settings, Game's row of the female Jesse over a game folder of format 6,
/// which the row's Remove changes: run it on a copy of the game folder
/// (`MCSM_DATA` with an APFS clone of `converted/game`). The row runs the
/// tool of the checkout with `dart run`.
void main() {
  final game = gameDir();
  final repo = mcsmRepo();
  final clone = Platform.environment['MCSM_TAB_CLONE'] == '1';
  final skip = !clone
      ? 'set MCSM_TAB_CLONE=1 with MCSM_DATA on a copy: the test deletes '
            'the female Jesse\'s layers'
      : !SliceOverlays.isBase('$game/ep101')
      ? 'no split Ep101 in $game'
      : repo == null
      ? 'no repository found from the working directory'
      : false;

  UiSettingButton row(SetupController setup) {
    final tab = gameTab(
      readCatalog(game),
      open: (_) {},
      setup: setup,
      confirm: (_, _, yes) => yes(),
      pending: const [],
      tool: '${Directory.systemTemp.path}/game_tab_tool.sh',
    );
    return tab.rows.whereType<UiSettingButton>().firstWhere(
      (r) => r.id == 'female',
    );
  }

  test(
    'Remove deletes the female layers alone and the row then offers '
    'Add',
    () async {
      File('${Directory.systemTemp.path}/game_tab_tool.sh').writeAsStringSync(
        '#!/bin/sh\ncd "$repo/tools/mcsm" && exec dart run bin/mcsm.dart '
        '"\$@"\n',
      );
      await Process.run('chmod', [
        '+x',
        '${Directory.systemTemp.path}/game_tab_tool.sh',
      ]);
      final setup = SetupController(state: const SetupState());
      final remove = row(setup);
      expect(remove.action, 'Remove');
      remove.onPressed();
      // The removal runs the tool, which compiles first.
      for (var i = 0; i < 600 && !setup.toolRunning; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      for (var i = 0; i < 3000 && setup.toolRunning; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(setup.toolRunning, isFalse);
      final left = [
        for (final d in Directory(game).listSync().whereType<Directory>())
          d.path.split('/').last,
      ];
      expect(left.where((n) => n.endsWith('_female')), isEmpty);
      expect(left, containsAll(['ep101', 'ep101_male', 'ep201', 'ep201_male']));
      expect(SliceOverlays.playable('$game/ep101_male'), isTrue);
      SliceOverlays.forgetAll();
      expect(row(setup).action, 'Add');
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
