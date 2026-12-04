part of 'preshader.dart';

/// A standard material's values function (formats/port/material-extension.md
/// "Standard and custom surfaces") run on the CPU, as the exe runs the
/// pre-shaders whose GLSL it holds. Its lines are the text that
/// `preShaderGlsl` prints for each step of the byte code and the lanes of
/// each field. Each GLSL step runs as the interpreter's step of the same
/// form and gives the exe's bits.
final class ValuesProgram {
  ValuesProgram._(this.members, this.fields, this._lines);

  /// Reads the text of `surfaces/<hash>.glsl` with its values function.
  /// Throws [FormatException] for text outside the printed forms.
  factory ValuesProgram.parse(String text) {
    final members = <String, int>{};
    final fields = <String, int>{};
    final lines = <(String, _Expr)>[];
    var inBlock = false;
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('//')) continue;
      if (line.startsWith('uniform ')) {
        inBlock = true;
      } else if (line == '};') {
        inBlock = false;
      } else if (inBlock) {
        final m = _declaration.firstMatch(line);
        if (m == null) throw FormatException('a member: $line');
        members[m[2]!] = _width(m[1]!);
      } else if (_declaration.firstMatch(line) case final m?) {
        fields[_field(m[2]!)] = _width(m[1]!);
      } else if (_assignment.firstMatch(line) case final m?) {
        lines.add((m[1]!, _Parser(m[2]!).parse()));
      } else if (!line.startsWith('void ') && line != '}') {
        throw FormatException('a line: $line');
      }
    }
    return ValuesProgram._(members, fields, lines);
  }

  /// The parameter block's members by name, with their widths.
  final Map<String, int> members;

  /// The standard values it sets, such as `emissiveFactor`, with their
  /// widths.
  final Map<String, int> fields;
  final List<(String, _Expr)> _lines;

  /// Runs the function over the members' values [member] and the material
  /// time [time]. Returns each field's values by its name. A member that
  /// [member] lacks reads zeros, as an unbound block does.
  // alloc-cold: once per material's values made.
  Map<String, Float32List> run(
    List<double>? Function(String name) member,
    double time, {
    PreShaderMath math = const PreShaderMath(),
  }) {
    final env = _Env(member, _r(time), math);
    final out = <String, Float32List>{};
    for (final (name, e) in _lines) {
      final v = e.eval(env);
      if (name.startsWith('pre')) {
        env.pre[name] = v;
      } else {
        out[_field(name)] = Float32List.fromList(v.lanes);
      }
    }
    return out;
  }
}

final _declaration = RegExp(r'^(float|vec[234]) (\w+);$');
final _assignment = RegExp(r'^(?:vec4 )?(\w+) = (.+);$');

int _width(String type) => type == 'float' ? 1 : int.parse(type.substring(3));

/// `emissiveFactor_<hash>` as `emissiveFactor`.
String _field(String global) => global.substring(0, global.lastIndexOf('_'));

final class _Env {
  _Env(this.member, this.time, this.math);
  final List<double>? Function(String) member;
  final double time;
  final PreShaderMath math;
  final pre = <String, _V>{};
}

/// A value of a step, its lanes or a comparison's answer.
final class _V {
  _V(this.lanes, [this.truth]);
  final List<double> lanes;
  final bool? truth;
  double operator [](int i) => lanes[lanes.length == 1 ? 0 : i];
  int get length => lanes.length;
}

sealed class _Expr {
  _V eval(_Env e);
}

final class _Num extends _Expr {
  _Num(this.v);
  final double v;
  @override
  _V eval(_Env e) => _V([v]);
}

final class _Name extends _Expr {
  _Name(this.name);
  final String name;
  @override
  _V eval(_Env e) {
    if (name == 'Object.sObjectMaterialTime') return _V([e.time]);
    if (e.pre[name] case final v?) return v;
    final m = e.member(name);
    return _V(m == null ? [0.0] : [for (final x in m) _r(x)]);
  }
}

final class _Swizzle extends _Expr {
  _Swizzle(this.of, this.lanes);
  final _Expr of;
  final List<int> lanes;
  @override
  _V eval(_Env e) {
    final v = of.eval(e);
    return _V([for (final i in lanes) v[i]]);
  }
}

