import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/asset_bytes.dart';

// `mcsm slice <install>
// --episode=<set>` slices the whole episode — every 3D scene of the
// episode's "Script to Scene Map", plus its UI and logic scenes.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('slice_ep'));
  tearDown(() => dir.deleteSync(recursive: true));

  MetaMap map(List<(String, String)> e) => MetaMap(e);
  const mapType = 'Map<String,String,less<String>>';

  test(
    'the whole episode: each 3D scene tagged, with its own .fscene; UI '
    'and logic scenes added; the first script\'s scene is the main',
    () async {
      buildFakeInstall(
        '${dir.path}/game',
        archives: {
          'ep101.ttarch2': {
            'Minecraft101.prop': propBytes([], [
              ('Episode - First Script', 'String', 'First'),
            ]),
            'logic_game_locations.prop': propBytes([], [
              (
                'Script to Scene Map',
                mapType,
                map([('First', 'b.scene'), ('Other', 'a.scene')]),
              ),
              ('Dialog to Scene Map', mapType, map([('a.dlog', 'a.scene')])),
            ]),
            'a.scene': sceneBytes('a.scene', [
              ('a.scene', propertySet([], [])),
              ('A', propertySet([], [('Marker', 'float', 1.0)])),
            ]),
            'b.scene': sceneBytes('b.scene', [
              ('b.scene', propertySet([], [])),
              ('A', propertySet([], [('Marker', 'float', 2.0)])),
            ]),
            'ui_x.scene': sceneBytes('ui_x.scene', [
              ('ui_x.scene', propertySet([], [])),
              ('ui_widget', propertySet([], [])),
            ]),
            'logic.scene': sceneBytes('logic.scene', [
              ('logic.scene', propertySet([], [])),
            ]),
          },
        },
        resdescs: {
          '_resdesc_50_Minecraft101.lua': resdescSource(
            name: 'Minecraft101',
            priority: 101,
            mode: 'bootable',
            archives: ['ep101.ttarch2'],
          ),
        },
      );
      final out = StringBuffer();
      final code = await buildRunner(out: out, writeBytes: (_) {}).run([
        'slice',
        '--into=folder',
        '${dir.path}/game',
        '--episode=Minecraft101',
        '--option=female',
        '--out',
        '${dir.path}/out',
      ]);
      expect(code, 0, reason: '$out');
      // A female slice has the name of its overlay beside the episode.
      final sliceDir = '${dir.path}/out/slices/ep101_female';
      final m =
          jsonDecode(File('$sliceDir/manifest.json').readAsStringSync()) as Map;
      expect(m['slice'], 'ep101_female');
      expect(m['scene'], 'b.scene');
      expect(m['scenes'], [
        {
          'name': 'b.scene',
          'renderPriority': null,
          'kind': '3d',
          'fscene': 'scenes/b.fscene',
        },
        {
          'name': 'a.scene',
          'renderPriority': null,
          'kind': '3d',
          'fscene': 'scenes/a.fscene',
        },
        {'name': 'logic.scene', 'renderPriority': null, 'kind': 'logic'},
        // UI scenes are scenes too: own .fscene.
        {
          'name': 'ui_x.scene',
          'renderPriority': null,
          'kind': 'ui',
          'fscene': 'scenes/ui_x.fscene',
        },
      ]);
      final agents = (m['agents'] as List).cast<Map>();
      expect(
        [
          for (final a in agents)
            if (a['name'] == 'A')
              (a['scene'], (a['keys'] as Map)[hex64(crc64OfName('Marker'))]),
        ],
        [('b.scene', 2.0), ('a.scene', 1.0)],
      );
      for (final sc in ['a', 'b']) {
        final f = File('$sliceDir/scenes/$sc.fscene');
        expect(f.existsSync(), isTrue, reason: sc);
        expect(f.readAsStringSync(), contains('"$sc.scene"'));
        expect(f.readAsStringSync(), isNot(contains('ui_widget')));
      }
      final ui = File('$sliceDir/scenes/ui_x.fscene');
      expect(ui.readAsStringSync(), contains('ui_widget'));
    },
  );
}
