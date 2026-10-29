// The snapshot object-graph codec (spec 2026-10-29-state-snapshots): a
// binary stream of values in which every object is written once and named
// by its index after that, so shared references and cycles come back as
// they were. Classes are written by codecs ([SnapCodec]) that live in their
// own libraries (private fields); a codec writes what the object's
// constructor needs ([SnapCodec.writeNew]) where the object is first
// referenced and the rest of its state ([SnapCodec.write]) later, in queue
// order, so a cycle never runs through a constructor.
//
// Objects the reader already has (the fresh session's roots, the slice's
// data) are registered on both sides in the same order ([SnapWriter.known],
// [SnapReader.known]) and only their state is written.
import 'dart:collection';
import 'dart:typed_data';

/// A snapshot that can't be written or read (a class without a codec, a
/// stream out of step).
class SnapError extends Error {
  SnapError(this.message);
  final String message;
  @override
  String toString() => 'SnapError: $message';
}

/// Writes and reads one class's objects.
abstract class SnapCodec<T extends Object> {
  const SnapCodec(this.tag);

  /// The class's name in the stream.
  final String tag;

  Type get type => T;

  /// What [make] needs to construct the object (its constructor's inputs),
  /// written where the object is first referenced. References are allowed,
  /// but no reference back to this object.
  void writeNew(SnapWriter w, T o) =>
      throw SnapError('$tag is not constructible (a known object only)');

  /// The object, constructed from what [writeNew] wrote.
  T make(SnapReader r) =>
      throw SnapError('$tag is not constructible (a known object only)');

  /// The object's state (everything [writeNew] didn't cover).
  void write(SnapWriter w, T o);

  /// Restores what [write] wrote into [o].
  void read(SnapReader r, T o);

  /// Whether a new object has state after its constructor's inputs: one
  /// without (a vector: [writeNew] holds it all) isn't queued for [write].
  bool get hasState => true;
}

/// A [SnapCodec] made of functions.
class FnCodec<T extends Object> extends SnapCodec<T> {
  FnCodec(
    super.tag, {
    void Function(SnapWriter w, T o)? writeNew,
    T Function(SnapReader r)? make,
    void Function(SnapWriter w, T o)? write,
    void Function(SnapReader r, T o)? read,
  }) : _writeNew = writeNew,
       _make = make,
       _write = write,
       _read = read;

  final void Function(SnapWriter w, T o)? _writeNew;
  final T Function(SnapReader r)? _make;
  final void Function(SnapWriter w, T o)? _write;
  final void Function(SnapReader r, T o)? _read;

  @override
  void writeNew(SnapWriter w, T o) =>
      _writeNew == null ? super.writeNew(w, o) : _writeNew(w, o);
  @override
  T make(SnapReader r) => _make == null ? super.make(r) : _make(r);
  @override
  void write(SnapWriter w, T o) => _write?.call(w, o);
  @override
  void read(SnapReader r, T o) => _read?.call(r, o);
  @override
  bool get hasState => _write != null || _read != null;
}

/// Makes a function again from its recipe's arguments.
typedef SnapFnFactory = Function Function(List<Object?> args);

final _recipes = Expando<(String, List<Object?>)>('snap fn recipe');

/// [fn] with its recipe: a snapshot writes the closure as [kind] and
/// [args], and the reader makes it again with the factory registered for
/// [kind] ([SnapRegistry.fn]). Every closure kept in game state is made
/// through one of these (a closure without a recipe can't be written).
F snapFn<F extends Function>(F fn, String kind, List<Object?> args) {
  _recipes[fn] = (kind, args);
  return fn;
}

/// The recipe [snapFn] gave [fn], if any.
(String, List<Object?>)? snapFnRecipe(Function fn) => _recipes[fn];

/// The codecs and closure factories a snapshot knows.
class SnapRegistry {
  final _byType = HashMap<Type, SnapCodec>();
  final _byTag = <String, SnapCodec>{};
  final _fns = <String, SnapFnFactory>{};

  /// Adds [codec] for objects whose runtime type is [type] (default: the
  /// codec's own type argument).
  void add<T extends Object>(SnapCodec<T> codec, {Type? type}) {
    final t = type ?? T;
    if (_byTag.containsKey(codec.tag) && !identical(_byTag[codec.tag], codec)) {
      throw SnapError('codec tag ${codec.tag} registered twice');
    }
    _byType[t] = codec;
    _byTag[codec.tag] = codec;
  }

  /// [add] for a codec of functions.
  void codec<T extends Object>(
    String tag, {
    void Function(SnapWriter w, T o)? writeNew,
    T Function(SnapReader r)? make,
    void Function(SnapWriter w, T o)? write,
    void Function(SnapReader r, T o)? read,
    Type? type,
  }) => add<T>(
    FnCodec<T>(tag, writeNew: writeNew, make: make, write: write, read: read),
    type: type,
  );

  /// The factory for closures made by `snapFn(…, kind, …)`.
  void fn(String kind, SnapFnFactory factory) {
    if (_fns.containsKey(kind)) throw SnapError('fn $kind registered twice');
    _fns[kind] = factory;
  }

  /// Where an object the reader has in its own data came from (a value
  /// the slice's manifest holds, shared by a property set): its kind and
  /// arguments, or null. Asked for each container before it is written.
  (String, List<Object?>)? Function(SnapWriter w, Object o)? originOf;

  /// Finds the object an origin names, in the reader's data.
  Object Function(SnapReader r, String kind, List<Object?> args)?
  resolveOrigin;

  /// Whether a container [originOf] names was changed in place since its
  /// origin made it: the writer then writes its content too, and the reader
  /// puts it into its own copy ([patchedOrigin] after).
  bool Function(Object o)? originChanged;

  /// Called with the reader's copy of an origin it patched.
  void Function(Object o)? patchedOrigin;

