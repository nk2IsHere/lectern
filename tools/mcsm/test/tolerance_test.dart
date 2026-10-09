import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:mcsm_tool/src/catalog.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

/// Archive-level and I/O failures must be recorded, never abort a run.
void main() {
  late Directory dir;
  late String game;
  late StringBuffer out;
  Future<int?> run(List<String> args) =>
      buildRunner(out: out, writeBytes: (_) {}).run(args);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('tol');
    game = '${dir.path}/game';
    out = StringBuffer();
    buildFakeInstall(
      game,
      archives: {
        'good.ttarch2': {'a.prop': b('fine')},
        'bad.ttarch2': {'c.prop': b('lost')},
        'scripts.ttarch2': {
          'ok.lua': b('print("hi")'),
          // LEo magic followed by NULs: decrypts to non-text.
          'garbage.lua': Uint8List.fromList([
            0x1B,
            0x4C,
            0x45,
            0x6F,
            ...List.filled(16, 0),
          ]),
        },
      },
      resdescs: {
        '_resdesc_50_All.lua': resdescSource(
          name: 'All',
          priority: 0,
          mode: 'constant',
          archives: ['good.ttarch2', 'bad.ttarch2', 'scripts.ttarch2'],
        ),
      },
    );
    final bad = File('$game/Archives/bad.ttarch2');
    final bytes = bad.readAsBytesSync();
    bad.writeAsBytesSync(bytes.sublist(0, bytes.length - 3)); // truncated
  });
  tearDown(() {
    Process.runSync('chmod', ['-R', 'u+rw', dir.path]);
    dir.deleteSync(recursive: true);
  });

  test('catalog completes past a truncated archive and reports it', () async {
    final r = await buildCatalog(game, jobs: 2);
    expect(r.records.map((x) => x['name']), containsAll(['a.prop', 'ok.lua']));
    expect((r.summary['failedArchives'] as Map).keys, ['bad.ttarch2']);
    expect(r.summary['errors'], contains(startsWith('bad.ttarch2')));
  });

  test('info and ls run past a truncated archive', () async {
    expect(await run(['info', game]), 0);
    expect(out.toString(), contains('failed archives: [bad.ttarch2]'));
    expect(await run(['ls', game]), 0);
    expect(out.toString(), contains('a.prop'));
  });

  test(
    'verify reports an unreadable archive and an unreadable loose lua',
    () async {
      Process.runSync('chmod', ['000', '$game/Archives/good.ttarch2']);
      Process.runSync('chmod', ['000', '$game/Archives/_resdesc_50_All.lua']);
      final code = await run(['verify', game, '--jobs', '2']);
      expect(code, 1);
      expect(out.toString(), contains('FAIL  good.ttarch2'));
      expect(out.toString(), contains('FAIL  loose lua'));
    },
  );

  test(
    'extract continues past a file that fails to decode and exits 1',
    () async {
      final code = await run([
        'extract',
        game,
        '--out',
        '${dir.path}/x',
        '--decrypt-lua',
      ]);
      expect(code, 1);
      expect(File('${dir.path}/x/ok.lua').readAsStringSync(), 'print("hi")');
      expect(File('${dir.path}/x/a.prop').existsSync(), isTrue);
      expect(out.toString(), contains('garbage.lua'));
      expect(out.toString(), contains('1 failed'));
    },
  );
}
