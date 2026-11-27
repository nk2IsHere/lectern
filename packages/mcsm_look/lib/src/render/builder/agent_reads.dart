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
