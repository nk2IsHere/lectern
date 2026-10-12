import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/builders.dart';
import 'support/fake_host.dart';

ExitNode exitN(int id, int next) =>
    ExitNode(hdr(id, next: next == 0 ? none : link(next)));

ExchangeNode lineExchange(
  int id,
  String chore,
  int next,
  int langId, {
  FlowVisibility vis = FlowVisibility.always,
}) => ExchangeNode(
  hdr(id, next: next == 0 ? none : link(next), visibility: vis),
  priority: 9900,
  chore: FlowHandle(symbolOf(chore), chore),
  entries: const [(id: 1, type: 1)],
  lines: ExchangeLines(
    nextUid: 2,
    lines: [ExchangeLine(key: 1, uid: 1, id: id + 1000, langId: langId)],
  ),
);

void main() {
  late FakeHost host;
  late DlgManager m;
  setUp(() {
    host = FakeHost();
    m = DlgManager(host);
  });

  group('strip (0x64a840)', () {
    test("removes directions with the dossier's example", () {
      expect(
        stripDirections(
          '[pickup3]{SternA}{body-StandA}And if I did this {NormalA}right, ok',
        ),
        'And if I did this right, ok',
      );
    });
    test('takes one adjacent space, none after a full stop', () {
      expect(stripDirections('Hello [x] world'), 'Hello world');
      expect(stripDirections('End. [x] Next'), 'End.  Next');
      expect(stripDirections('  [a]  '), '');
      expect(stripDirections('no ] pair ['), 'no ] pair [');
    });
  });

  group('DlgEvaluateToNode', () {
    final d = doc([
      startN(1, 'go', 2),
      exitN(2, 3),
      textN(3, 0),
      startN(10, 'ex', 11),
      exchangeN(11, 'a.chore', 12),
      textN(12, 0),
    ]);

    test('mode 2 halts at an Exit; mode 3 walks past it', () {
      expect(
        m.evaluate(d, const DlgStartName(0), 'text', update: false),
        isNull,
      );
      final go = DlgStart.parse('go')!;
      expect(m.evaluate(d, go, 'exit', update: false)?.nodeId, 2);
      expect(m.evaluate(d, go, 'text', update: false), isNull);
      final r = m.evaluate(d, go, 'text', update: true)!;
      expect((r.nodeId, r.typeName, identical(r.dlg, d)), (3, 'text', true));
    });

    test('mode 2 counts nothing; mode 3 counts what it passes', () {
      final go = DlgStart.parse('go')!;
      m.evaluate(d, go, 'text', update: false);
      expect(m.state.executions(1), 0);
      m.evaluate(d, go, 'text', update: true);
      expect((m.state.executions(1), m.state.executions(2)), (1, 1));
    });

    test('a found Exchange is stopped before it plays; no callbacks fire', () {
      m.setNodeCallback(begin: true, type: 'exchange', function: 'OnEx');
      m.addDialogBeginCallback('Begin');
      final r = m.evaluate(d, DlgStart.parse('ex')!, 'exchange', update: false);
      expect(r?.nodeId, 11);
      expect(host.lines('play'), isEmpty);
      expect(host.lines('do'), isEmpty);
      expect(host.lines('call'), isEmpty);
      expect(m.instanceIds, isEmpty);
    });

    test('consumes one context id, none when the start is unknown', () {
      final a = m.newContextId();
      m.evaluate(d, DlgStart.parse('go')!, 'exit', update: false);
      m.evaluate(d, DlgStart.parse('nope')!, 'exit', update: false);
      expect(m.newContextId(), a + 2);
    });

    test('"all" matches the first node visited', () {
      expect(
        m.evaluate(d, DlgStart.parse('go')!, 'all', update: false)?.nodeId,
        1,
      );
    });

    test('a Jump counts in mode 2 and is followed', () {
      final j = doc([
        startN(1, 'go', 2),
        jumpN(2, 0, to: 'there'),
        startN(5, 'there', 6),
        textN(6, 0),
      ]);
      final r = m.evaluate(j, DlgStart.parse('go')!, 'text', update: false);
      expect(r?.nodeId, 6);
      expect((m.state.executions(2), m.state.executions(6)), (1, 0));
    });

    test(
      'a Conditional fires its case callback and kills a diesOff case only in mode 3',
      () {
        final c = doc([
          startN(1, 'go', 2),
          condN(2, [
            child(
              ChildKind.conditionalCase,
              20,
              3,
              2,
              visibility: const FlowVisibility(diesOff: true),
            ),
          ], 0),
          textN(3, 0),
        ]);
        m.setNodeCallback(
          begin: true,
          type: 'conditional child',
          function: 'OnCase',
        );
        m.evaluate(c, DlgStart.parse('go')!, 'text', update: false);
        expect(host.lines('do'), isEmpty);
        expect(m.state.died(20), isFalse);
        expect(
          m.evaluate(c, DlgStart.parse('go')!, 'text', update: true)?.nodeId,
          3,
        );
        expect(host.lines('do'), hasLength(1));
        expect(m.state.died(20), isTrue);
      },
    );
  });

  group('child starts and First Line', () {
    final d = doc([
      choicesN(1, [choiceC(10, 2, 1), choiceC(11, 0, 1)], 0),
      exchangeN(2, 'skip.chore', 3, vis: visScript('false')),
      lineExchange(3, 'say.chore', 0, 777),
    ]);
    setUp(() => host.visibility['return false\n'] = ['false']);

    test(
      "DlgRun of a choice child runs its chain and uses its inputs' ids",
      () {
        final before = m.state.nextInputId;
        final id = m.run(d, DlgStartId(10));
        expect(id, greaterThan(0));
        expect(m.state.nextInputId, before + 1);
        expect(m.state.inputs, isEmpty);
        m.update();
        expect(host.lines('play'), ['play say.chore @9900']);
        final empty = m.run(d, DlgStartId(11));
        expect(empty, -1);
      },
    );

    test("a choice's first line is the first visible Exchange's (mode 2)", () {
      final a = m.newContextId();
      final inputs = m.state.nextInputId;
      expect(
        m.firstLineLangId(d, (d.node(1)! as ChoicesNode).choices.first),
        777,
      );
      expect(m.newContextId(), a + 2);
      expect(m.state.nextInputId, inputs + 1);
      expect(m.state.executions(2) + m.state.executions(3), 0);
    });
  });

  group('stop, stop-after, pause, leaves', () {
    test('DlgStop fires the finished callbacks unless told not to', () {
      final d = doc([
        startN(1, 'go', 2),
        waitN(2, const [InputCondition(nullDlgObjId)], 0),
      ]);
      final a = m.run(d, DlgStart.parse('go')!);
      final b = m.run(d, DlgStart.parse('go')!);
      final log = <String>[];
      m.onFinished(a, () => log.add('a'));
      m.onFinished(b, () => log.add('b'));
      m.update();
      m.stop(a, fire: false);
      m.stop(b);
      expect(log, ['b']);
    });

    test('the chain end fires the finished callbacks before dialog-end', () {
      final d = doc([startN(1, 'go', 0)]);
      m.addDialogEndCallback('End');
      final id = m.run(d, DlgStart.parse('go')!);
      m.onFinished(id, () => host.log.add('finished'));
      m.update();
      expect(
        host.log.where((l) => l == 'finished' || l.startsWith('call End')),
        ['finished', 'call End($id)'],
      );
    });

    test('stop-after ends the instance when the current node completes', () {
      final d = doc([
        startN(1, 'go', 2),
        exchangeN(2, 'a.chore', 3),
        textN(3, 0),
      ]);
      final id = m.run(d, DlgStart.parse('go')!);
      m.update();
      m.stopAfterNodeCompletes(id, true);
      host.frame(2);
      m.update();
      host.frame(0.1);
      m.update();
      expect(m.isRunning(id), isFalse);
      expect(m.state.executions(3), 0);
    });

    test(
      'pause skips the instance and pauses its Exchange and Time conditions',
      () {
        final d = doc([
          startN(1, 'go', 2),
          exchangeN(2, 'a.chore', 3),
          waitN(3, const [
            TimeCondition(nullDlgObjId, durationClass: 1, seconds: 1),
          ], 0),
        ]);
        final id = m.run(d, DlgStart.parse('go')!);
        m.update();
        m.setPaused(id, true);
        expect(host.controllers.single.paused, isTrue);
        m.setPaused(id, false);
        expect(host.controllers.single.paused, isFalse);
        host.frame(2);
        m.update();
        host.frame(0.1);
        m.update();
        m.update();
        m.setPaused(id, true);
        host.frame(5);
        m.update();
        m.setPaused(id, false);
        host.frame(0.5);
        m.update();
        expect(m.isRunning(id), isTrue);
        host.frame(0.6);
        m.update();
        expect(m.isRunning(id), isFalse);
      },
    );

    test("the current node is the leaf of a Conditional's nested chain", () {
      final d = doc([
        startN(1, 'go', 2),
        condN(2, [caseC(20, 3, 2)], 0),
        exchangeN(3, 'a.chore', 0),
      ]);
      final id = m.run(d, DlgStart.parse('go')!);
      expect(m.currentNode(id)?.id, 1);
      expect(m.currentPlaybackController(id), isNull);
      m.update();
      expect(m.currentNode(id)?.id, 3);
      expect(m.currentPlaybackController(id), same(host.controllers.single));
    });

    test('isObjVisible consumes a context id and tests the object', () {
      final d = doc([startN(1, 'go', 2), textN(2, 0, vis: visScript('false'))]);
      host.visibility['return false\n'] = ['false'];
      final a = m.newContextId();
      expect(m.isObjVisible(d, DlgStartId(1)), isTrue);
      expect(m.isObjVisible(d, DlgStartId(2)), isFalse);
      expect(m.isObjVisible(d, DlgStartId(99)), isFalse);
      expect(m.newContextId(), a + 3);
    });
  });

  group('DlgCollectNodesOfType', () {
    final d = doc([
      startN(1, 'go', 2),
      exchangeN(2, 'a.chore', 3),
      choicesN(3, [choiceC(30, 7, 3)], 4),
      exchangeN(4, 'b.chore', 5),
      exitN(5, 6),
      exchangeN(6, 'c.chore', 0),
      exchangeN(7, 'in.chore', 0),
    ]);
    List<int>? ids(List<(FlowDoc, int)>? r) => r?.map((e) => e.$2).toList();

    test('every visible match in visit order, past Choices, up to an Exit', () {
      final go = DlgStart.parse('go')!;
      expect(ids(m.collect(d, go, 'exchange', update: false)), [2, 4]);
      expect(ids(m.collect(d, go, 'choices', update: false)), [3]);
      // Mode 3 walks past the Exit.
      expect(ids(m.collect(d, go, 'exchange', update: true)), [2, 4, 6]);
      expect(host.lines('play'), isEmpty);
    });

    test('null when nothing matches; children are never collected', () {
      final go = DlgStart.parse('go')!;
      expect(m.collect(d, go, 'text', update: false), isNull);
      expect(ids(m.collect(d, go, 'all', update: false)), [1, 2, 3, 4, 5]);
    });

    test('one context id; none for an unknown start or type', () {
      final a = m.newContextId();
      m.collect(d, DlgStart.parse('go')!, 'text', update: false);
      m.collect(d, DlgStart.parse('nope')!, 'exchange', update: false);
      m.collect(d, DlgStart.parse('go')!, 'bogus', update: false);
      expect(m.newContextId(), a + 2);
    });
  });
}
