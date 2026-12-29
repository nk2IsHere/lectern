// The rules of the mod Original Game Fixes for the keys of a chore. Each one
// corrects a slip that many chores of both seasons have, by the data of the
// chore alone. A slip that no rule describes has a record in the mod's
// chores.yml.
import 'dart:math' as math;
import 'dart:typed_data';

import 'curve.dart';
import 'model.dart';

part 'chore_fixes_cuts.dart';

/// The longest time, in seconds, between a cut and the keys that belong to it.
const cutReach = 0.1;

/// The seconds after a cut at which its switches happen with quick cuts. The
/// game's scripts look for the focus and the lights of the characters in the
/// frame that begins a shot, [onCut] after it, and see the same characters as in
/// the game then. A chore that starts at the cut or jumps there is on it for its
/// first frame, without the switches of [soonAfterCut].
const soonAfterCut = 1.5e-4, onCut = 3e-4, afterCut = 5e-4;

/// The longest time, in seconds, in which an agent without a place keeps the
/// one before it.
const gapReach = 0.3;

/// The longest time, in seconds, for which an agent that shows or hides was
/// not meant to.
const flashReach = 0.01;

/// The time in which keys of an agent count as one change, and the time of a
/// fade that counts as a switch.
const _together = 2e-3, _switch = 1e-3;

/// Changes that no player sees as a jump, in the game's units and in degrees.
const _still = 0.1, _stillTurn = 15.0;

/// A key that starts something new in the track [name] of a resource, with the
/// key before it when the two make a fade.
typedef _Edge = ({int resource, String name, int key, bool pair, double time});

// alloc-cold: a chore's load with the mod.
/// Applies the rules to [chore], without the chores that it embeds. The chores
/// of the menus stay as they are, and so do those whose clock is no time. With
/// [settle] the shots show at once at their cuts ([settleAtCuts]).
void fixChore(ChoreData chore, {bool settle = false}) {
  if (chore.name.startsWith('ui_') || _byPlace.hasMatch(chore.name)) return;
  holdPlacesToCuts(chore);
  holdLensesToCuts(chore);
  holdPlacesOverGaps(chore);
  switchAtOnce(chore);
  dropFlashes(chore);
  if (settle) settleAtCuts(chore);
}

// alloc-cold: a chore's load with the mod.
/// Sets each change of an agent's place in [chore] that is up to [cutReach]
/// beside a camera cut on the cut. The shot would show the agent in the place
/// of the other shot for a few frames
/// (docs/quirks/Q-ep108-otto-blocking-late-keys.md). Returns the number of
/// changes.
int holdPlacesToCuts(ChoreData chore) {
  final cuts = _cutsOf(chore);
  if (cuts.isEmpty) return 0;
  final owners = _ownersOf(chore);
  var moved = 0;
  for (final a in chore.agents) {
    if (_apart.hasMatch(a.name)) continue;
    final edges = <_Edge>[
      for (final i in a.resources)
        if (owners[i] == 1) ..._edgesOf(chore.resources[i], i),
    ]..sort((x, y) => x.time.compareTo(y.time));
    for (var from = 0, to = 0; from < edges.length; from = to) {
      while (to < edges.length &&
          edges[to].time - edges[from].time <= _together) {
        to++;
      }
      final group = edges.sublist(from, to);
      if (!_places(group, chore)) continue;
      final at = group
          .firstWhere((e) => e.name == _place, orElse: () => group.first)
          .time;
      final by = _nearest(cuts, at) - at;
      if (by.abs() > cutReach || by.abs() < keyGapEpsilon * 2) continue;
      // An arrow that starts to fly after a cut is hidden until then.
      if (!_shownAt(chore, a, at + by / 2)) continue;
      if (_shift(chore, group, by)) moved++;
    }
  }
  return moved;
}

