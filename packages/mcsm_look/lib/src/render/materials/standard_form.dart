import 'dart:typed_data';

import '../constant_block.dart' show KeyValue;
import 'look_material.dart';
import 'preshader.dart';

/// The standard material that computes the same as a material with a custom
/// surface, for the light of a look.
final class StandardForm {
  StandardForm._(this.material, this.values, this.moving);

  /// The material, whose parameters are those of the custom surface.
  final LookMaterial material;

  /// The standard values of [material] from those parameters. The values
  /// `moving` and `movingMore` are those of the moving texture.
  final ValuesProgram values;

  /// The bit of the draw word for a second texture that moves over the surface
  /// and gives light, or 0. The material has it as its specular map
  /// (`bodies/lit_moving.glsl`).
  final int moving;

  /// The images of light under water, one after the other, times the base
  /// texture, and the shimmer of an enchantment.
  static const caustics = 1 << 12, shimmer = 1 << 13;

  /// Writes the values of the moving texture that [values] has computed into
  /// the standard block [block], in the rows of an environment's mask.
  static void putMoving(Map<String, Float32List> values, Uint8List block) {
    final rows = Float32List.sublistView(block);
    if (values['moving'] case final v?) rows.setAll(52, v);
    if (values['movingMore'] case final v?) rows.setAll(56, v);
  }
}

/// The standard forms of a custom surface. A surface that changes to a second
/// texture has a form for its rest before and one for its rest after the
/// change.
final class StandardForms {
  StandardForms._(this._of, this._forms);
  final LookMaterial _of;
  final List<StandardForm> _forms;

  /// Whether the form follows values that an agent can change.
  bool get rests => _forms.length > 1;

  /// Returns the form at the rest [rest] ([restAt]), or null for -1.
  StandardForm? formAt(int rest) => rest < 0 ? null : _forms[rest];

  /// The agent properties on which the rest depends.
  // alloc-cold: once per agent and material.
  List<String> get keys => [
    for (final member in _resting) ?_of.runtimeOf(member),
  ];

  /// Returns the number of the form for an agent with the properties [agent],
  /// or -1 during the change.
  int restAt(KeyValue agent) {
    if (!rests) return 0;
    for (var i = 0; i < _still.length; i++) {
      if (_valueOf(_still[i], agent) != 0) return -1;
    }
    for (var i = 0; i < _gone.length; i++) {
      if (_valueOf(_gone[i], agent) > 0) return -1;
    }
    final change = _valueOf(_change, agent);
    return change == 0
        ? 0
        : change == 1
        ? 1
        : -1;
  }

  double _valueOf(String member, KeyValue agent) {
    final own = _of.parameters[member];
    final name = _of.runtimeOf(member);
    return switch (name == null ? own : agent(name) ?? own) {
      final num v => v.toDouble(),
      _ => 0,
    };
  }
}

/// Returns the standard forms of [m], or null for a standard material and
/// for a custom surface that computes something else. The surfaces are known
/// by their textures and their parameters.
StandardForms? standardFormsOf(LookMaterial m) {
  if (m.surface == 'standard' || m.surface == 'translated') return null;
  // alloc: once per material
  return (_made[m] ??= (_make(m),)).$1;
}

final _made = Expando<(StandardForms?,)>('standard forms');

// alloc-cold: once per material.
StandardForms? _make(LookMaterial m) {
  if (m.vertex != null) return null;
  final textures = {...m.textures.keys, ...m.emptyTextures};
  final members = m.parameters.keys.toSet()..removeAll(_unread);
  for (final r in _rules) {
    if (!_same(textures, r.textures) || !_same(members, r.members)) continue;
    // The one transform that agents move is that of the moving texture.
    if (m.transforms.keys.any(
      (k) => !(r.moving?.transform.contains(k) ?? false),
    )) {
      continue;
    }
    final values = _programs[r.values] ??= ValuesProgram.parse(r.values);
    return StandardForms._(m, [
      for (final base in r.bases)
        StandardForm._(
          _material(m, base, r.moving),
          values,
          r.moving?.bit ?? 0,
        ),
    ]);
  }
  return null;
}

final _programs = <String, ValuesProgram>{};

