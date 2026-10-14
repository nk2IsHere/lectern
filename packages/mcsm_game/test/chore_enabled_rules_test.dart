// Chores' enabled rules in the session: a resource's `Chore Resource- Enabled
// Rule` and an agent's `mAgentEnabledRule` test as the dialog rules do
// (Rule::TestConditions 0x845c40) when the chore plays (AddResources
// 0x6ed262, CreateAgents 0x7dd646); false skips them (0x6ed7bf).
import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test('a chore resource or agent whose enabled rule tests false against '
      'the agents\' keys is not instanced', () {
    final count = symbolOf('Count');
    Map<String, Object?> gated(String res, int n) => resource(
      resName: res,
      agentResource: true,
      flags: 0x8,
      values: [
        kv('float', 'Speed', [sample(0, 1.0, 1)]),
      ],
      props: [
        enabledRuleProp(rule([('Hero', count, 'int32', n)])),
      ],
    );
    final f = SessionFixture(
      prepare: (fx) => fx.chore(
        'gated.chore',
        chore(
          'gated.chore',
          4,
          [gated('5555555555555555', 1), gated('6666666666666666', 2)],
          [
            ('Hero', [0, 1]),
            ('Other', [0]),
          ],
          agentRules: {
            'Other': rule([('Hero', count, 'int32', 2)]),
          },
        ),
      ),
    );
    addTearDown(f.close);
    final s = f.session;
    f.run('GameLogicSetAgent("Hero")');
    s.runtime.playChore('gated.chore');
    final inst = s.runtime.engine.playing.last;
    expect(inst.agents.map((a) => a.sceneAgent), ['Hero']);
    expect(inst.bindings.map((b) => b.resource.nameCrc), ['5555555555555555']);
  });
}
