// Save/load spec R3: a route's header carries the run's start (how it
// booted and the store snapshot it booted from), so a replay reopens it.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  test("the run's start round-trips through the header", () {
    final f = SessionFixture();
    addTearDown(f.close);
    final rec = InputRecorder(
      f.session,
      seed: 7,
      start: const {'kind': 'continue', 'store': '/x/snap'},
    );
    f.tick(2);
    final replay = InputReplay.parse(rec.toJsonLines());
    expect(replay.start, {'kind': 'continue', 'store': '/x/snap'});
    expect(replay.seed, 7);
    expect(replay.remaining, 2);
  });

  test('an older route has no start', () {
    final replay = InputReplay.parse('{"mcsmRoute":1,"seed":3}\n{"dt":0.1}\n');
    expect(replay.start, isNull);
  });
}
