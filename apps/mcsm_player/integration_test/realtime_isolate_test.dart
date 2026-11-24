import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show LogOp;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/debug/debug_panel.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/app/launch/launcher.dart';
import 'package:mcsm_player/src/app/player_host.dart';
import 'package:mcsm_player/src/app/realtime/realtime_mode.dart';
import 'package:mcsm_player/src/sim/isolate_sim.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    mcsmPath('converted/s1/slices/adv_forestTreehouse');

bool gpuAvailable() {
  try {
    gpu.gpuContext.createCommandBuffer();
    return true;
  } catch (_) {
    return false;
  }
}

/// Presses [key] on the player's window, as a player would with the window
/// in front. The test can't keep the OS focus on a shared machine: with
/// another app in front the window goes inactive, and Flutter's
/// FocusManager then parks the primary focus on its root scope until the
/// app resumes, so a key reaches no widget (the panel never opened: the
/// flaky "timed out waiting for the panel"). So the app first hears that it
/// is active again (the lifecycle message the OS sends when the window is
/// clicked), which gives the focus back to the player.
Future<void> pressKey(WidgetTester tester, LogicalKeyboardKey key) async {
  final b = tester.binding;
  if (b.lifecycleState != AppLifecycleState.resumed) {
    await b.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.lifecycle.name,
      SystemChannels.lifecycle.codec.encodeMessage(
        AppLifecycleState.resumed.toString(),
      ),
      (_) {},
    );
    await tester.pump();
  }
  final focus = FocusManager.instance.primaryFocus;
  expect(
    focus,
    isNot(same(FocusManager.instance.rootScope)),
    reason: 'the player has no keyboard focus (${b.lifecycleState})',
  );
  await tester.sendKeyEvent(key);
}

