import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  // Minecraft2.exe mixes a skeleton that did not draw last frame only in
  // the render step that finds it in view (formats/s2/frame.md "Skeletons
  // mix only for drawn agents"); the replica takes a pose when its map
  // changes, so that frame's pose must be a map of its own.
  test('a held skeleton mixed in the render step gets a pose map the last '
      'frame did not hold, with this frame\'s values', () {
    fx
      ..clip('walk', keys: [(0, 0), (4, 4)])
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('walk', 25)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine()..play('c.chore');
    e.advance(1 / 30);
    final first = e.evaluatePoses(e.evaluateValues());
    final last = first['Jesse']!.pose;
    final lastHead = last['head']!.translation.x;
    e
      ..mixesFirst = ((_) => false)
      ..advance(1);
    final states = Map.of(e.evaluatePoses(e.evaluateValues()));
    expect(states['Jesse']!.pose['head']!.translation.x, lastHead);
    e.mixHeld(states, (_) => true);
    expect(e.heldMixed, ['Jesse']);
    final pose = states['Jesse']!.pose;
    expect(identical(pose, last), isFalse);
    expect(pose['head']!.translation.x, greaterThan(lastHead + 0.9));
  });
}
