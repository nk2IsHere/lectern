import 'package:mcsm_chore/mcsm_chore.dart' show TypeCrc;
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/floor.dart';
import 'support/session_fixture.dart';

/// `r(x)` is x in thousandths, rounded (the VM's numbers are float32);
/// `fwd(a)` and `pos(a)` record the forward vector and the local position.
const _helpers = '''
local function r(x) return math.floor(x * 1000 + 0.5) end
local function fwd(a) local v = AgentGetForwardVec(a); rec(r(v.x), r(v.y), r(v.z)) end
local function pos(a) local v = AgentGetPos(a); rec(r(v.x), r(v.y), r(v.z)) end
''';

Map<String, Object?> _trs(
  List<double> t, [
  List<double> q = const [0, 0, 0, 1],
]) => {r'$type': 'Transform', 'mRot': q, 'mTrans': t};

void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) {
        fx.json('json/wbox/t.wbox.json', {'root': floor()});
        // A file whose master cut (an embedded 0x4000 resource) nests the
        // chore `inner` (agent Hero).
        final inner = chore(
          'inner.chore',
          1,
          [resource(resLength: 1)],
          [
            ('Hero', [0]),
          ],
        );
        fx.chore('inner.chore', inner);
        Map<String, Object?> nest() => resource(
          resName: hex64(symbolOfLua('inner.chore')),
          file: 'inner.chore',
          typeCrc: TypeCrc.chore,
          resLength: 1,
        );
        fx.chore(
          'cut.chore',
          chore(
            'cut.chore',
            2,
            [
              nest(),
              resource(
                resName: '3333333333333333',
                typeCrc: TypeCrc.chore,
                resLength: 3,
                flags: 0x4000,
                embedded: true,
                embeddedChore: chore(
                  '(Master) cut.chore',
                  3,
                  [nest()],
                  [
                    ('Hero', [0]),
                    ('Other', <int>[]),
                  ],
                ),
              ),
            ],
            [
              ('Hero', [0]),
            ],
          ),
        );
        fx.chore(
          'block.chore',
          chore(
            'block.chore',
            2,
            [
              resource(
                resName: hex64(symbolOfLua('Hero blocking')),
                file: 'Hero blocking',
                agentResource: true,
                priority: 100,
                values: [
                  kv('float', 'Speed', [sample(0, 1.0, 1)]),
                  kv('Transform', 'absoluteNode', [
                    sample(0, _trs([1, 2, 3]), 2),
                    sample(1.5, _trs([4, 5, 6], [0, 1, 0, 0]), 1),
                  ]),
                  kv('Transform', 'otherNode', [
                    sample(0.5, _trs([7, 8, 9]), 2),
                  ], flags: 0x4080000),
                ],
              ),
            ],
            [
              ('Hero', [0]),
              ('Other', <int>[]),
            ],
          ),
        );
      },
    ),
  );
  tearDown(() => f.close());

  void run(String code) => f.run(_helpers + code);

  group('facing and turning', () {
    test('AgentFacePos is a full look (pitch included); its own position '
        'gives the identity', () {
      run('''
        AgentFacePos("Hero", Vector(2, 2, 3)); fwd("Hero")
        AgentFacePos("Hero", Vector(1, 3, 4)); fwd("Hero")
        AgentSetRot("Hero", Vector(0, 45, 0)); AgentFacePos("Hero", Vector(1, 2, 3)); fwd("Hero")
        AgentFacePos("Nope", Vector(0, 0, 0))
      ''');
      expect(f.out, ['1000 0 0', '0 707 707', '0 0 1000']);
    });

    test('AgentFacePos works in the parent frame', () {
      run('''
        AgentSetRot("Hero", Vector(0, 90, 0))
        AgentAttach("Other", "Hero"); AgentSetPos("Other", Vector(0, 0, 0))
        AgentFacePos("Other", Vector(1, 2, 10))
        fwd("Other")
        local w = AgentGetWorldRot("Other"); rec(r(w.y))
      ''');
      // World +z from Hero's +90° frame is local −x; the world heading is 0.
      expect(f.out, ['-1000 0 0', '0']);
    });

    test('PathAgentFaceAgent looks level in the agent\'s own plane', () {
      run('''
        PathAgentFaceAgent("Hero", "Other"); fwd("Hero")
        PathAgentFaceAgent("Hero", "Nope"); fwd("Hero")
      ''');
      // Other at (0,0,0) from Hero at (1,2,3): (-1,-2,-3), y dropped.
      expect(f.out, ['-316 0 -949', '-316 0 -949']);
    });

    test('AgentTurnTowards turns at most deg·dt per call, then snaps and '
        'returns true', () {
      f.session.tick(0.1);
      run('''
        rec(AgentTurnTowards("Hero", 90, Vector(2, 2, 3))); fwd("Hero")
        rec(AgentTurnTowards("Hero", 90, Vector(0, 2, 3))); fwd("Hero")
        rec(AgentTurnTowards("Hero", 1000, Vector(2, 2, 3))); fwd("Hero")
        rec(AgentTurnTowards("Nope", 90, Vector(2, 2, 3)))
      ''');
      expect(f.out, [
        'false',
        '156 0 988', // 9°
        'false',
        '0 0 1000', // back 9° toward −x
        'true',
        '1000 0 0',
        'false',
      ]);
    });
  });

  group('physics movers', () {
    test('ByTime moves linearly and stops one step short of the target', () {
      run(
        'PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 0.25, true, false)',
      );
      for (var i = 0; i < 4; i++) {
        f.session.tick(0.1);
        run('pos("Hero")');
      }
      // 0.1 s → 0.8 m, 0.2 s → 1.6 m; at 0.3 s ≥ 0.25 s it is done without a
      // last write.
      expect(f.out, [
        '1000 2000 3800',
        '1000 2000 4600',
        '1000 2000 4600',
        '1000 2000 4600',
      ]);
    });

    test('a finished mover in the moving list fires once and leaves; one '
        'outside it fires every update', () {
      run('''
        function Done(name) rec("done " .. name); Yield(); rec("after") end
        PhysicsSetDoneMovingCallback("Done")
        PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 0.15, true, false)
      ''');
      for (var i = 0; i < 3; i++) {
        f.session.tick(0.1);
      }
      // 0.1 s: moving; 0.2 s: done → Done (yields), then the sweep takes
      // the mover; 0.3 s: the first resumes. The firing stop finds no entry.
      run('PhysicsStopMovingAgent("Hero", true)');
      expect(f.out, ['done Hero', 'after']);
      f.out.clear();
      // Other's entry goes with Hero's stop: its mover outside the list
      // runs to its end and stays, firing every update.
      run('''
        PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 9), 1, true, false)
        PhysicsMoveAgentToByTime("Other", Vector(0, 0, 1), 0.15, true, false)
        PhysicsStopMovingAgent("Hero")
      ''');
      for (var i = 0; i < 4; i++) {
        f.session.tick(0.1);
      }
      expect(f.out, [
        'done Other',
        'after',
        'done Other',
        'after',
        'done Other',
      ]);
    });

    test('PhysicsMoveAgent replaces the move; zero velocity holds the agent '
        'where it is', () {
      run(
        'PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 0.25, true, false)',
      );
      f.session.tick(0.1);
      // The magma cube's death: a "stopped" mover with no velocity.
      run(
        'PhysicsMoveAgent("Hero", Vector(0, 0, 0), Vector(0, 0, 0), true, nil, nil)',
      );
      for (var i = 0; i < 3; i++) {
        f.session.tick(0.1);
        run('pos("Hero")');
      }
      run(
        'PhysicsMoveAgent("Hero", Vector(0, 0, 1), Vector(0, 0, 0), true, "time", 0.15)',
      );
      for (var i = 0; i < 2; i++) {
        f.session.tick(0.1);
        run('pos("Hero")');
      }
      expect(f.out, [
        '1000 2000 3800',
        '1000 2000 3800',
        '1000 2000 3800',
        '1000 2000 3900',
        '1000 2000 3900',
      ]);
    });

    test('gravity makes a ballistic arc (v.y = Δy/T + 4.9·T)', () {
      run(
        'PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 0.25, true, true)',
      );
      f.session.tick(0.1);
      run('pos("Hero")');
      // y = 2 + 1.225·0.1 − 4.9·0.01
      expect(f.out, ['1000 2074 3800']);
    });

    test('BySpeed takes |Δ|/speed; a zero distance leaves a move running', () {
      run('PhysicsMoveAgentToBySpeed("Hero", Vector(1, 2, 5), 4, true, false)');
      f.session.tick(0.1);
      run(
        'pos("Hero"); PhysicsMoveAgentToBySpeed("Hero", AgentGetPos("Hero"), 4, true, false)',
      );
      f.session.tick(0.1);
      run('pos("Hero")');
      expect(f.out, ['1000 2000 3400', '1000 2000 3800']);
    });

    test('Stop, a ByTime to the current position, and applyToNode false', () {
      run('PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 1, true, false)');
      f.session.tick(0.1);
      run('PhysicsStopMovingAgent("Hero")');
      f.session.tick(0.1);
      run('''
        pos("Hero")
        PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 1, true, false)
      ''');
      f.session.tick(0.1);
      run(
        'PhysicsMoveAgentToByTime("Hero", AgentGetPos("Hero"), 1, true, false)',
      );
      f.session.tick(0.1);
      run('''
        pos("Hero")
        PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 9), 1, false, false)
      ''');
      f.session.tick(0.1);
      run('pos("Hero")');
      expect(f.out, ['1000 2000 3200', '1000 2000 3380', '1000 2000 3380']);
      expect(f.session.periodics, hasLength(1));
    });

    test('a stop that destroys a mover takes the next agent out of the '
        'moving list too: that one runs on, also after a new MoveTo', () {
      run('''
        PhysicsMoveAgentToBySpeed("Hero", Vector(1, 2, 13), 1, true, false)
        PhysicsMoveAgentToBySpeed("Other", Vector(0, 0, 10), 1, true, false)
      ''');
      f.session.tick(0.1);
      run('PhysicsStopMovingAgent("Hero"); PhysicsStopMovingAgent("Other")');
      f.session.tick(0.1);
      run('''
        pos("Hero"); pos("Other")
        PhysicsMoveAgentToBySpeed("Other", Vector(0, 0, 10), 1, true, false)
      ''');
      f.session.tick(0.1);
      run('PhysicsStopMovingAgent("Other")');
      f.session.tick(0.1);
      run('pos("Other")');
      // Minecraft2.exe's leaps stopped one and two ThreadStarts down, in
      // that order: the first stops, the second runs to its end
      // (formats/telltale/engine-api/combat.md, "The moving list and
      // StopMovingAgent").
      expect(f.out, ['1000 2000 3100', '0 0 200', '0 0 400']);
    });

    test('the elapsed time follows the scene time scale; a destroyed agent '
        'leaves the list', () {
      run('''
        SceneSetTimeScale("a", 0)
        PhysicsMoveAgentToByTime("Hero", Vector(1, 2, 5), 1, true, false)
      ''');
      f.session.tick(0.1);
      f.session.tick(0.1);
      run('pos("Hero"); AgentDestroy("Hero")');
      f.session.tick(0.1);
      f.session.tick(0.1);
      expect(f.out, ['1000 2000 3000']);
      expect(f.session.periodics, isEmpty);
    });
  });

  test('ControllerFadeIn restarts the contribution at 0 and fades back to '
      'it; t ≤ 0 only plays', () {
    run('''
      c = ChorePlay("long")
      ControllerSetContribution(c, 0.5)
      ControllerFadeIn(c, 0.3)
      rec(ControllerGetContribution(c))
    ''');
    f.session.tick(0.1);
    f.session.tick(0.1);
    run('rec(r(ControllerGetContribution(c)))');
    f.tick(10);
    run('''
      rec(r(ControllerGetContribution(c)))
      ControllerStop(c); rec(ControllerIsPlaying(c))
      ControllerFadeIn(c, 0); rec(ControllerIsPlaying(c), r(ControllerGetContribution(c)))
    ''');
    // The fresh update clears, the next fades 0.1 of 0.3 s.
    expect(f.out, ['0', '167', '500', 'false', 'true 500']);
  });

  test('AgentIsUnderCursor hit-tests the agent at the cursor pixel', () {
    run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
      CursorSetPos(Vector(0.5, 0.5, 0))
      rec(AgentIsUnderCursor("Other"), AgentIsUnderCursor("Hero"), AgentIsUnderCursor("Nope"))
      AgentHide("Other", true); rec(AgentIsUnderCursor("Other"))
      CursorSetPos(Vector(0.02, 0.02, 0)); rec(AgentIsUnderCursor("Other"))
    ''');
    expect(f.out, ['true false false', 'true', 'false']);
  });

  test('ChoreGetBlockingKeysTable: 9 numbers a key, one table per kind-4 '
      'Transform, indices shared', () {
    run('''
      local a, b, c = ChoreGetBlockingKeysTable("block", "hero")
      local s = {}
      for i = 1, 18 do s[#s + 1] = r(a[i]) end
      rec(table.concat(s, " "))
      rec(a[19], b[1], b[19], b[20], b[27], b[28], c)
      rec(ChoreGetBlockingKeysTable("block", "Other"), ChoreGetBlockingKeysTable("block", "Nope"))
      rec(ChoreGetBlockingKeysTable("nope", "Hero"))
    ''');
    expect(f.out, [
      '0 2000 1000 2000 3000 0 0 0 1000 1500 1000 4000 5000 6000 0 1000 0 0',
      'nil nil 0.5 2 1 nil nil',
      'nil nil',
      'nil',
    ]);
  });

  // The chore's own controller, once per chore agent (Chore::Play's
  // AddAnimation) [ORACLE harness].
  test('AgentGetControllers lists the playing chores the agent is in', () {
    run('''
      rec(#AgentGetControllers("Hero"))
      local c = ChorePlay("long")
      local t = AgentGetControllers("Hero")
      rec(#t, t[1] == c)
      rec(#AgentGetControllers("Other"), #AgentGetControllers("Nope"))
    ''');
    expect(f.out, ['0', '1 true', '0 0']);
  });

  // Only root controllers: a nested chore's controller isn't in its agents'
  // managers [ORACLE ep106 swamp freerun].
  test('AgentGetControllers leaves nested chores out', () {
    run('''
      local c = ChorePlay("cut")
      local t = AgentGetControllers("Hero")
      rec(#t, t[1] == c, #AgentGetControllers("Other"))
    ''');
    expect(f.out, ['1 true 1']);
  });

  // ControllerGetChore answers the master cut the file plays: unnamed, its
  // base the file, its length and agents its own [ORACLE harness].
  test('ControllerGetChore answers the master cut', () {
    run('''
      local c = ChorePlay("cut")
      local m = ControllerGetChore(c)
      rec(ResourceGetName(m), ResourceGetName(ChoreGetBaseChore(m)))
      rec(m == ChoreGetMasterCut("cut.chore"), ChoreGetMasterCut(m) == m)
      rec(ChoreGetLength(m), ChoreGetLength("cut.chore"), #ChoreGetAgents(m))
      local c2 = ChorePlay(m)
      rec(ControllerGetChore(c2) == m, ControllerGetLength(c2))
      local d = ControllerGetChore(ChorePlay("inner"))
      rec(ResourceGetName(d), ChoreGetBaseChore(d) == d)
    ''');
    expect(f.out, [
      'nil cut.chore',
      'true true',
      '3 2 1', // ChoreGetAgents is 0-based: # leaves [0] out
      'true 3',
      'inner.chore true',
    ]);
  });

  test('WalkBoxesGetClickPos casts the cursor ray onto the walk boxes', () {
    run('''
      SceneSetWalkBoxes("a", "t.wbox")
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("cam1", Vector(1, 0.2, -1))
      CursorSetPos(Vector(0.5, 0.661, 0))
      local function show(p) if p then rec(r(p.x), r(p.y), r(p.z)) else rec(p) end end
      show(WalkBoxesGetClickPos(nil, "a"))
      show(WalkBoxesGetClickPos("t.wbox"))
      show(WalkBoxesGetClickPos())
      show(WalkBoxesGetClickPos(nil, "b"))
    ''');
    // Pixel row 713 of 1080: slope 173/1303.68 from y 0.2 at z −1 → z ≈ 0.507.
    expect(f.out, ['1000 0 507', '1000 0 507', '1000 0 507', 'nil']);
  });

  test('CameraGetWorldPosFromLogicalScreenPos places the point at the depth, '
      'at least the near clip', () {
    run('''
      PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      local p = CameraGetWorldPosFromLogicalScreenPos("cam1", Vector(0.5, 0.5, 0), 5); rec(r(p.x), r(p.y), r(p.z))
      p = CameraGetWorldPosFromLogicalScreenPos("cam1", Vector(0.25, 0.5, 0), 5); rec(r(p.x), r(p.y), r(p.z))
      PropertyCreate(AgentGetRuntimeProperties("cam1"), "Clip Plane - Near", "float", 10)
      p = CameraGetWorldPosFromLogicalScreenPos("cam1", Vector(0.5, 0.5, 0), 5); rec(r(p.x), r(p.y), r(p.z))
      p = CameraGetWorldPosFromLogicalScreenPos("Hero", Vector(0.5, 0.5, 0), 5); rec(r(p.x), r(p.y), r(p.z))
    ''');
    expect(f.out, ['0 0 5000', '1841 0 5000', '0 0 10000', '0 0 0']);
  });
}
