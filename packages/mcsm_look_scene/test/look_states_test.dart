import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

PipelineState _state(String pixel) => PipelineState(
  vertex: 'v',
  pixel: pixel,
  pulled: false,
  constants: null,
  buffers: const [],
  state: const DrawState(),
  targets: (colors: const [], depth: null, samples: 1),
);

/// An engine that makes a state in [ticks] calls.
final class _Engine {
  _Engine({this.ticks = 2});
  final int ticks;
  final asked = <String>[];
  final _left = <PipelineState, int>{};
  int most = 0;

  List<StateProgress> ask(List<PipelineState> states) {
    if (states.length > most) most = states.length;
    return [
      for (final s in states)
        () {
          if (!_left.containsKey(s)) asked.add(s.pixel);
          final left = _left[s] = (_left[s] ?? ticks) - 1;
          if (s.pixel == 'refused') return StateProgress.refused;
          return left > 0 ? StateProgress.making : StateProgress.ready;
        }(),
    ];
  }
}

/// A clock that a test sets.
final class _Clock implements Stopwatch {
  Duration at = Duration.zero;
  @override
  Duration get elapsed => at;
  @override
  bool isRunning = false;
  @override
  void start() => isRunning = true;
  @override
  void stop() => isRunning = false;
  @override
  void reset() => at = Duration.zero;
  @override
  int get elapsedMilliseconds => at.inMilliseconds;
  @override
  int get elapsedMicroseconds => at.inMicroseconds;
  @override
  int get elapsedTicks => at.inMicroseconds;
  @override
  int get frequency => 1000000;
}

void main() {
  final states = [for (var i = 0; i < 40; i++) _state('p$i')];
  final scenes = {
    'a': [for (var i = 0; i < 20; i++) i],
    'b': [for (var i = 10; i < 40; i++) i],
  };

  testWidgets('every state is made once, a few at a time', (t) async {
    final engine = _Engine();
    final work = LookStates(engine.ask)..start(states, scenes);
    await t.pump(const Duration(seconds: 2));
    expect(engine.asked, [for (var i = 0; i < 40; i++) 'p$i']);
    expect(engine.most, LookStates.inMenu);
    expect(work.progress, isNull);
    // The same states again are made already.
    work.start(states, scenes);
    await t.pump(const Duration(seconds: 1));
    expect(engine.asked, hasLength(40));
  });

  testWidgets('a scene that comes next goes first', (t) async {
    final engine = _Engine();
    final work = LookStates(engine.ask)
      ..playing = true
      ..start(states, scenes)
      ..first(['b']);
    await t.pump(const Duration(seconds: 2));
    expect(engine.asked.first, 'p10');
    expect(engine.asked, hasLength(40));
    expect(engine.most, LookStates.inPlay);
    work.dispose();
  });

  testWidgets('a scene is ready with its own states alone', (t) async {
    final engine = _Engine(ticks: 4);
    final work = LookStates(engine.ask)
      ..playing = true
      ..start(states, scenes);
    var ready = false;
    final wait = work
        .ready('b', limit: const Duration(seconds: 5))
        .then((_) => ready = true);
    for (var i = 0; i < 200 && !ready; i++) {
      await t.pump(work.tick);
    }
    await wait;
    expect(engine.asked.take(30).toSet(), {
      for (var i = 10; i < 40; i++) 'p$i',
    });
    expect(engine.asked.length, lessThan(40));
    // Nothing plays while the scene waits.
    expect(engine.most, LookStates.inMenu);
    work.stop();
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('a refused state counts as done', (t) async {
    final engine = _Engine();
    final work = LookStates(engine.ask)
      ..start(
        [_state('refused')],
        const {
          'a': [0],
        },
      );
    await work
        .ready('unknown', limit: const Duration(seconds: 1))
        .timeout(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 100));
    expect(engine.asked, ['refused']);
    expect(work.progress, isNull);
  });

  testWidgets('the progress shows only for long work', (t) async {
    final engine = _Engine(ticks: 10), clock = _Clock();
    final seen = <int>[];
    final work = LookStates(engine.ask, clock: clock);
    work
      ..addListener(() {
        if (work.progress case (:final done, all: _)?) seen.add(done);
      })
      ..start(states, scenes);
    await t.pump(work.tick * 12);
    expect(work.progress, isNull);
    clock.at = LookStates.long;
    await t.pump(work.tick * 12);
    expect(work.progress, (done: 16, all: 40));
    await t.pump(const Duration(seconds: 2));
    expect(work.progress, isNull);
    expect(seen, isNotEmpty);
    expect(seen, [...seen]..sort());
  });
}
