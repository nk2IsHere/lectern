import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/library_form.dart';
import '../materials/look_material.dart';
import '../materials/program_choice.dart';
import '../materials/t3_material.dart' show blendClass;
import '../shader_index.dart';
import '../shader_source.dart';
import '../tables/effect_table.g.dart';
import 'effect_programs.dart';
import 'shadow_effect.dart';

/// SceneGBuffer's effect id and its dynamic bits ALPHA_TEST, VAR_ALPHA and
/// VAR_OUTPUT_DEPTH (formats/s2/shaders.md).
const _gBufferEffect = 13, _alphaTest = 1 << 17, _alpha = 1 << 18;
const _outputDepth = 1 << 20;

/// Returns the draw by `depth/gbuffer` of the G-buffer's program key [key]
/// for the material [m], or null when the effect does not draw it. It
/// draws a key with the alpha test, the depth output and compute skinning
/// alone: the plain form for a material whose G-buffer reads none of its
/// values ([depthPlain]), whose custom surface [discards] where it has one,
/// the alpha form for a material that [gBufferAlphaMaterial] takes, which
/// binds the standard block and its base texture by role. A pulled pass
/// draws the effect's form with `PULLED`.
DepthEffect? gBufferEffect(
  ProgramKey key,
  LookMaterial m, {
  required bool discards,
}) {
  if (!_gBufferKey(key)) return null;
  final form = _form(key);
  if (depthPlain(m, discards: discards)) {
    return _made[form] ??= _make(form >> 1, form & 1);
  }
  if (!gBufferAlphaMaterial(m)) return null;
  return _alphaMade[form] ??= _makeAlpha(form);
}

/// Whether the depth passes of [m] read none of its values: a material
/// without a vertex function that is standard and tests no alpha, whose
/// custom surface does not discard ([discards]), or without a surface of
/// its own in the opaque blend class, whose depth passes test no alpha.
bool depthPlain(LookMaterial m, {required bool discards}) =>
    m.vertex == null &&
    switch (m.surface) {
      'standard' => m.alphaCutoff == null,
      'translated' => blendClass(m.blendMode) == 0,
      _ => !discards,
    };

/// Whether the alpha form of a depth effect draws [m]: a standard material
/// that does not move its vertices and tests the alpha of its base texture
/// at the first UV set against its cutoff. A base input without a texture
/// samples the engine's black.
bool gBufferAlphaMaterial(LookMaterial m) =>
    m.vertex == null && depthLibraryAlpha(m);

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
  roles: false,
  library: null,
);

// alloc-cold: once per form.
DepthEffect _makeAlpha(int form) => (
  program: _forms.program([form >> 1, form & 1, 0, 1]),
  vertex: form >> 1 == 1 ? _alphaSkinnedVertex : _alphaVertex,
  pixel: true,
  pixelRecord: depthAlphaPixel,
  roles: true,
  library: null,
);

final _made = List<DepthEffect?>.filled(4, null);
final _alphaMade = List<DepthEffect?>.filled(4, null);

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
