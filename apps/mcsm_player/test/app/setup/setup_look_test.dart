import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameProfile;
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_player/src/app/setup/setup_look.dart';
import 'package:mcsm_player/src/app/setup/tool_path.dart';
import 'package:mcsm_setup/mcsm_setup.dart';

/// An install report of [season] with every check in [state].
InstallReport _report(String dir, GameProfile season, CheckState state) =>
    InstallReport(
      dir: dir,
      folder: GameFolder(dir: dir, season: season),
      checks: [for (final c in InstallCheck.values) CheckResult(c, state)],
    );

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_setup_look'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test("the menu's files' season comes from their ui.json", () {
    expect(setupLookSeason(tmp.path), isNull);
    File('${tmp.path}/ui.json').writeAsStringSync(
      '{"season": "s2", "textures": "ktx2", "menu": $menuFilesVersion}',
    );
    expect(setupLookSeason(tmp.path), 2);
    File('${tmp.path}/ui.json').writeAsStringSync(
      '{"season": "s1", "textures": "ktx2", "menu": $menuFilesVersion}',
    );
    expect(setupLookSeason(tmp.path), 1);
    // A look of an older player holds no menu's records, or its textures
    // as PNGs.
    File(
      '${tmp.path}/ui.json',
    ).writeAsStringSync('{"season": "s1", "textures": "ktx2"}');
    expect(setupLookSeason(tmp.path), isNull);
    File('${tmp.path}/ui.json').writeAsStringSync('{"season": "s1"}');
    expect(setupLookSeason(tmp.path), isNull);
    File('${tmp.path}/ui.json').writeAsStringSync('{');
    expect(setupLookSeason(tmp.path), isNull);
  });

  test("the setup's look is S2's menu's files when made, else S1's", () {
    void made(int season) => File('${setupMenuDir(season, tmp.path)}/ui.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"season": "s$season", "textures": "ktx2", "menu": $menuFilesVersion}',
      );
    expect(setupLookDir(tmp.path), isNull);
    made(1);
    expect(madeMenuSeasons(tmp.path), {1});
    expect(setupLookDir(tmp.path), setupMenuDir(1, tmp.path));
    made(2);
    expect(madeMenuSeasons(tmp.path), {1, 2});
    expect(setupLookDir(tmp.path), setupMenuDir(2, tmp.path));
  });

  test('the look comes from a usable S2, else a usable S1', () {
    final s1 = _report('/a', gameProfile('s1'), CheckState.passed);
    final s2 = _report('/b', gameProfile('s2'), CheckState.passed);
    final bad = _report('/c', gameProfile('s2'), CheckState.failed);
    expect(setupLookSource([s1, s2]), s2);
    expect(setupLookSource([s1, bad]), s1);
    expect(setupLookSource([bad]), isNull);
  });

  test("S1's look draws each S2 font in Mojang Bitmap of its size", () {
    expect(
      MenuLook.fromId('s1').ui.fontFor('GameplayBodySmall'),
      'mojangBitmap_small',
    );
    expect(
      MenuLook.fromId('s1').ui.fontFor('MenuDisplayLarge'),
      'mojangBitmap_big',
    );
    expect(
      MenuLook.fromId('s1').ui.fontFor('GameplayDisplayMedium'),
      'mojangBitmap_medium',
    );
    expect(MenuLook.fromId('s1').ui.fontFor('default'), 'mojangBitmap_medium');
  });

  test("the tool runs once per install into its season's folder, with the "
      "menu's textures, its sounds and its records", () async {
    final log = File('${tmp.path}/args.txt');
    final tool = File('${tmp.path}/mcsm')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        'echo "\$@" >> ${log.path}\n'
        'out=\$(echo "\$@" | sed -n "s/.*--out=\\([^ ]*\\).*/\\1/p")\n'
        'mkdir -p "\$out"\n'
        'printf \'{"season": "s%s", "from": "%s", "textures": "ktx2", '
        '"menu": $menuFilesVersion}\' '
        '"\$(echo "\$3" | tail -c 2)" "\$3" > "\$out/ui.json"\n',
      );
    await Process.run('chmod', ['+x', tool.path]);
    final root = '${tmp.path}/ui';
    // The look of an older player, one season's files in the folder.
    File('$root/audio/events.json').createSync(recursive: true);
    File('$root/ui.json').writeAsStringSync('{"season": "s2"}');
    final s2 = _report('/games/s2', gameProfile('s2'), CheckState.passed);
    expect(await makeMenuFiles(s2, root: root, tool: tool.path), isNull);
    expect(File('$root/ui.json').existsSync(), isFalse);
    expect(Directory('$root/audio').existsSync(), isFalse);
    expect(await makeMenuFiles(s2, root: root, tool: tool.path), isNull);
    // Menu's files without the records of this player are made again.
    File('$root/s2/ui.json').writeAsStringSync(
      '{"season": "s2", "from": "/games/s2", '
      '"textures": "ktx2"}',
    );
    expect(await makeMenuFiles(s2, root: root, tool: tool.path), isNull);
    final s1 = _report('/games/s1', gameProfile('s1'), CheckState.passed);
    expect(await makeMenuFiles(s1, root: root, tool: tool.path), isNull);
    final runs = log.readAsLinesSync();
    expect(runs, hasLength(3));
    expect(
      runs[0],
      startsWith('setup ui /games/s2 --out=$root/s2 --textures='),
    );
    expect(runs[0], contains(MenuLook.kit.ui.still));
    expect(runs[0], contains('ui_menu_title'));
    expect(runs[0], endsWith(' --audio --menu'));
    expect(runs[1], runs[0]);
    expect(runs[2], startsWith('setup ui /games/s1 --out=$root/s1 '));
    expect(
      runs[2],
      endsWith(
        ' --fonts=${MenuLook.fromId('s1').ui.fonts.join(',')} --audio --menu',
      ),
    );
    expect(madeMenuSeasons(root), {1, 2});
  }, skip: Platform.isWindows);

  test('a failed tool gives its last lines', () async {
    final tool = File('${tmp.path}/mcsm')
      ..writeAsStringSync('#!/bin/sh\necho one\necho two >&2\nexit 3\n');
    await Process.run('chmod', ['+x', tool.path]);
    final s2 = _report('/games/s2', gameProfile('s2'), CheckState.passed);
    expect(
      await makeMenuFiles(s2, root: '${tmp.path}/ui', tool: tool.path),
      'one\ntwo',
    );
  }, skip: Platform.isWindows);

  test("a season's menu's files go once the game folder holds its first "
      'episode', () {
    final root = '${tmp.path}/ui';
    for (final s in const [1, 2]) {
      File(
        '${setupMenuDir(s, root)}/audio/events.json',
      ).createSync(recursive: true);
    }
    final game = '${tmp.path}/game';
    expect(pruneMenuFiles(root: root, game: game), isEmpty);
    File('$game/s2/metadata.yml').createSync(recursive: true);
    File('$game/ep201_male/metadata.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync('dependencies: [s2]\n');
    File('$game/ep201_male/manifest.json').writeAsStringSync(
      '{"season": "s2", "profile": {"episodeSet": "Minecraft201"}}',
    );
    expect(pruneMenuFiles(root: root, game: game), [2]);
    expect(Directory(setupMenuDir(2, root)).existsSync(), isFalse);
    expect(Directory(setupMenuDir(1, root)).existsSync(), isTrue);
  });

  test("the tool is the release's, then the checkout's", () {
    final t = tmp.resolveSymbolicLinksSync();
    final name = Platform.isWindows ? 'mcsm.exe' : 'mcsm';
    File('$t/Lectern.app/Contents/Resources/bundle.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"version": "0.1.0"}');
    File(
      '$t/Lectern.app/Contents/Helpers/bin/$name',
    ).createSync(recursive: true);
    File('$t/bundle/data/bundle.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
    File('$t/bundle/tools/bin/$name').createSync(recursive: true);
    File(
      '$t/repo/apps/mcsm_player/build/mcsm-tool/bundle/bin/$name',
    ).createSync(recursive: true);
    String? find(String exe) =>
        mcsmToolPath(environment: const {}, executable: exe, repo: '$t/repo');
    expect(
      find('$t/Lectern.app/Contents/MacOS/Lectern'),
      '$t/Lectern.app/Contents/Helpers/bin/$name',
    );
    expect(find('$t/bundle/Lectern.exe'), '$t/bundle/tools/bin/$name');
    expect(
      find('$t/elsewhere/lectern'),
      '$t/repo/apps/mcsm_player/build/mcsm-tool/bundle/bin/$name',
    );
    expect(
      mcsmToolPath(environment: const {'MCSM_TOOL': '/x/mcsm'}),
      '/x/mcsm',
    );
  });
}
