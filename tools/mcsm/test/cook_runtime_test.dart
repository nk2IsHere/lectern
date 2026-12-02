import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/src/cook/cook_scene.dart';
import 'package:test/test.dart';

void main() {
  test('the runtime set holds the listed meshes that no scene lists', () {
    final slice = Directory.systemTemp.createTempSync('runtime_meshes');
    addTearDown(() => slice.deleteSync(recursive: true));
    Directory('${slice.path}/scenes').createSync();
    // A scene whose agent lists the pause menu's fill.
    File('${slice.path}/scenes/ui_menuPause.fscene').writeAsStringSync(
      jsonEncode({
        'nodes': {
          'n:1': {
            'components': [
              {
                'type': 'telltale.agent',
                'properties': {
                  'meshes': {
                    'list': [
                      {'s': 'ui_fill.d3dmesh'},
                    ],
                  },
                },
              },
            ],
          },
        },
      }),
    );
    // The asset list: the fill, the legend's button that Lua makes and a
    // texture.
    File('${slice.path}/assets.json').writeAsStringSync(
      jsonEncode([
        {
          'kind': 'mesh',
          'outputs': ['meshes/ui_fill.glb'],
        },
        {
          'kind': 'mesh',
          'outputs': ['meshes/ui_legendButton.glb'],
        },
        {
          'kind': 'texture',
          'outputs': ['textures/ui_legendButton_button.ktx2'],
        },
      ]),
    );
    expect(runtimeMeshStems(slice.path, ['ui_menuPause.fscene']), {
      'ui_legendButton',
    });
  });

  test('a fresh slice lists its runtime meshes from its manifest', () {
    final slice = Directory.systemTemp.createTempSync('runtime_meshes');
    addTearDown(() => slice.deleteSync(recursive: true));
    Directory('${slice.path}/scenes').createSync();
    File('${slice.path}/scenes/ui_menuPause.fscene').writeAsStringSync('{}');
    // A remake's slice has no assets.json: its manifest's last keys list
    // the assets.
    File('${slice.path}/manifest.json').writeAsStringSync(
      jsonEncode({
        'assets': [
          {
            'kind': 'mesh',
            'outputs': ['meshes/ui_legendButton.glb'],
          },
        ],
      }),
    );
    expect(runtimeMeshStems(slice.path, ['ui_menuPause.fscene']), {
      'ui_legendButton',
    });
    // Its cook reads the asset list from the manifest, and lists it among
    // the inputs.
    final out = '${slice.path}/cooked/runtime';
    cookRuntimeMeshes(slice.path, ['ui_menuPause.fscene'], out);
    final cooked =
        jsonDecode(File('$out/cooked.json').readAsStringSync()) as Map;
    expect((cooked['inputs'] as Map).keys, contains('manifest.json'));
  });

  test('a slice without an asset list has no runtime set', () {
    final slice = Directory.systemTemp.createTempSync('runtime_meshes');
    addTearDown(() => slice.deleteSync(recursive: true));
    expect(runtimeMeshStems(slice.path, const []), isEmpty);
  });

  test("a texture of another spelling is read under its material's", () {
    final slice = Directory.systemTemp.createTempSync('runtime_textures');
    addTearDown(() => slice.deleteSync(recursive: true));
    // S2's episode art: the material asks for `_episode1`, the slice holds
    // `_Episode1`.
    File('${slice.path}/textures/ui_episodeSelectBig_Episode1.ktx2')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    final dir = resolvedTextures(slice.path, ['ui_episodeSelectBig_episode1']);
    addTearDown(() => dir?.deleteSync(recursive: true));
    final read = File(
      '${dir?.path ?? slice.path}/textures/ui_episodeSelectBig_episode1.ktx2',
    );
    expect(read.readAsBytesSync(), [1, 2, 3]);
  });
}
