part of 'surface_gen.dart';

// The symbolic run: a translated shader's statements, each register component
// a tree of what feeds it.

const _xyzw = 'xyzw';

/// What a view-dependent surface may read, and how many of its components.
const _view = {
  'TEXCOORD4': ('IN_TEXCOORD4', 4),
  'TEXCOORD6': ('s.position', 3),
  'TEXCOORD5': ('s.vertexNormal', 3),
  'TEXCOORD3': ('s.tangent', 4),
};

const _roles = {
  'BufferMaterialBase': 'MATERIAL_BASE',
  'BufferMaterialMain': 'MATERIAL_MAIN',
  'BufferObject': 'OBJECT',
  'BufferInstance': 'INSTANCE',
};

const _functions = {
  'fma', 'dxSat', 'dxMax', 'dxMin', 'floor', 'ceil', 'fract', 'abs', 'sqrt', //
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
  const _Tex(this.input, this.uv, this.component, [this.name]);
  final int input, component;
  final List<_Node> uv;

  /// A texture other than a material input, by name ([input] is then −1).
  final String? name;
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
      x.input == y.input &&
          x.name == y.name &&
          x.component == y.component &&
          _sameList(x.uv, y.uv),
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
    final c = mask();
    if (peek != '?') return c;
    eat();
    final a = expr();
    eat(':');
    return _ESelect(c, a, expr());
  }

  _Expr mask() {
    var a = compare();
    while (peek == '&') {
      eat();
      a = _EBin('&', a, compare());
    }
    return a;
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

const _vectorTests = {
  'lessThan': '<',
  'lessThanEqual': '<=',
  'greaterThan': '>',
  'greaterThanEqual': '>=',
};

int _channel(String c) {
  final i = _xyzw.indexOf(c);
  if (i < 0) throw SurfaceMismatch('swizzle $c');
  return i;
}

class _Run {
  _Run(this.text, this.view, {this.generic = false}) {
    for (final m in RegExp(
      r'uniform (\w+) \{[^}]*\} (cb\d+);',
    ).allMatches(text)) {
      buffers[m[2]!] = m[1]!;
    }
    for (final m in RegExp(
      r'in \w+ [pv]si(\d+); // (\w+)\(',
    ).allMatches(text)) {
      varyings['v${m[1]}'] = m[2]!;
    }
  }

  final String text;
  final bool view;

  /// Every varying and buffer reads as itself, for a whole shader's printing.
  final bool generic;
  bool branched = false;
  final locals = <String, _Node>{};
  final vectors = <String, List<_Node>>{};
  late final widths = <String, int>{
    for (final m in RegExp(r'in vec(\d) vsi(\d+);').allMatches(text))
      'v${m[2]}': int.parse(m[1]!),
  };

  /// The register holding the instance, which no attribute declares.
  late final String? instance = RegExp(
    r'(v\d+) = uvec4\(uint\(gl_InstanceIndex',
  ).firstMatch(text)?[1];

  /// The register holding the pixel's position, which no varying declares.
  late final String? fragCoord = RegExp(
    r'(v\d+) = floatBitsToUint\(vec4\(gl_FragCoord',
  ).firstMatch(text)?[1];

  /// The register holding which side of the triangle is drawn.
  late final String? frontFacing = RegExp(
    r'(v\d+) = uvec4\(gl_FrontFacing',
  ).firstMatch(text)?[1];
  final buffers = <String, String>{};
  final varyings = <String, String>{};
  final registers = <(String, int), _Node>{};
  final clip = <_Node>[];
  List<_Node>? colour, normal, tangentNormal;
  _Node? gloss;

  _Node get(String name, int c) {
    if (RegExp(r'^v\d+$').hasMatch(name)) {
      final semantic = varyings[name];
      if (generic && semantic != null) {
        // A narrower attribute reads as zero past its width.
        return c < (widths[name] ?? 4) ? _Leaf('IN_$semantic', c) : _zero;
      }
      if ((generic || view) && name == fragCoord) {
        return _Leaf('IN_FRAGCOORD', c);
      }
      if ((generic || view) && name == frontFacing) {
        return _Leaf('IN_FRONT', c);
      }
      if (generic && name == instance) return _Leaf('IN_INSTANCE', c);
      if (semantic == 'TEXCOORD0') {
        return c < 2 ? _Leaf('s.uv0', c) : _Leaf('s.uv1', c - 2);
      }
      if (semantic == 'COLOR0' && c == 3) return const _Leaf('s.color', 3);
      if (semantic == 'TEXCOORD1') return _Leaf('s.vertexData', c);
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
        final a = eval(n.a, i), b = eval(n.b, i);
        return n.op == '&' ? _masked(a, b) : _Bin(n.op, a, b);
      case _ECmp():
        final a = eval(n.a, i), b = eval(n.b, i);
        // (test ? ~0 : 0) != 0 is the test.
        if (n.op == '!=' && _same(b, _zero) && a is _Select) {
          final on = a.a;
          if (on is _Num && on.value.isNaN) return a.test;
        }
        return _Cmp(n.op, a, b);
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
          case 'vec2' || 'vec3' || 'vec4':
            return eval(a[a.length > 1 ? i : 0], 0);
          case 'uvec2' || 'uvec3' || 'uvec4' || 'ivec2' || 'ivec3' || 'ivec4':
            return a.length > 1 ? eval(a[i], 0) : eval(a[0], i);
          case 'int':
            return eval(a[0], i);
          case 'uint' when generic:
            return _cascadeIndex(eval(a[0], i));
          case 'float' when generic:
            final v = eval(a[0], i);
            if (_isIndex(v)) return const _Leaf('CASCADE_FLOAT', 0);
            return _fw;
          case 'texelFetch' when generic:
            return _fetch(n, i);
          case 'texture':
            return texture(n, i);
          case 'mix' when a.length == 3:
            // mix(a, b, notEqual(mask, 0)): the translator's component select.
            final m = a[2];
            if (m is _ECall && m.name == 'notEqual') {
              final mask = eval(m.args[0], i);
              if (mask is _Select) {
                return _Select(mask.test, eval(a[1], i), eval(a[0], i));
              }
            }
            // A mask made by a per-component comparison.
            if (m is _ECall && _vectorTests.containsKey(m.name)) {
              final test = _Cmp(
                _vectorTests[m.name]!,
                eval(m.args[0], i),
                eval(m.args[1], i),
              );
              return _Select(test, eval(a[1], i), eval(a[0], i));
            }
        }
        if (_functions.contains(n.name)) {
          return _Call(n.name, [for (final x in a) eval(x, i)]);
        }
        return _fw;
      case _EId():
        return vectors[n.name]?[i] ?? locals[n.name] ?? _fw;
      case _EIndex():
        return _fw;
    }
  }

  bool _isIndex(_Node n) => n is _Leaf && n.base == 'CASCADE_INDEX';

  /// The cascade an instance draws: its batch's start plus the instance.
  _Node _cascadeIndex(_Node n) {
    if (n is! _Bin || n.op != '+') return _fw;
    final a = n.a, b = n.b;
    final start = a is _Leaf && a.base == 'START_INSTANCE';
    final own = b is _Leaf && b.base == 'IN_INSTANCE';
    return start && own ? const _Leaf('CASCADE_INDEX', 0) : _fw;
  }

  _Node _fetch(_ECall n, int c) {
    final buffer = n.args[0];
    if (buffer is! _EId) return _fw;
    if (buffer.name == 'sBufferStartInstance') {
      return const _Leaf('START_INSTANCE', 0);
    }
    if (buffer.name != 'sBufferShadowCascades') return _fw;
    // int(index * 13 + row): a cascade's entry, 13 rows each.
    final at = eval(n.args[1], 0);
    if (at is _Bin && at.op == '+' && at.b is _Num) {
      final row = (at.b as _Num).value.toInt();
      final scaled = at.a;
      if (scaled is _Bin && _isIndex(scaled.a)) {
        return _Leaf('CASCADE_ROW($row)', c);
      }
    }
    return _fw;
  }

  /// `value & (test ? ~0 : 0)`, the translator's select against zero.
  _Node _masked(_Node a, _Node b) {
    bool isMask(_Node x) =>
        x is _Select && x.a is _Num && (x.a as _Num).value.isNaN;
    if (isMask(b)) return _Select((b as _Select).test, a, _zero);
    if (isMask(a)) return _Select((a as _Select).test, b, _zero);
    return _fw;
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
    if (generic) {
      final framework = const {
        'BufferCamera': 'CAMERA',
        'BufferScene': 'SCENE',
        'BufferLightEnv': 'LIGHT_ENV',
        'BufferLightAmbient': 'AMBIENT',
        'BufferLightCin': 'CIN',
        'BufferPost': 'POST',
        'BufferHBAO': 'HBAO',
        'BufferSimple': 'SIMPLE',
        'BufferGaussian': 'GAUSSIAN',
      }[name];
      if (framework != null) return _Leaf('$framework($row)', c);
    }
    if (name == 'BufferScene' && row == 24) return _Leaf('SCENE(24)', c);
    if (name == 'BufferCamera') {
      if (row == 6 && c == 1) return _Leaf('CAMERA(6)', c);
      if (view) return _Leaf('CAMERA($row)', c);
    }
    return _fw;
  }

  _Node texture(_ECall n, int c) {
    final sampler = n.args[0];
    if (sampler is! _ECall || sampler.args[0] is! _EId) return _fw;
    final m = RegExp(
      r'^Sampler_sMaterialInput(\d+)$',
    ).firstMatch((sampler.args[0] as _EId).name);
    if (m == null) {
      final name = (sampler.args[0] as _EId).name;
      if (!generic && !(view && name == 'Sampler_sLinearDepthMap')) return _fw;
      final uv = [eval(n.args[1], 0), eval(n.args[1], 1)];
      return _Tex(-1, uv, c, name);
    }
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
    var depth = 0, bare = 0;
    final discards = RegExp(r'^if \((r\d+)\.([xyzw]) != 0u\) discard;$');
    final statement = RegExp(r'^(\w+)\.([xyzw]+) = (.*);$');
    final mapped = RegExp(
      r'^floatBitsToUint\(fma\(uintBitsToFloat\((\w+)\.([xyzw]{3})\), '
      r'vec3\(2\.0, 2\.0, 2\.0\), vec3\(-1\.0, -1\.0, -1\.0\)\)\)$',
    );
    final glossy = RegExp(
      r'fma\(uintBitsToFloat\((\w+)\.([xyzw])+\), '
      r'vec[34]\(1\.0416666, 0\.475, 0\.018229166',
    );
    final geometric = RegExp(
      r'uintBitsToFloat\((\w+)\.([xyzw])\2\2\) \* uintBitsToFloat\((v\d+)\.xyz\)',
    );
    final worldNormal = RegExp(
      r'^floatBitsToUint\(fma\(uintBitsToFloat\((\w+)\.([xyzw])\2\2\), '
      r'uintBitsToFloat\((\w+)\.([xyzw]{3})\), ',
    );
    final broadcast = RegExp(r'uintBitsToFloat\((\w+)\.([xyzw])\2\2\)');
    final broadcasts = <(String, _Node)>[];
    String? geometricAt;
    for (final line in body) {
      final l = line.trim();
      // The translator scopes a sincos's temporary in a bare block.
      if (l == '{') {
        bare++;
        continue;
      }
      if (l == '}' && bare > 0) {
        bare--;
        continue;
      }
      if (l.startsWith('}')) depth--;
      if (l.endsWith('{')) {
        depth++;
        branched = true;
      }
      final t = RegExp(r'^float (\w+) = (.*);$').firstMatch(l);
      if (t != null) {
        locals[t[1]!] = eval(_Parser(_tokens(t[2]!)).expr(), 0);
        continue;
      }
      final v = RegExp(r'^vec([234]) (\w+) = (.*);$').firstMatch(l);
      if (v != null) {
        final value = _Parser(_tokens(v[3]!)).expr();
        vectors[v[2]!] = [
          for (var c = 0; c < int.parse(v[1]!); c++) eval(value, c),
        ];
        continue;
      }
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
      for (final b in broadcast.allMatches(e)) {
        // As it stands now: the frame's own writes reuse these registers.
        broadcasts.add((b[1]!, get(b[1]!, _channel(b[2]!))));
      }
      final g = geometric.firstMatch(e);
      if (g != null && varyings[g[3]!] == 'TEXCOORD5') {
        geometricAt = '$d.$mask';
      }
      final w = worldNormal.firstMatch(e);
      var mappedHere = false;
      if (w != null &&
          tangentNormal == null &&
          geometricAt == '${w[3]}.${w[4]}') {
        // The tangent-space normal over the frame: from here on the shader's
        // normal is the surface's own input.
        // The frame takes the vector's components by broadcast, bitangent,
        // tangent and normal in that order, from whichever channels hold them.
        final n = w[1]!;
        final used = [
          for (final b in broadcasts)
            if (b.$1 == n) b.$2,
        ];
        if (used.length >= 3) {
          final [b, t, z] = used.sublist(used.length - 3);
          tangentNormal = [t, b, z];
        }
        mappedHere = true;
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
        registers[(d, _channel(mask[i]))] = depth > 0
            ? _fw
            : mappedHere && view
            ? _Leaf('s.normal', i)
            : values[i];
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
