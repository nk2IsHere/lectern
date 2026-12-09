@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/debug/dump.dart';
import 'package:mcsm_player/src/app/debug/fast_forward.dart';
import 'package:mcsm_player/src/app/debug/saves.dart';

final _slice =
    Platform.environment['MCSM_EP101_SLICE'] ??
    convertedSlice('ep101_male', season: 's1');

/// A run continued from a checkpoint on disk, saved
/// mid-way (its route to that moment), loads back from its store snapshot
/// to the same frame, time and agents.
void main() {
  test(
    'a debug save of a continued run loads back exactly',
    () async {
      final tmp = Directory.systemTemp.createTempSync('mcsm_saves');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final live = '${tmp.path}/live';
      // A checkpoint on disk: a new game's prologue autosave.
      final first = GameSession(
        _slice,
        timeSeed: fixedTimeSeed,
        store: UserStore(live),
      );
      bootRun(first, const {'kind': 'episode'});
      first.controls.focused = true;
      while (first.runtime.time < 5) {
        first.tick(1 / 30);
      }
      // The run: Continue, recorded with its start.
      final start = {
        'kind': 'continue',
        'store': snapshotStore(live, root: '${tmp.path}/snaps'),
      };
      const seed = 1000;
      late final GameSession a;
      a = GameSession(
        _slice,
        time: () => seed + a.clock.floor(),
        store: UserStore(live),
      );
      bootRun(a, start);
      final rec = InputRecorder(a, seed: seed, start: start);
      a.controls.focused = true;
      while (a.runtime.time < 12) {
        a.tick(1 / 60);
      }
      final save = writeDebugSave(
        Directory('${tmp.path}/runs/r1')..createSync(recursive: true),
        route: rec.toJsonLines(),
        t: a.runtime.time,
        frame: a.frame,
        scene: a.scenes.bottomScene?.name ?? '',
        slice: _slice,
      );
      // Load it: the start from the route, the snapshot read-only.
      final d = debugSaves('${tmp.path}/runs').single;
      expect(d.dir, save.path);
      final replay = InputReplay.file(d.route);
      expect(replay.start?['kind'], 'continue');
      late final GameSession b;
      b = GameSession(
        _slice,
        time: () => replay.seed + b.clock.floor(),
        store: UserStore(replay.start!['store']! as String, writable: false),
      );
      bootRun(b, replay.start!);
      final r = await fastForwardGame(
        b,
        FastForwardTarget.parse('t:${d.t}'),
        route: replay,
      );
      expect(r.reached, isTrue);
      expect(b.frame, a.frame);
      expect(b.runtime.time, closeTo(a.runtime.time, 1e-9));
      String agents(GameSession g) => jsonEncode(stateDump(g)['agents']);
      expect(agents(b), agents(a));
    },
    skip: (overlayGameFile(_slice, 'manifest.json') != null)
        ? false
        : 'no slice',
  );
}
