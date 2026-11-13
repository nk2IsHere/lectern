import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/builders.dart';
import 'support/fake_host.dart';

const kA = FlowSym(0x1000, 'A');
const kB = FlowSym(0x2000, 'B');
const kC = FlowSym(0x3000, 'C');

/// An item with several keys: (key, type, value, comparison, negate, action).
LogicItem item(
  String agent,
  List<(FlowSym, String, Object?, int, bool, int?)> keys,
) => LogicItem(
  agent: agent,
  name: agent,
  props: ps([for (final k in keys) FlowProp(k.$1, k.$2, k.$3)]),
  negate: [for (final k in keys) (k.$1, k.$5)],
  comparison: [for (final k in keys) (k.$1, k.$4)],
  action: [
    for (final k in keys)
      if (k.$6 != null) (k.$1, k.$6!),
  ],
);

LogicGroup grp(
  int type,
  List<LogicItem> items, {
  int op = 1,
  List<LogicGroup> groups = const [],
  int groupOp = 1,
}) => LogicGroup(
  operator: op,
  items: items,
  groups: groups,
  groupOperator: groupOp,
  type: type,
  name: '0',
);

void main() {
  late FakeProperties p;
  late List<String> warnings;
  late RuleEngine rules;
  setUp(() {
    p = FakeProperties()
      ..seed('logic_game', kA, 'int32', 1)
      ..seed('logic_game', kB, 'float', 2.5)
      ..seed('Reuben', kC, 'bool', false);
    warnings = [];
    rules = RuleEngine(p, warn: warnings.add);
  });

  bool test1(List<LogicItem> items, {int op = 1}) =>
      rules.test(rule(conditions: grp(1, items, op: op)));

  // The dialog converter's mirror reading (dlog_flow.dart), for Rules the
  // chore engine hands over (enabled rules).
  test('FlowRule.fromMirror reads a typed-mirror Rule', () {
    final r = FlowRule.fromMirror(_mirrorRule('Reuben', kC.crc, 'bool', true));
    expect(
      (r.name, r.runtimePropName, r.flags, r.agentCategory),
      ('r', 'rp', 67, 'c'),
    );
    final i = r.conditions.items.single;
    expect((i.agent, i.name), ('Reuben', 'Reuben'));
    expect(i.props[kC.crc]!.value, true);
    expect(i.negate, [(kC, true)]);
    expect(i.comparison, [(kC, 0)]);
    expect(r.actions.items, isEmpty);
    expect(r.conditions.type, 1);
    // Reuben's C is false: "C != true" holds.
    expect(rules.test(r), isTrue);
    p.seed('Reuben', kC, 'bool', true);
    expect(rules.test(r), isFalse);
  });

  group('test', () {
    test('an empty rule is true; nothing is true without game logic', () {
      expect(rules.test(rule()), isTrue);
      p.gameLogicAgent = null;
      expect(rules.test(rule()), isFalse);
      expect(
        test1([
          item('logic_game', [(kA, 'int32', 1, 0, false, null)]),
        ]),
        isFalse,
      );
    });

    test('equal on int32 (the Reuben cases)', () {
      bool reuben(int v) => test1([
        item('logic_game', [(kA, 'int32', v, 0, false, null)]),
      ]);
      expect([reuben(1), reuben(2), reuben(3)], [true, false, false]);
      p.seed('logic_game', kA, 'int32', 3);
      expect([reuben(1), reuben(3)], [false, true]);
    });

    test('AND/OR/other operators with early exit', () {
      final t = item('logic_game', [(kA, 'int32', 1, 0, false, null)]);
      final f = item('logic_game', [(kA, 'int32', 9, 0, false, null)]);
      // A missing key returns false whatever the operator: placed after the
      // deciding item it proves the early exit.
      final missing = item('logic_game', [
        (const FlowSym(0x9999), 'int32', 1, 0, false, null),
      ]);
      expect(test1([f, missing], op: 1), isFalse);
      expect(test1([t, missing], op: 2), isTrue);
      expect(test1([t, missing], op: 1), isFalse);
      expect(test1([f, t], op: 3), isTrue); // other: the last result
      expect(test1([t, f], op: 3), isFalse);
    });

    test('items win over nested groups; a nested empty group is false', () {
      final t = item('logic_game', [(kA, 'int32', 1, 0, false, null)]);
      final f = item('logic_game', [(kA, 'int32', 9, 0, false, null)]);
      final r = rule(
        conditions: grp(
          1,
          [t],
          groups: [
            grp(1, [f]),
          ],
        ),
      );
      expect(rules.test(r), isTrue);
      expect(
        rules.test(
          rule(
            conditions: grp(
              1,
              [],
              groups: [
                grp(1, [f]),
              ],
            ),
          ),
        ),
        isFalse,
      );
      expect(
        rules.test(
          rule(
            conditions: grp(
              1,
              [],
              groups: [
                grp(1, [t]),
              ],
            ),
          ),
        ),
        isTrue,
      );
      // Deep-empty conditions are true; one empty group among non-empty ones is false.
      expect(
        rules.test(rule(conditions: grp(1, [], groups: [grp(1, [])]))),
        isTrue,
      );
      expect(
        rules.test(
          rule(
            conditions: grp(
              1,
              [],
              groups: [
                grp(1, [t]),
                grp(1, []),
              ],
            ),
          ),
        ),
        isFalse,
      );
      expect(
        rules.test(
          rule(
            conditions: grp(
              1,
              [],
              groups: [
                grp(1, [f]),
                grp(1, [t]),
              ],
              groupOp: 2,
            ),
          ),
        ),
        isTrue,
      );
    });

    test(
      'keys go in ascending unsigned CRC order, combined by the group operator',
      () {
        // kHigh (negative as a Dart int) sorts after kA unsigned; missing → false.
        const kHigh = FlowSym(-0x10, 'high');
        final it = item('logic_game', [
          (kHigh, 'int32', 1, 0, false, null),
          (kA, 'int32', 1, 0, false, null),
        ]);
        expect(test1([it], op: 2), isTrue); // kA first, true, OR exits
        expect(test1([it], op: 1), isFalse); // then the missing key
      },
    );

    test('codes 1–4 and their negations; numeric types only', () {
      bool cmp(FlowSym k, String t, Object v, int code, {bool neg = false}) =>
          test1([
            item('logic_game', [(k, t, v, code, neg, null)]),
          ]);
      // agent A = 1 (int32)
      expect(
        [
          cmp(kA, 'int32', 2, 1),
          cmp(kA, 'int32', 0, 2),
          cmp(kA, 'int32', 1, 3),
          cmp(kA, 'int32', 1, 4),
        ],
        [true, true, true, true],
      );
      expect([cmp(kA, 'int32', 1, 1), cmp(kA, 'int32', 1, 2)], [false, false]);
      expect(cmp(kA, 'int32', 1, 0, neg: true), isFalse);
      expect(cmp(kA, 'int32', 2, 0, neg: true), isTrue);
      expect(cmp(kA, 'int32', 2, 1, neg: true), isFalse); // 1↔4: 1 ≥ 2
      expect(cmp(kA, 'int32', 0, 2, neg: true), isFalse); // 2↔3: 1 ≤ 0
      // agent B = 2.5 (float)
      expect(
        [cmp(kB, 'float', 3.0, 1), cmp(kB, 'float', 2.5, 4)],
        [true, true],
      );
      p.seed('logic_game', kB, 'float', double.nan);
      expect(
        [
          cmp(kB, 'float', 1.0, 1),
          cmp(kB, 'float', 1.0, 2),
          cmp(kB, 'float', 1.0, 3),
        ],
        [false, false, false],
      );
      // bool and String have no ordering.
      expect(
        test1([
          item('Reuben', [(kC, 'bool', true, 2, false, null)]),
        ]),
        isFalse,
      );
      p.seed('logic_game', kA, 'String', 'b');
      expect(cmp(kA, 'String', 'a', 2), isFalse);
      expect(cmp(kA, 'String', 'b', 0), isTrue);
      expect(cmp(kA, 'String', 'b', 7), isFalse); // unknown code
    });

    test('a missing agent is false', () {
      expect(
        test1([
          item('Nobody', [(kA, 'int32', 1, 0, false, null)]),
        ]),
        isFalse,
      );
    });

    test(
      'a 4-byte numeric item is read with the agent type (bits reinterpreted)',
      () {
        // agent A int32 1065353216 == bits of 1.0f
        p.seed('logic_game', kA, 'int32', 1065353216);
        expect(
          test1([
            item('logic_game', [(kA, 'float', 1.0, 0, false, null)]),
          ]),
          isTrue,
        );
        expect(
          test1([
            item('logic_game', [(kA, 'bool', true, 0, false, null)]),
          ]),
          isFalse,
        );
        expect(warnings, isNotEmpty);
      },
    );

    test('Game Logic means the game-logic set', () {
      final it = LogicItem(
        agent: 'Game Logic',
        name: 'Game Logic',
        props: ps([FlowProp(kA, 'int32', 1)]),
        negate: [(kA, false)],
        comparison: [(kA, 0)],
        action: const [],
      );
      expect(rules.test(rule(conditions: grp(1, [it]))), isTrue);
      p.gameLogicAgent = 'Reuben';
      expect(rules.test(rule(conditions: grp(1, [it]))), isFalse);
    });

    // Minecraft2.exe: a GUID-named item is a dialog node's execution count
    // (formats/telltale/dialog-runtime.md, "Dialog-node items").
    test('a GUID item reads the node count where the exe has them', () {
      const guid = '{B7050F99-0E7F-454A-AA18-3383457670CA}';
      const count = FlowSym(0xe67774d2cf3bc1c6, 'Execution Count');
      final counts = {symbolOf(guid): 1};
      final node = RuleEngine(p, nodeExecutions: (id) => counts[id] ?? 0);
      final atLeastOnce = item(guid, [(count, 'int32', 1, 4, false, null)]);
      final r = rule(conditions: grp(1, [atLeastOnce]));
      expect(node.test(r), isTrue);
      counts.clear();
      expect(node.test(r), isFalse);
      // Another key of a node item is missing.
      final other = item(guid, [(kA, 'int32', 1, 0, true, null)]);
      expect(node.test(rule(conditions: grp(1, [other]))), isFalse);
      // GameApp.exe: no such agent, so the key is skipped (false).
      counts[symbolOf(guid)] = 1;
      expect(rules.test(r), isFalse);
    });
  });

  group('perform', () {
    test('set, add, subtract; int32 wrap; float32 rounding', () {
      p
        ..seed('logic_game', kC, 'int32', 2147483647)
        ..seed('Reuben', kA, 'float', 0.0);
      final ok = rules.perform(
        rule(
          actions: grp(2, [
            item('logic_game', [
              (kA, 'int32', 5, 0, false, 1),
              (kB, 'float', 0.5, 0, false, 2),
              (kC, 'int32', 1, 0, false, 1),
            ]),
            item('Reuben', [(kA, 'float', 0.1, 0, false, 0)]),
          ]),
        ),
      );
      expect(ok, isTrue);
      expect(p.get('logic_game', kA.crc)!.value, 6);
      expect(p.get('logic_game', kB.crc)!.value, 2.0);
      expect(p.get('logic_game', kC.crc)!.value, -2147483648);
      expect(p.get('Reuben', kA.crc)!.value, 0.10000000149011612);
    });

    test(
      'an equal value is not written; a missing key or agent writes nothing and fails',
      () {
        final ok = rules.perform(
          rule(
            actions: grp(2, [
              item('logic_game', [(kA, 'int32', 1, 0, false, 0)]),
              item('logic_game', [
                (const FlowSym(0x9999), 'int32', 1, 0, false, 0),
              ]),
              item('Nobody', [(kA, 'int32', 1, 0, false, 0)]),
            ]),
          ),
        );
        expect(ok, isFalse);
        expect(p.writes, isEmpty);
        expect(p.get('logic_game', 0x9999), isNull);
      },
    );

    test('nested groups only without items; an unknown action fails', () {
      final r = rule(
        actions: grp(
          2,
          [],
          groups: [
            grp(2, [
              item('logic_game', [(kA, 'int32', 4, 0, false, 0)]),
            ]),
          ],
        ),
      );
      expect(rules.perform(r), isTrue);
      expect(p.get('logic_game', kA.crc)!.value, 4);
      expect(
        rules.perform(
          rule(
            actions: grp(2, [
              item('logic_game', [(kA, 'int32', 4, 0, false, 5)]),
            ]),
          ),
        ),
        isFalse,
      );
      expect(warnings, isNotEmpty);
    });

    test('execute: test ? actions : else', () {
      final r = rule(
        conditions: grp(1, [
          item('logic_game', [(kA, 'int32', 2, 0, false, null)]),
        ]),
        actions: grp(2, [
          item('Reuben', [(kC, 'bool', true, 0, false, 0)]),
        ]),
        elseActions: grp(2, [
          item('logic_game', [(kA, 'int32', 2, 0, false, 0)]),
        ]),
      );
      rules.execute(r); // A = 1: else sets A = 2
      expect(p.writes, ['logic_game.A=2']);
      rules.execute(r); // now the actions
      expect(p.writes, ['logic_game.A=2', 'Reuben.C=true']);
    });

    test(
      'execute-once deactivates every rule sharing its runtime name; 0x40 never does',
      () {
        FlowRule once(int value, {int flags = 0x23}) => FlowRule(
          name: '',
          runtimePropName: 'shared:  ',
          flags: flags,
          conditions: grp(1, []),
          actions: grp(2, [
            item('logic_game', [(kA, 'int32', value, 0, false, 0)]),
          ]),
          elseActions: grp(2, []),
          agentCategory: '',
        );
        expect(rules.execute(once(5)), isTrue);
        expect(p.get('logic_game', kA.crc)!.value, 5);
        final other = once(7, flags: 3);
        expect(rules.test(other), isFalse);
        expect(rules.perform(other), isTrue);
        expect(p.get('logic_game', kA.crc)!.value, 5);
        final free = FlowRule(
          name: '',
          runtimePropName: 'shared:  ',
          flags: 0x63,
          conditions: grp(1, []),
          actions: grp(2, [
            item('logic_game', [(kA, 'int32', 8, 0, false, 0)]),
          ]),
          elseActions: grp(2, []),
          agentCategory: '',
        );
        expect(rules.test(free), isTrue);
        rules.execute(free);
        expect(p.get('logic_game', kA.crc)!.value, 8);
      },
    );
  });
}

