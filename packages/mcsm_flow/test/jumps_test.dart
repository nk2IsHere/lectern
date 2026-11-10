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
    m.setNodeCallback(begin: true, type: 'all', function: 'a');
  });

  void frame() {
    host.frame(1 / 30);
    m.update();
  }

  int start(FlowDoc d, [String name = 'cs_test']) =>
      m.run(d, DlgStart.parse(name)!);

  /// The node ids whose begin callbacks fired, in order.
  List<String> begun() => [
    for (final l in host.lines('do a(')) l.split('"dlg_id: ')[1].split('"')[0],
  ];

  group('targets', () {
    test('class 1 by name: the first node with that name', () {
      start(
        doc([
          startN(1, 'cs_test', 2),
          jumpN(2, 0, to: 'dup'),
          startN(30, 'dup', 0),
          startN(31, 'dup', 0),
        ]),
      );
      frame();
      expect(begun(), ['1', '2', '30']);
    });

    test(
      'class 1 into another dlog, or the current one when that is not loaded',
      () {
        final other = doc([startN(40, 'there', 0)], dlog: 'other.dlog');
        host.dialogs[symbolOf('other.dlog')] = other;
        start(
          doc([
            startN(1, 'cs_test', 2),
            jumpN(
              2,
              0,
              to: 'there',
              dlg: FlowHandle(symbolOf('other.dlog'), 'other.dlog'),
            ),
          ]),
        );
        frame();
        expect(
          host.lines('do a(').last,
          'do a("other.dlog", "dlg_id: 40", 1, 0);',
        );
        final mm = DlgManager(host);
        mm.setNodeCallback(begin: true, type: 'start', function: 's');
        mm.run(
          doc([
            startN(1, 'cs_test', 2),
            jumpN(
              2,
              0,
              to: 'there',
              dlg: const FlowHandle(0x5555, 'missing.dlog'),
            ),
            startN(41, 'there', 0),
          ]),
          DlgStart.parse('cs_test')!,
        );
        host.frame(1 / 30);
        mm.update();
        expect(
          host.lines('do s(').last,
          'do s("test.dlog", "dlg_id: 41", 1, 0);',
        );
      },
    );

    test(
      'class 2: the parent of the chain the Jump is in (a Conditional, run again)',
      () {
        start(
          doc([
            startN(1, 'cs_test', 2),
            condN(2, [
              caseC(0x50, 20, 2, vis: const FlowVisibility(diesOff: true)),
            ], 3),
            markerN(3, 0),
            jumpN(20, 0, cls: 2, prev: link(0x50)),
          ]),
        );
        frame();
        // The case dies when chosen, so the second run of the Conditional falls through.
        expect(begun(), ['1', '2', '20', '2', '3']);
        expect(m.state.executions(2), 2);
      },
    );

    test('class 3: the node after the parent\'s first Wait', () {
      start(
        doc([
          startN(1, 'cs_test', 2),
          condN(2, [caseC(0x50, 20, 2)], 3),
          waitN(3, const [
            TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1),
          ], 4),
          markerN(4, 0),
          textN(19, 0),
          TextNode(hdr(20, next: link(21), prev: link(0x50)), langId: 1),
          jumpN(21, 0, cls: 3, prev: link(20)),
        ]),
      );
      frame();
      expect(begun(), ['1', '2', '20', '21', '4']);
    });

    test('class 3 from a copied child: the owner\'s Wait, not the one its '
        'parent link names', () {
      // The rival treasure room's sneak talk: the choices' children keep the
      // parent link of the node they were copied from [ORACLE2 ep201 Rival
      // Town].
      start(
        doc([
          startN(1, 'cs_test', 2),
          condN(2, [caseC(0x50, 20, 7)], 3),
          waitN(3, const [
            TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1),
          ], 4),
          markerN(4, 0),
          condN(7, const [], 8),
          waitN(8, const [
            TimeCondition(nullDlgObjId, durationClass: 2, seconds: 1),
          ], 9),
          markerN(9, 0),
          TextNode(hdr(20, next: link(21), prev: link(0x50)), langId: 1),
          jumpN(21, 0, cls: 3, prev: link(20)),
        ]),
      );
      frame();
      expect(begun(), ['1', '2', '20', '21', '4']);
    });

    test('a null target continues after the Jump', () {
      start(
        doc([
          startN(1, 'cs_test', 2),
          jumpN(2, 3, to: 'nowhere'),
          markerN(3, 0),
        ]),
      );
      frame();
      expect(begun(), ['1', '2', '3']);
    });
  });

  group('visibility behaviour', () {
    test(
      'obey: a hidden target is not jumped to (one more check for the probe)',
      () {
        host.visibility['return h\n'] = ['false'];
        start(
          doc([
            startN(1, 'cs_test', 2),
            jumpN(2, 3, to: 'hidden', vis: 2),
            markerN(3, 0),
            startN(30, 'hidden', 0, vis: visScript('h')),
          ]),
        );
        frame();
        expect(begun(), ['1', '2', '3']);
        expect(host.lines('vis'), ['vis return h\n']);
      },
    );

    test(
      'ignore: the jump happens and the executor advances from the hidden target',
      () {
        host.visibility['return h\n'] = ['false'];
        start(
          doc([
            startN(1, 'cs_test', 2),
            jumpN(2, 0, to: 'hidden', vis: 1),
            startN(30, 'hidden', 31, vis: visScript('h')),
            markerN(31, 0),
          ]),
        );
        frame();
        expect(begun(), ['1', '2', '31']);
      },
    );
  });

  group('behaviours', () {
    test(
      'jump and return: the nested chain plays out, then the chain goes on',
      () {
        host.lengths['x.chore'] = 0.1;
        m.addDialogEndCallback('end');
        final id = start(
          doc([
            startN(1, 'cs_test', 2),
            jumpN(2, 3, to: 'sub', behavior: 2),
            markerN(3, 0),
            startN(10, 'sub', 11),
            exchangeN(11, 'x.chore', 0),
          ]),
        );
        frame();
        expect(begun(), ['1', '2', '10', '11']);
        for (var i = 0; i < 10 && m.isRunning(id); i++) {
          frame();
        }
        expect(begun(), ['1', '2', '10', '11', '3']);
        expect(host.lines('call end'), ['call end(1)']);
      },
    );

    test(
      'a choice picked during a jump-and-return run is taken by the nested executor (shared queue, flags 1|4)',
      () {
        host.lengths['long.chore'] = 30;
        final id = start(
          doc([
            startN(1, 'cs_test', 4),
            choicesN(4, [choiceC(0x40, 40, 4)], 5),
            jumpN(5, 6, to: 'sub', behavior: 2),
            markerN(6, 0),
            startN(10, 'sub', 11),
            exchangeN(11, 'long.chore', 0),
            MarkerNode(hdr(40, prev: link(0x40))),
          ]),
        );
        frame();
        expect(begun(), ['1', '4', '5', '10', '11']);
        m.selectChoice(id, m.choices(id).single.choiceId!);
        frame();
        // The nested executor pops the choice jump: its Exchange is cut, the
        // chosen chain runs inside the nested instance, then the parent goes on
        // after the Jump (the nested context shares the queue and runs
        // type 1). The Jump itself is never retired.
        expect(host.controllers.single.killed, isTrue);
        expect(begun(), ['1', '4', '5', '10', '11', '40', '6']);
        expect(m.isRunning(id), isFalse);
      },
    );

    test('a return inside a jump-and-return chain ends the nested run', () {
      start(
        doc([
          startN(1, 'cs_test', 2),
          jumpN(2, 3, to: 'sub', behavior: 2),
          markerN(3, 0),
          startN(10, 'sub', 12),
          jumpN(12, 13, behavior: 3),
          exchangeN(13, 'x.chore', 0),
        ]),
      );
      frame();
      expect(begun(), ['1', '2', '10', '12', '3']);
      expect(host.lines('play'), isEmpty);
    });

    test('a top-level return is a one-update no-op', () {
      start(
        doc([startN(1, 'cs_test', 2), jumpN(2, 3, behavior: 3), markerN(3, 0)]),
      );
      frame();
      expect(begun(), ['1', '2']);
      frame();
      expect(begun(), ['1', '2', '3']);
    });
  });

  group('Conditional', () {
    test(
      'the first visible case wins; type 23 has instance 0 and count 0, without all',
      () {
        host.visibility['return female\n'] = ['false'];
        m.setNodeCallback(
          begin: true,
          type: 'conditional child',
          function: 'c',
        );
        start(
          doc([
            startN(1, 'cs_test', 2),
            condN(2, [
              caseC(0x50, 20, 2, vis: visScript('female')),
              caseC(0x51, 21, 2),
            ], 3),
            markerN(3, 0),
            markerN(20, 0),
            markerN(21, 0),
          ]),
        );
        frame();
        expect(begun(), ['1', '2', '21', '3']);
        expect(host.lines('do c('), ['do c("test.dlog", "dlg_id: 81", 0, 0);']);
      },
    );

    test('no visible case: the chain goes on', () {
      host.visibility['return no\n'] = ['false'];
      start(
        doc([
          startN(1, 'cs_test', 2),
          condN(2, [caseC(0x50, 20, 2, vis: visScript('no'))], 3),
          markerN(3, 0),
          markerN(20, 0),
        ]),
      );
      frame();
      expect(begun(), ['1', '2', '3']);
    });

    test(
      'a Jump inside a case jumps the top level, retiring the Conditional',
      () {
        start(
          doc([
            startN(1, 'cs_test', 2),
            condN(2, [caseC(0x50, 20, 2)], 3),
            markerN(3, 0),
            jumpN(20, 21, to: 'away'),
            markerN(21, 0),
            startN(30, 'away', 0),
          ]),
        );
        frame();
        expect(begun(), ['1', '2', '20', '30']);
      },
    );

    test(
      'stopping retires the Conditional and its nested running Exchange',
      () {
        final id = start(
          doc([
            startN(1, 'cs_test', 2),
            condN(2, [caseC(0x50, 20, 2)], 0),
            exchangeN(20, 'x.chore', 0),
          ]),
        );
        frame();
        expect(host.lines('play'), ['play x.chore @9900']);
        m.stop(id);
        expect(host.controllers.single.killed, isTrue);
      },
    );
  });

  test('the step cap: a Jump loop warns, terminates, and the frame returns', () {
    m.addDialogEndCallback('end');
    final id = start(
      doc([startN(1, 'cs_test', 2), jumpN(2, 0, to: 'cs_test')]),
    );
    frame();
    expect(
      host.lines('warn').single,
      'warn Warning, dialog instance 1 appears to be in an infinite loop w/o a node that relinquishes control.  Terminating.',
    );
    expect(m.isRunning(id), isFalse);
    expect(host.lines('call end'), ['call end(1)']);
    // 25 updates, each running the Start and the Jump.
    expect(begun(), hasLength(50));
  });
}