// alloc-cold: a chore's load with the mod.
/// Sets each switch of a camera's lens, blur or focus in [chore] that is up to
/// [cutReach] beside a cut on the cut. The shot would start or end with the
/// lens of the other shot for a frame, which the wait for the new lens holds
/// (docs/quirks/Q-ep201-stalk-beast-lens-cut-frame.md). Returns the number of
/// switches.
int holdLensesToCuts(ChoreData chore) {
  final cuts = _cutsOf(chore);
  if (cuts.isEmpty) return 0;
  var moved = 0;
  for (final a in chore.agents) {
    if (!a.name.toLowerCase().startsWith('cam_')) continue;
    for (final i in a.resources) {
      final r = chore.resources[i];
      if (r.kind != ResourceKind.agentProperties) continue;
      for (final MapEntry(key: name, value: control)
          in r.controls.entries.toList()) {
        if (_ofPlace.hasMatch(control.name)) continue;
        final c = control.values;
        for (var k = 1; k < c.length; k++) {
          if (c.valueAt(k) == c.valueAt(k - 1)) continue;
          final t = c.timeAt(k), pair = t - c.timeAt(k - 1) <= _switch;
          final eased = c.valueAt(k) is num && c.tangentAt(k - 1) != 1;
          if (eased && !pair) continue;
          final by = _nearest(cuts, t) - t;
          if (by.abs() > cutReach || by.abs() < keyGapEpsilon * 2) continue;
          final edge = (resource: i, name: name, key: k, pair: pair, time: t);
          if (_shift(chore, [edge], by)) moved++;
        }
      }
    }
  }
  return moved;
}

// alloc-cold: a chore's load with the mod.
/// Lets the last thing that places an agent in [chore] count until the next
/// one does, when nothing of the chore places the agent for up to [gapReach]
/// between them. The agent would stand at its place before the chore or at
/// that of a chore below (docs/quirks/Q-anim-blocking-gap-pops.md). A clip that
/// starts within a millisecond starts at once instead, as the first frame of a
/// chore often falls into such a gap. Returns the number of gaps.
int holdPlacesOverGaps(ChoreData chore) {
  final owners = _ownersOf(chore), cuts = _cutsOf(chore);
  var held = 0;
  for (final a in chore.agents) {
    if (_apart.hasMatch(a.name) && !a.name.startsWith('cam_')) continue;
    final spans = <_Span>[
      for (final i in a.resources)
        if (owners[i] == 1) ..._spansOf(chore.resources[i], i),
    ]..sort((x, y) => x.from.compareTo(y.from));
    if (spans.length < 2) continue;
    var last = spans.first;
    for (final s in spans.skip(1)) {
      final gap = s.from - last.to;
      if (gap > 0 && gap <= gapReach && last.key > 0) {
        if (gap <= _switch && _startAt(chore, s, last.to) ||
            _holdUntil(chore, last, s, cuts)) {
          held++;
        }
      }
      if (s.to >= last.to) last = s;
    }
  }
  return held;
}

// alloc-cold: a chore's load with the mod.
/// Lets each clip, chore and place of [chore] that ends in less than a
/// millisecond count in full until its end. What places an agent also starts
/// at once. The same goes for a clock that starts a clip's next cycle. A frame
/// between the two keys shows a cut from the world's origin
/// (docs/quirks/Q-ep202-rebuilt-admin-cut-origin-frame.md), an agent between
/// two places or a pose from the middle of the cycle
/// (docs/quirks/Q-ep205-to-the-gate-walk-time-drop.md). Returns the number of
/// changes.
int switchAtOnce(ChoreData chore) {
  var changes = 0;
  for (final r in chore.resources) {
    if (r.kind != ResourceKind.blocking &&
        r.kind != ResourceKind.animation &&
        r.kind != ResourceKind.chore) {
      continue;
    }
    final places =
        r.kind == ResourceKind.blocking || r.targetedBlocking != null;
    for (final name in const [_weight, _clock]) {
      final control = r.controls[name];
      final c = control?.floats;
      if (control == null || c == null) continue;
      List<Key<Object?>>? keys;
      for (var k = 0; k + 1 < c.length; k++) {
        final fast = c.timeAt(k + 1) - c.timeAt(k) <= _switch;
        if (!fast || c.tangentAt(k) == 1) continue;
        final from = c.valueAt(k), to = c.valueAt(k + 1);
        final ends = from > _none && to <= _none;
        final starts = places && from <= _none && to > _none;
        if (name == _clock ? from - to < _cycle : !ends && !starts) continue;
        keys ??= [...control.values.keys];
        keys[k] = Key(keys[k].time, keys[k].value, 1);
        changes++;
      }
      if (keys != null) r.controls[name] = control.withKeys(keys);
    }
  }
  return changes;
}

