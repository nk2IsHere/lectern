@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart' show SliceAgent;
import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/enlighten/enlighten_dusters.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

/// The session's side of the duster pass (formats/s2/enlighten.md "The
/// duster pass"): a light's pass is due when it is first gathered, stays due
/// until the renderer dispatches it, and its result lights the solve from
/// the third update after the dispatch, also across a snapshot.
void main() {
  final roots =
      Platform.environment['MCSM_ENL_SLICES']?.split(':') ??
      [convertedSlicesDir('s2')];
  GameFile? cave = overlayGameFile(
    '${gameDir()}/s2',
    'enlighten/adv_caveWonders/manifest.json',
  );
  for (final r in roots) {
    final d = Directory(r);
    if (!d.existsSync()) continue;
    for (final s in d.listSync().whereType<Directory>()) {
      final e = '${s.path}/enlighten/adv_caveWonders';
      if (File('$e/manifest.json').existsSync()) {
        cave ??= GameFile.file('$e/manifest.json');
      }
    }
  }

  test(
    'a shadowed light\'s visibility arrives three updates after its pass',
    () {
      final s = EnlightenScene.open(cave!, threads: 2)!;
      final scene = GameScene('adv_caveWonders.scene', 0, []);
      final light = GameAgent(SliceAgent('light_P', 'agent', null, {}), scene);
      var d = EnlightenDusters();
      int energy() {
        final o = s.output(0);
        var e = 0;
        for (var i = 0; i < o.length ~/ 2; i += 4) {
          e += (o[i] + o[i + 1] + o[i + 2]) * o[i + 3];
        }
        return e;
      }

      // One update as the session runs it; returns system 0's energy.
      int frame() {
        s
          ..wait()
          ..clearLights()
          ..addPoint(-12.73, 14.53, 132.2, 1.5, 1.2, 0.9, radius: 15)
          ..commitLights();
        d
          ..committed.clear()
          ..committed.add(light)
          ..update(s);
        s
          ..begin()
          ..wait();
        return energy();
      }

      final lit = frame();
      expect(d.requests.toList(), [(0, light)]);
      d
        ..dispatched(light)
        ..deliver(light, 0, Uint8List(385 * 4), at: d.frame - 1);
      expect(d.requests, isEmpty);
      // Updates at + 1 and at + 2 still light every point.
      expect(frame(), greaterThanOrEqualTo(lit));
      final w = SnapWriter(SnapRegistry());
      d.snapWrite(w);
      final restored = EnlightenDusters()
        ..snapRead(SnapReader(SnapRegistry(), w.takeBytes()));
      expect(restored.frame, d.frame);
      d = restored; // the rest runs on the restored state
      final before = frame();
      expect(before, greaterThanOrEqualTo(lit));
      // At + 3 every point is hidden from the light: only the bounce of the
      // frames before is left, and it falls.
      expect(frame(), lessThan(before));
      s.dispose();
    },
    skip: cave == null ? 'needs a slice with adv_caveWonders' : false,
  );
}
