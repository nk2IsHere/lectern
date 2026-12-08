import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:mcsm_convert/mcsm_convert.dart' show addTextureImage;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_rewrite_ktx2.dart';
import 'package:prismarine_assets/prismarine_assets.dart';
import 'package:test/test.dart';

/// A GLB with one texture of [image] and a material whose
/// `extras.textures` gives its lightmap at [lightmap], as the slicer writes
/// it with [image] made by [add].
Uint8List _glb(
  String image,
  String lightmap,
  int Function(GltfBuilder b, String uri) add,
) {
  final b = GltfBuilder(generator: 'mcsm_convert');
  final t = b.addTexture(
    add(b, image),
    b.addSampler(nearest: true, wrapS: 'repeat', wrapT: 'clamp'),
  );
  b.json['materials'] = [
    {
      'name': 'm.d3dmesh#0',
      'pbrMetallicRoughness': {
        'baseColorTexture': {'index': t},
      },
      'extras': {
        'telltale': {'mName': 'icon.png'},
        'textures': {'lightmap': lightmap},
      },
    },
  ];
  return b.toGlb();
}

Uint8List _oldGlb() => _glb(
  '../textures/a.png',
  '../textures/lm.png',
  (b, uri) => b.addImage(uri),
);

Uint8List _newGlb() =>
    _glb('../textures/a.ktx2', '../textures/lm.ktx2', addTextureImage);

String _sha(List<int> b) => sha1.convert(b).toString();

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('game_rewrite_ktx2'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// An episode overlay of the slicer of format 3: the texture `a` as its
  /// PNGs and KTX2 file, a PNG `orphan` without one, a font whose page is a
  /// PNG and a texture, a mesh and a material file that name PNGs, the asset
  /// list and two cooked scenes, one current and one stale.
  String overlay() {
    final dir = '${tmp.path}/ep1';
    void write(String rel, List<int> bytes) => (File(
      '$dir/$rel',
    )..parent.createSync(recursive: true)).writeAsBytesSync(bytes);
    void text(String rel, String s) => write(rel, utf8.encode(s));
    text('metadata.yml', '# ep1.\n');
    text('manifest.json', '{}');
    for (final p in [
      'textures/a.png',
      'textures/a.mip1.png',
      'textures/a.layer1.png',
      'textures/a.layer1.mip1.png',
      'textures/orphan.png',
      'fonts/F/0.png',
    ]) {
      text(p, 'png');
    }
    text('textures/a.ktx2', 'ktx2');
    text('textures/F_page0.ktx2', 'page');
    text('fonts/F.json', '{"pages": 1}');
    write('meshes/m.glb', _oldGlb());
    text(
      'materials/x.prop.gltf',
      const JsonEncoder.withIndent(' ').convert({
        'asset': {'version': '2.0'},
        'images': [
          {'uri': '../textures/a.png'},
        ],
      }),
    );
    text(
      assetsFile,
      assetsJson([
        {
          'source': 'a.d3dtx',
          'kind': 'texture',
          'outputs': [
            'textures/a.png',
            'textures/a.mip1.png',
            'textures/a.ktx2',
          ],
        },
        {
          'source': 'F.font',
          'kind': 'font',
          'outputs': ['fonts/F.json', 'fonts/F/0.png', 'textures/F_page0.ktx2'],
        },
      ]),
    );
    text(
      'cooked/s/cooked.json',
      jsonEncode({
        'version': 5,
        'inputs': {'meshes/m.glb': _sha(_oldGlb()), 'textures/a.ktx2': 'k'},
      }),
    );
    text(
      'cooked/t/cooked.json',
      jsonEncode({
        'version': 5,
        'inputs': {'meshes/m.glb': 'stale'},
      }),
    );
    return dir;
  }

  void check(String dir) {
    String read(String rel) => overlayGameFile(dir, rel)!.readAsString();
    for (final p in [
      'textures/a.png',
      'textures/a.mip1.png',
      'textures/a.layer1.png',
      'textures/a.layer1.mip1.png',
      'fonts/F/0.png',
    ]) {
      expect(overlayGameFile(dir, p), isNull, reason: p);
    }
    expect(overlayGameFile(dir, 'textures/orphan.png'), isNotNull);
    expect(overlayGameFile(dir, 'meshes/m.glb')!.bytes(), _newGlb());
    expect(
      read('materials/x.prop.gltf'),
      const JsonEncoder.withIndent(' ').convert({
        'asset': {'version': '2.0'},
        'images': [
          {'uri': '../textures/a.ktx2', 'mimeType': 'image/ktx2'},
        ],
      }),
    );
    expect(
      read(assetsFile),
      assetsJson([
        {
          'source': 'a.d3dtx',
          'kind': 'texture',
          'outputs': ['textures/a.ktx2'],
        },
        {
          'source': 'F.font',
          'kind': 'font',
          'outputs': ['fonts/F.json', 'textures/F_page0.ktx2'],
        },
      ]),
    );
    expect(jsonDecode(read('cooked/s/cooked.json')), {
      'version': 5,
      'inputs': {'meshes/m.glb': _sha(_newGlb()), 'textures/a.ktx2': 'k'},
    });
    expect(jsonDecode(read('cooked/t/cooked.json')), {
      'version': 5,
      'inputs': {'meshes/m.glb': 'stale'},
    });
  }

  test('an overlay loses its texture PNGs and its glTF files name the KTX2 '
      'files as the slicer does', () {
    final dir = overlay();
    expect(ktx2Images(dir, const []), 5 + 4);
    check(dir);
    expect(ktx2Images(dir, const []), 0);
    check(dir);
  });

  test('a packed overlay stays packed, and a rerun after a stop finds it '
      'right', () {
    final dir = overlay();
    final made = DateTime.utc(2020, 1, 2, 3, 4, 6);
    File('$dir/$assetsFile').setLastModifiedSync(made);
    packOverlay(dir);
    // A stop left a part of a write beside the archives.
    File('$dir/meshes/m.glb.ktx2-part')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('part');
    expect(ktx2Images(dir, const []), 5 + 4);
    check(dir);
    expect(PackedLayer.packedAt(dir), isTrue);
    // The cooked records stay current for `game update`.
    expect(overlayGameFile(dir, assetsFile)!.modified.toUtc(), made);
    expect(overlayLooseFiles(dir, step: 'test')..sort(), [
      'cooked.zip',
      'ep1.zip',
      'metadata.yml',
    ]);
    expect(ktx2Images(dir, const []), 0);
  });

  test('a glTF file without a texture PNG is left as it is', () {
    expect(ktx2ImageFile('meshes/m.glb', _newGlb()), isNull);
  });
}
