import 'dart:typed_data';

/// A material's `surface()` from its translated Mesh pixel shader.
///
/// The shader runs symbolically, each register component a tree, and anything
/// fed by the framework's lighting is opaque. The colour before fog is then
/// light × albedo + emissive (+ specular light × specular colour), and the
/// trees of what is left print as GLSL
/// (docs/superpowers/specs/2026-11-07-s2-native-graphics-design.md).
///
/// [translated] is the shader at a key without control flow around the
/// material: ALLOW_HBAO with Enlighten when the material has it. Returns null
/// when the material doesn't fit, and it keeps its translation.
String? generateSurface(String translated) {
  try {
    return _generate(translated, false);
  } on SurfaceMismatch {
    // Most surfaces read textures and constants; a view-dependent one is
    // retried with the view's inputs as its own.
    try {
      return _generate(translated, true);
    } on SurfaceMismatch {
      return null;
    }
  }
}

/// What kept a shader from fitting the surface shape.
class SurfaceMismatch implements Exception {
  SurfaceMismatch(this.why);
  final String why;
  @override
  String toString() => why;
}

const _xyzw = 'xyzw';

/// What a view-dependent surface may read, and how many of its components.
const _view = {
  'TEXCOORD6': ('s.position', 3),
  'TEXCOORD5': ('s.vertexNormal', 3),
  'TEXCOORD3': ('s.tangent', 4),
};

const _roles = {
  'BufferMaterialBase': 'MATERIAL_BASE',
  'BufferMaterialMain': 'MATERIAL_MAIN',
  'BufferObject': 'OBJECT',
};

const _functions = {
  'fma', 'dxSat', 'dxMax', 'dxMin', 'floor', 'fract', 'abs', 'sqrt', //
  'inversesqrt', 'exp2', 'log2', 'sin', 'cos',
};

// The values a register component can hold.
sealed class _Node {
  const _Node();
}

class _Fw extends _Node {
  const _Fw();
}

class _Num extends _Node {
  const _Num(this.value);
  final double value;
}

class _Leaf extends _Node {
  const _Leaf(this.base, this.component);
  final String base;
  final int component;
}

class _Neg extends _Node {
  const _Neg(this.a);
  final _Node a;
}

class _Bin extends _Node {
  const _Bin(this.op, this.a, this.b);
  final String op;
  final _Node a, b;
}

class _Cmp extends _Node {
  const _Cmp(this.op, this.a, this.b);
  final String op;
  final _Node a, b;
}

class _Select extends _Node {
  const _Select(this.test, this.a, this.b);
  final _Node test, a, b;
}

class _Call extends _Node {
  const _Call(this.name, this.args);
  final String name;
  final List<_Node> args;
}

class _Tex extends _Node {
  const _Tex(this.input, this.uv, this.component);
  final int input, component;
  final List<_Node> uv;
}

const _fw = _Fw();
const _zero = _Num(0);

bool _same(_Node a, _Node b) {
  if (identical(a, b)) return true;
  return switch ((a, b)) {
    (_Fw(), _Fw()) => true,
    (final _Num x, final _Num y) => x.value == y.value,
    (final _Leaf x, final _Leaf y) =>
      x.base == y.base && x.component == y.component,
    (final _Neg x, final _Neg y) => _same(x.a, y.a),
    (final _Bin x, final _Bin y) =>
      x.op == y.op && _same(x.a, y.a) && _same(x.b, y.b),
    (final _Cmp x, final _Cmp y) =>
      x.op == y.op && _same(x.a, y.a) && _same(x.b, y.b),
    (final _Select x, final _Select y) =>
      _same(x.test, y.test) && _same(x.a, y.a) && _same(x.b, y.b),
    (final _Call x, final _Call y) =>
      x.name == y.name && _sameList(x.args, y.args),
    (final _Tex x, final _Tex y) =>
      x.input == y.input && x.component == y.component && _sameList(x.uv, y.uv),
    _ => false,
  };
}

bool _sameList(List<_Node> a, List<_Node> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_same(a[i], b[i])) return false;
  }
  return true;
}

// Expressions as the translator writes them.
sealed class _Expr {
  const _Expr();
}

class _ENum extends _Expr {
  const _ENum(this.value);
  final double value;
}

class _EId extends _Expr {
  const _EId(this.name);
  final String name;
}

class _ENeg extends _Expr {
  const _ENeg(this.a);
  final _Expr a;
}

class _EBin extends _Expr {
  const _EBin(this.op, this.a, this.b);
  final String op;
  final _Expr a, b;
}

