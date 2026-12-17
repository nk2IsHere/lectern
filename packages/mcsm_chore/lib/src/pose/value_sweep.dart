import 'dart:typed_data';

/// The runs of the value mix timed on the engine's isolate and on the
/// workers, both over the same records, for the choice of the least rows
/// that go to the workers.
final class ValueSweep {
  final _stopwatch = Stopwatch();
  var _rows = Int32List(4096);
  var _serial = Float64List(4096), _pooled = Float64List(4096);
  int count = 0;

  /// Times [serial] and [pooled], in an order that alternates by run, and
  /// notes them with the run's [rows].
  void time(int rows, void Function() serial, void Function() pooled) {
    final sw = _stopwatch;
    double us(void Function() f) {
      sw
        ..reset()
        ..start();
      f();
      sw.stop();
      return sw.elapsedTicks * 1e6 / sw.frequency;
    }

    final double s, p;
    if (count.isEven) {
      s = us(serial);
      p = us(pooled);
    } else {
      p = us(pooled);
      s = us(serial);
    }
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

  // alloc-cold: a summary at the end of a run
  /// The runs by rows, from 1 to 7, 8 to 15 and so on by powers of two: the
  /// count and the median µs on the engine's isolate and on the workers.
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
