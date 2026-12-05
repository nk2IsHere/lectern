import '../materials/look_material.dart';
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

/// Returns the draw by `depth/linear_depth` of the linear depth's program
/// key [key] for the material [m], or null when the effect does not draw
/// it. It draws a key with compute skinning and the three dynamic bits
/// alone for a standard material that does not move its vertices and
/// samples its base texture at the first UV set, whose alpha it writes
/// times the object's. The draw binds the base texture by role.
DepthEffect? linearDepthEffect(ProgramKey key, LookMaterial m) {
  if (key.effect != _linearDepthEffect ||
      key.dynamicBits & ~_dynamicBits != 0 ||
      key.staticBits & ~(skinningOn | skinningCompute) != 0 ||
      m.surface != 'standard' ||
      m.vertex != null ||
      !(m.base?.texCoord == 0 || m.emptyBase)) {
    return null;
  }
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  return _made[skinned] ??= _make(skinned);
}

// alloc-cold: once per form.
DepthEffect _make(int skinned) => (
  program: _forms.program([skinned]),
  vertex: skinned == 1 ? _skinnedVertex : _vertex,
  pixel: true,
  pixelRecord: _pixel,
  roles: true,
  library: null,
);

final _made = List<DepthEffect?>.filled(2, null);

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
