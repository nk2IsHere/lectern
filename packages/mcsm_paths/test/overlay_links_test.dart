import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late String tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('overlay_links').path);
  tearDown(() => Directory(tmp).deleteSync(recursive: true));

  void write(String path, String text) =>
      (File(path)..parent.createSync(recursive: true)).writeAsStringSync(text);

  test('pack refuses a copy that links to a sibling overlay and deletes '
      'nothing', () {
    write('$tmp/live/ep201/metadata.yml', 'dependencies: [s2]\n');
    write('$tmp/live/ep201/meshes/m.glb', 'live mesh');
    write('$tmp/copy/ep201/metadata.yml', 'dependencies: [s2]\n');
    write('$tmp/copy/ep201/meshes/m.glb', 'copied mesh');
    Link('$tmp/copy/ep201/ep201').createSync('$tmp/live/ep201');
    expect(
      () => packOverlay('$tmp/copy/ep201'),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('ep201 is a link to the folder'),
        ),
      ),
    );
    expect(
      File('$tmp/live/ep201/meshes/m.glb').readAsStringSync(),
      'live mesh',
    );
    expect(File('$tmp/copy/ep201/meshes/m.glb').existsSync(), isTrue);
    expect(
      File(PackedLayer.archivePath('$tmp/copy/ep201')).existsSync(),
      isFalse,
    );
  });

  test('pack takes a link to a file and leaves the file it points to', () {
    write('$tmp/live/a.json', 'shared');
    write('$tmp/ep/metadata.yml', '# an overlay\n');
    Link('$tmp/ep/a.json').createSync('$tmp/live/a.json');
    expect(packOverlay('$tmp/ep'), 1);
    expect(File('$tmp/live/a.json').readAsStringSync(), 'shared');
    expect(sliceGameFile('$tmp/ep', 'a.json')!.readAsString(), 'shared');
  });

  test('unpack refuses a link to a folder', () {
    write('$tmp/ep/metadata.yml', '# an overlay\n');
    write('$tmp/ep/a.json', 'a');
    packOverlay('$tmp/ep');
    write('$tmp/live/b.json', 'b');
    Link('$tmp/ep/live').createSync('$tmp/live');
    expect(() => unpackOverlay('$tmp/ep'), throwsA(isA<StateError>()));
  });

  test('unpack over a hard link leaves the other link\'s file as it was', () {
    write('$tmp/ep/metadata.yml', '# an overlay\n');
    write('$tmp/ep/a.json', 'packed');
    packOverlay('$tmp/ep');
    write('$tmp/live/a.json', 'live');
    final ln = Process.runSync('ln', ['$tmp/live/a.json', '$tmp/ep/a.json']);
    expect(ln.exitCode, 0, reason: '${ln.stderr}');
    expect(unpackOverlay('$tmp/ep', paths: ['a.json']), 1);
    expect(File('$tmp/ep/a.json').readAsStringSync(), 'packed');
    expect(File('$tmp/live/a.json').readAsStringSync(), 'live');
  }, skip: Platform.isWindows ? 'no ln on Windows' : false);
}
