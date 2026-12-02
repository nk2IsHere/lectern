import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_math/ucrt.dart' as ucrt;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The exe's own interpreter run in an emulator on the game's pre-shader
/// programs and on random ones covering every opcode
/// (formats/s2/materials.md "Pre-shaders", "Checked"), the fixture
/// `test/fixtures/preshader_cases.json` with its source. A game program's
/// case names its program by a key ([programKey]) and the test finds the code
/// in the game folder.
final _fixture =
    jsonDecode(File('test/fixtures/preshader_cases.json').readAsStringSync())
        as Map;

/// The overlays that hold the materials of the fixture's game programs: the
/// treasure room's, Ep201's and S2's.
final _slices = [
  for (final name in ['adv_orderHallTreasureRoom201', 'ep201', 's2'])
    convertedSlice(name, season: 's2'),
];

/// The 64-bit FNV-1a hash of [code], each pre-shader's four values and
/// [inputs] as little-endian int32s, as 16 hex digits.
String programKey(List<int> code, List<List<int>> shaders, int inputs) {
  final b = BytesBuilder()..add(code);
  final word = ByteData(4);
  void add(int v) {
    word.setInt32(0, v, Endian.little);
    b.add(word.buffer.asUint8List());
  }

  for (final s in shaders) {
    s.forEach(add);
  }
  add(inputs);
  var h = 0xcbf29ce484222325;
  for (final c in b.takeBytes()) {
    h = (h ^ c) * 0x100000001b3;
  }
  return BigInt.from(h).toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

/// The pre-shader code of every material in [slices]' overlays, by
/// [programKey].
Map<String, Uint8List> gamePrograms(List<String> slices) {
  final out = <String, Uint8List>{};
  for (final f in [for (final s in slices) ...sliceFiles(s, 'materials')]) {
    if (!f.baseName.endsWith('.gltf')) continue;
    final doc = jsonDecode(f.readAsString()) as Map;
    for (final m in (doc['materials'] as List? ?? const []).cast<Map>()) {
      final r = (m['extensions'] as Map?)?['MCSM_telltale_material'] as Map?;
      for (final slot
          in ((r?['slots'] as Map?)?.values ?? const []).cast<Map>()) {
        final code = slot['preShaderCode'] as String?;
        if (code == null) continue;
        final shaders = [
          for (final p in (slot['preShaders'] as List).cast<Map>())
            [
              for (final k in ['value', 'flags', 'at', 'row']) p[k] as int,
            ],
        ];
        final inputs = math.max((slot['inputs'] as int?) ?? 0, 1);
        final bytes = base64Decode(code);
        out[programKey(bytes, shaders, inputs)] = bytes;
      }
    }
  }
  return out;
}

bool _isNaN(int b) => (b & 0x7f800000) == 0x7f800000 && (b & 0x7fffff) != 0;

/// An argument's key: any NaN as one, since the emulator's softfloat picks
/// a different NaN than SSE hardware where two meet (see [main]).
String _key(int b) => _isNaN(b) ? 'nan' : '$b';

/// Answers the UCRT calls as the emulated run did; a call it did not make
/// (another argument or order) fails the case.
class _Recorded extends PreShaderMath {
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

Uint8List _hexBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

String _hex(Float32List f) => [
  for (final v in f.buffer.asUint32List()) v.toRadixString(16).padLeft(8, '0'),
].join(' ');

/// The buffers of a case's `init` lengths, filled as the emulated run
/// filled them.
List<Float32List> _init(Map c) => [
  for (final (k, n) in (c['init'] as List).cast<int>().indexed)
    Float32List(n)..fillRange(0, n, k == 0 ? 12345.0 : -6789.0),
];

/// Runs [cases] with the code [codeOf] gives and compares the buffers with
/// the exe's bit for bit. Returns the failures and the cases that differ in a
/// NaN only.
(List<String>, List<String>) _check(
  Iterable<Map> cases,
  Uint8List Function(Map) codeOf,
) {
  final failed = <String>[], nanCases = <String>[];
  for (final c in cases) {
    final shaders = [
      for (final s in (c['shaders'] as List).cast<List>())
        PreShader(s[0] as int, s[1] as int, s[2] as int, s[3] as int),
    ];
    final buffers = _init(c);
    try {
      runPreShaders(
        codeOf(c),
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
    final want = _init(c);
    for (final (k, changed) in (c['buffers'] as List).indexed) {
      for (final iv in (changed as List).cast<List>()) {
        want[k].buffer.asUint32List()[iv[0] as int] = iv[1] as int;
      }
    }
    var nanOnly = false;
    for (var k = 0; k < 2; k++) {
      final a = buffers[k].buffer.asUint32List();
      final b = want[k].buffer.asUint32List();
      for (var i = 0; i < a.length; i++) {
        if (a[i] == b[i]) continue;
        if (_isNaN(a[i]) && _isNaN(b[i])) {
          nanOnly = true;
        } else {
          failed.add(
            '${c['name']} buffer $k: ${_hex(buffers[k])} != ${_hex(want[k])}',
          );
          break;
        }
      }
    }
    if (nanOnly) nanCases.add(c['name'] as String);
  }
  // Unicorn's softfloat returns the NaN with the larger significand (then
  // the positive one) where two meet, the x87 rule. SSE hardware returns the
  // destination's (Intel SDM vol. 1, 4.8.3.5), which the port follows. A NaN
  // may differ from the emulator's in sign or payload only.
  return (failed, nanCases);
}

void main() {
  final cases = (_fixture['cases'] as List).cast<Map>();

  test('random pre-shaders match the exe bit for bit', () {
    final random = [
      for (final c in cases)
        if (c['code'] != null) c,
    ];
    final (failed, nanCases) = _check(
      random,
      (c) => _hexBytes(c['code'] as String),
    );
    print(
      '${random.length} cases, ${nanCases.length} differ in a NaN only: '
      '${nanCases.join(' ')}',
    );
    expect(failed, isEmpty, reason: failed.take(10).join('\n'));
    expect(random, isNotEmpty);
  });

  test(
    'the game\'s pre-shaders match the exe bit for bit',
    () {
      final programs = gamePrograms(_slices);
      final game = [
        for (final c in cases)
          if (c['program'] != null) c,
      ];
      final keys = {for (final c in game) c['program'] as String};
      final found = [
        for (final c in game)
          if (programs.containsKey(c['program'])) c,
      ];
      final (failed, nanCases) = _check(found, (c) => programs[c['program']]!);
      final foundKeys = {for (final c in found) c['program'] as String};
      print(
        '${foundKeys.length} of ${keys.length} programs in the game folder, '
        '${found.length} cases, ${nanCases.length} differ in a NaN only',
      );
      expect(failed, isEmpty, reason: failed.take(10).join('\n'));
      // The carousel display's image mesh, a UI scene's, is not in the game
      // folder.
      expect(foundKeys.length, greaterThanOrEqualTo(keys.length - 1));
    },
    skip: overlayGameFile(_slices.first, 'manifest.json') == null
        ? 'no S2 slice at ${_slices.first}'
        : false,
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
    runPreShaders(
      code,
      const [PreShader(0, 0, 0, 0), PreShader(0, 2, 13, 1)],
      Float32List.fromList([0.5, -2]),
      0,
      bufs,
    );
    expect(bufs[1][0], 0.5);
    expect(bufs[0][1], ucrt.sinf(0.5));
  });
}