class _ECmp extends _Expr {
  const _ECmp(this.op, this.a, this.b);
  final String op;
  final _Expr a, b;
}

class _ESelect extends _Expr {
  const _ESelect(this.test, this.a, this.b);
  final _Expr test, a, b;
}

class _ESwizzle extends _Expr {
  const _ESwizzle(this.base, this.swizzle);
  final _Expr base;
  final String swizzle;
}

class _EIndex extends _Expr {
  const _EIndex(this.base, this.index);
  final _Expr base, index;
}

class _ECall extends _Expr {
  const _ECall(this.name, this.args);
  final String name;
  final List<_Expr> args;
}

final _token = RegExp(
  r'\s*(0x[0-9a-fA-F]+u?|\d+(?:\.\d*)?[eE][-+]?\d+|\d+\.\d*|\d+u?|'
  r'[A-Za-z_]\w*|==|!=|<=|>=|&&|\|\||[-+*/()<>,.\[\]?:!&|^~])',
);

List<String> _tokens(String s) {
  final out = <String>[];
  var i = 0;
  while (i < s.length) {
    final m = _token.matchAsPrefix(s, i);
    if (m == null) {
      if (s.substring(i).trim().isEmpty) break;
      throw SurfaceMismatch('token');
    }
    out.add(m[1]!);
    i = m.end;
  }
  return out;
}

class _Parser {
  _Parser(this.t);
  final List<String> t;
  int i = 0;

  String? get peek => i < t.length ? t[i] : null;

  String eat([String? want]) {
    final v = peek;
    if (v == null || (want != null && v != want)) {
      throw SurfaceMismatch('want $want got $v');
    }
    i++;
    return v;
  }

  _Expr expr() {
    final c = compare();
    if (peek != '?') return c;
    eat();
    final a = expr();
    eat(':');
    return _ESelect(c, a, expr());
  }

  _Expr compare() {
    var a = add();
    while (const {'==', '!=', '<', '>', '<=', '>='}.contains(peek)) {
      final o = eat();
      a = _ECmp(o, a, add());
    }
    return a;
  }

  _Expr add() {
    var a = mul();
    while (peek == '+' || peek == '-') {
      final o = eat();
      a = _EBin(o, a, mul());
    }
    return a;
  }

  _Expr mul() {
    var a = unary();
    while (peek == '*' || peek == '/') {
      final o = eat();
      a = _EBin(o, a, unary());
    }
    return a;
  }

  _Expr unary() {
    if (peek != '-') return postfix();
    eat();
    return _ENeg(unary());
  }

  _Expr postfix() {
    var a = primary();
    while (peek == '.' || peek == '[') {
      if (eat() == '.') {
        a = _ESwizzle(a, eat());
      } else {
        final i = expr();
        eat(']');
        a = _EIndex(a, i);
      }
    }
    return a;
  }

  _Expr primary() {
    final v = eat();
    if (v == '(') {
      final a = expr();
      eat(')');
      return a;
    }
    if (RegExp(r'^\d').hasMatch(v)) {
      if (v.startsWith('0x')) {
        final bits = int.parse(v.replaceAll('u', '').substring(2), radix: 16);
        final b = ByteData(4)..setUint32(0, bits);
        return _ENum(b.getFloat32(0));
      }
      return _ENum(double.parse(v.replaceAll('u', '')));
    }
    if (peek != '(') return _EId(v);
    eat();
    final args = <_Expr>[];
    while (peek != ')') {
      args.add(expr());
      if (peek == ',') eat();
    }
    eat(')');
    return _ECall(v, args);
  }
}

int _channel(String c) {
  final i = _xyzw.indexOf(c);
  if (i < 0) throw SurfaceMismatch('swizzle $c');
  return i;
}

class _Run {
  _Run(this.text, this.view) {
    for (final m in RegExp(
      r'uniform (\w+) \{[^}]*\} (cb\d+);',
    ).allMatches(text)) {
      buffers[m[2]!] = m[1]!;
    }
    for (final m in RegExp(r'in vec4 psi(\d+); // (\w+)\(').allMatches(text)) {
      varyings['v${m[1]}'] = m[2]!;
    }
  }

  final String text;
  final bool view;
  final buffers = <String, String>{};
  final varyings = <String, String>{};
  final registers = <(String, int), _Node>{};
  final clip = <_Node>[];
  List<_Node>? colour, normal;
  _Node? gloss;

