import '../materials/look_material.dart';
import '../materials/mesh_streams.dart';
import '../materials/program_choice.dart';
import '../materials/standard_block.dart';
import '../materials/t3_material.dart' show blendClass;
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthAlphaBlock, depthRecord;
import 'shadow_effect.dart';

/// Mesh's effect id and the features of its keys that mesh_clustered
/// stands for: compute skinning, the lightmap and HBAO of the static bits,
/// the light model's and the line depth's dynamic bits
/// (formats/s2/shaders.md "Features"). A key with MESH_SPECULAR_ENVIRONMENT
/// keeps the slice's program, as no draw of ours asks for it.
const _meshEffect = 0;
const _statics = skinningOn | skinningCompute | lgtTexture | allowHbao;
const _dynamic =
    envLighting | cinLighting | envKeyLight | enlTexture | lineDepthAlphaTest;

/// The values of SHADING by the description's `shading`.
const clusteredShading = {
  'unlit': 0,
  'diffuse': 1,
  'specular': 2,
  'cloth': 3,
  'water': 4,
};

/// The texture fields of the description that mesh_clustered binds by role,
/// as `Sampler_sMaterialInput0` to 4: the base, the normal map, the
/// specular map, the emissive map and the sphere map.
const clusteredRoles = 5;

/// Whether mesh_clustered draws [m]'s main pass: a standard material that
/// does not move its vertices, whose empty texture inputs are standard
/// fields and whose texture fields read at most two coordinates.
bool clusteredMaterial(LookMaterial m) => _takes[m] ??= _clustered(m);

// alloc-cold: once per material.
bool _clustered(LookMaterial m) {
  if (m.surface != 'standard' ||
      m.vertex != null ||
      !clusteredShading.containsKey(m.shading) ||
      !m.emptyTextures.every(_emptyRoles.contains)) {
    return false;
  }
  final block = standardBlock(m).buffer.asUint32List();
  return block[19] & standardSlotsOverflow == 0;
}

final _takes = Expando<bool>('mesh_clustered takes the material');

/// The fields whose empty input the effect reads as the black of an empty
/// input.
const _emptyRoles = {
  'baseColorTexture',
  'normalTexture',
  'specularColorTexture',
  'emissiveTexture',
  'environment',
};

/// The bits of the standard block's draw word for [m] drawn in blend mode
/// [blendMode]: an alpha blend does not clamp its colour, reads no ambient
/// occlusion and fades behind the transparent layer in front, as the
/// main pass's programs of that blend class do in every Mesh CRC of Ep201
/// and the treasure room.
int clusteredDrawBits(LookMaterial m, int blendMode) {
  final alpha = blendClass(blendMode) >= 2;
  return (m.twoSidedLighting ? StandardDraw.twoSided : 0) |
      (alpha ? StandardDraw.noClamp | StandardDraw.alphaLayer : 0) |
      (alpha ? 0 : StandardDraw.hbao);
}

/// Returns the program of mesh_clustered that stands for the slice's main
/// pass program [key] for the material [m] on the mesh [mesh], or null when
/// the effect does not stand for the key or the mesh lacks a stream that
/// the form reads. The static form follows the key's skinning, lightmap and
/// Enlighten, the mesh's tangents for a normal map, its second UV set, the
/// material's glow and its maps past the base and the sphere map, the
/// constants the key's light model, the
/// material's lighting model and its texture fields that change the
/// program's registers.
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect? clusteredEffect(ProgramKey key, LookMaterial m, MeshStreams mesh) {
  if (key.effect != _meshEffect ||
      key.staticBits & ~_statics != 0 ||
      key.dynamicBits & ~_dynamic != 0) {
    return null;
  }
  final skinned = key.staticBits & skinningCompute != 0;
  final lightmap = key.staticBits & lgtTexture != 0;
  final enlighten = key.dynamicBits & enlTexture != 0;
  if (mesh.attribute('TEXCOORD', 0) == null ||
      lightmap && mesh.attribute('TEXCOORD', 5) == null ||
      enlighten && mesh.attribute('TEXCOORD', 4) == null) {
    return null;
  }
  final tangent = mesh.attribute('TANGENT', 0) != null && m.normal != null;
  final uv1 = mesh.attribute('TEXCOORD', 1) != null;
  final specularMap = m.specular != null || m.gloss == 'specularRed';
  // The form's values, one bit each but SHADING's three, in the order of
  // [_staticNames] and [_constantNames].
  final form =
      _bit(skinned) |
      _bit(tangent) << 1 |
      _bit(uv1) << 2 |
      _bit(lightmap) << 3 |
      _bit(enlighten) << 4 |
      _bit(key.dynamicBits & cinLighting != 0) << 5 |
      _bit(m.glow != null) << 6 |
      _bit(key.dynamicBits & envLighting != 0) << 7 |
      _bit(key.dynamicBits & lineDepthAlphaTest != 0) << 8 |
      _bit(m.normal != null || specularMap || m.emissive != null) << 9 |
      _bit(key.dynamicBits & envKeyLight != 0) << 10 |
      _bit(m.normal != null) << 11 |
      _bit(specularMap) << 12 |
      _bit(m.emissive != null) << 13 |
      _bit(m.environment != null) << 14 |
      clusteredShading[m.shading]! << 15;
  return _made[form] ??= _make(form);
}

