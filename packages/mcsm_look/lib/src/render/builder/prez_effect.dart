import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/look_material.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart';
import 'shadow_effect.dart';

/// ScenePreZ's effect id and its dynamic bit ALPHA_TEST
/// (formats/s2/shaders.md).
const _preZEffect = 9, _alphaTest = 1 << 17;

/// Returns the draw by `depth/prez` of the pre-Z program key [key] for the
/// material [m], or null when the effect does not draw it. It draws a key
/// with the alpha test and compute skinning alone: the plain form, the
/// position alone without a pixel stage, for a material whose depth passes
/// read none of its values ([depthPlain]), whose custom surface [discards]
/// where it has one, and the alpha form for a material that
/// [gBufferAlphaMaterial] takes, which binds the standard block and its
/// base texture by role.
DepthEffect? preZEffect(
  ProgramKey key,
  LookMaterial m, {
  required bool discards,
}) {
  if (!_preZKey(key)) return null;
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  if (depthPlain(m, discards: discards)) {
    return _made[skinned] ??= _make(skinned);
  }
  if (!gBufferAlphaMaterial(m)) return null;
  return _alphaMade[skinned] ??= _makeAlpha(skinned);
}

bool _preZKey(ProgramKey key) =>
    key.effect == _preZEffect &&
    key.dynamicBits & ~_alphaTest == 0 &&
    key.staticBits & ~(skinningOn | skinningCompute) == 0;

// alloc-cold: once per form.
DepthEffect _make(int skinned) => (
  program: _forms.program([skinned, 0]),
  vertex: skinned == 1 ? _skinnedVertex : _vertex,
  pixel: false,
  pixelRecord: null,
  roles: false,
  library: null,
);

// alloc-cold: once per form.
DepthEffect _makeAlpha(int skinned) => (
  program: _forms.program([skinned, 1]),
  vertex: skinned == 1 ? _alphaSkinnedVertex : _alphaVertex,
  pixel: true,
  pixelRecord: depthAlphaPixel,
  roles: true,
  library: null,
);

final _made = List<DepthEffect?>.filled(2, null);
final _alphaMade = List<DepthEffect?>.filled(2, null);

final _forms = EffectForms(effectTable['depth/prez']!);

/// The blocks and inputs of `depth/prez.vert`, which a test keeps equal to
/// its declarations. The builder binds them by name.
const preZEffectInterface = '''
uniform BufferCamera {} Camera;
uniform BufferObject {} Object;
uniform BufferInstance {} Instance;
''';

const _position = 'layout(location = 0) in vec4 vsi0_POSITION0;\n';
const _skinned = 'layout(location = 0) in vec3 vsi0_TEXCOORD7;\n';
const _uv = 'layout(location = 1) in vec2 vsi1_TEXCOORD0;\n';
const _camera = 'uniform BufferCamera {} Camera;\n';
const _instance = 'uniform BufferInstance {} Instance;\n';

final ShaderRecord _vertex = depthRecord(
  '$preZEffectInterface$_position',
  'vertex',
);
final ShaderRecord _skinnedVertex = depthRecord('$_camera$_skinned', 'vertex');
final ShaderRecord _alphaVertex = depthRecord(
  '$preZEffectInterface$depthAlphaBlock$_position$_uv',
  'vertex',
);
final ShaderRecord _alphaSkinnedVertex = depthRecord(
  '$_camera$_instance$depthAlphaBlock$_skinned$_uv',
  'vertex',
);
