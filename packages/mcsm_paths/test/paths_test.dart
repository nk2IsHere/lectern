import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

void main() {
  late Directory repo;
  setUp(() {
    repo = Directory.systemTemp.createTempSync('mcsm_paths');
    File(
      '${repo.path}/pubspec.yaml',
    ).writeAsStringSync('name: mcsm_workspace\n');
    Directory('${repo.path}/packages/x/test').createSync(recursive: true);
  });
  tearDown(() => repo.deleteSync(recursive: true));

  String data({Map<String, String> env = const {}}) =>
      resolveMcsmData(from: '${repo.path}/packages/x/test', environment: env);

  test('the repo is the folder of the workspace pubspec', () {
    expect(
      mcsmRepo(from: '${repo.path}/packages/x/test'),
      slashed(repo.resolveSymbolicLinksSync()),
    );
    expect(mcsmRepo(from: Directory.systemTemp.path), isNull);
  });

  test('the repo\'s data/ when nothing is configured', () {
    expect(data(), '${repo.resolveSymbolicLinksSync()}/data');
  });

  test('.env at the repo root; a relative path is the .env\'s', () {
    final drive = Platform.isWindows
        ? 'D:/mcsm-data'
        : '/Volumes/drive/mcsm-data';
    File(
      '${repo.path}/.env',
    ).writeAsStringSync('# comment\nOTHER=1\nMCSM_DATA="$drive"\n');
    expect(data(), drive);
    File('${repo.path}/.env').writeAsStringSync('MCSM_DATA=stuff\n');
    expect(data(), '${repo.resolveSymbolicLinksSync()}/stuff');
  });

  test("a release takes the user's folder, as does a tool outside a repo", () {
    const env = {'HOME': '/home/p'};
    expect(
      resolveMcsmData(
        from: '${repo.path}/packages/x/test',
        environment: env,
        release: true,
      ),
      userDataDir(environment: env),
    );
    expect(
      resolveMcsmData(
        from: Directory.systemTemp.path,
        environment: env,
        release: false,
      ),
      userDataDir(environment: env),
    );
    expect(
      resolveMcsmData(
        from: '${repo.path}/packages/x/test',
        environment: const {'MCSM_DATA': '/d'},
        release: true,
      ),
      '/d',
    );
  });

  test("the user's folder on each system", () {
    expect(
      userDataDir(os: 'macos', environment: const {'HOME': '/Users/p'}),
      '/Users/p/Library/Application Support/Lectern',
    );
    expect(
      userDataDir(
        os: 'windows',
        environment: const {'LOCALAPPDATA': r'C:\Users\p\AppData\Local'},
      ),
      'C:/Users/p/AppData/Local/Lectern',
    );
    expect(
      userDataDir(os: 'linux', environment: const {'HOME': '/home/p'}),
      '/home/p/.local/share/lectern',
    );
    expect(
      userDataDir(
        os: 'linux',
        environment: const {'HOME': '/home/p', 'XDG_DATA_HOME': '/x'},
      ),
      '/x/lectern',
    );
  });

  test('the settings file takes changes and keeps the rest', () {
    final f = '${repo.path}/data/settings.json';
    expect(readPlayerSettings(f), isEmpty);
    writePlayerSettings(f, {
      'installs': {'s1': '/g/s1'},
      'game': '/ext/converted/game',
    });
    writePlayerSettings(f, {'game': null, 'other': 1});
    expect(readPlayerSettings(f), {
      'installs': {'s1': '/g/s1'},
      'other': 1,
    });
    File(f).writeAsStringSync('{');
    expect(readPlayerSettings(f), isEmpty);
  });

  test('the environment wins', () {
    File('${repo.path}/.env').writeAsStringSync('MCSM_DATA=/a\n');
    expect(data(env: {'MCSM_DATA': '/b'}), '/b');
  });

  test('mcsmPath joins under the data root', () {
    expect(mcsmPath('converted/s1'), '${mcsmData()}/converted/s1');
  });

  test('an episode is its game folder overlay, else a slice of the season', () {
    // An episode with a metadata.yml in the game folder is its overlay.
    if (File('${mcsmData()}/converted/game/ep101/metadata.yml').existsSync()) {
      expect(convertedSlice('ep101'), '${mcsmData()}/converted/game/ep101');
    }
    expect(convertedSlicesDir('s2'), '${mcsmData()}/converted/s2/slices');
    expect(
      convertedSlice('x', season: 's2'),
      '${mcsmData()}/converted/s2/slices/x',
    );
  });

  test("a slice's season comes from its manifest's head, and a slice "
      'without one is refused', () {
    final s = Directory('${repo.path}/slice')..createSync();
    expect(() => sliceSeasonName(s.path), throwsStateError);
    File('${s.path}/manifest.json').writeAsStringSync(
      '{\n "slice": "ep201",\n "season": "s2",\n "assets": []\n}',
    );
    expect(sliceSeasonName(s.path), 's2');
    File('${s.path}/manifest.json').writeAsStringSync('{"slice": "ep101"}');
    expect(() => sliceSeasonName(s.path), throwsStateError);
  });
}

/// [p] with forward slashes on Windows, the form of mcsm's own paths.
String slashed(String p) => Platform.isWindows ? p.replaceAll(r'\', '/') : p;
