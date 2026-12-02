import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Evaluates the small GLSL the printer writes: vec4 values, floats and bools.
class Eval {
  Eval(this.vars);
  final Map<String, Object> vars;
  late List<String> _t;
  var _i = 0;

  Object run(String text) {
    _t = RegExp(
      r'\d+\.\d*(?:e[-+]?\d+)?|\d+e[-+]?\d+|\w+|>=|==|!=|[-+*/(),?:.><]',
    ).allMatches(text).map((m) => m[0]!).toList();
    _i = 0;
    return _ternary();
  }

  String? get _peek => _i < _t.length ? _t[_i] : null;
  bool _take(String s) {
    if (_peek != s) return false;
    _i++;
    return true;
  }

  Object _ternary() {
    final c = _compare();
    if (!_take('?')) return c;
    final a = _ternary();
    _take(':');
    final b = _ternary();
    return c == true ? a : b;
  }

  Object _compare() {
    final a = _sum();
    for (final op in const ['>=', '==', '!=', '>']) {
      if (_take(op)) {
        final x = a as double, y = _sum() as double;
        return switch (op) {
          '>=' => x >= y,
          '==' => x == y,
          '!=' => x != y,
          _ => x > y,
        };
      }
    }
    return a;
  }

  Object _sum() {
    var a = _product();
    while (_peek == '+' || _peek == '-') {
      final op = _t[_i++];
      final b = _product();
      a = _zip(a, b, op == '+' ? (x, y) => x + y : (x, y) => x - y);
    }
    return a;
  }

  Object _product() {
    var a = _unary();
    while (_peek == '*' || _peek == '/') {
      final op = _t[_i++];
      final b = _unary();
      a = _zip(a, b, op == '*' ? (x, y) => x * y : (x, y) => x / y);
    }
    return a;
  }

  Object _unary() {
    if (_take('-')) return _map(_unary(), (x) => -x);
    return _swizzled();
  }

  Object _swizzled() {
    var v = _atom();
    while (_take('.')) {
      final l = _t[_i++];
      final list = v as List<double>;
      final out = [for (final c in l.split('')) list['xyzw'.indexOf(c)]];
      v = out.length == 1 ? out[0] : out;
    }
    return v;
  }

  Object _atom() {
    if (_take('(')) {
      final v = _ternary();
      _take(')');
      return v;
    }
    final t = _t[_i++];
    if (!_take('(')) return double.tryParse(t) ?? vars[t]!;
    final args = <Object>[];
    while (!_take(')')) {
      args.add(_ternary());
      _take(',');
    }
    return _call(t, args);
  }

  static List<double> vec(Object v) =>
      v is List<double> ? v : List.filled(4, v as double);
  static final _one = Float32List(1);
  static double _f32(double x) => (_one..[0] = x)[0];
  static Object _map(Object a, double Function(double) f) => a is List<double>
      ? [for (final x in a) _f32(f(x))]
      : _f32(f(a as double));
  static Object _zip(Object a, Object b, double Function(double, double) f) {
    if (a is double && b is double) return _f32(f(a, b));
    final x = vec(a), y = vec(b);
    return [for (var i = 0; i < 4; i++) _f32(f(x[i], y[i]))];
  }

  static double _dot(Object a, Object b) {
    final x = vec(a), y = vec(b);
    return x[0] * y[0] + x[1] * y[1] + x[2] * y[2] + x[3] * y[3];
  }

