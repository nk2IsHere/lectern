import 'surface_lanes.dart';

/// A material's standard fields, bound to the inputs of its Mesh body. The
/// standard surface (`effects/standard_surface.glsl`) reads them in place of
/// the material's generated surface.
class StandardFields {
  StandardFields._(this.lighting);

  /// The lighting model, one of `unlit`, `diffuse`, `specular`, `cloth` and
  /// `water`.
  final String lighting;

  /// The defines that bind the fields, for a program that includes the
  /// standard surface.
  final defines = <String>[];

  /// The material texture input of each texture field.
  final textures = <String, int>{};

  /// The leaves of each value field, for [parameterKeys].
  final values = <String, List<Lane>>{};

  /// The coordinates that each texture field reads.
  final uvs = <String, List<Lane>>{};

  /// The read of the environment map's alpha that masks the environment.
  LaneTex? environmentMask;

  /// The binding as GLSL, the defines first, ready to stand before the
  /// standard surface.
  String get binding => '${defines.join('\n')}\n';
}

/// The outcome of [standardFields], the fields or the reason that the
/// generated surface has none.
typedef StandardFit = ({StandardFields? fields, String? refusal});

/// The texture keys of each standard role (formats/s2/materials.md and the
/// N0 results of the S2 native graphics design). A normal map is known by its
/// texture type 16.
const standardTextureKeys = {
  'base': {'8648fa82d1dbee1a'},
  'environment': {'257c2a45683f7d2f'},
  'emissive': {'b3022ea7fd418b40'},
  'specular': {'d5b57775db361670'},
};

/// Matches the material part [part] of a Mesh body (its `SURFACE_` defines,
/// `surfaceNormal` and `surface`) against the standard surface. [slot] is the
/// material record's compiled slot (materialRecord). Its textures give each
/// texture its role. A texture read for a field of another role refuses the
/// match.
StandardFit standardFields(String part, Map<String, Object?> slot) {
  try {
    return (
      fields: _Match(SurfaceLanes.parse(part), slot).run(),
      refusal: null,
    );
  } on LaneError catch (e) {
    return (fields: null, refusal: e.why);
  }
}

class _Match {
  _Match(this.s, this.slot);
  final SurfaceLanes s;
  final Map<String, Object?> slot;
  late final StandardFields f;
  ({int input, List<Lane> uv})? _base;

  Never _no(String why) => throw LaneError(why);

  StandardFields run() {
    final known = {
      'SURFACE_SPECULAR',
      'SURFACE_SHEEN',
      'SURFACE_DIELECTRIC',
      'SURFACE_UNLIT',
      'SURFACE_UNTINTED',
      'SURFACE_REFLECTS',
      'SURFACE_NORMAL',
    };
    for (final x in s.flags) {
      if (!known.contains(x)) _no('flag $x');
    }
    final lighting = s.flags.contains('SURFACE_UNLIT')
        ? 'unlit'
        : s.flags.contains('SURFACE_SHEEN')
        ? 'cloth'
        : s.flags.contains('SURFACE_DIELECTRIC')
        ? 'water'
        : s.flags.contains('SURFACE_SPECULAR')
        ? 'specular'
        : 'diffuse';
    f = StandardFields._(lighting);
    _define(switch (lighting) {
      'unlit' => 'STANDARD_UNLIT',
      'cloth' => 'STANDARD_CLOTH',
      'water' => 'STANDARD_WATER',
      'specular' => 'STANDARD_SPECULAR_LOBES',
      _ => 'STANDARD_DIFFUSE',
    });
    if (s.flags.contains('SURFACE_UNTINTED')) _define('STANDARD_UNTINTED');
    for (final o in s.outputs.keys) {
      if (!const {
        'albedo',
        'emissive',
        'specular',
        'gloss',
        'alpha',
        'glow',
        'glowAlpha',
      }.contains(o)) {
        _no('output $o');
      }
    }
    final unlit = lighting == 'unlit';
    final colour = s.outputs[unlit ? 'emissive' : 'albedo'];
    if (unlit && s.outputs.containsKey('albedo')) _no('unlit albedo');
    final environment = colour == null ? false : _colour(colour);
    final e = unlit ? null : s.outputs['emissive'];
    if (e != null) {
      if (_emissive(e, environment)) {
        if (environment) _no('environment twice');
        _define('STANDARD_ENVIRONMENT_EMISSIVE');
      }
    }
    final reflects = s.flags.contains('SURFACE_REFLECTS');
    if (!environment && reflects) {
      _define('STANDARD_NORMALIZED');
    }
    _alpha();
    _specular();
    _glow();
    _normal();
    return f;
  }

