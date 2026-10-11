@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_runtime/d1.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/slice.dart';

/// research/2026-10-11/sp3g/REPORT-lookat.txt §3 and §4.5, on the footage
/// path (choice 1 picked at 19 s).
void main() {
  final skip = File('$slicePath/manifest.json').existsSync()
      ? false
      : 'no slice at $slicePath';
  final head = symbolOf('head'), eyeL = symbolOf('eye_L');
  const pick = D1Pick(1, 19.0);

  test('the look-at targets exist at scene open, at the character\'s root '
      '· (0, 1.5, 1.5) (GenerateLookAtTargets, LA §1.1)', () {
    final rt = Runtime(SliceIndex(slicePath));
    rt.scheduler.start(() => runD1(rt, pick: pick));
    expect(rt.slice.agent('obj_lookAtJesse'), isNotNull);
    expect(rt.slice.agent('obj_lookAtJesseEyes'), isNotNull);
    expect(rt.slice.agent('obj_lookAtReuben'), isNotNull);
    final want = rt.world.worldOf('Jesse').transformed3(Vector3(0, 1.5, 1.5));
    for (final t in ['obj_lookAtJesse', 'obj_lookAtJesseEyes']) {
      final got = rt.world.worldOf(t).getTranslation();
      expect((got - want).length, lessThan(1e-6), reason: t);
    }
  }, skip: skip);

  test(
    'D1: Jesse\'s pupils (stage 2) slide hard screen-left at 26/29/37 s; his '
    'head layer is masked through 2.5–40 s; Olivia\'s stage-0 head is ~0 '
    'at 15.25/16 s',
    () async {
      final rt = Runtime(SliceIndex(slicePath));
      // The same run without targets: no look-at layer is ever solved.
      final off = Runtime(SliceIndex(slicePath))..generateLookAtTargets = false;
      rt.scheduler.start(() => runD1(rt, pick: pick));
      off.scheduler.start(() => runD1(off, pick: pick));
      final pending = [15.25, 16.0, 17.5, 26.0, 29.0, 37.0];
      final seen = <double>[];
      var headDiff = 0.0;
      while (rt.time < 40) {
        await rt.tick(1 / 60);
        await off.tick(1 / 60);
        if (rt.time >= 2.5) {
          final a = rt.states['Jesse']!.pose[head]!;
          final b = off.states['Jesse']!.pose[head]!;
          for (final d in [
            (a.rotation - b.rotation).length,
            (a.translation - b.translation).length,
          ]) {
            if (d > headDiff) headDiff = d;
          }
        }
        if (pending.isEmpty || rt.time < pending.first - 1e-9) continue;
        final t = pending.removeAt(0);
        seen.add(t);
        final jesse = rt.debugLookAt['Jesse']!;
        final s = rt.states['Jesse']!;
        // The clip's stored-space slide reaches the local pose through
        // eye_L's bone rule (T + R·(S·(Q·Ta))). Ep101's
        // jesse_eyes_lookRightLeft_add is a 2-sample CSPK (−0.075 at 0 s,
        // +0.075 at 2 s) played linearly (0x843910, visual.md), so x = −1
        // (anim t = 0.2870478 · 2 s) gives −0.075 + 0.15 · 0.2870478. The
        // research probe's −0.0450 read Ep105+'s eased 61-sample re-export.
        const stored = -0.075 + 0.15 * 0.2870478;
        final sk = rt.slice.skeleton('skM1_jesse')!;
        final ops = sk.jointOps[sk.indexOf(eyeL)!];
        final abs = s.absolutePose[eyeL]!;
        double local(double stored) =>
            ops
                .applyAdditive(
                  abs,
                  JointValue(Quaternion.identity(), Vector3(stored, 0, 0)),
                )
                .translation
                .x -
            abs.translation.x;
        final slide = s.pose[eyeL]!.translation.x - abs.translation.x;
        if (t == 15.25 || t == 16.0) {
          expect(
            rt.debugLookAt['Olivia']![0]!.x.abs(),
            lessThan(0.02),
            reason: 'Olivia stage 0 at $t',
          );
        } else if (t == 17.5) {
          expect(jesse[2]!.x, closeTo(-0.453, 0.05), reason: 'eyes at $t');
        } else {
          expect(jesse[2]!.x, closeTo(-1, 0.02), reason: 'eyes at $t');
          expect(
            slide,
            closeTo(local(stored), 0.002),
            reason: 'eye_L stored T.x $stored at $t',
          );
        }
      }
      expect(seen, [15.25, 16.0, 17.5, 26.0, 29.0, 37.0]);
      expect(headDiff, lessThan(1e-4), reason: 'head layer masked');
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
