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

  void frame([double dt = 1 / 30]) {
    host.frame(dt);
    m.update();
  }

  int start(FlowDoc d) => m.run(d, DlgStart.parse('cs_test')!);

  group('Exchange', () {
    test(
      'plays at the truncated priority and completes the update after its end',
      () {
        host.lengths['a.chore'] = 0.1;
        m.setNodeCallback(begin: false, type: 'exchange', function: 'e');
        final id = start(
          doc([
            startN(1, 'cs_test', 2),
            exchangeN(2, 'a.chore', 0, priority: 9900.7),
          ]),
        );
        frame(0.05);
        expect(host.lines('play'), ['play a.chore @9900']);
        expect(m.currentPlaybackController(id), same(host.controllers.single));
        var frames = 1;
        while (m.isRunning(id)) {
          frame(0.05);
          frames++;
        }
        // Created in frame 1; frames 2–3 advance it to its 0.1 s end, frame 4's
        // UpdateAll finishes it and frame 4's dialog update completes it.
        expect(frames, 4);
        expect(host.lines('do'), ['do e("test.dlog", "dlg_id: 2", 1, 1);']);
      },
    );

    test('priority truncates toward zero', () {
      start(
        doc([
          startN(1, 'cs_test', 2),
          exchangeN(2, 'a.chore', 0, priority: -0.5),
        ]),
      );
      frame();
      expect(host.lines('play'), ['play a.chore @0']);
    });

    test('a host with nothing to play: a warning, and the chain goes on', () {
      final h = _NoChoreHost();
      final mm = DlgManager(h);
      mm.run(
        doc([
          startN(1, 'cs_test', 2),
          exchangeN(2, 'a.chore', 3),
          markerN(3, 0),
        ]),
        DlgStart.parse('cs_test')!,
      );
      h.frame(1 / 30);
      mm.update();
      expect(h.lines('warn'), hasLength(1));
      expect(mm.isRunning(1), isFalse);
    });
  });

  test(
    'Idle passes the dialog group, the slot and the resolved style/time',
    () {
      start(
        doc([
          startN(1, 'cs_test', 2),
          idleN(2, 'blocker.chore', 3, slot: 1),
          idleN(
            3,
            'x.chore',
            4,
            slot: 2,
            optTime: 2,
            optStyle: 2,
            timeOverride: 0.5,
            styleOverride: 3,
          ),
          idleN(4, null, 0),
        ]),
      );
      frame();
      expect(host.lines('idle'), [
        'idle DlgContext1/1 blocker.chore style 1 time -1.0',
        'idle DlgContext1/2 x.chore style 3 time 0.5',
        'idle DlgContext1/1 null style 1 time -1.0',
        'idle clear DlgContext1',
      ]);
    },
  );

  group('Script', () {
    test('non-blocking goes on at once; blocking waits for its thread', () {
      host.scriptsFinishAtOnce = false;
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          scriptN(2, 'A()', 3),
          scriptN(3, 'B()', 4, blocking: true),
          markerN(4, 0),
        ]),
      );
      frame();
      expect(host.lines('script'), ['script A()', 'script B()']);
      frame();
      expect(m.currentNode(id)!.id, 3);
      host.threads.last.finished = true;
      frame();
      expect(m.isRunning(id), isFalse);
    });

    test('an empty text runs nothing; on-retire runs after dialog-end', () {
      m.addDialogEndCallback('end');
      start(
        doc([
          startN(1, 'cs_test', 2),
          scriptN(2, '', 3),
          scriptN(3, 'Late()', 0, onRetire: true),
        ]),
      );
      frame();
      expect(host.lines('script'), isEmpty);
      expect(host.log.sublist(host.log.length - 2), [
        'call end(1)',
        'do Late()',
      ]);
    });
  });

  test('Logic executes its rule', () {
    const k = FlowSym(0x1000, 'A');
    host.properties.seed('logic_game', k, 'int32', 1);
    final r = rule(actions: logicGroup(2, 'logic_game', k, 'int32', 2));
    start(doc([startN(1, 'cs_test', 2), logicN(2, r, 0)]));
    frame();
    expect(host.properties.writes, ['logic_game.A=2']);
  });

  group('Wait', () {
    test('time class 1 counts the clock times the time scale', () {
      host.timeScale = 0.5;
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          waitN(2, [
            const TimeCondition(nullDlgObjId, durationClass: 1, seconds: 1),
          ], 0),
        ]),
      );
      var t = 0.0;
      while (m.isRunning(id)) {
        frame(0.125);
        t += 0.125;
      }
      // Created at the first frame; 16 more frames of 0.0625 reach 1 s.
      expect(t, 17 * 0.125);
    });

    test(
      'time class 2 never finishes; a rule condition finishes when its property changes',
      () {
        const k = FlowSym(0x1000, 'A');
        host.properties.seed('logic_game', k, 'int32', 0);
        final forever = start(
          doc([
            startN(1, 'cs_test', 2),
            waitN(2, [
              const TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1),
            ], 0),
          ]),
        );
        final ruled = m.run(
          doc([
            startN(1, 'cs_rule', 2),
            waitN(2, [
              RuleCondition(
                nullDlgObjId,
                rule: rule(
                  conditions: logicGroup(1, 'logic_game', k, 'int32', 1),
                ),
              ),
            ], 0),
          ]),
          DlgStart.parse('cs_rule')!,
        );
        for (var i = 0; i < 10; i++) {
          frame();
        }
        expect((m.isRunning(forever), m.isRunning(ruled)), (true, true));
        host.properties.seed('logic_game', k, 'int32', 1);
        frame();
        expect((m.isRunning(forever), m.isRunning(ruled)), (true, false));
      },
    );
  });

  test('Parallel is unsupported: a named warning and the instance ends', () {
    m
      ..addDialogEndCallback('end')
      ..setNodeCallback(begin: true, type: 'all', function: 'a');
    final id = start(
      doc([startN(1, 'cs_test', 2), parallelN(2, 3), markerN(3, 0)]),
    );
    frame();
    expect(
      host.lines('warn').single,
      contains('unsupported node kind parallel'),
    );
    expect(m.isRunning(id), isFalse);
    expect(host.lines('call'), ['call end(1)']);
    // The chain stops at the Sequence: the Marker after it never begins.
    expect(
      host.lines('do a(').where((l) => l.contains('"dlg_id: 3"')),
      isEmpty,
    );
  });

  test(
    'an unsupported kind inside a nested run terminates the whole instance',
    () {
      m
        ..addDialogEndCallback('end')
        ..setNodeCallback(begin: true, type: 'all', function: 'a');
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          condN(2, [caseC(0x50, 20, 2)], 3),
          markerN(3, 0),
          parallelN(20, 0),
        ]),
      );
      frame();
      expect(
        host.lines('warn').single,
        contains('unsupported node kind parallel'),
      );
      expect(m.isRunning(id), isFalse);
      expect(host.lines('call'), ['call end(1)']);
      expect(
        host.lines('do a(').where((l) => l.contains('"dlg_id: 3"')),
        isEmpty,
      );
    },
  );

  test('execution counts are global by node id', () {
    final d = doc([startN(1, 'cs_test', 2), markerN(2, 0)]);
    start(d);
    start(d);
    frame();
    expect((m.state.executions(1), m.state.executions(2)), (2, 2));
  });
}

class _NoChoreHost extends FakeHost {
  @override
  FlowController? playExchange(ExchangeNode node, int priority) => null;

  @override
  FlowController? playChore(ChoreNode node, int priority) => null;
}
