import 'dart:io';

import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late Directory tmp;
  late String t;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mcsm_setup_find');
    t = tmp.resolveSymbolicLinksSync().replaceAll(r'\', '/');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<(String, Store, String)> found(SetupHost host) => [
    for (final c in findInstalls(host))
      (c.dir.substring(t.length), c.store, c.folder.season.season),
  ];

  void s1(String dir) => fakeInstall('$t$dir');
  void s2(String dir) => fakeInstall('$t$dir', season: baseProfile('s2'));

  test('Linux: Steam libraries, Heroic, Wine, CrossOver and Lutris', () {
    // Steam's own library and a second one that its list holds.
    s1('/home/.local/share/Steam/steamapps/common/Minecraft Story Mode');
    File(
      '$t/home/.local/share/Steam/steamapps/libraryfolders.vdf',
    ).writeAsStringSync(
      '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"$t/home/.local/'
      'share/Steam"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"$t/disk2/Steam"\n'
      '\t}\n}\n',
    );
    s2('/disk2/Steam/steamapps/common/Minecraft Story Mode - Season Two');
    // Heroic's default folder and an install its list holds elsewhere.
    s1('/home/Games/Heroic/Minecraft Story Mode');
    s2('/elsewhere/MCSM2');
    Directory('$t/home/.config/heroic/gog_store').createSync(recursive: true);
    File('$t/home/.config/heroic/gog_store/installed.json').writeAsStringSync(
      '{"installed": [{"platform": "windows", "install_path": '
      '"$t/elsewhere/MCSM2"}]}',
    );
    s2('/home/.wine/drive_c/GOG Games/Minecraft Story Mode - Season Two');
    s1(
      '/home/.cxoffice/games/drive_c/Program Files (x86)/Steam/steamapps/'
      'common/Minecraft Story Mode',
    );
    s2('/home/Games/minecraft-story-mode/drive_c/GOG Games/MCSM2');
    // Another Telltale game, which the search leaves out.
    final other = Directory('$t/home/Games/Heroic/Other/Archives')
      ..createSync(recursive: true);
    File('${other.path}/WDC_pc_Boot_data.ttarch2').writeAsBytesSync([0]);
    File('$t/home/Games/Heroic/Other/GameApp.exe').writeAsBytesSync(peStub);
    expect(found(SetupHost(os: SetupOs.linux, home: '$t/home')), [
      (
        '/home/.local/share/Steam/steamapps/common/Minecraft Story Mode',
        Store.steam,
        's1',
      ),
      (
        '/disk2/Steam/steamapps/common/Minecraft Story Mode - Season Two',
        Store.steam,
        's2',
      ),
      ('/home/Games/Heroic/Minecraft Story Mode', Store.gog, 's1'),
      ('/elsewhere/MCSM2', Store.gog, 's2'),
      (
        '/home/.wine/drive_c/GOG Games/Minecraft Story Mode - Season Two',
        Store.gog,
        's2',
      ),
      (
        '/home/.cxoffice/games/drive_c/Program Files (x86)/Steam/steamapps/'
            'common/Minecraft Story Mode',
        Store.steam,
        's1',
      ),
      (
        '/home/Games/minecraft-story-mode/drive_c/GOG Games/MCSM2',
        Store.gog,
        's2',
      ),
    ]);
  });

  test("Windows: the registry's Steam and GOG, the default folders", () {
    s1('/Steam/steamapps/common/Minecraft Story Mode');
    s2('/D/Games/MCSM2');
    s1('/C/GOG Games/Minecraft Story Mode');
    s2('/PF86/GOG Galaxy/Games/Minecraft Story Mode - Season Two');
    s1('/PF86/Telltale Games/Minecraft Story Mode');
    const gog = r'HKLM\SOFTWARE\WOW6432Node\GOG.com\Games';
    final host = SetupHost(
      os: SetupOs.windows,
      home: '$t/home',
      registry: FakeRegistry(
        {
          r'HKCU\Software\Valve\Steam|SteamPath': '$t/Steam'.replaceAll(
            '/',
            r'\',
          ),
          '$gog\\1207659061|path': '$t/D/Games/MCSM2',
        },
        {
          gog: ['1207659061'],
        },
      ),
      systemDrive: '$t/C',
      programFiles: '$t/PF',
      programFilesX86: '$t/PF86',
    );
    expect(found(host), [
      ('/Steam/steamapps/common/Minecraft Story Mode', Store.steam, 's1'),
      ('/D/Games/MCSM2', Store.gog, 's2'),
      ('/C/GOG Games/Minecraft Story Mode', Store.gog, 's1'),
      (
        '/PF86/GOG Galaxy/Games/Minecraft Story Mode - Season Two',
        Store.gog,
        's2',
      ),
      ('/PF86/Telltale Games/Minecraft Story Mode', Store.telltale, 's1'),
    ]);
  });

  test('macOS: Steam, CrossOver bottles, the Mac version among the apps', () {
    fakeMacInstall(
      '$t/home/Library/Application Support/Steam/steamapps/common/'
      'Minecraft Story Mode - Season Two',
    );
    s1(
      '/home/Library/Application Support/CrossOver/Bottles/Steam/drive_c/'
      'GOG Games/Minecraft Story Mode',
    );
    fakeMacInstall('$t/Applications/Minecraft Story Mode.app/..');
    final host = SetupHost(
      os: SetupOs.macos,
      home: '$t/home',
      applications: '$t/Applications',
    );
    expect(found(host), [
      (
        '/home/Library/Application Support/Steam/steamapps/common/'
            'Minecraft Story Mode - Season Two',
        Store.steam,
        's2',
      ),
      (
        '/home/Library/Application Support/CrossOver/Bottles/Steam/drive_c/'
            'GOG Games/Minecraft Story Mode',
        Store.gog,
        's1',
      ),
      ('/Applications/Minecraft Story Mode.app', Store.folder, 's2'),
    ]);
  });

  test(r'$MCSM_INSTALLS and the checkout, each folder once', () {
    s1('/installs/s1');
    s2('/installs/s2');
    Link('$t/repo').createSync('$t/installs');
    final host = SetupHost(
      os: SetupOs.linux,
      home: '$t/home',
      env: {'MCSM_INSTALLS': '$t/installs'},
      checkout: '$t/repo',
    );
    expect(found(host), [
      ('/installs/s1', Store.folder, 's1'),
      ('/installs/s2', Store.folder, 's2'),
    ]);
  });

  test("Steam's library list on Windows undoes its escapes", () {
    expect(
      steamLibraryPaths(
        '"libraryfolders"\n{\n"0"\n{\n"path"\t\t"C:\\\\Program Files '
        '(x86)\\\\Steam"\n"label"\t\t""\n}\n"1"\n{\n"path"\t\t"D:\\\\'
        'SteamLibrary"\n}\n}',
      ),
      ['C:/Program Files (x86)/Steam', 'D:/SteamLibrary'],
    );
  });
}
