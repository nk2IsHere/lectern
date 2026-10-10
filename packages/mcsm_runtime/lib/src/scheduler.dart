import 'dart:async';

/// Thrown into a killed task at its next wait; the task ends quietly.
class TaskKilled implements Exception {
  const TaskKilled();
}

/// A cooperative task: an async body that waits on runtime time.
class Task {
  Task._();
  bool _killed = false;
  bool _done = false;

  bool get isDone => _done;

  /// The task resumes no more: its pending wait throws [TaskKilled].
  void kill() => _killed = true;
}

/// Runs cooperative tasks on runtime time (`ThreadStart`/`Yield`/`Wait`): waits
/// resolve during the runtime tick that reaches them, never on wall time.
class Scheduler {
  double _now = 0;
  final _waits = <(double, Completer<void>, Task?)>[];
  static const _taskKey = #mcsmTask;

  /// Runtime time as of the last tick.
  double get now => _now;

  /// Starts [body] as a task; it runs synchronously up to its first wait.
  Task start(Future<void> Function() body) {
    final task = Task._();
    runZoned(() async {
      try {
        await body();
      } on TaskKilled {
        // Killed: ends here.
      } finally {
        task._done = true;
      }
    }, zoneValues: {_taskKey: task});
    return task;
  }

  /// Completes on the first tick at or after now + [seconds].
  Future<void> wait(double seconds) {
    final task = Zone.current[_taskKey] as Task?;
    if (task != null && task._killed) throw const TaskKilled();
    final c = Completer<void>();
    _waits.add((_now + seconds, c, task));
    return c.future;
  }

  /// Completes on the next tick.
  Future<void> nextFrame() => wait(0);

  /// Resolves the waits due at [now] (killed tasks get [TaskKilled]).
  void tick(double now) {
    _now = now;
    final due = [..._waits];
    for (final w in due) {
      final (at, c, task) = w;
      if (task != null && task._killed) {
        _waits.remove(w);
        c.completeError(const TaskKilled());
      } else if (at <= now + 1e-9) {
        _waits.remove(w);
        c.complete();
      }
    }
  }
}
