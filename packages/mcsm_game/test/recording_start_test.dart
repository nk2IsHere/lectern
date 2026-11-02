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

  test('the window (the device) is in the header and in the frame it '
      'changes; a replay boots on it and follows it', () {
    final f = SessionFixture();
    addTearDown(f.close);
    f.session.setDevice(1024, 768);
    final rec = InputRecorder(f.session, seed: 1);
    f.tick(1);
    f.session.setDevice(1280, 800);
    f.tick(2);
    final lines = rec.toJsonLines().trim().split('\n');
    expect(lines.first, contains('"window":[1024,768]'));
    expect(lines[1], isNot(contains('window')));
    expect(lines[2], contains('"window":[1280,800]'));
    expect(lines[3], isNot(contains('window')));
    final g = SessionFixture();
    addTearDown(g.close);
    final replay = InputReplay.parse(rec.toJsonLines())..bootWindow(g.session);
    expect(
      (g.session.display.deviceWidth, g.session.display.deviceHeight),
      (1024, 768),
    );
    replay.beforeTick(g.session);
    replay.beforeTick(g.session);
    expect(
      (g.session.display.deviceWidth, g.session.display.deviceHeight),
      (1280, 800),
    );
  });

  test('an older route boots on 1920×1080', () {
    final replay = InputReplay.parse('{"mcsmRoute":1,"seed":3}\n{"dt":0.1}\n');
    expect(replay.window, (1920, 1080));
  });
}