  Object _call(String f, List<Object> a) => switch (f) {
    'vec4' =>
      a.length == 1 ? vec(a[0]) : <double>[for (final x in a) x as double],
    'abs' => _map(a[0], (x) => x.abs()),
    'sqrt' => _map(a[0], math.sqrt),
    'sin' => _map(a[0], math.sin),
    'cos' => _map(a[0], math.cos),
    'tan' => _map(a[0], math.tan),
    'asin' => _map(a[0], math.asin),
    'acos' => _map(a[0], math.acos),
    'atan' =>
      a.length == 1 ? _map(a[0], math.atan) : _zip(a[0], a[1], math.atan2),
    'floor' => _map(a[0], (x) => x.floorToDouble()),
    'ceil' => _map(a[0], (x) => x.ceilToDouble()),
    'trunc' => _map(a[0], (x) => x.truncateToDouble()),
    'clamp' => _map(a[0], (x) => x.isNaN ? 0.0 : x.clamp(0.0, 1.0)),
    'length' => math.sqrt(_dot(a[0], a[0])),
    'dot' => _dot(a[0], a[1]),
    'inversesqrt' => _map(a[0], (x) => 1 / math.sqrt(x)),
    'min' => _zip(a[0], a[1], math.min),
    'max' => _zip(a[0], a[1], math.max),
    'pow' => _zip(a[0], a[1], (x, y) => math.pow(x, y).toDouble()),
    'greaterThan' => [
      for (var i = 0; i < 4; i++) vec(a[0])[i] > vec(a[1])[i] ? 1.0 : 0.0,
    ],
    'mix' => [
      for (var i = 0; i < 4; i++)
        (a[2] as List<double>)[i] != 0 ? vec(a[1])[i] : vec(a[0])[i],
    ],
    _ => throw ArgumentError(f),
  };
}

