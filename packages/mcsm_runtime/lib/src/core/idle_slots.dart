import 'package:prismarine_snap/prismarine_snap.dart';

import 'chore_handle.dart';

/// Idle transition styles (`IdleSlotDefaults`): 1 means "use the slot
/// defaults".
enum IdleStyle {
  useDefaults,
  immediate,
  linear,
  ease;

  int get code => index + 1;
  static IdleStyle of(int code) => values[code - 1];
}

/// The preferences for one `mIdleSlot` (`IdleSlotDefaults`). The defaults
/// are the engine's (see formats/telltale/dialog-runtime.md, "Idle slots").
class IdleSlotDefaults {
  const IdleSlotDefaults({
    this.inStyle = IdleStyle.ease,
    this.inTime = 0.25,
    this.transitionStyle = IdleStyle.ease,
    this.transitionTime = 0.25,
    this.outStyle = IdleStyle.ease,
    this.outTime = 0.25,
    this.basePriority = -998,
  });

  final IdleStyle inStyle, transitionStyle, outStyle;
  final double inTime, transitionTime, outTime;
  final int basePriority;

  IdleSlotDefaults copyWith({
    IdleStyle? inStyle,
    IdleStyle? transitionStyle,
    IdleStyle? outStyle,
    int? basePriority,
  }) => IdleSlotDefaults(
    inStyle: inStyle ?? this.inStyle,
    inTime: inTime,
    transitionStyle: transitionStyle ?? this.transitionStyle,
    transitionTime: transitionTime,
    outStyle: outStyle ?? this.outStyle,
    outTime: outTime,
    basePriority: basePriority ?? this.basePriority,
  );
}

class _Slot {
  _Slot(this.base) : counter = base;
  final int base;
  int counter;
  ChoreHandle? current;
  final fadingIn = <ChoreHandle>[];
}

/// The IdleManager: named groups of slots (`DlgContext<instance id>` for a
/// dialog), each slot one looping idle chore with the traced priority
/// counter, transitions and Activate (see formats/telltale/dialog-runtime.md,
/// "Idle slots").
class IdleManager {
  IdleManager(this._play);

  final ChoreHandle Function(String file, int priority, bool loop) _play;

  /// Preferences by `mIdleSlot`: the engine defaults for slots 1–11
  /// (1 = "Idle Defaults: Background Slot", n = "Idle Slot n−1").
  final defaults = <int, IdleSlotDefaults>{
    for (var s = 1; s <= 11; s++) s: const IdleSlotDefaults(),
  };

  /// `Project.lua` `SetIdleSlotPrefs`: every slot's styles immediate; the
  /// Background slot's base priority −500.
  static Map<int, IdleSlotDefaults> projectDefaults() => {
    for (var s = 1; s <= 11; s++)
      s: IdleSlotDefaults(
        inStyle: IdleStyle.immediate,
        transitionStyle: IdleStyle.immediate,
        outStyle: IdleStyle.immediate,
        basePriority: s == 1 ? -500 : -998,
      ),
  };

  final _groups = <String, Map<int, _Slot>>{};

  _Slot _slot(String group, int n) => (_groups[group] ??= {}).putIfAbsent(
    n,
    () => _Slot(defaults[n]?.basePriority ?? 100),
  );

  /// A snapshot of the slot preferences and every group's slots.
  void snapWrite(SnapWriter w) {
    w.map(defaults, w.int_, (d) {
      w
        ..uint(d.inStyle.index)
        ..f64(d.inTime)
        ..uint(d.transitionStyle.index)
        ..f64(d.transitionTime)
        ..uint(d.outStyle.index)
        ..f64(d.outTime)
        ..int_(d.basePriority);
    });
    w.map(_groups, w.str, (g) {
      w.map(g, w.int_, (s) {
        w
          ..int_(s.base)
          ..int_(s.counter)
          ..ref(s.current)
          ..list(s.fadingIn, w.ref);
      });
    });
  }

