import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/realtime/gap_stats.dart';

void main() {
  test('the percentiles match the sorted gaps to a tenth of a millisecond', () {
    final rnd = Random(7);
    final stats = GapStats();
    final all = <double>[];
    for (var i = 0; i < 50000; i++) {
      final ms = rnd.nextDouble() < 0.01
          ? 40 + rnd.nextDouble() * 2000
          : 6 + rnd.nextDouble() * 12;
      stats.add(ms);
      all.add(ms);
    }
    all.sort();
    double sorted(double p) => all[((all.length - 1) * p).round()];
    for (final p in [0.5, 0.9, 0.95, 0.99]) {
      expect(stats.percentile(p), closeTo(sorted(p), 0.051), reason: '$p');
    }
    expect(stats.count, all.length);
    expect(stats.max, all.last);
    expect(stats.over40, all.where((g) => g > 40).length);
    expect(stats.percentile(1), all.last);
  });
}