  SnapCodec? codecOf(Object o) => _byType[o.runtimeType];
  SnapCodec? codecFor(Type t) => _byType[t];
  SnapCodec? codecByTag(String tag) => _byTag[tag];
  SnapFnFactory? factoryOf(String kind) => _fns[kind];
}

// Value tags.
const _tNull = 0, _tFalse = 1, _tTrue = 2, _tInt = 3, _tDouble = 4;
const _tString = 5, _tRef = 6, _tObject = 7, _tList = 8, _tMap = 9;
const _tSet = 10, _tTyped = 11, _tCustom = 12, _tFn = 13, _tRecord = 14;
const _tOrigin = 15;

// Container kinds: the element types, and how the list or map was made
// (growable, fixed-length, unmodifiable: [_Kinds.listFinish] turns the
// growable copy read back into the same kind).

class _Kinds {
  _Kinds() {
    list<dynamic>();
    list<Object?>();
    list<Object>();
    list<double>();
    list<int>();
    list<String>();
    list<num>();
    list<bool>();
    list<double?>();
    list<int?>();
    list<String?>();
    list<List<dynamic>>();
    list<Map<String, dynamic>>();
    list<Map<dynamic, dynamic>>();
    list<Map<Object?, dynamic>>();
    list<List<Object?>>();
    list<Map<String, Object?>>();
    list<Map<dynamic, Object?>>();
    list<Map<Object?, Object?>>();
    list<List<Object>>();
    list<Map<String, Object>>();
    list<Map<dynamic, Object>>();
    list<Map<Object?, Object>>();
    list<List<double>>();
    list<Map<String, double>>();
    list<Map<dynamic, double>>();
    list<Map<Object?, double>>();
    list<List<int>>();
    list<Map<String, int>>();
    list<Map<dynamic, int>>();
    list<Map<Object?, int>>();
    list<List<String>>();
    list<Map<String, String>>();
    list<Map<dynamic, String>>();
    list<Map<Object?, String>>();
    list<List<num>>();
    list<Map<String, num>>();
    list<Map<dynamic, num>>();
    list<Map<Object?, num>>();
    map<dynamic, dynamic>();
    map<dynamic, Object?>();
    map<dynamic, Object>();
    map<dynamic, double>();
    map<dynamic, int>();
    map<dynamic, String>();
    map<dynamic, num>();
    map<dynamic, bool>();
    map<dynamic, double?>();
    map<dynamic, int?>();
    map<dynamic, String?>();
    map<dynamic, List<dynamic>>();
    map<dynamic, Map<String, dynamic>>();
    map<dynamic, Map<dynamic, dynamic>>();
    map<dynamic, Map<Object?, dynamic>>();
    map<dynamic, List<Object?>>();
    map<dynamic, Map<String, Object?>>();
    map<dynamic, Map<dynamic, Object?>>();
    map<dynamic, Map<Object?, Object?>>();
    map<dynamic, List<Object>>();
    map<dynamic, Map<String, Object>>();
    map<dynamic, Map<dynamic, Object>>();
    map<dynamic, Map<Object?, Object>>();
    map<dynamic, List<double>>();
    map<dynamic, Map<String, double>>();
    map<dynamic, Map<dynamic, double>>();
    map<dynamic, Map<Object?, double>>();
    map<dynamic, List<int>>();
    map<dynamic, Map<String, int>>();
    map<dynamic, Map<dynamic, int>>();
    map<dynamic, Map<Object?, int>>();
    map<dynamic, List<String>>();
    map<dynamic, Map<String, String>>();
    map<dynamic, Map<dynamic, String>>();
    map<dynamic, Map<Object?, String>>();
    map<dynamic, List<num>>();
    map<dynamic, Map<String, num>>();
    map<dynamic, Map<dynamic, num>>();
    map<dynamic, Map<Object?, num>>();
    map<Object?, dynamic>();
    map<Object?, Object?>();
    map<Object?, Object>();
    map<Object?, double>();
    map<Object?, int>();
    map<Object?, String>();
    map<Object?, num>();
    map<Object?, bool>();
    map<Object?, double?>();
    map<Object?, int?>();
    map<Object?, String?>();
    map<Object?, List<dynamic>>();
    map<Object?, Map<String, dynamic>>();
    map<Object?, Map<dynamic, dynamic>>();
    map<Object?, Map<Object?, dynamic>>();
    map<Object?, List<Object?>>();
    map<Object?, Map<String, Object?>>();
    map<Object?, Map<dynamic, Object?>>();
    map<Object?, Map<Object?, Object?>>();
    map<Object?, List<Object>>();
    map<Object?, Map<String, Object>>();
    map<Object?, Map<dynamic, Object>>();
    map<Object?, Map<Object?, Object>>();
    map<Object?, List<double>>();
    map<Object?, Map<String, double>>();
    map<Object?, Map<dynamic, double>>();
    map<Object?, Map<Object?, double>>();
    map<Object?, List<int>>();
    map<Object?, Map<String, int>>();
    map<Object?, Map<dynamic, int>>();
    map<Object?, Map<Object?, int>>();
    map<Object?, List<String>>();
    map<Object?, Map<String, String>>();
    map<Object?, Map<dynamic, String>>();
    map<Object?, Map<Object?, String>>();
    map<Object?, List<num>>();
    map<Object?, Map<String, num>>();
    map<Object?, Map<dynamic, num>>();
    map<Object?, Map<Object?, num>>();
    map<Object, dynamic>();
    map<Object, Object?>();
    map<Object, Object>();
    map<Object, double>();
    map<Object, int>();
    map<Object, String>();
    map<Object, num>();
    map<Object, bool>();
    map<Object, double?>();
    map<Object, int?>();
    map<Object, String?>();
    map<Object, List<dynamic>>();
    map<Object, Map<String, dynamic>>();
    map<Object, Map<dynamic, dynamic>>();
    map<Object, Map<Object?, dynamic>>();
    map<Object, List<Object?>>();
    map<Object, Map<String, Object?>>();
    map<Object, Map<dynamic, Object?>>();
    map<Object, Map<Object?, Object?>>();
    map<Object, List<Object>>();
    map<Object, Map<String, Object>>();
    map<Object, Map<dynamic, Object>>();
    map<Object, Map<Object?, Object>>();
    map<Object, List<double>>();
    map<Object, Map<String, double>>();
    map<Object, Map<dynamic, double>>();
    map<Object, Map<Object?, double>>();
    map<Object, List<int>>();
    map<Object, Map<String, int>>();
    map<Object, Map<dynamic, int>>();
    map<Object, Map<Object?, int>>();
    map<Object, List<String>>();
    map<Object, Map<String, String>>();
    map<Object, Map<dynamic, String>>();
    map<Object, Map<Object?, String>>();
    map<Object, List<num>>();
    map<Object, Map<String, num>>();
    map<Object, Map<dynamic, num>>();
    map<Object, Map<Object?, num>>();
    map<String, dynamic>();
    map<String, Object?>();
    map<String, Object>();
    map<String, double>();
    map<String, int>();
    map<String, String>();
    map<String, num>();
    map<String, bool>();
    map<String, double?>();
    map<String, int?>();
    map<String, String?>();
    map<String, List<dynamic>>();
    map<String, Map<String, dynamic>>();
    map<String, Map<dynamic, dynamic>>();
    map<String, Map<Object?, dynamic>>();
    map<String, List<Object?>>();
    map<String, Map<String, Object?>>();
    map<String, Map<dynamic, Object?>>();
    map<String, Map<Object?, Object?>>();
    map<String, List<Object>>();
    map<String, Map<String, Object>>();
    map<String, Map<dynamic, Object>>();
    map<String, Map<Object?, Object>>();
    map<String, List<double>>();
    map<String, Map<String, double>>();
    map<String, Map<dynamic, double>>();
    map<String, Map<Object?, double>>();
    map<String, List<int>>();
    map<String, Map<String, int>>();
    map<String, Map<dynamic, int>>();
    map<String, Map<Object?, int>>();
    map<String, List<String>>();
    map<String, Map<String, String>>();
    map<String, Map<dynamic, String>>();
    map<String, Map<Object?, String>>();
    map<String, List<num>>();
    map<String, Map<String, num>>();
    map<String, Map<dynamic, num>>();
    map<String, Map<Object?, num>>();
    map<int, dynamic>();
    map<int, Object?>();
    map<int, Object>();
    map<int, double>();
    map<int, int>();
    map<int, String>();
    map<int, num>();
    map<int, bool>();
    map<int, double?>();
    map<int, int?>();
    map<int, String?>();
    map<int, List<dynamic>>();
    map<int, Map<String, dynamic>>();
    map<int, Map<dynamic, dynamic>>();
    map<int, Map<Object?, dynamic>>();
    map<int, List<Object?>>();
    map<int, Map<String, Object?>>();
    map<int, Map<dynamic, Object?>>();
    map<int, Map<Object?, Object?>>();
    map<int, List<Object>>();
    map<int, Map<String, Object>>();
    map<int, Map<dynamic, Object>>();
    map<int, Map<Object?, Object>>();
    map<int, List<double>>();
    map<int, Map<String, double>>();
    map<int, Map<dynamic, double>>();
    map<int, Map<Object?, double>>();
    map<int, List<int>>();
    map<int, Map<String, int>>();
    map<int, Map<dynamic, int>>();
    map<int, Map<Object?, int>>();
    map<int, List<String>>();
    map<int, Map<String, String>>();
    map<int, Map<dynamic, String>>();
    map<int, Map<Object?, String>>();
    map<int, List<num>>();
    map<int, Map<String, num>>();
    map<int, Map<dynamic, num>>();
    map<int, Map<Object?, num>>();
    set<String>();
    set<int>();
    set<Object?>();
    set<dynamic>();
    set<Object>();
    constMap(const <String, dynamic>{});
    constMap(const <String, Object?>{});
    constMap(const <String, Object>{});
    constMap(const <Object?, Object?>{});
    constMap(const <dynamic, dynamic>{});
    constMap(const <String, String>{});
    constMap(const <String, double>{});
    constMap(const <String, int>{});
    constMap(const <int, Object?>{});
  }

