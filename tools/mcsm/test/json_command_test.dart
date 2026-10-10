import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

Uint8List wboxFile(String name) {
  final reg = MetaTypeRegistry.s1;
  final root = MetaObject(
    'WalkBoxes',
    fields: {
      'mName': name,
      'mTris': <Object?>[],
      'mVerts': <Object?>[],
      'mNormals': <Object?>[],
      'mQuads': <Object?>[],
    },
  );
  final body = (MetaWriter(reg)..write('WalkBoxes', root)).takeBytes();
  final w = MetaWriter(reg)
    ..bytes(Uint8List.fromList('5VSM'.codeUnits))
    ..u32(body.length)
    ..u32(0)
    ..u32(0)
    ..u32(1)
    ..u64(crc64OfName('WalkBoxes'))
    ..u32(reg.versionOf('WalkBoxes')!)
    ..bytes(body);
  return w.takeBytes();
}

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('json');
    buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'a.ttarch2': {
          'good.wbox': wboxFile('good.wbox'),
          'bad.wbox': Uint8List.fromList([
            0x35,
            0x56,
            0x53,
            0x4D,
            1,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0x30,
          ]),
        },
      },
      resdescs: {
        '_resdesc_50_A.lua': resdescSource(
          name: 'A',
          priority: 0,
          mode: 'constant',
          archives: ['a.ttarch2'],
        ),
      },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'json export writes one file per winner; check records failures and continues',
    () async {
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'json',
        '${dir.path}/game',
        '--glob',
        '*.wbox',
        '--out',
        '${dir.path}/o',
        '--jobs',
        '1',
      ]);
      expect(code, 1);
      final j =
          jsonDecode(
                File(
                  '${dir.path}/o/json/wbox/good.wbox.json',
                ).readAsStringSync(),
              )
              as Map;
      expect((j['root'] as Map)[r'$type'], 'WalkBoxes');
      expect((j[r'$file'] as Map)['version'], 'MSV5');
      expect(out.toString(), contains('bad.wbox'));
      expect(out.toString(), contains('1 failed'));
    },
  );

  test('json check records failures and continues', () async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {}).run([
      'json',
      '${dir.path}/game',
      '--glob',
      '*.wbox',
      '--check',
      '--jobs',
      '2',
    ]);
    expect(code, 1);
    expect(out.toString(), contains('2 files, 1 failed'));
  });
}
