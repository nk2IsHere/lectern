import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  String wrong(String text) {
    try {
      readModBorrows(text);
    } on ModBorrowsError catch (e) {
      return e.message;
    }
    return 'no mistake';
  }

  test('files and sounds of another episode', () {
    final [files, sounds] = readModBorrows(
      '- {from: EP105, files: [json/landb/Env_A.json], reason: Why.}\n'
      '- {from: ep104, bank: 104 Music, events: ["event:/Music/a"]}\n',
    );
    final [texts] = readModBorrows(
      '- {from: ep105_female, files: [a.json], lines: [7, 8]}',
    );
    expect((texts.from, texts.lines.length), ('ep105_female', 2));
    expect((files.from, files.bank), ('ep105', null));
    expect(files.files, {'json/landb/env_a.json'});
    expect((sounds.from, sounds.bank), ('ep104', '104 Music'));
    expect(sounds.events, {'event:/Music/a'});
    final [pictures] = readModBorrows(
      '- {from: ep104, textures: [Tile_a, obj_b]}',
    );
    expect(pictures.textures, {'tile_a', 'obj_b'});
    expect(readModBorrows(''), isEmpty);
  });

  test('each mistake gives its reason', () {
    expect(wrong('a: 1'), contains('is not a list'));
    expect(wrong('- a: ['), contains('in line'));
    expect(wrong('- {from: ep105, file: [a]}'), contains('unknown "file"'));
    expect(wrong('- {files: [a]}'), contains('"from" is not the name'));
    expect(wrong('- {from: ep105}'), contains('"files", the "bank" or'));
    expect(
      wrong('- {from: ep105, files: [a], textures: [b]}'),
      contains('"files", the "bank" or'),
    );
    expect(
      wrong('- {from: ep105, textures: [b.ktx2]}'),
      contains('without its extension'),
    );
    expect(wrong('- {from: ep105, bank: b}'), contains('goes with the'));
    expect(wrong('- {from: ep105, files: a}'), contains('not a list'));
    expect(
      wrong('- {from: ep105, files: [a], lines: [b]}'),
      contains('"lines" is not a list of numbers'),
    );
    expect(
      wrong('- {from: ep105, files: [../a]}'),
      contains('no path in the game folder'),
    );
    expect(
      wrong('- {from: ep105, bank: ../b, events: [e]}'),
      contains('not the name of a bank'),
    );
  });

  group('an episode of the game folder', () {
    late Directory tmp;
    late String root;
    void write(String rel, String text) => (File(
      '$root/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    setUp(() {
      PlayerMods.shipped = false;
      tmp = Directory.systemTemp.createTempSync('mod_borrows');
      root = slashed(tmp.path);
      write('game/s1/metadata.yml', '');
      write('game/s1/json/landb/x.json', 'the season');
      write('game/s1/json/landb/y.json', 'the season');
      for (final ep in ['ep105', 'ep106']) {
        write(
          'game/$ep/metadata.yml',
          'dependencies: [s1]\noptions: [a, b]\nformat: 1\n',
        );
        for (final half in ['male', 'female']) {
          write('game/${ep}_$half/metadata.yml', 'dependencies: [$ep]\n');
          write('game/${ep}_$half/manifest.json', '{\n "assets": []\n}');
        }
      }
      write('game/ep105_female/json/landb/x.json', 'the female Jesse');
      write('mods/m/metadata.yml', 'title: M\napi: 1\ndependencies: [s1]\n');
      write(
        'mods/m/ep106/borrow.yml',
        '- {from: ep105, files: [json/landb/X.json]}\n',
      );
      write('mods/mods.json', '{"mods": [{"id": "m", "on": true}]}');
    });
    tearDown(() {
      PlayerMods.root = null;
      PlayerMods.shipped = true;
      SliceOverlays.forgetAll();
      tmp.deleteSync(recursive: true);
    });
    List<String> lines(String ep) => [
      for (final f in sliceFiles('$root/game/$ep', 'json/landb'))
        '${f.baseName}: ${f.readAsString()}',
    ];

    test('reads the borrowed files alone, those of its own Jesse first', () {
      expect(lines('ep106_male'), isEmpty);
      PlayerMods.root = '$root/mods';
      expect(lines('ep106_male'), ['x.json: the season']);
      expect(lines('ep106_female'), ['x.json: the female Jesse']);
      expect(lines('ep105_female'), ['x.json: the female Jesse']);
      final ep = '$root/game/ep106_male';
      expect(sliceGameFile(ep, 'json/landb/y.json'), isNull);
      expect(sliceFiles(ep, 'json/landb', mods: false), isEmpty);
    });

    test('knows a borrowed file while the other episode is there', () {
      final ep = '$root/game/ep106_male';
      expect(sliceBorrows(ep, 'json/landb/x.json'), isFalse);
      PlayerMods.root = '$root/mods';
      expect(sliceBorrows(ep, 'json/landb/X.json'), isTrue);
      expect(sliceBorrows(ep, 'json/landb/y.json'), isFalse);
      SliceOverlays.forgetAll();
      for (final name in ['ep105', 'ep105_male']) {
        Directory('$root/game/$name').deleteSync(recursive: true);
      }
      expect(sliceBorrows(ep, 'json/landb/x.json'), isFalse);
    });

    test('takes the files of a record with lines for their text alone', () {
      write(
        'mods/m/ep106_male/borrow.yml',
        '- {from: ep105, files: [json/landb/y.json], lines: [7]}\n',
      );
      PlayerMods.root = '$root/mods';
      expect(lines('ep106_male'), ['x.json: the season']);
      final o = SliceOverlays.of('$root/game/ep106_male');
      expect([for (final (b, _) in o.borrows) b.lines.length], [1, 0]);
    });

    test('takes the textures of another episode over its own', () {
      Uint8List texture(int format, int size) =>
          (ByteData(80)
                ..setUint32(12, format, Endian.little)
                ..setUint32(20, size, Endian.little)
                ..setUint32(24, size, Endian.little)
                ..setUint32(40, 3, Endian.little))
              .buffer
              .asUint8List();
      void put(String rel, Uint8List b) => (File(
        '$root/$rel',
      )..parent.createSync(recursive: true)).writeAsBytesSync(b);
      put('game/ep105/textures/Tile_A.ktx2', texture(50, 16));
      put('game/ep105/textures/tile_c.ktx2', texture(50, 16));
      put('game/ep106/textures/tile_a.ktx2', texture(134, 16));
      put('game/ep106/textures/tile_b.ktx2', texture(134, 16));
      write(
        'mods/m/s1/borrow.yml',
        '- {from: ep105, textures: [Tile_a, tile_b, tile_c]}\n',
      );
      final ep = '$root/game/ep106_male';
      int format(String name) => ByteData.sublistView(
        sliceGameFile(ep, 'textures/$name.ktx2')!.bytes(),
      ).getUint32(12, Endian.little);
      expect(format('tile_a'), 134);
      expect(replacedTextures(ep), isEmpty);
      PlayerMods.root = '$root/mods';
      expect((format('tile_a'), format('tile_b')), (50, 134));
      // A texture that the episode does not have is no replacement.
      expect(replacedTextures(ep), {
        'tile_a': (width: 16, height: 16, vkFormat: 50, levels: 3),
      });
      // The other episode keeps its own, and no layer counts as a pack.
      expect(SliceOverlays.of('$root/game/ep105_male').packs, isEmpty);
      expect(SliceOverlays.of(ep).packs, isEmpty);
      expect(SliceOverlays.of(ep).stackNames, {'ep106_male', 'ep106', 's1'});
      // A pack of the player's comes first.
      write('mods/pack/metadata.yml', 'title: P\napi: 1\ndependencies: [s1]\n');
      put('mods/.prepared/pack/textures/tile_a.ktx2', texture(146, 32));
      write(
        'mods/.prepared/pack/${ModTextures.forms}',
        '{"tile_a": [32, 32, 146, 3]}',
      );
      PlayerMods.forget();
      PlayerMods.setOn('pack', true);
      expect(format('tile_a'), 146);
      expect(replacedTextures(ep)['tile_a']!.vkFormat, 146);
    });

    test('keeps its own name and its own mods', () {
      PlayerMods.root = '$root/mods';
      final o = SliceOverlays.of('$root/game/ep106_female');
      expect(o.stackNames, {'ep106_female', 'ep106', 's1'});
      expect(o.borrows.single.$2, [
        '$root/game/ep105_female',
        '$root/game/ep105',
        '$root/game/s1',
      ]);
    });
  });
}
