import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  late SliceFixture fx;
  late GameSession s;
  late List<String> out;
  final visible = symbolOfLua('Runtime: Visible');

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
          'name': 'Hero',
          'kind': 'other',
          'skeleton': null,
          'localKeys': {
            hex64(visible): {'type': 'bool', 'value': true},
          },
        },
      ],
    });
    fx.chore(
      'hide.chore',
      chore(
        'hide.chore',
        0.1,
        [
          resource(
            resName: '3333333333333333',
            agentResource: true,
            flags: 0x8,
            priority: 100000,
            values: [
              kv('bool', 'Runtime: Visible', [sample(0, false, 1)]),
            ],
          ),
        ],
        [
          ('Hero', [0]),
        ],
      ),
    );
    out = [];
    s = GameSession(
      fx.path,
      onNewLua: (lua) {
        lua.vm.globals
          ..set(
            'rec',
            LuaNative((L) {
              final n = L.getTop();
              out.add(
                [
                  for (var i = 1; i <= n; i++) L.toLString(i) ?? 'nil',
                ].join(' '),
              );
              return 0;
            }, 'rec'),
          )
          ..set(
            'PHASE',
            LuaNative((L) {
              L.push(s.phase);
              return 1;
            }, 'PHASE'),
          )
          // ChorePlayAndWait's wait, as a test native (the binding is 4d's
          // chore API).
          ..set(
            'PLAYWAIT',
            LuaNative((L) {
              final c = s.runtime.playChore(L.arg(1) as String).controller;
              return lua.sm.yieldOn(L, ScriptThread.controllerWait, (t) {
                c.onEnded.add(
                  () => lua.sm.release(t, ScriptThread.controllerWait),
                );
              });
            }, 'PLAYWAIT'),
          );
      },
    );
    s.onPhase = (p) => out.add('[$p]');
    s.runMain('SceneOpen("a")');
    s.tick();
    out.clear();
  });
  tearDown(() => fx.close());

  List<String> between(String a, String b) {
    final i = out.indexOf('[$a]'), j = out.indexOf('[$b]');
    expect(i, greaterThanOrEqualTo(0), reason: '$a not reached');
    expect(j, greaterThan(i), reason: '$b not after $a');
    return out.sublist(i + 1, j);
  }

  test('the frame runs its steps in the exe order', () {
    s.tick();
    expect(out.where((l) => l.startsWith('[')), [
      '[controllers]',
      '[flush1]',
      '[input]',
      '[flush2]',
      '[scenes]',
      '[agentSetup]',
      '[saveLoad]',
      '[scripts]',
      '[flush3]',
      '[flush4]',
      '[chores]',
      '[apply]',
      '[flush5]',
      '[navcams]',
      // Mover::UpdateAll between NavCam::UpdateAll and the triggers (see
      // formats/telltale/engine-api/frame.md, "The frame").
      '[movers]',
      '[triggers]',
      '[periodics]',
      '[postUpdate]',
      '[flush6]',
      '[render]',
    ]);
  });

  test("a key callback a thread's write dirties runs at flush #3", () {
    s.agentProps('Hero').addKeyCallback(visible, (PropSet set, int key) {
      out.add('cb ${set.get(key)!.value}');
    });
    s.runMain('''
      ThreadStart(function()
        Yield()
        AgentFind("Hero").mProps["Runtime: Visible"] = false
      end)
    ''');
    s.tick();
    expect(between('flush3', 'flush4'), ['cb false']);
  });

  test(
    "a chore-written key's callback runs at flush #5, before the dialogs",
    () {
      s.agentProps('Hero').addKeyCallback(visible, (PropSet set, int key) {
        out.add('cb ${set.get(key)!.value}');
      });
      s.runtime.playChore('hide.chore');
      s.tick();
      expect(between('flush5', 'navcams'), ['cb false']);
    },
  );

  test(
    'a ChorePlayAndWait thread resumes in the controllers step after the end',
    () {
      s.runMain('''
      ThreadStart(function() PLAYWAIT("hide.chore"); rec("resumed", PHASE()) end)
    ''');
      for (var i = 0; i < 10 && !out.any((l) => l.startsWith('resumed')); i++) {
        s.tick();
      }
      expect(out.where((l) => l.startsWith('resumed')), [
        'resumed controllers',
      ]);
    },
  );

  test('EnginePostUpdate runs on main after the periodics when enabled', () {
    s.runMain('''
      function EnginePostUpdate() rec("post", PHASE(), GetCurrentThread() == nil) end
    ''');
    s.tick();
    expect(out.where((l) => l.startsWith('post')), isEmpty);
    s.runMain('SetDoPostUpdateScriptCall(true)');
    out.clear();
    s.tick();
    expect(between('postUpdate', 'flush6'), ['post postUpdate true']);
  });

  test('a dt of 0 runs only the controllers', () {
    s.tick(0);
    expect(out, ['[controllers]']);
  });

  test('WaitForCallbacks in the walk releases at the next frame\'s walk', () {
    s.runMain('''
      ThreadStart(function()
        Yield()
        rec("wait", GetFrameNumber())
        WaitForCallbacks()
        rec("go", GetFrameNumber(), PHASE())
      end)
    ''');
    s.tick();
    s.tick();
    final f = s.frame;
    expect(out.where((l) => !l.startsWith('[')), [
      'wait ${f - 1}',
      'go $f scripts',
    ]);
  });

  test('GetTotalTime sums the frames\' dt', () {
    s.tick(0.05);
    s.tick(0);
    s.runMain('rec(GetTotalTime() > 0.08)');
    expect(out.last, 'true');
  });
}
