import 'dart:convert';
import 'dart:typed_data';

/// A byte-level walk over a JSON document (perf): the extents of its
/// values without building them, so a large document's parts can be decoded
/// when first needed. The input is assumed to be valid JSON (a malformed one
/// gives a [FormatException], from here or from the decode of a part).
final class JsonScan {
  JsonScan(this.bytes);

  final Uint8List bytes;

  static const _quote = 0x22, _backslash = 0x5c;
  static const _lbrace = 0x7b, _rbrace = 0x7d;
  static const _lbracket = 0x5b, _rbracket = 0x5d;
  static const _comma = 0x2c, _colon = 0x3a;

  /// The index of the first non-whitespace byte at or after [i].
  int skipWs(int i) {
    final b = bytes;
    while (i < b.length) {
      final c = b[i];
      if (c != 0x20 && c != 0x0a && c != 0x0d && c != 0x09) return i;
      i++;
    }
    return i;
  }

  /// The end (exclusive) of the string starting at [i] (its opening quote).
  int skipString(int i) {
    final b = bytes;
    if (b[i] != _quote) throw FormatException('expected a string', null, i);
    i++;
    while (i < b.length) {
      final c = b[i];
      if (c == _backslash) {
        i += 2;
        continue;
      }
      if (c == _quote) return i + 1;
      i++;
    }
    throw const FormatException('unterminated string');
  }

  /// The end (exclusive) of the value starting at [i].
  int skipValue(int i) {
    final b = bytes;
    final c = b[i];
    if (c == _quote) return skipString(i);
    if (c == _lbrace || c == _lbracket) {
      var depth = 0;
      while (i < b.length) {
        final d = b[i];
        if (d == _quote) {
          i = skipString(i);
          continue;
        }
        if (d == _lbrace || d == _lbracket) {
          depth++;
        } else if (d == _rbrace || d == _rbracket) {
          depth--;
          if (depth == 0) return i + 1;
        }
        i++;
      }
      throw const FormatException('unterminated container');
    }
    // A number, true, false or null: up to the next delimiter.
    while (i < b.length) {
      final d = b[i];
      if (d == _comma ||
          d == _rbrace ||
          d == _rbracket ||
          d == 0x20 ||
          d == 0x0a ||
          d == 0x0d ||
          d == 0x09) {
        return i;
      }
      i++;
    }
    return i;
  }

  /// Calls [member] with each member of the object starting at [i]: its key
  /// (decoded) and its value's extent. Returns the object's end.
  int members(int i, void Function(String key, int start, int end) member) {
    final b = bytes;
    i = skipWs(i);
    if (b[i] != _lbrace) throw FormatException('expected an object', null, i);
    i = skipWs(i + 1);
    if (b[i] == _rbrace) return i + 1;
    while (true) {
      final ke = skipString(i);
      final key = string(i, ke);
      i = skipWs(ke);
      if (b[i] != _colon) throw FormatException('expected ":"', null, i);
      final vs = skipWs(i + 1);
      final ve = skipValue(vs);
      member(key, vs, ve);
      i = skipWs(ve);
      if (b[i] == _comma) {
        i = skipWs(i + 1);
        continue;
      }
      if (b[i] == _rbrace) return i + 1;
      throw FormatException('expected "," or "}"', null, i);
    }
  }

  /// [members] without decoding the keys: each key's extent (with its
  /// quotes; [keyIs] tells which) and its value's.
  int membersRaw(
    int i,
    void Function(int keyStart, int keyEnd, int start, int end) member,
  ) {
    final b = bytes;
    i = skipWs(i);
    if (b[i] != _lbrace) throw FormatException('expected an object', null, i);
    i = skipWs(i + 1);
    if (b[i] == _rbrace) return i + 1;
    while (true) {
      final ke = skipString(i);
      final ks = i;
      i = skipWs(ke);
      if (b[i] != _colon) throw FormatException('expected ":"', null, i);
      final vs = skipWs(i + 1);
      final ve = skipValue(vs);
      member(ks, ke, vs, ve);
      i = skipWs(ve);
      if (b[i] == _comma) {
        i = skipWs(i + 1);
        continue;
      }
      if (b[i] == _rbrace) return i + 1;
      throw FormatException('expected "," or "}"', null, i);
    }
  }

  /// Whether the key at [start, end) (with its quotes) is [name] (ASCII,
  /// nothing to escape).
  bool keyIs(int start, int end, String name) {
    if (end - start - 2 != name.length) return false;
    final b = bytes;
    for (var k = 0; k < name.length; k++) {
      if (b[start + 1 + k] != name.codeUnitAt(k)) return false;
    }
    return true;
  }

  /// Whether the value at [start] is `null`.
  bool isNull(int start) => bytes[start] == 0x6e;

