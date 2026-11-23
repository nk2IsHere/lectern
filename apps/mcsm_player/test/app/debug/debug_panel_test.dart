import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/debug_panel.dart';
import 'package:mcsm_player/src/app/debug/debug_state.dart';
import 'package:mcsm_player/src/app/debug/game_info.dart';
import 'package:mcsm_player/src/app/debug/saves.dart';

void main() {
  testWidgets('the panel lays out with frames, tracer lines and '
      'suggestions; its buttons reach the callbacks', (tester) async {
    tester.view.physicalSize = const Size(380, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = DebugState();
    for (var i = 0; i < 300; i++) {
      d.endFrame(
        d.beginFrame()
          ..dt = 1 / 40
          ..add('game:scripts', 3)
          ..add('look', 8)
          ..add('bridge', 1),
        raster: 6,
      );
      d.trace(i / 30, i.isEven ? 'chore_start' : 'line_start', 'item $i');
    }
    var paused = false, dumped = 0, recorded = 0;
    String? skipped;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: d,
          status: const DebugStatus(time: 12.5, frame: 375, camera: 'cam_x'),
          chores: const [
            'env_forestTreehouse_cs_forestWalk_1',
            'env_forestTreehouse_cs_forestWalk_7',
          ],
          onPause: (p) => paused = p,
          onStep: () {},
          onSpeed: (_) {},
          onDump: () => dumped++,
          onRecordFrames: () => recorded++,
          frames: 'frames: 120 in runs/x/frames/0',
          onSkip: (t) => skipped = t,
          onRestart: (_, _) {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Pause'));
    expect(paused, isTrue);
    await tester.tap(find.text('Dump (F12)'));
    expect(dumped, 1);
    await tester.tap(find.text('Record frames (F6)'));
    expect(recorded, 1);
    expect(find.text('frames: 120 in runs/x/frames/0'), findsOneWidget);
    // Chores are picked from the list (filtered by plain words).
    await tester.enterText(find.byKey(const Key('choreFilter')), 'walk_7');
    await tester.pump();
    expect(find.text('env_forestTreehouse_cs_forestWalk_1'), findsNothing);
    await tester.tap(find.text('env_forestTreehouse_cs_forestWalk_7'));
    await tester.pump();
    await tester.tap(find.text('Skip to chore'));
    expect(skipped, 'chore:env_forestTreehouse_cs_forestWalk_7');
    // Other targets: line:/t: typed.
    await tester.enterText(find.byKey(const Key('otherTarget')), 't:42');
    await tester.tap(find.text('Skip'));
    expect(skipped, 't:42');
    expect(find.textContaining('fps'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sections collapse; the game state shows per section, '
      'collapsed until opened, filtered by words', (tester) async {
    tester.view.physicalSize = const Size(380, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: DebugState(),
          status: const DebugStatus(time: 1, frame: 30),
          chores: const [],
          onPause: (_) {},
          onStep: () {},
          onSpeed: (_) {},
          onDump: () {},
          onSkip: (_) {},
          onRestart: (_, _) {},
          info: const [
            InfoSection('Chores', ['cs_treeHouse_1.chore · 1.00/9.00']),
            InfoSection('Scripts', [
              'each frame · reticle.lua:878 Reticle_Update',
              'wait chore · trigger.lua:223 Trigger_Wait',
            ]),
          ],
        ),
      ),
    );
    expect(find.text('Chores (1)'), findsOneWidget);
    expect(find.text('Scripts (2)'), findsOneWidget);
    expect(find.textContaining('reticle.lua'), findsNothing);
    await tester.tap(find.text('Scripts (2)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('reticle.lua'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('infoFilter')), 'wait');
    await tester.pumpAndSettle();
    expect(find.text('Scripts (1)'), findsOneWidget);
    expect(find.textContaining('reticle.lua'), findsNothing);
    // The controls collapse too.
    expect(find.text('Pause'), findsOneWidget);
    await tester.tap(find.text('Controls'));
    await tester.pumpAndSettle();
    expect(find.text('Pause'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a section scrolled away and back after its text fields '
      'scrolled still builds (expansion state is not PageStorage)', (
    tester,
  ) async {
    // Tall enough that the outer list's centre (where the drags start) is
    // not on the tracer's own list below the frame graph's legend.
    tester.view.physicalSize = const Size(380, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = DebugState();
    for (var i = 0; i < 200; i++) {
      d.trace(i / 30, 'line_start', 'item $i');
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: d,
          status: const DebugStatus(time: 1, frame: 30),
          chores: [for (var i = 0; i < 50; i++) 'chore_$i'],
          onPause: (_) {},
          onStep: () {},
          onSpeed: (_) {},
          onDump: () {},
          onSkip: (_) {},
          onRestart: (_, _) {},
          info: [
            for (final t in ['Scenes', 'Chores', 'Agents', 'Scripts'])
              InfoSection(t, [for (var i = 0; i < 40; i++) '$t line $i']),
          ],
        ),
      ),
    );
    // Collapse and re-open a section: its text fields are built anew.
    await tester.scrollUntilVisible(
      find.text('Skip / restart'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip / restart'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip / restart'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final target = find.byKey(const Key('otherTarget'));
    await tester.scrollUntilVisible(
      target,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(target, 'line:${'a very long line of text ' * 8}');
    await tester.pumpAndSettle();
    final outer = find.byType(Scrollable).first;
    for (var i = 0; i < 6; i++) {
      await tester.drag(outer, const Offset(0, -600));
      await tester.pumpAndSettle();
    }
    for (var i = 0; i < 8; i++) {
      await tester.drag(outer, const Offset(0, 600));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves: Save here, Continue, a debug save and a game save '
      'reach their callbacks', (tester) async {
    tester.view.physicalSize = const Size(380, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var saved = 0;
    DebugSave? loaded;
    final continued = <String?>[];
    final save = DebugSave('/runs/r/saves/1', const {
      'label': 'adv_forestStage 20.0 s (r #1)',
      't': 20.0,
      'frame': 1200,
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: DebugState(),
          status: const DebugStatus(time: 1, frame: 30),
          chores: const [],
          onPause: (_) {},
          onStep: () {},
          onSpeed: (_) {},
          onDump: () {},
          onSkip: (_) {},
          onRestart: (_, _) {},
          debugSaves: [save],
          gameSaves: const [
            (
              '_saveslot1_checkpoint1.bundle',
              'ForestTreehouse.lua · cs_treeHouse',
            ),
          ],
          onSaveHere: () => saved++,
          onLoadDebug: (d) => loaded = d,
          onContinue: continued.add,
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await tester.scrollUntilVisible(
        f,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Save here (F5)'));
    expect(saved, 1);
    await tap(find.text('Continue (latest checkpoint)'));
    expect(continued, [null]);
    await tap(find.text('Load').first);
    expect(loaded, same(save));
    await tap(find.text('Game saves (1)'));
    await tap(find.text('Load').last);
    expect(continued.last, '_saveslot1_checkpoint1.bundle');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the god mode switch reaches its callback', (tester) async {
    tester.view.physicalSize = const Size(380, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? god;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: DebugState(),
          status: const DebugStatus(time: 1, frame: 30),
          chores: const [],
          onPause: (_) {},
          onStep: () {},
          onSpeed: (_) {},
          onDump: () {},
          onSkip: (_) {},
          onRestart: (_, _) {},
          onGodMode: (on) => god = on,
        ),
      ),
    );
    final sw = find.byKey(const Key('godMode'));
    await tester.scrollUntilVisible(
      sw,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(sw);
    expect(god, isTrue);
  });

  testWidgets('the verb-gap switch shows the option and reaches its callback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(380, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? keep;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: DebugState(),
          status: const DebugStatus(time: 1, frame: 30),
          chores: const [],
          onPause: (_) {},
          onStep: () {},
          onSpeed: (_) {},
          onDump: () {},
          onSkip: (_) {},
          onRestart: (_, _) {},
          keepVerbGaps: true,
          onKeepVerbGaps: (on) => keep = on,
        ),
      ),
    );
    final sw = find.byKey(const Key('keepVerbGaps'));
    await tester.scrollUntilVisible(
      sw,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<Switch>(sw).value, isTrue);
    await tester.tap(sw);
    expect(keep, isFalse);
  });

  testWidgets('the Render Quality control shows the prefs value and level '
      'and reaches its callback', (tester) async {
    tester.view.physicalSize = const Size(380, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: DebugPanel(
          state: DebugState(),
          status: const DebugStatus(time: 1, frame: 30),
          chores: const [],
          onPause: (_) {},
          onStep: () {},
          onSpeed: (_) {},
          onDump: () {},
          onSkip: (_) {},
          onRestart: (_, _) {},
          renderQuality: (pref: 7, level: 0),
          onRenderQuality: (v) => picked = v,
        ),
      ),
    );
    final dd = find.byKey(const Key('renderQuality'));
    await tester.scrollUntilVisible(
      dd,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('7–9 top, 1–6 lower): top'), findsOneWidget);
    await tester.tap(dd);
    await tester.pumpAndSettle();
    await tester.tap(find.text('6').last);
    await tester.pumpAndSettle();
    expect(picked, 6);
    expect(tester.takeException(), isNull);
  });
}