// alloc-cold: a chore's load with the mod.
/// Takes out each time of up to [flashReach] for which an agent of [chore]
/// shows or hides between two times of the other kind. A frame that meets it
/// flashes (docs/quirks/Q-ep107-shield-1ms-flash.md). Returns their number.
int dropFlashes(ChoreData chore) {
  // An emitter that shows again starts anew.
  final emitters = {
    for (final a in chore.agents)
      if (a.name.toLowerCase().startsWith('fx_')) ...a.resources,
  };
  var dropped = 0;
  for (final (i, r) in chore.resources.indexed) {
    if (r.kind != ResourceKind.agentProperties || emitters.contains(i)) {
      continue;
    }
    for (final MapEntry(key: name, value: c) in r.controls.entries.toList()) {
      if (c.type != 'bool' || !_shows.hasMatch(c.name)) continue;
      final keys = <Key<Object?>>[...c.values.keys];
      var found = 0;
      for (var i = 1; i + 1 < keys.length; i++) {
        if (keys[i].value == keys[i - 1].value ||
            keys[i].value == keys[i + 1].value ||
            keys[i + 1].time - keys[i].time > flashReach) {
          continue;
        }
        keys[i] = Key(keys[i].time, keys[i - 1].value, keys[i].tangent);
        found++;
      }
      if (found == 0) continue;
      r.controls[name] = c.withKeys(keys);
      dropped += found;
    }
  }
  return dropped;
}

/// Lets [s] in [chore] count until [next] starts with its last place, or with
/// the one that it has from one of the [cuts] on when [next] is not nearer to
/// the last. Returns false and changes nothing
/// when it has other places until then that cannot move.
bool _holdUntil(ChoreData chore, _Span s, _Span next, List<double> cuts) {
  final time = next.from;
  final edges = <_Edge>[
    (resource: s.resource, name: _weight, key: s.key, pair: s.pair, time: s.to),
  ];
  final r = chore.resources[s.resource];
  final own = r.kind == ResourceKind.blocking;
  // A clip whose clock goes back in the gap would show its next cycle.
  final clock = own ? null : r.controls[_clock]?.floats;
  if (clock != null && !clock.isEmpty) {
    final end = clock.evalFloat(s.to - _switch);
    if (clock.evalFloat(time) < end - _cycle) return false;
  }
  final places = own ? r.controls[_place]?.values : r.targetedBlocking?.values;
  if (places != null) {
    for (var k = 1; k < places.length; k++) {
      final t = places.timeAt(k);
      if (t < s.to - _switch || t >= time) continue;
      // The first places of a chore are keyed at its start.
      final starts = s.to <= _switch && t <= _switch;
      if (own && starts) continue;
      if (own &&
          cuts.any((c) => (c - t).abs() <= _switch) &&
          !_nearerBefore(places, k, _firstPlace(chore, next))) {
        continue;
      }
      // The place of a later time is keyed where the weight ends.
      if (!own || edges.length > 1) return false;
      final step = places.tangentAt(k - 1) == 1;
      if (!step && t - places.timeAt(k - 1) > _switch) return false;
      edges.add((
        resource: s.resource,
        name: _place,
        key: k,
        pair: !step,
        time: t,
      ));
    }
  }
  return _shift(chore, edges, time - s.to);
}

/// The place at which [s] in [chore] starts, null for none.
Trs? _firstPlace(ChoreData chore, _Span s) {
  final r = chore.resources[s.resource];
  final places =
      (r.kind == ResourceKind.blocking
              ? r.controls[_place]
              : r.targetedBlocking)
          ?.values;
  if (places == null || places.isEmpty) return null;
  final k = places.indexAt(s.from + _switch);
  return places.valueAt(k < 0 ? 0 : k) as Trs?;
}

/// Whether [next] is nearer to the place before key [k] of [places] than to
/// that key's own. Someone who stands on through a cut then has his later place
/// keyed at the cut without a weight. He would slide back from it.
bool _nearerBefore(Curve<Object?> places, int k, Trs? next) {
  if (next == null) return false;
  double way(int k) {
    final t = (places.valueAt(k)! as Trs).translation;
    var sum = 0.0;
    for (var i = 0; i < 3; i++) {
      final d = t[i] - next.translation[i];
      sum += d * d;
    }
    return sum;
  }

  return way(k - 1) < way(k);
}

/// Lets the clip of [s] in [chore] count from [time] on. Returns false and
/// changes nothing when it has another target place then or fades in.
bool _startAt(ChoreData chore, _Span s, double time) {
  final target = chore.resources[s.resource].targetedBlocking?.values;
  if (target == null || s.start == 0) return false;
  if (target.indexAt(time) != target.indexAt(s.from) &&
      target.indexAt(time) >= 0) {
    return false;
  }
  return _shift(chore, [
    (
      resource: s.resource,
      name: _weight,
      key: s.start,
      pair: s.startPair,
      time: s.from,
    ),
  ], time - s.from);
}

