import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  late SliceFixture fx;
  setUp(() => fx = SliceFixture());
  tearDown(() => fx.close());

  /// A chore of 3 s in which Jesse's clip counts for [on] seconds from 1 s on.
  Map<String, Object?> clip(String name, double on, {int flags = 0}) => chore(
    name,
    3,
    [
      resource(
        file: 'walk.anm',
        typeCrc: TypeCrc.animation,
        priority: 1,
        flags: flags,
        values: [
          kv('float', 'contribution', [
            sample(0.0, 0.0, 1),
            sample(1.0, 1.0, 1),
            sample(1.0 + on, 0.0, 1),
          ]),
        ],
      ),
    ],
    [
      ('Jesse', [0]),
    ],
  );

  /// The times of the frames that switch something of [agent] in [file].
  List<double> switches(String file, String agent) {
    const dt = 1 / 20;
    final rt = Runtime(SliceIndex(fx.path));
    final s = PoseSwitches(rt.engine);
    // The chore starts after the first frame.
    s
      ..begin(dt)
      ..end();
    final h = rt.playChore(file);
    final out = <double>[];
    for (var i = 0; i < 80; i++) {
      s.begin(dt);
      if (s.of(agent)) out.add((h.controller.time * 100).round() / 100);
      s.end();
      rt.engine.advance(dt);
    }
    return out;
  }

  test('a start, a clip that goes on or off and an end count', () {
    fx
      ..json('manifest.json', {
        'agents': [
          for (final a in ['Jesse', 'Petra']) {'name': a, 'kind': 'character'},
        ],
      })
      ..chore('env_talk.chore', clip('env_talk.chore', 1));
    final at = switches('env_talk.chore', 'jesse');
    expect(at.first, 0);
    expect(at, containsAllInOrder([1, 2]));
    expect(at.length, inInclusiveRange(4, 7));
    expect(switches('env_talk.chore', 'petra'), isEmpty);
  });

  test('a short pose, a hit and an additive clip do not', () {
    fx
      ..json('manifest.json', {
        'agents': [
          {'name': 'Jesse', 'kind': 'character'},
        ],
      })
      ..chore('env_short.chore', clip('env_short.chore', 0.15))
      ..chore('skM1_knockBack.chore', clip('skM1_knockBack.chore', 1))
      ..chore('env_nod.chore', clip('env_nod.chore', 1, flags: 1));
    for (final (file, middle) in [
      ('env_short.chore', isEmpty),
      ('env_nod.chore', isEmpty),
    ]) {
      final at = switches(file, 'jesse').where((t) => t > 0.5 && t < 2.5);
      expect(at, middle, reason: file);
    }
    expect(switches('skM1_knockBack.chore', 'jesse'), isEmpty);
  });
}
