import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/library_form.dart';
import '../materials/look_material.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../sky_paint.dart';
import '../tables/effect_table.g.dart';
import 'clustered_effect.dart' show clusteredPixelInterface;
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthRecord;
import 'shadow_effect.dart';

/// Returns [had], the draw of a mesh of the sky, with the pixel stage that
/// draws it as [part] of the look's sky, or [had] itself for a material that
/// those stages do not take. A standard material draws with mesh_sky under
/// [key], a cloud whose surface of the game's own has the values that
/// mesh_sky_cloud reads by [layout] with that stage. The
/// vertex stage stays, as every pass of a mesh computes one position.
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect skyEffect(
  DepthEffect had,
  ProgramKey key,
  LookMaterial m,
  SkyPart part, {
  LibraryLayout? layout,
}) {
  if (!had.roles) {
    final cloud =
        part == SkyPart.clouds && layout != null && cloudBlock(layout) != null;
    return cloud ? _cloud(had) : had;
  }
  if (part == SkyPart.clouds ||
      key.staticBits & lgtTexture != 0 ||
      key.dynamicBits & enlTexture != 0 ||
      m.normal != null ||
      m.specular != null ||
      m.emissive != null) {
    return had;
  }
  final cinematic = key.dynamicBits & cinLighting != 0;
  final environment = key.dynamicBits & envLighting != 0;
  final own = had.program.constants;
  return (
    program: EffectProgram(
      had.program.vertex,
      skyDomeProgram(cinematic: cinematic, environment: environment).pixel,
      Float32List(7)
        ..setAll(0, own ?? const [])
        ..[6] = part.index.toDouble(),
    ),
    vertex: had.vertex,
    pixel: true,
    pixelRecord: _records[(cinematic ? 1 : 0) | (environment ? 2 : 0)] ??=
        depthRecord(
          skyPixelInterface(cinematic: cinematic, environment: environment),
          'pixel',
        ),
    roles: true,
    library: had.library,
  );
}

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect _cloud(DepthEffect had) => (
  program: EffectProgram(
    had.program.vertex,
    _cloudForms.program().pixel,
    had.program.constants,
  ),
  vertex: had.vertex,
  pixel: true,
  pixelRecord: _cloudRecord,
  roles: false,
  library: had.library,
);

/// The blocks, textures and samplers of `mesh/mesh_sky.frag` in the form with
/// the given static features, which a test keeps equal.
String skyPixelInterface({
  required bool cinematic,
  required bool environment,
}) =>
    '${clusteredPixelInterface(lightmap: false, enlighten: false, environment: environment, cinematic: cinematic, lineDepth: false, maps: false)}'
    'uniform LookSky {} skyBlock;\n';

/// The same of `mesh/mesh_sky_cloud.frag`.
const skyCloudInterface = '''
uniform BufferCamera {} Camera;
uniform BufferObject {} Object;
uniform LookSky {} skyBlock;
uniform BufferCloud { uvec4 at; } Cloud;
uniform BufferMaterialMain { uvec4 data[3]; } Library;
uniform texture2D Sampler_sMaterialInput1;
uniform sampler s1;
#define Sampler_sMaterialInput1_S s1
uniform texture2D Sampler_sMaterialInput2;
uniform sampler s2;
#define Sampler_sMaterialInput2_S s2
''';

/// The members of a cloud's surface that place its fade map, the metres across
/// it, its offsets and the factor of its alpha, whose names the game's data
/// leaves out.
const _cloudMembers = ['p29812e14', 'p9e88f231', 'p5999d00d', 'pa5e58d3c'];

/// The block `BufferCloud` with the words of these members in the block of
/// [layout], or null for a surface without them.
Uint8List? cloudBlock(LibraryLayout layout) =>
    // alloc: once per surface
    (_cloudBlocks[layout] ??= (_newCloudBlock(layout),)).$1;

final _cloudBlocks = Expando<(Uint8List?,)>('cloud blocks');

// alloc-cold: once per surface.
Uint8List? _newCloudBlock(LibraryLayout layout) {
  if (!layout.needs.data || layout.samplers.length < 3) return null;
  final words = Uint32List(4);
  for (final (i, name) in _cloudMembers.indexed) {
    final m = layout.members.where((m) => m.name == name).firstOrNull;
    if (m == null || m.at >= 12) return null;
    words[i] = m.at;
  }
  return layout.rows < 3 ? null : words.buffer.asUint8List();
}

final _records = <int, ShaderRecord>{};
final ShaderRecord _cloudRecord = depthRecord(skyCloudInterface, 'pixel');
final _forms = EffectForms(effectTable['mesh/mesh_sky']!);

/// The form of `mesh/mesh_sky` for a dome with these lights. The features of
/// the vertex stage have places in the same list.
EffectProgram skyDomeProgram({
  required bool cinematic,
  required bool environment,
}) => _forms.program([
  for (final s in _forms.effect.statics)
    switch (s.name) {
      'CIN_LIGHTING' => cinematic ? 1 : 0,
      'ENV_LIGHTING' => environment ? 1 : 0,
      _ => 0,
    },
]);
final _cloudForms = EffectForms(effectTable['mesh/mesh_sky_cloud']!);