Uint8List bytesOf(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

Float32List floats(List<dynamic> bits) =>
    Uint32List.fromList(bits.cast<int>()).buffer.asFloat32List();

void main() {
  test('programs read as statements, with results by name', () {
    // push in[0..2], push in[0] splat, multiply, end.
    final g = preShaderGlsl(
      Uint8List.fromList([0x08, 0, 0x06, 3, 0x16, 0x01]),
      [0],
      (i) => 'in$i',
    )!;
    expect(g.lines, [
      'vec4 pre0 = vec4(in0, in1, in2, 0.0);',
      'vec4 pre1 = vec4(in3);',
      'vec4 pre2 = pre1 * pre0;',
    ]);
    expect(g.results, ['pre2']);
  });

  test('the stack runs on between programs', () {
    // The first leaves one value under its result; the second pops it.
    final g = preShaderGlsl(
      Uint8List.fromList([0x06, 0, 0x06, 1, 0x01, 0x01]),
      [0, 5],
      (i) => 'in$i',
    )!;
    expect(g.results, ['pre1', 'pre0']);
  });

  test('a program popping what nothing pushed has no GLSL', () {
    expect(
      preShaderGlsl(Uint8List.fromList([0x16, 0x01]), [0], (i) => 'in$i'),
      isNull,
    );
  });

  test('floats read back exactly', () {
    for (final v in [0.1, 1.0, 1e-20, 3.4e38, -0.59]) {
      final f = Float32List(1)..[0] = v;
      expect((Float32List(1)..[0] = double.parse(floatText(f[0])))[0], f[0]);
    }
  });

  // The exe's interpreter on the game's programs and random ones, mcsm_look's
  // fixture test/fixtures/preshader_cases.json with its source.
  final repo = mcsmRepo()!;
  final cases =
      ((jsonDecode(
                    File(
                      '$repo/packages/mcsm_look/test/fixtures/'
                      'preshader_cases.json',
                    ).readAsStringSync(),
                  )
                  as Map)['cases']
              as List)
          .cast<Map>();

  test('printed GLSL of random programs gives what the exe gave', () {
    final (checked, refused, wrong) = _evaluate([
      for (final c in cases)
        if (c['code'] != null) c,
    ], (c) => bytesOf(c['code'] as String));
    File(
      Platform.environment['WRONG_OUT'] ?? '/dev/null',
    ).writeAsStringSync(wrong.join('\n'));
    // Random programs feed huge values through tan, sin and pow, where float
    // rounding swings the result. About one case in a hundred, spread over
    // the opcodes.
    final wrongCases = wrong.map((w) => w.split(' ').first).toSet();
    expect(wrongCases.length, lessThan(checked * 0.02 + 1));
    expect(checked, greaterThan(refused));
  });

  final s2 = [
    for (final name in ['adv_orderHallTreasureRoom201', 'ep201', 's2'])
      convertedSlice(name, season: 's2'),
  ];
  test(
    'printed GLSL of the game\'s programs gives what the exe gave',
    () {
      final programs = _gamePrograms(s2);
      final (checked, refused, wrong) = _evaluate([
        for (final c in cases)
          if (programs.containsKey(c['program'])) c,
      ], (c) => programs[c['program']]!);
      expect(refused, 0);
      expect(wrong, isEmpty);
      expect(checked, greaterThan(200));
    },
    skip: overlayGameFile(s2.first, 'manifest.json') == null
        ? 'no S2 slice at ${s2.first}'
        : false,
    tags: 'slicedata',
  );
}

/// Prints each case's programs as GLSL, evaluates them and compares the
/// buffers with the exe's within 1e-3 relative. Returns the cases checked,
/// those the printer refused and the values that differ.
(int, int, List<String>) _evaluate(
  List<Map> cases,
  Uint8List Function(Map) codeOf,
) {
  var checked = 0, refused = 0;
  final wrong = <String>[];
  for (final c in cases) {
    final name = c['name'] as String;
    final shaders = (c['shaders'] as List).cast<List>();
    final inputs = floats(c['inputs'] as List);
    final g = preShaderGlsl(
      codeOf(c),
      [for (final s in shaders) s[2] as int],
      (i) => 'in$i',
      time: 'time',
    );
    if (g == null) {
      refused++;
      continue;
    }
    final vars = <String, Object>{
      for (var i = 0; i < 300; i++)
        'in$i': i < inputs.length ? inputs[i].toDouble() : 0.0,
      'time': floats([c['time']])[0],
    };
    // Random bytes make constants no float text holds.
    if (g.lines.any((l) => l.contains('BitsToFloat'))) continue;
    final e = Eval(vars);
    for (final l in g.lines) {
      final m = RegExp(r'^vec4 (\w+) = (.*);$').firstMatch(l)!;
      vars[m[1]!] = Eval.vec(e.run(m[2]!));
    }
    checked++;
    List<List<double>> init() => [
      for (final (k, n) in (c['init'] as List).cast<int>().indexed)
        List<double>.filled(n, k == 0 ? 12345.0 : -6789.0),
    ];
    final want = init();
    for (final (k, changed) in (c['buffers'] as List).indexed) {
      for (final iv in (changed as List).cast<List>()) {
        want[k][iv[0] as int] = floats([iv[1]])[0];
      }
    }
    final have = init();
    for (var k = 0; k < shaders.length; k++) {
      final s = shaders[k];
      final at = s[3] as int;
      if (at < 0) continue;
      final type = s[0] as int;
      final width = type < 4 ? type + 1 : 4;
      final buffer = have[(s[1] as int) & 2 != 0 ? 0 : 1];
      final got = vars[g.results[k]] as List<double>;
      for (var i = 0; i < width && at + i < buffer.length; i++) {
        buffer[at + i] = got[i];
      }
    }
    for (var b = 0; b < 2; b++) {
      for (var i = 0; i < have[b].length; i++) {
        final w = want[b][i], v = have[b][i];
        if (w.isNaN || v.isNaN || w.isInfinite || v.isInfinite) continue;
        if ((w - v).abs() > 1e-3 * math.max(1.0, w.abs())) {
          wrong.add('$name $b.$i: $v, wanted $w');
        }
      }
    }
  }
  return (checked, refused, wrong);
}

/// The pre-shader code of every material in [slices]' overlays, by the key of
/// mcsm_look's preshader_test (`programKey`).
Map<String, Uint8List> _gamePrograms(List<String> slices) {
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
        final b = BytesBuilder()..add(base64Decode(code));
        final word = ByteData(4);
        void add(int v) {
          word.setInt32(0, v, Endian.little);
          b.add(word.buffer.asUint8List());
        }

        for (final p in (slot['preShaders'] as List).cast<Map>()) {
          for (final k in ['value', 'flags', 'at', 'row']) {
            add(p[k] as int);
          }
        }
        add(math.max((slot['inputs'] as int?) ?? 0, 1));
        var h = 0xcbf29ce484222325;
        for (final c in b.toBytes()) {
          h = (h ^ c) * 0x100000001b3;
        }
        final key = BigInt.from(h).toUnsigned(64).toRadixString(16);
        out[key.padLeft(16, '0')] = base64Decode(code);
      }
    }
  }
  return out;
}
