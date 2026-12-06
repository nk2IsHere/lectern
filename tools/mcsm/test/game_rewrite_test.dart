import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_rewrite.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_rewrite'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// An episode overlay with the texture `a` (PNG, description and KTX2),
  /// a description `b` without a KTX2 and its asset list.
  String overlay() {
    final dir = '${tmp.path}/ep1';
    void write(String rel, String text) => (File(
      '$dir/$rel',
    )..parent.createSync(recursive: true)).writeAsStringSync(text);
    write('metadata.yml', '# ep1.\n');
    write('manifest.json', '{}');
    write('textures/a.png', 'png');
    write('textures/a.json', '{"filter": "linear"}');
    write('textures/a.ktx2', 'ktx2');
    write('textures/b.json', '{}');
    write(
      assetsFile,
      assetsJson([
        {
          'source': 'a.d3dtx',
          'kind': 'texture',
          'outputs': ['textures/a.png', 'textures/a.json', 'textures/a.ktx2'],
          'type': 'd3dtx',
        },
        {
          'source': 'b.d3dtx',
          'kind': 'texture',
          'outputs': ['textures/b.json'],
          'type': 'd3dtx',
        },
      ]),
    );
    return dir;
  }

  /// The asset list the slicer writes for the same files without `a.json`.
  final expectedAssets = assetsJson([
    {
      'source': 'a.d3dtx',
      'kind': 'texture',
      'outputs': ['textures/a.png', 'textures/a.ktx2'],
      'type': 'd3dtx',
    },
    {
      'source': 'b.d3dtx',
      'kind': 'texture',
      'outputs': ['textures/b.json'],
      'type': 'd3dtx',
    },
  ]);

  test('drops the descriptions that a KTX2 carries, and their names', () {
    final dir = overlay();
    expect(dropTextureSidecars(dir, const []), 1);
    expect(File('$dir/textures/a.json').existsSync(), isFalse);
    expect(File('$dir/textures/a.ktx2').existsSync(), isTrue);
    expect(File('$dir/textures/b.json').existsSync(), isTrue);
    expect(File('$dir/$assetsFile').readAsStringSync(), expectedAssets);
    expect(dropTextureSidecars(dir, const []), 0);
  });

  test('a packed overlay stays packed without them', () {
    final dir = overlay();
    packOverlay(dir);
    expect(PackedLayer.packedAt(dir), isTrue);
    expect(dropTextureSidecars(dir, const []), 1);
    expect(overlayGameFile(dir, 'textures/a.json'), isNull);
    expect(overlayGameFile(dir, 'textures/b.json'), isNotNull);
    expect(
      utf8.decode(overlayGameFile(dir, assetsFile)!.bytes()),
      expectedAssets,
    );
    expect(overlayLooseFiles(dir, step: 'test'), [
      for (final f in overlayLooseFiles(dir, step: 'test'))
        if (f == 'metadata.yml' || f.endsWith('.zip')) f,
    ]);
  });
}
