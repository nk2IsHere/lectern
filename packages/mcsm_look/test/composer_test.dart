import 'dart:math' as math;

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// composer_ref.py `yaw_quat` / `yaw_of`, in the exe's convention (0x675a00
/// rotates by q·v·q*). vector_math's `Quaternion.rotated` applies the inverse,
/// so it isn't used here.
Quaternion yaw(double deg) {
  final h = deg * math.pi / 360;
  return Quaternion(0, math.sin(h), 0, math.cos(h));
}

double yawOf(Quaternion q) {
  // (0, 0, 1) rotated by q·v·q*.
  final fx = 2 * (q.x * q.z + q.w * q.y);
  final fz = 1 - 2 * (q.x * q.x + q.y * q.y);
  return math.atan2(fx, fz) * 180 / math.pi;
}

ComposerCamera cam(String n, Vector3 p, double y) =>
    ComposerCamera(n, p, yaw(y), 60);

void main() {
  test('UpdateRig after a camera switch clamps the rig yaw (composer_ref.py '
      'treehouse table: authored 123°, key 110°, fill 80°)', () {
    final table = {
      -170.0: 123.0,
      0.0: 123.0,
      20.0: 123.0,
      23.5: 123.5,
      25.0: 125.0,
      28.0: 128.0,
      32.9: 132.9,
      40.0: 123.0,
      90.0: 123.0,
      200.0: 123.0,
      215.0: 115.0,
      220.0: 120.0,
      224.0: 123.0,
    };
    for (final MapEntry(key: c, value: rig) in table.entries) {
      final k = LightComposer(
        rigPosition: Vector3.zero(),
        rigRotation: yaw(123),
      );
      k.update(cam('a', Vector3(0, 1, 0), 0), 1 / 30);
      k.update(cam('b', Vector3(5, 1, 0), c), 1 / 30);
      for (var i = 0; i < 6; i++) {
        k.update(cam('b', Vector3(5, 1, 0), c), 1 / 30);
        k.consumeFrame();
      }
      final got = (yawOf(k.rigRotation) - rig + 540) % 360 - 180;
      expect(got, closeTo(0, 1e-3), reason: 'camera yaw $c');
      expect(k.rigPosition, Vector3(5, 1, 0));
    }
  });

  test('a camera switch holds 4 frames unrendered; a second switch inside '
      'the hold extends it to max(gDelay, 4), never shorter (RF4)', () {
    final k = LightComposer(rigPosition: Vector3.zero(), rigRotation: yaw(123));
    k.update(cam('a', Vector3.zero(), 0), 1 / 30);
    k.update(cam('b', Vector3.zero(), 0), 1 / 30);
    expect(k.renderHold, 4);
    expect(k.consumeFrame(), isFalse);
    expect(k.consumeFrame(), isFalse);
    expect(k.renderHold, 2);
    k.update(cam('c', Vector3.zero(), 0), 1 / 30);
    expect(k.renderHold, 4);
    for (var i = 0; i < 4; i++) {
      expect(k.consumeFrame(), isFalse);
    }
    expect(k.consumeFrame(), isTrue);
  });

  test('within one camera, a jump faster than the detector speed is a cut '
      'and the rig follows; slow motion is not', () {
    final k = LightComposer(rigPosition: Vector3.zero(), rigRotation: yaw(123));
    var p = Vector3(0, 1, 0);
    for (var i = 0; i < 6; i++) {
      k.update(cam('a', p, 0), 1 / 30);
      k.consumeFrame();
    }
    expect(k.rigPosition, Vector3(0, 1, 0));
    // 3 u/s: under the 25 u/s detector.
    for (var i = 0; i < 5; i++) {
      p = p + Vector3(0.1, 0, 0);
      k.update(cam('a', p, 0), 1 / 30);
      k.consumeFrame();
    }
    expect(k.rigPosition, Vector3(0, 1, 0));
    // 300 u/s: a cut (≥ the rig's 150), so UpdateRig moves the rig.
    p = p + Vector3(10, 0, 0);
    k.update(cam('a', p, 0), 1 / 30);
    expect(k.rigPosition.x, closeTo(p.x, 1e-6));
  });
}
