/// Flattens a GLSL program for the shader index, which reads a program's
/// interface from its declarations as they stand in its file
/// (`shaderRecordFromSource`): the includes in place and the lines that its
/// conditionals leave out removed.
library;

/// Returns [text] with each `#include "<path>"` replaced by [read] of the
/// path, recursively, and each `#if`, `#ifdef`, `#ifndef`, `#elif`, `#else`
/// and `#endif` resolved over the object-like macros that the text defines
/// before it. A name that the text does not define is 0 in an expression and
/// undefined to `#ifdef`. Throws [FormatException] for a condition that it
/// cannot read.
String flattenGlsl(String text, String Function(String path) read) {
  final out = StringBuffer();
  final defined = <String, String>{};
  // Per open conditional: whether its lines are kept, whether a branch of
  // it was taken, and whether its enclosing block is kept.
  final stack = <(bool, bool, bool)>[];
  bool kept() => stack.isEmpty || stack.last.$1;

  void walk(String source) {
    for (final line in source.split('\n')) {
      final t = line.trim();
      final directive = RegExp(r'^#\s*(\w+)\s*(.*)$').firstMatch(t);
      final word = directive?[1];
      final rest = directive?[2]?.trim() ?? '';
      switch (word) {
        case 'ifdef' || 'ifndef':
          final on = defined.containsKey(rest.split(RegExp(r'\s')).first);
          final value = word == 'ifdef' ? on : !on;
          stack.add((kept() && value, value, kept()));
        case 'if':
          final value = kept() && _eval(rest, defined) != 0;
          stack.add((value, value, kept()));
        case 'elif':
          final (_, taken, outer) = stack.removeLast();
          final value = !taken && outer && _eval(rest, defined) != 0;
          stack.add((value, taken || value, outer));
        case 'else':
          final (_, taken, outer) = stack.removeLast();
          stack.add((outer && !taken, true, outer));
        case 'endif':
          stack.removeLast();
        case 'include' when kept():
          final path = RegExp(r'"([^"]+)"').firstMatch(rest)![1]!;
          walk(read(path));
        case 'define' when kept():
          final m = RegExp(r'^(\w+)(\s+(.*))?$').firstMatch(rest);
          if (m != null) defined[m[1]!] = m[3]?.trim() ?? '';
          out.writeln(line);
        case 'undef' when kept():
          defined.remove(rest);
          out.writeln(line);
        default:
          if (kept()) out.writeln(line);
      }
    }
  }

  walk(text);
  if (stack.isNotEmpty) throw const FormatException('an #if without #endif');
  return out.toString();
}

/// The value of the preprocessor expression [e] over [defined].
int _eval(String e, Map<String, String> defined) {
  final tokens = [
    for (final m in RegExp(
      r'\d+|\w+|&&|\|\||==|!=|<=|>=|[!<>+\-*()]',
    ).allMatches(e))
      m[0]!,
  ];
  var at = 0;
  String? peek() => at < tokens.length ? tokens[at] : null;

  late int Function() or;
  int primary() {
    final t = tokens[at++];
    if (t == '(') {
      final v = or();
      at++;
      return v;
    }
    if (t == '!') return primary() == 0 ? 1 : 0;
    if (t == '-') return -primary();
    if (int.tryParse(t) case final n?) return n;
    if (t == 'defined') {
      final paren = peek() == '(';
      if (paren) at++;
      final name = tokens[at++];
      if (paren) at++;
      return defined.containsKey(name) ? 1 : 0;
    }
    final v = defined[t];
    if (v == null || v.isEmpty) return 0;
    return int.tryParse(v) ??
        (throw FormatException('a macro that is not a number in "$e"', t));
  }

  int binary(int Function() next, Map<String, int Function(int, int)> ops) {
    var v = next();
    while (ops.containsKey(peek())) {
      final op = ops[tokens[at++]]!;
      v = op(v, next());
    }
    return v;
  }

  int product() => binary(primary, {'*': (a, b) => a * b});
  int sum() => binary(product, {'+': (a, b) => a + b, '-': (a, b) => a - b});
  int compare() => binary(sum, {
    '<': (a, b) => a < b ? 1 : 0,
    '>': (a, b) => a > b ? 1 : 0,
    '<=': (a, b) => a <= b ? 1 : 0,
    '>=': (a, b) => a >= b ? 1 : 0,
  });
  int equal() => binary(compare, {
    '==': (a, b) => a == b ? 1 : 0,
    '!=': (a, b) => a != b ? 1 : 0,
  });
  int and() => binary(equal, {'&&': (a, b) => a != 0 && b != 0 ? 1 : 0});
  or = () => binary(and, {'||': (a, b) => a != 0 || b != 0 ? 1 : 0});
  final v = or();
  if (at != tokens.length) throw FormatException('a condition "$e"');
  return v;
}
