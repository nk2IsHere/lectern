import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:mcsm_tool/src/catalog.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List b(String s) => Uint8List.fromList(s.codeUnits);
Uint8List meta(int typeCrc) {
  final d = ByteData(32);
  'MSV5'
      .split('')
      .reversed
      .toList()
      .asMap()
      .forEach((i, c) => d.setUint8(i, c.codeUnitAt(0)));
  d.setUint32(16, 1, Endian.little);
  d.setUint64(20, typeCrc, Endian.little);
  d.setUint32(28, 0xABCD, Endian.little);
  return d.buffer.asUint8List();
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('cat');
    final inst = buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'base.ttarch2': {
          'a.prop': b('base-a'),
          'm.anm': meta(crc64OfName('Animation')),
          'bad.anm': b('5VSM'),
        },
        'patch.ttarch2': {'a.prop': b('patch-aa')},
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
    // The exe is the symbol source: give it the type name.
    File(
      '${inst.dir}/GameApp.exe',
    ).writeAsBytesSync([0, ...'Animation'.codeUnits, 0]);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('records: winners, shadowing, classes resolved from the exe', () async {
    final r = await buildCatalog('${dir.path}/game', jobs: 2);
    final a = r.records.where((x) => x['name'] == 'a.prop').toList();
    expect(a.map((x) => (x['archive'], x['winner'])), [
      ('patch.ttarch2', true),
      ('base.ttarch2', false),
    ]);
    final m = r.records.singleWhere((x) => x['name'] == 'm.anm');
    expect(m['kind'], 'meta:MSV5');
    expect((m['classes'] as List).single, {
      'type': 'Animation',
      'typeCrc': hex64(crc64OfName('Animation')),
      'versionCrc': '0000abcd',
    });
    expect((r.summary['shadowing'] as Map)['namesWhereSizesDiffer'], 1);
  });

  test('bad file recorded, run continues', () async {
    final r = await buildCatalog('${dir.path}/game', jobs: 1);
    final bad = r.records.singleWhere((x) => x['name'] == 'bad.anm');
    expect(bad['error'], isNotNull);
    expect(r.records.length, 4);
    expect(r.summary['errors'], hasLength(1));
  });

  test('catalog command writes deterministic files', () async {
    Future<String> runOnce(String outDir) async {
      await buildRunner(
        out: StringBuffer(),
        writeBytes: (_) {},
      ).run(['catalog', '${dir.path}/game', '--out', outDir, '--jobs', '2']);
      return File('$outDir/catalog/s1/files.jsonl').readAsStringSync() +
          File('$outDir/catalog/s1/summary.json').readAsStringSync();
    }

    final first = await runOnce('${dir.path}/o1');
    expect(await runOnce('${dir.path}/o2'), first);
    expect(
      File('${dir.path}/o1/catalog/s1/summary.md').readAsStringSync(),
      contains('# Catalog: s1'),
    );
    expect(
      LineSplitter.split(
        File('${dir.path}/o1/catalog/s1/files.jsonl').readAsStringSync(),
      ),
      hasLength(4),
    );
  });
}
