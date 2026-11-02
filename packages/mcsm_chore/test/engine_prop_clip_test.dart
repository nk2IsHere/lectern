import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  group('prop clips (skeleton-less agents, REPORT-attachments §7)', () {
    void propClip() => fx.json('animations/_props/swing.json', {
      'source': 'swing',
      'length': 1.0,
      'values': [
        {
          'name': 'Runtime: Visible',
          'kind': 'property',
          'type': 'KeyframedValue<bool>',
          'flags': 0x05000000,
          'value': kv('bool', 'Runtime: Visible', [
            sample(0, true, 1),
            sample(0.5, false, 1),
          ]),
        },
        {
          'name': 'absoluteNode',
          'kind': 'mover',
          'type': 'KeyframedValue<Transform>',
          'flags': 0x04000000,
          'value': kv('Transform', 'absoluteNode', [
            sample(0, {
              'mRot': [0.0, 0.0, 0.0, 1.0],
              'mTrans': [1.0, 2.0, 3.0],
            }, 1),
          ], flags: 0x04000000),
        },
      ],
    });
    void choreOn({bool attached = false}) => fx.chore(
      'c.chore',
      chore(
        'c.chore',
        1,
        [
          resource(
            file: 'swing.anm',
            typeCrc: TypeCrc.animation,
            resLength: 1,
            values: [
              kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
            ],
          ),
        ],
        [
          ('Reuben', [0]),
        ],
        attachments: {
          if (attached)
            'Reuben': attachment(
              to: 'Jesse',
              node: 'head',
              preserveWorldPos: false,
              leaveAttached: true,
            ),
        },
      ),
    );

    test('their properties reach the agent', () {
      propClip();
      choreOn();
      final e = engine();
      expect(
        playTo(e, 'c.chore', 0.25)['Reuben']!.properties['Runtime: Visible'],
        true,
      );
      e.advance(0.5);
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], false);
    });

    test('a non-additive prop-clip mover enters as absolute, attached or '
        'not (no targeted-blocking frame here; REPORT-blocking-movers §1)', () {
      propClip();
      choreOn();
      final free = engine();
      expect(
        playTo(free, 'c.chore', 0.25)['Reuben']!.mover!.translation.storage,
        [1.0, 2.0, 3.0],
      );
      expect(
        free.problems.where((p) => p.startsWith('non-additive clip mover')),
        isEmpty,
      );
      choreOn(attached: true);
      final held = engine();
      final m = playTo(held, 'c.chore', 0.25)['Reuben']!.mover!;
      expect(m.translation.storage, [1.0, 2.0, 3.0]);
    });
  });
}
