// Condition-set instances (DlgConditionSetInstance 0x9c6710; REPORT-executor
// Q8, REPORT-rules Q2).
import 'package:mcsm_snap/mcsm_snap.dart';

import '../model/conditions.dart';
import 'manager.dart';

/// Every condition of a set, instantiated and enabled at creation: an input
/// takes a fresh id (unselected), a time condition starts its timer.
class ConditionSetInstance {
  ConditionSetInstance(this._m, this.conditions)
    : _ids = [
        for (final c in conditions)
          if (c is InputCondition) _m.state.allocateInput() else null,
      ],
      _elapsed = List.filled(conditions.length, 0.0),
      _last = List.filled(conditions.length, _m.host.clock),
      _released = false,
      _paused = false;

  /// A condition set a snapshot's restore makes, with its state.
  ConditionSetInstance.snapNew(
    this._m,
    this.conditions,
    this._ids,
    this._elapsed,
    this._last,
    this._released,
    this._paused,
  );

  /// A snapshot of the set's state (the conditions come from its owner).
  void snapWrite(SnapWriter w) {
    w
      ..list(_ids, w.intOrNull)
      ..doubles(_elapsed)
      ..doubles(_last)
      ..boolean(_released)
      ..boolean(_paused);
  }

  static ConditionSetInstance snapRead(
    SnapReader r,
    DlgManager m,
    List<FlowCondition> conditions,
  ) => ConditionSetInstance.snapNew(
    m,
    conditions,
    r.list(r.intOrNull),
    r.doubles(),
    r.doubles(),
    r.boolean(),
    r.boolean(),
  );

  final DlgManager _m;
  final List<FlowCondition> conditions;
  final List<int?> _ids;
  final List<double> _elapsed, _last;
  bool _released;

  /// The first input condition's id (a choice's "Choice ID").
  int? get inputId => _ids.whereType<int>().firstOrNull;
  Iterable<int> get inputIds => _ids.whereType<int>();
  bool get hasInput => inputId != null;

  /// The first time condition (timed choices).
  TimeCondition? get time => conditions.whereType<TimeCondition>().firstOrNull;

  /// Seconds the first time condition has counted.
  double get timeElapsed {
    final i = conditions.indexWhere((c) => c is TimeCondition);
    return i < 0 ? 0 : _elapsed[i];
  }

  /// 0x9c6890: all satisfied (an empty set is). Every condition is tested.
  bool test() {
    var ok = true;
    for (final (i, c) in conditions.indexed) {
      if (!_test(i, c)) ok = false;
    }
    return ok;
  }

  bool _test(int i, FlowCondition c) {
    switch (c) {
      case InputCondition():
        return _m.state.inputs[_ids[i]] ?? false;
      case TimeCondition():
        // 0x9c6a90: real-time deltas × the scene's time scale; class 2 never.
        _count(i);
        return c.durationClass == 1 && _elapsed[i] >= c.seconds;
      case RuleCondition():
        return _m.rules.test(c.rule);
    }
  }

  bool _paused;

  void _count(int i) {
    final now = _m.host.clock;
    if (!_paused) _elapsed[i] += (now - _last[i]) * _m.host.timeScale;
    _last[i] = now;
  }

  /// `DlgPause` of the time conditions (0x9c62d0): the time so far counts,
  /// none while paused.
  void pause() {
    for (final (i, c) in conditions.indexed) {
      if (c is TimeCondition) _count(i);
    }
    _paused = true;
  }

  void resume() {
    if (!_paused) return;
    for (final (i, c) in conditions.indexed) {
      if (c is TimeCondition) _count(i);
    }
    _paused = false;
  }

  /// The destructors: the input ids leave the map.
  void release() {
    if (_released) return;
    _released = true;
    for (final id in inputIds) {
      _m.state.releaseInput(id);
    }
  }
}
