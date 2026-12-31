import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_archive/prismarine_archive.dart';
import 'package:test/test.dart';

/// A season, an episode that holds part of it and a mod on top, written into
/// [game].
void _stack(String game) {
  void write(String rel, String text) => (File(
    '$game/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  write('s1/metadata.yml', '# the season\n');
  write('s1/textures/a.png', 'season a');
  write('s1/textures/b.png', 'season b');
  write('s1/textures/c.png', 'ep102 only');
  write('s1/scripts/Menu.luac', 'menu');
  write('s1/json/chore/x.chore.json', 'ep102 chore');
  write('ep101/metadata.yml', 'dependencies: [s1]\n');
  write('ep101/textures/a.png', 'own a');
  write('ep101/meshes/m.glb', 'mesh ' * 1000);
  write(
    'ep101/manifest.json',
    '{\n "slice": "ep101",\n "assets": [{"source": "a.d3dtx", "outputs": '
        '["textures/a.png"]}, {"source": "b.d3dtx", "outputs": '
        '["textures/B.png"]}, {"source": "scripts", "outputs": '
        '["scripts/Menu.luac"]}]\n}\n',
  );
  write('mod/metadata.yml', 'dependencies: [ep101]\n');
  write('mod/scripts/Menu.luac', 'mod menu');
}

void main() {
  late String folder, packed;
  setUpAll(() {
    final tmp = slashed(Directory.systemTemp.createTempSync('packed').path);
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    folder = '$tmp/folder';
    packed = '$tmp/packed';
    _stack(folder);
    _stack(packed);
    packOverlay('$packed/s1');
    packOverlay('$packed/ep101');
  });

  const paths = [
    'textures/a.png',
    'textures/b.png',
    'textures/c.png',
    'TEXTURES/B.PNG',
    'scripts/Menu.luac',
    'json/chore/x.chore.json',
    'meshes/m.glb',
    'manifest.json',
  ];

  test('a pack of a folder that is not there names it', () {
    expect(
      () => packOverlay('$folder/ep9'),
      throwsA(
        isA<ArgumentError>().having((e) => '$e', 'text', contains('ep9')),
      ),
    );
    expect(Directory('$folder/ep9').existsSync(), isFalse);
  });

  test('every file reads the same bytes in both forms', () {
    for (final rel in paths) {
      final f = sliceGameFile('$folder/ep101', rel);
      final p = sliceGameFile('$packed/ep101', rel);
      expect(p?.bytes(), f?.bytes(), reason: rel);
    }
    final p = sliceGameFile('$packed/ep101', 'textures/a.png')!;
    expect(p.packed, isTrue);
    expect(utf8.decode(p.range(4, 1)), 'a');
    expect(p.length, 5);
    expect(
      utf8.decode(sliceGameFile('$packed/ep101', 'scripts/Menu.luac')!.bytes()),
      'mod menu',
    );
  });

  test('listings and paths hold the same entries in both forms', () {
    Set<String> names(String slice, String rel, {bool recursive = false}) => {
      for (final e in sliceEntries(slice, rel, recursive: recursive))
        '${e.rel}${e.file == null ? '/' : ''}',
    };
    for (final rel in ['textures', 'scripts', 'json', 'meshes', '']) {
      expect(
        names('$packed/ep101', rel),
        names('$folder/ep101', rel),
        reason: rel,
      );
      expect(
        names('$packed/ep101', rel, recursive: true),
        names('$folder/ep101', rel, recursive: true),
        reason: rel,
      );
    }
    expect(slicePaths('$packed/ep101'), slicePaths('$folder/ep101'));
  });

  test('a loose file is read over the archive', () {
    final dir = Directory.systemTemp.createTempSync('loose').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    _stack(dir);
    packOverlay('$dir/ep101');
    File('$dir/ep101/textures/a.png')
      ..createSync(recursive: true)
      ..writeAsStringSync('loose a');
    final f = sliceGameFile('$dir/ep101', 'textures/a.png')!;
    expect((f.packed, f.readAsString()), (false, 'loose a'));
    expect(sliceDiskPath('$dir/ep101', 'textures/a.png'), f.path);
  });

  test("a path that no overlay holds is the slice's own path", () {
    expect(
      sliceDiskPath('$packed/ep101', 'textures/none.png'),
      '$packed/ep101/textures/none.png',
    );
  });

  test('a path in either form leads to the same file', () {
    for (final rel in ['meshes/m.glb', 'textures/b.png', 'textures']) {
      final p = sliceDiskPath('$packed/ep101', rel);
      expect(
        p.substring(packed.length),
        sliceDiskPath('$folder/ep101', rel).substring(folder.length),
        reason: rel,
      );
      if (rel == 'textures') continue;
      expect(
        diskGameFile(p)!.bytes(),
        File(sliceDiskPath('$folder/ep101', rel)).readAsBytesSync(),
      );
    }
    expect(diskGameFile('$packed/ep101/meshes/none.glb'), isNull);
    expect(diskGameFile('$folder/ep101/meshes/none.glb'), isNull);
  });

  test("a folder's path lists the same files in either form", () {
    Map<String, String> files(String path) => {
      for (final f in diskFiles(path, recursive: true))
        f.baseName: utf8.decode(f.bytes()),
    };
    for (final rel in ['meshes', 'textures', 'scripts']) {
      final p = files(sliceDiskPath('$packed/ep101', rel));
      expect(p, files(sliceDiskPath('$folder/ep101', rel)), reason: rel);
      expect(p, isNotEmpty, reason: rel);
    }
    expect(files('$packed/ep101/textures').keys, ['a.png']);
    expect(diskFiles('$packed/ep101/none'), isEmpty);
    expect(diskFiles('$folder/ep101/none'), isEmpty);
  });

  test('the cooked folder packs into cooked.zip, which a recook rewrites '
      'alone', () {
    final dir = Directory.systemTemp.createTempSync('cooked').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    _stack(dir);
    File('$dir/ep101/cooked/scene/cooked.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"v": 1}');
    File('$dir/ep101/cooked/agents.json').writeAsStringSync('{}');
    packOverlay('$dir/ep101', check: true);
    final main = File(PackedLayer.archivePath('$dir/ep101'));
    final layer = PackedLayer.at('$dir/ep101')!;
    expect(layer.cooked!.names(), [
      'cooked/agents.json',
      'cooked/scene/cooked.json',
    ]);
    expect(layer.archive!.names(), isNot(contains('cooked/agents.json')));
    final f = sliceGameFile('$dir/ep101', 'cooked/scene/cooked.json')!;
    expect(
      (f.path, f.readAsString()),
      (PackedLayer.cookedPath('$dir/ep101'), '{"v": 1}'),
    );
    expect(f.sibling('../agents.json')!.readAsString(), '{}');
    expect(f.entryAt('manifest.json'), isNotNull);
    final before = main.readAsBytesSync();
    final time = main.lastModifiedSync();
    File('$dir/ep101/cooked/scene/cooked.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"v": 2}');
    packOverlay('$dir/ep101', check: true);
    expect(main.lastModifiedSync(), time);
    expect(main.readAsBytesSync(), before);
    expect(
      sliceGameFile('$dir/ep101', 'cooked/scene/cooked.json')!.readAsString(),
      '{"v": 2}',
    );
    expect(unpackOverlay('$dir/ep101'), 5);
    expect(File(PackedLayer.cookedPath('$dir/ep101')).existsSync(), isFalse);
    expect(
      File('$dir/ep101/cooked/scene/cooked.json').readAsStringSync(),
      '{"v": 2}',
    );
  });

  test('a packed episode is playable', () {
    expect(SliceOverlays.playable('$packed/ep101'), isTrue);
    expect(SliceOverlays.playable('$packed/s1'), isFalse);
  });

  test('pack folds loose files, leaves removed paths out and keeps order', () {
    final dir = Directory.systemTemp.createTempSync('fold').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    _stack(dir);
    packOverlay('$dir/ep101', order: ['meshes/m.glb', 'manifest.json']);
    File('$dir/ep101/textures/a.png')
      ..createSync(recursive: true)
      ..writeAsStringSync('edited a');
    File('$dir/ep101/textures/new.png').writeAsStringSync('new');
    final n = packOverlay(
      '$dir/ep101',
      order: ['manifest.json'],
      remove: {'MESHES/M.GLB'},
      check: true,
    );
    expect(n, 3);
    expect(Directory('$dir/ep101/textures').existsSync(), isFalse);
    // The checked archive was written beside and moved in place.
    expect(
      File('${PackedLayer.archivePath('$dir/ep101')}.pack').existsSync(),
      isFalse,
    );
    final a = Archive.open(PackedLayer.archivePath('$dir/ep101'));
    addTearDown(a.close);
    expect(a.names(), ['manifest.json', 'textures/a.png', 'textures/new.png']);
    expect(a.entry(0).stored, isTrue);
    expect(
      sliceGameFile('$dir/ep101', 'textures/a.png')!.readAsString(),
      'edited a',
    );
  });

  test('unpack writes entries as loose files and a whole unpack a folder', () {
    final dir = Directory.systemTemp.createTempSync('unpack').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    _stack(dir);
    packOverlay('$dir/ep101');
    expect(unpackOverlay('$dir/ep101', paths: ['MESHES/m.glb']), 1);
    final f = sliceGameFile('$dir/ep101', 'meshes/m.glb')!;
    expect((f.packed, f.readAsString()), (false, 'mesh ' * 1000));
    File(f.path).deleteSync();
    expect(unpackOverlay('$dir/ep101'), 3);
    expect(File(PackedLayer.archivePath('$dir/ep101')).existsSync(), isFalse);
    expect(
      sliceGameFile('$dir/ep101', 'textures/a.png')!.readAsString(),
      'own a',
    );
  });

  test('a name of another case finds the file\'s spelling in both forms', () {
    String? name(String? p) => p?.substring(p.lastIndexOf('/') + 1);
    for (final (rel, want) in [
      ('TEXTURES/A.PNG', 'a.png'),
      ('textures/B.PNG', 'b.png'),
      ('textures/C.png', null),
      ('meshes/M.GLB', 'm.glb'),
      ('textures/none.png', null),
    ]) {
      expect(name(sliceSpelling('$folder/ep101', rel)), want, reason: rel);
      expect(name(sliceSpelling('$packed/ep101', rel)), want, reason: rel);
    }
  });

  test('a file finds its sibling in its own overlay', () {
    final f = sliceGameFile('$packed/ep101', 'textures/a.png')!;
    expect(f.sibling('B.png'), isNull);
    expect(f.sibling('../meshes/m.glb')!.readAsString(), 'mesh ' * 1000);
    expect(f.sibling('../../x'), isNull);
    final m = sliceGameFile('$packed/ep101', 'manifest.json')!;
    expect(m.sibling('textures/a.png')!.readAsString(), 'own a');
    expect(m.baseName, 'manifest.json');
    final s = sliceGameFile('$folder/ep101', 'textures/a.png')!;
    expect(s.sibling('a.png')!.readAsString(), 'own a');
    expect(s.baseName, 'a.png');
  });

  test('readMany reads files of both forms in their order', () async {
    final files = [
      for (final rel in paths) ?sliceGameFile('$packed/ep101', rel),
      sliceGameFile('$folder/ep101', 'meshes/m.glb')!,
    ];
    final got = GameFile.readMany(files);
    for (var i = 0; i < files.length; i++) {
      expect(got[i], files[i].bytes(), reason: '${files[i]}');
      expect(await files[i].bytesAsync(), files[i].bytes());
    }
  });

  test('an overlay is written from raw copies, files and bytes', () {
    final dir = Directory.systemTemp.createTempSync('write').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    _stack(dir);
    packOverlay('$dir/ep101');
    final mesh = sliceGameFile('$dir/ep101', 'meshes/m.glb')!;
    Directory('$dir/next').createSync();
    writeOverlayArchives('$dir/next', [
      ('manifest.json', const EntryBytes([123, 125], 1700000000)),
      ('cooked/agents.json', EntryFile('$dir/s1/textures/a.png')),
      ('meshes/m.glb', EntrySource.of(mesh)),
    ], check: true);
    final a = Archive.open(PackedLayer.archivePath('$dir/next'));
    addTearDown(a.close);
    expect(a.names(), ['manifest.json', 'meshes/m.glb']);
    expect(a.entry(0).time, 1700000000);
    final from = Archive.ofHandle(mesh.path, mesh.handle).entry(mesh.entry);
    expect((a.entry(1).packed, a.entry(1).crc), (from.packed, from.crc));
    expect(
      [
        for (final rel in [
          'manifest.json',
          'meshes/m.glb',
          'cooked/agents.json',
        ])
          overlayGameFile('$dir/next', rel)!.readAsString(),
      ],
      ['{}', 'mesh ' * 1000, 'season a'],
    );
    expect(inNeedOrder(['b', 'A', 'c', 'a'], ['C', 'x', 'a']), ['c', 'A', 'b']);
  });

  test('pack without reorder leaves an archive of the same entries', () {
    final dir = Directory.systemTemp.createTempSync('reorder').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    _stack(dir);
    packOverlay('$dir/ep101');
    final zip = File(PackedLayer.archivePath('$dir/ep101'));
    final before = zip.readAsBytesSync();
    packOverlay('$dir/ep101', order: ['meshes/m.glb'], reorder: false);
    expect(zip.readAsBytesSync(), before);
    packOverlay('$dir/ep101', order: ['meshes/m.glb']);
    final a = Archive.open(zip.path);
    addTearDown(a.close);
    expect(a.names().first, 'meshes/m.glb');
  });

  test('a writer appends entries, stages some and folds writes again', () {
    final dir = Directory.systemTemp.createTempSync('writer').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    final w = OverlayWriter(
      '$dir/ep',
      staged: (rel) => rel.startsWith('meshes/') || !rel.contains('/'),
    );
    w.write('textures/a.png', utf8.encode('a'));
    w.write('meshes/m.glb', utf8.encode('m1'));
    w.write('manifest.json', utf8.encode('{}'));
    w.write('audio/v.ogg', utf8.encode('ogg'));
    expect(File('$dir/ep/meshes/m.glb').readAsStringSync(), 'm1');
    w.write('meshes/m.glb', utf8.encode('m2'));
    w.write('Textures/A.png', utf8.encode('a2'));
    w.write('cooked/x.json', utf8.encode('x'));
    expect(w.exists('TEXTURES/a.png'), isTrue);
    expect(w.exists('meshes/m.glb'), isTrue);
    expect(w.exists('flows/f.json'), isFalse);
    w.finish();
    expect(
      [for (final e in Directory('$dir/ep').listSync()) e.uri.pathSegments.last]
        ..sort(),
      ['cooked.zip', 'ep.zip'],
    );
    final a = Archive.open(PackedLayer.archivePath('$dir/ep'));
    addTearDown(a.close);
    expect(a.names(), [
      'textures/a.png',
      'audio/v.ogg',
      'meshes/m.glb',
      'manifest.json',
    ]);
    expect(a.entry(1).stored, isTrue);
    expect(
      [
        for (final rel in ['textures/a.png', 'meshes/m.glb', 'cooked/x.json'])
          overlayGameFile('$dir/ep', rel)!.readAsString(),
      ],
      ['a2', 'm2', 'x'],
    );
    expect(() => OverlayWriter('$dir/ep'), throwsStateError);
  });

  test('a writer copies an entry of another overlay raw', () {
    final dir = Directory.systemTemp.createTempSync('writer').path;
    addTearDown(() => Directory(dir).deleteSync(recursive: true));
    final from = OverlayWriter('$dir/a')
      ..write('textures/t.png', utf8.encode('texels' * 100))
      ..write('textures/u.png', utf8.encode('u'));
    from.finish();
    final w = OverlayWriter('$dir/b');
    w.copy('textures/t.png', overlayGameFile('$dir/a', 'textures/t.png')!);
    w.copy('textures/U.png', overlayGameFile('$dir/a', 'textures/u.png')!);
    expect(w.exists('textures/t.png'), isTrue);
    w.finish();
    final a = Archive.open(PackedLayer.archivePath('$dir/a'));
    final b = Archive.open(PackedLayer.archivePath('$dir/b'));
    addTearDown(a.close);
    addTearDown(b.close);
    expect(b.names(), ['textures/t.png', 'textures/U.png']);
    expect(b.entry(0).packed, a.entry(0).packed);
    expect(
      overlayGameFile('$dir/b', 'textures/t.png')!.readAsString(),
      'texels' * 100,
    );
    expect(overlayGameFile('$dir/b', 'textures/U.png')!.readAsString(), 'u');
  });

  test('a forgotten overlay closes an archive that was written again and '
      'keeps one that stays', () {
    final tmp = slashed(Directory.systemTemp.createTempSync('closed').path);
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    for (final o in ['changed', 'kept']) {
      File('$tmp/$o/textures/a.png')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('$o a');
      packOverlay('$tmp/$o');
    }
    final changed = overlayGameFile('$tmp/changed', 'textures/a.png')!;
    final kept = overlayGameFile('$tmp/kept', 'textures/a.png')!;
    File('$tmp/changed/textures/b.png')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('changed b');
    // The pack replaces the archive and forgets the overlay.
    packOverlay('$tmp/changed');
    PackedLayer.forget('$tmp/kept');
    expect(
      () => Archive.ofHandle(changed.path, changed.handle).count,
      throwsA(isA<ArchiveException>()),
    );
    expect(kept.readAsString(), 'kept a');
    expect(
      overlayGameFile('$tmp/changed', 'textures/a.png')!.readAsString(),
      'changed a',
    );
    if (Platform.isLinux) {
      final open = [
        for (final l in Directory('/proc/self/fd').listSync(followLinks: false))
          if (l is Link) _target(l),
      ];
      expect(open, isNot(contains(endsWith('changed.zip (deleted)'))));
    }
    // Forgetting every folder closes the archive that stays too.
    final now = overlayGameFile('$tmp/kept', 'textures/a.png')!;
    SliceOverlays.forgetAll();
    expect(
      () => Archive.ofHandle(now.path, now.handle).count,
      throwsA(isA<ArchiveException>()),
    );
    expect(
      overlayGameFile('$tmp/kept', 'textures/a.png')!.readAsString(),
      'kept a',
    );
  });
}

String _target(Link l) {
  try {
    return l.targetSync();
  } on FileSystemException {
    return '';
  }
}
