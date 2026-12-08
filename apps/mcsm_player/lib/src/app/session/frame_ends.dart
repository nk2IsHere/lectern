import 'package:flutter/scheduler.dart';

/// The calls that run after each frame's paint, in order of their [add].
/// They share one persistent frame callback, which Flutter keeps for the life
/// of the app. A call that ends with [remove] is let go with its owner.
abstract final class FrameEnds {
  static final _calls = <void Function(Duration)>[];
  static bool _registered = false;
  static bool _running = false;
  static bool _gaps = false;

  /// Runs [call] after the paint of every frame from the next one on.
  static void add(void Function(Duration) call) {
    _calls.add(call);
    if (_registered) return;
    _registered = true;
    SchedulerBinding.instance.addPersistentFrameCallback(_run);
  }

  /// Stops [call], also from within a call.
  static void remove(void Function(Duration) call) {
    final i = _calls.indexOf(call);
    if (i < 0) return;
    if (!_running) {
      _calls.removeAt(i);
      return;
    }
    // The calls after it still run in this frame.
    _calls[i] = _skip;
    _gaps = true;
  }

  static void _skip(Duration _) {}

  static void _run(Duration at) {
    _running = true;
    for (var i = 0; i < _calls.length; i++) {
      _calls[i](at);
    }
    _running = false;
    if (!_gaps) return;
    _gaps = false;
    _calls.removeWhere((c) => c == _skip);
  }
}
