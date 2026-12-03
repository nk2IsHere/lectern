import 'java_text.dart';
import 'output.dart';

enum _Kind { nil, boolean, number, string }

/// The words that unluac does not print as a field name. `goto` is missing,
/// as in unluac. [SRC unluac 1b2bfed]
const _reserved = {
  'and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for', //
  'function', 'if', 'in', 'local', 'nil', 'not', 'or', 'repeat', 'return',
  'then', 'true', 'until', 'while',
};

/// A constant of a function or a number that the decompiler makes, with the
/// text that unluac prints for it.
class Constant {
  Constant.nil() : _kind = _Kind.nil, _bool = false, _value = 0, _text = '';
  Constant.boolean(bool v)
    : _kind = _Kind.boolean,
      _bool = v,
      _value = 0,
      _text = '';
  Constant.number(double value, String text)
    : _kind = _Kind.number,
      _bool = false,
      _value = value,
      _text = text;
  Constant.integer(int n) : this.number(n.toDouble(), n.toString());
  Constant.string(String s)
    : _kind = _Kind.string,
      _bool = false,
      _value = 0,
      _text = s;

  final _Kind _kind;
  final bool _bool;
  final double _value;

  /// The number's text or the string.
  final String _text;

  bool get isNil => _kind == _Kind.nil;
  bool get isBoolean => _kind == _Kind.boolean;
  bool get isNumber => _kind == _Kind.number;
  bool get isString => _kind == _Kind.string;

  bool get isInteger {
    if (!isNumber) throw StateError('not a number');
    return _value == javaRoundLong(_value).toDouble();
  }

  int get asInteger {
    if (!isInteger) throw StateError('not an integer');
    return javaIntCast(_value);
  }

  String get asName {
    if (!isString) throw StateError('not a string');
    return _text;
  }

  bool get isIdentifier {
    if (!isString || _reserved.contains(_text) || _text.isEmpty) return false;
    final first = _text.codeUnitAt(0);
    if (first != 0x5F && !javaIsLetter(first)) return false;
    for (var i = 1; i < _text.length; i++) {
      final c = _text.codeUnitAt(i);
      if (!javaIsLetter(c) && !javaIsDigit(c) && c != 0x5F) return false;
    }
    return true;
  }

  void print(LuaOut out, {bool braced = false}) {
    switch (_kind) {
      case _Kind.nil:
        out.print('nil');
      case _Kind.boolean:
        out.print(_bool ? 'true' : 'false');
      case _Kind.number:
        out.print(_text);
      case _Kind.string:
        _printString(out, braced);
    }
  }

  void _printString(LuaOut out, bool braced) {
    final s = _text;
    var newlines = 0, unprintable = 0;
    for (final c in s.codeUnits) {
      if (c == 10) {
        newlines++;
      } else if ((c <= 31 && c != 9) || c >= 127) {
        unprintable++;
      }
    }
    final long =
        unprintable == 0 &&
        (newlines > 1 || (newlines == 1 && s.indexOf('\n') != s.length - 1));
    if (long) {
      // A string that ends in ] needs a level of at least one.
      var level = s.endsWith(']') ? 1 : 0;
      var close = ']]';
      while (s.contains(close)) {
        level++;
        close = ']${'=' * level}]';
      }
      if (braced) out.print('(');
      out.print('[${'=' * level}[');
      final indent = out.indentation;
      out.indentation = 0;
      out.println();
      out.print(s);
      out.print(']${'=' * level}]');
      if (braced) out.print(')');
      out.indentation = indent;
      return;
    }
    final b = StringBuffer('"');
    for (final c in s.codeUnits) {
      if (c <= 31 || c >= 127) {
        b.write(switch (c) {
          7 => r'\a',
          8 => r'\b',
          12 => r'\f',
          10 => r'\n',
          13 => r'\r',
          9 => r'\t',
          11 => r'\v',
          _ => '\\${c.toString().padLeft(3, '0')}',
        });
      } else if (c == 34) {
        b.write(r'\"');
      } else if (c == 92) {
        b.write(r'\\');
      } else {
        b.writeCharCode(c);
      }
    }
    b.write('"');
    out.print(b.toString());
  }
}
