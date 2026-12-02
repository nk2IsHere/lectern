import 'dart:io';

import 'package:mcsm_game/src/look/sliced_mesh_stem.dart';
import 'package:test/test.dart';

void main() {
  test('a mesh stem takes the spelling of its file', () {
    final dir = Directory.systemTemp.createTempSync('sliced_mesh_stem');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory('${dir.path}/meshes').createSync();
    File(
      '${dir.path}/meshes/ui_action_promptKeyboardQ.glb',
    ).writeAsBytesSync([0]);
    expect(
      slicedMeshStem(dir.path, 'ui_action_promptKeyboardq'),
      'ui_action_promptKeyboardQ',
    );
    expect(
      slicedMeshStem(dir.path, 'ui_action_promptKeyboardQ'),
      'ui_action_promptKeyboardQ',
    );
    expect(slicedMeshStem(dir.path, 'obj_none'), 'obj_none');
  });
}
