import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// An agent's run-time skeleton keeps the joints its meshes name and their
/// ancestors (formats/s2/frame.md "Skeletons keep their meshes' joints").
void main() {
  for (final packed in [false, true]) {
    group(packed ? 'packed' : 'folder', () => _tests(packed: packed));
  }
}

void _tests({required bool packed}) {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('mesh_joints'));
  tearDown(() => dir.deleteSync(recursive: true));

  void write(String path, Object json) {
    File('${dir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(json));
  }

  // A glb with only its JSON chunk: a streams mesh naming [bones].
  void mesh(String stem, List<String> bones) {
    final json = utf8.encode(
      jsonEncode({
        'asset': {'version': '2.0'},
        'meshes': [
          {
            'name': '$stem.d3dmesh streams',
            'extras': {'bones': bones},
          },
        ],
      }),
    );
    final padded = (json.length + 3) & ~3;
    final b = BytesBuilder()
      ..add(
        (ByteData(20)
              ..setUint32(0, 0x46546c67, Endian.little)
              ..setUint32(4, 2, Endian.little)
              ..setUint32(8, 20 + padded, Endian.little)
              ..setUint32(12, padded, Endian.little)
              ..setUint32(16, 0x4e4f534a, Endian.little))
            .buffer
            .asUint8List(),
      )
      ..add(json)
      ..add(List.filled(padded - json.length, 0x20));
    File('${dir.path}/meshes/$stem.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(b.toBytes());
  }

  Map<String, Object?> joint(String name, int parent, [int mirror = -1]) => {
    'name': name,
    'parent': parent,
    'localPos': [0.0, 0.25, 0.0],
    'localQuat': [0.0, 0.0, 0.0, 1.0],
    'mirror': mirror,
  };

  test('joints no mesh names, nor their mirrors, nor any of their '
      'descendants, are left out; an agent whose meshes name none keeps them '
      'all', () {
    write('manifest.json', {
      'season': 's1',
      'agents': [
        {
          'name': 'Jesse',
          'kind': 'character',
          'skeleton': 'skM1_jesse',
          'meshes': [
            {'mesh': 'jesse_arm.d3dmesh', 'visible': true},
            {'mesh': 'jesse_legs.d3dmesh', 'visible': false},
          ],
        },
        {
          'name': 'JesseMale',
          'kind': 'character',
          'skeleton': 'skM1_jesse',
          'meshes': [
            {'mesh': 'jesse_glove.d3dmesh', 'visible': true},
          ],
        },
        {
          'name': 'Statue',
          'kind': 'character',
          'skeleton': 'skM1_jesse',
          'meshes': [
            {'mesh': 'rock.d3dmesh', 'visible': true},
          ],
        },
      ],
    });
    write('skeletons/skM1_jesse.json', {
      'joints': [
        joint('root', -1),
        joint('pelvis', 0),
        joint('ankle_L', 1),
        joint('heel_L', 2),
        joint('shoulder_R', 0, 7),
        joint('elbow_R', 4, 8),
        joint('wrist_R', 5, 9),
        joint('shoulder_L', 0, 4),
        joint('elbow_L', 7, 5),
        joint('wrist_L', 8, 6),
      ],
    });
    mesh('jesse_arm', [symbolOf('elbow_R')]);
    mesh('jesse_legs', [symbolOf('ankle_L')]);
    mesh('rock', [symbolOf('not_a_joint')]);
    mesh('jesse_glove', [symbolOf('wrist_R')]);
    if (packed) packOverlay(dir.path);
    final s = SliceIndex(dir.path);
    final sk = s.skeleton('skM1_jesse')!;
    // The root and shoulder stay as the elbow's ancestors, the left elbow as
    // its mirror, the pelvis as the ankle's ancestor; a hidden mesh counts;
    // the heel and the wrists go.
    expect(s.meshJoints(s.agent('Jesse')!, sk), [
      true, true, true, false, true, true, false, true, true, false, //
    ]);
    // A mesh naming the right wrist keeps the left one as well.
    expect(s.meshJoints(s.agent('JesseMale')!, sk), [
      true, false, false, false, true, true, true, true, true, true, //
    ]);
    expect(s.meshJoints(s.agent('Statue')!, sk), isNull);
  });
}
