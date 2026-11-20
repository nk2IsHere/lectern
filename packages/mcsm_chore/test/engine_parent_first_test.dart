import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  // Minecraft2.exe updates an object's attached parents' skeletons before
  // its own (formats/s2/frame.md "Skeletons mix only for drawn agents"):
  // the poses pass mixes the agent another hangs from first and hands its
  // pose over, so the attached agent's look-at measures from this frame's
  // parent. Horse shares Jesse's skeleton; Jesse rides it.
  void ride() {
    fx
      ..json('manifest.json', {
        'agents': [
          {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
          {'name': 'Jesse', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
          {'name': 'Horse', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
        ],
      })
      ..clip('walk', keys: [(0, 0), (4, 4)])
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('walk', 25)],
          [
            ('Jesse', [0]),
            ('Horse', [0]),
          ],
        ),
      );
  }

  test('a parent of an attached agent is mixed first and handed over once, '
      'with this frame\'s pose', () {
    ride();
    final handed = <(String, double)>[];
    final e = engine()
      ..attachedParent = ((a) => a == 'Jesse' ? 'horse' : null)
      ..onParentPosed = ((a, s) {
        handed.add((a, s.pose['head']!.translation.x));
      })
      ..play('c.chore');
    e.advance(1 / 30);
    e.evaluatePoses(e.evaluateValues());
    handed.clear();
    e.advance(1);
    final states = e.evaluatePoses(e.evaluateValues());
    final x = states['Horse']!.pose['head']!.translation.x;
    expect(handed, [('Horse', x)]);
    expect(x, greaterThan(0.9));
    expect(states['Jesse']!.pose['head']!.translation.x, x);
  });

  test('without attachments nothing is handed over', () {
    ride();
    final handed = <String>[];
    final e = engine()
      ..attachedParent = ((_) => null)
      ..onParentPosed = ((a, _) {
        handed.add(a);
      })
      ..play('c.chore');
    e.advance(1 / 30);
    e.evaluatePoses(e.evaluateValues());
    e.advance(1);
    e.evaluatePoses(e.evaluateValues());
    expect(handed, isEmpty);
  });
}
