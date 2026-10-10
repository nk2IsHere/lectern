import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';
import 'support/asset_bytes.dart';

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('convert');
    buildFakeInstall(
      '${dir.path}/game',
      archives: {
        'a.ttarch2': {
          'red.d3dtx': bc1TextureBytes('red.d3dtx'),
          'tri.d3dmesh': triangleMeshBytes('red.d3dtx'),
          'broken.d3dtx': Uint8List.fromList([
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
          'notes.txt': Uint8List.fromList('hi'.codeUnits),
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
    'convert writes PNG + sidecar, GLB referencing the texture; failures recorded; others skipped',
    () async {
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'convert',
        '${dir.path}/game',
        '--glob',
        '*',
        '--out',
        '${dir.path}/o',
        '--jobs',
        '1',
      ]);
      expect(code, 1);
      expect(out.toString(), contains('2 converted, 1 failed, 1 skipped'));
      final png = File('${dir.path}/o/textures/red.png').readAsBytesSync();
      expect(png.sublist(1, 4), 'PNG'.codeUnits);
      final side =
          jsonDecode(File('${dir.path}/o/textures/red.json').readAsStringSync())
              as Map;
      expect(side['filter'], 'nearest');
      final glb = readGlb(
        File('${dir.path}/o/meshes/tri.glb').readAsBytesSync(),
      );
      expect(validateGltf(glb.json, glb.bin), isEmpty);
      expect(
        ((glb.json['images'] as List).single as Map)['uri'],
        '../textures/red.png',
      );
      final sampler = (glb.json['samplers'] as List).single as Map;
      expect(sampler['magFilter'], 9728);
      expect(out.toString(), contains('broken.d3dtx'));
    },
  );

  Future<(int?, String)> convert(String game) async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {}).run([
      'convert',
      game,
      '--glob',
      '*',
      '--out',
      '${dir.path}/o',
      '--jobs',
      '1',
    ]);
    return (code, out.toString());
  }

  test('a file that fails to write is recorded; the run continues', () async {
    Directory('${dir.path}/o/textures/red.png').createSync(recursive: true);
    final (code, out) = await convert('${dir.path}/game');
    expect(code, 1);
    expect(out, contains('1 converted, 2 failed, 1 skipped'));
    expect(out, contains('red.d3dtx:'));
    expect(File('${dir.path}/o/meshes/tri.glb').existsSync(), isTrue);
  });

  test('output that fails glTF validation is a failure, not written', () async {
    buildFakeInstall(
      '${dir.path}/game2',
      archives: {
        'a.ttarch2': {
          'red.d3dtx': bc1TextureBytes('red.d3dtx'),
          'empty.d3dmesh': triangleMeshBytes('red.d3dtx', primitives: 0),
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
    final (code, out) = await convert('${dir.path}/game2');
    expect(code, 1);
    expect(out, contains('1 converted, 1 failed'));
    expect(out, contains('empty.d3dmesh: invalid glTF'));
    expect(File('${dir.path}/o/meshes/empty.glb').existsSync(), isFalse);
  });
}