  /// A const map's kind (a const literal of [K], [V]): read back as an
  /// unmodifiable map of the same types.
  void constMap<K, V>(Map<K, V> proto) {
    // An empty one is the canonical const itself.
    Map<Object?, Object?> frozen(Map<Object?, Object?> m) =>
        m.isEmpty ? proto : Map<K, V>.unmodifiable(m as Map<K, V>);
    _addMap(proto, () => <K, V>{}, frozen);
    // A non-empty one is written as the unmodifiable map it reads back as
    // (no const can be made at run time), so a restored game writes the
    // same bytes.
    map<K, V>();
    constFrozen[mapKinds[proto.runtimeType]!] =
        mapKinds[Map<K, V>.unmodifiable(const {}).runtimeType]!;
  }

  /// A const map kind → the unmodifiable map kind of its types.
  final constFrozen = <int, int>{};

  final listKinds = <Type, int>{};
  final listMakers = <List<Object?> Function()>[];
  final listFinish = <List<Object?> Function(List<Object?>)?>[];
  final mapKinds = <Type, int>{};
  final mapMakers = <Map<Object?, Object?> Function()>[];
  final mapFinish = <Map<Object?, Object?> Function(Map<Object?, Object?>)?>[];
  final setKinds = <Type, int>{};
  final setMakers = <Set<Object?> Function()>[];

