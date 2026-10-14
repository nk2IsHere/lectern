@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// An unwrapped clip mover (an animation resource's non-additive kind-4
/// `absoluteNode` with no kind-7 T on the resource) is absolute in the
/// agent's parent space [EXE 0x7e07d5..0x7e07e6: no BlockingValue without
/// info+0x14; 0x6ed366: the relative controller bit only from resource
/// mFlags & 0x20000; 0x7e04f6: kind 4 kept under a group include while
/// 0xdd13f8 is on]. ForestStage `cs_competition_21` (master cut) keys
/// Petra's blocking off at the camera cut and lets her in-place walk cycle
/// (`skM1_minecraftGM_walk.anm`, priority 52, no T) decide her Mover until
/// the next cut: she stands at the scene origin, behind that shot's camera
/// (research/2026-10-14/REPORT-unwrapped-clip-movers.md). This pins the
/// traced rule so that it isn't "fixed" into a relative mover.
final ep101 =
    Platform.environment['MCSM_EP101_SLICE'] ??
    mcsmPath('converted/s1/slices/ep101');

/// [v] in the frame of the camera [q] at [c] (Telltale frame; the view looks
/// along +Z, REPORT-blocking-movers §2): q* · (v − c) · q.
List<double> _view(Quaternion q, Vector3 c, Vector3 v) {
  final x = -q.x, y = -q.y, z = -q.z, w = q.w;
  final p = v - c;
  final tx = 2 * (y * p.z - z * p.y);
  final ty = 2 * (z * p.x - x * p.z);
  final tz = 2 * (x * p.y - y * p.x);
  return [
    p.x + w * tx + (y * tz - z * ty),
    p.y + w * ty + (z * tx - x * tz),
    p.z + w * tz + (x * ty - y * tx),
  ];
}

void main() {
  final skip = File('$ep101/manifest.json').existsSync()
      ? false
      : 'no Ep101 slice at $ep101';

  test('cs_competition_21: Petra\'s unwrapped walk mover places her at the '
      'scene origin for exactly the camera shot that faces away from her', () {
    final e = ChoreEngine(SliceIndex(ep101));
    e.play('env_forestStage_cs_competition_21.chore');
    // Frames (30 fps) where the walk cycle decides: (0, 0, z), identity.
    final window = <int>[];
    final cams = <String>{};
    for (var i = 0; i < 12 * 30; i++) {
      e.advance(1 / 30);
      final s = e.evaluate();
      final m = s['Petra']!.mover!;
      final cam = s['cam_cutsceneChore']!.mover!;
      final atOrigin =
          m.translation.x == 0 &&
          m.translation.y == 0 &&
          m.translation.z >= 0 &&
          m.translation.z <= 1.3078 &&
          m.rotation.w == 1;
      if (!atOrigin) continue;
      window.add(i);
      expect(s['Petra']!.moverWeight, 1, reason: 'frame $i');
      cams.add(
        cam.translation.storage.map((x) => x.toStringAsFixed(3)).join(','),
      );
      // The shot frames Lukas's team (Aiden, Gill, Maya in front of it) ...
      for (final a in ['Aiden', 'Gill', 'Maya']) {
        final t = s[a]!.mover!.translation;
        expect(
          _view(cam.rotation, cam.translation, Vector3(t.x, 1.0, t.z))[2],
          greaterThan(0),
          reason: 'frame $i: $a behind the camera',
        );
      }
      // ... and faces away from the origin and from the route the
      // blocking keys mark around it (the cut-in and cut-out marks).
      for (final p in [
        Vector3(m.translation.x, 1.0, m.translation.z),
        Vector3(-5.3115, 1.0, 1.8746),
        Vector3(-7.2342, 1.0, -1.8486),
      ]) {
        expect(
          _view(cam.rotation, cam.translation, p)[2],
          lessThan(0),
          reason: 'frame $i: $p in front of the camera',
        );
      }
    }
    // One contiguous ~2.6 s run (6.3828 → 8.9923 in the file's own times).
    expect(window, isNotEmpty);
    expect(window.last - window.first + 1, window.length);
    expect(window.length, inInclusiveRange(76, 80));
    // All of it under one camera shot (cam_cutsceneChore's stepped key).
    expect(cams, {'-7.754,1.000,-3.559'});
    expect(e.problems.where((p) => p.contains('Petra')), isEmpty);
  }, skip: skip);
}
