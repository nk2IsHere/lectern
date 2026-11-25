@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Walk paths (`CompressedPathBlockingValue`) on the Ep101 trial slice
/// (`$MCSM_EP101_SLICE`, as skeleton_pose_data_test). Expected values from
/// an independent Python reference.
final ep101 =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('research/2026-10-13/episode/ep101/slices/adv_forestTreehouse');

void main() {
  final skip = File('$ep101/manifest.json').existsSync()
      ? false
      : 'no Ep101 slice at $ep101';

  void expectQT(PathTransform v, List<double> q, List<double> t) {
    final d = [
      for (var k = 0; k < 4; k++) v.rotation[k] * q[k],
    ].reduce((a, b) => a + b);
    for (var k = 0; k < 4; k++) {
      expect(v.rotation[k] * d.sign, closeTo(q[k], 2e-5), reason: 'q $v');
    }
    for (var k = 0; k < 3; k++) {
      expect(v.translation[k], closeTo(t[k], 2e-5), reason: 't $v');
    }
  }

  PathTransform mover(AgentState s) {
    final m = s.mover!;
    return (
      rotation: [m.rotation.x, m.rotation.y, m.rotation.z, m.rotation.w],
      translation: [m.translation.x, m.translation.y, m.translation.z],
    );
  }

  /// Plays [c] at 30 fps to chore time [frames]/30.
  AgentState playTo(String c, String agent, int frames) {
    final e = ChoreEngine(SliceIndex(ep101));
    e.play(c);
    late Map<String, AgentState> s;
    for (var i = 0; i <= frames; i++) {
      e.advance(1 / 30);
      s = e.evaluate();
    }
    expect(
      e.problems.where((p) => p.contains('walk path')),
      isEmpty,
      reason: '${e.problems}',
    );
    return s[agent]!;
  }

  test('every Ep101 chore with a walk path loads: 19 files, 27 paths, all '
      'pathDistanceNode (kind 4, 0x4080100) of the owning chore agent, on a '
      'path blocking resource (90000) or an empty Loco chore resource', () {
    var files = 0, values = 0, agentRes = 0, loco = 0, timed = 0;
    for (final f in sliceListing(ep101, 'json/chore')) {
      if (f is! File || !f.path.endsWith('.chore.json')) continue;
      if (!f.readAsStringSync().contains('CompressedPathBlockingValue')) {
        continue;
      }
      files++;
      final c = ChoreData.load(f.path);
      for (final (i, r) in c.resources.indexed) {
        for (final p in r.paths) {
          values++;
          expect(p.name, 'pathDistanceNode');
          expect(p.kind, 4);
          expect(p.flags, 0x4080100);
          final owners = [
            for (final a in c.agents)
              if (a.resources.contains(i)) a.name,
          ];
          expect(
            owners.any((a) => a == p.agent || symbolOf(a) == p.agent),
            isTrue,
            reason: '${f.path} $i ${p.agent} $owners',
          );
          expect(p.keys.every((k) => k.focusAgent == null), isTrue);
          if (r.kind == ResourceKind.pathBlocking) {
            agentRes++;
            expect(r.priority, 90000);
          } else {
            loco++;
            expect(r.kind, ResourceKind.chore);
            final e = r.embeddedChore!;
            expect(e.name, contains('_Loco'));
            expect(e.resources, isEmpty);
            if (!r.controls['Time']!.values.isEmpty) timed++;
          }
        }
      }
    }
    expect(files, 19);
    expect(values, 27);
    expect((agentRes, loco), (13, 14));
    expect(timed, 1); // env_wilderness_cs_skeletonArrow_1
  }, skip: skip);

  test('a Loco resource\'s path is keyed in its chore\'s time, not the '
      'resource\'s (hence the parent controller)', () {
    final c = ChoreData.load(
      sliceFile(
        ep101,
        'json/chore/env_wilderness_cs_skeletonArrow_1.chore.json',
      ),
    );
    final r = c.resources[62];
    final keys = r.paths.single.path.values.keys;
    final time = r.controls['Time']!.values.keys;
    // Time maps chore 4.33..7.60 s to resource 0..0.87 s (length 1); the
    // path's 92 samples run from 4.33 to 7.34 s.
    expect(keys, hasLength(92));
    expect(keys.first.time, closeTo(time.first.time, 1e-4));
    expect(keys.last.time, inInclusiveRange(time.first.time, time.last.time));
    expect(r.resLength, 1);
  }, skip: skip);

  test('bg_townFair_choreplay_freeWalk02 (Reuben, Loco resource) at 2 s: the '
      'path, faced along it', () {
    final c = ChoreData.load(
      sliceFile(
        ep101,
        'json/chore/bg_townFair_choreplay_freeWalk02.chore.json',
      ),
    );
    final p = c.resources[1].paths.single;
    const id = (rotation: [0.0, 0.0, 0.0, 1.0], translation: [0.0, 0.0, 0.0]);
    const t = [-9.479161, 0.000018, 16.763121];
    // dt·D ≥ 1: the facing itself.
    expectQT(p.evaluate(2, node: (id, id), previous: [0, 0, 0, 1], dt: 1)!, [
      0,
      -0.452684,
      0,
      0.891671,
    ], t);
    // One 30 fps frame from the facing at 2 − 1/30.
    expectQT(
      p.evaluate(
        2,
        node: (id, id),
        previous: [0, -0.435206, 0, 0.900331],
        dt: 1 / 30,
      )!,
      [0, -0.442509, 0, 0.896764],
      t,
    );
    // Played at 30 fps: the damped turn lags the facing by about 3°.
    expectQT(
      mover(playTo('bg_townFair_choreplay_freeWalk02.chore', 'Reuben', 60)),
      [0, -0.429768, 0, 0.902939],
      t,
    );
  }, skip: skip);

  test('adv_townFair_genericCharactersStage2 at 5 s: GenericMaleFair06\'s '
      'path blocking resource moves him', () {
    expectQT(
      mover(
        playTo(
          'adv_townFair_genericCharactersStage2.chore',
          'GenericMaleFair06',
          150,
        ),
      ),
      [0, 0.010535, 0, -0.999945],
      [-23.027962, 0, 8.216830],
    );
  }, skip: skip);
}
