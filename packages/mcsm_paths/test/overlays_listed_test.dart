import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  test('the About page lists the overlays with their provenance', () {
    final game = Directory.systemTemp.createTempSync('listed');
    addTearDown(() => game.deleteSync(recursive: true));
    void write(String rel, String text) => (File(
      '${game.path}/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    write('s2/metadata.yml', "# s2: the season's files, each once.\n");
    write(
      'ep201/metadata.yml',
      '# ep201: an episode of s2.\n'
          'dependencies: [s2]\n'
          'provenance:\n'
          '  - at: "1c8d0003"\n'
          '  - at: "3c70fd71"\n',
    );
    final listed = SliceOverlays.listed(game.path);
    expect([for (final o in listed) o.name], ['ep201', 's2']);
    expect(listed.first.at, '3c70fd71');
    expect(listed.first.note, 'an episode of s2.');
    expect(listed.last.at, isNull);
    expect(listed.last.mod, isFalse);
    expect(listed.first.loose, isNull);
    write('s2/textures/a.png', 'a');
    write('s2/textures/b.png', 'b');
    packOverlay('${game.path}/s2');
    write('s2/textures/b.png', 'edited b');
    expect(SliceOverlays.listed(game.path).last.loose, 1);
  });
}
