import 'dart:convert';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/mirror.dart' as m;

J _copy(J j) => jsonDecode(jsonEncode(j)) as J;
typedef J = Map<String, Object?>;

void main() {
  group('dlogToFlow', () {
    final root = m.sampleDlog();
    final doc = dlogToFlow(root);

    test('header and folders', () {
      expect(doc.dlog, 'env_test.dlog');
      expect(doc.id, 0x643a9fc3129a2255);
      expect(doc.defaultFolder, 0xf0);
      expect((doc.chronology, doc.projectId, doc.flags), (20, 175, 4));
      expect(doc.toolFlag, isFalse);
      expect(doc.folders.single.children.map((c) => c.link.id), [1, 10, 20]);
      expect(doc.folders.single.children.first.parent.isNull, isTrue);
    });

    test('every node class maps to its kind, in dlog order', () {
      expect(doc.nodes.map((n) => n.id), [
        1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 13, 14, 15, 16, //
        20, 21, 22, 23, 24, 25, 30, 31, 32, 33, 34, 35, 36, 37, 38,
      ]);
      expect(doc.nodes.map((n) => n.kind).toSet(), NodeKind.values.toSet());
    });

    test('links, null links and chain contexts', () {
      final s = doc.node(2)! as ScriptNode;
      expect((s.prev.id, s.prev.cc, s.next.id), (1, 2, 3));
      expect(doc.node(7)!.next.isNull, isTrue);
      expect(doc.node(13)!.header.chainContext, 3);
      expect(s.visibility.diesOff, isTrue);
      expect(s.script, 'Checkpoint( "cs_test", "101_chapter1" );');
    });

    test('per-kind fields', () {
      final ex = doc.node(3)! as ExchangeNode;
      expect(
        (ex.priority, ex.chore.file, ex.header.flags),
        (9900.0, 'env_test_cs_test_1.chore', 2),
      );
      expect(ex.entries.single, (id: 1, type: 1));
      expect(ex.lines!.lines.single.langId, 367345956);
      final ch = doc.node(4)! as ChoicesNode;
      expect(ch.choices.single.kind, ChildKind.choice);
      expect(ch.choices.single.conditions.single, isA<InputCondition>());
      expect(ch.choices.single.props.user![m.kDisplay]!.value, {
        r'$type': 'LanguageResProxy',
        'mID': 367345863,
      });
      expect(ch.preChoice.single.link.isNull, isTrue);
      expect(ch.postChoice.single.link.id, 31);
      final idle = doc.node(5)! as IdleNode;
      expect(
        (idle.slot, idle.idle.file, idle.transitionTimeOverride),
        (1, 'bg_test_blocker.chore', 0.25),
      );
      expect((doc.node(31)! as IdleNode).idle.isNull, isTrue);
      final w = doc.node(6)! as WaitNode;
      expect((w.conditions.single as TimeCondition).durationClass, 2);
      final j = doc.node(7)! as JumpNode;
      expect((j.targetClass, j.behavior, j.visibilityBehavior), (3, 1, 1));
      final logic = doc.node(11)! as LogicNode;
      final item = logic.rule.conditions.items.single;
      expect(
        (item.agent, item.comparison.single.$2, item.negate.single.$2),
        ('logic_game', 2, true),
      );
      expect(logic.rule.conditions.groups.single.operator, 2);
      expect(logic.rule.actions.items.single.action.single.$2, 1);
      final cond = doc.node(12)! as ConditionalNode;
      expect(cond.cases.first.visibility.rule!.runtimePropName, 'env_test:  ');
      expect(cond.cases.last.visibility.script, 'not PlayerChoice_IsFemale()');
      expect((doc.node(13)! as TextNode).langId, 367345936);
      expect((doc.node(14)! as NotesNode).note, 'Freewalk to the chests.');
      final seq = doc.node(21)! as SequenceNode;
      expect(seq.elements.map((e) => (e.repeat, e.playPosition)), [
        (2, 1),
        (2, 1),
      ]);
      expect(
        (seq.playbackMode, seq.lifetimeMode, seq.criteria.defaultResult),
        (1, 3, 2),
      );
      expect(seq.criteria.classIds, [3]);
      expect(
        (doc.node(22)! as ParallelNode).elements.single.kind,
        ChildKind.parallelElement,
      );
      final chore = doc.node(23)! as ChoreNode;
      expect(
        (chore.priority, chore.looping, chore.chore.file),
        (100, true, 'amb_test.chore'),
      );
      final w2 = doc.node(24)! as WaitNode;
      expect(w2.conditions.first, isA<RuleCondition>());
      expect((w2.conditions.last as TimeCondition).seconds, 2.5);
      final j2 = doc.node(25)! as JumpNode;
      expect(
        (j2.targetClass, j2.behavior, j2.jumpToName.crc),
        (1, 2, 0xc520278c7d71e71e),
      );
    });

    test('the inverse gives back the mirror (names aside)', () {
      expect(stripMirrorNames(flowToDlogMirror(doc)), stripMirrorNames(root));
      final reread = FlowDoc.fromJson(_copy(doc.toJson()));
      expect(
        stripMirrorNames(flowToDlogMirror(reread)),
        stripMirrorNames(_copy(root)),
      );
    });

    test('validateFlow and flowNotes are clean', () {
      expect(validateFlow(doc), isEmpty);
      expect(flowNotes(doc), isEmpty);
    });
  });

  test('names fill unnamed Symbols and handles', () {
    final names = {
      0xc520278c7d71e71e: 'cs_test',
      0x99: 'env_test_cs_test_2.chore',
    };
    final doc = dlogToFlow(m.sampleDlog(), names: (c) => names[c]);
    expect(doc.node(1)!.name.name, 'cs_test');
    expect(
      (doc.node(30)! as ExchangeNode).chore.file,
      'env_test_cs_test_2.chore',
    );
    expect(doc.node(2)!.name.name, isNull);
  });

  test('flowNameCandidates: chore-derived node names and script literals', () {
    final names = flowNameCandidates(m.sampleDlog(), [
      'env_test_cs_test_1.chore',
      'env_test_use_chestA_12.chore',
      'env_test_logic_end.chore',
      'other_cs_other_1.chore',
      'env_test.dlog',
    ]).toSet();
    expect(
      names,
      containsAll(['cs_test', 'use_chestA', 'logic_end', '101_chapter1']),
    );
    expect(names, isNot(contains('cs_other')));
    expect(names, contains('logic_end'));
  });

  group('errors', () {
    test('an unknown node class names its path', () {
      final root = m.sampleDlog();
      (((root[r'$extra'] as J)['nodes'] as List)[3] as J)[r'$type'] =
          'DlgNodeBogus';
      expect(
        () => dlogToFlow(root),
        throwsA(
          isA<ConversionError>().having(
            (e) => '$e',
            'text',
            allOf(contains(r'$extra.nodes[3]'), contains('DlgNodeBogus')),
          ),
        ),
      );
    });

    test('a non-UTF-8 script is a named error', () {
      final root = m.sampleDlog();
      (((root[r'$extra'] as J)['nodes'] as List)[1] as J)['mScriptText'] = {
        r'$rawString': 'x',
      };
      expect(
        () => dlogToFlow(root),
        throwsA(
          isA<ConversionError>().having(
            (e) => '$e',
            'text',
            contains(r'$rawString'),
          ),
        ),
      );
    });
  });

  group('validateFlow and flowNotes', () {
    FlowDoc edited(void Function(List<J> nodes) edit) {
      final root = m.sampleDlog();
      edit(((root[r'$extra'] as J)['nodes'] as List).cast<J>());
      return dlogToFlow(root);
    }

    List<String> problems(void Function(List<J> nodes) edit) =>
        validateFlow(edited(edit));
    List<String> notes(void Function(List<J> nodes) edit) =>
        flowNotes(edited(edit));

    J base(J n) => n['Baseclass_DlgNode'] as J;

    test('a link to a missing node', () {
      // Node 3's prev (2) no longer links back either.
      final p = problems((ns) => base(ns[1])['mNext'] = m.link(0x4242));
      expect(p, [
        allOf(contains(hex64(2)), contains('next'), contains(hex64(0x4242))),
        allOf(
          contains(hex64(3)),
          contains('prev'),
          contains('does not link back'),
        ),
      ]);
    });

    test('a child whose parent is not its owner is a note', () {
      final p = notes((ns) {
        final set = ns[3]['mChoices'] as J;
        final c =
            ((set['Baseclass_DlgChildSet'] as List).single
                    as J)['Baseclass_DlgChild']
                as J;
        c['mParent'] = m.link(5);
      });
      expect(p.single, contains('parent'));
    });

    test('a broken prev', () {
      final p = problems((ns) => base(ns[2])['mPrev'] = m.link(5, 2));
      expect(p.single, allOf(contains('0000000000000003'), contains('prev')));
    });

    test('a jump by name to a missing name is a note', () {
      final p = notes((ns) => ns[19]['mJumpToName'] = m.sym(0x1234));
      expect(p.single, allOf(contains('jump'), contains('0000000000001234')));
    });
  });
}
