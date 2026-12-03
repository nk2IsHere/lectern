import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_player/src/app/debug/saves.dart';
import 'package:mcsm_player/src/app/launch/launcher.dart';

void main() {
  testWidgets('the launcher: new game, continue, a game save, a debug save '
      'and a debug menu button reach their callbacks', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <String>[];
    final save = DebugSave('/runs/r/saves/1', const {
      'label': 'adv_wilderness 640.0 s (r #1)',
      't': 640.0,
      'frame': 38400,
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Launcher(
          gameSaves: const [
            ('_saveslot1_autosave.bundle', 'Wilderness.lua · cs_combatBegins'),
          ],
          debugSaves: [save],
          debugMenu: const [
            DebugMenuEntry(1, 1, 'Act 1', null, null),
            DebugMenuEntry(
              1,
              7,
              'Wilderness Combat',
              'Wilderness',
              'LogicSet( "1 - Told Reuben to Run", true );',
            ),
          ],
          onNewGame: (c) => picked.add('new ${c ?? 'episode'}'),
          onContinue: (s) => picked.add('continue ${s ?? 'latest'}'),
          onDebugSave: (d) => picked.add('debug save ${d.t}'),
          onDebugEntry: (e) => picked.add('debug ${e.script}'),
        ),
      ),
    );
    await tester.tap(find.text('New Game'));
    await tester.tap(find.text('Continue from the Last Checkpoint'));
    await tester.tap(find.text('_saveslot1_autosave.bundle'));
    await tester.tap(find.text('adv_wilderness 640.0 s (r #1)'));
    await tester.tap(find.text('Wilderness Combat'));
    expect(picked, [
      'new episode',
      'continue latest',
      'continue _saveslot1_autosave.bundle',
      'debug save 640.0',
      'debug Wilderness',
    ]);
    expect(find.text('Act 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a later episode offers the earlier episodes\' choices', (
    tester,
  ) async {
    // Tall enough for the whole list: a tap on a row scrolled out misses.
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final picked = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Launcher(
          gameSaves: const [],
          debugSaves: const [],
          debugMenu: const [],
          episode: 2,
          onNewGame: picked.add,
          onContinue: (_) {},
          onDebugSave: (_) {},
          onDebugEntry: (_) {},
        ),
      ),
    );
    expect(find.text('Developer Launcher, Episode 2'), findsOneWidget);
    await tester.tap(find.text('New Game with Random Choices'));
    await tester.tap(find.text('New Game with Choice Set A'));
    await tester.tap(find.text('New Game with Choice Set B'));
    await tester.tap(find.text('New Game with My Choices'));
    expect(picked, ['random', 'A', 'B', 'save']);
  });
}