  _Node get(String name, int c) {
    if (RegExp(r'^v\d+$').hasMatch(name)) {
      final semantic = varyings[name];
      if (semantic == 'TEXCOORD0') {
        return c < 2 ? _Leaf('s.uv0', c) : _Leaf('s.uv1', c - 2);
      }
      if (semantic == 'COLOR0' && c == 3) return const _Leaf('s.color', 3);
      final v = _view[semantic];
      if (view && v != null && c < v.$2) return _Leaf(v.$1, c);
      return _fw;
    }
    return registers[(name, c)] ?? _zero;
  }

  _Node eval(_Expr n, int i) {
    switch (n) {
      case _ENum():
        return _Num(n.value);
      case _ENeg():
        final a = eval(n.a, i);
        return a is _Fw ? _fw : _Neg(a);
      case _EBin():
        return _Bin(n.op, eval(n.a, i), eval(n.b, i));
      case _ECmp():
        return _Cmp(n.op, eval(n.a, i), eval(n.b, i));
      case _ESelect():
        return _Select(eval(n.test, i), eval(n.a, i), eval(n.b, i));
      case _ESwizzle():
        final sw = n.swizzle;
        final c = _channel(sw[sw.length > 1 ? i : 0]);
        final b = n.base;
        if (b is _EId) return get(b.name, c);
        if (b is _EIndex) return buffer(b, c);
        if (b is _ECall && b.name == 'texture') return texture(b, c);
        return eval(b, c);
      case _ECall():
        final a = n.args;
        switch (n.name) {
          case 'floatBitsToUint' || 'uintBitsToFloat':
            return eval(a[0], i);
          case 'vec2' || 'vec3' || 'vec4' || 'uvec2' || 'uvec3' || 'uvec4':
            return eval(a[a.length > 1 ? i : 0], 0);
          case 'texture':
            return texture(n, i);
        }
        if (_functions.contains(n.name)) {
          return _Call(n.name, [for (final x in a) eval(x, i)]);
        }
        return _fw;
      case _EId() || _EIndex():
        return _fw;
    }
  }

  /// `cbN.data[row]`, component [c].
  _Node buffer(_EIndex b, int c) {
    final base = b.base, index = b.index;
    if (base is! _ESwizzle || base.base is! _EId || index is! _ENum) {
      throw SurfaceMismatch('indexed buffer');
    }
    final name = buffers[(base.base as _EId).name];
    final row = index.value.toInt();
    final role = _roles[name];
    if (role != null) return _Leaf('$role($row)', c);
    if (name == 'BufferScene' && row == 24) return _Leaf('SCENE(24)', c);
    if (name == 'BufferCamera') {
      if (row == 6 && c == 1) return _Leaf('CAMERA(6)', c);
      if (view && row == 8) return _Leaf('CAMERA(8)', c);
    }
    return _fw;
  }

  _Node texture(_ECall n, int c) {
    final sampler = n.args[0];
    if (sampler is! _ECall || sampler.args[0] is! _EId) return _fw;
    final m = RegExp(
      r'^Sampler_sMaterialInput(\d+)$',
    ).firstMatch((sampler.args[0] as _EId).name);
    if (m == null) return _fw;
    return _Tex(int.parse(m[1]!), [eval(n.args[1], 0), eval(n.args[1], 1)], c);
  }

