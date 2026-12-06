import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/slice/material_gltf.dart';
import 'package:mcsm_tool/src/slice/material_vertex.dart';
import 'package:test/test.dart';

import 'material_gltf_test.dart'
    show body, crc, diffuse, normal, own, parameter, record, surface;

// The depth programs' data of a material: the vertex function of a material
// that moves its vertices, the vertex colour's alpha of the depth passes'
// test, the cloth's lobe power and a member's conversion of an agent's value.

const depthCrc = '00000000000000bb';

/// A depth pass's vertex body whose world position adds [offset] to each
/// component, as the shipped SceneShadowMap of an offset material does.
String depthBody({
  String offset = ' + MATERIAL_BASE(0).x',
  String values = '',
  String outputs = '',
}) =>
    '$values// What every effect reads through.\n'
    'void shaderMain() {\n'
    '  float t0 = (fma(float(IN_POSITION0.z), float(Instance.sMeshPositionScale.z), '
    'float((IN_POSITION0.w * Instance.sMeshPositionWScale.z))) + '
    'Instance.sMeshPositionOffset.z);\n'
    '  float t1 = ((t0 * Object.sWorldMatrix[2].z) + Object.sWorldMatrix[2].w)$offset;\n'
    '$outputs'
    '  OUT(o0, (fma(vec4(t1), vec4(Camera.sViewProjectionMatrix[2]), '
    'vec4(fma(vec4(t0), vec4(Camera.sViewProjectionMatrix[0]), '
    'vec4((t0 * Camera.sViewProjectionMatrix[1]))))) + '
    'Camera.sViewProjectionMatrix[3]));\n'
    '}\n';

Map<String, Object?> withDepth(Map<String, Object?> r) {
  final slot = ((r['slots'] as Map)['0'] as Map).cast<String, Object?>();
  slot['passes'] = [
    ...(slot['passes'] as List),
    {'pass': 5, 'blend': 0, 'crc': depthCrc},
  ];
  return r;
}

GltfMaterial writeWith(
  Map<String, Object?> r,
  String part, {
  DepthStages? depth,
  (int, int)? lobe,
  Map<String, Object?> keys = const {},
}) => gltfMaterial(
  MaterialSource(
    record: r,
    material: T3Material.fromRecord(r),
    chain: (k) => keys[k],
    body: (c) => c == crc ? body(part) : null,
    texture: (_) => 0,
    name: (k) => const {
      'aaaaaaaaaaaaaaaa': 'Material - Offset',
      'bbbbbbbbbbbbbbbb': 'Material - Tint',
      'cccccccccccccccc': 'Material - Power',
    }[k],
    lobe: (c) => c == crc ? lobe : null,
    depth: (c) => c == depthCrc ? depth : null,
  ),
)!;

