import 'buffers/buffer_members.dart';
import 'constant_block.dart';
import 'tables/exe_tables.g.dart';

/// A shader's record (the fields ShaderRecord reads) from the GLSL the slice kept
/// for it: each fact is in a declaration. Blocks are named uniform blocks,
/// sized by their rows or members; textures and storage by their names;
/// samplers by `s#`, paired with textures where the code samples through
/// them; vertex inputs by `vsi<register>_<SEMANTIC><index>` (a translated
/// shader's by `vsi<register>` and the comment after it).
Map<String, Object?> shaderRecordFromSource(String source, String stage) {
  final blocks = <Map<String, Object?>>[];
  // The frame buffers' members, read once for every block that is one.
  Map<int, Map<String, BufferMember>>? members;
  for (final m in RegExp(
    r'uniform (\w+) \{([^}]*)\}\s*(\w+);',
  ).allMatches(source)) {
    final rows = RegExp(r'^\s*uvec4 data\[(\d+)\];\s*$').firstMatch(m[2]!);
    blocks.add({
      'name': m[1],
      'parameter': parameterIds[m[1]],
      'slot': int.tryParse(m[3]!.replaceFirst('cb', '')) ?? 0,
      'rows': rows != null
          ? int.parse(rows[1]!)
          : bufferIds.containsKey(m[1])
          ? _rows(m[1]!, members ??= bufferMembers(source))
          : _std140Rows(m[2]!),
    });
  }
  final textures = [
    for (final m in RegExp(
      r'uniform (\w*texture\w*) (\w+);(?: // t(\d+))?',
    ).allMatches(source))
      {
        'name': m[2],
        'type': m[1],
        'parameter': parameterIds[m[2]],
        'slot': int.tryParse(m[3] ?? '') ?? 0,
      },
  ];
  final samplers = [
    for (final m in RegExp(
      r'uniform sampler(Shadow)? s(\d+);',
    ).allMatches(source))
      {
        'name': 's${m[2]}',
        'slot': int.parse(m[2]!),
        'comparison': m[1] != null,
      },
  ];
  // Translated code names the pair where it samples; native code through a
  // `<texture>_S` define.
  final pairs = {
    for (final m in RegExp(r'sampler\w*\((\w+), s(\d+)\)').allMatches(source))
      m[1]!: int.parse(m[2]!),
    for (final m in RegExp(r'#define (\w+)_S s(\d+)').allMatches(source))
      m[1]!: int.parse(m[2]!),
  };
  // A native shader names an input by register and semantic; a translated
  // one by register, with the semantic in the comment after it.
  final attributes = [
    for (final m in RegExp(
      r'layout\(location = (\d+)\) in (\w+) vsi(\d+)(?:_([A-Z]+?)(\d+);|; // ([A-Z]+?)(\d+)\()',
    ).allMatches(source))
      {
        'location': int.parse(m[1]!),
        'register': int.parse(m[3]!),
        'semantic': m[4] ?? m[6],
        'index': int.parse(m[5] ?? m[7]!),
        'type': m[2],
        'name': m[4] == null ? 'vsi${m[3]}' : 'vsi${m[3]}_${m[4]}${m[5]}',
      },
  ];
  final storage = <String, String>{
    for (final m in RegExp(r'uniform (\w*image\w*) (\w+);').allMatches(source))
      m[2]!: m[1]!,
    for (final m in RegExp(r'buffer (Raw\w+) \{').allMatches(source))
      m[1]!: 'buffer',
  };
  // Storage buffers the stage only reads: dispatches that share one need
  // no barrier between them.
  final readonly = [
    for (final m in RegExp(r'readonly buffer (Raw\w+) \{').allMatches(source))
      m[1]!,
  ];
  // A depth-clamped vertex stage (mcsm_convert's GlslTranslator.clampDepth)
  // hands its unclamped depth to the slice's depth-clamp pixel shader.
  final depthClamp = RegExp(
    r'noperspective out float mcsmDepth;',
  ).hasMatch(source);
  // A form of an effect keeps its specialized features as constants, which
  // a draw sets when it makes the pipeline.
  final constants = [
    for (final m in RegExp(
      r'layout\(constant_id = (\d+)\) const float (\w+) = (-?[\d.]+);'
      r'(?:[ \t]*// values((?: \d+)+))?',
    ).allMatches(source))
      {
        'name': m[2],
        'id': int.parse(m[1]!),
        'default': double.parse(m[3]!),
        'values': [
          for (final v in (m[4] ?? ' 0 1').trim().split(' ')) int.parse(v),
        ],
      },
  ];
  return {
    'stage': stage,
    if (depthClamp) 'depthClamp': true,
    if (constants.isNotEmpty) 'constants': constants,
    'blocks': blocks,
    'textures': textures,
    'samplers': samplers,
    if (attributes.isNotEmpty) 'attributes': attributes,
    if (storage.isNotEmpty) 'storage': storage,
    if (readonly.isNotEmpty) 'readonly': readonly,
    'bindings': [
      for (final t in textures)
        {'name': t['name'], 'size': 0, 'sampler': ?pairs[t['name']]},
    ],
  };
}

/// Rows of the frame buffer [name] with the [members] of the source's frame
/// buffers (buffers.glsl's form).
int _rows(String name, Map<int, Map<String, BufferMember>> members) {
  final id = bufferIds[name];
  if (id == null) return 0;
  return (blockSize(members[id] ?? const <String, BufferMember>{}) + 3) ~/ 4;
}

/// The 16-byte rows of a block of our own (not one of the exe's buffers) by
/// its members' std140 layout: scalars 4 bytes, vec2 8, vec3 and vec4 16
/// aligned to their size (vec3 to 16), a matrix a row per column (mat4 4,
/// mat3 3), an array's elements 16 apart. A precision qualifier before the
/// type is skipped (flutter_scene's blocks, which S1's programs keep).
int _std140Rows(String members) {
  var at = 0;
  for (final m in RegExp(
    r'(\w+)\s+\w+(?:\[(\d+)\])?\s*;',
  ).allMatches(members)) {
    final type = m[1]!;
    final n = int.tryParse(m[2] ?? '');
    final width = switch (type) {
      'float' || 'int' || 'uint' || 'bool' => 4,
      'vec2' || 'ivec2' || 'uvec2' => 8,
      'vec3' || 'ivec3' || 'uvec3' => 12,
      _ => 16,
    };
    final columns = switch (type) {
      'mat4' || 'mat2x4' || 'mat3x4' || 'mat4x4' => 4,
      'mat3' || 'mat3x3' || 'mat4x3' => 3,
      'mat2' || 'mat2x2' => 2,
      _ => 1,
    };
    final align = n != null || width > 8 ? 16 : width;
    at = (at + align - 1) ~/ align * align;
    at += n != null ? 16 * columns * n : (columns > 1 ? 16 * columns : width);
  }
  return (at + 15) ~/ 16;
}
