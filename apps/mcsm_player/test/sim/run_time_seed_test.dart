import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_player/src/app/args.dart';
import 'package:mcsm_player/src/sim/sim_host.dart';

/// A run's time() seed (lua-runtime.md "The all-zero state"): the exe's
/// time() is never 0, so no new run seeds 0, which sticks the engine RNG at
/// 0; a recording keeps its run's seed.
void main() {
  final now = DateTime.utc(2026, 10, 31, 12);
  final epoch = now.millisecondsSinceEpoch ~/ 1000;
  InputReplay route(int seed) =>
      InputReplay.parse('{"mcsmRoute":1,"seed":$seed}\n{"dt":0.1}\n');
  int seed(List<String> args, [InputReplay? replay]) => runTimeSeed(
    PlayerArgs.parse(['--slice=/s', ...args]),
    replay,
    now: now,
  );

  test('a live run seeds from the wall clock, as the exe', () {
    expect(seed([]), epoch);
    expect(seed(['--input=/x.json']), epoch);
  });

  test('a capture without a route takes the fixed seed, not 0', () {
    expect(seed(['--capture=/out', '--at=1']), fixedTimeSeed);
    expect(
      seed(['--capture=/out', '--at=1', '--input=/x.json']),
      fixedTimeSeed,
    );
  });

  test('--seed replaces both', () {
    expect(seed(['--seed=7']), 7);
    expect(seed(['--capture=/out', '--at=1', '--seed=7']), 7);
  });

  test('a replayed route keeps its header\'s seed, an old seed-0 one too', () {
    expect(seed([], route(1000)), 1000);
    expect(seed(['--capture=/out', '--at=1', '--seed=7'], route(1000)), 1000);
    expect(seed(['--capture=/out', '--at=1'], route(0)), 0);
  });
}
