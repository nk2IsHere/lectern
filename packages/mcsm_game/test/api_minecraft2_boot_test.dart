import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// S2's boot, scene and walk bindings (formats/s2/bindings.md "The boot"
/// and "On the treasure room's path") on the synthetic slice cut as S2's.
void main() {
  late SessionFixture f;
  tearDown(() => f.close());

  Map<String, Object?> map(Map<String, Object?> m) => {
    r'$map': [
      for (final e in m.entries) [e.key, e.value],
    ],
  };
  Map<String, Object?> lang(
    String name,
    String audio,
    Map<String, String> g, {
    Map<String, String> sync = const {},
    int flags = 0,
  }) => {
    r'$type': 'Localization::Language',
    'mName': name,
    'mDisplayText': '<$name.d3dtx>',
    'mPlatformToSyncFSLocation': map(sync),
    'mPlatformToSubgroupToAudioSyncFSLocation': map({
      'pc': map({'201': '${name}201'}),
    }),
    'mSubgroupToResourceSetName': map(g),
    'mAudioResourceSetName': audio,
    'mVersionNumber': 1,
    'mAudioVersionNumber': 2,
    'mFlags': flags,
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
                  lang(
                    'French',
                    'FrenchAudio',
                    {'201': 'French201'},
                    sync: {'pc': 'French', 'xbox': ''},
                  ),
                ],
                [
                  {r'$sym': hex64(symbolOfLua('english'))},
                  lang('English', 'EnglishAudio', {}),
                ],
                [
                  {r'$sym': hex64(symbolOfLua('japanese'))},
                  lang('Japanese', '', {}, sync: {'pc': 'Japanese'}, flags: 8),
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
    expect(f.out, ['2 true true', 'FrenchAudio  nil', 'French201  nil', '4 4']);
  });

  test('the menus\' language queries', () {
    f = SessionFixture(season: 's2', prepare: prepare);
    f.run('''
      local function names(t) local s = {} for i, v in ipairs(t) do for _, n in ipairs({"french", "english", "japanese"}) do if v == StringToSymbol(n) then s[i] = n end end end return table.concat(s, ",") end
      rec(names(LocalizationGetDownloadableLanguages(false, "pc")),
        names(LocalizationGetDownloadableLanguages(true, "pc")),
        #LocalizationGetDownloadableLanguages(false, "xbox"))
      LocalizationSetInstalled("french", false)
      rec(names(LocalizationGetDownloadableLanguages(true, "pc")),
        #LocalizationGetAllInstalledLanguages())
      rec(LocalizationGetDisplayText("french"), LocalizationGetLanguageStringName("french"),
        LocalizationGetDisplayText("bogus"))
      rec(LocalizationGetSyncFSLocation("french", "pc"), LocalizationGetSyncFSLocation("french", "ps4") == "",
        LocalizationGetAudioSyncFSLocation("french", "pc", "201"), LocalizationGetAudioSyncFSLocations("french", "pc")["201"])
      rec(LocalizationGetTextVersionNumber("french"), LocalizationGetAudioVersionNumber("french"),
        LocalizationIsBidirectional("japanese"), LocalizationIsBidirectional("french"))
      local p = LocalizationGetScriptedProperties("french")
      PropertyCreate(p, "Text Version Number", "int32")
      PropertySet(p, "Text Version Number", 3)
      rec(PropertyGet(LocalizationGetScriptedProperties("french"), "Text Version Number"))
      rec(FileGetExtension("ui_menu.landb"), FileGetExtension("a.b.c"), FileGetExtension("none"),
        NetworkAPICloudCheckLocalSize("French"), PlatformSupportsHLSVideo())
    ''');
    expect(f.out, [
      // french (its set exists: installed) and japanese have a pc
      // location; English has none; asking for text leaves the installed.
      'french,japanese japanese 0',
      'french,japanese 1',
      '<French.d3dtx> French nil',
      'French true French201 French201',
      // The audio version is the text's field.
      '1 1 true false',
      '3',
      'landb c  0 false',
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

  // Minecraft2.exe offline: signed in to the platform, not a Telltale user
  // (formats/telltale/engine-api/frame.md "PC retail answers").
  test('IsUserSignedIn answers as PlatformIsUserSignedIn', () {
    f = SessionFixture(season: 's2');
    f.run('rec(IsUserSignedIn(), PlatformIsUserSignedIn())');
    expect(f.out, ['true true']);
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
