// S1's mesh programs in pulled form (the spec of S1's cook, "Step 3 in
// detail"): the vertex inputs from the cooked pools, `S1Object` from the
// object row, `MaterialParams` from the frame's material table and the
// material textures from arrays. The arithmetic of the programs is
// unchanged; only where their inputs come from moves.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart'
    show instanceRow, cookFeaturesFile, ttObjectRow;

import '../slice/shader_bundle.dart';
import 'cook_programs.dart' show CookedPrograms, pulledLocation;
import 'pulled_program.dart';

/// S1's material inputs in the order of their layers in the material table.
/// The runner's layout for S1 names them in the same order.
const ttMaterialTextures = [
  'diffuse_map',
  'light_map',
  'emissive_map',
  'aux_map',
];

/// S1's pool streams by vertex input semantic: the streams of cook_geometry's
/// .fscene packing, all floats.
({String stream, int size})? _ttStream(String semantic) => switch (semantic) {
  'POSITION0' => (stream: 'POSITION', size: 3),
  'NORMAL0' => (stream: 'NORMAL', size: 3),
  'TEXCOORD0' => (stream: 'UV0', size: 2),
  'TEXCOORD1' => (stream: 'UV1', size: 2),
  'COLOR0' => (stream: 'COLOR_0', size: 4),
  'TANGENT0' => (stream: 'TANGENT', size: 4),
  'BLENDINDICES0' => (stream: 'JOINTS_0', size: 4),
  'BLENDWEIGHT0' => (stream: 'WEIGHTS_0', size: 4),
  _ => null,
};

const _material = 'MaterialParams';

/// The members of [glsl]'s `MaterialParams` block, null when it has none or
/// a member is not a vec4 (the table holds it as uvec4s).
List<String>? _materialMembers(String glsl) {
  final m = RegExp(
    'uniform $_material \\{([^}]*)\\}\\s*(\\w+);',
  ).firstMatch(glsl);
  if (m == null) return null;
  final members = <String>[];
  for (final line in m[1]!.split(';')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final d = RegExp(r'^(?:highp |mediump )?vec4 (\w+)$').firstMatch(t);
    if (d == null) return null;
    members.add(d[1]!);
  }
  return members;
}

/// [glsl]'s `MaterialParams` block made a plain value of the same name, and
/// the code that fills it from the frame's material table at [at] (a uvec4
/// offset, a GLSL expression). Unchanged without the block.
(String, String) _materialFromTable(String glsl, String at) {
  final members = _materialMembers(glsl);
  final re = RegExp('uniform $_material \\{([^}]*)\\}\\s*(\\w+);');
  final m = re.firstMatch(glsl);
  if (members == null || m == null) return (glsl, '');
  final inst = m[2]!;
  final copies = StringBuffer();
  for (var i = 0; i < members.length; i++) {
    copies.writeln(
      '  $inst.${members[i]} = uintBitsToFloat(pulledMaterials.data[$at + ${i}u]);',
    );
  }
  return (
    glsl.replaceFirst(
      re,
      'struct Pulled$_material {${m[1]}};\nPulled$_material $inst;',
    ),
    copies.toString(),
  );
}

const _materialTable =
    'layout(std430) readonly buffer RawPulledMaterials { uvec4 data[]; } '
    'pulledMaterials;\n';

