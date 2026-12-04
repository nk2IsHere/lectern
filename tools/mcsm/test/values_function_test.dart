import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart' show preShaderGlsl;
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// The steps of the byte code by what they pop, with the bytes after them
/// (formats/s2/materials.md "The byte code").
const _push = {0x02: 4, 0x05: 16, 0x06: 1, 0x09: 1, 0x23: 0};
const _unary = {
  0x0a: 0, 0x0b: 0, 0x0c: 0, 0x0d: 0, 0x0e: 0, 0x0f: 0, 0x10: 0, 0x11: 0, //
  0x12: 0, 0x13: 0, 0x24: 0, 0x25: 0, 0x26: 0, 0x27: 0, 0x28: 0, 0x29: 0,
  0x2a: 0, 0x2b: 0, 0x2c: 0, 0x2d: 0, 0x1d: 4, 0x1e: 0, 0x1f: 0, 0x20: 0,
  0x21: 0, 0x22: 2,
};
const _binary = [
  0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1c, 0x2e, 0x2f, 0x30, 0x31, //
  0x32,
];
const _three = [0x1b, 0x33];
const _four = [0x34, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x3b];

/// A random program of [steps] steps after the stack holds [depth] values,
/// ended by a step the interpreter does not know.
List<int> _program(math.Random r, int depth, int steps, int inputs) {
  final out = <int>[];
  void bytes(int op, int n) {
    out.add(op);
    for (var i = 0; i < n; i++) {
      out.add(switch (op) {
        0x06 || 0x09 => r.nextInt(inputs - 3),
        0x22 => r.nextInt(inputs - 3),
        0x1d => r.nextInt(7),
        _ => 0,
      });
    }
    if (op == 0x02 || op == 0x05) {
      final b = ByteData(n);
      for (var i = 0; i < n; i += 4) {
        b.setFloat32(i, (r.nextDouble() * 8 - 4), Endian.little);
      }
      out.setRange(out.length - n, out.length, b.buffer.asUint8List());
    }
  }

  for (var s = 0; s < steps || depth < 1; s++) {
    final k = r.nextInt(10);
    if (depth < 1 || k < 3) {
      final op = _push.keys.elementAt(r.nextInt(_push.length));
      bytes(op, _push[op]!);
      depth++;
    } else if (k < 6) {
      final op = _unary.keys.elementAt(r.nextInt(_unary.length));
      bytes(op, _unary[op]!);
    } else if (k < 8 && depth >= 2) {
      bytes(_binary[r.nextInt(_binary.length)], 0);
      depth--;
    } else if (k < 9 && depth >= 3) {
      bytes(_three[r.nextInt(_three.length)], 0);
      depth -= 2;
    } else if (depth >= 4) {
      bytes(_four[r.nextInt(_four.length)], 0);
      depth -= 3;
    }
  }
  return out..add(0x01);
}

void main() {
  test('a values function gives the bits of the pre-shaders it prints', () {
    final r = math.Random(7);
    const inputs = 12;
    var compared = 0;
    for (var trial = 0; trial < 3000; trial++) {
      final first = _program(r, 0, 1 + r.nextInt(6), inputs);
      final second = _program(r, 1, r.nextInt(6), inputs);
      final code = Uint8List.fromList([...first, ...second]);
      final g = preShaderGlsl(code, [0, first.length], (i) => 'in$i');
      if (g == null) continue;
      final values = Float32List(inputs);
      for (var i = 0; i < inputs; i++) {
        values[i] = switch (r.nextInt(12)) {
          0 => 0.0,
          1 => 1.0,
          2 => -1.0,
          _ => r.nextDouble() * 6 - 3,
        };
      }
      final time = r.nextDouble() * 100;
      final buffer = Float32List(8);
      // The program offsets of the interpreter's run.
      final shaders = [PreShader(3, 2, 0, 0), PreShader(3, 2, first.length, 4)];
      runPreShaders(code, shaders, values, time, [buffer, Float32List(0)]);
      final text = StringBuffer('uniform Material_0 {\n');
      for (var i = 0; i < inputs; i++) {
        text.writeln('  float in$i;');
      }
      text
        ..writeln('};')
        ..writeln('vec4 r0_0;')
        ..writeln('vec4 r1_0;')
        ..writeln('void values_0() {');
      for (final l in g.lines) {
        text.writeln('  $l');
      }
      text
        ..writeln('  r0_0 = ${g.results[0]};')
        ..writeln('  r1_0 = ${g.results[1]};')
        ..writeln('}');
      final out = ValuesFunction.parse(
        text.toString(),
      ).run((m) => [values[int.parse(m.substring(2))]], time);
      for (var k = 0; k < 8; k++) {
        final want = buffer[k];
        final got = out['r${k ~/ 4}']![k % 4];
        final bits = Float32List.fromList([want, got]).buffer.asUint32List();
        expect(
          want.isNaN ? got.isNaN : bits[0] == bits[1],
          isTrue,
          reason: 'lane $k: $want against $got\n$text',
        );
        compared++;
      }
    }
    expect(compared, greaterThan(10000));
  });
}
