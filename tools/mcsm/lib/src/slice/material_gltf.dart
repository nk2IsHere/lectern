import 'dart:typed_data';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart';

import 'material_lanes.dart';
import 'material_surface.dart';
import 'material_values.dart';
import 'material_vertex.dart';

/// The glTF extension of our own material fields
/// (formats/port/material-extension.md).
const ownMaterialExtension = 'MCSM_material';

/// The effect that draws every S2 Mesh material in the main pass.
const meshEffectName = 'mesh_clustered';

/// One material for [gltfMaterial], with its record, its compiled material
/// with the runtime names of its base materials and its property chain.
class MaterialSource {
  MaterialSource({
    required this.record,
    required this.material,
    required this.chain,
    required this.body,
    required this.texture,
    this.vertexBody = _noBody,
    this.name = _noName,
    this.uvSets = const {},
    this.lobe = _noLobe,
    this.depth = _noDepth,
    this.depthSkinned = _noBody,
    this.backFaces = _noBackFaces,
  });

  /// The record (materialRecord) under `MCSM_telltale_material`.
  final Map<String, Object?> record;
  final T3Material material;
  final KeyValue chain;

  /// The Mesh body of a material CRC (`shaders/programs/Mesh/bodies/`), or
  /// null when the slice has none.
  final String? Function(String crc) body;

  /// The Mesh vertex stage's body of a material CRC, or null when the slice
  /// has none.
  final String? Function(String crc) vertexBody;

  /// The glTF texture index of a texture file, as `materialBuffers` gives
  /// it, which the caller adds to the document. Null when the slice lacks
  /// the texture.
  final int? Function(String file) texture;

  /// A key's name, such as `Material - Diffuse Color`, or null.
  final String? Function(String key) name;

  /// The glTF set of each of the mesh's UV sets (`uv0` → 0).
  final Map<String, int> uvSets;

  /// The material scalar that the Mesh programs of a CRC read as the
  /// sheen's lobe power, as (buffer, scalar) with 0 for Base and 1 for Main,
  /// or null when no program of it has one.
  final (int, int)? Function(String crc) lobe;

  /// The depth programs of a pass CRC at their plain key, or null when the
  /// slice has none.
  final DepthStages? Function(String crc) depth;

  /// The vertex stage's body of the depth programs of a pass CRC at their
  /// skinned key, or null when the slice has none.
  final String? Function(String crc) depthSkinned;

  /// Whether the Mesh programs of a CRC flip the normal of a back face.
  final bool Function(String crc) backFaces;

  static String? _noName(String key) => null;
  static String? _noBody(String crc) => null;
  static (int, int)? _noLobe(String crc) => null;
  static DepthStages? _noDepth(String crc) => null;
  static bool _noBackFaces(String crc) => false;
}

/// A material's glTF form. It holds the members of its glTF material that the
/// writer sets, the extensions they use, its custom surface and the reason
/// that it needs one.
class GltfMaterial {
  GltfMaterial(this.fields, this.used, this.surface, this.refusal);
  final Map<String, Object?> fields;

  /// The values function of a standard material whose fields runtime
  /// parameters feed.
  ValuesFunction? values;

  /// The reason that such a material has no values function, its fields
  /// then plain values with their runtime names.
  String? valuesRefusal;

  /// The texture fields whose coordinates a runtime parameter feeds.
  int runtimeTransforms = 0;

  /// The vertex function of a material that moves its vertices. The
  /// reason that such a material has none.
  VertexFunction? vertex;
  String? vertexRefusal;

  /// False when the body's pre-shader code is another material's and gives
  /// other values than this material's byte code (sameValues).
  bool ownValues = true;
  final Set<String> used;
  final CustomSurface? surface;

  /// Null for a material that the standard surface draws.
  final String? refusal;
}

/// The members of a glTF material that [gltfMaterial] writes, which a new
/// write removes first.
const gltfMaterialMembers = [
  'pbrMetallicRoughness',
  'doubleSided',
  'normalTexture',
  'emissiveTexture',
  'emissiveFactor',
  'alphaMode',
  'alphaCutoff',
];

/// The extensions that [gltfMaterial] writes, which a new write removes
/// first.
const gltfMaterialExtensions = [
  'KHR_materials_specular',
  'KHR_materials_emissive_strength',
  'KHR_materials_unlit',
  'KHR_materials_sheen',
  'KHR_texture_transform',
  ownMaterialExtension,
];

