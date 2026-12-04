import 'package:prismarine_frame/prismarine_frame.dart'
    show Attribute, ShaderRecord;

import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../shader_source.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'shadow_effect.dart';

/// SceneGBuffer's effect id and its dynamic bits ALPHA_TEST, VAR_ALPHA and
/// VAR_OUTPUT_DEPTH (formats/s2/shaders.md).
const _gBufferEffect = 13, _alphaTest = 1 << 17, _alpha = 1 << 18;
const _outputDepth = 1 << 20;

/// Returns the draw by `depth/gbuffer` of the slice's G-buffer program
/// [key] with its pass [pass], or null when the effect does not stand for
/// it. It stands for a key with the alpha test, the depth output and compute
/// skinning alone, whose stages read no block of the material and no
/// texture and whose vertex stage reads the position and the normal alone.
/// Such a program has no alpha to test and discards nothing. A pulled pass
/// draws the effect's form with `PULLED`.
DepthEffect? gBufferEffect(
  ShaderIndex index,
  ProgramKey key,
  ProgramPass pass,
) {
  if (key.effect != _gBufferEffect ||
      key.dynamicBits & ~(_alphaTest | _alpha | _outputDepth) != 0 ||
      key.staticBits & ~(skinningOn | skinningCompute) != 0) {
    return null;
  }
  final plain = _plain[pass] ??= _readsNoMaterial(index, pass);
  if (!plain) return null;
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  final depth = key.dynamicBits & _outputDepth != 0 ? 1 : 0;
  return _made[skinned * 2 + depth] ??= _make(skinned, depth);
}

// alloc-cold: once per form.
DepthEffect _make(int skinned, int depth) => (
  program: _forms.program([skinned, depth]),
  vertex: skinned == 1 ? _skinnedVertex : _vertex,
  pixel: true,
);

final _made = List<DepthEffect?>.filled(4, null);

// alloc-cold: once per program pass.
bool _readsNoMaterial(ShaderIndex index, ProgramPass pass) {
  final vs = pass.vertex == null ? null : index.shaders[pass.vertex];
  for (final a in vs?.attributes ?? const <Attribute>[]) {
    if (!_inputs.contains('${a.semantic}${a.index}')) return false;
  }
  for (final id in [pass.vertex, pass.pixel]) {
    final s = id == null ? null : index.shaders[id];
    if (s == null || s.textures.isNotEmpty) return false;
    for (final b in s.blocks) {
      if (b.name.startsWith('BufferMaterial')) return false;
    }
  }
  return true;
}

final _plain = Expando<bool>('G-buffer stages read no material');
const _inputs = {'POSITION0', 'NORMAL0', 'TEXCOORD7'};
final _forms = EffectForms(effectTable['depth/gbuffer']!);

/// The blocks and inputs of `depth/gbuffer.vert`, which a test keeps equal
/// to its declarations. The builder binds them by name.
const gBufferEffectInterface = '''
uniform BufferCamera {} Camera;
uniform BufferObject {} Object;
uniform BufferInstance {} Instance;
''';

final _vertex = ShaderRecord(
  shaderRecordFromSource(
    '${gBufferEffectInterface}layout(location = 0) in vec4 vsi0_POSITION0;\n'
        'layout(location = 1) in vec3 vsi1_NORMAL0;\n',
    'vertex',
  ),
  const {},
);
final _skinnedVertex = ShaderRecord(
  shaderRecordFromSource(
    'uniform BufferCamera {} Camera;\nuniform BufferObject {} Object;\n'
        'layout(location = 0) in vec3 vsi0_TEXCOORD7;\n'
        'layout(location = 1) in vec3 vsi1_NORMAL0;\n',
    'vertex',
  ),
  const {},
);
