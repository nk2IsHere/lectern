import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// ChoreGetPropertyKeysAsStrings and the montage's other engine calls.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) => fx.chore(
        'qte.chore',
        chore(
          'qte.chore',
          5,
          [
            resource(
              resName: hex64(symbolOfLua('Hero')),
              agentResource: true,
              flags: 0x8,
              values: [
                kv('bool', 'QTE - Showing Next Prompt', [
                  sample(0.5, true),
                  sample(2.25, false, 1),
                ]),
                kv('int', 'QTE - Marker ID', [sample(1.5, 1)]),
              ],
            ),
          ],
          [
            ('Hero', [0]),
          ],
        ),
      ),
    );
  });
  tearDown(() => f.close());

  test('ChoreGetPropertyKeysAsStrings: time, tangent, value '
      'string per key from the agent-named resource; nil when none', () {
    f.run('''
      local k = ChoreGetPropertyKeysAsStrings("qte.chore", "Hero", "QTE - Showing Next Prompt")
      rec(#k, k[1], k[2], k[3], k[4], k[5], k[6])
      local m = ChoreGetPropertyKeysAsStrings("qte.chore", "Hero", "QTE - Marker ID")
      rec(m[1], m[3], tonumber(m[3]))
      rec(ChoreGetPropertyKeysAsStrings("qte.chore", "Hero", "Nope"),
          ChoreGetPropertyKeysAsStrings("qte.chore", "Nobody", "QTE - Marker ID"),
          ChoreGetPropertyKeysAsStrings("missing.chore", "Hero", "QTE - Marker ID"))
    ''');
    expect(f.out, ['6 0.5 2 True 2.25 1 False', '1.5 1 1', 'nil nil nil']);
  });

  test('SceneRestoreAllAgents (0x73b000): AgentRestore of every agent of '
      'the scene', () {
    f.run('''
      local h = AgentFind("Hero")
      AgentSetPos(h, Vector(9, 9, 9))
      AgentHide(h, true)
      SceneRestoreAllAgents(AgentGetScene(h))
      local p = AgentGetPos(h)
      rec(p.x, p.y, p.z)
    ''');
    // The visibility key's callback runs at the next flush.
    f.tick(1);
    f.run('rec(AgentIsHidden(AgentFind("Hero")))');
    expect(f.out, ['1 2 3', 'false']);
  });
}
