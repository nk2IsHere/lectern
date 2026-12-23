/// A material as its glTF material describes it, for both seasons. It holds
/// the standard glTF fields, the KHR extensions and `MCSM_material`
/// (formats/port/material-extension.md). [readLookMaterial] reads it.
final class LookMaterial {
  LookMaterial._(Map<String, Object?> m, Map<String, Object?> own, _Doc doc)
    : effect = own['effect'] as String,
      surface = own['surface'] as String,
      lightModel = lightingModelIndex(own['lightingModel'] as String),
      shading = own['shading'] as String?,
      blendMode = _blendMode(own['blend'] as String?, m['alphaMode']),
      alphaCutoff =
          _exact(own, 'alphaCutoff') ??
          _num(own['alphaCutoff']) ??
          _num(m['alphaCutoff']),
      alphaFromBase = own['alphaFromBase'] != false,
      alphaFromVertexColor = own['alphaFromVertexColor'] == true,
      vertex = own['vertex'] as String?,
      conversions = ((own['conversions'] as Map?) ?? const {})
          .cast<String, String>(),
      doubleSided = m['doubleSided'] == true,
      visible = own['visible'] != false,
      castsShadow = own['shadowCast'] != false,
      rimLight = own['rimLight'] == true,
      twoSidedLighting = own['twoSidedLighting'] == true,
      untinted = own['untinted'] == true,
      normalized = own['normalized'] == true,
      base = doc.field(_pbr(m)['baseColorTexture']),
      baseColorFactor = _floats(
        (own['exact'] as Map?)?['baseColorFactor'] ??
            _pbr(m)['baseColorFactor'],
      ),
      normal =
          doc.field(m['normalTexture']) ??
          _empty(own, 'normalTexture', _emptyNormal),
      normalScale =
          _num((m['normalTexture'] as Map?)?['scale']) ??
          _num(own['normalScale']),
      specular =
          doc.field(
            _ext(m, 'KHR_materials_specular')?['specularColorTexture'],
          ) ??
          _empty(own, 'specularColorTexture', _emptyField),
      specularFactor = _floats(
        (own['exact'] as Map?)?['specularColorFactor'] ??
            _ext(m, 'KHR_materials_specular')?['specularColorFactor'],
      ),
      gloss = own['gloss'],
      lobePower = _num(own['lobePower']),
      emissive =
          doc.field(m['emissiveTexture']) ??
          _empty(own, 'emissiveTexture', _emptyField),
      emissiveFactor = _emissive(m, own),
      environment = _Environment.of(own['environment'], doc),
      glow = own['glow'] == null
          ? null
          : (own['glow'] as Map).cast<String, Object?>(),
      parameters = ((own['parameters'] as Map?) ?? const {})
          .cast<String, Object?>(),
      values = (own['values'] as Map?)?['function'] as String?,
      valueFields = {
        for (final f
            in ((own['values'] as Map?)?['fields'] as List?) ?? const [])
          f as String,
      },
      outline = (own['outline'] as Map?)?.cast<String, Object?>(),
      textures = {
        for (final MapEntry(:key, :value)
            in ((own['textures'] as Map?) ?? const {}).entries)
          key as String: doc.field(value)!,
      },
      emptyTextures = {
        for (final t in (own['emptyTextures'] as List?) ?? const [])
          t as String,
      },
      runtime = {
        for (final MapEntry(:key, :value)
            in ((own['runtime'] as Map?) ?? const {}).entries)
          key as String: value is List
              ? value.cast<String>()
              : [value as String],
      },
      transforms = {
        for (final MapEntry(:key, :value)
            in ((own['transforms'] as Map?) ?? const {}).entries)
          key as String: (
            MovedTransform.of(value)!,
            (value as Map)['half'] as int,
          ),
      },
      lightGroup = own['lightGroup'] as String?,
      flags = {
        for (final f in (own['flags'] as List?) ?? const []) f as String,
      };

