// The seams between the clips of an agent. An author sets the end of a clip on
// the start of the next one, and both fade over 0.1 ms there. A frame in that
// time gets neither clip whole and shows the pose below them. The game's
// frames have a measured length and seldom meet it. Frames of exactly 1/60 s
// meet it at most seams, since authors set them on whole frames
// (docs/quirks/Q-anim-blocking-gap-pops.md).
import 'curve.dart';
import 'model.dart';

/// The longest time, in seconds, that a clip holds for the next one.
const clipSeam = 1e-3;

/// A place where the contribution of a clip falls to 0 or rises from it, from
/// the key [key] of its curve on. Its whole weight ends or starts at [full].
typedef _Edge = ({int resource, int key, double full, double other});

// alloc-cold: a chore's load.
/// Lets each clip of [resources] that ends on the start of another one count
/// until that one has its whole weight, for the agents of a chore whose
/// resources [agents] lists. The other clip follows within [clipSeam] and has
/// the same group filter. Longer gaps stay.
void holdClipSeams(List<ResourceData> resources, List<List<int>> agents) {
  final ends = <_Edge>[], starts = <_Edge>[];
  final lists = <int, List<List<int>>>{};
  for (final list in agents) {
    for (final i in list) {
      (lists[i] ??= []).add(list);
    }
  }
  for (final i in lists.keys) {
    final r = resources[i];
    if (!r.enabled ||
        r.kind != ResourceKind.animation && r.kind != ResourceKind.chore) {
      continue;
    }
    final c = r.controls['contribution']?.floats;
    if (c == null) continue;
    for (var k = 0; k + 1 < c.length; k++) {
      final t0 = c.timeAt(k), t1 = c.timeAt(k + 1);
      if (!(t1 - t0 < clipSeam)) continue;
      final on = c.valueAt(k) > _none, next = c.valueAt(k + 1) > _none;
      if (on && !next) ends.add((resource: i, key: k, full: t0, other: t1));
      if (!on && next) starts.add((resource: i, key: k, full: t1, other: t0));
    }
  }
  // From the last key back, so that the keys before keep their places.
  for (final end in ends.reversed) {
    double? until;
    for (final list in lists[end.resource]!) {
      final at = _nextFull(end, starts, list, resources);
      if (at == null || until != null && at != until) {
        until = null;
        break;
      }
      until = at;
    }
    if (until != null) _hold(resources[end.resource], end, until);
  }
}

const _none = 1e-5;

/// The time at which the first clip of [list] after [end] has its whole
/// weight, or null when none follows in time.
double? _nextFull(
  _Edge end,
  List<_Edge> starts,
  List<int> list,
  List<ResourceData> resources,
) {
  double? first;
  for (final s in starts) {
    if (s.resource == end.resource || !list.contains(s.resource)) continue;
    if (!(s.full > end.full && s.full - end.full < clipSeam)) continue;
    if (!_sameGroups(resources[s.resource], resources[end.resource])) continue;
    if (first == null || s.full < first) first = s.full;
  }
  return first;
}

bool _sameGroups(ResourceData a, ResourceData b) {
  final x = a.groupInclude, y = b.groupInclude;
  if (x.length != y.length) return false;
  for (final e in x.entries) {
    if (y[e.key] != e.value) return false;
  }
  return true;
}

/// Keeps the weight that [r] has at [end] until the time [until].
void _hold(ResourceData r, _Edge end, double until) {
  final had = r.controls['contribution']!, keys = had.floats!.keys.toList();
  final at = end.key, last = keys[at];
  // A smooth key takes its slope from the key after it, which the hold moves.
  if (last.tangent == _smooth) return;
  if (at + 2 < keys.length && keys[at + 2].time < until) return;
  final off = keys[at + 1];
  keys.replaceRange(at + 1, at + 2, [
    if (off.time < until) ...[
      Key(off.time, last.value, _stepped),
      Key(until, off.value, off.tangent),
    ] else ...[
      Key(until, last.value, _linear),
      off,
    ],
  ]);
  r.controls['contribution'] = Control(
    had.name,
    had.type,
    Curve<Object?>(keys),
    crc: had.crc,
    flags: had.flags,
  );
}

const _stepped = 1, _linear = 2, _smooth = 3;
