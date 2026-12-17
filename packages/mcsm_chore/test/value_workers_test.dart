// The value mix on worker isolates against the same system on the engine's
// isolate alone: every agent's property values, frame after frame.
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  test('values on 2 and 4 workers are the values on one isolate', () async {
    const agents = 300;
    fx
      ..json('manifest.json', {
        'agents': [
          {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
          for (var i = 0; i < agents; i++)
            {'name': 'P$i', 'kind': 'prop', 'skeleton': null},
        ],
      })
      ..chore(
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
                kv('Color', 'Text Background Color', [
                  sample(0, [0.0, 0.0, 0.0, 1.0], 2),
                  sample(4, [1.0, 0.5, 0.0, 0.0], 3),
                ]),
                kv('float', 'Speed', [sample(0, 1.0), sample(3, 2.0, 3)]),
                kv('bool', 'Runtime: Visible', [
                  sample(0, true, 1),
                  sample(2, false, 1),
                ], flags: 0x05100000),
              ],
            ),
            resource(
              resName: '4444444444444444',
              agentResource: true,
              flags: 0x8,
              priority: 200,
              values: [
                kv('float', 'contribution', [sample(0, 0.0), sample(4, 1.0)]),
                kv('float', 'Speed', [sample(0, 5.0), sample(4, 7.0)]),
                kv('float', 'Lean', [sample(0, 0.5)], flags: 0x05090000),
              ],
            ),
          ],
          [
            for (var i = 0; i < agents; i++) ('P$i', [0, 1]),
          ],
        ),
      );
    final serial = engine();
    final pooled = [for (var i = 0; i < 2; i++) engine()];
    await pooled[0].poses.startWorkers(2);
    await pooled[1].poses.startWorkers(4);
    for (final e in pooled) {
      e.poses
        ..parallelValues = 0
        // The clocks on one isolate: the pooled runs are the value mix.
        ..parallelClocks = 1 << 30;
    }
    for (final e in [serial, ...pooled]) {
      e
        ..play('c.chore')
        ..advance(1 / 30);
    }
    for (var f = 0; f < 90; f++) {
      final want = serial.evaluate();
      expect(want['P0']!.properties, isNotEmpty);
      for (final e in pooled) {
        final got = e.evaluate();
        for (var i = 0; i < agents; i++) {
          final a = 'P$i';
          expect(
            got[a]!.properties.toString(),
            want[a]!.properties.toString(),
            reason: '$a $f',
          );
          expect(
            got[a]!.transientProperties.toString(),
            want[a]!.transientProperties.toString(),
            reason: '$a $f',
          );
        }
      }
      for (final e in [serial, ...pooled]) {
        e.advance(1 / 30);
        if (e.poses.starting case final f?) await f;
      }
    }
    expect(serial.poses.pooledRuns, 0);
    for (final e in pooled) {
      expect(e.poses.pooledRuns, greaterThan(80));
      await e.closePoses();
    }
    await serial.closePoses();
  });
}
