import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart'
    show ConstantTexture, SamplerState, TextureRef;

import '../materials/look_material.dart';
import '../materials/mesh_streams.dart';
import '../materials/program_choice.dart';
import '../materials/standard_block.dart';
import '../materials/t3_material.dart' show blendClass;
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthAlphaBlock, depthRecord;
import 'mesh_draws.dart' show textureNotRead;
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
/// does not move its vertices, whose empty texture inputs are its base at
/// most and whose texture fields read at most two coordinates.
bool clusteredMaterial(LookMaterial m) =>
    m.surface == 'standard' &&
    m.vertex == null &&
    clusteredShading.containsKey(m.shading) &&
    m.emptyTextures.every((t) => t == 'baseColorTexture') &&
    (_slotsFit[m] ??= _fits(m));

// alloc-cold: once per material.
bool _fits(LookMaterial m) {
  final block = standardBlock(m).buffer.asUint32List();
  return block[19] & standardSlotsOverflow == 0;
}

final _slotsFit = Expando<bool>('mesh_clustered slots fit');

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
/// Enlighten, the mesh's tangents and second UV set and the material's
/// glow, the constants the key's light model and the material's lighting
/// model.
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
  final tangent = mesh.attribute('TANGENT', 0) != null;
  final uv1 = mesh.attribute('TEXCOORD', 1) != null;
  final shading = clusteredShading[m.shading]!;
  int bit(bool b) => b ? 1 : 0;
  final statics = {
    'SKINNED': bit(skinned),
    'TANGENT': bit(tangent),
    'UV1': bit(uv1),
    'LIGHTMAP': bit(lightmap),
    'ENLIGHTEN': bit(enlighten),
    'GLOW': bit(m.glow != null),
  };
  final constants = {
    'LGT_TEXTURE': bit(lightmap),
    'ENV_LIGHTING': bit(key.dynamicBits & envLighting != 0),
    'CIN_LIGHTING': bit(key.dynamicBits & cinLighting != 0),
    'ENV_KEY_LIGHT': bit(key.dynamicBits & envKeyLight != 0),
    'ENL_TEXTURE': bit(enlighten),
    'LINE_DEPTH': bit(key.dynamicBits & lineDepthAlphaTest != 0),
    'SHADING': shading,
  };
  var form = 0;
  for (final v in [...statics.values, ...constants.values]) {
    form = form * 8 + v;
  }
  return _made[form] ??= _make(statics, constants);
}

final _made = <int, DepthEffect>{};

// alloc-cold: once per form.
DepthEffect _make(Map<String, int> statics, Map<String, int> constants) => (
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
    ),
    'vertex',
  ),
  pixel: true,
  pixelRecord: _pixel,
  baseInput: -1,
  baseName: null,
  roles: true,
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
}) {
  final b = StringBuffer(
    'uniform BufferCamera {} Camera;\n'
    'uniform BufferLightEnv {} LightEnv;\n'
    'uniform BufferLightAmbient {} LightAmbient;\n'
    'uniform BufferLightCin {} LightCin;\n'
    'uniform BufferObject {} Object;\n'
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

/// The blocks, textures and samplers of mesh_clustered's pixel stage, as
/// `mesh/mesh_clustered.frag` declares them, which a test keeps equal.
const clusteredPixelInterface = '''
uniform BufferCamera {} Camera;
uniform BufferScene {} Scene;
uniform BufferLightEnv {} LightEnv;
uniform BufferLightAmbient {} LightAmbient;
uniform BufferLightCin {} LightCin;
uniform BufferLightEnvData_High {} LightEnvDataHigh;
uniform BufferObject {} Object;
uniform BufferMaterialBase { uvec4 data[15]; } Standard;
uniform texture2D Sampler_sMaterialInput0;
uniform texture2D Sampler_sMaterialInput1;
uniform texture2D Sampler_sMaterialInput2;
uniform texture2D Sampler_sMaterialInput3;
uniform texture2D Sampler_sMaterialInput4;
uniform utexture3D Sampler_sLightGrid;
uniform textureBuffer sLightEnvDepthParameters;
uniform textureBuffer sBufferShadowCascades;
uniform texture2DArray Sampler_sEVSMShadow0;
uniform texture2D Sampler_sEVSMShadow1;
uniform texture2DArray Sampler_sLightEnvShadowGoboMap;
uniform texture2D Sampler_HBAO;
uniform texture2DArray Sampler_sEnlightenMap;
uniform texture2DArray Sampler_sLightMap0;
uniform texture2D Sampler_sAlphaMeshLinearDepth;
uniform sampler s0;
uniform sampler s1;
uniform sampler s2;
uniform sampler s3;
uniform sampler s4;
uniform sampler s5;
uniform sampler s6;
uniform sampler s7;
uniform sampler s8;
uniform sampler s9;
uniform sampler s10;
#define Sampler_sMaterialInput0_S s0
#define Sampler_sMaterialInput1_S s1
#define Sampler_sMaterialInput2_S s2
#define Sampler_sMaterialInput3_S s3
#define Sampler_sMaterialInput4_S s4
#define Sampler_sEVSMShadow0_S s5
#define Sampler_sEVSMShadow1_S s6
#define Sampler_sLightEnvShadowGoboMap_S s7
#define Sampler_sEnlightenMap_S s8
#define Sampler_sLightMap0_S s9
#define Sampler_sAlphaMeshLinearDepth_S s10
''';

final _pixel = depthRecord(clusteredPixelInterface, 'pixel');

/// The texture that a draw of mesh_clustered binds for the frame's texture
/// [name] that its light model does not read: a black array for the
/// lightmap and Enlighten, nothing for the lights' depth parameters.
(TextureRef, SamplerState?)? clusteredStandIn(String name) => switch (name) {
  'Sampler_sLightMap0' || 'Sampler_sEnlightenMap' => _blackArray,
  'sLightEnvDepthParameters' => textureNotRead,
  _ => null,
};

final (TextureRef, SamplerState?) _blackArray = (
  ConstantTexture('R8G8B8A8_UNORM', Uint8List(4), type: 'texture2DArray'),
  null,
);