  void list<E>() {
    _addList(<E>[], () => <E>[], null);
    List<Object?> fixed(List<Object?> l) => (l as List<E>).toList(growable: false);
    List<Object?> frozen(List<Object?> l) => List<E>.unmodifiable(l as List<E>);
    _addList(List<E>.empty(), () => <E>[], fixed);
    _addList(<E>[].toList(growable: false), () => <E>[], fixed);
    _addList(List<E>.unmodifiable(const []), () => <E>[], frozen);
    _addList(UnmodifiableListView<E>(<E>[]), () => <E>[], frozen);
  }

  void map<K, V>() {
    _addMap(<K, V>{}, () => <K, V>{}, null);
    Map<Object?, Object?> frozen(Map<Object?, Object?> m) =>
        Map<K, V>.unmodifiable(m as Map<K, V>);
    _addMap(Map<K, V>.unmodifiable(const {}), () => <K, V>{}, frozen);
    _addMap(UnmodifiableMapView<K, V>(<K, V>{}), () => <K, V>{}, frozen);
  }

  void set<E>() {
    if (setKinds.containsKey(<E>{}.runtimeType)) return;
    setKinds[<E>{}.runtimeType] = setMakers.length;
    setMakers.add(() => <E>{});
  }

  void _addList(
    List<Object?> proto,
    List<Object?> Function() make,
    List<Object?> Function(List<Object?>)? finish,
  ) {
    if (listKinds.containsKey(proto.runtimeType)) return;
    listKinds[proto.runtimeType] = listMakers.length;
    listMakers.add(make);
    listFinish.add(finish);
  }

  void _addMap(
    Map<Object?, Object?> proto,
    Map<Object?, Object?> Function() make,
    Map<Object?, Object?> Function(Map<Object?, Object?>)? finish,
  ) {
    if (mapKinds.containsKey(proto.runtimeType)) return;
    mapKinds[proto.runtimeType] = mapMakers.length;
    mapMakers.add(make);
    mapFinish.add(finish);
  }
}

final _kinds = _Kinds();

/// Adds a list element type the value codec knows (both sides, before use).
void snapListKind<E>() => _kinds.list<E>();

/// Adds a map type the value codec knows (both sides, before use).
void snapMapKind<K, V>() => _kinds.map<K, V>();

/// Adds a set type the value codec knows (both sides, before use).
void snapSetKind<E>() => _kinds.set<E>();

/// Adds the kind of const maps like [proto] (a const literal; both sides,
/// before use).
void snapConstMapKind<K, V>(Map<K, V> proto) => _kinds.constMap<K, V>(proto);


int _typedKind(TypedData t) => switch (t) {
  Uint8List() => 0,
  Int8List() => 1,
  Uint16List() => 2,
  Int16List() => 3,
  Uint32List() => 4,
  Int32List() => 5,
  Int64List() => 6,
  Float32List() => 7,
  Float64List() => 8,
  _ => -1,
};

/// Writes a snapshot stream.
class SnapWriter {
  SnapWriter(this.registry);

  final SnapRegistry registry;

  /// What codecs share during one write (e.g. a Lua state's boot objects),
  /// by key.
  final env = <Object, Object?>{};
  Uint8List _buf = Uint8List(1 << 16);
  int _len = 0;
  late ByteData _bd = ByteData.sublistView(_buf);

  final _ids = HashMap<Object, int>.identity();
  int _next = 0;
  final _strings = HashMap<String, int>();
  final _queue = Queue<(Object, SnapCodec)>();

  // For error messages: the object whose state (or constructor inputs) was
  // being written when each object was first met, and each object's tag.
  final _parent = <int>[];
  final _tag = <String>[];
  final _current = <int>[];

  int _assign(Object o, String tag) {
    final id = _next++;
    _ids[o] = id;
    while (_parent.length < id) {
      _parent.add(-1);
      _tag.add('?');
    }
    _parent.add(_current.isEmpty ? -1 : _current.last);
    _tag.add(tag);
    return id;
  }

  int _originsOff = 0;

  /// Container types no kind names, written as `Object?` ones (a kind to
  /// add: their element type comes back wider).
  final unknownKinds = <String>{};

  /// Runs [write] with origins off: objects are written as they are, even
  /// where [SnapRegistry.originOf] names them (the data that names them is
  /// being written).
  void noOrigins(void Function() write) {
    _originsOff++;
    try {
      write();
    } finally {
      _originsOff--;
    }
  }

  /// Records, at each object's start, the byte offset (debugging: [at]).
  bool trace = false;
  final _traceAt = <int>[];
  final _traceObj = <int>[];
  final _traceWhat = <String>[];

  void _mark(int id, String what) {
    if (!trace) return;
    _traceAt.add(_len);
    _traceObj.add(id);
    _traceWhat.add(what);
  }

  /// A trace mark of the caller's ([at] names it).
  void traceMark(String what) => _mark(_current.isEmpty ? -1 : _current.last, what);

