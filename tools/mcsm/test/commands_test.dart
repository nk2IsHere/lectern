import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  late Directory dir;
  late StringBuffer out;
  late BytesBuilder bytes;
  Future<int?> run(List<String> args) =>
      buildRunner(out: out, writeBytes: bytes.add).run(args);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cli');
    out = StringBuffer();
    bytes = BytesBuilder();
    buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'base.ttarch2': {'a.prop': b('base-a'), 'x.d3dtx': b('tex')},
        'patch.ttarch2': {'a.prop': b('patch-a')},
      },
      resdescs: {
        '_resdesc_50_Base.lua': resdescSource(
          name: 'Base',
          priority: 0,
          mode: 'constant',
          archives: ['base.ttarch2'],
        ),
        '_resdesc_50_Patch.lua': resdescSource(
          name: 'Patch',
          priority: 5,
          mode: 'constant',
          archives: ['patch.ttarch2'],
        ),
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('info summarises the install', () async {
    expect(await run(['info', '${dir.path}/game']), 0);
    expect(out.toString(), contains('season: s1'));
    expect(out.toString(), contains('archives: 2'));
    expect(out.toString(), contains('sets: 2'));
  });

  test('ls lists winners, filtered by glob, with --long details', () async {
    await run(['ls', '${dir.path}/game', '--glob', '*.prop', '--long']);
    expect(out.toString().trim().split('\n'), [contains('a.prop')]);
    expect(out.toString(), contains('patch.ttarch2'));
  });

  test('cat writes the winning bytes', () async {
    expect(await run(['cat', '${dir.path}/game', 'A.PROP']), 0);
    expect(String.fromCharCodes(bytes.toBytes()), 'patch-a');
  });

  test('cat of a missing file exits 1', () async {
    expect(await run(['cat', '${dir.path}/game', 'nope.prop']), 1);
  });

  test('extract writes winners (or all copies) under --out', () async {
    await run(['extract', '${dir.path}/game', '--out', '${dir.path}/out']);
    expect(File('${dir.path}/out/a.prop').readAsStringSync(), 'patch-a');
    expect(File('${dir.path}/out/x.d3dtx').readAsStringSync(), 'tex');
    await run([
      'extract',
      '${dir.path}/game',
      '--out',
      '${dir.path}/all',
      '--all-copies',
    ]);
    expect(
      File('${dir.path}/all/base.ttarch2/a.prop').readAsStringSync(),
      'base-a',
    );
    expect(
      File('${dir.path}/all/patch.ttarch2/a.prop').readAsStringSync(),
      'patch-a',
    );
  });
}
