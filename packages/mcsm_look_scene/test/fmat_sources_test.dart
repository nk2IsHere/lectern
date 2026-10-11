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

  test('the shared GLSL is identical in both stages of both files', () {
    final blocks = [
      for (final f in files) ...sharedBlocks(File(f).readAsStringSync()),
    ];
    expect(blocks, hasLength(4));
    expect(blocks.toSet(), hasLength(1));
  });
}
