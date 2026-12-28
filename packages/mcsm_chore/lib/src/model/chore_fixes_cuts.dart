part of 'chore_fixes.dart';

// alloc-cold: a chore's load with the mod.
/// Lets every switch of [chore] up to [cutReach] after a cut happen at the cut:
/// an agent that shows, a clip that starts to count, a light that changes. The
/// game shows the last frame of the shot before for four frames, which hide
/// most of them. A shot that shows at once has them from its first frame
/// (docs/quirks/Q-render-camera-cut-holds.md). A switch that cannot move goes to
/// [ChoreData.lateSwitches]. Returns the number of those that moved.
int settleAtCuts(ChoreData chore) {
  final cuts = _cutsOf(chore);
  // A chore with a camera begins with a cut.
  if (chore.resources.any((r) => r.controls.containsKey('Active Camera'))) {
    cuts.add(0);
  }
  if (cuts.isEmpty) return 0;
  cuts.sort();
  final agents = <int, String>{
    for (final a in chore.agents)
      for (final i in a.resources) i: a.name.toLowerCase(),
  };
  final late = <(double, double)>[];
  var moved = 0;
  for (final (i, r) in chore.resources.indexed) {
    if (!r.enabled || _heard.contains(r.kind)) continue;
    final agent = agents[i] ?? '';
    if (_unseen.hasMatch(agent)) continue;
    final places = r.kind == ResourceKind.blocking;
    // The jumps of a camera are the cuts.
    if (places && agent.startsWith('cam_')) continue;
    void settle(Control c, void Function(Control) put) {
      if (_noPicture.hasMatch(c.name)) return;
      if (_settled(c, cuts, late) case (final keys, final n)?) {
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
  if (late.isNotEmpty) {
    late.sort((a, b) => a.$1.compareTo(b.$1));
    chore.lateSwitches = late;
  }
  return moved;
}

/// The keys of [c] with the switches up to [cutReach] after each of [cuts] at
/// the cut, and their number. Null without one. A switch that cannot move goes
/// to [late] with its cut.
(List<Key<Object?>>, int)? _settled(
  Control c,
  List<double> cuts,
  List<(double, double)> late,
) {
  final was = c.values;
  if (was.length < 2) return null;
  List<Key<Object?>>? keys;
  var moved = 0;
  for (var k = was.length - 1; k > 0; k--) {
    if (!_switches(c, k)) continue;
    final t = was.timeAt(k), cut = _cutBefore(cuts, t);
    if (cut == null) continue;
    keys ??= [...was.keys];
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
          _switches(c, j) ||
          _same(was.valueAt(j), was.valueAt(j - 1));
    }
    if (!still) {
      late.add((cut, t));
      k = first;
      continue;
    }
    final last = keys[k];
    keys.replaceRange(first, k + 1, [
      if (first > 0 && was.tangentAt(first - 1) != 1) Key(cut, before!, 1),
      Key(cut, last.value, last.tangent),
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
      from is num &&
      to is num &&
      (from - to).abs() > 1 - _cycle * 2);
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
