// Container values (DCArray, List, Set, Map) as Lua sees them: a new
// ScriptObject table over the value in place (REPORT-engine Q4 rule 12,
// REPORT-api-engine §E).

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

/// A container value: a JSON list, or `{$map: [[k, v], …]}` for a Map.
class ContainerRef {
  ContainerRef(this.type, this.value);
  final String type;
  final Object value;

  bool get keyed => type.startsWith('Map<');
  List<String> get _args => templateArgs(type);
  String get keyType => keyed ? _args.first : 'int32';
  String get elementType => keyed ? _args[1] : _args.first;

  List get _entries =>
      keyed ? ((value as Map)[r'$map'] as List) : value as List;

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

  void insert(Object? element, {Object? key}) {
    if (keyed) {
      _entries.add([key, element]);
    } else {
      _entries.add(element);
    }
  }

  /// Sets the [i]th element or [key]'s value; false when out of range or
  /// missing.
  bool set(Object? element, {int? index, Object? key}) {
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
