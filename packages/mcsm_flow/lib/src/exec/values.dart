// Typed property values (the typed mirror's JSON) as Rules compare and
// combine them: MetaOperation Equivalence (op 9), Comparison (op 41) and
// Arithmetic (op 42) (see formats/telltale/dialog-runtime.md, "Rules").
import 'dart:typed_data';

const _ints = {
  'int8': (8, true),
  'uint8': (8, false),
  'int16': (16, true),
  'uint16': (16, false),
  'int32': (32, true),
  'uint32': (32, false),
};

/// The types op 41/42 are registered for.
bool isNumericType(String type) =>
    _ints.containsKey(type) || type == 'float' || type == 'double';

final _f32Scratch = Float32List(1);

@pragma('vm:prefer-inline')
double f32(double v) {
  _f32Scratch[0] = v;
  return _f32Scratch[0];
}

int _wrap(String type, int v) {
  final (bits, signed) = _ints[type]!;
  return signed ? v.toSigned(bits) : v.toUnsigned(bits);
}

/// Equivalence (op 9): memberwise equality, here typed-mirror JSON equality
/// with the decorative names (`name` beside `$sym`, `file` beside `$handle`)
/// ignored; floats compare as float32.
bool typedEquals(String type, Object? a, Object? b) {
  if (type == 'float' && a is num && b is num) {
    return f32(a.toDouble()) == f32(b.toDouble());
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
  return a == b;
}

/// Comparison (op 41) of [a] with [b]: −1, 0 or 1; null for a non-numeric
/// type (the default op logs and fails) or an unordered pair (NaN).
int? typedCompare(String type, Object? a, Object? b) {
  if (!isNumericType(type) || a is! num || b is! num) return null;
  final (x, y) = type == 'float'
      ? (f32(a.toDouble()), f32(b.toDouble()))
      : (a.toDouble(), b.toDouble());
  if (x.isNaN || y.isNaN) return null;
  return x < y ? -1 : (x > y ? 1 : 0);
}

/// Arithmetic (op 42) add or subtract in [type]: ints wrap to their width,
/// floats round to float32; null if [type] has no arithmetic.
Object? typedArith(
  String type,
  Object? a,
  Object? b, {
  required bool subtract,
}) {
  if (a is! num || b is! num) return null;
  if (_ints.containsKey(type)) {
    return _wrap(
      type,
      subtract ? a.toInt() - b.toInt() : a.toInt() + b.toInt(),
    );
  }
  final r = subtract
      ? a.toDouble() - b.toDouble()
      : a.toDouble() + b.toDouble();
  if (type == 'float') return f32(r);
  if (type == 'double') return r;
  return null;
}

/// [v] (of [from]) read as [to] the way a memberwise op on the agent's type
/// reads the item's bytes: 4-byte int32/uint32/float pairs reinterpret their
/// bits; anything else can't be read (null).
Object? reinterpret(String from, String to, Object? v) {
  if (from == to) return v;
  const four = {'int32', 'uint32', 'float'};
  if (!four.contains(from) || !four.contains(to) || v is! num) return null;
  final bd = ByteData(4);
  switch (from) {
    case 'float':
      bd.setFloat32(0, v.toDouble(), Endian.little);
    case 'int32':
      bd.setInt32(0, v.toInt(), Endian.little);
    default:
      bd.setUint32(0, v.toInt(), Endian.little);
  }
  return switch (to) {
    'float' => bd.getFloat32(0, Endian.little),
    'int32' => bd.getInt32(0, Endian.little),
    _ => bd.getUint32(0, Endian.little),
  };
}
