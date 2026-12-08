import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart' show seasonOneFont;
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

  test("the look's season comes from its ui.json", () {
    expect(setupLookSeason(tmp.path), isNull);
    File(
      '${tmp.path}/ui.json',
    ).writeAsStringSync('{"season": "s2", "textures": "ktx2"}');
    expect(setupLookSeason(tmp.path), 2);
    File(
      '${tmp.path}/ui.json',
    ).writeAsStringSync('{"season": "s1", "textures": "ktx2"}');
    expect(setupLookSeason(tmp.path), 1);
    // A look of an older player holds its textures as PNGs.
    File('${tmp.path}/ui.json').writeAsStringSync('{"season": "s1"}');
    expect(setupLookSeason(tmp.path), isNull);
    File('${tmp.path}/ui.json').writeAsStringSync('{');
    expect(setupLookSeason(tmp.path), isNull);
  });

  test('the look comes from a usable S2, else a usable S1', () {
    final s1 = _report('/a', GameProfile.s1, CheckState.passed);
    final s2 = _report('/b', GameProfile.s2, CheckState.passed);
    final bad = _report('/c', GameProfile.s2, CheckState.failed);
    expect(setupLookSource([s1, s2]), s2);
    expect(setupLookSource([s1, bad]), s1);
    expect(setupLookSource([bad]), isNull);
  });

  test("S1's look draws each S2 font in Mojang Bitmap of its size", () {
    expect(seasonOneFont('GameplayBodySmall'), 'mojangBitmap_small');
    expect(seasonOneFont('MenuDisplayLarge'), 'mojangBitmap_big');
    expect(seasonOneFont('GameplayDisplayMedium'), 'mojangBitmap_medium');
    expect(seasonOneFont('default'), 'mojangBitmap_medium');
  });

  test(
    'the tool runs once per install with the textures or the fonts',
    () async {
      final log = File('${tmp.path}/args.txt');
      final tool = File('${tmp.path}/mcsm')
        ..writeAsStringSync(
          '#!/bin/sh\n'
          'echo "\$@" >> ${log.path}\n'
          'out=\$(echo "\$@" | sed -n "s/.*--out=\\([^ ]*\\).*/\\1/p")\n'
          'mkdir -p "\$out"\n'
          'printf \'{"season": "s%s", "from": "%s", "textures": "ktx2"}\' '
          '"\$(echo "\$3" | tail -c 2)" "\$3" > "\$out/ui.json"\n',
        );
      await Process.run('chmod', ['+x', tool.path]);
      final out = '${tmp.path}/ui';
      final s2 = _report('/games/s2', GameProfile.s2, CheckState.passed);
      expect(await makeSetupLook(s2, dir: out, tool: tool.path), isNull);
      expect(await makeSetupLook(s2, dir: out, tool: tool.path), isNull);
      // A look that an older player made holds PNGs and is made again.
      File(
        '$out/ui.json',
      ).writeAsStringSync('{"season": "s2", "from": "/games/s2"}');
      expect(await makeSetupLook(s2, dir: out, tool: tool.path), isNull);
      final s1 = _report('/games/s1', GameProfile.s1, CheckState.passed);
      expect(await makeSetupLook(s1, dir: out, tool: tool.path), isNull);
      final runs = log.readAsLinesSync();
      expect(runs, hasLength(3));
      expect(runs[0], startsWith('setup ui /games/s2 --out=$out --textures='));
      expect(runs[0], contains(setupBackdrop));
      expect(runs[1], runs[0]);
      expect(
        runs[2],
        'setup ui /games/s1 --out=$out --fonts=${seasonOneFonts.join(',')} '
        '--audio',
      );
      expect(runs[0], endsWith(' --audio'));
      expect(setupLookSeason(out), 1);
    },
    skip: Platform.isWindows,
  );

  test('a failed tool gives its last lines', () async {
    final tool = File('${tmp.path}/mcsm')
      ..writeAsStringSync('#!/bin/sh\necho one\necho two >&2\nexit 3\n');
    await Process.run('chmod', ['+x', tool.path]);
    final s2 = _report('/games/s2', GameProfile.s2, CheckState.passed);
    expect(
      await makeSetupLook(s2, dir: '${tmp.path}/ui', tool: tool.path),
      'one\ntwo',
    );
  }, skip: Platform.isWindows);

  test("the setup's sounds go once the game folder holds their season", () {
    final ui = Directory('${tmp.path}/ui/audio')..createSync(recursive: true);
    File(
      '${tmp.path}/ui/ui.json',
    ).writeAsStringSync('{"season": "s2", "textures": "ktx2"}');
    final game = '${tmp.path}/game';
    expect(pruneSetupSounds(dir: '${tmp.path}/ui', game: game), isFalse);
    File('$game/s1/metadata.yml').createSync(recursive: true);
    expect(pruneSetupSounds(dir: '${tmp.path}/ui', game: game), isFalse);
    File('$game/s2/metadata.yml').createSync(recursive: true);
    expect(pruneSetupSounds(dir: '${tmp.path}/ui', game: game), isTrue);
    expect(ui.existsSync(), isFalse);
    expect(setupLookSeason('${tmp.path}/ui'), 2);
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
