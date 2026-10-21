// FloatCurve.evalFloat's fast paths (past the ends, the last segment) give
// the binary search's answers bit for bit.
import 'dart:math';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

/// evalFloat before the fast paths.
double reference(List<Key<double>> keys, double t) {
  final n = keys.length;
  if (n == 0) return 0;
  var lo = 0, hi = n - 1, i = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (keys[mid].time <= t) {
      i = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (i < 0) return keys[0].value;
  if (i >= n - 1) return keys[n - 1].value;
  final t0 = keys[i].time, t1 = keys[i + 1].time;
  final span = t1 - t0;
  final v0 = keys[i].value, v1 = keys[i + 1].value;
  if (span <= 0) return v1;
  final tan0 = keys[i].tangent;
  if (tan0 == 1) return v0;
  final s = (t - t0) / span;
  final p0 = switch (tan0) {
    3 => i > 0 ? keys[i - 1].value : v0,
    4 => v1,
    _ => 2 * v0 - v1,
  };
  final p3 = switch (keys[i + 1].tangent) {
    3 => i + 2 < n ? keys[i + 2].value : v1,
    4 => v0,
    _ => 2 * v1 - v0,
  };
  final s2 = s * s, s3 = s2 * s;
  return 0.5 *
      (2 * v0 +
          (-p0 + v1) * s +
          (2 * p0 - 5 * v0 + 4 * v1 - p3) * s2 +
          (-p0 + 3 * v0 - 3 * v1 + p3) * s3);
}

int bits(double x) => (ByteData(8)..setFloat64(0, x)).getUint64(0);

void main() {
  test('evalFloat matches the plain binary search', () {
    final rnd = Random(99);
    for (var round = 0; round < 3000; round++) {
      final n = rnd.nextInt(7);
      final times = [for (var i = 0; i < n; i++) rnd.nextDouble() * 4];
      switch (rnd.nextInt(5)) {
        case 0: // unsorted as drawn
          break;
        case 1: // duplicates
          times.sort();
          if (n > 1) times[n ~/ 2] = times[n ~/ 2 - 1];
        case 2:
          times.sort();
          if (n > 0) times[rnd.nextInt(n)] = double.nan;
        default:
          times.sort();
      }
      final keys = [
        for (final t in times)
          Key(t, rnd.nextDouble() * 2 - 1, 1 + rnd.nextInt(4)),
      ];
      final c = Curve(keys);
      for (var q = 0; q < 60; q++) {
        final t = switch (rnd.nextInt(10)) {
          0 => double.nan,
          1 => -1.0,
          2 => 9.0,
          3 when n > 0 => times[rnd.nextInt(n)],
          _ => rnd.nextDouble() * 4.4 - 0.2,
        };
        expect(
          bits(c.evalFloat(t)),
          bits(reference(keys, t)),
          reason: 'round $round t $t times $times',
        );
      }
    }
  });
}