/// Pumps until [ok], failing after [seconds] with the app's state and the
/// player's last log lines (how far the session got).
Future<void> waitUntil(
  WidgetTester tester,
  bool Function() ok,
  String what,
  List<String> logs, {
  int seconds = 60,
}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed.inSeconds > seconds) {
      final tail = logs.length > 20 ? logs.sublist(logs.length - 20) : logs;
      fail(
        'timed out waiting for $what after ${sw.elapsed.inSeconds} s '
        '(app ${tester.binding.lifecycleState}, focus '
        '${FocusManager.instance.primaryFocus}); the last player log '
        'lines:\n  ${tail.join('\n  ')}',
      );
    }
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Real time with the game on its own isolate, in the macOS app:
/// `flutter test integration_test/realtime_isolate_test.dart -d macos`
/// (unattended with tools/toolchain/env.sh's MCSM_BACKGROUND=1). The
/// player's own keys reach the sim (F1 panel, F12 dump, F5 save), an input
/// is shown one frame later than in one isolate (the pipelining), and a
/// crash on the sim shows its error with the panel still live.
///
/// It runs niced beside other jobs, so the loads' worker threads must not
/// drop to the background role (prismarine_jobs `processNiced`) or the
/// second session's load waits past the timeout. An unattended window never
/// activates.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  // Frames run in the zone that first scheduled one: a platform message at
  // startup (this suite's zone) or the first test's pump (that test's).
  // Bound here, the sim is always stepped from a zone other than the
  // test's, whatever the startup order.
  // ignore: invalid_use_of_protected_member
  binding.ensureFrameCallbacksRegistered();
  if (!gpuAvailable()) {
    test('needs a GPU', () => markTestSkipped('no Impeller GPU context'));
    return;
  }
  if (!File('$_slice/manifest.json').existsSync()) {
    test('needs a slice', () => markTestSkipped('no slice at $_slice'));
    return;
  }

  testWidgets('keys, latency and a crash across isolates', (tester) async {
    // The player's log, and the same lines with the test's time.
    final logs = <String>[], timed = <String>[];
    final clock = Stopwatch()..start();
    void log(String m) {
      logs.add(m);
      timed.add('${clock.elapsedMilliseconds} ms: $m');
    }

    final a = PlayerArgs.parse([
      '--slice=$_slice',
      '--saves=off',
      '--audio=off',
      '--sim=isolate',
      '--seed=1',
      '--background=on',
    ]);
    await tester.pumpWidget(PlayerHost(a, log: log));

    Future<void> until(bool Function() ok, String what, {int seconds = 60}) =>
        waitUntil(tester, ok, what, timed, seconds: seconds);

    await until(
      () => find.byType(PlayerApp).evaluate().isNotEmpty,
      'the session',
      seconds: 120,
    );
    final app = tester.widget<PlayerApp>(find.byType(PlayerApp));
    final s = app.session;
    expect(s.sim, isA<IsolateSim>());
    expect(s.pipelined, isTrue);
    await until(() => s.runtime.time > 3, 'game time 3 s');

    // Latency: an input posted between two presented frames arrives with
    // the second frame applied after it (in one isolate, the first): the
    // pipelining adds one frame, no more.
    var applied = 0;
    String? probe;
    int? arrived;
    final phases = s.onPhases;
    s.onPhases = (p) {
      // Called once per frame, after its snapshot is applied.
      applied++;
      if (probe case final line?
          when arrived == null &&
              s.runtime.log.lines.any((l) => l['what'] == line)) {
        arrived = applied;
      }
      phases?.call(p);
    };
    final samples = <int>[];
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      final line = 'latency-probe-$i';
      probe = arrived = null;
      // Between frames, as a key event arrives.
      final posted = Completer<int>();
      binding.addPostFrameCallback((_) {
        probe = line;
        s.sim.post(LogOp(s.runtime.time, 'probe', {'what': line}));
        posted.complete(applied);
      });
      await tester.pump();
      final atFrame = await posted.future;
      await until(() => arrived != null, line, seconds: 5);
      samples.add(arrived! - atFrame);
    }
    s.onPhases = phases;
    // ignore: avoid_print
    print('latency probe: frames applied from post to arrival $samples');
    expect(samples.every((d) => d == 2), isTrue, reason: '$samples');

    // F1: the panel opens and shows the sim's info (it arrives async).
    await pressKey(tester, LogicalKeyboardKey.f1);
    await until(
      () => find.byType(DebugPanel).evaluate().isNotEmpty,
      'the panel',
      seconds: 10,
    );
    // Its game state comes from the sim (asked for, then shown).
    await until(
      () => tester
          .widget<DebugPanel>(find.byType(DebugPanel))
          .info
          .any((sec) => sec.title == 'Chores' && sec.lines.isNotEmpty),
      'the panel info',
      seconds: 10,
    );

    // The god mode switch takes at once, paused or not: the panel shows
    // what was asked until the sim's next frame echoes the game's value.
    DebugPanel panel() => tester.widget<DebugPanel>(find.byType(DebugPanel));
    panel().onPause(true);
    await tester.pump(const Duration(milliseconds: 100));
    final pausedAt = s.runtime.time;
    expect(panel().godMode, isFalse);
    panel().onGodMode!(true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel().godMode, isTrue, reason: 'switched on while paused');
    panel().onGodMode!(false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel().godMode, isFalse, reason: 'switched off while paused');
    panel().onGodMode!(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(panel().godMode, isTrue);
    expect(s.runtime.time, pausedAt, reason: 'still paused');
    panel().onPause(false);
    // The game takes it with its next frames (the route records it).
    await until(
      () => s.view.godMode && s.runtime.time > pausedAt,
      'god mode in the game',
      seconds: 10,
    );
    expect(panel().godMode, isTrue);
    // Off while running: shown at once, then the game's own echo.
    panel().onGodMode!(false);
    await tester.pump();
    expect(panel().godMode, isFalse);
    await until(() => !s.view.godMode, 'god mode off in the game');
    expect(panel().godMode, isFalse);

    // F12: a dump from the sim, with the screenshot from this isolate.
    await pressKey(tester, LogicalKeyboardKey.f12);
    await until(() => logs.any((l) => l.startsWith('dump: ')), 'the dump');
    final dump = logs.firstWhere((l) => l.startsWith('dump: ')).substring(6);
    expect(File('$dump/state.json').existsSync(), isTrue);
    expect(File('$dump/route.jsonl').existsSync(), isTrue);
    expect(File('$dump/screenshot.png').existsSync(), isTrue);

    // F5: a debug save (the route to now beside the game save).
    await pressKey(tester, LogicalKeyboardKey.f5);
    await until(
      () => logs.any((l) => l.startsWith('debug save: ')),
      'the debug save',
    );
    final save = logs
        .firstWhere((l) => l.startsWith('debug save: '))
        .substring(12);
    expect(File('$save/route.jsonl').existsSync(), isTrue);

    // A crash on the sim: its error shows, the app and the panel stay.
    final t = s.runtime.time;
    (s.sim as IsolateSim).debugCrash();
    await until(
      () => find.textContaining('The game stopped').evaluate().isNotEmpty,
      'the crash message',
      seconds: 10,
    );
    expect(logs.any((l) => l.startsWith('sim stopped: ')), isTrue);
    // The game stopped; the app goes on drawing, the panel with it.
    final stopped = s.runtime.time;
    expect(stopped, greaterThanOrEqualTo(t));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(s.runtime.time, stopped);
    expect(find.byType(DebugPanel), findsOneWidget);
    // The dead session closes from the test's zone, as flutter_test's
    // teardown may close it (its warm-up frame unmounts the app there).
    await s.close().timeout(const Duration(seconds: 10));

    // ignore: avoid_print
    print('run dir: ${Directory(dump).parent.parent.path}');
  }, timeout: const Timeout(Duration(minutes: 5)));

  // The panel's Launcher button mid-play: the session closes while a frame
  // is asked of the sim (pipelined), and that step must not write to the
  // closed run trace or apply to the closed session ("Bad state: StreamSink
  // is closed", which the app's zone turned into exit(1)).
  testWidgets('back to the launcher while the sim steps', (tester) async {
    // The player's log, and the same lines with the test's time.
    final logs = <String>[], timed = <String>[];
    final clock = Stopwatch()..start();
    void log(String m) {
      logs.add(m);
      timed.add('${clock.elapsedMilliseconds} ms: $m');
    }

    final a = PlayerArgs.parse([
      '--slice=$_slice',
      '--saves=off',
      '--audio=mute',
      '--sim=isolate',
      '--seed=1',
      '--background=on',
    ]);
    await tester.pumpWidget(PlayerHost(a, log: log));
    Future<void> until(bool Function() ok, String what, {int seconds = 60}) =>
        waitUntil(tester, ok, what, timed, seconds: seconds);

    await until(
      () => find.byType(PlayerApp).evaluate().isNotEmpty,
      'the session',
      seconds: 120,
    );
    final s = tester.widget<PlayerApp>(find.byType(PlayerApp)).session;
    // Long enough that music streams are open, so the engine's teardown
    // runs with their feeder thread live.
    await until(() => s.runtime.time > 25, 'game time 25 s', seconds: 120);
    await pressKey(tester, LogicalKeyboardKey.f1);
    await until(
      () => find.byType(DebugPanel).evaluate().isNotEmpty,
      'the panel',
      seconds: 10,
    );
    // The button's action (its section may be folded away).
    tester.widget<DebugPanel>(find.byType(DebugPanel)).onLauncher!();
    await until(
      () => find.byType(Launcher).evaluate().isNotEmpty,
      'the launcher',
      seconds: 10,
    );
    // A few more frames: a late step would land here.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull);
    // A default sound output that does not open, such as headphones paired
    // elsewhere, runs the game without sound and is no fault of the run.
    final faults = logs.where(
      (l) =>
          l.contains('error') &&
          !l.contains('no output device') &&
          !l.contains('no audio output'),
    );
    expect(faults, isEmpty, reason: '$logs');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
