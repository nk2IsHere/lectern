/// Expands the name pattern [pattern] of a declaration into its names, in
/// the order of a shell's brace expansion, the leftmost group outermost.
///
/// `{a,b}` gives each alternative, `{1..12}` each number, `{01..99}` each
/// number padded to the width of its first bound and `{A..F}` each letter.
/// Groups nest, as in `{,_jesse{1..12}}`. A group of one word without a
/// comma or a range, such as `{number}`, is the value of that word in
/// [values]. A pattern with a value that [values] lacks gives no names.
/// Throws a [FormatException] for an unclosed brace or a bad range.
List<String> expandNamePattern(
  String pattern, {
  Map<String, String> values = const {},
}) {
  final parts = _Parser(pattern).sequence(top: true);
  var out = [''];
  for (final p in parts) {
    final options = p.expand(values);
    if (options == null) return const [];
    out = [
      for (final a in out)
        for (final b in options) '$a$b',
    ];
  }
  return out;
}

/// Every name of [patterns] in order ([expandNamePattern]).
List<String> expandNamePatterns(
  Iterable<String> patterns, {
  Map<String, String> values = const {},
}) => [for (final p in patterns) ...expandNamePattern(p, values: values)];

sealed class _Part {
  /// The texts the part stands for, or null for a value [values] lacks.
  List<String>? expand(Map<String, String> values);
}

final class _Text extends _Part {
  _Text(this.text);
  final String text;
  @override
  List<String> expand(Map<String, String> values) => [text];
}

final class _Value extends _Part {
  _Value(this.word);
  final String word;
  @override
  List<String>? expand(Map<String, String> values) =>
      values[word] == null ? null : [values[word]!];
}

/// The alternatives of a group, each a sequence of parts.
final class _Group extends _Part {
  _Group(this.alternatives);
  final List<List<_Part>> alternatives;
  @override
  List<String>? expand(Map<String, String> values) {
    final out = <String>[];
    for (final seq in alternatives) {
      var texts = [''];
      for (final p in seq) {
        final options = p.expand(values);
        if (options == null) return null;
        texts = [
          for (final a in texts)
            for (final b in options) '$a$b',
        ];
      }
      out.addAll(texts);
    }
    return out;
  }
}

final class _Parser {
  _Parser(this.s);
  final String s;
  var i = 0;

  FormatException _bad(String what) =>
      FormatException('$what in the name pattern', s, i);

  /// Parts up to the end, or up to a `,` or `}` of the enclosing group.
  List<_Part> sequence({bool top = false}) {
    final parts = <_Part>[];
    final text = StringBuffer();
    void flush() {
      if (text.isEmpty) return;
      parts.add(_Text('$text'));
      text.clear();
    }

    while (i < s.length) {
      final c = s[i];
      if (c == '{') {
        flush();
        i++;
        parts.add(group());
      } else if (!top && (c == ',' || c == '}')) {
        break;
      } else {
        text.write(c);
        i++;
      }
    }
    flush();
    return parts;
  }

  /// The group after a `{`, up to and past its `}`.
  _Part group() {
    final start = i;
    final alternatives = <List<_Part>>[sequence()];
    while (i < s.length && s[i] == ',') {
      i++;
      alternatives.add(sequence());
    }
    if (i >= s.length || s[i] != '}') throw _bad('An unclosed brace');
    final inner = s.substring(start, i);
    i++;
    if (alternatives.length > 1) return _Group(alternatives);
    final range = RegExp(r'^(\w+)\.\.(\w+)$').firstMatch(inner);
    if (range != null) {
      return _Group([
        for (final t in _range(range)) [_Text(t)],
      ]);
    }
    if (RegExp(r'^\w+$').hasMatch(inner)) return _Value(inner);
    return _Group(alternatives);
  }

  List<String> _range(RegExpMatch m) {
    final (a, b) = (m[1]!, m[2]!);
    final (x, y) = (int.tryParse(a), int.tryParse(b));
    if (x != null && y != null) {
      final width = a.length;
      return [
        for (var n = x; x <= y ? n <= y : n >= y; n += x <= y ? 1 : -1)
          '$n'.padLeft(width, '0'),
      ];
    }
    if (a.length == 1 && b.length == 1) {
      final (p, q) = (a.codeUnitAt(0), b.codeUnitAt(0));
      return [
        for (var c = p; p <= q ? c <= q : c >= q; c += p <= q ? 1 : -1)
          String.fromCharCode(c),
      ];
    }
    throw _bad('A range of neither numbers nor letters');
  }
}
