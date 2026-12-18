@Tags(['slicedata'])
library;

// The sim on its own isolate: frames, the view's replica,
// and every command the player sends — fast-forward, panel info, the run's
// route, F12 dump, F5 save, close.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/debug/fast_forward.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/sim/isolate_sim.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = (overlayGameFile(_slice, 'manifest.json') != null)
      ? false
      : 'no slice at $_slice';

  test(
    'frames, the replica and the commands across isolates',
    () async {
      final out = Directory.systemTemp.createTempSync('isolate_sim');
      addTearDown(() => out.deleteSync(recursive: true));
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--audio=off',
        '--saves=off',
        '--seed=1',
      ]);
      final logs = <String>[];
      final sim = await IsolateSim.spawn(a, log: logs.add);
      addTearDown(sim.close);
      // The UI's view with the plans built on the build isolate.
      final view = GameView(
        SliceIndex(_slice),
        store: SimStoreReader(),
        plans: false,
      )..onInput = sim.post;
      addTearDown(() => view.store?.close());
      await view.applyArrived(await sim.snapshot());
      sim
        ..startAudio(null)
        ..post(const FocusOp(true));
      final req = DrawRequest(view.slice.sceneName, const {});
      for (var i = 0; i < 300; i++) {
        final f = await sim.frame(1 / 60, req, trace: i == 299);
        await view.applyArrived(f.core);
        view.applyDraw(f.draw!);
        if (i == 299) expect(f.after!.trace?['gate'], isTrue);
        // The player's reads make views in the sim too (touches, next frame).
        if (view.shownCamera case final c?) view.runtime.properties(c.agent);
      }
      expect(view.runtime.time, closeTo(5, 1e-6));
      expect(view.shownCamera, isNotNull);
      // The camera and the camera agent's world come from the store.
      expect(view.runtime.camera.current, isNotNull);
      expect(view.store!.missed, 0);
      // The sets live in the sim's published store, which the view reads.
      expect(view.props!.keyOf.nonNulls.length, greaterThan(100));
      // The replica log holds the sim's lines (tails).
      expect(
        view.runtime.log.lines.where((l) => l['type'] == 'chore_start'),
        isNotEmpty,
      );

      expect(await sim.info(), isNotEmpty);
      final route = await sim.routeLines();
      expect(InputReplay.parse(route!).seed, isNotNull);
      final dump = await sim.dump(out.path, notes: ['test']);
      expect(File('$dump/state.json').existsSync(), isTrue);
      final save = await sim.saveHere(out.path);
      expect(File('$save/route.jsonl').existsSync(), isTrue);

      final progress = <double>[];
      final r = await sim.fastForward(
        FastForwardTarget.parse('t:12'),
        onProgress: progress.add,
      );
      expect(r.reached, isTrue);
      await view.applyArrived(await sim.snapshot());
      expect(view.runtime.time, greaterThanOrEqualTo(12 - 1e-9));
      expect(await sim.eventsJson(), contains('chore_start'));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // A frame that changes the shown 3D scene holds its audio bridge and draw
  // answers until the player shows that scene's host (its load would
  // otherwise run under the scene's sounds).
  test(
    'a frame that shows another scene waits for present',
    () async {
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--audio=off',
        '--saves=off',
        '--seed=1',
      ]);
      final sim = await IsolateSim.spawn(a, log: (_) {});
      addTearDown(sim.close);
      final view = GameView(SliceIndex(_slice))..onInput = sim.post;
      view.apply(await sim.snapshot());
      sim.startAudio(null);
      // No host shown yet: the first frame shows the slice's scene.
      final first = await sim.frame(
        1 / 60,
        const DrawRequest(null, {}, predictShown: true),
        trace: true,
      );
      expect(first.after, isNull);
      expect(first.draw, isNull);
      final shown = DrawRequest(
        view.slice.sceneName,
        const {},
        predictShown: true,
      );
      final (after, draw) = await sim.present(shown, trace: true);
      expect(after.trace, isNotNull);
      view
        ..apply(first.core)
        ..applyDraw(draw);
      // Its host shown: frames carry everything again.
      final next = await sim.frame(1 / 60, shown);
      expect(next.after, isNotNull);
      expect(next.draw, isNotNull);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // A dead sim fails the requests it holds and every later one (perf spec
  // R5 C-f): the player shows the error instead of waiting forever.
  for (final exit in [false, true]) {
    test(
      exit
          ? 'a sim that exits fails its requests'
          : 'a sim crash fails its requests',
      () async {
        final a = PlayerArgs.parse([
          '--slice=$_slice',
          '--audio=off',
          '--saves=off',
          '--seed=1',
        ]);
        String? crashed;
        final sim = await IsolateSim.spawn(
          a,
          log: (_) {},
          onError: (m) => crashed = m,
        );
        addTearDown(sim.close);
        final view = GameView(SliceIndex(_slice))..onInput = sim.post;
        view.apply(await sim.snapshot());
        sim.startAudio(null);
        final req = DrawRequest(view.slice.sceneName, const {});
        view.apply((await sim.frame(1 / 60, req)).core);
        // A frame asked for ahead, as the pipelined player does.
        final ahead = sim.frame(1 / 60, req)..ignore();
        sim.debugCrash(exit: exit);
        Object? error;
        try {
          await ahead;
          // Frames until the crash lands (it may follow a frame or two).
          for (var i = 0; i < 300; i++) {
            await sim.frame(1 / 60, req);
          }
        } catch (e) {
          error = e;
        }
        expect(error, isA<StateError>());
        expect(
          crashed,
          exit ? 'the sim isolate exited' : contains('debug crash'),
        );
        await expectLater(sim.info(), throwsStateError);
      },
      skip: skip,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }

  // A crash that lands while the close request is out fails that request:
  // the close still ends quietly (the player's teardown doesn't await it).
  test(
    'a sim that crashes as it is closed still closes',
    () async {
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--audio=off',
        '--saves=off',
        '--seed=1',
      ]);
      final sim = await IsolateSim.spawn(a, log: (_) {});
      sim.debugCrash();
      // Blocks this isolate while the sim dies, so its error is queued but
      // not yet heard when the close goes out.
      sleep(const Duration(milliseconds: 500));
      await expectLater(sim.close(), completes);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