int _bit(bool b) => b ? 1 : 0;

const _staticNames = [
  'SKINNED',
  'TANGENT',
  'UV1',
  'LIGHTMAP',
  'ENLIGHTEN',
  'CIN_LIGHTING',
  'GLOW',
  'ENV_LIGHTING',
  'LINE_DEPTH',
  'MAPS',
];
const _constantNames = [
  'ENV_KEY_LIGHT',
  'NORMAL_MAP',
  'SPECULAR_MAP',
  'EMISSIVE_MAP',
  'ENVIRONMENT',
];

final _made = <int, DepthEffect>{};

// alloc-cold: once per form.
DepthEffect _make(int form) {
  final statics = {for (final (i, n) in _staticNames.indexed) n: form >> i & 1};
  final constants = {
    for (final (i, n) in _constantNames.indexed) n: form >> (10 + i) & 1,
    'SHADING': form >> 15,
  };
  return _effect(statics, constants);
}

// alloc-cold: once per form.
DepthEffect _effect(Map<String, int> statics, Map<String, int> constants) => (
  program: _forms.program(
    [for (final s in _info.statics) statics[s.name] ?? 0],
    [for (final c in _info.constants) constants[c.name] ?? 0],
  ),
  vertex: depthRecord(
    clusteredVertexInterface(
      skinned: statics['SKINNED'] == 1,
      tangent: statics['TANGENT'] == 1,
      uv1: statics['UV1'] == 1,
      enlighten: statics['ENLIGHTEN'] == 1,
      lightmap: statics['LIGHTMAP'] == 1,
      cinematic: statics['CIN_LIGHTING'] == 1,
    ),
    'vertex',
  ),
  pixel: true,
  pixelRecord: depthRecord(
    clusteredPixelInterface(
      lightmap: statics['LIGHTMAP'] == 1,
      enlighten: statics['ENLIGHTEN'] == 1,
      environment: statics['ENV_LIGHTING'] == 1,
      cinematic: statics['CIN_LIGHTING'] == 1,
      lineDepth: statics['LINE_DEPTH'] == 1,
      maps: statics['MAPS'] == 1,
    ),
    'pixel',
  ),
  roles: true,
  library: null,
);

final _info = effectTable['mesh/mesh_clustered']!;
final _forms = EffectForms(_info);

/// The blocks of mesh_clustered's vertex stage and its vertex inputs in the
/// form with the given static features, as `mesh/mesh_clustered.vert`
/// declares them, which a test keeps equal.
String clusteredVertexInterface({
  required bool skinned,
  required bool tangent,
  required bool uv1,
  required bool enlighten,
  required bool lightmap,
  required bool cinematic,
}) {
  // A skinned form with tangents reads the object only for Enlighten.
  final object = !skinned || !tangent || enlighten;
  final b = StringBuffer(
    'uniform BufferCamera {} Camera;\n'
    '${enlighten ? 'uniform BufferLightEnv {} LightEnv;\n' : ''}'
    '${enlighten ? 'uniform BufferLightAmbient {} LightAmbient;\n' : ''}'
    '${enlighten && cinematic ? 'uniform BufferLightCin {} LightCin;\n' : ''}'
    '${object ? 'uniform BufferObject {} Object;\n' : ''}'
    'uniform BufferInstance {} Instance;\n'
    '$depthAlphaBlock',
  );
  void input(int at, String type, String semantic) =>
      b.writeln('layout(location = $at) in $type vsi${at}_$semantic;');
  input(0, skinned ? 'vec3' : 'vec4', skinned ? 'TEXCOORD7' : 'POSITION0');
  input(1, 'vec3', 'NORMAL0');
  var at = 2;
  if (tangent) input(at++, 'vec4', 'TANGENT0');
  input(at++, 'vec2', 'TEXCOORD0');
  if (uv1) input(at++, 'vec2', 'TEXCOORD1');
  if (enlighten) input(at++, 'vec2', 'TEXCOORD4');
  if (lightmap) input(at++, 'vec2', 'TEXCOORD5');
  return b.toString();
}

