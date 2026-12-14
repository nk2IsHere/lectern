// Lua byte strings against the property store's text: Lua strings hold
// bytes (each a Latin-1 code unit here), a String key holds text as a file
// loads it. The exe keeps a String's bytes, so what Lua writes reads back
// as the same bytes, UTF-8 or not (formats/telltale/engine-api/frame.md,
// "Typed values").
import 'dart:convert';

/// The first and last code units that stand for a byte that is not UTF-8
/// in text made by [luaText] (lone low surrogates U+DC80–U+DCFF, as
/// Python's surrogateescape), so [luaString] gives that byte back.
const _escapeFirst = 0xDC80, _escapeLast = 0xDCFF;

/// A Dart (UTF-16) string as a Lua byte string (its UTF-8 bytes).
String luaString(String s) {
  // ASCII is its own UTF-8, read as Latin-1 (perf: the scene and agent
  // names pass here every frame; two new objects per call).
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 0x80) {
      // The same text object gives its bytes again: a property's text is
      // read each frame.
      final had = _bytesOf[s];
      if (had != null) return had;
      if (_bytesOf.length >= 1024) _bytesOf.clear();
      return _bytesOf[s] = _bytesOfText(s);
    }
  }
  return s;
}

/// [luaString]'s answers for non-ASCII texts by the text object.
final _bytesOf = Map<String, String>.identity();

// alloc-cold: a non-ASCII text's first conversion (dialog lines, names).
String _bytesOfText(String s) =>
    _hasEscapes(s) ? _escapedBytes(s) : latin1.decode(utf8.encode(s));

/// A Lua byte string as the text a String key holds ([luaString]'s
/// inverse): its bytes read as UTF-8, a byte that is not part of a UTF-8
/// sequence kept as an escape.
String luaText(String s) {
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 0x80) {
      try {
        // alloc: the text of a non-ASCII Lua string a key takes
        return utf8.decode(latin1.encode(s));
      } on FormatException {
        return _escapedText(s);
      }
    }
  }
  return s;
}

bool _hasEscapes(String s) {
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= _escapeFirst && c <= _escapeLast) return true;
  }
  return false;
}

// alloc-cold: only a string Lua wrote with bytes that are not UTF-8
String _escapedBytes(String s) {
  final out = StringBuffer();
  var run = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c >= _escapeFirst && c <= _escapeLast) {
      if (run < i) out.write(latin1.decode(utf8.encode(s.substring(run, i))));
      out.writeCharCode(c - 0xDC00);
      run = i + 1;
    }
  }
  if (run < s.length) out.write(latin1.decode(utf8.encode(s.substring(run))));
  return out.toString();
}

/// Lua bytes [s] decoded sequence by sequence: a well-formed UTF-8
/// sequence becomes its character, any other byte its escape.
// alloc-cold: only a string Lua wrote with bytes that are not UTF-8
String _escapedText(String s) {
  final out = StringBuffer();
  var i = 0;
  while (i < s.length) {
    final b = s.codeUnitAt(i);
    final n = b < 0x80
        ? 1
        : b >= 0xC2 && b <= 0xDF
        ? 2
        : b >= 0xE0 && b <= 0xEF
        ? 3
        : b >= 0xF0 && b <= 0xF4
        ? 4
        : 0;
    if (n == 1) {
      out.writeCharCode(b);
      i++;
      continue;
    }
    if (n > 0 && i + n <= s.length) {
      try {
        out.write(utf8.decode(latin1.encode(s.substring(i, i + n))));
        i += n;
        continue;
      } on FormatException {
        // Not a sequence: the lead byte is escaped below.
      }
    }
    out.writeCharCode(_escapeFirst - 0x80 + b);
    i++;
  }
  return out.toString();
}