  /// The number at [start, end) as `jsonDecode` gives it converted to a
  /// double. An integer literal goes through its integer; a decimal of at
  /// most fifteen digits and a power of ten up to 22 is one exact product or
  /// quotient (both operands exact, so the result is the correctly rounded
  /// value, as the parser's); anything else through `double.parse`.
  double number(int start, int end) {
    final b = bytes;
    var i = start;
    final negative = b[i] == 0x2d;
    if (negative) i++;
    var mantissa = 0, digits = 0, scale = 0;
    var decimal = false, simple = true;
    for (; i < end; i++) {
      final c = b[i];
      if (c >= 0x30 && c <= 0x39) {
        if (digits != 0 || c != 0x30) digits++;
        if (digits > 18) {
          simple = false;
          break;
        }
        mantissa = mantissa * 10 + (c - 0x30);
        if (decimal) scale++;
      } else if (c == 0x2e && !decimal) {
        decimal = true;
      } else {
        // An exponent (or not a number).
        simple = false;
        break;
      }
    }
    if (simple && !decimal) {
      return (negative ? -mantissa : mantissa).toDouble();
    }
    if (simple && digits <= 15 && scale <= 22) {
      final v = mantissa.toDouble() / _pow10[scale];
      return negative ? -v : v;
    }
    return double.parse(String.fromCharCodes(b, start, end));
  }

  static const _pow10 = <double>[
    1e0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, //
    1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22,
  ];

  /// The numbers of the array at [i] into [out] from [at], [count] of them
  /// (fewer or more is a [FormatException]).
  void numbers(int i, Float64List out, int at, int count) {
    final b = bytes;
    i = skipWs(i);
    if (b[i] != _lbracket) throw FormatException('expected an array', null, i);
    i = skipWs(i + 1);
    var n = 0;
    while (b[i] != _rbracket) {
      final e = skipValue(i);
      if (n < count) out[at + n] = number(i, e);
      n++;
      i = skipWs(e);
      if (b[i] == _comma) i = skipWs(i + 1);
    }
    if (n < count) throw FormatException('expected $count numbers', null, i);
  }

  /// Calls [element] with each element's extent of the array starting at
  /// [i]. Returns the array's end.
  int elements(int i, void Function(int start, int end) element) {
    final b = bytes;
    i = skipWs(i);
    if (b[i] != _lbracket) throw FormatException('expected an array', null, i);
    i = skipWs(i + 1);
    if (b[i] == _rbracket) return i + 1;
    while (true) {
      final e = skipValue(i);
      element(i, e);
      i = skipWs(e);
      if (b[i] == _comma) {
        i = skipWs(i + 1);
        continue;
      }
      if (b[i] == _rbracket) return i + 1;
      throw FormatException('expected "," or "]"', null, i);
    }
  }

  /// The string value at [start, end) (with its quotes), unescaped.
  String string(int start, int end) {
    final b = bytes;
    var plain = true;
    for (var k = start + 1; k < end - 1; k++) {
      final c = b[k];
      if (c == _backslash || c >= 0x80) {
        plain = false;
        break;
      }
    }
    if (plain) return String.fromCharCodes(b, start + 1, end - 1);
    return decode(start, end) as String;
  }

  /// The value at [start, end), decoded as `jsonDecode` of the file's text
  /// would (the same UTF-8 decode, then the same string parser).
  Object? decode(int start, int end) =>
      jsonFromBytes(Uint8List.sublistView(bytes, start, end));
}

/// [bytes] (UTF-8) decoded as `jsonDecode` of their text, by the fused
/// decoder: the same values without the text between (perf: a string the
/// size of the file per load).
Object? jsonFromBytes(Uint8List bytes) => _utf8Json.convert(bytes);

final _utf8Json = const Utf8Decoder().fuse(const JsonDecoder());

// alloc-cold: a decode.
/// [v], a decoded JSON value, with the keys of its maps and its strings of
/// up to 64 characters taken from [strings], which keeps the first of each
/// while it holds fewer than [limit]. Maps are made anew in their order,
/// lists are changed in place. The values stay the same.
Object? internJson(
  Object? v,
  Map<String, String> strings, {
  int limit = 1 << 15,
}) {
  String one(String s) {
    final had = strings[s];
    if (had != null) return had;
    if (strings.length < limit) strings[s] = s;
    return s;
  }

  Object? walk(Object? v) {
    if (v is Map<String, dynamic>) {
      final out = <String, dynamic>{};
      v.forEach((k, x) => out[one(k)] = walk(x));
      return out;
    }
    if (v is List<dynamic>) {
      for (var i = 0; i < v.length; i++) {
        v[i] = walk(v[i]);
      }
      return v;
    }
    if (v is String && v.length <= 64) return one(v);
    return v;
  }

  return walk(v);
}
