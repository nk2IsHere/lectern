import 'dart:io';

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:test/test.dart';

void main() {
  late SliceFixture fx;
  late GameSession s;
  late List<String> out;

  setUp(() {
    fx = SliceFixture();
    fx.json('manifest.json', {
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0},
        {'name': 'b.scene', 'renderPriority': -5},
      ],
      'agents': [
        {'name': 'a.scene', 'kind': 'scene', 'skeleton': null},
        {'name': 'Hero', 'kind': 'other', 'skeleton': null},
        {
          'name': 'b.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'b.scene',
        },
        {
          'name': 'Widget',
          'kind': 'other',
          'skeleton': null,
          'scene': 'b.scene',
        },
      ],
    });
    for (final (n, src) in [
      ('_engine.lua', 'ENGINE = 1'),
      ('_system.lua', 'SYSTEM = (ENGINE or 0) + 1'),
      ('next.lua', 'rec("next", ENGINE, SYSTEM, loaded, before)'),
    ]) {
      File('${fx.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(src);
    }
    out = [];
    s = GameSession(
      fx.path,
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

  void process() => s.scenes.process(s.dt);

  test(
    'SceneOpen runs the scene function at the next process, after agent setup',
    () {
      s.runMain('''
      EngineAddOnAgentSetupCallback(function(a) rec("setup", AgentGetName(a)) end)
      function Fa() rec("Fa", SceneIsActive("a")) end
      SceneOpen("a", "Fa")
      rec("queued", SceneIsActive("a"))
    ''');
      expect(out, ['queued false']);
      process();
      expect(out, ['queued false', 'setup a.scene', 'setup Hero', 'Fa true']);
    },
  );

  test('a SceneOpen of a scene the slice lacks ends the slice (after the '
      'close-all); a SceneAdd of one warns', () {
    s.runMain('SceneOpen("a", "Fa")');
    process();
    s.runMain('SceneAdd("ui_missing")');
    process();
    expect(s.sliceEnded, isNull);
    expect(
      s.runtime.log.lines
          .where((l) => l['type'] == 'warning')
          .map((l) => l['what']),
      contains(contains('ui_missing.scene')),
    );
    s.runMain('SceneOpen("adv_forestStage", "ForestStage")');
    process();
    expect(s.sliceEnded, 'adv_forestStage.scene');
    expect(s.scenes.active, isEmpty);
    expect(
      s.runtime.log.lines
          .where((l) => l['type'] == 'slice_end')
          .single['scene'],
      'adv_forestStage.scene',
    );
  });

  test("a SceneOpen issued in the open's first segment is dropped", () {
    s.runMain('''
      function Fa() SceneOpen("b", "Fb"); rec("Fa") end
      function Fb() rec("Fb") end
      SceneOpen("a", "Fa")
    ''');
    process();
    process();
    expect(out, ['Fa']);
  });

  test(
    'adds queued during the add loop run in it; re-adding an active scene re-runs its code',
    () {
      s.runMain('''
      function Fb() rec("Fb"); SceneAdd("a", "Fa") end
      function Fa() rec("Fa") end
      SceneAdd("b", "Fb")
    ''');
      process();
      expect(out, ['Fb', 'Fa']);
      s.runMain('SceneAdd("b", "Fb")');
      process();
      expect(out, ['Fb', 'Fa', 'Fb', 'Fa']);
    },
  );

  test(
    'the bottom scene is the first visible in render-priority order; active names',
    () {
      s.runMain('SceneAdd("a"); SceneAdd("b")');
      process();
      s.runMain('''
      rec(ResourceGetName(SceneGetBottomScene()))
      SceneHide("b", true)
      rec(ResourceGetName(SceneGetBottomScene()), SceneIsHidden("b"))
      local n = SceneGetActiveSceneNames(true); rec(#n, n[1], n[2])
      local m = SceneGetActiveSceneNames(); rec(#m, m[1], m[2])
    ''');
      expect(out, [
        'b.scene',
        'a.scene true',
        '2 b.scene a.scene',
        '2 b.scene b.scene',
      ]);
    },
  );

  test('a scene whose scene agent starts hidden is hidden from its '
      'activation, so the bottom scene skips it (logic.scene in a recap)', () {
    final g = SliceFixture();
    addTearDown(g.close);
    g.json('manifest.json', {
      'scene': 'logic.scene',
      'scenes': [
        {'name': 'logic.scene', 'renderPriority': 0},
        {'name': 'copy.scene', 'renderPriority': 0},
      ],
      'agents': [
        {
          'name': 'logic.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'logic.scene',
          'startVisible': false,
        },
        {
          'name': 'copy.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'copy.scene',
        },
      ],
    });
    for (final (n, src) in [
      ('_engine.lua', 'ENGINE = 1'),
      ('_system.lua', 'SYSTEM = 1'),
    ]) {
      File('${g.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(src);
    }
    final out2 = <String>[];
    final s2 = GameSession(
      g.path,
      onNewLua: (lua) => lua.vm.globals.set(
        'rec',
        LuaNative((L) {
          final n = L.getTop();
          out2.add(
            [for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil'].join(' '),
          );
          return 0;
        }, 'rec'),
      ),
    );
    s2.runMain('SceneAdd("logic")');
    s2.scenes.process(s2.dt);
    s2.runMain('SceneAdd("copy")');
    s2.scenes.process(s2.dt);
    s2.runMain('''
      local n = SceneGetActiveSceneNames(true); rec(n[1], n[2])
      rec(SceneIsHidden("logic"), ResourceGetName(SceneGetBottomScene()))
      SceneHide("logic", false)
      rec(ResourceGetName(SceneGetBottomScene()))
    ''');
    expect(out2, ['logic.scene copy.scene', 'true copy.scene', 'logic.scene']);
  });

  test('opening a scene closes every scene and stops every dialog', () {
    s.runMain('SceneAdd("a"); SceneAdd("b")');
    process();
    final d = FlowDoc(
      dlog: 't.dlog',
      id: 1,
      version: 1,
      defaultFolder: 2,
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
            id: 10,
            name: FlowSym(symbolOfLua('go'), 'go'),
            next: const FlowLink(11, 1),
          ),
          prodReportProps: FlowPropertySet(),
        ),
        WaitNode(
          const NodeHeader(id: 11),
          conditions: const [
            TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1),
          ],
        ),
      ],
    );
    final id = s.dlg.run(d, DlgStart.parse('go')!);
    s.runMain('local hero = AgentFind("Hero"); keep = hero; SceneOpen("b")');
    process();
    expect(s.dlg.isRunning(id), isFalse);
    s.runMain(
      'rec(SceneIsActive("a"), SceneIsActive("b"), keep.__ScriptObject == nil, AgentFind("Hero"))',
    );
    expect(out, ['false true true nil']);
  });

  test(
    'LoadScript resets the VM at the next ScriptManager step and runs the script on main',
    () {
      s.runMain('''
      before = 1
      ThreadStart(function() Yield(); rec("old thread resumed") end)
      LoadScript("next")
      rec("caller continues")
    ''');
      expect(out, ['caller continues']);
      s.scriptManagerStep();
      expect(out, ['caller continues', 'next 1 2 false nil']);
      s.scriptManagerStep();
      expect(out, hasLength(2));
    },
  );

  // Episode M0 R5: ScenePreload (Preload.lua Preload_Scene) queues the
  // scene for the host to load ahead of its open.
  test('ScenePreload queues a slice scene once; an unknown one is ignored', () {
    s.runMain('''
      ScenePreload("b", 5, 1, false)
      ScenePreload("b.scene", 2, 1, false)
      ScenePreload("nope", 1, 1, false)
    ''');
    expect(s.preloadRequests, ['b.scene']);
  });

  // SoundStartMusicDriftForSceneChange flags the scene's music to drift; the
  // flag goes with the scene.
  test(
    'SoundStartMusicDriftForSceneChange flags the scene until it closes',
    () {
      s.runMain('SceneOpen("a")');
      process();
      s.runMain('SoundStartMusicDriftForSceneChange("a")');
      expect(s.musicDrift, {'a.scene'});
      s.runMain('SceneOpen("b")');
      process();
      expect(s.musicDrift, isEmpty);
    },
  );

  // Game.lua's EndScene passes the scene handle SceneFind returned.
  test('SoundStartMusicDriftForSceneChange takes a scene handle', () {
    s.runMain('SceneOpen("a")');
    process();
    s.runMain('SoundStartMusicDriftForSceneChange(SceneFind("a"))');
    expect(s.musicDrift, {'a.scene'});
  });

  // The player re-applies visibility for these (a Lua AgentHide reaches the
  // agent's set without a runtime property view).
  test('a visibility change is recorded for the player', () {
    s.runMain('SceneOpen("a")');
    process();
    s.visibilityChanged.clear();
    s.runMain('AgentHide("Hero", true)');
    s.flush();
    expect(s.visibilityChanged, contains('Hero'));
  });

  test('SceneFind gives a scene handle, active or not, or nil', () {
    s.runMain('''
      local h = SceneFind("b")
      rec(ResourceGetName(h), SceneIsActive(h), rawequal(h, SceneFind("b.scene")),
          select("#", SceneFind("nope")))
    ''');
    expect(out, ['b.scene false true 1']);
  });

  // Episode M0 (R2): an agent named in two scenes is two agents; after a
  // SceneOpen the new scene's agent reads its own scene keys, and each
  // keeps its runtime properties across scene changes.
  test('agents are (name, scene): SceneOpen of b reads b\'s Shared', () {
    final g = SliceFixture();
    g.json('manifest.json', {
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0, 'kind': '3d'},
        {'name': 'b.scene', 'renderPriority': 0, 'kind': '3d'},
      ],
      'agents': [
        {
          'name': 'a.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'a.scene',
        },
        {
          'name': 'Shared',
          'kind': 'other',
          'skeleton': null,
          'scene': 'a.scene',
          'keys': {'k': 1.0},
        },
        {
          'name': 'b.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'b.scene',
        },
        {
          'name': 'Shared',
          'kind': 'other',
          'skeleton': null,
          'scene': 'b.scene',
          'startVisible': false,
          'keys': {'k': 2.0},
        },
      ],
    });
    for (final (n, src) in [
      ('_engine.lua', 'ENGINE = 1'),
      ('_system.lua', 'SYSTEM = 1'),
    ]) {
      File('${g.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(src);
    }
    final out2 = <String>[];
    final s2 = GameSession(
      g.path,
      onNewLua: (lua) => lua.vm.globals.set(
        'rec',
        LuaNative((L) {
          final n = L.getTop();
          out2.add(
            [for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil'].join(' '),
          );
          return 0;
        }, 'rec'),
      ),
    );
    s2.runMain('SceneOpen("a")');
    s2.scenes.process(s2.dt);
    s2.runMain(
      'rec(AgentGetProperty("Shared", "k")); AgentSetProperty("Shared", "k", 5)',
    );
    final firstShared = s2.scenes.findAgent('Shared')!;
    final firstCallbacks = [...firstShared.keyCallbacks];
    expect(firstCallbacks, isNotEmpty);
    s2.runMain('SceneOpen("b")');
    s2.scenes.process(s2.dt);
    s2.runMain('rec(AgentGetProperty("Shared", "k"))');
    expect(s2.scenes.findAgent('Shared')!.data.scene, 'b.scene');
    // A destroyed agent's key callbacks leave its (persistent) sets.
    expect(firstShared.keyCallbacks, isEmpty);
    expect([
      for (final (crc, fn) in firstCallbacks)
        if (s2.propsOf(firstShared).hasKeyCallback(crc, fn)) crc,
    ], isEmpty);
    final aEntry = s2.slice.agent('Shared', scene: 'a.scene')!;
    expect(s2.scenes.isLive(aEntry), isFalse);
    expect(s2.scenes.isLive(s2.scenes.findAgent('Shared')!.data), isTrue);
    expect(s2.scenes.findAgent('Shared')!.hidden, isTrue);
    s2.runMain('SceneOpen("a")');
    s2.scenes.process(s2.dt);
    s2.runMain('rec(AgentGetProperty("Shared", "k"))');
    expect(out2, ['1', '2', '5']);
    g.close();
  });

  // Final review (M0a, item 2): two live agents of one name (two active
  // scenes) are two agents — each its own props, its own visibility.
  test('two live agents of one name keep their own props and visibility', () {
    final g = SliceFixture();
    g.json('manifest.json', {
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0, 'kind': '3d'},
        {'name': 'b.scene', 'renderPriority': 0, 'kind': '3d'},
      ],
      'agents': [
        for (final (sc, k) in [('a.scene', 1.0), ('b.scene', 2.0)]) ...[
          {'name': sc, 'kind': 'scene', 'skeleton': null, 'scene': sc},
          {
            'name': 'Twin',
            'kind': 'other',
            'skeleton': null,
            'scene': sc,
            'keys': {'k': k},
          },
        ],
      ],
    });
    for (final n in ['_engine.lua', '_system.lua']) {
      File('${g.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('X = 1');
    }
    final s2 = GameSession(g.path);
    s2.runMain('SceneOpen("a"); SceneAdd("b")');
    s2.scenes.process(s2.dt);
    s2.scenes.process(s2.dt);
    final twins = [
      for (final sc in s2.scenes.active)
        for (final a in sc.agents)
          if (a.name == 'Twin') a,
    ];
    expect(twins.map((a) => a.data.scene), ['a.scene', 'b.scene']);
    final k = symbolOfLua('k');
    expect([for (final a in twins) s2.propsOf(a).get(k)?.value], [1.0, 2.0]);
    s2.propsOf(twins[1]).set(symbolOfLua('Runtime: Visible'), false);
    s2.flush();
    expect([for (final a in twins) a.hidden], [false, true]);
    expect(twins.every((a) => s2.scenes.isLive(a.data)), isTrue);
    g.close();
  });
  // Two open scenes' same-named agents are written through their own
  // handles, as the exe's are: each scene's CameraLens.lua sets its own
  // camera's Field of View every frame [ORACLE2 ep201 new game].
  test('Lua writes a twin through its own handle', () {
    final g = SliceFixture();
    g.json('manifest.json', {
      'season': 's2',
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0, 'kind': '3d'},
        {'name': 'b.scene', 'renderPriority': 0, 'kind': '3d'},
      ],
      'agents': [
        for (final sc in ['a.scene', 'b.scene']) ...[
          {'name': sc, 'kind': 'scene', 'skeleton': null, 'scene': sc},
          {
            'name': 'Twin',
            'kind': 'other',
            'skeleton': null,
            'scene': sc,
            'keys': {'k': 1.0},
          },
        ],
      ],
    });
    for (final n in ['_engine.lua', '_system.lua']) {
      File('${g.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('X = 1');
    }
    final s2 = GameSession(g.path);
    s2.runMain('SceneOpen("a"); SceneAdd("b")');
    s2.scenes.process(s2.dt);
    s2.scenes.process(s2.dt);
    s2.runMain('''
      AgentSetProperty(AgentFindInScene("Twin", "a.scene"), "k", 54.5)
      AgentFindInScene("Twin", "b.scene").mProps["k"] = 50
    ''');
    s2.flush();
    final k = symbolOfLua('k');
    expect(
      [
        for (final sc in s2.scenes.active)
          for (final a in sc.agents)
            if (a.name == 'Twin') s2.propsOf(a).get(k)?.value,
      ],
      [54.5, 50.0],
    );
    g.close();
  });
  // BeaconTown is added while the treasure room is live, and both hold the
  // sky's agents: BeaconTown's own sky idle must outlive the treasure room.
  test("a scene's own chore survives its twin's scene closing", () {
    final g = SliceFixture();
    g.json('manifest.json', {
      'season': 's2',
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0, 'kind': '3d'},
        {'name': 'b.scene', 'renderPriority': 0, 'kind': '3d'},
      ],
      'agents': [
        for (final sc in ['a.scene', 'b.scene']) ...[
          {'name': sc, 'kind': 'scene', 'skeleton': null, 'scene': sc},
          {'name': 'Twin', 'kind': 'other', 'skeleton': null, 'scene': sc},
        ],
      ],
    });
    g.chore(
      'idle.chore',
      chore(
        'idle.chore',
        1,
        [
          resource(
            resName: '3333333333333333',
            agentResource: true,
            flags: 0x8,
            values: [
              kv('float', 'k', [sample(0, 2.0, 1)]),
            ],
          ),
        ],
        [
          ('Twin', [0]),
        ],
      ),
    );
    for (final n in ['_engine.lua', '_system.lua']) {
      File('${g.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('X = 1');
    }
    final s2 = GameSession(g.path);
    s2.runMain('SceneOpen("a"); SceneAdd("b")');
    s2.scenes.process(s2.dt);
    s2.scenes.process(s2.dt);
    final h = s2.runtime.playChore('idle.chore', loop: true, scene: 'b.scene');
    s2.runMain('SceneRemove("a")');
    s2.scenes.process(s2.dt);
    expect(s2.scenes.active.map((s) => s.name), isNot(contains('a.scene')));
    expect(h.controller.finished, isFalse);
    expect(s2.runtime.engine.playing.map((i) => i.controller), [h.controller]);
    g.close();
  });

  // Ep205's Control Center swap: Build.lua reloads the swapped-out scene's
  // free build a frame after Game_SwapScene's SceneRemoveAsync, and the exe
  // still finds its agents then.
  test('SceneRemoveAsync: the scene leaves at the next processing, its '
      'agents a frame later', () {
    final g = SliceFixture();
    g.json('manifest.json', {
      'season': 's2',
      'scene': 'a.scene',
      'scenes': [
        {'name': 'a.scene', 'renderPriority': 0, 'kind': '3d'},
        {'name': 'b.scene', 'renderPriority': 0, 'kind': '3d'},
      ],
      'agents': [
        {'name': 'a.scene', 'kind': 'scene', 'skeleton': null},
        {'name': 'Build', 'kind': 'other', 'skeleton': null},
        {
          'name': 'b.scene',
          'kind': 'scene',
          'skeleton': null,
          'scene': 'b.scene',
        },
      ],
    });
    g.json('json/prop/module_block.prop.json', {
      'root': {'flags': 0, 'parents': [], 'props': []},
    });
    for (final n in ['_engine.lua', '_system.lua']) {
      File('${g.path}/scripts/$n')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('X = 1');
    }
    final s2 = GameSession(g.path);
    s2.runMain('SceneOpen("a"); SceneAdd("b")');
    s2.scenes.process(s2.dt);
    s2.scenes.process(s2.dt);
    String ask() => s2.lua.sm
        .doString(
          'return tostring(SceneIsActive("a")) .. " " .. '
          'tostring(AgentExists("Build"))',
        )
        .join();
    s2.runMain('SceneRemoveAsync("a")');
    expect(ask(), 'true true');
    s2.scenes.process(s2.dt);
    expect(ask(), 'false true');
    // An agent made in the scene meanwhile lives with it, under no name.
    expect(
      s2.lua.sm
          .doString(
            'local n = AgentCreate("Block", "module_block.prop", nil, nil, '
            '"a.scene", false) return tostring(n ~= nil) .. " " .. '
            'tostring(AgentExists("Block"))',
          )
          .join(),
      'true false',
    );
    s2.scenes.process(s2.dt);
    expect(ask(), 'false false');
    expect(s2.scenes.scene('a')!.agents, isEmpty);
    g.close();
  });
}
