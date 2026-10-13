import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/debug/debug_panel.dart';
import 'package:mcsm_player/src/app/debug/debug_state.dart';

void main() {
  testWidgets('the panel lays out with frames, tracer lines and '
      'suggestions; its buttons reach the callbacks', (tester) async {
    tester.view.physicalSize = const Size(380, 900);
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
    var paused = false, dumped = 0;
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
}
