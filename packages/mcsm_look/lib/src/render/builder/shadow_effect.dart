import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/library_form.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../shader_source.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';

/// A mesh's draw by an effect of the app's `depth/` folder in place of the
/// slice's program: its program, the interface of its vertex stage, whether
/// it draws the effect's pixel stage and that stage's interface where it
/// binds anything. An alpha form binds the standard block and, as its base
/// texture, the material's texture [baseName] of input [baseInput]. Another
/// form has −1 and null. With [roles] the draw binds the standard block and
/// the material's textures by role, as mesh_clustered reads them. A library
/// form of mesh_clustered has its form's entry in the episode's library
/// index as [library]. A pulled pass draws the effect's form with `PULLED`
/// in place of the program.
typedef DepthEffect = ({
  EffectProgram program,
  ShaderRecord vertex,
  bool pixel,
  ShaderRecord? pixelRecord,
  int baseInput,
  String? baseName,
  bool roles,
  LibraryFormInfo? library,
});

/// SceneShadowMap's effect id and its dynamic bits VAR_CAMERA_CLIP_PLANES and
/// MESH_SHADOW_CASCADE (formats/s2/shaders.md).
const _shadowEffect = 12, _clipPlanes = 1 << 13, _cascade = 1 << 14;

/// Returns the draw by `depth/shadow` of the slice's program [key] with its
/// pass [pass], or null when the effect does not stand for it. A local
/// light's map draws without a pixel stage and a cascade with its depth
/// clamp. It stands for
/// a key with the clip planes, the cascade and compute skinning alone, whose
/// vertex stage reads no material block. A material that moves its vertices
/// reads its block there. Its program stays the slice's.
DepthEffect? shadowEffect(ShaderIndex index, ProgramKey key, ProgramPass pass) {
  if (key.effect != _shadowEffect ||
      key.dynamicBits & ~(_clipPlanes | _cascade) != 0 ||
      key.staticBits & ~(skinningOn | skinningCompute) != 0) {
    return null;
  }
  final plain = _plainVertex[pass] ??= _readsNoMaterial(index, pass);
  if (!plain) return null;
  final skinned = key.staticBits & skinningCompute != 0 ? 1 : 0;
  final cascade = key.dynamicBits & _cascade != 0 ? 1 : 0;
  final clip = key.dynamicBits & _clipPlanes != 0 ? 1 : 0;
  return _made[skinned * 4 + cascade * 2 + clip] ??= _make(
    skinned,
    cascade,
    clip,
  );
}

// alloc-cold: once per form.
DepthEffect _make(int skinned, int cascade, int clip) => (
  program: _forms.program([skinned], [cascade, clip]),
  vertex: skinned == 1 ? _skinnedVertex : _vertex,
  pixel: cascade == 1,
  pixelRecord: null,
  baseInput: -1,
  baseName: null,
  roles: false,
  library: null,
);

final _made = List<DepthEffect?>.filled(8, null);

// alloc-cold: once per program pass.
bool _readsNoMaterial(ShaderIndex index, ProgramPass pass) {
  final vs = pass.vertex == null ? null : index.shaders[pass.vertex];
  if (vs == null) return false;
  for (final b in vs.blocks) {
    if (b.name.startsWith('BufferMaterial')) return false;
  }
  return true;
}

final _plainVertex = Expando<bool>('shadow vertex reads no material');
final _forms = EffectForms(effectTable['depth/shadow']!);

/// The blocks, textures and input of `depth/shadow.vert` in its plain and
/// skinned forms, which a test keeps equal to its declarations. The builder
/// binds them by name. A skinned form reads no object or instance block.
String shadowEffectInterface({required bool skinned}) =>
    'uniform BufferCamera {} Camera;\n'
    '${skinned ? '' : 'uniform BufferObject {} Object;\n'}'
    '${skinned ? '' : 'uniform BufferInstance {} Instance;\n'}'
    'uniform BufferMeshBatch {} MeshBatch;\n'
    'uniform textureBuffer sBufferShadowCascades;\n'
    'uniform utextureBuffer sBufferStartInstance;\n';

final _vertex = ShaderRecord(
  shaderRecordFromSource(
    '${shadowEffectInterface(skinned: false)}'
        'layout(location = 0) in vec4 vsi0_POSITION0;\n',
    'vertex',
  ),
  const {},
);
final _skinnedVertex = ShaderRecord(
  shaderRecordFromSource(
    '${shadowEffectInterface(skinned: true)}'
        'layout(location = 0) in vec3 vsi0_TEXCOORD7;\n',
    'vertex',
  ),
  const {},
);