/// The time from [from] to [to] in which a resource places its agent. The
/// weight's key [key] ends it, with the key before it when [pair] is set. Its
/// key [start] starts it, with the key before it when [startPair] is set. It
/// is 0 for a weight that is there from the first key on or fades in.
typedef _Span = ({
  int resource,
  double from,
  double to,
  int key,
  bool pair,
  int start,
  bool startPair,
});

/// The times in which [r] places its agent. A clip does so with a target
/// place.
Iterable<_Span> _spansOf(ResourceData r, int index) sync* {
  final own = r.kind == ResourceKind.blocking;
  final clip = r.kind == ResourceKind.animation || r.kind == ResourceKind.chore;
  if (!r.enabled || !own && !(clip && r.targetedBlocking != null)) return;
  if (own && (r.controls[_place]?.values.isEmpty ?? true)) return;
  final c = r.controls[_weight]?.floats;
  const always = double.infinity;
  var start = 0;
  var startPair = false;
  _Span span(double from, double to, {int key = 0, bool pair = false}) => (
    resource: index,
    from: from,
    to: to,
    key: key,
    pair: pair,
    start: start,
    startPair: startPair,
  );
  if (c == null || c.isEmpty) {
    yield span(-always, always);
    return;
  }
  double? from = c.valueAt(0) > _none ? -always : null;
  for (var k = 0; k + 1 < c.length; k++) {
    final on = c.valueAt(k) > _none, next = c.valueAt(k + 1) > _none;
    final fade = c.timeAt(k + 1) - c.timeAt(k) <= _switch;
    final step = c.tangentAt(k) == 1;
    if (!on && next) {
      from = c.timeAt(k + (fade || step ? 1 : 0));
      start = fade || step ? k + 1 : 0;
      startPair = fade && !step;
    }
    if (on && !next) {
      yield span(from ?? c.timeAt(k), c.timeAt(k + 1), key: k + 1, pair: !step);
      from = null;
      start = 0;
    }
  }
  if (from != null) yield span(from, always);
}

/// A weight up to [_none] counts as none. A clock that goes back by [_cycle] of
/// its clip or more starts a new cycle.
const _none = 1e-5, _cycle = 0.01;

/// The number of agents that have each resource of [chore].
Map<int, int> _ownersOf(ChoreData chore) {
  final out = <int, int>{};
  for (final a in chore.agents) {
    for (final i in a.resources) {
      out[i] = (out[i] ?? 0) + 1;
    }
  }
  return out;
}

/// Whether [a] shows at the time [t] by the keys of [chore].
bool _shownAt(ChoreData chore, AgentData a, double t) {
  for (final i in a.resources) {
    final c = chore.resources[i].controls['Runtime: Visible']?.values;
    if (c != null && !c.isEmpty && c.step(t) == false) return false;
  }
  return true;
}

/// The tracks that show and hide an agent or one of its meshes.
final _shows = RegExp(r'^(Runtime: Visible|Mesh .* - Visible)$');

/// The tracks of a camera's properties that belong to no shot.
final _ofPlace = RegExp(r'^(Runtime|Scene): ');

const _place = 'absoluteNode', _weight = 'contribution', _clock = 'Time';

/// The chores that a box sets to the player's place in it, from 0 to 1. The
/// walking cameras follow him with them. A gap between two keys is a stretch of
/// the way there and blends two places.
final _byPlace = RegExp(
  r'cam_nav|chorebox|_(depth|width)\.chore$',
  caseSensitive: false,
);

/// The agents whose places no player sees jump.
final _apart = RegExp(r'^(cam_|light|obj_lookat)', caseSensitive: false);

