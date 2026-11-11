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
/// Named `Raw…`, as the shader index lists storage blocks (shader_source
/// .dart) and the runner binds them by that name.
String poolBlock(String stream) => 'RawPool${stream.replaceAll('_', '')}';

/// The material table's uvec4s a frame binds at most (64 KB, the engine's
/// per-block limit).
const pulledMaterialRows = 4096;

/// Triangles per cluster: a pulled draw is one instanced draw of
/// [clusterIndices] vertices per visible cluster.
const clusterTriangles = 64, clusterIndices = 3 * clusterTriangles;

const _rows = '''
layout(std430) readonly buffer RawPulledInstances { uint d[]; } pulledInstances;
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
String? pulledVertex(
  String glsl, {
  required int location,
  List<(String, String, String, List<int>)> toPixel = const [],
}) {
  // The hand-over's varyings sit above the program's own.
  if (toPixel.isNotEmpty && _maxLocation(glsl, 'out') >= toPixel.last.$4.last) {
    return null;
  }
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
    final inst = 'pool${s.stream.replaceAll('_', '')}';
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
  // A vertex stage may read its material too (foliage's sway): from the
  // table at the instance's offsets.
  final (withMaterials, materialCopies) = _pulledMaterialBlocks(
    out,
    base: '(Instance.materialBase / 4u)',
    main: '(Instance.materialMain / 4u)',
  );
  out = withMaterials;
  out = _replaceBlock(
    out,
    'BufferObject',
    '${objectRow.glslStruct()}'
        'layout(std430) readonly buffer RawPulledObjects { uint d[]; } pulledObjects;\n'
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
    ..write(materialCopies.isEmpty ? '' : _materialTable)
    ..writeln(
      'layout(std430) readonly buffer RawPulledClusters { uint d[]; } pulledClusters;',
    )
    ..writeln(
      'layout(std430) readonly buffer RawPoolIndices { uint d[]; } poolIndices;',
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
    ..write(
      [
        for (final (block, m, type, locs) in toPixel)
          if (locs.length == 1)
            'layout(location = ${locs.single}) flat out $type '
                'pulled${block}_$m;\n'
          else
            for (var i = 0; i < locs.length; i++)
              'layout(location = ${locs[i]}) flat out $type '
                  'pulled${block}_${m}_$i;\n',
      ].join(),
    )
    // The pixel stage's material offsets in uvec4s (Base, Main, texture
    // layers) in the frame's material table.
    ..writeln(
      'layout(location = ${location - 1}) flat out uvec4 vPulledMaterial;',
    )
    // The engine's bundle reader needs a vertex stage with an input (an
    // empty input list crashes it; for the next engine batch): the vertex's
    // place in its cluster comes as one, a float stream of 0 to 191.
    ..writeln('layout(location = 0) in float pulledVertexId;')
    ..writeln('void pullVertex() {')
    ..writeln('  uint instance = pulledClusters.d[gl_InstanceIndex * 2];')
    ..writeln('  uint cluster = pulledClusters.d[gl_InstanceIndex * 2 + 1];')
    ..writeln('  vPulledInstance = instance;')
    ..writeln('  Instance = loadInstanceRow(instance);')
    ..writeln('  Object = loadObjectRow(Instance.object);')
    ..write(
      [
        for (final (block, m, _, locs) in toPixel)
          if (locs.length == 1)
            '  pulled${block}_$m = $block.$m;\n'
          else
            for (var i = 0; i < locs.length; i++)
              '  pulled${block}_${m}_$i = $block.$m[$i];\n',
      ].join(),
    )
    ..write(materialCopies)
    ..writeln(
      '  vPulledMaterial = uvec4(Instance.materialBase, Instance.materialMain, '
      'Instance.materialTextures, 0u) / 4u;',
    )
    ..writeln(
      '  // Past the batch\'s end every vertex is its last index: degenerate.',
    )
    ..writeln(
      '  uint local = min(cluster * ${clusterIndices}u + uint(pulledVertexId), '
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

/// [glsl], a slice program's pixel stage, in pulled form: the material's
/// offsets come from the vertex stage (`vPulledMaterial` at [location] − 1),
/// the material blocks are copied from the frame's material table (a
/// uniform block of [pulledMaterialRows] uvec4s: pixel stages can't bind
/// storage buffers on our engine, and its unsigned texel buffers crash
/// there; for the next engine batch) at those offsets, and
/// each material texture input is a 2D array sampled at the material's
/// layer (`TEX(n)` becomes `pulledTexN(0u, uv)`, see [pulledBody]).
/// [glsl] with its material blocks (BufferMaterialBase, BufferMaterialMain)
/// made plain values of the same name, and the code that fills them from
/// the frame's material table at [base] and [main] (uvec4 offsets, GLSL
/// expressions), for the start of main.
(String, String) _pulledMaterialBlocks(
  String glsl, {
  required String base,
  required String main,
}) {
  var out = glsl;
  final copies = StringBuffer();
  for (final (block, at) in [
    ('BufferMaterialBase', base),
    ('BufferMaterialMain', main),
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
    copies.writeln('    $inst.data[i] = pulledMaterials.data[$at + i];');
    copies.writeln('  }');
  }
  return (out, copies.toString());
}

/// The frame's material table as a stage declares it: a uniform block of
/// [pulledMaterialRows] uvec4s.
const _materialTable =
    'uniform BufferPulledMaterials { uvec4 data[$pulledMaterialRows]; } '
    'pulledMaterials;\n';

String? pulledPixel(
  String glsl, {
  required int location,
  List<(String, String, String, List<int>)> fromVertex = const [],
}) {
  if (fromVertex.isNotEmpty &&
      _maxLocation(glsl, 'in') >= fromVertex.last.$4.last) {
    return null;
  }
  final (out0, copies) = _pulledMaterialBlocks(
    glsl,
    base: 'vPulledMaterial.x',
    main: 'vPulledMaterial.y',
  );
  var out = out0;
  // The Object and Instance members it reads, from the vertex stage.
  final viewFill = StringBuffer();
  for (final block in const ['Object', 'Instance']) {
    final members = [
      for (final v in fromVertex)
        if (v.$1 == block) v,
    ];
    final re = RegExp('uniform Buffer$block \\{[^}]*\\} $block;');
    if (!re.hasMatch(out)) continue;
    final decl = StringBuffer('struct Pulled${block}View {\n');
    for (final (_, m, type, locs) in members) {
      decl.writeln(
        locs.length == 1 ? '  $type $m;' : '  $type $m[${locs.length}];',
      );
    }
    if (members.isEmpty) decl.writeln('  float unused;');
    decl.write('};\nPulled${block}View $block;\n');
    for (final (_, m, type, locs) in members) {
      if (locs.length == 1) {
        decl.writeln(
          'layout(location = ${locs.single}) flat in $type pulled${block}_$m;',
        );
        viewFill.writeln('  $block.$m = pulled${block}_$m;');
      } else {
        for (var i = 0; i < locs.length; i++) {
          decl.writeln(
            'layout(location = ${locs[i]}) flat in $type '
            'pulled${block}_${m}_$i;',
          );
          viewFill.writeln('  $block.$m[$i] = pulled${block}_${m}_$i;');
        }
      }
    }
    out = out.replaceFirst(re, decl.toString());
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
      '  float layer = float(pulledMaterials.data[vPulledMaterial.z + ${n ~/ 4}u]'
      '[${n % 4}]);\n'
      '  return texture(sampler2DArray(Sampler_sMaterialInput$n, '
      'Sampler_sMaterialInput${n}_S), vec3(uv, layer));\n}',
    );
  }
  final head =
      '$_materialTable'
      'layout(location = ${location - 1}) flat in uvec4 vPulledMaterial;\n'
      '#define PULLED_TEX\n';
  // Before the body's include: its TEX is ours (pulledBody), the functions
  // need the sampler defines above them.
  final include = RegExp(r'#include "[^"]+"').firstMatch(out);
  if (include == null) return out;
  out = out.replaceRange(include.start, include.start, '$head$functions');
  return out.replaceFirst('void main() {', 'void main() {\n$viewFill$copies');
}

/// A program body in pulled form: its `TEX(n)` reads a material input's
/// array through `pulledTexN` when the program says so (`PULLED_TEX`).
String pulledBody(String body) => body.replaceFirst(
  RegExp(r'#define TEX\(n\) [^\n]*'),
  '#ifdef PULLED_TEX\n#define TEX(n) pulledTex##n(0u\n#else\n'
  r'#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S)'
  '\n#endif',
);

/// The Object and Instance members a pixel stage reads ([text]: its source
/// with its body): pixel stages can't read the row buffers on our engine, so
/// the vertex stage hands each one over as a flat varying ([rowVaryings]).
({List<String> object, List<String> instance}) pixelRowReads(String text) {
  List<String> of(String block, RowLayout layout) => {
    for (final m in RegExp('\\b$block\\.(\\w+)').allMatches(text))
      if (layout.fields.any((f) => f.name == m[1])) m[1]!,
  }.toList()..sort();
  return (
    object: of('Object', objectRow),
    instance: of('Instance', instanceRow),
  );
}

/// The flat varyings carrying [reads] from the vertex to the pixel stage,
/// from location [top] down: (block, member, GLSL type, locations).
List<(String, String, String, List<int>)> rowVaryings(
  ({List<String> object, List<String> instance}) reads,
  int top,
) {
  final out = <(String, String, String, List<int>)>[];
  var at = top;
  for (final (block, layout, names) in [
    ('Object', objectRow, reads.object),
    ('Instance', instanceRow, reads.instance),
  ]) {
    for (final n in names) {
      final f = layout.fields.firstWhere((f) => f.name == n);
      final count = f.type == FieldType.rows3x4 ? 3 : 1;
      final type = f.type == FieldType.rows3x4 ? 'vec4' : f.type.glsl;
      out.add((block, n, type, [for (var i = 0; i < count; i++) at - i]));
      at -= count;
    }
  }
  return out;
}

/// The highest varying location [glsl] declares itself (-1 when none).
int _maxLocation(String glsl, String dir) {
  var max = -1;
  for (final m in RegExp(
    'layout\\(location = (\\d+)\\) (?:flat )?$dir ',
  ).allMatches(glsl)) {
    final l = int.parse(m[1]!);
    if (l > max) max = l;
  }
  return max;
}

/// Threads per workgroup of [pulledCullShader].
const pulledCullGroup = 64;

/// The pulled passes' culling compute stage, one thread per instance: an
/// instance whose batch sphere (moved by its object's world, its radius by
/// the matrix's Frobenius norm, which no axis's scale exceeds) lies outside
/// one of the camera's planes is dropped; a kept one appends its clusters
/// to its bucket's range (`RawPulledBuckets`: each bucket's first cluster)
/// and counts them into the instance count of the bucket's indirect draw
/// (`RawPulledArgs`: vertex count, instance count, first vertex, first
/// instance per bucket, the counts zeroed by the CPU each frame). Culling
/// only drops what draws no pixels, so the picture doesn't depend on it.
String pulledCullShader() =>
    '''
