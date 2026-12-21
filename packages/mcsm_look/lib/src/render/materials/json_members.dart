import 'dart:convert';
import 'dart:typed_data';

final _utf8Json = utf8.decoder.fuse(json.decoder);

const _quote = 0x22, _backslash = 0x5c, _comma = 0x2c, _colon = 0x3a;
const _open = 0x7b, _close = 0x7d, _openList = 0x5b, _closeList = 0x5d;

// alloc-cold: a mesh file's first load.
/// Decodes the members [keys] of the JSON object in [bytes] from [start] to
/// [end]. The values of the other members are scanned past and not decoded.
/// Throws a FormatException for text that is not a JSON object.
Map<String, Object?> decodeJsonMembers(
  Uint8List bytes,
  int start,
  int end,
  Set<String> keys,
) {
  final s = _Scan(bytes, end);
  final out = <String, Object?>{};
  var i = s.space(start);
  s.expect(i, _open);
  i = s.space(i + 1);
  if (s.at(i) == _close) return out;
  while (true) {
    s.expect(i, _quote);
    final keyFrom = i;
    i = s.string(i);
    final key = _utf8Json.convert(Uint8List.sublistView(bytes, keyFrom, i));
    i = s.space(i);
    s.expect(i, _colon);
    final from = s.space(i + 1);
    i = s.value(from);
    if (keys.contains(key)) {
      out[key as String] = _utf8Json.convert(
        Uint8List.sublistView(bytes, from, i),
      );
    }
    i = s.space(i);
    if (s.at(i) == _close) return out;
    s.expect(i, _comma);
    i = s.space(i + 1);
  }
}

/// Scans the JSON text in a byte list up to [end] without decoding it.
class _Scan {
  _Scan(this.b, this.end);
  final Uint8List b;
  final int end;

  int at(int i) =>
      i < end ? b[i] : throw FormatException('JSON ends early', b, i);

  void expect(int i, int c) {
    if (at(i) != c) {
      throw FormatException('expected ${String.fromCharCode(c)}', b, i);
    }
  }

  /// The first index from [i] that is not JSON white space.
  int space(int i) {
    while (i < end) {
      final c = b[i];
      if (c != 0x20 && c != 0x0a && c != 0x0d && c != 0x09) return i;
      i++;
    }
    return i;
  }

  /// The index after the string that starts with the quote at [i].
  int string(int i) {
    for (i++; i < end; i++) {
      final c = b[i];
      if (c == _quote) return i + 1;
      if (c == _backslash) i++;
    }
    throw FormatException('unterminated string', b, i);
  }

  /// The index after the value that starts at [i].
  int value(int i) {
    final c = at(i);
    if (c == _quote) return string(i);
    if (c != _open && c != _openList) {
      // A number, true, false or null.
      while (i < end) {
        final d = b[i];
        if (d == _comma || d == _close || d == _closeList || d <= 0x20) break;
        i++;
      }
      return i;
    }
    var depth = 0;
    for (; i < end; i++) {
      final d = b[i];
      if (d == _quote) {
        i = string(i) - 1;
      } else if (d == _open || d == _openList) {
        depth++;
      } else if ((d == _close || d == _closeList) && --depth == 0) {
        return i + 1;
      }
    }
    throw FormatException('unterminated value', b, i);
  }
}
