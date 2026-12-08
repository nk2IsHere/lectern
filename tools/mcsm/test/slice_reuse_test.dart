import 'dart:io';

import 'package:mcsm_tool/src/slice/slice_reuse.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('reuse'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a texture list gives the textures of its commit and overlay', () {
    final slices = '${dir.path}/slices', game = '${dir.path}/game';
    Directory('$game/ep1').createSync(recursive: true);
    writeTextureList(textureListPath(slices, 'ep1'), 'c1', [
      ('aa', 'Rock', [('textures/Rock.png', 12, 100)]),
    ]);
    writeTextureList(textureListPath(slices, 'ep2'), 'c1', [
      ('bb', 'sky', [('textures/sky.png', 1, 2)]),
    ]);
    final t = reuseTable(slices, ['$game/ep1', '$game/ep2'], 'c1');
    expect(t.keys, [reuseKey('aa', 'rock')]);
    final (overlay, files) = t[reuseKey('aa', 'Rock')]!;
    expect(overlay, '$game/ep1');
    expect(files, [('textures/Rock.png', 12, 100)]);
    expect(reuseTable(slices, ['$game/ep1'], 'c2'), isEmpty);
  });
}
