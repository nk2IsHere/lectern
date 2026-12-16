// The pose system on worker isolates against the same system on the engine's
// isolate alone: the poses of every agent, bit for bit, frame after frame.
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

void main() {
  useSliceFixture();

  for (final agents in [12, 300]) {
    test(
      'poses on 2 and 4 workers are the poses on one isolate, '
      '$agents agents',
      () => _compare(agents),
    );
  }
}

Future<void> _compare(int agents) async {
  {
    fx
      ..json('manifest.json', {
        'agents': [
          {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
          for (var i = 0; i < agents; i++)
            {'name': 'J$i', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
        ],
      })
      ..clip('walk', keys: [(0, 0), (1, 1), (2, 0.5), (4, 2)])
      ..clip(
        'nod',
        additive: true,
        joints: [1],
        rotation: [0.0, 0.2588, 0.0, 0.9659],
      )
      ..clip('face', x: 3, rotation: [0.1, 0.0, 0.0, 0.995])
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [
            anm('walk', 100),
            anm('nod', 340, contribution: [sample(0, 0.0), sample(2, 1.0)]),
            anm('face', 200, groups: {'AG_Face': 0.5}),
          ],
          [
            for (var i = 0; i < agents; i++) ('J$i', [0, 1, 2]),
          ],
        ),
      );
    final serial = engine();
    final pooled = [for (var i = 0; i < 2; i++) engine()];
    await pooled[0].poses.startWorkers(2);
    await pooled[1].poses.startWorkers(4);
    for (final e in pooled) {
      e.poses.parallelOps = 0;
    }
    for (final e in [serial, ...pooled]) {
      e
        ..play('c.chore')
        ..advance(1 / 30);
    }
    for (var f = 0; f < 90; f++) {
      final want = serial.evaluate();
      for (final e in pooled) {
        final got = e.evaluate();
        for (var i = 0; i < agents; i++) {
          final a = 'J$i';
          expect(_pose(got[a]!.pose), _pose(want[a]!.pose), reason: '$a $f');
          expect(
            _pose(got[a]!.absolutePose),
            _pose(want[a]!.absolutePose),
            reason: '$a $f',
          );
        }
      }
      for (final e in [serial, ...pooled]) {
        e.advance(1 / 30);
        // A pool that starts again over a store made larger.
        if (e.poses.starting case final f?) await f;
      }
    }
    expect(serial.poses.pooledRuns, 0);
    for (final e in pooled) {
      expect(e.poses.pooledRuns, greaterThan(80));
      if (agents > 128) expect(e.poses.stores, greaterThan(1));
      await e.closePoses();
    }
    await serial.closePoses();
  }
}
