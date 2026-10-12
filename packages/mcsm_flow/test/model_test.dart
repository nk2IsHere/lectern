import 'dart:convert';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/builders.dart';

Map<String, Object?> _reparse(Map<String, Object?> j) =>
    jsonDecode(jsonEncode(j)) as Map<String, Object?>;

void main() {
  group('ids', () {
    test('hex64 and parseHex64 round-trip 64-bit values', () {
      for (final v in [0, 1, 0x7fffffffffffffff, nullDlgObjId, -1]) {
        expect(parseHex64(hex64(v)), v);
      }
      expect(hex64(nullDlgObjId), '988d0903f713877b');
      expect(hex64(1), '0000000000000001');
      expect(() => parseHex64('12'), throwsFormatException);
      expect(() => parseHex64('zz8d0903f713877b'), throwsFormatException);
    });
  });

  group('codec', () {
    test('every node, child and condition kind round-trips through JSON', () {
      final first = everyKindDoc().toJson();
      final again = FlowDoc.fromJson(_reparse(first));
      expect(again.toJson(), equals(first));
      expect(again.nodes.map((n) => n.kind).toSet(), NodeKind.values.toSet());
      expect(first['format'], 'mcsm.flow/1');
      final kinds = {
        for (final n in again.nodes)
          for (final c in switch (n) {
            ChoicesNode() => [...n.choices, ...n.preChoice, ...n.postChoice],
            ConditionalNode() => n.cases,
            SequenceNode() => n.elements,
            ParallelNode() => n.elements,
            _ => const <FlowChild>[],
          })
            c.kind,
        for (final f in again.folders)
          for (final c in f.children) c.kind,
      };
      expect(kinds, ChildKind.values.toSet());
    });

    test('typed fields survive: rule, user props, lines, criteria', () {
      final d = FlowDoc.fromJson(_reparse(everyKindDoc().toJson()));
      final logic = d.node(8)! as LogicNode;
      final cond = logic.rule.conditions;
      expect(cond.items.single.agent, 'logic_game');
      expect(cond.items.single.comparison.single.$2, 2);
      expect(cond.items.single.negate.single.$2, isTrue);
      expect(cond.groups.single.operator, 2);
      expect(logic.rule.actions.items.single.action.single.$2, 1);
      expect(
        logic.rule.actions.items.single.props[0x5c2f62fae7369974]!.value,
        3,
      );
      final choice = (d.node(4)! as ChoicesNode).choices.single;
      expect(choice.conditions.single, isA<InputCondition>());
      expect(choice.props.user![0xbf8120cd40f4b410]!.value, {
        r'$type': 'LanguageResProxy',
        'mID': 367345863,
      });
      expect(
        choice.props.user!.parents.single.file,
        'module_dlg_choice_presentation.prop',
      );
      final ex = d.node(3)! as ExchangeNode;
      expect(ex.priority, 9900.0);
      expect(ex.lines!.lines.single.langId, 367345956);
      expect(ex.chore.file, 'env_test_1.chore');
      final wait = d.node(6)! as WaitNode;
      expect((wait.conditions[0] as TimeCondition).durationClass, 2);
      expect(wait.conditions[1], isA<RuleCondition>());
      expect((d.node(14)! as SequenceNode).criteria.classIds, [4, 7]);
      expect(
        (d.node(9)! as ConditionalNode).cases.first.visibility.rule!.flags,
        5,
      );
      expect((d.node(2)! as ScriptNode).visibility.diesOff, isTrue);
    });

    test('the null id is JSON null', () {
      final j = everyKindDoc().toJson();
      final nodes = (j['nodes'] as List).cast<Map<String, Object?>>();
      final jump = nodes.firstWhere((n) => n['kind'] == 'jump');
      expect(jump['next'], {'to': null, 'cc': 1});
      expect(jump['jumpToLink'], {'to': null, 'cc': 1});
      final wait = nodes.firstWhere((n) => n['kind'] == 'wait');
      expect((wait['conditions'] as List).first, containsPair('id', null));
      expect(jump['id'], '0000000000000007');
    });

    test('node and nodesNamed', () {
      final d = everyKindDoc();
      for (final n in d.nodes) {
        expect(d.node(n.id), same(n));
      }
      expect(d.node(0x4242), isNull);
      expect(d.nodesNamed(0xc520278c7d71e71e).single.id, 1);
      expect(d.nodesNamed(0), isEmpty);
      final twice = doc([
        StartNode(hdr(1, name: sym(0xabc)), prodReportProps: FlowPropertySet()),
        StartNode(hdr(2, name: sym(0xabc)), prodReportProps: FlowPropertySet()),
      ]);
      expect(twice.nodesNamed(0xabc).map((n) => n.id), [1, 2]);
    });

    test('bad documents are FormatExceptions naming the problem', () {
      expect(
        () => FlowDoc.fromJson({'format': 'mcsm.flow/2'}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('format'),
          ),
        ),
      );
      final j = _reparse(everyKindDoc().toJson());
      ((j['nodes'] as List)[3] as Map)['kind'] = 'bogus';
      expect(
        () => FlowDoc.fromJson(j),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('nodes[3]'),
          ),
        ),
      );
    });
  });
}
