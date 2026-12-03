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
}

/// [p] with forward slashes on Windows, the form of mcsm's own paths.
String slashed(String p) => Platform.isWindows ? p.replaceAll(r'\', '/') : p;