void main() {
  skinnedVertex();
  test('a material offset in the depth programs makes a vertex function', () {
    final v = vertexFunction(
      depthBody(),
      (record(parameters: [parameter('aaaaaaaaaaaaaaaa', 0)])['slots']
              as Map)['0']
          as Map<String, Object?>,
      (k) => k == 'aaaaaaaaaaaaaaaa' ? 'Material - Offset' : null,
    )!;
    expect(v.uri, 'surfaces/${v.hash}.glsl#vertex_${v.hash}');
    expect(
      v.text,
      contains('uniform Material_${v.hash} {\n  float offset;\n};'),
    );
    expect(
      v.text,
      contains(
        'vec3 vertex_${v.hash}(vec4 inPosition, vec3 inNormal, vec4 inColor) {',
      ),
    );
    expect(
      v.text,
      contains(
        'float t1 = ((t0 * Object.sWorldMatrix[2].z) + '
        'Object.sWorldMatrix[2].w) + offset;',
      ),
    );
    expect(v.text, contains('fma(float(inPosition.z)'));
    expect(v.text, contains('  return vec3(t0, t0, t1);'));
  });

  test('a plain world position makes no vertex function', () {
    expect(
      vertexFunction(
        depthBody(offset: ''),
        (record()['slots'] as Map)['0'] as Map<String, Object?>,
        (_) => null,
      ),
      isNull,
    );
  });

  test('a position that reads another input refuses', () {
    expect(
      () => vertexFunction(
        depthBody(offset: ' + IN_TEXCOORD0.x + MATERIAL_BASE(0).x'),
        (record(parameters: [parameter('aaaaaaaaaaaaaaaa', 0)])['slots']
                as Map)['0']
            as Map<String, Object?>,
        (_) => null,
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('the writer gives the vertex function, its members and their '
      'agent properties', () {
    final g = writeWith(
      withDepth(
        record(
          textures: {0: diffuse},
          parameters: [parameter('aaaaaaaaaaaaaaaa', 0)],
          runtime: {'aaaaaaaaaaaaaaaa': 'dddddddddddddddd'},
        ),
      ),
      surface('  o.albedo = TEX(0), s.uv0).xyz;'),
      depth: (
        vertex: '',
        vertexBody: depthBody(),
        pixel: null,
        pixelBody: null,
      ),
      keys: {'aaaaaaaaaaaaaaaa': 2.5},
    );
    expect(own(g)['vertex'], g.vertex!.uri);
    expect(own(g)['runtime'], {'offset': 'dddddddddddddddd'});
    expect(own(g)['parameters'], {'offset': 2.5});
  });

  test('a depth test of the vertex colour\'s alpha', () {
    const vertex = '#define V_TEXCOORD0 o0\n#define V_TEXCOORD1 o1\n';
    final body = depthBody(outputs: '  OUT(o1, IN_COLOR0.xyzw);\n');
    String pixel(String alpha) =>
        'void shaderMain() {\n'
        '  float t0 = fma(float(TEX(0), IN_TEXCOORD0.xy).w), float($alpha), -0.5);\n'
        '  if (0.0 >= t0) discard;\n'
        '}\n';
    expect(
      alphaTakesVertexColor((
        vertex: vertex,
        vertexBody: body,
        pixel: '',
        pixelBody: pixel('IN_TEXCOORD1.w'),
      )),
      isTrue,
    );
    expect(
      alphaTakesVertexColor((
        vertex: vertex,
        vertexBody: body,
        pixel: '',
        pixelBody: pixel('MATERIAL_BASE(0).x'),
      )),
      isFalse,
    );
  });

  test('the cloth\'s lobe power is the scalar that the main pass reads', () {
    final g = writeWith(
      record(
        textures: {0: normal, 3: diffuse},
        parameters: [parameter('cccccccccccccccc', 4)],
      ),
      surface(
        '  o.albedo = TEX(3), s.uv0).xyz;\n'
        '#ifdef LOBE_POWER\n'
        '  o.specular = ((TEX(0), s.uv0).x * vec3(1.0, 0.5, 0.25)) * '
        '1.0);\n'
        '#endif',
        flags: '#define SURFACE_SPECULAR\n#define SURFACE_SHEEN',
      ),
      lobe: (0, 4),
      keys: {'cccccccccccccccc': 6.0},
    );
    expect(g.refusal, isNull);
    expect(own(g)['shading'], 'cloth');
    expect(own(g)['lobePower'], 6.0);
  });

  test('a member that an agent overrides has its conversion', () {
    final r = record(
      textures: {0: diffuse},
      parameters: [
        {...parameter('bbbbbbbbbbbbbbbb', 0, width: 3), 'flags': 3},
        {...parameter('cccccccccccccccc', 4), 'property': 2},
      ],
      runtime: {
        'bbbbbbbbbbbbbbbb': 'eeeeeeeeeeeeeeee',
        'cccccccccccccccc': 'ffffffffffffffff',
      },
    );
    final g = writeWith(
      r,
      surface(
        '  o.albedo = TEX(0), s.uv0).xyz * MATERIAL_BASE(0).xyz;\n'
        '  o.emissive = vec3(MATERIAL_BASE(1).x);',
        flags: '#define SURFACE_UNLIT',
      ),
    );
    expect(own(g)['conversions'], {'tint': 'gamma', 'power': 'power'});
  });
}

void skinnedVertex() {
  test("a skinned key's depth stage gives the skinned vertex function", () {
    final r = record(parameters: [parameter('aaaaaaaaaaaaaaaa', 0)]);
    final slot = ((r['slots'] as Map)['0'] as Map).cast<String, Object?>();
    const skinned =
        '// What every effect reads through.\n'
        'void shaderMain() {\n'
        '  OUT(o0, (fma(vec4((IN_TEXCOORD7.z + MATERIAL_BASE(0).x)), '
        'vec4(Camera.sViewProjectionMatrix[2]), '
        'vec4(fma(vec4(IN_TEXCOORD7.x), vec4(Camera.sViewProjectionMatrix[0]), '
        'vec4((IN_TEXCOORD7.y * Camera.sViewProjectionMatrix[1]))))) + '
        'Camera.sViewProjectionMatrix[3]));\n'
        '}\n';
    final v = vertexFunction(
      depthBody(),
      slot,
      (k) => k == 'aaaaaaaaaaaaaaaa' ? 'Material - Offset' : null,
      skinnedBody: skinned,
    )!;
    expect(
      v.text,
      contains(
        'vec3 vertexSkinned_${v.hash}(vec3 inWorld, vec3 inNormal, '
        'vec4 inColor) {\n'
        '  return vec3(inWorld.x, inWorld.y, (inWorld.z + offset));\n'
        '}',
      ),
    );
    // Without the skinned stage the file holds the plain function alone.
    final plain = vertexFunction(
      depthBody(),
      slot,
      (k) => k == 'aaaaaaaaaaaaaaaa' ? 'Material - Offset' : null,
    )!;
    expect(plain.text, isNot(contains('vertexSkinned')));
    expect(plain.hash, isNot(v.hash));
  });
}
