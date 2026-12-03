/// A generated surface's expressions as scalar trees, one per component.
///
/// The surfaces that `generateSurface` prints are plain GLSL expressions over
/// texture reads (`TEX(n), uv)`), material rows (`MATERIAL_BASE(i)`,
/// `MATERIAL_MAIN(i)`), pre-shader values (`preN`) and the surface's inputs.
/// [SurfaceLanes] parses them back and splits every vector into its
/// components, which [standardFields] matches against the standard surface.
library;

/// A scalar expression. Two nodes are equal when their [key]s are.
sealed class Lane {
  const Lane(this.key);
  final String key;
  @override
  bool operator ==(Object other) => other is Lane && other.key == key;
  @override
  int get hashCode => key.hashCode;
  @override
  String toString() => key;
}

/// A number.
final class LaneNum extends Lane {
  LaneNum(this.value) : super('$value');
  final double value;
}

/// A component of a named input. [name] is `B` or `M` for the Base or Main
/// material rows with [component] as the scalar offset, `preN` for a
/// pre-shader value and else the GLSL name, such as `s.uv0` or
/// `Object.sObjectAlpha`. A scalar input has the component -1.
final class LaneLeaf extends Lane {
  LaneLeaf(this.name, this.component) : super('$name.$component');
  final String name;
  final int component;
}

/// A component of a material texture's read at [uv].
final class LaneTex extends Lane {
  LaneTex(this.input, this.uv, this.component)
    : super('TEX$input(${uv[0].key},${uv[1].key}).$component');
  final int input;
  final List<Lane> uv;
  final int component;
}

/// An operator over [args]. [op] is `+`, `-`, `*` or `/`, a comparison, a
/// function such as `clamp`, `neg` for a negation or `?:` for a selection
/// with the test first.
final class LaneOp extends Lane {
  LaneOp(this.op, this.args)
    : super('$op(${args.map((a) => a.key).join(',')})');
  final String op;
  final List<Lane> args;
}

/// Tests that [n] reads only material rows, pre-shader values and numbers,
/// which are the same for every pixel of a material.
bool isMaterialConstant(Lane n) => switch (n) {
  LaneNum() => true,
  LaneLeaf(:final name) => name == 'B' || name == 'M' || name.startsWith('pre'),
  LaneTex() => false,
  LaneOp(:final args) => args.every(isMaterialConstant),
};

/// Tests that [n] reads only the material's constants and the texture
/// coordinates `s.uv0` and `s.uv1`.
bool isUvExpression(Lane n) => switch (n) {
  LaneLeaf(:final name) when name == 's.uv0' || name == 's.uv1' => true,
  LaneOp(:final args) => args.every(isUvExpression),
  _ => isMaterialConstant(n),
};

/// The terms of a sum, in order.
List<Lane> laneTerms(Lane n) => n is LaneOp && n.op == '+'
    ? [...laneTerms(n.args[0]), ...laneTerms(n.args[1])]
    : [n];

/// The factors of a product, in order.
List<Lane> laneFactors(Lane n) => n is LaneOp && n.op == '*'
    ? [...laneFactors(n.args[0]), ...laneFactors(n.args[1])]
    : [n];

/// The product of [factors], left to right, or null for none.
Lane? laneProduct(Iterable<Lane> factors) {
  Lane? out;
  for (final f in factors) {
    out = out == null ? f : LaneOp('*', [out, f]);
  }
  return out;
}

/// Prints [n] as GLSL over the names of a Mesh body.
String laneGlsl(Lane n) => switch (n) {
  LaneNum(:final value) => _number(value),
  LaneLeaf(:final name, :final component) => switch (name) {
    'B' => 'MATERIAL_BASE(${component ~/ 4}).${_xyzw[component % 4]}',
    'M' => 'MATERIAL_MAIN(${component ~/ 4}).${_xyzw[component % 4]}',
    _ when component < 0 => name,
    _ => '$name.${_xyzw[component]}',
  },
  LaneTex(:final input, :final uv, :final component) =>
    'TEX($input), ${laneUvGlsl(uv)}).${_xyzw[component]}',
  LaneOp(:final op, :final args) => switch (op) {
    'neg' => '-(${laneGlsl(args[0])})',
    '?:' =>
      '(${laneGlsl(args[0])} ? ${laneGlsl(args[1])} : '
          '${laneGlsl(args[2])})',
    '+' ||
    '-' ||
    '*' ||
    '/' ||
    '>=' ||
    '>' ||
    '<=' ||
    '<' ||
    '==' => '(${laneGlsl(args[0])} $op ${laneGlsl(args[1])})',
    _ => '$op(${args.map(laneGlsl).join(', ')})',
  },
};

