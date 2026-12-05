import 'package:prismarine_frame/prismarine_frame.dart'
    show Attribute, ShaderRecord;

import '../materials/look_material.dart';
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
/// [key] with its pass [pass], or null when the plain form does not stand
/// for it. It stands for a key with the alpha test, the depth output and
/// compute skinning alone, whose stages read no block of the material and
/// no texture and whose vertex stage reads the position and the normal
/// alone. Such a program has no alpha to test and discards nothing. A pulled
/// pass draws the effect's form with `PULLED`.
DepthEffect? gBufferEffect(
  ShaderIndex index,
  ProgramKey key,
  ProgramPass pass,
) {
  if (!_gBufferKey(key)) return null;
  final plain = _plain[pass] ??= _readsNoMaterial(index, pass);
  if (!plain) return null;
  final form = _form(key);
  return _made[form] ??= _make(form >> 1, form & 1);
}

/// Returns the material input that the slice's G-buffer program [key] with
/// its pass [pass] tests the alpha of, or −1 when the alpha form of
/// `depth/gbuffer` does not stand for the program ([depthAlphaInput] for a
/// key of the plain form's bits). The shipped stages of such a program test
/// the base texture's alpha as the effect's alpha form does (the census of
/// plan step C5).
int gBufferAlphaInput(ShaderIndex index, ProgramKey key, ProgramPass pass) =>
    _gBufferKey(key) ? depthAlphaInput(index, pass) : -1;

/// Returns the material input whose alpha the depth program pass [pass]
/// tests, or −1 when the alpha form of a depth effect does not stand for
/// it: its pixel stage reads the material's blocks and one material input
/// alone and its vertex stage reads the material's blocks, the position,
/// the normal and the first UV set.
int depthAlphaInput(ShaderIndex index, ProgramPass pass) =>
    _alphaInput[pass] ??= _readsAlpha(index, pass);

/// Whether the alpha form of a depth effect draws [m]: a standard material
/// that does not move its vertices and tests the alpha of its base texture
/// at the first UV set against its cutoff. A base input without a texture
/// samples the engine's black.
bool gBufferAlphaMaterial(LookMaterial m) =>
    m.surface == 'standard' &&
    m.vertex == null &&
    !m.alphaFromVertexColor &&
    m.alphaCutoff != null &&
    m.alphaFromBase &&
    (m.base?.texCoord == 0 || m.emptyBase);

/// The alpha form of `depth/gbuffer` for the program [key], whose pixel
/// stage reads the base texture as material input [input]. The draw binds
/// the standard block as BufferMaterialBase and that input as
/// Sampler_sMaterialInput0.
DepthEffect gBufferAlphaEffect(ProgramKey key, int input) {
  final form = _form(key);
  return _alphaMade[form * 16 + input] ??= _makeAlpha(form, input);
}

bool _gBufferKey(ProgramKey key) =>
    key.effect == _gBufferEffect &&
    key.dynamicBits & ~(_alphaTest | _alpha | _outputDepth) == 0 &&
    key.staticBits & ~(skinningOn | skinningCompute) == 0;

int _form(ProgramKey key) =>
    (key.staticBits & skinningCompute != 0 ? 2 : 0) +
    (key.dynamicBits & _outputDepth != 0 ? 1 : 0);

// alloc-cold: once per form.
DepthEffect _make(int skinned, int depth) => (
  program: _forms.program([skinned, depth]),
  vertex: skinned == 1 ? _skinnedVertex : _vertex,
  pixel: true,
  pixelRecord: null,
  baseInput: -1,
  baseName: null,
  roles: false,
  library: null,
);

// alloc-cold: once per form and input.
DepthEffect _makeAlpha(int form, int input) => (
  program: _forms.program([form >> 1, form & 1, 0, 1]),
  vertex: form >> 1 == 1 ? _alphaSkinnedVertex : _alphaVertex,
  pixel: true,
  pixelRecord: depthAlphaPixel,
  baseInput: input,
  baseName: 'Sampler_sMaterialInput$input',
  roles: false,
  library: null,
);

