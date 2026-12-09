import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';

/// A glTF binary of one quad with a textured part and a part that only
/// masks, as the slicer writes UI meshes.
Uint8List _glb() {
  final bin = ByteData(4 * 3 * 4 + 4 * 2 * 4 + 6 * 2 + 2);
  const pos = [-1.0, -0.5, 0.0, 1.0, -0.5, 0.0, 1.0, 0.5, 0.0, -1.0, 0.5, 0.0];
  for (var i = 0; i < pos.length; i++) {
    bin.setFloat32(i * 4, pos[i], Endian.little);
  }
  const uv = [0.0, 1.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0];
  for (var i = 0; i < uv.length; i++) {
    bin.setFloat32(48 + i * 4, uv[i], Endian.little);
  }
  const idx = [0, 1, 2, 0, 2, 3];
  for (var i = 0; i < idx.length; i++) {
    bin.setUint16(80 + i * 2, idx[i], Endian.little);
  }
  final json = utf8.encode(
    jsonEncode({
      'asset': {'version': '2.0'},
      'buffers': [
        {'byteLength': bin.lengthInBytes},
      ],
      'bufferViews': [
        {'buffer': 0, 'byteOffset': 0, 'byteLength': 48},
        {'buffer': 0, 'byteOffset': 48, 'byteLength': 32},
        {'buffer': 0, 'byteOffset': 80, 'byteLength': 12},
      ],
      'accessors': [
        {'bufferView': 0, 'componentType': 5126, 'count': 4, 'type': 'VEC3'},
        {'bufferView': 1, 'componentType': 5126, 'count': 4, 'type': 'VEC2'},
        {'bufferView': 2, 'componentType': 5123, 'count': 6, 'type': 'SCALAR'},
      ],
      'images': [
        {'uri': '../textures/ui_heartFull.png'},
      ],
      'textures': [
        {'source': 0},
      ],
      'materials': [
        {
          'pbrMetallicRoughness': {
            'baseColorTexture': {'index': 0},
          },
          'alphaMode': 'BLEND',
        },
        {'alphaMode': 'MASK'},
      ],
      'meshes': [
        {
          'primitives': [
            for (final m in [0, 1])
              {
                'attributes': {'POSITION': 0, 'TEXCOORD_0': 1},
                'indices': 2,
                'material': m,
              },
          ],
        },
      ],
    }),
  );
  final jsonLen = (json.length + 3) & ~3;
  final out = BytesBuilder()
    ..add(_u32s([0x46546c67, 2, 20 + jsonLen + 8 + bin.lengthInBytes]))
    ..add(_u32s([jsonLen, 0x4e4f534a]))
    ..add(json)
    ..add(List.filled(jsonLen - json.length, 0x20))
    ..add(_u32s([bin.lengthInBytes, 0x004e4942]))
    ..add(bin.buffer.asUint8List());
  return out.toBytes();
}

Uint8List _u32s(List<int> v) {
  final b = ByteData(v.length * 4);
  for (var i = 0; i < v.length; i++) {
    b.setUint32(i * 4, v[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  test('a UI mesh keeps its textured part and its bounds', () {
    final m = UiMesh.parse(_glb())!;
    expect(m.parts, hasLength(1));
    expect(m.parts.single.texture, 'ui_heartFull');
    expect(m.parts.single.textureKey, 'tex.ui_heartFull');
    expect(m.parts.single.indices, hasLength(6));
    expect((m.width, m.height), (2.0, 1.0));
  });

  // S2's QTE arrow is a mesh of S2's own vertex streams. Its outline and
  // its stone draw with the textures of their materials.
  final s2 = mcsmPath('converted/game/s2');
  final arrow = overlayGameFile(s2, 'meshes/ui_quicktimeEvent_arrow.glb');
  test(
    "the QTE arrow's batches draw with their materials' textures",
    skip: arrow != null ? false : 'no S2 season in the game folder',
    () {
      final m = UiMesh.parse(
        arrow!.bytes(),
        materials: overlayGameFile(
          s2,
          'materials/ui_quicktimeEvent_arrow.d3dmesh.gltf',
        )!.readAsString(),
      )!;
      expect(
        [for (final p in m.parts) p.texture],
        ['ui_quicktimeEvent_arrowStroke', 'ui_quicktimeEvent_arrow'],
      );
      for (final p in m.parts) {
        expect(p.uvs.every((v) => v >= 0 && v <= 1), isTrue);
      }
      expect(m.height, closeTo(0.74, 0.01));
    },
  );

  // S2's recipe page draws its nine holders with one texture, each on a
  // material of its own that Crafting.lua sets apart.
  final recipe = overlayGameFile(s2, 'meshes/ui_crafting_recipe.glb');
  test(
    "the recipe page's holders take a key a material",
    skip: recipe != null ? false : 'no S2 season in the game folder',
    () {
      final m = UiMesh.parse(recipe!.bytes())!;
      final holders = [
        for (final p in m.parts)
          if (p.texture == 'ui_crafting_recipeHolder1') p,
      ];
      expect(
        [for (final p in holders) p.textureKey],
        [
          'tex.ui_crafting_recipeHolder1',
          for (var k = 1; k < 9; k++) 'tex.ui_crafting_recipeHolder1#$k',
        ],
      );
      // A material's own key, else its texture's.
      final last = holders.last;
      expect(last.textureIn({'tex.ui_crafting_recipeHolder1': 'a'}), 'a');
      expect(
        last.textureIn({
          'tex.ui_crafting_recipeHolder1': 'a',
          'tex.ui_crafting_recipeHolder1#8': '',
        }),
        '',
      );
    },
  );

  test('bytes of another form are no mesh', () {
    expect(UiMesh.parse(Uint8List(32)), isNull);
  });

  test('stems drop folders and extensions', () {
    expect(
      PlayAssets.stemOf('meshes/ui_heartContainer.d3dmesh'),
      'ui_heartContainer',
    );
    expect(PlayAssets.stemOf('ui_fill.glb'), 'ui_fill');
  });
}
