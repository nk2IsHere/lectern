import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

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

  // An absoluteNode value with flag 0x100000 (transient) goes to the
  // Mover's transient mixer, mixed on top of the anchor for the frame only;
  // others to the persistent anchor (see formats/telltale/chore-values.md,
  // "Transient movers").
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

  // Resource mFlags & 1 drops the control animation's kind-4 values too,
  // as it does clips'.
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

  group('clip movers (into the Mover)', () {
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

    // Minecraft2.exe: Jesse's chorecorded fall (additive 1) keeps a lower
    // additive clip's mover off him (EngineRules.moverAdditiveMasks).
    Map<String, Object?>? maskedLunge(EngineRules rules) {
      fx
        ..clip('fall', x: 0, sidecar: lunge(flags: 0x4080000))
        ..clip('lunge', x: 0, sidecar: lunge())
        ..chore(
          'c.chore',
          chore(
            'c.chore',
            4,
            [
              resource(
                file: 'fall.anm',
                typeCrc: TypeCrc.animation,
                resLength: 4,
                priority: 9999,
                values: [
                  kv('float', 'additive', [sample(0, 1.0)]),
                ],
              ),
              resource(
                file: 'lunge.anm',
                typeCrc: TypeCrc.animation,
                resLength: 4,
                priority: 160,
              ),
            ],
            [
              ('Jesse', [0, 1]),
            ],
          ),
        );
      final e = engine()..rules = rules;
      final s = playTo(e, 'c.chore', 0.5)['Jesse']!;
      return {
        'absolute': s.mover?.translation.z,
        'additive': s.moverAdditive?.translation.z ?? 0.0,
      };
    }

    test('Minecraft2.exe: a clip\'s absolute mover masks lower additive '
        'movers by its resource\'s additive curve', () {
      final m = maskedLunge(EngineRules.minecraft2)!;
      expect(m['additive'] as double, closeTo(0, 1e-6));
    });

    test('GameApp.exe: the lower additive mover still adds', () {
      final m = maskedLunge(EngineRules.gameApp)!;
      expect(m['additive'] as double, closeTo(0.5, 1e-6));
    });

    // Minecraft2.exe: Jesse's blocking back at full contribution keeps his
    // stumble clip's transient mover (priority 140) off him in Ep203's
    // cs_welcomeToPrison_1 (EngineRules.transientUnderPersistent).
    double? transientUnderBlocking(EngineRules rules) {
      lungeChore(clipFlags: 0x4100000);
      final e = engine()..rules = rules;
      final s = playTo(e, 'c.chore', 0.5)['Jesse']!;
      return s.moverTransientWeight == 0
          ? null
          : s.moverTransient!.translation.z;
    }

    test('Minecraft2.exe: a full blocking track above a transient clip '
        'mover masks it', () {
      expect(transientUnderBlocking(EngineRules.minecraft2), 3);
    });

    test('GameApp.exe: the transient clip mover lies over the blocking', () {
      expect(transientUnderBlocking(EngineRules.gameApp), closeTo(0.5, 1e-6));
    });

    // Minecraft2.exe mirrors a mirrored resource's absolute clip mover
    // only under a targeted-blocking T: bringItDownJesse_1's unwrapped
    // polish clip keeps Jesse at the clip's own x after he lets go.
    double? mirroredX(EngineRules rules, {required bool targeted}) {
      Map<String, Object?> t(List<double> at) => {
        r'$type': 'Transform',
        'mRot': [0.0, 0.0, 0.0, 1.0],
        'mTrans': at,
      };
      fx
        ..clip(
          'swing',
          x: 0,
          sidecar: {
            'values': [
              {
                'name': 'e469742866da9111',
                'kind': 'mover',
                'value': kv('Transform', 'e469742866da9111', [
                  sample(0, t([2.0, 0.0, 0.0])),
                ], flags: 0x4080000),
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
                file: 'swing.anm',
                typeCrc: TypeCrc.animation,
                resLength: 4,
                flags: 0x10000,
                values: [
                  if (targeted)
                    kv('Transform', 'absoluteNode', [
                      sample(0, t([0.0, 0.0, 0.0])),
                    ], flags: 0x7090000),
                ],
              ),
            ],
            [
              ('Jesse', [0]),
            ],
          ),
        );
      final e = engine()..rules = rules;
      return playTo(e, 'c.chore', 0.5)['Jesse']!.mover?.translation.x;
    }

    test('Minecraft2.exe: a mirrored clip mover under T is mirrored', () {
      expect(mirroredX(EngineRules.minecraft2, targeted: true), -2);
    });

    test('Minecraft2.exe: an unwrapped mirrored clip mover is not', () {
      expect(mirroredX(EngineRules.minecraft2, targeted: false), 2);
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

  // A chore that moves no agent (ChoreInst.dropsMovers: Minecraft2.exe's
  // style idles) drops its kind-4 values as mFlags & 1 does, so an idle's
  // absoluteNode at the origin never places the agent (formats/s2/chores.md
  // "Idles move nothing").
  test('a moverless chore\'s absoluteNode moves nothing', () {
    final origin = {
      r'$type': 'Transform',
      'mRot': [0.0, 0.0, 0.0, 1.0],
      'mTrans': [0.0, 0.0, 0.0],
    };
    fx.chore(
      'idle.chore',
      chore(
        'idle.chore',
        4,
        [
          resource(
            resName: '4444444444444444',
            agentResource: true,
            flags: 0x10,
            priority: 100000,
            values: [
              kv('Transform', 'absoluteNode', [sample(0, origin)]),
            ],
          ),
        ],
        [
          ('Jesse', [0]),
        ],
      ),
    );
    final moved = playTo(engine(), 'idle.chore', 0.5)['Jesse'];
    expect(moved!.mover!.translation.storage, [0.0, 0.0, 0.0]);
    final e = engine()..play('idle.chore', priority: -600);
    e.playing.last.dropsMovers = true;
    e.advance(1 / 30);
    e.evaluate();
    e.advance(1 / 30);
    expect(e.evaluate()['Jesse']?.mover, isNull);
  });

  // The grip of a weapon is a mover of the weapon's agent in the chore of its
  // fighter.
  test('a chore that keeps one agent still moves another', () {
    Map<String, Object?> at(double x) => {
      r'$type': 'Transform',
      'mRot': [0.0, 0.0, 0.0, 1.0],
      'mTrans': [x, 0.0, 0.0],
    };
    Map<String, Object?> placed(String name, double x) => resource(
      resName: name,
      agentResource: true,
      flags: 0x10,
      priority: 100000,
      values: [
        kv('Transform', 'absoluteNode', [sample(0, at(x))]),
      ],
    );
    fx.chore(
      'swing.chore',
      chore(
        'swing.chore',
        4,
        [placed('4444444444444444', 1), placed('5555555555555555', 2)],
        [
          ('Jesse', [0]),
          ('Reuben', [1]),
        ],
      ),
    );
    final e = engine()..play('swing.chore', priority: 9800);
    e.playing.last.staysPut = (a) => a == 'Jesse';
    e.advance(1 / 30);
    e.evaluate();
    e.advance(1 / 30);
    final s = e.evaluate();
    expect(s['Jesse']?.mover, isNull);
    expect(s['Reuben']?.mover?.translation.x, 2);
  });
}
