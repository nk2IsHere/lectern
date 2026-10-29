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

  SnapCodec? codecOf(Object o) => _byType[o.runtimeType];
  SnapCodec? codecFor(Type t) => _byType[t];
  SnapCodec? codecByTag(String tag) => _byTag[tag];
  SnapFnFactory? factoryOf(String kind) => _fns[kind];
}

// Value tags.
const _tNull = 0, _tFalse = 1, _tTrue = 2, _tInt = 3, _tDouble = 4;
const _tString = 5, _tRef = 6, _tObject = 7, _tList = 8, _tMap = 9;
const _tSet = 10, _tTyped = 11, _tCustom = 12, _tFn = 13, _tRecord = 14;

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
    list<Map<String, dynamic>>();
    list<Map<String, Object?>>();
    list<List<dynamic>>();
    list<List<double>>();
    map<String, dynamic>();
    map<String, Object?>();
    map<String, Object>();
    map<Object?, Object?>();
    map<dynamic, dynamic>();
    map<Object, Object?>();
    map<String, String>();
    map<String, double>();
    map<String, int>();
    map<String, bool>();
    map<int, Object?>();
    map<int, dynamic>();
    map<String, List<dynamic>>();
    set<String>();
    set<int>();
    set<Object?>();
    set<dynamic>();
    set<Object>();
  }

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
    _addList(const [] is List<E> ? const [] : <E>[], () => <E>[], frozen);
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

const _typedKinds = <Type>[
  Uint8List,
  Int8List,
  Uint16List,
  Int16List,
  Uint32List,
  Int32List,
  Int64List,
  Float32List,
  Float64List,
];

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

  /// What is being written (the error message's context).
  final _context = <String>[];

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
    _ids[o] = _next++;
  }

  /// Whether [o] has been written or registered.
  bool has(Object o) => _ids.containsKey(o);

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
      uint(_ids[o]!);
      _context.add('${c.tag}#${_ids[o]}');
      c.write(this, o);
      _context.removeLast();
    }
    uint(0x7fffffff);
  }

  String _where() => _context.isEmpty ? 'top' : _context.join(' > ');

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
      _ids[o] = _next++;
      byte(_tObject);
      str(codec.tag);
      _context.add('new ${codec.tag}');
      codec.writeNew(this, o);
      _context.removeLast();
      _queue.add((o, codec));
      return;
    }
    switch (o) {
      case final TypedData t:
        final k = _typedKind(t);
        if (k < 0) {
          throw SnapError('typed data ${t.runtimeType} (${_where()})');
        }
        _ids[o] = _next++;
        byte(_tTyped);
        byte(k);
        final b = t.buffer.asUint8List(t.offsetInBytes, t.lengthInBytes);
        bytes(b);
      case final List l:
        final k = _kinds.listKinds[l.runtimeType];
        if (k == null) throw SnapError('list ${l.runtimeType} (${_where()})');
        _ids[o] = _next++;
        byte(_tList);
        uint(k);
        uint(l.length);
        for (var i = 0; i < l.length; i++) {
          value(l[i]);
        }
      case final Map m:
        final k = _kinds.mapKinds[m.runtimeType];
        if (k == null) throw SnapError('map ${m.runtimeType} (${_where()})');
        _ids[o] = _next++;
        byte(_tMap);
        uint(k);
        uint(m.length);
        m.forEach((key, val) {
          value(key);
          value(val);
        });
      case final Set s:
        final k = _kinds.setKinds[s.runtimeType];
        if (k == null) throw SnapError('set ${s.runtimeType} (${_where()})');
        _ids[o] = _next++;
        byte(_tSet);
        uint(k);
        uint(s.length);
        for (final e in s) {
          value(e);
        }
      case final Function f:
        final r = _recipes[f];
        if (r == null) {
          throw SnapError(
            'a closure without a recipe: ${f.runtimeType} (${_where()})',
          );
        }
        _ids[o] = _next++;
        byte(_tFn);
        str(r.$1);
        uint(r.$2.length);
        for (final a in r.$2) {
          value(a);
        }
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
    _ids[o] = _next++;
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
        _queue.add((o, codec));
        return o;
      case _tTyped:
        final k = byte();
        final slot = _objs.length;
        _objs.add(null);
        final b = bytes();
        final o = switch (_typedKinds[k]) {
          const (Uint8List) => b,
          const (Int8List) => Int8List.sublistView(b),
          const (Uint16List) => Uint16List.sublistView(b),
          const (Int16List) => Int16List.sublistView(b),
          const (Uint32List) => Uint32List.sublistView(b),
          const (Int32List) => Int32List.sublistView(b),
          const (Int64List) => Int64List.sublistView(b),
          const (Float32List) => Float32List.sublistView(b),
          _ => Float64List.sublistView(b),
        };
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