/// Writes the glTF form of material [m] from slot 0 of its record, with the
/// standard fields where `standardFields` maps its generated surface and a
/// custom surface elsewhere. Returns null for a record without slot 0.
GltfMaterial? gltfMaterial(MaterialSource m) {
  final slot = ((m.record['slots'] as Map)['0'] as Map?)
      ?.cast<String, Object?>();
  if (slot == null || m.material.slots[0] == null) return null;
  final buffers = materialBuffers(m.material, materialKeys: m.chain);
  final mode = keyEnum(m.chain, 'Material - Blend Mode', 0);
  final passes = (slot['passes'] as List).cast<Map>();
  final cls = blendClass(mode);
  final main =
      passes.where((p) => p['pass'] == 0 && p['blend'] == cls).firstOrNull ??
      passes.where((p) => p['pass'] == 0).firstOrNull;
  final crc = main?['crc'] as String?;
  final w = _Writer(m, slot, buffers, mode, crc, _depthCrc(passes, cls));
  final body = crc == null ? null : m.body(crc);
  if (body == null) {
    return w.custom(
      null,
      crc == null ? 'no main pass' : 'no generated surface',
    );
  }
  final cut = body.indexOf('// The Mesh effect');
  final from = body.indexOf(
    RegExp(
      r'^#define SURFACE|^vec3 surfaceNormal|^void surface\(',
      multiLine: true,
    ),
    cut,
  );
  final to = body.indexOf('#ifndef SURF', from);
  if (cut < 0 || from < 0 || to < 0) {
    return w.custom(null, 'no generated surface');
  }
  final values = body.substring(0, cut), part = body.substring(from, to);
  final fit = standardFields(part, slot);
  final GltfMaterial out;
  if (fit.fields == null) {
    out = w.custom((values, part), fit.refusal!);
  } else {
    try {
      out = w.standard(fit.fields!, values);
    } on LaneError catch (e) {
      return _Writer(
        m,
        slot,
        buffers,
        mode,
        crc,
        _depthCrc(passes, cls),
      ).custom((values, part), e.why);
    }
  }
  return out..ownValues = sameValues(values, slot);
}

/// The CRC of the depth passes of blend class [cls]: pre-Z, the G-buffer
/// and the shadow share one CRC (formats/s2/shaders.md), taken in the order
/// G-buffer, pre-Z, shadow.
String? _depthCrc(List<Map> passes, int cls) {
  for (final type in const [5, 1, 2]) {
    for (final p in passes) {
      if (p['pass'] == type && p['blend'] == cls) return p['crc'] as String;
    }
  }
  return null;
}

class _Writer {
  _Writer(
    this.m,
    this.slot,
    this.buffers,
    this.mode,
    this.mainCrc,
    this.depthCrc,
  );
  final MaterialSource m;
  final Map<String, Object?> slot;
  final MaterialBuffers buffers;
  final int mode;
  final String? mainCrc, depthCrc;
  final used = <String>{};
  final runtime = <String, Object?>{};
  final empty = <String>[];

  /// The members of a custom surface or a vertex function that hold half of
  /// a UV transform that agents move, by member name: the transform's parts
  /// and runtime names and the half, 0 for its first four scalars and 1 for
  /// its last two.
  final transforms = <String, Object?>{};

  /// The lanes and the runtime names of each field that runtime parameters
  /// feed.
  final computed = <String, List<Lane>>{};
  final computedRuntime = <String, Object>{};
  int runtimeTransforms = 0;

  late final scalars = MaterialScalars(
    buffers.base,
    buffers.main,
    preShaderScalars(slot),
  );

  List<Map> get _textures => (slot['textures'] as List? ?? const []).cast();

