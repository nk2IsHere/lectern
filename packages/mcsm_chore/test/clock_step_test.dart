// The clock step sets the bindings of every depth as ChoreInst.update does.
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/engine_fixture.dart';

void main() {
  useSliceFixture();

  /// A root chore over Jesse and Reuben with curves of each tangent mode,
  /// a nested chore of two depths and a nested resource of zero length.
  void chores() {
    fx
      ..clip('a', x: 1)
      ..clip('b', x: 2)
      ..chore(
        'deep.chore',
        chore(
          'deep.chore',
          2,
          [
            resource(
              file: 'b.anm',
              typeCrc: TypeCrc.animation,
              resLength: 0,
              values: [
                kv('float', 'Time', [sample(0, 0.0, 3), sample(2, 0.7, 4)]),
                kv('float', 'additive', [sample(0.5, 0.0), sample(1, 1.0, 1)]),
              ],
            ),
          ],
          [
            ('Jesse', [0]),
          ],
        ),
      )
      ..chore(
        'inner.chore',
        chore(
          'inner.chore',
          3,
          [
            anm('a', 20, contribution: [sample(0, 0.0, 3), sample(1, 1.0, 3)]),
            resource(
              file: 'deep.chore',
              typeCrc: TypeCrc.chore,
              resLength: 2,
              values: [
                kv('float', 'Time', [
                  sample(0, 0.0, 3),
                  sample(1, 0.3, 3),
                  sample(1.00001, 0.4, 3),
                  sample(3, 1.2, 2),
                ]),
              ],
            ),
          ],
          [
            ('Jesse', [0, 1]),
          ],
        ),
      )
      ..chore(
        'c.chore',
        chore(
          'c.chore',
          5,
          [
            anm('a', 10),
            resource(
              file: 'inner.chore',
              typeCrc: TypeCrc.chore,
              resLength: 3,
              priority: 50,
              values: [
                kv('float', 'Time', [sample(0, 0.0), sample(5, 1.0)]),
                kv('float', 'contribution', [
                  sample(0, 0.2, 4),
                  sample(2, 1.0, 3),
                  sample(4, 0.5, 2),
                ]),
              ],
            ),
            anm('b', 90),
          ],
          [
            ('Jesse', [0, 1]),
            ('Reuben', [2]),
          ],
        ),
      );
  }

  /// Every binding of [inst]'s tree, in the order of ChoreInst.update.
  List<ResourceBinding> bindingsOf(ChoreInst inst) => [
    for (final ai in inst.agents)
      for (final b in ai.bindings) ...[
        b,
        if (b.nested case final n?) ...bindingsOf(n),
      ],
  ];

  final bits = ByteData(8);
  int b64(double v) => (bits..setFloat64(0, v)).getInt64(0);

  List<Object> stateOf(ResourceBinding b) => [
    b64(b.time),
    b64(b.controller.ownContribution),
    b64(b.additiveMix),
    b64(b.choreTime),
    b64(b.controller.length),
    b.updated,
  ];

  Future<void> compare({required int workers}) async {
    chores();
    final e = engine();
    if (workers > 0) {
      e.poses.parallelClocks = 1;
      await e.poses.startWorkers(workers);
    }
    final slice = SliceIndex(fx.path);
    final d = slice.chore('c.chore')!;
    final c = Controller(length: d.length, endPause: d.endPause)
      ..looping = true
      ..play();
    final ref = ChoreInst(
      d,
      controller: c,
      sceneAgent: (n) => slice.agent(n)?.name,
      loader: slice.chore,
    );
    e.play('c.chore').looping = true;
    final dts = [1 / 30, 0.05, 0.4, 1 / 30, 0.9, 0.0001, 1 / 60, 2.5];
    for (var f = 0; f < 40; f++) {
      final dt = dts[f % dts.length];
      e.advance(dt);
      c.advance(dt);
      e.evaluateValues();
      ref.update();
      final got = bindingsOf(e.playing.first), want = bindingsOf(ref);
      expect(got.length, want.length);
      expect(got.length, 6);
      for (var i = 0; i < got.length; i++) {
        expect(got[i].controller.clock, greaterThanOrEqualTo(0));
        expect(
          stateOf(got[i]),
          stateOf(want[i]),
          reason: 'frame $f binding $i',
        );
      }
    }
    if (workers > 0) expect(e.poses.pooledRuns, greaterThan(0));
    await e.closePoses();
    for (final b in bindingsOf(e.playing.first)) {
      expect(b.controller.clock, -1);
    }
  }

  test('bindings of three depths on one isolate are ChoreInst.update\'s', () {
    return compare(workers: 0);
  });

  test('bindings of three depths on 2 workers are ChoreInst.update\'s', () {
    return compare(workers: 2);
  });
}
