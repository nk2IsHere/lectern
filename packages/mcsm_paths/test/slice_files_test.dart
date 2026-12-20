import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('slice_files');
    root = slashed(tmp.path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '$root/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  String read(String slice, String rel) =>
      sliceGameFile(slice, rel)!.readAsString();
  Set<String> names(String slice, String rel) => {
    for (final e in sliceEntries(slice, rel))
      e.rel.substring(e.rel.lastIndexOf('/') + 1),
  };

  test('a slice folder of its own reads as it is', () {
    write('slices/ep101/textures/a.png', 'a');
    final s = '$root/slices/ep101';
    expect(sliceGameFile(s, 'textures/a.png')!.path, '$s/textures/a.png');
    expect(sliceGameFile(s, 'textures/missing.png'), isNull);
    expect(sliceDiskPath(s, 'textures/a.png'), '$s/textures/a.png');
    expect(sliceDiskPath(s, 'textures/missing.png'), '$s/textures/missing.png');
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
      ep101 = '$root/game/ep101';
    });

    test(
      'a name that differs only in case finds its file, as the game '
      'does (sliceGameFile falls back to it on a volume that keeps case)',
      () {
        expect(
          sliceFileByCase(ep101, 'textures/A.PNG'),
          '$ep101/textures/a.png',
        );
        expect(
          sliceFileByCase(ep101, 'textures/B.png'),
          '$root/game/s1/textures/b.png',
        );
        // The folders too.
        expect(
          sliceFileByCase(ep101, 'TEXTURES/B.PNG'),
          '$root/game/s1/textures/b.png',
        );
        // Not a file ep101's slice holds, in any case.
        expect(sliceFileByCase(ep101, 'textures/C.png'), isNull);
        expect(sliceFileByCase(ep101, 'textures/none.png'), isNull);
      },
    );

    test("an episode reads its own file, else its season's it holds", () {
      expect(read(ep101, 'textures/a.png'), 'own a');
      expect(read(ep101, 'textures/b.png'), 'season b');
      // Another episode's files in the season are not its to read, as
      // GameApp.exe mounts only the episode's sets.
      expect(sliceGameFile(ep101, 'textures/c.png'), isNull);
      expect(sliceGameFile(ep101, 'json/chore/x.chore.json'), isNull);
      expect(read(ep101, 'scripts/Menu.luac'), 'menu');
    });

    test("an episode's listings hold what its slice holds", () {
      expect(names(ep101, 'textures'), {'a.png', 'b.png'});
      expect(sliceEntries(ep101, 'scripts').length, 1);
      expect(sliceEntries(ep101, 'json/chore'), isEmpty);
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
      expect(SliceOverlays.of(ep101).mods, ['$root/game/fix', '$root/game/hd']);
      expect(names(ep101, 'textures'), {'a.png', 'b.png', 'new.png'});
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
      SliceOverlays.repo = '$root/repo';
      addTearDown(() => SliceOverlays.repo = saved);
      expect(read(ep101, 'scripts/Menu.lua'), 'mod menu');
      expect(read(ep101, 'fonts/f.json'), 'mod f');
      expect(read(ep101, 'scripts/Menu.luac'), 'menu');
      expect(sliceGameFile(ep101, 'scripts/Other.lua'), isNull);
      expect(sliceGameFile(ep101, 's1/scripts/Menu.lua'), isNull);
      expect(SliceOverlays.of(ep101).mods, [
        '$root/repo/mods/ui/s1',
        '$root/repo/mods/ui',
      ]);
      expect(names(ep101, 'scripts'), {'Menu.lua', 'Menu.luac'});
      expect(slicePaths(ep101), contains('scripts/Menu.lua'));
      expect(slicePaths(ep101), isNot(contains('s1/scripts/Menu.lua')));
      expect(slicePaths(ep101), isNot(contains('s2/scripts/Other.lua')));
      expect(slicePaths(ep101), isNot(contains('packages/mod/lib/mod.dart')));
    });

    test('a pointer turned off adds nothing', () {
      write('repo/mods/ui/metadata.yml', 'dependencies: [s1]\n');
      write('repo/mods/ui/textures/a.png', 'mod a');
      write('game/ui.yml', 'path: $root/repo/mods/ui\nenabled: false\n');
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
        '$root/game/s1',
        '$root/game/common',
      ]);
    });

    test('an old slice path reads as its episode overlay', () {
      write('converted/game/ep201/metadata.yml', 'dependencies: [s2]\n');
      final old = '$root/converted/s2/slices/ep201';
      expect(resolveSlice(old), '$root/converted/game/ep201');
      expect(resolveSlice('$root/elsewhere'), '$root/elsewhere');
    });
  });

  group("an episode's base and its options' layers", () {
    setUp(() {
      write('game/s1/metadata.yml', 'format: 6\n');
      write('game/s1/textures/season.png', 'season');
      write('game/s1/textures/listed.png', 'season listed');
      write(
        'game/ep101/metadata.yml',
        'dependencies: [s1]\nformat: 6\noptions: [male, female]\n',
      );
      write('game/ep101/textures/shared.png', 'both');
      write('game/ep101/textures/unlisted.png', 'both, unlisted');
      for (final o in ['male', 'female']) {
        write(
          'game/ep101_$o/metadata.yml',
          'dependencies: [ep101]\nformat: 6\n',
        );
        write('game/ep101_$o/textures/own.png', o);
        write(
          'game/ep101_$o/manifest.json',
          '{\n "slice": "ep101_$o",\n "assets": [{"source": "a", "outputs": '
              '["textures/listed.png"]}]\n}\n',
        );
      }
      write('game/ep102/metadata.yml', 'dependencies: [s1]\nformat: 6\n');
      write(
        'game/ep102/manifest.json',
        '{\n "slice": "ep102",\n "assets": [{"source": "a", "outputs": '
            '["textures/shared.png"]}]\n}\n',
      );
    });

    test('a layer reads its base whole and the season as far as it holds '
        'it', () {
      final male = '$root/game/ep101_male';
      expect(read(male, 'textures/own.png'), 'male');
      expect(read(male, 'textures/shared.png'), 'both');
      expect(read(male, 'textures/unlisted.png'), 'both, unlisted');
      expect(read(male, 'textures/listed.png'), 'season listed');
      expect(sliceGameFile(male, 'textures/season.png'), isNull);
      expect(read('$root/game/ep101_female', 'textures/own.png'), 'female');
      expect(SliceOverlays.of(male).beneath, [
        '$root/game/ep101',
        '$root/game/s1',
      ]);
      expect(SliceOverlays.of(male).mods, isEmpty);
    });

    test('a worker that adopts a seed reads the layer as its sender', () async {
      final male = '$root/game/ep101_male';
      final seed = SliceSeed.of(male);
      // The worker reads no metadata and no asset list of its own.
      File('$root/game/ep101_male/manifest.json').deleteSync();
      File('$root/game/s1/metadata.yml').deleteSync();
      final read = await Isolate.run(() {
        final s = seed.adopt();
        return [
          for (final rel in [
            'textures/own.png',
            'textures/shared.png',
            'textures/listed.png',
            'textures/season.png',
          ])
            sliceGameFile(s, rel)?.readAsString(),
          SliceOverlays.of(s).beneath.join(','),
        ];
      });
      expect(read, [
        'male',
        'both',
        'season listed',
        null,
        '$root/game/ep101,$root/game/s1',
      ]);
    });

    test('a base is no mod of the episodes beside it', () {
      final ep102 = '$root/game/ep102';
      expect(SliceOverlays.of(ep102).mods, isEmpty);
      expect(sliceGameFile(ep102, 'textures/shared.png'), isNull);
      expect(Declarations.declaringMods('$root/game'), isEmpty);
      expect(SliceOverlays.isBase('$root/game/ep101'), isTrue);
      expect(SliceOverlays.isBase('$root/game/ep101_male'), isFalse);
    });
  });
}