final _made = List<DepthEffect?>.filled(4, null);
// By form and input, an input below 16.
final _alphaMade = List<DepthEffect?>.filled(64, null);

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

// alloc-cold: once per program pass.
int _readsAlpha(ShaderIndex index, ProgramPass pass) {
  final vs = pass.vertex == null ? null : index.shaders[pass.vertex];
  final ps = pass.pixel == null ? null : index.shaders[pass.pixel];
  if (vs == null || ps == null || vs.textures.isNotEmpty) return -1;
  for (final a in vs.attributes) {
    if (!_alphaInputs.contains('${a.semantic}${a.index}')) return -1;
  }
  for (final b in vs.blocks) {
    if (!_alphaBlocks.contains(b.name)) return -1;
  }
  if (ps.blocks.isEmpty || ps.textures.length != 1) return -1;
  for (final b in ps.blocks) {
    if (!b.name.startsWith('BufferMaterial')) return -1;
  }
  final input = _materialInput.firstMatch(ps.textures.single.name);
  return input == null ? -1 : int.parse(input[1]!);
}

final _plain = Expando<bool>('G-buffer stages read no material');
final _alphaInput = Expando<int>('G-buffer alpha input');
const _inputs = {'POSITION0', 'NORMAL0', 'TEXCOORD7'};
const _alphaInputs = {'POSITION0', 'NORMAL0', 'TEXCOORD7', 'TEXCOORD0'};
const _alphaBlocks = {
  'BufferCamera',
  'BufferObject',
  'BufferInstance',
  'BufferMaterialBase',
  'BufferMaterialMain',
};
final _materialInput = RegExp(r'^Sampler_sMaterialInput(\d+)$');
final _forms = EffectForms(effectTable['depth/gbuffer']!);

/// The blocks and inputs of `depth/gbuffer.vert`, which a test keeps equal
/// to its declarations. The builder binds them by name.
const gBufferEffectInterface = '''
uniform BufferCamera {} Camera;
uniform BufferObject {} Object;
uniform BufferInstance {} Instance;
''';

/// The standard block of the alpha forms, `bodies/standard_block.glsl`.
const depthAlphaBlock =
    'uniform BufferMaterialBase { uvec4 data[15]; } Standard;\n';

/// The base texture of the alpha forms' pixel stages with its sampler, which
/// a test keeps equal to `depth/gbuffer.frag`'s and `depth/prez.frag`'s
/// declarations.
const depthAlphaPixelInterface = '''
uniform texture2D Sampler_sMaterialInput0;
uniform sampler s0;
#define Sampler_sMaterialInput0_S s0
''';

const _plainInputs =
    'layout(location = 0) in vec4 vsi0_POSITION0;\n'
    'layout(location = 1) in vec3 vsi1_NORMAL0;\n';
const _skinnedInputs =
    'layout(location = 0) in vec3 vsi0_TEXCOORD7;\n'
    'layout(location = 1) in vec3 vsi1_NORMAL0;\n';
const _uvInput = 'layout(location = 2) in vec2 vsi2_TEXCOORD0;\n';

/// [source]'s interface as the record of a stage [stage].
ShaderRecord depthRecord(String source, String stage) =>
    ShaderRecord(shaderRecordFromSource(source, stage), const {});

final _vertex = depthRecord('$gBufferEffectInterface$_plainInputs', 'vertex');
final _skinnedVertex = depthRecord(
  'uniform BufferCamera {} Camera;\nuniform BufferObject {} Object;\n'
      '$_skinnedInputs',
  'vertex',
);
final _alphaVertex = depthRecord(
  '$gBufferEffectInterface$depthAlphaBlock$_plainInputs$_uvInput',
  'vertex',
);
final _alphaSkinnedVertex = depthRecord(
  '$gBufferEffectInterface$depthAlphaBlock$_skinnedInputs$_uvInput',
  'vertex',
);

/// The interface of the alpha forms' pixel stages.
final depthAlphaPixel = depthRecord(depthAlphaPixelInterface, 'pixel');
