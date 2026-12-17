// The root step of the store against Controller.advance: every field of
// controllers that play, loop, pause at their end and fade, step for step.
import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

/// The fields of [c] that a snapshot writes, as text.
String _state(Controller c) =>
    '${c.time} ${c.length} ${c.timeScale} ${c.looping} ${c.endPause} '
    '${c.paused} ${c.ownContribution} ${c.active} ${c.playing} ${c.ended} '
    '${c.finished} ${c.fading}';

void main() {
  for (final float in [false, true]) {
    test('the root step is Controller.advance, float $float', () async {
      final store = ChorePoses();
      final rng = math.Random(7);
      final bound = <Controller>[], free = <Controller>[];
      for (var i = 0; i < 200; i++) {
        final length = [0.0, 0.00005, 0.5, 2.0, 3.7][i % 5];
        final looping = i % 3 == 0, endPause = i % 7 == 0;
        for (final list in [bound, free]) {
          final c = Controller(
            length: length,
            looping: looping,
            endPause: endPause,
          )..timeScale = [1.0, 0.5, -1.0, 2.0][i % 4];
          c.play();
          if (i % 4 == 1) c.fadeIn(0.3 + (i % 5) * 0.1, eased: i % 8 == 1);
          if (i % 6 == 2) c.fadeTo(0.4, 0.5, pauseAtEnd: i % 12 == 2);
          list.add(c);
        }
      }
      for (final c in bound) {
        c.bindRoot(store, store.spawnRoot());
      }
      var taken = 0;
      for (var step = 0; step < 120; step++) {
        final dt = 1 / 30 + rng.nextDouble() * 0.01;
        if (step == 40) {
          for (var i = 0; i < 200; i += 9) {
            bound[i].fadeOut(0.4, eased: i % 2 == 0);
            free[i].fadeOut(0.4, eased: i % 2 == 0);
          }
        }
        for (final c in bound) {
          store.tables.rootClock.setScene(c.rootRow, c.sceneScale);
        }
        store.runRoots(dt, float);
        for (var i = 0; i < 200; i++) {
          if (store.takeRoot(bound[i].rootRow)) {
            taken++;
          } else {
            bound[i].advance(dt, float);
          }
          free[i].advance(dt, float);
          expect(_state(bound[i]), _state(free[i]), reason: '$i at $step');
        }
      }
      expect(taken, greaterThan(20000));
      for (final c in bound) {
        c.unbindRoot();
      }
      await store.close();
    });
  }
}
