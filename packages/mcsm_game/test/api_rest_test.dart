import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) => fx.json('json/amap/_agents.amap.json', {
        'root': {
          r'$type': 'AgentMap',
          'maAgents': {
            r'$map': [
              [
                'Hero',
                {'mzName': 'Hero', 'mzActor': 'HERO'},
              ],
              [
                'Olivia',
                {'mzName': 'Olivia', 'mzActor': 'OLIVIA'},
              ],
            ],
          },
        },
      }),
    ),
  );
  tearDown(() => f.close());

  test(
    'the render-skip counter: RenderDelay and CameraActivate raise it; renders consume it',
    () {
      f.run('RenderDelay(2); rec(RenderIsRendering())');
      f.tick();
      f.run('rec(RenderIsRendering())');
      f.tick();
      f.run(
        'rec(RenderIsRendering()); CameraActivate(AgentFind("cam1")); rec(RenderIsRendering())',
      );
      f.tick();
      f.run('rec(RenderIsRendering())');
      expect(f.out, ['false', 'false', 'true', 'false', 'true']);
    },
  );

  test('the save-finished code runs at the outermost PostSave and stays', () {
    f.run('''
      SetSaveFinishedCallback("rec('saved')")
      SaveLoadPreSave(); SaveLoadPreSave(); SaveLoadPostSave(); rec("inner")
      SaveLoadPostSave()
      SaveLoadPreSave(); SaveLoadPostSave()
      SetSaveFinishedCallback(nil); SaveLoadPreSave(); SaveLoadPostSave()
    ''');
    expect(f.out, ['inner', 'saved', 'saved']);
  });

  test(
    'bundles: find-or-create by extension; SaveGameToBundle; event logs',
    () {
      f.run('''
      rec(Create("logical:<User>/slot.bundle"))
      local m = BundleCreateResource("slot", "meta.prop")
      rec(type(m), rawequal(m, BundleCreateResource("slot.bundle", "meta.prop")),
          BundleCreateResource("nope", "x.prop"), BundleCreateResource("slot", "x.weird"))
      rec(SaveGameToBundle("slot"), SaveGameToBundle("nope"))
      rec(EventLogActive("stats")); EventLogCreate("stats", {}, "x.estore", 10); rec(EventLogActive("stats"))
      rec(type(QueryEventLog("x", {})))
    ''');
      expect(f.out, [
        'true',
        'table true nil nil',
        'true false',
        'false',
        'true',
        'table',
      ]);
    },
  );

  test('symbols and types: CRCToSymbol, SymbolStringCompare, TypeName', () {
    f.run('''
      local s = CRCToSymbol("255")
      rec(s == CRCToSymbol(255), SymbolStringCompare(StringToSymbol("Abc"), "aBC"), SymbolStringCompare(s, "x"))
      rec(TypeName(nil), TypeName(1), TypeName("s"), TypeName({}), TypeName(AgentFind("Hero")),
          TypeName(ChorePlay("long")), TypeName(Vector()), TypeName())
    ''');
    expect(f.out, [
      'true true false',
      'nil number string table Agent PlaybackController userdata ',
    ]);
  });

  test('chore lengths', () {
    f.run('''
      rec(ChoreGetLength("long"), ChoreGetLength("nope"))
      local c = ChorePlay("long"); ControllerSetLength(c, 3); rec(ControllerGetLength(c))
      rec(ResourceGetName(ChoreGetMasterCut("long")), ResourceGetName(ChoreGetBaseChore("long")))
    ''');
    expect(f.out, ['10 0', '3', 'long.chore long.chore']);
  });

  test('pathing without walk boxes; the platform answers', () {
    f.run('''
      rec(PathAgentTo("Hero", Vector(1, 0, 0)), PathAgentIsPathing("Hero"))
      ThreadStart(function() PathAgentToAndWait("Hero", Vector(1, 0, 0)); rec("no wait") end)
      rec(PlatformIsConnectedToInternet(), IsEditorMode(), ResourceGetURLAsLocal("x"), SavePrefs(), Execute("open", "x"))
      rec(InputMapperIsActive("m")); InputMapperActivate("m"); rec(InputMapperIsActive("m"))
    ''');
    expect(f.out, [
      'nil false',
      'no wait',
      'false false nil true -1',
      'false',
      'true',
    ]);
  });

  test('screen positions project through the scene camera (WorldToScreen)', () {
    f.run('''
      local cam = AgentFind("cam1")
      PropertyCreate(AgentGetRuntimeProperties(cam), "Field of View", "float", 60)
      CameraPush(cam)
      rec(CameraGetFOV(cam), CameraGetFOV("Hero"))
      AgentSetPos("Other", Vector(0, 0, 5))
      local p = AgentGetScreenPos("Other"); rec(p.x, p.y, p.z, AgentIsOnScreen("Other"))
      AgentSetPos("Other", Vector(0, 0, -5)); rec(AgentIsOnScreen("Other"))
    ''');
    expect(f.out, ['60 0', '0.5 0.5 5 true', 'false']);
  });

  test(
    'ActorToAgent maps a landb speaker through the agent map, case-insensitively',
    () {
      f.run('rec(ActorToAgent("olivia"), ActorToAgent("NOBODY") == "")');
      expect(f.out, ['Olivia true']);
    },
  );
}
