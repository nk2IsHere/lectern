import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  test('a listing gives paths with forward slashes', () {
    final tmp = Directory.systemTemp.createTempSync('slashed');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = slashed(tmp.path);
    File('$root/materials/a.gltf').createSync(recursive: true);
    final found = listSlashed(tmp, recursive: true);
    expect(found.every((e) => e.path.startsWith(root)), isTrue);
    expect(found.map((e) => e.path.substring(root.length)).toSet(), {
      '/materials',
      '/materials/a.gltf',
    });
    final file = found.whereType<File>().single;
    expect(GameFile.file(file.path).baseName, 'a.gltf');
  });
}