/// The times at which the shown camera of [chore] changes or jumps.
List<double> _cutsOf(ChoreData chore) {
  final out = <double>[];
  Curve<Object?>? active;
  for (final r in chore.resources) {
    if (r.controls['Active Camera']?.values case final c? when !c.isEmpty) {
      active = c;
      for (var i = 0; i + 1 < c.length; i++) {
        if (c.valueAt(i) != c.valueAt(i + 1)) out.add(c.timeAt(i + 1));
      }
    }
  }
  for (final a in chore.agents) {
    final name = a.name.toLowerCase();
    if (!name.startsWith('cam_')) continue;
    for (final i in a.resources) {
      final r = chore.resources[i];
      final c = r.controls[_place]?.values;
      if (r.kind != ResourceKind.blocking || c == null) continue;
      for (var k = 0; k + 1 < c.length; k++) {
        if (!_jumps(c, k)) continue;
        final shown = switch (active?.step(c.timeAt(k + 1))) {
          final String s => s.toLowerCase().split(':').last,
          _ => 'cam_cutscenechore',
        };
        if (shown == name) out.add(c.timeAt(k + 1));
      }
    }
  }
  return out..sort();
}

/// Whether a player sees the change from key [k] of the places [c] to the next
/// one as a jump.
bool _jumps(Curve<Object?> c, int k) {
  if (c.tangentAt(k) != 1 && c.timeAt(k + 1) - c.timeAt(k) > _switch) {
    return false;
  }
  if ((c.valueAt(k), c.valueAt(k + 1)) case (final Trs a, final Trs b)) {
    var far = 0.0, same = 0.0;
    for (var i = 0; i < 3; i++) {
      final d = b.translation[i] - a.translation[i];
      far += d * d;
    }
    for (var i = 0; i < 4; i++) {
      same += a.rotation[i] * b.rotation[i];
    }
    final turn = 360 / math.pi * math.acos(same.abs().clamp(0, 1));
    return far > _still * _still || turn > _stillTurn;
  }
  return false;
}

/// The jumps of the places of [r], when it is an agent's own, and the times at
/// which it starts or stops to count at once.
Iterable<_Edge> _edgesOf(ResourceData r, int index) sync* {
  final own = r.kind == ResourceKind.blocking;
  final clip = r.kind == ResourceKind.animation || r.kind == ResourceKind.chore;
  if (!r.enabled || !own && !clip) return;
  if (own) {
    if (r.controls[_place]?.values case final c?) {
      for (var k = 0; k + 1 < c.length; k++) {
        if (!_jumps(c, k)) continue;
        final t = c.timeAt(k + 1);
        yield (
          resource: index,
          name: _place,
          key: k + 1,
          pair: t - c.timeAt(k) <= _switch,
          time: t,
        );
      }
    }
  }
  if (r.controls[_weight]?.floats case final c?) {
    for (var k = 0; k + 1 < c.length; k++) {
      if ((c.valueAt(k) > 0.5) == (c.valueAt(k + 1) > 0.5)) continue;
      final t = c.timeAt(k + 1);
      final fade = t - c.timeAt(k) <= _switch;
      if (!fade && c.tangentAt(k) != 1) continue;
      yield (resource: index, name: _weight, key: k + 1, pair: fade, time: t);
    }
  }
}

/// Whether [group] gives the agent another place, either by a jump of its own
/// places or by a change from one thing that places it to another.
bool _places(List<_Edge> group, ChoreData chore) {
  var on = false, off = false;
  for (final e in group) {
    if (e.name == _place) return true;
    final r = chore.resources[e.resource];
    if (r.kind != ResourceKind.blocking && r.targetedBlocking == null) continue;
    final starts = r.controls[_weight]!.floats!.valueAt(e.key) > 0.5;
    starts ? on = true : off = true;
  }
  return on && off;
}

double _nearest(List<double> times, double t) {
  var best = times.first;
  for (final c in times) {
    if ((c - t).abs() < (best - t).abs()) best = c;
  }
  return best;
}

/// Moves the keys of [group] by [by] seconds. Returns false and changes
/// nothing when a key would pass another one.
bool _shift(ChoreData chore, List<_Edge> group, double by) {
  final tracks = <(int, String), List<Key<Object?>>>{};
  for (final e in group) {
    final keys = tracks[(e.resource, e.name)] ??= [
      ...chore.resources[e.resource].controls[e.name]!.values.keys,
    ];
    for (var k = e.pair ? e.key - 1 : e.key; k <= e.key; k++) {
      final had = keys[k];
      keys[k] = Key(had.time + by, had.value, had.tangent);
    }
  }
  for (final keys in tracks.values) {
    for (var i = 1; i < keys.length; i++) {
      if (keys[i - 1].time > keys[i].time) return false;
    }
  }
  for (final MapEntry(key: (resource, name), value: keys) in tracks.entries) {
    final controls = chore.resources[resource].controls;
    controls[name] = controls[name]!.withKeys(keys);
  }
  return true;
}