  void snapRead(SnapReader r) {
    r.mapInto(
      defaults,
      r.int_,
      () => IdleSlotDefaults(
        inStyle: IdleStyle.values[r.uint()],
        inTime: r.f64(),
        transitionStyle: IdleStyle.values[r.uint()],
        transitionTime: r.f64(),
        outStyle: IdleStyle.values[r.uint()],
        outTime: r.f64(),
        basePriority: r.int_(),
      ),
    );
    r.mapInto(
      _groups,
      r.str,
      () => r.map(r.int_, () {
        final s = _Slot(r.int_())..counter = r.int_();
        s.current = r.ref<ChoreHandle?>();
        r.listInto(s.fadingIn, r.ref<ChoreHandle>);
        return s;
      }),
    );
  }

  ChoreHandle? current(String group, int slot) =>
      _groups[group]?[slot]?.current;

  /// `IdleSlot::Set`: plays [chore] in [slot] of [group], or
  /// clears the slot when [chore] is null.
  ChoreHandle? set(
    String group,
    int slot,
    String? chore, {
    IdleStyle style = IdleStyle.useDefaults,
    double time = -1,
  }) {
    final s = _slot(group, slot);
    final d = defaults[slot] ?? const IdleSlotDefaults();
    if (chore == null) {
      _clear(s, d, style, time);
      return null;
    }
    final busy = s.current != null || s.fadingIn.isNotEmpty;
    var st = style == IdleStyle.useDefaults
        ? (busy ? d.transitionStyle : d.inStyle)
        : style;
    if (st == IdleStyle.useDefaults) st = IdleStyle.ease;
    var t = (time + 1).abs() <= 1e-6
        ? (busy ? d.transitionTime : d.inTime)
        : time;
    if (t.abs() <= 1e-6) st = IdleStyle.immediate;
    final h = _play(chore, s.counter++, true);
    if (st == IdleStyle.immediate) {
      _activate(s, h);
    } else {
      // Linear and ease both ramp linearly until the ease curve is traced.
      h.controller
        ..ownContribution = 0
        ..fadeTo(1, t);
      s.fadingIn.add(h);
    }
    return h;
  }

  /// Activate: cuts the current idle and every one still fading
  /// in, then the new one takes the base priority.
  void _activate(_Slot s, ChoreHandle h) {
    for (final o in [?s.current, ...s.fadingIn]) {
      if (!identical(o, h)) o.kill();
    }
    s.fadingIn.clear();
    s.current = h;
    h.controller.priority = s.base;
    s.counter = s.base + 1;
  }

  /// Clear with the "out" style and time.
  void _clear(_Slot s, IdleSlotDefaults d, IdleStyle style, double time) {
    var st = style == IdleStyle.useDefaults ? d.outStyle : style;
    if (st == IdleStyle.useDefaults) st = IdleStyle.ease;
    final t = (time + 1).abs() <= 1e-6 ? d.outTime : time;
    if (t.abs() <= 1e-6) st = IdleStyle.immediate;
    for (final o in [?s.current, ...s.fadingIn]) {
      st == IdleStyle.immediate ? o.kill() : o.fadeOut(t);
    }
    s.current = null;
    s.fadingIn.clear();
  }

  /// Clears every slot of [group] with the out defaults (a dialog instance's
  /// removal).
  void clearGroup(String group) {
    for (final MapEntry(key: n, value: s)
        in (_groups[group] ?? const {}).entries) {
      _clear(
        s,
        defaults[n] ?? const IdleSlotDefaults(),
        IdleStyle.useDefaults,
        -1,
      );
    }
  }

  /// Completes the fade-ins that reached full contribution (their fade
  /// callback runs Activate).
  void step(double dt) => _groups.forEach(_stepGroup_);

  late final _stepGroup_ = _stepGroup;
  late final _stepSlot_ = _stepSlot;

  void _stepGroup(String _, Map<int, _Slot> g) => g.forEach(_stepSlot_);

  void _stepSlot(int _, _Slot s) {
    if (s.fadingIn.isEmpty) return;
    // Over a copy, as an activation changes the list.
    for (final h in [...s.fadingIn]) {
      if (!h.isPlaying) {
        s.fadingIn.remove(h);
      } else if (!h.controller.fading) {
        _activate(s, h);
      }
    }
  }
}