  /// The material's own fields that every form has. The draw's switches
  /// take the chain's values as the renderer reads them, with their runtime
  /// names.
  Map<String, Object?> _own(String surface) {
    for (final (field, key) in _switches) {
      if (_runtimeOf(symbolConcat(_zero, key)) case final r?) {
        runtime[field] = r;
      }
    }
    if (m.material.legacyBlend case final k?) runtime['blend'] = _agentName(k);
    return {
      'effect': meshEffectName,
      'surface': surface,
      'lightingModel':
          lightingModels[keyEnum(
            m.chain,
            'Material - Light Model',
            3,
          ).clamp(0, lightingModels.length - 1)],
      'blend': ?lookBlendModes[mode],
      'lightGroup': ?_symbol(m.chain('Material - Light Group Key')),
      if (keyBool(m.chain, 'Material - Light Rim Enable', false))
        'rimLight': true,
      if (mainCrc != null && m.backFaces(mainCrc!)) 'twoSidedLighting': true,
      if (m.chain('Material - Visible') == false) 'visible': false,
      if (m.chain('Material - Shadow Cast Enable') == false)
        'shadowCast': false,
    };
  }

  static const _switches = [
    ('visible', 'Material - Visible'),
    ('shadowCast', 'Material - Shadow Cast Enable'),
  ];

  String _agentName(String key) => m.name(key) ?? key;

  /// The agent property that overrides parameter or texture [key], if any.
  String? _runtimeOf(String key) => switch (m.material.runtime[key]) {
    final String r => _agentName(r),
    _ => null,
  };

  /// A glTF texture info for texture [input] at [uv], or null when the input
  /// is empty or the slice lacks its texture. Throws [LaneError] for
  /// coordinates that glTF cannot hold.
  Map<String, Object?>? _info(String field, int input, List<Lane>? uv) {
    final file = buffers.textures[input];
    final index = file == null ? null : m.texture(file);
    final key = _textures.where((t) => t['input'] == input).firstOrNull?['key'];
    if (key is String) {
      if (_runtimeOf(key) case final r?) runtime[field] = r;
    }
    if (index == null) {
      empty.add(field);
      return null;
    }
    if (uv == null) return {'index': index};
    if (parameterKeys(slot, uv, _preInputs).any((k) => _runtimeOf(k) != null)) {
      runtimeTransforms++;
    }
    final UvAffine a;
    try {
      a = uvAffine(uv, scalars);
    } on LaneError catch (e) {
      throw LaneError('$field coordinates: ${e.why}');
    }
    final t = textureTransform(a.m);
    if (t == null) throw LaneError('$field coordinates shear');
    final set = m.uvSets['uv${a.set}'] ?? a.set;
    if (t.isNotEmpty) used.add('KHR_texture_transform');
    final moved = _moved(uv, a);
    return {
      'index': index,
      if (set != 0) 'texCoord': set,
      if (t.isNotEmpty || moved != null)
        'extensions': {
          if (t.isNotEmpty) 'KHR_texture_transform': t,
          if (moved != null) ownMaterialExtension: {'transform': moved},
        },
    };
  }

  /// The parts and runtime names of the UV transform that [uv], the affine
  /// map [a], reads as the exe writes it, where agents' properties move it.
  /// Null for coordinates that no such transform feeds.
  Map<String, Object?>? _moved(List<Lane> uv, UvAffine a) {
    for (final t in (slot['transforms'] as List? ?? const []).cast<Map>()) {
      final moved = _transformOf(t['prefix'] as String);
      if (moved == null) continue;
      final base = (t['flags'] as int) & 2 != 0;
      final rows = (t['rows'] as List).cast<int>();
      final buffer = base ? buffers.base : buffers.main;
      if (!readsTransformRows(uv, a, base ? 'B' : 'M', rows, buffer)) continue;
      return moved;
    }
    return null;
  }

  /// The parts and runtime names of the UV transform [prefix], or null where
  /// no agent's property moves it.
  Map<String, Object?>? _transformOf(String prefix) {
    final runtime = <String, String>{}, parts = <String, double>{};
    for (final part in uvTransformParts) {
      final key = symbolConcat(prefix, ' $part');
      if (_runtimeOf(key) case final r?) runtime[part] = r;
      if (m.chain(key) case final num v) parts[part] = v.toDouble();
    }
    if (runtime.isEmpty) return null;
    return {if (parts.isNotEmpty) 'parts': parts, 'runtime': runtime};
  }

  List<double> _values(StandardFields f, String field) =>
      _lanes(field, f.values[field]!);

  /// The values of [lanes] for [field]. A field that runtime parameters
  /// feed goes to the values function.
  List<double> _lanes(String field, List<Lane> lanes) {
    final keys = parameterKeys(slot, lanes, _preInputs);
    final over = [for (final k in keys) ?_runtimeOf(k)];
    if (over.isNotEmpty) {
      computed[field] = lanes;
      computedRuntime[field] = over.length == 1 ? over.single : over;
    }
    return [for (final l in lanes) scalars.value(l)];
  }

