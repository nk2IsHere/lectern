// Kept pose records with patched words against the routing check, which walks
// every agent in each frame: a clip layer, a blend graph and held
// `SkeletonPoseValue`s give the walk's poses while their times and weights
// move and their contributions cross the cut, and most frames keep them.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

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
    skeletonPose(['head'], [
      for (final (t, x) in samples)
        (
          t,
          [
            ([x, 0.0, 0.0, 1.0], [0.0, 0.0, 0.2]),
          ],
          [2],
        ),
    ]),
  ],
);

void main() {
  useSliceFixture();

  test('patched records of clip layers, blend graphs and held skeleton '
      'poses give the poses of a walk in each frame', () {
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
      final layer = Controller(length: 4, priority: 300, looping: true)
        ..play();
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
}
