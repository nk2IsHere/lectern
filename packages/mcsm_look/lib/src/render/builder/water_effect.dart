import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show ShaderRecord;

import '../materials/library_form.dart';
import '../materials/program_choice.dart';
import '../shader_index.dart';
import '../surface_look.dart';
import '../tables/effect_table.g.dart';
import 'clustered_effect.dart' show clusteredPixelInterface, probeInterface;
import 'effect_programs.dart';
import 'gbuffer_effect.dart' show depthRecord;
import 'lit_effect.dart' show reflectConstants;
import 'shadow_effect.dart';

/// The members of the game's water surfaces in the order of the words of
/// `bodies/look_water.glsl`. A word with two names has the first that the
/// surface has.
const waterMembers = [
  ['p7a0ec328'], ['p4b8cc387'], ['p4e2bbf3b'], ['pf49625b5Uv0'], //
  ['pb7ad9075', 'p30d9bbdd'], ['p8c9de1bb'], ['p893a9d07'], ['pdeb20216Uv0'],
  ['pf49625b5Uv1'], ['pdeb20216Uv1'], ['p91bb20a5Uv0'], ['p91bb20a5Uv1'],
  ['pf705fa3a'], ['pa28179b2'], ['p4c35f9eb'], ['p56ed4260'],
  ['p70d8ec01'], ['emissiveColor'], //
];

/// The rows of a surface's block that the effect declares.
const waterRows = 16;

/// Whether [layout] is one of the game's water surfaces. They sample a normal
/// map and a texture and have a colour, two moving layers of waves and an
/// alpha that grows with the angle.
bool waterSurface(LibraryLayout layout) =>
    layout.samplers.length == 2 &&
    layout.samplers[0] == 'pb9071b79' &&
    layout.samplers[1] == 'diffuseTexture' &&
    layout.rows <= waterRows &&
    const [
      'p70d8ec01',
      'pf49625b5Uv0',
      'pdeb20216Uv0',
      'p91bb20a5Uv0',
      'pa28179b2',
    ].every((n) => layout.members.any((m) => m.name == n));

/// Returns [had], a library form's draw of a water surface with [layout] for
/// the program [key], with the pixel stage mesh_water. [air] is true in a
/// look with air, [bounce] in one
/// with probes, and [reflect] chooses the march of its reflections.
// alloc-cold: a draw made anew, which a kept draw's frame does not make.
DepthEffect waterEffect(
  DepthEffect had,
  ProgramKey key,
  LibraryLayout layout, {
  required bool air,
  required bool bounce,
  int reflect = 0,
}) {
  final lightmap = key.staticBits & lgtTexture != 0;
  final enlighten = key.dynamicBits & enlTexture != 0;
  final cinematic = key.dynamicBits & cinLighting != 0;
  final statics = {
    'LIGHTMAP': lightmap,
    'ENLIGHTEN': enlighten,
    'CIN_LIGHTING': cinematic,
    'AIR': air,
    'BOUNCE': bounce,
  };
  final form =
      (lightmap ? 1 : 0) |
      (enlighten ? 2 : 0) |
      (cinematic ? 4 : 0) |
      (air ? 8 : 0) |
      (bounce ? 16 : 0);
  return (
    program: EffectProgram(
      had.program.vertex,
      _forms.program([
        for (final s in _info.statics)
          s.name == 'DATA' ? _data(layout) : (statics[s.name] ?? false ? 1 : 0),
      ]).pixel,
      reflectConstants(had, reflect),
    ),
    vertex: had.vertex,
    pixel: true,
    pixelRecord: _records[form] ??= depthRecord(
      waterPixelInterface(
        lightmap: lightmap,
        enlighten: enlighten,
        cinematic: cinematic,
        air: air,
        bounce: bounce,
      ),
      'pixel',
    ),
    roles: false,
    library: had.library,
  );
}

/// The blocks, textures and samplers of `mesh/mesh_water.frag` in the form
/// with the given static features, which a test keeps equal.
String waterPixelInterface({
  required bool lightmap,
  required bool enlighten,
  required bool cinematic,
  required bool air,
  bool bounce = false,
}) {
  final b = StringBuffer(
    clusteredPixelInterface(
          lightmap: lightmap,
          enlighten: enlighten,
          environment: true,
          cinematic: cinematic,
          cascadeDepth: true,
          lineDepth: false,
          maps: false,
          ambient: bounce,
        )
        // The sphere map's input has the place of the water's own texture.
        .replaceAll('Sampler_sMaterialInput4', 'Sampler_sMaterialInput1')
        .replaceAll('s4;', 's1;')
        .replaceAll('Input1_S s4', 'Input1_S s1'),
  );
  void sampled(String type, String name, int sampler) => b
    ..writeln('uniform $type $name;')
    ..writeln('uniform sampler s$sampler;')
    ..writeln('#define ${name}_S s$sampler');
  b
    ..writeln('uniform BufferWater { vec4 data[7]; } Water;')
    ..writeln('uniform BufferMaterialMain { uvec4 data[$waterRows]; } Library;')
    ..writeln('uniform texture2D Sampler_sLinearDepthMap;');
  if (air) sampled('texture3D', 'Sampler_sLookAir', 10);
  sampled('texture2D', 'Sampler_sLookBehind', 11);
  if (bounce) b.write(probeInterface);
  return b.toString();
}

/// What the vertex stage's last output holds. 1 is coordinates that it has
/// moved, 2 is the painted colour whose alpha fades the edge of the water.
int _data(LibraryLayout layout) =>
    !layout.needs.data ? 0 : (layout.needs.color ? 2 : 1);

/// Returns the block BufferWater of a surface with [layout] and the values
/// [v] of the look. The block of a surface stays the same object.
Uint8List waterBlock(LibraryLayout layout, WaterValues v) =>
    // alloc: once per surface and values
    (_blocks[v] ??= {})[layout] ??= _newBlock(layout, v);

final _blocks = Expando<Map<LibraryLayout, Uint8List>>('water blocks');

// alloc-cold: once per surface and values.
Uint8List _newBlock(LibraryLayout layout, WaterValues v) {
  final words = Uint32List(7 * 4);
  for (final (i, names) in waterMembers.indexed) {
    words[i] = 255;
    for (final m in layout.members) {
      if (names.contains(m.name)) words[i] = m.at;
    }
  }
  Float32List.sublistView(words)
    ..[20] = v.depth
    ..[21] = v.waves
    ..[22] = v.refraction
    ..[23] = v.scale
    ..[24] = v.roughness
    ..[25] = v.texture
    ..[26] = v.deep
    ..[27] = v.glitter;
  return words.buffer.asUint8List();
}

/// Whether the pixel stage [pixel] is mesh_water's.
bool drawsWater(String? pixel) => pixel?.startsWith(waterPrograms) ?? false;

/// The start of the ids of mesh_water's pixel stages.
const waterPrograms = 'mesh/mesh_water';

final _records = <int, ShaderRecord>{};
final _info = effectTable['mesh/mesh_water']!;
final _forms = EffectForms(_info);
