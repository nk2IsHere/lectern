@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The Ep101 trial slice (pristine; research/2026-10-13/REPORT-episode.md):
/// `$MCSM_EP101_SLICE`, or its place on the drive.
final ep101 =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('research/2026-10-13/episode/ep101/slices/adv_forestTreehouse');

void main() {
  final skip = File('$ep101/manifest.json').existsSync()
      ? false
      : 'no Ep101 slice at $ep101';

  void expectJoint(JointValue v, List<double> q, List<double> t) {
    final got = [v.rotation.x, v.rotation.y, v.rotation.z, v.rotation.w];
    for (var k = 0; k < 4; k++) {
      expect(got[k], closeTo(q[k], 2e-5), reason: 'q[$k] $got');
    }
    final gt = [v.translation.x, v.translation.y, v.translation.z];
    for (var k = 0; k < 3; k++) {
      expect(gt[k], closeTo(t[k], 2e-5), reason: 't[$k] $gt');
    }
  }

  Map<String, AgentState> playTo(ChoreEngine e, String c, double t) {
    e.play(c);
    e.advance(1 / 30);
    var s = e.evaluate();
    var now = 0.0;
    while (now < t - 1e-9) {
      final dt = (t - now).clamp(0.0, 1 / 30);
      e.advance(dt);
      now += dt;
      s = e.evaluate();
    }
    return s;
  }

  test('every Ep101 chore with a SkeletonPoseValue loads: 48 files, 73 '
      'values, all kind 8 on blocking resources at priority 100000', () {
    var files = 0, values = 0;
    for (final f in Directory('$ep101/json/chore').listSync()) {
      if (f is! File || !f.path.endsWith('.chore.json')) continue;
      if (!f.readAsStringSync().contains('SkeletonPoseValue')) continue;
      files++;
      void walk(ChoreData c) {
        for (final r in c.resources) {
          for (final p in r.poses) {
            values++;
            expect(p.kind, 8);
            expect(r.kind, ResourceKind.blocking);
            expect(r.priority, 100000);
            expect(p.bones.every((b) => b.homogeneous), isTrue);
          }
          if (r.embeddedChore case final e?) walk(e);
        }
      }

      walk(ChoreData.load(f.path));
    }
    expect((files, values), (48, 73));
  }, skip: skip);

  test('cs_competition_1 opens obj_chestDoubleForestStageD\'s lid 90.9° '
      '(Ts = (0, 0.7894, -0.6139) × |rest| 0.7126 = the rest offset)', () {
    final e = ChoreEngine(SliceIndex(ep101));
    final s = playTo(e, 'env_forestStage_cs_competition_1.chore', 3);
    expectJoint(
      s['obj_chestDoubleForestStageD']!.pose['d9b5611ea60c41c3']!, // lid
      [-0.712790, 0, 0, 0.701377],
      [0, 0.5625, -0.4375],
    );
  }, skip: skip);

  test('use_switch1_1 throws obj_switchRedstone1\'s lever on a flat (4/4) '
      'spline, eased, not linear', () {
    final e = ChoreEngine(SliceIndex(ep101));
    final s = playTo(e, 'env_templeHubInterior_use_switch1_1.chore', 0.7);
    expectJoint(
      s['obj_switchRedstone1']!.pose['5caeccb4ad9366dc']!, // lever
      [-0.114238, 0, 0, 0.993453],
      [0, 0, 0],
    );
  }, skip: skip);

  test('portalRoom_1\'s tentacle pose: flat, smooth and stepped bones', () {
    final c = ChoreData.load(
      '$ep101/json/chore/env_wildernessTile_cs_portalRoom_1.chore.json',
    );
    final p = c.resources[35].poses.single;
    final at = p.sample(27.6)!;
    // Stored space (Ts is unit length along the 2.6807 bone).
    expect(at[0].rotation[0], closeTo(0.282126, 2e-5));
    expect(at[0].rotation[1], closeTo(0.082920, 2e-5));
    expect(at[0].rotation[2], closeTo(0.025151, 2e-5));
    expect(at[0].rotation[3], closeTo(0.955456, 2e-5));
    expect(at[2].rotation[0], closeTo(0.114252, 2e-5)); // stepped: holds
    final later = p.sample(28)!;
    expect(later[0].rotation[0], closeTo(0.215005, 2e-5));
    expect(later[0].rotation[3], closeTo(0.973213, 2e-5));
  }, skip: skip);
}