  late final _preInputs = preShaderInputsOf(slot);

  /// The standard form from the fields [f] and the Mesh body's pre-shader
  /// [values].
  GltfMaterial standard(StandardFields f, String values) {
    final defines = {
      for (final d in f.defines)
        d.split(' ')[1].split('(').first: d.split(' ').skip(2).join(' '),
    };
    bool has(String d) => defines.containsKey(d);
    final own = _own('standard');
    final exact = <String, Object?>{};
    final out = <String, Object?>{};
    final ext = <String, Object?>{};

    final base = f.textures.containsKey('base')
        ? _info('baseColorTexture', f.textures['base']!, f.uvs['base'])
        : null;
    final factor = has('STANDARD_BASE_FACTOR')
        ? _values(f, 'baseColorFactor')
        : f.textures.containsKey('base')
        ? [1.0, 1.0, 1.0]
        : [0.0, 0.0, 0.0];
    final opacity = has('STANDARD_OPACITY') ? _values(f, 'opacity')[0] : 1.0;
    final pbr = <String, Object?>{
      'baseColorTexture': ?base,
      'baseColorFactor': _unit([...factor, opacity], 'baseColorFactor', exact),
      'metallicFactor': 0.0,
    };
    out['pbrMetallicRoughness'] = pbr;
    final blends = has('STANDARD_ALPHA_BLEND');
    final tests = has('STANDARD_ALPHA_TEST');
    if (blends || tests) {
      if (!has('STANDARD_ALPHA_BASE') && base != null) {
        own['alphaFromBase'] = false;
      }
      out['alphaMode'] = blends ? 'BLEND' : 'MASK';
    }
    if (tests) {
      final ref = _values(f, 'alphaCutoff')[0];
      if (blends) {
        own['alphaCutoff'] = ref;
      } else if (ref >= 0) {
        out['alphaCutoff'] = ref;
      } else {
        out['alphaCutoff'] = 0.0;
        exact['alphaCutoff'] = ref;
      }
    }

    own['shading'] = f.lighting;
    if (f.lighting == 'unlit') {
      ext['KHR_materials_unlit'] = <String, Object?>{};
    }
    if (has('STANDARD_UNTINTED')) own['untinted'] = true;
    if (has('STANDARD_NORMALIZED')) own['normalized'] = true;

    // The normal is in the map's alpha, blue and green.
    if (f.textures.containsKey('normal')) {
      final n = _info('normalTexture', f.textures['normal']!, f.uvs['normal']);
      if (n != null) {
        out['normalTexture'] = {
          ...n,
          if (has('STANDARD_NORMAL_SCALE'))
            'scale': _values(f, 'normalScale')[0],
          'extensions': _withOwn(n, {'swizzle': 'wzy'}),
        };
      } else if (has('STANDARD_NORMAL_SCALE')) {
        // An empty normal map's scale, which the black it samples reads.
        own['normalScale'] = _values(f, 'normalScale')[0];
      }
    }

    final field = f.textures.containsKey('specularMask')
        ? 'specularMask'
        : 'specular';
    final specularMap = f.textures.containsKey(field)
        ? _info('specularColorTexture', f.textures[field]!, f.uvs[field])
        : null;
    final specular = <String, Object?>{};
    if (has('STANDARD_SPECULAR_FACTOR')) {
      specular['specularColorFactor'] = _nonNegative(
        _values(f, 'specularFactor'),
        'specularColorFactor',
        exact,
      );
    }
    if (specularMap != null) {
      specular['specularColorTexture'] = has('STANDARD_SPECULAR_RED')
          ? {
              ...specularMap,
              'extensions': _withOwn(specularMap, {'swizzle': 'xxx'}),
            }
          : specularMap;
    }
    if (f.lighting != 'unlit' && f.lighting != 'diffuse' ||
        specular.isNotEmpty) {
      ext['KHR_materials_specular'] = specular;
    }
    if (has('STANDARD_GLOSS')) {
      if (defines['STANDARD_GLOSS']!.startsWith('STANDARD_SPECULAR(')) {
        own['gloss'] = 'specularRed';
        pbr['roughnessFactor'] = 1.0;
      } else {
        final g = _values(f, 'gloss')[0];
        own['gloss'] = g;
        pbr['roughnessFactor'] = (1 - g.clamp(0.0, 1.0)).clamp(0.02, 1.0);
      }
    } else {
      pbr['roughnessFactor'] = 1.0;
    }
    if (f.lighting == 'cloth') {
      // A lobe power that the buffers do not hold leaves the field out and
      // keeps the material standard.
      if (_lobeLane() case final lane?) {
        try {
          own['lobePower'] = _lanes('lobePower', [lane])[0];
        } on LaneError {
          computed.remove('lobePower');
        }
      }
      ext['KHR_materials_sheen'] = {
        'sheenColorFactor':
            (specular['specularColorFactor'] as List?) ?? [1.0, 1.0, 1.0],
        'sheenRoughnessFactor': pbr['roughnessFactor'],
      };
    }

    if (has('STANDARD_EMISSIVE_FACTOR')) {
      final e = _values(f, 'emissiveFactor');
      final map = f.textures.containsKey('emissive')
          ? _info('emissiveTexture', f.textures['emissive']!, f.uvs['emissive'])
          : null;
      if (map != null) out['emissiveTexture'] = map;
      _emissive(e, out, ext, exact);
    }

    if (f.textures.containsKey('environment')) {
      final map = _info('environment', f.textures['environment']!, null);
      final mask = f.environmentMask;
      own['environment'] = {
        'texture': ?map,
        'intensity': _values(f, 'environmentFactor')[0],
        if (mask != null) 'mask': _maskCoordinates(mask.uv),
        if (has('STANDARD_ENVIRONMENT_EMISSIVE')) 'emissive': true,
      };
    }

    if (has('STANDARD_GLOW') ||
        has('STANDARD_GLOW_EMISSIVE') ||
        has('STANDARD_GLOW_ALPHA')) {
      own['glow'] = {
        if (has('STANDARD_GLOW')) 'factor': _values(f, 'glow')[0],
        if (has('STANDARD_GLOW_EMISSIVE')) 'emissive': true,
        if (has('STANDARD_GLOW_ALPHA')) 'alpha': true,
      };
    }
    ValuesFunction? fn;
    String? refused;
    if (computed.isNotEmpty) {
      try {
        fn = valuesFunction(values, computed, slot, m.name);
        own['values'] = {'function': fn.uri, 'fields': fn.fields};
        own['parameters'] = _parameters(fn.members);
      } on LaneError catch (e) {
        refused = e.why;
      } on FormatException catch (e) {
        refused = e.message;
      }
      if (fn == null) runtime.addAll(computedRuntime);
    }
    return _done(out, ext, own, exact, null, null)
      ..values = fn
      ..valuesRefusal = refused;
  }

