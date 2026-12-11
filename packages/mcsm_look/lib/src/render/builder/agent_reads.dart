import 'package:mcsm_chore/mcsm_chore.dart' show KeyMarks, PropKeys;

import '../frame_source.dart';

// What a walk over the agents reads of their keys, kept while each read
// reads the same (the one-builder spec's G1.6: both seasons' walks keep an
// agent's batches by these).

/// `Mesh <stem> - Visible`, the key that hides an agent's mesh, by stem,
/// made once.
String meshVisibleKey(String stem) =>
    _visibleKeys[stem] ??= 'Mesh $stem - Visible';

final _visibleKeys = <String, String>{};

/// Whether every key in [reads] reads on [a] as it did: walked by forEach
/// through a top-level function (perf: an iterator and an entry per key
/// each time an agent's keys' version moved).
bool agentReadsHold(Map<String, Object?> reads, SceneAgent a) {
  final outer = _holdAgent;
  _holdAgent = a;
  _holdOk = true;
  reads.forEach(_holdOne);
  final ok = _holdOk;
  _holdAgent = outer;
  _holdOk = true;
  return ok;
}

SceneAgent? _holdAgent;
var _holdOk = true;

/// The keys that a walk read of one agent, each with its value as read, in
/// the order of the first reads. With the agent's key marks the reads hold
/// from a tick, and a check reads again only the keys marked after it.
final class KeyReads {
  // alloc: with the reader's kept values
  KeyReads(SceneAgent a) : _marks = a.keyMarks, _tick = a.keyMarks?.tick ?? 0;

  final _at = <String, int>{};
  // alloc: with the reader's kept values
  final _names = <String>[];
  // alloc: with the reader's kept values
  final _keys = <int>[];
  // alloc: with the reader's kept values
  final _values = <Object?>[];
  KeyMarks? _marks;
  int _tick;

  /// Whether [key] was read.
  bool has(String key) => _at.containsKey(key);

  /// The value [key] gave as [snapRead] keeps it.
  Object? operator [](String key) => switch (_at[key]) {
    final i? => _values[i],
    null => null,
  };

  /// Records [key]'s value [snap] as [snapRead] keeps it, or replaces the
  /// value of a key read before.
  void put(String key, Object? snap) {
    final i = _at[key];
    if (i != null) {
      _values[i] = snap;
      return;
    }
    _at[key] = _names.length;
    _names.add(key);
    _keys.add(PropKeys.named(key));
    _values.add(snap);
  }

  /// Calls [f] with each key and value in the order of the first reads.
  void forEach(void Function(String key, Object? snap) f) {
    for (var i = 0; i < _names.length; i++) {
      f(_names[i], _values[i]);
    }
  }

  /// Whether every key reads on [a] as it did. A true answer moves the
  /// reads' tick to [a]'s marks.
  bool holds(SceneAgent a) {
    final m = a.keyMarks;
    final since = m != null && identical(m, _marks);
    final tick = _tick;
    final names = _names, keys = _keys, values = _values;
    for (var i = 0; i < names.length; i++) {
      if (since && m.markOf(keys[i]) <= tick) continue;
      if (!sameRead(values[i], a.keys(names[i]))) return false;
    }
    held(a);
    return true;
  }

  /// Adds to [out] each key whose value on [a] differs from its read.
  void changedOn(SceneAgent a, List<String> out) {
    final m = a.keyMarks;
    final since = m != null && identical(m, _marks);
    final tick = _tick;
    final names = _names, keys = _keys, values = _values;
    for (var i = 0; i < names.length; i++) {
      if (since && m.markOf(keys[i]) <= tick) continue;
      if (!sameRead(values[i], a.keys(names[i]))) out.add(names[i]);
    }
  }

  /// Takes every read as holding on [a] now: the reads' tick moves to
  /// [a]'s marks.
  void held(SceneAgent a) {
    final m = _marks = a.keyMarks;
    _tick = m?.tick ?? 0;
  }
}

void _holdOne(String key, Object? value) {
  if (_holdOk && !sameRead(value, _holdAgent!.keys(key))) _holdOk = false;
}

/// A value a key read gave, as [sameRead] compares it later: numbers, bools
/// and strings as they are, lists and maps copied; anything else can't be
/// compared and counts as changed ([_opaque]).
Object? snapRead(Object? v) => switch (v) {
  null || num() || bool() || String() => v,
  final List<Object?> l => _snapList(l),
  final Map<Object?, Object?> m => _snapMap(m),
  _ => _opaque,
};

Object _snapList(List<Object?> l) {
  final out = <Object?>[];
  for (final e in l) {
    final s = snapRead(e);
    if (identical(s, _opaque)) return _opaque;
    out.add(s);
  }
  return out;
}

Object _snapMap(Map<Object?, Object?> m) {
  final out = <Object?, Object?>{};
  for (final MapEntry(:key, :value) in m.entries) {
    final s = snapRead(value);
    if (identical(s, _opaque)) return _opaque;
    out[key] = s;
  }
  return out;
}

final _opaque = Object();

/// Whether [now] reads as [snap] did: the same type of number with the same
/// bits (a sign of zero shows in the blocks), the same bool or string, lists
/// and maps the same throughout.
bool sameRead(Object? snap, Object? now) {
  if (identical(snap, _opaque)) return false;
  if (snap == null || snap is bool || snap is String) return snap == now;
  if (snap is double) {
    return now is double && now == snap && now.isNegative == snap.isNegative;
  }
  if (snap is int) return now is int && now == snap;
  if (snap is List<Object?>) {
    if (now is! List<Object?> || now.length != snap.length) return false;
    for (var i = 0; i < snap.length; i++) {
      if (!sameRead(snap[i], now[i])) return false;
    }
    return true;
  }
  if (snap is Map<Object?, Object?>) {
    if (now is! Map<Object?, Object?> || now.length != snap.length) {
      return false;
    }
    // By forEach through a top-level function (perf: an iterator and an
    // entry per key otherwise); the walk's map is saved across nesting.
    final outer = _mapNow;
    _mapNow = now;
    _mapOk = true;
    snap.forEach(_mapOne);
    final ok = _mapOk;
    _mapNow = outer;
    _mapOk = true;
    return ok;
  }
  return false;
}

Map<Object?, Object?>? _mapNow;
var _mapOk = true;

void _mapOne(Object? key, Object? value) {
  if (!_mapOk) return;
  final now = _mapNow!;
  if (!now.containsKey(key) || !sameRead(value, now[key])) _mapOk = false;
}
