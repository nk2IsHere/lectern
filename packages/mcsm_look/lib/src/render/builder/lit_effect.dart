import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/look_material.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import 'clustered_effect.dart';
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthRecord;
import 'look_mirror.dart' show mirrorConstant;
import 'shadow_effect.dart';
import 'water_effect.dart' show drawsWater;

/// Whether a look draws a material with [values] with its own light in the
/// main pass, for the program [key] in blend mode [blendMode]. It takes the
/// diffuse and the specular shading of a standard surface under the
/// clustered lights, with or without a rig, or under a rig alone, opaque or
/// blended by its alpha.
/// A material that is made to blend draws so only when the look lists it.
bool litDraws(
  ProgramKey key,
  LookMaterial m,
  SurfaceValues values,
  int blendMode,
) {
  if (values.shipped ||
      m.surface != 'standard' ||
      m.shading != 'diffuse' && m.shading != 'specular' ||
      key.dynamicBits & (envLighting | cinLighting) == 0) {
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
/// vertex stage stays, as every pass of a mesh computes one position. With
/// [air] the draw blends and takes the look's air at its own depth, with
/// [adds] as one that adds its light to the scene. With [shipped] it keeps
/// the light of mesh_clustered. With [glass] it refracts the scene behind it.
/// With [bounce] the look's own light of the surroundings takes the place of
/// Enlighten and of the ambient colours. The lightmap stays for its lamps.
/// [reflect] chooses the march of its reflections ([SurfaceLook.reflections])
/// and [values] the form of the program ([litFormOf]) for a texture with a range
/// of brightness ([ranged]).
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect litEffect(
  DepthEffect had,
  ProgramKey key,
  LookMaterial m, {
  bool air = false,
  bool adds = false,
  bool shipped = false,
  bool glass = false,
  bool bounce = false,
  int reflect = 0,
  SurfaceValues? values,
  bool ranged = false,
}) {
  final shape = air || glass || !ranged || values == null
      ? 0
      : litFormOf(m, values);
  final lightmap = key.staticBits & lgtTexture != 0;
  final enlighten = key.dynamicBits & enlTexture != 0;
  final cinematic = key.dynamicBits & cinLighting != 0;
  // A character with a rig has the light that the scene gives it alone. The
  // look's light of the surroundings would tint the skin by the walls.
  if (cinematic) bounce = false;
  final maps =
      m.normal != null ||
      m.specular != null ||
      m.gloss == 'specularRed' ||
      m.emissive != null;
  final statics = {
    'LIGHTMAP': lightmap,
    'ENLIGHTEN': enlighten,
    'CIN_LIGHTING': cinematic,
    'MAPS': maps,
    'AIR': air,
    'GLASS': glass,
    'BOUNCE': bounce,
  };
  final pixel = _forms.program([
    for (final s in _info.statics) statics[s.name] ?? false ? 1 : 0,
  ]).pixel;
  final form =
      (lightmap ? 1 : 0) |
      (enlighten ? 2 : 0) |
      (maps ? 4 : 0) |
      (cinematic ? 8 : 0) |
      (air ? 16 : 0) |
      (glass ? 32 : 0) |
      (bounce ? 64 : 0);
  return (
    program: EffectProgram(
      had.program.vertex,
      pixel,
      _constantsOf(
        had,
        reflect,
        air: air,
        adds: adds,
        shipped: shipped,
        form: shape,
      ),
    ),
    vertex: had.vertex,
    pixel: true,
    pixelRecord: _records[form] ??= depthRecord(
      clusteredPixelInterface(
        lightmap: lightmap,
        enlighten: enlighten,
        environment: true,
        cinematic: cinematic,
        cascadeDepth: true,
        lineDepth: air,
        maps: maps,
        air: air,
        glass: glass,
        bounce: bounce,
      ),
      'pixel',
    ),
    roles: true,
    library: had.library,
  );
}

/// Whether the pixel stage [pixel] draws after the look's air of the opaque
/// surfaces.
bool takesAir(String? pixel) =>
    pixel != null &&
    (pixel.startsWith(litPrograms) &&
            (pixel.contains('.AIR_') || pixel.contains('.GLASS_')) ||
        pixel.startsWith('particle/') && pixel.contains('.AIR_') ||
        drawsWater(pixel));

/// Whether the pixel stage [pixel] reads the copy of the scene behind it.
bool takesBehind(String? pixel) =>
    pixel != null &&
    (drawsWater(pixel) ||
        pixel.startsWith(litPrograms) && pixel.contains('.GLASS_'));

/// Whether a blended draw of the program [key] in blend mode [blendMode] has
/// a form of mesh_lit that takes the look's air: a standard surface under the
/// clustered lights that covers the scene behind it or adds to it.
bool airDraws(ProgramKey key, LookMaterial m, int blendMode) =>
    m.surface == 'standard' &&
    key.dynamicBits & envLighting != 0 &&
    airBlend(blendMode) != 0;

/// The use of the look's air in blend mode [mode]: 1 for a mode that covers
/// the scene, 2 for one that adds to it and 0 for the others.
int airBlend(int mode) => switch (mode) {
  1 || 2 || 4 || 10 => 1,
  5 || 8 || 11 || 12 => 2,
  _ => 0,
};

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The constants of [had] with ADDS and SHIPPED after them in a form with
/// [air] and with REFLECT and FORM after those.
Float32List? _constantsOf(
  DepthEffect had,
  int reflect, {
  required bool air,
  required bool adds,
  required bool shipped,
  int form = 0,
}) {
  final own = had.program.constants;
  if (!air && reflect == 0 && form == 0) return own;
  final out = Float32List(
    form != 0
        ? _formConstant + 1
        : reflect == 0
        ? 8
        : mirrorConstant + 1,
  );
  if (own != null) out.setAll(0, own);
  if (air) {
    out
      ..[6] = adds ? 1 : 0
      ..[7] = shipped ? 1 : 0;
  }
  if (reflect != 0) out[mirrorConstant] = reflect.toDouble();
  if (form != 0) out[_formConstant] = form.toDouble();
  return out;
}

/// The id of the constant FORM of mesh_lit.
const _formConstant = 9;

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The form of mesh_lit for the opaque material [m] with the values [v]: 1 for
/// a block, 2 for one that lets light through and 0 for every other surface.
int litFormOf(LookMaterial m, SurfaceValues v) {
  final plain =
      m.blendMode != 1 &&
      v.glass == null &&
      !v.inverted &&
      !v.mixed &&
      v.emissive <= 0 &&
      v.emissiveArea == null;
  if (!plain) return 0;
  return v.subsurface > 0 ? 2 : 1;
}

// alloc-cold: a draw made anew, which a kept draw's frame does not make.
/// The constants of [had] with REFLECT.
Float32List? reflectConstants(DepthEffect had, int reflect) =>
    _constantsOf(had, reflect, air: false, adds: false, shipped: false);

/// The start of the ids of mesh_lit's pixel stages.
const litPrograms = 'mesh/mesh_lit.';

final _records = <int, ShaderRecord>{};
final _info = effectTable['mesh/mesh_lit']!;
final _forms = EffectForms(_info);
