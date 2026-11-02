import 'dart:io';

// The .fmat parser and validator (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat.dart' show compileFmat;
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look_scene/src/draw/materials.dart';

const files = [
  'assets/materials/tt_mesh.fmat',
  'assets/materials/tt_mesh_blend.fmat',
  'assets/materials/tt_mesh_add.fmat',
];

List<String> sharedBlocks(String source) {
  final re = RegExp(
    r'// --- shared \(identical in both stages and both files\) ---[\s\S]*?// --- shared end ---',
  );
  return [for (final m in re.allMatches(source)) m[0]!];
}

void main() {
  test('the TtMesh materials parse and validate', () {
    for (final f in files) {
      expect(
        () => compileFmat(File(f).readAsStringSync(), fileName: f),
        returnsNormally,
        reason: f,
      );
    }
  });

  const outlines = [
    'assets/materials/tt_outline.fmat',
    'assets/materials/tt_outline_2s.fmat',
    'assets/materials/tt_outline_blend.fmat',
  ];

  test('the three outline materials (REPORT-outline §4.3) parse and '
      'validate, and differ only in their header', () {
    String body(String f) {
      final s = File(f).readAsStringSync();
      return s.substring(s.indexOf('\nvertex {'));
    }

    for (final f in outlines) {
      expect(
        () => compileFmat(File(f).readAsStringSync(), fileName: f),
        returnsNormally,
        reason: f,
      );
    }
    expect({for (final f in outlines) body(f)}, hasLength(1));
  });

  test('TtMeshAdd (alpha modes 5 and 8) is TtMeshBlend with additive '
      'blending (SRCALPHA/ONE, 0x4f6c04) and alpha 1 without VAR_ALPHA', () {
    final blend = File(
      'assets/materials/tt_mesh_blend.fmat',
    ).readAsStringSync();
    final add = File('assets/materials/tt_mesh_add.fmat').readAsStringSync();
    final mat = compileFmat(add, fileName: 'tt_mesh_add.fmat').material;
    expect(mat.blending.name, 'additive');
    expect(mat.depthWrite, isFalse);
    expect(mat.culling.name, 'back');
    // The body differs only in the alpha line.
    String body(String s) => s.substring(s.indexOf('\nvertex {'));
    final alphaBlend = '    float a = d.a * vc.a * material_params.lm.z;\n';
    expect(body(blend), contains(alphaBlend));
    // TtMeshBlend tests the texture alpha (mode 3 on the alpha path) and
    // writes alpha 1 without VAR_ALPHA at the output; TtMeshAdd folds the
    // same choice into `a`.
    final blendOut =
        '    // Without VAR_ALPHA (misc.w 0: modes 0 and 3 on the alpha path, '
        'Constant\n'
        '    // Alpha set or Force As Alpha) the program writes alpha 1 (ps 12).\n'
        '    material.base_color = vec4(\n'
        '      max(col, vec3(0.0)),\n'
        '      material_params.misc.w > 0.5 ? a : 1.0\n'
        '    );\n';
    expect(body(blend), contains(blendOut));
    expect(
      body(add),
      body(blend)
          .replaceFirst(
            alphaBlend,
            '    // misc.w: the program has VAR_ALPHA (else the pixel shader '
            'writes alpha 1).\n'
            '    float a = material_params.misc.w > 0.5 ? d.a * vc.a * '
            'material_params.lm.z : 1.0;\n',
          )
          .replaceFirst(
            blendOut,
            '    material.base_color = vec4(max(col, vec3(0.0)), a);\n',
          ),
    );
  });

  test('the TtMesh material per draw: opaque, blend (effDWA depth write) '
      'or add', () {
    expect(ttMeshMaterialAsset(blend: false), 'assets/materials/tt_mesh.fmat');
    expect(
      ttMeshMaterialAsset(blend: true),
      'assets/materials/tt_mesh_blend.fmat',
    );
    expect(
      ttMeshMaterialAsset(blend: true, depthWrite: true),
      'assets/materials/tt_mesh_blend_depth.fmat',
    );
    expect(
      ttMeshMaterialAsset(blend: true, additive: true),
      'assets/materials/tt_mesh_add.fmat',
    );
  });

  test('the shared GLSL is identical in both stages of both files', () {
    final blocks = [
      for (final f in files) ...sharedBlocks(File(f).readAsStringSync()),
    ];
    expect(blocks, hasLength(2 * files.length));
    expect(blocks.toSet(), hasLength(1));
  });
}
