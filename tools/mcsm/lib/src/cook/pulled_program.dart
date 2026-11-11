import 'package:mcsm_render/mcsm_render.dart';

/// How a program's vertex input semantic (`POSITION0`, `TEXCOORD5`, …) is
/// found in a cooked pool: the stream's name and its GLSL read.
({String stream, String kind})? poolStreamOf(String semantic) {
  final m = RegExp(r'^([A-Z]+?)(\d+)$').firstMatch(semantic);
  if (m == null) return null;
  final (name, set) = (m[1]!, int.parse(m[2]!));
  return switch (name) {
    'POSITION' when set == 0 => (stream: 'POSITION', kind: 'vec3'),
    'NORMAL' when set == 0 => (stream: 'NORMAL', kind: 'vec3'),
    'NORMAL' => (stream: '_NORMAL$set', kind: 'vec4'),
    'TANGENT' when set == 0 => (stream: 'TANGENT', kind: 'vec4'),
    // TEXCOORD7 is the world position compute skinning wrote (mesh_vertex
    // .glsl), not a mesh stream: skinned programs pull from the skinning
    // output, which is not cooked yet.
    'TEXCOORD' when set == 7 => null,
    'TEXCOORD' => (stream: 'UV$set', kind: 'vec2'),
    'COLOR' => (stream: '_COLOR_$set', kind: 'unorm4'),
    'BLENDINDICES' || 'BLENDINDEX' => (stream: 'JOINTS_0', kind: 'ushort4'),
    'BLENDWEIGHT' => (stream: 'WEIGHTS_0', kind: 'vec4'),
    _ => null,
  };
}

/// The storage block a pool stream is bound as: one per stream name.
String poolBlock(String stream) => 'Pool${stream.replaceAll('_', '')}';

/// Triangles per cluster: a pulled draw is one instanced draw of
/// [clusterIndices] vertices per visible cluster.
const clusterTriangles = 64, clusterIndices = 3 * clusterTriangles;

const _rows = '''
layout(std430) readonly buffer PulledInstances { uint d[]; } pulledInstances;
''';

/// [glsl] with [block]'s uniform declaration replaced by [replacement], or
/// [replacement] added before the body's include when the program doesn't
/// declare the block (the pulled fetch reads the rows all the same).
String _replaceBlock(String glsl, String block, String replacement) {
  final re = RegExp('uniform $block \\{[^}]*\\} (\\w+);');
  if (re.hasMatch(glsl)) return glsl.replaceFirstMapped(re, (_) => replacement);
  final include = glsl.indexOf('#include');
  final at = include < 0 ? glsl.indexOf('void main()') : include;
  return glsl.replaceRange(at, at, '$replacement\n');
}

/// [glsl], a slice program's vertex stage, in pulled form: its Object and
/// Instance blocks are the instance's rows ([objectRow], [instanceRow]),
/// its inputs are read from the cooked pools at the cluster's vertex, and
/// the instance goes to the pixel stage as `vPulledInstance` at [location].
/// Null when an input has no pool stream.
String? pulledVertex(String glsl, {required int location}) {
  final inputs = <(String, String, String)>[]; // (type, name, semantic)
  var out = glsl.replaceAllMapped(
    RegExp(r'layout\(location = \d+\) in (\w+) (vsi\d+_(\w+));[^\n]*'),
    (m) {
      inputs.add((m[1]!, m[2]!, m[3]!));
      return '${m[1]} ${m[2]};';
    },
  );
  final reads = StringBuffer();
  final blocks = <String>{};
  for (final (type, name, semantic) in inputs) {
    final s = poolStreamOf(semantic);
    if (s == null) return null;
    final block = poolBlock(s.stream);
    final inst = block[0].toLowerCase() + block.substring(1);
    if (blocks.add(block)) {
      final word = s.kind == 'unorm4' || s.kind == 'ushort4' ? 'uint' : 'float';
      reads.writeln(
        'layout(std430) readonly buffer $block { $word d[]; } $inst;',
      );
    }
    final value = switch (s.kind) {
      'vec3' =>
        'vec3($inst.d[v * 3u], $inst.d[v * 3u + 1u], $inst.d[v * 3u + 2u])',
      'vec4' =>
        'vec4($inst.d[v * 4u], $inst.d[v * 4u + 1u], $inst.d[v * 4u + 2u], '
            '$inst.d[v * 4u + 3u])',
      'vec2' => 'vec2($inst.d[v * 2u], $inst.d[v * 2u + 1u])',
      'unorm4' => 'unpackUnorm4x8($inst.d[v])',
      _ =>
        'vec4(float($inst.d[v * 2u] & 0xffffu), float($inst.d[v * 2u] >> 16), '
            'float($inst.d[v * 2u + 1u] & 0xffffu), float($inst.d[v * 2u + 1u] >> 16))',
    };
    // An input wider than its stream takes D3D's defaults: w = 1.
    final n = int.parse(RegExp(r'\d$').firstMatch(type)?[0] ?? '1');
    final have = switch (s.kind) {
      'vec3' => 3,
      'vec2' => 2,
      _ => 4,
    };
    final expr = n == have
        ? value
        : n > have
        ? 'vec$n($value${', 0.0' * (n - have - 1)}, 1.0)'
        : '($value).${'xyzw'.substring(0, n)}';
    reads.writeln('  $name = $expr;');
  }
  out = _replaceBlock(
    out,
    'BufferObject',
    '${objectRow.glslStruct()}'
        'layout(std430) readonly buffer PulledObjects { uint d[]; } pulledObjects;\n'
        '${objectRow.glslLoader('pulledObjects.d')}'
        'ObjectRow Object;',
  );
  out = _replaceBlock(
    out,
    'BufferInstance',
    '${instanceRow.glslStruct()}$_rows'
        '${instanceRow.glslLoader('pulledInstances.d')}'
        'InstanceRow Instance;',
  );
  final declarations = StringBuffer()
    ..writeln(
      'layout(std430) readonly buffer PulledClusters { uint d[]; } pulledClusters;',
    )
    ..writeln(
      'layout(std430) readonly buffer PoolIndices { uint d[]; } poolIndices;',
    )
    ..write(
      reads
          .toString()
          .split('\n')
          .where((l) => l.startsWith('layout'))
          .join('\n'),
    )
    ..writeln()
    ..writeln('layout(location = $location) flat out uint vPulledInstance;')
    ..writeln('void pullVertex() {')
    ..writeln('  uint instance = pulledClusters.d[gl_InstanceIndex * 2];')
    ..writeln('  uint cluster = pulledClusters.d[gl_InstanceIndex * 2 + 1];')
    ..writeln('  vPulledInstance = instance;')
    ..writeln('  Instance = loadInstanceRow(instance);')
    ..writeln('  Object = loadObjectRow(Instance.object);')
    ..writeln(
      '  // Past the batch\'s end every vertex is its last index: degenerate.',
    )
    ..writeln(
      '  uint local = min(cluster * ${clusterIndices}u + uint(gl_VertexIndex), '
      'Instance.indexCount - 1u);',
    )
    ..writeln(
      '  uint v = Instance.baseVertex + poolIndices.d[Instance.firstIndex + local];',
    )
    ..write(
      reads.toString().split('\n').where((l) => l.startsWith('  ')).join('\n'),
    )
    ..writeln()
    ..writeln('}');
  out = out.replaceFirst(
    'void main() {',
    '$declarations\nvoid main() {\n  pullVertex();',
  );
  return out;
}