  /// With [trace] on: bytes and objects per traced kind (what each object's
  /// start mark names, up to the next mark), largest first.
  List<(String, int, int)> traceStats() {
    final bytes = <String, int>{}, count = <String, int>{};
    for (var i = 0; i < _traceAt.length; i++) {
      final end = i + 1 < _traceAt.length ? _traceAt[i + 1] : _len;
      final k = _traceWhat[i].replaceAll(RegExp(r'<.*>'), '<>');
      bytes[k] = (bytes[k] ?? 0) + end - _traceAt[i];
      count[k] = (count[k] ?? 0) + 1;
    }
    return [for (final k in bytes.keys) (k, bytes[k]!, count[k]!)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// The object being written at byte [offset] (with [trace] on), as its
  /// path.
  String at(int offset) {
    var lo = 0, hi = _traceAt.length - 1, best = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_traceAt[mid] <= offset) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (best < 0) return 'before any object';
    final saved = [..._current];
    _current
      ..clear()
      ..add(_traceObj[best]);
    final p = path;
    _current
      ..clear()
      ..addAll(saved);
    return '${_traceWhat[best]} at +${offset - _traceAt[best]}: $p';
  }

  /// The chain of objects that led to [o]'s first writing (debugging).
  String pathOf(Object o) {
    final id = _ids[o];
    if (id == null) return '(not written)';
    final saved = [..._current];
    _current
      ..clear()
      ..add(id);
    final p = path;
    _current
      ..clear()
      ..addAll(saved);
    return p;
  }

  /// The chain of objects that led to the object being written now.
  String get path {
    final out = <String>[];
    var id = _current.isEmpty ? -1 : _current.last;
    for (var guard = 0; id >= 0 && guard < 40; guard++) {
      out.add('${id < _tag.length ? _tag[id] : '?'}#$id');
      id = id < _parent.length ? _parent[id] : -1;
    }
    return out.reversed.join(' > ');
  }

  /// Objects written so far (known ones included).
  int get objects => _next;

  /// Bytes written so far.
  int get length => _len;

  void _grow(int n) {
    if (_len + n <= _buf.length) return;
    var size = _buf.length * 2;
    while (size < _len + n) {
      size *= 2;
    }
    final b = Uint8List(size)..setRange(0, _len, _buf);
    _buf = b;
    _bd = ByteData.sublistView(_buf);
  }

  /// The stream so far.
  Uint8List takeBytes() => Uint8List.sublistView(_buf, 0, _len);

  // --- primitives ------------------------------------------------------------

  void byte(int b) {
    _grow(1);
    _buf[_len++] = b;
  }

  /// A non-negative int.
  void uint(int v) {
    if (v < 0) throw SnapError('uint $v < 0 (${_where()})');
    _grow(10);
    while (v >= 0x80) {
      _buf[_len++] = (v & 0x7f) | 0x80;
      v >>>= 7;
    }
    _buf[_len++] = v;
  }

  /// Any int (64-bit, zigzag).
  void int_(int v) {
    var z = (v << 1) ^ (v >> 63);
    _grow(10);
    while (z & ~0x7f != 0) {
      _buf[_len++] = (z & 0x7f) | 0x80;
      z >>>= 7;
    }
    _buf[_len++] = z;
  }

  void boolean(bool b) => byte(b ? 1 : 0);

  /// A double, every bit (NaN payloads and −0 too).
  void f64(double v) {
    _grow(8);
    _bd.setFloat64(_len, v, Endian.little);
    _len += 8;
  }

  void str(String s) {
    final i = _strings[s];
    if (i != null) {
      uint(i);
      return;
    }
    final n = _strings.length;
    _strings[s] = n;
    uint(n);
    uint(s.length);
    _grow(s.length * 3);
    // Code units as uint16 (Dart strings are UTF-16; Lua's hold bytes).
    for (var k = 0; k < s.length; k++) {
      final c = s.codeUnitAt(k);
      if (c < 0x80) {
        _buf[_len++] = c;
      } else {
        _buf[_len++] = 0x80 | (c & 0x7f);
        _buf[_len++] = c >> 7;
        if (c >= 0x4000) {
          _buf[_len - 1] |= 0x80;
          _buf[_len++] = c >> 14;
        }
      }
    }
  }

  void strOrNull(String? s) {
    if (s == null) {
      byte(0);
    } else {
      byte(1);
      str(s);
    }
  }

  void bytes(Uint8List b) {
    uint(b.length);
    _grow(b.length);
    _buf.setRange(_len, _len + b.length, b);
    _len += b.length;
  }

  /// A section marker the reader checks ([SnapReader.mark]).
  void mark(int m) => uint(m);

  // --- objects ---------------------------------------------------------------

  /// Registers an object the reader has already (same order on both sides).
  void known(Object o) {
    if (_ids.containsKey(o)) throw SnapError('known object registered twice');
    _assign(o, 'known ${o.runtimeType}');
  }

  /// Whether [o] has been written or registered.
  bool has(Object o) => _ids.containsKey(o);

  int _strong = -1;

  /// Marks the objects written so far as the strongly held graph: weak
  /// tables written after it list only entries whose keys are in it (an
  /// entry whose key another weak table's value holds is garbage-to-be).
  void sealStrong() => _strong = _next;

  /// Whether [o] is in the strongly held graph ([sealStrong]; before it,
  /// whether it was written).
  bool heldStrongly(Object o) {
    final id = _ids[o];
    return id != null && (_strong < 0 || id < _strong);
  }

  /// Queues [o]'s state ([SnapCodec.write], by its codec or [codec]).
  void fillKnown(Object o, [SnapCodec? codec]) {
    final c = codec ?? registry.codecOf(o);
    if (c == null) throw SnapError('no codec for ${o.runtimeType}');
    if (!_ids.containsKey(o)) {
      throw SnapError('${o.runtimeType} filled but not known');
    }
    _queue.add((o, c));
  }

  /// Writes every queued object's state.
  void finish() {
    while (_queue.isNotEmpty) {
      final (o, c) = _queue.removeFirst();
      final id = _ids[o]!;
      uint(id);
      _current
        ..clear()
        ..add(id);
      if (trace) _mark(id, 'state of ${c.tag}');
      c.write(this, o);
      _current.removeLast();
    }
    uint(0x7fffffff);
  }

  /// What is being written now (for error messages).
  String get where => _where();

  String _where() =>
      'path ${_current.isEmpty ? 'top' : path}';

  /// A value: null, bool, int, double, String, a container (identity kept)
  /// of values, typed data, a function with a recipe, or an object with a
  /// codec.
  void value(Object? v) {
    switch (v) {
      case null:
        byte(_tNull);
      case true:
        byte(_tTrue);
      case false:
        byte(_tFalse);
      case final int i:
        byte(_tInt);
        int_(i);
      case final double d:
        byte(_tDouble);
        f64(d);
      case final String s:
        byte(_tString);
        str(s);
      default:
        _object(v);
    }
  }

  /// An object reference (identity kept); same as [value].
  void ref(Object? o) => value(o);

  void _object(Object o) {
    final id = _ids[o];
    if (id != null) {
      byte(_tRef);
      uint(id);
      return;
    }
    final codec = registry.codecOf(o);
    if (codec != null) {
      final id = _assign(o, codec.tag);
      byte(_tObject);
      str(codec.tag);
      _current.add(id);
      if (trace) _mark(id, 'new ${codec.tag}');
      codec.writeNew(this, o);
      _current.removeLast();
      if (codec.hasState) _queue.add((o, codec));
      return;
    }
    if (_originsOff == 0 && (o is Map || o is List)) {
      final origin = registry.originOf?.call(this, o);
      if (origin != null) {
        _current.add(_assign(o, 'origin ${origin.$1}'));
        byte(_tOrigin);
        str(origin.$1);
        values(origin.$2);
        // Changed in place: its content, for the reader's copy.
        final changed = registry.originChanged?.call(o) ?? false;
        boolean(changed);
        if (changed) {
          _originsOff++;
          if (o is List) {
            values(o);
          } else {
            final m = o as Map;
            uint(m.length);
            m.forEach((k, v) {
              value(k);
              value(v);
            });
          }
          _originsOff--;
        }
        _current.removeLast();
        return;
      }
    }
    switch (o) {
      case final TypedData t:
        final k = _typedKind(t);
        if (k < 0) {
          throw SnapError('typed data ${t.runtimeType} (${_where()})');
        }
        _assign(o, 'typed');
        byte(_tTyped);
        byte(k);
        final b = t.buffer.asUint8List(t.offsetInBytes, t.lengthInBytes);
        bytes(b);
      case final List l:
        var k = _kinds.listKinds[l.runtimeType];
        if (k == null) {
          // A list type no kind names: read back as List<Object?>.
          unknownKinds.add('${l.runtimeType}');
          k = _kinds.listKinds[<Object?>[].runtimeType]!;
        }
        _current.add(_assign(o, 'list'));
        if (trace) _mark(_current.last, 'list ${l.runtimeType}');
        byte(_tList);
        uint(k);
        uint(l.length);
        for (var i = 0; i < l.length; i++) {
          value(l[i]);
        }
        _current.removeLast();
      case final Map m:
        var k = _kinds.mapKinds[m.runtimeType];
        if (k == null) {
          unknownKinds.add('${m.runtimeType}');
          k = _kinds.mapKinds[<Object?, Object?>{}.runtimeType]!;
        } else if (m.isNotEmpty) {
          k = _kinds.constFrozen[k] ?? k;
        }
        _current.add(_assign(o, 'map'));
        if (trace) _mark(_current.last, 'map ${m.runtimeType}');
        byte(_tMap);
        uint(k);
        uint(m.length);
        m.forEach((key, val) {
          value(key);
          value(val);
        });
        _current.removeLast();
      case final Set s:
        var k = _kinds.setKinds[s.runtimeType];
        if (k == null) {
          unknownKinds.add('${s.runtimeType}');
          k = _kinds.setKinds[<Object?>{}.runtimeType]!;
        }
        _current.add(_assign(o, 'set'));
        if (trace) _mark(_current.last, 'set ${s.runtimeType}');
        byte(_tSet);
        uint(k);
        uint(s.length);
        for (final e in s) {
          value(e);
        }
        _current.removeLast();
      case final Function f:
        final r = _recipes[f];
        if (r == null) {
          throw SnapError(
            'a closure without a recipe: ${f.runtimeType} (${_where()})',
          );
        }
        _current.add(_assign(o, 'fn ${r.$1}'));
        byte(_tFn);
        str(r.$1);
        uint(r.$2.length);
        for (final a in r.$2) {
          value(a);
        }
        _current.removeLast();
      case final Record rec:
        final c = registry.codecFor(rec.runtimeType);
        if (c == null) {
          throw SnapError('record ${rec.runtimeType} (${_where()})');
        }
        byte(_tRecord);
        str(c.tag);
        c.writeNew(this, rec);
      default:
        throw SnapError('no codec for ${o.runtimeType} (${_where()})');
    }
  }

  /// Starts an object written by the caller (a typed collection kept by
  /// identity, an object of a class without a codec): true when [o] is new
  /// (the caller writes it now), false when a reference was written.
  bool begin(Object o) {
    final id = _ids[o];
    if (id != null) {
      byte(_tRef);
      uint(id);
      return false;
    }
    _assign(o, 'custom ${o.runtimeType}');
    byte(_tCustom);
    return true;
  }

  // --- typed collections without identity ------------------------------------

  void list<T>(List<T> l, void Function(T e) write) {
    uint(l.length);
    for (var i = 0; i < l.length; i++) {
      write(l[i]);
    }
  }

  void iter<T>(Iterable<T> l, void Function(T e) write) {
    final items = l is List<T> ? l : l.toList();
    uint(items.length);
    for (final e in items) {
      write(e);
    }
  }

  void map<K, V>(
    Map<K, V> m,
    void Function(K k) writeKey,
    void Function(V v) writeValue,
  ) {
    uint(m.length);
    m.forEach((k, v) {
      writeKey(k);
      writeValue(v);
    });
  }

  /// A list of values (refs and values alike).
  void values(Iterable<Object?> l) => iter<Object?>(l, value);

  void doubles(List<double> l) => list<double>(l, f64);
  void ints(List<int> l) => list<int>(l, int_);
  void strs(Iterable<String> l) => iter<String>(l, str);

  void f64OrNull(double? v) {
    if (v == null) {
      byte(0);
    } else {
      byte(1);
      f64(v);
    }
  }

  void intOrNull(int? v) {
    if (v == null) {
      byte(0);
    } else {
      byte(1);
      int_(v);
    }
  }

  void boolOrNull(bool? v) => byte(v == null ? 2 : (v ? 1 : 0));
}

/// Reads a snapshot stream written by [SnapWriter].
class SnapReader {
  SnapReader(this.registry, Uint8List bytes)
    : _buf = bytes,
      _bd = ByteData.sublistView(bytes);