/// [glsl], an S1 vertex stage in the effect form, in pulled form: its inputs
/// read from the cooked pools at the cluster's vertex (a skinned stage's
/// joints and weights too), `S1Object` from the object row where the stage
/// has it and `MaterialParams` from the material table; the instance
/// goes to the pixel stage as `vPulledInstance` at [location] and the
/// material's offsets as `vPulledMaterial` at [location] − 1. Null when an
/// input has no pool stream.
String? pulledTtVertex(String glsl, {required int location}) {
  final inputs = <(String, String, String)>[]; // (type, name, semantic)
  var out = glsl.replaceAllMapped(
    RegExp(r'layout\(location = \d+\) in (\w+) (vsi\d+_(\w+));[^\n]*'),
    (m) {
      inputs.add((m[1]!, m[2]!, m[3]!));
      return '${m[1]} ${m[2]};';
    },
  );
  final blocks = StringBuffer(), reads = StringBuffer();
  final declared = <String>{};
  for (final (type, name, semantic) in inputs) {
    final s = _ttStream(semantic);
    if (s == null) return null;
    final block = poolBlock(s.stream);
    final inst = 'pool${s.stream.replaceAll('_', '')}';
    if (declared.add(block)) {
      blocks.writeln(
        'layout(std430) readonly buffer $block { float d[]; } $inst;',
      );
    }
    final at = 'v * ${s.size}u';
    final value = switch (s.size) {
      2 => 'vec2($inst.d[$at], $inst.d[$at + 1u])',
      3 => 'vec3($inst.d[$at], $inst.d[$at + 1u], $inst.d[$at + 2u])',
      _ =>
        'vec4($inst.d[$at], $inst.d[$at + 1u], $inst.d[$at + 2u], '
            '$inst.d[$at + 3u])',
    };
    if (type != 'vec${s.size}') return null;
    reads.writeln('  $name = $value;');
  }
  // A skinned stage has no S1Object: its joints and node transform stay the
  // draw's own blocks (JointInfo, FrameInfo), so its arithmetic is as it was.
  final object = RegExp(r'uniform S1Object \{[^}]*\}\s*(\w+);');
  final om = object.firstMatch(out);
  // An unskinned stage draws a skinned draw skinned once a frame too (the
  // builder's skin_once.dart): with the instance's skin stride set, its
  // position, normal and tangent are the skinning output's at its vertex
  // (Frame/skin.comp's 10 floats), the rest its pool's.
  final skinOnce = StringBuffer();
  if (om != null) {
    String? named(String semantic) => [
      for (final (_, name, sem) in inputs)
        if (sem == semantic) name,
    ].firstOrNull;
    final (p, n, t) = (named('POSITION0'), named('NORMAL0'), named('TANGENT0'));
    if (p != null) {
      blocks.writeln(
        'layout(std430) readonly buffer RawSkinOut { float d[]; } skinOut;',
      );
      String read(int at, int size) =>
          'vec$size(${[for (var i = 0; i < size; i++) 'skinOut.d[s + ${at + i}u]'].join(', ')})';
      skinOnce
        ..writeln(
          '  uint skinStride = (Instance.flags >> ${skinStrideShift}u) & 0xffu;',
        )
        ..writeln('  if (skinStride != 0u) {')
        ..writeln(
          '    uint s = Instance.skinOutput + '
          '(v - Instance.baseVertex) * skinStride;',
        )
        ..writeln('    $p = ${read(0, 3)};')
        ..write(n == null ? '' : '    $n = ${read(3, 3)};\n')
        ..write(t == null ? '' : '    $t = ${read(6, 4)};\n')
        ..writeln('  }');
    }
  }
  if (om != null) {
    out = out.replaceFirst(
      object,
      '${ttObjectRow.glslStruct()}'
      'layout(std430) readonly buffer RawPulledObjects { uint d[]; } pulledObjects;\n'
      '${ttObjectRow.glslLoader('pulledObjects.d')}'
      'ObjectRow ${om[1]};',
    );
  }
  final (withMaterial, copies) = _materialFromTable(
    out,
    '(Instance.materialBase / 4u)',
  );
  out = withMaterial;
  final pull = StringBuffer()
    ..write(instanceRow.glslStruct())
    ..writeln(
      'layout(std430) readonly buffer RawPulledInstances { uint d[]; } pulledInstances;',
    )
    ..write(instanceRow.glslLoader('pulledInstances.d'))
    ..writeln('InstanceRow Instance;')
    ..write(copies.isEmpty ? '' : _materialTable)
    ..writeln(
      'layout(std430) readonly buffer RawPulledClusters { uint d[]; } pulledClusters;',
    )
    ..writeln(
      'layout(std430) readonly buffer RawPoolIndices { uint d[]; } poolIndices;',
    )
    ..write(blocks)
    ..writeln('layout(location = $location) flat out uint vPulledInstance;')
    ..writeln(
      'layout(location = ${location - 1}) flat out uvec4 vPulledMaterial;',
    )
    ..writeln('void pullVertex() {')
    ..writeln('  uint instance = pulledClusters.d[gl_InstanceIndex * 2];')
    ..writeln('  uint cluster = pulledClusters.d[gl_InstanceIndex * 2 + 1];')
    ..writeln('  vPulledInstance = instance;')
    ..writeln('  Instance = loadInstanceRow(instance);')
    ..write(om == null ? '' : '  ${om[1]} = loadObjectRow(Instance.object);\n')
    ..write(copies)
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
    ..writeln(
      '  uint v = Instance.baseVertex + '
      'poolIndices.d[Instance.firstIndex + local];',
    )
    ..write(reads)
    ..write(skinOnce)
    ..writeln('}');
  if (!out.contains('void main() {')) return null;
  return out.replaceFirst(
    'void main() {',
    '$pull\nvoid main() {\n  pullVertex();',
  );
}

