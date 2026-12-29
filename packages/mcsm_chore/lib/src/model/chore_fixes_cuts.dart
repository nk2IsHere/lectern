part of 'chore_fixes.dart';

// alloc-cold: a chore's load with the mod.
/// Lets every switch of [chore] up to [cutReach] after a cut happen [afterCut]
/// it, and one within half a frame of the game [soonAfterCut]: an agent that
/// shows, a clip that starts to count, a light that changes.
/// The game shows the last frame of the shot before for four frames, which hide
/// most of them. A shot that shows at once has them from its first frame
/// (docs/quirks/Q-render-camera-cut-holds.md). The times of all switches that
/// stay go to [ChoreData.switches] and those of the cuts to [ChoreData.cuts].
/// Returns the number of the switches that moved.
int settleAtCuts(ChoreData chore) {
  final cuts = [..._cutsOf(chore), ..._cutsBetween(chore)];
  // A chore with a camera begins with a cut.
  if (chore.resources.any((r) => r.controls.containsKey('Active Camera'))) {
    cuts.add(0);
  }
  cuts.sort();
  final agents = <int, String>{
    for (final a in chore.agents)
      for (final i in a.resources) i: a.name.toLowerCase(),
  };
  final stay = <double>[];
  var moved = 0;
  for (final (i, r) in chore.resources.indexed) {
    if (!r.enabled || _heard.contains(r.kind)) continue;
    final agent = agents[i] ?? '';
    if (_unseen.hasMatch(agent)) continue;
    // The jumps of a camera are the cuts.
    if (r.kind == ResourceKind.blocking && agent.startsWith('cam_')) continue;
    final cycles = _cyclesOf(r);
    // The end of a clip that leaves its agent somewhere stays.
    bool leaves(double cut, double t) =>
        r.kind == ResourceKind.animation &&
        r.targetedBlocking != null &&
        _goesOn(r, cut, t) &&
        !chore.resources.indexed.any(
          (o) => o.$1 != i && agents[o.$1] == agents[i] && _givesPlace(o.$2, t),
        );
    void settle(Control c, void Function(Control) put) {
      if (_noPicture.hasMatch(c.name)) return;
      final done = _settled(c, cuts, cycles, stay, r.resLength, leaves);
      if (done case (final keys, final n)?) {
        put(c.withKeys(keys));
        moved += n;
      }
    }

    for (final MapEntry(:key, :value) in r.controls.entries.toList()) {
      settle(value, (c) => r.controls[key] = c);
    }
    if (r.targetedBlocking case final t?) {
      settle(t, (c) => r.targetedBlocking = c);
    }
  }
  chore
    ..switches = Float64List.fromList(stay..sort())
    ..cuts = Float64List.fromList(cuts);
  return moved;
}

/// The times at which a chore inside [chore] that has a camera starts or stops
/// to count. A master chore cuts from one to the next.
Iterable<double> _cutsBetween(ChoreData chore) sync* {
  final inside = <int>{
    for (final a in chore.agents)
      if (a.name.toLowerCase().startsWith('cam_')) ...a.resources,
  };
  for (final i in inside) {
    final r = chore.resources[i];
    if (r.kind != ResourceKind.chore || !r.enabled) continue;
    for (final e in _edgesOf(r, i)) {
      if (!inside.any(
        (o) => o != i && _covers(chore.resources[o], r, e.time),
      )) {
        yield e.time;
      }
    }
  }
}

/// Whether the chore [over] counts more than [r] just before and just after the
/// time [t]. A shot that goes on under the next one for a while ends unseen.
bool _covers(ResourceData over, ResourceData r, double t) {
  final weight = over.controls[_weight]?.floats;
  return over.kind == ResourceKind.chore &&
      over.enabled &&
      over.priority > r.priority &&
      weight != null &&
      weight.evalFloat(t - _switch) > 0.5 &&
      weight.evalFloat(t + _switch) > 0.5;
}