  void _define(String name, [String? value]) =>
      f.defines.add(value == null ? '#define $name' : '#define $name $value');

  void _texture(String field, String macro, int input, List<Lane> uv) {
    final textures = (slot['textures'] as List? ?? const []).cast<Map>();
    final t = textures.where((t) => t['input'] == input).firstOrNull;
    if (t == null) _no('$field reads input $input, which has no texture');
    final key = t['key'] as String;
    final normal = (t['types'] as List? ?? const []).contains(16);
    final fits = field == 'normal'
        ? normal
        : field == 'specularMask'
        ? normal || standardTextureKeys['specular']!.contains(key)
        : standardTextureKeys[field]!.contains(key);
    if (!fits) _no('$field reads $key');
    if (field != 'environment' && !uv.every(isUvExpression)) {
      _no('$field coordinates');
    }
    f.textures[field] = input;
    f.uvs[field] = uv;
    _define('$macro(uv)', 'TEX($input), uv)');
    _define('${macro}_UV', laneUvGlsl(uv));
  }

  void _value(String field, String macro, List<Lane> lanes) {
    if (!lanes.every(isMaterialConstant)) _no('$field is not a constant');
    f.values[field] = lanes;
    _define(macro, lanesGlsl(lanes));
  }

  /// A texture read [t] of component [c], with the coordinates of [uv] when
  /// given.
  static bool _reads(Lane t, int c, {int? input, List<Lane>? uv}) =>
      t is LaneTex &&
      t.component == c &&
      (input == null || t.input == input) &&
      (uv == null || (t.uv[0] == uv[0] && t.uv[1] == uv[1]));

  static bool _sphere(LaneTex t) =>
      t.uv[0] == LaneLeaf('s.sphere', 0) && t.uv[1] == LaneLeaf('s.sphere', 1);

  /// Binds the albedo, or an unlit surface's colour, as base × factor plus
  /// the environment. Returns whether it holds the environment.
  bool _colour(List<Lane> lanes) {
    if (lanes.length != 3) _no('colour width');
    LaneTex? base;
    final factor = <Lane>[];
    final env = <List<Lane>>[];
    for (var c = 0; c < 3; c++) {
      Lane? laneFactor;
      var hadBase = false;
      final terms = laneTerms(lanes[c]);
      final envTerms = <Lane>[];
      for (final term in terms) {
        final fs = laneFactors(term);
        final tex = fs.whereType<LaneTex>().toList();
        if (tex.any(_sphere)) {
          envTerms.add(term);
          continue;
        }
        if (hadBase) _no('albedo terms');
        hadBase = true;
        if (tex.length > 1) _no('albedo textures');
        if (tex.isNotEmpty) {
          final t = tex.single;
          if (t.component != c) _no('albedo channel');
          if (base != null &&
              (t.input != base.input ||
                  t.uv[0] != base.uv[0] ||
                  t.uv[1] != base.uv[1])) {
            _no('albedo texture');
          }
          base = t;
        }
        laneFactor = laneProduct(fs.where((x) => x is! LaneTex));
      }
      if (hadBase) factor.add(laneFactor ?? LaneNum(1));
      if (envTerms.length > 1) _no('environment terms');
      env.add(envTerms);
    }
    if (factor.isNotEmpty && factor.length != 3) _no('albedo factor');
    if (base != null) {
      _texture('base', 'STANDARD_BASE', base.input, base.uv);
      _base = (input: base.input, uv: base.uv);
    }
    if (factor.isNotEmpty && !factor.every((x) => x == LaneNum(1))) {
      _value('baseColorFactor', 'STANDARD_BASE_FACTOR', factor);
    }
    return _environment(env);
  }

