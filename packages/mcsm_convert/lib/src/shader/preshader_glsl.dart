import 'dart:typed_data';

/// A material's pre-shaders as GLSL: [lines] define each stack value, and
/// [results] names each program's result, in the programs' order.
class PreShaderGlsl {
  PreShaderGlsl(this.lines, this.results);
  final List<String> lines;
  final List<String> results;
}

/// Prints the byte code (formats/s2/materials.md "The byte code") at each of
/// [offsets] as GLSL, a statement per value. [input] names input float i. The
/// stack runs on between programs, as the interpreter's does. Returns null for
/// a program that pops what nothing pushed, whose value no GLSL can give.
PreShaderGlsl? preShaderGlsl(
  Uint8List code,
  List<int> offsets,
  String Function(int) input, {
  String time = 'Object.sObjectMaterialTime',
}) {
  try {
    final run = _Run(code, input, time);
    return PreShaderGlsl(run.lines, [for (final o in offsets) run.program(o)]);
  } on RangeError {
    return null;
  }
}

class _Run {
  _Run(this.code, this.input, this.time);
  final Uint8List code;
  final String Function(int) input;
  final String time;
  final lines = <String>[];
  final stack = <String>[];
  late final _floats = ByteData.sublistView(code);

  String _value(String expression) {
    final name = 'pre${lines.length}';
    lines.add('vec4 $name = $expression;');
    return name;
  }

  void _push(String expression) => stack.add(_value(expression));
  String _pop() => stack.removeLast();
  void _top(String Function(String t) f) => _push(f(_pop()));

  void _pair(String Function(String t, String s) f) {
    final t = _pop(), s = _pop();
    _push(f(t, s));
  }

  String _number(int at) {
    final v = _floats.getFloat32(at, Endian.little);
    return floatText(v);
  }

  void _select(String Function(String t, String u) takeFourth) {
    final t = _pop(), u = _pop(), third = _pop(), fourth = _pop();
    _push('${takeFourth(t, u)} ? $fourth : $third');
  }

  String _lanes(String t, int at) {
    final lanes = ['$t.x', '$t.y', '$t.z', '$t.w'];
    final out = [...lanes];
    for (var k = 0; k < 4; k++) {
      final sel = code[at + k];
      if (sel == 0) break;
      if (sel <= 4) {
        out[k] = lanes[sel - 1];
      } else if (sel == 5) {
        out[k] = '0.0';
      } else if (sel == 6) {
        out[k] = '1.0';
      }
    }
    return 'vec4(${out.join(', ')})';
  }