  void run() {
    final body = text
        .substring(
          text.indexOf('void shaderMain() {'),
          text.indexOf('void main() {'),
        )
        .split('\n')
        .skip(1);
    final light = buffers.entries
        .where((e) => e.value == 'BufferLightEnv')
        .map((e) => e.key)
        .firstOrNull;
    final fog = '(-uintBitsToFloat($light.data[5].xyz))';
    var depth = 0;
    final discards = RegExp(r'^if \((r\d+)\.([xyzw]) != 0u\) discard;$');
    final statement = RegExp(r'^(\w+)\.([xyzw]+) = (.*);$');
    final mapped = RegExp(
      r'^floatBitsToUint\(fma\(uintBitsToFloat\((\w+)\.([xyzw]{3})\), '
      r'vec3\(2\.0, 2\.0, 2\.0\), vec3\(-1\.0, -1\.0, -1\.0\)\)\)$',
    );
    final glossy = RegExp(
      r'fma\(uintBitsToFloat\((\w+)\.([xyzw])+\), '
      r'vec3\(1\.0416666, 0\.475, 0\.018229166\)',
    );
    for (final line in body) {
      final l = line.trim();
      if (l.startsWith('}')) depth--;
      if (l.endsWith('{')) depth++;
      final c = discards.firstMatch(l);
      if (c != null && depth == 0) clip.add(get(c[1]!, _channel(c[2]!)));
      final m = statement.firstMatch(l);
      if (m == null) continue;
      final d = m[1]!, mask = m[2]!, e = m[3]!;
      final n = mapped.firstMatch(e);
      if (n != null && normal == null) {
        final read = [
          for (final ch in n[2]!.split('')) get(n[1]!, _channel(ch)),
        ];
        if (read.every((x) => x is _Tex)) normal = read;
      }
      final q = glossy.firstMatch(e);
      if (q != null && gloss == null) gloss = get(q[1]!, _channel(q[2]!));
      if (colour == null && light != null && e.contains(fog)) {
        // Fog's first step is often fused into the combine; with it zeroed
        // the statement is the colour before fog.
        final t = _Parser(
          _tokens(e.replaceAll(fog, 'vec3(0.0, 0.0, 0.0)')),
        ).expr();
        colour = [for (var i = 0; i < 3; i++) eval(t, i)];
      }
      List<_Node> values;
      try {
        final tree = _Parser(_tokens(e)).expr();
        values = [for (var i = 0; i < mask.length; i++) eval(tree, i)];
      } on SurfaceMismatch {
        values = List.filled(mask.length, _fw);
      } on RangeError {
        values = List.filled(mask.length, _fw);
      } on FormatException {
        values = List.filled(mask.length, _fw);
      }
      for (var i = 0; i < mask.length; i++) {
        registers[(d, _channel(mask[i]))] = depth > 0 ? _fw : values[i];
      }
    }
  }

  bool get normalises {
    final v = varyings.entries
        .where((e) => e.value == 'TEXCOORD5')
        .map((e) => e.key)
        .firstOrNull;
    return v != null &&
        text.contains('uintBitsToFloat($v.z), uintBitsToFloat($v.z)');
  }
}

final _fwMemo = Map<_Node, bool>.identity();

bool _isFw(_Node n) => _fwMemo[n] ??= switch (n) {
  _Fw() => true,
  _Num() || _Leaf() => false,
  _Neg(:final a) => _isFw(a),
  _Bin(:final a, :final b) => _isFw(a) || _isFw(b),
  _Cmp(:final a, :final b) => _isFw(a) || _isFw(b),
  _Select(:final test, :final a, :final b) =>
    _isFw(test) || _isFw(a) || _isFw(b),
  _Call(:final args) => args.any(_isFw),
  // A framework UV is the sphere map's.
  _Tex() => false,
};

/// light × albedo + emissive: (albedo, emissive or null).
(_Node, _Node?) _split(_Node n) {
  if (n is _Call && n.name == 'fma') {
    final [a, b, c0] = n.args;
    final c = _same(c0, _zero) ? null : c0;
    if (!_isFw(a) && !_isFw(b) && c != null && _isFw(c)) {
      // An emissive term wrapped around the lit colour.
      final (albedo, e) = _split(c);
      final m = _Bin('*', a, b);
      return (albedo, e == null ? m : _Bin('+', e, m));
    }
    if (_isFw(a) && !_isFw(b)) return (b, c);
    if (_isFw(b) && !_isFw(a)) return (a, c);
    throw SurfaceMismatch('fma shape');
  }
  if (n is _Bin && n.op == '*') {
    if (_isFw(n.a) && !_isFw(n.b)) return (n.b, null);
    if (_isFw(n.b) && !_isFw(n.a)) return (n.a, null);
  }
  if (n is _Bin && n.op == '+') {
    if (_same(n.b, _zero)) return _split(n.a);
    if (!_isFw(n.b)) {
      final (a, e) = _split(n.a);
      return (a, e == null ? n.b : _Bin('+', e, n.b));
    }
    if (!_isFw(n.a)) {
      final (a, e) = _split(n.b);
      return (a, e == null ? n.a : _Bin('+', e, n.a));
    }
  }
  throw SurfaceMismatch('colour shape');
}

List<_Node> _factors(_Node n) =>
    n is _Bin && n.op == '*' ? [..._factors(n.a), ..._factors(n.b)] : [n];

