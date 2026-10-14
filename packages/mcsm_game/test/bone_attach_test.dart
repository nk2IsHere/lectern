import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart' show symbolOf;
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// An agent attached to a skeleton node follows that node: the attachment
/// re-parents the agent's node under the bone (0x6d8de0 → 0x68c380;
/// docs/formats/narrative.md, Location Info). The node stands where the
/// skeleton is posed now (the chore engine's pose; rest without one).
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      prepare: (fx) {
        // Badge on Runner's `head` (skM1_jesse: root (0, 1, 0), head
        // (0, 0.5, 0) under it); Pin on Runner's root node.
        final file = File('${fx.path}/manifest.json');
        final m = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
        (m['agents']! as List).addAll([
          {
            'name': 'Badge',
            'kind': 'other',
            'skeleton': null,
            'attachAgent': 'Runner',
            'attachNode': symbolOf('head'),
          },
          {
            'name': 'Pin',
            'kind': 'other',
            'skeleton': null,
            'attachAgent': 'Runner',
            'attachNode': symbolOf('Runner'),
            'translation': [0.0, 0.0, 2.0],
          },
        ]);
        file.writeAsStringSync(jsonEncode(m));
      },
    ),
  );
  tearDown(() => f.close());

  const r =
      'local function r(x) return math.floor(x * 1000 + 0.5) / 1000 end\n';

  test('a scene-data attachment to a bone puts the agent at that bone; one to '
      'the root node at the root', () {
    f.run('''$r
      AgentSetPos("Runner", Vector(3, 0, 0))
      local w = AgentGetWorldPos("Badge")
      rec(r(w.x), r(w.y), r(w.z), AgentGetName(AgentGetParent("Badge")))
      w = AgentGetWorldPos("Pin")
      rec(r(w.x), r(w.y), r(w.z))
    ''');
    expect(f.out, ['3 1.5 0 Runner', '3 0 2']);
  });

  // ReticleSelection's SetDotPos: AgentAttach (keeping the world transform)
  // then AgentSetPos — the move stands; the Location Info the attach wrote
  // isn't applied a second time on a later frame.
  test('AgentAttach then AgentSetPos of a chore-driven agent: the local '
      'position holds over ticks',
      () {
    f.run('''$r
      ChorePlay("long.chore")
      AgentSetPos("Other", Vector(5, 0, 0))
      AgentAttach("Hero", "Other")
      AgentSetPos("Hero", Vector(0, 1, 0))
    ''');
    f.tick(3);
    f.run('''$r
      local p = AgentGetPos("Hero"); rec(r(p.x), r(p.y), r(p.z))
      local w = AgentGetWorldPos("Hero"); rec(r(w.x), r(w.y), r(w.z))
    ''');
    expect(f.out, ['0 1 0', '5 1 0']);
  });
}
