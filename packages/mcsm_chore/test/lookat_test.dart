import 'dart:math' as math;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// research/2026-10-11/sp3g/REPORT-lookat.txt §2.4 (0x826c50) and §2.7.
void main() {
  LookAtConstraint lim(double lr, double up, {double? down}) =>
      LookAtConstraint(maxLR: lr, minLR: -lr, maxUp: up, minUp: -(down ?? up));
  final head = [lim(170, 80)];
  final eyes = [lim(45, 20)];
  final d10 = 10 * math.pi / 180, d5 = 5 * math.pi / 180;

  final cases = <(String, Vector3, double, double, double, double, double)>[
    // name, d, yaw, pitch, head x, head y, eye x
    ('ahead', Vector3(0, 0, 1), 0, 0, 0, 0, 0),
    ('45 left', Vector3(1, 0, 1), 45, 0, 0.2647, 0, 1),
    ('45 right', Vector3(-1, 0, 1), -45, 0, -0.2647, 0, -1),
    ('up 45', Vector3(0, 1, 1), 0, 45, 0, 0.5625, 0),
    ('down 30', Vector3(0, -0.5773503, 1), 0, -30, 0, -0.375, 0),
    ('exactly behind (sign(0) = 0)', Vector3(0, 0, -1), 0, 0, 0, 0, 0),
    ('just right of behind', Vector3(-0.001, 0, -1), -179.94, 0, -1, 0, -1),
    (
      '10 left 5 up',
      Vector3(math.sin(d10), math.tan(d5), math.cos(d10)),
      10,
      5,
      0.0588,
      0.0625,
      0.2222,
    ),
  ];
  for (final (name, d, yaw, pitch, hx, hy, ex) in cases) {
    test('the §2.7 table: $name', () {
      final s = solveLookAt(d, head);
      expect(s.yaw, closeTo(yaw, 0.01), reason: 'yaw');
      expect(s.pitch, closeTo(pitch, 0.01), reason: 'pitch');
      expect(s.x, closeTo(hx, 1e-4), reason: 'head x');
      expect(s.y, closeTo(hy, 1e-4), reason: 'head y');
      expect(solveLookAt(d, eyes).x, closeTo(ex, 1e-4), reason: 'eye x');
    });
  }

  test('a head axis chore plays at (x + 1)/2 of its length', () {
    expect(axisTime(0.2647, 2.6667), closeTo(1.6863, 1e-3));
    expect(axisTime(-1, 2.6667), 0);
    expect(axisTime(1, 2.6667), closeTo(2.6667, 1e-9));
  });

  test('up 45 for the eyes clamps to 20: y = 1', () {
    expect(solveLookAt(Vector3(0, 1, 1), eyes).y, 1);
  });

  test('asymmetric UD [−50, 70]: −25 → −0.5, +35 → +0.5; Olivia ±25: up 10 '
      '→ 0.4', () {
    final reuben = [
      LookAtConstraint(maxLR: 60, minLR: -60, maxUp: 70, minUp: -50),
    ];
    final r25 = -25 * math.pi / 180, r35 = 35 * math.pi / 180;
    expect(
      solveLookAt(Vector3(0, math.sin(r25), math.cos(r25)), reuben).y,
      closeTo(-0.5, 1e-6),
    );
    expect(
      solveLookAt(Vector3(0, math.sin(r35), math.cos(r35)), reuben).y,
      closeTo(0.5, 1e-6),
    );
    final r10 = 10 * math.pi / 180;
    expect(
      solveLookAt(Vector3(0, math.sin(r10), math.cos(r10)), [lim(45, 25)]).y,
      closeTo(0.4, 1e-6),
    );
  });

  test('the rate limit (Max/s ≠ 0): 300°/s at 1/30 s from 0 toward 45 left → '
      'yawC 10, x 0.1667 (LR ±60)', () {
    final s = solveLookAt(
      Vector3(1, 0, 1),
      [lim(60, 50)],
      maxPerSecond: 300,
      previous: const LookAtSolution(0, 0, 0, 0, 0, 0),
      dt: 1 / 30,
    );
    expect(s.yawC, closeTo(10, 1e-6));
    expect(s.x, closeTo(0.1667, 1e-4));
  });

  test('with two constraints the nearer one wins, and its fixed offsets are '
      'added', () {
    final s = solveLookAt(
      Vector3(math.sin(30 * math.pi / 180), 0, math.cos(30 * math.pi / 180)),
      [
        LookAtConstraint(maxLR: 10, minLR: -10, maxUp: 10, minUp: -10),
        LookAtConstraint(
          maxLR: 50,
          minLR: -50,
          maxUp: 10,
          minUp: -10,
          lrOffset: 5,
        ),
      ],
    );
    // 57.2957764 is the exe's float constant: within 1e-5 of exact.
    expect(s.yawC, closeTo(35, 1e-5));
    expect(s.x, closeTo(35 / 50, 1e-6));
  });

  test('no constraints: yawC = pitchC = 0', () {
    final s = solveLookAt(Vector3(1, 0, 1), const []);
    expect((s.yawC, s.pitchC, s.x, s.y), (0.0, 0.0, 0.0, 0.0));
  });
}