/// [glsl], a slice program's pixel stage, in pulled form: the instance
/// comes from the vertex stage (`vPulledInstance` at [location]), the
/// material blocks are copied from the material table at its offsets, and
/// each material texture input is a 2D array sampled at the material's
/// layer (`TEX(n)` becomes `pulledTexN(0u, uv)`, see [pulledBody]).
String pulledPixel(String glsl, {required int location}) {
  var out = glsl;
  final copies = StringBuffer();
  for (final (block, field) in const [
    ('BufferMaterialBase', 'materialBase'),
    ('BufferMaterialMain', 'materialMain'),
  ]) {
    final re = RegExp('uniform $block \\{ uvec4 data\\[(\\d+)\\]; \\} (\\w+);');
    final m = re.firstMatch(out);
    if (m == null) continue;
    final (n, inst) = (int.parse(m[1]!), m[2]!);
    out = out.replaceFirst(
      re,
      'struct Pulled$block { uvec4 data[$n]; };\nPulled$block $inst;',
    );
    copies.writeln('  for (uint i = 0u; i < ${n}u; i++) {');
    copies.writeln('    uint w = pulledInstance.$field + i * 4u;');
    copies.writeln(
      '    $inst.data[i] = uvec4(pulledMaterials.d[w], pulledMaterials.d[w + 1u], '
      'pulledMaterials.d[w + 2u], pulledMaterials.d[w + 3u]);',
    );
    copies.writeln('  }');
  }
  final textures = <int>[];
  out = out.replaceAllMapped(
    RegExp(r'uniform texture2D (Sampler_sMaterialInput(\d+));'),
    (m) {
      textures.add(int.parse(m[2]!));
      return 'uniform texture2DArray ${m[1]};';
    },
  );
  final functions = StringBuffer();
  for (final n in textures) {
    functions.writeln(
      'vec4 pulledTex$n(uint unused, vec2 uv) {\n'
      '  float layer = float(pulledMaterials.d[pulledInstance.materialTextures + ${n}u]);\n'
      '  return texture(sampler2DArray(Sampler_sMaterialInput$n, '
      'Sampler_sMaterialInput${n}_S), vec3(uv, layer));\n}',
    );
  }
  final head =
      '${instanceRow.glslStruct()}$_rows'
      'layout(std430) readonly buffer PulledMaterials { uint d[]; } pulledMaterials;\n'
      '${instanceRow.glslLoader('pulledInstances.d')}'
      'layout(location = $location) flat in uint vPulledInstance;\n'
      'InstanceRow pulledInstance;\n'
      '#define PULLED_TEX\n';
  // Before the body's include: its TEX is ours (pulledBody), the functions
  // need the sampler defines above them.
  final include = RegExp(r'#include "[^"]+"').firstMatch(out);
  if (include == null) return out;
  out = out.replaceRange(include.start, include.start, '$head$functions');
  return out.replaceFirst(
    'void main() {',
    'void main() {\n  pulledInstance = loadInstanceRow(vPulledInstance);\n'
        '$copies',
  );
}

/// A program body in pulled form: its `TEX(n)` reads a material input's
/// array through `pulledTexN` when the program says so (`PULLED_TEX`).
String pulledBody(String body) => body.replaceFirst(
  RegExp(r'#define TEX\(n\) [^\n]*'),
  '#ifdef PULLED_TEX\n#define TEX(n) pulledTex##n(0u\n#else\n'
  r'#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S)'
  '\n#endif',
);
