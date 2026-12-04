import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_read_check.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_read_check'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('every file is read and a damaged entry is named', () {
    final game = '${tmp.path}/game';
    void write(String rel, String text) => (File(
      '$game/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    write('s1/metadata.yml', '# the season\nformat: 1\n');
    write('s1/json/a.json', 'season ' * 4000);
    write('ep101/metadata.yml', '# an episode\ndependencies: [s1]\n');
    write('ep101/json/b.json', 'episode ' * 4000);
    write('loose/x.txt', 'not an overlay');
    packOverlay('$game/ep101', order: const []);
    final out = StringBuffer();
    expect(readEveryFile(game, out), isEmpty);
    expect(out.toString(), contains('progress: 2/2 s1 checking'));
    expect(out.toString(), contains('none damaged'));
    // A byte of the episode's archive in the middle of its data.
    final zip = Directory(
      '$game/ep101',
    ).listSync().whereType<File>().firstWhere((f) => f.path.endsWith('.zip'));
    final bytes = zip.readAsBytesSync();
    bytes[bytes.length ~/ 3] ^= 0xff;
    zip.writeAsBytesSync(bytes);
    SliceOverlays.forget('$game/ep101');
    final again = StringBuffer();
    final bad = readEveryFile(game, again);
    expect(bad, hasLength(1));
    expect(bad.single, startsWith('ep101/json/b.json: '));
    expect(again.toString(), contains('1 damaged'));
    final few = StringBuffer();
    expect(readEveryFile(game, few, keep: 0), isEmpty);
    expect(few.toString(), contains('1 damaged, the first 0 listed'));
  });
}
