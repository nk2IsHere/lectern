@Tags(['slicedata'])
library;

// A replayed route's window changes reach the player's renderer: while the
// route replays, the draw answer names the recorded window's screen (the
// size the recorded run rendered at), and once it has run out, none.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/launch/args.dart';
import 'package:mcsm_player/src/sim/sim_client.dart';
import 'package:mcsm_player/src/sim/sim_host.dart';

final _slice =
    Platform.environment['MCSM_SLICE'] ??
    convertedSlice('adv_forestTreehouse', season: 's1');

void main() {
  final skip = (overlayGameFile(_slice, 'manifest.json') != null)
      ? false
      : 'no slice at $_slice';

  test('a replay draws at the recorded window sizes, then at its own', () {
    final out = Directory.systemTemp.createTempSync('route_window');
    addTearDown(() => out.deleteSync(recursive: true));
    // The F1 panel docked at frame 4 and undocked at frame 8; the route's
    // last frame is 11.
    final route = File('${out.path}/route.jsonl')
      ..writeAsStringSync(
        [
          {
            'mcsmRoute': 1,
            'seed': 1793318400,
            'window': [1920, 1080],
          },
          for (var i = 0; i < 12; i++)
            {
              'dt': 1 / 60,
              if (i == 0) 'window': [3600, 2074],
              if (i == 4) 'window': [2828, 2074],
              if (i == 8) 'window': [3600, 2074],
            },
        ].map(jsonEncode).join('\n'),
      );
    final a = PlayerArgs.parse([
      '--slice=$_slice',
      '--capture=${out.path}/cap',
      '--audio=off',
      '--route=${route.path}',
    ]);
    final host = SimHost.open(a, log: (_) {});
    final sim = InlineSim(host);
    final sizes = <(int, int)>[];
    for (var i = 0; i < 13; i++) {
      sim.tick(1 / 60);
      sim.after();
      final d = sim.draw(DrawRequest(null, const {}, texts: false));
      sizes.add((d.routeScreenWidth, d.routeScreenHeight));
      final g = host.game.display;
      if (i < 11) {
        expect(sizes.last, (g.renderWidth, g.renderHeight), reason: 'frame $i');
      }
    }
    final wide = sizes[0], docked = sizes[4];
    expect(wide.$1, greaterThan(docked.$1));
    expect(sizes.sublist(0, 4), everyElement(wide));
    expect(sizes.sublist(4, 8), everyElement(docked));
    expect(sizes.sublist(8, 11), everyElement(wide));
    // The route has run out: the window's own size again.
    expect(sizes.sublist(11), everyElement((0, 0)));
  }, skip: skip);
}
