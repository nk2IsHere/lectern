import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The exe's own interpreter run in an emulator on the treasure room's
/// pre-shader programs and on random ones covering every opcode
/// (preshader_emu.py; formats/s2/materials.md "Pre-shaders", "Checked").
final casesPath =
    Platform.environment['MCSM_PRESHADER_CASES'] ??
    mcsmPath('evidence/s2r/preshader/cases.json');

bool _isNaN(int b) => (b & 0x7f800000) == 0x7f800000 && (b & 0x7fffff) != 0;

/// An argument's key: any NaN as one, since the emulator's softfloat picks
/// a different NaN than SSE hardware where two meet (see [main]).
String _key(int b) => _isNaN(b) ? 'nan' : '$b';

/// Answers the UCRT calls as the emulated run did; a call it did not make
/// (another argument or order) fails the case.
class _Recorded extends S2PreShaderMath {
  _Recorded(List<dynamic> calls) {
    for (final c in calls) {
      _r['${c[0]} ${_key(c[1] as int)} ${_key(c[2] as int)}'] = c[3] as int;
    }
  }
  final _r = <String, int>{};

  double _at(String fn, double a, [double b = 0]) {
    final k = '$fn ${_key(ucrt.f32Bits(a))} ${_key(ucrt.f32Bits(b))}';
    final r = _r[k];
    if (r == null) throw StateError('unrecorded call $k');
    return ucrt.f32FromBits(r);
  }

  @override
  double sin(double x) => _at('sin', x);
  @override
  double cos(double x) => _at('cos', x);
  @override
  double tan(double x) => _at('tan', x);
  @override
  double asin(double x) => _at('asin', x);
  @override
  double acos(double x) => _at('acos', x);
  @override
  double atan(double x) => _at('atan', x);
  @override
  double atan2(double y, double x) => _at('atan2', y, x);
  @override
  double pow(double x, double y) => _at('pow', x, y);
  @override
  double fraction(double x) => _at('modf', x);
}

Float32List _floats(List<dynamic> bits) =>
    Uint32List.fromList(bits.cast<int>()).buffer.asFloat32List();

String _hex(Float32List f) => [
  for (final v in f.buffer.asUint32List()) v.toRadixString(16).padLeft(8, '0'),
].join(' ');

void main() {
  final skip = File(casesPath).existsSync() ? false : 'no cases at $casesPath';

  test(
    'pre-shaders match the exe bit for bit',
    () {
      final doc = jsonDecode(File(casesPath).readAsStringSync()) as Map;
      final cases = doc['cases'] as List;
      final failed = <String>[];
      final nanCases = <String>[];
      for (final c in cases.cast<Map>()) {
        final code = Uint8List.fromList(
          List.generate(
            (c['code'] as String).length ~/ 2,
            (i) => int.parse(
              (c['code'] as String).substring(2 * i, 2 * i + 2),
              radix: 16,
            ),
          ),
        );
        final shaders = [
          for (final s in (c['shaders'] as List).cast<List>())
            S2PreShader(s[0] as int, s[1] as int, s[2] as int, s[3] as int),
        ];
        final buffers = [
          for (final b in (c['init'] as List).cast<List>()) _floats(b),
        ];
        try {
          runS2PreShaders(
            code,
            shaders,
            _floats(c['inputs'] as List),
            ucrt.f32FromBits(c['time'] as int),
            buffers,
            math: _Recorded(c['math'] as List),
          );
        } on StateError catch (e) {
          failed.add('${c['name']}: $e');
          continue;
        }
        var nanOnly = false;
        for (var k = 0; k < 2; k++) {
          final want = _floats((c['buffers'] as List)[k] as List);
          final a = buffers[k].buffer.asUint32List();
          final b = want.buffer.asUint32List();
          for (var i = 0; i < a.length; i++) {
            if (a[i] == b[i]) continue;
            if (_isNaN(a[i]) && _isNaN(b[i])) {
              nanOnly = true;
            } else {
              failed.add(
                '${c['name']} buffer $k: ${_hex(buffers[k])} != ${_hex(want)}',
              );
              break;
            }
          }
        }
        if (nanOnly) nanCases.add(c['name'] as String);
      }
      // Unicorn's softfloat returns the NaN with the larger significand (then
      // the positive one) where two meet, the x87 rule; SSE hardware returns
      // the destination's (Intel SDM vol. 1, 4.8.3.5), which the port follows.
      // So a NaN may differ from the emulator's in sign or payload only.
      print(
        '${cases.length} cases, ${nanCases.length} differ in a NaN only: '
        '${nanCases.join(' ')}',
      );
      expect(failed, isEmpty, reason: failed.take(10).join('\n'));
      expect(cases.length, greaterThan(doc['slice_cases'] as int));
    },
    skip: skip,
    tags: ['slicedata'],
  );

  test('a select and a UCRT call with the default maths', () {
    // in1 < 0 ? in0 : in1 as the treasure room's interior materials write
    // it, then sinf(in0) into buffer 0 (flag bit 1).
    final code = Uint8List.fromList([
      0x06, 0, 0x06, 1, 0x02, 0, 0, 0, 0, 0x06, 1, 0x3b, 0x01, //
      0x06, 0, 0x11, 0x01,
    ]);
    final bufs = [Float32List(2), Float32List(1)];
    runS2PreShaders(
      code,
      const [S2PreShader(0, 0, 0, 0), S2PreShader(0, 2, 13, 1)],
      Float32List.fromList([0.5, -2]),
      0,
      bufs,
    );
    expect(bufs[1][0], 0.5);
    expect(bufs[0][1], ucrt.sinf(0.5));
  });
}
