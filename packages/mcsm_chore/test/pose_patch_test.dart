// Kept pose records with patched words against the routing check, which walks
// every agent in each frame. A clip layer, a blend graph, a held and a moving
// `SkeletonPoseValue` and a look-at give the walk's poses while their times
// and weights move and their contributions cross the cut, and most frames
// keep them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/engine_fixture.dart';

final _bits = ByteData(4);
List<int> _pose(Map<String, JointValue> p) => [
  for (final v in p.values) ...[
    for (final x in v.rotation.storage) _f32(x),
    for (final x in v.translation.storage) _f32(x),
  ],
];

int _f32(double x) {
  _bits.setFloat32(0, x);
  return _bits.getUint32(0);
}

/// [agent]'s blocking resource posing `head` from [samples] (time, x of the
/// rotation), under [contribution].
Map<String, Object?> _pose2(
  String agent,
  List<(double, double)> samples,
  List<Map<String, Object?>> contribution,
) => resource(
  resName: symbolOf(agent),
  agentResource: true,
  flags: 0x10,
  priority: 100000,
  resLength: 4,
  values: [
    kv('float', 'contribution', contribution),
    skeletonPose(
      ['head'],
      [
        for (final (t, x) in samples)
          (
            t,
            [
              ([x, 0.0, 0.0, 1.0], [0.0, 0.0, 0.2]),
            ],
            [2],
          ),
      ],
    ),
  ],
);

