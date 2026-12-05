import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart'
    show instanceRow, objectRow, ttObjectRow;
import 'package:mcsm_tool/src/cook/cook_programs.dart';
import 'package:mcsm_tool/src/cook/pulled_program.dart';
import 'package:test/test.dart';

// Shaped like the slicer's native programs (header, defines, a body
// include, main copying registers); no game shader text.
const _vertex = '''
#version 460 core
uniform BufferObject {
  vec4 sWorldMatrix[3];
} Object;
uniform BufferInstance {
  vec4 sLightmapTransform;
} Instance;
uvec4 v0, v1, o0, o1;
layout(location = 0) in vec4 vsi0_POSITION0; // POSITION0(r0)
layout(location = 1) in vec2 vsi1_TEXCOORD5; // TEXCOORD5(r1)
layout(location = 0) out vec4 vso0; // TEXCOORD2(r0)
#define IN_POSITION0 vsi0_POSITION0
#include "SceneGBuffer/bodies/x.glsl"

void main() {
  v0 = floatBitsToUint(vsi0_POSITION0);
  shaderMain();
}
''';

const _pixel = '''
#version 460 core
uniform BufferMaterialBase { uvec4 data[2]; } cb0;
uniform texture2D Sampler_sMaterialInput3; // t0
uniform sampler s0;
layout(location = 0) in vec4 psi0; // TEXCOORD0(r0)
#define BufferMaterialBase_B cb0
#define Sampler_sMaterialInput3_S s0
#include "SceneGBuffer/bodies/y.glsl"

void main() {
  shaderMain();
}
''';

