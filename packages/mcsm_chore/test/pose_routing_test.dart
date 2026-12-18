// The poses pass with kept records against the routing check, which walks
// every agent in each frame: the same poses and no record that differs, while
// chores play, fade, cross their contribution and gain clip layers.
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

  test('kept pose records give the poses of a walk in each frame', () {
    const agents = 6;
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
            anm(
              'nod',
              340,
              contribution: [sample(0, 0.0), sample(1, 1.0), sample(2, 0.0)],
            ),
            anm('face', 200, groups: {'AG_Face': 0.5}),
          ],
          [
            for (var i = 0; i < agents; i++) ('J$i', [0, 1, 2]),
          ],
        ),
      )
      ..chore(
        'd.chore',
        chore(
          'd.chore',
          2,
          [anm('face', 300)],
          [
            ('J1', [0]),
            ('J3', [0]),
          ],
        ),
      );
    final kept = engine(), walked = engine()..routeCheck = true;
    final roots = <Controller>[];
    for (final e in [kept, walked]) {
      roots.add(e.play('c.chore'));
      e.advance(1 / 30);
    }
    for (var f = 0; f < 150; f++) {
      if (f == 20) {
        for (final e in [kept, walked]) {
          e.play('d.chore', priority: 150);
        }
      }
      if (f == 40) {
        for (final c in roots) {
          c.fadeTo(0.3, 0.5);
        }
      }
      if (f == 70) {
        // A clip layer that the session adds itself, as the walkers do.
        for (final e in [kept, walked]) {
          e.clipLayers.add(
            ClipLayer('J2', 'face.anm', Controller(length: 4)..play()),
          );
        }
      }
      final want = walked.evaluate(), got = kept.evaluate();
      for (var i = 0; i < agents; i++) {
        final a = 'J$i';
        expect(_pose(got[a]!.pose), _pose(want[a]!.pose), reason: '$a $f');
      }
      for (final e in [kept, walked]) {
        e.advance(1 / 30);
      }
    }
    expect(walked.routeMismatches, 0, reason: walked.firstRouteMismatch);
  });

  test('a held skeleton mixed after its chore stopped takes the poses '
      "pass's values", () {
    fx
      ..json('manifest.json', {
        'agents': [
          {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
          {'name': 'J0', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
        ],
      })
      ..clip('walk', keys: [(0, 0), (1, 1), (2, 0.5), (4, 2)])
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          4,
          [anm('walk', 100)],
          [
            ('J0', [0]),
          ],
        ),
      );
    final kept = engine(), stopped = engine();
    final roots = <Controller>[];
    for (final e in [kept, stopped]) {
      roots.add(e.play('c.chore'));
      e
        ..advance(1 / 30)
        ..mixesFirst = ((_) => false);
    }
    for (var f = 0; f < 12; f++) {
      final states = [
        for (final e in [kept, stopped]) e.evaluate(),
      ];
      // Lua stops the chore after the poses pass, before the render step.
      if (f == 8) roots[1].kill();
      for (var k = 0; k < 2; k++) {
        [kept, stopped][k].mixHeld(states[k], (_) => true);
      }
      expect(
        _pose(states[1]['J0']!.pose),
        _pose(states[0]['J0']!.pose),
        reason: 'frame $f',
      );
      if (f == 8) break;
      for (final e in [kept, stopped]) {
        e.advance(1 / 30);
      }
    }
  });
}
