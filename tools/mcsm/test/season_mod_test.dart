// A mod's third season on GameApp.exe's engine, declared in a mod folder:
// the setup recognises its install, the tool opens it and the slicer makes
// a slice of it with the season's own tables.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart' show readGameFolder;
import 'package:mcsm_tool/mcsm_tool.dart';
import 'package:mcsm_tool/src/slice/slice_season.dart';
import 'package:telltale/telltale.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

import 'support/asset_bytes.dart';

void main() {
  late Directory dir;
  late GameProfile story;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('season_mod');
    final mod = '${dir.path}/mod';
    File('$mod/seasons.yml')
      ..createSync(recursive: true)
      ..writeAsStringSync('''
- id: s3
  label: Season Three
  title: A Story
  exe: Story.exe
  archives: ST_
  key: '${hex(baseProfile('s1').key)}'
  engine: GameApp.exe
  base: ep301
  new_game_player_choice: 4
  jesse_looks: 3
  menu_text_script: Menu.lua
  jesse_male_sets: [StoryMale, 'StoryMale{number}']
''');
    File('$mod/slices.yml').writeAsStringSync('''
- name: ep301
  season: s3
  purpose: play
  episode: Story301
''');
    useDeclarations(
      Declarations.fromFolders([
        '${mcsmRepo()!}/${Declarations.baseFolder}',
        mod,
      ]),
    );
    story = gameProfile('s3');
    buildFakeInstall(
      '${dir.path}/game',
      profile: story,
      archives: {
        'ST_a.ttarch2': {
          'a.scene': sceneBytes('a.scene', [('a.scene', propertySet([], []))]),
        },
      },
      resdescs: {
        '_resdesc_50_A.lua': resdescSource(
          name: 'A',
          priority: 0,
          mode: 'constant',
          archives: ['ST_a.ttarch2'],
        ),
      },
    );
  });
  tearDown(() {
    useDeclarations(null);
    dir.deleteSync(recursive: true);
  });

  test('the setup recognises the install and the tool opens it', () {
    expect(readGameFolder('${dir.path}/game')?.season.season, 's3');
    final inst = openInstallOf('${dir.path}/game', null);
    expect(inst.profile.season, 's3');
    expect(MetaTypeRegistry.of(inst.profile), same(MetaTypeRegistry.s1));
    expect(SliceSeason.of(story).jesseMaleSets(1), ['StoryMale', 'StoryMale1']);
    expect(SliceSeason.of(story).shaders, isFalse);
  });

  test('the slicer makes a slice of the season', () async {
    final out = StringBuffer();
    final code = await buildRunner(out: out, writeBytes: (_) {}).run([
      'slice',
      '--into=folder',
      '${dir.path}/game',
      'a.scene',
      '--out',
      '${dir.path}/o',
    ]);
    expect(code, 0, reason: '$out');
    final m =
        jsonDecode(
              File('${dir.path}/o/slices/a/manifest.json').readAsStringSync(),
            )
            as Map;
    expect(m['season'], 's3');
  });
}

String hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
