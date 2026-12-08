import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_tool/src/game/install_lookup.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late String t;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mcsm_install_lookup');
    t = tmp.path;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// A folder that holds [season] by its exe and an archive of its name.
  String install(String dir, String season) {
    final exe = season == 's1' ? 'GameApp.exe' : 'Minecraft2.exe';
    final prefix = season == 's1' ? 'MCSM_' : 'MC2_';
    Directory('$dir/Archives').createSync(recursive: true);
    File('$dir/$exe').writeAsBytesSync(const [0x4D, 0x5A]);
    // An archive that opens: the setup recognises a season by its archives.
    File(
      '$dir/Archives/${prefix}pc_Boot_data.ttarch2',
    ).writeAsBytesSync(wrapNctt(buildTta4({'a.txt': Uint8List(1)})));
    return dir;
  }

  Future<Map<String, String>> found({
    Map<String, String?> flags = const {},
    Map<String, String> env = const {},
    String? settings,
    List<FoundInstall> stores = const [],
  }) async => {
    for (final MapEntry(:key, :value) in (await findSeasonInstalls(
      const ['s1', 's2'],
      flags: flags,
      env: env,
      settings: settings,
      repo: '$t/repo',
      search: (season) async => [
        for (final s in stores)
          if (s.dir.contains(season)) s,
      ],
    )).entries)
      key: '${value.by} ${value.dir.substring(t.length)}',
  };

  test('each place in its order, the install folder as it is named', () async {
    install('$t/repo/s1', 's1');
    install('$t/repo/s2', 's2');
    expect(await found(), {
      's1': 'the checkout /repo/s1',
      's2': 'the checkout /repo/s2',
    });
    final steam = install('$t/Steam/Minecraft Story Mode s1', 's1');
    expect(
      (await found(stores: [(dir: steam, by: 'Steam')]))['s1'],
      'Steam /Steam/Minecraft Story Mode s1',
    );
    install('$t/installs/s1', 's1');
    expect(
      (await found(
        env: {'MCSM_INSTALLS': '$t/installs'},
        stores: [(dir: steam, by: 'Steam')],
      ))['s1'],
      'MCSM_INSTALLS /installs/s1',
    );
    final saved = install('$t/GOG Games/Story Mode', 's1');
    File(
      '$t/settings.json',
    ).writeAsStringSync('{"installs": {"s1": "$saved"}}');
    expect(
      (await found(
        env: {'MCSM_INSTALLS': '$t/installs'},
        settings: '$t/settings.json',
      ))['s1'],
      'settings.json /GOG Games/Story Mode',
    );
    final fromEnv = install('$t/env one', 's1');
    expect(
      (await found(
        env: {'MCSM_S1': fromEnv},
        settings: '$t/settings.json',
      ))['s1'],
      'MCSM_S1 /env one',
    );
    final fromFlag = install('$t/flag one', 's1');
    final both = await found(
      flags: {'s1': fromFlag},
      env: {'MCSM_S1': fromEnv},
    );
    expect(both['s1'], '--s1 /flag one');
    expect(both['s2'], 'the checkout /repo/s2');
  });

  test('a season no place holds is left out', () async {
    install('$t/repo/s2', 's2');
    expect((await found()).keys, ['s2']);
  });

  test('a folder given for a season that it does not hold stops', () async {
    install('$t/s2 here', 's2');
    expect(
      () => found(env: {'MCSM_S1': '$t/s2 here'}),
      throwsA(
        isA<InstallError>().having(
          (e) => e.message,
          'message',
          'MCSM_S1 gives $t/s2 here, which holds no s1 install.',
        ),
      ),
    );
  });

  test('the shorthand s1 of a command takes the same places', () {
    install('$t/repo/s1', 's1');
    final saved = install('$t/saved', 's1');
    File(
      '$t/settings.json',
    ).writeAsStringSync('{"installs": {"s1": "$saved"}}');
    expect(installOf('s1', env: const {}, repo: '$t/repo'), '$t/repo/s1');
    expect(installOf('s1', env: const {}, settings: '$t/settings.json'), saved);
    expect(installOf('/some/dir', env: const {}), '/some/dir');
  });
}
