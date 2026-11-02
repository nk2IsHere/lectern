// Container values (DCArray, List, Set, Map) as Lua sees them: a new
// ScriptObject table over the value in place (see
// formats/telltale/engine-api/frame.md, "Containers").
import 'package:mcsm_runtime/mcsm_runtime.dart' show PropSet;

/// The template arguments of [type] (`Map<String,int,less<String>>` →
/// `[String, int, less<String>]`).
List<String> templateArgs(String type) {
  final open = type.indexOf('<');
  if (open < 0 || !type.endsWith('>')) return const [];
  final inner = type.substring(open + 1, type.length - 1);
  final out = <String>[];
  var depth = 0, start = 0;
  for (var i = 0; i < inner.length; i++) {
    final c = inner[i];
    if (c == '<') depth++;
    if (c == '>') depth--;
    if (c == ',' && depth == 0) {
      out.add(inner.substring(start, i).trim());
      start = i + 1;
    }
  }
  out.add(inner.substring(start).trim());
  return out;
}

/// Whether values of [type] are containers (MCD flag 0x100).
bool isContainerType(String type) => const [
  'DCArray<',
  'List<',
  'Set<',
  'Map<',
  'SArray<',
  'Deque<',
].any(type.startsWith);

/// The default value of a new key or element of [type].
Object? defaultPropValue(String type) {
  const zero = {r'$handle': '0000000000000000'};
  return switch (type) {
    'bool' => false,
    'int32' || 'uint32' || 'int' => 0,
    'float' || 'double' => 0.0,
    'String' => '',
    'Symbol' => {r'$sym': '0000000000000000'},
    'Vector2' => [0.0, 0.0],
    'Vector3' => [0.0, 0.0, 0.0],
    'Color' => [0.0, 0.0, 0.0, 0.0],
    'Quaternion' => [0.0, 0.0, 0.0, 1.0],
    'PropertySet' => <String, Object?>{
      r'$type': 'PropertySet',
      'version': 2,
      'flags': 0,
      'parents': <Object?>[],
      'props': <Object?>[],
    },
    'AnimOrChore' => {r'$type': 'AnimOrChore', 'mhAnim': zero, 'mhChore': zero},
    _ when type.startsWith('Map<') => {r'$map': <Object?>[]},
    _ when isContainerType(type) => <Object?>[],
    _ when type.startsWith('Handle<') => zero,
    _ when type.startsWith('TRange<') => {
      r'$type': type,
      'min': 0.0,
      'max': 0.0,
    },
    _ when type.startsWith('ScriptEnum:') => {r'$type': type, 'mCurValue': ''},
    _ => null,
  };
}

/// `less<T>` for Set elements and Map keys: Strings byte-wise then by length
/// (formats "Containers"), numbers numerically, Symbols by CRC [INF]; null
/// when the type has no order we model.
int? containerCompare(Object? a, Object? b) {
  if (a is String && b is String) return a.compareTo(b);
  if (a is num && b is num) return a.compareTo(b);
  if (a is Map &&
      b is Map &&
      a.containsKey(r'$sym') &&
      b.containsKey(r'$sym')) {
    return BigInt.parse(
      a[r'$sym'] as String,
      radix: 16,
    ).compareTo(BigInt.parse(b[r'$sym'] as String, radix: 16));
  }
  return null;
}

/// A container value: a JSON list, or `{$map: [[k, v], …]}` for a Map.
class ContainerRef {
  ContainerRef(this.type, this.value);
  final String type;
  final Object value;

  bool get keyed => type.startsWith('Map<');
  bool get isSet => type.startsWith('Set<');
  bool get isList => type.startsWith('List<');
  bool get isArray => !keyed && !isSet && !isList;
  List<String> get _args => templateArgs(type);
  String get keyType => keyed ? _args.first : 'int32';
  String get elementType => keyed ? _args[1] : _args.first;

  List get _entries =>
      keyed ? ((value as Map)[r'$map'] as List) : value as List;

  /// The live entries: values, or `[key, value]` lists for a Map.
  List get entries => _entries;

  int get length => _entries.length;

  /// The 0-based [i]th element (a Map's value), or null.
  Object? at(int i) {
    final e = _entries;
    if (i < 0 || i >= e.length) return null;
    return keyed ? (e[i] as List)[1] : e[i];
  }

  /// A Map's value under [key] (case-sensitive), or null.
  Object? byKey(Object? key) {
    if (!keyed) return null;
    for (final e in _entries.cast<List>()) {
      if (e[0] == key) return e[1];
    }
    return null;
  }

  /// The key of the [i]th Map entry.
  Object? keyAt(int i) => (_entries[i] as List)[0];

  /// `AddElement` (+0x4c): an array or List appends; a Set inserts in order
  /// and drops a duplicate; a Map sets the key's value (in key order).
  void insert(Object? element, {Object? key}) {
    _insert(element, key: key);
    mutated(added: element);
  }

  /// The value changed in place: the property keys holding it go to the
  /// replica's next delta ([PropSet.noteValueMutated]).
  void mutated({Object? added}) =>
      PropSet.noteValueMutated(value, added: added);

  void _insert(Object? element, {Object? key}) {
    final e = _entries;
    if (keyed) {
      for (final p in e.cast<List>()) {
        if (_same(p[0], key)) {
          p[1] = element;
          return;
        }
      }
      e.insert(_position(e.map((p) => (p as List)[0]), key), [key, element]);
    } else if (isSet) {
      if (e.any((x) => _same(x, element))) return;
      e.insert(_position(e, element), element);
    } else {
      e.add(element);
    }
  }

  static bool _same(Object? a, Object? b) =>
      a == b || (containerCompare(a, b) ?? 1) == 0;

  /// Where [x] goes in the ordered [items] (the end when unordered).
  static int _position(Iterable<Object?> items, Object? x) {
    var i = 0;
    for (final y in items) {
      final c = containerCompare(x, y);
      if (c != null && c < 0) return i;
      i++;
    }
    return i;
  }

  /// Sets the [i]th element or [key]'s value; false when out of range or
  /// missing.
  bool set(Object? element, {int? index, Object? key}) {
    final done = _set(element, index: index, key: key);
    if (done) mutated(added: element);
    return done;
  }

  bool _set(Object? element, {int? index, Object? key}) {
    final e = _entries;
    if (keyed && key != null) {
      for (final p in e.cast<List>()) {
        if (p[0] == key) {
          p[1] = element;
          return true;
        }
      }
      return false;
    }
    final i = index ?? -1;
    if (i < 0 || i >= e.length) return false;
    if (keyed) {
      (e[i] as List)[1] = element;
    } else {
      e[i] = element;
    }
    return true;
  }
}
