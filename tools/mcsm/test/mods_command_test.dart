import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String root;
  void write(String rel, String text) => (File(
    '$root/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mods_command');
    root = slashed(tmp.path);
    write('game/s1/metadata.yml', '');
    write('game/s1/scripts/Menu.luac', '');
    write('hello/metadata.yml', 'title: Hi\napi: 1\ndependencies: s1\n');
    write('hello/scripts/Menu.lua', 'x = 1\n');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<(int?, String)> check(String source) async {
    final out = StringBuffer();
    final code = await buildRunner(
      out: out,
      writeBytes: (_) {},
    ).run(['mods', 'check', '--game=$root/game', source]);
    return (code, '$out');
  }

  test(
    'mods check passes a good mod and gives the reason for a bad one',
    () async {
      expect(await check('$root/hello/scripts/..'), (
        0,
        'hello: Hi passes every check\n',
      ));
      write('hello/scripts/Menu.lua', 'x = = 1\n');
      final (code, text) = await check('$root/hello');
      expect(code, 1);
      expect(text, startsWith('refused: The Lua file does not compile.'));
      write('hello/scripts/Menu.lua', 'x = 1\n');
      write('hello/screens/main.rfwtxt', 'widget root = ;');
      final (_, screen) = await check('$root/hello');
      expect(screen, startsWith('refused: The screen screens/main.rfwtxt'));
      expect(tmp.listSync(), hasLength(2));
    },
  );

  test('the example mod passes', () async {
    for (final s in ['s1', 's2']) {
      write('game/$s/metadata.yml', '');
      write('game/$s/scripts/Subtitle.luac', '');
    }
    expect(await check('${mcsmRepo()}/mods/examples/dialog_log'), (
      0,
      'dialog_log: Dialog Log 1.0 passes every check\n',
    ));
    expect(await check('${mcsmRepo()}/mods/examples/play_time'), (
      0,
      'play_time: Play Time 1.0 passes every check\n',
    ));
  });
}