  /// Binds the environment terms of three components, each intensity × mask
  /// × the sphere map. Returns whether there are any.
  bool _environment(List<List<Lane>> terms) {
    if (terms.every((t) => t.isEmpty)) return false;
    if (terms.any((t) => t.isEmpty)) _no('environment channels');
    LaneTex? map, mask;
    Lane? intensity;
    for (var c = 0; c < 3; c++) {
      final fs = laneFactors(terms[c].single);
      final tex = fs.whereType<LaneTex>().toList();
      final m = tex.where(_sphere).toList();
      if (m.length != 1 || m.single.component != c) _no('environment map');
      final rest = tex.where((t) => !_sphere(t)).toList();
      if (rest.length > 1 || rest.any((t) => t.component != 3)) {
        _no('environment mask');
      }
      final k = laneProduct(fs.where((x) => x is! LaneTex));
      if (c > 0 &&
          (m.single.input != map!.input ||
              k != intensity ||
              rest.firstOrNull != mask)) {
        _no('environment per channel');
      }
      map = m.single;
      intensity = k;
      mask = rest.firstOrNull;
    }
    _texture('environment', 'STANDARD_ENVIRONMENT', map!.input, map.uv);
    _value('environmentFactor', 'STANDARD_ENVIRONMENT_FACTOR', [
      intensity ?? LaneNum(1),
    ]);
    if (mask != null) {
      if (mask.input != map.input) _no('environment mask texture');
      f.environmentMask = mask;
      _define('STANDARD_ENVIRONMENT_MASK', laneGlsl(mask));
    }
    return true;
  }

  /// Binds the emissive colour as factor × an emissive texture plus the
  /// environment. Returns whether it holds the environment.
  bool _emissive(List<Lane> lanes, bool envInAlbedo) {
    if (lanes.length != 3) _no('emissive width');
    LaneTex? map;
    final factor = <Lane>[];
    final env = <List<Lane>>[];
    for (var c = 0; c < 3; c++) {
      final envTerms = <Lane>[];
      Lane? own;
      for (final term in laneTerms(lanes[c])) {
        final fs = laneFactors(term);
        final tex = fs.whereType<LaneTex>().toList();
        if (tex.any(_sphere)) {
          envTerms.add(term);
          continue;
        }
        if (own != null) _no('emissive terms');
        own = term;
        if (tex.length > 1) _no('emissive textures');
        if (tex.isNotEmpty) {
          final t = tex.single;
          if (!_reads(t, c, input: map?.input, uv: map?.uv)) {
            _no('emissive texture');
          }
          map = t;
        }
        factor.add(laneProduct(fs.where((x) => x is! LaneTex)) ?? LaneNum(1));
      }
      env.add(envTerms);
    }
    if (factor.isNotEmpty) {
      if (factor.length != 3) _no('emissive factor');
      if (map != null) {
        _texture('emissive', 'STANDARD_EMISSIVE', map.input, map.uv);
      }
      _value('emissiveFactor', 'STANDARD_EMISSIVE_FACTOR', factor);
    }
    return _environment(env);
  }

  /// Binds the alpha and the alpha test, each the base texture's alpha × the
  /// opacity.
  void _alpha() {
    ({bool base, Lane? opacity})? read(Lane x, String what) {
      final fs = laneFactors(x);
      final tex = fs.whereType<LaneTex>().toList();
      if (tex.length > 1) _no('$what textures');
      if (tex.isNotEmpty) {
        final b = _base;
        if (b == null || !_reads(tex.single, 3, input: b.input, uv: b.uv)) {
          _no('$what texture');
        }
      }
      final rest = fs.where((f) => f is! LaneTex).toList();
      if (!rest.every(isMaterialConstant)) _no('$what is not a constant');
      return (base: tex.isNotEmpty, opacity: laneProduct(rest));
    }

    ({bool base, Lane? opacity})? source;
    if (s.outputs['alpha'] case final a?) {
      final v = a.single;
      if (v == LaneLeaf('Object.sObjectAlpha', -1)) {
        // Blended by the object's alpha alone.
        _define('STANDARD_ALPHA_BLEND');
        return _alphaTest(read, null);
      }
      // clamp(x, 0, 1) × the object's alpha.
      if (v is! LaneOp ||
          v.op != '*' ||
          v.args[1] != LaneLeaf('Object.sObjectAlpha', -1) ||
          v.args[0] is! LaneOp ||
          (v.args[0] as LaneOp).op != 'clamp' ||
          (v.args[0] as LaneOp).args[1] != LaneNum(0) ||
          (v.args[0] as LaneOp).args[2] != LaneNum(1)) {
        _no('alpha shape');
      }
      source = read((v.args[0] as LaneOp).args[0], 'alpha');
      _define('STANDARD_ALPHA_BLEND');
    }
    _alphaTest(read, source);
  }

