import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/builders.dart';
import 'support/fake_host.dart';

void main() {
  late FakeHost host;
  late DlgManager m;
  setUp(() {
    host = FakeHost();
    m = DlgManager(host);
  });

  void frame() {
    host.frame(1 / 30);
    m.update();
  }

  int start(FlowDoc d) => m.run(d, DlgStart.parse('cs_test')!);

  test('an invisible node is skipped: no callback, no count, no thread', () {
    host.visibility['return false\n'] = ['false'];
    m.setNodeCallback(begin: true, type: 'all', function: 'a');
    start(
      doc([
        startN(1, 'cs_test', 2),
        scriptN(2, 'A()', 3, vis: visScript('false')),
        markerN(3, 0),
      ]),
    );
    frame();
    expect(host.lines('script'), isEmpty);
    expect(m.state.executions(2), 0);
    expect(host.lines('do'), [
      'do a("test.dlog", "dlg_id: 1", 1, 0);',
      'do a("test.dlog", "dlg_id: 3", 1, 0);',
    ]);
    // Skipped in advance's walk: evaluated once.
    expect(host.lines('vis'), ['vis return false\n']);
  });

  test('the chunk: trimmed, "return " added unless present', () {
    final c = DlgManager(host);
    expect(c.isVisible(visScript('  x  '), 1), isTrue);
    expect(c.isVisible(visScript('if y then return 1 end'), 2), isTrue);
    expect(c.isVisible(visScript('Return x'), 3), isTrue);
    expect(host.lines('vis'), [
      'vis return x\n',
      'vis if y then return 1 end',
      'vis return Return x\n',
    ]);
  });

  test(
    'hidden iff any result is false or nil (case-insensitive); errors are visible',
    () {
      host.visibility
        ..['return a\n'] = ['true', 'NIL']
        ..['return b\n'] = ['FAILED']
        ..['return c\n'] = []
        ..['return d\n'] = ['False'];
      expect(
        [
          for (final s in ['a', 'b', 'c', 'd']) m.isVisible(visScript(s), 1),
        ],
        [false, true, true, false],
      );
    },
  );

  test('a rule-hidden node still runs its script', () {
    const k = FlowSym(0x1000, 'A');
    host.properties.seed('logic_game', k, 'int32', 0);
    final hidden = rule(conditions: logicGroup(1, 'logic_game', k, 'int32', 1));
    expect(m.isVisible(visRule(hidden, script: 'x'), 1), isFalse);
    expect(host.lines('vis'), ['vis return x\n']);
  });

  test('diesOff: once, across instances, until the state is cleared', () {
    final d = doc([
      startN(1, 'cs_test', 2),
      scriptN(2, 'Once()', 0, vis: const FlowVisibility(diesOff: true)),
    ]);
    start(d);
    frame();
    start(d);
    frame();
    expect(host.lines('script'), ['script Once()']);
    expect(m.state.died(2), isTrue);
    m.state.clear();
    start(d);
    frame();
    expect(host.lines('script'), ['script Once()', 'script Once()']);
  });

  test('evaluation count: look-ahead, status 1, then each update prologue', () {
    host.scriptsFinishAtOnce = false;
    final id = start(
      doc([
        startN(1, 'cs_test', 2),
        scriptN(2, 'B()', 0, blocking: true, vis: visScript('v')),
      ]),
    );
    frame();
    expect(host.lines('vis'), hasLength(3));
    frame();
    frame();
    expect(host.lines('vis'), hasLength(5));
    host.threads.single.finished = true;
    frame();
    expect(host.lines('vis'), hasLength(6));
    expect(m.isRunning(id), isFalse);
  });

  test(
    "a choice's downstream flags: visible iff its chain reaches a node of a named type",
    () {
      // Bit t - 1 names type id t: 8 is Exchange (4), 0x2000 Notes (14).
      FlowVisibility down(int flags) => FlowVisibility(
        downstreamNodeTypeFlags: flags,
        downstreamMaxNodeEvals: -999,
      );
      final d = doc([
        choicesN(1, [
          choiceC(10, 2, 1, vis: down(8)),
          choiceC(11, 2, 1, vis: down(0x2000)),
        ], 0),
        startN(2, 'DialogMode', 3),
        condN(3, [caseC(30, 4, 3)], 0),
        exchangeN(4, 'grid.chore', 0),
      ]);
      final before = m.newContextId();
      expect(m.isVisible(down(8), 10, dlg: d), isTrue);
      expect(m.isVisible(down(0x2000), 11, dlg: d), isFalse);
      // Each test runs one throw-away evaluation, which takes a context id.
      expect(m.newContextId(), before + 3);
      expect(host.lines('warn'), isEmpty);
    },
  );

  test(
    'a start node with a script is checked once at status 1 (no look-ahead, no prologue)',
    () {
      start(doc([startN(1, 'cs_test', 0, vis: visScript('s'))]));
      frame();
      expect(host.lines('vis'), ['vis return s\n']);
    },
  );
}