final class _Unary extends _Expr {
  _Unary(this.of);
  final _Expr of;
  // A sign flip of the bits, NaNs too, as the interpreter's negation.
  @override
  _V eval(_Env e) => _V([
    for (final x in of.eval(e).lanes)
      ucrt.f32FromBits(ucrt.f32Bits(x) ^ 0x80000000),
  ]);
}

final class _Binary extends _Expr {
  _Binary(this.op, this.a, this.b);
  final String op;
  final _Expr a, b;
  @override
  _V eval(_Env e) {
    final x = a.eval(e), y = b.eval(e);
    if (_compare.contains(op)) {
      final (p, q) = (x[0], y[0]);
      return _V(
        const [0.0],
        switch (op) {
          '>' => p > q,
          '>=' => p >= q,
          '<' => p < q,
          '<=' => p <= q,
          // The interpreter's equality holds for a NaN on either side.
          '==' => p == q || p.isNaN || q.isNaN,
          _ => !(p == q || p.isNaN || q.isNaN),
        },
      );
    }
    final n = x.length > y.length ? x.length : y.length;
    final f = switch (op) {
      '+' => _add,
      '-' => _sub,
      '*' => _mul,
      _ => _div,
    };
    return _V([for (var i = 0; i < n; i++) f(x[i], y[i])]);
  }
}

const _compare = {'>', '>=', '<', '<=', '==', '!='};

final class _Select extends _Expr {
  _Select(this.test, this.a, this.b);
  final _Expr test, a, b;
  @override
  _V eval(_Env e) => test.eval(e).truth! ? a.eval(e) : b.eval(e);
}

final class _Call extends _Expr {
  _Call(this.name, this.args);
  final String name;
  final List<_Expr> args;

  @override
  _V eval(_Env e) {
    final v = [for (final a in args) a.eval(e)];
    final m = e.math;
    _V each(double Function(double) f) =>
        _V([for (final x in v[0].lanes) f(x)]);
    _V pair(double Function(double, double) f) {
      final n = v[0].length > v[1].length ? v[0].length : v[1].length;
      return _V([for (var i = 0; i < n; i++) f(v[0][i], v[1][i])]);
    }

    return switch (name) {
      'vec2' || 'vec3' || 'vec4' => _construct(v, int.parse(name.substring(3))),
      'uintBitsToFloat' => v[0],
      'abs' => each((x) => ucrt.f32FromBits(ucrt.f32Bits(x) & 0x7fffffff)),
      'sqrt' => each(_sqrt),
      // The interpreter's saturate takes below zero and NaNs to 0 and from 1
      // to 1.
      'clamp' => each((x) {
        final lo = x >= 0 ? x : 0.0;
        return _r(lo - 1) >= 0 ? 1.0 : lo;
      }),
      'length' => _V([_sqrt(_dot(v[0], v[0]))]),
      'dot' => _V([_dot(v[0], v[1])]),
      'inversesqrt' => each((x) => _div(1, _sqrt(x))),
      'sin' => each(m.sin),
      'cos' => each(m.cos),
      'tan' => each(m.tan),
      'asin' => each(m.asin),
      'acos' => each(m.acos),
      'atan' when v.length == 2 => pair(m.atan2),
      'atan' => each(m.atan),
      'floor' => each(
        (x) => ucrt.f32FromBits(_round(ucrt.f32Bits(x), up: false)),
      ),
      'ceil' => each(
        (x) => ucrt.f32FromBits(_round(ucrt.f32Bits(x), up: true)),
      ),
      // `t - trunc(t)` is the interpreter's fraction ([_Fraction]).
      'trunc' => each((x) => _r(x.truncateToDouble())),
      // The interpreter's choice by the difference's sign. min takes the
      // second where the first less the second is at least 0.
      'min' => pair((t, u) => _sub(t, u) >= 0 ? u : t),
      'max' => pair((t, u) => _sub(t, u) >= 0 ? t : u),
      'pow' => pair((t, u) => t > 0 ? m.pow(t, u) : 0.0),
      'greaterThan' => pair((t, u) => t > u ? 1.0 : 0.0),
      // mix(a, b, greaterThan(..)) takes b where the test holds.
      'mix' => _V([
        for (var i = 0; i < 4; i++) v[2][i] != 0 ? v[1][i] : v[0][i],
      ]),
      _ => throw FormatException('a function $name'),
    };
  }
}

