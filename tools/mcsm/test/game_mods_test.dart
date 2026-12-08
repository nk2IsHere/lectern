import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show packOverlay;
import 'package:mcsm_tool/src/game/game_mods.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_mods'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => (File(
    '${tmp.path}/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync(text);

  test('a mod gets its pointer and is checked against the folder', () async {
    final repo = '${tmp.path}/repo', game = '${tmp.path}/game';
    write(
      'repo/mods/ui/metadata.yml',
      'dependencies: [s1, s2]\nmade: {s1/art: tool/art.py}\n',
    );
    // Our own art in a folder the metadata names as made by a tool.
    write('repo/mods/ui/s1/art/ep101.png', 'ours');
    write('repo/mods/ui/s2/scripts/Notification.lua', 'local PrismUI = ...\n');
    write('repo/mods/ui/s2/scripts/Nothing.lua', 'local PrismUI = ...\n');
    write('repo/mods/ui/textures/a.png', 'converted');
    write('game/s1/metadata.yml', '# s1\n');
    write('game/s2/metadata.yml', '# s2\n');
    write('game/s2/scripts/Notification.luac', 'bytecode');
    write('repo/mods/base/metadata.yml', 'dependencies: []\n');
    expect(repoMods(repo), ['ui']);

    final (checked, none) = await checkMod(repo, game, 'ui', check: true);
    expect(none, isEmpty);
    expect(checked, contains('no pointer ui.yml in the game folder'));
    expect(File('$game/ui.yml').existsSync(), isFalse);

    final (problems, done) = await checkMod(repo, game, 'ui', check: false);
    expect(done, ['wrote $game/ui.yml']);
    expect(File('$game/ui.yml').readAsStringSync(), contains('path: mods/ui'));
    expect(problems, [
      startsWith('textures/a.png is not a file a mod holds'),
      's2/scripts/Nothing.lua: no shipped Nothing in s2',
    ]);
  });

  test('a packed season and a packed mod are checked by their paths', () async {
    final repo = '${tmp.path}/repo', game = '${tmp.path}/game';
    write('repo/mods/ui/metadata.yml', 'dependencies: [s2]\n');
    write('repo/mods/ui/s2/scripts/Notification.lua', 'local PrismUI = ...\n');
    write('repo/mods/ui/s2/scripts/Nothing.lua', 'local PrismUI = ...\n');
    write('repo/mods/ui/textures/a.png', 'converted');
    write('game/s2/metadata.yml', '# s2\n');
    write('game/s2/scripts/Notification.luac', 'bytecode');
    write('game/ui.yml', 'path: mods/ui\n');
    packOverlay('$game/s2');
    packOverlay('$repo/mods/ui');
    final (problems, _) = await checkMod(repo, game, 'ui', check: true);
    expect(problems, [
      startsWith('textures/a.png is not a file a mod holds'),
      's2/scripts/Nothing.lua: no shipped Nothing in s2',
    ]);
  });

  test('a mod names the packages of its code', () async {
    final repo = '${tmp.path}/repo', game = '${tmp.path}/game';
    write(
      'repo/mods/ui/metadata.yml',
      'dependencies: [s1]\npackages: [ui_mod, game, gone]\n',
    );
    write('repo/mods/ui/packages/ui_mod/pubspec.yaml', 'name: ui_mod\n');
    write('repo/mods/ui/packages/ui_mod/lib/ui_mod.dart', '// code\n');
    write('repo/mods/ui/packages/ui_mod/.dart_tool/x.json', '{}');
    write('repo/mods/ui/packages/ui_mod/pubspec.lock', 'lock');
    write('repo/packages/game/pubspec.yaml', 'name: game\n');
    write('game/s1/metadata.yml', '# s1\n');
    write('game/ui.yml', 'path: mods/ui\n');
    expect(repoPackages(repo), {
      'game': 'packages/game',
      'ui_mod': 'mods/ui/packages/ui_mod',
    });
    final (problems, _) = await checkMod(repo, game, 'ui', check: true);
    expect(problems, ['names the package gone, which the repository lacks']);
  });
}
