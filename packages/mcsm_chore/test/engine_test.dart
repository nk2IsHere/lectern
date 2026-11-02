import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'package:mcsm_chore/testing.dart';

void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  Map<String, Object?> anm(
    String clip,
    int priority, {
    Map<String, double> groups = const {},
    List<Map<String, Object?>> contribution = const [],
  }) => resource(
    file: '$clip.anm',
    typeCrc: TypeCrc.animation,
    resLength: 4,
    priority: priority,
    groups: [for (final e in groups.entries) (e.key, e.value)],
    values: [
      kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
      if (contribution.isNotEmpty) kv('float', 'contribution', contribution),
    ],
  );

  ChoreEngine engine() => ChoreEngine(SliceIndex(fx.path));

  /// Plays [chore] and steps to [t] in 1/30 s frames (the play frame shows 0).
  Map<String, AgentState> playTo(
    ChoreEngine e,
    String chore,
    double t, {
    int priority = 100,
  }) {
    e.play(chore, priority: priority);
    e.advance(1 / 30); // the play frame
    var state = e.evaluate();
    var now = 0.0;
    while (now < t - 1e-9) {
      final dt = (t - now).clamp(0.0, 1 / 30);
      e.advance(dt);
      now += dt;
      state = e.evaluate();
    }
    return state;
  }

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

  // ORACLE 2026-11-02 (ep107d, Ep107 Town Excavated Dawn): a chore played
  // after the frame's chore update (a WalkAnimator idle a key callback
  // starts) has not updated its resources when the poses mix; they add
  // nothing that frame, not their controllers' defaults (contribution 1).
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

  test('the frame after a chore ends, its layer drops and the uncovered '
      'joints hold their last value (SklNode::Update 0x68cf70: w = 0 holds; '
      'REPORT-property-restore Q6b)', () {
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
    expect(e.evaluate()['Jesse']!.pose['head']!.translation.x, 0);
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

  test('a blocking track drives the agent mover', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x10,
            priority: 100000,
            values: [
              kv('Transform', 'absoluteNode', [
                sample(0, {
                  r'$type': 'Transform',
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [1.0, 2.0, 3.0],
                }),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    expect(playTo(engine(), 'c.chore', 0.5)['Jesse']!.mover!.translation.z, 3);
  });

  // Mover::AddController (0x7da840, 0x7da99a–0x7da9b4): an absoluteNode
  // value with flag 0x100000 (transient) goes to the Mover's mixer +0x74,
  // mixed on top of the anchor for the frame only (0x7daf10 step 4); others
  // to +0x70 (the persistent anchor).
  test('a transient absoluteNode (flag 0x100000) is the transient mover, '
      'mixed apart from the persistent one', () {
    Map<String, Object?> t(List<double> at) => {
      r'$type': 'Transform',
      'mRot': [0.0, 0.0, 0.0, 1.0],
      'mTrans': at,
    };
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x10,
            priority: 100000,
            values: [
              kv('Transform', 'absoluteNode', [
                sample(0, t([1.0, 2.0, 3.0])),
              ], flags: 0x4100100),
            ],
          ),
          resource(
            resName: '5555555555555555',
            agentResource: true,
            flags: 0x10,
            priority: 100000,
            values: [
              kv('Transform', 'absoluteNode', [
                sample(0, t([7.0, 0.0, 0.0])),
              ], flags: 0x4080100),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
          ('Reuben', [0, 1]),
        ],
      ),
    );
    final s = playTo(engine(), 'c.chore', 0.5);
    final j = s['Jesse']!;
    expect(j.mover, isNull);
    expect(j.moverTransient!.translation.storage, [1.0, 2.0, 3.0]);
    expect(j.moverTransientWeight, 1);
    final r = s['Reuben']!;
    expect(r.mover!.translation.storage, [7.0, 0.0, 0.0]);
    expect(r.moverTransient!.translation.storage, [1.0, 2.0, 3.0]);
  });

  // REPORT-compressed-path-blocking §6.1: resource mFlags & 1 drops the
  // control animation's kind-4 values too (0x569bc7), as it does clips'.
  test('a blocking track on a resource with mFlags & 1 moves nothing', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x11,
            priority: 100000,
            values: [
              kv('Transform', 'absoluteNode', [
                sample(0, {
                  r'$type': 'Transform',
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [1.0, 2.0, 3.0],
                }),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    expect(playTo(engine(), 'c.chore', 0.5)['Jesse']?.mover, isNull);
  });

  test('voice and sound resources start and end as events', () {
    fx
      ..clip(
        '7',
        x: 0,
        sidecar: {
          'values': [
            {
              'name': 'adabdb16901a7989',
              'kind': 'property',
              'value': kv('String', 'adabdb16901a7989', [
                sample(0, 'AA', 1),
                sample(0.5, 'MM', 1),
              ]),
            },
          ],
        },
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            resource(
              resName: 'bbbb000000000007',
              typeCrc: TypeCrc.languageRes,
              resLength: 2,
              values: [
                kv('float', 'Time', [sample(1, 0.0), sample(3, 1.0)]),
                kv('float', 'contribution', [
                  sample(1, 0.0),
                  sample(1, 1.0),
                  sample(3, 1.0),
                  sample(3, 0.0),
                ]),
              ],
            ),
            resource(
              resName: 'aaaa000000000001',
              typeCrc: TypeCrc.soundEvent,
              resLength: 1,
              blocks: [(0.5, 1.5)],
              values: [
                kv('float', 'contribution', [
                  sample(0.5, 0.0),
                  sample(0.5, 1.0),
                  sample(1.5, 1.0),
                  sample(1.5, 0.0),
                ]),
              ],
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final e = engine();
    final log = <(String, String, String, double)>[];
    e.events.listen(
      (ev) => log.add((
        ev is ResourceStarted ? 'start' : 'end',
        ev.nameCrc,
        ev.agent,
        ev.choreTime,
      )),
    );
    final s = playTo(e, 'c.chore', 1.6);
    expect(s['Jesse']!.properties['Speaker - Mouth Shape'], 'MM');
    for (var k = 0; k < 60; k++) {
      e.advance(1 / 30);
      e.evaluate();
    }
    void expectTimes(String crc, double start, double? end) {
      final l = log.where((x) => x.$2 == crc).toList();
      expect(
        [for (final x in l) (x.$1, x.$3)],
        [('start', 'Jesse'), if (end != null) ('end', 'Jesse')],
      );
      expect(l[0].$4, closeTo(start, 1 / 30 + 1e-9));
      if (end != null) expect(l[1].$4, closeTo(end, 1 / 30 + 1e-9));
    }

    expectTimes('bbbb000000000007', 1, 3);
    // A one-shot isn't stopped at its block's end (0x7b1650): it ends with
    // the chore.
    expectTimes('aaaa000000000001', 0.5, null);
    for (var k = 0; k < 30; k++) {
      e.advance(1 / 30);
      e.evaluate();
    }
    expect(log.last, ('end', 'aaaa000000000001', 'Jesse', 4.0));
  });

  test('a sound starts once per block entered, not when its Time runs back '
      '(Ep101 kickedOut_1 cut 2 applause between its blocks)', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        6,
        [
          resource(
            resName: 'aaaa000000000001',
            typeCrc: TypeCrc.soundEvent,
            resLength: 1,
            blocks: [(1, 2), (4, 5)],
            values: [
              kv('float', 'Time', [
                sample(1, 0.0),
                sample(2, 1.0),
                sample(4, 0.0),
                sample(5, 1.0),
              ]),
              kv('float', 'contribution', [
                sample(1, 0.0),
                sample(2, 1.0),
                sample(4, 0.0),
                sample(4.001, 1.0),
                sample(5, 0.0),
              ]),
            ],
          ),
          resource(
            resName: 'bbbb000000000007',
            typeCrc: TypeCrc.languageRes,
            resLength: 1,
            blocks: [(1, 2)],
            values: [
              kv('float', 'Time', [
                sample(1, 0.0),
                sample(2, 1.0),
                sample(3, 0.0),
              ]),
              kv('float', 'contribution', [
                sample(1, 0.0),
                sample(1, 1.0),
                sample(3, 1.0),
                sample(3, 0.0),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0, 1]),
        ],
      ),
    );
    final e = engine();
    final log = <(String, String, double)>[];
    e.events.listen(
      (ev) => log.add((
        ev is ResourceStarted ? 'start' : 'end',
        ev.nameCrc,
        ev.choreTime,
      )),
    );
    playTo(e, 'c.chore', 0);
    for (var k = 0; k < 330; k++) {
      e.advance(1 / 60);
      e.evaluate();
    }
    final sound = [
      for (final x in log)
        if (x.$2 == 'aaaa000000000001') x,
    ];
    expect([for (final x in sound) x.$1], ['start', 'start']);
    expect(sound[0].$3, closeTo(1, 1 / 60 + 1e-9));
    expect(sound[1].$3, closeTo(4, 1 / 60 + 1e-9));
    // The subtitle window follows the contribution only (0x6d9fe0).
    final line = [
      for (final x in log)
        if (x.$2 == 'bbbb000000000007') x,
    ];
    expect([for (final x in line) x.$1], ['start', 'end']);
    expect(line[1].$3, closeTo(3, 1 / 60 + 1e-9));
  });

  Map<String, Object?> mouth(String v, {int flags = 0x5080000}) => {
    'values': [
      {
        'name': 'adabdb16901a7989',
        'kind': 'property',
        'flags': flags,
        'value': kv('String', 'adabdb16901a7989', [
          sample(0, v, 1),
        ], flags: flags),
      },
    ],
  };

  test('a voice line runs at priority 10000: its mouth beats a mood at 95', () {
    fx
      ..clip('7', x: 0, sidecar: mouth('AA'))
      ..clip('mood', x: 0, sidecar: mouth('Happy'))
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('mood', 95, groups: {'AG_Face': 1}),
            resource(
              resName: 'bbbb000000000007',
              typeCrc: TypeCrc.languageRes,
              resLength: 4,
              priority: 1,
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    final e = engine();
    final s = playTo(e, 'c.chore', 1);
    expect(s['Jesse']!.properties['Speaker - Mouth Shape'], 'AA');
    expect(e.playing.single.bindings.last.controller.priority, 10000);
  });

  test(
    'properties under a group include are kept (the shipped preference)',
    () {
      fx
        ..clip('mood', x: 0, sidecar: mouth('Happy'))
        ..chore(
          'c.chore',
          chore(
            'c.chore',
            4,
            [
              anm('mood', 95, groups: {'AG_Face': 1}),
            ],
            [
              ('Jesse', [0]),
            ],
          ),
        );
      expect(
        playTo(
          engine(),
          'c.chore',
          1,
        )['Jesse']!.properties['Speaker - Mouth Shape'],
        'Happy',
      );
      final off = ChoreEngine(
        SliceIndex(fx.path),
        groupFilterIncludesNonSkeleton: false,
      );
      expect(
        playTo(off, 'c.chore', 1)['Jesse']!.properties['Speaker - Mouth Shape'],
        isNull,
      );
    },
  );

  test('an additive (0x10000) string value never shows', () {
    fx
      ..clip('base', x: 0, sidecar: mouth('MM'))
      ..clip('add', x: 0, sidecar: mouth('O', flags: 0x5090000))
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('base', 10), anm('add', 90)],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      );
    expect(
      playTo(
        engine(),
        'c.chore',
        1,
      )['Jesse']!.properties['Speaker - Mouth Shape'],
      'MM',
    );
  });

  Map<String, Object?> trs(double x, double y, double z) => {
    r'$type': 'Transform',
    'mRot': [0.0, 0.0, 0.0, 1.0],
    'mTrans': [x, y, z],
  };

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

  test('the mover reports its weight (a fading blocking track)', () {
    fx.chore(
      'c.chore',
      chore(
        'c.chore',
        4,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x10,
            priority: 100000,
            values: [
              kv('float', 'contribution', [sample(0, 0.5)]),
              kv('Transform', 'absoluteNode', [
                sample(0, {
                  r'$type': 'Transform',
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [4.0, 0.0, 0.0],
                }),
              ]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final s = playTo(engine(), 'c.chore', 0.5)['Jesse']!;
    expect((s.mover!.translation.x, s.moverWeight), (4.0, 0.5));
  });

  group('clip movers (0x7df970 → 0x95fae0 → Mover; filter 0x569bc7)', () {
    Map<String, Object?> lunge({int flags = 0x4090000}) => {
      'values': [
        {
          'name': 'e469742866da9111',
          'kind': 'mover',
          'value': kv('Transform', 'e469742866da9111', [
            sample(0, {
              r'$type': 'Transform',
              'mRot': [0.0, 0.0, 0.0, 1.0],
              'mTrans': [0.0, 0.0, 0.0],
            }),
            sample(1, {
              r'$type': 'Transform',
              'mRot': [0.0, 0.0, 0.0, 1.0],
              'mTrans': [0.0, 0.0, 1.0],
            }),
          ], flags: flags),
        },
      ],
    };

    void lungeChore({int clipFlags = 0x4090000, int resourceFlags = 0}) {
      fx
        ..clip('lunge', x: 0, sidecar: lunge(flags: clipFlags))
        ..chore(
          'c.chore',
          chore(
            'c.chore',
            4,
            [
              resource(
                resName: '4444444444444444',
                agentResource: true,
                flags: 0x10,
                priority: 100000,
                values: [
                  kv('Transform', 'absoluteNode', [
                    sample(0, {
                      r'$type': 'Transform',
                      'mRot': [0.0, 0.0, 0.0, 1.0],
                      'mTrans': [1.0, 2.0, 3.0],
                    }),
                  ]),
                ],
              ),
              resource(
                file: 'lunge.anm',
                typeCrc: TypeCrc.animation,
                resLength: 4,
                flags: resourceFlags,
              ),
            ],
            [
              ('Jesse', [0, 1]),
            ],
          ),
        );
    }

    test('an additive clip absoluteNode is the mover\'s additive part', () {
      lungeChore();
      final e = engine();
      final s = playTo(e, 'c.chore', 0.5)['Jesse']!;
      expect(s.mover!.translation.z, 3);
      expect(s.moverAdditive!.translation.z, closeTo(0.5, 1e-6));
      expect(e.problems, isEmpty);
    });

    test('resource mFlags & 1 drops clip movers', () {
      lungeChore(resourceFlags: 1);
      expect(playTo(engine(), 'c.chore', 0.5)['Jesse']!.moverAdditive, isNull);
    });

    test('a non-additive clip absoluteNode without a targeted-blocking '
        'frame is an absolute mover entry (REPORT-blocking-movers §1): under '
        'the blocking track it doesn\'t decide; nothing is named', () {
      lungeChore(clipFlags: 0x4080000);
      final e = engine();
      final s = playTo(e, 'c.chore', 0.5)['Jesse']!;
      expect((s.mover!.translation.z, s.moverAdditive), (3, null));
      expect(e.problems.where((p) => p.contains('lunge')), isEmpty);
    });
  });

  test('a chore the slice lacks is an error naming it', () {
    expect(() => engine().play('nope.chore'), throwsA(isA<ArgumentError>()));
  });

  group('master cuts (Chore::Play 0x6eda60 → GetMasterCut 0x6ec000)', () {
    // The file's own top level: Reuben visible true, 2 s. The embedded master
    // cut (resource flags 0x5000): Reuben visible false, 3 s.
    Map<String, Object?> top({bool enabled = true, bool embed = true}) => chore(
      'c.chore',
      2,
      [
        resource(
          resName: '3333333333333333',
          agentResource: true,
          flags: 0x8,
          priority: 100000,
          values: [
            kv('bool', 'Runtime: Visible', [sample(0, true, 1)]),
          ],
        ),
        resource(
          resName: '4444444444444444',
          flags: 0x5000,
          enabled: enabled,
          embedded: true,
          embeddedChore: embed
              ? chore(
                  '(Post Ratings) c.chore',
                  3,
                  [
                    resource(
                      resName: '5555555555555555',
                      agentResource: true,
                      flags: 0x8,
                      priority: 100000,
                      values: [
                        kv('bool', 'Runtime: Visible', [sample(0, false, 1)]),
                      ],
                    ),
                  ],
                  [
                    ('Reuben', [0]),
                  ],
                )
              : null,
        ),
      ],
      [
        ('Reuben', [0]),
      ],
    );

    test('play runs the first 0x4000 resource\'s embedded chore: its '
        'length, agents and keys', () {
      fx.chore('c.chore', top());
      final e = engine();
      final c = e.play('c.chore');
      expect(c.length, 3);
      expect(e.lastCut, '(Post Ratings) c.chore');
      e.advance(1 / 30); // the play frame
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], false);
    });

    test('a disabled master-cut resource still substitutes (mbEnabled is '
        'not tested, 0x6ec000)', () {
      fx.chore('c.chore', top(enabled: false));
      expect(engine().play('c.chore').length, 3);
    });

    test('a master-cut resource without an embedded chore falls back to the '
        'top level with a problem', () {
      fx.chore('c.chore', top(embed: false));
      final e = engine();
      expect(e.play('c.chore').length, 2);
      expect(e.lastCut, isNull);
      expect(e.problems.where((p) => p.contains('master cut')), isNotEmpty);
    });

    test('a nested chore plays its own top level, not its master cut '
        '(0x6ede50)', () {
      fx.chore('c.chore', top());
      fx.chore(
        'outer.chore',
        chore(
          'outer.chore',
          2,
          [
            resource(
              file: 'c.chore',
              typeCrc: TypeCrc.chore,
              resLength: 2,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(2, 1.0)]),
              ],
            ),
          ],
          [
            ('Reuben', [0]),
          ],
        ),
      );
      final e = engine()..play('outer.chore');
      e.advance(1 / 30); // the play frame
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], true);
    });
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

  group(
    'targeted blocking (BlockingValue 0x9e5110, REPORT-blocking-movers)',
    () {
      Map<String, Object?> trs(List<double> q, List<double> t) => {
        'mRot': q,
        'mTrans': t,
      };
      const yaw90 = [0.0, 0.7071067811865476, 0.0, 0.7071067811865476];
      const id = [0.0, 0.0, 0.0, 1.0];

      // Reuben's prop clip: one non-additive (or additive) absoluteNode key.
      void clipWith(List<double> q, List<double> t, {bool additive = false}) =>
          fx.json('animations/_props/move.json', {
            'source': 'move',
            'length': 1.0,
            'values': [
              {
                'name': 'absoluteNode',
                'kind': 'mover',
                'type': 'KeyframedValue<Transform>',
                'flags': additive ? 0x04010000 : 0x04000000,
                'value': kv('Transform', 'absoluteNode', [
                  sample(0, trs(q, t), 1),
                ], flags: additive ? 0x04010000 : 0x04000000),
              },
            ],
          });

      // The playing resource: Time, plus an optional kind-7 T and names.
      void choreWith({
        Map<String, Object?>? k7,
        String? names,
        List<Map<String, Object?>> blocking = const [],
      }) => fx.chore(
        'c.chore',
        chore(
          'c.chore',
          1,
          [
            resource(
              file: 'move.anm',
              typeCrc: TypeCrc.animation,
              resLength: 1,
              priority: 150,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
                ?k7,
              ],
              props: [
                if (names != null)
                  {
                    'type': 'KeyframedValue<unsigned__int64>',
                    'key': sym('a0cdef2c704c1f56'),
                    'value': kv('unsigned__int64', 'a0cdef2c704c1f56', [
                      sample(0, {r'$u64': names}, 1),
                    ]),
                  },
              ],
            ),
            ...blocking,
          ],
          [
            ('Reuben', [0, for (var i = 0; i < blocking.length; i++) i + 1]),
          ],
        ),
      );

      Map<String, Object?> k7(
        List<double> q,
        List<double> t, {
        int flags = 0x07090000,
        bool empty = false,
      }) => kv(
        'Transform',
        'absoluteNode',
        empty ? [] : [sample(0, trs(q, t), 1)],
        flags: flags,
      );

      JointValue moverAt(double t) =>
          playTo(engine(), 'c.chore', t)['Reuben']!.mover!;

      void expectTrs(JointValue v, List<double> q, List<double> t) {
        expect(v.rotation.x, closeTo(q[0], 1e-5));
        expect(v.rotation.y, closeTo(q[1], 1e-5));
        expect(v.rotation.z, closeTo(q[2], 1e-5));
        expect(v.rotation.w, closeTo(q[3], 1e-5));
        expect(v.translation.x, closeTo(t[0], 1e-5));
        expect(v.translation.y, closeTo(t[1], 1e-5));
        expect(v.translation.z, closeTo(t[2], 1e-5));
      }

      test('S1/S4: a wrapped clip mover is T ∘ clip(t)', () {
        clipWith(id, [0, 0, 2]);
        choreWith(k7: k7(yaw90, [1, 2, 3]));
        expectTrs(moverAt(0.25), yaw90, [3, 2, 3]);
        final h = 148.5 / 2 * math.pi / 180;
        clipWith(id, [0, 0, -2.6441]);
        choreWith(k7: k7([0, math.sin(h), 0, math.cos(h)], [1.7, 16, -0.9]));
        final m = moverAt(0.25);
        expect(m.translation.x, closeTo(0.318462, 1e-4));
        expect(m.translation.z, closeTo(1.354466, 1e-4));
      });

      test('G2/G3/G4: an empty or disabled T, or none, leaves the clip value '
          'absolute — it is played, not skipped', () {
        clipWith(id, [0, 0, 2]);
        for (final c in [
          k7(yaw90, [1, 2, 3], empty: true),
          k7(yaw90, [1, 2, 3], flags: 0x07090001),
          null,
        ]) {
          choreWith(k7: c);
          expectTrs(moverAt(0.25), id, [0, 0, 2]);
        }
      });

      test('G5: an additive clip mover is untouched by T', () {
        clipWith(id, [0, 0, 2], additive: true);
        choreWith(k7: k7(yaw90, [1, 2, 3]));
        final s = playTo(engine(), 'c.chore', 0.25)['Reuben']!;
        expect(s.moverAdditive!.translation.z, closeTo(2, 1e-6));
      });

      test('G1/G6: names 0 gate T off for a parented agent; without names T '
          'applies', () {
        fx.json('manifest.json', {
          'agents': [
            {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
            {
              'name': 'Jesse',
              'kind': 'character',
              'skeleton': 'skM1_jesse.skl',
              'translation': [1.0, 0.0, 0.0],
              'rotation': [0.0, 0.0, 0.0, 1.0],
            },
            {
              'name': 'Reuben',
              'kind': 'mesh',
              'skeleton': null,
              'attachAgent': 'Jesse',
              'attachNode': symbolOf('Jesse'),
            },
          ],
        });
        clipWith(id, [0, 0, 2]);
        choreWith(k7: k7(yaw90, [1, 2, 3]), names: '0000000000000000');
        expectTrs(moverAt(0.25), id, [0, 0, 2]);
        choreWith(k7: k7(yaw90, [1, 2, 3]));
        expectTrs(moverAt(0.25), yaw90, [3, 2, 3]);
      });

      test('an attach node the parent has no bone of is its root (0x6d8de0): '
          'the gate symbol is crc64(parent + parent), so T applies under the '
          'names the mine-cart riders\' resources carry', () {
        fx.json('manifest.json', {
          'agents': [
            {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
            {
              'name': 'obj_mineCartJesse',
              'kind': 'character',
              'skeleton': null,
              'translation': [1.0, 0.0, 0.0],
              'rotation': [0.0, 0.0, 0.0, 1.0],
            },
            {
              'name': 'Reuben',
              'kind': 'mesh',
              'skeleton': null,
              'attachAgent': 'obj_mineCartJesse',
              // A seat Symbol the cart's skeleton lacks (adv_theNetherTrainTile).
              'attachNode': '643c441f77eb15ae',
            },
          ],
        });
        expect(
          symbolOf('obj_mineCartJesseobj_mineCartJesse'),
          'd9409ffd3e483e57',
        );
        clipWith(id, [0, 0, 2]);
        choreWith(k7: k7(yaw90, [1, 2, 3]), names: 'd9409ffd3e483e57');
        expectTrs(moverAt(0.25), yaw90, [3, 2, 3]);
        choreWith(k7: k7(yaw90, [1, 2, 3]), names: '0000000000000000');
        expectTrs(moverAt(0.25), id, [0, 0, 2]);
      });

      test('the gate reads the agent\'s live Location Info: one attached at '
          'run time (a clip\'s persistent track) is parented', () {
        fx.json('manifest.json', {
          'agents': [
            {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
            {
              'name': 'Jesse',
              'kind': 'character',
              'skeleton': 'skM1_jesse.skl',
              'translation': [1.0, 0.0, 0.0],
              'rotation': [0.0, 0.0, 0.0, 1.0],
            },
            {'name': 'Reuben', 'kind': 'mesh', 'skeleton': null},
          ],
        });
        clipWith(id, [0, 0, 2]);
        choreWith(k7: k7(yaw90, [1, 2, 3]), names: '0000000000000000');
        final e = engine()
          ..locationOf = (a) => a == 'Reuben'
              ? LocationInfo('Jesse', symbolOf('Jesse'), id, const [0, 0, 0])
              : null;
        expectTrs(playTo(e, 'c.chore', 0.25)['Reuben']!.mover!, id, [0, 0, 2]);
      });

      test('the gate tests the parent node\'s live local transform (0x9e4e90 '
          'node+0x1c/+0x2c): a parent the scene puts at the identity but a '
          'chore moved is a parent, and one moved back to the identity is '
          'none', () {
        // templeHubNight: `dummy_shelterAttachments` sits at the identity in
        // the scene file; its idle chore moves it to (-6, 29, -5), and the
        // cookie chores' names track holds crc64(dummy + dummy).
        fx.json('manifest.json', {
          'agents': [
            {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
            {'name': 'dummy', 'kind': 'other', 'skeleton': null},
            {
              'name': 'Reuben',
              'kind': 'mesh',
              'skeleton': null,
              'attachAgent': 'dummy',
              'attachNode': symbolOf('dummy'),
            },
          ],
        });
        clipWith(id, [0, 0, 2]);
        choreWith(k7: k7(yaw90, [1, 2, 3]), names: symbolOf('dummydummy'));
        // Without a live transform the scene's identity: no parent, gated.
        expectTrs(moverAt(0.25), id, [0, 0, 2]);
        final moved = engine()
          ..nodeLocalOf = (a) => a == 'dummy'
              ? JointValue(Quaternion.identity(), Vector3(-6, 29, -5))
              : null;
        expectTrs(
          playTo(moved, 'c.chore', 0.25)['Reuben']!.mover!,
          yaw90,
          [3, 2, 3],
        );
        final back = engine()
          ..nodeLocalOf = (a) => a == 'dummy' ? JointValue.identity() : null;
        expectTrs(playTo(back, 'c.chore', 0.25)['Reuben']!.mover!, id, [0, 0, 2]);
      });

      test('the gate tests the receiving chore agent itself (FindAgent, not '
          'the remapped scene agent): a nested `default` agent has none, so T '
          'applies even on a parented agent (REPORT-blocking-movers §5.1)', () {
        fx.json('manifest.json', {
          'agents': [
            {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
            {
              'name': 'Jesse',
              'kind': 'character',
              'skeleton': 'skM1_jesse.skl',
              'translation': [1.0, 0.0, 0.0],
              'rotation': [0.0, 0.0, 0.0, 1.0],
            },
            {
              'name': 'Reuben',
              'kind': 'mesh',
              'skeleton': null,
              'attachAgent': 'Jesse',
              'attachNode': symbolOf('Jesse'),
            },
          ],
        });
        clipWith(id, [0, 0, 2]);
        fx.chore(
          'n.chore',
          chore(
            'n.chore',
            1,
            [
              resource(
                file: 'move.anm',
                typeCrc: TypeCrc.animation,
                resLength: 1,
                priority: 150,
                values: [
                  kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
                  k7(yaw90, [1, 2, 3]),
                ],
                props: [
                  {
                    'type': 'KeyframedValue<unsigned__int64>',
                    'key': sym('a0cdef2c704c1f56'),
                    'value': kv('unsigned__int64', 'a0cdef2c704c1f56', [
                      sample(0, {r'$u64': '0000000000000000'}, 1),
                    ]),
                  },
                ],
              ),
            ],
            [
              ('default', [0]),
            ],
          ),
        );
        fx.chore(
          'c.chore',
          chore(
            'c.chore',
            1,
            [
              resource(
                file: 'n.chore',
                typeCrc: TypeCrc.chore,
                resLength: 1,
                values: [
                  kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
                ],
              ),
            ],
            [
              ('Reuben', [0]),
            ],
          ),
        );
        expectTrs(moverAt(0.25), yaw90, [3, 2, 3]);
      });

      test('S2/S3 and a non-commuting case: the rotation is T.q·v.q (Hamilton, '
          'T on the left)', () {
        clipWith(yaw90, [0, 0, 0]);
        choreWith(k7: k7(yaw90, [1, 2, 3]));
        expectTrs(moverAt(0.25), [0, 1, 0, 0], [1, 2, 3]);
        final m61 = -61 / 2 * math.pi / 180;
        clipWith([0, 1, 0, 0], [0, 0, 0]);
        choreWith(k7: k7([0, math.sin(m61), 0, math.cos(m61)], [0.5, 16, 0.5]));
        expectTrs(moverAt(0.25), [0, 0.861629, 0, 0.507538], [0.5, 16, 0.5]);
        // Yaw 90 (T) after pitch 90 (clip): (0.5, 0.5, −0.5, 0.5); the other
        // order would give z = +0.5.
        const pitch90 = [0.7071067811865476, 0.0, 0.0, 0.7071067811865476];
        clipWith(pitch90, [0, 0, 0]);
        choreWith(k7: k7(yaw90, [0, 0, 0]));
        expectTrs(moverAt(0.25), [0.5, 0.5, -0.5, 0.5], [0, 0, 0]);
      });

      test('S5: a nested chore\'s mix takes the outer resource\'s T after the '
          'inner resource\'s own (outer ∘ inner ∘ clip)', () {
        clipWith(id, [0, 0, 1]);
        fx.chore(
          'n.chore',
          chore(
            'n.chore',
            1,
            [
              resource(
                file: 'move.anm',
                typeCrc: TypeCrc.animation,
                resLength: 1,
                priority: 150,
                values: [
                  kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
                  k7(yaw90, [0, 0, 0]),
                ],
              ),
            ],
            [
              ('default', [0]),
            ],
          ),
        );
        fx.chore(
          'c.chore',
          chore(
            'c.chore',
            1,
            [
              resource(
                file: 'n.chore',
                typeCrc: TypeCrc.chore,
                resLength: 1,
                values: [
                  kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
                  k7(id, [10, 0, 0]),
                ],
              ),
            ],
            [
              ('Reuben', [0]),
            ],
          ),
        );
        // inner: yaw 90 ∘ (0, 0, 1) = (1, 0, 0); outer: + (10, 0, 0).
        expectTrs(moverAt(0.25), yaw90, [11, 0, 0]);
      });

      test(
        'a names track equal to the agent\'s parent symbol lets T apply on a '
        'parented agent',
        () {
          fx.json('manifest.json', {
            'agents': [
              {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
              {
                'name': 'Jesse',
                'kind': 'character',
                'skeleton': 'skM1_jesse.skl',
                'translation': [1.0, 0.0, 0.0],
                'rotation': [0.0, 0.0, 0.0, 1.0],
              },
              {
                'name': 'Reuben',
                'kind': 'mesh',
                'skeleton': null,
                'attachAgent': 'Jesse',
                'attachNode': symbolOf('Jesse'),
              },
            ],
          });
          clipWith(id, [0, 0, 2]);
          choreWith(k7: k7(yaw90, [1, 2, 3]), names: symbolOf('JesseJesse'));
          expectTrs(moverAt(0.25), yaw90, [3, 2, 3]);
        },
      );

      test(
        'a parent bone the slice names by its Symbol: the names track is '
        'crc64(bone + agent), continued from that Symbol',
        () {
          final root = symbolOf('root');
          fx
            ..json('skeletons/skM1_jesse.json', {
              'joints': [
                {
                  'name': root,
                  'parent': -1,
                  'localPos': [0.0, 0.0, 0.0],
                  'localQuat': [0.0, 0.0, 0.0, 1.0],
                },
              ],
            })
            ..json('manifest.json', {
              'agents': [
                {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
                {
                  'name': 'Jesse',
                  'kind': 'character',
                  'skeleton': 'skM1_jesse.skl',
                },
                {
                  'name': 'Reuben',
                  'kind': 'mesh',
                  'skeleton': null,
                  'attachAgent': 'Jesse',
                  'attachNode': root,
                },
              ],
            });
          clipWith(id, [0, 0, 2]);
          choreWith(k7: k7(yaw90, [1, 2, 3]), names: symbolOf('rootJesse'));
          expectTrs(moverAt(0.25), yaw90, [3, 2, 3]);
        },
      );

      test('M1: a blocking track at 100000 beats the wrapped clip at 150', () {
        clipWith(id, [0, 0, 2]);
        choreWith(
          k7: k7(yaw90, [1, 2, 3]),
          blocking: [
            resource(
              resName: '6666666666666666',
              agentResource: true,
              flags: 0x10,
              priority: 100000,
              values: [
                kv('Transform', 'absoluteNode', [
                  sample(0, trs(id, [5, 0, 0]), 1),
                ]),
              ],
            ),
          ],
        );
        expectTrs(moverAt(0.25), id, [5, 0, 0]);
      });
    },
  );

  group('nested additive masks (out.additiveMix, REPORT-transform-values)', () {
    // A low root chore's additive gesture (+2 on both joints) under a higher
    // root chore that nests an additive blocker (additive(t) = 1), keyed on
    // the blocker's own resource or on the nested chore resource.
    void setUpMask({required bool onNestedResource}) {
      final masking = kv('float', 'additive', [sample(0, 1.0), sample(4, 1.0)]);
      Map<String, Object?> res(String file, String type, {bool mask = false}) =>
          resource(
            file: file,
            typeCrc: type,
            resLength: 4,
            priority: 1,
            values: [
              kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
              if (mask) masking,
            ],
          );
      fx
        ..clip('gesture', x: 2, additive: true)
        ..clip('blocker', x: 0, additive: true)
        ..chore(
          'gesture.chore',
          chore(
            'gesture.chore',
            4,
            [anm('gesture', 1)],
            [
              ('Jesse', [0]),
            ],
          ),
        )
        ..chore(
          'off.chore',
          chore(
            'off.chore',
            4,
            [res('blocker.anm', TypeCrc.animation, mask: !onNestedResource)],
            [
              ('Jesse', [0]),
            ],
          ),
        )
        ..chore(
          'slot.chore',
          chore(
            'slot.chore',
            4,
            [res('off.chore', TypeCrc.chore, mask: onNestedResource)],
            [
              ('Jesse', [0]),
            ],
          ),
        );
    }

    double headDelta(AgentState s) =>
        s.pose['head']!.translation.x - s.absolutePose['head']!.translation.x;

    for (final onNested in [false, true]) {
      test(
        'a blocker nested in a higher root chore masks a lower root chore\'s '
        'additive layer (${onNested ? 'the nested chore resource\'s' : 'its own'} '
        'additive curve)',
        () {
          setUpMask(onNestedResource: onNested);
          final e = engine()..play('gesture.chore', priority: -1000);
          expect(
            headDelta(playTo(e, 'slot.chore', 1, priority: -499)['Jesse']!),
            closeTo(0, 1e-9),
          );
          // Without the blocker the gesture shows (+2 through the head's
          // bone scale S = 0.5).
          final bare = engine();
          expect(
            headDelta(playTo(bare, 'gesture.chore', 1)['Jesse']!),
            closeTo(1, 1e-6),
          );
        },
      );
    }
  });

  // 0x9e7da6: the mask's w[bone] is the bone mask · contribution, so a
  // resource with additive(t) = 1 masks the lower additives on bones its
  // clip doesn't animate too (Ep105 skM1_idle_reggieSurpriseA, a face-only
  // style idle, hides a body gesture of the guards idle [ORACLE]).
  test('a masking resource masks lower additives on bones its clip lacks', () {
    fx
      ..clip('gesture', x: 2, additive: true)
      ..clip('face', joints: [0], length: 4, keys: [(0, 0.0), (4, 0.0)])
      ..chore(
        'gesture.chore',
        chore(
          'gesture.chore',
          4,
          [anm('gesture', 1)],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'mood.chore',
        chore(
          'mood.chore',
          4,
          [
            resource(
              file: 'face.anm',
              typeCrc: TypeCrc.animation,
              resLength: 4,
              priority: 1,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(4, 1.0)]),
                kv('float', 'additive', [sample(0, 1.0), sample(4, 1.0)]),
              ],
            ),
          ],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine()..play('gesture.chore', priority: -1000);
    final s = playTo(e, 'mood.chore', 1, priority: -600)['Jesse']!;
    expect(
      s.pose['head']!.translation.x - s.absolutePose['head']!.translation.x,
      closeTo(0, 1e-9),
    );
  });

  // The ChoreAgentInst's pose mixer composes the additive layers of one
  // priority in its list order (0x6b3710): a chore's resources go in at
  // once in reverse resource order, and one that becomes active later goes
  // after those already active [ORACLE 2026-10-29, Ep105 cs_freeFalling_8:
  // Isa's lookRight (31) composes under her lookUpNoEyes (28, 30)].
  group('equal-priority additives compose in the pose mixer order', () {
    final s30 = math.sin(math.pi / 12), c30 = math.cos(math.pi / 12);
    Quaternion mul(Quaternion a, Quaternion b) => Quaternion(
      a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
      a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
      a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
      a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    );
    final yaw = Quaternion(0, s30, 0, c30), pitch = Quaternion(s30, 0, 0, c30);
    final late = [sample(0, 0.0), sample(1, 0.0), sample(1.01, 1.0)];
    // The head's additive part: absolute⁻¹ · pose.
    Quaternion added(AgentState s) {
      final a = s.absolutePose['head']!.rotation, p = s.pose['head']!.rotation;
      return mul(a.conjugated(), p);
    }

    void expectQ(Quaternion got, Quaternion want) {
      final d =
          (got.x * want.x + got.y * want.y + got.z * want.z + got.w * want.w)
              .abs();
      expect(d, closeTo(1, 1e-6), reason: '$got vs $want');
    }

    void setUpChore({required bool yawLate}) {
      fx
        ..clip(
          'yaw',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [yaw.x, yaw.y, yaw.z, yaw.w],
        )
        ..clip(
          'pitch',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [pitch.x, pitch.y, pitch.z, pitch.w],
        )
        ..chore(
          'g.chore',
          chore(
            'g.chore',
            4,
            [
              anm('yaw', 340, contribution: yawLate ? late : const []),
              anm('pitch', 340, contribution: yawLate ? const [] : late),
            ],
            [
              ('Jesse', [0, 1]),
            ],
          ),
        );
    }

    test('both from the start: reverse resource order', () {
      fx
        ..clip(
          'yaw',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [yaw.x, yaw.y, yaw.z, yaw.w],
        )
        ..clip(
          'pitch',
          joints: [1],
          additive: true,
          x: 0,
          rotation: [pitch.x, pitch.y, pitch.z, pitch.w],
        )
        ..chore(
          'g.chore',
          chore(
            'g.chore',
            4,
            [anm('yaw', 340), anm('pitch', 340)],
            [
              ('Jesse', [0, 1]),
            ],
          ),
        );
      expectQ(added(playTo(engine(), 'g.chore', 2)['Jesse']!), mul(pitch, yaw));
    });

    test('the first resource active later goes after the second', () {
      setUpChore(yawLate: true);
      expectQ(added(playTo(engine(), 'g.chore', 2)['Jesse']!), mul(pitch, yaw));
    });

    test('the second resource active later goes after the first', () {
      setUpChore(yawLate: false);
      expectQ(added(playTo(engine(), 'g.chore', 2)['Jesse']!), mul(yaw, pitch));
    });
  });

  group('look-at resources (Procedural_LookAt, REPORT-lookat §2.3)', () {
    // An additive head clip: +1 at t = 0 → 0 at t = 1 (length 1), played by
    // the X axis chore; the eyes chore holds the look-at (LR ±45).
    // The target is a slice agent: a look-at whose target names no agent
    // when its chore plays never aims (see 'a target missing at the play').
    void setUpLookAt({
      String host = 'head',
      bool rotateHost = false,
      bool privateNode = true,
      String target = 'Reuben',
    }) {
      fx.clip(
        'look',
        additive: true,
        joints: [1],
        length: 1,
        keys: [(0, 1.0), (1, 0.0)],
      );
      fx.chore(
        'axisx.chore',
        chore(
          'axisx.chore',
          1,
          [
            resource(
              file: 'look.anm',
              typeCrc: TypeCrc.animation,
              resLength: 1,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(1, 1.0)]),
              ],
            ),
          ],
          [
            ('default', [0]),
          ],
        ),
      );
      Map<String, Object?> prop(String name, String type, Object? v) => {
        'type': type,
        'key': sym(symbolOf(name), name),
        'value': v,
      };
      fx.chore(
        'eyes.chore',
        chore(
          'eyes.chore',
          1,
          [
            resource(
              resName: '7777777777777777',
              typeCrc: TypeCrc.lookAt,
              resLength: 1,
              priority: 2,
              props: [
                prop('Target Agent', 'String', target),
                prop('Host Agent Node', 'String', host),
                prop('Maximum Per Second Angle Increment', 'float', 0.0),
                prop('Rotate Host Node', 'bool', rotateHost),
                prop('Use Private Node', 'bool', privateNode),
                prop(
                  'Compute Stage',
                  'Procedural_LookAt::EnumLookAtComputeStage',
                  {'mVal': 2},
                ),
                prop('Constraints', 'DCArray<Procedural_LookAt::Constraint>', [
                  {
                    'mMaxLeftRight': 45.0,
                    'mMinLeftRight': -45.0,
                    'mMaxUp': 20.0,
                    'mMinUp': -20.0,
                  },
                ]),
                prop('X Axis Chore', 'AnimOrChore', {
                  'mhAnim': {r'$handle': '0000000000000000'},
                  'mhChore': {r'$handle': '1234', 'file': 'axisx.chore'},
                }),
              ],
            ),
          ],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    }

    /// The head's additive offset (pose − absolute pose) along x.
    double headDelta(AgentState s) =>
        s.pose['head']!.translation.x - s.absolutePose['head']!.translation.x;

    test('the solver steers the axis chore: 45° left (x = 1) plays the clip '
        'at its end (0), 45° right (x = −1) at its start (+1)', () {
      setUpLookAt();
      final left = engine()..lookAtInput = (_, _) => Vector3(1, 0, 1);
      expect(
        headDelta(playTo(left, 'eyes.chore', 0.1)['Jesse']!),
        closeTo(0, 1e-6),
      );
      final right = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      expect(
        headDelta(playTo(right, 'eyes.chore', 0.1)['Jesse']!),
        greaterThan(0.1),
      );
    });

    // R7 (REPORT-base-layer-remap §1.4): the look-at's Target Agent goes
    // through the chore's remap (0x826e05), as the eyes chores' generic
    // targets become the owner's look-at target.
    test('the look-at target resolves through the play remap', () {
      setUpLookAt(target: 'T');
      final targets = <String>[];
      final e = engine()
        ..lookAtInput = (_, spec) {
          targets.add(spec.targetAgent);
          return Vector3(1, 0, 1);
        };
      e.play('eyes.chore', priority: 100, remap: {'T': 'Reuben'});
      e.advance(1 / 30);
      e.evaluate();
      expect(targets.toSet(), {'Reuben'});
    });

    // ORACLE 2026-11-02 (ep107d, Ep107 Town Excavated Dawn): a look-at whose
    // remapped target names no agent when its chore plays stays inert for
    // the controller's life, even when the world can answer for that name.
    test(
      'a target missing at the play never aims, whatever the world says',
      () {
        setUpLookAt(target: 'T');
        final asked = <String>[];
        final e = engine()
          ..lookAtInput = (_, spec) {
            asked.add(spec.targetAgent);
            return Vector3(1, 0, 1);
          };
        final s = playTo(e, 'eyes.chore', 0.2)['Jesse']!;
        expect(asked, isEmpty);
        expect(e.lookAtSolutions['Jesse'], isNull);
        // Never solved, the axis chore adds nothing to the head.
        expect(headDelta(s), closeTo(0, 1e-9));
        expect(e.problems.where((p) => p.contains('look-at target')), isEmpty);
      },
    );

    test('a missing target keeps the last axis times (Review Focus 1)', () {
      setUpLookAt();
      Vector3? input = Vector3(-1, 0, 1);
      final e = engine()..lookAtInput = (_, _) => input;
      final before = headDelta(playTo(e, 'eyes.chore', 0.1)['Jesse']!);
      input = null;
      e.advance(1 / 30);
      expect(headDelta(e.evaluate()['Jesse']!), closeTo(before, 1e-9));
    });

    test(
      'a host without the head node is skipped and named (Review Focus 2)',
      () {
        setUpLookAt(host: 'jaw');
        final e = engine()..lookAtInput = (_, _) => Vector3(1, 0, 1);
        final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
        expect(headDelta(s), closeTo(0, 1e-9));
        expect(e.problems.where((p) => p.contains('jaw')), hasLength(1));
      },
    );

    test('each solution is kept per agent and Compute Stage', () {
      setUpLookAt();
      final e = engine()..lookAtInput = (_, _) => Vector3(1, 0, 1);
      playTo(e, 'eyes.chore', 0.1);
      final s = e.lookAtSolutions['Jesse']![2]!;
      expect(s.yawC, closeTo(45, 1e-4));
      expect(s.x, closeTo(1, 1e-6));
    });

    test('a target that doesn\'t resolve is named once (Review Focus 1; '
        'final review I2)', () {
      setUpLookAt();
      final e = engine()..lookAtInput = (_, _) => null;
      playTo(e, 'eyes.chore', 0.2);
      expect(
        e.problems.where((p) => p.contains('look-at target Reuben')),
        hasLength(1),
      );
    });

    // Rotate Host Node with Use Private Node (0x829650, 0x825450): the host
    // turns under a private node by qY(yawC)·qX(−pitchC); the axis chores
    // still play; the absolute pose (stage 0's source) doesn't see it.
    test('Rotate Host Node turns the host under its private node', () {
      setUpLookAt();
      final plain = playTo(
        engine()..lookAtInput = (_, _) => Vector3(-1, 0.5, 1),
        'eyes.chore',
        0.1,
      )['Jesse']!;
      setUpLookAt(rotateHost: true);
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0.5, 1);
      final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(e.problems.where((p) => p.contains('Rotate Host')), isEmpty);
      final sol = e.lookAtSolutions['Jesse']![2]!;
      expect(sol.yawC, closeTo(-45, 1e-4));
      expect(sol.pitchC, closeTo(19.4712, 1e-3));
      final q = lookAtHostRotation(sol);
      final p = Quaternion(q[0], q[1], q[2], q[3]);
      final want = p * plain.pose['head']!.rotation;
      final got = s.pose['head']!.rotation;
      for (final (a, b) in [
        (got.x, want.x),
        (got.y, want.y),
        (got.z, want.z),
        (got.w, want.w),
      ]) {
        expect(a, closeTo(b, 1e-6));
      }
      final t = JointOps.rotate(p, plain.pose['head']!.translation);
      expect(
        (s.pose['head']!.translation - t).length,
        closeTo(0, 1e-6),
      );
      expect(
        s.absolutePose['head']!.rotation.w,
        plain.absolutePose['head']!.rotation.w,
      );
    });

    test('a Rotate Host Node look-at that fails to solve posts identity '
        '(0x82959f)', () {
      setUpLookAt(rotateHost: true);
      Vector3? input = Vector3(-1, 0, 1);
      final e = engine()..lookAtInput = (_, _) => input;
      final turned = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(turned.pose['head']!.rotation.y, isNot(closeTo(0, 1e-3)));
      input = null;
      e.advance(1 / 30);
      final s = e.evaluate()['Jesse']!;
      expect(s.pose['head']!.rotation.y, closeTo(0, 1e-9));
    });

    test('the private rotation is qY(yaw)·qX(−pitch) (SetEuler 0x675c90)', () {
      final q = lookAtHostRotation(const LookAtSolution(0, 0, 90, 0, 1, 0));
      expect(q[1], closeTo(math.sqrt1_2, 1e-7));
      expect(q[3], closeTo(math.sqrt1_2, 1e-7));
      final up = lookAtHostRotation(const LookAtSolution(0, 0, 0, 90, 0, 1));
      // Pitching up turns +Z toward +Y: a rotation about −X.
      expect(up[0], closeTo(-math.sqrt1_2, 1e-7));
    });

    test('Rotate Host Node without a private node is named as unsupported; '
        'the axis chores still play', () {
      setUpLookAt(rotateHost: true, privateNode: false);
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(
        e.problems.where((p) => p.contains('Rotate Host Node')),
        hasLength(1),
      );
      expect(headDelta(s), greaterThan(0.1));
    });

    test('the absolute pose leaves additive layers out', () {
      setUpLookAt();
      final e = engine()..lookAtInput = (_, _) => Vector3(-1, 0, 1);
      final s = playTo(e, 'eyes.chore', 0.1)['Jesse']!;
      expect(s.absolutePose['head']!.translation.x, closeTo(0, 1e-9));
    });
  });

  // A clip played on an agent by a controller (the WalkAnimator's forward
  // clip, linked without the Mover: REPORT-freewalk Q4): its pose at the
  // controller's time, weighted by its contribution; its movers never reach
  // the agent.
  test(
    'a clip layer poses its agent at the controller time, by contribution, without root motion',
    () {
      fx.clip(
        'walk',
        keys: [(0, 0), (4, 4)],
        sidecar: {
          'source': 'walk',
          'length': 4.0,
          'values': [
            {
              'name': 'relativeNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'relativeNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 2.5],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      );
      final e = engine();
      final c = Controller(length: 4, priority: -549, looping: true)..play();
      c.advance(1 / 30); // the fresh frame
      c.time = 2;
      e.playClip('Jesse', 'walk.anm', c);
      var s = e.evaluate();
      expect(s['Jesse']!.pose['head']!.translation.x, closeTo(2, 1e-6));
      expect(s['Jesse']!.mover, isNull);
      expect(e.clipVelocity('Jesse', 'walk.anm', 0)!.z, closeTo(2.5, 1e-6));
      // Weight 0 holds the joint where it was (0x68cf70).
      c.ownContribution = 0;
      c.time = 3;
      s = e.evaluate();
      expect(s['Jesse']!.pose['head']!.translation.x, closeTo(2, 1e-6));
      e.stopClip(c);
      expect(e.clipLayers, isEmpty);
    },
  );

  // Kind-4 values go into per-name mixers (0x7df970); AddAnimation routes
  // `relativeNode` to the Mover's velocity mixer +0x78, never the absolute
  // one (0x7da840; REPORT-transform-values §4). The WalkAnimator reads a
  // chore's relativeNode mixer for its agent at the root controller's time
  // with the root's contribution forced to 1 (0x6db7c0, 0x6dbcc7).
  test('a chore clip\'s relativeNode is a velocity, not an absolute mover; '
      'the agent\'s relativeNode mixer reads at contribution 1', () {
    fx
      ..clip(
        'walk',
        keys: [(0, 0), (4, 4)],
        sidecar: {
          'source': 'walk',
          'length': 4.0,
          'values': [
            {
              'name': 'relativeNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'relativeNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 2.5],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('walk', 52)],
          [
            ('Jesse', [0]),
          ],
        ),
      );
    final e = engine();
    final s = playTo(e, 'c.chore', 1)['Jesse']!;
    expect(s.mover, isNull);
    expect(s.relative!.translation.z, closeTo(2.5, 1e-6));
    expect(s.relativeWeight, closeTo(1, 1e-6));
    final inst = e.playing.single;
    inst.controller.ownContribution = 0;
    expect(e.relativeVelocity(inst, 'jesse')!.z, closeTo(2.5, 1e-6));
    expect(inst.controller.ownContribution, 0);
    expect(e.relativeVelocity(inst, 'Reuben'), isNull);
  });

  // The WalkAnimator's animation-valued base layers (Idle 0x6dd6a3, Idle
  // Face 0x6ddabd, Eyes 0x6de46e): AddAnimation (0x95fae0) with flags −1,
  // which keep the Mover-routing bit 0x2 (the forward clip's −3 clears it,
  // REPORT-freewalk Q4): the clip's movers reach the agent. The controller
  // is the engine's to advance (PlaybackController::UpdateAll); a stopped
  // one leaves.
  test(
    'a clip layer linked with the Mover routes its movers; an owned controller '
    'advances with the engine, loops, and leaves when stopped',
    () {
      fx.clip(
        'stand',
        x: 1.5,
        sidecar: {
          'source': 'stand',
          'length': 4.0,
          'values': [
            {
              'name': 'absoluteNode',
              'kind': 'mover',
              'type': 'KeyframedValue<Transform>',
              'flags': 0x04000000,
              'value': kv('Transform', 'absoluteNode', [
                sample(0, {
                  'mRot': [0.0, 0.0, 0.0, 1.0],
                  'mTrans': [0.0, 0.0, 3.0],
                }, 1),
              ], flags: 0x04000000),
            },
          ],
        },
      );
      final e = engine();
      expect(e.clipFor('Jesse', 'stand.anm')!.length, 4);
      final c = Controller(length: 4, priority: -1000, looping: true)..play();
      e.playClip('Jesse', 'stand.anm', c, mover: true, owned: true);
      e.advance(1 / 30); // the fresh frame
      expect(c.time, 0);
      e.advance(1);
      expect(c.time, closeTo(1, 1e-9));
      final s = e.evaluate()['Jesse']!;
      expect(s.pose['head']!.translation.x, closeTo(1.5, 1e-6));
      expect(s.mover!.translation.z, closeTo(3, 1e-6));
      e.advance(3.5);
      expect(c.time, closeTo(0.5, 1e-9));
      c.kill();
      expect(e.clipLayers, isEmpty);
      // Without the Mover bit (the forward clip) the mover stays out.
      final f = Controller(length: 4, priority: -549, looping: true)..play();
      e.playClip('Jesse', 'stand.anm', f);
      e.advance(1 / 30);
      e.advance(1);
      expect(f.time, 0, reason: 'not owned: its owner sets the time');
      expect(e.evaluate()['Jesse']!.mover, isNull);
    },
  );
}
