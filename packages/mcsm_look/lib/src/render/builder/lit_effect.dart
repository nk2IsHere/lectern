import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/look_material.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import 'clustered_effect.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthRecord;
import 'shadow_effect.dart';

/// True lets a skinned draw take the look's light too. The rigs that light a
/// character need the form of mesh_lit with CIN_LIGHTING.
const litCharacters = false;

/// Whether a look draws a material with [values] with its own light in the
/// main pass, for the program [key] in blend mode [blendMode]. It takes the
/// diffuse and the specular shading of a standard surface under the
/// clustered lights, opaque or blended by its alpha. A material that is made
/// to blend draws so only when the look lists it.
bool litDraws(
  ProgramKey key,
  LookMaterial m,
  SurfaceValues values,
  int blendMode,
) {
  if (values.shipped ||
      m.surface != 'standard' ||
      m.shading != 'diffuse' && m.shading != 'specular' ||
      key.dynamicBits & envLighting == 0 ||
      key.dynamicBits & cinLighting != 0 ||
      key.staticBits & skinningCompute != 0 && !litCharacters) {
    return false;
  }
  return switch (blendMode) {
    0 || 3 => true,
    // An opaque material that fades keeps the light that it had.
    1 => values.listed || m.blendMode != 1,
    _ => false,
  };
}

/// Returns [had], a draw of the standard surface by mesh_clustered or by a
/// library form with a vertex function, with the pixel stage mesh_lit. The
/// vertex stage stays, as every pass of a mesh computes one position.
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect litEffect(DepthEffect had, ProgramKey key, LookMaterial m) {
  final lightmap = key.staticBits & lgtTexture != 0;
  final enlighten = key.dynamicBits & enlTexture != 0;
  final maps =
      m.normal != null ||
      m.specular != null ||
      m.gloss == 'specularRed' ||
      m.emissive != null;
  final statics = {'LIGHTMAP': lightmap, 'ENLIGHTEN': enlighten, 'MAPS': maps};
  final pixel = _forms.program([
    for (final s in _info.statics) statics[s.name] ?? false ? 1 : 0,
  ]).pixel;
  final form = (lightmap ? 1 : 0) | (enlighten ? 2 : 0) | (maps ? 4 : 0);
  return (
    program: EffectProgram(had.program.vertex, pixel, had.program.constants),
    vertex: had.vertex,
    pixel: true,
    pixelRecord: _records[form] ??= depthRecord(
      clusteredPixelInterface(
        lightmap: lightmap,
        enlighten: enlighten,
        environment: true,
        cinematic: false,
        lineDepth: false,
        maps: maps,
      ),
      'pixel',
    ),
    roles: true,
    library: had.library,
  );
}

/// The start of the ids of mesh_lit's pixel stages.
const litPrograms = 'mesh/mesh_lit.';

final _records = <int, ShaderRecord>{};
final _info = effectTable['mesh/mesh_lit']!;
final _forms = EffectForms(_info);