/// [glsl], S1's mesh pixel stage, in pulled form: `MaterialParams` from the
/// material table at `vPulledMaterial.x`, and each material texture
/// ([ttMaterialTextures]) a 2D array sampled at the material's layer. Null
/// when it samples a material texture in a way the rewrite doesn't cover.
String? pulledTtPixel(String glsl, {required int location}) {
  final (out0, copies) = _materialFromTable(glsl, 'vPulledMaterial.x');
  var out = out0;
  final functions = StringBuffer();
  for (var n = 0; n < ttMaterialTextures.length; n++) {
    final t = ttMaterialTextures[n];
    final decl = 'uniform texture2D $t;';
    if (!out.contains(decl)) continue;
    out = out.replaceFirst(decl, 'uniform texture2DArray $t;');
    final call = 'texture(sampler2D($t, ${t}_S), ';
    out = out.replaceAll(call, 'pulledTex$n(');
    // Any other read of it (a size, a fetch) has no array form here.
    if (RegExp('\\b$t\\b(?!_S)').allMatches(out).length != 1) return null;
    functions.writeln(
      'vec4 pulledTex$n(vec2 uv) {\n'
      '  float layer = float(pulledMaterials.data[vPulledMaterial.z + ${n ~/ 4}u]'
      '[${n % 4}]);\n'
      '  return texture(sampler2DArray($t, ${t}_S), vec3(uv, layer));\n}',
    );
  }
  // The functions follow the last material sampler's define, which they
  // use, and come before the code that calls them.
  final last = RegExp(
    '#define (?:${ttMaterialTextures.join('|')})_S s\\d+\\n',
  ).allMatches(out).lastOrNull;
  if (functions.isNotEmpty && last == null) return null;
  final head =
      '$_materialTable'
      'layout(location = ${location - 1}) flat in uvec4 vPulledMaterial;\n';
  if (last != null) out = out.replaceRange(last.end, last.end, '$functions');
  // The head follows a `#version` line, which must come first.
  final version = RegExp(r'^#version[^\n]*\n').firstMatch(out);
  out = version == null
      ? '$head$out'
      : out.replaceRange(version.end, version.end, head);
  if (!out.contains('void main() {')) return null;
  return out.replaceFirst('void main() {', 'void main() {\n$copies');
}

/// The pulled forms of S1's mesh programs in [effectTree] (cookTtPrograms'
/// `<out>/shaders`, its programs in `programs/S1/`): every unskinned vertex
/// stage and every pixel stage of a pass that draws meshes, with the culling
/// stages, under
/// `<pulledOut>/shaders/programs/`, compiled with [impellerc] into
/// `<pulledOut>/shaders/bundle/` when given. A stage without a pulled form is
/// listed in the result's refused; its draws keep their own records.
Future<CookedPrograms> cookTtPulled(
  String effectTree,
  String pulledOut, {
  String? impellerc,
}) async {
  final dst = Directory('$pulledOut/shaders/programs');
  if (dst.existsSync()) dst.deleteSync(recursive: true);
  final written = <String, int>{};
  final refused = <String>[];
  for (final f in Directory(
    '$effectTree/programs/S1',
  ).listSync(recursive: true).whereType<File>()) {
    final name = f.uri.pathSegments.last;
    final vertex =
        name.endsWith('UnskinnedVertex.vert') ||
        name.endsWith('UnskinnedDepthVertex.vert') ||
        name.endsWith('SkinnedVertex.vert');
    // The pixel stages of the passes that draw meshes: the main pass's,
    // the outlines', the shadow casters' and occlusion's, the glow mask's
    // (its emissive sets', and its flat colour, MaskFragment, for the rest).
    final pixel =
        name.endsWith('.frag') &&
        const [
          'TtMesh',
          'TtOutline',
          'TtShadowCaster',
          'TtShadowOcclusion',
          'TtGlowEmissive',
          'MaskFragment',
        ].any(name.startsWith);
    if (!vertex && !pixel) continue;
    final text = f.readAsStringSync();
    final pulled = vertex
        ? pulledTtVertex(text, location: pulledLocation)
        : pulledTtPixel(text, location: pulledLocation);
    if (pulled == null) {
      refused.add(name);
      continue;
    }
    File('${dst.path}/S1/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(pulled);
    written['S1'] = (written['S1'] ?? 0) + 1;
  }
  File('${dst.path}/PulledCull/cull.comp')
    ..createSync(recursive: true)
    ..writeAsStringSync(pulledCullShader());
  File('${dst.path}/PulledCull/cull_cascades.comp')
    ..createSync(recursive: true)
    ..writeAsStringSync(pulledCascadeCullShader());
  written['PulledCull'] = 2;
  File('$pulledOut/shaders/buffers.glsl')
    ..createSync(recursive: true)
    ..writeAsStringSync('');
  // What these programs take, for the builder to choose by: skinned draws
  // drawn as unskinned ones from the skinning output (pulledTtVertex).
  File(
    '$pulledOut/shaders/$cookFeaturesFile',
  ).writeAsStringSync(jsonEncode({'skinOnce': true}));
  final bundle = Directory('$pulledOut/shaders/bundle');
  if (bundle.existsSync()) bundle.deleteSync(recursive: true);
  bundle.createSync(recursive: true);
  final report = impellerc == null
      ? null
      : await buildEffectShaderBundle(
          pulledOut,
          impellerc: impellerc,
          effects: {'S1', 'PulledCull'},
          cacheDir: defaultShaderShardCache(),
        );
  return CookedPrograms(written, refused, report);
}
