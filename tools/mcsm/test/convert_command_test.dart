import 'dart:io';
import 'dart:typed_data';
import 'package:args/command_runner.dart';
import 'package:mcsm_look/mcsm_look.dart' show sliceTextureInfo;
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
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
    'convert writes KTX2, GLB referencing the texture; failures recorded; others skipped',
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
      expect(File('${dir.path}/o/textures/red.png').existsSync(), isFalse);
      final ktx2 = File('${dir.path}/o/textures/red.ktx2').readAsBytesSync();
      expect(ktx2.sublist(1, 4), 'KTX'.codeUnits);
      expect(File('${dir.path}/o/textures/red.json').existsSync(), isFalse);
      expect(sliceTextureInfo('${dir.path}/o', 'red')!['filter'], 'nearest');
      final glb = readGlb(
        File('${dir.path}/o/meshes/tri.glb').readAsBytesSync(),
      );
      expect(validateGltf(glb.json, glb.bin), isEmpty);
      expect((glb.json['images'] as List).single, {
        'uri': '../textures/red.ktx2',
        'mimeType': 'image/ktx2',
      });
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
    Directory('${dir.path}/o/textures/red.ktx2').createSync(recursive: true);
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

  group('animations', () {
    late String game;
    setUp(() {
      game = '${dir.path}/anim';
      buildFakeInstall(
        game,
        archives: {
          'a.ttarch2': {
            'rig.skl': skeletonBytes([('root', -1)]),
            'wave.anm': animationBytes(),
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

    Future<(int?, String)> run(List<String> extra) async {
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'convert',
        game,
        '--glob',
        '*.anm',
        '--out',
        '${dir.path}/o',
        '--jobs',
        '1',
        ...extra,
      ]);
      return (code, out.toString());
    }

    test('without --skeleton, .anm files are skipped', () async {
      final (code, out) = await run([]);
      expect(code, 0);
      expect(out, contains('0 converted, 0 failed, 1 skipped'));
    });

    test('--skeleton converts .anm to a validated clip + sidecar', () async {
      final (code, out) = await run(['--skeleton', 'rig.skl']);
      expect(code, 0, reason: out);
      expect(out, contains('1 converted, 0 failed'));
      final p = readGlb(
        File('${dir.path}/o/animations/wave.glb').readAsBytesSync(),
      );
      expect(validateGltf(p.json, p.bin), isEmpty);
      expect(((p.json['animations'] as List).single as Map)['name'], 'wave');
      expect(File('${dir.path}/o/animations/wave.json').existsSync(), isTrue);
    });

    test('an unknown --skeleton is a usage error naming it', () async {
      expect(
        () => run(['--skeleton', 'missing.skl']),
        throwsA(
          isA<UsageException>().having(
            (e) => e.message,
            'message',
            contains('missing.skl'),
          ),
        ),
      );
    });
  });
}
