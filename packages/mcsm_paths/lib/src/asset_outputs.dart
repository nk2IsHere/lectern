import 'dart:convert';
import 'dart:typed_data';

/// The `outputs` of every entry of an asset list ([bytes], the JSON of an
/// episode's `assets.json`), each as `'$o'` of its decode, in their order.
/// Only the outputs are made: the walk skips the rest of the list in place.
/// A list that the walk does not expect is decoded whole.
// alloc-cold: once per slice and isolate.
List<String> assetOutputs(Uint8List bytes) =>
    _AssetWalk(bytes).outputs() ?? _decoded(bytes);

List<String> _decoded(Uint8List bytes) => [
  for (final a in (jsonDecode(utf8.decode(bytes)) as List).cast<Map>())
    for (final o in (a['outputs'] as List? ?? const [])) '$o',
];

final class _AssetWalk {
  _AssetWalk(this.b);
  final Uint8List b;

  static const _quote = 0x22, _backslash = 0x5c;
  static const _lbrace = 0x7b, _rbrace = 0x7d;
  static const _lbracket = 0x5b, _rbracket = 0x5d;
  static const _comma = 0x2c, _colon = 0x3a;
  static final _outputs = utf8.encode('outputs');

  /// The outputs, or null when the list holds something the walk does not
  /// expect: an entry that is not an object, a key with an escape, an
  /// `outputs` that is not a list or null, or an output that is not a
  /// string.
  List<String>? outputs() {
    final out = <String>[];
    var i = _ws(0);
    if (i >= b.length || b[i] != _lbracket) return null;
    i = _ws(i + 1);
    if (i < b.length && b[i] == _rbracket) {
      return _ws(i + 1) == b.length ? out : null;
    }
    while (true) {
      if (i >= b.length || b[i] != _lbrace) return null;
      final (end, at) = _entry(i) ?? (-1, -1);
      if (end < 0) return null;
      if (at >= 0 && !_strings(at, out)) return null;
      i = _ws(end);
      if (i >= b.length) return null;
      if (b[i] == _comma) {
        i = _ws(i + 1);
        continue;
      }
      if (b[i] != _rbracket) return null;
      return _ws(i + 1) == b.length ? out : null;
    }
  }

  /// The end of the object at [i] and the place of its last `outputs`
  /// list (−1 for none or null), or null.
  (int, int)? _entry(int i) {
    var at = -1;
    i = _ws(i + 1);
    if (i < b.length && b[i] == _rbrace) return (i + 1, at);
    while (true) {
      if (i >= b.length || b[i] != _quote) return null;
      final ks = i;
      final ke = _string(i);
      if (ke < 0) return null;
      for (var k = ks + 1; k < ke - 1; k++) {
        if (b[k] == _backslash) return null;
      }
      i = _ws(ke);
      if (i >= b.length || b[i] != _colon) return null;
      final vs = _ws(i + 1);
      final ve = _value(vs);
      if (ve < 0) return null;
      if (_is(ks + 1, ke - 1, _outputs)) {
        if (b[vs] == _lbracket) {
          at = vs;
        } else if (_isNull(vs, ve)) {
          at = -1;
        } else {
          return null;
        }
      }
      i = _ws(ve);
      if (i >= b.length) return null;
      if (b[i] == _comma) {
        i = _ws(i + 1);
        continue;
      }
      return b[i] == _rbrace ? (i + 1, at) : null;
    }
  }

  /// Adds the strings of the list at [i] to [out]; false when one is not
  /// a string.
  bool _strings(int i, List<String> out) {
    i = _ws(i + 1);
    if (i < b.length && b[i] == _rbracket) return true;
    while (true) {
      if (i >= b.length || b[i] != _quote) return false;
      final e = _string(i);
      if (e < 0) return false;
      var plain = true;
      for (var k = i + 1; k < e - 1; k++) {
        if (b[k] == _backslash || b[k] >= 0x80) {
          plain = false;
          break;
        }
      }
      out.add(
        plain
            ? String.fromCharCodes(b, i + 1, e - 1)
            : jsonDecode(utf8.decode(Uint8List.sublistView(b, i, e))) as String,
      );
      i = _ws(e);
      if (i >= b.length) return false;
      if (b[i] == _comma) {
        i = _ws(i + 1);
        continue;
      }
      return b[i] == _rbracket;
    }
  }

  bool _is(int s, int e, List<int> word) {
    if (e - s != word.length) return false;
    for (var k = 0; k < word.length; k++) {
      if (b[s + k] != word[k]) return false;
    }
    return true;
  }

  bool _isNull(int s, int e) =>
      e - s == 4 &&
      b[s] == 0x6e &&
      b[s + 1] == 0x75 &&
      b[s + 2] == 0x6c &&
      b[s + 3] == 0x6c;

  int _ws(int i) {
    while (i < b.length) {
      final c = b[i];
      if (c != 0x20 && c != 0x0a && c != 0x0d && c != 0x09) return i;
      i++;
    }
    return i;
  }

  /// The end of the string at [i], or −1.
  int _string(int i) {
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
    return -1;
  }

  /// The end of the value at [i], or −1.
  int _value(int i) {
    if (i >= b.length) return -1;
    final c = b[i];
    if (c == _quote) return _string(i);
    if (c == _lbrace || c == _lbracket) {
      var depth = 0;
      while (i < b.length) {
        final d = b[i];
        if (d == _quote) {
          i = _string(i);
          if (i < 0) return -1;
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
      return -1;
    }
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
}
