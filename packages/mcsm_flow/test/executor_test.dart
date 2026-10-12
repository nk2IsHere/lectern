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

  group('run', () {
    test(
      'returns the context id and fires dialog-begin at once; steps only on update',
      () {
        m.addDialogBeginCallback('begin');
        final d = doc([startN(1, 'cs_test', 2), textN(2, 0)]);
        m.setNodeCallback(begin: true, type: 'start', function: 'f');
        final id = m.run(d, DlgStart.parse('cs_test')!);
        expect(id, 1);
        expect(host.log, ['call begin(1)']);
        expect(m.isRunning(id), isTrue);
        expect(m.currentNode(id)!.id, 1);
        frame();
        expect(host.log.take(2), [
          'call begin(1)',
          'do f("test.dlog", "dlg_id: 1", 1, 0);',
        ]);
      },
    );

    test(
      'a chain runs to its end in one update, then the removal hooks in order',
      () {
        final d = doc([
          startN(1, 'cs_test', 2),
          scriptN(2, 'Later()', 3, onRetire: true),
          textN(3, 4),
          markerN(4, 0),
        ]);
        m
          ..setNodeCallback(begin: true, type: 'start', function: 'b')
          ..setNodeCallback(begin: false, type: 'start', function: 'e')
          ..setNodeCallback(begin: true, type: 'text', function: 'b')
          ..addDialogEndCallback('end');
        final id = m.run(d, DlgStart.parse('cs_test')!);
        frame();
        expect(host.log, [
          'do b("test.dlog", "dlg_id: 1", 1, 0);',
          'do e("test.dlog", "dlg_id: 1", 1, 1);',
          'do b("test.dlog", "dlg_id: 3", 1, 0);',
          'idle clear DlgContext1',
          'call end(1)',
          'do Later()',
        ]);
        expect(m.isRunning(id), isFalse);
        expect(m.state.executions(1), 1);
      },
    );

    test(
      'unknown names give -1 without using an id; dlg_id starts anywhere; a child id runs its chain',
      () {
        final d = doc(
          [startN(1, 'cs_test', 2), textN(2, 0), textN(3, 0)],
          folders: [
            FlowFolder(
              id: 0x2222,
              name: FlowSym.zero,
              props: FlowObjectProps.none,
              children: [child(ChildKind.folder, 0x100, 1, nullDlgObjId)],
              taskId: 0,
              prodReportProps: FlowPropertySet(),
            ),
          ],
        );
        expect(m.run(d, DlgStart.parse('nope')!), -1);
        expect(m.run(d, DlgStart.parse('dlg_id: 3')!), 1);
        expect(m.currentNode(1)!.id, 3);
        // 0x100: a folder child starts its chain (0x7ca740).
        expect(m.run(d, DlgStart.parse('dlg_id: 256')!), 2);
        expect(m.currentNode(2)!.id, 1);
        expect(host.lines('warn'), isEmpty);
        expect(
          DlgStart.parse('{12345678-1234-1234-1234-123456789012}'),
          isNull,
        );
        expect(DlgStart.parse('CS_TEST'), isA<DlgStartName>());
        // The u64 decimal form of an id ≥ 2^63.
        expect(
          (DlgStart.parse('dlg_id: 11002295034638151803')! as DlgStartId).id,
          0x98b0010a95a6b07b,
        );
      },
    );

    test('a paused instance does not step', () {
      final d = doc([startN(1, 'cs_test', 0)]);
      final id = m.run(d, DlgStart.parse('cs_test')!);
      m.setPaused(id, true);
      frame();
      expect(m.isRunning(id), isTrue);
      m.setPaused(id, false);
      frame();
      expect(m.isRunning(id), isFalse);
    });

    test('newContextId advances the id run gets', () {
      expect(m.newContextId(), 1);
      expect(
        m.run(doc([startN(1, 'cs_test', 0)]), DlgStart.parse('cs_test')!),
        2,
      );
    });

    test('instances step in id order', () {
      final a = doc([startN(1, 'a', 0)]);
      // Execution counts are global by node id: b's start has its own id.
      final b = doc([startN(5, 'b', 0)], dlog: 'b.dlog');
      m.setNodeCallback(begin: true, type: 'start', function: 'f');
      m.run(a, DlgStart.parse('a')!);
      m.run(b, DlgStart.parse('b')!);
      frame();
      expect(host.lines('do'), [
        'do f("test.dlog", "dlg_id: 1", 1, 0);',
        'do f("b.dlog", "dlg_id: 5", 2, 0);',
      ]);
    });
  });

  group('stop', () {
    test('a stop during the update is deferred to its end', () {
      host.lengths['a.chore'] = 1;
      final d = doc([
        startN(1, 'cs_test', 2),
        textN(2, 3),
        exchangeN(3, 'a.chore', 0),
      ]);
      m
        ..setNodeCallback(begin: true, type: 'text', function: 't')
        ..addDialogEndCallback('end');
      final id = m.run(d, DlgStart.parse('cs_test')!);
      host.onDo = (text) => m.stop(id);
      frame();
      // Stepping went on to the Exchange; the stop then retired it.
      expect(host.lines('play'), ['play a.chore @9900']);
      expect(host.controllers.single.killed, isTrue);
      expect(m.isRunning(id), isFalse);
      expect(host.lines('call'), ['call end(1)']);
    });

    test('stop outside an update is immediate; an unknown id is a no-op', () {
      final d = doc([startN(1, 'cs_test', 2), exchangeN(2, 'a.chore', 0)]);
      final id = m.run(d, DlgStart.parse('cs_test')!);
      frame();
      m.stop(id);
      expect(host.controllers.single.killed, isTrue);
      expect(m.isRunning(id), isFalse);
      m.stop(42);
      m.stop(id);
    });
  });

  group('callbacks', () {
    test(
      'one function per type; all after the type; case-insensitive; unknown ignored',
      () {
        final d = doc([startN(1, 'cs_test', 2), markerN(2, 0)]);
        m
          ..setNodeCallback(begin: true, type: 'Start', function: 'old')
          ..setNodeCallback(begin: true, type: 'START', function: 's')
          ..setNodeCallback(begin: true, type: 'all', function: 'a')
          ..setNodeCallback(begin: true, type: 'bogus', function: 'x');
        m.run(d, DlgStart.parse('cs_test')!);
        frame();
        expect(host.lines('do'), [
          'do s("test.dlog", "dlg_id: 1", 1, 0);',
          'do a("test.dlog", "dlg_id: 1", 1, 0);',
          'do a("test.dlog", "dlg_id: 2", 1, 0);',
        ]);
      },
    );

    test('a null function stores "" (the host gets a chunk that fails)', () {
      m.setNodeCallback(begin: true, type: 'start', function: null);
      m.run(doc([startN(1, 'cs_test', 0)]), DlgStart.parse('cs_test')!);
      frame();
      expect(host.lines('do'), ['do ("test.dlog", "dlg_id: 1", 1, 0);']);
    });

    test('dialog callbacks: append-only, in order, null refs never called', () {
      m
        ..addDialogBeginCallback('one')
        ..addDialogBeginCallback(null)
        ..addDialogBeginCallback('one');
      m.run(doc([startN(1, 'cs_test', 0)]), DlgStart.parse('cs_test')!);
      expect(host.log, ['call one(1)', 'call one(1)']);
    });
  });
}
