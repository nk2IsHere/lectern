import 'package:test/test.dart';
import 'package:mcsm_game/mcsm_game.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  /// Rounds a Lua number to 3 places in the output.
  const r =
      'local function r(x) return math.floor(x * 1000 + 0.5) / 1000 end\n';

  test('world = parent ⊗ local; the scene data attaches Lamp to Hero', () {
    f.run('''$r
      local w = AgentGetWorldPos("Lamp")
      rec(r(w.x), r(w.y), r(w.z), AgentGetName(AgentGetParent("Lamp")))
      AgentSetRot("Hero", Vector(0, 90, 0))
      AgentSetPos("Lamp", Vector(0, 0, 1))
      w = AgentGetWorldPos("Lamp"); rec(r(w.x), r(w.y), r(w.z))
      local l = AgentGetPos("Lamp"); rec(r(l.x), r(l.z))
    ''');
    expect(f.out, ['1 2 3 Hero', '2 2 3', '0 1']);
  });

  test('rotation getters and setters, local and world, in degrees', () {
    f.run('''$r
      AgentSetRot("Hero", Vector(0, 30, 0))
      local e = AgentGetRot("Hero"); rec(r(e.y))
      AgentSetWorldRot("Lamp", Vector(0, 90, 0))
      rec(r(AgentGetRot("Lamp").y), r(AgentGetWorldRot("Lamp").y))
      local q = AgentGetQuat("Hero"); rec(type(q), math.floor(q.w * 1000 + 0.5))
      AgentIncYRot("Hero", 60); rec(r(AgentGetRot("Hero").y))
    ''');
    expect(f.out, ['30', '60 90', 'table 966', '90']);
  });

  test(
    'forward and right default to the local rotation; world with a true second argument',
    () {
      f.run('''$r
      AgentSetRot("Hero", Vector(0, 90, 0))
      local fw = AgentGetForwardVec("Lamp"); rec(r(fw.x), r(fw.z))
      fw = AgentGetForwardVec("Lamp", true); rec(r(fw.x), r(fw.z))
      local rt = AgentGetRightVec("Hero"); rec(r(rt.x), r(rt.z))
    ''');
      expect(f.out, ['0 1', '1 0', '0 1']);
    },
  );

  test('local/world conversions and the angles to a target', () {
    f.run('''$r
      local p = AgentLocalToWorld("Hero", Vector(0, 0, 1)); rec(r(p.x), r(p.y), r(p.z))
      local l = AgentWorldToLocal("Hero", Vector(1, 2, 4)); rec(r(l.z))
      local yaw, pitch = AgentGetAnglesTo("Hero", Vector(2, 2, 3)); rec(r(yaw), r(pitch))
      rec(AgentGetAnglesTo("Nope", Vector(0, 0, 0)))
    ''');
    expect(f.out, ['1 2 4', '1', '90 0', '0 0']);
  });

  test('a skeletal agent lists itself as its bone nodes\' owner (they hang '
      'under its node; REPORT-sp4f-montage: QuickTimeEvent_UI ipairs it)', () {
    f.run('''
      local kids = AgentGetChildren("Runner")
      rec(type(kids), #kids >= 1, AgentGetName(kids[1]))
      AgentAttach("Other", "Runner")
      kids = AgentGetChildren("Runner")
      rec(AgentGetName(kids[1]), AgentGetName(kids[#kids]))
    ''');
    expect(f.out, ['table true Runner', 'Other Runner']);
  });

  test(
    'attach and detach go through the runtime Location Info; children are newest-first',
    () {
      f.run('''$r
      AgentAttach("Other", "Hero")
      AgentAttach("Widget", "Hero")
      local kids = AgentGetChildren("Hero")
      rec(#kids, AgentGetName(kids[1]), AgentGetName(kids[2]), AgentGetName(kids[3]))
      local li = AgentGetRuntimeProperties("Other")["Scene: Location Info"]
      rec(type(li), AgentGetName(AgentGetParent("Other")))
      local w = AgentGetWorldPos("Other"); rec(r(w.x), r(w.y), r(w.z))
      AgentDetach("Other")
      rec(AgentGetParent("Other"), AgentGetChildren("Other"))
    ''');
      // Widget's scene isn't active: no agent, no attach.
      expect(f.out, ['2 Other Lamp ', 'table Hero', '0 0 0', 'nil nil']);
    },
  );

  // AgentRotateToLocal (0x7874b0): conj(worldQuat)·v; nil without an agent.
  test('AgentRotateToLocal rotates a world vector into the agent frame', () {
    f.run('''
      AgentSetRot("Hero", Vector(0, 90, 0))
      local w = AgentLocalToWorld("Hero", Vector(1, 0, 0)) - AgentGetWorldPos("Hero")
      local v = AgentRotateToLocal("Hero", w)
      rec(math.floor(v.x * 1000 + 0.5), math.floor(v.y * 1000 + 0.5), math.floor(v.z * 1000 + 0.5),
          AgentRotateToLocal("Nope", Vector(1, 0, 0)))
    ''');
    expect(f.out, ['1000 0 0 nil']);
  });

  // 0x77f1e0: a table for any agent (empty without attachments: menu
  // widgets ipairs it unguarded); nil only without an agent.
  test(
    'AgentGetAttachments: an empty table without attachments, nil without an agent',
    () {
      f.run('''
      local t = AgentGetAttachments("Other")
      rec(type(t), #t, AgentGetAttachments("Nobody"))
      AgentAttach("Other", "Hero")
      rec(AgentGetName(AgentGetAttachments("Hero")[1]))
    ''');
      expect(f.out, ['table 0 nil', 'Other']);
    },
  );

  test(
    'a Location Info written into the runtime props re-parents the agent at the flush (0x4ebfa0)',
    () {
      // As a clip's persistent Location Info track writes it (the dragon
      // costume's attach to Reuben).
      f.session.runtime.agentRuntimeSet('Other').setLocal(
        symbolOfLua('Scene: Location Info'),
        'LocationInfo',
        {
          r'\$type': 'LocationInfo',
          'mAttachmentAgent': 'Hero',
          'mAttachmentNode': {r'\$sym': '0000000000000000'},
          'mInitialLocalTransform': {
            r'\$type': 'Transform',
            'mRot': [0.0, 0.0, 0.0, 1.0],
            'mTrans': [0.0, 1.0, 0.0],
          },
        },
      );
      f.tick();
      f.run('''$r
      rec(AgentGetName(AgentGetParent("Other")))
      local w = AgentGetWorldPos("Other"); rec(r(w.x), r(w.y), r(w.z))
    ''');
      expect(f.out, ['Hero', '1 3 3']);
    },
  );

  test('a move after AgentAttach survives the next flush', () {
    f.run('''$r
      AgentAttach("Other", "Hero")
      AgentSetPos("Other", Vector(5, 0, 0))
    ''');
    f.tick();
    f.run('''$r
      local l = AgentGetPos("Other"); rec(r(l.x), r(l.y), r(l.z))
    ''');
    expect(f.out, ['5 0 0']);
  });
}