/// Prints texture coordinates as GLSL, a UV set by its name or else a `vec2`.
String laneUvGlsl(List<Lane> uv) {
  for (final set in const ['s.uv0', 's.uv1', 's.sphere']) {
    if (uv[0] == LaneLeaf(set, 0) && uv[1] == LaneLeaf(set, 1)) return set;
  }
  return 'vec2(${laneGlsl(uv[0])}, ${laneGlsl(uv[1])})';
}

/// Prints the components [lanes] as GLSL, a scalar or a vector.
String lanesGlsl(List<Lane> lanes) {
  if (lanes.length == 1) return laneGlsl(lanes.single);
  if (lanes.every((l) => l == lanes.first)) {
    return 'vec${lanes.length}(${laneGlsl(lanes.first)})';
  }
  return 'vec${lanes.length}(${lanes.map(laneGlsl).join(', ')})';
}

const _xyzw = 'xyzw';

/// The vector inputs of a surface with their widths. Other members are
/// scalars.
const _vectors = {
  's.uv0': 2,
  's.uv1': 2,
  's.sphere': 2,
  's.color': 4,
  's.vertexData': 4,
  's.position': 3,
  's.vertexNormal': 3,
  's.tangent': 4,
  's.normal': 3,
  'Camera.sCameraPosition': 3,
};

String _number(double v) {
  final t = v.toString();
  return t.contains('.') || t.contains('e') ? t : '$t.0';
}

/// Fails a parse.
class LaneError implements Exception {
  LaneError(this.why);
  final String why;
  @override
  String toString() => why;
}

/// The statements of a surface as component trees. These are its
/// temporaries, its outputs, its discards and the normal it returns.
class SurfaceLanes {
  SurfaceLanes._();

  /// Parses the material part of a Mesh body, which holds the `SURFACE_`
  /// defines, an optional `surfaceNormal` and `surface`. Throws [LaneError]
  /// on a statement the generator does not print.
  factory SurfaceLanes.parse(String part) {
    final s = SurfaceLanes._();
    String? function;
    for (final raw in part.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#define SURFACE_')) {
        s.flags.add(line.substring('#define '.length).split(' ').first);
        continue;
      }
      if (line.startsWith('#')) {
        // A sheen's colour, kept to the forms with its lobe power.
        if (line == '#ifdef LOBE_POWER') s.lobeGuarded = true;
        continue;
      }
      if (line.startsWith('vec3 surfaceNormal(')) {
        function = 'normal';
        s._temps.clear();
        continue;
      }
      if (line.startsWith('void surface(')) {
        function = 'surface';
        s._temps.clear();
        continue;
      }
      if (line == '}') {
        function = null;
        continue;
      }
      if (function == null) throw LaneError('statement outside a function');
      final temp = RegExp(r'^float (t\d+) = (.*);$').firstMatch(line);
      final out = RegExp(r'^o\.(\w+) = (.*);$').firstMatch(line);
      final clip = RegExp(r'^if (.*) discard;$').firstMatch(line);
      final ret = RegExp(r'^return (.*);$').firstMatch(line);
      if (temp != null) {
        s._temps[temp[1]!] = s._lanes(temp[2]!).single;
      } else if (out != null && function == 'surface') {
        s.outputs[out[1]!] = s._lanes(out[2]!);
      } else if (clip != null && function == 'surface') {
        s.discards.add(s._lanes(clip[1]!).single);
      } else if (ret != null && function == 'normal') {
        s.normal = s._lanes(ret[1]!);
      } else {
        throw LaneError('statement: $line');
      }
    }
    return s;
  }

  /// The `SURFACE_` defines.
  final flags = <String>{};

  /// Each output `o.<name>` as its components.
  final outputs = <String, List<Lane>>{};

  /// The tests that discard a pixel.
  final discards = <Lane>[];

  /// The tangent-space normal that `surfaceNormal` returns.
  List<Lane>? normal;

  /// True when the specular colour is kept to the forms with a lobe power.
  bool lobeGuarded = false;

  final _temps = <String, Lane>{};

  List<Lane> _lanes(String text) {
    final p = _Parser(
      text.replaceAllMapped(RegExp(r'TEX\((\d+)\), '), (m) => 'TEX(${m[1]}, '),
      _temps,
    );
    final v = p.expression();
    if (!p.done) throw LaneError('trailing text in $text');
    return v;
  }
}

/// A recursive descent over the generator's GLSL, vectors as lane lists.
class _Parser {
  _Parser(this.text, this.temps);
  final String text;
  final Map<String, Lane> temps;
  var _at = 0;

  bool get done {
    _skip();
    return _at >= text.length;
  }

  void _skip() {
    while (_at < text.length && text[_at] == ' ') {
      _at++;
    }
  }

  bool _eat(String s) {
    _skip();
    if (text.startsWith(s, _at)) {
      _at += s.length;
      return true;
    }
    return false;
  }

  void _need(String s) {
    if (!_eat(s)) throw LaneError('expected $s at $_at in $text');
  }