/// A Rule as the typed mirror holds it (a chore resource's `Chore Resource-
/// Enabled Rule`, a ChoreAgent's `mAgentEnabledRule`).
Map<String, Object?> _mirrorRule(
  String agent,
  int key,
  String type,
  Object? v,
) {
  Map<String, Object?> group(int type, List<Object?> items) => {
    r'$type': 'LogicGroup',
    'mOperator': 1,
    'mItems': {r'$map': items},
    'mLogicGroups': [],
    'mGroupOperator': 1,
    'mType': type,
    'mName': '0',
  };
  final k = {r'$sym': hex64(key)};
  return {
    r'$type': 'Rule',
    'mName': 'r',
    'mRuntimePropName': 'rp',
    'mFlags': 67,
    'mConditions': group(1, [
      [
        agent,
        {
          r'$type': 'LogicGroup::LogicItem',
          'Baseclass_PropertySet': {
            r'$type': 'PropertySet',
            'version': 2,
            'flags': 0,
            'parents': [],
            'props': [
              {'type': type, 'key': k, 'value': v},
            ],
          },
          'mName': agent,
          'mKeyNegateList': {
            r'$map': [
              [k, true],
            ],
          },
          'mKeyComparisonList': {
            r'$map': [
              [k, 0],
            ],
          },
          'mKeyActionList': {r'$map': []},
        },
      ],
    ]),
    'mActions': group(2, []),
    'mElse': group(2, []),
    'mAgentCategory': 'c',
  };
}