/// The times at which the clock of [r] starts its clip's next cycle.
List<double> _cyclesOf(ResourceData r) {
  final c = r.controls[_clock]?.floats;
  return [
    if (c != null)
      for (var k = 1; k < c.length; k++)
        if (_cycles(c.valueAt(k - 1), c.valueAt(k))) c.timeAt(k),
  ];
}

/// Whether the clock of the clip [r] goes on between [cut] and [t].
bool _goesOn(ResourceData r, double cut, double t) {
  final c = r.controls[_clock]?.floats;
  return c != null &&
      (c.evalFloat(t) - c.evalFloat(cut)).abs() * r.resLength > _switch;
}

/// Whether [r] gives its agent a place of the scene just after the time [t].
bool _givesPlace(ResourceData r, double t) {
  if (!r.enabled) return false;
  final gives = switch (r.kind) {
    ResourceKind.animation => r.targetedBlocking != null,
    ResourceKind.blocking || ResourceKind.pathBlocking => true,
    _ => false,
  };
  return gives &&
      (r.controls[_weight]?.floats?.evalFloat(t + _settledAfter) ?? 1) > 0.5;
}

/// The seconds after a switch at which what follows it counts in full.
const _settledAfter = 0.02;

/// Whether a clip's clock goes from [from] to its start or its end.
bool _cycles(double from, double to) => (from - to).abs() > 1 - _cycle * 2;

/// The keys of [c] with the switches up to [cutReach] after each of [cuts]
/// [afterCut] it, and their number. Null without one. The times of those that stay go
/// to [stay]. A place that changes as the clip starts its next cycle, at one of
/// [cycles], stays, as the clip's own way leads there. So does the end of a clip
/// that [leaves] its agent at another place than it would at the cut. The clip
/// of [c] has the length [length].
(List<Key<Object?>>, int)? _settled(
  Control c,
  List<double> cuts,
  List<double> cycles,
  List<double> stay,
  double length,
  bool Function(double cut, double t) leaves,
) {
  final was = c.values;
  if (was.length < 2) return null;
  List<Key<Object?>>? keys;
  var moved = 0;
  for (var k = was.length - 1; k > 0; k--) {
    final t = was.timeAt(k), cut = _cutBefore(cuts, t);
    final fades =
        cut != null &&
        c.name == _weight &&
        was.timeAt(k - 1) >= cut - _switch &&
        !_same(was.valueAt(k - 1), was.valueAt(k)) &&
        (k + 1 == was.length || _same(was.valueAt(k), was.valueAt(k + 1)));
    final leaps =
        cut != null &&
        was.timeAt(k - 1) >= cut - _switch &&
        _leaps(c, k, length);
    if (!fades && !leaps && !_switches(c, k)) continue;
    // One of the next shot holds the end of this one for nothing.
    if (cuts.any((at) => (t - at).abs() <= keyGapEpsilon)) continue;
    final cyclic =
        was.valueAt(k) is Trs &&
        cycles.any((at) => (at - t).abs() <= _together);
    final short =
        cut != null &&
        c.name == _weight &&
        _same(was.valueAt(k), 0.0) &&
        leaves(cut, t);
    if (cut == null || cyclic || short) {
      stay.add(t);
      continue;
    }
    // The keys after the cut up to this one. They go when each is a switch,
    // keeps its value or ends the way to this one.
    var first = k;
    while (first > 0 && was.timeAt(first - 1) > cut) {
      first--;
    }
    final before = _valueAt(c, cut, first);
    var still = before != null;
    for (var j = first == 0 ? 1 : first; j < k && still; j++) {
      still =
          j == k - 1 && t - was.timeAt(j) <= _switch ||
          fades ||
          leaps ||
          _switches(c, j) ||
          _same(was.valueAt(j), was.valueAt(j - 1));
    }
    if (!still) {
      stay.add(t);
      k = first;
      continue;
    }
    keys ??= [...was.keys];
    final last = keys[k];
    // A way that starts there keeps its time, and the value waits for it. A
    // clip's clock starts at once, as a clip that stands still is seen.
    final goesOn =
        c.name != _clock &&
        last.tangent != 1 &&
        k + 1 < was.length &&
        !_same(was.valueAt(k), was.valueAt(k + 1));
    // The first frame of a shot begins half a frame after the cut on average.
    final at = cut + (t - cut < 1 / 120 ? soonAfterCut : afterCut);
    keys.replaceRange(first, k + 1, [
      // A track without a key before has the value of its first one until then.
      if (first == 0 || was.tangentAt(first - 1) != 1) Key(at, before!, 1),
      if (goesOn) Key(at, last.value, 1) else Key(at, last.value, last.tangent),
      if (goesOn) last,
    ]);
    moved++;
    k = first;
  }
  return moved == 0 ? null : (keys!, moved);
}

