import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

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
/// [key], a cloud with a surface of the game's own with mesh_sky_cloud. The
/// vertex stage stays, as every pass of a mesh computes one position.
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect skyEffect(
  DepthEffect had,
  ProgramKey key,
  LookMaterial m,
  SkyPart part,
) {
  if (!had.roles) return part == SkyPart.clouds ? _cloud(had) : had;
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
      _forms.program([cinematic ? 1 : 0, environment ? 1 : 0]).pixel,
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
uniform texture2D Sampler_sMaterialInput1;
uniform sampler s1;
#define Sampler_sMaterialInput1_S s1
''';

final _records = <int, ShaderRecord>{};
final ShaderRecord _cloudRecord = depthRecord(skyCloudInterface, 'pixel');
final _forms = EffectForms(effectTable['mesh/mesh_sky']!);
final _cloudForms = EffectForms(effectTable['mesh/mesh_sky_cloud']!);
