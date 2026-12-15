@Tags(['slicedata'])
library;

// The player's sim: a SimHost stepped as Session steps it —
// tick, the view's apply, the bridge, the draw answers — keeps the player's
// GameView a mirror of the game, and the view's reads reach the game as
// touches (one isolate).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/sim/sim_client.dart';
import 'package:mcsm_player/src/sim/sim_host.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = (overlayGameFile(_slice, 'manifest.json') != null)
      ? false
      : 'no slice at $_slice';

  test(
    'an inline sim keeps the view a mirror through the treehouse '
    'opening (0–20 s)',
    () {
      final out = Directory.systemTemp.createTempSync('sim_host');
      addTearDown(() => out.deleteSync(recursive: true));
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--capture=${out.path}',
        '--audio=off',
      ]);
      final host = SimHost.open(a, log: (_) {});
      final sim = InlineSim(host);
      final view =
          GameView(
              SliceIndex(_slice),
              log: sim.sharedLog,
              store: SimStoreReader(),
            )
            ..onInput = sim.post
            ..liveText = host.liveText;
      view.apply(sim.snapshot());
      sim.startAudio(null);
      for (var i = 0; i < 1200; i++) {
        view.apply(sim.tick(1 / 60));
        sim.after();
        view.applyDraw(
          sim.draw(DrawRequest(view.slice.sceneName, const {}, texts: false)),
        );
        // The player reads the shown camera's agent's properties.
        if (view.shownCamera case final c?) view.runtime.properties(c.agent);
        if (i % 120 == 0) {
          expect(mirrorDiff(host.game, view), isEmpty, reason: 'frame $i');
        }
      }
      expect(view.shownCamera, isNotNull);
      expect(view.runtime.time, closeTo(20, 1e-6));
      // A read of an agent the game never viewed makes the game's view too
      // (the read's side effect in one isolate).
      final viewed = host.game.runtime.propertyAgents.toSet();
      final fresh = host.game.scenes.liveAgents
          .map((a) => a.name)
          .firstWhere((n) => !viewed.contains(n));
      view.runtime.properties(fresh);
      expect(host.game.runtime.propertyAgents, contains(fresh));
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'a real-time run that the main menu started without Enable Developer '
    'Options records no route; a developer\'s run records one',
    () {
      SimHost open(List<String> more) => SimHost.open(
        PlayerArgs.parse([
          '--slice=$_slice',
          '--audio=off',
          '--saves=off',
          '--snapshots=off',
          ...more,
        ]),
        log: (_) {},
      );
      final menu = open(['--menu']);
      expect(menu.recorder, isNull);
      menu.close();
      final developer = open(const []);
      expect(developer.recorder, isNotNull);
      developer.close();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
