import 'dart:typed_data';

part 'surface_run.dart';

/// A material's `surface()` from its translated Mesh pixel shader.
///
/// The shader runs symbolically, each register component a tree, and anything
/// fed by the framework's lighting is opaque. The colour before fog is then
/// light × albedo + emissive (+ specular light × specular colour), and the
/// trees of what is left print as GLSL
/// (the S2 native graphics spec).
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
    if (!viewSurfaces) return null;
    try {
      return _generate(translated, true);
    } on SurfaceMismatch {
      return null;
    }
  }
}

/// A small material-specific pixel shader of a scene pass (shadow maps, depth,
/// G-buffer) as plain GLSL: its alpha test and outputs, printed from the same
/// symbolic run. Returns null for anything that doesn't reduce to expressions
/// over its inputs, and it keeps its translation.
String? generatePassShader(String translated) {
  try {
    if (translated.contains('while (')) return null;
    _fwMemo.clear();
    _exactFma = true;
    final r = _Run(translated, false, generic: true)..run();
    if (r.branched) return null;
    final used = <String>{};
    final lines = <String>[];
    final targets = [
      for (final t in RegExp(r'uvec4 (o\d+) = ').allMatches(translated)) t[1]!,
    ];
    final outputs = {
      for (final o in targets) o: [for (var c = 0; c < 4; c++) r.get(o, c)],
    };
    _sizes.clear();
    _resetTemps([
      for (final c in r.clip)
        if (c is _Select) c.test,
      for (final v in outputs.values) ...v,
    ]);
    for (final c in r.clip) {
      if (c is! _Select || _isFw(c.test)) return null;
      lines.add('  if ${_text([c.test], used)} discard;');
    }
    for (final MapEntry(key: o, value: v) in outputs.entries) {
      if (v.any(_isFw) || v.any(_hasBits)) return null;
      lines.add('  OUT($o, ${_vec4(v, used)});');
    }
    return 'void shaderMain() {\n'
        '${[..._tempLines, ...lines].join('\n')}\n}\n';
  } on SurfaceMismatch {
    return null;
  } finally {
    _exactFma = false;
  }
}

/// The UV outputs of a material's translated vertex shader, as
/// `vec4 surfaceUv()` and `surfaceUv1()`: the parts of the vertex stage that are
/// the material's. Empty when it has none; null when one doesn't reduce to its
/// inputs.
String? generateVertexUv(String translated) {
  try {
    _fwMemo.clear();
    _exactFma = true;
    final r = _Run(translated, false, generic: true)..run();
    final out = StringBuffer();
    String? read(String semantic, int n, String type, String name) {
      final m = RegExp(
        'out vec\\d vso(\\d+); // $semantic\\(',
      ).firstMatch(translated);
      if (m == null) return null;
      final v = [for (var c = 0; c < n; c++) r.get('o${m[1]}', c)];
      if (v.any(_isFw) || v.any(_hasBits)) throw SurfaceMismatch('output');
      _sizes.clear();
      _resetTemps(v);
      final text = n == 3 ? _vec(v, <String>{}) : _vec4(v, <String>{});
      return '$type $name() {\n${_tempLines.map((l) => '$l\n').join()}'
          '  return $text;\n}';
    }

    for (final (semantic, name) in const [
      ('TEXCOORD0', 'surfaceUv'),
      ('TEXCOORD1', 'surfaceUv1'),
    ]) {
      final t = read(semantic, 4, 'vec4', name);
      if (t != null) out.writeln(t);
    }
    // A material may move its vertices, by a wave or an offset; the effect
    // then takes the position, normal, depth and light from here.
    final world = read('TEXCOORD6', 3, 'vec3', 'surfaceWorld');
    if (world != null &&
        (world.contains('MATERIAL_') || world.contains('sin('))) {
      out
        ..writeln('#define SURFACE_ANIMATED')
        ..writeln(world)
        ..writeln(read('TEXCOORD5', 3, 'vec3', 'surfaceWorldNormal'))
        ..writeln(read('TEXCOORD4', 4, 'vec4', 'surfaceDepth'));
      final light = read('COLOR0', 4, 'vec4', 'surfaceLight');
      if (light != null) {
        out
          ..writeln(light)
          ..writeln(read('COLOR1', 4, 'vec4', 'surfaceSpecularLight'));
      }
    }
    return out.toString();
  } on SurfaceMismatch {
    return null;
  } finally {
    _exactFma = false;
  }
}

/// A mask or bit pattern left in a tree has no value as a float.
bool _hasBits(_Node n) => switch (n) {
  _Num(:final value) => value.isNaN,
  _Neg(:final a) => _hasBits(a),
  _Bin(:final a, :final b) ||
  _Cmp(:final a, :final b) => _hasBits(a) || _hasBits(b),
  _Select(:final test, :final a, :final b) =>
    _hasBits(test) || _hasBits(a) || _hasBits(b),
  _Call(:final args) => args.any(_hasBits),
  _ => false,
};

