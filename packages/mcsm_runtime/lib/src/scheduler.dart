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
  final _guards = <(Completer<void>, Task)>[];
  static const _taskKey = #mcsmTask;

  /// The task whose zone is current, if any.
  static Task? get currentTask => Zone.current[_taskKey] as Task?;

  /// Runtime time as of the last tick.
  double get now => _now;

  /// Whether no task waits (the game session runs none: a snapshot holds
  /// none).
  bool get idle => _waits.isEmpty && _guards.isEmpty;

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
    final task = currentTask;
    if (task != null && task._killed) throw const TaskKilled();
    final c = Completer<void>();
    _waits.add((_now + seconds, c, task));
    return c.future;
  }

  /// Completes on the next tick.
  Future<void> nextFrame() => wait(0);

  /// [f] as an await point of the current task: a killed task gets
  /// [TaskKilled] here (on the next tick, or when [f] completes) instead of
  /// resuming. Outside a task it is [f].
  Future<void> guard(Future<void> f) {
    final task = currentTask;
    if (task == null) return f;
    if (task._killed) throw const TaskKilled();
    final c = Completer<void>();
    final entry = (c, task);
    _guards.add(entry);
    f.then(
      (_) {
        if (!_guards.remove(entry)) return;
        task._killed ? c.completeError(const TaskKilled()) : c.complete();
      },
      onError: (Object e, StackTrace s) {
        if (_guards.remove(entry)) c.completeError(e, s);
      },
    );
    return c.future;
  }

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
    for (final g in [..._guards]) {
      final (c, task) = g;
      if (task._killed) {
        _guards.remove(g);
        c.completeError(const TaskKilled());
      }
    }
  }
}