  final SnapRegistry registry;

  /// What codecs share during one read, by key.
  final env = <Object, Object?>{};
  final Uint8List _buf;
  final ByteData _bd;
  int _pos = 0;
  final _objs = <Object?>[];
  final _strings = <String>[];
  final _queue = Queue<(Object, SnapCodec)>();

  /// Objects read so far (known ones included).
  int get objects => _objs.length;

  /// Every object read so far, by its index (a restore's consistency checks).
  List<Object?> get table => _objs;

  // --- primitives ------------------------------------------------------------

  int byte() => _buf[_pos++];

  int uint() {
    var v = 0, shift = 0;
    while (true) {
      final b = _buf[_pos++];
      v |= (b & 0x7f) << shift;
      if (b < 0x80) return v;
      shift += 7;
    }
  }

  int int_() {
    var z = 0, shift = 0;
    while (true) {
      final b = _buf[_pos++];
      z |= (b & 0x7f) << shift;
      if (b < 0x80) break;
      shift += 7;
    }
    return (z >>> 1) ^ -(z & 1);
  }

  bool boolean() => byte() != 0;

  double f64() {
    final v = _bd.getFloat64(_pos, Endian.little);
    _pos += 8;
    return v;
  }

  String str() {
    final i = uint();
    if (i < _strings.length) return _strings[i];
    if (i != _strings.length) throw SnapError('string table out of step');
    final n = uint();
    final units = Uint16List(n);
    for (var k = 0; k < n; k++) {
      final b = _buf[_pos++];
      if (b < 0x80) {
        units[k] = b;
      } else {
        final b1 = _buf[_pos++];
        var c = (b & 0x7f) | ((b1 & 0x7f) << 7);
        if (b1 >= 0x80) c |= _buf[_pos++] << 14;
        units[k] = c;
      }
    }
    final s = String.fromCharCodes(units);
    _strings.add(s);
    return s;
  }