void main() {
  useSliceFixture();

  test('patched records of clip layers, blend graphs and skeleton poses '
      'give the poses of a walk in each frame', () {
    fx
      ..json('manifest.json', {
        'agents': [
          {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
          for (var i = 0; i < 4; i++)
            {'name': 'J$i', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
        ],
      })
      ..clip('walk', keys: [(0, 0), (1, 1), (2, 0.5), (4, 2)])
      ..clip('face', x: 3, rotation: [0.1, 0.0, 0.0, 0.995])
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('walk', 100),
            // Held at its one sample while its weight moves.
            _pose2(
              'J0',
              [(0.5, 0.3)],
              [sample(0, 0.2), sample(2, 1.0), sample(3, 0.0), sample(4, 0.6)],
            ),
            // Moving between its samples, then held past the last.
            _pose2('J1', [(0.2, 0.0), (1.5, 0.4)], [sample(0, 1.0)]),
          ],
          [
            ('J0', [0, 1]),
            ('J1', [0, 2]),
            ('J2', [0]),
            ('J3', [0]),
          ],
        ),
      );
    final kept = engine(), walked = engine()..routeCheck = true;
    final layers = <Controller>[], graphs = <Controller>[];
    final entries = <List<Controller>>[];
    for (final e in [kept, walked]) {
      e
        ..play('c.chore', priority: 50)
        ..advance(1 / 30);
      final layer = Controller(length: 4, priority: 300, looping: true)..play();
      e.playClip('J2', 'face.anm', layer, owned: true);
      layers.add(layer);
      final g = Controller(length: 4, priority: 400)..play();
      final parts = [
        for (var k = 0; k < 2; k++)
          Controller(length: 4, manualTime: true, parent: g)..play(),
      ];
      e.clipLayers.add(
        ClipLayer(
          'J3',
          '',
          g,
          blend: [('walk.anm', parts[0]), ('face.anm', parts[1])],
        ),
      );
      graphs.add(g);
      entries.add(parts);
    }
    for (var f = 0; f < 180; f++) {
      if (f == 30) {
        for (final c in layers) {
          c.fadeTo(0, 0.5);
        }
      }
      if (f == 70) {
        for (final c in layers) {
          c.fadeTo(0.8, 0.5);
        }
      }
      if (f == 100) {
        for (final c in graphs) {
          c.fadeTo(0, 0.4);
        }
      }
      if (f == 140) {
        for (final c in graphs) {
          c.fadeTo(1, 0.4);
        }
      }
      for (final parts in entries) {
        // The session sets the entries' times and weights itself.
        parts[0]
          ..time = (f % 120) / 30
          ..ownContribution = f < 50 || f > 80 ? 0.7 : 0;
        parts[1]
          ..time = (f % 90) / 30
          ..ownContribution = 0.3 + f / 400;
      }
      final want = walked.evaluate(), got = kept.evaluate();
      for (var i = 0; i < 4; i++) {
        final a = 'J$i';
        expect(_pose(got[a]!.pose), _pose(want[a]!.pose), reason: '$a $f');
      }
      for (final e in [kept, walked]) {
        e.advance(1 / 30);
      }
      // The graphs' controllers advance with the session, not the engine.
      for (final c in graphs) {
        c.advance(1 / 30);
      }
    }
    expect(walked.routeMismatches, 0, reason: walked.firstRouteMismatch);
    // Most frames keep the records of all four agents.
    expect(walked.routeKept, greaterThan(4 * 120));
  });

  // The look-at turns its host's private node too, which a frame that keeps
  // the records walks again for.
  for (final private in [false, true]) {
    test(
      'patched records of a look-at${private ? ' that turns a private node' : ''} '
      'give the poses of a walk in each frame while its target moves',
      () {
        Map<String, Object?> prop(String name, String type, Object? v) => {
          'type': type,
          'key': sym(symbolOf(name), name),
          'value': v,
        };
        fx
          ..clip(
            'look',
            additive: true,
            joints: [1],
            length: 1,
            keys: [(0, 1.0), (1, 0.0)],
          )
          ..clip(
            'looky',
            additive: true,
            joints: [1],
            length: 2,
            rotation: [0.0, 0.2588, 0.0, 0.9659],
          )
          ..clip('walk', keys: [(0, 0), (1, 1), (2, 0.5), (4, 2)])
          ..chore(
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
                    // Off for half the sweep, and the binding crosses the cut.
                    kv('float', 'contribution', [
                      sample(0, 0.0),
                      sample(0.45, 0.0),
                      sample(0.55, 1.0),
                      sample(1, 1.0),
                    ]),
                  ],
                ),
              ],
              [
                ('default', [0]),
              ],
            ),
          )
          ..chore(
            'eyes.chore',
            chore(
              'eyes.chore',
              4,
              [
                anm('walk', 100),
                resource(
                  resName: '7777777777777777',
                  typeCrc: TypeCrc.lookAt,
                  resLength: 4,
                  priority: 200,
                  values: [
                    kv('float', 'contribution', [
                      sample(0, 1.0),
                      sample(2, 0.0),
                      sample(3, 1.0),
                    ]),
                  ],
                  props: [
                    prop('Target Agent', 'String', 'Reuben'),
                    prop('Host Agent Node', 'String', 'head'),
                    prop('Maximum Per Second Angle Increment', 'float', 60.0),
                    prop('Rotate Host Node', 'bool', private),
                    prop('Use Private Node', 'bool', private),
                    prop(
                      'Compute Stage',
                      'Procedural_LookAt::EnumLookAtComputeStage',
                      {'mVal': 2},
                    ),
                    prop(
                      'Constraints',
                      'DCArray<Procedural_LookAt::Constraint>',
                      [
                        {
                          'mMaxLeftRight': 45.0,
                          'mMinLeftRight': -45.0,
                          'mMaxUp': 20.0,
                          'mMinUp': -20.0,
                        },
                      ],
                    ),
                    prop('X Axis Chore', 'AnimOrChore', {
                      'mhAnim': {r'$handle': '0000000000000000'},
                      'mhChore': {r'$handle': '1234', 'file': 'axisx.chore'},
                    }),
                    prop('Y Axis Chore', 'AnimOrChore', {
                      'mhAnim': {r'$handle': '5678', 'file': 'looky.anm'},
                      'mhChore': {r'$handle': '0000000000000000'},
                    }),
                  ],
                ),
              ],
              [
                ('Jesse', [0, 1]),
              ],
            ),
          );
        var f = 0;
        // The target sweeps across and is gone for a while.
        Vector3? target(String _, LookAtSpec _) => f > 50 && f < 60
            ? null
            : Vector3(math.sin(f / 15), math.cos(f / 40) * 0.3, 1);
        final kept = engine()..lookAtInput = target;
        final walked = engine()
          ..lookAtInput = target
          ..routeCheck = true;
        for (final e in [kept, walked]) {
          e
            ..play('eyes.chore', priority: 100)
            ..advance(1 / 30);
        }
        final seen = <String>{};
        for (; f < 150; f++) {
          final want = walked.evaluate(), got = kept.evaluate();
          expect(
            _pose(got['Jesse']!.pose),
            _pose(want['Jesse']!.pose),
            reason: 'frame $f',
          );
          seen.add(_pose(got['Jesse']!.pose).join(','));
          for (final e in [kept, walked]) {
            e.advance(1 / 30);
          }
        }
        expect(walked.routeMismatches, 0, reason: walked.firstRouteMismatch);
        expect(walked.routeKept, greaterThan(100));
        // The head follows the target except while it is gone.
        expect(seen.length, greaterThan(100));
      },
    );
  }
}