/// The block, the textures and the sampler of a look's light of the
/// surroundings in a pixel stage.
const probeInterface = '''
uniform Probes {} Bounce;
uniform textureBuffer giProbes;
uniform texture2D giIrradiance;
uniform texture2D giDistance;
uniform utexture3D giCells;
uniform texture2D giSides;
uniform texture2D giSidesLamps;
uniform sampler s13;
#define giIrradiance_S s13
#define giDistance_S s13
''';

/// The blocks, textures and samplers of mesh_clustered's pixel stage in the
/// form with the given static features, as `mesh/mesh_clustered.frag`
/// declares them, or with [cascadeDepth] `mesh/mesh_lit.frag`, which a test
/// keeps equal.
String clusteredPixelInterface({
  required bool lightmap,
  required bool enlighten,
  required bool environment,
  required bool cinematic,
  required bool lineDepth,
  required bool maps,
  bool cascadeDepth = false,
  bool air = false,
  bool glass = false,
  bool bounce = false,
  bool ambient = false,
}) {
  final b = StringBuffer(
    'uniform BufferCamera {} Camera;\n'
    'uniform BufferScene {} Scene;\n'
    'uniform BufferLightEnv {} LightEnv;\n'
    '${enlighten && !bounce && !ambient ? '' : 'uniform BufferLightAmbient {} LightAmbient;\n'}'
    '${cinematic ? 'uniform BufferLightCin {} LightCin;\n' : ''}'
    '${environment ? 'uniform BufferLightEnvData_High {} LightEnvDataHigh;\n' : ''}'
    'uniform BufferObject {} Object;\n'
    '$depthAlphaBlock',
  );
  final inputs = maps ? const [0, 1, 2, 3, 4] : const [0, 4];
  for (final i in inputs) {
    b.writeln('uniform texture2D Sampler_sMaterialInput$i;');
  }
  b.writeln('uniform textureBuffer sBufferShadowCascades;');
  void sampled(String type, String name, int sampler) => b
    ..writeln('uniform $type $name;')
    ..writeln('uniform sampler s$sampler;')
    ..writeln('#define ${name}_S s$sampler');
  for (final i in inputs) {
    b
      ..writeln('uniform sampler s$i;')
      ..writeln('#define Sampler_sMaterialInput${i}_S s$i');
  }
  sampled('texture2DArray', 'Sampler_sEVSMShadow0', 5);
  if (cascadeDepth) {
    b
      ..writeln('uniform texture2D Sampler_sCascadeDepth;')
      ..writeln('uniform texture2D Sampler_sGlassShadow;')
      ..writeln('uniform texture2D Sampler_sLookTrace;')
      ..writeln('uniform texture2D Sampler_sLookTraceOther;');
    sampled('texture2D', 'Sampler_sLookMirror', 14);
  }
  b.writeln('uniform texture2D Sampler_HBAO;');
  if (environment) {
    b
      ..writeln('uniform utexture3D Sampler_sLightGrid;')
      ..writeln('uniform textureBuffer sLightEnvDepthParameters;');
    sampled('texture2DArray', 'Sampler_sLightEnvShadowGoboMap', 6);
  }
  if (cinematic) sampled('texture2D', 'Sampler_sEVSMShadow1', 7);
  if (enlighten) sampled('texture2DArray', 'Sampler_sEnlightenMap', 8);
  if (lightmap) sampled('texture2DArray', 'Sampler_sLightMap0', 9);
  if (lineDepth) sampled('texture2D', 'Sampler_sAlphaMeshLinearDepth', 10);
  if (air) sampled('texture3D', 'Sampler_sLookAir', 11);
  if (glass) {
    b.writeln('uniform texture2D Sampler_sLinearDepthMap;');
    sampled('texture2D', 'Sampler_sLookBehind', 12);
  }
  if (bounce) b.write(probeInterface);
  return b.toString();
}
