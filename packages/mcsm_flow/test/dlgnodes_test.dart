// Sequence, Exit and Chore nodes (docs/formats/dialog-runtime.md, "Sequence",
// "Exit", "Chore").
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:test/test.dart';

import 'support/builders.dart';
import 'support/fake_host.dart';

void main() {
  late FakeHost host;
  late DlgManager m;

  /// Draws for a Shuffle; null = the default xorshift128.
  List<int>? draws;
  var drawn = 0;

  setUp(() {
    host = FakeHost();
    draws = null;
    drawn = 0;
    m = DlgManager(
      host,
      random: () {
        final d = draws;
        if (d == null) throw StateError('unexpected draw');
        return d[drawn++];
      },
    );
    m.setNodeCallback(begin: true, type: 'all', function: 'a');
    m.setNodeCallback(begin: false, type: 'all', function: 'z');
  });

  void frame() {
    host.frame(1 / 30);
    m.update();
  }

  int start(FlowDoc d, [String name = 'cs_test']) =>
      m.run(d, DlgStart.parse(name)!);

  List<String> ids(String fn) => [
    for (final l in host.lines('do $fn('))
      l.split('"dlg_id: ')[1].split('"')[0],
  ];

  /// The begun node ids since the last call.
  var seen = 0;
  List<String> begunSince() {
    final all = ids('a');
    final r = all.sublist(seen);
    seen = all.length;
    return r;
  }

  setUp(() => seen = 0);

  /// Start → Sequence 2 (elements 0x51.. → Text 10, 20, 30 …) → Marker 3.
  FlowDoc seqDoc(
    List<FlowChild> elements, {
    int playback = 1,
    int lifetime = 1,
    List<FlowNode> extra = const [],
  }) => doc([
    startN(1, 'cs_test', 2),
    sequenceN(2, 3, elements: elements, playback: playback, lifetime: lifetime),
    markerN(3, 0),
    for (final e in elements)
      if (extra.every((n) => n.id != e.link.id)) textN(e.link.id, 0),
    ...extra,
  ]);

  /// One visit: run the start to its end; the element chains begun.
  List<String> visit(FlowDoc d) {
    start(d);
    frame();
    return [
      for (final id in begunSince())
        if (id != '1' && id != '2' && id != '3') id,
    ];
  }

  List<String> visits(FlowDoc d, int n) => [
    for (var i = 0; i < n; i++) ...visit(d),
  ];

  group('Sequence', () {
    test('eOne plays an element once (remaining = the enum value − 1, dec '
        'eax at 0x9712e2); repeat-final repeats the last forever', () {
      final d = seqDoc(lifetime: 3, [elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      expect(visits(d, 6), ['10', '20', '20', '20', '20', '20']);
      final s = m.state.sequences[2]!;
      expect((s.index, s.finished, s.usesInCycle), (1, false, 6));
      expect([for (final e in s.elems) e.remaining], [0, -1]);
    });

    test('a single sequence runs out: later visits pass straight on', () {
      final d = seqDoc(lifetime: 2, [elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      expect(visits(d, 6), ['10', '20']);
      final s = m.state.sequences[2]!;
      expect((s.finished, s.completeCycles, s.index), (true, 1, 0));
      // The Sequence and the Marker after it still begin and count.
      expect(m.state.executions(2), 6);
      expect(m.state.executions(3), 6);
    });

    test('looping rebuilds at the end; complete cycles count', () {
      final d = seqDoc(lifetime: 1, [elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      expect(visits(d, 9), [
        '10', '20', '10', '20', '10', '20', '10', '20', '10', //
      ]);
      expect(m.state.sequences[2]!.completeCycles, 4);
    });

    test('eIndefinitely holds its element; eTwo plays twice', () {
      final a = seqDoc([elemC(0x51, 10, 2, repeat: 1), elemC(0x52, 20, 2)]);
      expect(visits(a, 4), ['10', '10', '10', '10']);
      m.state.clear();
      final b = seqDoc(lifetime: 2, [
        elemC(0x51, 10, 2, repeat: 3),
        elemC(0x52, 20, 2),
      ]);
      expect(visits(b, 6), ['10', '10', '20']);
    });

    test('play positions: First, then the rest in order, then Last', () {
      final d = seqDoc(lifetime: 2, [
        elemC(0x51, 10, 2, position: 3, repeat: 1),
        elemC(0x52, 20, 2),
        elemC(0x53, 30, 2, position: 2),
      ]);
      // Rebuild order 30, 20, 10; the Last element was eIndefinitely.
      expect(visits(d, 6), ['30', '20', '10', '10', '10', '10']);
    });

    test('an element finished with its plays dies off (NoteExecuted); a '
        'diesOff element is skipped on the next cycle', () {
      final d = seqDoc([
        elemC(0x51, 10, 2, vis: const FlowVisibility(diesOff: true)),
        elemC(0x52, 20, 2),
      ]);
      expect(visits(d, 1), ['10']);
      expect(m.state.died(0x51), isTrue);
      expect(visits(d, 4), ['20', '20', '20', '20']);
    });

    test('invisible elements are skipped; nothing visible: the Sequence is '
        'done at once', () {
      host.visibility['return hide\n'] = ['false'];
      final d = seqDoc([
        elemC(0x51, 10, 2, vis: visScript('hide')),
        elemC(0x52, 20, 2),
      ]);
      expect(visits(d, 3), ['20', '20', '20']);
      final none = seqDoc([elemC(0x51, 10, 2, vis: visScript('hide'))]);
      m.state.clear();
      expect(visits(none, 2), isEmpty);
      // (DlgClearRuntimeState cleared the counts too.)
      expect(m.state.executions(3), 2);
    });

    test('Shuffle draws the order; a cycle never starts with the last '
        'cycle\'s final element (a redraw)', () {
      draws = [1, 0, 0, 1, 0, 1, 7];
      final d = seqDoc(playback: 2, [elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      // Cycle 1 (drawn when the first instance is made): 20, 10. Cycle 2
      // (drawn in visit 2, after 10's only play): the draw of 10, the final
      // shuffle, is redrawn → 20, 10. Visit 4 draws cycle 3.
      expect(visits(d, 4), ['20', '10', '20', '10']);
      expect(drawn, 7);
    });

    test('the state is global by node id and DlgClearRuntimeState resets '
        'it', () {
      final d = seqDoc(lifetime: 2, [elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      expect(visits(d, 1), ['10']);
      // Another manager over the same state continues where it left off.
      final m2 = DlgManager(host, state: m.state);
      m2.run(d, DlgStart.parse('cs_test')!);
      host.frame(1 / 30);
      m2.update();
      expect(m.state.sequences[2]!.finished, isTrue);
      m.state.clear();
      expect(visits(d, 1), ['10']);
    });

    test('a changed element list rebuilds the saved state', () {
      final d = seqDoc([elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      expect(visits(d, 3), ['10', '20', '10']);
      final d2 = seqDoc([elemC(0x53, 30, 2), elemC(0x52, 20, 2)]);
      expect(visits(d2, 2), ['30', '20']);
    });

    test('evaluations: mode 2 plays nothing and keeps the element; mode 3 '
        'uses it', () {
      final d = seqDoc(lifetime: 2, [elemC(0x51, 10, 2), elemC(0x52, 20, 2)]);
      final e = m.evaluate(
        d,
        DlgStart.parse('cs_test')!,
        'text',
        update: false,
      );
      expect(e?.nodeId, 10);
      expect(m.state.sequences[2]!.elems.first.remaining, 1);
      final e3 = m.evaluate(
        d,
        DlgStart.parse('cs_test')!,
        'text',
        update: true,
      );
      expect(e3?.nodeId, 10);
      expect(m.state.sequences[2]!.elems.first.remaining, 0);
      // The evaluation used the element's only play.
      expect(visits(d, 2), ['20']);
    });

    test('an element chain runs nested: the leaf is its node and its '
        'controller the current one', () {
      final d = seqDoc(
        [elemC(0x51, 10, 2)],
        extra: [exchangeN(10, 'line.chore', 0)],
      );
      final id = start(d);
      frame();
      expect(m.currentNode(id)?.id, 10);
      expect(m.currentPlaybackController(id), isNotNull);
      for (var i = 0; i < 40 && m.isRunning(id); i++) {
        frame();
      }
      expect(m.isRunning(id), isFalse);
      expect(ids('z'), ['1', '10', '2', '3']);
    });

    test('a Jump in an element jumps the instance and retires the '
        'Sequence: no end callback for either, no Marker 3', () {
      final d = seqDoc(
        [elemC(0x51, 10, 2, repeat: 1)],
        extra: [
          jumpN(10, 0, to: 'cs_other'),
          startN(40, 'cs_other', 0),
        ],
      );
      start(d);
      frame();
      expect(begunSince(), ['1', '2', '10', '40']);
      expect(ids('z'), ['1', '40']);
    });
  });

  group('Exit', () {
    test('run mode: counted, begun, no end callback; the instance ends in '
        'the same frame (dialog-end, retire scripts)', () {
      m.addDialogEndCallback('end');
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          scriptN(2, 'later()', 3, onRetire: true),
          exitN(3),
        ]),
      );
      var finished = false;
      m.onFinished(id, () => finished = true);
      frame();
      expect(m.isRunning(id), isFalse);
      expect(finished, isTrue);
      expect(ids('a'), ['1', '2', '3']);
      expect(ids('z'), ['1', '2']);
      expect(m.state.executions(3), 1);
      expect(host.lines('call'), ['call end($id)']);
      expect(host.log.last, 'do later()');
    });

    test('an Exit in a nested run (a Conditional case) ends the top-level '
        'instance: the chain after the Conditional never runs', () {
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          condN(2, [caseC(0x50, 20, 2)], 3),
          markerN(3, 0),
          markerN(20, 21),
          exitN(21),
        ]),
      );
      frame();
      expect(m.isRunning(id), isFalse);
      expect(ids('a'), ['1', '2', '20', '21']);
      expect(ids('z'), ['1', '20']);
      expect(host.lines('warn'), isEmpty);
    });

    test('an Exit in a Sequence element ends the instance too', () {
      final d = seqDoc([elemC(0x51, 10, 2)], extra: [exitN(10)]);
      final id = start(d);
      frame();
      expect(m.isRunning(id), isFalse);
      expect(ids('a'), ['1', '2', '10']);
      expect(ids('a'), isNot(contains('3')));
    });

    test('evaluations: mode 2 halts at the Exit, mode 3 walks past it', () {
      final d = doc([startN(1, 'cs_test', 2), exitN(2), markerN(3, 0)]);
      expect(
        m
            .evaluate(d, DlgStart.parse('cs_test')!, 'exit', update: false)
            ?.nodeId,
        2,
      );
      expect(m.state.executions(2), 0);
      m.evaluate(d, DlgStart.parse('cs_test')!, 'marker', update: true);
      expect(m.state.executions(2), 1);
    });
  });

  group('DlgManager+0x40', () {
    test('holds the instance only while an Exchange or Chore node plays its '
        'chore (0x96e258/0x96e34d, 0x96991c/0x9699d2), so its lines are '
        "tagged with the dialog's id", () {
      host.manager = m;
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          exchangeN(2, 'cs_1.chore', 3),
          choreN(3, 'bg.chore', 4),
          markerN(4, 0),
        ]),
      );
      for (var i = 0; i < 90 && m.isRunning(id); i++) {
        frame();
      }
      expect(host.lines('play'), ['play cs_1.chore @9900']);
      expect(host.lines('chore'), ['chore bg.chore @100']);
      expect(host.playedInstances, [id, id]);
      expect(m.lastExchangeInstance, -1);
    });
  });

  group('Chore', () {
    test('plays at mPriority; the chain waits for the finished flag', () {
      host.lengths['bg.chore'] = 0.1;
      final id = start(
        doc([startN(1, 'cs_test', 2), choreN(2, 'bg.chore', 3), markerN(3, 0)]),
      );
      frame();
      expect(host.lines('chore'), ['chore bg.chore @100']);
      expect(m.currentPlaybackController(id), isNotNull);
      expect(ids('z'), ['1']);
      for (var i = 0; i < 10 && m.isRunning(id); i++) {
        frame();
      }
      expect(m.isRunning(id), isFalse);
      expect(ids('z'), ['1', '2', '3']);
      expect(m.state.executions(2), 1);
      expect(m.lastExchangeInstance, -1);
    });

    test('a looping chore holds the chain until a stop, which kills it', () {
      final id = start(
        doc([
          startN(1, 'cs_test', 2),
          choreN(2, 'amb.chore', 3, looping: true),
          markerN(3, 0),
        ]),
      );
      for (var i = 0; i < 100; i++) {
        frame();
      }
      expect(m.isRunning(id), isTrue);
      expect(host.lines('chore'), ['chore amb.chore @100 loop']);
      m.stop(id);
      expect(host.controllers.single.killed, isTrue);
    });

    test('evaluations play nothing; mode 3 counts', () {
      final d = doc([
        startN(1, 'cs_test', 2),
        choreN(2, 'bg.chore', 3),
        markerN(3, 0),
      ]);
      m.evaluate(d, DlgStart.parse('cs_test')!, 'marker', update: false);
      expect(m.state.executions(2), 0);
      m.evaluate(d, DlgStart.parse('cs_test')!, 'marker', update: true);
      expect(m.state.executions(2), 1);
      expect(host.lines('chore'), isEmpty);
    });
  });
}
