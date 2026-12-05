import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart';
import 'shadow_effect.dart';

/// ScenePreZ's effect id and its dynamic bit ALPHA_TEST
/// (formats/s2/shaders.md).
const _preZEffect = 9, _alphaTest = 1 << 17;

/// Returns the draw by `depth/prez` of the slice's pre-Z program [key] with
/// its pass [pass], or null when the plain form does not stand for it. It
/// stands for a key with the alpha test and compute skinning alone, whose
/// program has no pixel stage and whose vertex stage reads no block of the
/// material and no texture and the position alone. The form draws without a
/// pixel stage, as the slice's program.
DepthEffect? preZEffect(ShaderIndex index, ProgramKey key, ProgramPass pass) {
  if (!_preZKey(key)) return null;
  final plain = _plain[pass] ??= _readsNoMaterial(index, pass);
  if (!plain) return null;
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  return _made[skinned] ??= _make(skinned);
}

/// Returns the material input that the slice's pre-Z program [key] with its
/// pass [pass] tests the alpha of, or −1 when the alpha form of
/// `depth/prez` does not stand for the program ([depthAlphaInput] for a key
/// of the plain form's bits).
int preZAlphaInput(ShaderIndex index, ProgramKey key, ProgramPass pass) =>
    _preZKey(key) ? depthAlphaInput(index, pass) : -1;

/// The alpha form of `depth/prez` for the program [key], whose pixel stage
/// reads the base texture as material input [input]. The draw binds the
/// standard block as BufferMaterialBase and that input as
/// Sampler_sMaterialInput0.
DepthEffect preZAlphaEffect(ProgramKey key, int input) {
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  return _alphaMade[skinned * 16 + input] ??= _makeAlpha(skinned, input);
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
  baseInput: -1,
  baseName: null,
  roles: false,
  library: null,
);

// alloc-cold: once per form and input.
DepthEffect _makeAlpha(int skinned, int input) => (
  program: _forms.program([skinned, 1]),
  vertex: skinned == 1 ? _alphaSkinnedVertex : _alphaVertex,
  pixel: true,
  pixelRecord: depthAlphaPixel,
  baseInput: input,
  baseName: 'Sampler_sMaterialInput$input',
  roles: false,
  library: null,
);

final _made = List<DepthEffect?>.filled(2, null);

// By form and input, an input below 16.
final _alphaMade = List<DepthEffect?>.filled(32, null);

// alloc-cold: once per program pass.
bool _readsNoMaterial(ShaderIndex index, ProgramPass pass) {
  if (pass.pixel != null) return false;
  final vs = pass.vertex == null ? null : index.shaders[pass.vertex];
  if (vs == null || vs.textures.isNotEmpty) return false;
  for (final a in vs.attributes) {
    if (!_inputs.contains('${a.semantic}${a.index}')) return false;
  }
  for (final b in vs.blocks) {
    if (b.name.startsWith('BufferMaterial')) return false;
  }
  return true;
}

final _plain = Expando<bool>('pre-Z stages read no material');
const _inputs = {'POSITION0', 'TEXCOORD7'};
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