  List<Lane> expression() {
    final test = _comparison();
    if (!_eat('?')) return test;
    final a = expression();
    _need(':');
    final b = expression();
    return _zip([test, a, b], (x) => LaneOp('?:', x));
  }

  List<Lane> _comparison() {
    final a = _sum();
    for (final op in const ['>=', '<=', '==', '>', '<']) {
      if (_eat(op)) return _zip([a, _sum()], (x) => LaneOp(op, x));
    }
    return a;
  }

  List<Lane> _sum() {
    var a = _product();
    while (true) {
      if (_eat('+')) {
        a = _zip([a, _product()], (x) => LaneOp('+', x));
      } else if (_peekMinus()) {
        _need('-');
        a = _zip([a, _product()], (x) => LaneOp('-', x));
      } else {
        return a;
      }
    }
  }

  bool _peekMinus() {
    _skip();
    return _at < text.length && text[_at] == '-';
  }

  List<Lane> _product() {
    var a = _unary();
    while (true) {
      if (_eat('*')) {
        a = _zip([a, _unary()], (x) => LaneOp('*', x));
      } else if (_eat('/')) {
        a = _zip([a, _unary()], (x) => LaneOp('/', x));
      } else {
        return a;
      }
    }
  }

  List<Lane> _unary() {
    if (_eat('-')) {
      return [
        for (final l in _unary()) LaneOp('neg', [l]),
      ];
    }
    return _postfix(_primary());
  }

  List<Lane> _postfix(List<Lane> v) {
    while (_eat('.')) {
      final m = RegExp(r'[xyzw]+').matchAsPrefix(text, _at);
      if (m == null) throw LaneError('swizzle at $_at in $text');
      _at = m.end;
      v = [for (final c in m[0]!.split('')) v[_xyzw.indexOf(c)]];
    }
    return v;
  }

  List<Lane> _primary() {
    _skip();
    final number = RegExp(r'\d+(\.\d*)?(e[-+]?\d+)?').matchAsPrefix(text, _at);
    if (number != null) {
      _at = number.end;
      return [LaneNum(double.parse(number[0]!))];
    }
    if (_eat('(')) {
      final v = expression();
      _need(')');
      return v;
    }
    final id = RegExp(r'[A-Za-z_]\w*').matchAsPrefix(text, _at);
    if (id == null) throw LaneError('expression at $_at in $text');
    _at = id.end;
    final name = id[0]!;
    if (_eat('(')) return _call(name);
    if (temps[name] case final t?) return [t];
    if (RegExp(r'^pre\d+$').hasMatch(name)) {
      return [for (var c = 0; c < 4; c++) LaneLeaf(name, c)];
    }
    // A member of a block or of the surface's input takes the next name.
    if (name == 's' ||
        name == 'Object' ||
        name == 'Camera' ||
        name == 'Scene') {
      _need('.');
      final member = RegExp(r'\w+').matchAsPrefix(text, _at)!;
      _at = member.end;
      final full = '$name.${member[0]}';
      final width = _vectors[full];
      if (width == null) return [LaneLeaf(full, -1)];
      return [for (var c = 0; c < width; c++) LaneLeaf(full, c)];
    }
    throw LaneError('name $name');
  }

  List<Lane> _call(String name) {
    final args = <List<Lane>>[];
    if (!_eat(')')) {
      do {
        args.add(expression());
      } while (_eat(','));
      _need(')');
    }
    switch (name) {
      case 'TEX':
        final input = (args[0].single as LaneNum).value.toInt();
        final uv = args[1];
        return [
          for (var c = 0; c < 4; c++) LaneTex(input, [uv[0], uv[1]], c),
        ];
      case 'MATERIAL_BASE' || 'MATERIAL_MAIN':
        final row = (args[0].single as LaneNum).value.toInt();
        final b = name == 'MATERIAL_BASE' ? 'B' : 'M';
        return [for (var c = 0; c < 4; c++) LaneLeaf(b, row * 4 + c)];
      case 'vec2' || 'vec3' || 'vec4':
        final n = int.parse(name.substring(3));
        if (args.length == 1 && args.single.length == 1) {
          return List.filled(n, args.single.single);
        }
        final flat = [for (final a in args) ...a];
        if (flat.length < n) throw LaneError('short $name');
        return flat.sublist(0, n);
      default:
        return _zip(args, (x) => LaneOp(name, x));
    }
  }

  /// Applies [f] per component, a one-component operand broadcast.
  static List<Lane> _zip(List<List<Lane>> args, Lane Function(List<Lane>) f) {
    final n = args.fold(1, (m, a) => a.length > m ? a.length : m);
    return [
      for (var c = 0; c < n; c++)
        f([for (final a in args) a.length == 1 ? a.single : a[c]]),
    ];
  }
}
