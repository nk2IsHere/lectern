import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  test('a listing keeps the folder path and puts forward slashes after it', () {
    final tmp = Directory.systemTemp.createTempSync('slashed');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = tmp.path;
    File('$root/materials/a.gltf').createSync(recursive: true);
    final found = listSlashed(Directory(root), recursive: true);
    expect(found.every((e) => e.path.startsWith(root)), isTrue);
    expect(found.map((e) => e.path.substring(root.length)).toSet(), {
      '/materials',
      '/materials/a.gltf',
    });
    final file = found.whereType<File>().single;
    expect(GameFile.file(file.path).baseName, 'a.gltf');
  });
}
