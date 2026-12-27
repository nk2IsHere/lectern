import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look/src/render/builder/leaf_sway.dart';
import 'package:test/test.dart';

/// The rows of a plant with the texture [stem] after [calmLeaves].
List<double> _calmed(String stem) {
  final m = readLookMaterial(
    {
      'pbrMetallicRoughness': {
        'baseColorTexture': {'index': 0},
      },
      'extensions': {
        'MCSM_material': {
          'effect': 'mesh_clustered',
          'surface': 'standard',
          'lightingModel': 'phong',
          'parameters': {
            'p219cfb5f': 2.0,
            'p633554e9': [4.0, 0.5],
            'pf83f080b': [3.0, 3.0],
          },
        },
      },
    },
    {
      'textures': [
        {'source': 0},
      ],
      'images': [
        {'uri': '../textures/$stem.ktx2'},
      ],
    },
  )!;
  final layout = LibraryLayout(
    [
      (name: 'p219cfb5f', at: 0, size: 1),
      (name: 'p633554e9', at: 1, size: 2),
      (name: 'pf83f080b', at: 4, size: 2),
    ],
    const [],
    2,
    (color: true, data: false, uv1: false, uv2: false),
  );
  final block = libraryBlock(m, layout, 2);
  calmLeaves(m, layout, block);
  return block.buffer.asFloat32List();
}

void main() {
  test('a block of leaves sways by no more than half a texel', () {
    final v = _calmed('tile_leavesBirch');
    expect(v[0], 2);
    expect([v[1], v[2]], [closeTo(leafSway, 1e-6), 0.5]);
    expect(v.sublist(4, 6), everyElement(closeTo(leafSway, 1e-6)));
  });

  test('other plants keep their sway', () {
    expect(_calmed('obj_grassGreenA').sublist(0, 6), [2, 4, 0.5, 0, 3, 3]);
  });
}