  /// The values of the block's [members] from the material's buffers, by
  /// member name. Each member's runtime name goes into [runtime] and a
  /// member of a moved UV transform into [transforms].
  Map<String, Object?> _parameters(List<SurfaceMember> members) {
    final params = <String, Object?>{};
    for (final member in members) {
      final v = [
        for (final (b, i) in member.scalars)
          switch (b) {
            0 => _at(buffers.base, i),
            1 => _at(buffers.main, i),
            _ => _at(buffers.inputs, i),
          },
      ];
      params[member.name] = v.length == 1 ? v.single : v;
      final key = member.key.split('#').first;
      if (member.key.contains('#')) {
        if (_transformOf(key) case final t?) {
          transforms[member.name] = {
            ...t,
            'half': int.parse(member.key.split('#').last),
          };
        }
      }
      if (_runtimeOf(key) case final r?) {
        runtime[member.name] = r;
        if (!member.key.contains('#')) {
          if (_conversionOf(key) case final c?) conversions[member.name] = c;
        }
      }
    }
    return params;
  }

  /// The conversion that the renderer gives the value of parameter [key] on
  /// its way to the buffers: `power` scales it by log2 10 (property type 2),
  /// `gamma` raises its first three scalars to 2.2 (flag bit 0)
  /// [formats/s2/materials.md "Parameter values"].
  String? _conversionOf(String key) {
    for (final p in (slot['parameters'] as List? ?? const []).cast<Map>()) {
      if (p['key'] != key) continue;
      if (p['property'] == 2) return 'power';
      if ((p['flags'] as int) & 1 != 0) return 'gamma';
      return null;
    }
    return null;
  }

