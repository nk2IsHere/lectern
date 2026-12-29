import 'package:mcsm_game/mcsm_game.dart';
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

  test('a hold lasts n frames, and at least n/60 s at faster frame rates', () {
    // 120 frames a second: RenderDelay(4) holds 8 frames (4/60 s), as the
    // exe's four 60 Hz frames do (Ep105 amb_killZombieOlivia's cut gap).
    f.session.dt = 1 / 120;
    f.run('RenderDelay(4)');
    var held = 0;
    while (true) {
      f.tick();
      if (f.session.render.drawn) break;
      held++;
    }
    expect(held, 8);
    // At 60 (and fewer) frames a second the frame count alone decides.
    f.session.dt = 1 / 60;
    f.run('RenderDelay(4)');
    held = 0;
    while (true) {
      f.tick();
      if (f.session.render.drawn) break;
      held++;
    }
    expect(held, 4);
    f.session.dt = 1 / 20;
    f.run('RenderDelay(4)');
    held = 0;
    while (true) {
      f.tick();
      if (f.session.render.drawn) break;
      held++;
    }
    expect(held, 4);
  });

  group('quick cuts', () {
    /// The frames without a draw after a frame that holds for four.
    int held(void Function() tick) {
      var n = 0;
      f.run('RenderDelay(4)');
      while (true) {
        tick();
        if (f.session.render.drawn) return n;
        n++;
      }
    }

    test('a hold counts frames alone, and they follow at once', () {
      final s = f.session..dt = 1 / 120;
      var late = 0.0;
      s.render.lateSwitch = (_) => late;
      f.tick();
      expect(held(f.tick), 2);
      for (var i = 0; i < 64; i++) {
        f.tick();
      }
      // The player runs the hold in the frame of the cut.
      final cuts = QuickCuts(s)..budget = double.infinity;
      final from = s.clock;
      var between = 0;
      expect(
        held(() {
          s.tick(1 / 120);
          cuts.follow(() => between++);
        }),
        0,
      );
      expect(between, 2);
      expect(s.clock - from, closeTo(1 / 120 + 2 * RenderGate.quickStep, 1e-5));
      // The scripts see the average of the frames that show, and no cut in a
      // fast camera.
      expect(s.averageFrameTime, closeTo(1 / 120, 1e-9));
      // The next frames give the time back.
      final cut = s.clock;
      for (var i = 0; i < 8; i++) {
        s.tick(cuts.frame(1 / 120));
        expect(s.averageFrameTime, closeTo(1 / 120, 1e-9));
      }
      expect(s.clock - cut, closeTo(8 / 120 - 2 * RenderGate.quickStep, 1e-5));
      // A switch that comes late holds the frame until then.
      late = 0.03;
      f.tick();
      expect(
        held(() {
          s.tick(1 / 120);
          cuts.follow(() {});
          late = 0;
        }),
        inInclusiveRange(3, 4),
      );
    });

    test('a hold at a change of the scene lasts as in the game', () {
      final render = RenderGate()..lateSwitch = (_) => 0;
      render
        ..begun(1 / 120)
        ..ended(same: true)
        ..begun(1 / 120)
        ..hold(4);
      expect((render.quick, render.delay), (true, 2));
      render.ended(same: false);
      expect((render.quick, render.delay, render.hurries), (false, 4, false));
      expect(render.delayTime, closeTo(4 / 60, 1e-9));
    });

    test('a hold that no cut asks for lasts as in the game', () {
      final render = RenderGate()..lateSwitch = (_) => 0;
      render
        ..begun(1 / 120)
        ..ended(same: true)
        ..begun(1 / 120)
        ..hold(4)
        ..hold(3);
      expect((render.quick, render.delay), (false, 3));
      expect(render.delayTime, closeTo(3 / 60, 1e-9));
      // The cut's own hold comes after it.
      render.hold(4);
      expect((render.quick, render.delay), (false, 4));
    });

    test('a hold ends while chores go on to begin', () {
      final s = f.session..dt = 1 / 120;
      s.render.lateSwitch = (_) => 0.05;
      f.tick();
      expect(held(f.tick), inInclusiveRange(12, 15));
    });

    test('a script that holds on and on keeps the clock near the real one', () {
      final s = f.session..dt = 1 / 60;
      s.render.lateSwitch = (_) => 0;
      f.tick();
      final cuts = QuickCuts(s)..budget = double.infinity;
      final from = s.clock;
      for (var i = 1; i <= 40; i++) {
        f.run(
          'ThreadStart(function() '
          'for _ = 1, 20 do RenderDelay(1) Yield() end end)',
        );
        s.tick(cuts.frame(1 / 60));
        cuts.follow(() {});
        expect(s.clock - from - i / 60, inInclusiveRange(-1e-6, 0.0125));
      }
    });

    test('a hold without the option lasts its time', () {
      final s = f.session..dt = 1 / 120;
      final cuts = QuickCuts(s)..budget = double.infinity;
      f.tick();
      expect(
        held(() {
          s.tick(1 / 120);
          expect(cuts.follow(() => fail('no frame follows')), 0);
        }),
        8,
      );
    });
  });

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

  test('ControllerSetSoundVolume sets the controller\'s own volume '
      '(+0x50); its tree takes own × parent', () {
    f.run('local c = ChorePlay("long"); ControllerSetSoundVolume(c, 0.25)');
    final root = f.session.runtime.engine.playing.last.controller;
    expect(root.ownSoundVolume, 0.25);
    expect(root.children, isNotEmpty);
    expect(root.children.map((c) => c.soundVolume), everyElement(0.25));
    f.run('ControllerSetSoundVolume(ChorePlay("long"))');
    expect(f.session.runtime.engine.playing.last.controller.soundVolume, 0);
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

  test('cameraClipPlanes: the camera\'s Clip Plane keys, else module_camera\'s '
      '0.25/600 (Camera +0x174/+0x178)', () {
    final cam = f.session.scenes.findAgent('cam1')!;
    expect(cameraClipPlanes(f.session, cam), (near: 0.25, far: 600.0));
    f.run('''
      local p = AgentGetRuntimeProperties(AgentFind("cam1"))
      PropertyCreate(p, "Clip Plane - Far", "float", 750)
      PropertyCreate(p, "Clip Plane - Near", "float", 0.5)
    ''');
    expect(cameraClipPlanes(f.session, cam), (near: 0.5, far: 750.0));
  });

  test(
    'ActorToAgent maps a landb speaker through the agent map, case-insensitively',
    () {
      f.run('rec(ActorToAgent("olivia"), ActorToAgent("NOBODY") == "")');
      expect(f.out, ['Olivia true']);
    },
  );

  // DoString: the text compiled with itself as chunk name and run as a thread
  // at once; its returned values come back as strings; "FAILED" on a compile
  // error (see formats/telltale/engine-api/frame.md, "Script threads and
  // waits").
  test('DoString runs code now and returns its values as strings', () {
    f.run('''
      DoString("rec('ran')")
      rec(DoString("return 1, 'x'"))
      rec(DoString("this is not lua"))
    ''');
    expect(f.out, ['ran', '1 x', 'FAILED']);
  });

  // ScreenToViewport: pixel-truncated, identity without bars.
  test('ScreenToViewport truncates to render pixels', () {
    f.run(
      'local v = ScreenToViewport(Vector(0.5004, 0.25, 0)); rec(v.x, v.y, v.z)',
    );
    expect(f.out, ['0.5 0.25 0']);
  });
}