void main() {
  test('pool streams by semantic', () {
    expect(poolStreamOf('TEXCOORD5'), (stream: 'UV5', kind: 'vec2'));
    expect(poolStreamOf('COLOR1')?.stream, '_COLOR_1');
    expect(poolStreamOf('SV_VertexID'), isNull);
  });

  test('a vertex stage reads its inputs from the pools at its cluster', () {
    final g = pulledVertex(_vertex, location: 7)!;
    expect(g, isNot(contains('in vec4 vsi0_POSITION0')));
    expect(g, contains('vec4 vsi0_POSITION0;'));
    expect(g, contains('ObjectRow Object;'));
    expect(g, contains('InstanceRow Instance;'));
    expect(g, contains('buffer RawPoolPOSITION { float d[]; }'));
    expect(g, contains('buffer RawPoolUV5 { float d[]; }'));
    // POSITION's three floats with D3D's w = 1.
    expect(
      g,
      contains(
        'vsi0_POSITION0 = vec4(vec3(poolPOSITION.d[v * 3u], '
        'poolPOSITION.d[v * 3u + 1u], poolPOSITION.d[v * 3u + 2u]), 1.0);',
      ),
    );
    expect(g, contains('flat out uint vPulledInstance'));
    expect(g, contains('void main() {\n  pullVertex();'));
    expect(g, contains('min(cluster * 192u + uint(gl_VertexIndex)'));
    expect(g, isNot(contains(' in float')));
  });

  test("a vertex stage's material comes from the table at its instance", () {
    final g = pulledVertex(
      _vertex.replaceFirst(
        'uvec4 v0',
        'uniform BufferMaterialBase { uvec4 data[7]; } cb4;\nuvec4 v0',
      ),
      location: 15,
    )!;
    expect(g, contains('PulledBufferMaterialBase cb4;'));
    expect(g, contains('readonly buffer RawPulledMaterials { uvec4 data[]; }'));
    expect(
      g,
      contains(
        'cb4.data[i] = pulledMaterials.data[(Instance.materialBase / 4u) + i];',
      ),
    );
  });

  test('an input with no pool stream refuses the program', () {
    expect(
      pulledVertex(_vertex.replaceAll('TEXCOORD5', 'PSIZE0'), location: 7),
      isNull,
    );
  });

  test('a pixel stage copies its material and samples arrays', () {
    final g = pulledPixel(_pixel, location: 7)!;
    expect(g, contains('PulledBufferMaterialBase cb0;'));
    expect(g, contains('uniform texture2DArray Sampler_sMaterialInput3;'));
    expect(g, contains('vec4 pulledTex3(uint unused, vec2 uv)'));
    expect(g, contains('#define PULLED_TEX'));
    expect(g.indexOf('vec4 pulledTex3'), lessThan(g.indexOf('#include')));
    expect(g, contains('i < 2u'));
    expect(g, contains('readonly buffer RawPulledMaterials { uvec4 data[]; }'));
    expect(g, isNot(contains('buffer RawPulledInstances')));
  });

  test('a translated pixel stage (no body) has no pulled form', () {
    // It samples its material inputs as 2D textures itself, which the
    // pulled form's arrays would break.
    final t = _pixel.replaceFirst(RegExp(r'#include "[^"]+"\n'), '');
    expect(t, isNot(contains('#include')));
    expect(pulledPixel(t, location: 7), isNull);
  });

  test("a pixel stage's Object reads come from the vertex stage", () {
    final reads = pixelRowReads(
      'Object.sObjectDiffuseColor * Object.sWorldMatrix[0].x + Object.nope',
    );
    expect(reads.object, ['sObjectDiffuseColor', 'sWorldMatrix']);
    final v = rowVaryings(reads, 13);
    expect(v.map((x) => x.$4), [
      [13],
      [12, 11, 10],
    ]);
    final px = pulledPixel(
      _pixel.replaceFirst(
        'uniform texture2D',
        'uniform BufferObject {\n  vec3 sObjectDiffuseColor;\n} Object;\n'
            'uniform texture2D',
      ),
      location: 15,
      fromVertex: v,
    )!;
    expect(px, contains('flat in vec3 pulledObject_sObjectDiffuseColor;'));
    expect(
      px,
      contains('Object.sWorldMatrix[2] = pulledObject_sWorldMatrix_2;'),
    );
    final vx = pulledVertex(_vertex, location: 15, toPixel: v)!;
    expect(vx, contains('layout(location = 13) flat out vec3'));
    expect(
      vx,
      contains(
        'pulledObject_sObjectDiffuseColor = Object.sObjectDiffuseColor;',
      ),
    );
  });

  test("an effect's pairs hand over the same members at the same places", () {
    // The program choice pairs a vertex stage with another file's pixel
    // stage, so one reading sObjectAlpha and one not must agree.
    final src = Directory.systemTemp.createTempSync('handover');
    addTearDown(() => src.deleteSync(recursive: true));
    final dir = Directory('${src.path}/Mesh/0')..createSync(recursive: true);
    File('${dir.path}/a.frag').writeAsStringSync('Object.sObjectDiffuseColor');
    File(
      '${dir.path}/b.frag',
    ).writeAsStringSync('Object.sObjectAlpha * Object.sObjectDiffuseColor');
    File('${dir.path}/a.vert').writeAsStringSync('');
    final (location, hand) = effectHandOver(
      src.path,
      Directory('${src.path}/Mesh'),
    );
    expect(location, 15);
    expect(
      [for (final h in hand) h.$2],
      ['sObjectAlpha', 'sObjectDiffuseColor'],
    );
    expect(
      [for (final h in hand) h.$4],
      [
        [13],
        [12],
      ],
    );
  });

  test("a body's TEX switches to the pulled form only when asked", () {
    final b = pulledBody(
      '#define TEX(n) texture(sampler2D(Sampler_sMaterialInput##n, '
      'Sampler_sMaterialInput##n##_S)\nvoid shaderMain() {}\n',
    );
    expect(b, contains('#ifdef PULLED_TEX\n#define TEX(n) pulledTex##n(0u'));
    expect(b, contains('#endif\nvoid shaderMain'));
  });

  test('a skinned vertex stage reads the skinning output', () {
    final skinned = _vertex
        .replaceFirst(
          'in vec4 vsi0_POSITION0; // POSITION0(r0)',
          'in vec3 vsi0_TEXCOORD7; // TEXCOORD7(r0)',
        )
        .replaceFirst(
          'in vec2 vsi1_TEXCOORD5; // TEXCOORD5(r1)',
          'in vec3 vsi1_NORMAL0; // NORMAL0(r1)',
        )
        .replaceAll('vsi0_POSITION0', 'vsi0_TEXCOORD7');
    final g = pulledVertex(skinned, location: 7)!;
    expect(g, contains('buffer RawSkinOut { uint d[]; } skinOut;'));
    expect(g, contains('uint skinAt = Instance.skinOutput + idx * '));
    expect(
      g,
      contains('vsi0_TEXCOORD7 = vec3(uintBitsToFloat(skinOut.d[skinAt])'),
    );
    // The normal from the output while the mesh's carries one, else its own.
    expect(
      g,
      contains('(skinNormals >= 1u ? unpackSnorm4x8(skinOut.d[skinAt + 3u])'),
    );
    expect(g, contains('poolNORMAL.d[v * 3u]'));
    expect(pulledVertex(_vertex, location: 7), isNot(contains('RawSkinOut')));
  });

  test("the app's pulled body reads the rows and clusters as the cook's "
      'programs do', () {
    final body = File(
      '../../packages/mcsm_look_scene/shaders/effects/bodies/pulled.glsl',
    ).readAsStringSync();
    for (final part in [
      objectRow.glslStruct(),
      objectRow.glslLoader('pulledObjects.d'),
      instanceRow.glslStruct(),
      instanceRow.glslLoader('pulledInstances.d'),
    ]) {
      expect(body, contains(part.trimRight()));
    }
    expect(body, contains('pulledCascade = cluster >> $cascadeShift;'));
    expect(body, contains('cluster &= ${(1 << cascadeShift) - 1}u;'));
    expect(body, contains('cluster * ${clusterIndices}u'));
  });

  test("the app's rows of S1's pulled stages are the cook's rows", () {
    final body = File(
      '../../packages/mcsm_look_scene/shaders/effects/bodies/scene/'
      'pulled_rows.glsl',
    ).readAsStringSync();
    for (final part in [
      ttObjectRow.glslStruct(),
      ttObjectRow.glslLoader('pulledObjects.d'),
      instanceRow.glslStruct(),
      instanceRow.glslLoader('pulledInstances.d'),
    ]) {
      expect(body, contains(part.trimRight()));
    }
    final vertex = File(
      '../../packages/mcsm_look_scene/shaders/effects/bodies/scene/'
      'pulled_vertex.glsl',
    ).readAsStringSync();
    expect(vertex, contains('cluster * ${clusterIndices}u'));
    expect(vertex, contains('(Instance.flags >> ${skinStrideShift}u) & 0xffu'));
  });

  test("the app's culling kernels are the cook's", () {
    String kernel(String name) =>
        File('../../packages/mcsm_look_scene/shaders/effects/compute/$name')
            .readAsStringSync()
            .replaceAll(RegExp(r'^//[^\n]*\n', multiLine: true), '');
    expect(kernel('pulled_cull.comp'), pulledCullShader());
    expect(kernel('pulled_cull_cascades.comp'), pulledCascadeCullShader());
  });
}