  String? strOrNull() => byte() == 0 ? null : str();

  Uint8List bytes() {
    final n = uint();
    final b = Uint8List.fromList(Uint8List.sublistView(_buf, _pos, _pos + n));
    _pos += n;
    return b;
  }

  void mark(int m) {
    final got = uint();
    if (got != m) throw SnapError('out of step: mark $got, expected $m');
  }

  // --- objects ---------------------------------------------------------------

  void known(Object o) => _objs.add(o);

  void fillKnown(Object o, [SnapCodec? codec]) {
    final c = codec ?? registry.codecOf(o);
    if (c == null) throw SnapError('no codec for ${o.runtimeType}');
    _queue.add((o, c));
  }

  /// Reads every queued object's state, as [SnapWriter.finish] wrote it.
  void finish() {
    while (_queue.isNotEmpty) {
      final (o, c) = _queue.removeFirst();
      final id = uint();
      if (id >= _objs.length || !identical(_objs[id], o)) {
        throw SnapError('out of step at ${c.tag}: object $id');
      }
      c.read(this, o);
    }
    final end = uint();
    if (end != 0x7fffffff) throw SnapError('out of step at the end');
  }

  Object? value() {
    final t = byte();
    switch (t) {
      case _tNull:
        return null;
      case _tFalse:
        return false;
      case _tTrue:
        return true;
      case _tInt:
        return int_();
      case _tDouble:
        return f64();
      case _tString:
        return str();
      case _tRef:
        return _objs[uint()];
      case _tObject:
        final tag = str();
        final codec = registry.codecByTag(tag);
        if (codec == null) throw SnapError('no codec for tag $tag');
        final slot = _objs.length;
        _objs.add(null);
        final o = codec.make(this);
        _objs[slot] = o;
        if (codec.hasState) _queue.add((o, codec));
        return o;
      case _tTyped:
        final k = byte();
        final slot = _objs.length;
        _objs.add(null);
        final b = bytes();
        // Typed lists of their own (not views), byte for byte.
        final TypedData o = switch (k) {
          0 => b,
          1 => Int8List(b.length),
          2 => Uint16List(b.length >> 1),
          3 => Int16List(b.length >> 1),
          4 => Uint32List(b.length >> 2),
          5 => Int32List(b.length >> 2),
          6 => Int64List(b.length >> 3),
          7 => Float32List(b.length >> 2),
          _ => Float64List(b.length >> 3),
        };
        if (k != 0) o.buffer.asUint8List(o.offsetInBytes, b.length).setAll(0, b);
        _objs[slot] = o;
        return o;
      case _tList:
        final k = uint();
        final n = uint();
        final l = _kinds.listMakers[k]();
        final slot = _objs.length;
        _objs.add(l);
        for (var i = 0; i < n; i++) {
          l.add(value());
        }
        if (_kinds.listFinish[k] case final f?) {
          final done = f(l);
          _objs[slot] = done;
          return done;
        }
        return l;
      case _tMap:
        final k = uint();
        final n = uint();
        final m = _kinds.mapMakers[k]();
        final slot = _objs.length;
        _objs.add(m);
        for (var i = 0; i < n; i++) {
          final key = value();
          m[key] = value();
        }
        if (_kinds.mapFinish[k] case final f?) {
          final done = f(m);
          _objs[slot] = done;
          return done;
        }
        return m;
      case _tSet:
        final k = uint();
        final n = uint();
        final s = _kinds.setMakers[k]();
        _objs.add(s);
        for (var i = 0; i < n; i++) {
          s.add(value());
        }
        return s;
      case _tFn:
        final kind = str();
        final slot = _objs.length;
        _objs.add(null);
        final n = uint();
        final args = [for (var i = 0; i < n; i++) value()];
        final f = registry.factoryOf(kind);
        if (f == null) throw SnapError('no factory for closure $kind');
        final fn = f(args);
        _recipes[fn] = (kind, args);
        _objs[slot] = fn;
        return fn;
      case _tRecord:
        final tag = str();
        final codec = registry.codecByTag(tag);
        if (codec == null) throw SnapError('no codec for record $tag');
        return codec.make(this);
      case _tOrigin:
        final kind = str();
        final slot = _objs.length;
        _objs.add(null);
        final args = values();
        final f = registry.resolveOrigin;
        if (f == null) throw SnapError('no resolver for origin $kind');
        final o = f(this, kind, args);
        _objs[slot] = o;
        if (boolean()) {
          if (o is List) {
            final content = values();
            o
              ..clear()
              ..addAll(content);
          } else {
            final m = o as Map;
            final n = uint();
            final entries = [
              for (var i = 0; i < n; i++) (value(), value()),
            ];
            m.clear();
            for (final (k, v) in entries) {
              m[k] = v;
            }
          }
          registry.patchedOrigin?.call(o);
        }
        return o;
      case _tCustom:
        throw SnapError('a custom object read as a value');
      default:
        throw SnapError('bad value tag $t at $_pos');
    }
  }

