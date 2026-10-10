/// Strips spaces (descriptor spellings are space-free; CRCs are over that form).
String normType(String t) => t.replaceAll(' ', '');

/// `Base<A,B<C>>` → ('Base', ['A', 'B<C>']); null when not a template.
(String, List<String>)? parseTemplate(String type) {
  final t = normType(type);
  final lt = t.indexOf('<');
  if (lt <= 0 || !t.endsWith('>')) return null;
  final base = t.substring(0, lt);
  final inner = t.substring(lt + 1, t.length - 1);
  final out = <String>[];
  var depth = 0, start = 0;
  for (var i = 0; i < inner.length; i++) {
    final c = inner[i];
    if (c == '<') depth++;
    if (c == '>') depth--;
    if (c == ',' && depth == 0) {
      out.add(inner.substring(start, i));
      start = i + 1;
    }
  }
  out.add(inner.substring(start));
  return (base, out);
}

/// Integer intrinsics: byte size and signedness.
const intrinsicInts = <String, (int, bool)>{
  'int8': (1, true),
  'char': (1, true),
  'uint8': (1, false),
  'unsignedchar': (1, false),
  'int16': (2, true),
  'short': (2, true),
  'uint16': (2, false),
  'unsignedshort': (2, false),
  'ushort': (2, false),
  'int': (4, true),
  'int32': (4, true),
  'long': (4, true),
  'uint32': (4, false),
  'unsignedint': (4, false),
  'unsignedlong': (4, false),
  'int64': (8, true),
  '__int64': (8, true),
  'uint64': (8, false),
  'unsigned__int64': (8, false),
};

/// Fixed float tuples read as `List<double>`.
const mathFloats = <String, int>{
  'Vector2': 2,
  'Vector3': 3,
  'Vector4': 4,
  'Quaternion': 4,
  'Color': 4,
};

const listContainers = {
  'DCArray',
  'List',
  'Deque',
  'Set',
  'StdList',
  'StdVector',
  'Queue',
};
const mapContainers = {'Map', 'StdMap'};