  String program(int start) {
    var pc = start;
    String numbers(int n) {
      final v = [for (var i = 0; i < n; i++) _number(pc + 4 * i)];
      pc += 4 * n;
      return v.join(', ');
    }

    String inputs(int n) {
      final i = code[pc++];
      return [for (var k = 0; k < n; k++) input(i + k)].join(', ');
    }

    while (pc < code.length) {
      final op = code[pc++];
      switch (op) {
        case 0x00:
          break;
        case 0x02:
          _push('vec4(${numbers(1)})');
        case 0x03:
          _push('vec4(${numbers(2)}, 0.0, 0.0)');
        case 0x04:
          _push('vec4(${numbers(3)}, 0.0)');
        case 0x05:
          _push('vec4(${numbers(4)})');
        case 0x06:
          _push('vec4(${inputs(1)})');
        case 0x07:
          _push('vec4(${inputs(2)}, 0.0, 0.0)');
        case 0x08:
          _push('vec4(${inputs(3)}, 0.0)');
        case 0x09:
          _push('vec4(${inputs(4)})');
        case 0x23:
          _push('vec4($time)');
        case 0x0a:
          _top((t) => '-$t');
        case 0x0b:
          _top((t) => '1.0 - $t');
        case 0x0c:
          _top((t) => '$t * 2.0');
        case 0x0d:
          _top((t) => 'sqrt(abs($t))');
        case 0x0e:
          _top((t) => 'clamp($t, 0.0, 1.0)');
        case 0x0f:
          _top((t) => 'vec4($t.y * 0.59 + $t.x * 0.3 + $t.z * 0.11)');
        case 0x10:
          _top((t) => 'vec4(length($t))');
        case 0x11:
          _top((t) => 'sin($t)');
        case 0x12:
          _top((t) => 'cos($t)');
        case 0x13:
          _top((t) => 'tan($t)');
        case 0x24:
          _top((t) => 'asin($t)');
        case 0x25:
          _top((t) => 'acos($t)');
        case 0x26:
          _top((t) => 'atan($t)');
        case 0x27:
          _top((t) => 'abs($t)');
        case 0x28:
          _top((t) => 'floor($t)');
        case 0x29:
          _top((t) => 'ceil($t)');
        case 0x2a:
          _top((t) => '$t - trunc($t)');
        case 0x2b:
          _top((t) => '$t * inversesqrt(dot($t, $t))');
        case 0x2c:
          _top((t) => '1.0 / $t');
        case 0x2d:
          _top((t) => 'inversesqrt(max($t, 0.000001))');
        case 0x1d:
          final at = pc;
          pc += 4;
          _top((t) => _lanes(t, at));
        case 0x1e:
          _top((t) => '$t.xxxx');
        case 0x1f:
          _top((t) => '$t.yyyy');
        case 0x20:
          _top((t) => '$t.zzzz');
        case 0x21:
          _top((t) => '$t.wwww');
        case 0x22:
          final m = code[pc++], o = code[pc++];
          _top(
            (t) =>
                'vec4($t.y * ${input(m + 2)} + $t.x * ${input(m)} + ${input(o)}, '
                '$t.y * ${input(m + 3)} + $t.x * ${input(m + 1)} + ${input(o + 1)}, '
                '0.0, 0.0)',
          );
        case 0x14:
          _pair((t, s) => '$t + $s');
        case 0x15:
          _pair((t, s) => '$t - $s');
        case 0x16:
          _pair((t, s) => '$t * $s');
        case 0x17:
          _pair((t, s) => '$t / $s');
        case 0x18:
          _pair(
            (t, s) => 'mix(vec4(0.0), pow($t, $s), greaterThan($t, vec4(0.0)))',
          );
        case 0x19:
          _pair((t, s) => 'vec4(dot($t, $s))');
        case 0x1a:
          _pair(
            (t, s) =>
                'vec4($s.z * $t.y - $t.z * $s.y, $s.x * $t.z - $t.x * $s.z, '
                '$t.x * $s.y - $s.x * $t.y, 0.0)',
          );
        case 0x1c:
          _pair((t, s) => 'vec4($t.x * $s.x, $s.x * $t.y, $t.z, 0.0)');
        case 0x2e:
          _pair((t, s) => '$t - $s * 2.0 * dot($t, $s)');
        case 0x2f:
          _pair((t, s) => 'min($t, $s)');
        case 0x30:
          _pair((t, s) => 'max($t, $s)');
        case 0x31:
          _pair((t, s) => 'atan($t, $s)');
        case 0x32:
          _pair((t, s) => 'vec4($s.x, $t.x, 0.0, 0.0)');
        case 0x1b:
          final t = _pop(), s = _pop(), u = _pop();
          _push('($s - $t) * $u + $t');
        case 0x33:
          final t = _pop(), s = _pop(), u = _pop();
          _push('vec4($u.x, $s.x, $t.x, 0.0)');
        case 0x34:
          final t = _pop(), s = _pop(), u = _pop(), f = _pop();
          _push('vec4($f.x, $u.x, $s.x, $t.x)');
        case 0x36:
          _select((t, u) => '$t.x != $u.x');
        case 0x37:
          _select((t, u) => '$t.x == $u.x');
        case 0x38:
          _select((t, u) => '$t.x >= $u.x');
        case 0x39:
          _select((t, u) => '$t.x > $u.x');
        case 0x3a:
          _select((t, u) => '$u.x >= $t.x');
        case 0x3b:
          _select((t, u) => '$u.x > $t.x');
        default:
          return _end();
      }
    }
    return _end();
  }

  String _end() => stack.isEmpty ? _value('vec4(0.0)') : _pop();
}

/// [v] as a GLSL float that reads back as the same float32.
String floatText(double v) {
  if (v.isNaN || v.isInfinite) {
    final bits = (ByteData(4)..setFloat32(0, v)).getUint32(0);
    return 'uintBitsToFloat(0x${bits.toRadixString(16)}u)';
  }
  final t = v.toStringAsPrecision(9);
  return t.contains('.') || t.contains('e') ? t : '$t.0';
}
