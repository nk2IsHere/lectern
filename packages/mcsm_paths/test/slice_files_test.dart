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
      write('game/s1/metadata.yml', '# the season\n');
      write('game/s1/textures/a.png', 'season a');
      write('game/s1/textures/b.png', 'season b');
      // Another episode's file, which ep101's slice doesn't hold.
      write('game/s1/textures/c.png', 'ep102 only');
      // A name ep101's boot doesn't mount.
      write('game/s1/json/chore/x.chore.json', 'ep102 chore');
      write('game/s1/scripts/Menu.luac', 'menu');
      write('game/ep101/metadata.yml', 'dependencies: [s1]\n');
      write('game/ep101/textures/a.png', 'own a');
      write(
        'game/ep101/manifest.json',
        '{\n "slice": "ep101",\n "assets": [{"source": "a.d3dtx", "outputs": '
            '["textures/a.png"]}, {"source": "b.d3dtx", "outputs": '
            '["textures/B.png"]}, {"source": "scripts", "outputs": '
            '["scripts/Menu.luac"]}],\n "unresolved": [{"ref": "x.chore", '
            '"reason": "named, but not in this boot"}]\n}\n',
      );
      ep101 = '${tmp.path}/game/ep101';
    });

    test('a name that differs only in case finds its file, as the game '
        'does (sliceFile falls back to it on a volume that keeps case)', () {
      expect(sliceFileByCase(ep101, 'textures/A.PNG'), '$ep101/textures/a.png');
      expect(
        sliceFileByCase(ep101, 'textures/B.png'),
        '${tmp.path}/game/s1/textures/b.png',
      );
      // Not a file ep101's slice holds, in any case.
      expect(sliceFileByCase(ep101, 'textures/C.png'), isNull);
      expect(sliceFileByCase(ep101, 'textures/none.png'), isNull);
    });

    test("an episode reads its own file, else its season's it holds", () {
      expect(read(ep101, 'textures/a.png'), 'own a');
      expect(read(ep101, 'textures/b.png'), 'season b');
      // Another episode's files in the season are not its to read, as
      // GameApp.exe mounts only the episode's sets.
      expect(File(sliceFile(ep101, 'textures/c.png')).existsSync(), isFalse);
      expect(
        File(sliceFile(ep101, 'json/chore/x.chore.json')).existsSync(),
        isFalse,
      );
      expect(read(ep101, 'scripts/Menu.luac'), 'menu');
    });

    test("an episode's listings hold what its slice holds", () {
      final names = {
        for (final e in sliceListing(ep101, 'textures'))
          e.uri.pathSegments.last,
      };
      expect(names, {'a.png', 'b.png'});
      expect(sliceListing(ep101, 'scripts').length, 1);
      expect(sliceListing(ep101, 'json/chore'), isEmpty);
      expect(slicePaths(ep101), [
        'manifest.json',
        'scripts/Menu.luac',
        'textures/a.png',
        'textures/b.png',
      ]);
    });

    test('an overlay that depends on the stack goes on top', () {
      write('game/hd/metadata.yml', 'dependencies: s1\n');
      write('game/hd/textures/b.png', 'hd b');
      write('game/fix/metadata.yml', 'dependencies: [ep101]\norder: 1\n');
      write('game/fix/textures/a.png', 'fixed a');
      write('game/fix/textures/new.png', 'new');
      write('game/off/metadata.yml', 'dependencies: ep101\nenabled: false\n');
      write('game/off/textures/a.png', 'off a');
      // Another playable overlay on the season is not applied.
      write('game/ep102/metadata.yml', 'dependencies: [s1]\n');
      write('game/ep102/manifest.json', '{}');
      write('game/ep102/textures/b.png', 'ep102 b');
      expect(read(ep101, 'textures/a.png'), 'fixed a');
      expect(read(ep101, 'textures/b.png'), 'hd b');
      expect(SliceOverlays.of(ep101).mods, [
        '${tmp.path}/game/fix',
        '${tmp.path}/game/hd',
      ]);
      expect(
        {
          for (final e in sliceListing(ep101, 'textures'))
            e.uri.pathSegments.last,
        },
        {'a.png', 'b.png', 'new.png'},
      );
    });

    test('a pointer adds an overlay from another directory, and its '
        "folder of an overlay's name applies on top of that one alone", () {
      write('repo/mods/ui/metadata.yml', 'dependencies: [s1, s2]\n');
      write('repo/mods/ui/fonts/f.json', 'mod f');
      write('repo/mods/ui/s1/scripts/Menu.lua', 'mod menu');
      write('repo/mods/ui/s2/scripts/Other.lua', 's2 only');
      write('repo/mods/ui/packages/mod/lib/mod.dart', 'code');
      write('game/ui.yml', 'path: mods/ui\n');
      write('game/gone.yml', 'path: mods/gone\n');
      final saved = SliceOverlays.repo;
      SliceOverlays.repo = '${tmp.path}/repo';
      addTearDown(() => SliceOverlays.repo = saved);
      expect(read(ep101, 'scripts/Menu.lua'), 'mod menu');
      expect(read(ep101, 'fonts/f.json'), 'mod f');
      expect(read(ep101, 'scripts/Menu.luac'), 'menu');
      expect(File(sliceFile(ep101, 'scripts/Other.lua')).existsSync(), isFalse);
      expect(
        File(sliceFile(ep101, 's1/scripts/Menu.lua')).existsSync(),
        isFalse,
      );
      expect(SliceOverlays.of(ep101).mods, [
        '${tmp.path}/repo/mods/ui/s1',
        '${tmp.path}/repo/mods/ui',
      ]);
      expect(
        {
          for (final e in sliceListing(ep101, 'scripts'))
            e.uri.pathSegments.last,
        },
        {'Menu.lua', 'Menu.luac'},
      );
      expect(slicePaths(ep101), contains('scripts/Menu.lua'));
      expect(slicePaths(ep101), isNot(contains('s1/scripts/Menu.lua')));
      expect(slicePaths(ep101), isNot(contains('s2/scripts/Other.lua')));
      expect(slicePaths(ep101), isNot(contains('packages/mod/lib/mod.dart')));
    });

    test('a pointer turned off adds nothing', () {
      write('repo/mods/ui/metadata.yml', 'dependencies: [s1]\n');
      write('repo/mods/ui/textures/a.png', 'mod a');
      write('game/ui.yml', 'path: ${tmp.path}/repo/mods/ui\nenabled: false\n');
      expect(read(ep101, 'textures/a.png'), 'own a');
    });

    test('dependencies are followed to any depth', () {
      write('game/s1/metadata.yml', 'dependencies: common\n');
      write('game/common/metadata.yml', '# shared by both seasons\n');
      write('game/common/fonts/f.json', 'common f');
      write(
        'game/ep101/manifest.json',
        '{\n "assets": [{"source": "f.font", "outputs": ["fonts/f.json"]}]\n}\n',
      );
      expect(read(ep101, 'fonts/f.json'), 'common f');
      expect(SliceOverlays.of(ep101).beneath, [
        '${tmp.path}/game/s1',
        '${tmp.path}/game/common',
      ]);
    });

    test('an old slice path reads as its episode overlay', () {
      write('converted/game/ep201/metadata.yml', 'dependencies: [s2]\n');
      final old = '${tmp.path}/converted/s2/slices/ep201';
      expect(resolveSlice(old), '${tmp.path}/converted/game/ep201');
      expect(resolveSlice('${tmp.path}/elsewhere'), '${tmp.path}/elsewhere');
    });
  });
}
