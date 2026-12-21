// Fills a property store to the size of an S2 episode and prints each call
// that takes more than 1 ms, such as a grow of the store's rows. The
// arguments are the sets, the keys of each set and the sets between two
// load points, 120,000, 8 and 0 by default. A load point calls
// `PropertyStore.growAhead`, and 0 has none. Each set has one parent and
// asks it for a key that it lacks. AOT code is timed with an executable
// from `dart compile exe benchmark/prop_grow.dart -o prop_grow`.
import 'dart:io';

import 'package:mcsm_runtime/mcsm_runtime.dart';

void main(List<String> args) {
  final sets = args.isEmpty ? 120000 : int.parse(args[0]);
  final keys = args.length < 2 ? 8 : int.parse(args[1]);
  final every = args.length < 3 ? 0 : int.parse(args[2]);
  final store = PropertyStore();
  final base = store.named('base');
  for (var i = 0; i < 20; i++) {
    base.setLocal(i + 1, 'int32', i);
  }
  final kept = <PropSet>[];
  final sw = Stopwatch()..start();
  final all = Stopwatch()..start();
  void timed(String what, int n, void Function() f) {
    sw.reset();
    f();
    final us = sw.elapsedMicroseconds;
    if (us > 1000) stdout.writeln('$what at set $n: ${us / 1000} ms');
  }

  for (var n = 0; n < sets; n++) {
    if (every > 0 && n % every == 0) timed('load point', n, store.growAhead);
    late PropSet s;
    timed('named', n, () => s = store.named('s$n'));
    timed('parent', n, () => s.addParent(base));
    for (var i = 0; i < keys; i++) {
      final k = (n * 7919 + i + 100) * -0x61c8864680b583eb;
      timed('set', n, () => s.setLocal(k, 'int32', n + i));
    }
    timed('get', n, () => s.get(5000 + n));
    kept.add(s);
  }
  stdout
    ..writeln('$sets sets in ${all.elapsedMilliseconds} ms')
    ..writeln(
      'resident ${ProcessInfo.currentRss >> 20} MB, '
      'at most ${ProcessInfo.maxRss >> 20} MB',
    );
}
