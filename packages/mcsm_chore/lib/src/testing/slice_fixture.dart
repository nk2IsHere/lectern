import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'chore_json.dart';
import 'glb.dart';

/// A synthetic slice on disk for engine tests: agents `Jesse` (skeleton
/// `skM1_jesse`: joints `root` {AG_Root} and `head` {AG_Face}), `Reuben`, and the
/// scene agent `adv_x.scene`.
class SliceFixture {
  SliceFixture() : dir = Directory.systemTemp.createTempSync('slice_fx') {
    json('manifest.json', {
      'agents': [
        {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
        {'name': 'Jesse', 'kind': 'character', 'skeleton': 'skM1_jesse.skl'},
        {'name': 'Reuben', 'kind': 'character', 'skeleton': null},
      ],
      'references': [
        {
          'ref': 'aaaa000000000001',
          'kind': 'SoundEventData',
          'event': 'event:/hit',
        },
      ],
    });
    json('skeletons/skM1_jesse.json', {
      'joints': [
        {
          'name': 'root',
          'parent': -1,
          'localPos': [0.0, 1.0, 0.0],
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'animTranslationScale': [1.0, 1.0, 1.0],
          'resourceGroups': {'AG_Root': 1.0},
        },
        {
          'name': 'head',
          'parent': 0,
          'localPos': [0.0, 0.5, 0.0],
          'localQuat': [0.0, 0.0, 0.0, 1.0],
          'animTranslationScale': [1.0, 1.0, 1.0],
          'resourceGroups': {'AG_Face': 1.0},
        },
      ],
    });
    json('json/landb/x_english.landb.json', {
      'root': {
        'mLanguageResources': {
          r'$map': [
            [
              7,
              {
                'mResName': {r'$sym': 'bbbb000000000007', 'name': '7.lang'},
                'mID': 7,
                'mhAnimation': {r'$handle': '0000000000000000', 'file': ''},
                'mResolvedLocalData': {'mPrefix': 'JESSE', 'mText': 'Hi.'},
                'mFlags': 72,
              },
            ],
          ],
        },
      },
    });
  }

  final Directory dir;
  String get path => dir.path;

  /// Writes [v] as JSON to [rel]. A manifest without a season gets S1's, as
  /// a reader refuses a manifest without one.
  void json(String rel, Object v) => File('${dir.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode(
        rel == 'manifest.json' && v is Map && !v.containsKey('season')
            ? {'season': 's1', ...v}
            : v,
      ),
    );

  void chore(String name, Map<String, Object?> root) =>
      json('json/chore/$name.json', file(root));

  /// A voice recording of [size] bytes that begins with [head].
  void voice(String name, List<int> head, int size) =>
      File('${dir.path}/audio/voice/$name')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List(size)..setAll(0, head));

  /// A Jesse clip moving [joints] to x = [x] for its whole [length], or
  /// along [keys] (time, x).
  void clip(
    String name, {
    double x = 1,
    List<int> joints = const [0, 1],
    double length = 4,
    bool additive = false,
    Map<String, Object?>? sidecar,
    List<(double, double)>? keys,
    List<double> rotation = const [0.0, 0.0, 0.0, 1.0],
  }) {
    final layer = additive ? '$name#additive' : name;
    File('${dir.path}/animations/skM1_jesse/$name.glb')
      ..createSync(recursive: true)
      ..writeAsBytesSync(
        glbBytes(
          nodes: ['root', 'head'],
          extras: {'length': length},
          animations: [
            (
              layer,
              {'layer': 'pose', 'additive': additive},
              [
                for (final j in joints) ...[
                  keys == null
                      ? (j, 'translation', [0.0], [x, 0.0, 0.0], 'LINEAR')
                      : (
                          j,
                          'translation',
                          [for (final (t, _) in keys) t],
                          [
                            for (final (_, v) in keys) ...[v, 0.0, 0.0],
                          ],
                          'LINEAR',
                        ),
                  (j, 'rotation', [0.0], rotation, 'LINEAR'),
                ],
              ],
            ),
          ],
        ),
      );
    if (sidecar != null) json('animations/skM1_jesse/$name.json', sidecar);
  }

  void close() => dir.deleteSync(recursive: true);
}
