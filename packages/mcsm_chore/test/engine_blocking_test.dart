import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  group('targeted blocking (BlockingValue 0x9e5110, REPORT-blocking-movers)', () {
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
      expectTrs(playTo(moved, 'c.chore', 0.25)['Reuben']!.mover!, yaw90, [
        3,
        2,
        3,
      ]);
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

    test('a names track equal to the agent\'s parent symbol lets T apply on a '
        'parented agent', () {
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
    });

    test('a parent bone the slice names by its Symbol: the names track is '
        'crc64(bone + agent), continued from that Symbol', () {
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
    });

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
  });
}
