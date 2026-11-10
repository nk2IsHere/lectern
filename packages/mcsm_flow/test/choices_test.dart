import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/builders.dart';
import 'support/fake_host.dart';

/// The first round of cs_treeHouse, by hand: 1 Start → 2 Idle blocker →
/// 3 Exchange _1 → 4 Choices → 5 Exchange 'Idle' _6 → 6 Wait (indefinitely)
/// → 7 Exchange _7. Choices 0x40–0x43 lead to _4, _2, _3, _5 (0x43 the
/// default); the post-choice chain is 45 Idle null → 46 Jump class 3.
FlowDoc round({
  List<FlowChild>? choices,
  List<FlowChild> pre = const [],
  List<FlowNode> extra = const [],
}) => doc([
  startN(1, 'cs_test', 2),
  idleN(2, 'blocker.chore', 3),
  exchangeN(3, 'cs_1.chore', 4),
  choicesN(
    4,
    choices ??
        [
          choiceC(0x40, 40, 4, text: 367345863),
          choiceC(0x41, 41, 4, text: 367345860),
          choiceC(0x42, 42, 4, text: 367345862),
          choiceC(0x43, 43, 4),
        ],
    5,
    pre: pre,
    post: [child(ChildKind.postChoice, 0x45, 45, 4)],
  ),
  exchangeN(5, 'cs_6.chore', 6),
  waitN(6, const [
    TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1),
  ], 7),
  exchangeN(7, 'cs_7.chore', 0),
  ExchangeNode(
    hdr(40, prev: link(0x40)),
    priority: 9900,
    chore: const FlowHandle(4, 'cs_4.chore'),
    entries: const [(id: 1, type: 1)],
    lines: const ExchangeLines(
      nextUid: 2,
      lines: [ExchangeLine(key: 1, uid: 1, id: 0x77, langId: 367345700)],
    ),
  ),
  ExchangeNode(
    hdr(41, prev: link(0x41)),
    priority: 9900,
    chore: const FlowHandle(2, 'cs_2.chore'),
    entries: const [],
  ),
  ExchangeNode(
    hdr(42, prev: link(0x42)),
    priority: 9900,
    chore: const FlowHandle(3, 'cs_3.chore'),
    entries: const [],
  ),
  ExchangeNode(
    hdr(43, prev: link(0x43)),
    priority: 9900,
    chore: const FlowHandle(5, 'cs_5.chore'),
    entries: const [],
  ),
  IdleNode(
    hdr(45, prev: link(0x45), next: link(46)),
    idle: FlowHandle.none,
    overrideOptionTime: 1,
    overrideOptionStyle: 1,
    transitionTimeOverride: 0.25,
    transitionStyleOverride: 4,
    slot: 1,
  ),
  jumpN(46, 0, cls: 3, vis: 1, prev: link(45)),
  ...extra,
]);

