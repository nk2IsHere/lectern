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

  test('a slice folder of its own reads as it is', () {
    write('slices/ep101/textures/a.png', 'a');
    final s = '${tmp.path}/slices/ep101';
    expect(sliceSeason(s), isNull);
    expect(sliceFile(s, 'textures/a.png'), '$s/textures/a.png');
    expect(sliceFile(s, 'textures/missing.png'), '$s/textures/missing.png');
  });

  test("an episode reads its own file, else the season's", () {
    write('game/s1/textures/a.png', 'season');
    write('game/s1/textures/b.png', 'season b');
    write('game/s1/episodes/ep101/textures/a.png', 'own');
    write('game/s1/episodes/ep101/manifest.json', '{}');
    // Another episode's file in the season folder, which ep101 doesn't list.
    write('game/s1/textures/c.png', 'ep102 only');
    write(
      'game/s1/episodes/ep101/files.txt',
      'manifest.json\ntextures/a.png\ntextures/b.png\n',
    );
    final s = '${tmp.path}/game/s1/episodes/ep101';
    expect(sliceSeason(s), '${tmp.path}/game/s1');
    expect(File(sliceFile(s, 'textures/a.png')).readAsStringSync(), 'own');
    expect(File(sliceFile(s, 'textures/b.png')).readAsStringSync(), 'season b');
    expect(sliceFile(s, 'manifest.json'), '$s/manifest.json');
    // Out of the episode's sight: its own (missing) path.
    expect(sliceFile(s, 'textures/c.png'), '$s/textures/c.png');
    expect(File(sliceFile(s, 'textures/c.png')).existsSync(), isFalse);
    final names = {
      for (final e in sliceListing(s, 'textures')) e.uri.pathSegments.last,
    };
    expect(names, {'a.png', 'b.png'});
    // The episode's a.png hides the season's.
    expect(
      sliceListing(
        s,
        'textures',
      ).where((e) => e.path.endsWith('a.png')).single.path,
      '$s/textures/a.png',
    );
  });
}
