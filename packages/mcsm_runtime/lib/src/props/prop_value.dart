// Typed property values, their equivalence, and a tracked store's deltas.
part of 'property_store.dart';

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

/// [v] rounded to float32 through a kept one-element list (perf: a list
/// per float compare).
double _f32(double v) {
  final s = _f32Scratch..[0] = v;
  return s[0];
}

final _f32Scratch = Float32List(1);

/// Equivalence (MetaOp 9) on typed-mirror JSON: floats as float32, maps and
/// lists deeply, Symbol names and handle files ignored.
bool propEquals(String type, Object? a, Object? b) {
  if (type == 'float' && a is num && b is num) {
    return _f32(a.toDouble()) == _f32(b.toDouble());
  }
  return _jsonEquals(a, b);
}

bool _jsonEquals(Object? a, Object? b) {
  // Maps apart: their closures captured a and b, which gave every call (a
  // number's, a list's) a context (perf).
  if (a is Map && b is Map) return _mapEquals(a, b);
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

/// [propEquals] of [cur] and a `LocationInfo` value of [agent], the node
/// Symbol [node] in 16 hex digits and the transform's rotation and
/// translation, without making that value.
bool locationEquals(
  Object? cur,
  String agent,
  String node,
  double rx,
  double ry,
  double rz,
  double rw,
  double tx,
  double ty,
  double tz,
) {
  if (cur is! Map ||
      _plainKeys(cur) != 4 ||
      cur[r'$type'] != 'LocationInfo' ||
      cur['mAttachmentAgent'] != agent) {
    return false;
  }
  final n = cur['mAttachmentNode'];
  if (n is! Map || _plainKeys(n) != 1 || n[r'$sym'] != node) return false;
  final t = cur['mInitialLocalTransform'];
  if (t is! Map || _plainKeys(t) != 3 || t[r'$type'] != 'Transform') {
    return false;
  }
  final r = t['mRot'], p = t['mTrans'];
  return r is List &&
      r.length == 4 &&
      _numEq(r[0], rx) &&
      _numEq(r[1], ry) &&
      _numEq(r[2], rz) &&
      _numEq(r[3], rw) &&
      p is List &&
      p.length == 3 &&
      _numEq(p[0], tx) &&
      _numEq(p[1], ty) &&
      _numEq(p[2], tz);
}

/// [a] == [b] as [_jsonEquals] compares a list's elements, a double unboxed.
bool _numEq(Object? a, double b) => a is double ? a == b : a == b;

/// The keys of [m] that are not decorative.
int _plainKeys(Map m) {
  final outer = _plainMap, outerN = _plainN;
  _plainMap = m;
  _plainN = 0;
  m.forEach(_countPlain);
  final n = _plainN;
  _plainMap = outer;
  _plainN = outerN;
  return n;
}

Map? _plainMap;
var _plainN = 0;

void _countPlain(Object? k, Object? v) {
  if (!_decorative(_plainMap!, k)) _plainN++;
}

bool _decorative(Map m, Object? k) =>
    (k == 'name' && m.containsKey(r'$sym')) ||
    (k == 'file' && m.containsKey(r'$handle'));

/// The same non-decorative keys with equal values (counted, not as two
/// sets: per map-valued property compared each frame; perf).
bool _mapEquals(Map a, Map b) {
  // By forEach through top-level functions, the walk's state in fields
  // saved across nested maps (perf: two key iterators per map compared).
  final oa = _eqA, ob = _eqB, on = _eqN, ook = _eqOk;
  _eqA = a;
  _eqB = b;
  _eqN = 0;
  _eqOk = true;
  a.forEach(_eqOne);
  final ok = _eqOk;
  if (ok) b.forEach(_eqCount);
  final n = _eqN;
  _eqA = oa;
  _eqB = ob;
  _eqN = on;
  _eqOk = ook;
  return ok && n == 0;
}

Map? _eqA, _eqB;
var _eqN = 0;
var _eqOk = true;

void _eqOne(Object? k, Object? v) {
  if (!_eqOk) return;
  final a = _eqA!, b = _eqB!;
  if (_decorative(a, k)) return;
  _eqN++;
  if (!b.containsKey(k) || _decorative(b, k) || !_jsonEquals(v, b[k])) {
    _eqOk = false;
  }
}

void _eqCount(Object? k, Object? v) {
  if (!_decorative(_eqB!, k)) _eqN--;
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

/// One set's changes in a [PropDelta]. A [full] change holds every own key
/// in order, any other its changed keys. They are [count] key records from
/// word [first] of the delta's keys. [parents], [writeTarget] (0 for none) and
/// [flags] are null when they did not change.
final class PropSetChange {
  const PropSetChange(
    this.id,
    this.storeKey,
    this.name, {
    required this.full,
    required this.first,
    required this.count,
    this.parents,
    this.writeTarget,
    this.flags,
    this.tail,
  });
  final int id;
  final String? storeKey;
  final String name;
  final bool full;
  final int first, count;
  final List<int>? parents;
  final int? writeTarget;
  final int? flags;

  /// The keys from this index on were inserted since the last delta. The
  /// replica moves each to the end of its order. Null when there are none.
  final int? tail;
}

/// A tracked [PropertyStore]'s changes between two [PropertyStore.takeDelta]
/// calls. Each changed key is a record of the crc64, a word of the form
/// ([_removedForm] for a removed key) with the type id above it, and the
/// value words that the form takes ([_formWords]). A value of the object form is the next of [objects]. The
/// type names from id [typesFrom] on and the Strings of [stringIds] are
/// new to the replica.
final class PropDelta {
  const PropDelta(
    this.sets, {
    this.keys = const [],
    this.objects = const [],
    this.typesFrom = 0,
    this.types = const [],
    this.stringIds = const [],
    this.strings = const [],
  });
  final List<PropSetChange> sets;
  final List<int> keys;
  final List<PropValue> objects;
  final int typesFrom;
  final List<String> types;
  final List<int> stringIds;
  final List<String> strings;

  /// [c]'s keys in order.
  List<int> keysOf(PropSetChange c) {
    final out = <int>[];
    var at = c.first;
    for (var i = 0; i < c.count; i++) {
      out.add(keys[at]);
      final form = keys[at + 1] & 0xFFFFFFFF;
      at += form == _removedForm ? 2 : 2 + _formWords(form);
    }
    return out;
  }
}

/// The form of a removed key in a [PropDelta], which no value's form is.
const _removedForm = 0xFFFFFFFF;

/// One watched key's write counter ([PropertyStore.keyClockOf]).
final class KeyClock {
  KeyClock._();

  /// The writes and removals of the key in any set so far.
  int count = 0;
}
