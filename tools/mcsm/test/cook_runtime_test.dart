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

  test('a slice without an asset list has no runtime set', () {
    final slice = Directory.systemTemp.createTempSync('runtime_meshes');
    addTearDown(() => slice.deleteSync(recursive: true));
    expect(runtimeMeshStems(slice.path, const []), isEmpty);
  });
}
