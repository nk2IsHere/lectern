import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  test('a listing gives each path under the folder after a forward slash', () {
    final tmp = Directory.systemTemp.createTempSync('slashed');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = tmp.path.replaceAll(r'\', '/');
    File('$root/materials/a.gltf').createSync(recursive: true);
    final found = listSlashed(Directory(root), recursive: true);
    expect(found.map((e) => e.path.substring(root.length)).toSet(), {
      '/materials',
      '/materials/a.gltf',
    });
    final file = found.whereType<File>().single;
    expect(GameFile.file(file.path).baseName, 'a.gltf');
  });
}