  /// The alpha test, from the source of a blended alpha [source] when there
  /// is one.
  void _alphaTest(
    ({bool base, Lane? opacity})? Function(Lane, String) read,
    ({bool base, Lane? opacity})? source,
  ) {
    if (s.discards.isNotEmpty && source == null && s.outputs['alpha'] != null) {
      _no('alpha test with the object alpha');
    }
    if (s.discards.length > 1) _no('discards');
    if (s.discards.firstOrNull case final d?) {
      // 0 ≥ x − ref.
      if (d is! LaneOp ||
          d.op != '>=' ||
          d.args[0] != LaneNum(0) ||
          d.args[1] is! LaneOp ||
          (d.args[1] as LaneOp).op != '+') {
        _no('alpha test shape');
      }
      final sum = (d.args[1] as LaneOp).args;
      final ref = sum[1];
      if (ref is! LaneOp || ref.op != 'neg') _no('alpha test shape');
      final tested = read(sum[0], 'alpha test');
      if (source != null && tested != source) _no('alpha test differs');
      source = tested;
      _value('alphaCutoff', 'STANDARD_ALPHA_REF', [ref.args.single]);
      _define('STANDARD_ALPHA_TEST');
    }
    if (source == null) return;
    if (source.base) _define('STANDARD_ALPHA_BASE');
    if (source.opacity case final o?) {
      _value('opacity', 'STANDARD_OPACITY', [o]);
    }
  }

  /// Binds the specular colour as a map times a colour, then the gloss.
  void _specular() {
    final lanes = s.outputs['specular'];
    final gloss = s.outputs['gloss'];
    if (lanes == null) {
      if (gloss != null) _no('gloss without specular');
      return;
    }
    if (lanes.length != 3) _no('specular width');
    LaneTex? map;
    final factor = <Lane>[];
    var red = false;
    for (var c = 0; c < 3; c++) {
      final fs = laneFactors(lanes[c]);
      final tex = fs.whereType<LaneTex>().toList();
      if (tex.length > 1) _no('specular textures');
      if (tex.isNotEmpty) {
        final t = tex.single;
        if (map != null &&
            (t.input != map.input ||
                t.uv[0] != map.uv[0] ||
                t.uv[1] != map.uv[1])) {
          _no('specular texture');
        }
        if (t.component != c) {
          if (t.component != 0) _no('specular channel');
          red = true;
        }
        map = t;
      }
      factor.add(laneProduct(fs.where((x) => x is! LaneTex)) ?? LaneNum(1));
    }
    if (map != null) {
      _texture(
        red ? 'specularMask' : 'specular',
        'STANDARD_SPECULAR',
        map.input,
        map.uv,
      );
      if (red) _define('STANDARD_SPECULAR_RED');
    }
    if (!factor.every((x) => x == LaneNum(1))) {
      _value('specularFactor', 'STANDARD_SPECULAR_FACTOR', factor);
    }
    if (gloss != null) {
      final g = gloss.single;
      if (g is! LaneOp ||
          g.op != 'clamp' ||
          g.args[1] != LaneNum(0) ||
          g.args[2] != LaneNum(1)) {
        _no('gloss shape');
      }
      final x = g.args[0];
      if (x is LaneTex) {
        if (map == null || !_reads(x, 0, input: map.input, uv: map.uv)) {
          _no('gloss texture');
        }
        _define('STANDARD_GLOSS', 'STANDARD_SPECULAR(STANDARD_SPECULAR_UV).x');
      } else {
        _value('gloss', 'STANDARD_GLOSS', [x]);
      }
    }
  }

  /// Binds the glow as a value or as the emissive colour's luminance.
  void _glow() {
    if (s.outputs['glowAlpha'] case final a?) {
      if (a.single != s.outputs['alpha']?.single) _no('glow alpha');
      _define('STANDARD_GLOW_ALPHA');
    }
    final g = s.outputs['glow']?.single;
    if (g == null) return;
    final e = s.outputs['emissive'];
    if (e != null) {
      final luminance = LaneOp('+', [
        LaneOp('*', [e[2], LaneNum(0.11)]),
        LaneOp('+', [
          LaneOp('*', [e[1], LaneNum(0.59)]),
          LaneOp('*', [e[0], LaneNum(0.3)]),
        ]),
      ]);
      if (g == luminance) {
        _define('STANDARD_GLOW_EMISSIVE');
        return;
      }
      if (g is LaneOp && g.op == '*' && g.args[0] == luminance) {
        _define('STANDARD_GLOW_EMISSIVE');
        _value('glow', 'STANDARD_GLOW', [g.args[1]]);
        return;
      }
    }
    _value('glow', 'STANDARD_GLOW', [g]);
  }

