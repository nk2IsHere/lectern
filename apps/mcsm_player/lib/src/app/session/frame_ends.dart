import 'package:flutter/scheduler.dart';

/// The calls that run after each frame's paint, in order of their [add].
/// They share one persistent frame callback, which Flutter keeps for the life
/// of the app. A call that ends with [remove] is let go with its owner.
abstract final class FrameEnds {
  static final _calls = <void Function(Duration)>[];
  static bool _registered = false;

  /// Runs [call] after the paint of every frame from the next one on.
  static void add(void Function(Duration) call) {
    _calls.add(call);
    if (_registered) return;
    _registered = true;
    SchedulerBinding.instance.addPersistentFrameCallback(_run);
  }

  /// Stops [call].
  static void remove(void Function(Duration) call) => _calls.remove(call);

  static void _run(Duration at) {
    // A call may remove itself or another one meanwhile.
    for (var i = 0; i < _calls.length; i++) {
      _calls[i](at);
    }
  }
}
