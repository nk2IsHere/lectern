import 'dart:io';

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

Map<String, Object?> _prop(String key, String type, Object? value) => {
  'key': {r'$sym': hex64(symbolOfLua(key))},
  'type': type,
  'value': value,
};

Map<String, Object?> _set(
  List<String> parents,
  List<Map<String, Object?>> props,
) => {
  'root': {
    'flags': 0,
    'parents': [
      for (final p in parents) {r'$handle': hex64(symbolOfLua(p)), 'file': p},
    ],
    'props': props,
  },
};

void main() {
  late SliceFixture fx;
  late GameSession s;
  late List<String> out, log;

  void script(String name, String src) => File('${fx.path}/scripts/$name')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(src);

  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0},
      ],
      'agents': [
        {'name': 'a.scene', 'kind': 'scene', 'skeleton': null},
        {
          'name': 'logic_game',
          'kind': 'other',
          'skeleton': null,
          'parents': ['logic_game.prop'],
        },
      ],
    });
    fx.json('json/prop/project.prop.json', _set(['project_general.prop'], []));
    fx.json(
      'json/prop/project_general.prop.json',
      _set([], [
        _prop('Engine Script', 'String', '_engine.lua'),
        _prop('LUA System File', 'String', '_system.lua'),
        _prop('Current SubProject', 'String', ''),
      ]),
    );
    fx.json(
      'json/prop/logic_game.prop.json',
      _set([], [
        _prop('bEnteredTheEnd', 'bool', false),
        _prop('Count', 'int32', 0),
        _prop('logic_genderSFX', 'float', 0.0),
        _prop('Script - Current', 'Symbol', {r'$sym': '0000000000000000'}),
      ]),
    );
    fx.json('json/prop/Minecraft101.prop.json', _set(['episode.prop'], []));
    fx.json('json/prop/episode.prop.json', _set(['subProject.prop'], []));
    fx.json('json/prop/subProject.prop.json', _set([], []));
    fx.json('resource_sets.json', [
      {
        'name': 'Project',
        'priority': 0,
        'mode': 'constant',
        'location': '<Project>',
        'enabled': true,
        'files': ['project.prop'],
      },
      {
        'name': 'DebugMenu',
        'priority': 101,
        'mode': 'constant',
        'location': '<>',
        'enabled': true,
        'files': ['DebugLoader.lua'],
      },
      {
        'name': 'Minecraft101',
        'priority': 101,
        'mode': 'bootable',
        'location': '<Minecraft101>',
        'enabled': true,
        'files': ['Episode.lua', 'Minecraft101.prop'],
      },
      {
        'name': 'Minecraft102',
        'priority': 102,
        'mode': 'bootable',
        'location': '<Minecraft102>',
        'enabled': false,
        'files': [],
      },
      {
        'name': 'JesseMale101',
        'priority': 150,
        'mode': 'localization',
        'location': '<>',
        'enabled': true,
        'files': [],
      },
    ]);
    script(
      '_engine.lua',
      'rec("engine", loaded, ttDoSystemFile ~= nil, math.log10(100))',
    );
    script('_project.lua', 'rec("project")');
    script('_system.lua', 'rec("system")');
    script('next.lua', 'rec("next", loaded)');
    script(
      'agentsetup.lua',
      'function OnSetupAgent(a) rec("setup", AgentGetName(a)) end; SceneOpen("a")',
    );
    out = [];
    log = [];
    s = GameSession(
      fx.path,
      log: log.add,
      time: () => 1000,
      onNewLua: (lua) {
        lua.vm.globals.set(
          'rec',
          LuaNative((L) {
            final n = L.getTop();
            out.add(
              [for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil'].join(' '),
            );
            return 0;
          }, 'rec'),
        );
      },
    );
  });
  tearDown(() => fx.close());

  test(
    'engine init runs _engine.lua then _project.lua once; resets run _engine, _system, the script',
    () {
      s.initEngine();
      expect(out, ['engine false true 2', 'project']);
      s.loadScript('next.lua');
      s.tick();
      expect(out.skip(2), ['engine false true 2', 'system', 'next false']);
    },
  );

  test("a script's OnSetupAgent joins the agent-setup callbacks", () {
    s.initEngine();
    s.loadScript('agentsetup.lua');
    s.tick();
    s.tick();
    expect(out.where((l) => l.startsWith('setup')), [
      'setup a.scene',
      'setup logic_game',
    ]);
  });

  test('prefs: a set over project.prop; writes stay local', () {
    s.initEngine();
    s.runMain('''
      local p = GetPreferences()
      rec(rawequal(p, GetPreferences()), p["Engine Script"], PropertyGet(p, "Current SubProject"))
      p["Current SubProject"] = "Minecraft101"
      rec(p["Current SubProject"], PropertyGet("project_general", "Current SubProject"))
    ''');
    expect(out.skip(2), ['true _engine.lua ', 'Minecraft101 ']);
  });

  test(
    'resource sets: flags, the quirks of unknown sets, enable and disable',
    () {
      s.initEngine();
      s.runMain('''
      rec(ResourceSetExists("minecraft101"), ResourceSetEnabled("Minecraft102"), ResourceSetEnabled("Nope"))
      rec(ResourceSetIsSticky("JesseMale101"), ResourceSetIsBootable("Minecraft101"), select("#", ResourceSetIsSticky("Nope")))
      rec(ResourceSetResourceExists("Minecraft101", "Episode.lua"), ResourceSetResourceExists("Minecraft101", "x.lua"),
          ResourceSetResourceExists("Nope", "x.lua"))
      rec(ResourceSetDisable("JesseMale101", true), ResourceSetEnabled("JesseMale101"), ResourceSetDisable("Nope", true))
      ResourceSetEnable("JesseMale101"); rec(ResourceSetEnabled("JesseMale101"))
      rec(ResourceSetEnabled("DebugMenu"))
    ''');
      expect(out.skip(2), [
        'true false false',
        'true true 0',
        'true false true',
        'true false nil',
        'true',
        'true',
      ]);
    },
  );

  // GameApp.exe's answers at the treehouse [ORACLE ep101 adv_forestTreehouse]
  // (the one engine design, R2).
  test('GameApp.exe answers the names it shares with Minecraft2.exe', () {
    s.initEngine();
    s.runMain('''
      rec(FileExists("project.prop"), FileExists("none.scene"), FileExists("C:/x.txt"))
      rec(FileGetExtension("a.b.lua"), FileGetExtension("noext"), GameMode(1, "x"))
      rec(IsUserSignedIn(), NetworkAPICloudCheckLocalSize("x"), #ResourceSetGetAll("x"))
      rec(AgentIsAncestor(nil, nil), SceneGetAgentSceneProps("a.scene", "Nope"))
    ''');
    expect(out.skip(2), [
      'true false false',
      'lua  1 x',
      'true 0 0',
      'nil nil',
    ]);
  });

  test('the PC retail platform answers', () {
    s.initEngine();
    s.runMain('''
      rec(IsEnginePC(), IsEngineMac(), IsEngineXBOne(), IsRunningGog(), IsRunningSteam(), InputSupportsTouch())
      rec(PlatformIsUserSignedIn(), FileGetHomeDirectory() == "", FileExists("x"), type(PlatformGetDeviceModel()))
      LangSetCurLanguage("English"); rec(LangGetCurLanguage())
      local t = ResourceAchiveFind("*.ttarch2"); rec(type(t), ResourceArchiveIsActive("a.ttarch2"))
      local n = ResourceLocationGetNames("<Project>", "*.prop"); rec(#n, n[1])
    ''');
    // IsRunningGog/IsRunningSteam: the GOG install's Galaxy.dll loads, so
    // both are true (see formats/telltale/engine-api/frame.md, "PC retail
    // answers").
    expect(out.skip(2), [
      'true false false true true false',
      'true true false string',
      'english',
      'table true',
      '1 project.prop',
    ]);
  });

  // Each returns one boolean false (see formats/telltale/engine-api/
  // frame.md, "PC retail answers").
  test('PC: not age restricted, no system or title update required', () {
    s.initEngine();
    s.runMain('''
      rec(PlatformIsAgeRestricted(), PlatformIsSystemUpdateRequired(), PlatformIsTitleUpdateRequired())
      rec(select("#", PlatformIsAgeRestricted("x", 1)), select("#", PlatformIsTitleUpdateRequired(true)))
    ''');
    expect(out.skip(2), ['false false false', '1 1']);
    expect(log.where((l) => l.contains('not implemented')), isEmpty);
  });

  // Create on an existing (or unnamed) resource sets the console channel to
  // "ScriptError" and prints nothing; ResourceSetEnabled on an unknown set
  // writes its name to the console with no channel. Neither raises; both
  // return false (see formats/telltale/engine-api/saves.md, "Script
  // helpers", and frame.md, "Resource sets").
  test(
    'Create of an existing resource and an unknown set are quiet falses',
    () {
      s.initEngine();
      s.runMain('''
      rec(Create("project.prop"), Create("fresh.prop"), Create("fresh.prop"), Create(nil))
      rec(ResourceSetEnabled("Nope"), ResourceSetEnabled("CrowdPlay"))
    ''');
      expect(out.skip(2), ['false true false false', 'false false']);
      expect(log.where((l) => l.startsWith('ScriptError')), isEmpty);
    },
  );

  // Recursive unless a third argument is given and false (nil counts as
  // false); IsMyParent is true for the set itself (see formats/telltale/
  // engine-api/properties.md, "Property sets").
  test('PropertyHasGlobal recurses by default; a set has itself', () {
    s.initEngine();
    s.runMain('''
      rec(PropertyHasGlobal("Minecraft101", "episode"), PropertyHasGlobal("Minecraft101", "subProject"),
          PropertyHasGlobal("Minecraft101", "subProject", true), PropertyHasGlobal("Minecraft101", "subProject", false),
          PropertyHasGlobal("Minecraft101", "subProject", nil), PropertyHasGlobal("Minecraft101", "Minecraft101"),
          PropertyHasGlobal("episode", "Minecraft101"))
    ''');
    expect(out.skip(2), ['true true true false false true false']);
  });

  test(
    'ResetGame queues; the frame after resets scenes, logic and Lua, then runs the script',
    () {
      s.initEngine();
      s.runMain('''
      SceneOpen("a")
      ThreadStart(function() while true do Yield() end end)
    ''');
      s.tick();
      s.agentProps('logic_game').set(symbolOfLua('Count'), 5);
      s.runMain(
        'ResetGame("next.lua", {"Minecraft101"}); rec("queued", SceneIsActive("a"))',
      );
      expect(out.last, 'queued true');
      s.tick();
      expect(s.scenes.active, isEmpty);
      expect(s.agentProps('logic_game').get(symbolOfLua('Count'))!.value, 0);
      expect(out.skip(out.length - 3), [
        'engine false true 2',
        'system',
        'next false',
      ]);
      expect(s.lua.sm.threads, isEmpty);
    },
  );

  test('LoadScript keeps logic; the slice entry seeds the prologue state', () {
    s.initEngine();
    s.agentProps('logic_game').set(symbolOfLua('Count'), 5);
    s.loadScript('next.lua');
    s.tick();
    expect(s.agentProps('logic_game').get(symbolOfLua('Count'))!.value, 5);
    s.seedSliceEntry(script: 'next.lua');
    s.tick();
    expect(
      s.agentProps('logic_game').get(symbolOfLua('bEnteredTheEnd'))!.value,
      true,
    );
    // Seeded values take the keys' own types, as Lua writes do.
    expect(
      s.agentProps('logic_game').get(symbolOfLua('logic_genderSFX'))!.value,
      isA<double>(),
    );
    s.runMain('''
      rec(GetPreferences()["Current SubProject"])
      local meta = BundleGetResource("saveslot1.bundle", "metadata_slot.prop")
      rec(PropertyGet(meta, "Player Choice"))
    ''');
    expect(out.skip(out.length - 2), ['Minecraft101', '4']);
  });

  // Episode M0 R8: a new game as the menu starts it (Menu_StartEpisode →
  // SubProject_StartEpisode → SubProject_Switch(set, "Episode - First
  // Script") → ResetGame): the menu's state only, then the set's first
  // script; nothing of the prologue's own state is seeded.
  test('bootEpisode: the menu\'s state, then ResetGame(first script)', () {
    fx.json(
      'json/prop/Minecraft101.prop.json',
      _set([], [_prop('Episode - First Script', 'String', 'next')]),
    );
    s.bootEpisode('Minecraft101');
    s.tick();
    expect(out.last, startsWith('next'));
    expect(
      s.agentProps('logic_game').get(symbolOfLua('bEnteredTheEnd'))?.value,
      isNot(true),
    );
    s.runMain('''
      rec(GetPreferences()["Current SubProject"])
      local meta = BundleGetResource("saveslot1.bundle", "metadata_slot.prop")
      rec(PropertyGet(meta, "Player Choice"))
    ''');
    expect(out.skip(out.length - 2), ['Minecraft101', '4']);
  });

  // A debug start and a playthrough without a pick write no Player Choice
  // of their own, and PlayerChoice.lua takes Jesse's gender from the slot.
  for (final (layer, choice) in [('ep101_male', '4'), ('ep101_female', '1')]) {
    test('a new slot of $layer holds the first look of its Jesse', () {
      final root = Directory.systemTemp.createTempSync('boot_layer');
      addTearDown(() => root.deleteSync(recursive: true));
      Link('${root.path}/$layer').createSync(fx.path);
      final g =
          GameSession('${root.path}/$layer', log: (_) {}, time: () => 1000)
            ..bootDebugEntry('Minecraft101', 'next.lua', null)
            ..tick();
      expect(
        g.lua.sm.doString('''
          local meta = BundleGetResource("saveslot1.bundle", "metadata_slot.prop")
          return tostring(PropertyGet(meta, "Player Choice"))
        '''),
        [choice],
      );
    });
  }
}
