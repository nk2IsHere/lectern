import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_game/src/sim/event_ring.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

FrameSnapshot _frame(int n, FrameEventsAt at) => FrameSnapshot(
  time: n / 60,
  frame: n,
  clock: n / 60,
  props: const PropDelta([]),
  stateOrder: null,
  world: const WorldDelta(),
  logTail: const [],
  events: at,
);

void main() {
  test('a frame\'s events come back as the sim gave them, across laps', () {
    final ring = EventRing(bytes: 1 << 10);
    final reader = EventRingReader();
    for (var n = 1; n <= 200; n++) {
      final log = [
        {'type': 'line', 'n': n, 'at': n * 0.5, 'text': 'a\uD800b $n'},
      ];
      final json = encodeFrameEvents(
        log: log,
        visibility: ['agent$n'],
        preloads: const [],
        upcoming: n.isEven ? ['scene$n'] : const [],
        scheduled: [(scene: 'next', at: n + 0.25)],
        cursorSets: [(n * 1.5, -0.0)],
        savePreviews: const [],
      )!;
      final end = ring.write(n, json);
      expect(end, greaterThan(0), reason: 'frame $n');
      final f = _frame(n, ring.at(end));
      reader.fill(f);
      expect(f.logTail, log);
      expect(f.visibilityChanged, ['agent$n']);
      expect(f.upcoming, n.isEven ? ['scene$n'] : isEmpty);
      expect(f.scheduled.single.at, n + 0.25);
      expect(f.cursorSets.single.$1, n * 1.5);
      expect(f.cursorSets.single.$2.isNegative, isTrue);
    }
  });

  test('a ring that the reader has not read keeps its room', () {
    final ring = EventRing(bytes: 256);
    final json = encodeFrameEvents(
      log: const [],
      visibility: ['x' * 40],
      preloads: const [],
      upcoming: const [],
      scheduled: const [],
      cursorSets: const [],
      savePreviews: const [],
    )!;
    var n = 0;
    while (ring.write(++n, json) > 0) {}
    expect(ring.full, 1);
    expect(n, greaterThan(1));
  });

  test('a frame without events writes nothing', () {
    expect(
      encodeFrameEvents(
        log: const [],
        visibility: const [],
        preloads: const [],
        upcoming: const [],
        scheduled: const [],
        cursorSets: const [],
        savePreviews: const [],
      ),
      isNull,
    );
  });
}
