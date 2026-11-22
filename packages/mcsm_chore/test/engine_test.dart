import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  test('two animations on one agent: the higher priority pose wins', () {
    fx
      ..clip('low', x: 1)
      ..clip('high', x: 2)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('low', 25), anm('high', 85)],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final s = playTo(engine(), 'c.chore', 1);
    expect(s['Jesse']!.pose['head']!.translation.x, 2);
  });

  // A chore played after the frame's chore update (a WalkAnimator idle a
  // key callback starts) has not updated its resources when the poses mix;
  // they add nothing that frame, not their controllers' defaults
  // (contribution 1) [ORACLE ep107 BadlandsTownExcavatedDawn].
  test('a chore played between the values and the poses pass adds no pose '
      'until its first update', () {
    fx
      ..clip('base', x: 0.5)
      ..clip('low', x: 1)
      ..chore(
        'base.chore',
        chore(
          'base.chore',
          4,
          [anm('base', 25)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('low', 25)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    playTo(e, 'base.chore', 0.1);
    e.advance(1 / 30);
    final values = e.evaluateValues();
    e.play('c.chore', priority: 200);
    final s = e.evaluatePoses(values);
    expect(s['Jesse']!.pose['head']!.translation.x, 0.5);
    e.advance(1 / 30);
    expect(e.evaluate()['Jesse']!.pose['head']!.translation.x, 1);
  });

  test('the frame after a chore ends, its layer drops and the uncovered '
      'joints hold their last value (SklNode::Update: w = 0 holds)', () {
    fx
      ..clip('a', x: 3)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          1,
          [anm('a', 50)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    expect(playTo(e, 'c.chore', 0.5)['Jesse']!.pose['head']!.translation.x, 3);
    e.advance(1); // past the end: ended, not yet stopped
    expect(e.evaluate()['Jesse']!.pose['head']!.translation.x, 3);
    e.advance(1 / 30); // the next update stops it
    final held = e.evaluate()['Jesse']!;
    expect(held.pose['head']!.translation.x, 3);
    expect(held.absolutePose['head']!.translation.x, 3);
  });

  test('a forgotten agent (destroyed) starts again from rest', () {
    fx
      ..clip('a', x: 3)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          1,
          [anm('a', 50)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    playTo(e, 'c.chore', 0.5);
    e
      ..advance(1)
      ..advance(1 / 30)
      ..forgetAgent('JESSE');
    // Its mixer went with it: no state until a chore drives the name again.
    expect(e.evaluate().containsKey('Jesse'), isFalse);
  });

  test('a forgotten name in another case is not finished beside the new '
      'agent', () {
    fx
      ..clip('a', x: 3)
      ..chore(
        'old.chore',
        chore(
          'old.chore',
          1,
          [anm('a', 50)],
          [
            ('JESSE', [0]),
          ],
        ),
      )
      ..chore(
        'new.chore',
        chore(
          'new.chore',
          4,
          [anm('a', 50)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    playTo(e, 'old.chore', 0.5);
    e
      ..advance(1)
      ..advance(1 / 30)
      ..evaluate()
      ..forgetAgent('JESSE');
    final states = playTo(e, 'new.chore', 0.5);
    expect(states.keys.where((k) => k.toLowerCase() == 'jesse'), ['Jesse']);
  });

  test('a partly covered joint blends from its last value, not the rest', () {
    fx
      ..clip('a', x: 3)
      ..clip('b', x: 1)
      ..chore(
        'a.chore',
        chore(
          'a.chore',
          1,
          [anm('a', 50)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'b.chore',
        chore(
          'b.chore',
          4,
          [anm('b', 50)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    playTo(e, 'a.chore', 0.5);
    e
      ..advance(1)
      ..advance(1 / 30)
      ..evaluate(); // a's layer gone: head holds x = 3
    final c = e.play('b.chore', priority: 100);
    e.advance(1 / 30); // the play frame
    c.ownContribution = 0.5;
    e.advance(1 / 30);
    // 3 + (1 − 3)·0.5
    expect(
      e.evaluate()['Jesse']!.pose['head']!.translation.x,
      closeTo(2, 1e-6),
    );
  });

  test('chore priority beats resource priority across chores', () {
    fx
      ..clip('a', x: 1)
      ..clip('b', x: 2)
      ..chore(
        'a.chore',
        chore(
          'a.chore',
          4,
          [anm('a', 99)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'b.chore',
        chore(
          'b.chore',
          4,
          [anm('b', 1)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine()
      ..play('a.chore', priority: 100)
      ..play('b.chore', priority: 200)
      ..advance(0)
      ..advance(0.5);
    expect(e.evaluate()['Jesse']!.pose['head']!.translation.x, 2);
  });

  test('a nested chore competes at its resource priority', () {
    fx
      ..clip('under', x: 1)
      ..clip('inner', x: 5)
      ..chore(
        'inner.chore',
        chore(
          'inner.chore',
          4,
          [anm('inner', 1)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('under', 50),
            resource(
              file: 'inner.chore',
              typeCrc: TypeCrc.chore,
              resLength: 4,
              priority: 90,
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    expect(
      playTo(engine(), 'c.chore', 1)['Jesse']!.pose['head']!.translation.x,
      5,
    );
  });

  test('resource groups mask joints: AG_Face only moves the head', () {
    fx
      ..clip('base', x: 1)
      ..clip('face', x: 7)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('base', 10),
            anm('face', 90, groups: {'AG_Face': 1}),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final p = playTo(engine(), 'c.chore', 1)['Jesse']!.pose;
    expect((p['root']!.translation.x, p['head']!.translation.x), (1.0, 7.0));
  });

  test('a contribution fade blends with the layer below', () {
    fx
      ..clip('low', x: 0)
      ..clip('high', x: 4)
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('low', 10),
            anm('high', 90, contribution: [sample(0, 0.25)]),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    expect(
      playTo(engine(), 'c.chore', 1)['Jesse']!.pose['head']!.translation.x,
      closeTo(1, 1e-6),
    );
  });
}
