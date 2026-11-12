import '../render/constant_block.dart';

/// The parameter ids the renderer files the frame's buffers under (the exe's
/// parameter table, formats/s2/shaders.md "Parameters").
const bufferIds = {
  'BufferCamera': 0,
  'BufferScene': 1,
  'BufferScene_Tool': 2,
  'BufferObject': 3,
  'BufferInstance': 4,
  'BufferLights': 5,
  'BufferLightEnv': 6,
  'BufferLightCin': 7,
  'BufferSkinning': 8,
  'BufferShadow': 9,
  'BufferParticle': 10,
  'BufferSimple': 11,
  'BufferGaussian': 12,
  'BufferPost': 13,
  'BufferBrush': 14,
  'BufferLightEnvData_High': 15,
  'BufferLightEnvData_Medium': 16,
  'BufferLightEnvData_Medium2': 17,
  'BufferLightEnvView': 18,
  'BufferLightAmbient': 19,
  'BufferShadowVolume': 20,
  'BufferMesh': 21,
  'BufferMeshBatch': 22,
  'BufferMeshDynamicBatch': 23,
  'BufferMeshDebugBatch': 24,
  'BufferHBAO': 25,
  'BufferMaterial_Tool': 26,
};

/// Each block's members as [glsl] (a slice's `shaders/buffers.glsl`)
/// declares them, by parameter id: value type, array count (0 for one value)
/// and offset in scalars under std140, the layout the shaders read.
Map<int, Map<String, BufferMember>> bufferMembers(String glsl) {
  final out = <int, Map<String, BufferMember>>{};
  for (final b in RegExp(r'uniform (\w+) \{([^}]*)\}').allMatches(glsl)) {
    final id = bufferIds[b[1]];
    if (id == null) continue;
    final members = out[id] = {};
    var at = 0;
    for (final m in RegExp(r'(\w+) (\w+)(?:\[(\d+)\])?;').allMatches(b[2]!)) {
      final (type, width) = _types[m[1]]!;
      final count = m[3] == null ? 0 : int.parse(m[3]!);
      final align = count > 0 || width >= 3 ? 4 : width;
      at = (at + align - 1) ~/ align * align;
      if (!m[2]!.startsWith('pad')) {
        members[m[2]!] = (type: type, count: count, offset: at);
      }
      at += count > 0 ? count * (width == 16 ? 16 : 4) : width;
    }
  }
  return out;
}

/// GLSL type → the exe's value type and scalars it spans.
const _types = {
  'float': (3, 1),
  'vec2': (4, 2),
  'vec3': (5, 3),
  'vec4': (6, 4),
  'mat4': (7, 16),
  'int': (8, 1),
  'ivec4': (11, 4),
  'uint': (12, 1),
  'uvec2': (13, 2),
  'uvec4': (15, 4),
};