/// Baked specular light times the material's colour, plus emissive:
/// (colour, emissive).
(_Node, _Node?) _specular(_Node n) {
  if (n is _Bin && n.op == '+') {
    final (a, b) = _isFw(n.a) ? (n.b, n.a) : (n.a, n.b);
    if (!_isFw(a)) return (_specular(b).$1, a);
  }
  final f = _factors(n);
  if (f.where(_isFw).length != 1) throw SurfaceMismatch('specular shape');
  final rest = f.where((x) => !_isFw(x)).toList();
  var k = 1.0;
  for (final x in rest.whereType<_Num>()) {
    k *= x.value;
  }
  final colours = rest.where((x) => x is! _Num).toList();
  if (colours.isEmpty) return (_Num(k), null);
  var c = colours.first;
  for (final x in colours.skip(1)) {
    c = _Bin('*', c, x);
  }
  return (_Bin('*', c, _Num(k)), null);
}

_Node _untint(_Node n) {
  bool tint(_Node x) => x is _Leaf && x.base == 'OBJECT(8)';
  if (n is _Bin && n.op == '*') {
    if (tint(n.b)) return n.a;
    if (tint(n.a)) return n.b;
  }
  throw SurfaceMismatch('no object tint');
}

/// The colour with the zero that stood in for fog's first step taken out.
_Node _withoutFog(_Node n) {
  if (n is _Bin && n.op == '+' && _same(n.b, _zero)) return n.a;
  if (n is _Call && n.name == 'fma' && _same(n.args[2], _zero)) {
    return _Bin('*', n.args[0], n.args[1]);
  }
  return n;
}

String _number(double v) => v.toString();

String _channels(Iterable<int> c) {
  final s = c.map((i) => _xyzw[i]).join();
  return s.split('').toSet().length == 1 ? s[0] : s;
}

/// A vec3 value: identical components print as one scalar.
String _vec(List<_Node> ns, Set<String> used) {
  final t = _text(ns, used);
  return ns.every((x) => _same(x, ns[0])) ? 'vec3($t)' : t;
}

/// One GLSL expression for parallel component trees.
String _text(List<_Node> ns, Set<String> used) {
  final n = ns.first;
  final same = ns.every((x) => x.runtimeType == n.runtimeType);
  List<_Node> at(_Node Function(_Node) f) => [for (final x in ns) f(x)];
  if (same && n is _Num) {
    final values = ns.cast<_Num>().map((x) => x.value);
    if (values.toSet().length == 1) return _number(n.value);
    return 'vec${ns.length}(${values.map(_number).join(', ')})';
  }
  if (same && n is _Leaf && ns.cast<_Leaf>().every((x) => x.base == n.base)) {
    return '${n.base}.${_channels(ns.cast<_Leaf>().map((x) => x.component))}';
  }
  if (same &&
      n is _Tex &&
      ns.cast<_Tex>().every(
        (x) => x.input == n.input && _sameList(x.uv, n.uv),
      )) {
    final c = _channels(ns.cast<_Tex>().map((x) => x.component));
    return '${_textureHead(n, used)}.$c';
  }
  if (same && n is _Neg) {
    return '-(${_text(at((x) => (x as _Neg).a), used)})';
  }
  if (same && n is _Bin && ns.cast<_Bin>().every((x) => x.op == n.op)) {
    final a = _text(at((x) => (x as _Bin).a), used);
    final b = _text(at((x) => (x as _Bin).b), used);
    return '($a ${n.op} $b)';
  }
  if (same && n is _Call && ns.cast<_Call>().every((x) => x.name == n.name)) {
    final a = [
      for (var j = 0; j < n.args.length; j++)
        _text(at((x) => (x as _Call).args[j]), used),
    ];
    if (n.name == 'fma') return '(${a[0]} * ${a[1]} + ${a[2]})';
    if (n.name == 'dxSat') return 'clamp(${a[0]}, 0.0, 1.0)';
    final name = const {'dxMax': 'max', 'dxMin': 'min'}[n.name] ?? n.name;
    return '$name(${a.join(', ')})';
  }
  if (same && n is _Select && ns.length > 1) {
    throw SurfaceMismatch('vector select');
  }
  if (ns.length > 1) {
    final parts = ns.map((x) => _text([x], used)).join(', ');
    return 'vec${ns.length}($parts)';
  }
  if (n is _Select) {
    final t = _text([n.test], used);
    return '($t ? ${_text([n.a], used)} : ${_text([n.b], used)})';
  }
  if (n is _Cmp) {
    return '(${_text([n.a], used)} ${n.op} ${_text([n.b], used)})';
  }
  throw SurfaceMismatch('print');
}