  /// The members' conversions of an agent's value, by member name.
  final conversions = <String, String>{};

  /// The lane of the sheen's lobe power that the main pass's programs read,
  /// a pre-shader's result or a parameter's scalar, or null for none.
  Lane? _lobeLane() {
    final at = mainCrc == null ? null : m.lobe(mainCrc!);
    if (at == null) return null;
    for (final MapEntry(:key, :value) in scalars.pre.entries) {
      if (value != at) continue;
      final dot = key.lastIndexOf('.');
      return LaneLeaf(key.substring(0, dot), int.parse(key.substring(dot + 1)));
    }
    return LaneLeaf(at.$1 == 0 ? 'B' : 'M', at.$2);
  }

  /// The vertex function of the material's depth programs and whether
  /// their alpha test takes the vertex colour's alpha, into [own]. Its
  /// members' values join `parameters`.
  void _vertex(Map<String, Object?> own, GltfMaterial g) {
    final stages = depthCrc == null ? null : m.depth(depthCrc!);
    if (stages == null) return;
    if (alphaTakesVertexColor(stages)) own['alphaFromVertexColor'] = true;
    final VertexFunction? v;
    try {
      v = vertexFunction(
        stages.vertexBody,
        slot,
        m.name,
        skinnedBody: m.depthSkinned(depthCrc!),
      );
    } on FormatException catch (e) {
      g.vertexRefusal = e.message;
      return;
    }
    if (v == null) return;
    g.vertex = v;
    own['vertex'] = v.uri;
    final params = _parameters(v.members);
    if (params.isNotEmpty) {
      own['parameters'] = {
        ...?(own['parameters'] as Map?)?.cast<String, Object?>(),
        ...params,
      };
    }
  }

  /// The coordinates of the environment's mask, a UV set with its transform
  /// or the sphere coordinates.
  Object _maskCoordinates(List<Lane> uv) {
    if (uv[0] == LaneLeaf('s.sphere', 0) && uv[1] == LaneLeaf('s.sphere', 1)) {
      return {'sphere': true};
    }
    final a = uvAffine(uv, scalars);
    final t = textureTransform(a.m);
    if (t == null) throw LaneError('environment mask coordinates shear');
    final set = m.uvSets['uv${a.set}'] ?? a.set;
    return {if (set != 0) 'texCoord': set, if (t.isNotEmpty) 'transform': t};
  }

  void _emissive(
    List<double> e,
    Map<String, Object?> out,
    Map<String, Object?> ext,
    Map<String, Object?> exact,
  ) {
    final top = e.fold(0.0, (a, b) => b > a ? b : a);
    if (e.any((v) => v < 0)) {
      out['emissiveFactor'] = [for (final v in e) v.clamp(0.0, 1.0)];
      exact['emissiveFactor'] = e;
      return;
    }
    if (top <= 1) {
      out['emissiveFactor'] = e;
      return;
    }
    final scaled = [for (final v in e) _f32(v / top)];
    out['emissiveFactor'] = scaled;
    ext['KHR_materials_emissive_strength'] = {'emissiveStrength': top};
    for (var i = 0; i < e.length; i++) {
      if (_f32(scaled[i] * top) != e[i]) {
        exact['emissiveFactor'] = e;
        break;
      }
    }
  }

