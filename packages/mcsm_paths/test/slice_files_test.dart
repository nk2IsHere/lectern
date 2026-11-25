import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('slice_files'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  String read(String slice, String rel) =>
      File(sliceFile(slice, rel)).readAsStringSync();

  test('a slice folder of its own reads as it is', () {
    write('slices/ep101/textures/a.png', 'a');
    final s = '${tmp.path}/slices/ep101';
    expect(sliceFile(s, 'textures/a.png'), '$s/textures/a.png');
    expect(sliceFile(s, 'textures/missing.png'), '$s/textures/missing.png');
  });

  group('the game folder', () {
    late String ep101;
    setUp(() {
      write('game/s1/metadata.yml', 'kind: season\n');
      write('game/s1/textures/a.png', 'season a');
      write('game/s1/textures/b.png', 'season b');
      // Another episode's file, which ep101 doesn't see.
      write('game/s1/textures/c.png', 'ep102 only');
      write(
        'game/ep101/metadata.yml',
        'kind: episode\non: s1\nsees: files.txt\n',
      );
      write('game/ep101/textures/a.png', 'own a');
      write('game/ep101/manifest.json', '{}');
      write(
        'game/ep101/files.txt',
        'manifest.json\ntextures/a.png\ntextures/b.png\n',
      );
      ep101 = '${tmp.path}/game/ep101';
    });

    test("an episode reads its own file, else the season's it sees", () {
      expect(read(ep101, 'textures/a.png'), 'own a');
      expect(read(ep101, 'textures/b.png'), 'season b');
      expect(File(sliceFile(ep101, 'textures/c.png')).existsSync(), isFalse);
      final names = {
        for (final e in sliceListing(ep101, 'textures'))
          e.uri.pathSegments.last,
      };
      expect(names, {'a.png', 'b.png'});
    });

    test('an enabled mod on the episode or its season reads first', () {
      write('game/hd/metadata.yml', 'kind: mod\non: s1\n');
      write('game/hd/textures/b.png', 'hd b');
      write('game/fix/metadata.yml', 'kind: mod\non: [ep101]\norder: 1\n');
      write('game/fix/textures/a.png', 'fixed a');
      write('game/off/metadata.yml', 'kind: mod\non: ep101\nenabled: false\n');
      write('game/off/textures/a.png', 'off a');
      expect(read(ep101, 'textures/a.png'), 'fixed a');
      expect(read(ep101, 'textures/b.png'), 'hd b');
      expect(read(ep101, 'manifest.json'), '{}');
    });

    test('an old slice path reads as its episode overlay', () {
      write('converted/game/ep201/metadata.yml', 'kind: episode\non: s2\n');
      final old = '${tmp.path}/converted/s2/slices/ep201';
      expect(resolveSlice(old), '${tmp.path}/converted/game/ep201');
      expect(resolveSlice('${tmp.path}/elsewhere'), '${tmp.path}/elsewhere');
    });
  });
}
