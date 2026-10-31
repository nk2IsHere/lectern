@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

import 'support/slice.dart';

/// The procedural look-ats in the game (REPORT-lookat §1.1, §2.4): the
/// WalkAnimator's `Eye Look-At Properties` callback (0x6df620) runs S1's
/// own GenerateLookAtTargets, and the solver aims from the world model.
void main() {
  test('the treehouse characters get obj_lookAt<Name>(Eyes) from S1\'s '
      'GenerateLookAtTargets at scene open, attached to their roots, and '
      'their look-ats solve', () {
    final s = GameSession(
      slicePath,
      log: (_) {},
      timeSeed: fixedTimeSeed,
      dt: 1 / 60,
    )..boot();
    while (s.scenes.findAgent('Jesse') == null && s.clock < 5) {
      s.tick();
    }
    for (final n in ['Jesse', 'Olivia', 'Reuben', 'Axel']) {
      final head = s.scenes.findAgent('obj_lookAt$n');
      final eyes = s.scenes.findAgent('obj_lookAt${n}Eyes');
      expect(head, isNotNull, reason: n);
      expect(eyes, isNotNull, reason: n);
      expect(eyes!.parent, same(head), reason: n);
    }
    // The sheep and the lights inherit module_walk_animator's empty handle:
    // no target (0x6df659–0x6df688).
    expect(s.scenes.findAgent('obj_lookAtSheep01'), isNull);
    // Attached to the character's root (AgentAttach(target, agent, false));
    // the base layer's <name>_lookAtBlocking already holds it at face
    // height, (0, 1.7979, 1.5) in the root frame (REPORT-lookat §1.2). The
    // world model the solver reads agrees with the agent's node.
    final olivia = s.scenes.findAgent('Olivia')!;
    final target = s.scenes.findAgent('obj_lookAtOlivia')!;
    expect(target.parent, same(olivia));
    final want = s.runtime.world
        .worldOf('Olivia')
        .transformed3(Vector3(0, 1.7979, 1.5));
    final got = s.runtime.world.worldOf('obj_lookAtOlivia').getTranslation();
    expect((got - want).length, lessThan(1e-3));
    final (wp, _) = target.world;
    expect((Vector3(wp.x, wp.y, wp.z) - got).length, lessThan(1e-4));
    while (s.clock < 3) {
      s.tick();
    }
    final la = s.runtime.debugLookAt;
    expect(la['Jesse']?.keys, containsAll([0, 2]));
    expect(la['Olivia']?.keys, containsAll([0, 2]));
    expect(la['Reuben']?.keys, contains(1));
  }, skip: sliceSkip);
}