#version 460 core
layout(local_size_x = $pulledCullGroup, local_size_y = 1, local_size_z = 1) in;
${objectRow.glslStruct()}
layout(std430) readonly buffer RawPulledObjects { uint d[]; } pulledObjects;
${objectRow.glslLoader('pulledObjects.d')}
${instanceRow.glslStruct()}
layout(std430) readonly buffer RawPulledInstances { uint d[]; } pulledInstances;
${instanceRow.glslLoader('pulledInstances.d')}
layout(std430) buffer RawPulledArgs { uint d[]; } pulledArgs;
layout(std430) buffer RawPulledClusters { uint d[]; } pulledClusters;
layout(std430) readonly buffer RawPulledBuckets { uint d[]; } pulledBuckets;
uniform BufferPulledCull {
  vec4 planes[6];
  uvec4 counts;
} cull;

void main() {
  uint i = gl_GlobalInvocationID.x;
  if (i >= cull.counts.x) return;
  InstanceRow inst = loadInstanceRow(i);
  vec4 s = inst.sphere;
  if (s.w >= 0.0) {
    ObjectRow obj = loadObjectRow(inst.object);
    vec4 r0 = obj.sWorldMatrix[0], r1 = obj.sWorldMatrix[1], r2 = obj.sWorldMatrix[2];
    vec3 c = vec3(dot(r0.xyz, s.xyz) + r0.w, dot(r1.xyz, s.xyz) + r1.w,
                  dot(r2.xyz, s.xyz) + r2.w);
    float radius = s.w * sqrt(dot(r0.xyz, r0.xyz) + dot(r1.xyz, r1.xyz) +
                              dot(r2.xyz, r2.xyz));
    for (int k = 0; k < 6; k++) {
      if (dot(cull.planes[k].xyz, c) + cull.planes[k].w < -radius) return;
    }
  }
  uint n = (inst.indexCount + ${clusterIndices - 1}u) / ${clusterIndices}u;
  uint at = atomicAdd(pulledArgs.d[inst.bucket * 4u + 1u], n);
  uint base = pulledBuckets.d[inst.bucket] + at;
  for (uint k = 0u; k < n; k++) {
    pulledClusters.d[(base + k) * 2u] = i;
    pulledClusters.d[(base + k) * 2u + 1u] = k;
  }
}
''';