  /// Binds the tangent-space normal, the map's alpha, blue and green channels
  /// scaled in alpha and blue and normalised.
  void _normal() {
    final n = s.normal;
    if (n == null) {
      if (s.flags.contains('SURFACE_NORMAL')) _no('normal without a map');
      return;
    }
    if (n.length != 3) _no('normal width');
    final w = n[0], z = n[1], y = n[2];
    if (w is! LaneOp || w.op != '*') _no('normal shape');
    final norm = w.args[0];
    final yy = y is LaneOp && y.op == '*' && y.args[0] == norm
        ? y.args[1]
        : _no('normal shape');
    final zz = z is LaneOp && z.op == '*' && z.args[0] == norm
        ? z.args[1]
        : _no('normal shape');
    final ww = w.args[1];
    final read = laneFactors(yy).length == 1 && yy is LaneOp && yy.op == '+'
        ? (yy.args[0] as LaneOp).args[0]
        : _no('normal shape');
    if (read is! LaneTex || read.component != 1) _no('normal channel');
    Lane unpack(int c) => LaneOp('+', [
      LaneOp('*', [LaneTex(read.input, read.uv, c), LaneNum(2)]),
      LaneOp('neg', [LaneNum(1)]),
    ]);
    Lane? scale;
    Lane scaled(Lane x, int c) {
      if (x == unpack(c)) return x;
      if (x is LaneOp && x.op == '*' && x.args[0] == unpack(c)) {
        if (scale != null && scale != x.args[1]) _no('normal scale');
        scale = x.args[1];
        return x;
      }
      _no('normal channel');
    }

    final sz = scaled(zz, 2), sw = scaled(ww, 3);
    final expected = LaneOp('inversesqrt', [
      LaneOp('+', [
        LaneOp('*', [yy, yy]),
        LaneOp('+', [
          LaneOp('*', [sz, sz]),
          LaneOp('*', [sw, sw]),
        ]),
      ]),
    ]);
    if (norm != expected) _no('normal length');
    _texture('normal', 'STANDARD_NORMAL', read.input, read.uv);
    if (scale case final k?) {
      _value('normalScale', 'STANDARD_NORMAL_SCALE', [k]);
    }
  }
}

/// The keys of [slot]'s parameters that [lanes] read. A material row is
/// found by its row and a pre-shader value by [preInputs], the input scalars
/// that each pre-shader value reads.
Set<String> parameterKeys(
  Map<String, Object?> slot,
  Iterable<Lane> lanes,
  Map<String, Set<int>> preInputs,
) {
  final params = (slot['parameters'] as List? ?? const []).cast<Map>();
  int width(Map p) => switch (p['value']) {
    0 => 1,
    1 => 2,
    2 => 3,
    _ => 4,
  };
  final out = <String>{};
  void visit(Lane n) {
    switch (n) {
      case LaneLeaf(:final name, :final component)
          when name == 'B' || name == 'M':
        for (final p in params) {
          final base = ((p['flags'] as int) & 2) != 0;
          final row = p['row'] as int;
          if (base == (name == 'B') &&
              row >= 0 &&
              component >= row &&
              component < row + width(p)) {
            out.add(p['key'] as String);
          }
        }
      case LaneLeaf(:final name) when name.startsWith('pre'):
        for (final i in preInputs[name] ?? const <int>{}) {
          for (final p in params) {
            final at = p['input'] as int;
            if (at >= 0 && i >= at && i < at + width(p)) {
              out.add(p['key'] as String);
            }
          }
        }
      case LaneTex(:final uv):
        uv.forEach(visit);
      case LaneOp(:final args):
        args.forEach(visit);
      case _:
    }
  }

  lanes.forEach(visit);
  return out;
}

/// The input scalars that each pre-shader value of a body's
/// `materialValues()` reads, through the values it reads. [first] is the
/// first row of the inputs in the material buffer.
Map<String, Set<int>> preShaderInputs(String values, int first) {
  final out = <String, Set<int>>{};
  for (final m in RegExp(
    r'^\s*(pre\d+) = (.*);$',
    multiLine: true,
  ).allMatches(values)) {
    final reads = <int>{};
    for (final r in RegExp(
      r'cb\d+\.data\[(\d+)\]\.([xyzw])',
    ).allMatches(m[2]!)) {
      reads.add((int.parse(r[1]!) - first) * 4 + 'xyzw'.indexOf(r[2]!));
    }
    for (final p in RegExp(r'\b(pre\d+)\b').allMatches(m[2]!)) {
      reads.addAll(out[p[1]!] ?? const {});
    }
    out[m[1]!] = reads;
  }
  return out;
}