  /// The standard material with the diffuse shading and the textures given
  /// that stands for [m], a material with a custom surface. Its runtime names
  /// are those of [m], with [names] for the texture fields that have another
  /// name there.
  LookMaterial.standardOf(
    LookMaterial m, {
    required Map<String, String> names,
    required this.base,
    this.normal,
    this.specular,
    this.gloss,
    this.emissive,
    this.environment,
    this.glow,
    this.alphaCutoff,
  }) : effect = m.effect,
       surface = 'standard',
       lightModel = m.lightModel,
       shading = 'diffuse',
       blendMode = m.blendMode,
       alphaFromBase = false,
       alphaFromVertexColor = false,
       vertex = null,
       conversions = m.conversions,
       doubleSided = m.doubleSided,
       visible = m.visible,
       castsShadow = m.castsShadow,
       rimLight = m.rimLight,
       twoSidedLighting = m.twoSidedLighting,
       untinted = m.untinted || m.flags.contains('untinted'),
       normalized = m.normalized || m.flags.contains('reflects'),
       baseColorFactor = null,
       normalScale = null,
       specularFactor = null,
       lobePower = null,
       emissiveFactor = null,
       parameters = m.parameters,
       values = null,
       valueFields = const {},
       outline = m.outline,
       textures = const {},
       emptyTextures = {
         for (final MapEntry(:key, :value) in names.entries)
           if (m.emptyTextures.contains(value)) key,
       },
       runtime = {
         ...m.runtime,
         for (final MapEntry(:key, :value) in names.entries)
           key: ?m.runtime[value],
       },
       transforms = const {},
       lightGroup = m.lightGroup,
       flags = m.flags;

  /// The effect that draws the material in the main pass.
  final String effect;

  /// `standard`, a custom surface as `<uri>#<function>` or `translated`.
  final String surface;

  /// The exe's light model by index, `unlit` 0 to `hybridCloth` 11.
  final int lightModel;

  /// The standard surface's lighting switch, or null for another surface.
  final String? shading;

  /// The exe's blend mode, 0 opaque to 14 (formats/telltale/visual/
  /// materials.md "Blend states").
  final int blendMode;

  /// The alpha test's cutoff, glTF's for a mask and our extension's for a
  /// blended material that tests its alpha too.
  final double? alphaCutoff;

  /// True where the alpha takes the base texture's alpha.
  final bool alphaFromBase;

  /// True where the depth passes' alpha test takes the vertex colour's
  /// alpha.
  final bool alphaFromVertexColor;

  /// The vertex function of a material that moves its vertices, as
  /// `<uri>#<function>`, or null.
  final String? vertex;

  /// The conversion of an agent's value for a member, `gamma` or `power`, by
  /// member name.
  final Map<String, String> conversions;
  final bool doubleSided, visible, castsShadow, rimLight;

  /// Whether the main pass flips the normal of a back face.
  final bool twoSidedLighting;
  final bool untinted, normalized;

  /// The texture fields. A normal, specular or emissive field whose input
  /// holds no texture reads the black of an empty input, with no texture
  /// file (an empty stem) at the first UV set.
  final TextureField? base, normal, specular, emissive;
  final List<double>? baseColorFactor, specularFactor, emissiveFactor;
  final double? normalScale;

  /// A number, `specularRed` or null.
  final Object? gloss;

  /// The specular lobe's exponent over the cosine of the reflection's angle.
  final double? lobePower;
  final EnvironmentField? environment;

  /// The glow's `factor`, `emissive` and `alpha`, or null when the material
  /// writes no glow.
  final Map<String, Object?>? glow;

  /// The block values of a custom surface or a values function by member
  /// name, and a custom surface's textures by sampler name.
  final Map<String, Object?> parameters;
  final Map<String, TextureField> textures;

  /// The values function as `<uri>#<function>`, or null, and the standard
  /// values it sets, such as `emissiveFactor`.
  final String? values;
  final Set<String> valueFields;

