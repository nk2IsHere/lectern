import 'dart:io';

import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support.dart';

String? _none(Object? exe, GameProfile season) => null;

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('mcsm_setup_check'));
  tearDown(() => tmp.deleteSync(recursive: true));

  List<CheckState> states(InstallReport r) => [
    for (final c in r.checks) c.state,
  ];

  test('an install of an unknown build that passes the probes is used with '
      'the warning', () async {
    final r = await checkInstall(
      fakeInstall('${tmp.path}/s1'),
      probes: (_, _) => null,
    );
    expect(r.season?.season, 's1');
    expect(r.usable, isTrue);
    expect(r.archives, 10);
    expect(states(r), [
      CheckState.passed,
      CheckState.passed,
      CheckState.passed,
      CheckState.warning,
      CheckState.passed,
      CheckState.passed,
    ]);
    expect(
      r.message,
      'Lectern does not know this version of the game, but it found '
      'everything it needs in it.',
    );
  });

  test('a folder without a game fails the first check', () async {
    final r = await checkInstall(
      (Directory('${tmp.path}/x')..createSync()).path,
    );
    expect(r.usable, isFalse);
    expect(r.season, isNull);
    expect(states(r).skip(1), everyElement(CheckState.notRun));
    expect(
      r.message,
      'This folder does not contain Minecraft: Story Mode. Choose the folder '
      'that holds GameApp.exe (Season One) or Minecraft2.exe (Season Two).',
    );
  });

  test(
    "another game's folder with an exe of the same name holds no game",
    () async {
      final dir = Directory('${tmp.path}/other/Archives')
        ..createSync(recursive: true);
      File('${dir.path}/WDC_pc_Boot_data.ttarch2').writeAsBytesSync(const [0]);
      File('${tmp.path}/other/GameApp.exe').writeAsBytesSync(peStub);
      final r = await checkInstall('${tmp.path}/other');
      expect(r[InstallCheck.gameFolder].state, CheckState.failed);
    },
  );

  test('the Mac version is a game folder that fails the Windows build', () async {
    final r = await checkInstall(fakeMacInstall('${tmp.path}/mac'));
    expect(r.season?.season, 's2');
    expect(r[InstallCheck.gameFolder].state, CheckState.passed);
    expect(r[InstallCheck.windowsBuild].state, CheckState.failed);
    expect(r[InstallCheck.archivesComplete].state, CheckState.notRun);
    expect(
      r.message,
      'This is the Mac version of the game. Lectern needs the Windows version. '
      'Install it with the Windows download of Steam or GOG, then choose its '
      'folder.',
    );
  });

  test('an exe that is not a PE file fails the Windows build', () async {
    final dir = fakeInstall('${tmp.path}/s2', season: baseProfile('s2'));
    File('$dir/Minecraft2.exe').writeAsBytesSync(const [0xCF, 0xFA, 0xED]);
    final r = await checkInstall(dir);
    expect(r[InstallCheck.windowsBuild].state, CheckState.failed);
  });

  test('a missing archive is counted and named', () async {
    final dir = fakeInstall('${tmp.path}/s1');
    File('$dir/Archives/MCSM_pc_Menu_data.ttarch2').deleteSync();
    final r = await checkInstall(dir, probes: _none);
    expect(r[InstallCheck.archivesComplete].state, CheckState.failed);
    expect(
      r.message,
      "1 of the game's 10 files are missing, such as MCSM_pc_Menu_data.ttarch2. "
      "Use your store's option to verify or repair the game files, then search "
      'again.',
    );
  });

  test('a missing boot descriptor is counted and named', () async {
    final dir = fakeInstall('${tmp.path}/s1');
    File('$dir/Archives/_resdesc_50_UI.lua').deleteSync();
    final r = await checkInstall(dir, probes: _none);
    // The UI descriptor's archive is no longer named.
    expect(
      r.message,
      "1 of the game's 9 files are missing, such as _resdesc_50_UI.lua. Use "
      "your store's option to verify or repair the game files, then search "
      'again.',
    );
  });

  test('an exe without the slicer\'s probes is refused', () async {
    final r = await checkInstall(fakeInstall('${tmp.path}/s1'));
    expect(r.usable, isFalse);
    expect(r[InstallCheck.knownBuild].state, CheckState.warning);
    expect(r[InstallCheck.probes].state, CheckState.failed);
    expect(r[InstallCheck.archivesOpen].state, CheckState.notRun);
    expect(
      r.message,
      'Lectern cannot use this version of the game. Install the game from '
      'Steam or GOG, then search again.',
    );
    expect(
      r[InstallCheck.probes].detail,
      'the registration table was not found in the exe',
    );
  });

  test('the probes name each part they miss', () {
    expect(exeProbes(peStub, baseProfile('s2')), 'the registration table');
  });

  test('a damaged archive is named', () async {
    final dir = fakeInstall('${tmp.path}/s2', season: baseProfile('s2'));
    File(
      '$dir/Archives/MC2_pc_Project_data.ttarch2',
    ).writeAsBytesSync(List.filled(64, 7));
    final r = await checkInstall(dir, probes: _none);
    expect(r[InstallCheck.archivesOpen].state, CheckState.failed);
    expect(
      r.message,
      "The game file MC2_pc_Project_data.ttarch2 is damaged. Use your store's "
      'option to verify or repair the game files, then search again.',
    );
  });

  test('a Windows folder without its exe is recognised by its archives and '
      'says the exe is missing', () async {
    final dir = fakeInstall('${tmp.path}/s1', season: baseProfile('s1'));
    File('$dir/GameApp.exe').deleteSync();
    expect(readGameFolder(dir)?.season.season, 's1');
    expect(readGameFolder(dir)?.exe, isNull);
    final r = await checkInstall(dir, probes: _none);
    expect(r[InstallCheck.windowsBuild].state, CheckState.failed);
    expect(r.message, contains('but not GameApp.exe'));
  });

  test('a folder holds the season of its archives\' prefix', () {
    final dir = fakeInstall('${tmp.path}/s1', season: baseProfile('s1'));
    // S2's key on S1's archives: the folder is S1's alone.
    expect(
      readGameFolder(
        dir,
        seasons: [baseProfile('s2'), baseProfile('s1')],
      )?.season.season,
      's1',
    );
  });

  // The installs of the traced builds, where the computer has them.
  for (final (season, env) in [
    (baseProfile('s1'), 'MCSM_S1'),
    (baseProfile('s2'), 'MCSM_S2'),
  ]) {
    final dir = Platform.environment[env];
    test('the traced build of ${season.season} passes every check', () async {
      final r = await checkInstall(dir!);
      expect(r.season?.season, season.season);
      expect(r.build, isNotNull);
      expect(states(r), everyElement(CheckState.passed));
    }, skip: dir == null ? 'set $env to the install' : false);
  }
}