String _vec4(List<_Node> v, Set<String> used) {
  final t = _text(v, used);
  return v.every((x) => _same(x, v[0])) ? 'vec4($t)' : t;
}

/// View-dependent surfaces are held back until they match on every key; they
/// stay on the slicer's `not native yet` list until then.
const viewSurfaces = true;

/// Why [generateSurface] refuses [translated], for reports.
String surfaceRefusal(String translated) {
  try {
    _generate(translated, true);
    return '';
  } on SurfaceMismatch catch (e) {
    return e.why;
  }
}

/// What kept a shader from fitting the surface shape.
class SurfaceMismatch implements Exception {
  SurfaceMismatch(this.why);
  final String why;
  @override
  String toString() => why;
}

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
  if (!f.any(_isFw)) throw SurfaceMismatch('specular shape');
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

_Node? _untint(_Node n) {
  bool tint(_Node x) => x is _Leaf && x.base == 'OBJECT(8)';
  if (n is _Bin && n.op == '*') {
    if (tint(n.b)) return n.a;
    if (tint(n.a)) return n.b;
  }
  return null;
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

/// Keeps the shader's fused operations: every pass of a mesh must compute the
/// same position to the bit, or depth tests between them fail.
var _exactFma = false;

// Shared values print once, as locals: a shader's trees repeat whole texture
// reads otherwise.
final _refs = Map<_Node, int>.identity();
final _sizes = Map<_Node, int>.identity();
final _temps = Map<_Node, String>.identity();
final _tempLines = <String>[];

List<_Node> _children(_Node n) => switch (n) {
  _Neg(:final a) => [a],
  _Bin(:final a, :final b) || _Cmp(:final a, :final b) => [a, b],
  _Select(:final test, :final a, :final b) => [test, a, b],
  _Call(:final args) => args,
  _Tex(:final uv) => uv,
  _ => const [],
};

int _size(_Node n) =>
    _sizes[n] ??= 1 + _children(n).fold(0, (a, c) => a + _size(c));

void _count(_Node n) {
  if (n is _Num || n is _Leaf || n is _Fw) return;
  final seen = _refs[n] ?? 0;
  _refs[n] = seen + 1;
  if (seen == 0) _children(n).forEach(_count);
}

void _resetTemps(Iterable<_Node> roots) {
  _refs.clear();
  _temps.clear();
  _tempLines.clear();
  roots.forEach(_count);
}

/// The local standing for [n], made on first use, if [n] is worth one.
String? _temp(_Node n, Set<String> used) {
  if ((_refs[n] ?? 0) < 2 || _size(n) < 5 || n is _Cmp || _isFw(n)) {
    return null;
  }
  final known = _temps[n];
  if (known != null) return known;
  final refs = _refs[n]!;
  _refs[n] = 0;
  final value = _text([n], used);
  _refs[n] = refs;
  final name = 't${_temps.length}';
  _temps[n] = name;
  _tempLines.add('  float $name = $value;');
  return name;
}

/// One GLSL expression for parallel component trees.
String _text(List<_Node> ns, Set<String> used) {
  final temps = [for (final x in ns) _temp(x, used)];
  if (temps.every((t) => t != null)) {
    return ns.length == 1 || temps.toSet().length == 1
        ? temps.first!
        : 'vec${ns.length}(${temps.join(', ')})';
  }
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
        (x) => x.input == n.input && x.name == n.name && _sameList(x.uv, n.uv),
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
    if (n.name == 'fma') {
      if (!_exactFma) return '(${a[0]} * ${a[1]} + ${a[2]})';
      final t = ns.length == 1 ? 'float' : 'vec${ns.length}';
      return 'fma($t(${a[0]}), $t(${a[1]}), $t(${a[2]}))';
    }
    if (n.name == 'dxSat') return 'clamp(${a[0]}, 0.0, 1.0)';
    final name = const {'dxMax': 'max', 'dxMin': 'min'}[n.name] ?? n.name;
    return '$name(${a.join(', ')})';
  }
  if (same && n is _Select && ns.length > 1) {
    final selects = ns.cast<_Select>();
    if (!selects.every((x) => _same(x.test, n.test))) {
      throw SurfaceMismatch('vector select');
    }
    final t = _text([n.test], used);
    final a = _text(at((x) => (x as _Select).a), used);
    final b = _text(at((x) => (x as _Select).b), used);
    return '($t ? vec${ns.length}($a) : vec${ns.length}($b))';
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
  if (n.name != null) {
    final u = _text([uv[0]], used), v = _text([uv[1]], used);
    return 'SAMPLE(${n.name}, vec2($u, $v))';
  }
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
  _sizes.clear();
  final r = _Run(translated, view)..run();
  // The effect needs the pixel's position, for fog at the least.
  if (!r.varyings.containsValue('TEXCOORD6')) {
    throw SurfaceMismatch('no position');
  }
  final colour = r.colour;
  if (colour == null) throw SurfaceMismatch('no fog anchor');
  final used = <String>{};
  final lines = <String>[];
  _resetTemps([
    ...colour,
    for (final c in r.clip)
      if (c is _Select) c.test,
    ?r.gloss,
    ?r.registers[('o0', 3)],
    ?r.registers[('o1', 0)],
    ?r.registers[('o1', 3)],
  ]);
  for (final c in r.clip) {
    if (c is! _Select || _isFw(c.test)) throw SurfaceMismatch('clip shape');
    lines.add('  if ${_text([c.test], used)} discard;');
  }
  final unlit = !colour.any(_isFw);
  var specular = false, untinted = false;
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
      final tinted = _untint(a);
      if (tinted == null) untinted = true;
      albedo.add(tinted ?? a);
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
      final sheen = translated.contains('0.30557773');
      if (gloss == null && !sheen) throw SurfaceMismatch('no gloss');
      // Sheen's colour rows exist only in the forms that light it.
      final colour = '  o.specular = ${_vec(spec.cast<_Node>(), used)};';
      lines.add(sheen ? '#ifdef LOBE_POWER\n$colour\n#endif' : colour);
      if (gloss != null) lines.add('  o.gloss = ${_text([gloss], used)};');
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
    final factors = _factors(glow);
    final at = factors.indexWhere((x) => _same(x, camera));
    if (at < 0) throw SurfaceMismatch('glow shape');
    factors.removeAt(at);
    final g = factors.reduce((a, b) => _Bin('*', a, b));
    if (_isFw(g)) throw SurfaceMismatch('glow');
    lines.add('  o.glow = ${_text([g], used)};');
  }
  // The glow target's alpha, blended like the colour's.
  final glowAlpha = r.registers[('o1', 3)];
  if (glowAlpha != null && !_same(glowAlpha, _zero)) {
    if (_isFw(glowAlpha)) throw SurfaceMismatch('glow alpha');
    lines.add('  o.glowAlpha = ${_text([glowAlpha], used)};');
  }
  final body = [..._tempLines, ...lines];
  final head = StringBuffer();
  if (specular) head.writeln('#define SURFACE_SPECULAR');
  if (untinted) head.writeln('#define SURFACE_UNTINTED');
  // Cloth's model: a fresnel sheen, with no gloss.
  if (specular && translated.contains('0.30557773')) {
    head.writeln('#define SURFACE_SHEEN');
  }
  // Water's model: the same lobes over a base reflectance of 4%.
  if (specular && translated.contains('vec4(1.0416666')) {
    head.writeln('#define SURFACE_DIELECTRIC');
  }
  if (used.contains('sphere') || r.normalises) {
    head.writeln('#define SURFACE_REFLECTS');
  }
  if (unlit) head.writeln('#define SURFACE_UNLIT');
  final normal = r.normal;
  final blended = r.tangentNormal?.any(_isFw) ?? true ? null : r.tangentNormal;
  if (normal != null || blended != null) {
    // The tangent-space vector as the shader has it, scaled or blended; a
    // plain map's own read if the run couldn't follow it.
    _resetTemps(blended ?? normal!);
    final value = blended != null
        ? _text(blended, used)
        : '${_text(normal!, used)} * 2.0 - 1.0';
    head
      ..writeln('#define SURFACE_NORMAL')
      ..writeln('vec3 surfaceNormal(SurfaceIn s) {');
    _tempLines.forEach(head.writeln);
    head
      ..writeln('  return $value;')
      ..writeln('}');
  }
  final surface =
      '${head}void surface(SurfaceIn s, inout SurfaceOut o) {\n'
      '${body.join('\n')}\n}\n';
  // A tangent input with no normal map means something else shapes the normal,
  // unless the shader lights nothing or lights the vertex normal as it comes:
  // then the frame only steers its UVs, as parallax does.
  final vertexNormal = RegExp(
    r'in \w+ psi(\d+); // TEXCOORD5\(',
  ).firstMatch(translated)?[1];
  final frameIsUvOnly =
      unlit ||
      (vertexNormal != null &&
          RegExp('r\\d+\\.xyz = v$vertexNormal\\.xyz;').hasMatch(translated));
  if (normal == null &&
      blended == null &&
      !frameIsUvOnly &&
      RegExp(r'// TEXCOORD3\(').hasMatch(translated)) {
    throw SurfaceMismatch('tangent input unread');
  }
  // Past this it is a lighting model of its own, not a surface.
  if (surface.length > 16000) throw SurfaceMismatch('too long');
  // Reading the tangent frame without a normal map means the shader maps its
  // normal some way the effect's lighting wouldn't follow.
  if (normal == null &&
      blended == null &&
      !frameIsUvOnly &&
      surface.contains('s.tangent')) {
    throw SurfaceMismatch('unmapped tangent frame');
  }
  // A texture the surface doesn't read feeds something it didn't recognise,
  // such as blended normal maps; better translated than quietly wrong.
  for (final m in RegExp(
    r'sampler2D\(Sampler_sMaterialInput(\d+),',
  ).allMatches(translated)) {
    if (!surface.contains('TEX(${m[1]})')) {
      throw SurfaceMismatch('input ${m[1]} unread');
    }
  }
  return surface;
}
