@Tags(['slicedata'])
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A drawn agent that shares another agent's skeleton (`Render Share
/// Skeleton With Agent`) mixes that skeleton, also while its source is out
/// of view: in the Ep201 recap's crowd shot BeaconPerson24 is drawn with
/// BeaconPerson12's skeleton, which plays the slowed handshake off screen,
/// and Minecraft2.exe shows BeaconPerson24 moving through it
/// (formats/s2/frame.md "Skeletons mix only for drawn agents").
void main() {
  final slice =
      Platform.environment['MCSM_S2_EP201_SLICE'] ??
      convertedSlice('ep201_male', season: 's2');
  final skip = !(overlayGameFile(slice, 'manifest.json') != null)
      ? 'no Ep201 slice at $slice'
      : false;

  test('an off-screen share source mixes for its drawn sharer', () {
    final g = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..bootDebugEntry('Minecraft201', 'PreviouslyOnMC201', null);
    double? choreTime() {
      for (final c in g.runtime.engine.playing) {
        if (c.data.name.contains('cs_Enter_16')) return c.controller.time;
      }
      return null;
    }

    // An upper arm joint the handshake turns (its symbol).
    const joint = '4fd696559c243018';
    final rotations = <List<double>>[];
    for (var i = 0; i < 20000 && rotations.length < 2; i++) {
      g.tick();
      final t = choreTime();
      if (t == null) continue;
      if ((rotations.isEmpty && t >= 45) ||
          (rotations.length == 1 && t >= 47)) {
        final drawn = g.drawnAgents!;
        expect(drawn.drawnLast('BeaconPerson12'), isFalse);
        expect(drawn.drawnLast('BeaconPerson24'), isTrue);
        final q = g.runtime.world.pose('BeaconPerson12')![joint]!.rotation;
        rotations.add([q.x, q.y, q.z, q.w]);
      }
    }
    expect(rotations, hasLength(2));
    final (a, b) = (rotations[0], rotations[1]);
    final dot = (a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]).abs();
    final degrees = 2 * math.acos(math.min(1, dot)) * 180 / math.pi;
    expect(degrees, greaterThan(5));
  }, skip: skip);
}