  /// The toon outline's `size`, `color`, `invertColor`, `minZSize` and
  /// `maxZSize`, or null for a material without one.
  final Map<String, Object?>? outline;

  /// The fields whose texture input holds no texture.
  final Set<String> emptyTextures;

  /// The agent properties that override each field, member or role.
  final Map<String, List<String>> runtime;

  /// The members of a custom surface or a vertex function that hold half of
  /// a UV transform that agents move, by member name, with the half: 0 for
  /// the transform's first four scalars, 1 for its last two.
  final Map<String, (MovedTransform, int)> transforms;
  final String? lightGroup;
  final Set<String> flags;

  /// Whether the material writes the glow target.
  bool get glows => glow != null;

  /// Whether the base colour's texture input holds no texture. The exe
  /// samples its static black there. [formats/s2/materials.md "Empty
  /// texture inputs"]
  bool get emptyBase =>
      base == null && emptyTextures.contains('baseColorTexture');

  /// The agent property that overrides [field], when exactly one does.
  String? runtimeOf(String field) => switch (runtime[field]) {
    [final one] => one,
    _ => null,
  };
}

/// One texture field of a material. It holds the texture's file stem, as
/// `textures/<stem>.ktx2` has it, its UV set, its `KHR_texture_transform`,
/// the channels it reads in place of red, green and blue and the UV
/// transform that an agent moves.
/// The field [field] of a material whose input holds no texture,
/// [empty], or null where `emptyTextures` does not list it.
TextureField? _empty(
  Map<String, Object?> own,
  String field,
  TextureField empty,
) => ((own['emptyTextures'] as List?) ?? const []).contains(field)
    ? empty
    : null;

const _emptyNormal = TextureField('', swizzle: 'wzy');
const _emptyField = TextureField('');

final class TextureField {
  const TextureField(
    this.stem, {
    this.texCoord = 0,
    this.transform,
    this.swizzle,
    this.moved,
  });
  final String stem;
  final int texCoord;
  final Map<String, Object?>? transform;
  final String? swizzle;
  final MovedTransform? moved;
}

/// A UV transform of a texture field that agents' properties move. [parts]
/// holds the material's own value of each part that it sets, by its name in
/// `uvTransformParts`, and [runtime] the agent property of each part that
/// one overrides.
final class MovedTransform {
  const MovedTransform(this.parts, this.runtime);
  final Map<String, double> parts;
  final Map<String, String> runtime;

  static MovedTransform? of(Object? v) {
    if (v is! Map) return null;
    return MovedTransform({
      for (final MapEntry(:key, :value)
          in ((v['parts'] as Map?) ?? const {}).entries)
        key as String: (value as num).toDouble(),
    }, (v['runtime'] as Map).cast<String, String>());
  }
}

/// The sphere map of a material, its intensity and the coordinates of its
/// mask.
final class EnvironmentField {
  const EnvironmentField(
    this.texture,
    this.intensity,
    this.mask,
    this.emissive,
  );
  final TextureField? texture;
  final double intensity;
  final Map<String, Object?>? mask;
  final bool emissive;
}

final class _Environment {
  static EnvironmentField? of(Object? v, _Doc doc) {
    if (v is! Map) return null;
    return EnvironmentField(
      doc.field(v['texture']),
      (v['intensity'] as num).toDouble(),
      (v['mask'] as Map?)?.cast<String, Object?>(),
      v['emissive'] == true,
    );
  }
}

/// The glTF extension of our own material fields.
const lookMaterialExtension = 'MCSM_material';

/// The exe's light models by index (`Material - Light Model`)
/// [formats/s2/shaders.md].
const lightingModels = [
  'unlit',
  'vertexLit',
  'diffuse',
  'phong',
  'phongGloss',
  'toon',
  'pbs',
  'pbs2',
  'cloth',
  'hair',
  'skin',
  'hybridCloth',
];

