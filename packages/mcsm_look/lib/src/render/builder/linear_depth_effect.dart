import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthRecord;
import 'shadow_effect.dart';

/// SceneForceLinearDepth's effect id and its dynamic bits ALPHA_TEST,
/// VAR_ALPHA and VAR_OUTPUT_DEPTH (formats/s2/shaders.md), which leave the
/// stages of the programs that the effect stands for as they are.
const _linearDepthEffect = 11, _dynamicBits = 1 << 17 | 1 << 18 | 1 << 20;

/// Returns the draw by `depth/linear_depth` of the slice's linear depth
/// program [key] with its pass [pass], or null when the effect does not
/// stand for it. It stands for a key with compute skinning and the three
/// dynamic bits alone, whose vertex stage reads the position and the first
/// UV set and no block of the material and whose pixel stage reads the
/// object's block and one material input. The draw binds that input as
/// Sampler_sMaterialInput0.
DepthEffect? linearDepthEffect(
  ShaderIndex index,
  ProgramKey key,
  ProgramPass pass,
) {
  if (key.effect != _linearDepthEffect ||
      key.dynamicBits & ~_dynamicBits != 0 ||
      key.staticBits & ~(skinningOn | skinningCompute) != 0) {
    return null;
  }
  final input = _inputOf[pass] ??= _readsOneTexture(index, pass);
  if (input < 0) return null;
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  return _made[skinned * 16 + input] ??= _make(skinned, input);
}

// alloc-cold: once per form and input.
DepthEffect _make(int skinned, int input) => (
  program: _forms.program([skinned]),
  vertex: skinned == 1 ? _skinnedVertex : _vertex,
  pixel: true,
  pixelRecord: _pixel,
  baseInput: input,
  baseName: 'Sampler_sMaterialInput$input',
  roles: false,
  library: null,
);

// By form and input, an input below 16.
final _made = List<DepthEffect?>.filled(32, null);

// alloc-cold: once per program pass.
int _readsOneTexture(ShaderIndex index, ProgramPass pass) {
  final vs = pass.vertex == null ? null : index.shaders[pass.vertex];
  final ps = pass.pixel == null ? null : index.shaders[pass.pixel];
  if (vs == null || ps == null || vs.textures.isNotEmpty) return -1;
  for (final a in vs.attributes) {
    if (!_inputs.contains('${a.semantic}${a.index}')) return -1;
  }
  for (final b in vs.blocks) {
    if (!_vertexBlocks.contains(b.name)) return -1;
  }
  if (ps.textures.length != 1) return -1;
  for (final b in ps.blocks) {
    if (b.name != 'BufferObject') return -1;
  }
  final input = _materialInput.firstMatch(ps.textures.single.name);
  return input == null || int.parse(input[1]!) >= 16
      ? -1
      : int.parse(input[1]!);
}

final _inputOf = Expando<int>('linear depth input');
const _inputs = {'POSITION0', 'TEXCOORD7', 'TEXCOORD0'};
const _vertexBlocks = {'BufferCamera', 'BufferObject', 'BufferInstance'};
final _materialInput = RegExp(r'^Sampler_sMaterialInput(\d+)$');
final _forms = EffectForms(effectTable['depth/linear_depth']!);

/// The blocks, inputs and texture of `depth/linear_depth`'s stages, which a
/// test keeps equal to their declarations. The builder binds them by name.
const linearDepthVertexInterface = '''
uniform BufferCamera {} Camera;
uniform BufferInstance {} Instance;
''';
const linearDepthPixelInterface = '''
uniform BufferObject {} Object;
uniform texture2D Sampler_sMaterialInput0;
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0
''';

const _object = 'uniform BufferObject {} Object;\n';
const _position = 'layout(location = 0) in vec4 vsi0_POSITION0;\n';
const _skinned = 'layout(location = 0) in vec3 vsi0_TEXCOORD7;\n';
const _uv = 'layout(location = 1) in vec2 vsi1_TEXCOORD0;\n';

final _vertex = depthRecord(
  '$linearDepthVertexInterface$_object$_position$_uv',
  'vertex',
);
final _skinnedVertex = depthRecord(
  '$linearDepthVertexInterface$_skinned$_uv',
  'vertex',
);
final _pixel = depthRecord(linearDepthPixelInterface, 'pixel');
