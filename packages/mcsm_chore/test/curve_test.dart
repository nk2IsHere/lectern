import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

Curve<double> f(List<(double, double, int)> keys) =>
    Curve([for (final (t, v, m) in keys) Key(t, v, m)]);

void main() {
  test('holds the first value before and the last after', () {
    final c = f([(0, 0, 2), (1, 10, 2)]);
    expect(c.evalFloat(-1), 0);
    expect(c.evalFloat(2), 10);
  });

  test('linear (mode 2) both sides is a lerp', () {
    expect(f([(0, 0, 2), (1, 10, 2)]).evalFloat(0.5), closeTo(5, 1e-9));
  });

  test('a stepped start key (mode 1) holds its value', () {
    final c = f([(0, 0, 1), (1, 10, 2)]);
    expect(c.evalFloat(0.99), 0);
    expect(c.evalFloat(1), 10);
  });

  test('flat (mode 4) both sides eases: zero tangents', () {
    // Hermite with zero tangents at s = 0.25: 10·(3s² − 2s³) = 1.5625.
    expect(f([(0, 0, 4), (1, 10, 4)]).evalFloat(0.25), closeTo(1.5625, 1e-9));
  });

  test('smooth (mode 3) is Catmull-Rom through the neighbouring keys', () {
    final c = f([(0, 0, 3), (1, 10, 3), (2, 0, 3), (3, 10, 3)]);
    // p0=0, v0=10, v1=0, p3=10 at s=0.25:
    // 0.5·(20 + 0·s + (−60)s² + 40s³) = 8.4375
    expect(c.evalFloat(1.25), closeTo(8.4375, 1e-9));
  });

  test(
    'a mixed linear→flat segment: linear side control point is 2v0 − v1',
    () {
      // m0 = v1 − v0 = 10, m1 = 0: Hermite at s=0.5 → 6.25.
      expect(f([(0, 0, 2), (1, 10, 4)]).evalFloat(0.5), closeTo(6.25, 1e-9));
    },
  );

  test(
    'one key is constant; equal times take the later key from that time',
    () {
      expect(f([(1, 7, 2)]).evalFloat(-3), 7);
      expect(f([(1, 7, 2)]).evalFloat(5), 7);
      final c = f([(0, 0, 2), (1, 5, 2), (1, 10, 2)]);
      expect(c.evalFloat(0.5), closeTo(2.5, 1e-9));
      expect(c.evalFloat(1), 10);
    },
  );

  test('non-numeric values step: the last key at or before t', () {
    final c = Curve([
      Key(0.0, 'U', 1),
      Key(0.2, 'Default', 1),
      Key(0.5, 'AA', 1),
    ]);
    expect(c.step(-1), 'U');
    expect(c.step(0.19), 'U');
    expect(c.step(0.2), 'Default');
    expect(c.step(9), 'AA');
  });

  test(
    'an empty float curve evaluates to 0 (0x5bd1d0: value and contribution 0)',
    () {
      expect(Curve<double>([]).evalFloat(1.5), 0);
    },
  );
}