  /// A custom surface from the body's [body] parts, or none for a material
  /// without a generated surface, which keeps its translated program.
  GltfMaterial custom((String, String)? body, String refusal) {
    CustomSurface? s;
    var why = refusal;
    if (body != null) {
      try {
        s = customSurface(
          body.$1,
          body.$2,
          slot,
          m.name,
          vertexBody: switch (mainCrc) {
            final c? => m.vertexBody(c),
            null => null,
          },
        );
      } on FormatException catch (e) {
        why = '$refusal; no custom surface: ${e.message}';
      }
    }
    final own = _own(s?.uri ?? 'translated');
    final out = <String, Object?>{};
    final pbr = <String, Object?>{
      'metallicFactor': 0.0,
      'roughnessFactor': 1.0,
    };
    out['pbrMetallicRoughness'] = pbr;
    // The textures of the standard roles, for a viewer.
    for (final t in _textures) {
      final key = t['key'] as String;
      final input = t['input'] as int;
      if (standardTextureKeys['base']!.contains(key) &&
          !pbr.containsKey('baseColorTexture')) {
        if (_info('baseColorTexture', input, null) case final i?) {
          pbr['baseColorTexture'] = i;
        }
      }
      if ((s?.flags.contains('normal') ?? false) &&
          (t['types'] as List? ?? const []).contains(16) &&
          !out.containsKey('normalTexture')) {
        if (_info('normalTexture', input, null) case final i?) {
          out['normalTexture'] = {
            ...i,
            'extensions': {
              ownMaterialExtension: {'swizzle': 'wzy'},
            },
          };
        }
      }
    }
    if (mode != 0 && mode != -1) {
      out['alphaMode'] = switch (blendClass(mode)) {
        1 => 'MASK',
        0 when mode < 5 => 'OPAQUE',
        _ => 'BLEND',
      };
    }
    if (s != null) {
      if (s.flags.isNotEmpty) own['flags'] = s.flags;
      final params = _parameters(s.members);
      if (params.isNotEmpty) own['parameters'] = params;
      final textures = <String, Object?>{};
      for (final MapEntry(key: input, value: role) in s.roles.entries) {
        if (_info(role, input, null) case final i?) textures[role] = i;
      }
      if (textures.isNotEmpty) own['textures'] = textures;
    }
    return _done(out, const {}, own, const {}, s, why);
  }

  GltfMaterial _done(
    Map<String, Object?> out,
    Map<String, Object?> ext,
    Map<String, Object?> own,
    Map<String, Object?> exact,
    CustomSurface? s,
    String? refusal,
  ) {
    // The glow field is present exactly where the compiled material may
    // write the glow target (MaterialSlot.glows). The builder picks the
    // program with that target by it.
    if (!m.material.slots[0]!.glows) {
      own.remove('glow');
    } else {
      own['glow'] ??= <String, Object?>{};
    }
    out['doubleSided'] = keyBool(m.chain, 'Material - Double Sided', false);
    final g = GltfMaterial(out, used, s, refusal)
      ..runtimeTransforms = runtimeTransforms;
    _vertex(own, g);
    if (conversions.isNotEmpty) own['conversions'] = conversions;
    if (exact.isNotEmpty) own['exact'] = exact;
    if (empty.isNotEmpty) own['emptyTextures'] = empty.toSet().toList();
    if (runtime.isNotEmpty) own['runtime'] = runtime;
    if (transforms.isNotEmpty) own['transforms'] = transforms;
    used
      ..addAll(ext.keys)
      ..add(ownMaterialExtension);
    out['extensions'] = {...ext, ownMaterialExtension: own};
    return g;
  }
}

double _at(List<double> l, int i) => i < l.length ? l[i] : 0;

/// The extensions of texture info [info] with [own] in its own extension.
Map<String, Object?> _withOwn(
  Map<String, Object?> info,
  Map<String, Object?> own,
) {
  final ext = {...?(info['extensions'] as Map?)?.cast<String, Object?>()};
  ext[ownMaterialExtension] = {
    ...?(ext[ownMaterialExtension] as Map?)?.cast<String, Object?>(),
    ...own,
  };
  return ext;
}

final _scratch = Float32List(1);
double _f32(double v) => (_scratch..[0] = v)[0];

/// [v] within glTF's [0, 1], the exact value kept in [exact] when it is not.
List<double> _unit(List<double> v, String name, Map<String, Object?> exact) {
  if (v.every((x) => x >= 0 && x <= 1)) return v;
  exact[name] = v;
  return [for (final x in v) x.clamp(0.0, 1.0)];
}

/// [v] at zero or above, the exact value kept in [exact] when it is not.
List<double> _nonNegative(
  List<double> v,
  String name,
  Map<String, Object?> exact,
) {
  if (v.every((x) => x >= 0)) return v;
  exact[name] = v;
  return [for (final x in v) x < 0 ? 0.0 : x];
}

/// A symbol value's 16 hex digits, or null for none or zero.
String? _symbol(Object? v) => switch (v) {
  {r'$sym': final String s} when symbolHex(s) != '0000000000000000' =>
    symbolHex(s),
  _ => null,
};

const _zero = '0000000000000000';
