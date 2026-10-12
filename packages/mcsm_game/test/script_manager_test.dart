import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

void main() {
  late Harness h;
  setUp(() => h = Harness());

  test(
    'ThreadStart runs its function before returning; nesting restores current',
    () {
      h.run('''
      local outer = ThreadStart(function()
        rec("outer start")
        local inner = ThreadStart(function() rec("inner", GetCurrentThread() ~= nil) end)
        rec("outer after inner", GetCurrentThread() == outer_handle)
        Yield()
        rec("outer resumed")
      end)
      outer_handle = outer
      rec("main after start", GetCurrentThread() == nil)
    ''');
      expect(h.out, [
        'outer start',
        'inner true',
        // outer_handle is set after ThreadStart returns, so it is nil here.
        'outer after inner false',
        'main after start true',
      ]);
      h.walk();
      expect(h.out.last, 'outer resumed');
    },
  );

  test('a handle equals GetCurrentThread() inside its thread', () {
    h.run('''
      t = ThreadStart(function() Yield(); rec("same", GetCurrentThread() == t, type(t)) end)
    ''');
    h.walk();
    expect(h.out, ['same true table']);
  });

  group('timing', () {
    setUp(() => h.vm.globals.set('FRAME', h.frameFn()));

    test(
      'a Yield before the walk resumes in that walk; inside the walk, next frame',
      () {
        h.run('''
        ThreadStart(function()
          Yield(); rec("a", FRAME())
          Yield(); rec("b", FRAME())
        end)
      ''');
        h.walk();
        expect(h.out, ['a 1']);
        h.walk();
        expect(h.out, ['a 1', 'b 2']);
      },
    );

    test(
      'a thread started in the walk by a non-tail thread is visited in the same pass',
      () {
        h.run('''
        ThreadStart(function()
          Yield()
          ThreadStart(function() rec("c first", FRAME()); Yield(); rec("c again", FRAME()) end)
        end)
        ThreadStart(function() Yield() end)
      ''');
        h.walk();
        expect(h.out, ['c first 1', 'c again 1']);
      },
    );

    test(
      'a thread started in the walk by the tail thread waits for the next frame',
      () {
        h.run('''
        ThreadStart(function()
          Yield()
          ThreadStart(function() rec("c first", FRAME()); Yield(); rec("c again", FRAME()) end)
        end)
      ''');
        h.walk();
        expect(h.out, ['c first 1']);
        h.walk();
        expect(h.out, ['c first 1', 'c again 2']);
      },
    );

    test(
      'Sleep counts frame dts; Sleep(0) releases at the next visit; NaN never',
      () {
        h.run('''
        ThreadStart(function() Sleep(0.125); rec("slept", FRAME()) end)
        ThreadStart(function() Sleep(0); rec("zero", FRAME()) end)
        ThreadStart(function() Sleep(0/0); rec("nan", FRAME()) end)
      ''');
        for (var i = 0; i < 10; i++) {
          h.walk(0.03125);
        }
        // 0.125 s in exact float32 steps of 0.03125: released on the 4th visit.
        expect(h.out, ['zero 1', 'slept 4']);
      },
    );

    test(
      'WaitForNextFrame: one frame later; WaitForCallbacks: after a flush',
      () {
        h.run('''
        ThreadStart(function() WaitForNextFrame(); rec("next", FRAME()) end)
        ThreadStart(function() WaitForCallbacks(); rec("flushed", FRAME()) end)
      ''');
        h.walk();
        h.walk();
        expect(h.out, ['next 1']);
        h.flushes++;
        h.walk();
        expect(h.out, ['next 1', 'flushed 3']);
      },
    );

    test('on the main state Yield, Sleep, WaitForNextFrame are no-ops', () {
      h.run(
        'Yield(); Sleep(1); WaitForNextFrame(); WaitForCallbacks(); rec("main done")',
      );
      expect(h.out, ['main done']);
    });
  });

  test(
    'ThreadKill: another thread never resumes; itself runs to its next yield',
    () {
      h.run('''
      victim = ThreadStart(function() Yield(); rec("victim resumed") end)
      ThreadStart(function()
        ThreadKill(GetCurrentThread())
        rec("still running")
        Yield()
        rec("never")
      end)
      ThreadKill(victim)
      rec("running", ThreadIsRunning(victim), ThreadIsRunning(nil))
    ''');
      h.walk();
      h.walk();
      expect(h.out, ['still running', 'running false false']);
      expect(h.sm.threads, isEmpty);
    },
  );

  test('ThreadIsRunning is true if any argument is live', () {
    h.run('''
      dead = ThreadStart(function() end)
      live = ThreadStart(function() Yield() end)
      rec(ThreadIsRunning(dead), ThreadIsRunning(dead, live), dead ~= nil)
    ''');
    expect(h.out, ['false true true']);
  });

  test('a ThreadStart of a non-function returns nothing', () {
    h.run('rec(select("#", ThreadStart(5)))');
    expect(h.out, ['0']);
  });

  test('errors end the thread, are logged, and never reach Dart', () {
    h.run(
      'ThreadStart(function() local x = nil; return x.y end); rec("after")',
    );
    expect(h.out, ['after']);
    expect(h.log.single, contains("attempt to index local 'x'"));
  });

  test(
    'a blocking wait on the main state raises the VM error, swallowed by the pcall',
    () {
      h.vm.globals.set('BLOCK', h.blockingWaitFn());
      h.run('BLOCK(); rec("not reached")');
      expect(h.out, isEmpty);
      expect(
        h.log.single,
        contains('attempt to yield from outside a coroutine'),
      );
    },
  );

  group('doString', () {
    test(
      'results as strings; FAILED on a compile error; [] on a runtime error',
      () {
        expect(h.sm.doString('return 1, nil, true, "s"'), [
          '1',
          'nil',
          'true',
          's',
        ]);
        expect(h.sm.doString('x = ='), ['FAILED']);
        expect(h.sm.doString('error2()'), isEmpty);
        // Finished threads stay linked until the walk visits them.
        expect(h.sm.threads.where((t) => !t.finished), isEmpty);
        h.walk();
        expect(h.sm.threads, isEmpty);
      },
    );

    test('a chunk that yields with no values keeps running as a thread', () {
      expect(h.sm.doString('Yield(); y = 1'), isEmpty);
      expect(h.vm.globals.get('y'), isNull);
      h.walk();
      expect(h.vm.globals.get('y'), 1.0);
    });
  });

  test('coverage: an unbound engine name counts its calls and logs once', () {
    final api = EngineApi(h.vm, h.sm, log: h.log.add)
      ..registerAll(['Mystery', 'Known']);
    api.bind('Known', (L) => 0);
    h.run('Mystery(); Mystery(1); Known()');
    expect(api.coverage()['Mystery'], (2, false));
    expect(api.coverage()['Known'], (1, true));
    expect(h.log.where((l) => l.contains('Mystery')), hasLength(1));
  });
}
