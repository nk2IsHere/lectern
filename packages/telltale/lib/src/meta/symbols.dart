import 'dart:typed_data';

import '../hash/crc64.dart';
import 'symbol_names.dart';

const _prim = {
  'C': 'signed char',
  'D': 'char',
  'E': 'unsigned char',
  'F': 'short',
  'G': 'unsigned short',
  'H': 'int',
  'I': 'unsigned int',
  'J': 'long',
  'K': 'unsigned long',
  'M': 'float',
  'N': 'double',
  'O': 'long double',
  'X': 'void',
};
const _prim2 = {
  'N': 'bool',
  'J': '__int64',
  'K': 'unsigned __int64',
  'W': 'wchar_t',
};

class _Unsupported implements Exception {}

final _digit = RegExp(r'\d');

/// Demangles an MSVC RTTI type descriptor name (`.?AV…@@`, `.?AU…@@`,
/// `.?AW4…@@`) to the `typeid().name()` form. Supports classes/structs/enums,
/// nested names, templates with type and integer arguments, primitives,
/// pointers and name back-references. Returns null for anything else.
String? demangleRtti(String decorated) {
  if (!decorated.startsWith('.?A') || decorated.length < 6) return null;
  try {
    final d = _Demangler(decorated, 4);
    final kind = decorated[3];
    if (kind == 'W') d.take();
    final q = d.qualifiedName();
    final prefix = switch (kind) {
      'V' => 'class ',
      'U' => 'struct ',
      'W' => 'enum ',
      _ => throw _Unsupported(),
    };
    return '$prefix$q';
  } on _Unsupported {
    return null;
  } on RangeError {
    return null;
  }
}

class _Demangler {
  _Demangler(this.t, this.i);
  final String t;
  int i;
  List<String> names = [];

  String peek() => i < t.length ? t[i] : '';
  String take() => t[i++];

  int number() {
    var neg = false;
    if (peek() == '?') {
      take();
      neg = true;
    }
    final c = take();
    int v;
    if (_digit.hasMatch(c)) {
      v = int.parse(c) + 1;
    } else {
      v = 0;
      var ch = c;
      while (ch != '@') {
        final code = ch.codeUnitAt(0) - 0x41;
        if (code < 0 || code > 15) throw _Unsupported();
        v = v * 16 + code;
        ch = take();
      }
    }
    return neg ? -v : v;
  }

  String simpleName() {
    final c = peek();
    if (_digit.hasMatch(c)) {
      take();
      final idx = int.parse(c);
      if (idx >= names.length) throw _Unsupported();
      return names[idx];
    }
    if (c == '?' && i + 1 < t.length && t[i + 1] == r'$') {
      i += 2;
      final saved = names;
      names = [];
      final end = t.indexOf('@', i);
      if (end < 0) throw _Unsupported();
      final base = t.substring(i, end);
      i = end + 1;
      names.add(base);
      final args = <String>[];
      while (peek() != '@') {
        if (peek() == '') throw _Unsupported();
        args.add(templateArg());
      }
      take();
      names = saved;
      final full = '$base<${args.join(',')}>';
      names.add(full);
      return full;
    }
    if (c == '?') throw _Unsupported();
    final end = t.indexOf('@', i);
    if (end < 0) throw _Unsupported();
    final n = t.substring(i, end);
    i = end + 1;
    names.add(n);
    return n;
  }

  String qualifiedName() {
    final parts = <String>[];
    while (peek() != '@') {
      if (peek() == '') throw _Unsupported();
      parts.add(simpleName());
    }
    take();
    return parts.reversed.join('::');
  }

  String templateArg() {
    if (peek() == r'$') {
      take();
      final k = take();
      if (k == '0') return number().toString();
      throw _Unsupported();
    }
    return type();
  }

  String type() {
    final c = take();
    if (_prim.containsKey(c)) return _prim[c]!;
    if (c == '_') return _prim2[take()] ?? (throw _Unsupported());
    if (c == 'V') return 'class ${qualifiedName()}';
    if (c == 'U') return 'struct ${qualifiedName()}';
    if (c == 'W') {
      take();
      return 'enum ${qualifiedName()}';
    }
    if (c == 'P' || c == 'Q') {
      if (peek() == 'E') take();
      take(); // cv qualifier of the pointee
      return '${type()} *${c == 'Q' ? ' const' : ''}';
    }
    if (c == 'A') {
      if (peek() == 'E') take();
      take();
      return '${type()} &';
    }
    throw _Unsupported();
  }
}

final _basicString = RegExp(
  r'basic_string<char,char_traits<char>,[A-Za-z]*[Aa]llocator<char>>',
);

/// Telltale's internal type-name form: drop `class `/`struct `/`enum `/`std::`,
/// spaces, and spell std::string as `String`
/// (docs/formats/metastream-and-files.md).
String normalizeTypeName(String undecorated) {
  var s = undecorated;
  for (final p in const ['class ', 'struct ', 'enum ', 'std::']) {
    s = s.replaceAll(p, '');
  }
  s = s.replaceAll(' ', '');
  return s.replaceAll(_basicString, 'String');
}

/// CRC64 → type name, built from the game's own executable.
class SymbolTable implements SymbolNames {
  final Map<int, String> _names = {};

  static const primitives = [
    'int', 'float', 'bool', 'long', 'short', 'char', 'double', //
    'unsignedint', 'unsigned__int64', '__int64', 'unsignedshort',
    'unsignedchar', 'unsignedlong', 'signedchar', 'wchar_t', 'String',
    'Symbol', 'Flags',
  ];

  void add(String name) => _names.putIfAbsent(crc64OfName(name), () => name);
  void addAll(Iterable<String> names) => names.forEach(add);
  String? lookup(int crc) => _names[crc];

  @override
  String? nameOf(int crc) => _names[crc];

  /// Every harvested name.
  Iterable<String> get names => _names.values;
  int get length => _names.length;

  static final _rtti = RegExp(r'\.\?A[VUW][\x21-\x7e]+?@@(?=\x00)');
  static final _ident = RegExp(r'[A-Za-z_][A-Za-z0-9_:<>,\* ]{2,200}');

  static SymbolTable fromExecutable(Uint8List exe) {
    final text = String.fromCharCodes(
      exe.map((b) => b == 0 ? 0 : (b < 0x80 ? b : 0x7F)),
    );
    final t = SymbolTable()..addAll(primitives);
    for (final m in _rtti.allMatches(text)) {
      final d = demangleRtti(m[0]!);
      if (d != null) t.add(normalizeTypeName(d));
    }
    for (final m in _ident.allMatches(text)) {
      t.add(m[0]!);
    }
    return t;
  }
}
