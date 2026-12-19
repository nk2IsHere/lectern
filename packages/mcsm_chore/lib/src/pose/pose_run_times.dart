import 'dart:typed_data';

/// The kinds of the pose store's runs that [RunTimes] times, the poses
/// pass's walk that writes their records and their copy into the store.
enum PoseRunKind { clocks, routing, roots, valueMix, poseMix, walk, copy }

/// The pose store's runs timed by kind and by where they ran, on the
/// engine's isolate or on the workers, for the choice of the least work that
/// goes to the workers. Only tools set it.
final class RunTimes {
  final _stopwatch = Stopwatch()..start();
  final _count = Int64List(PoseRunKind.values.length * 2);
  final _ticks = Int64List(PoseRunKind.values.length * 2);

  /// The clock's ticks now, the start of a run.
  @pragma('vm:prefer-inline')
  int now() => _stopwatch.elapsedTicks;

  /// Notes a run of [kind] that started at [start], on the workers with
  /// [pooled].
  void add(PoseRunKind kind, bool pooled, int start) {
    final i = kind.index * 2 + (pooled ? 1 : 0);
    _count[i]++;
    _ticks[i] += _stopwatch.elapsedTicks - start;
  }

  // alloc-cold: a summary at the end of a run
  /// Each kind's runs on the isolate and on the workers, with their count,
  /// their mean µs and their µs over [frames] frames.
  List<String> summary(int frames) {
    final f = _stopwatch.frequency;
    return [
      for (final k in PoseRunKind.values)
        for (final pooled in [false, true])
          if (_count[k.index * 2 + (pooled ? 1 : 0)] case final n when n > 0)
            'run times ${k.name} ${pooled ? 'workers' : 'isolate'}: $n runs, '
                'mean ${(_ticks[k.index * 2 + (pooled ? 1 : 0)] * 1e6 / f / n).toStringAsFixed(1)} µs, '
                '${(_ticks[k.index * 2 + (pooled ? 1 : 0)] * 1e6 / f / frames).toStringAsFixed(1)} µs a frame',
    ];
  }
}
