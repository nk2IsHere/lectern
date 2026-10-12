import 'dart:io';

// The .fmat parser and validator (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/fmat/fmat.dart' show compileFmat;
import 'package:flutter_test/flutter_test.dart';

const files = [
  'assets/materials/tt_mesh.fmat',
  'assets/materials/tt_mesh_blend.fmat',
];

List<String> sharedBlocks(String source) {
  final re = RegExp(
    r'// --- shared \(identical in both stages and both files\) ---[\s\S]*?// --- shared end ---',
  );
  return [for (final m in re.allMatches(source)) m[0]!];
}

void main() {
  test('both TtMesh materials parse and validate', () {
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

  test('the shared GLSL is identical in both stages of both files', () {
    final blocks = [
      for (final f in files) ...sharedBlocks(File(f).readAsStringSync()),
    ];
    expect(blocks, hasLength(4));
    expect(blocks.toSet(), hasLength(1));
  });
}
