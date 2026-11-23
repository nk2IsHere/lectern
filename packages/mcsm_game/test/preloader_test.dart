import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_game/mcsm_game.dart'
    show GameSessionFrame, Preloader, symbolOfLua;
import 'package:prismarine_jobs/prismarine_jobs.dart';
import 'package:test/test.dart';

import 'api_dialog_test.dart' show testFlow;
import 'support/session_fixture.dart';

// perf spec R4 B-c: the preloader feeds the job pool from S1's own preload
// calls and from chores' contents; the game's logic never sees it.
void main() {
  late SessionFixture f;
  setUp(
    () => f = SessionFixture(
      preload: true,
      prepare: (fx) {
        fx.json('flows/t.flow.json', testFlow().toJson());
        fx.chore(
          'nested.chore',
          chore('nested.chore', 1, [
            resource(
              resName: '7777777777777777',
              file: 'short.chore',
              typeCrc: TypeCrc.chore,
            ),
          ], []),
        );
        fx.chore(
          'sounds.chore',
          chore('sounds.chore', 1, [
            resource(resName: 'aaaaaaaaaaaaaaaa', typeCrc: TypeCrc.soundEvent),
            resource(resName: 'bbbbbbbbbbbbbbbb', typeCrc: TypeCrc.languageRes),
            resource(
              resName: '7777777777777777',
              file: 'voiced.chore',
              typeCrc: TypeCrc.chore,
            ),
          ], []),
        );
        fx.chore(
          'ui_action_promptShow.chore',
          chore('ui_action_promptShow.chore', 1, [], []),
        );
        fx.chore('ui_actionBar.chore', chore('ui_actionBar.chore', 1, [], []));
        fx.chore(
          'voiced.chore',
          chore('voiced.chore', 1, [
            resource(resName: 'cccccccccccccccc', typeCrc: TypeCrc.languageRes),
          ], []),
        );
      },
    ),
  );
  tearDown(() => f.close());

  Future<List<String>> loadsAfterIdle(void Function(SliceIndex s) use) async {
    final s = f.session.slice;
    await s.jobs!.idle();
    final loads = <String>[];
    s.onLoad = (kind, name, ms) => loads.add('$kind $name');
    use(s);
    return loads;
  }

  test('DlgPreload prefetches the chores of the node chain (an exchange; '
      'choices children); unknown dialogs and nodes are no-ops', () async {
    f.run('''
      DlgPreload("t", "go")
      DlgPreload("t", "ch")
      DlgPreload("missing", "go")
      DlgPreload("t", "no such node")
    ''');
    final loads = await loadsAfterIdle((s) {
      expect(s.chore('long.chore'), isNotNull);
      expect(s.chore('short.chore'), isNotNull);
    });
    expect(loads, isEmpty, reason: 'both were prefetched');
  });

  test('a prefetched chore chains its nested chores', () async {
    f.session.preloader!.choreFile('nested.chore');
    final loads = await loadsAfterIdle((s) {
      expect(s.chore('nested.chore'), isNotNull);
      expect(s.chore('short.chore'), isNotNull);
    });
    expect(loads, isEmpty);
  });

  // Audio preload spec: the sound resources of what the preloader reaches,
  // again when it is reached again (the audio cache is scene scoped).
  test('the preloader reports the sound and voice resources of the chores '
      'it reaches, nested ones included, each time they are reached', () async {
    final heard = <String>[];
    final p = f.session.preloader!..onAudio = (r) => heard.add(r.nameCrc);
    p.choreFile('sounds.chore');
    await f.session.slice.jobs!.idle();
    await f.session.slice.jobs!.idle();
    expect(heard.toSet(), {
      'aaaaaaaaaaaaaaaa',
      'bbbbbbbbbbbbbbbb',
      'cccccccccccccccc',
    });
    heard.clear();
    expect(p.choreFile('sounds.chore'), isFalse);
    expect(heard.toSet(), {
      'aaaaaaaaaaaaaaaa',
      'bbbbbbbbbbbbbbbb',
      'cccccccccccccccc',
    });
  });

  // QuickTimeEvent_UI.lua builds its prompt chores' names on the QTE's
  // first frame; the UI scene's own chores are parsed when it is added.
  test('an added UI scene prefetches its own chores', () async {
    f.session.preloader!.uiScene('ui_action.scene');
    final loads = await loadsAfterIdle((s) {
      expect(s.chore('ui_action_promptShow.chore'), isNotNull);
      s.chore('ui_actionBar.chore');
    });
    expect(loads, ['chore ui_actionbar.chore'], reason: 'another scene\'s');
  });

  test('a chore parsed before the preloader reached it still reports its '
      'sounds', () {
    final heard = <String>[];
    f.session.slice.chore('voiced.chore');
    f.session.preloader!
      ..onAudio = ((r) => heard.add(r.nameCrc))
      ..choreFile('voiced.chore');
    expect(heard, ['cccccccccccccccc']);
  });

  // Perf (hitches at cuts): the dialog lookahead walks every branch ahead
  // of the current node and frees the branches the dialog didn't take.
  group('the dialog lookahead', () {
    late Preloader p;
    late SliceIndex s;
    final doc = testFlow();
    setUp(() {
      p = f.session.preloader!;
      s = f.session.slice;
    });

    test('a Choices node prefetches every outcome\'s chores', () async {
      p.lookAhead(1, doc, doc.node(21)!);
      final loads = await loadsAfterIdle((s) {
        expect(s.chore('short.chore'), isNotNull);
      });
      expect(loads, isEmpty);
    });

    test('the outcome not taken is freed; it loads again if asked', () async {
      p.lookAhead(1, doc, doc.node(21)!);
      await s.jobs!.idle();
      expect(s.unusedBytes, greaterThan(0));
      // The other choice was taken: its node reaches no chore.
      final choices = (doc.node(21)! as ChoicesNode).choices;
      p.choiceTaken(1, doc, choices, 1);
      p.lookAhead(1, doc, doc.node(31)!);
      expect(p.evicted, 1);
      expect(s.unusedBytes, 0);
      final loads = await loadsAfterIdle((s) => s.chore('short.chore'));
      expect(loads, ['chore short.chore']);
    });

    test(
      'an ended instance\'s chores stay parsed (dialogs run again)',
      () async {
        p.lookAhead(1, doc, doc.node(21)!);
        await s.jobs!.idle();
        p.endLookAhead(1);
        expect(p.evicted, 0);
        final loads = await loadsAfterIdle((s) => s.chore('short.chore'));
        expect(loads, isEmpty);
      },
    );

    test('what the game used, or another signal asked for, stays', () async {
      p.lookAhead(1, doc, doc.node(21)!);
      p.lookAhead(2, doc, doc.node(2)!);
      await s.jobs!.idle();
      s.chore('short.chore');
      // DlgPreload's own chain pins long.chore.
      p.dialog(doc, doc.node(1), null);
      p.endLookAhead(1);
      p.endLookAhead(2);
      expect(p.evicted, 0);
      final loads = await loadsAfterIdle((s) {
        s.chore('short.chore');
        s.chore('long.chore');
      });
      expect(loads, isEmpty);
    });

    test('a freed chore takes what it chained along, unless used', () async {
      final chained = FlowDoc.fromJson(
        testFlow().toJson()
          ..['nodes'] = [
            for (final n in testFlow().nodes)
              if (n.id == 30)
                ExchangeNode(
                  NodeHeader(
                    id: 30,
                    name: FlowSym.zero,
                    next: FlowLink(nullDlgObjId, 1),
                    props: FlowObjectProps.none,
                  ),
                  priority: 9900.7,
                  chore: FlowHandle(
                    symbolOfLua('nested.chore'),
                    'nested.chore',
                  ),
                  entries: const [],
                ).toJson()
              else
                n.toJson(),
          ],
      );
      p.lookAhead(1, chained, chained.node(21)!);
      await s.jobs!.idle();
      await s.jobs!.idle();
      p.choiceTaken(1, chained, (chained.node(21)! as ChoicesNode).choices, 1);
      p.lookAhead(1, chained, chained.node(31)!);
      expect(p.evicted, 2, reason: 'nested.chore and the short.chore it nests');
      expect(s.unusedBytes, 0);
    });

    // Ep102 cs_arrival: the last shot sits in a Conditional's case; when
    // the case ends, the Conditional's next runs (a Wait, then a Jump to
    // the QTE timer). The chain's owners' continuations are ahead too.
    test(
      'a node inside a child chain reaches what follows its owner',
      () async {
        final base = testFlow();
        final nested = FlowDoc.fromJson(
          base.toJson()
            ..['nodes'] = [
              for (final n in base.nodes)
                if (n.id == 31)
                  TextNode(
                    NodeHeader(
                      id: 31,
                      prev: FlowLink(0x51, 2),
                      props: FlowObjectProps.none,
                    ),
                    langId: 1,
                  ).toJson()
                else if (n.id == 12)
                  ExchangeNode(
                    NodeHeader(
                      id: 12,
                      next: FlowLink(nullDlgObjId, 1),
                      props: FlowObjectProps.none,
                    ),
                    priority: 9900.7,
                    chore: FlowHandle(symbolOfLua('long.chore'), 'long.chore'),
                    entries: const [],
                  ).toJson()
                else
                  n.toJson(),
            ],
        );
        p.lookAhead(1, nested, nested.node(31)!);
        final loads = await loadsAfterIdle((s) => s.chore('long.chore'));
        expect(loads, isEmpty, reason: 'the Choices node 21 goes on to 12');
      },
    );

    test('past its budget it asks for nothing more', () async {
      p.lookAheadBytes = 0;
      p.lookAhead(1, doc, doc.node(21)!);
      final loads = await loadsAfterIdle((s) => s.chore('short.chore'));
      expect(loads, ['chore short.chore']);
    });

    test('a Logic node\'s actions reach the chores they set', () async {
      final logic = LogicNode(
        NodeHeader(
          id: 60,
          name: FlowSym.zero,
          next: FlowLink(nullDlgObjId, 1),
          props: FlowObjectProps.none,
        ),
        rule: FlowRule(
          name: '',
          runtimePropName: '',
          flags: 0,
          agentCategory: '',
          conditions: _group(const []),
          actions: _group([
            LogicItem(
              agent: 'group_crowd',
              name: 'group_crowd',
              props: FlowPropertySet(
                props: [
                  FlowProp(
                    FlowSym(
                      symbolOfLua('Walk Animation - Idle'),
                      'Walk Animation - Idle',
                    ),
                    'AnimOrChore',
                    {
                      r'$type': 'AnimOrChore',
                      'mhAnim': {r'$handle': '0000000000000000'},
                      'mhChore': {
                        r'$handle': '1111111111111111',
                        'file': 'short.chore',
                      },
                    },
                  ),
                ],
              ),
              negate: const [],
              comparison: const [],
              action: const [],
            ),
          ]),
          elseActions: _group(const []),
        ),
      );
      final d = FlowDoc.fromJson(
        testFlow().toJson()
          ..['nodes'] = [
            for (final n in testFlow().nodes) n.toJson(),
            logic.toJson(),
          ],
      );
      p.lookAhead(1, d, d.node(60)!);
      final loads = await loadsAfterIdle((s) => s.chore('short.chore'));
      expect(loads, isEmpty);
    });

    // Ep102 NetherTransition: a Logic node sets the Ghast's "Combat Enemy -
    // Dialog On Death By Damage" to cs_killedGhastWithArrow, which
    // CombatGhastAI.lua runs by name when the ghast dies.
    test(
      'a Logic node that names a node of the dialog reaches its chores',
      () async {
        final logic = LogicNode(
          NodeHeader(
            id: 60,
            next: FlowLink(nullDlgObjId, 1),
            props: FlowObjectProps.none,
          ),
          rule: FlowRule(
            name: '',
            runtimePropName: '',
            flags: 0,
            agentCategory: '',
            conditions: _group(const []),
            actions: _group([
              LogicItem(
                agent: 'Ghast',
                name: 'Ghast',
                props: FlowPropertySet(
                  props: [
                    FlowProp(
                      FlowSym(
                        symbolOfLua('Combat Enemy - Dialog On Death By Damage'),
                        'Combat Enemy - Dialog On Death By Damage',
                      ),
                      'String',
                      'go',
                    ),
                  ],
                ),
                negate: const [],
                comparison: const [],
                action: const [],
              ),
            ]),
            elseActions: _group(const []),
          ),
        );
        final d = FlowDoc.fromJson(
          testFlow().toJson()
            ..['nodes'] = [
              for (final n in testFlow().nodes) n.toJson(),
              logic.toJson(),
            ],
        );
        p.lookAhead(1, d, d.node(60)!);
        final loads = await loadsAfterIdle((s) => s.chore('long.chore'));
        expect(loads, isEmpty, reason: 'node "go" plays long.chore');
      },
    );
  });

  test('without preload a session has no pool (headless runs as before)', () {
    final plain = SessionFixture();
    expect(plain.session.slice.jobs, isNull);
    expect(plain.session.preloader, isNull);
    plain.close();
  });

  // Review B-1: what a background warm chains stays background (the one
  // background worker, the budget), so DlgPreload isn't queued behind it.
  test('a warmed chore chains its children at background priority', () async {
    final stats = <JobStats>[];
    f.session.onJobStats = stats.add;
    // The session doesn't warm in play (budget 0): a warming preloader of
    // its own over the session's slice.
    final slice = f.session.slice;
    final p = Preloader(slice, () => const [], budgetBytes: 1 << 30);
    slice.onPrefetched = (kind, name, chore, priority) {
      if (chore != null) p.chore(chore, priority: priority);
    };
    p.choreFile('nested.chore', priority: JobPriority.background);
    await f.session.slice.jobs!.idle();
    final short = stats.where((s) => s.label.contains('short.chore'));
    expect(short, isNotEmpty);
    expect(short.map((s) => s.priority).toSet(), {JobPriority.background});
  });

  // Review B-2: closing the session stops preloading for good.
  test('stopPreloading closes the pool and detaches the slice', () async {
    final s = f.session;
    final pool = s.slice.jobs!;
    s.stopPreloading();
    expect(pool.closed, isTrue);
    expect(s.slice.jobs, isNull);
    expect(s.slice.onPrefetched, isNull);
    // A prefetch afterwards is a no-op (no pool).
    await s.slice.prefetchChore('long.chore');
  });

  // Review B-4: preloading is best-effort; it never breaks the game.
  test('a preloader whose prefetch throws does not throw', () {
    final p = Preloader(_ThrowingSlice(f.session.slice.root), () => const []);
    p.chore(f.session.slice.chore('nested.chore')!);
  });

  // Review B-minor-1: without a preloader DlgPreload touches nothing (a
  // malformed dialog isn't even parsed).
  test('DlgPreload without preloading does not load the dialog', () {
    final plain = SessionFixture(
      prepare: (fx) => fx.json('flows/bad.flow.json', {'nope': 1}),
    );
    plain.run('DlgPreload("bad", "go"); rec("ok")');
    expect(plain.out, ['ok']);
    plain.close();
  });
}

LogicGroup _group(List<LogicItem> items) => LogicGroup(
  operator: 0,
  items: items,
  groups: const [],
  groupOperator: 0,
  type: 0,
  name: '',
);

class _ThrowingSlice extends SliceIndex {
  _ThrowingSlice(super.root);
  @override
  Future<void> prefetchChore(
    String file, {
    JobPriority priority = JobPriority.preload,
  }) => throw StateError('io');
}