/// The latest of [cuts] that is up to [cutReach] before the time [t], or null.
double? _cutBefore(List<double> cuts, double t) {
  for (var i = cuts.length - 1; i >= 0; i--) {
    final by = t - cuts[i];
    if (by > cutReach + keyGapEpsilon) return null;
    if (by > keyGapEpsilon) return cuts[i];
  }
  return null;
}

/// The value of [c] at the time [t] before the key [next], or null when it
/// moves there and is no number.
Object? _valueAt(Control c, double t, int next) {
  final v = c.values;
  if (next == 0) return v.valueAt(0);
  if (v.tangentAt(next - 1) == 1 ||
      _same(v.valueAt(next - 1), v.valueAt(next))) {
    return v.valueAt(next - 1);
  }
  return c.floats?.evalFloat(t);
}

/// Whether [c] goes over to the value of its key [k] within [_switch] and an
/// eye sees it. A clip's clock that starts its next cycle is none.
bool _switches(Control c, int k) {
  final v = c.values;
  if (v.tangentAt(k - 1) != 1 && v.timeAt(k) - v.timeAt(k - 1) > _switch) {
    return false;
  }
  final from = v.valueAt(k - 1), to = v.valueAt(k);
  if (from is Trs && to is Trs) return _jumps(v, k - 1);
  if (_same(from, to)) return false;
  return !(c.name == _clock &&
      from is double &&
      to is double &&
      _cycles(from, to));
}

/// Whether the clock [c] of a clip of [length] seconds goes to its key [k]
/// within a frame of the game and more than ten times as fast as the clip. A
/// group of walking zombies slides 3 m to its place that way (Ep106).
bool _leaps(Control c, int k, double length) {
  if (c.name != _clock) return false;
  final v = c.values, time = v.timeAt(k) - v.timeAt(k - 1);
  if (time > 1 / 60 + _switch) return false;
  final from = v.valueAt(k - 1), to = v.valueAt(k);
  return from is double &&
      to is double &&
      (to - from).abs() * length > 10 * time &&
      !_same(from, to) &&
      !_cycles(from, to);
}

/// Whether two values of a track look the same.
bool _same(Object? a, Object? b) {
  if (a is num && b is num) return (a - b).abs() < 0.02;
  if (a is Trs && b is Trs) {
    for (var i = 0; i < 3; i++) {
      if ((a.translation[i] - b.translation[i]).abs() > _still / 10) {
        return false;
      }
    }
    for (var i = 0; i < 4; i++) {
      if ((a.rotation[i] - b.rotation[i]).abs() > 1e-3) return false;
    }
    return true;
  }
  return a == b;
}

/// The kinds of a chore's resources that one hears.
const _heard = {
  ResourceKind.languageRes,
  ResourceKind.soundEvent,
  ResourceKind.soundSnapshot,
};

/// The agents that no player sees.
final _unseen = RegExp('^(audio|logic|ui_)');

/// The properties that change nothing in the frame, or that are the cut.
final _noPicture = RegExp('^(Active Camera|Sound |Logic|Game |Text )');