bool _same(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

/// The parameters that a surface has for its enchantment and does not read
/// in its pixel stage.
const _unread = {'p721329d3', 'pf9f12ffa'};

/// The weights of the vertex colours in the change to the second texture,
/// which has a glowing edge.
const _still = ['pd73d8f11', 'p102cad2d', 'p52dc4cc6'];

/// The widths of the bands of noise, which show above 0.
const _gone = ['p8f04ec23', 'p7df158bc'];

/// The share of the second texture on the whole surface.
const _change = 'pbbb3676c';

const _resting = [..._still, ..._gone, _change];

const _glitch = {
  ..._resting, //
  'pa7b5b6b3', 'p97c53fe7', 'p069a457a', 'pc7732e83', 'pb056d5ca',
  'pd7ee326a', 'p7df158bcInput', 'p70b69e37',
  'emissiveColor', 'emissiveIntensity', 'pd08e4f69',
};

/// A texture that moves over a surface, the members of its transform, whose
/// first one has the transform's description, and its UV set.
typedef _Moving = ({
  int bit,
  String texture,
  List<String> transform,
  int texCoord,
});

typedef _Rule = ({
  Set<String> textures,
  Set<String> members,
  List<String> bases,
  String values,
  _Moving? moving,
});

const _Moving _caustics = (
  bit: StandardForm.caustics,
  texture: 'pde05c752',
  transform: ['p23b35c28Uv0', 'p23b35c28Uv1'],
  texCoord: 1,
);
const _causticMembers = {
  'emissiveColor', 'emissiveIntensity', 'pb3dfabd6', //
  'pf6dbb22d', 'p4d8cb8a1', 'p9ca308b9', 'p46d8ef0e', 'p2c81b8e0',
  'p4f960898', 'p24f0c881', 'pbff008c0', 'p23b35c28Uv0', 'p23b35c28Uv1',
};
const _warpTransform = ['pbffcfb13Uv0', 'pbffcfb13Uv1'];

const _glowing = {
  'emissiveColor', 'emissiveIntensity', 'pd08e4f69', 'pb3dfabd6', //
};
const _glitchBases = ['diffuseTexture', 'p603e2e34'];

const List<_Rule> _rules = [
  // The base texture times a colour with a map of its own light.
  (
    textures: {'diffuseTexture', 'emissiveTexture', 'environmentMap'},
    members: _glowing,
    bases: ['diffuseTexture'],
    values: _glowingValues,
    moving: null,
  ),
  // The same with a normal map and a specular map, whose red is the gloss.
  (
    textures: {
      'diffuseTexture', 'environmentMap', //
      'normalMapTexture', 'specularMapTexture',
    },
    members: _glowing,
    bases: ['diffuseTexture'],
    values: _glowingValues,
    moving: null,
  ),
  // The base texture with one alpha for the whole surface.
  (
    textures: {'diffuseTexture', 'environmentMap'},
    members: {
      'alphaRef', 'pa5e58d3cInput', //
      'emissiveColor', 'emissiveIntensity', 'pb3dfabd6',
    },
    bases: ['diffuseTexture'],
    values: _cutValues,
    moving: null,
  ),
  // A character that changes to a second texture behind noise and a glowing
  // edge, at rest before or after the change.
  (
    textures: {'diffuseTexture', 'p603e2e34', 'p448d5171'},
    members: _glitch,
    bases: _glitchBases,
    values: _restValues,
    moving: null,
  ),
  (
    textures: {'diffuseTexture', 'p603e2e34', 'p448d5171', 'emissiveTexture'},
    members: _glitch,
    bases: _glitchBases,
    values: _restValues,
    moving: null,
  ),
  // The base texture under water with images of the light on it, without and
  // with a map of its own light.
  (
    textures: {'diffuseTexture', 'environmentMap', 'pde05c752'},
    members: _causticMembers,
    bases: ['diffuseTexture'],
    values: _causticValues,
    moving: _caustics,
  ),
  (
    textures: {
      'diffuseTexture', 'environmentMap', 'pde05c752', //
      'emissiveTexture',
    },
    members: _causticMembers,
    bases: ['diffuseTexture'],
    values: _causticValues,
    moving: _caustics,
  ),
  // The base texture times a colour with an enchantment, without and with a
  // map of its own light.
  (
    textures: {'diffuseTexture', 'p845fb514'},
    members: {
      'p53622a97', 'pe673ae2e', 'pd08e4f69', 'p5998f9b3', 'p92b938c4', //
      ..._warpTransform,
    },
    bases: ['diffuseTexture'],
    values: _shimmerValues,
    moving: (
      bit: StandardForm.shimmer,
      texture: 'p845fb514',
      transform: _warpTransform,
      texCoord: 0,
    ),
  ),
  (
    textures: {'diffuseTexture', 'emissiveTexture', 'p845fb514'},
    members: {
      'emissiveColor', 'emissiveIntensity', 'pe673ae2e', 'pd08e4f69', //
      'p5998f9b3', 'p92b938c4', ..._warpTransform,
    },
    bases: ['diffuseTexture'],
    values: _glowingShimmerValues,
    moving: (
      bit: StandardForm.shimmer,
      texture: 'p845fb514',
      transform: _warpTransform,
      texCoord: 1,
    ),
  ),
];

const _glowingValues = '''
uniform Material_glowing {
  vec3 emissiveColor;
  float emissiveIntensity;
  vec3 pd08e4f69;
  float pb3dfabd6;
};
vec3 baseColorFactor_glowing;
vec3 emissiveFactor_glowing;
float environmentFactor_glowing;
void values_glowing() {
  baseColorFactor_glowing = pd08e4f69;
  emissiveFactor_glowing = emissiveColor * vec3(emissiveIntensity);
  environmentFactor_glowing = pb3dfabd6;
}
''';

const _cutValues = '''
uniform Material_cut {
  float alphaRef;
  float pa5e58d3cInput;
  vec3 emissiveColor;
  float emissiveIntensity;
  float pb3dfabd6;
};
float opacity_cut;
float alphaCutoff_cut;
vec3 emissiveFactor_cut;
float environmentFactor_cut;
void values_cut() {
  opacity_cut = pa5e58d3cInput;
  alphaCutoff_cut = alphaRef;
  emissiveFactor_cut = emissiveColor * vec3(emissiveIntensity);
  environmentFactor_cut = pb3dfabd6;
}
''';

const _restValues = '''
uniform Material_rest {
  vec3 emissiveColor;
  float emissiveIntensity;
  vec3 pd08e4f69;
};
vec3 baseColorFactor_rest;
vec3 emissiveFactor_rest;
void values_rest() {
  baseColorFactor_rest = pd08e4f69;
  emissiveFactor_rest = emissiveColor * vec3(emissiveIntensity);
}
''';

const _causticValues = '''
uniform Material_caustic {
  vec3 emissiveColor;
  float emissiveIntensity;
  float pb3dfabd6;
  float pf6dbb22d;
  vec3 p4d8cb8a1;
  float p9ca308b9;
  float p46d8ef0e;
  float p2c81b8e0;
  float p4f960898;
  float p24f0c881;
  float pbff008c0;
};
vec3 emissiveFactor_caustic;
vec3 specularFactor_caustic;
float environmentFactor_caustic;
vec4 moving_caustic;
vec4 movingMore_caustic;
void values_caustic() {
  emissiveFactor_caustic = emissiveColor * vec3(emissiveIntensity);
  specularFactor_caustic = p4d8cb8a1 * vec3(pf6dbb22d);
  environmentFactor_caustic = pb3dfabd6;
  moving_caustic = vec4(p2c81b8e0, p4f960898, p24f0c881, p46d8ef0e);
  movingMore_caustic = vec4(p9ca308b9, pbff008c0, 0.0, 0.0);
}
''';

const _shimmerValues = '''
uniform Material_shimmer {
  float pe673ae2e;
  vec3 pd08e4f69;
  vec3 p5998f9b3;
  float p92b938c4;
};
vec3 baseColorFactor_shimmer;
vec3 specularFactor_shimmer;
vec4 moving_shimmer;
void values_shimmer() {
  baseColorFactor_shimmer = pd08e4f69;
  specularFactor_shimmer = p5998f9b3 * vec3(p92b938c4);
  moving_shimmer = vec4(pe673ae2e, 0.35, 0.0, 0.0);
}
''';

const _glowingShimmerValues = '''
uniform Material_shimmer {
  vec3 emissiveColor;
  float emissiveIntensity;
  float pe673ae2e;
  vec3 pd08e4f69;
  vec3 p5998f9b3;
  float p92b938c4;
};
vec3 baseColorFactor_shimmer;
vec3 emissiveFactor_shimmer;
vec3 specularFactor_shimmer;
vec4 moving_shimmer;
void values_shimmer() {
  baseColorFactor_shimmer = pd08e4f69;
  emissiveFactor_shimmer = emissiveColor * vec3(emissiveIntensity);
  specularFactor_shimmer = p5998f9b3 * vec3(p92b938c4);
  moving_shimmer = vec4(pe673ae2e, 0.0, 0.35, 0.0);
}
''';

// alloc-cold: once per material and base.
LookMaterial _material(LookMaterial m, String base, _Moving? moving) {
  TextureField? field(String name) =>
      m.textures[name] ??
      (m.emptyTextures.contains(name) ? const TextureField('') : null);
  final specular = field('specularMapTexture');
  final moved = moving == null ? null : m.textures[moving.texture];
  final sphere = field('environmentMap');
  final emissive = field('emissiveTexture');
  return LookMaterial.standardOf(
    m,
    names: {
      'baseColorTexture': base,
      'normalTexture': 'normalMapTexture',
      'specularColorTexture': moving?.texture ?? 'specularMapTexture',
      'emissiveTexture': 'emissiveTexture',
      'environment': 'environmentMap',
    },
    base: field(base),
    normal: field('normalMapTexture'),
    specular: moved == null
        ? specular
        : TextureField(
            moved.stem,
            texCoord: moving!.texCoord,
            moved: m.transforms[moving.transform.first]?.$1,
          ),
    gloss: specular == null ? null : 'specularRed',
    emissive: emissive,
    // The sphere map adds to the surface's own light.
    environment: sphere == null
        ? null
        : EnvironmentField(sphere, 0, null, true),
    glow: emissive == null ? null : const {'emissive': true},
    alphaCutoff: (m.parameters['alphaRef'] as num?)?.toDouble(),
  );
}
