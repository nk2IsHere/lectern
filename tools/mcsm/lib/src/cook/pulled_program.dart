import 'package:mcsm_look/mcsm_look.dart' show instanceRow, objectRow;
import 'package:prismarine_frame/prismarine_frame.dart';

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

/// A skinned mesh's output words past its position (CS_ApplySkinning's
/// stride: 12 bytes and 4 a normal): the inputs read there while the
/// mesh's output carries that many normals (the word's index less 2).
/// [mesh_skinning.dart]
const skinnedWords = {'NORMAL0': 3, 'TANGENT0': 4, 'NORMAL1': 5};

/// Where InstanceRow.flags carries a skinned instance's output stride (in
/// words) and its normal count; InstanceRow.skinOutput is its first word.
const skinStrideShift = 8, skinNormalsShift = 16;

/// The storage block a pool stream is bound as: one per stream name.
/// Named `Raw…`, as the shader index lists storage blocks (shader_source
/// .dart) and the runner binds them by that name.
String poolBlock(String stream) => 'RawPool${stream.replaceAll('_', '')}';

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
///
/// [merged]: a merged Mesh program, which reads the draw's surface and flags
/// from its layer block's header (`mergedBegin`) before its copies.
String? pulledVertex(
  String glsl, {
  required int location,
  List<(String, String, String, List<int>)> toPixel = const [],
  bool merged = false,
}) {
  // The hand-over's varyings and ours take locations the program's own
  // don't.
  if (_overlaps(glsl, 'out', location, toPixel)) return null;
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
  // A skinned program reads its position (TEXCOORD7) from the frame's
  // skinning output, and its normals there when the mesh's output carries
  // them ([skinnedWords]); the rest from the pools.
  final skinned = inputs.any((i) => i.$3 == 'TEXCOORD7');
  String widen(String value, int have, int n) => n == have
      ? value
      : n > have
      ? 'vec$n($value${', 0.0' * (n - have - 1)}, 1.0)'
      : '($value).${'xyzw'.substring(0, n)}';
  for (final (type, name, semantic) in inputs) {
    final n = int.parse(RegExp(r'\d$').firstMatch(type)?[0] ?? '1');
    if (skinned && semantic == 'TEXCOORD7') {
      final pos =
          'vec3(uintBitsToFloat(skinOut.d[skinAt]), '
          'uintBitsToFloat(skinOut.d[skinAt + 1u]), '
          'uintBitsToFloat(skinOut.d[skinAt + 2u]))';
      reads.writeln('  $name = ${widen(pos, 3, n)};');
      continue;
    }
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
    final have = switch (s.kind) {
      'vec3' => 3,
      'vec2' => 2,
      _ => 4,
    };
    final word = skinned ? skinnedWords[semantic] : null;
    if (word != null) {
      // The skinning output's normal while the mesh's carries it (SNORM
      // bytes), else the mesh's own stream as the record form binds it.
      final either =
          '(skinNormals >= ${word - 2}u ? '
          'unpackSnorm4x8(skinOut.d[skinAt + ${word}u]) : '
          '${widen(value, have, 4)})';
      reads.writeln('  $name = ${widen(either, 4, n)};');
      continue;
    }
    reads.writeln('  $name = ${widen(value, have, n)};');
  }
  // A vertex stage may read its material too (foliage's sway): from the
  // table at the instance's offsets.
  final (withMaterials, materialCopies) = _pulledMaterialBlocks(
    out,
    base: '(Instance.materialBase / 4u)',
    main: '(Instance.materialMain / 4u)',
    merged: merged,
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
    ..write(materialCopies.isEmpty && !merged ? '' : _materialTable)
    ..writeln(
      'layout(std430) readonly buffer RawPulledClusters { uint d[]; } pulledClusters;',
    )
    ..writeln(
      'layout(std430) readonly buffer RawPoolIndices { uint d[]; } poolIndices;',
    )
    ..write(
      skinned
          ? 'layout(std430) readonly buffer RawSkinOut { uint d[]; } skinOut;\n'
          : '',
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
    ..writeln('void pullVertex() {')
    ..writeln('  uint instance = pulledClusters.d[gl_InstanceIndex * 2];')
    // A cascade pass's cluster word carries the cascade in its top bits
    // (pulledCascadeCullShader); the G-buffer's carries 0 there.
    ..writeln('  uint cluster = pulledClusters.d[gl_InstanceIndex * 2 + 1];')
    ..writeln('  pulledCascade = cluster >> $cascadeShift;')
    ..writeln('  cluster &= ${(1 << cascadeShift) - 1}u;')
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
    ..write(
      merged
          ? '  mergedBegin(pulledMaterials.data[Instance.materialTextures / 4u]);\n'
          : '',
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
      '  uint local = min(cluster * ${clusterIndices}u + uint(gl_VertexIndex), '
      'Instance.indexCount - 1u);',
    )
    ..writeln('  uint idx = poolIndices.d[Instance.firstIndex + local];')
    ..writeln('  uint v = Instance.baseVertex + idx;')
    ..write(
      skinned
          ? '  uint skinNormals = (Instance.flags >> ${skinNormalsShift}u) & 0xfu;\n'
                '  uint skinAt = Instance.skinOutput + idx * '
                '((Instance.flags >> ${skinStrideShift}u) & 0xffu);\n'
          : '',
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
  // The body's CASCADE_INDEX reads the cascade the cluster carries
  // (pulledBody), declared before the body's include.
  final include = RegExp(r'#include "[^"]+"').firstMatch(out);
  if (include != null) {
    out = out.replaceRange(
      include.start,
      include.start,
      '#define PULLED_CASCADE\nuint pulledCascade = 0u;\n',
    );
  }
  return out;
}

/// [glsl] with its material blocks (BufferMaterialBase, BufferMaterialMain)
/// made plain values of the same name, and the code that fills them from
/// the frame's material table at [base] and [main] (uvec4 offsets, GLSL
/// expressions), for the start of main.
/// [merged]: a merged Mesh program (merged_mesh.dart), whose copies take
/// the draw's material's rows (`mergedRows<Block>`, set by `mergedBegin`)
/// and repeat its last past them.
(String, String) _pulledMaterialBlocks(
  String glsl, {
  required String base,
  required String main,
  bool merged = false,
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
    // A merged program copies its largest member's rows with a constant
    // bound, so the copy stays in registers, each row past the draw's own
    // read again from its last.
    final row = merged ? 'min(i, max(mergedRows$block, 1u) - 1u)' : 'i';
    copies.writeln('  for (uint i = 0u; i < ${n}u; i++) {');
    copies.writeln('    $inst.data[i] = pulledMaterials.data[$at + $row];');
    copies.writeln('  }');
  }
  return (out, copies.toString());
}

/// The frame's material table as a stage declares it: a storage block of
/// uvec4s (`Raw…`, as the runner binds storage blocks by name).
const _materialTable =
    'layout(std430) readonly buffer RawPulledMaterials { uvec4 data[]; } '
    'pulledMaterials;\n';

/// [glsl], a slice program's pixel stage, in pulled form: the material's
/// offsets come from the vertex stage (`vPulledMaterial` at [location] − 1),
/// the material blocks are copied from the frame's material table (a
/// storage block of uvec4s) at those offsets, and each material texture
/// input is a 2D array sampled at the material's layer (`TEX(n)` becomes
/// `pulledTexN(0u, uv)`, see [pulledBody]). [merged]: a merged Mesh program.
String? pulledPixel(
  String glsl, {
  required int location,
  List<(String, String, String, List<int>)> fromVertex = const [],
  bool merged = false,
}) {
  if (_overlaps(glsl, 'in', location, fromVertex)) {
    return null;
  }
  final (out0, copies) = _pulledMaterialBlocks(
    glsl,
    base: 'vPulledMaterial.x',
    main: 'vPulledMaterial.y',
    merged: merged,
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
  // A merged program's layer block starts with its header (surface, flags).
  final layers = merged ? 'vPulledMaterial.z + 1u' : 'vPulledMaterial.z';
  for (final n in textures) {
    functions.writeln(
      'vec4 pulledTex$n(uint unused, vec2 uv) {\n'
      '  float layer = float(pulledMaterials.data[$layers + ${n ~/ 4}u]'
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
  // A translated stage (no body: a material the surface generator refuses)
  // samples its material inputs as 2D textures itself, so it has no pulled
  // form; its draws keep the plan's own records.
  if (include == null) return textures.isEmpty ? out : null;
  out = out.replaceRange(include.start, include.start, '$head$functions');
  final begin = merged
      ? '  mergedBegin(pulledMaterials.data[vPulledMaterial.z]);\n'
      : '';
  return out.replaceFirst(
    'void main() {',
    'void main() {\n$viewFill$begin$copies',
  );
}

/// A program body in pulled form: its `TEX(n)` reads a material input's
/// array through `pulledTexN` when the program says so (`PULLED_TEX`).
/// Its `CASCADE_INDEX` (a shadow program's cascade: the batch's start
/// instance plus the instance) is the cascade the cluster carries in a
/// pulled vertex stage (`PULLED_CASCADE`).
String pulledBody(String body) => body
    .replaceFirst(
      RegExp(r'#define TEX\(n\) [^\n]*'),
      '#ifdef PULLED_TEX\n#define TEX(n) pulledTex##n(0u\n#else\n'
      r'#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, Sampler_sMaterialInput##n##_S)'
      '\n#endif',
    )
    .replaceFirstMapped(
      RegExp(r'#define CASCADE_INDEX [^\n]*'),
      (m) =>
          '#ifdef PULLED_CASCADE\n#define CASCADE_INDEX (pulledCascade)\n'
          '#else\n${m[0]}\n#endif',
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

/// The varying locations [glsl] declares itself in direction [dir].
Set<int> _locations(String glsl, String dir) => {
  for (final m in RegExp(
    'layout\\(location = (\\d+)\\) (?:flat |noperspective )?\\w* ?$dir ',
  ).allMatches(glsl))
    int.parse(m[1]!),
};

/// Whether [glsl]'s own varyings ([dir]) take a location the pulled form
/// adds: [location] (the instance), the one below (the material offsets)
/// and [hand]'s.
bool _overlaps(
  String glsl,
  String dir,
  int location,
  List<(String, String, String, List<int>)> hand,
) {
  final own = _locations(glsl, dir);
  return own.contains(location) ||
      own.contains(location - 1) ||
      hand.any((h) => h.$4.any(own.contains));
}

/// The pulled varyings' top location for a program whose vertex stage is
/// [vertex]: 15, or 14 when the program takes 15 itself (the shadow
/// programs' clamped depth for mcsm/depth_clamp.frag).
int pulledLocationFor(String vertex) =>
    _locations(vertex, 'out').contains(15) ? 14 : 15;

/// The bit a cluster word's cascade starts at (its cluster below).
const cascadeShift = 28;

/// The cascades CS_CullShadowCasters tests, whatever the set's count.
/// [ORACLE2 ep201 Treasure Room Intro, pass 46]
const _cascades = 4;

/// The key light's cascades in pulled form, one thread per caster row.
/// The builder's reach (shadow_casters.dart): the mesh box's corners
/// through the world, their light-space x and y (`cull.rot`), must meet the
/// view's rectangle (`cull.rect`). Then the exe's caster test
/// (CS_CullShadowCasters): the mesh sphere (InstanceRow.sphere; its radius
/// as stored) against each of the four cascades' planes, rows 8–13 of 13 in
/// `RawPulledCascades` (past the buffer reads 0, as D3D's fetch), gives the
/// first and last cascade, and each from the first to the last appends the
/// row's clusters to its bucket with the cascade in the cluster word's top
/// bits ([cascadeShift]). The boxes are `RawPulledBoxes` (8 floats a row).
String pulledCascadeCullShader() =>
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
layout(std430) readonly buffer RawPulledBoxes { float d[]; } pulledBoxes;
layout(std430) readonly buffer RawPulledCascades { vec4 d[]; } pulledCascades;
uniform BufferPulledCascadeCull {
  vec4 rot[2];
  vec4 rect;
  uvec4 counts;
} cull;

vec4 cascadeRow(uint row) {
  return row < cull.counts.y ? pulledCascades.d[row] : vec4(0.0);
}

void main() {
  uint i = gl_GlobalInvocationID.x;
  if (i >= cull.counts.x) return;
  InstanceRow inst = loadInstanceRow(i);
  ObjectRow obj = loadObjectRow(inst.object);
  vec4 r0 = obj.sWorldMatrix[0], r1 = obj.sWorldMatrix[1], r2 = obj.sWorldMatrix[2];
  vec4 lo4 = vec4(1e38), hi4 = vec4(-1e38);
  for (uint k = 0u; k < 8u; k++) {
    vec3 p = vec3(pulledBoxes.d[i * 8u + (k & 1u) * 3u],
                  pulledBoxes.d[i * 8u + 1u + ((k >> 1) & 1u) * 3u],
                  pulledBoxes.d[i * 8u + 2u + ((k >> 2) & 1u) * 3u]);
    vec3 w = vec3(fma(p.z, r0.z, fma(p.y, r0.y, p.x * r0.x)) + r0.w,
                  fma(p.z, r1.z, fma(p.y, r1.y, p.x * r1.x)) + r1.w,
                  fma(p.z, r2.z, fma(p.y, r2.y, p.x * r2.x)) + r2.w);
    vec2 l = vec2(dot(w, cull.rot[0].xyz), dot(w, cull.rot[1].xyz));
    lo4.xy = min(lo4.xy, l);
    hi4.xy = max(hi4.xy, l);
  }
  if (!(lo4.x <= cull.rect.z && cull.rect.x <= hi4.x &&
        lo4.y <= cull.rect.w && cull.rect.y <= hi4.y)) return;
  vec4 s = inst.sphere;
  vec3 at = vec3(fma(s.z, r0.z, fma(s.y, r0.y, s.x * r0.x)) + r0.w,
                 fma(s.z, r1.z, fma(s.y, r1.y, s.x * r1.x)) + r1.w,
                 fma(s.z, r2.z, fma(s.y, r2.y, s.x * r2.x)) + r2.w);
  uint lo = ${_cascades}u, hi = 0u;
  for (uint c = 0u; c < ${_cascades}u; c++) {
    bool inside = true;
    for (uint p = 8u; p <= 13u && inside; p++) {
      vec4 plane = cascadeRow(c * 13u + p);
      inside = plane.w + fma(plane.z, at.z, fma(plane.y, at.y, plane.x * at.x)) >= -s.w;
    }
    if (inside) {
      lo = min(c, lo);
      hi = max(c, hi);
    }
  }
  if (hi < lo) return;
  uint n = (inst.indexCount + ${clusterIndices - 1}u) / ${clusterIndices}u;
  for (uint c = lo; c <= hi; c++) {
    uint at2 = atomicAdd(pulledArgs.d[inst.bucket * 4u + 1u], n);
    uint base = pulledBuckets.d[inst.bucket] + at2;
    for (uint k = 0u; k < n; k++) {
      pulledClusters.d[(base + k) * 2u] = i;
      pulledClusters.d[(base + k) * 2u + 1u] = k | (c << ${cascadeShift}u);
    }
  }
}
''';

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
/// In a bucket that keeps the plan's order an instance's clusters go at its
/// `clusterBase` instead, so they draw in the same order every frame (the
/// appends' order is the GPU's, which moved silhouette pixels from run to
/// run where the depth test lets the last draw win a tie); a dropped one
/// there fills its place with clusters past its last index, which draw
/// nothing (the vertex stage clamps to that index).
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
  bool ordered = inst.clusterBase != 0xffffffffu;
  bool kept = true;
  if (s.w >= 0.0) {
    ObjectRow obj = loadObjectRow(inst.object);
    vec4 r0 = obj.sWorldMatrix[0], r1 = obj.sWorldMatrix[1], r2 = obj.sWorldMatrix[2];
    vec3 c = vec3(dot(r0.xyz, s.xyz) + r0.w, dot(r1.xyz, s.xyz) + r1.w,
                  dot(r2.xyz, s.xyz) + r2.w);
    float radius = s.w * sqrt(dot(r0.xyz, r0.xyz) + dot(r1.xyz, r1.xyz) +
                              dot(r2.xyz, r2.xyz));
    for (int k = 0; k < 6; k++) {
      if (dot(cull.planes[k].xyz, c) + cull.planes[k].w < -radius) kept = false;
    }
  }
  if (!kept && !ordered) return;
  uint n = (inst.indexCount + ${clusterIndices - 1}u) / ${clusterIndices}u;
  uint at = atomicAdd(pulledArgs.d[inst.bucket * 4u + 1u], n);
  uint base = pulledBuckets.d[inst.bucket] + (ordered ? inst.clusterBase : at);
  // Past the last index: a dropped instance's place in an ordered range.
  uint past = kept ? 0u : n;
  for (uint k = 0u; k < n; k++) {
    pulledClusters.d[(base + k) * 2u] = i;
    pulledClusters.d[(base + k) * 2u + 1u] = k + past;
  }
}
''';