  /// A reference read as [T].
  T ref<T>() => value() as T;

  /// An object written with [SnapWriter.begin]: [create] makes it (it is
  /// registered at once), [fill] reads the rest.
  T begin<T extends Object>(T Function() create, [void Function(T o)? fill]) {
    final t = byte();
    if (t == _tRef) return _objs[uint()] as T;
    if (t != _tCustom) throw SnapError('expected a custom object, tag $t');
    final slot = _objs.length;
    _objs.add(null);
    final o = create();
    _objs[slot] = o;
    fill?.call(o);
    return o;
  }

  // --- typed collections without identity ------------------------------------

  List<T> list<T>(T Function() read) {
    final n = uint();
    return [for (var i = 0; i < n; i++) read()];
  }

  /// Clears [target] and fills it.
  void listInto<T>(List<T> target, T Function() read) {
    target.clear();
    final n = uint();
    for (var i = 0; i < n; i++) {
      target.add(read());
    }
  }

  void setInto<T>(Set<T> target, T Function() read) {
    target.clear();
    final n = uint();
    for (var i = 0; i < n; i++) {
      target.add(read());
    }
  }

  Map<K, V> map<K, V>(K Function() readKey, V Function() readValue) {
    final n = uint();
    final m = <K, V>{};
    for (var i = 0; i < n; i++) {
      final k = readKey();
      m[k] = readValue();
    }
    return m;
  }

  void mapInto<K, V>(
    Map<K, V> target,
    K Function() readKey,
    V Function() readValue,
  ) {
    target.clear();
    final n = uint();
    for (var i = 0; i < n; i++) {
      final k = readKey();
      target[k] = readValue();
    }
  }

  List<Object?> values() => list<Object?>(value);
  List<double> doubles() => list<double>(f64);
  List<int> ints() => list<int>(int_);
  List<String> strs() => list<String>(str);

  double? f64OrNull() => byte() == 0 ? null : f64();
  int? intOrNull() => byte() == 0 ? null : int_();
  bool? boolOrNull() => switch (byte()) {
    0 => false,
    1 => true,
    _ => null,
  };

  /// Whether the whole stream was read.
  bool get atEnd => _pos == _buf.length;
}

/// An [Expando] whose live entries can be listed (a snapshot writes the
/// entries whose keys it holds). Entries die with their keys, as an
/// Expando's do; the list of keys holds them weakly.
class SnapWeakMap<K extends Object, V extends Object> {
  SnapWeakMap([String? name]) : _e = Expando<V>(name);
  final Expando<V> _e;
  final _keys = <WeakReference<K>>[];
  int _since = 0;

  V? operator [](K key) => _e[key];

  void operator []=(K key, V? value) {
    if (value != null && _e[key] == null) {
      _keys.add(WeakReference(key));
      if (++_since > 4096) _prune();
    }
    _e[key] = value;
  }

  // Drops the references of gone or unset keys, and the later copies of a
  // key removed and set again (each set after a removal adds a reference).
  void _prune() {
    _since = 0;
    final seen = HashSet<K>.identity();
    _keys.removeWhere((r) {
      final k = r.target;
      return k == null || _e[k] == null || !seen.add(k);
    });
  }

  /// The live entries (keys still reachable and set), oldest first.
  List<(K, V)> get entries {
    _prune();
    return [
      for (final r in _keys)
        if (r.target case final k?)
          if (_e[k] case final v?) (k, v),
    ];
  }

  /// Every entry removed.
  void clear() {
    for (final (k, _) in entries) {
      _e[k] = null;
    }
    _keys.clear();
  }

  /// The entries whose keys [w] has written, as (key, value) pairs.
  void snapWrite(SnapWriter w, void Function(V v) writeValue) {
    final live = [
      for (final e in entries)
        if (w.heldStrongly(e.$1)) e,
    ];
    w.uint(live.length);
    for (final (k, v) in live) {
      w.ref(k);
      writeValue(v);
    }
  }

  void snapRead(SnapReader r, V Function() readValue) {
    clear();
    final n = r.uint();
    for (var i = 0; i < n; i++) {
      final k = r.ref<K>();
      this[k] = readValue();
    }
  }
}
