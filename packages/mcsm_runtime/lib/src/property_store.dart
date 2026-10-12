// Property sets with parents, local overrides and deferred key callbacks
// (REPORT-engine Q1e, Q4; KeyInfo::SetValue 0x42d160, flush 0x42d460).
import 'dart:collection';
import 'dart:typed_data';

/// A typed value: the type name and its typed-mirror JSON value.
final class PropValue {
  const PropValue(this.type, this.value);
  final String type;
  final Object? value;

  @override
  String toString() => '$type $value';
}

class _Record {
  final fns = <Object>[];
  bool dirty = false;
}

double _f32(double v) => (Float32List(1)..[0] = v)[0];

/// Equivalence (MetaOp 9) on typed-mirror JSON: floats as float32, maps and
/// lists deeply, Symbol names and handle files ignored.
bool propEquals(String type, Object? a, Object? b) {
  if (type == 'float' && a is num && b is num) {
    return _f32(a.toDouble()) == _f32(b.toDouble());
  }
  return _jsonEquals(a, b);
}

bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    bool decorative(Map m, Object? k) =>
        (k == 'name' && m.containsKey(r'$sym')) ||
        (k == 'file' && m.containsKey(r'$handle'));
    final ka = a.keys.where((k) => !decorative(a, k)).toSet();
    final kb = b.keys.where((k) => !decorative(b, k)).toSet();
    if (ka.length != kb.length || !ka.containsAll(kb)) return false;
    return ka.every((k) => _jsonEquals(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}

/// The type a JSON value most likely has (keys whose type the data doesn't
/// carry).
String inferPropType(Object? v) => switch (v) {
  bool() => 'bool',
  int() => 'int32',
  double() => 'float',
  String() => 'String',
  {r'$sym': _} => 'Symbol',
  {r'$handle': _} => 'Handle<>',
  {r'$type': final String t} => t,
  List(length: 3) => 'Vector3',
  List(length: 4) => 'Color',
  List(length: 2) => 'Vector2',
  _ => 'unknown',
};

/// A PropertySet: own keys in insertion order, an ordered parent list, and
/// key-callback records.
class PropSet {
  PropSet._(this.store, this.name);

  final PropertyStore store;
  final String name;
  int flags = 0;
  final _keys = <int, PropValue>{};
  final parents = <PropSet>[];

  /// [p] is this set or one of its ancestors (`IsMyParent`, recursive).
  bool isOrInherits(PropSet p) {
    final seen = <PropSet>{};
    bool walk(PropSet s) {
      if (identical(s, p)) return true;
      if (!seen.add(s)) return false;
      return s.parents.any(walk);
    }

    return walk(this);
  }
  final _children = <PropSet>[];
  final _records = <int, _Record>{};

  /// Adds [p] at the end of the parent list.
  void addParent(PropSet p) {
    if (identical(p, this) || parents.contains(p)) return;
    parents.add(p);
    p._children.add(this);
  }

  Iterable<int> get ownKeys => _keys.keys;
  PropValue? own(int crc) => _keys[crc];

  /// The value: own keys, then the parents depth first in list order.
  PropValue? get(int crc) => _get(crc, {});

  PropValue? _get(int crc, Set<PropSet> seen) {
    if (!seen.add(this)) return null;
    final v = _keys[crc];
    if (v != null) return v;
    for (final p in parents) {
      final pv = p._get(crc, seen);
      if (pv != null) return pv;
    }
    return null;
  }

  bool has(int crc) => get(crc) != null;

  /// `KeyInfo::SetValue` through `GetKeyInfo(flags 2)`: a key that exists
  /// here or in a parent gets [value] (in its existing type) as a local
  /// override; an Equivalent value changes nothing; a missing key is a no-op
  /// (false).
  bool set(int crc, Object? value) {
    final cur = get(crc);
    if (cur == null) return false;
    if (propEquals(cur.type, cur.value, value)) return true;
    _keys[crc] = PropValue(cur.type, value);
    _mark(crc);
    return true;
  }

  /// `PropertyCreate`: a new local key of [type] with [value]; an existing
  /// local key keeps its type and value.
  void create(int crc, String type, Object? value) {
    if (_keys.containsKey(crc)) return;
    _keys[crc] = PropValue(type, value);
  }

  /// A local write that creates the key with [type] if this set lacks it
  /// (`SetKeyValue<T>(…, create = 1)`); an equal value changes nothing.
  void setLocal(int crc, String type, Object? value) {
    final cur = _keys[crc];
    if (cur != null && propEquals(cur.type, cur.value, value)) return;
    _keys[crc] = PropValue(cur?.type ?? type, value);
    _mark(crc);
  }

  /// Loads a key without callbacks (data, scene setup).
  void put(int crc, PropValue v) => _keys[crc] = v;

  /// `ResetGame`'s runtime-set reset (0x42e8e0): the local keys go.
  void clearLocal() => _keys.clear();

  /// `PropertyRemove`: the local key only.
  bool remove(int crc) => _keys.remove(crc) != null;

  /// AnimationManager's apply (0x95ed30): the chore's mixed [value] is
  /// written when it differs from the current one, creating the key (typed
  /// by the value) if nothing defines it.
  void applyChoreValue(int crc, Object? value) {
    final cur = get(crc);
    if (cur == null) {
      _keys[crc] = PropValue(inferPropType(value), value);
      _mark(crc);
      return;
    }
    if (propEquals(cur.type, cur.value, value)) return;
    _keys[crc] = PropValue(cur.type, value);
    _mark(crc);
  }

  /// 0x42ca00: this set's record goes dirty and the set is queued; children
  /// that inherit the key (don't override it) are marked too.
  void _mark(int crc) {
    final r = _records[crc];
    if (r != null) {
      r.dirty = true;
      store._queue(this);
    }
    for (final c in _children) {
      if (!c._keys.containsKey(crc)) c._mark(crc);
    }
  }

  /// `PropertyAddKeyCallback`: false when the same [fn] is already there.
  bool addKeyCallback(int crc, Object fn) {
    final r = _records.putIfAbsent(crc, _Record.new);
    if (r.fns.any((f) => identical(f, fn) || f == fn)) return false;
    r.fns.add(fn);
    return true;
  }

  bool removeKeyCallback(int crc, Object fn) =>
      _records[crc]?.fns.remove(fn) ?? false;

  bool hasKeyCallback(int crc, Object fn) =>
      _records[crc]?.fns.any((f) => identical(f, fn) || f == fn) ?? false;

  @override
  String toString() => 'PropSet($name)';
}

/// Every property set by name, the pending-callback queue and the flush
/// counter (`[0xdd97bc]`).
class PropertyStore {
  PropertyStore({Map<String, Object?>? Function(String file)? loadRecord})
    : _load = loadRecord ?? ((_) => null);

  final Map<String, Object?>? Function(String file) _load;
  final _sets = <String, PropSet?>{};

  /// Bumped by every [flush] (`WaitForCallbacks`).
  int counter = 0;

  final _pending = Queue<PropSet>();
  final _queued = Set<PropSet>.identity();

  /// The resource set of `.prop` [file] with its parents, or null if the
  /// slice doesn't have it.
  PropSet? resource(String file) {
    final key = file.toLowerCase();
    if (_sets.containsKey(key)) return _sets[key];
    final rec = _load(file);
    if (rec == null) return _sets[key] = null;
    final s = _sets[key] = PropSet._(this, key);
    s.flags = (rec['flags'] as num?)?.toInt() ?? 0;
    fill(s, rec);
    return s;
  }

  /// `Create` of a `.prop` [file]: a new empty resource set, or null when
  /// one by that name exists (loaded, in the slice, or created).
  PropSet? create(String file) {
    if (resource(file) != null) return null;
    final key = file.toLowerCase();
    return _sets[key] = PropSet._(this, key);
  }

  /// A set no name reaches (an embedded PropertySet value's).
  PropSet detached(String name) => PropSet._(this, name);

  /// [s] filled from a typed-mirror PropertySet value (`parents`, `props`).
  void fill(PropSet s, Map<Object?, Object?> value) {
    for (final p in (value['parents'] as List? ?? const []).cast<Map>()) {
      if (p['file'] case final String f when f.isNotEmpty) {
        final ps = resource(f);
        if (ps != null) s.addParent(ps);
      }
    }
    for (final p in (value['props'] as List? ?? const []).cast<Map>()) {
      final k = (p['key'] as Map)[r'$sym'] as String;
      s.put(parseKey(k), PropValue(p['type'] as String, p['value']));
    }
  }

  /// A named runtime set (created on demand).
  PropSet named(String name) => _sets.putIfAbsent(
    'runtime:${name.toLowerCase()}',
    () => PropSet._(this, name.toLowerCase()),
  )!;

  /// An agent's own set (created on demand; the session fills it).
  PropSet agent(String name) {
    final key = 'agent:${name.toLowerCase()}';
    return _sets.putIfAbsent(key, () => PropSet._(this, key))!;
  }

  bool hasAgent(String name) => _sets[('agent:${name.toLowerCase()}')] != null;

  /// The sets loaded or made so far.
  Iterable<PropSet> get sets => _sets.values.whereType<PropSet>();

  /// Drops every key callback (a Lua reset drops the engine's Lua refs).
  void clearCallbacks() {
    for (final s in _sets.values) {
      s?._records.clear();
    }
    _pending.clear();
    _queued.clear();
  }

  void _queue(PropSet s) {
    if (_queued.add(s)) _pending.add(s);
  }

  /// The flush (0x42d460): the counter advances; each queued set runs its
  /// dirty records' callbacks in insertion order, up to 10 rounds while
  /// re-dirtied; sets queued meanwhile run in this flush. [run] gets the set,
  /// the key and the callback.
  void flush(void Function(PropSet set, int key, Object fn) run) {
    counter++;
    var budget = 150 * (_pending.isEmpty ? 1 : _pending.length);
    while (_pending.isNotEmpty && budget-- > 0) {
      final s = _pending.removeFirst();
      _queued.remove(s);
      for (var round = 0; round < 10; round++) {
        final dirty = [
          for (final MapEntry(:key, :value) in s._records.entries)
            if (value.dirty) (key, value),
        ];
        if (dirty.isEmpty) break;
        for (final (key, r) in dirty) {
          r.dirty = false;
          for (final fn in [...r.fns]) {
            run(s, key, fn);
          }
        }
      }
    }
  }

  /// `PropProcessCallbacks(set)`: [s]'s dirty records run now (children
  /// stay queued for the next flush).
  void flushSet(PropSet s, void Function(PropSet set, int key, Object fn) run) {
    for (final MapEntry(:key, :value) in [...s._records.entries]) {
      if (!value.dirty) continue;
      value.dirty = false;
      for (final fn in [...value.fns]) {
        run(s, key, fn);
      }
    }
  }

  /// A key Symbol from 16 hex digits.
  static int parseKey(String hex) =>
      (int.parse(hex.substring(0, 8), radix: 16) << 32) |
      int.parse(hex.substring(8), radix: 16);
}