void main() {
  late FakeHost host;
  late DlgManager m;
  setUp(() {
    host = FakeHost(
      lengths: {'cs_1.chore': 0.1, 'cs_6.chore': 1, 'cs_7.chore': 0.1},
    );
    m = DlgManager(host)
      ..addChoicesAvailableCallback('avail')
      ..setNodeCallback(begin: true, type: 'choices child', function: 'cc')
      ..setNodeCallback(begin: false, type: 'exchange', function: 'e');
  });

  void frame() {
    host.frame(1 / 30);
    m.update();
  }

  /// Runs [d] until its Choices node has registered.
  int toChoices(FlowDoc d) {
    final id = m.run(d, DlgStart.parse('cs_test')!);
    for (var i = 0; i < 30 && m.currentNode(id)?.id != 5; i++) {
      frame();
    }
    return id;
  }

  test('the Choices node finishes at once; choices-available fires once', () {
    final id = toChoices(round());
    expect(m.currentNode(id)!.id, 5);
    expect(host.lines('call'), ['call avail(1)']);
    expect(host.lines('play'), [
      'play cs_1.chore @9900',
      'play cs_6.chore @9900',
    ]);
  });

  test(
    'choices(): registered ids after the throw-away ones, in child order',
    () {
      final id = toChoices(round());
      final c = m.choices(id);
      // Ids 1–4 went to the visibility pass's throw-away instances.
      expect(c.map((e) => e.choiceId), [5, 6, 7, 8]);
      expect(c.map((e) => e.objectId), [
        'dlg_id: 64',
        'dlg_id: 65',
        'dlg_id: 66',
        'dlg_id: 67',
      ]);
      expect(c.first.props[kDisplayText.crc]!.value, {
        r'$type': 'LanguageResProxy',
        'mID': 367345863,
      });
      expect(c.last.props, isEmpty);
      expect(c.first.firstLineLangId, 367345700);
      expect(m.state.inputs.keys, [5, 6, 7, 8]);
    },
  );

  test('Dart observers see the registration and the choice the pass takes', () {
    final seen = <String>[];
    m
      ..onChoicesRegistered.add(
        (id, reg) => seen.add('reg $id ${reg.choices.length} ${reg.node.id}'),
      )
      ..onChoiceTaken.add(
        (id, reg, i) => seen.add('take $id $i ${reg.choices[i].child.id}'),
      );
    final id = toChoices(round());
    m.selectChoice(id, 7);
    frame();
    expect(seen, ['reg 1 4 4', 'take 1 2 66']);
  });

  test('a wrong id is refused with a warning', () {
    final id = toChoices(round());
    m.selectChoice(id, 999);
    frame();
    expect(host.lines('warn'), hasLength(1));
    expect(m.currentNode(id)!.id, 5);
  });

  test(
    'a pick: type 22, the idle Exchange cut without its end, the chain, the post chain, after the Wait',
    () {
      final id = toChoices(round());
      m.selectChoice(id, 6);
      frame();
      expect(host.lines('do cc('), ['do cc("test.dlog", "dlg_id: 65", 0, 0);']);
      final idle = host.controllers.firstWhere((c) => c.chore == 'cs_6.chore');
      expect(idle.killed, isTrue);
      expect(
        host.lines('do e(').where((l) => l.contains('"dlg_id: 5"')),
        isEmpty,
      );
      expect(host.lines('play').last, 'play cs_2.chore @9900');
      for (
        var i = 0;
        i < 60 && host.lines('play').last != 'play cs_7.chore @9900';
        i++
      ) {
        frame();
      }
      expect(host.lines('play').last, 'play cs_7.chore @9900');
      expect(
        host.lines('idle').last,
        'idle DlgContext1/1 null style 1 time -1.0',
      );
      expect(m.state.inputs, isEmpty);
    },
  );

  test('a choice pre-selected from choices-available is taken in that '
      'update, a selected one in the next', () {
    final took = <bool, int>{};
    for (final pre in [true, false]) {
      host.log.clear();
      host.onCall = (f, args) {
        if (f != 'avail') return;
        final id = args.first! as int;
        final choice = m.choices(id)[1].choiceId!;
        pre ? m.preSelectChoice(id, choice) : m.selectChoice(id, choice);
      };
      final id = m.run(round(), DlgStart.parse('cs_test')!);
      var frames = 0;
      while (host.lines('call').isEmpty && frames++ < 30) {
        frame();
      }
      var after = 0;
      while (host.lines('play').last != 'play cs_2.chore @9900' &&
          after++ < 5) {
        frame();
      }
      took[pre] = after;
      m.stop(id);
      frame();
    }
    expect(took, {true: 0, false: 1});
  });

  test('a pre-choice chain runs first: pre, choice, post', () {
    final id = toChoices(
      round(
        pre: [child(ChildKind.preChoice, 0x44, 47, 4)],
        extra: [
          IdleNode(
            hdr(47, prev: link(0x44)),
            idle: const FlowHandle(9, 'blocker03.chore'),
            overrideOptionTime: 1,
            overrideOptionStyle: 1,
            transitionTimeOverride: 0.25,
            transitionStyleOverride: 4,
            slot: 1,
          ),
        ],
      ),
    );
    m.selectChoice(id, 5);
    frame();
    expect(
      host.lines('idle').last,
      'idle DlgContext1/1 blocker03.chore style 1 time -1.0',
    );
    expect(host.lines('play').last, 'play cs_4.chore @9900');
  });

  test(
    'a hidden choice is not registered but its throw-away id is still used',
    () {
      host.visibility['return hide\n'] = ['false'];
      final id = toChoices(
        round(
          choices: [
            choiceC(0x40, 40, 4),
            choiceC(0x41, 41, 4, vis: visScript('hide')),
            choiceC(0x42, 42, 4),
          ],
        ),
      );
      expect(m.choices(id).map((e) => e.choiceId), [4, 5]);
    },
  );

  test('a choice with no conditions is taken on the next update', () {
    final id = toChoices(
      round(choices: [choiceC(0x40, 40, 4, conditions: const [])]),
    );
    // No input: no choices-available, no entries.
    expect(host.lines('call'), isEmpty);
    expect(m.choices(id), isEmpty);
    frame();
    expect(host.lines('play').last, 'play cs_4.chore @9900');
  });

  test('instance removal releases the registrations', () {
    final id = toChoices(round());
    m.stop(id);
    expect(m.state.inputs, isEmpty);
  });

  test('timed choices report total and remaining', () {
    final id = toChoices(
      round(
        choices: [
          choiceC(
            0x40,
            40,
            4,
            conditions: const [
              TimeCondition(nullDlgObjId, durationClass: 1, seconds: 2),
            ],
          ),
          choiceC(0x41, 41, 4),
        ],
      ),
    );
    expect(m.choices(id).map((e) => e.choiceId), [2]);
    final t = m.choices(id, timed: true).single;
    expect(t.total, 2);
    expect(t.remaining, inInclusiveRange(1.5, 2));
  });

  // Registration's Evaluation B (DlgVisitorPropCollector): a
  // choice's presentation keys come from the choice and from every object
  // the walk from it visits, a Conditional's picked case included, later
  // winning. env_wildernessMine b1dbcd3130cfacc1 keeps its text on its
  // Conditional's cases this way.
  test('a choice\'s display text can come from its Conditional\'s case', () {
    FlowObjectProps text(int id) => FlowObjectProps(
      flags: 1,
      user: ps([
        FlowProp(kDisplayText, 'LanguageResProxy', {
          r'$type': 'LanguageResProxy',
          'mID': id,
        }),
      ]),
    );
    host.visibility['return hidden\n'] = ['false'];
    final d = round(
      choices: [choiceC(0x40, 40, 4, text: 367345863), choiceC(0x41, 50, 4)],
      extra: [
        condN(50, [
          child(
            ChildKind.conditionalCase,
            0x51,
            41,
            50,
            visibility: visScript('hidden'),
            props: text(111),
          ),
          child(ChildKind.conditionalCase, 0x52, 42, 50, props: text(222)),
        ], 0),
      ],
    );
    final id = toChoices(d);
    final c = m.choices(id);
    expect(c.map((e) => e.objectId), ['dlg_id: 64', 'dlg_id: 65']);
    expect(
      c.first.props[kDisplayText.crc]!.value,
      containsPair('mID', 367345863),
    );
    // The first visible case (0x52) supplies it; the hidden one doesn't.
    expect(c.last.props[kDisplayText.crc]!.value, containsPair('mID', 222));
    // The walk takes no ids: registration's ids are unchanged.
    expect(c.map((e) => e.choiceId), [3, 4]);
  });

  // The collector's child visit takes a Sequence element's keys
  // too: Ep106 env_creepyMansionInterior_dinner's CassieSparklezChoices
  // b724e83763af556d has no text of its own; its Sequence's first element
  // carries "Cassie, you got upset before." [ORACLE ep106 Mansion Dinner
  // Freewalk].
  test('a choice\'s display text can come from its Sequence\'s element', () {
    FlowObjectProps text(int id) => FlowObjectProps(
      flags: 1,
      user: ps([
        FlowProp(kDisplayText, 'LanguageResProxy', {
          r'$type': 'LanguageResProxy',
          'mID': id,
        }),
      ]),
    );
    host.visibility['return hidden\n'] = ['false'];
    FlowDoc d0(FlowVisibility first) => round(
      choices: [choiceC(0x40, 40, 4, text: 367345863), choiceC(0x41, 50, 4)],
      extra: [
        sequenceN(
          50,
          0,
          lifetime: 3,
          elements: [
            child(
              ChildKind.sequenceElement,
              0x51,
              41,
              50,
              visibility: first,
              props: text(111),
              repeat: 2,
              playPosition: 1,
            ),
            child(
              ChildKind.sequenceElement,
              0x52,
              42,
              50,
              props: text(222),
              repeat: 2,
              playPosition: 1,
            ),
          ],
        ),
      ],
    );
    final d = d0(FlowVisibility.always);
    final id = toChoices(d);
    // Registration's walk saves no Sequence state (DlgGetChoices' "First
    // Line" evaluation, below, runs the Sequence's Init as the exe's does).
    expect(m.state.sequences.containsKey(50), isFalse);
    final c = m.choices(id);
    expect(c.last.props[kDisplayText.crc]!.value, containsPair('mID', 111));
    // The walk takes no ids.
    expect(c.map((e) => e.choiceId), [3, 4]);
    // DlgChoicesGetDisplayProps' evaluation enters the same element.
    final p = m.choiceDisplayProps(d, DlgStartId(4), {kDisplayText.crc})!;
    expect(p[0x41]![kDisplayText.crc]!.value, containsPair('mID', 111));
  });

  test('a hidden first element gives the next element\'s text', () {
    FlowObjectProps text(int id) => FlowObjectProps(
      flags: 1,
      user: ps([
        FlowProp(kDisplayText, 'LanguageResProxy', {
          r'$type': 'LanguageResProxy',
          'mID': id,
        }),
      ]),
    );
    host.visibility['return hidden\n'] = ['false'];
    final d = round(
      choices: [choiceC(0x40, 40, 4, text: 367345863), choiceC(0x41, 50, 4)],
      extra: [
        sequenceN(
          50,
          0,
          lifetime: 3,
          elements: [
            child(
              ChildKind.sequenceElement,
              0x51,
              41,
              50,
              visibility: visScript('hidden'),
              props: text(111),
              repeat: 2,
              playPosition: 1,
            ),
            child(
              ChildKind.sequenceElement,
              0x52,
              42,
              50,
              props: text(222),
              repeat: 2,
              playPosition: 1,
            ),
          ],
        ),
      ],
    );
    final c = m.choices(toChoices(d));
    expect(c.last.props[kDisplayText.crc]!.value, containsPair('mID', 222));
  });

  // Registration's Evaluation A: a
  // choice whose link reaches no visible node with class-flag bit 0 is not
  // registered — once its Conditional's cases are all hidden (or died), the
  // choice drops out (Ep108 env_snowyVillage, Clutch's topics).
  test('a choice whose Conditional has no visible case is not registered', () {
    host.visibility['return hidden\n'] = ['false'];
    final d = round(
      choices: [choiceC(0x40, 40, 4, text: 367345863), choiceC(0x41, 50, 4)],
      extra: [
        condN(50, [
          child(
            ChildKind.conditionalCase,
            0x51,
            41,
            50,
            visibility: visScript('hidden'),
          ),
          child(
            ChildKind.conditionalCase,
            0x52,
            42,
            50,
            visibility: visScript('hidden'),
          ),
        ], 0),
      ],
    );
    final id = toChoices(d);
    expect(m.choices(id).map((e) => e.objectId), ['dlg_id: 64']);
  });
}
