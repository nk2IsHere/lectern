import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Paths in the forms that Windows gives: backslashes throughout, and the
/// `<folder>\<entry>` of a listing after a folder with forward slashes. Each
/// form names a packed overlay of a game folder on this computer.
void main() {
  group('slashed', () {
    test('a Windows path keeps its drive', () {
      expect(slashed(r'F:\mcsm\data'), 'F:/mcsm/data');
      expect(slashed(r'F:\mcsm\data\'), 'F:/mcsm/data');
      expect(
        slashed(r'F:\mcsm\data/converted/game\ep201'),
        'F:/mcsm/data/converted/game/ep201',
      );
      expect(slashed(r'F:\'), 'F:/');
      expect(slashed('F:/'), 'F:/');
    });

    test('a path with forward slashes stays as it is', () {
      const p = '/Users/x/data/converted/game/ep201';
      expect(identical(slashed(p), p), isTrue);
      expect(slashed('$p/'), p);
      expect(slashed('/'), '/');
    });

    test('the name and the folder of a path in any form', () {
      const p = r'F:\mcsm\data/converted/game\ep201';
      expect(baseNameOf(p), 'ep201');
      expect(folderOf(p), 'F:/mcsm/data/converted/game');
      expect(baseNameOf('ep201'), 'ep201');
      expect(folderOf('ep201'), '.');
    });

    test("an overlay's archive is named after its folder", () {
      const p = r'F:\mcsm\data/converted/game\ep201';
      expect(
        PackedLayer.archivePath(p),
        'F:/mcsm/data/converted/game/ep201/ep201.zip',
      );
      expect(
        PackedLayer.cookedPath(p),
        'F:/mcsm/data/converted/game/ep201/cooked.zip',
      );
    });
  });

  group('a packed overlay', () {
    late String game;
    setUpAll(() {
      final tmp = Directory.systemTemp.createTempSync('windows_paths');
      addTearDown(() => tmp.deleteSync(recursive: true));
      game = '${slashed(tmp.resolveSymbolicLinksSync())}/game';
      void write(String rel, String text) => (File(
        '$game/$rel',
      )..parent.createSync(recursive: true)).writeAsStringSync(text);
      write('s1/metadata.yml', '# the season\n');
      write('s1/textures/b.png', 'season b');
      write('ep101/metadata.yml', 'dependencies: [s1]\n');
      write('ep101/textures/a.png', 'own a');
      write(
        'ep101/manifest.json',
        '{\n "slice": "ep101",\n "assets": [{"source": "b.d3dtx", "outputs": '
            '["textures/b.png"]}]\n}\n',
      );
      packOverlay('$game/s1');
      packOverlay('$game/ep101');
    });

    Map<String, String> forms() => {
      'a listing': '$game\\ep101',
      'backslashes': '$game/ep101'.replaceAll('/', r'\'),
      'a trailing backslash': '$game\\ep101\\',
    };

    for (final form in ['a listing', 'backslashes', 'a trailing backslash']) {
      test('in the form of $form is read', () {
        final dir = forms()[form]!;
        final manifest = overlayGameFile(dir, 'manifest.json');
        expect(manifest?.packed, isTrue);
        expect(manifest!.readAsString(), contains('"slice": "ep101"'));
        expect(SliceOverlays.playable(dir), isTrue);
        expect(SliceOverlays.of(dir).own, '$game/ep101');
        expect(SliceOverlays.of(dir).beneath, ['$game/s1']);
        expect(sliceGameFile(dir, 'textures/a.png')?.readAsString(), 'own a');
        expect(
          sliceGameFile(dir, 'textures/b.png')?.readAsString(),
          'season b',
        );
        expect(
          {for (final e in sliceEntries(dir, 'textures')) e.rel},
          {'textures/a.png', 'textures/b.png'},
        );
        expect(
          sliceDiskPath(dir, 'textures/a.png'),
          '$game/ep101/textures/a.png',
        );
        expect(diskGameFile('$dir\\textures\\a.png')?.readAsString(), 'own a');
        expect(
          [for (final f in diskFiles('$dir\\textures')) f.baseName],
          ['a.png'],
        );
        expect(seasonOverlayOf(dir, 's1'), '$game/s1');
      });
    }

    test('the game folder in the form of backslashes lists its overlays', () {
      final listed = SliceOverlays.listed(game.replaceAll('/', r'\'));
      expect([for (final o in listed) o.name], ['ep101', 's1']);
      expect([for (final o in listed) o.mod], [false, false]);
    });

    test('a file on disk with backslashes finds its sibling', () {
      final f = GameFile.file('$game/s1/metadata.yml'.replaceAll('/', r'\'));
      expect(f.baseName, 'metadata.yml');
      final packed = sliceGameFile('$game\\ep101', 'textures/a.png')!;
      expect(packed.sibling('../manifest.json')?.packed, isTrue);
      expect(packed.diskPath, '$game/ep101/textures/a.png');
    });
  });
}
