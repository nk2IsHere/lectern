@Tags(['slicedata'])
library;

// The player's sim on an S2 slice: a SimHost stepped as the player's
// Session steps it (tick, the view's apply, the audio bridge into the
// native mixer, the draw answers) replays a treasure-room branch route from
// its debug start to the scene's end, with the replica a mirror of the game
// and S2's Lua profile, chore rules and FMOD 1.09 mix underneath; what the
// renderer draws from is the draw frame this hands over.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_chore/mcsm_chore.dart' show EngineRules;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart' show LuaProfile;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/sim/isolate_sim.dart';
import 'package:mcsm_player/src/sim/sim_client.dart';
import 'package:mcsm_player/src/sim/sim_host.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;

final _slice =
    Platform.environment['MCSM_S2_SLICE'] ??
    convertedSlice('adv_orderHallTreasureRoom201', season: 's2');

/// `$MCSM_S2_ROUTE`, else the treasure room's first reference branch,
/// mcsm_game's fixture `test/fixtures/treasure_room`, unzipped into [tmp] for
/// the player's `--route`.
String _routeIn(Directory tmp) {
  if (Platform.environment['MCSM_S2_ROUTE'] case final r?) return r;
  final gz = File(
    '${mcsmRepo()}/packages/mcsm_game/test/fixtures/treasure_room/'
    'branch-1_route.jsonl.gz',
  );
  return (File(
    '${tmp.path}/route.jsonl',
  )..writeAsBytesSync(gzip.decode(gz.readAsBytesSync()))).path;
}

void main() {
  final skip = !(overlayGameFile(_slice, 'manifest.json') != null)
      ? 'no S2 slice at $_slice'
      : false;
  final tmp = Directory.systemTemp.createTempSync('mcsm_route');
  tearDownAll(() => tmp.deleteSync(recursive: true));
  final route = _routeIn(tmp);

  test(
    'an S2 slice plays its branch route to the scene\'s end in the player\'s '
    'sim, the view a mirror and the native mixer rendering',
    () {
      final out = Directory.systemTemp.createTempSync('s2_sim_host');
      addTearDown(() => out.deleteSync(recursive: true));
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--route=$route',
        '--capture=${out.path}',
        '--audio=on',
        '--saves=off',
      ]);
      final host = SimHost.open(a, log: (_) {});
      final game = host.game;
      expect(game.season, GameSeason.byName('s2'));
      expect(game.season.luaProfile, LuaProfile.minecraft2);
      expect(game.runtime.engine.rules, same(EngineRules.minecraft2));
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
      var frames = 0, shown = 0;
      while (game.sliceEnded == null && host.replaying) {
        view.apply(sim.tick(1 / 60));
        sim.after();
        view.applyDraw(
          sim.draw(DrawRequest(view.slice.sceneName, const {}, texts: false)),
        );
        if (view.shownCamera case final c?) {
          view.runtime.properties(c.agent);
          shown++;
        }
        if (++frames % 600 == 0) {
          expect(mirrorDiff(game, view), isEmpty, reason: 'frame $frames');
        }
      }
      expect(game.sliceEnded, 'adv_beaconTown.scene');
      // A camera shows on every frame but the first (the scene opens in
      // it) and the last (the slice's end closes it).
      expect(shown, frames - 2);
      host.close();
      // The capture's mix, through the native mixer's FMOD 1.09 paths, is
      // not silent.
      final wav = File('${out.path}/audio.wav').readAsBytesSync();
      final pcm = Int16List.sublistView(
        Uint8List.fromList(wav.sublist(44, wav.length & ~1)),
      );
      expect(pcm.any((s) => s.abs() > 1000), isTrue);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test(
    'the sim on its own isolate replays the route\'s first choice and the '
    'replica follows it',
    () async {
      final a = PlayerArgs.parse([
        '--slice=$_slice',
        '--route=$route',
        '--audio=off',
        '--saves=off',
      ]);
      final sim = await IsolateSim.spawn(a, log: (_) {});
      addTearDown(sim.close);
      final view = GameView(SliceIndex(_slice))..onInput = sim.post;
      view.apply(await sim.snapshot());
      sim.startAudio(null);
      // Past the first choice's click (about 34 s into the route).
      for (var i = 0; i < 1200; i++) {
        final f = await sim.frame(
          1 / 60,
          DrawRequest(view.slice.sceneName, const {}),
        );
        view
          ..apply(f.core)
          ..applyDraw(f.draw!);
        if (view.shownCamera case final c?) view.runtime.properties(c.agent);
      }
      expect(view.runtime.time, greaterThan(39.9));
      expect(view.shownCamera, isNotNull);
      expect(
        view.runtime.log.lines.where((l) => l['type'] == 'choice'),
        isNotEmpty,
      );
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
