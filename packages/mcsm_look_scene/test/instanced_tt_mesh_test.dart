// The instanced TtMesh colour stages in shaders/generated/ are what
// tool/gen_instanced_tt_mesh.dart writes from today's tt_mesh.fmat (run it
// after changing the material), and they only re-route material_params.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look_scene/src/instancing/instanced_tt_mesh_source.dart';

void main() {
  final fmat = File('assets/materials/tt_mesh.fmat').readAsStringSync();
  final sources = instancedTtMeshSources(fmat);

  test('shaders/generated holds the current instanced TtMesh stages', () {
    for (final MapEntry(:key, :value) in sources.entries) {
      final file = File('shaders/generated/${generatedFileOf(key)}');
      expect(
        file.readAsStringSync(),
        value,
        reason:
            '$key is stale: run '
            'dart packages/mcsm_look_scene/tool/gen_instanced_tt_mesh.dart',
      );
    }
  });

  test(
    'every stage reads every material parameter from the instance blocks',
    () {
      for (final s in sources.values) {
        expect(s, contains('uniform TtMeshInstances {'));
        expect(s, isNot(contains('material_params')));
        expect(s, isNot(contains('uniform MaterialParams')));
      }
      expect(
        sources['TtMeshInstancedSkinnedVertex'],
        contains('#define SKIN_JOINT_BASE instance_skin.x'),
      );
    },
  );
}
