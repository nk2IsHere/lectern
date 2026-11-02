// Writes the instanced TtMesh colour shaders (perf3) to shaders/generated/
// from assets/materials/tt_mesh.fmat (lib/src/instancing/instanced_tt_mesh_source.dart).
// Run after changing tt_mesh.fmat:
//   dart packages/mcsm_look_scene/tool/gen_instanced_tt_mesh.dart
import 'dart:io';

import 'package:mcsm_look_scene/src/instancing/instanced_tt_mesh_source.dart';

void main() {
  final root = File.fromUri(Platform.script).parent.parent.path;
  final fmat = File('$root/assets/materials/tt_mesh.fmat').readAsStringSync();
  final out = Directory('$root/shaders/generated')..createSync(recursive: true);
  for (final MapEntry(:key, :value) in instancedTtMeshSources(fmat).entries) {
    final file = File('${out.path}/${generatedFileOf(key)}');
    file.writeAsStringSync(value);
    stdout.writeln('wrote ${file.path}');
  }
}
