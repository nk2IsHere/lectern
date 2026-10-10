import 'dart:async';

import 'package:mcsm_chore/mcsm_chore.dart';

import 'scheduler.dart';

/// A playing chore (`ChorePlay` + `Controller*`).
class ChoreHandle {
  ChoreHandle(
    this.file,
    this.controller, {
    required this.loop,
    Scheduler? scheduler,
  }) : _scheduler = scheduler {
    void finish() {
      if (!_done.isCompleted) _done.complete();
    }

    // ChorePlayAndWait wakes on the end callback (REPORT-chores §8), so an
    // end-paused chore, which keeps holding, still completes [done].
    controller.onEnded.add(finish);
    controller.onStopped.add(finish);
  }

  final Scheduler? _scheduler;

  final String file;
  final Controller controller;
  final bool loop;
  final _done = Completer<void>();

  double get time => controller.time;
  double get length => controller.length;
  int get priority => controller.priority;
  bool get isPlaying => controller.active;

  /// Completes the frame after the chore ends (end callback), or when it is
  /// killed. Awaited inside a task, it is that task's await point: a killed
  /// task does not resume from it.
  Future<void> get done => _scheduler?.guard(_done.future) ?? _done.future;

  double get timeScale => controller.timeScale;
  set timeScale(double v) => controller.timeScale = v;

  void setTime(double t) => controller.setTime(t);
  void setPercent(double p) => controller.setTime(p * controller.length);
  void pause() => controller.paused = true;
  void resume() => controller.paused = false;

  /// Fades out over [seconds], then stops.
  void fadeOut(double seconds) {
    controller.fadeTo(0, seconds);
    _fadeKill = seconds <= 0 ? 0 : seconds;
    if (seconds <= 0) kill();
  }

  double? _fadeKill;

  /// Called each tick with dt: ends a finished fade-out.
  void step(double dt) {
    if (_fadeKill case final left?) {
      _fadeKill = left - dt;
      if (_fadeKill! <= 1e-9) {
        _fadeKill = null;
        kill();
      }
    }
  }

  void kill() => controller.stop();
}
