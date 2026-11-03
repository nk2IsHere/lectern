import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// S2's boot, scene and walk bindings (formats/s2/bindings.md "The boot"
/// and "On the treasure room's path") on the synthetic slice cut as S2's.
void main() {
  late SessionFixture f;
  tearDown(() => f.close());

  Map<String, Object?> lang(String name, String audio, Map<String, String> g) =>
      {
        r'$type': 'Localization::Language',
        'mName': name,
        'mSubgroupToResourceSetName': {
          r'$map': [
            for (final e in g.entries) [e.key, e.value],
          ],
        },
        'mAudioResourceSetName': audio,
      };

  void prepare(SliceFixture fx) {
    fx.json('resource_sets.json', [
      for (final (n, mode, on) in const [
        ('french', 'localization', false),
        ('English', 'localization', false),
        ('French201', 'localization', false),
        ('Menu', 'bootable', true),
        ('UI', 'bootable', false),
        ('Project', 'constant', true),
      ])
        {
          'name': n,
          'priority': 10,
          'mode': mode,
          'location': '<$n>',
          'enabled': on,
          'files': [],
        },
    ]);
    fx.json('json/prop/project_localization.prop.json', {
      'root': {
        'flags': 0,
        'parents': [],
        'props': [
          {
            'key': {r'$sym': hex64(symbolOfLua('Loc: Languages'))},
            'type': 'Map<Symbol,Localization::Language,less<Symbol>>',
            'value': {
              r'$map': [
                [
                  {r'$sym': hex64(symbolOfLua('french'))},
                  lang('French', 'FrenchAudio', {'201': 'French201'}),
                ],
                [
                  {r'$sym': hex64(symbolOfLua('english'))},
                  lang('English', 'EnglishAudio', {}),
                ],
                [
                  {r'$sym': hex64(symbolOfLua('japanese'))},
                  lang('Japanese', '', {}),
                ],
              ],
            },
          },
        ],
      },
    });
  }

  test('the localization registry and the quality queries', () {
    f = SessionFixture(season: 's2', prepare: prepare);
    f.run('''
      local l = LocalizationGetAllInstalledLanguages()
      rec(#l, l[1] == StringToSymbol("french"), l[2] == StringToSymbol("english"))
      rec(LocalizationGetAudioResourceSetName("French"),
        LocalizationGetAudioResourceSetName("japanese"),
        LocalizationGetAudioResourceSetName("bogus"))
      rec(LocalizationGetSubgroupResourceSetName("french", 201),
        LocalizationGetSubgroupResourceSetName("english", 201),
        LocalizationGetSubgroupResourceSetName("bogus", "x"))
      rec(PlatformGetGPUQuality(), PlatformGetGPUMemoryQuality(),
        ResourceEnableLowQualityPreload(true))
    ''');
    expect(f.out, [
      '2 true true',
      'FrenchAudio  nil',
      'French201  nil',
      '4 4',
    ]);
  });

  test('ResourceSetReconfigure and ResourceSetGetAll', () {
    f = SessionFixture(season: 's2', prepare: prepare);
    f.run('''
      ResourceSetReconfigure({ UI = 30, Menu = false, Nope = true, Project = true })
      rec(ResourceSetEnabled("UI"), ResourceSetEnabled("Menu"), ResourceSetEnabled("Project"))
      local boot = ResourceSetGetAll(nil, true, true)
      rec(#boot, #ResourceSetGetAll(), #ResourceSetGetAll("x"), #ResourceSetGetAll(nil, false, false, true))
    ''');
    expect(f.out, ['true false true', '2 6 0 3']);
  });

  test('scene options, the scene camera, running and free walk', () {
    f = SessionFixture(season: 's2');
    f.run('''
      SceneAddWithOptions("b", { agentPriority = 990, async = true })
      rec(SceneGetAgentPriority("a.scene"))
    ''');
    f.tick();
    f.run('''
      rec(SceneIsActive("b"), SceneGetAgentPriority("b"))
      SceneSetAgentPriorities({ b = 1000, ["a.scene"] = 7 })
      rec(SceneGetAgentPriority("b"), SceneGetAgentPriority("a.scene"))
      rec(GetFreewalkEnabled(), SetFreewalkEnabled(true), GetFreewalkEnabled())
      AgentSetRunning("Hero", true)
      rec(SceneGetSceneCamera("b"))
    ''');
    expect(f.out, ['1000', 'true 990', '1000 7', 'false nil true', 'nil']);
  });
}