/// The blend modes that `alphaMode` lacks, by the exe's index
/// (formats/telltale/visual/materials.md "Blend states").
const lookBlendModes = {
  -1: 'default',
  2: 'alphaAlphaTest',
  4: 'inverseAlphaTest',
  5: 'add',
  6: 'multiply',
  7: 'inverseMultiply',
  8: 'alphaAdd',
  9: 'alphaSubtract',
  10: 'alphaInverseAlphaTest',
  11: 'addAlphaTest',
  12: 'addInverseAlphaTest',
  13: 'multiplyAlphaTest',
  14: 'multiplyInverseAlphaTest',
};

/// The index of light model [name]. Throws [FormatException] for a name
/// that is not one of [lightingModels].
int lightingModelIndex(String name) {
  final i = lightingModels.indexOf(name);
  if (i < 0) throw FormatException('unknown lighting model $name');
  return i;
}

/// Reads glTF material [material] of the document [doc] (its `textures` and
/// `images`). Returns null for a material without `MCSM_material`.
LookMaterial? readLookMaterial(
  Map<String, Object?> material,
  Map<String, Object?> doc,
) {
  final own = _ext(material, lookMaterialExtension);
  if (own == null) return null;
  return LookMaterial._(material, own, _Doc(doc));
}

final class _Doc {
  _Doc(Map<String, Object?> doc)
    : _textures = (doc['textures'] as List?) ?? const [],
      _images = (doc['images'] as List?) ?? const [];
  final List _textures, _images;

  TextureField? field(Object? info) {
    if (info is! Map) return null;
    final t = _textures[info['index'] as int] as Map;
    final uri = (_images[t['source'] as int] as Map)['uri'] as String;
    final ext = (info['extensions'] as Map?)?.cast<String, Object?>();
    final own = ext?[lookMaterialExtension] as Map?;
    return TextureField(
      _stemOf(uri),
      texCoord: (info['texCoord'] as int?) ?? 0,
      transform: (ext?['KHR_texture_transform'] as Map?)
          ?.cast<String, Object?>(),
      swizzle: own?['swizzle'] as String?,
      moved: MovedTransform.of(own?['transform']),
    );
  }
}

/// `../textures/<stem>.ktx2` as `<stem>`.
String _stemOf(String uri) {
  final slash = uri.lastIndexOf('/');
  final dot = uri.lastIndexOf('.');
  return uri.substring(slash + 1, dot > slash ? dot : uri.length);
}

Map<String, Object?> _pbr(Map<String, Object?> m) =>
    ((m['pbrMetallicRoughness'] as Map?) ?? const {}).cast<String, Object?>();

Map<String, Object?>? _ext(Map<String, Object?> m, String name) =>
    ((m['extensions'] as Map?)?[name] as Map?)?.cast<String, Object?>();

int _blendMode(String? blend, Object? alphaMode) {
  if (blend != null) {
    for (final MapEntry(:key, :value) in lookBlendModes.entries) {
      if (value == blend) return key;
    }
    throw FormatException('unknown blend mode $blend');
  }
  return switch (alphaMode) {
    'BLEND' => 1,
    'MASK' => 3,
    _ => 0,
  };
}

double? _num(Object? v) => (v as num?)?.toDouble();

double? _exact(Map<String, Object?> own, String field) =>
    _num((own['exact'] as Map?)?[field]);

List<double>? _floats(Object? v) =>
    v == null ? null : [for (final x in v as List) (x as num).toDouble()];

List<double>? _emissive(Map<String, Object?> m, Map<String, Object?> own) {
  if ((own['exact'] as Map?)?['emissiveFactor'] case final List e) {
    return _floats(e);
  }
  final e = _floats(m['emissiveFactor']);
  final s = _num(
    _ext(m, 'KHR_materials_emissive_strength')?['emissiveStrength'],
  );
  if (e == null || s == null) return e;
  return [for (final x in e) x * s];
}