/// The sphere map's UV is a framework direction scaled into 0 to 1.
bool _isSphere(_Node c) {
  const half = _Num(0.5);
  return c is _Call &&
      c.name == 'fma' &&
      _isFw(c.args[0]) &&
      _same(c.args[1], half) &&
      _same(c.args[2], half);
}

String _textureHead(_Tex n, Set<String> used) {
  final uv = n.uv;
  if (uv.every(_isSphere)) {
    used.add('sphere');
    return 'TEX(${n.input}), s.sphere)';
  }
  for (final name in const ['s.uv0', 's.uv1']) {
    if (_same(uv[0], _Leaf(name, 0)) && _same(uv[1], _Leaf(name, 1))) {
      return 'TEX(${n.input}), $name)';
    }
  }
  if (uv.any(_isFw)) throw SurfaceMismatch('uv mixes the framework');
  final u = _text([uv[0]], used), v = _text([uv[1]], used);
  return 'TEX(${n.input}), vec2($u, $v))';
}

String _generate(String translated, bool view) {
  _fwMemo.clear();
  final r = _Run(translated, view)..run();
  // The effect needs the pixel's position, for fog at the least.
  if (!r.varyings.containsValue('TEXCOORD6')) {
    throw SurfaceMismatch('no position');
  }
  final colour = r.colour;
  if (colour == null) throw SurfaceMismatch('no fog anchor');
  final used = <String>{};
  final lines = <String>[];
  for (final c in r.clip) {
    if (c is! _Select || _isFw(c.test)) throw SurfaceMismatch('clip shape');
    lines.add('  if ${_text([c.test], used)} discard;');
  }
  final unlit = !colour.any(_isFw);
  var specular = false;
  if (unlit) {
    lines.add(
      '  o.emissive = ${_vec(colour.map(_withoutFog).toList(), used)};',
    );
  } else {
    final albedo = <_Node>[];
    final emissive = <_Node?>[];
    final spec = <_Node?>[];
    for (final c in colour) {
      var (a, e) = _split(c);
      albedo.add(_untint(a));
      _Node? s;
      if (e != null && _isFw(e)) (s, e) = _specular(e);
      emissive.add(e);
      spec.add(s);
    }
    if (albedo.any(_isFw)) throw SurfaceMismatch('albedo');
    lines.add('  o.albedo = ${_vec(albedo, used)};');
    if (emissive.any((e) => e != null)) {
      if (emissive.any((e) => e == null)) throw SurfaceMismatch('emissive');
      lines.add('  o.emissive = ${_vec(emissive.cast<_Node>(), used)};');
    }
    if (spec.any((x) => x != null)) {
      final gloss = r.gloss;
      if (spec.any((x) => x == null)) throw SurfaceMismatch('specular');
      if (gloss == null) throw SurfaceMismatch('no gloss');
      lines
        ..add('  o.specular = ${_vec(spec.cast<_Node>(), used)};')
        ..add('  o.gloss = ${_text([gloss], used)};');
      specular = true;
    }
  }
  final alpha = r.registers[('o0', 3)] ?? const _Num(1);
  if (_isFw(alpha)) throw SurfaceMismatch('alpha');
  if (!_same(alpha, const _Num(1))) {
    lines.add('  o.alpha = ${_text([alpha], used)};');
  }
  final glow = r.registers[('o1', 0)];
  if (glow != null && !_same(glow, _zero)) {
    const camera = _Leaf('CAMERA(6)', 1);
    if (glow is! _Bin ||
        glow.op != '*' ||
        !(_same(glow.a, camera) || _same(glow.b, camera))) {
      throw SurfaceMismatch('glow shape');
    }
    final g = _same(glow.a, camera) ? glow.b : glow.a;
    if (_isFw(g)) throw SurfaceMismatch('glow');
    lines.add('  o.glow = ${_text([g], used)};');
  }
  final head = StringBuffer();
  if (specular) head.writeln('#define SURFACE_SPECULAR');
  if (used.contains('sphere') || r.normalises) {
    head.writeln('#define SURFACE_REFLECTS');
  }
  if (unlit) head.writeln('#define SURFACE_UNLIT');
  final normal = r.normal;
  if (normal != null) {
    head
      ..writeln('#define SURFACE_NORMAL')
      ..writeln('vec3 surfaceNormal(SurfaceIn s) {')
      ..writeln('  return ${_text(normal, used)} * 2.0 - 1.0;')
      ..writeln('}');
  }
  return '${head}void surface(SurfaceIn s, inout SurfaceOut o) {\n'
      '${lines.join('\n')}\n}\n';
}
