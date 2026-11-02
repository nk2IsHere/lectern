import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  test('a property track: Runtime: Visible false from 1 s', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [
          resource(
            resName: '3333333333333333',
            agentResource: true,
            flags: 0x8,
            priority: 100000,
            values: [
              kv('bool', 'Runtime: Visible', [
                sample(0, true, 1),
                sample(1, false, 1),
              ]),
            ],
          ),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final e = engine();
    expect(
      playTo(e, 'c.chore', 0.5)['Reuben']!.properties['Runtime: Visible'],
      true,
    );
    e.advance(1);
    expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], false);
  });

  test('transient values (flag 0x100000) mix apart and come out apart', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [
          resource(
            resName: '3333333333333333',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('bool', 'Runtime: Visible', [
                sample(0, false, 1),
              ], flags: 0x05100000),
            ],
          ),
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('bool', 'Runtime: Visible', [sample(0, true, 1)]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
          ('Reuben', [1]),
        ],
      ),
    );
    final s = playTo(engine(), 'c.chore', 0.5);
    expect(s['Jesse']!.transientProperties['Runtime: Visible'], false);
    expect(s['Jesse']!.properties.containsKey('Runtime: Visible'), isFalse);
    expect(s['Reuben']!.properties['Runtime: Visible'], true);
    expect(s['Reuben']!.transientProperties, isEmpty);
  });

  group('values route by kind (mFlags top byte)', () {
    test(
      'kind-7 absoluteNode on an animation never moves the agent (0x7dfa8d)',
      () {
        fx
          ..clip('a', x: 1)
          ..chore(
            'c.chore',
            chore(
              'c.chore',
              4,
              [
                resource(
                  file: 'a.anm',
                  typeCrc: TypeCrc.animation,
                  resLength: 4,
                  values: [
                    kv('Transform', 'absoluteNode', [
                      sample(0, trs(9, 9, 9)),
                    ], flags: 0x7090000),
                  ],
                ),
              ],
              [
                ('Jesse', [0]),
              ],
            ),
          );
        expect(playTo(engine(), 'c.chore', 0.5)['Jesse']!.mover, isNull);
      },
    );

    test('a disabled value (flag 0x1) is parked (0x6b3710)', () {
      fx.chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            resource(
              resName: '3333333333333333',
              agentResource: true,
              flags: 0x8,
              priority: 100000,
              values: [
                kv('bool', 'Runtime: Visible', [
                  sample(0, false, 1),
                ], flags: 0x5080001),
              ],
            ),
          ],
          [
            ('Reuben', [0]),
          ],
        ),
      );
      expect(
        playTo(engine(), 'c.chore', 0.5)['Reuben']?.properties ?? const {},
        isEmpty,
      );
    });

    test('audio parameters stay on the resource, not the agent', () {
      fx.chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 1,
              blocks: [(0, 1)],
              values: [
                kv('float', 'contribution', [sample(0, 1.0)]),
                kv('float', 'pAN', [sample(0, 0.25)], flags: 0x21000000),
              ],
            ),
          ],
          [
            ('Jesse', [0]),
          ],
        ),
      );
      final e = engine();
      final starts = <ChoreEvent>[];
      e.events.listen(starts.add);
      final s = playTo(e, 'c.chore', 0.5);
      expect(s['Jesse']?.properties ?? const {}, isNot(contains('pAN')));
      final b = starts.single.binding;
      expect(b.resource.controls['pAN']!.floats!.evalFloat(b.time), 0.25);
    });
  });

  test('a chore the slice lacks is an error naming it', () {
    expect(() => engine().play('nope.chore'), throwsA(isA<ArgumentError>()));
  });

  test('colour values blend per component (KeyframedValue<Color>, the float '
      'rules per channel)', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        1,
        [
          resource(
            resName: '3333333333333333',
            agentResource: true,
            flags: 0x8,
            priority: 100,
            values: [
              kv('Color', 'Text Background Color', [
                sample(0, [0.0, 0.0, 0.0, 1.0], 2),
                sample(1, [1.0, 0.5, 0.0, 0.0], 2),
              ]),
            ],
          ),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final e = engine()..play('c.chore');
    e.advance(1 / 30); // the play frame
    e.evaluate();
    e.advance(0.5);
    final c =
        e.evaluate()['Reuben']!.properties['Text Background Color'] as List;
    expect(c, [
      closeTo(0.5, 1e-6),
      closeTo(0.25, 1e-6),
      0.0,
      closeTo(0.5, 1e-6),
    ]);
  });

  test('Vector3 values interpolate per component (KeyframedValue<Vector3>: '
      'Render Axis Scale, as the exe reads it)', () {
    fx.chore(
      'v.chore',
      chore(
        'v.chore',
        1,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x8,
            priority: 100,
            values: [
              kv('Vector3', 'Render Axis Scale', [
                sample(0, [2.0, 2.0, 2.0], 2),
                sample(1, [1.0, 1.0, 1.0], 2),
              ]),
            ],
          ),
        ],
        [
          ('Reuben', [0]),
        ],
      ),
    );
    final e = engine()..play('v.chore');
    e.advance(1 / 30); // the play frame
    e.evaluate();
    e.advance(0.25);
    final s = e.evaluate()['Reuben']!.properties['Render Axis Scale'] as List;
    expect(s, [for (var i = 0; i < 3; i++) closeTo(1.75, 1e-6)]);
  });

  test('two colour layers at equal priority blend by their contributions', () {
    Map<String, Object?> layer(String res, List<double> v) => resource(
      resName: res,
      agentResource: true,
      flags: 0x8,
      priority: 100,
      values: [
        kv('Color', 'Text Background Color', [sample(0, v, 1)]),
      ],
    );
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        1,
        [
          layer('3333333333333333', [1.0, 0.0, 0.0, 1.0]),
          layer('4444444444444444', [0.0, 1.0, 0.0, 0.0]),
        ],
        [
          ('Reuben', [0, 1]),
        ],
      ),
    );
    final e = engine()..play('c.chore');
    e.advance(1 / 30); // the play frame
    final c =
        e.evaluate()['Reuben']!.properties['Text Background Color'] as List;
    expect(c, [
      closeTo(0.5, 1e-6),
      closeTo(0.5, 1e-6),
      0.0,
      closeTo(0.5, 1e-6),
    ]);
  });
}
