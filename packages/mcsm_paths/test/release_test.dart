import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late String t;
  setUp(() {
    t = slashed(Directory.systemTemp.createTempSync('mcsm_release').path);
  });
  tearDown(() => Directory(t).deleteSync(recursive: true));

  void file(String rel, [String text = '']) => File('$t/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  test('the macOS app: the player and its tools find Resources', () {
    file(
      'Lectern.app/Contents/Resources/bundle.json',
      '{"version": "0.1.0", "commit": "430c7322"}',
    );
    file('Lectern.app/Contents/Helpers/bin/impellerc');
    for (final exe in [
      'Lectern.app/Contents/MacOS/Lectern',
      'Lectern.app/Contents/Helpers/bin/mcsm',
      'Lectern.app/Contents/Helpers/x86_64/bin/mcsm',
    ]) {
      final r = McsmRelease.find(executable: '$t/$exe')!;
      expect(r.resources, '$t/Lectern.app/Contents/Resources');
      expect(r.tools, '$t/Lectern.app/Contents/Helpers');
      expect(r.version, '0.1.0');
      expect(r.commit, '430c7322');
      expect(
        r.tool('impellerc', windows: false),
        '$t/Lectern.app/Contents/Helpers/bin/impellerc',
      );
      expect(r.tool('mcsm', windows: false), isNull);
    }
  });

  test('the folder of Windows and Linux: data/ and tools/', () {
    file('Lectern/data/bundle.json', '{"version": "0.1.0"}');
    file('Lectern/tools/bin/mcsm.exe');
    for (final exe in ['Lectern/Lectern.exe', 'Lectern/tools/bin/mcsm.exe']) {
      final r = McsmRelease.find(executable: '$t/$exe')!;
      expect(r.resources, '$t/Lectern/data');
      expect(r.tools, '$t/Lectern/tools');
      expect(r.tool('mcsm', windows: true), '$t/Lectern/tools/bin/mcsm.exe');
    }
    // A path with backslashes, as Windows gives the executable's.
    final back = '$t/Lectern/tools/bin/mcsm.exe'.replaceAll('/', r'\');
    expect(McsmRelease.find(executable: back)!.resources, '$t/Lectern/data');
  });

  test('a build without bundle.json is not a release', () {
    file('mcsm_player.app/Contents/MacOS/mcsm_player');
    expect(
      McsmRelease.find(
        executable: '$t/mcsm_player.app/Contents/MacOS/mcsm_player',
      ),
      isNull,
    );
    file('bundle/bin/mcsm');
    expect(McsmRelease.find(executable: '$t/bundle/bin/mcsm'), isNull);
  });

  test('a bundle.json that does not parse still marks the release', () {
    file('app/data/bundle.json', '{');
    final r = McsmRelease.find(executable: '$t/app/app')!;
    expect(r.version, '');
  });
}
