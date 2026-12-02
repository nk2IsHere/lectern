import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/cook/cook_schedule.dart';
import 'package:telltale/telltale.dart' as tt show crc64OfName, hex64;
import 'package:test/test.dart';

void main() {
  test('a clip that several skeletons hold resolves to the first by path', () {
    for (final packed in [false, true]) {
      final root = Directory.systemTemp.createTempSync('schedule');
      addTearDown(() => root.deleteSync(recursive: true));
      final slice = '${root.path}/ep201';
      File('$slice/json/preloadpackagerts/adv_x.scene.preloadpackagerts.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'root': {
              'mResources': [
                {
                  'mResourceName': {'name': 'jesse_wave.anm'},
                },
              ],
            },
          }),
        );
      for (final skeleton in ['skM1_petra201', 'skM1_jesse201']) {
        File('$slice/animations/$skeleton/jesse_wave.glb')
          ..createSync(recursive: true)
          ..writeAsBytesSync([1]);
      }
      if (packed) {
        // The archive lists Petra's copy first.
        packOverlay(slice, order: ['animations/skM1_petra201/jesse_wave.glb']);
      }
      expect(cookSchedule(slice)['files'], [
        'animations/skM1_jesse201/jesse_wave.glb',
      ], reason: packed ? 'packed' : 'folder');
    }
  });

  test('the flow adds the scenes that follow, their order, the scenes\' '
      'cooked files, rigs and the files every scene reads', () {
    final root = Directory.systemTemp.createTempSync('schedule_flow');
    addTearDown(() => root.deleteSync(recursive: true));
    final slice = '${root.path}/ep101';
    void json(String rel, Object? j) => File('$slice/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(j));
    void file(String rel) => File('$slice/$rel')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1]);
    Map<String, Object?> prop(String key, Object? value) => {
      'key': {r'$sym': tt.hex64(tt.crc64OfName(key))},
      'value': value,
    };
    json('manifest.json', {
      'profile': {'episodeSet': 'Minecraft101'},
      'scenes': [
        for (final s in ['adv_a', 'adv_b', 'adv_keyArt'])
          {'name': '$s.scene', 'kind': '3d'},
        {'name': 'ui_menuPause.scene', 'kind': '2d'},
      ],
    });
    json('json/prop/Minecraft101.prop.json', {
      'root': {
        'props': [prop('Episode - First Script', 'A')],
      },
    });
    json('json/prop/logic_game_locations.prop.json', {
      'root': {
        'props': [
          prop('Script to Scene Map', {
            r'$map': [
              ['A', 'adv_a.scene'],
              ['B', 'adv_b.scene'],
            ],
          }),
          prop('Dialog to Scene Map', {
            r'$map': [
              ['env_a.dlog', 'adv_a.scene'],
            ],
          }),
        ],
      },
    });
    // The start node of env_a loads B when its run ends.
    json('flows/env_a.flow.json', _flow(0x1a, 'B.lua').toJson());
    json('json/preloadpackagertd/env_a.dlog.preloadpackagertd.json', {
      'root': {
        'mDialogResourceVectors': [
          {
            'mID': {
              'mID': {r'$sym': '000000000000001a'},
            },
            'mVector': [
              for (final (name, last) in [
                ('a.d3dmesh', 40.5),
                ('a.d3dtx', 10000),
              ])
                {
                  'mResourceKey': {
                    'mResourceName': {'name': name},
                  },
                  'mResourceSeenTimes': {'mfEarliest': 1, 'mfLatest': last},
                },
            ],
          },
        ],
        'mStartNodeOffsets': <Object?>[],
      },
    });
    json('json/preloadpackagerts/adv_a.scene.preloadpackagerts.json', {
      'root': {
        'mResources': [
          {
            'mResourceName': {'name': 'a.d3dmesh'},
          },
        ],
      },
    });
    json('json/preloadpackagerts/adv_b.scene.preloadpackagerts.json', {
      'root': {
        'mResources': [
          {
            'mResourceName': {'name': 'skM1_jesse.prop'},
          },
        ],
      },
    });
    File('$slice/scripts/view/Menu_Pause.lua')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        'local kScene = "ui_menuPause"\nSubProject_Switch("Menu", "Menu_Main.lua")\n',
      );
    File('$slice/scripts/view/Menu_Main.lua').writeAsStringSync(
      'local kKeyArtScene = "adv_keyArt.scene"\nInitItem("ui_icon_bow")\n',
    );
    json('cooked/adv_b/cooked.json', {
      'scene': 'adv_b.fscene',
      'inputs': {
        'scenes/adv_b.fscene': 'x',
        'meshes/b.glb': 'x',
        'rigs/skM1_jesse.glb': 'x',
      },
    });
    File('$slice/assets.json').writeAsStringSync(
      '[\n${jsonEncode({
        'source': 'skM1_jesse.prop',
        'kind': 'rig',
        'outputs': ['rigs/skM1_jesse.glb'],
      })}\n]\n',
    );
    for (final f in [
      'meshes/a.glb',
      'meshes/b.glb',
      'textures/a.ktx2',
      'textures/random_lookup.ktx2',
      'textures/ui_icon_bow.ktx2',
      'textures/Pexico_page0.ktx2',
      'fonts/Pexico.json',
      'rigs/skM1_jesse.glb',
      'fonts/pexico/0.png',
    ]) {
      file(f);
    }
    final s = cookSchedule(slice);
    final files = s['files']! as List;
    String at(int i) => files[i] as String;
    expect(
      [for (final i in s['common']! as List) at(i as int)],
      [
        'textures/random_lookup.ktx2',
        'fonts/pexico/0.png',
        'textures/Pexico_page0.ktx2',
        'textures/ui_icon_bow.ktx2',
      ],
    );
    final scenes = s['scenes']! as Map;
    expect(scenes.keys.take(2), ['adv_a.scene', 'adv_b.scene']);
    expect(
      [for (final i in scenes['adv_b.scene'] as List) at(i as int)],
      ['rigs/skM1_jesse.glb', 'meshes/b.glb'],
    );
    // The run ends at 40.5 s. The texture's 10,000 marks the dialog's end.
    expect(s['next'], {
      'adv_a.scene': {'adv_b.scene': 40.5},
      'ui_menupause.scene': {'adv_keyArt.scene': 0},
    });
  });
}

FlowDoc _flow(int start, String loadScript) => FlowDoc(
  dlog: 'env_a.dlog',
  id: 1,
  version: 1,
  defaultFolder: 0,
  projectId: 0,
  resourceLocation: FlowSym.zero,
  chronology: 0,
  flags: 0,
  hasToolOnlyData: false,
  toolFlag: null,
  taskId: 0,
  prodReportProps: FlowPropertySet(),
  extra: const {},
  folders: const [],
  nodes: [
    StartNode(
      NodeHeader(
        id: start,
        name: const FlowSym(1, 'cs_a'),
        next: FlowLink(nullDlgObjId, 1),
        props: FlowObjectProps(
          flags: 1,
          user: FlowPropertySet(
            props: [
              FlowProp(
                FlowSym(tt.crc64OfName('Game - Load Script On End')),
                'String',
                loadScript,
              ),
            ],
          ),
        ),
      ),
      prodReportProps: FlowPropertySet(),
    ),
  ],
);
