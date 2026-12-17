import 'dart:typed_data';

import 'package:prismarine_ecs/prismarine_ecs.dart' show Schedule;

/// The runs of the value mix timed on the engine's isolate and on the
/// workers, both over the same records, for the choice of the least rows
/// that go to the workers.
final class ValueSweep {
  final _stopwatch = Stopwatch();
  var _rows = Int32List(4096);
  var _serial = Float64List(4096), _pooled = Float64List(4096);
  int count = 0;

  /// Runs and times [serial] and [pooled], in an order that alternates by
  /// run, and notes them with the run's [rows].
  void time(int rows, Schedule serial, Schedule pooled) {
    final first = count.isEven ? serial : pooled;
    final a = _run(first), b = _run(count.isEven ? pooled : serial);
    final s = count.isEven ? a : b, p = count.isEven ? b : a;
    if (count == _rows.length) {
      // alloc: a sweep longer than any before
      _rows = Int32List(count * 2)..setAll(0, _rows);
      // alloc: a sweep longer than any before
      _serial = Float64List(count * 2)..setAll(0, _serial);
      // alloc: a sweep longer than any before
      _pooled = Float64List(count * 2)..setAll(0, _pooled);
    }
    _rows[count] = rows;
    _serial[count] = s;
    _pooled[count] = p;
    count++;
  }

  double _run(Schedule s) {
    final sw = _stopwatch
      ..reset()
      ..start();
    s.run();
    sw.stop();
    // alloc: a sweep's timing, which no frame of the game runs
    return sw.elapsedTicks * 1e6 / sw.frequency;
  }

  // alloc-cold: a summary at the end of a run
  /// The runs by rows, from 1 to 7, 8 to 15 and so on by powers of two, with
  /// their count and the median µs on the engine's isolate and on the
  /// workers.
  List<String> summary() {
    final out = <String>[];
    for (var lo = 1; lo <= 4096; lo *= 2) {
      final hi = lo == 1 ? 8 : lo * 2;
      if (lo > 1 && lo < 8) continue;
      final s = <double>[], p = <double>[];
      for (var i = 0; i < count; i++) {
        if (_rows[i] < lo || _rows[i] >= hi) continue;
        s.add(_serial[i]);
        p.add(_pooled[i]);
      }
      if (s.isEmpty) continue;
      s.sort();
      p.sort();
      out.add(
        'value sweep rows ${lo == 1 ? 1 : lo}-${hi - 1}: ${s.length} runs, '
        'median ${s[s.length ~/ 2].toStringAsFixed(1)} µs on the isolate, '
        '${p[p.length ~/ 2].toStringAsFixed(1)} µs on the workers',
      );
    }
    return out;
  }
}
