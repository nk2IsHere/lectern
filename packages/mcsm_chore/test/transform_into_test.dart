import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:test/test.dart';

/// A random unit quaternion.
List<double> _quat(math.Random r) {
  final q = [for (var k = 0; k < 4; k++) r.nextDouble() * 2 - 1];
  final n = math.sqrt(q.fold(0.0, (a, x) => a + x * x));
  return [for (final x in q) x / n];
}

void main() {
  // Control.transformInto is transformAt's arithmetic on scratch storage:
  // every tangent pair, between, on and outside the keys, bit for bit.
  test('transformInto gives transformAt bit for bit', () {
    final r = math.Random(11);
    final out = Float64List(7);
    for (var round = 0; round < 200; round++) {
      final n = 2 + r.nextInt(4);
      var t = 0.0;
      final keys = <Key<Object?>>[];
      for (var k = 0; k < n; k++) {
        t += r.nextInt(5) == 0 ? 5e-5 : 0.1 + r.nextDouble();
        keys.add(
          Key(
            t,
            Trs(_quat(r), [
              for (var c = 0; c < 3; c++) r.nextDouble() * 10 - 5,
            ]),
            1 + r.nextInt(4),
          ),
        );
      }
      final c = Control('mover', 'Transform', Curve(keys));
      for (var s = -1.0; s < t + 1; s += 0.037) {
        final want = c.transformAt(s)!;
        expect(c.transformInto(s, out), isTrue);
        final bits = Float64List.fromList([
          ...want.rotation,
          ...want.translation,
        ]).buffer.asUint64List();
        expect(out.buffer.asUint64List(), bits, reason: 'round $round at $s');
      }
    }
  });
}