/// `t - trunc(t)`, the fraction of `modff`.
final class _Fraction extends _Expr {
  _Fraction(this.of);
  final _Expr of;
  @override
  _V eval(_Env e) => _V([for (final x in of.eval(e).lanes) e.math.fraction(x)]);
}

/// The interpreter's dot product, the first two lanes' products, then the
/// third's and the fourth's.
double _dot(_V a, _V b) {
  var d = _add(_mul(a[1], b[1]), _mul(a[0], b[0]));
  if (a.length > 2 || b.length > 2) d = _add(d, _mul(a[2], b[2]));
  if (a.length > 3 || b.length > 3) d = _add(d, _mul(a[3], b[3]));
  return d;
}

_V _construct(List<_V> args, int n) {
  if (args.length == 1 && args[0].length == 1) {
    return _V(List.filled(n, args[0][0]));
  }
  final out = [for (final a in args) ...a.lanes];
  if (out.length != n) throw FormatException('vec$n of ${out.length}');
  return _V(out);
}

/// A recursive descent over the forms that `preShaderGlsl` and `laneGlsl`
/// print.
final class _Parser {
  _Parser(String text)
    : _tokens = [
        for (final m in _token.allMatches(text))
          if (m[0]!.trim().isNotEmpty) m[0]!,
      ];
  static final _token = RegExp(
    r'0x[0-9a-fA-F]+u|\d+\.?\d*(?:e[-+]?\d+)?|[A-Za-z_][\w]*(?:\.[A-Za-z_]\w*)?|>=|<=|==|!=|\S',
  );
  final List<String> _tokens;
  var _at = 0;

  String get _peek => _at < _tokens.length ? _tokens[_at] : '';
  String _next() => _tokens[_at++];
  void _expect(String t) {
    if (_next() != t) throw FormatException('expected $t');
  }

  _Expr parse() {
    final e = _select();
    if (_at != _tokens.length) throw FormatException('left over: $_peek');
    return e;
  }

  _Expr _select() {
    final test = _compare();
    if (_peek != '?') return test;
    _next();
    final a = _select();
    _expect(':');
    return _Select(test, a, _select());
  }

  _Expr _compare() {
    final a = _sum();
    if (!_compareOps.contains(_peek)) return a;
    return _Binary(_next(), a, _sum());
  }

  static const _compareOps = {'>', '>=', '<', '<=', '==', '!='};

  _Expr _sum() {
    var a = _product();
    while (_peek == '+' || _peek == '-') {
      final op = _next();
      final b = _product();
      a = op == '-' && b is _Call && b.name == 'trunc'
          ? _Fraction(a)
          : _Binary(op, a, b);
    }
    return a;
  }

  _Expr _product() {
    var a = _unary();
    while (_peek == '*' || _peek == '/') {
      a = _Binary(_next(), a, _unary());
    }
    return a;
  }

  _Expr _unary() {
    if (_peek == '-') {
      _next();
      return _Unary(_unary());
    }
    return _postfix(_primary());
  }

  _Expr _postfix(_Expr e) {
    while (_peek == '.') {
      _next();
      e = _Swizzle(e, _lanes(_next()));
    }
    return e;
  }

  _Expr _primary() {
    final t = _next();
    if (t == '(') {
      final e = _select();
      _expect(')');
      return e;
    }
    if (t.startsWith('0x')) {
      return _Num(
        ucrt.f32FromBits(int.parse(t.substring(2, t.length - 1), radix: 16)),
      );
    }
    if (RegExp(r'^\d').hasMatch(t)) return _Num(_r(double.parse(t)));
    if (_peek == '(') {
      _next();
      final args = <_Expr>[];
      if (_peek != ')') {
        args.add(_select());
        while (_peek == ',') {
          _next();
          args.add(_select());
        }
      }
      _expect(')');
      return _Call(t, args);
    }
    // `name.xyz` is a member's lanes and `Object.sObjectMaterialTime` a
    // name.
    final dot = t.indexOf('.');
    if (dot > 0 && !t.startsWith('Object.')) {
      return _Swizzle(_Name(t.substring(0, dot)), _lanes(t.substring(dot + 1)));
    }
    return _Name(t);
  }

  static List<int> _lanes(String s) => [
    for (final c in s.split('')) 'xyzw'.indexOf(c),
  ];
}
